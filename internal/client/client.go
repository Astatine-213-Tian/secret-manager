// Package client is an enrolled machine's side of the Secret Manager: where
// the service answers, the machine's credential, and what it asks with them.
// It hides where both are kept and holds the rule that a credential leaves the
// machine only over HTTPS.
package client

import (
	"context"
	"crypto/rand"
	"crypto/tls"
	"crypto/x509"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net"
	"net/http"
	"net/netip"
	"net/url"
	"os"
	"path/filepath"
	"regexp"
	"strings"
	"syscall"
	"time"

	"github.com/Astatine-213-Tian/secret-manager/internal/access"
	"github.com/Astatine-213-Tian/secret-manager/internal/runenv"
)

// maxAnswerBytes bounds what is read from the service.
const maxAnswerBytes = 16 << 20

// ErrNotEnrolled means this machine has no enrolment yet.
var ErrNotEnrolled = errors.New("this machine is not enrolled: run `secrets enrol` with the Secret Manager's address, such as https://secrets.example.com")

// Enrolment is one machine's standing with one service. The credential is
// sent to that address and to no other.
type Enrolment struct {
	address    string
	credential []byte
}

// file is an Enrolment as it is kept.
type file struct {
	Address    string `json:"address"`
	Credential string `json:"credential"`
}

// hostPattern is a name, an IPv4 address or a bracketed IPv6 address. It
// leaves out what two parsers could read as different hosts, such as a
// percent-encoded slash or an IPv6 zone.
var hostPattern = regexp.MustCompile(`^([a-z0-9.-]+|\[[0-9a-f:.]+\])$`)

// ParseAddress reads a service address: a scheme, a host and an optional port.
// It is HTTPS, whose certificate proves which service answers, or plain HTTP
// to this machine itself. One service has one spelling, because a credential
// belongs to the address. The app's ServiceAddress holds the same rule, and
// both are tested with the same cases.
func ParseAddress(text string) (string, error) {
	text = strings.TrimSpace(text)
	parsed, err := url.Parse(text)
	if err != nil || (parsed.Scheme != "https" && parsed.Scheme != "http") ||
		parsed.User != nil || (parsed.Path != "" && parsed.Path != "/") || strings.ContainsAny(text, "?#") {
		return "", notAnAddress(text)
	}
	host := strings.ToLower(strings.TrimSuffix(parsed.Host, ":"+parsed.Port()))
	if !hostPattern.MatchString(host) {
		return "", notAnAddress(text)
	}
	if parsed.Scheme == "http" && host != "localhost" && host != "127.0.0.1" && host != "[::1]" {
		return "", fmt.Errorf("%s is plain HTTP to another machine, where anyone on the way could read a value: use an https address", text)
	}
	address := parsed.Scheme + "://" + host
	if port := parsed.Port(); port != "" && port != map[string]string{"https": "443", "http": "80"}[parsed.Scheme] {
		address += ":" + port
	}
	return address, nil
}

func notAnAddress(text string) error {
	return fmt.Errorf("%q is not a Secret Manager's address: give a scheme, host and optional port, such as https://secrets.example.com", text)
}

// Load reads the enrolment kept at path, or returns ErrNotEnrolled.
func Load(path string) (Enrolment, error) {
	info, err := os.Stat(path)
	if errors.Is(err, os.ErrNotExist) {
		return Enrolment{}, ErrNotEnrolled
	}
	if err != nil {
		return Enrolment{}, err
	}
	if info.Mode().Perm()&0o077 != 0 {
		return Enrolment{}, fmt.Errorf("%s is open to other accounts (mode %04o); it must be owner-only", path, info.Mode().Perm())
	}
	content, err := os.ReadFile(path)
	if err != nil {
		return Enrolment{}, err
	}
	var kept file
	// Neither error is wrapped: it could quote the credential.
	if json.Unmarshal(content, &kept) != nil {
		return Enrolment{}, noEnrolment(path)
	}
	credential, err := hex.DecodeString(kept.Credential)
	if err != nil || len(credential) != access.CredentialBytes {
		return Enrolment{}, noEnrolment(path)
	}
	address, err := ParseAddress(kept.Address)
	if err != nil {
		return Enrolment{}, fmt.Errorf("%s: %w", path, err)
	}
	return Enrolment{address: address, credential: credential}, nil
}

