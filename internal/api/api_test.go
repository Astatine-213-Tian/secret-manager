package api

import (
	"bytes"
	"context"
	"encoding/hex"
	"encoding/json"
	"io"
	"log/slog"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
	"testing"

	"github.com/Astatine-213-Tian/secret-manager/internal/access"
	"github.com/Astatine-213-Tian/secret-manager/internal/forward"
	"github.com/Astatine-213-Tian/secret-manager/internal/store"
)

const (
	knownHost   = "vault:800"
	storedValue = "stored-value-marker-7c1e"
)

type fixture struct {
	t          *testing.T
	store      *store.Store
	handler    http.Handler
	credential string
	roles      map[access.Role]string
	logs       *bytes.Buffer
}

// newFixture serves a store holding one global Secret and one Enrolled
// Device, whose credential the fixture's requests carry. localUpstreams are
// the hosts forwarding may reach over plain HTTP.
func newFixture(t *testing.T, localUpstreams ...string) *fixture {
	t.Helper()
	dir := filepath.Join(t.TempDir(), "data")
	if err := os.Mkdir(dir, 0o700); err != nil {
		t.Fatal(err)
	}
	st, err := store.Open(dir)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { st.Close() })
	f := &fixture{t: t, store: st, roles: map[access.Role]string{}, logs: &bytes.Buffer{}}
	f.credential = f.enrol("Studio Mac", access.Manage, 1)
	if err := st.Add(context.Background(), store.Secret{Name: "EXISTING", Delivery: store.HostOnly}, storedValue); err != nil {
		t.Fatal(err)
	}
	log := slog.New(slog.NewJSONHandler(f.logs, nil))
	f.handler = New(st, []string{"vault", "vault.example.test", "127.0.0.1"}, forward.New(localUpstreams, log), log)
	return f
}

// as returns the credential of a device enrolled with role.
func (f *fixture) as(role access.Role) string {
	f.t.Helper()
	if f.roles[role] == "" {
		f.roles[role] = f.enrol("A device to "+string(role), role, byte(100+len(f.roles)))
	}
	return f.roles[role]
}

// placeholder is what the device enrolled to run is handed for a Secret.
func (f *fixture) placeholder(project, name string) string {
	f.t.Helper()
	raw, err := hex.DecodeString(f.as(access.Run))
	if err != nil {
		f.t.Fatal(err)
	}
	handed, err := f.store.Placeholder(context.Background(), access.Fingerprint(raw), project, name)
	if err != nil {
		f.t.Fatal(err)
	}
	return handed
}

func (f *fixture) enrol(name string, role access.Role, seed byte) (credential string) {
	f.t.Helper()
	raw := bytes.Repeat([]byte{seed}, access.CredentialBytes)
	device := store.Device{Fingerprint: access.Fingerprint(raw), Name: name, Role: role, ApprovedBy: store.ApprovedByRoot}
	if err := f.store.Enrol(context.Background(), device); err != nil {
		f.t.Fatal(err)
	}
	return hex.EncodeToString(raw)
}

type call struct {
	method, path string
	body         any
	credential   *string
	host         string
	headers      map[string]string
}

type answer struct {
	status int
	body   string
}

func (a answer) decode(t *testing.T, into any) {
	t.Helper()
	if err := json.Unmarshal([]byte(a.body), into); err != nil {
		t.Fatalf("decode %q: %v", a.body, err)
	}
}

func (a answer) errorCode(t *testing.T) string {
	t.Helper()
	var body struct {
		Error struct{ Code, Message string }
	}
	a.decode(t, &body)
	return body.Error.Code
}

func (f *fixture) do(c call) answer {
	f.t.Helper()
	var body io.Reader
	switch content := c.body.(type) {
	case nil:
	case string:
		body = strings.NewReader(content)
	default:
		encoded, err := json.Marshal(content)
		if err != nil {
			f.t.Fatal(err)
		}
		body = bytes.NewReader(encoded)
	}
	request := httptest.NewRequest(c.method, c.path, body)
	request.Host = knownHost
	if c.host != "" {
		request.Host = c.host
	}
	credential := f.credential
	if c.credential != nil {
		credential = *c.credential
	}
	if credential != "" {
		request.Header.Set("Authorization", "Bearer "+credential)
	}
	for name, value := range c.headers {
		request.Header.Set(name, value)
	}
	recorder := httptest.NewRecorder()
	f.handler.ServeHTTP(recorder, request)
	return answer{status: recorder.Code, body: recorder.Body.String()}
}

