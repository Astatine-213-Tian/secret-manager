package store

import (
	"bytes"
	"context"
	"database/sql"
	"encoding/hex"
	"errors"
	"os"
	"path/filepath"
	"strings"
	"sync"
	"testing"

	"github.com/Astatine-213-Tian/secret-manager/internal/access"
	"github.com/Astatine-213-Tian/secret-manager/internal/dotenv"
)

var ctx = context.Background()

func newFolder(t *testing.T) string {
	t.Helper()
	dir := filepath.Join(t.TempDir(), "data")
	if err := os.Mkdir(dir, 0o700); err != nil {
		t.Fatal(err)
	}
	return dir
}

func openIn(t *testing.T, dir string) *Store {
	t.Helper()
	st, err := Open(dir)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { st.Close() })
	return st
}

func openNew(t *testing.T) *Store {
	t.Helper()
	return openIn(t, newFolder(t))
}

func add(t *testing.T, st *Store, project, name, value string) {
	t.Helper()
	if err := st.Add(ctx, Secret{Project: project, Name: name, Delivery: HostOnly}, value); err != nil {
		t.Fatalf("add %s/%s: %v", project, name, err)
	}
}

func TestSecretIsAddedViewedEditedAndDeleted(t *testing.T) {
	st := openNew(t)
	rule := &ForwardingRule{Upstream: "https://openrouter.ai", Header: "Authorization", Template: "Bearer {value}"}
	if err := st.Add(ctx, Secret{Project: "task-tracker", Name: "OPENROUTER_API_KEY", Delivery: Forwarded, Rule: rule}, "first"); err != nil {
		t.Fatal(err)
	}

	secret, value, err := st.Value(ctx, "task-tracker", "OPENROUTER_API_KEY")
	if err != nil {
		t.Fatal(err)
	}
	if value != "first" || secret.Delivery != Forwarded || secret.Rule == nil || *secret.Rule != *rule || secret.UpdatedAt.IsZero() {
		t.Fatalf("stored Secret = %+v with value %q", secret, value)
	}

	second := "second"
	if err := st.Edit(ctx, "task-tracker", "OPENROUTER_API_KEY", Edit{Value: &second, Delivery: Injected}); err != nil {
		t.Fatal(err)
	}
	secret, value, _ = st.Value(ctx, "task-tracker", "OPENROUTER_API_KEY")
	if value != "second" || secret.Delivery != Injected || secret.Rule != nil {
		t.Fatalf("after edit: %+v with value %q", secret, value)
	}

	if err := st.Edit(ctx, "task-tracker", "OPENROUTER_API_KEY", Edit{Delivery: HostOnly}); err != nil {
		t.Fatal(err)
	}
	if _, value, _ = st.Value(ctx, "task-tracker", "OPENROUTER_API_KEY"); value != "second" {
		t.Fatalf("an edit without a value changed the value to %q", value)
	}

	if err := st.Delete(ctx, "task-tracker", "OPENROUTER_API_KEY"); err != nil {
		t.Fatal(err)
	}
	if _, _, err := st.Value(ctx, "task-tracker", "OPENROUTER_API_KEY"); !errors.Is(err, ErrNotFound) {
		t.Fatalf("deleted Secret: %v, want ErrNotFound", err)
	}
	if err := st.Delete(ctx, "task-tracker", "OPENROUTER_API_KEY"); !errors.Is(err, ErrNotFound) {
		t.Fatalf("second delete: %v, want ErrNotFound", err)
	}
	if err := st.Edit(ctx, "task-tracker", "OPENROUTER_API_KEY", Edit{Delivery: HostOnly}); !errors.Is(err, ErrNotFound) {
		t.Fatalf("edit of a missing Secret: %v, want ErrNotFound", err)
	}
}