func noEnrolment(path string) error {
	return fmt.Errorf("%s does not hold an enrolment. Delete it and enrol again", path)
}

// Enrol returns this machine's enrolment with the service at address, creating
// its credential and keeping it at path the first time. An enrolment with
// another service is replaced.
func Enrol(path, address string) (Enrolment, error) {
	address, err := ParseAddress(address)
	if err != nil {
		return Enrolment{}, err
	}
	kept, err := Load(path)
	switch {
	case err == nil && kept.address == address:
		return kept, nil
	case err != nil && !errors.Is(err, ErrNotEnrolled):
		return Enrolment{}, err
	}
	enrolment := Enrolment{address: address, credential: make([]byte, access.CredentialBytes)}
	if _, err := rand.Read(enrolment.credential); err != nil {
		return Enrolment{}, err
	}
	content, err := json.MarshalIndent(file{Address: address, Credential: hex.EncodeToString(enrolment.credential)}, "", "  ")
	if err != nil {
		return Enrolment{}, err
	}
	folder := filepath.Dir(path)
	if err := os.MkdirAll(folder, 0o700); err != nil {
		return Enrolment{}, err
	}
	// CreateTemp makes the draft owner-only, and the rename keeps that.
	draft, err := os.CreateTemp(folder, filepath.Base(path)+".draft-*")
	if err != nil {
		return Enrolment{}, err
	}
	defer os.Remove(draft.Name())
	_, err = draft.Write(append(content, '\n'))
	if err == nil {
		err = draft.Sync()
	}
	if closeErr := draft.Close(); err == nil {
		err = closeErr
	}
	if err != nil {
		return Enrolment{}, err
	}
	if kept.address != "" {
		return enrolment, os.Rename(draft.Name(), path)
	}
	// Of two first enrolments at once, the second finds the name taken and
	// takes up the first one's, so both show the Fingerprint that is kept.
	if err := os.Link(draft.Name(), path); errors.Is(err, os.ErrExist) {
		return Enrol(path, address)
	} else if err != nil {
		return Enrolment{}, err
	}
	return enrolment, nil
}

// Address is where the service answers.
func (e Enrolment) Address() string { return e.address }

// Fingerprint is the credential's public name, which the user approves.
func (e Enrolment) Fingerprint() string { return access.Fingerprint(e.credential) }

// Named is a Secret a project sees, without its value.
type Named struct {
	Name     string `json:"name"`
	Delivery string `json:"delivery"`
}

// Names lists the Secrets project sees. ownSecrets is false when none is
// stored under the project's own name.
func (e Enrolment) Names(ctx context.Context, project string) (names []Named, ownSecrets bool, err error) {
	var answer struct {
		HasOwnSecrets *bool    `json:"has_own_secrets"`
		Secrets       *[]Named `json:"secrets"`
	}
	if err := e.ask(ctx, "names", project, &answer); err != nil {
		return nil, false, err
	}
	if answer.HasOwnSecrets == nil || answer.Secrets == nil {
		return nil, false, e.unreadable()
	}
	return *answer.Secrets, *answer.HasOwnSecrets, nil
}

