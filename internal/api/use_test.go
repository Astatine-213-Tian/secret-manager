package api

import (
	"context"
	"encoding/json"
	"io"
	"net"
	"net/http"
	"net/http/httptest"
	"reflect"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/Astatine-213-Tian/secret-manager/internal/access"
	"github.com/Astatine-213-Tian/secret-manager/internal/store"
)

const (
	forwardedValue = "forwarded-value-marker-93af"
	injectedValue  = "injected-value-marker-2be7"
	overriddenOne  = "global-value-a-project-overrides"
)

// fakeUpstream records what it is sent and answers with answer, or 200.
type fakeUpstream struct {
	*httptest.Server
	mu       sync.Mutex
	requests []*http.Request
	bodies   []string
}

func newFakeUpstream(t *testing.T, answer http.HandlerFunc) *fakeUpstream {
	t.Helper()
	u := &fakeUpstream{}
	u.Server = httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		body, _ := io.ReadAll(r.Body)
		u.mu.Lock()
		u.requests = append(u.requests, r)
		u.bodies = append(u.bodies, string(body))
		u.mu.Unlock()
		if answer != nil {
			answer(w, r)
		}
	}))
	t.Cleanup(u.Close)
	return u
}

func (u *fakeUpstream) count() int {
	u.mu.Lock()
	defer u.mu.Unlock()
	return len(u.requests)
}

func (f *fixture) add(secret store.Secret, value string) {
	f.t.Helper()
	if err := f.store.Add(context.Background(), secret, value); err != nil {
		f.t.Fatal(err)
	}
}

// forwarded stores a Forwarded Secret in project demo whose rule sends a
// bearer token to upstream.
func (f *fixture) forwarded(name, upstream string) {
	f.t.Helper()
	f.add(store.Secret{
		Project: "demo", Name: name, Delivery: store.Forwarded,
		Rule: &store.ForwardingRule{Upstream: upstream, Header: "Authorization", Template: "Bearer {value}"},
	}, forwardedValue)
}

// serve puts the fixture's handler behind a real listener, which a forward
// needs to stream. configure may adjust the server before it starts. Close
// the server before reading the fixture's log: a request is logged after its
// answer is sent.
func (f *fixture) serve(configure func(*http.Server)) *httptest.Server {
	f.t.Helper()
	server := httptest.NewUnstartedServer(f.handler)
	if configure != nil {
		configure(server.Config)
	}
	server.Start()
	f.t.Cleanup(server.Close)
	return server
}

// noValues fails the test if any stored value shows up in text.
func noValues(t *testing.T, where, text string) {
	t.Helper()
	for _, value := range []string{forwardedValue, storedValue, overriddenOne} {
		if strings.Contains(text, value) {
			t.Errorf("%s holds the value %q", where, value)
		}
	}
}

// runAnswer is the answer of /run, each Secret with exactly the fields sent.
type runAnswer struct {
	HasOwnSecrets *bool               `json:"has_own_secrets"`
	Secrets       []map[string]string `json:"secrets"`
}

// ask asks, as a device enrolled to run, what project is handed, and refuses
// an answer with a field this test does not know.
func (f *fixture) ask(project string) (runAnswer, answer) {
	f.t.Helper()
	got := f.expect(call{method: "GET", path: "/run/" + project, credential: ptr(f.as(access.Run))}, http.StatusOK)
	var decoded runAnswer
	decoder := json.NewDecoder(strings.NewReader(got.body))
	decoder.DisallowUnknownFields()
	if err := decoder.Decode(&decoded); err != nil || decoded.HasOwnSecrets == nil || decoded.Secrets == nil {
		f.t.Fatalf("/run/%s = %s (%v), want has_own_secrets and secrets alone", project, got.body, err)
	}
	return decoded, got
}