func TestASecretIsRenamedWithTheRestOfAnEditOrNotAtAll(t *testing.T) {
	st := openNew(t)
	add(t, st, "blog", "OLD_NAME", "first")
	add(t, st, "blog", "TAKEN", "other")
	add(t, st, Global, "NEW_NAME", "global")
	newName, second := "NEW_NAME", "second"

	// The global scope's NEW_NAME is another scope's, and no obstacle.
	if err := st.Edit(ctx, "blog", "OLD_NAME", Edit{Name: &newName, Delivery: Injected}); err != nil {
		t.Fatal(err)
	}
	if secret, value, err := st.Value(ctx, "blog", "NEW_NAME"); err != nil || value != "first" || secret.Delivery != Injected {
		t.Fatalf("renamed Secret = %+v with value %q, %v", secret, value, err)
	}
	if _, _, err := st.Value(ctx, "blog", "OLD_NAME"); !errors.Is(err, ErrNotFound) {
		t.Fatalf("the old name: %v, want ErrNotFound", err)
	}
	if _, value, _ := st.Value(ctx, Global, "NEW_NAME"); value != "global" {
		t.Fatalf("the global namesake holds %q", value)
	}

	for name, tc := range map[string]struct {
		from, to string
		want     error
	}{
		"a taken name":     {"NEW_NAME", "TAKEN", ErrExists},
		"no name":          {"NEW_NAME", "", ErrInvalid},
		"a malformed name": {"NEW_NAME", "new-name", ErrInvalid},
		"a missing Secret": {"ABSENT", "TAKEN", ErrNotFound},
	} {
		if err := st.Edit(ctx, "blog", tc.from, Edit{Name: &tc.to, Value: &second, Delivery: HostOnly}); !errors.Is(err, tc.want) {
			t.Errorf("%s: %v, want %v", name, err, tc.want)
		}
	}
	if secret, value, err := st.Value(ctx, "blog", "NEW_NAME"); err != nil || value != "first" || secret.Delivery != Injected {
		t.Fatalf("after refused edits = %+v with value %q, %v", secret, value, err)
	}
	if _, value, _ := st.Value(ctx, "blog", "TAKEN"); value != "other" {
		t.Fatalf("the Secret whose name was asked for holds %q", value)
	}

	// Its own name again, and a name and a value together.
	if err := st.Edit(ctx, "blog", "NEW_NAME", Edit{Name: &newName, Delivery: HostOnly}); err != nil {
		t.Fatal(err)
	}
	last := "LAST_NAME"
	if err := st.Edit(ctx, "blog", "NEW_NAME", Edit{Name: &last, Value: &second, Delivery: HostOnly}); err != nil {
		t.Fatal(err)
	}
	if _, value, err := st.Value(ctx, "blog", "LAST_NAME"); err != nil || value != "second" {
		t.Fatalf("renamed with a new value: %q, %v", value, err)
	}
}

func TestProjectSecretWinsOverGlobal(t *testing.T) {
	st := openNew(t)
	add(t, st, Global, "TMDB_API_TOKEN", "global-value")
	add(t, st, "blog", "TMDB_API_TOKEN", "project-value")
	add(t, st, Global, "ONLY_GLOBAL", "shared")

	for _, tc := range []struct{ project, name, want string }{
		{"blog", "TMDB_API_TOKEN", "project-value"},
		{"gallery", "TMDB_API_TOKEN", "global-value"},
		{"blog", "ONLY_GLOBAL", "shared"},
		{Global, "TMDB_API_TOKEN", "global-value"},
	} {
		secret, value, err := st.Resolve(ctx, tc.project, tc.name)
		if err != nil {
			t.Fatalf("resolve %s for %q: %v", tc.name, tc.project, err)
		}
		if value != tc.want {
			t.Errorf("resolve %s for %q = %q (from scope %q), want %q", tc.name, tc.project, value, secret.Project, tc.want)
		}
	}
	if _, _, err := st.Resolve(ctx, "blog", "ABSENT"); !errors.Is(err, ErrNotFound) {
		t.Fatalf("resolve of an absent name: %v, want ErrNotFound", err)
	}
	if _, _, err := st.Value(ctx, "gallery", "TMDB_API_TOKEN"); !errors.Is(err, ErrNotFound) {
		t.Fatalf("Value read another scope: %v, want ErrNotFound", err)
	}
}

