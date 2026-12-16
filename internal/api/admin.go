package api

import (
	"errors"
	"net/http"
	"time"

	"github.com/Astatine-213-Tian/secret-manager/internal/access"
	"github.com/Astatine-213-Tian/secret-manager/internal/dotenv"
	"github.com/Astatine-213-Tian/secret-manager/internal/store"
)

type ruleBody struct {
	Upstream string `json:"upstream"`
	Header   string `json:"header"`
	Template string `json:"template"`
}

func (b *ruleBody) rule() *store.ForwardingRule {
	if b == nil {
		return nil
	}
	return &store.ForwardingRule{Upstream: b.Upstream, Header: b.Header, Template: b.Template}
}

// secretBody is a Secret as the surface shows it. Value is present only in
// the answer to a view.
type secretBody struct {
	Project        *string   `json:"project"`
	Name           string    `json:"name"`
	Delivery       string    `json:"delivery"`
	ForwardingRule *ruleBody `json:"forwarding_rule"`
	UpdatedAt      string    `json:"updated_at"`
	Value          *string   `json:"value,omitempty"`
}

func describe(secret store.Secret) secretBody {
	body := secretBody{
		Name:      secret.Name,
		Delivery:  string(secret.Delivery),
		UpdatedAt: secret.UpdatedAt.Format(time.RFC3339),
	}
	if secret.Project != store.Global {
		body.Project = &secret.Project
	}
	if secret.Rule != nil {
		body.ForwardingRule = &ruleBody{Upstream: secret.Rule.Upstream, Header: secret.Rule.Header, Template: secret.Rule.Template}
	}
	return body
}

func (s *server) listSecrets(w http.ResponseWriter, r *http.Request, _ access.Caller) error {
	secrets, err := s.store.Secrets(r.Context())
	if err != nil {
		return err
	}
	bodies := make([]secretBody, 0, len(secrets))
	for _, secret := range secrets {
		bodies = append(bodies, describe(secret))
	}
	return writeJSON(w, http.StatusOK, map[string]any{"secrets": bodies})
}

func (s *server) viewSecret(w http.ResponseWriter, r *http.Request, _ access.Caller) error {
	secret, value, err := s.store.Value(r.Context(), r.PathValue("project"), r.PathValue("name"))
	if err != nil {
		return err
	}
	body := describe(secret)
	body.Value = &value
	return writeJSON(w, http.StatusOK, body)
}

func (s *server) addSecret(w http.ResponseWriter, r *http.Request, _ access.Caller) error {
	var request struct {
		Name           string    `json:"name"`
		Value          string    `json:"value"`
		Delivery       string    `json:"delivery"`
		ForwardingRule *ruleBody `json:"forwarding_rule"`
	}
	if err := readJSON(r, &request); err != nil {
		return err
	}
	if request.Delivery == "" {
		request.Delivery = string(store.HostOnly)
	}
	secret := store.Secret{
		Project:  r.PathValue("project"),
		Name:     request.Name,
		Delivery: store.Delivery(request.Delivery),
		Rule:     request.ForwardingRule.rule(),
	}
	if err := s.store.Add(r.Context(), secret, request.Value); err != nil {
		return err
	}
	return s.answerWithSecret(w, r, http.StatusCreated, secret.Project, secret.Name)
}

func (s *server) editSecret(w http.ResponseWriter, r *http.Request, _ access.Caller) error {
	var request struct {
		Name           *string   `json:"name"`
		Value          *string   `json:"value"`
		Delivery       string    `json:"delivery"`
		ForwardingRule *ruleBody `json:"forwarding_rule"`
	}
	if err := readJSON(r, &request); err != nil {
		return err
	}
	project, name := r.PathValue("project"), r.PathValue("name")
	edit := store.Edit{Name: request.Name, Value: request.Value, Delivery: store.Delivery(request.Delivery), Rule: request.ForwardingRule.rule()}
	if err := s.store.Edit(r.Context(), project, name, edit); err != nil {
		return err
	}
	if request.Name != nil {
		name = *request.Name
	}
	return s.answerWithSecret(w, r, http.StatusOK, project, name)
}

// answerWithSecret describes a Secret after a change, without its value.
func (s *server) answerWithSecret(w http.ResponseWriter, r *http.Request, status int, project, name string) error {
	secret, _, err := s.store.Value(r.Context(), project, name)
	if err != nil {
		return err
	}
	return writeJSON(w, status, describe(secret))
}

func (s *server) deleteSecret(w http.ResponseWriter, r *http.Request, _ access.Caller) error {
	if err := s.store.Delete(r.Context(), r.PathValue("project"), r.PathValue("name")); err != nil {
		return err
	}
	w.WriteHeader(http.StatusNoContent)
	return nil
}

