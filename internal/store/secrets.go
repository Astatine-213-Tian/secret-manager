package store

import (
	"cmp"
	"context"
	"database/sql"
	"errors"
	"net/url"
	"regexp"
	"strings"
	"time"

	"github.com/Astatine-213-Tian/secret-manager/internal/dotenv"
)

// Global is the project of a Secret in the global scope.
const Global = ""

type Delivery string

const (
	HostOnly  Delivery = "host-only"
	Injected  Delivery = "injected"
	Forwarded Delivery = "forwarded"
)

// ForwardingRule says where a Forwarded Secret may be sent and how it is
// attached: Template is the header value, with {value} standing for the
// Secret.
type ForwardingRule struct {
	Upstream string
	Header   string
	Template string
}

// Secret describes a stored Secret without its value.
type Secret struct {
	Project   string
	Name      string
	Delivery  Delivery
	Rule      *ForwardingRule
	UpdatedAt time.Time
}

// Edit replaces a Secret's Delivery and Forwarding Rule, and its name and its
// value when those are set.
type Edit struct {
	Name     *string
	Value    *string
	Delivery Delivery
	Rule     *ForwardingRule
}

// ImportResult names the Secrets an import created and those whose value it
// replaced.
type ImportResult struct {
	Added   []string
	Updated []string
}

const valuePlaceholder = "{value}"

// HeaderValue is the header value that carries value under this rule.
func (r ForwardingRule) HeaderValue(value string) string {
	return strings.Replace(r.Template, valuePlaceholder, value, 1)
}

var (
	projectPattern = regexp.MustCompile(`^[a-z0-9]+(-[a-z0-9]+)*$`)
	headerPattern  = regexp.MustCompile("^[A-Za-z0-9!#$%&'*+.^_`|~-]+$")
)

func checkProject(project string) error {
	if project != Global && (len(project) > 64 || !projectPattern.MatchString(project)) {
		return invalid("a project name uses lower-case letters, digits and single hyphens, up to 64 characters")
	}
	return nil
}

// checkNamedProject refuses the global scope as well as a malformed name.
func checkNamedProject(project string) error {
	if project == Global {
		return invalid("a project needs a name")
	}
	return checkProject(project)
}

func checkScope(project, name string) error {
	if err := checkProject(project); err != nil {
		return err
	}
	if !dotenv.ValidName(name) {
		return invalid("a Secret name starts with an upper-case letter and uses upper-case letters, digits and underscores, up to %d characters", dotenv.MaxNameBytes)
	}
	return nil
}

func checkValue(value string) error {
	if err := dotenv.CheckValue(value); err != nil {
		return invalid("%s", err)
	}
	return nil
}

func checkDelivery(delivery Delivery, rule *ForwardingRule) error {
	switch delivery {
	case HostOnly, Injected:
		if rule != nil {
			return invalid("only a Forwarded Secret has a Forwarding Rule")
		}
		return nil
	case Forwarded:
	default:
		return invalid("delivery is host-only, injected or forwarded")
	}
	if rule == nil {
		return invalid("a Forwarded Secret needs a Forwarding Rule")
	}
	upstream, err := url.Parse(rule.Upstream)
	if err != nil || (upstream.Scheme != "http" && upstream.Scheme != "https") || upstream.Hostname() == "" ||
		upstream.User != nil || upstream.Path != "" || upstream.RawQuery != "" || upstream.Fragment != "" ||
		upstream.String() != rule.Upstream {
		return invalid("a Forwarding Rule's upstream is a scheme, host and optional port, such as https://api.example.com")
	}
	if !headerPattern.MatchString(rule.Header) {
		return invalid("a Forwarding Rule's header is an HTTP header name")
	}
	if strings.Count(rule.Template, valuePlaceholder) != 1 || strings.ContainsAny(rule.Template, "\r\n\x00") {
		return invalid("a Forwarding Rule's template is one line containing %s once", valuePlaceholder)
	}
	return nil
}

// Secrets lists every Secret, the global scope first, without values.
func (s *Store) Secrets(ctx context.Context) ([]Secret, error) {
	rows, err := s.db.QueryContext(ctx, `
		SELECT project, name, delivery, forward_upstream, forward_header, forward_template, updated_at
		FROM secrets ORDER BY project, name`)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	secrets := []Secret{}
	for rows.Next() {
		secret, err := scanSecret(rows.Scan)
		if err != nil {
			return nil, err
		}
		secrets = append(secrets, secret)
	}
	return secrets, rows.Err()
}

// Value returns the Secret stored in exactly this scope, with its value.
func (s *Store) Value(ctx context.Context, project, name string) (Secret, string, error) {
	if err := checkScope(project, name); err != nil {
		return Secret{}, "", err
	}
	return s.read(ctx, `project = ? AND name = ?`, project, name)
}

// Resolve returns the Secret a project sees under name: its own if it has
// one, otherwise the global one.
func (s *Store) Resolve(ctx context.Context, project, name string) (Secret, string, error) {
	if err := checkScope(project, name); err != nil {
		return Secret{}, "", err
	}
	return s.read(ctx, `name = ?2 AND project IN (?1, '') ORDER BY project = '' LIMIT 1`, project, name)
}