func TestAProjectSeesItsOwnSecretsAndTheGlobalOnesItDoesNotHold(t *testing.T) {
	st := openNew(t)
	add(t, st, Global, "TMDB_API_TOKEN", "global-value")
	add(t, st, "blog", "TMDB_API_TOKEN", "project-value")
	add(t, st, Global, "ONLY_GLOBAL", "shared")
	add(t, st, "blog", "A_PROJECT_KEY", "own")
	add(t, st, "gallery", "GALLERY_API_KEY", "another-project")

	for project, want := range map[string]string{
		"blog":       "blog/A_PROJECT_KEY=own /ONLY_GLOBAL=shared blog/TMDB_API_TOKEN=project-value",
		"no-secrets": "/ONLY_GLOBAL=shared /TMDB_API_TOKEN=global-value",
		Global:       "/ONLY_GLOBAL=shared /TMDB_API_TOKEN=global-value",
	} {
		seen, err := st.ResolveAll(ctx, project)
		if err != nil {
			t.Fatalf("resolve all for %q: %v", project, err)
		}
		var got []string
		for _, secret := range seen {
			value, err := secret.Value()
			if err != nil {
				t.Fatalf("value of %s for %q: %v", secret.Name, project, err)
			}
			got = append(got, secret.Project+"/"+secret.Name+"="+value)
		}
		if strings.Join(got, " ") != want {
			t.Errorf("project %q sees %v, want %s", project, got, want)
		}
	}
	if _, err := st.ResolveAll(ctx, "Not_A_Project"); !errors.Is(err, ErrInvalid) {
		t.Fatalf("resolve all for an invalid project: %v, want ErrInvalid", err)
	}
	if seen, err := openNew(t).ResolveAll(ctx, "blog"); err != nil || seen == nil || len(seen) != 0 {
		t.Fatalf("an empty store: %v, %v, want an empty list", seen, err)
	}
}

func TestAProjectIsRenamedWithEverySecretItHolds(t *testing.T) {
	st := openNew(t)
	rule := &ForwardingRule{Upstream: "https://openrouter.ai", Header: "Authorization", Template: "Bearer {value}"}
	if err := st.Add(ctx, Secret{Project: "blog-draft", Name: "OPENROUTER_API_KEY", Delivery: Forwarded, Rule: rule}, "forwarded-value"); err != nil {
		t.Fatal(err)
	}
	add(t, st, "blog-draft", "BLOG_TOKEN", "token-value")
	add(t, st, "gallery", "BLOG_TOKEN", "other-project")
	add(t, st, Global, "BLOG_TOKEN", "global-value")

	if err := st.RenameProject(ctx, "blog-draft", "gallery"); !errors.Is(err, ErrExists) {
		t.Fatalf("rename onto a project that holds Secrets: %v, want ErrExists", err)
	}
	if err := st.RenameProject(ctx, "absent", "blog"); !errors.Is(err, ErrNotFound) {
		t.Fatalf("rename of a project without Secrets: %v, want ErrNotFound", err)
	}
	for _, pair := range [][2]string{{"blog-draft", Global}, {Global, "blog"}, {"blog-draft", "The Blog"}} {
		if err := st.RenameProject(ctx, pair[0], pair[1]); !errors.Is(err, ErrInvalid) {
			t.Fatalf("rename %q to %q: %v, want ErrInvalid", pair[0], pair[1], err)
		}
	}
	if _, value, err := st.Value(ctx, "blog-draft", "BLOG_TOKEN"); err != nil || value != "token-value" {
		t.Fatalf("a refused rename changed the project: %q, %v", value, err)
	}

	if err := st.RenameProject(ctx, "blog-draft", "blog"); err != nil {
		t.Fatal(err)
	}
	secret, value, err := st.Value(ctx, "blog", "OPENROUTER_API_KEY")
	if err != nil || value != "forwarded-value" || secret.Delivery != Forwarded || secret.Rule == nil || *secret.Rule != *rule {
		t.Fatalf("after the rename: %+v with value %q, %v", secret, value, err)
	}
	if _, value, err := st.Value(ctx, "blog", "BLOG_TOKEN"); err != nil || value != "token-value" {
		t.Fatalf("after the rename: %q, %v", value, err)
	}
	if _, _, err := st.Value(ctx, "blog-draft", "BLOG_TOKEN"); !errors.Is(err, ErrNotFound) {
		t.Fatalf("the old name still holds a Secret: %v", err)
	}
	for project, want := range map[string]string{"gallery": "other-project", Global: "global-value"} {
		if _, value, err := st.Value(ctx, project, "BLOG_TOKEN"); err != nil || value != want {
			t.Fatalf("the rename touched scope %q: %q, %v", project, value, err)
		}
	}
}

