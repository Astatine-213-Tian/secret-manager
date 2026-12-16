// Package forward sends a request on to a Forwarded Secret's upstream with the
// Secret attached. It hides the attaching, the pinning of the destination to
// the Forwarding Rule's upstream, the refusal of plain HTTP and of redirects,
// and the streaming of the answer.
package forward

import (
	"context"
	"errors"
	"fmt"
	"log"
	"log/slog"
	"net/http"
	"net/http/httputil"
	"net/url"
	"strings"

	"github.com/Astatine-213-Tian/secret-manager/internal/store"
)

var (
	// ErrPlainHTTP refuses a rule whose upstream is plain HTTP on a host the
	// service was not told is local: the Secret would cross a network
	// unencrypted, to a host nothing has identified.
	ErrPlainHTTP = errors.New("the upstream is plain HTTP and not a local host")
	// ErrHeaderMissing refuses a request that lacks the header the rule
	// attaches. A consumer of the key always sends it, holding the
	// Placeholder; a web page cannot, so a page cannot spend the Secret.
	ErrHeaderMissing = errors.New("the request does not carry the header the Forwarding Rule attaches")
	// ErrBrowserHeader refuses a rule whose header a web page's request can
	// carry, which would undo ErrHeaderMissing.
	ErrBrowserHeader = errors.New("the Forwarding Rule attaches a header a browser sends for a web page")
	// ErrUnreachable wraps a failure to get an answer from the upstream.
	ErrUnreachable = errors.New("the upstream could not be reached")
)

// RedirectError refuses an upstream's redirect: any 3xx answer but 304.
// Following it would send the Secret wherever the upstream points.
type RedirectError struct {
	Status   int
	Location string
}

func (e *RedirectError) Error() string {
	return fmt.Sprintf("the upstream answered %d with a redirect to %q", e.Status, e.Location)
}

type Forwarder struct {
	transport  *http.Transport
	localHosts map[string]bool
	errorLog   *log.Logger
}

// New returns a Forwarder. localHosts are the hosts a Forwarding Rule
// may name over plain HTTP; every other upstream must be HTTPS.
func New(localHosts []string, logger *slog.Logger) *Forwarder {
	transport := http.DefaultTransport.(*http.Transport).Clone()
	// A proxy named by the environment would stand between the Secret and
	// the rule's upstream.
	transport.Proxy = nil
	// The caller's Accept-Encoding is the upstream's to answer; the transport
	// must not ask for gzip on its own and unpack the answer.
	transport.DisableCompression = true
	local := map[string]bool{}
	for _, host := range localHosts {
		if host = canonicalHost(host); host != "" {
			local[host] = true
		}
	}
	return &Forwarder{transport: transport, localHosts: local, errorLog: slog.NewLogLogger(logger.Handler(), slog.LevelWarn)}
}

func canonicalHost(host string) string {
	return strings.ToLower(strings.TrimSuffix(strings.TrimSpace(host), "."))
}

// Forward sends request to rule's upstream with credential in place of the
// rule's header, and streams the answer to w. Of request it keeps the method,
// the URL's path and query, the other headers and the body; where the request
// was addressed plays no part in where it goes.
//
// An error means nothing was written to w. Once the answer has begun, a
// failure aborts the connection the way net/http does, by panicking with
// http.ErrAbortHandler.
func (f *Forwarder) Forward(w http.ResponseWriter, request *http.Request, rule store.ForwardingRule, credential string) error {
	upstream, err := f.upstream(rule)
	if err != nil {
		return err
	}
	if browserSends(rule.Header) {
		return ErrBrowserHeader
	}
	if request.Header.Get(rule.Header) == "" {
		return ErrHeaderMissing
	}
	// No protocol switch: after one the connection carries bytes this
	// package no longer reads.
	request = request.Clone(request.Context())
	request.Header.Del("Upgrade")
	var failure error
	proxy := &httputil.ReverseProxy{
		Transport:     f.transport,
		FlushInterval: -1,
		ErrorLog:      f.errorLog,
		Rewrite: func(r *httputil.ProxyRequest) {
			r.Out.URL = &url.URL{
				Scheme:   upstream.Scheme,
				Host:     upstream.Host,
				Path:     r.In.URL.Path,
				RawPath:  r.In.URL.RawPath,
				RawQuery: r.In.URL.RawQuery,
			}
			r.Out.Host = upstream.Host
			for name := range r.Out.Header {
				if proxyAdds(name) {
					r.Out.Header.Del(name)
				}
			}
			r.Out.Header.Set(rule.Header, rule.HeaderValue(credential))
		},
		ModifyResponse: func(answer *http.Response) error {
			if answer.StatusCode/100 == 3 && answer.StatusCode != http.StatusNotModified {
				return &RedirectError{Status: answer.StatusCode, Location: answer.Header.Get("Location")}
			}
			return nil
		},
		ErrorHandler: func(_ http.ResponseWriter, _ *http.Request, err error) { failure = err },
	}
	proxy.ServeHTTP(w, request)

	var redirect *RedirectError
	switch {
	case failure == nil:
		return nil
	case errors.As(failure, &redirect):
		return redirect
	case request.Context().Err() != nil:
		return context.Cause(request.Context())
	default:
		return fmt.Errorf("%w: %w", ErrUnreachable, failure)
	}
}

// browserSends reports whether a browser puts header on a page's request by
// itself, or lets the page set it on a request that carries no Origin. A
// cookie for one service on a host goes to every port of that host.
func browserSends(header string) bool {
	name := strings.ToLower(header)
	switch name {
	case "accept", "accept-encoding", "accept-language", "cache-control", "connection", "content-language",
		"content-length", "content-type", "cookie", "dnt", "host", "pragma", "priority", "range", "referer",
		"upgrade-insecure-requests", "user-agent":
		return true
	}
	return strings.HasPrefix(name, "sec-") || strings.HasPrefix(name, "if-")
}

// proxyAdds reports whether header is one the proxy in front of the service
// adds to say who called: the caller's address, or the login it proved itself
// to that proxy with. Neither is the upstream's business.
func proxyAdds(header string) bool {
	name := strings.ToLower(header)
	switch name {
	case "cdn-loop", "true-client-ip", "via", "x-real-ip":
		return true
	}
	return strings.HasPrefix(name, "cf-") || strings.HasPrefix(name, "tailscale-") || strings.HasPrefix(name, "x-forwarded-")
}

// upstream returns the scheme and host a rule sends to, or the reason it may
// not be sent to.
func (f *Forwarder) upstream(rule store.ForwardingRule) (*url.URL, error) {
	upstream, err := url.Parse(rule.Upstream)
	if err != nil || upstream.Host == "" {
		return nil, errors.New("the Forwarding Rule's upstream is not a scheme and host")
	}
	switch upstream.Scheme {
	case "https":
	case "http":
		if !f.localHosts[canonicalHost(upstream.Hostname())] {
			return nil, ErrPlainHTTP
		}
	default:
		return nil, errors.New("the Forwarding Rule's upstream is neither http nor https")
	}
	return upstream, nil
}
