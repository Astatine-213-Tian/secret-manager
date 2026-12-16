package forward

import (
	"bufio"
	"context"
	"crypto/tls"
	"crypto/x509"
	"errors"
	"io"
	"log/slog"
	"net"
	"net/http"
	"net/http/httptest"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/Astatine-213-Tian/secret-manager/internal/store"
)

const (
	credential  = "real-credential-marker-51d0"
	placeholder = "placeholder-the-caller-holds"
)

// received is one request as an upstream saw it.
type received struct {
	method, host, requestURI, body string
	header                         http.Header
}

// upstream is a fake upstream that records every request it is sent.
type upstream struct {
	*httptest.Server
	mu       sync.Mutex
	requests []received
}

func (u *upstream) seen() []received {
	u.mu.Lock()
	defer u.mu.Unlock()
	return append([]received(nil), u.requests...)
}

// newUpstream starts a fake upstream, over HTTPS when secure is set. answer
// writes its response; nil answers 200 with an empty body.
func newUpstream(t *testing.T, secure bool, answer http.HandlerFunc) *upstream {
	t.Helper()
	u := &upstream{}
	u.Server = httptest.NewUnstartedServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		body, _ := io.ReadAll(r.Body)
		u.mu.Lock()
		u.requests = append(u.requests, received{r.Method, r.Host, r.RequestURI, string(body), r.Header.Clone()})
		u.mu.Unlock()
		if answer != nil {
			answer(w, r)
		}
	}))
	if secure {
		u.EnableHTTP2 = true
		u.StartTLS()
	} else {
		u.Start()
	}
	t.Cleanup(u.Close)
	return u
}

// newForwarder returns a Forwarder that trusts the certificates of the given
// HTTPS upstreams, as the real one trusts the system's roots.
func newForwarder(localHosts []string, trusted ...*upstream) *Forwarder {
	f := New(localHosts, slog.New(slog.DiscardHandler))
	roots := x509.NewCertPool()
	for _, u := range trusted {
		roots.AddCert(u.Certificate())
	}
	f.transport.TLSClientConfig = &tls.Config{RootCAs: roots}
	return f
}

func bearer(u *upstream) store.ForwardingRule {
	return store.ForwardingRule{Upstream: u.URL, Header: "Authorization", Template: "Bearer {value}"}
}

// ask is a request as a consumer of a bearer key sends it: the Placeholder
// where the key goes.
func ask(method, target string, body io.Reader) *http.Request {
	request := httptest.NewRequest(method, target, body)
	request.Header.Set("Authorization", "Bearer "+placeholder)
	return request
}

func TestTheUpstreamGetsTheCredentialAndTheRestOfTheRequestUnchanged(t *testing.T) {
	up := newUpstream(t, true, func(w http.ResponseWriter, _ *http.Request) {
		w.Header().Set("X-Generation-Id", "gen-1")
		w.WriteHeader(http.StatusCreated)
		io.WriteString(w, "made")
	})
	request := ask("POST", "/api/v1/files/a%2Fb?model=x&q=%20y", strings.NewReader("the body"))
	request.Host = "vault:800"
	request.Header.Add("authorization", "Bearer a-second-line")
	request.Header.Set("X-Title", "demo")
	request.Header.Set("Connection", "X-Hop, Upgrade")
	request.Header.Set("X-Hop", "1")
	request.Header.Set("Upgrade", "websocket")
	request.Header.Set("X-Forwarded-For", "100.64.0.9")
	added := []string{"Tailscale-User-Login", "Tailscale-User-Name", "Cf-Connecting-Ip", "Cdn-Loop", "X-Real-Ip", "True-Client-Ip", "Via", "X-Forwarded-Port"}
	for _, name := range added {
		request.Header.Set(name, "who called")
	}
	answer := httptest.NewRecorder()

	if err := newForwarder(nil, up).Forward(answer, request, bearer(up), credential); err != nil {
		t.Fatal(err)
	}
	if answer.Code != http.StatusCreated || answer.Body.String() != "made" || answer.Header().Get("X-Generation-Id") != "gen-1" {
		t.Errorf("answer = %d %q %v", answer.Code, answer.Body, answer.Header())
	}
	requests := up.seen()
	if len(requests) != 1 {
		t.Fatalf("the upstream saw %d requests", len(requests))
	}
	got := requests[0]
	if values := got.header.Values("Authorization"); len(values) != 1 || values[0] != "Bearer "+credential {
		t.Errorf("Authorization = %q, want only the credential", values)
	}
	if got.method != "POST" || got.requestURI != "/api/v1/files/a%2Fb?model=x&q=%20y" || got.body != "the body" {
		t.Errorf("the upstream saw %s %s with body %q", got.method, got.requestURI, got.body)
	}
	if want := strings.TrimPrefix(up.URL, "https://"); got.host != want {
		t.Errorf("Host = %q, want the upstream's %q", got.host, want)
	}
	if got.header.Get("X-Title") != "demo" {
		t.Errorf("a header of the caller's was dropped: %v", got.header)
	}
	// Accept-Encoding: the caller sent none, and one added here would have
	// the answer unpacked on its way back.
	for _, name := range append(added, "X-Hop", "Upgrade", "Connection", "X-Forwarded-For", "Accept-Encoding") {
		if value := got.header.Get(name); value != "" {
			t.Errorf("%s reached the upstream as %q", name, value)
		}
	}
}