func TestAProjectIsDeletedWithEverySecretItHolds(t *testing.T) {
	st := openNew(t)
	add(t, st, "blog-draft", "BLOG_TOKEN", "token-value")
	add(t, st, "blog-draft", "BLOG_ADMIN_KEY", "admin-value")
	add(t, st, "blog", "BLOG_TOKEN", "other-project")
	add(t, st, Global, "BLOG_TOKEN", "global-value")

	if err := st.DeleteProject(ctx, Global); !errors.Is(err, ErrInvalid) {
		t.Fatalf("delete of the global scope: %v, want ErrInvalid", err)
	}
	if err := st.DeleteProject(ctx, "blog-draft"); err != nil {
		t.Fatal(err)
	}
	if err := st.DeleteProject(ctx, "blog-draft"); !errors.Is(err, ErrNotFound) {
		t.Fatalf("second delete: %v, want ErrNotFound", err)
	}
	secrets, err := st.Secrets(ctx)
	if err != nil {
		t.Fatal(err)
	}
	if len(secrets) != 2 || secrets[0].Project != Global || secrets[1].Project != "blog" {
		t.Fatalf("after the delete: %+v", secrets)
	}
}

func TestSecretsListsEveryScopeGlobalFirst(t *testing.T) {
	st := openNew(t)
	add(t, st, "blog", "B", "1")
	add(t, st, Global, "Z", "2")
	add(t, st, "blog", "A", "3")
	secrets, err := st.Secrets(ctx)
	if err != nil {
		t.Fatal(err)
	}
	var got []string
	for _, secret := range secrets {
		got = append(got, secret.Project+"/"+secret.Name)
	}
	if want := "/Z blog/A blog/B"; strings.Join(got, " ") != want {
		t.Fatalf("listed %v, want %s", got, want)
	}
}

func TestAddRefusesANameTheScopeAlreadyHolds(t *testing.T) {
	st := openNew(t)
	add(t, st, "blog", "TOKEN", "kept")
	err := st.Add(ctx, Secret{Project: "blog", Name: "TOKEN", Delivery: HostOnly}, "replacement")
	if !errors.Is(err, ErrExists) {
		t.Fatalf("second add: %v, want ErrExists", err)
	}
	if _, value, _ := st.Value(ctx, "blog", "TOKEN"); value != "kept" {
		t.Fatalf("refused add changed the value to %q", value)
	}
	add(t, st, Global, "TOKEN", "the same name in another scope is a different Secret")
}

func TestInvalidInputIsRefusedWithoutRepeatingTheValue(t *testing.T) {
	st := openNew(t)
	const value = "sk-live-do-not-echo"
	forwarded := func(rule *ForwardingRule) Secret {
		return Secret{Name: "KEY", Delivery: Forwarded, Rule: rule}
	}
	for name, secret := range map[string]Secret{
		"lower-case name":        {Name: "key", Delivery: HostOnly},
		"empty name":             {Delivery: HostOnly},
		"upper-case project":     {Project: "Blog", Name: "KEY", Delivery: HostOnly},
		"project with a slash":   {Project: "a/b", Name: "KEY", Delivery: HostOnly},
		"unknown delivery":       {Name: "KEY", Delivery: "proxied"},
		"forwarded without rule": {Name: "KEY", Delivery: Forwarded},
		"rule without forwarded": {Name: "KEY", Delivery: Injected, Rule: &ForwardingRule{Upstream: "https://a.example", Header: "X", Template: "{value}"}},
		"upstream with a path":   forwarded(&ForwardingRule{Upstream: "https://a.example/v1", Header: "X", Template: "{value}"}),
		"upstream with a login":  forwarded(&ForwardingRule{Upstream: "https://u:p@a.example", Header: "X", Template: "{value}"}),
		"upstream without host":  forwarded(&ForwardingRule{Upstream: "https://", Header: "X", Template: "{value}"}),
		"upstream not http":      forwarded(&ForwardingRule{Upstream: "ftp://a.example", Header: "X", Template: "{value}"}),
		"header with a space":    forwarded(&ForwardingRule{Upstream: "https://a.example", Header: "X Key", Template: "{value}"}),
		"template without value": forwarded(&ForwardingRule{Upstream: "https://a.example", Header: "X", Template: "Bearer"}),
		"template of two lines":  forwarded(&ForwardingRule{Upstream: "https://a.example", Header: "X", Template: "{value}\r\nX-Other: 1"}),
	} {
		t.Run(name, func(t *testing.T) {
			err := st.Add(ctx, secret, value)
			if !errors.Is(err, ErrInvalid) {
				t.Fatalf("add: %v, want ErrInvalid", err)
			}
			if strings.Contains(err.Error(), value) {
				t.Fatalf("refusal repeats the value: %v", err)
			}
		})
	}
	for name, bad := range map[string]string{"empty": "", "two lines": "a\nb"} {
		if err := st.Add(ctx, Secret{Name: "KEY", Delivery: HostOnly}, bad); !errors.Is(err, ErrInvalid) {
			t.Errorf("%s value: %v, want ErrInvalid", name, err)
		}
	}
	if secrets, _ := st.Secrets(ctx); len(secrets) != 0 {
		t.Fatalf("refused input was stored: %+v", secrets)
	}
}