// Seen is a Secret a project sees, with its value still encrypted.
type Seen struct {
	Secret
	sealed []byte
	sealer *sealer
}

// Value decrypts the Secret's value.
func (s Seen) Value() (string, error) {
	return s.sealer.open(s.Project, s.Name, s.sealed)
}

// ResolveAll lists every Secret a project sees, sorted by name: each of its
// own, and each global one whose name it does not hold. No value is decrypted
// until it is asked for.
func (s *Store) ResolveAll(ctx context.Context, project string) ([]Seen, error) {
	if err := checkProject(project); err != nil {
		return nil, err
	}
	rows, err := s.db.QueryContext(ctx, `
		SELECT project, name, delivery, forward_upstream, forward_header, forward_template, updated_at, value
		FROM secrets AS seen
		WHERE project = ?1
			OR (project = '' AND NOT EXISTS (SELECT 1 FROM secrets WHERE project = ?1 AND name = seen.name))
		ORDER BY name`, project)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	all := []Seen{}
	for rows.Next() {
		seen := Seen{sealer: s.sealer}
		seen.Secret, err = scanSecret(func(dest ...any) error { return rows.Scan(append(dest, &seen.sealed)...) })
		if err != nil {
			return nil, err
		}
		all = append(all, seen)
	}
	return all, rows.Err()
}

func (s *Store) read(ctx context.Context, where string, project, name string) (Secret, string, error) {
	var sealed []byte
	secret, err := scanSecret(func(dest ...any) error {
		return s.db.QueryRowContext(ctx, `
			SELECT project, name, delivery, forward_upstream, forward_header, forward_template, updated_at, value
			FROM secrets WHERE `+where, project, name).Scan(append(dest, &sealed)...)
	})
	if errors.Is(err, sql.ErrNoRows) {
		return Secret{}, "", ErrNotFound
	}
	if err != nil {
		return Secret{}, "", err
	}
	value, err := s.sealer.open(secret.Project, secret.Name, sealed)
	return secret, value, err
}

func scanSecret(scan func(dest ...any) error) (Secret, error) {
	var (
		secret                   Secret
		upstream, header, format sql.NullString
		updated                  string
	)
	if err := scan(&secret.Project, &secret.Name, &secret.Delivery, &upstream, &header, &format, &updated); err != nil {
		return Secret{}, err
	}
	if upstream.Valid {
		secret.Rule = &ForwardingRule{Upstream: upstream.String, Header: header.String, Template: format.String}
	}
	var err error
	secret.UpdatedAt, err = parseTime(updated)
	return secret, err
}

func ruleColumns(rule *ForwardingRule) (upstream, header, template any) {
	if rule == nil {
		return nil, nil, nil
	}
	return rule.Upstream, rule.Header, rule.Template
}

// Add stores a new Secret. It refuses a name the scope already holds.
func (s *Store) Add(ctx context.Context, secret Secret, value string) error {
	if err := cmp.Or(checkScope(secret.Project, secret.Name), checkValue(value), checkDelivery(secret.Delivery, secret.Rule)); err != nil {
		return err
	}
	upstream, header, template := ruleColumns(secret.Rule)
	result, err := s.db.ExecContext(ctx, `
		INSERT INTO secrets (project, name, delivery, forward_upstream, forward_header, forward_template, value, updated_at)
		VALUES (?, ?, ?, ?, ?, ?, ?, ?) ON CONFLICT DO NOTHING`,
		secret.Project, secret.Name, secret.Delivery, upstream, header, template,
		s.sealer.seal(secret.Project, secret.Name, value), now())
	return affected(result, err, ErrExists)
}

// Edit changes an existing Secret, all of it or nothing. It refuses a new name
// the scope already holds.
func (s *Store) Edit(ctx context.Context, project, name string, edit Edit) error {
	newName, value := name, edit.Value
	if edit.Name != nil {
		newName = *edit.Name
	}
	if err := cmp.Or(checkScope(project, name), checkScope(project, newName), checkDelivery(edit.Delivery, edit.Rule)); err != nil {
		return err
	}
	if value != nil {
		if err := checkValue(*value); err != nil {
			return err
		}
	}
	tx, err := s.db.BeginTx(ctx, nil)
	if err != nil {
		return err
	}
	defer tx.Rollback()
	if newName != name {
		var held []byte
		err := tx.QueryRowContext(ctx, `SELECT value FROM secrets WHERE project = ? AND name = ?`, project, name).Scan(&held)
		if errors.Is(err, sql.ErrNoRows) {
			return ErrNotFound
		}
		if err != nil {
			return err
		}
		var taken bool
		if err := tx.QueryRowContext(ctx, `SELECT EXISTS (SELECT 1 FROM secrets WHERE project = ? AND name = ?)`, project, newName).Scan(&taken); err != nil {
			return err
		}
		if taken {
			return ErrExists
		}
		// A value is sealed to its name, so one that stays is sealed again.
		if value == nil {
			plain, err := s.sealer.open(project, name, held)
			if err != nil {
				return err
			}
			value = &plain
		}
	}
	var sealed any
	if value != nil {
		sealed = s.sealer.seal(project, newName, *value)
	}
	upstream, header, template := ruleColumns(edit.Rule)
	result, err := tx.ExecContext(ctx, `
		UPDATE secrets SET name = ?, delivery = ?, forward_upstream = ?, forward_header = ?, forward_template = ?,
			value = COALESCE(?, value), updated_at = ?
		WHERE project = ? AND name = ?`,
		newName, edit.Delivery, upstream, header, template, sealed, now(), project, name)
	if err := affected(result, err, ErrNotFound); err != nil {
		return err
	}
	return tx.Commit()
}