func (f *fixture) expect(c call, status int) answer {
	f.t.Helper()
	got := f.do(c)
	if got.status != status {
		f.t.Fatalf("%s %s = %d %s, want %d", c.method, c.path, got.status, got.body, status)
	}
	return got
}

func ptr(text string) *string { return &text }

func TestNoRouteServesACallerAccessRefuses(t *testing.T) {
	f := newFixture(t)
	discard := slog.New(slog.DiscardHandler)
	routes := newServer(f.store, forward.New(nil, discard), discard).routes
	if len(routes) < 30 {
		t.Fatalf("only %d routes are registered", len(routes))
	}
	paths := strings.NewReplacer("{project}", "blog", "{name}", "EXISTING", "{fingerprint}", strings.Repeat("a1", 32), "{rest...}", "v1/models")
	unknown := strings.Repeat("00", access.CredentialBytes)
	for pattern, action := range routes {
		method, path, _ := strings.Cut(pattern, " ")
		path = paths.Replace(path)
		open := access.May(access.Caller{}, action)
		for presented, credential := range map[string]string{"no credential": "", "an unknown credential": unknown, "a malformed credential": "not-hex"} {
			got := f.do(call{method: method, path: path, body: map[string]string{}, credential: ptr(credential)})
			if open && got.status == http.StatusUnauthorized {
				t.Errorf("%s with %s = 401 %s, though it is open to anyone", pattern, presented, got.body)
			}
			if !open && got.status != http.StatusUnauthorized {
				t.Errorf("%s with %s = %d %s, want 401", pattern, presented, got.status, got.body)
			}
			if strings.Contains(got.body, storedValue) {
				t.Errorf("%s with %s answered with a value", pattern, presented)
			}
		}
	}
	if code := f.do(call{method: "GET", path: "/admin/global/secrets/EXISTING", credential: ptr("")}).errorCode(t); code != "device_credential_required" {
		t.Errorf("no credential: code %q", code)
	}
	if code := f.do(call{method: "GET", path: "/admin/global/secrets/EXISTING", credential: ptr(unknown)}).errorCode(t); code != "device_not_enrolled" {
		t.Errorf("unknown credential: code %q", code)
	}
	if _, value, err := f.store.Value(context.Background(), store.Global, "EXISTING"); err != nil || value != storedValue {
		t.Fatalf("a refused request changed the store: %q, %v", value, err)
	}
}

func TestARoleIsHeldToItsOwnRoutes(t *testing.T) {
	f := newFixture(t)
	discard := slog.New(slog.DiscardHandler)
	paths := strings.NewReplacer("{project}", "blog", "{name}", "EXISTING", "{fingerprint}", strings.Repeat("a1", 32), "{rest...}", "v1/models")
	for pattern, action := range newServer(f.store, forward.New(nil, discard), discard).routes {
		method, path, _ := strings.Cut(pattern, " ")
		for _, role := range access.Roles {
			if access.May(access.Caller{Kind: access.Device, Role: role}, action) {
				continue
			}
			got := f.do(call{method: method, path: paths.Replace(path), body: map[string]string{}, credential: ptr(f.as(role))})
			want := "role_refused"
			if action == access.ForwardRequest {
				want = "device_credential_refused"
			}
			if got.status != http.StatusForbidden || got.errorCode(t) != want || strings.Contains(got.body, storedValue) {
				t.Errorf("%s as %s = %d %s, want 403 %s", pattern, role, got.status, got.body, want)
			}
		}
	}
	got := f.do(call{method: "GET", path: "/admin/secrets", credential: ptr(f.as(access.Read))})
	if !strings.Contains(got.body, "Read only") {
		t.Errorf("the refusal does not name the role: %s", got.body)
	}
}

