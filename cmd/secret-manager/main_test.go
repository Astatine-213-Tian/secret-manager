package main

import (
	"bytes"
	"context"
	"io"
	"os"
	"path/filepath"
	"strings"
	"testing"

	"github.com/Astatine-213-Tian/secret-manager/internal/access"
	"github.com/Astatine-213-Tian/secret-manager/internal/store"
)

var (
	root   = access.Caller{Kind: access.Root}
	anyone = access.Caller{}
)

// newData returns a data folder holding a global and a project Secret.
func newData(t *testing.T) string {
	t.Helper()
	dir := filepath.Join(t.TempDir(), "data")
	if err := os.Mkdir(dir, 0o700); err != nil {
		t.Fatal(err)
	}
	st, err := store.Open(dir)
	if err != nil {
		t.Fatal(err)
	}
	defer st.Close()
	for _, secret := range []struct{ project, name, value string }{
		{store.Global, "TMDB_API_TOKEN", "global-token"},
		{store.Global, "BLOG_TOKEN", "global-blog"},
		{"blog", "BLOG_TOKEN", "project-blog"},
	} {
		if err := st.Add(context.Background(), store.Secret{Project: secret.project, Name: secret.name, Delivery: store.HostOnly}, secret.value); err != nil {
			t.Fatal(err)
		}
	}
	return dir
}

func invoke(caller access.Caller, args ...string) (status int, stdout, stderr string) {
	var out, errs bytes.Buffer
	status = run(args, &out, &errs, func(string) (access.Caller, error) { return caller, nil }, serve)
	return status, out.String(), errs.String()
}

func TestServeForwardsOverPlainHTTPOnlyToTheHostsItIsGiven(t *testing.T) {
	var asked serveOptions
	capture := func(options serveOptions, _ io.Writer) error {
		asked = options
		return nil
	}
	if status := run([]string{"serve", "-hosts", "vault,127.0.0.1"}, io.Discard, io.Discard, nil, capture); status != 0 {
		t.Fatalf("serve = %d", status)
	}
	if len(asked.localUpstreams) != 0 || len(asked.hosts) != 2 || asked.listen != "127.0.0.1:8080" {
		t.Fatalf("with no -local-upstreams, serve was asked for %+v", asked)
	}
	run([]string{"serve", "-hosts", "vault", "-local-upstreams", "task-tracker-api, ,blog"}, io.Discard, io.Discard, nil, capture)
	if strings.Join(asked.localUpstreams, "|") != "task-tracker-api|blog" {
		t.Fatalf("-local-upstreams gave %q", asked.localUpstreams)
	}
}

func TestEnrolRecordsADeviceForRootOnly(t *testing.T) {
	dir := newData(t)
	fingerprint := access.Fingerprint([]byte("a device credential"))

	if status, _, stderr := invoke(anyone, "enrol", "-data", dir, fingerprint, "Studio Mac"); status != 1 || !strings.Contains(stderr, "refused") {
		t.Fatalf("enrol without root = %d %q", status, stderr)
	}
	if status, stdout, stderr := invoke(root, "enrol", "-data", dir, strings.ToUpper(fingerprint), "Studio Mac"); status != 0 || !strings.Contains(stdout, "Enrolled") {
		t.Fatalf("enrol = %d %q %q", status, stdout, stderr)
	}
	if status, stdout, _ := invoke(root, "enrol", "-data", dir, fingerprint, "Another name"); status != 0 || !strings.Contains(stdout, `Already enrolled as "Studio Mac"`) {
		t.Fatalf("second enrol = %d %q", status, stdout)
	}
	if status, _, stderr := invoke(root, "enrol", "-data", dir, "abc", "Studio Mac"); status != 1 || !strings.Contains(stderr, "64 hexadecimal") {
		t.Fatalf("enrol with a malformed fingerprint = %d %q", status, stderr)
	}

	st, err := store.Open(dir)
	if err != nil {
		t.Fatal(err)
	}
	defer st.Close()
	devices, err := st.Devices(context.Background())
	if err != nil || len(devices) != 1 || devices[0].Fingerprint != fingerprint || devices[0].Role != access.Manage || devices[0].ApprovedBy != store.ApprovedByRoot {
		t.Fatalf("devices = %+v, %v", devices, err)
	}
}

func TestEnrolIsTheWayBackInForADeviceApprovedForLess(t *testing.T) {
	dir := newData(t)
	fingerprint := access.Fingerprint([]byte("a device credential"))
	st, err := store.Open(dir)
	if err != nil {
		t.Fatal(err)
	}
	defer st.Close()
	if err := st.Enrol(context.Background(), store.Device{Fingerprint: fingerprint, Name: "Second Mac", Role: access.Run, ApprovedBy: store.ApprovedByRoot}); err != nil {
		t.Fatal(err)
	}
	status, stdout, stderr := invoke(root, "enrol", "-data", dir, fingerprint, "Second Mac")
	if role, _, err := st.Role(context.Background(), fingerprint); status != 0 || err != nil || role != access.Manage || !strings.Contains(stdout, "was enrolled as Run only") {
		t.Fatalf("enrol = %d %q %q and left role %q, %v", status, stdout, stderr, role, err)
	}
}

func TestEnrolReachesAServiceThatIsAlreadyRunning(t *testing.T) {
	dir := newData(t)
	service, err := store.Open(dir)
	if err != nil {
		t.Fatal(err)
	}
	defer service.Close()
	fingerprint := access.Fingerprint([]byte("a device credential"))
	if status, _, stderr := invoke(root, "enrol", "-data", dir, fingerprint, "Studio Mac"); status != 0 {
		t.Fatalf("enrol beside an open store = %d %q", status, stderr)
	}
	if _, enrolled, err := service.Role(context.Background(), fingerprint); err != nil || !enrolled {
		t.Fatalf("the open store does not see the device: %v, %v", enrolled, err)
	}
}

func TestUsageErrors(t *testing.T) {
	for name, args := range map[string][]string{
		"no command":           {},
		"unknown command":      {"print"},
		"enrol without a name": {"enrol", strings.Repeat("ab", 32)},
		"serve with arguments": {"serve", "-hosts", "vault", "extra"},
	} {
		if status, stdout, _ := invoke(root, args...); status != 2 || stdout != "" {
			t.Errorf("%s = %d %q, want status 2 and no output", name, status, stdout)
		}
	}
	if status, _, stderr := invoke(root, "serve", "-data", t.TempDir()); status != 1 || !strings.Contains(stderr, "-hosts") {
		t.Errorf("serve without -hosts = %d %q", status, stderr)
	}
}

func TestALocalCommandsCallerIsJudgedByWhoOwnsTheDataFolder(t *testing.T) {
	dir := newData(t)
	if caller, err := localCaller(dir); err != nil || caller.Kind != access.Root {
		t.Fatalf("the data folder's owner = %s, %v", caller.Kind, err)
	}
	if _, err := localCaller(filepath.Join(dir, "missing")); err == nil {
		t.Fatal("a missing data folder named a caller")
	}
}
