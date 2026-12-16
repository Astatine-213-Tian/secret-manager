package api

import (
	"context"
	"errors"
	"fmt"
	"net/http"
	"net/url"
	"strings"
	"time"

	"github.com/Astatine-213-Tian/secret-manager/internal/access"
	"github.com/Astatine-213-Tian/secret-manager/internal/forward"
	"github.com/Astatine-213-Tian/secret-manager/internal/store"
)

// statusCallerGone records a forwarded request whose caller left before the
// upstream answered. Nobody receives it.
const statusCallerGone = 499

// namedBody is a Secret a project sees, without its value.
type namedBody struct {
	Name     string `json:"name"`
	Delivery string `json:"delivery"`
}

// namesBody answers for a project: every Secret it sees, sorted by name.
// HasOwnSecrets is false for a name no Secret is stored under, which is how a
// caller tells a mistyped project from one that uses only global Secrets.
type namesBody struct {
	HasOwnSecrets bool        `json:"has_own_secrets"`
	Secrets       []namedBody `json:"secrets"`
}

func (s *server) askNames(w http.ResponseWriter, r *http.Request, _ access.Caller) error {
	seen, err := s.store.ResolveAll(r.Context(), r.PathValue("project"))
	if err != nil {
		return err
	}
	answer := namesBody{Secrets: make([]namedBody, 0, len(seen))}
	for _, secret := range seen {
		answer.HasOwnSecrets = answer.HasOwnSecrets || secret.Project != store.Global
		answer.Secrets = append(answer.Secrets, namedBody{Name: secret.Name, Delivery: string(secret.Delivery)})
	}
	return writeJSON(w, http.StatusOK, answer)
}

// deliveredBody is what a development machine is handed for one Secret: Path
// and Placeholder when it is Forwarded, Value when it is Injected, neither
// when it is Host-only.
type deliveredBody struct {
	namedBody
	// Path is where on this service the caller sends requests that need the
	// Secret. The caller knows the address it reached the service by; behind
	// a proxy the service does not.
	Path        string `json:"path,omitempty"`
	Placeholder string `json:"placeholder,omitempty"`
	Value       string `json:"value,omitempty"`
}

type runBody struct {
	HasOwnSecrets bool            `json:"has_own_secrets"`
	Secrets       []deliveredBody `json:"secrets"`
}

func (s *server) askDelivery(w http.ResponseWriter, r *http.Request, caller access.Caller) error {
	project := r.PathValue("project")
	seen, err := s.store.ResolveAll(r.Context(), project)
	if err != nil {
		return err
	}
	answer := runBody{Secrets: make([]deliveredBody, 0, len(seen))}
	for _, secret := range seen {
		answer.HasOwnSecrets = answer.HasOwnSecrets || secret.Project != store.Global
		body := deliveredBody{namedBody: namedBody{Name: secret.Name, Delivery: string(secret.Delivery)}}
		switch secret.Delivery {
		case store.Forwarded:
			body.Path = "/forward/" + project + "/" + secret.Name
			if body.Placeholder, err = s.store.Placeholder(r.Context(), caller.Fingerprint, project, secret.Name); err != nil {
				return err
			}
		case store.Injected:
			// The one Delivery whose value is decrypted here.
			if body.Value, err = secret.Value(); err != nil {
				return err
			}
		}
		answer.Secrets = append(answer.Secrets, body)
	}
	return writeJSON(w, http.StatusOK, answer)
}

// fetchValues answers with the value a project sees under each name, whatever
// its Delivery, or with none when any is missing.
func (s *server) fetchValues(w http.ResponseWriter, r *http.Request, _ access.Caller) error {
	var request struct {
		Names []string `json:"names"`
	}
	if err := readJSON(r, &request); err != nil {
		return err
	}
	project := r.PathValue("project")
	if len(request.Names) == 0 {
		return badRequest("Name at least one Secret.")
	}
	values, missing := map[string]string{}, []string{}
	for _, name := range request.Names {
		_, value, err := s.store.Resolve(r.Context(), project, name)
		switch {
		case errors.Is(err, store.ErrNotFound):
			missing = append(missing, name)
		case err != nil:
			return err
		default:
			values[name] = value
		}
	}
	if len(missing) > 0 {
		return refusal(http.StatusNotFound, "not_found", fmt.Sprintf("Project %s has no Secret named %s.", project, strings.Join(missing, ", ")))
	}
	return writeJSON(w, http.StatusOK, map[string]any{"values": values})
}

