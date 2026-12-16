// Package store owns the Secrets, the Enrolled Devices and the encryption of
// values at rest. It hides SQLite, the data key and the rule that a project's
// Secret wins over a global one with the same name.
package store

import (
	"context"
	"database/sql"
	"embed"
	"errors"
	"fmt"
	"io/fs"
	"os"
	"path/filepath"
	"sort"
	"strconv"
	"strings"
	"syscall"
	"time"

	_ "modernc.org/sqlite"
)

const (
	databaseFile = "store.db"
	keyFile      = "data.key"
)

var (
	ErrNotFound = errors.New("not found")
	ErrExists   = errors.New("already exists")
	// ErrInvalid wraps a refusal whose message is safe to show the caller: it
	// names the field and the rule, never a value.
	ErrInvalid = errors.New("invalid")
	// ErrKeyMissing means the database is present without its key file.
	ErrKeyMissing = errors.New("the key file is missing, so the stored values cannot be decrypted")
)

func invalid(format string, args ...any) error {
	return fmt.Errorf("%w: %s", ErrInvalid, fmt.Sprintf(format, args...))
}

//go:embed migrations/*.sql
var migrations embed.FS

type Store struct {
	db     *sql.DB
	sealer *sealer
}

// Open opens the store kept in dir, creating the database and the data key on
// first use. dir must already exist, belong to the calling account and be
// closed to every other account.
func Open(dir string) (*Store, error) {
	dir, err := filepath.Abs(dir)
	if err != nil {
		return nil, err
	}
	if strings.ContainsAny(dir, "?#%") {
		return nil, fmt.Errorf("data folder path %s contains ?, # or %%", dir)
	}
	if err := requirePrivateFolder(dir); err != nil {
		return nil, err
	}
	databasePath := filepath.Join(dir, databaseFile)
	databaseExists, err := prepareDatabaseFile(databasePath)
	if err != nil {
		return nil, err
	}
	dataKey, err := loadDataKey(filepath.Join(dir, keyFile), databaseExists)
	if err != nil {
		return nil, err
	}
	sealer, err := newSealer(dataKey)
	if err != nil {
		return nil, err
	}
	// Writers take the write lock when their transaction begins, so a local
	// command and the service wait for each other instead of failing midway.
	db, err := sql.Open("sqlite", "file:"+databasePath+
		"?_txlock=immediate&_pragma=busy_timeout(5000)&_pragma=synchronous(FULL)&_pragma=temp_store(MEMORY)")
	if err != nil {
		return nil, err
	}
	db.SetMaxOpenConns(1)
	store := &Store{db: db, sealer: sealer}
	if err := store.prepare(context.Background()); err != nil {
		db.Close()
		return nil, fmt.Errorf("prepare store: %w", err)
	}
	return store, nil
}

func (s *Store) Close() error { return s.db.Close() }

func requirePrivateFolder(dir string) error {
	info, err := os.Stat(dir)
	if err != nil {
		return fmt.Errorf("data folder: %w", err)
	}
	if !info.IsDir() {
		return fmt.Errorf("data folder %s is not a folder", dir)
	}
	if err := requireOwnerOnly(dir, info); err != nil {
		return err
	}
	if owner, ok := info.Sys().(*syscall.Stat_t); ok && int(owner.Uid) != os.Geteuid() {
		return fmt.Errorf("data folder %s belongs to uid %d, not to this process (uid %d)", dir, owner.Uid, os.Geteuid())
	}
	return nil
}

// prepareDatabaseFile creates the database file as owner-only, because SQLite
// would create it under the process umask and gives its journal the
// database's mode. An empty file, such as one an interrupted first start
// left, counts as no database.
func prepareDatabaseFile(path string) (existed bool, err error) {
	file, err := os.OpenFile(path, os.O_RDWR|os.O_CREATE, 0o600)
	if err != nil {
		return false, err
	}
	defer file.Close()
	info, err := file.Stat()
	if err != nil {
		return false, err
	}
	return info.Size() > 0, requireOwnerOnly(path, info)
}

// prepare applies the numbered migrations past the database's user_version
// and checks the data key against the database. It is one write transaction,
// so of a local command and the service starting together the second waits
// and finds the work done.
func (s *Store) prepare(ctx context.Context) error {
	names, err := fs.Glob(migrations, "migrations/*.sql")
	if err != nil {
		return err
	}
	sort.Strings(names)
	tx, err := s.db.BeginTx(ctx, nil)
	if err != nil {
		return err
	}
	defer tx.Rollback()
	var current int
	if err := tx.QueryRowContext(ctx, `PRAGMA user_version`).Scan(&current); err != nil {
		return err
	}
	if current > len(names) {
		return fmt.Errorf("database is at version %d, newer than this binary's %d", current, len(names))
	}
	for index, name := range names {
		version := index + 1
		prefix, _, _ := strings.Cut(filepath.Base(name), "_")
		if number, err := strconv.Atoi(prefix); err != nil || number != version {
			return fmt.Errorf("migration %s is not number %d", name, version)
		}
		if version <= current {
			continue
		}
		statements, err := migrations.ReadFile(name)
		if err != nil {
			return err
		}
		if _, err := tx.ExecContext(ctx, string(statements)); err != nil {
			return fmt.Errorf("%s: %w", name, err)
		}
	}
	if current < len(names) {
		if _, err := tx.ExecContext(ctx, `PRAGMA user_version = `+strconv.Itoa(len(names))); err != nil {
			return err
		}
	}
	if _, err := tx.ExecContext(ctx, `INSERT OR IGNORE INTO meta (key, value) VALUES ('key_check', ?)`, s.sealer.check); err != nil {
		return err
	}
	var recorded string
	if err := tx.QueryRowContext(ctx, `SELECT value FROM meta WHERE key = 'key_check'`).Scan(&recorded); err != nil {
		return err
	}
	if recorded != s.sealer.check {
		return errors.New("the key file does not belong to this database")
	}
	return tx.Commit()
}

func now() string { return time.Now().UTC().Format(time.RFC3339) }

func parseTime(stored string) (time.Time, error) {
	return time.Parse(time.RFC3339, stored)
}
