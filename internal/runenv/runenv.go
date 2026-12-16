// Package runenv decides what `secrets run` hands a command: the variables a
// Project File and the Secret Manager's answer add to the command's
// environment. It reads no file, calls no service and starts no process.
package runenv

import (
	"bytes"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"regexp"
	"slices"
	"strings"

	"github.com/Astatine-213-Tian/secret-manager/internal/dotenv"
)

// ProjectFile names the project a folder's commands run under and wires the
// Forwarded Secrets they use. It holds no value, and nothing in it says where
// a Secret may be sent: that is the Secret's Forwarding Rule, in the store.
type ProjectFile struct {
	Project string `json:"project"`
	// Forward is keyed by the name of a Forwarded Secret.
	Forward map[string]Wiring `json:"forward"`
}

// Wiring says how a project's commands reach one Forwarded Secret.
type Wiring struct {
	// Address names the variable that receives the forwarding address.
	Address string `json:"address"`
	// Path is appended to the forwarding address. It is the path the
	// consumer's own default address carries, such as /api/v1, which a
	// Forwarding Rule's upstream cannot hold.
	Path string `json:"path"`
}

var (
	// projectPattern is the store's rule for a project's name. It is checked
	// here too because the name becomes part of the address `secrets` asks,
	// where a slash or a dot segment would name another route.
	projectPattern  = regexp.MustCompile(`^[a-z0-9]+(-[a-z0-9]+)*$`)
	variablePattern = regexp.MustCompile(`^[A-Za-z_][A-Za-z0-9_]*$`)
	// pathPattern admits only a path that lengthens the forwarding address it
	// is appended to. A dot segment, an empty one or an escape would let a
	// client that tidies its address leave the Secret's address for
	// another's.
	pathPattern = regexp.MustCompile(`^(/[A-Za-z0-9_~-][A-Za-z0-9._~-]*)+/?$`)
)

// ParseProjectFile reads a Project File and refuses one `secrets run` could
// not act on.
func ParseProjectFile(content []byte) (ProjectFile, error) {
	var file ProjectFile
	decoder := json.NewDecoder(bytes.NewReader(content))
	decoder.DisallowUnknownFields()
	if err := decoder.Decode(&file); err != nil {
		return ProjectFile{}, fmt.Errorf("it is not the JSON a Project File holds: %w", err)
	}
	if _, err := decoder.Token(); err != io.EOF {
		return ProjectFile{}, errors.New("it holds more than one JSON value")
	}
	if file.Project == "" {
		return ProjectFile{}, errors.New(`it names no "project"`)
	}
	if len(file.Project) > 64 || !projectPattern.MatchString(file.Project) {
		return ProjectFile{}, fmt.Errorf(`%q is not a project name: lower-case letters, digits and single hyphens, up to 64 characters`, file.Project)
	}
	addresses := map[string]string{}
	for _, name := range file.forwarded() {
		wiring := file.Forward[name]
		if !dotenv.ValidName(name) {
			return ProjectFile{}, fmt.Errorf("%q is not a Secret name: upper-case letters, digits and underscores, starting with a letter", name)
		}
		if wiring.Address == "" {
			return ProjectFile{}, fmt.Errorf(`%s has no "address", the variable that receives its Forwarding Address`, name)
		}
		if !variablePattern.MatchString(wiring.Address) {
			return ProjectFile{}, fmt.Errorf("%s: %q is not a variable name", name, wiring.Address)
		}
		if _, taken := file.Forward[wiring.Address]; taken {
			return ProjectFile{}, fmt.Errorf(`%s: its address variable %s is also a Secret under "forward"`, name, wiring.Address)
		}
		if other, taken := addresses[wiring.Address]; taken {
			return ProjectFile{}, fmt.Errorf("%s and %s share the address variable %s", other, name, wiring.Address)
		}
		addresses[wiring.Address] = name
		if wiring.Path != "" && !pathPattern.MatchString(wiring.Path) {
			return ProjectFile{}, fmt.Errorf(`%s: "path" is segments of letters, digits, ".", "_", "~" and "-", each after a / and none starting with a dot`, name)
		}
	}
	return file, nil
}