func (s *Store) Delete(ctx context.Context, project, name string) error {
	if err := checkScope(project, name); err != nil {
		return err
	}
	result, err := s.db.ExecContext(ctx, `DELETE FROM secrets WHERE project = ? AND name = ?`, project, name)
	return affected(result, err, ErrNotFound)
}

// affected returns none when a statement that should touch one row touched
// no row.
func affected(result sql.Result, err, none error) error {
	if err != nil {
		return err
	}
	rows, err := result.RowsAffected()
	if err != nil {
		return err
	}
	if rows == 0 {
		return none
	}
	return nil
}

// Import stores every entry in one scope, all or none. A new name becomes a
// Host-only Secret; an existing one keeps its Delivery and Forwarding Rule and
// takes the new value.
func (s *Store) Import(ctx context.Context, project string, entries []dotenv.Entry) (ImportResult, error) {
	result := ImportResult{Added: []string{}, Updated: []string{}}
	for _, entry := range entries {
		if err := cmp.Or(checkScope(project, entry.Name), checkValue(entry.Value)); err != nil {
			return ImportResult{}, err
		}
	}
	tx, err := s.db.BeginTx(ctx, nil)
	if err != nil {
		return ImportResult{}, err
	}
	defer tx.Rollback()
	for _, entry := range entries {
		sealed, stamp := s.sealer.seal(project, entry.Name, entry.Value), now()
		updated, err := tx.ExecContext(ctx, `UPDATE secrets SET value = ?, updated_at = ? WHERE project = ? AND name = ?`,
			sealed, stamp, project, entry.Name)
		if err != nil {
			return ImportResult{}, err
		}
		if changed, err := updated.RowsAffected(); err != nil {
			return ImportResult{}, err
		} else if changed > 0 {
			result.Updated = append(result.Updated, entry.Name)
			continue
		}
		if _, err := tx.ExecContext(ctx, `INSERT INTO secrets (project, name, delivery, value, updated_at) VALUES (?, ?, ?, ?, ?)`,
			project, entry.Name, HostOnly, sealed, stamp); err != nil {
			return ImportResult{}, err
		}
		result.Added = append(result.Added, entry.Name)
	}
	return result, tx.Commit()
}

// RenameProject moves every Secret of the project from to the name to, which
// must hold none, all or none. A value is sealed to its scope and name, so
// each is sealed again under the new one.
func (s *Store) RenameProject(ctx context.Context, from, to string) error {
	if err := cmp.Or(checkNamedProject(from), checkNamedProject(to)); err != nil {
		return err
	}
	tx, err := s.db.BeginTx(ctx, nil)
	if err != nil {
		return err
	}
	defer tx.Rollback()
	var taken bool
	if err := tx.QueryRowContext(ctx, `SELECT EXISTS (SELECT 1 FROM secrets WHERE project = ?)`, to).Scan(&taken); err != nil {
		return err
	}
	if taken {
		return ErrExists
	}
	rows, err := tx.QueryContext(ctx, `SELECT name, value FROM secrets WHERE project = ?`, from)
	if err != nil {
		return err
	}
	sealed := map[string][]byte{}
	for rows.Next() {
		var name string
		var value []byte
		if err := rows.Scan(&name, &value); err != nil {
			rows.Close()
			return err
		}
		sealed[name] = value
	}
	if err := cmp.Or(rows.Err(), rows.Close()); err != nil {
		return err
	}
	if len(sealed) == 0 {
		return ErrNotFound
	}
	for name, value := range sealed {
		plain, err := s.sealer.open(from, name, value)
		if err != nil {
			return err
		}
		if _, err := tx.ExecContext(ctx, `UPDATE secrets SET project = ?, value = ? WHERE project = ? AND name = ?`,
			to, s.sealer.seal(to, name, plain), from, name); err != nil {
			return err
		}
	}
	return tx.Commit()
}

// DeleteProject deletes every Secret of a project, and with them the project.
func (s *Store) DeleteProject(ctx context.Context, project string) error {
	if err := checkNamedProject(project); err != nil {
		return err
	}
	result, err := s.db.ExecContext(ctx, `DELETE FROM secrets WHERE project = ?`, project)
	return affected(result, err, ErrNotFound)
}