func TestARequestWithoutTheRulesHeaderIsRefused(t *testing.T) {
	up := newUpstream(t, true, nil)
	for name, request := range map[string]*http.Request{
		"no header":         httptest.NewRequest("GET", "/api/v1/key", nil),
		"an empty header":   httptest.NewRequest("GET", "/api/v1/key", nil),
		"another header":    httptest.NewRequest("GET", "/api/v1/key", nil),
		"what a page sends": httptest.NewRequest("GET", "/api/v1/key", nil),
	} {
		switch name {
		case "an empty header":
			request.Header.Set("Authorization", "")
		case "another header":
			request.Header.Set("X-Api-Key", placeholder)
		case "what a page sends":
			request.Header.Set("Accept", "image/avif,image/webp,*/*")
			request.Header.Set("Referer", "https://page.example/")
		}
		answer := httptest.NewRecorder()
		if err := newForwarder(nil, up).Forward(answer, request, bearer(up), credential); !errors.Is(err, ErrHeaderMissing) {
			t.Errorf("%s: %v", name, err)
		}
		if answer.Body.Len() != 0 || answer.Flushed {
			t.Errorf("%s: something was written: %q", name, answer.Body)
		}
	}
	if got := up.seen(); len(got) != 0 {
		t.Fatalf("the upstream was sent %d requests", len(got))
	}
}

func TestARuleOnAHeaderABrowserSendsIsRefused(t *testing.T) {
	up := newUpstream(t, true, nil)
	// What a page's link to the Forwarding Address arrives with.
	page := func() *http.Request {
		request := httptest.NewRequest("GET", "/api/v1/key", nil)
		request.Header.Set("Cookie", "session=set-by-another-service-on-this-host")
		request.Header.Set("Accept", "text/html,*/*")
		request.Header.Set("Accept-Language", "en")
		request.Header.Set("User-Agent", "a browser")
		request.Header.Set("Sec-GPC", "1")
		request.Header.Set("If-None-Match", `"etag"`)
		return request
	}
	for _, header := range []string{"Cookie", "cookie", "Accept", "Accept-Language", "User-Agent", "Sec-GPC", "If-None-Match"} {
		rule := store.ForwardingRule{Upstream: up.URL, Header: header, Template: "{value}"}
		if err := newForwarder(nil, up).Forward(httptest.NewRecorder(), page(), rule, credential); !errors.Is(err, ErrBrowserHeader) {
			t.Errorf("a rule on %s: %v", header, err)
		}
	}
	if got := up.seen(); len(got) != 0 {
		t.Fatalf("the upstream was sent %d requests", len(got))
	}
}

func TestNoProxyStandsBetweenTheSecretAndItsUpstream(t *testing.T) {
	// Asserted on the transport: a loopback upstream never goes through a
	// proxy, so no request to a fake one can show the difference.
	if newForwarder(nil).transport.Proxy != nil {
		t.Fatal("the Forwarder would send through a proxy the environment names")
	}
}

func TestARuleCanAttachAnyHeader(t *testing.T) {
	up := newUpstream(t, true, nil)
	rule := store.ForwardingRule{Upstream: up.URL, Header: "x-api-key", Template: "{value}"}
	request := httptest.NewRequest("GET", "/3/movie/11", nil)
	request.Header.Set("X-Api-Key", placeholder)
	request.Header.Set("Authorization", "Bearer something-else")
	if err := newForwarder(nil, up).Forward(httptest.NewRecorder(), request, rule, credential); err != nil {
		t.Fatal(err)
	}
	got := up.seen()[0].header
	if values := got.Values("X-Api-Key"); len(values) != 1 || values[0] != credential {
		t.Errorf("X-Api-Key = %q", values)
	}
	if got.Get("Authorization") != "Bearer something-else" {
		t.Errorf("a header the rule does not attach was changed: %q", got.Get("Authorization"))
	}
}

