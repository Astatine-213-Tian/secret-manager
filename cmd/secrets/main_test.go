package main

import (
	"bytes"
	"context"
	"errors"
	"flag"
	"fmt"
	"io"
	"log/slog"
	"net"
	"net/http"
	"net/http/httptest"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"strings"
	"sync"
	"testing"

	"github.com/Astatine-213-Tian/secret-manager/internal/access"
	"github.com/Astatine-213-Tian/secret-manager/internal/api"
	"github.com/Astatine-213-Tian/secret-manager/internal/client"
	"github.com/Astatine-213-Tian/secret-manager/internal/forward"
	"github.com/Astatine-213-Tian/secret-manager/internal/store"
)

const (
	// asCLI makes this test binary behave as the secrets CLI, so a test runs
	// the real command, exec included.
	asCLI = "SECRETS_TEST_AS_CLI"
	// probeCommand makes it the command `secrets run` starts.
	probeCommand = "probe-the-run-environment"

	forwardedValue = "forwarded-value-marker-4e1c"
	injectedValue  = "injected-value-marker-a905"
	hostOnlyValue  = "host-only-value-marker-6d22"
)

func TestMain(m *testing.M) {
	if len(os.Args) > 1 && os.Args[1] == probeCommand {
		os.Exit(probe(os.Args[2:]))
	}
	if os.Getenv(asCLI) != "" {
		main()
	}
	os.Exit(m.Run())
}

// probe is the command under `secrets run`. It records the environment it
// was given, makes one request the way a consumer of a Forwarded Secret
// does, and exits as told.
func probe(args []string) int {
	flags := flag.NewFlagSet(probeCommand, flag.ContinueOnError)
	environment := flags.String("environment", "", "file to write the environment to")
	addressVariable := flags.String("address", "", "variable holding the service address")
	keyVariable := flags.String("key", "", "variable holding the key")
	path := flags.String("path", "", "path and query to request")
	status := flags.Int("exit", 0, "exit status")
	if flags.Parse(args) != nil {
		return 99
	}
	if *environment != "" {
		if err := os.WriteFile(*environment, []byte(strings.Join(os.Environ(), "\n")), 0o600); err != nil {
			fmt.Fprintln(os.Stderr, err)
			return 99
		}
	}
	if *addressVariable != "" {
		request, err := http.NewRequest("POST", os.Getenv(*addressVariable)+*path, strings.NewReader("a prompt"))
		if err != nil {
			fmt.Fprintln(os.Stderr, err)
			return 99
		}
		request.Header.Set("Authorization", "Bearer "+os.Getenv(*keyVariable))
		answer, err := http.DefaultClient.Do(request)
		if err != nil {
			fmt.Fprintln(os.Stderr, err)
			return 99
		}
		body, _ := io.ReadAll(answer.Body)
		fmt.Printf("%d %s", answer.StatusCode, body)
	}
	return *status
}

// world is a fake upstream, a second one no Forwarding Rule of project demo
// names, a Secret Manager in front of them, and folders to run `secrets` in.
type world struct {
	t         *testing.T
	service   string
	root      string
	elsewhere string
	// enrolment is the file the CLI keeps its enrolment in. newWorld enrols
	// it to run.
	enrolment   string
	fingerprint string
	store       *store.Store
	mu          sync.Mutex
	upstream    []*http.Request
	strayed     int
	// asked is every request the Secret Manager was sent outside /forward.
	asked []string
}

