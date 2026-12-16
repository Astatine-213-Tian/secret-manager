// Package api is the Secret Manager's HTTP surface. Every route is registered
// with the Action it performs, and the route wrapper asks Access before the
// handler runs, so no handler can be reached without that check.
package api

import (
	"encoding/json"
	"errors"
	"log/slog"
	"net"
	"net/http"
	"strings"
	"time"

	"github.com/Astatine-213-Tian/secret-manager/internal/access"
	"github.com/Astatine-213-Tian/secret-manager/internal/forward"
	"github.com/Astatine-213-Tian/secret-manager/internal/store"
)

const maxBodyBytes = 1 << 20

type server struct {
	store     *store.Store
	forwarder *forward.Forwarder
	log       *slog.Logger
	mux       *http.ServeMux
	routes    map[string]access.Action
}

// New returns the handler for the whole surface. hosts are the names and
// addresses a request's Host header may carry. A request for any other Host
// and one carrying an Origin header are refused before routing.
func New(st *store.Store, hosts []string, forwarder *forward.Forwarder, log *slog.Logger) http.Handler {
	return guard(hosts, log, newServer(st, forwarder, log).mux)
}

func newServer(st *store.Store, forwarder *forward.Forwarder, log *slog.Logger) *server {
	s := &server{store: st, forwarder: forwarder, log: log, mux: http.NewServeMux(), routes: map[string]access.Action{}}
	s.route("GET /health", access.CheckHealth, s.health)
	s.route("GET /names/{project}", access.AskNames, s.askNames)
	s.route("GET /run/{project}", access.AskDelivery, s.askDelivery)
	s.route("POST /values/{project}", access.FetchValues, s.fetchValues)
	// The methods an API call uses, and no other: an upstream that answers
	// TRACE echoes the request, attached header included, and the router
	// leaves a CONNECT path as it came.
	for _, method := range []string{"GET", "POST", "PUT", "PATCH", "DELETE"} {
		s.route(method+" /forward/{project}/{name}", access.ForwardRequest, s.forward)
		s.route(method+" /forward/{project}/{name}/{rest...}", access.ForwardRequest, s.forward)
	}
	s.route("GET /admin/secrets", access.ListSecrets, s.listSecrets)
	for _, scope := range []string{"/admin/global", "/admin/projects/{project}"} {
		s.route("POST "+scope+"/secrets", access.AddSecret, s.addSecret)
		s.route("GET "+scope+"/secrets/{name}", access.ViewValue, s.viewSecret)
		s.route("PUT "+scope+"/secrets/{name}", access.EditSecret, s.editSecret)
		s.route("DELETE "+scope+"/secrets/{name}", access.DeleteSecret, s.deleteSecret)
		s.route("POST "+scope+"/import", access.ImportSecrets, s.importSecrets)
	}
	s.route("POST /admin/projects/{project}/rename", access.RenameProject, s.renameProject)
	s.route("DELETE /admin/projects/{project}", access.DeleteProject, s.deleteProject)
	s.route("GET /admin/devices", access.ListDevices, s.listDevices)
	s.route("POST /admin/devices", access.ApproveDevice, s.approveDevice)
	s.route("PUT /admin/devices/{fingerprint}", access.RenameDevice, s.renameDevice)
	s.route("DELETE /admin/devices/{fingerprint}", access.RemoveDevice, s.removeDevice)
	s.mux.HandleFunc("/", s.noRoute)
	return s
}

// noRoute answers a path or method no route takes in the form of every other
// refusal, and records it.
func (s *server) noRoute(w http.ResponseWriter, r *http.Request) {
	path := r.URL.Path
	if strings.HasPrefix(path, "/forward/") {
		path = "/forward/"
	}
	s.log.Info("request", "route", "none", "status", http.StatusNotFound, "method", r.Method, "path", clip(path))
	writeError(w, http.StatusNotFound, "not_found", "The Secret Manager has no such route.")
}

// guard refuses what a web page could send: a browser attaches Origin to
// cross-site requests, and a page that rebinds its own name to this address
// still sends that name as Host.
func guard(hosts []string, log *slog.Logger, next http.Handler) http.Handler {
	known := map[string]bool{}
	for _, host := range hosts {
		known[canonicalHost(host)] = true
	}
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Cache-Control", "no-store")
		if !known[canonicalHost(r.Host)] {
			log.Warn("refused", "reason", "unknown host", "host", clip(r.Host))
			writeError(w, http.StatusForbidden, "host_refused", "This address is not one the Secret Manager answers to.")
			return
		}
		if origin, present := r.Header["Origin"]; present {
			log.Warn("refused", "reason", "origin", "origin", clip(strings.Join(origin, ", ")))
			writeError(w, http.StatusForbidden, "origin_refused", "Requests from web pages are refused.")
			return
		}
		next.ServeHTTP(w, r)
	})
}

// clip bounds what a caller nobody has proven can make the service log.
func clip(text string) string {
	const most = 200
	if len(text) <= most {
		return text
	}
	return text[:most] + "…"
}

func canonicalHost(hostport string) string {
	host := strings.TrimSpace(hostport)
	if name, _, err := net.SplitHostPort(host); err == nil {
		host = name
	}
	host = strings.TrimSuffix(strings.TrimPrefix(host, "["), "]")
	return strings.ToLower(strings.TrimSuffix(host, "."))
}

type handler func(w http.ResponseWriter, r *http.Request, caller access.Caller) error