func (s *server) forward(w http.ResponseWriter, r *http.Request, _ access.Caller) error {
	project, name := r.PathValue("project"), r.PathValue("name")
	secret, value, err := s.store.Resolve(r.Context(), project, name)
	if errors.Is(err, store.ErrNotFound) {
		return refusal(http.StatusNotFound, "not_found", fmt.Sprintf("Project %s has no Secret named %s.", project, name))
	}
	if err != nil {
		return err
	}
	if secret.Delivery != store.Forwarded || secret.Rule == nil {
		return refusal(http.StatusForbidden, "not_forwarded", name+" is not a Forwarded Secret, so no request is sent with it.")
	}
	path, rawPath, err := upstreamPath(r.URL)
	if err != nil {
		return badRequest("The path is not validly percent-encoded.")
	}
	out := r.Clone(r.Context())
	out.URL.Path, out.URL.RawPath = path, rawPath

	// A model call outlasts the limits the server sets for its own routes,
	// and its answer arrives over minutes. The call ends when the upstream
	// finishes or the caller leaves.
	controller := http.NewResponseController(w)
	controller.SetReadDeadline(time.Time{})
	controller.SetWriteDeadline(time.Time{})
	// The answer is the upstream's, headers included.
	w.Header().Del("Cache-Control")

	var redirect *forward.RedirectError
	switch err := s.forwarder.Forward(w, out, *secret.Rule, value); {
	case err == nil:
		return nil
	case errors.Is(err, forward.ErrPlainHTTP):
		return refusal(http.StatusForbidden, "plain_http_refused",
			name+"'s Forwarding Rule names a plain-HTTP upstream on a host the service was not started with as a local upstream. Forwarding needs HTTPS there.")
	case errors.Is(err, forward.ErrBrowserHeader):
		return refusal(http.StatusForbidden, "header_refused", fmt.Sprintf(
			"%s's Forwarding Rule attaches %s, a header a browser sends for a web page, so nothing is forwarded with it.", name, secret.Rule.Header))
	case errors.Is(err, forward.ErrHeaderMissing):
		return refusal(http.StatusBadRequest, "header_missing", fmt.Sprintf(
			"The request has no %s header. %s's Forwarding Rule replaces that header, so send it holding the Placeholder.", secret.Rule.Header, name))
	case errors.As(err, &redirect):
		return refusal(http.StatusBadGateway, "redirect_refused",
			fmt.Sprintf("The upstream answered %d with a redirect to %q. Forwarding never follows a redirect.", redirect.Status, redirect.Location))
	case errors.Is(err, forward.ErrUnreachable):
		s.log.Warn("forward failed", "project", project, "name", name, "error", err.Error())
		return refusal(http.StatusBadGateway, "upstream_unreachable", "The upstream of "+name+"'s Forwarding Rule could not be reached.")
	case errors.Is(err, context.Canceled):
		w.WriteHeader(statusCallerGone)
		return nil
	default:
		return err
	}
}

// upstreamPath returns the part of a forward request's path that follows the
// Secret's name, decoded and as the caller encoded it.
func upstreamPath(requested *url.URL) (path, rawPath string, err error) {
	rawPath = "/"
	// "", "forward", the project, the name, and the rest.
	if parts := strings.SplitN(requested.EscapedPath(), "/", 5); len(parts) == 5 {
		rawPath += parts[4]
	}
	path, err = url.PathUnescape(rawPath)
	return path, rawPath, err
}