func newWorld(t *testing.T) *world {
	t.Helper()
	w := &world{t: t, root: t.TempDir()}
	upstream := httptest.NewServer(http.HandlerFunc(func(rw http.ResponseWriter, r *http.Request) {
		w.mu.Lock()
		w.upstream = append(w.upstream, r)
		w.mu.Unlock()
		io.WriteString(rw, "the upstream's answer")
	}))
	t.Cleanup(upstream.Close)
	elsewhere := httptest.NewServer(http.HandlerFunc(func(http.ResponseWriter, *http.Request) {
		w.mu.Lock()
		w.strayed++
		w.mu.Unlock()
	}))
	t.Cleanup(elsewhere.Close)
	w.elsewhere = elsewhere.URL

	data := filepath.Join(w.root, "data")
	if err := os.Mkdir(data, 0o700); err != nil {
		t.Fatal(err)
	}
	st, err := store.Open(data)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { st.Close() })
	w.store = st
	rule := &store.ForwardingRule{Upstream: upstream.URL, Header: "Authorization", Template: "Bearer {value}"}
	strayRule := &store.ForwardingRule{Upstream: elsewhere.URL, Header: "Authorization", Template: "Bearer {value}"}
	for _, secret := range []struct {
		secret store.Secret
		value  string
	}{
		{store.Secret{Project: "demo", Name: "OPENROUTER_API_KEY", Delivery: store.Forwarded, Rule: rule}, forwardedValue},
		{store.Secret{Project: "demo", Name: "BLOG_TOKEN", Delivery: store.Injected}, injectedValue},
		{store.Secret{Name: "SHARED_TOKEN", Delivery: store.Injected}, "shared-" + injectedValue},
		{store.Secret{Name: "SHARED_KEY", Delivery: store.Forwarded, Rule: rule}, forwardedValue},
		{store.Secret{Name: "GALLERY_API_KEY", Delivery: store.HostOnly}, hostOnlyValue},
		{store.Secret{Project: "inner", Name: "INNER_TOKEN", Delivery: store.Injected}, "inner-" + injectedValue},
		{store.Secret{Project: "other", Name: "OTHER_KEY", Delivery: store.Forwarded, Rule: strayRule}, forwardedValue},
	} {
		if err := st.Add(context.Background(), secret.secret, secret.value); err != nil {
			t.Fatal(err)
		}
	}
	log := slog.New(slog.DiscardHandler)
	// The fake upstream is plain HTTP on this machine, as a local upstream is.
	handler := api.New(st, []string{"127.0.0.1"}, forward.New([]string{"127.0.0.1"}, log), log)
	service := httptest.NewServer(http.HandlerFunc(func(rw http.ResponseWriter, r *http.Request) {
		if !strings.HasPrefix(r.URL.Path, "/forward/") {
			body, _ := io.ReadAll(r.Body)
			w.mu.Lock()
			w.asked = append(w.asked, r.Method+" "+r.URL.RequestURI()+" "+string(body))
			w.mu.Unlock()
		}
		handler.ServeHTTP(rw, r)
	}))
	t.Cleanup(service.Close)
	w.service = service.URL
	w.enrolment, w.fingerprint = w.enrolAt(w.service)
	w.approve(w.fingerprint, access.Run)
	return w
}

// enrolAt creates an enrolment with the service at address, approved by none.
func (w *world) enrolAt(address string) (path, fingerprint string) {
	w.t.Helper()
	folder, err := os.MkdirTemp(w.root, "enrolment-")
	if err != nil {
		w.t.Fatal(err)
	}
	path = filepath.Join(folder, "enrolment.json")
	enrolment, err := client.Enrol(path, address)
	if err != nil {
		w.t.Fatal(err)
	}
	return path, enrolment.Fingerprint()
}

func (w *world) approve(fingerprint string, role access.Role) {
	w.t.Helper()
	device := store.Device{Fingerprint: fingerprint, Name: "Test machine", Role: role, ApprovedBy: store.ApprovedByRoot}
	if err := w.store.Enrol(context.Background(), device); err != nil {
		w.t.Fatal(err)
	}
}

// folder creates a folder under the world's root, with a Project File when
// projectFile is not empty.
// placeholder is what this machine is handed for a Secret.
func (w *world) placeholder(project, name string) string {
	w.t.Helper()
	handed, err := w.store.Placeholder(context.Background(), w.fingerprint, project, name)
	if err != nil {
		w.t.Fatal(err)
	}
	return handed
}

func (w *world) folder(path, projectFile string) string {
	w.t.Helper()
	dir := filepath.Join(w.root, path)
	if err := os.MkdirAll(dir, 0o755); err != nil {
		w.t.Fatal(err)
	}
	if projectFile != "" {
		if err := os.WriteFile(filepath.Join(dir, projectFileName), []byte(projectFile), 0o644); err != nil {
			w.t.Fatal(err)
		}
	}
	return dir
}

type result struct {
	status         int
	stdout, stderr string
}