func TestImportAddsHostOnlySecretsAndKeepsDeliveryOfExistingOnes(t *testing.T) {
	st := openNew(t)
	if err := st.Add(ctx, Secret{Project: "blog", Name: "BLOG_TOKEN", Delivery: Injected}, "old"); err != nil {
		t.Fatal(err)
	}
	result, err := st.Import(ctx, "blog", []dotenv.Entry{{Name: "BLOG_TOKEN", Value: "new"}, {Name: "BLOG_ADMIN_KEY", Value: "fresh"}})
	if err != nil {
		t.Fatal(err)
	}
	if strings.Join(result.Added, ",") != "BLOG_ADMIN_KEY" || strings.Join(result.Updated, ",") != "BLOG_TOKEN" {
		t.Fatalf("import result = %+v", result)
	}
	existing, value, _ := st.Value(ctx, "blog", "BLOG_TOKEN")
	if value != "new" || existing.Delivery != Injected {
		t.Fatalf("existing Secret after import: %+v with value %q", existing, value)
	}
	created, value, _ := st.Value(ctx, "blog", "BLOG_ADMIN_KEY")
	if value != "fresh" || created.Delivery != HostOnly {
		t.Fatalf("imported Secret: %+v with value %q", created, value)
	}
}

func TestImportStoresAllEntriesOrNone(t *testing.T) {
	st := openNew(t)
	_, err := st.Import(ctx, Global, []dotenv.Entry{{Name: "GOOD", Value: "one"}, {Name: "bad", Value: "two"}})
	if !errors.Is(err, ErrInvalid) {
		t.Fatalf("import: %v, want ErrInvalid", err)
	}
	if secrets, _ := st.Secrets(ctx); len(secrets) != 0 {
		t.Fatalf("a refused import stored %+v", secrets)
	}
}

func TestValuesAreEncryptedAtRestAndSurviveReopening(t *testing.T) {
	dir := newFolder(t)
	const value = "plain-text-marker-4f9a"
	st := openIn(t, dir)
	add(t, st, "blog", "TOKEN", value)
	if err := st.Close(); err != nil {
		t.Fatal(err)
	}

	database, err := os.ReadFile(filepath.Join(dir, databaseFile))
	if err != nil {
		t.Fatal(err)
	}
	if bytes.Contains(database, []byte(value)) {
		t.Fatal("the database file holds the value in plain text")
	}
	for _, file := range []string{databaseFile, keyFile} {
		info, err := os.Stat(filepath.Join(dir, file))
		if err != nil {
			t.Fatal(err)
		}
		if info.Mode().Perm() != 0o600 {
			t.Errorf("%s has mode %04o, want 0600", file, info.Mode().Perm())
		}
	}

	if _, got, err := openIn(t, dir).Value(ctx, "blog", "TOKEN"); err != nil || got != value {
		t.Fatalf("after reopening: %q, %v", got, err)
	}
}