// route registers a handler behind the Access check for its Action.
func (s *server) route(pattern string, action access.Action, handle handler) {
	s.routes[pattern] = action
	s.mux.HandleFunc(pattern, func(w http.ResponseWriter, r *http.Request) {
		started := time.Now()
		recorder := &statusRecorder{ResponseWriter: w, status: http.StatusOK}
		caller, err := s.identify(r, action)
		// Deferred, so a forward that is cut off midway is still recorded.
		// Path values name a project, a Secret or a device; none is a value.
		defer func() {
			s.log.Info("request", "route", pattern, "status", recorder.status,
				"project", clip(r.PathValue("project")), "name", clip(r.PathValue("name")),
				"caller", caller.Kind.String(), "role", string(caller.Role), "device", caller.Fingerprint,
				"duration_ms", time.Since(started).Milliseconds())
		}()
		switch {
		case err != nil:
			s.fail(recorder, err)
		case !access.May(caller, action):
			refuseCaller(recorder, r, caller, action)
		default:
			// A forwarded body is passed on as it arrives and never held, so
			// its size is the upstream's to limit.
			if action != access.ForwardRequest {
				r.Body = http.MaxBytesReader(w, r.Body, maxBodyBytes)
			}
			if err := handle(recorder, r, caller); err != nil {
				s.fail(recorder, err)
			}
		}
	})
}

// identify names the caller behind a request. A forwarded request carries the
// Placeholder of the Secret it names, and nothing else proves its caller.
func (s *server) identify(r *http.Request, action access.Action) (access.Caller, error) {
	caller, err := access.FromAuthorization(r.Context(), r.Header.Get("Authorization"), s.store)
	if err != nil || caller.Kind == access.Device || action != access.ForwardRequest {
		return caller, err
	}
	return access.FromPlaceholder(r.Context(), r.Header, r.PathValue("project"), r.PathValue("name"), s.store)
}

// refuseCaller says what a caller Access refused would need. It is the same
// whether or not what the request names exists.
func refuseCaller(w http.ResponseWriter, r *http.Request, caller access.Caller, action access.Action) {
	switch {
	case action == access.ForwardRequest && caller.Kind == access.Device:
		writeError(w, http.StatusForbidden, "device_credential_refused", "This route does not take a Device Credential.")
	case action == access.ForwardRequest:
		writeError(w, http.StatusUnauthorized, "placeholder_required", "Forwarding needs the Placeholder `secrets run` hands an enrolled device for this Secret.")
	case caller.Kind == access.Device:
		writeError(w, http.StatusForbidden, "role_refused", "This device is enrolled as "+caller.Role.Title()+", which does not allow this.")
	case r.Header.Get("Authorization") != "":
		writeError(w, http.StatusUnauthorized, "device_not_enrolled", "This device credential is not enrolled.")
	default:
		writeError(w, http.StatusUnauthorized, "device_credential_required", "This needs the credential of an Enrolled Device.")
	}
}

type statusRecorder struct {
	http.ResponseWriter
	status int
}

func (r *statusRecorder) WriteHeader(status int) {
	r.status = status
	r.ResponseWriter.WriteHeader(status)
}

// Unwrap lets http.ResponseController reach the connection, which forwarding
// needs to flush a streamed answer and to lift the server's time limits.
func (r *statusRecorder) Unwrap() http.ResponseWriter { return r.ResponseWriter }

type requestError struct {
	status  int
	code    string
	message string
}

func (e *requestError) Error() string { return e.message }

func badRequest(message string) error {
	return refusal(http.StatusBadRequest, "invalid_request", message)
}

func refusal(status int, code, message string) error {
	return &requestError{status: status, code: code, message: message}
}

// fail turns an error into a response. Store refusals carry text written for
// the caller; anything else is logged and answered without detail.
func (s *server) fail(w http.ResponseWriter, err error) {
	var request *requestError
	var tooLarge *http.MaxBytesError
	switch {
	case errors.As(err, &request):
		writeError(w, request.status, request.code, request.message)
	case errors.As(err, &tooLarge):
		writeError(w, http.StatusRequestEntityTooLarge, "too_large", "The request is larger than 1 MiB.")
	case errors.Is(err, store.ErrInvalid):
		writeError(w, http.StatusBadRequest, "invalid_request", strings.TrimPrefix(err.Error(), store.ErrInvalid.Error()+": "))
	case errors.Is(err, store.ErrNotFound):
		writeError(w, http.StatusNotFound, "not_found", "There is no such Secret or device.")
	case errors.Is(err, store.ErrExists):
		writeError(w, http.StatusConflict, "already_exists", "That name is already taken in this scope, or that device is already enrolled.")
	default:
		s.log.Error("request failed", "error", err.Error())
		writeError(w, http.StatusInternalServerError, "internal", "The Secret Manager could not complete the request.")
	}
}

func writeJSON(w http.ResponseWriter, status int, body any) error {
	w.Header().Set("Content-Type", "application/json")
	// Set here as well as in the guard: a forward clears the headers when
	// its upstream sends an interim response.
	w.Header().Set("Cache-Control", "no-store")
	w.WriteHeader(status)
	return json.NewEncoder(w).Encode(body)
}

func writeError(w http.ResponseWriter, status int, code, message string) {
	writeJSON(w, status, map[string]any{"error": map[string]string{"code": code, "message": message}})
}

func readJSON(r *http.Request, into any) error {
	decoder := json.NewDecoder(r.Body)
	decoder.DisallowUnknownFields()
	if err := decoder.Decode(into); err != nil {
		var tooLarge *http.MaxBytesError
		if errors.As(err, &tooLarge) {
			return err
		}
		return badRequest("The request body is not the JSON this route expects.")
	}
	return nil
}

func (s *server) health(w http.ResponseWriter, _ *http.Request, _ access.Caller) error {
	return writeJSON(w, http.StatusOK, map[string]string{"status": "ok"})
}