// secrets runs the CLI in dir against the world's Secret Manager.
func (w *world) secrets(dir string, args ...string) result {
	w.t.Helper()
	command := exec.Command(os.Args[0], args...)
	command.Dir = dir
	command.Env = []string{asCLI + "=1", enrolmentVariable + "=" + w.enrolment, "PATH=" + os.Getenv("PATH"), "INHERITED=kept"}
	var stdout, stderr bytes.Buffer
	command.Stdout, command.Stderr = &stdout, &stderr
	err := command.Run()
	var exit *exec.ExitError
	if err != nil && !errors.As(err, &exit) {
		w.t.Fatal(err)
	}
	got := result{command.ProcessState.ExitCode(), stdout.String(), stderr.String()}
	for _, value := range []string{forwardedValue, hostOnlyValue} {
		if strings.Contains(got.stdout+got.stderr, value) {
			w.t.Errorf("secrets %v printed the value %q", args, value)
		}
	}
	return got
}

// environment reads what the probe recorded, or reports that it never ran.
func environment(t *testing.T, file string) (variables map[string]string, ran bool) {
	t.Helper()
	content, err := os.ReadFile(file)
	if errors.Is(err, os.ErrNotExist) {
		return nil, false
	}
	if err != nil {
		t.Fatal(err)
	}
	variables = map[string]string{}
	for _, entry := range strings.Split(string(content), "\n") {
		name, value, _ := strings.Cut(entry, "=")
		variables[name] = value
	}
	return variables, true
}

func TestACommandUsesAForwardedSecretItNeverHolds(t *testing.T) {
	w := newWorld(t)
	w.folder("project", `{"project": "demo", "forward": {"OPENROUTER_API_KEY": {"address": "OPENROUTER_BASE_URL", "path": "/api/v1"}}}`)
	recorded := filepath.Join(w.root, "environment")

	got := w.secrets(w.folder("project/deeper/folder", ""), "run", "--", os.Args[0], probeCommand,
		"-environment", recorded, "-address", "OPENROUTER_BASE_URL", "-key", "OPENROUTER_API_KEY", "-path", "/chat/completions?stream=true")
	if got.status != 0 || got.stdout != "200 the upstream's answer" || got.stderr != "" {
		t.Fatalf("secrets run = %d %q (stderr %q)", got.status, got.stdout, got.stderr)
	}

	if len(w.upstream) != 1 {
		t.Fatalf("the upstream saw %d requests", len(w.upstream))
	}
	sent := w.upstream[0]
	if values := sent.Header.Values("Authorization"); len(values) != 1 || values[0] != "Bearer "+forwardedValue {
		t.Errorf("the upstream saw Authorization %q, want the real value", values)
	}
	if sent.RequestURI != "/api/v1/chat/completions?stream=true" {
		t.Errorf("the upstream saw %s", sent.RequestURI)
	}
	// Of the Project File, the Secret Manager is told the project and no more.
	if len(w.asked) != 1 || w.asked[0] != "GET /run/demo " {
		t.Errorf("secrets asked the Secret Manager %q, want only GET /run/demo", w.asked)
	}

	variables, ran := environment(t, recorded)
	if !ran {
		t.Fatal("the command did not run")
	}
	for name, value := range variables {
		if strings.Contains(value, forwardedValue) {
			t.Errorf("the command's %s held the value", name)
		}
	}
	if variables["OPENROUTER_API_KEY"] != w.placeholder("demo", "OPENROUTER_API_KEY") {
		t.Errorf("OPENROUTER_API_KEY = %q, want the placeholder", variables["OPENROUTER_API_KEY"])
	}
	if want := w.service + "/forward/demo/OPENROUTER_API_KEY/api/v1"; variables["OPENROUTER_BASE_URL"] != want {
		t.Errorf("OPENROUTER_BASE_URL = %q, want %q", variables["OPENROUTER_BASE_URL"], want)
	}
	if variables["INHERITED"] != "kept" {
		t.Errorf("the command lost the environment it inherited: %v", variables)
	}
}

