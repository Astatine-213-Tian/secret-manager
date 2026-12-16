// Package access is the one place that decides whether a caller may do
// something. HTTP routes and local commands name an Action and ask May; no
// other code grants or refuses.
package access

import (
	"context"
	"crypto/sha256"
	"encoding/base64"
	"encoding/hex"
	"errors"
	"regexp"
	"slices"
	"strings"
)

// Role is what an Enrolled Device may do, chosen when it is approved.
type Role string

const (
	// Manage sees and changes every Secret and every device.
	Manage Role = "manage"
	// Read fetches real values by project and name, to run services with.
	Read Role = "read"
	// Run is handed what `secrets run` gives a command, and nothing else.
	Run Role = "run"
)

// Roles lists every Role.
var Roles = []Role{Manage, Read, Run}

// Title is the Role as a person reads it.
func (r Role) Title() string {
	switch r {
	case Manage:
		return "Full access"
	case Read:
		return "Read only"
	case Run:
		return "Run only"
	default:
		return "no role"
	}
}

// Kind is how a caller proved itself.
type Kind int

const (
	// Anyone reached the service, or ran a local command, and proved nothing.
	Anyone Kind = iota
	// Device presented the credential of an Enrolled Device.
	Device
	// Placeholder presented the Placeholder a device was handed for the one
	// Secret the request names.
	Placeholder
	// Root runs a local command as the account that owns the store.
	Root
)

func (k Kind) String() string {
	switch k {
	case Device:
		return "device"
	case Placeholder:
		return "placeholder"
	case Root:
		return "root"
	default:
		return "anyone"
	}
}

type Caller struct {
	Kind Kind
	// Role is set when Kind is Device.
	Role Role
	// Fingerprint identifies the Enrolled Device behind a Device or a
	// Placeholder.
	Fingerprint string
}

type Action int

const (
	CheckHealth Action = iota
	ListSecrets
	ViewValue
	AddSecret
	EditSecret
	DeleteSecret
	ImportSecrets
	RenameProject
	DeleteProject
	ListDevices
	ApproveDevice
	RenameDevice
	RemoveDevice
	EnrolDevice
	// AskNames asks the name and Delivery of every Secret a project sees.
	AskNames
	// AskDelivery asks what a development machine is handed for a project.
	// The answer carries the value of each Injected Secret.
	AskDelivery
	// FetchValues asks for the real values of named Secrets.
	FetchValues
	// ForwardRequest sends a request to a Forwarded Secret's upstream with the
	// Secret attached.
	ForwardRequest
)

// grant names who may perform an Action: callers of a Kind, and Enrolled
// Devices of a Role.
type grant struct {
	kinds []Kind
	roles []Role
}

var granted = map[Action]grant{
	CheckHealth:   {kinds: []Kind{Anyone, Device, Placeholder, Root}},
	ListSecrets:   {roles: []Role{Manage}},
	ViewValue:     {roles: []Role{Manage}},
	AddSecret:     {roles: []Role{Manage}},
	EditSecret:    {roles: []Role{Manage}},
	DeleteSecret:  {roles: []Role{Manage}},
	ImportSecrets: {roles: []Role{Manage}},
	RenameProject: {roles: []Role{Manage}},
	DeleteProject: {roles: []Role{Manage}},
	ListDevices:   {roles: []Role{Manage}},
	ApproveDevice: {roles: []Role{Manage}},
	RenameDevice:  {roles: []Role{Manage}},
	RemoveDevice:  {roles: []Role{Manage}},
	EnrolDevice:   {kinds: []Kind{Root}},
	AskNames:      {roles: []Role{Read, Run}},
	AskDelivery:   {roles: []Role{Run}},
	FetchValues:   {roles: []Role{Read}},
	// Never a Device: its credential would travel on to the upstream among
	// the request's headers.
	ForwardRequest: {kinds: []Kind{Placeholder}},
}