func TestADeviceEnrolledToRunLearnsWhatAProjectIsHanded(t *testing.T) {
	const (
		globalInjected = "global-injected-value-marker-51d8"
		hiddenInjected = "hidden-injected-value-marker-8a46"
		otherProjects  = "another-projects-value-marker-c3f0"
	)
	f := newFixture(t)
	f.forwarded("OPENROUTER_API_KEY", "https://openrouter.example")
	f.add(store.Secret{Name: "BLOG_TOKEN", Delivery: store.Injected}, overriddenOne)
	f.add(store.Secret{Project: "demo", Name: "BLOG_TOKEN", Delivery: store.Injected}, injectedValue)
	f.add(store.Secret{Name: "TMDB_API_TOKEN", Delivery: store.Injected}, globalInjected)
	f.add(store.Secret{
		Name: "SHARED_KEY", Delivery: store.Forwarded,
		Rule: &store.ForwardingRule{Upstream: "https://shared.example", Header: "X-Api-Key", Template: "{value}"},
	}, forwardedValue)
	f.add(store.Secret{Project: "demo", Name: "A_HOST_ONLY_KEY", Delivery: store.HostOnly}, storedValue)
	// A project's Host-only Secret keeps back the global Injected one it hides.
	f.add(store.Secret{Name: "GALLERY_API_KEY", Delivery: store.Injected}, hiddenInjected)
	f.add(store.Secret{Project: "demo", Name: "GALLERY_API_KEY", Delivery: store.HostOnly}, storedValue)
	f.add(store.Secret{Project: "blog", Name: "BLOG_ADMIN_KEY", Delivery: store.Injected}, otherProjects)

	answered, got := f.ask("demo")
	want := []map[string]string{
		{"name": "A_HOST_ONLY_KEY", "delivery": "host-only"},
		{"name": "BLOG_TOKEN", "delivery": "injected", "value": injectedValue},
		{"name": "EXISTING", "delivery": "host-only"},
		{"name": "GALLERY_API_KEY", "delivery": "host-only"},
		{"name": "OPENROUTER_API_KEY", "delivery": "forwarded", "path": "/forward/demo/OPENROUTER_API_KEY", "placeholder": f.placeholder("demo", "OPENROUTER_API_KEY")},
		{"name": "SHARED_KEY", "delivery": "forwarded", "path": "/forward/demo/SHARED_KEY", "placeholder": f.placeholder("demo", "SHARED_KEY")},
		{"name": "TMDB_API_TOKEN", "delivery": "injected", "value": globalInjected},
	}
	if !*answered.HasOwnSecrets || !reflect.DeepEqual(answered.Secrets, want) {
		t.Errorf("demo is handed %s\nwant %v", got.body, want)
	}
	// Of every value in the store, only the two Injected ones demo sees.
	noValues(t, "the answer", got.body)
	for what, text := range map[string]string{
		"another project's value":         otherProjects,
		"the value its own Secret hides":  hiddenInjected,
		"a Forwarding Rule's upstream":    "openrouter.example",
		"a Forwarding Rule's header name": "X-Api-Key",
	} {
		if strings.Contains(got.body, text) {
			t.Errorf("the answer holds %s: %s", what, got.body)
		}
	}

	// The route reads no query: naming Secrets changes nothing.
	if named := f.expect(call{method: "GET", path: "/run/demo?names=EXISTING", credential: ptr(f.as(access.Run))}, http.StatusOK); named.body != got.body {
		t.Errorf("with a query the answer is %s\nwithout one %s", named.body, got.body)
	}

	// A name no Secret is stored under sees the global ones, and is told it
	// holds none of its own.
	answered, got = f.ask("mistyped")
	want = []map[string]string{
		{"name": "BLOG_TOKEN", "delivery": "injected", "value": overriddenOne},
		{"name": "EXISTING", "delivery": "host-only"},
		{"name": "GALLERY_API_KEY", "delivery": "injected", "value": hiddenInjected},
		{"name": "SHARED_KEY", "delivery": "forwarded", "path": "/forward/mistyped/SHARED_KEY", "placeholder": f.placeholder("mistyped", "SHARED_KEY")},
		{"name": "TMDB_API_TOKEN", "delivery": "injected", "value": globalInjected},
	}
	if *answered.HasOwnSecrets || !reflect.DeepEqual(answered.Secrets, want) {
		t.Errorf("a project with no Secret of its own is handed %s\nwant %v", got.body, want)
	}

	got = f.do(call{method: "GET", path: "/run/Not_A_Project", credential: ptr(f.as(access.Run))})
	if got.status != http.StatusBadRequest || got.errorCode(t) != "invalid_request" || strings.Contains(got.body, globalInjected) {
		t.Errorf("a name that is no project = %d %s, want 400 invalid_request", got.status, got.body)
	}
	for _, value := range []string{forwardedValue, injectedValue, storedValue, overriddenOne, globalInjected, hiddenInjected, otherProjects} {
		if strings.Contains(f.logs.String(), value) {
			t.Errorf("the log holds the value %q", value)
		}
	}
}