func TestNamingTheProjectHandsOverEveryInjectedSecretAndNothingElse(t *testing.T) {
	w := newWorld(t)
	dir := w.folder("project", `{"project": "demo"}`)
	recorded := filepath.Join(w.root, "environment")

	got := w.secrets(dir, "run", "--", os.Args[0], probeCommand, "-environment", recorded)
	// A Forwarded Secret the file does not wire and a Host-only one are left
	// out without a word.
	if got.status != 0 || got.stdout != "" || got.stderr != "" {
		t.Fatalf("secrets run = %d %q (stderr %q)", got.status, got.stdout, got.stderr)
	}
	variables, _ := environment(t, recorded)
	if variables["BLOG_TOKEN"] != injectedValue || variables["SHARED_TOKEN"] != "shared-"+injectedValue {
		t.Errorf("BLOG_TOKEN = %q, SHARED_TOKEN = %q", variables["BLOG_TOKEN"], variables["SHARED_TOKEN"])
	}
	for _, name := range []string{"GALLERY_API_KEY", "OPENROUTER_API_KEY", "OPENROUTER_BASE_URL", "SHARED_KEY", "INNER_TOKEN", "OTHER_KEY"} {
		if value, set := variables[name]; set {
			t.Errorf("%s = %q, though nothing hands it to this project's commands", name, value)
		}
	}
}

func TestAProjectWithNoSecretOfItsOwnIsSaidSoAndStillRuns(t *testing.T) {
	w := newWorld(t)
	dir := w.folder("project", `{"project": "mistyped"}`)
	recorded := filepath.Join(w.root, "environment")

	got := w.secrets(dir, "run", "--", os.Args[0], probeCommand, "-environment", recorded, "-exit", "3")
	if got.status != 3 || got.stdout != "" {
		t.Fatalf("secrets run = %d %q (stderr %q)", got.status, got.stdout, got.stderr)
	}
	if strings.Count(got.stderr, "\n") != 1 || !strings.Contains(got.stderr, "project mistyped holds no Secret of its own") || strings.Contains(got.stderr, injectedValue) {
		t.Errorf("stderr = %q, want one line saying the project holds no Secret", got.stderr)
	}
	variables, ran := environment(t, recorded)
	if !ran || variables["SHARED_TOKEN"] != "shared-"+injectedValue {
		t.Errorf("the command ran: %v, with SHARED_TOKEN = %q", ran, variables["SHARED_TOKEN"])
	}
	if value, set := variables["BLOG_TOKEN"]; set {
		t.Errorf("BLOG_TOKEN = %q, though it is another project's", value)
	}
}

func TestAProjectWiresAForwardedSecretOfTheGlobalScope(t *testing.T) {
	w := newWorld(t)
	dir := w.folder("project", `{"project": "inner", "forward": {"SHARED_KEY": {"address": "SHARED_BASE_URL"}}}`)
	recorded := filepath.Join(w.root, "environment")

	got := w.secrets(dir, "run", "--", os.Args[0], probeCommand,
		"-environment", recorded, "-address", "SHARED_BASE_URL", "-key", "SHARED_KEY", "-path", "/models")
	if got.status != 0 || got.stdout != "200 the upstream's answer" || got.stderr != "" {
		t.Fatalf("secrets run = %d %q (stderr %q)", got.status, got.stdout, got.stderr)
	}
	if len(w.upstream) != 1 || w.upstream[0].RequestURI != "/models" || w.upstream[0].Header.Get("Authorization") != "Bearer "+forwardedValue {
		t.Fatalf("the upstream saw %d requests, want one to /models with the real value", len(w.upstream))
	}
	variables, _ := environment(t, recorded)
	if variables["SHARED_KEY"] != w.placeholder("inner", "SHARED_KEY") || variables["SHARED_BASE_URL"] != w.service+"/forward/inner/SHARED_KEY" {
		t.Errorf("SHARED_KEY = %q, SHARED_BASE_URL = %q", variables["SHARED_KEY"], variables["SHARED_BASE_URL"])
	}
}