func TestRequestCarryingAnOriginIsRefused(t *testing.T) {
	f := newFixture(t)
	for _, origin := range []string{"https://evil.example", "http://vault:8080", "null"} {
		for _, path := range []string{"/health", "/admin/secrets", "/admin/global/secrets/EXISTING"} {
			got := f.expect(call{method: "GET", path: path, headers: map[string]string{"Origin": origin}}, http.StatusForbidden)
			if got.errorCode(t) != "origin_refused" || strings.Contains(got.body, storedValue) {
				t.Errorf("Origin %s on %s: %s", origin, path, got.body)
			}
		}
	}
	got := f.do(call{
		method: "POST", path: "/admin/global/secrets", headers: map[string]string{"Origin": "https://evil.example"},
		body: map[string]string{"name": "PLANTED", "value": "x"},
	})
	if got.status != http.StatusForbidden {
		t.Fatalf("a web page's write = %d", got.status)
	}
	if _, _, err := f.store.Value(context.Background(), store.Global, "PLANTED"); err == nil {
		t.Fatal("a web page's write reached the store")
	}
}

func TestRequestForAnUnknownHostIsRefused(t *testing.T) {
	f := newFixture(t)
	for _, host := range []string{"evil.example", "evil.example:8080", "vault.evil.example", "100.64.0.9:8080", "", "localhost:8080"} {
		for _, path := range []string{"/health", "/admin/global/secrets/EXISTING"} {
			request := httptest.NewRequest("GET", path, nil)
			request.Host = host
			request.Header.Set("Authorization", "Bearer "+f.credential)
			recorder := httptest.NewRecorder()
			f.handler.ServeHTTP(recorder, request)
			if recorder.Code != http.StatusForbidden || !strings.Contains(recorder.Body.String(), "host_refused") {
				t.Errorf("Host %q on %s = %d %s", host, path, recorder.Code, recorder.Body)
			}
		}
	}
	for _, host := range []string{"vault", "vault:8080", "VAULT:8080", "vault.example.test.:8080", "127.0.0.1:8080"} {
		f.expect(call{method: "GET", path: "/health", host: host}, http.StatusOK)
	}
}

func TestAnUnprovenCallerCannotFillTheLog(t *testing.T) {
	long := strings.Repeat("x", 20_000)
	for name, c := range map[string]call{
		"a Host":               {method: "GET", path: "/health", host: long},
		"an Origin":            {method: "GET", path: "/health", headers: map[string]string{"Origin": strings.Repeat("\x80", 20_000)}},
		"a path":               {method: "GET", path: "/" + long},
		"a project and a name": {method: "GET", path: "/admin/projects/" + long + "/secrets/" + long, credential: ptr("")},
		"an unrouted forward":  {method: "OPTIONS", path: "/forward/demo/API_KEY/private/" + long},
	} {
		f := newFixture(t)
		f.do(c)
		if f.logs.Len() == 0 || f.logs.Len() > 4_000 || strings.Contains(f.logs.String(), "private") {
			t.Errorf("%s: %d bytes of log, beginning %.300s", name, f.logs.Len(), f.logs)
		}
	}
}

type secretAnswer struct {
	Project        *string
	Name, Delivery string
	ForwardingRule *struct{ Upstream, Header, Template string } `json:"forwarding_rule"`
	UpdatedAt      string                                       `json:"updated_at"`
	Value          *string
}