func TestDatabaseIsUselessWithoutItsKeyFile(t *testing.T) {
	dir := newFolder(t)
	st := openIn(t, dir)
	add(t, st, Global, "TOKEN", "value")
	st.Close()
	keyPath := filepath.Join(dir, keyFile)
	original, err := os.ReadFile(keyPath)
	if err != nil {
		t.Fatal(err)
	}

	if err := os.Remove(keyPath); err != nil {
		t.Fatal(err)
	}
	if _, err := Open(dir); !errors.Is(err, ErrKeyMissing) {
		t.Fatalf("open without the key file: %v, want ErrKeyMissing", err)
	}
	if _, err := os.Stat(keyPath); !errors.Is(err, os.ErrNotExist) {
		t.Fatal("a new key was created beside a database it cannot read")
	}

	if err := os.WriteFile(keyPath, []byte(strings.Repeat("ab", dataKeyBytes)+"\n"), 0o600); err != nil {
		t.Fatal(err)
	}
	if _, err := Open(dir); err == nil || !strings.Contains(err.Error(), "does not belong") {
		t.Fatalf("open with another key: %v, want a refusal", err)
	}

	if err := os.WriteFile(keyPath, original, 0o600); err != nil {
		t.Fatal(err)
	}
	if _, value, err := openIn(t, dir).Value(ctx, Global, "TOKEN"); err != nil || value != "value" {
		t.Fatalf("with the key restored: %q, %v", value, err)
	}
}

func TestValueCopiedOverAnotherSecretDoesNotDecrypt(t *testing.T) {
	st := openNew(t)
	add(t, st, Global, "FIRST", "one")
	add(t, st, Global, "SECOND", "two")
	if _, err := st.db.ExecContext(ctx, `UPDATE secrets SET value = (SELECT value FROM secrets WHERE name = 'FIRST') WHERE name = 'SECOND'`); err != nil {
		t.Fatal(err)
	}
	if _, value, err := st.Value(ctx, Global, "SECOND"); err == nil {
		t.Fatalf("a value moved between Secrets decrypted to %q", value)
	}
}

func TestOpenRefusesFilesOpenToOtherAccounts(t *testing.T) {
	t.Run("folder", func(t *testing.T) {
		dir := newFolder(t)
		if err := os.Chmod(dir, 0o750); err != nil {
			t.Fatal(err)
		}
		if _, err := Open(dir); err == nil {
			t.Fatal("opened a data folder its group can read")
		}
	})
	for _, file := range []string{databaseFile, keyFile} {
		t.Run(file, func(t *testing.T) {
			dir := newFolder(t)
			st := openIn(t, dir)
			add(t, st, Global, "TOKEN", "value")
			st.Close()
			if err := os.Chmod(filepath.Join(dir, file), 0o644); err != nil {
				t.Fatal(err)
			}
			if _, err := Open(dir); err == nil {
				t.Fatalf("opened a store whose %s others can read", file)
			}
		})
	}
	t.Run("missing folder", func(t *testing.T) {
		if _, err := Open(filepath.Join(t.TempDir(), "absent")); err == nil {
			t.Fatal("opened a data folder that does not exist")
		}
	})
}