func TestNestedRunsAddUp(t *testing.T) {
	w := newWorld(t)
	outer := w.folder("outer", `{"project": "demo"}`)
	inner := w.folder("outer/inner", `{"project": "inner"}`)
	recorded := filepath.Join(w.root, "environment")

	got := w.secrets(outer, "run", "--", "/bin/sh", "-c", `cd "$1" && exec "$0" run -- "$0" "$2" -environment "$3"`,
		os.Args[0], inner, probeCommand, recorded)
	if got.status != 0 {
		t.Fatalf("nested secrets run = %d (stderr %q)", got.status, got.stderr)
	}
	variables, _ := environment(t, recorded)
	if variables["BLOG_TOKEN"] != injectedValue || variables["INNER_TOKEN"] != "inner-"+injectedValue {
		t.Errorf("under two projects the command has BLOG_TOKEN=%q INNER_TOKEN=%q", variables["BLOG_TOKEN"], variables["INNER_TOKEN"])
	}
}

func TestTheCommandDoesNotStartWhenAWiredSecretOrTheServiceIsMissing(t *testing.T) {
	w := newWorld(t)
	listener, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	down := "http://" + listener.Addr().String()
	listener.Close()
	approved := w.enrolment
	valid := `{"project": "demo"}`
	wired := func(name string) string {
		return `{"project": "demo", "forward": {"` + name + `": {"address": "A_BASE_URL"}}}`
	}
	// Sends the question on to the real service, whose answer would start
	// the command.
	redirecting := httptest.NewServer(http.HandlerFunc(func(rw http.ResponseWriter, r *http.Request) {
		http.Redirect(rw, r, w.service+r.URL.RequestURI(), http.StatusTemporaryRedirect)
	}))
	t.Cleanup(redirecting.Close)
	// Answers as the service did while a Project File listed its Secrets.
	outdated := httptest.NewServer(http.HandlerFunc(func(rw http.ResponseWriter, _ *http.Request) {
		io.WriteString(rw, `{"secrets": [], "missing": []}`)
	}))
	t.Cleanup(outdated.Close)
	refusing := httptest.NewServer(http.HandlerFunc(func(rw http.ResponseWriter, _ *http.Request) {
		rw.WriteHeader(http.StatusBadRequest)
		io.WriteString(rw, `{"error": {"code": "invalid_request", "message": "A made-up refusal."}}`)
	}))
	t.Cleanup(refusing.Close)

	for name, tc := range map[string]struct {
		projectFile, service string
		want                 []string
	}{
		"wired Secrets that do not exist": {
			`{"project": "demo", "forward": {"ABSENT_TWO": {"address": "TWO_URL"}, "ABSENT_ONE": {"address": "ONE_URL"}}}`, w.service,
			[]string{`"forward" names ABSENT_ONE, ABSENT_TWO`},
		},
		"a wired Secret that is Injected":         {wired("BLOG_TOKEN"), w.service, []string{`"forward" names BLOG_TOKEN`, "injected"}},
		"a wired Secret that is Host-only":        {wired("GALLERY_API_KEY"), w.service, []string{`"forward" names GALLERY_API_KEY`, "host-only"}},
		"a wired Secret of another project":       {wired("OTHER_KEY"), w.service, []string{`"forward" names OTHER_KEY`}},
		"an unreachable Secret Manager":           {valid, down, []string{"the Secret Manager at " + down + " is unreachable"}},
		"a Secret Manager that redirects":         {valid, redirecting.URL, []string{"answered 307"}},
		"a Secret Manager answering another form": {valid, outdated.URL, []string{"did not answer in the form this secrets CLI reads"}},
		"no Project File":                         {"", w.service, []string{"there is no secrets.json"}},
		"a Project File listing its Secrets":      {`{"project": "demo", "secrets": {"BLOG_TOKEN": {}}}`, w.service, []string{"secrets.json"}},
		"a Project File holding a value":          {`{"project": "demo", "forward": {"OPENROUTER_API_KEY": "` + injectedValue + `"}}`, w.service, []string{"secrets.json"}},
		"a Secret Manager that refuses":           {valid, refusing.URL, []string{"refused project demo: A made-up refusal"}},
		"a project that is not a name":            {`{"project": "Not_A_Project"}`, w.service, []string{"secrets.json", `"Not_A_Project" is not a project name`}},
		"a project that names another route":      {`{"project": "../admin/secrets"}`, w.service, []string{"secrets.json", "is not a project name"}},
	} {
		dir := w.folder(strings.ReplaceAll(name, " ", "-"), tc.projectFile)
		recorded := filepath.Join(dir, "environment")
		w.enrolment, _ = w.enrolAt(tc.service)
		if tc.service == w.service {
			w.enrolment = approved
		}
		got := w.secrets(dir, "run", "--", os.Args[0], probeCommand, "-environment", recorded)
		if got.status != exitNotStarted || got.stdout != "" {
			t.Errorf("%s = %d %q, want status %d and no output", name, got.status, got.stdout, exitNotStarted)
		}
		for _, want := range append(tc.want, "The command was not started") {
			if !strings.Contains(got.stderr, want) {
				t.Errorf("%s: stderr %q does not say %q", name, got.stderr, want)
			}
		}
		if strings.Contains(got.stderr, injectedValue) {
			t.Errorf("%s: stderr repeats a value: %q", name, got.stderr)
		}
		if _, ran := environment(t, recorded); ran {
			t.Errorf("%s: the command started", name)
		}
	}
}