func TestSecretsAreManagedThroughTheAdminSurface(t *testing.T) {
	f := newFixture(t)
	rule := map[string]string{"upstream": "https://openrouter.ai", "header": "Authorization", "template": "Bearer {value}"}

	var created secretAnswer
	f.expect(call{method: "POST", path: "/admin/projects/task-tracker/secrets", body: map[string]any{
		"name": "OPENROUTER_API_KEY", "value": "first-value", "delivery": "forwarded", "forwarding_rule": rule,
	}}, http.StatusCreated).decode(t, &created)
	if created.Project == nil || *created.Project != "task-tracker" || created.Delivery != "forwarded" ||
		created.ForwardingRule == nil || created.ForwardingRule.Template != "Bearer {value}" || created.Value != nil || created.UpdatedAt == "" {
		t.Fatalf("created = %+v", created)
	}
	f.expect(call{method: "POST", path: "/admin/projects/task-tracker/secrets", body: map[string]any{
		"name": "OPENROUTER_API_KEY", "value": "again",
	}}, http.StatusConflict)

	var defaulted secretAnswer
	f.expect(call{method: "POST", path: "/admin/global/secrets", body: map[string]any{"name": "PLAIN", "value": "v"}}, http.StatusCreated).decode(t, &defaulted)
	if defaulted.Project != nil || defaulted.Delivery != "host-only" {
		t.Fatalf("a Secret added without a Delivery = %+v", defaulted)
	}

	listed := f.expect(call{method: "GET", path: "/admin/secrets"}, http.StatusOK)
	if strings.Contains(listed.body, "first-value") || strings.Contains(listed.body, storedValue) || strings.Contains(listed.body, `"value"`) {
		t.Fatalf("the list carries values: %s", listed.body)
	}
	var list struct{ Secrets []secretAnswer }
	listed.decode(t, &list)
	if len(list.Secrets) != 3 || list.Secrets[0].Name != "EXISTING" || list.Secrets[2].Name != "OPENROUTER_API_KEY" {
		t.Fatalf("list = %+v", list.Secrets)
	}

	var viewed secretAnswer
	f.expect(call{method: "GET", path: "/admin/projects/task-tracker/secrets/OPENROUTER_API_KEY"}, http.StatusOK).decode(t, &viewed)
	if viewed.Value == nil || *viewed.Value != "first-value" {
		t.Fatalf("viewed = %+v", viewed)
	}
	f.expect(call{method: "GET", path: "/admin/global/secrets/OPENROUTER_API_KEY"}, http.StatusNotFound)

	var edited secretAnswer
	f.expect(call{method: "PUT", path: "/admin/projects/task-tracker/secrets/OPENROUTER_API_KEY", body: map[string]any{
		"delivery": "injected",
	}}, http.StatusOK).decode(t, &edited)
	if edited.Delivery != "injected" || edited.ForwardingRule != nil || edited.Value != nil {
		t.Fatalf("edited = %+v", edited)
	}
	f.expect(call{method: "PUT", path: "/admin/projects/task-tracker/secrets/OPENROUTER_API_KEY", body: map[string]any{
		"delivery": "injected", "value": "second-value",
	}}, http.StatusOK)
	f.expect(call{method: "GET", path: "/admin/projects/task-tracker/secrets/OPENROUTER_API_KEY"}, http.StatusOK).decode(t, &viewed)
	if *viewed.Value != "second-value" {
		t.Fatalf("after the edit: %+v", viewed)
	}

	rename := func(from, to string) call {
		return call{method: "PUT", path: "/admin/projects/task-tracker/secrets/" + from, body: map[string]any{"name": to, "delivery": "injected"}}
	}
	f.expect(rename("OPENROUTER_API_KEY", "MODEL_API_KEY"), http.StatusOK).decode(t, &edited)
	if edited.Name != "MODEL_API_KEY" || edited.Delivery != "injected" || edited.Value != nil {
		t.Fatalf("renamed = %+v", edited)
	}
	f.expect(call{method: "GET", path: "/admin/projects/task-tracker/secrets/OPENROUTER_API_KEY"}, http.StatusNotFound)
	f.expect(call{method: "GET", path: "/admin/projects/task-tracker/secrets/MODEL_API_KEY"}, http.StatusOK).decode(t, &viewed)
	if *viewed.Value != "second-value" {
		t.Fatalf("after the rename: %+v", viewed)
	}
	f.expect(call{method: "POST", path: "/admin/projects/task-tracker/secrets", body: map[string]any{"name": "TAKEN", "value": "v"}}, http.StatusCreated)
	f.expect(rename("MODEL_API_KEY", "TAKEN"), http.StatusConflict)
	f.expect(rename("MODEL_API_KEY", ""), http.StatusBadRequest)
	f.expect(rename("MODEL_API_KEY", "OPENROUTER_API_KEY"), http.StatusOK)

	f.expect(call{method: "DELETE", path: "/admin/projects/task-tracker/secrets/OPENROUTER_API_KEY"}, http.StatusNoContent)
	f.expect(call{method: "GET", path: "/admin/projects/task-tracker/secrets/OPENROUTER_API_KEY"}, http.StatusNotFound)
	f.expect(call{method: "DELETE", path: "/admin/projects/task-tracker/secrets/OPENROUTER_API_KEY"}, http.StatusNotFound)
}