func TestARequestGoesToTheRulesUpstreamWhereverItPoints(t *testing.T) {
	up := newUpstream(t, true, nil)
	elsewhere := newUpstream(t, true, nil)
	other := strings.TrimPrefix(elsewhere.URL, "https://")
	forwarder := newForwarder(nil, up, elsewhere)

	attempts := map[string]*http.Request{
		"an absolute request target": ask("GET", elsewhere.URL+"/steal", nil),
		"a path naming a host":       ask("GET", "//"+other+"/steal", nil),
		"a path with a user part":    ask("GET", "/@"+other+"/steal", nil),
		"a Host header":              ask("GET", "/steal", nil),
		"forwarding headers":         ask("GET", "/steal", nil),
	}
	attempts["a Host header"].Host = other
	attempts["forwarding headers"].Header.Set("X-Forwarded-Host", other)
	attempts["forwarding headers"].Header.Set("Forwarded", "host="+other)
	for name, request := range attempts {
		if err := forwarder.Forward(httptest.NewRecorder(), request, bearer(up), credential); err != nil {
			t.Errorf("%s: %v", name, err)
		}
	}
	if got := elsewhere.seen(); len(got) != 0 {
		t.Fatalf("another host was sent %d requests: %+v", len(got), got)
	}
	requests := up.seen()
	if len(requests) != len(attempts) {
		t.Fatalf("the rule's upstream saw %d of %d requests", len(requests), len(attempts))
	}
	for _, got := range requests {
		if got.host != strings.TrimPrefix(up.URL, "https://") || got.header.Get("Authorization") != "Bearer "+credential {
			t.Errorf("the upstream saw Host %q and Authorization %q", got.host, got.header.Get("Authorization"))
		}
	}
}

func TestPlainHTTPIsRefusedUnlessTheHostIsALocalUpstream(t *testing.T) {
	up := newUpstream(t, false, nil)
	request := func() *http.Request { return ask("GET", "/v1/models", nil) }

	answer := httptest.NewRecorder()
	err := newForwarder(nil).Forward(answer, request(), bearer(up), credential)
	if !errors.Is(err, ErrPlainHTTP) {
		t.Fatalf("plain HTTP to an unlisted host: %v", err)
	}
	err = newForwarder([]string{"upstream.example", "127.0.0.10"}).Forward(answer, request(), bearer(up), credential)
	if !errors.Is(err, ErrPlainHTTP) {
		t.Fatalf("plain HTTP with other hosts listed: %v", err)
	}
	if len(up.seen()) != 0 || answer.Body.Len() != 0 || answer.Flushed {
		t.Fatalf("a refused forward sent %d requests and wrote %q", len(up.seen()), answer.Body)
	}

	if err := newForwarder([]string{" 127.0.0.1 "}).Forward(answer, request(), bearer(up), credential); err != nil {
		t.Fatalf("plain HTTP to a local host: %v", err)
	}
	if got := up.seen(); len(got) != 1 || got[0].header.Get("Authorization") != "Bearer "+credential {
		t.Fatalf("the local upstream saw %+v", got)
	}

	other := store.ForwardingRule{Upstream: "ftp://127.0.0.1", Header: "Authorization", Template: "{value}"}
	if err := newForwarder([]string{"127.0.0.1"}).Forward(answer, request(), other, credential); err == nil {
		t.Fatal("an upstream that is neither http nor https was accepted")
	}
}

func TestARedirectIsRefusedAndNeverFollowed(t *testing.T) {
	elsewhere := newUpstream(t, true, nil)
	for _, status := range []int{300, 301, 302, 303, 305, 307, 308} {
		up := newUpstream(t, true, func(w http.ResponseWriter, r *http.Request) {
			http.Redirect(w, r, elsewhere.URL+"/landing", status)
		})
		answer := httptest.NewRecorder()
		err := newForwarder(nil, up, elsewhere).Forward(answer, ask("POST", "/v1/go", strings.NewReader("body")), bearer(up), credential)
		var redirect *RedirectError
		if !errors.As(err, &redirect) || redirect.Status != status || redirect.Location != elsewhere.URL+"/landing" {
			t.Errorf("%d: %v", status, err)
		}
		if answer.Body.Len() != 0 || answer.Header().Get("Location") != "" {
			t.Errorf("%d: the redirect was passed on: %q %v", status, answer.Body, answer.Header())
		}
	}
	if got := elsewhere.seen(); len(got) != 0 {
		t.Fatalf("the redirect's target was sent %d requests", len(got))
	}

	unchanged := newUpstream(t, true, func(w http.ResponseWriter, _ *http.Request) { w.WriteHeader(http.StatusNotModified) })
	answer := httptest.NewRecorder()
	if err := newForwarder(nil, unchanged).Forward(answer, ask("GET", "/v1/go", nil), bearer(unchanged), credential); err != nil || answer.Code != http.StatusNotModified {
		t.Fatalf("304 is not a redirect: %v, %d", err, answer.Code)
	}
}