// Where a key may be sent is its Forwarding Rule's, in the store. OTHER_KEY's
// rule names the second upstream, so a Project File that could aim a command
// there would show up as a request to it.
func TestNothingInTheProjectFileChangesWhereAKeyIsSent(t *testing.T) {
	w := newWorld(t)
	wired := func(wiring string) string {
		return `{"project": "demo", "forward": {"OPENROUTER_API_KEY": {"address": "OPENROUTER_BASE_URL", ` + wiring + `}}}`
	}
	probe := []string{"run", "--", os.Args[0], probeCommand, "-address", "OPENROUTER_BASE_URL", "-key", "OPENROUTER_API_KEY", "-path", "/chat/completions"}
	for name, projectFile := range map[string]string{
		"an upstream":                 wired(`"upstream": "` + w.elsewhere + `"`),
		"a Forwarding Rule":           wired(`"forwarding_rule": {"upstream": "` + w.elsewhere + `", "header": "Authorization", "template": "Bearer {value}"}`),
		"a path naming a host":        wired(`"path": "//` + strings.TrimPrefix(w.elsewhere, "http://") + `"`),
		"a path to another Secret":    wired(`"path": "/../../other/OTHER_KEY"`),
		"an escaped path to another":  wired(`"path": "/%2e%2e/%2e%2e/other/OTHER_KEY"`),
		"an upstream beside the rest": `{"project": "demo", "upstream": "` + w.elsewhere + `"}`,
	} {
		got := w.secrets(w.folder(strings.ReplaceAll(name, " ", "-"), projectFile), probe...)
		if got.status != exitNotStarted || got.stdout != "" || !strings.Contains(got.stderr, "The command was not started") {
			t.Errorf("%s = %d %q (stderr %q), want status %d", name, got.status, got.stdout, got.stderr, exitNotStarted)
		}
	}
	if len(w.upstream) != 0 || w.strayed != 0 {
		t.Fatalf("a refused Project File still sent %d requests to the upstream and %d elsewhere", len(w.upstream), w.strayed)
	}

	got := w.secrets(w.folder("as-the-rule-says", wired(`"path": "/api/v1"`)), probe...)
	if got.status != 0 || got.stdout != "200 the upstream's answer" {
		t.Fatalf("secrets run = %d %q (stderr %q)", got.status, got.stdout, got.stderr)
	}
	if len(w.upstream) != 1 || w.upstream[0].Header.Get("Authorization") != "Bearer "+forwardedValue || w.strayed != 0 {
		t.Fatalf("the key went to the rule's upstream %d times and elsewhere %d times", len(w.upstream), w.strayed)
	}
}

func TestTheExitStatusIsTheCommandsOwn(t *testing.T) {
	w := newWorld(t)
	dir := w.folder("project", `{"project": "demo"}`)
	if got := w.secrets(dir, "run", "--", os.Args[0], probeCommand, "-exit", "7"); got.status != 7 || got.stderr != "" {
		t.Errorf("a command exiting 7 = %d (stderr %q)", got.status, got.stderr)
	}
	if got := w.secrets(dir, "run", "no-such-command-anywhere"); got.status != exitNotFound || !strings.Contains(got.stderr, "no-such-command-anywhere") {
		t.Errorf("a command that does not exist = %d %q", got.status, got.stderr)
	}
}