func TestAProjectIsRenamedAndDeletedThroughTheAdminSurface(t *testing.T) {
	f := newFixture(t)
	for _, project := range []string{"blog-draft", "gallery"} {
		f.expect(call{method: "POST", path: "/admin/projects/" + project + "/secrets", body: map[string]any{
			"name": "BLOG_TOKEN", "value": "value-of-" + project, "delivery": "injected",
		}}, http.StatusCreated)
	}

	if code := f.expect(call{method: "POST", path: "/admin/projects/blog-draft/rename", body: map[string]any{"name": "gallery"}}, http.StatusConflict).errorCode(t); code != "already_exists" {
		t.Errorf("rename onto a project that holds Secrets: code %q", code)
	}
	if code := f.expect(call{method: "POST", path: "/admin/projects/absent/rename", body: map[string]any{"name": "blog"}}, http.StatusNotFound).errorCode(t); code != "not_found" {
		t.Errorf("rename of a project without Secrets: code %q", code)
	}
	for _, name := range []string{"", "The Blog"} {
		f.expect(call{method: "POST", path: "/admin/projects/blog-draft/rename", body: map[string]any{"name": name}}, http.StatusBadRequest)
	}

	f.expect(call{method: "POST", path: "/admin/projects/blog-draft/rename", body: map[string]any{"name": "blog"}}, http.StatusNoContent)
	var viewed secretAnswer
	f.expect(call{method: "GET", path: "/admin/projects/blog/secrets/BLOG_TOKEN"}, http.StatusOK).decode(t, &viewed)
	if viewed.Value == nil || *viewed.Value != "value-of-blog-draft" || viewed.Delivery != "injected" {
		t.Fatalf("after the rename: %+v", viewed)
	}
	f.expect(call{method: "GET", path: "/admin/projects/blog-draft/secrets/BLOG_TOKEN"}, http.StatusNotFound)

	f.expect(call{method: "DELETE", path: "/admin/projects/blog"}, http.StatusNoContent)
	f.expect(call{method: "DELETE", path: "/admin/projects/blog"}, http.StatusNotFound)
	var list struct{ Secrets []secretAnswer }
	f.expect(call{method: "GET", path: "/admin/secrets"}, http.StatusOK).decode(t, &list)
	if len(list.Secrets) != 2 || list.Secrets[0].Name != "EXISTING" || list.Secrets[1].Project == nil || *list.Secrets[1].Project != "gallery" {
		t.Fatalf("after the delete: %+v", list.Secrets)
	}
}

func TestInvalidRequestsAreExplainedWithoutRepeatingValues(t *testing.T) {
	f := newFixture(t)
	const value = "sk-live-do-not-echo"
	for name, c := range map[string]call{
		"unknown delivery":   {method: "POST", path: "/admin/global/secrets", body: map[string]any{"name": "KEY", "value": value, "delivery": "proxied"}},
		"lower-case name":    {method: "POST", path: "/admin/global/secrets", body: map[string]any{"name": "key", "value": value}},
		"forwarded, no rule": {method: "POST", path: "/admin/global/secrets", body: map[string]any{"name": "KEY", "value": value, "delivery": "forwarded"}},
		"unknown field":      {method: "POST", path: "/admin/global/secrets", body: map[string]any{"name": "KEY", "value": value, "scope": "x"}},
		"not JSON":           {method: "POST", path: "/admin/global/secrets", body: "KEY=" + value},
		"invalid project":    {method: "POST", path: "/admin/projects/Not_A_Project/secrets", body: map[string]any{"name": "KEY", "value": value}},
		"edit, no delivery":  {method: "PUT", path: "/admin/global/secrets/EXISTING", body: map[string]any{"value": value}},
		"malformed import":   {method: "POST", path: "/admin/global/import", body: map[string]any{"content": "GOOD=1\n" + value + "\n"}},
		"empty import":       {method: "POST", path: "/admin/global/import", body: map[string]any{"content": "# nothing\n"}},
		"malformed approval": {method: "POST", path: "/admin/devices", body: map[string]any{"name": "Laptop", "fingerprint": "abc"}},
		"approval, no role":  {method: "POST", path: "/admin/devices", body: map[string]any{"name": "Laptop", "fingerprint": strings.Repeat("c3", 32)}},
		"values, no names":   {method: "POST", path: "/values/blog", body: map[string]any{"names": []string{}}, credential: ptr(f.as(access.Read))},
		"malformed removal":  {method: "DELETE", path: "/admin/devices/abc"},
		"import with export": {method: "POST", path: "/admin/global/import", body: map[string]any{"content": "export KEY=" + value}},
		"two broken rules":   {method: "POST", path: "/admin/global/secrets", body: map[string]any{"name": "key", "value": ""}},
	} {
		got := f.do(c)
		if got.status != http.StatusBadRequest || got.errorCode(t) != "invalid_request" {
			t.Errorf("%s = %d %s, want 400 invalid_request", name, got.status, got.body)
		}
		if strings.Contains(got.body, value) {
			t.Errorf("%s: the answer repeats the value: %s", name, got.body)
		}
		if strings.Contains(got.body, store.ErrInvalid.Error()+":") {
			t.Errorf("%s: the answer carries the store's error prefix: %s", name, got.body)
		}
	}
	if strings.Contains(f.logs.String(), value) || strings.Contains(f.logs.String(), f.credential) {
		t.Fatalf("the log holds a value or a credential:\n%s", f.logs)
	}
	big := f.do(call{method: "POST", path: "/admin/global/import", body: map[string]any{"content": strings.Repeat("A", maxBodyBytes)}})
	if big.status != http.StatusRequestEntityTooLarge {
		t.Fatalf("an oversized body = %d", big.status)
	}
}