// Delivery asks what this machine is handed for project.
func (e Enrolment) Delivery(ctx context.Context, project string) (runenv.Answer, error) {
	// Both fields must be there: an answer in another form would otherwise
	// read as a project with no Secret, and start the command with nothing.
	var answer struct {
		HasOwnSecrets *bool `json:"has_own_secrets"`
		Secrets       *[]struct {
			Named
			Path        string `json:"path"`
			Placeholder string `json:"placeholder"`
			Value       string `json:"value"`
		} `json:"secrets"`
	}
	if err := e.ask(ctx, "run", project, &answer); err != nil {
		return runenv.Answer{}, err
	}
	if answer.HasOwnSecrets == nil || answer.Secrets == nil {
		return runenv.Answer{}, e.unreadable()
	}
	delivered := runenv.Answer{HasOwnSecrets: *answer.HasOwnSecrets}
	for _, secret := range *answer.Secrets {
		one := runenv.Delivered{Name: secret.Name, Delivery: secret.Delivery, Placeholder: secret.Placeholder, Value: secret.Value}
		if strings.HasPrefix(secret.Path, "/") {
			one.Address = e.address + secret.Path
		}
		delivered.Secrets = append(delivered.Secrets, one)
	}
	return delivered, nil
}

func (e Enrolment) unreadable() error {
	return fmt.Errorf("the Secret Manager at %s did not answer in the form this secrets CLI reads; update whichever of the two is older", e.address)
}

// roots are the authorities an https address is checked against: the
// system's, unless a test sets others.
var roots *x509.CertPool

// transport sends to the enrolled address alone. No proxy stands in between,
// and a plain HTTP address is this machine's, whatever its name resolves to.
func (e Enrolment) transport() *http.Transport {
	dialer := &net.Dialer{Timeout: 10 * time.Second}
	if strings.HasPrefix(e.address, "http://") {
		dialer.Control = loopbackOnly
	}
	return &http.Transport{
		Proxy: nil, DialContext: dialer.DialContext, TLSClientConfig: &tls.Config{RootCAs: roots, MinVersion: tls.VersionTLS12},
	}
}

func loopbackOnly(_, resolved string, _ syscall.RawConn) error {
	if end, err := netip.ParseAddrPort(resolved); err != nil || !end.Addr().Unmap().IsLoopback() {
		return fmt.Errorf("it resolved to %s, which is not this machine", resolved)
	}
	return nil
}

// ask sends GET /route/project and reads the answer into answer. No error
// repeats the answer, which can hold values.
func (e Enrolment) ask(ctx context.Context, route, project string, answer any) error {
	request, err := http.NewRequestWithContext(ctx, http.MethodGet, e.address+"/"+route+"/"+url.PathEscape(project), nil)
	if err != nil {
		return err
	}
	request.Header.Set("Authorization", "Bearer "+hex.EncodeToString(e.credential))
	client := &http.Client{
		Timeout: 15 * time.Second, Transport: e.transport(),
		CheckRedirect: func(*http.Request, []*http.Request) error { return http.ErrUseLastResponse },
	}
	response, err := client.Do(request)
	if err != nil {
		var failure *url.Error
		if errors.As(err, &failure) {
			err = failure.Err
		}
		return fmt.Errorf("the Secret Manager at %s is unreachable (%s)", e.address, err)
	}
	defer response.Body.Close()
	body, err := io.ReadAll(io.LimitReader(response.Body, maxAnswerBytes))
	if err != nil {
		return fmt.Errorf("the Secret Manager at %s stopped answering (%s)", e.address, err)
	}
	if response.StatusCode != http.StatusOK {
		var refusal struct {
			Error struct{ Code, Message string }
		}
		switch {
		case json.Unmarshal(body, &refusal) != nil || refusal.Error.Message == "":
			return fmt.Errorf("the Secret Manager at %s answered %s", e.address, response.Status)
		case refusal.Error.Code == "device_not_enrolled":
			return fmt.Errorf("the Secret Manager at %s has not approved this machine. In its app, approve the Fingerprint %s as Run only", e.address, e.Fingerprint())
		default:
			return fmt.Errorf("the Secret Manager refused project %s: %s", project, strings.TrimSuffix(refusal.Error.Message, "."))
		}
	}
	if json.Unmarshal(body, answer) != nil {
		return e.unreadable()
	}
	return nil
}