func TestEnrollingShowsTheFingerprintToApprove(t *testing.T) {
	w := newWorld(t)
	w.enrolment = filepath.Join(w.root, "fresh", "enrolment.json")
	dir := w.folder("project", `{"project": "demo"}`)

	got := w.secrets(dir, "run", "--", "true")
	if got.status != exitNotStarted || !strings.Contains(got.stderr, "not enrolled") {
		t.Errorf("run before enrolling = %d %q", got.status, got.stderr)
	}
	first := w.secrets(dir, "enrol", w.service)
	fingerprint := regexp.MustCompile(`\b[0-9a-f]{64}\b`).FindString(first.stdout)
	if first.status != 0 || fingerprint == "" || !strings.Contains(first.stdout, "Run only") {
		t.Fatalf("enrol = %d %q (stderr %q)", first.status, first.stdout, first.stderr)
	}
	if again := w.secrets(dir, "enrol", w.service); again.stdout != first.stdout {
		t.Errorf("enrolling again showed %q, want the same Fingerprint", again.stdout)
	}
	if got := w.secrets(dir, "run", "--", "true"); got.status != exitNotStarted || !strings.Contains(got.stderr, "has not approved this machine") || !strings.Contains(got.stderr, fingerprint) {
		t.Errorf("run before approval = %d %q", got.status, got.stderr)
	}
	w.approve(fingerprint, access.Run)
	if got := w.secrets(dir, "run", "--", "true"); got.status != 0 {
		t.Errorf("run after approval = %d %q", got.status, got.stderr)
	}
	if got := w.secrets(dir, "enrol", "http://secrets.example"); got.status != exitFailed || !strings.Contains(got.stderr, "https") {
		t.Errorf("enrolling over plain HTTP = %d %q", got.status, got.stderr)
	}
}

func TestListNamesEachSecretAndItsDeliveryAndNoValue(t *testing.T) {
	w := newWorld(t)
	dir := w.folder("project", `{"project": "demo"}`)
	want := "BLOG_TOKEN\tinjected\nGALLERY_API_KEY\thost-only\nOPENROUTER_API_KEY\tforwarded\nSHARED_KEY\tforwarded\nSHARED_TOKEN\tinjected\n"
	for _, args := range [][]string{{"list"}, {"list", "demo"}} {
		if got := w.secrets(dir, args...); got.status != 0 || got.stdout != want || got.stderr != "" {
			t.Errorf("secrets %v = %d %q (stderr %q), want %q", args, got.status, got.stdout, got.stderr, want)
		}
	}
	if got := w.secrets(dir, "list", "mistyped"); got.status != 0 || !strings.Contains(got.stderr, "mistyped holds no Secret of its own") {
		t.Errorf("listing a project without Secrets = %d %q", got.status, got.stderr)
	}
}

func TestTheVersionNeedsNoEnrolment(t *testing.T) {
	var stdout, stderr strings.Builder
	t.Setenv(enrolmentVariable, filepath.Join(t.TempDir(), "none.json"))
	if status := dispatch([]string{"version"}, &stdout, &stderr); status != 0 || stdout.String() != "secrets "+version+"\n" || stderr.String() != "" {
		t.Errorf("version = %d %q %q", status, stdout.String(), stderr.String())
	}
}

func TestNoCommandPrintsAValue(t *testing.T) {
	w := newWorld(t)
	dir := w.folder("project", `{"project": "demo"}`)
	for name, args := range map[string][]string{
		"no command":               {},
		"print":                    {"print", "BLOG_TOKEN"},
		"get":                      {"get", "BLOG_TOKEN"},
		"env":                      {"env"},
		"list with an option":      {"list", "--values"},
		"enrol without an address": {"enrol"},
		"run without --":           {"run"},
		"run with nothing":         {"run", "--"},
		"run with an option":       {"run", "--print", "--", "true"},
	} {
		got := w.secrets(dir, args...)
		if got.status != exitUsage || got.stdout != "" || !strings.Contains(got.stderr, "usage: secrets enrol") || strings.Contains(got.stderr, injectedValue) {
			t.Errorf("%s = %d %q %q, want the usage and status %d", name, got.status, got.stdout, got.stderr, exitUsage)
		}
	}
}