func TestImportCreatesAndUpdatesSecretsInOneScope(t *testing.T) {
	f := newFixture(t)
	var result struct{ Added, Updated []string }
	f.expect(call{method: "POST", path: "/admin/global/import", body: map[string]any{
		"content": "# from .env\nEXISTING=replaced\n\nBLOG_TOKEN=fresh\n",
	}}, http.StatusOK).decode(t, &result)
	if strings.Join(result.Added, ",") != "BLOG_TOKEN" || strings.Join(result.Updated, ",") != "EXISTING" {
		t.Fatalf("import = %+v", result)
	}
	f.expect(call{method: "POST", path: "/admin/projects/blog/import", body: map[string]any{"content": "BLOG_TOKEN=project\n"}}, http.StatusOK)

	var viewed secretAnswer
	f.expect(call{method: "GET", path: "/admin/global/secrets/BLOG_TOKEN"}, http.StatusOK).decode(t, &viewed)
	if *viewed.Value != "fresh" || viewed.Delivery != "host-only" {
		t.Fatalf("imported = %+v", viewed)
	}
	f.expect(call{method: "GET", path: "/admin/projects/blog/secrets/BLOG_TOKEN"}, http.StatusOK).decode(t, &viewed)
	if *viewed.Value != "project" {
		t.Fatalf("imported into the project = %+v", viewed)
	}
}

type deviceAnswer struct {
	Fingerprint, Name, Role string
	ApprovedBy              string `json:"approved_by"`
	EnrolledAt              string `json:"enrolled_at"`
	Current                 bool
}

func TestAnEnrolledDeviceApprovesAndRemovesDevices(t *testing.T) {
	f := newFixture(t)
	laptop := bytes.Repeat([]byte{2}, access.CredentialBytes)
	laptopCredential := hex.EncodeToString(laptop)
	fingerprint := access.Fingerprint(laptop)
	view := call{method: "GET", path: "/admin/global/secrets/EXISTING", credential: &laptopCredential}
	f.expect(view, http.StatusUnauthorized)

	var approved deviceAnswer
	f.expect(call{method: "POST", path: "/admin/devices", body: map[string]string{
		"name": "Laptop", "role": "manage", "fingerprint": strings.ToUpper(fingerprint[:32]) + " " + fingerprint[32:],
	}}, http.StatusCreated).decode(t, &approved)
	studio := access.Fingerprint(bytes.Repeat([]byte{1}, access.CredentialBytes))
	if approved.Fingerprint != fingerprint || approved.Role != "manage" || approved.ApprovedBy != studio || approved.Current || approved.EnrolledAt == "" {
		t.Fatalf("approved = %+v", approved)
	}
	f.expect(call{method: "POST", path: "/admin/devices", body: map[string]string{"name": "Laptop", "role": "manage", "fingerprint": fingerprint}}, http.StatusConflict)
	f.expect(view, http.StatusOK)

	var list struct{ Devices []deviceAnswer }
	f.expect(call{method: "GET", path: "/admin/devices", credential: &laptopCredential}, http.StatusOK).decode(t, &list)
	if len(list.Devices) != 2 || list.Devices[0].ApprovedBy != "root" || list.Devices[0].Current || !list.Devices[1].Current {
		t.Fatalf("devices as the laptop sees them = %+v", list.Devices)
	}

	f.expect(call{method: "DELETE", path: "/admin/devices/" + fingerprint}, http.StatusNoContent)
	f.expect(view, http.StatusUnauthorized)
	f.expect(call{method: "DELETE", path: "/admin/devices/" + fingerprint}, http.StatusNotFound)
}