// May reports whether caller may perform action. An Action missing from the
// table is refused.
func May(caller Caller, action Action) bool {
	allowed := granted[action]
	return slices.Contains(allowed.kinds, caller.Kind) ||
		caller.Kind == Device && slices.Contains(allowed.roles, caller.Role)
}

// CredentialBytes is the length of a device credential.
const CredentialBytes = 32

// Fingerprint is the public name of a device credential: it identifies the
// credential without revealing it.
func Fingerprint(credential []byte) string {
	sum := sha256.Sum256(credential)
	return hex.EncodeToString(sum[:])
}

// ParseFingerprint accepts a fingerprint as a person copies it, in either
// case and with spaces, colons or hyphens between groups.
func ParseFingerprint(text string) (string, error) {
	compact := strings.ToLower(strings.NewReplacer(" ", "", ":", "", "-", "").Replace(strings.TrimSpace(text)))
	if raw, err := hex.DecodeString(compact); err != nil || len(raw) != sha256.Size {
		return "", errors.New("a fingerprint is 64 hexadecimal characters")
	}
	return compact, nil
}

// Enrolment answers which Role a fingerprint is enrolled with.
type Enrolment interface {
	// Role returns false for a fingerprint that is not enrolled.
	Role(ctx context.Context, fingerprint string) (role Role, enrolled bool, err error)
}

// FromAuthorization names the caller behind a request's Authorization
// header. A missing, malformed or unknown credential proves nothing, so the
// caller is Anyone.
func FromAuthorization(ctx context.Context, header string, enrolment Enrolment) (Caller, error) {
	scheme, encoded, found := strings.Cut(header, " ")
	if !found || !strings.EqualFold(scheme, "Bearer") {
		return Caller{}, nil
	}
	credential, err := hex.DecodeString(strings.TrimSpace(encoded))
	if err != nil || len(credential) != CredentialBytes {
		return Caller{}, nil
	}
	fingerprint := Fingerprint(credential)
	role, enrolled, err := enrolment.Role(ctx, fingerprint)
	if err != nil || !enrolled {
		return Caller{}, err
	}
	return Caller{Kind: Device, Role: role, Fingerprint: fingerprint}, nil
}

// Placeholders answers which device was handed a Placeholder.
type Placeholders interface {
	// PlaceholderDevice returns false when none of presented is the
	// Placeholder a device with the Run role is handed for this Secret.
	PlaceholderDevice(ctx context.Context, project, name string, presented []string) (fingerprint string, known bool, err error)
}

var hexadecimal = regexp.MustCompile(`[0-9a-f]{64,}`)

// placeholdersIn returns what in a header's value has the shape of a
// Placeholder. A consumer may put something before its key, and encodes the
// key when it sends it as a user name or password.
func placeholdersIn(value string) []string {
	if scheme, encoded, _ := strings.Cut(value, " "); strings.EqualFold(scheme, "Basic") {
		if decoded, err := base64.StdEncoding.DecodeString(strings.TrimSpace(encoded)); err == nil {
			value = string(decoded)
		}
	}
	return slices.DeleteFunc(hexadecimal.FindAllString(value, -1), func(run string) bool { return len(run) != 64 })
}

// FromPlaceholder names the caller behind a request that carries, in any
// header, the Placeholder of project's Secret name.
func FromPlaceholder(ctx context.Context, headers map[string][]string, project, name string, placeholders Placeholders) (Caller, error) {
	var presented []string
	for _, values := range headers {
		for _, value := range values {
			presented = append(presented, placeholdersIn(value)...)
		}
	}
	if len(presented) == 0 {
		return Caller{}, nil
	}
	fingerprint, known, err := placeholders.PlaceholderDevice(ctx, project, name, presented)
	if err != nil || !known {
		return Caller{}, err
	}
	return Caller{Kind: Placeholder, Role: Run, Fingerprint: fingerprint}, nil
}

// Local names the caller of a local command run by user against a store that
// belongs to storeOwner.
func Local(user, storeOwner uint32) Caller {
	if user == storeOwner {
		return Caller{Kind: Root}
	}
	return Caller{}
}