func TestNamesAreListedWithoutValues(t *testing.T) {
	f := newFixture(t)
	f.forwarded("OPENROUTER_API_KEY", "https://openrouter.example")
	f.add(store.Secret{Project: "demo", Name: "BLOG_TOKEN", Delivery: store.Injected}, injectedValue)
	for _, role := range []access.Role{access.Run, access.Read} {
		got := f.expect(call{method: "GET", path: "/names/demo", credential: ptr(f.as(role))}, http.StatusOK)
		want := `{"has_own_secrets":true,"secrets":[{"name":"BLOG_TOKEN","delivery":"injected"},{"name":"EXISTING","delivery":"host-only"},{"name":"OPENROUTER_API_KEY","delivery":"forwarded"}]}`
		if strings.TrimSpace(got.body) != want {
			t.Errorf("as %s: %s\nwant %s", role, got.body, want)
		}
	}
}

func TestADeviceEnrolledToReadFetchesValuesByName(t *testing.T) {
	f := newFixture(t)
	f.forwarded("OPENROUTER_API_KEY", "https://openrouter.example")
	f.add(store.Secret{Name: "BLOG_TOKEN", Delivery: store.Injected}, overriddenOne)
	f.add(store.Secret{Project: "demo", Name: "BLOG_TOKEN", Delivery: store.Injected}, injectedValue)
	fetch := func(status int, names ...string) answer {
		t.Helper()
		return f.expect(call{method: "POST", path: "/values/demo", body: map[string]any{"names": names}, credential: ptr(f.as(access.Read))}, status)
	}

	var got struct{ Values map[string]string }
	fetch(http.StatusOK, "BLOG_TOKEN", "EXISTING", "OPENROUTER_API_KEY").decode(t, &got)
	want := map[string]string{"BLOG_TOKEN": injectedValue, "EXISTING": storedValue, "OPENROUTER_API_KEY": forwardedValue}
	if !reflect.DeepEqual(got.Values, want) {
		t.Errorf("values = %v, want %v", got.Values, want)
	}
	missing := fetch(http.StatusNotFound, "EXISTING", "ABSENT_ONE", "ABSENT_TWO")
	if !strings.Contains(missing.body, "ABSENT_ONE, ABSENT_TWO") || strings.Contains(missing.body, "EXISTING") {
		t.Errorf("the refusal does not name what is missing alone: %s", missing.body)
	}
	noValues(t, "the refusal", missing.body)
	noValues(t, "the log", f.logs.String())
}

func TestAStoreWithNoSecretStillAnswersAList(t *testing.T) {
	f := newFixture(t)
	if err := f.store.Delete(context.Background(), store.Global, "EXISTING"); err != nil {
		t.Fatal(err)
	}
	if _, got := f.ask("demo"); strings.Join(strings.Fields(got.body), "") != `{"has_own_secrets":false,"secrets":[]}` {
		t.Errorf("an empty store answers %s", got.body)
	}
}