func (s *server) importSecrets(w http.ResponseWriter, r *http.Request, _ access.Caller) error {
	var request struct {
		Content string `json:"content"`
	}
	if err := readJSON(r, &request); err != nil {
		return err
	}
	entries, err := dotenv.Parse([]byte(request.Content))
	if err != nil {
		return badRequest("The file is not in NAME=value form: " + err.Error() + ".")
	}
	if len(entries) == 0 {
		return badRequest("The file holds no NAME=value entry.")
	}
	result, err := s.store.Import(r.Context(), r.PathValue("project"), entries)
	if err != nil {
		return err
	}
	return writeJSON(w, http.StatusOK, map[string]any{"added": result.Added, "updated": result.Updated})
}

func (s *server) renameProject(w http.ResponseWriter, r *http.Request, _ access.Caller) error {
	var request struct {
		Name string `json:"name"`
	}
	if err := readJSON(r, &request); err != nil {
		return err
	}
	if err := s.store.RenameProject(r.Context(), r.PathValue("project"), request.Name); err != nil {
		return projectRefusal(err)
	}
	w.WriteHeader(http.StatusNoContent)
	return nil
}

func (s *server) deleteProject(w http.ResponseWriter, r *http.Request, _ access.Caller) error {
	if err := s.store.DeleteProject(r.Context(), r.PathValue("project")); err != nil {
		return projectRefusal(err)
	}
	w.WriteHeader(http.StatusNoContent)
	return nil
}

// projectRefusal words a store refusal for a project: the store's own text
// speaks of a Secret or a device.
func projectRefusal(err error) error {
	switch {
	case errors.Is(err, store.ErrNotFound):
		return refusal(http.StatusNotFound, "not_found", "There is no project of that name: a project exists while it holds a Secret.")
	case errors.Is(err, store.ErrExists):
		return refusal(http.StatusConflict, "already_exists", "A project of that name already holds Secrets.")
	default:
		return err
	}
}

type deviceBody struct {
	Fingerprint string `json:"fingerprint"`
	Name        string `json:"name"`
	Role        string `json:"role"`
	ApprovedBy  string `json:"approved_by"`
	EnrolledAt  string `json:"enrolled_at"`
	Current     bool   `json:"current"`
}

func describeDevice(device store.Device, caller access.Caller) deviceBody {
	return deviceBody{
		Fingerprint: device.Fingerprint,
		Name:        device.Name,
		Role:        string(device.Role),
		ApprovedBy:  device.ApprovedBy,
		EnrolledAt:  device.EnrolledAt.Format(time.RFC3339),
		Current:     device.Fingerprint == caller.Fingerprint,
	}
}

func (s *server) listDevices(w http.ResponseWriter, r *http.Request, caller access.Caller) error {
	devices, err := s.store.Devices(r.Context())
	if err != nil {
		return err
	}
	bodies := make([]deviceBody, 0, len(devices))
	for _, device := range devices {
		bodies = append(bodies, describeDevice(device, caller))
	}
	return writeJSON(w, http.StatusOK, map[string]any{"devices": bodies})
}

func (s *server) approveDevice(w http.ResponseWriter, r *http.Request, caller access.Caller) error {
	var request struct {
		Name        string `json:"name"`
		Fingerprint string `json:"fingerprint"`
		Role        string `json:"role"`
	}
	if err := readJSON(r, &request); err != nil {
		return err
	}
	fingerprint, err := access.ParseFingerprint(request.Fingerprint)
	if err != nil {
		return badRequest("A fingerprint is 64 hexadecimal characters.")
	}
	if err := s.store.Enrol(r.Context(), store.Device{
		Fingerprint: fingerprint, Name: request.Name, Role: access.Role(request.Role), ApprovedBy: caller.Fingerprint,
	}); err != nil {
		return err
	}
	return s.answerWithDevice(w, r, http.StatusCreated, fingerprint, caller)
}

// renameDevice takes a name alone. A role is chosen once, by whoever approves
// the device, so a body that names one is refused.
func (s *server) renameDevice(w http.ResponseWriter, r *http.Request, caller access.Caller) error {
	var request struct {
		Name string `json:"name"`
	}
	if err := readJSON(r, &request); err != nil {
		return err
	}
	fingerprint, err := access.ParseFingerprint(r.PathValue("fingerprint"))
	if err != nil {
		return badRequest("A fingerprint is 64 hexadecimal characters.")
	}
	if err := s.store.RenameDevice(r.Context(), fingerprint, request.Name); err != nil {
		return err
	}
	return s.answerWithDevice(w, r, http.StatusOK, fingerprint, caller)
}

// answerWithDevice describes a device after a change.
func (s *server) answerWithDevice(w http.ResponseWriter, r *http.Request, status int, fingerprint string, caller access.Caller) error {
	device, err := s.store.Device(r.Context(), fingerprint)
	if err != nil {
		return err
	}
	return writeJSON(w, status, describeDevice(device, caller))
}

func (s *server) removeDevice(w http.ResponseWriter, r *http.Request, _ access.Caller) error {
	fingerprint, err := access.ParseFingerprint(r.PathValue("fingerprint"))
	if err != nil {
		return badRequest("A fingerprint is 64 hexadecimal characters.")
	}
	if err := s.store.RemoveDevice(r.Context(), fingerprint); err != nil {
		return err
	}
	w.WriteHeader(http.StatusNoContent)
	return nil
}