func TestDevicesAreEnrolledListedAndRemoved(t *testing.T) {
	st := openNew(t)
	first := strings.Repeat("a1", 32)
	second := strings.Repeat("b2", 32)
	if err := st.Enrol(ctx, Device{Fingerprint: first, Name: "Studio Mac", Role: access.Manage, ApprovedBy: ApprovedByRoot}); err != nil {
		t.Fatal(err)
	}
	if err := st.Enrol(ctx, Device{Fingerprint: second, Name: "Laptop", Role: access.Run, ApprovedBy: first}); err != nil {
		t.Fatal(err)
	}
	if err := st.Enrol(ctx, Device{Fingerprint: first, Name: "Again", Role: access.Manage, ApprovedBy: ApprovedByRoot}); !errors.Is(err, ErrExists) {
		t.Fatalf("second enrolment of a fingerprint: %v, want ErrExists", err)
	}

	devices, err := st.Devices(ctx)
	if err != nil {
		t.Fatal(err)
	}
	if len(devices) != 2 || devices[0].Name != "Studio Mac" || devices[0].Role != access.Manage || devices[1].Role != access.Run || devices[1].ApprovedBy != first || devices[0].EnrolledAt.IsZero() {
		t.Fatalf("devices = %+v", devices)
	}

	if err := st.RenameDevice(ctx, second, "Kitchen Mac"); err != nil {
		t.Fatal(err)
	}
	renamed := devices[1]
	renamed.Name = "Kitchen Mac"
	if got, err := st.Device(ctx, second); err != nil || got != renamed {
		t.Fatalf("renamed device = %+v, %v, want %+v", got, err, renamed)
	}
	if got, err := st.Device(ctx, first); err != nil || got != devices[0] {
		t.Fatalf("other device = %+v, %v, want %+v", got, err, devices[0])
	}
	if err := st.RenameDevice(ctx, strings.Repeat("c3", 32), "Nobody"); !errors.Is(err, ErrNotFound) {
		t.Fatalf("renaming an unknown device: %v, want ErrNotFound", err)
	}
	for _, name := range []string{"", " Mac ", "a\nb", strings.Repeat("a", 65)} {
		if err := st.RenameDevice(ctx, second, name); !errors.Is(err, ErrInvalid) {
			t.Errorf("renaming to %q: %v, want ErrInvalid", name, err)
		}
	}

	if err := st.RemoveDevice(ctx, first); err != nil {
		t.Fatal(err)
	}
	if _, enrolled, err := st.Role(ctx, first); err != nil || enrolled {
		t.Fatalf("removed device still enrolled: %v, %v", enrolled, err)
	}
	if role, enrolled, err := st.Role(ctx, second); err != nil || !enrolled || role != access.Run {
		t.Fatalf("other device lost its enrolment: %v, %v", enrolled, err)
	}
	if err := st.RemoveDevice(ctx, first); !errors.Is(err, ErrNotFound) {
		t.Fatalf("second removal: %v, want ErrNotFound", err)
	}

	for name, device := range map[string]Device{
		"short fingerprint":  {Fingerprint: "abc", Name: "Mac", Role: access.Manage, ApprovedBy: ApprovedByRoot},
		"upper-case":         {Fingerprint: strings.Repeat("A1", 32), Name: "Mac", Role: access.Manage, ApprovedBy: ApprovedByRoot},
		"no role":            {Fingerprint: strings.Repeat("c3", 32), Name: "Mac", ApprovedBy: ApprovedByRoot},
		"unknown role":       {Fingerprint: strings.Repeat("c3", 32), Name: "Mac", Role: "admin", ApprovedBy: ApprovedByRoot},
		"empty name":         {Fingerprint: strings.Repeat("c3", 32), Role: access.Manage, ApprovedBy: ApprovedByRoot},
		"name of two lines":  {Fingerprint: strings.Repeat("c3", 32), Name: "a\nb", Role: access.Manage, ApprovedBy: ApprovedByRoot},
		"unknown approver":   {Fingerprint: strings.Repeat("c3", 32), Name: "Mac", Role: access.Manage, ApprovedBy: "someone"},
		"name padded around": {Fingerprint: strings.Repeat("c3", 32), Name: " Mac ", Role: access.Manage, ApprovedBy: ApprovedByRoot},
	} {
		if err := st.Enrol(ctx, device); !errors.Is(err, ErrInvalid) {
			t.Errorf("%s: %v, want ErrInvalid", name, err)
		}
	}
}

func TestADeviceEnrolledBeforeRolesKeepsFullAccess(t *testing.T) {
	dir := newFolder(t)
	openIn(t, dir).Close()
	db, err := sql.Open("sqlite", "file:"+filepath.Join(dir, databaseFile))
	if err != nil {
		t.Fatal(err)
	}
	fingerprint := strings.Repeat("a1", 32)
	if _, err := db.Exec(`
		DROP TABLE devices;
		CREATE TABLE devices (
			fingerprint TEXT PRIMARY KEY, name TEXT NOT NULL, approved_by TEXT NOT NULL, enrolled_at TEXT NOT NULL
		) STRICT, WITHOUT ROWID;
		INSERT INTO devices VALUES (?, 'Studio Mac', 'root', '2026-12-14T06:00:00Z');
		PRAGMA user_version = 1`, fingerprint); err != nil {
		t.Fatal(err)
	}
	db.Close()

	device, err := openIn(t, dir).Device(ctx, fingerprint)
	if err != nil || device.Role != access.Manage || device.Name != "Studio Mac" || device.EnrolledAt.IsZero() {
		t.Fatalf("after the migration: %+v, %v", device, err)
	}
}