func TestAForwardAttachesTheSecretAndPassesTheRestThrough(t *testing.T) {
	up := newFakeUpstream(t, func(w http.ResponseWriter, _ *http.Request) {
		w.Header().Set("X-Generation-Id", "gen-7")
		w.Header().Set("Cache-Control", "max-age=60")
		w.WriteHeader(http.StatusAccepted)
		io.WriteString(w, "taken")
	})
	f := newFixture(t, "127.0.0.1")
	f.forwarded("OPENROUTER_API_KEY", up.URL)
	service := f.serve(nil)

	// Larger than the limit on every other route's body.
	sent := strings.Repeat("x", maxBodyBytes+maxBodyBytes/2)
	request, _ := http.NewRequest("POST", service.URL+"/forward/demo/OPENROUTER_API_KEY/api/v1/files/a%2Fb?model=x&q=%20y", strings.NewReader(sent))
	request.Header.Set("Authorization", "Bearer "+f.placeholder("demo", "OPENROUTER_API_KEY"))
	request.Header.Set("X-Title", "demo")
	answer, err := http.DefaultClient.Do(request)
	if err != nil {
		t.Fatal(err)
	}
	body, _ := io.ReadAll(answer.Body)
	answer.Body.Close()
	if answer.StatusCode != http.StatusAccepted || string(body) != "taken" || answer.Header.Get("X-Generation-Id") != "gen-7" {
		t.Fatalf("answer = %d %q %v", answer.StatusCode, body, answer.Header)
	}
	if caching := answer.Header.Values("Cache-Control"); len(caching) != 1 || caching[0] != "max-age=60" {
		t.Errorf("Cache-Control = %q, want the upstream's alone", caching)
	}

	request, _ = http.NewRequest("GET", service.URL+"/forward/demo/OPENROUTER_API_KEY", nil)
	request.Header.Set("Authorization", "Bearer "+f.placeholder("demo", "OPENROUTER_API_KEY"))
	bare, err := http.DefaultClient.Do(request)
	if err != nil {
		t.Fatal(err)
	}
	bare.Body.Close()
	service.Close()

	if up.count() != 2 {
		t.Fatalf("the upstream saw %d requests", up.count())
	}
	got := up.requests[0]
	if got.Method != "POST" || got.RequestURI != "/api/v1/files/a%2Fb?model=x&q=%20y" || up.bodies[0] != sent {
		t.Errorf("the upstream saw %s %s with %d body bytes", got.Method, got.RequestURI, len(up.bodies[0]))
	}
	if values := got.Header.Values("Authorization"); len(values) != 1 || values[0] != "Bearer "+forwardedValue {
		t.Errorf("Authorization = %q, want only the Secret", values)
	}
	if got.Header.Get("X-Title") != "demo" || got.Host != strings.TrimPrefix(up.URL, "http://") {
		t.Errorf("the upstream saw Host %q and headers %v", got.Host, got.Header)
	}
	if up.requests[1].RequestURI != "/" || up.requests[1].Header.Get("Authorization") != "Bearer "+forwardedValue {
		t.Errorf("an address with no path reached %s", up.requests[1].RequestURI)
	}
	noValues(t, "the log", f.logs.String())
	if !strings.Contains(f.logs.String(), `"name":"OPENROUTER_API_KEY"`) {
		t.Errorf("the forward is not in the log:\n%s", f.logs)
	}
}