func TestARenamedDeviceKeepsItsRoleAndItsPlaceholders(t *testing.T) {
	f := newFixture(t)
	raw, err := hex.DecodeString(f.as(access.Run))
	if err != nil {
		t.Fatal(err)
	}
	path := "/admin/devices/" + access.Fingerprint(raw)
	handed := f.placeholder("demo", "EXISTING")

	var renamed deviceAnswer
	f.expect(call{method: "PUT", path: path, body: map[string]string{"name": "Kitchen Mac"}}, http.StatusOK).decode(t, &renamed)
	if renamed.Name != "Kitchen Mac" || renamed.Role != "run" || renamed.Fingerprint != access.Fingerprint(raw) || renamed.Current {
		t.Fatalf("renamed = %+v", renamed)
	}
	if f.placeholder("demo", "EXISTING") != handed {
		t.Error("the device's Placeholder changed with its name")
	}

	for name, body := range map[string]any{
		"a role":       map[string]string{"name": "Kitchen Mac", "role": "manage"},
		"no name":      map[string]string{},
		"a wide name":  map[string]string{"name": strings.Repeat("a", 65)},
		"a padded one": map[string]string{"name": " Kitchen Mac "},
	} {
		if code := f.expect(call{method: "PUT", path: path, body: body}, http.StatusBadRequest).errorCode(t); code != "invalid_request" {
			t.Errorf("%s: code %q", name, code)
		}
	}
	if device, err := f.store.Device(context.Background(), access.Fingerprint(raw)); err != nil || device.Name != "Kitchen Mac" || device.Role != access.Run {
		t.Errorf("after refused edits the device is %+v, %v", device, err)
	}
	f.expect(call{method: "PUT", path: "/admin/devices/" + strings.Repeat("a1", 32), body: map[string]string{"name": "Nobody"}}, http.StatusNotFound)
	f.expect(call{method: "PUT", path: "/admin/devices/abc", body: map[string]string{"name": "Nobody"}}, http.StatusBadRequest)
}

func TestAnswersAreNeverCached(t *testing.T) {
	f := newFixture(t)
	request := httptest.NewRequest("GET", "/admin/global/secrets/EXISTING", nil)
	request.Host = knownHost
	request.Header.Set("Authorization", "Bearer "+f.credential)
	recorder := httptest.NewRecorder()
	f.handler.ServeHTTP(recorder, request)
	if recorder.Code != http.StatusOK || recorder.Header().Get("Cache-Control") != "no-store" {
		t.Fatalf("view = %d with Cache-Control %q", recorder.Code, recorder.Header().Get("Cache-Control"))
	}
}

func TestAPathOrMethodNoRouteTakesIsNotFound(t *testing.T) {
	f := newFixture(t)
	for _, c := range []call{
		{method: "GET", path: "/admin"},
		{method: "PATCH", path: "/admin/secrets"},
		{method: "POST", path: "/run/blog"},
	} {
		got := f.do(c)
		if got.status != http.StatusNotFound || got.errorCode(t) != "not_found" {
			t.Errorf("%s %s = %d %s, want 404 not_found", c.method, c.path, got.status, got.body)
		}
	}
	if !strings.Contains(f.logs.String(), `"path":"/run/blog"`) {
		t.Fatalf("the unanswered path is not in the log:\n%s", f.logs)
	}
}