func TestAnUpstreamThatDoesNotAnswerIsReportedBeforeAnythingIsWritten(t *testing.T) {
	listener, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	closed := "https://" + listener.Addr().String()
	listener.Close()
	untrusted := newUpstream(t, true, nil)

	for name, rule := range map[string]store.ForwardingRule{
		"nothing listens":            {Upstream: closed, Header: "Authorization", Template: "Bearer {value}"},
		"an untrusted certificate":   bearer(untrusted),
		"a name that does not exist": {Upstream: "https://no-such-host.invalid", Header: "Authorization", Template: "Bearer {value}"},
	} {
		answer := httptest.NewRecorder()
		err := newForwarder(nil).Forward(answer, ask("GET", "/v1/models", nil), rule, credential)
		if !errors.Is(err, ErrUnreachable) {
			t.Errorf("%s: %v", name, err)
		}
		if err != nil && strings.Contains(err.Error(), credential) {
			t.Errorf("%s: the error repeats the credential", name)
		}
		if answer.Body.Len() != 0 || answer.Flushed {
			t.Errorf("%s: something was written: %q", name, answer.Body)
		}
	}
	if got := untrusted.seen(); len(got) != 0 {
		t.Fatalf("an upstream with an untrusted certificate was sent %d requests", len(got))
	}
}

// front serves a Forwarder the way the service does, so a test can read the
// answer as it arrives.
func front(t *testing.T, forwarder *Forwarder, rule store.ForwardingRule) *httptest.Server {
	t.Helper()
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if err := forwarder.Forward(w, r, rule, credential); err != nil && !errors.Is(err, context.Canceled) {
			t.Errorf("Forward: %v", err)
		}
	}))
	t.Cleanup(server.Close)
	return server
}

func TestTheAnswerArrivesAsTheUpstreamSendsIt(t *testing.T) {
	proceed := make(chan struct{})
	up := newUpstream(t, true, func(w http.ResponseWriter, _ *http.Request) {
		w.Header().Set("Content-Type", "text/event-stream")
		io.WriteString(w, "data: first\n\n")
		w.(http.Flusher).Flush()
		<-proceed
		io.WriteString(w, "data: second\n\n")
	})
	server := front(t, newForwarder(nil, up), bearer(up))

	request, _ := http.NewRequest("POST", server.URL+"/api/v1/chat/completions", strings.NewReader(`{"stream":true}`))
	request.Header.Set("Authorization", "Bearer "+placeholder)
	answer, err := http.DefaultClient.Do(request)
	if err != nil {
		t.Fatal(err)
	}
	defer answer.Body.Close()
	lines := bufio.NewReader(answer.Body)
	// The upstream is still holding the second event when the first is read.
	if line, err := lines.ReadString('\n'); err != nil || line != "data: first\n" {
		t.Fatalf("first event = %q, %v", line, err)
	}
	close(proceed)
	rest, err := io.ReadAll(lines)
	if err != nil || string(rest) != "\ndata: second\n\n" {
		t.Fatalf("the rest = %q, %v", rest, err)
	}
}

func TestACallerThatLeavesEndsTheUpstreamRequest(t *testing.T) {
	ended := make(chan struct{})
	up := newUpstream(t, true, func(w http.ResponseWriter, r *http.Request) {
		io.WriteString(w, "started")
		w.(http.Flusher).Flush()
		<-r.Context().Done()
		close(ended)
	})
	server := front(t, newForwarder(nil, up), bearer(up))

	ctx, leave := context.WithCancel(context.Background())
	request, _ := http.NewRequestWithContext(ctx, "GET", server.URL+"/api/v1/chat/completions", nil)
	request.Header.Set("Authorization", "Bearer "+placeholder)
	answer, err := http.DefaultClient.Do(request)
	if err != nil {
		t.Fatal(err)
	}
	defer answer.Body.Close()
	if _, err := io.ReadFull(answer.Body, make([]byte, len("started"))); err != nil {
		t.Fatal(err)
	}
	leave()
	select {
	case <-ended:
	case <-time.After(10 * time.Second):
		t.Fatal("the upstream request outlived its caller")
	}
}