func TestAForwardIsRefusedUnlessTheSecretAndItsUpstreamAllowIt(t *testing.T) {
	elsewhere := newFakeUpstream(t, nil)
	redirecting := newFakeUpstream(t, func(w http.ResponseWriter, r *http.Request) {
		http.Redirect(w, r, elsewhere.URL+"/landing", http.StatusTemporaryRedirect)
	})
	listener, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	closed := "http://" + listener.Addr().String()
	listener.Close()

	local := newFixture(t, "127.0.0.1")
	local.forwarded("REACHABLE_KEY", elsewhere.URL)
	local.forwarded("REDIRECTED_KEY", redirecting.URL)
	local.forwarded("UNREACHABLE_KEY", closed)
	local.add(store.Secret{Project: "demo", Name: "INJECTED_TOKEN", Delivery: store.Injected}, injectedValue)
	local.add(store.Secret{
		Project: "demo", Name: "COOKIE_KEY", Delivery: store.Forwarded,
		Rule: &store.ForwardingRule{Upstream: elsewhere.URL, Header: "Cookie", Template: "session={value}"},
	}, forwardedValue)
	strict := newFixture(t)
	strict.forwarded("PLAIN_HTTP_KEY", elsewhere.URL)

	for name, tc := range map[string]struct {
		fixture *fixture
		call    call
		status  int
		code    string
	}{
		"a Host-only Secret":          {local, call{path: "/forward/demo/EXISTING/v1/models"}, http.StatusForbidden, "not_forwarded"},
		"an Injected Secret":          {local, call{path: "/forward/demo/INJECTED_TOKEN/v1/models"}, http.StatusForbidden, "not_forwarded"},
		"a missing Secret":            {local, call{path: "/forward/demo/ABSENT_ONE/v1/models"}, http.StatusNotFound, "not_found"},
		"a name that is not a Secret": {local, call{path: "/forward/demo/lower_case/v1/models"}, http.StatusBadRequest, "invalid_request"},
		"plain HTTP to another host":  {strict, call{path: "/forward/demo/PLAIN_HTTP_KEY/v1/models"}, http.StatusForbidden, "plain_http_refused"},
		"a redirect":                  {local, call{path: "/forward/demo/REDIRECTED_KEY/v1/models"}, http.StatusBadGateway, "redirect_refused"},
		"an upstream that is down":    {local, call{path: "/forward/demo/UNREACHABLE_KEY/v1/models"}, http.StatusBadGateway, "upstream_unreachable"},
		"a web page":                  {local, call{path: "/forward/demo/REDIRECTED_KEY/v1/models", headers: map[string]string{"Origin": "https://evil.example"}}, http.StatusForbidden, "origin_refused"},
		"an unknown Host":             {local, call{path: "/forward/demo/REDIRECTED_KEY/v1/models", host: "evil.example"}, http.StatusForbidden, "host_refused"},
		"a web page asking delivery":  {local, call{method: "GET", path: "/run/demo", headers: map[string]string{"Origin": "https://evil.example"}}, http.StatusForbidden, "origin_refused"},
		// What a page's image or link sends: a GET with no Origin and no key.
		"a request without the key's header": {local, call{method: "GET", path: "/forward/demo/REACHABLE_KEY/v1/models", credential: ptr("")}, http.StatusUnauthorized, "placeholder_required"},
		"the same for a Secret that is not":  {local, call{method: "GET", path: "/forward/demo/ABSENT_ONE/v1/models", credential: ptr("")}, http.StatusUnauthorized, "placeholder_required"},
		"a made-up Placeholder":              {local, call{path: "/forward/demo/REACHABLE_KEY/v1/models", credential: ptr(strings.Repeat("0", 64))}, http.StatusUnauthorized, "placeholder_required"},
		"another Secret's Placeholder":       {local, call{path: "/forward/demo/REACHABLE_KEY/v1/models", credential: ptr(local.placeholder("demo", "REDIRECTED_KEY"))}, http.StatusUnauthorized, "placeholder_required"},
		"the Placeholder in another header":  {local, call{path: "/forward/demo/REACHABLE_KEY/v1/models", credential: ptr(""), headers: map[string]string{"X-Other": local.placeholder("demo", "REACHABLE_KEY")}}, http.StatusBadRequest, "header_missing"},
		"a rule on a header a page sends":    {local, call{method: "GET", path: "/forward/demo/COOKIE_KEY/v1/models", headers: map[string]string{"Cookie": "session=x"}}, http.StatusForbidden, "header_refused"},
		"a Device Credential":                {local, call{path: "/forward/demo/REACHABLE_KEY/v1/models", credential: &local.credential}, http.StatusForbidden, "device_credential_refused"},
		"TRACE, which an upstream echoes":    {local, call{method: "TRACE", path: "/forward/demo/REACHABLE_KEY/v1/models"}, http.StatusNotFound, "not_found"},
		"CONNECT, whose path is not cleaned": {local, call{method: "CONNECT", path: "/forward/demo//REACHABLE_KEY"}, http.StatusNotFound, "not_found"},
	} {
		if tc.call.method == "" {
			tc.call.method = "POST"
		}
		if tc.call.credential == nil {
			name, _, _ := strings.Cut(strings.TrimPrefix(tc.call.path, "/forward/demo/"), "/")
			tc.call.credential = ptr(tc.fixture.placeholder("demo", name))
		}
		tc.call.body = `{"prompt":"x"}`
		got := tc.fixture.do(tc.call)
		if got.status != tc.status || got.errorCode(t) != tc.code {
			t.Errorf("%s = %d %s, want %d %s", name, got.status, got.body, tc.status, tc.code)
		}
		for _, value := range []string{forwardedValue, injectedValue, storedValue} {
			if strings.Contains(got.body, value) {
				t.Errorf("%s: the refusal holds the value %q", name, value)
			}
		}
	}
	if elsewhere.count() != 0 {
		t.Fatalf("a refused forward still sent %d requests", elsewhere.count())
	}
	for _, logs := range []string{local.logs.String(), strict.logs.String()} {
		noValues(t, "the log", logs)
	}
}