// forwarded lists the Secrets the file wires, in a fixed order.
func (f ProjectFile) forwarded() []string {
	names := make([]string, 0, len(f.Forward))
	for name := range f.Forward {
		names = append(names, name)
	}
	slices.Sort(names)
	return names
}

// Answer is what the Secret Manager says a development machine is handed for
// a project: every Secret the project sees.
type Answer struct {
	// HasOwnSecrets is false when no Secret is stored under the project's
	// name, as when the name is mistyped.
	HasOwnSecrets bool
	Secrets       []Delivered
}

// Delivered is the answer for one Secret: Address and Placeholder when it is
// Forwarded, Value when it is Injected.
type Delivered struct {
	Name, Delivery, Address, Placeholder, Value string
}

// Environment is what a command is handed.
type Environment struct {
	// Set holds the variables to add to the command's environment.
	Set map[string]string
	// OnlyGlobal says the project holds no Secret of its own, so its name
	// may be mistyped.
	OnlyGlobal bool
}

// Build maps a Project File and the Secret Manager's answer to the command's
// variables. Every Injected Secret puts its value in the variable named after
// it. A Forwarded Secret the file wires puts the placeholder in the variable
// named after it and the forwarding address in the variable the file names;
// one the file does not wire, and a Host-only one, set nothing. An error means
// the command must not start, and names the Secret at fault. No error repeats
// a value.
func Build(file ProjectFile, answer Answer) (Environment, error) {
	environment := Environment{Set: map[string]string{}, OnlyGlobal: !answer.HasOwnSecrets}
	answered := map[string]Delivered{}
	for _, delivered := range answer.Secrets {
		name := delivered.Name
		if !dotenv.ValidName(name) {
			return Environment{}, fmt.Errorf("the Secret Manager's answer names %q, which is not a Secret name", name)
		}
		if _, twice := answered[name]; twice {
			return Environment{}, fmt.Errorf("the Secret Manager's answer names %s twice", name)
		}
		answered[name] = delivered
		switch delivered.Delivery {
		case "injected":
			if delivered.Value == "" {
				return Environment{}, fmt.Errorf("the Secret Manager's answer for %s has no value", name)
			}
			environment.Set[name] = delivered.Value
		case "forwarded", "host-only":
		default:
			return Environment{}, fmt.Errorf("%s has a Delivery this secrets CLI does not know: %q", name, delivered.Delivery)
		}
	}
	var missing []string
	for _, name := range file.forwarded() {
		if _, found := answered[name]; !found {
			missing = append(missing, name)
		}
	}
	if len(missing) > 0 {
		return Environment{}, fmt.Errorf(`"forward" names %s: neither project %s nor the global scope holds a Secret of that name`, strings.Join(missing, ", "), file.Project)
	}
	for _, name := range file.forwarded() {
		delivered, wiring := answered[name], file.Forward[name]
		if delivered.Delivery != "forwarded" {
			return Environment{}, fmt.Errorf(`"forward" names %s, whose Delivery is %s: only a Forwarded Secret is wired there`, name, delivered.Delivery)
		}
		if delivered.Address == "" || delivered.Placeholder == "" {
			return Environment{}, fmt.Errorf("the Secret Manager's answer for %s has no forwarding address or placeholder", name)
		}
		if _, isSecret := answered[wiring.Address]; isSecret {
			return Environment{}, fmt.Errorf("%s: its address variable %s is also a Secret", name, wiring.Address)
		}
		environment.Set[name] = delivered.Placeholder
		environment.Set[wiring.Address] = delivered.Address + wiring.Path
	}
	return environment, nil
}

// Apply returns inherited with the variables in set added, each replacing any
// entry of the same name.
func Apply(inherited []string, set map[string]string) []string {
	environment := make([]string, 0, len(inherited)+len(set))
	for _, entry := range inherited {
		name, _, _ := strings.Cut(entry, "=")
		if _, replaced := set[name]; !replaced {
			environment = append(environment, entry)
		}
	}
	names := make([]string, 0, len(set))
	for name := range set {
		names = append(names, name)
	}
	slices.Sort(names)
	for _, name := range names {
		environment = append(environment, name+"="+set[name])
	}
	return environment
}