func TestAPlaceholderIsGoodForOneSecretWhileItsDeviceIsEnrolledToRun(t *testing.T) {
	st := openNew(t)
	runner, reader := strings.Repeat("a1", 32), strings.Repeat("b2", 32)
	for fingerprint, role := range map[string]access.Role{runner: access.Run, reader: access.Read} {
		if err := st.Enrol(ctx, Device{Fingerprint: fingerprint, Name: "Mac", Role: role, ApprovedBy: ApprovedByRoot}); err != nil {
			t.Fatal(err)
		}
	}
	hand := func(fingerprint string) string {
		t.Helper()
		handed, err := st.Placeholder(ctx, fingerprint, "demo", "API_KEY")
		if err != nil {
			t.Fatal(err)
		}
		return handed
	}
	handed := hand(runner)
	if raw, err := hex.DecodeString(handed); err != nil || len(raw) != 32 {
		t.Fatalf("placeholder = %q, want 64 hexadecimal characters", handed)
	}
	known := func(project, name string, presented ...string) bool {
		t.Helper()
		fingerprint, known, err := st.PlaceholderDevice(ctx, project, name, presented)
		if err != nil || known != (fingerprint == runner) {
			t.Fatalf("PlaceholderDevice = %q, %v, %v", fingerprint, known, err)
		}
		return known
	}
	if !known("demo", "API_KEY", strings.Repeat("0", 64), handed) {
		t.Error("the Placeholder is not recognised")
	}
	for name, got := range map[string]bool{
		"for another Secret":          known("demo", "OTHER_KEY", handed),
		"for another project":         known("other", "API_KEY", handed),
		"of a device that only reads": known("demo", "API_KEY", hand(reader)),
		"of zeros":                    known("demo", "API_KEY", strings.Repeat("0", 64)),
		"that is none":                known("demo", "API_KEY"),
	} {
		if got {
			t.Errorf("a Placeholder %s is accepted", name)
		}
	}
	if err := st.RemoveDevice(ctx, runner); err != nil {
		t.Fatal(err)
	}
	if known("demo", "API_KEY", handed) {
		t.Error("the Placeholder outlives its device")
	}
	if err := st.Enrol(ctx, Device{Fingerprint: runner, Name: "Mac", Role: access.Run, ApprovedBy: ApprovedByRoot}); err != nil {
		t.Fatal(err)
	}
	// Enrolment times are whole seconds, and a person takes longer than one.
	if _, err := st.db.Exec(`UPDATE devices SET enrolled_at = '2099-01-01T00:00:00Z' WHERE fingerprint = ?`, runner); err != nil {
		t.Fatal(err)
	}
	if known("demo", "API_KEY", handed) || !known("demo", "API_KEY", hand(runner)) {
		t.Error("approving the device again revived its old Placeholder, or gave it none")
	}
}

func TestStoresOpenedTogetherOnAnEmptyFolderShareOneKey(t *testing.T) {
	dir := newFolder(t)
	stores := make([]*Store, 8)
	failures := make([]error, len(stores))
	var opening sync.WaitGroup
	for i := range stores {
		opening.Go(func() { stores[i], failures[i] = Open(dir) })
	}
	opening.Wait()
	for i, err := range failures {
		if err != nil {
			t.Fatalf("opener %d: %v", i, err)
		}
		t.Cleanup(func() { stores[i].Close() })
	}
	add(t, stores[0], Global, "TMDB_API_TOKEN", "made-up-token")
	for i, st := range stores {
		if _, value, err := st.Value(ctx, Global, "TMDB_API_TOKEN"); err != nil || value != "made-up-token" {
			t.Fatalf("opener %d reads %q, %v", i, value, err)
		}
	}
}