func TestAForwardedCallOutlastsTheServersTimeLimits(t *testing.T) {
	const limit = 150 * time.Millisecond
	up := newFakeUpstream(t, func(w http.ResponseWriter, _ *http.Request) {
		io.WriteString(w, "first ")
		w.(http.Flusher).Flush()
		time.Sleep(3 * limit)
		io.WriteString(w, "second")
	})
	f := newFixture(t, "127.0.0.1")
	f.forwarded("OPENROUTER_API_KEY", up.URL)
	service := f.serve(func(server *http.Server) {
		server.ReadTimeout = limit
		server.WriteTimeout = limit
	})

	// The body arrives in two parts, the second after the read limit.
	body, send := io.Pipe()
	go func() {
		io.WriteString(send, "slow ")
		time.Sleep(3 * limit)
		io.WriteString(send, "body")
		send.Close()
	}()
	request, _ := http.NewRequest("POST", service.URL+"/forward/demo/OPENROUTER_API_KEY/api/v1/chat/completions", body)
	request.Header.Set("Authorization", "Bearer "+f.placeholder("demo", "OPENROUTER_API_KEY"))
	answer, err := http.DefaultClient.Do(request)
	if err != nil {
		t.Fatal(err)
	}
	defer answer.Body.Close()
	got, err := io.ReadAll(answer.Body)
	if err != nil || string(got) != "first second" {
		t.Fatalf("answer = %q, %v", got, err)
	}
	if up.count() != 1 || up.bodies[0] != "slow body" {
		t.Fatalf("the upstream read %q", up.bodies)
	}
}

func TestACallerThatLeavesBeforeTheAnswerIsRecordedAndNotAFailure(t *testing.T) {
	reached, ended := make(chan struct{}), make(chan struct{})
	up := newFakeUpstream(t, func(_ http.ResponseWriter, r *http.Request) {
		close(reached)
		<-r.Context().Done()
		close(ended)
	})
	f := newFixture(t, "127.0.0.1")
	f.forwarded("OPENROUTER_API_KEY", up.URL)
	service := f.serve(nil)

	ctx, leave := context.WithCancel(context.Background())
	request, _ := http.NewRequestWithContext(ctx, "GET", service.URL+"/forward/demo/OPENROUTER_API_KEY/api/v1/models", nil)
	request.Header.Set("Authorization", "Bearer "+f.placeholder("demo", "OPENROUTER_API_KEY"))
	go func() {
		<-reached
		leave()
	}()
	if answer, err := http.DefaultClient.Do(request); err == nil {
		answer.Body.Close()
		t.Fatalf("the caller left, yet was answered %d", answer.StatusCode)
	}
	select {
	case <-ended:
	case <-time.After(10 * time.Second):
		t.Fatal("the upstream request outlived its caller")
	}
	service.Close()
	if logs := f.logs.String(); !strings.Contains(logs, `"status":499`) || strings.Contains(logs, "request failed") || strings.Contains(logs, "forward failed") {
		t.Fatalf("the log does not record a caller that left:\n%s", logs)
	}
}
