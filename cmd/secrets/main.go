// Command secrets runs a command with its project's Secrets, as the Secret
// Manager delivers them to an enrolled machine. No command of it prints or
// changes a value.
package main

import (
	"context"
	"errors"
	"fmt"
	"io"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"syscall"

	"github.com/Astatine-213-Tian/secret-manager/internal/client"
	"github.com/Astatine-213-Tian/secret-manager/internal/runenv"
)

const (
	projectFileName = "secrets.json"
	// enrolmentVariable names another file to keep this machine's enrolment
	// in, for tests and for a second enrolment on one machine.
	enrolmentVariable = "SECRETS_ENROLMENT"

	usage = `usage: secrets enrol ADDRESS
       secrets list [PROJECT]
       secrets run -- COMMAND [ARGUMENT...]
       secrets version

enrol creates this machine's credential for the Secret Manager at ADDRESS and
shows the Fingerprint to approve in its app.

list names the Secrets a project sees and how each is delivered, without their
values.

run starts COMMAND with the Secrets delivered to this machine. Without PROJECT,
list and run take the project named by the secrets.json in the current folder
or the nearest parent.
`

	// Exit statuses of run follow env(1): the command's own status when it
	// ran, and these when it did not.
	exitFailed     = 1
	exitUsage      = 2
	exitNotStarted = 125
	exitCannotRun  = 126
	exitNotFound   = 127
)

// version is the release this was built for, set by the linker.
var version = "0.0.0-dev"

func main() {
	os.Exit(dispatch(os.Args[1:], os.Stdout, os.Stderr))
}

func dispatch(args []string, stdout, stderr io.Writer) int {
	var err error
	switch {
	case len(args) == 2 && args[0] == "enrol" && !strings.HasPrefix(args[1], "-"):
		err = enrol(args[1], stdout)
	case len(args) == 1 && args[0] == "list":
		err = list("", stdout, stderr)
	case len(args) == 2 && args[0] == "list" && !strings.HasPrefix(args[1], "-"):
		err = list(args[1], stdout, stderr)
	case len(args) > 0 && args[0] == "run":
		return run(args[1:], stderr)
	case len(args) == 1 && (args[0] == "version" || args[0] == "--version"):
		fmt.Fprintf(stdout, "secrets %s\n", version)
	default:
		fmt.Fprint(stderr, usage)
		return exitUsage
	}
	if err != nil {
		fmt.Fprintf(stderr, "secrets: %s.\n", err)
		return exitFailed
	}
	return 0
}

// enrolmentPath is where this machine's enrolment is kept.
func enrolmentPath() (string, error) {
	if path := os.Getenv(enrolmentVariable); path != "" {
		return path, nil
	}
	if base := os.Getenv("XDG_CONFIG_HOME"); filepath.IsAbs(base) {
		return filepath.Join(base, "secret-manager", "enrolment.json"), nil
	}
	home, err := os.UserHomeDir()
	if err != nil {
		return "", err
	}
	return filepath.Join(home, ".config", "secret-manager", "enrolment.json"), nil
}

func enrolled() (client.Enrolment, error) {
	path, err := enrolmentPath()
	if err != nil {
		return client.Enrolment{}, err
	}
	return client.Load(path)
}

func enrol(address string, stdout io.Writer) error {
	path, err := enrolmentPath()
	if err != nil {
		return err
	}
	enrolment, err := client.Enrol(path, address)
	if err != nil {
		return err
	}
	fmt.Fprintf(stdout, `This machine's Fingerprint for %s:

  %s

Approve it in the Secret Manager app under Devices, as Run only.
`, enrolment.Address(), enrolment.Fingerprint())
	return nil
}

func list(project string, stdout, stderr io.Writer) error {
	if project == "" {
		file, _, err := projectFile()
		if err != nil {
			return err
		}
		project = file.Project
	}
	enrolment, err := enrolled()
	if err != nil {
		return err
	}
	names, ownSecrets, err := enrolment.Names(context.Background(), project)
	if err != nil {
		return err
	}
	if !ownSecrets {
		fmt.Fprintf(stderr, "secrets: project %s holds no Secret of its own.\n", project)
	}
	for _, secret := range names {
		fmt.Fprintf(stdout, "%s\t%s\n", secret.Name, secret.Delivery)
	}
	return nil
}

// run returns only when the command was not started.
func run(command []string, stderr io.Writer) int {
	if len(command) > 0 && command[0] == "--" {
		command = command[1:]
	}
	if len(command) == 0 || strings.HasPrefix(command[0], "-") {
		fmt.Fprint(stderr, usage)
		return exitUsage
	}
	set, notice, err := prepare()
	if err != nil {
		fmt.Fprintf(stderr, "secrets: %s. The command was not started.\n", err)
		return exitNotStarted
	}
	if notice != "" {
		fmt.Fprintf(stderr, "secrets: %s.\n", notice)
	}
	err = start(command, runenv.Apply(os.Environ(), set))
	fmt.Fprintf(stderr, "secrets: %s: %s\n", command[0], err)
	if errors.Is(err, exec.ErrNotFound) || errors.Is(err, os.ErrNotExist) {
		return exitNotFound
	}
	return exitCannotRun
}

// prepare finds the Project File, asks the Secret Manager and works out the
// command's variables. notice is a line to show before the command starts, or
// empty.
func prepare() (set map[string]string, notice string, err error) {
	file, path, err := projectFile()
	if err != nil {
		return nil, "", err
	}
	enrolment, err := enrolled()
	if err != nil {
		return nil, "", err
	}
	answer, err := enrolment.Delivery(context.Background(), file.Project)
	if err != nil {
		return nil, "", err
	}
	environment, err := runenv.Build(file, answer)
	if err != nil {
		return nil, "", fmt.Errorf("%s: %w", path, err)
	}
	if environment.OnlyGlobal {
		notice = fmt.Sprintf(`project %s holds no Secret of its own; if it should, check "project" in %s`, file.Project, path)
	}
	return environment.Set, notice, nil
}

// projectFile reads the Project File of the current folder.
func projectFile() (file runenv.ProjectFile, path string, err error) {
	dir, err := os.Getwd()
	if err != nil {
		return runenv.ProjectFile{}, "", err
	}
	path, err = findProjectFile(dir)
	if err != nil {
		return runenv.ProjectFile{}, "", err
	}
	content, err := os.ReadFile(path)
	if err != nil {
		return runenv.ProjectFile{}, "", err
	}
	file, err = runenv.ParseProjectFile(content)
	if err != nil {
		return runenv.ProjectFile{}, "", fmt.Errorf("%s: %w", path, err)
	}
	return file, path, nil
}

func findProjectFile(dir string) (string, error) {
	for folder := dir; ; {
		candidate := filepath.Join(folder, projectFileName)
		if info, err := os.Stat(candidate); err == nil && info.Mode().IsRegular() {
			return candidate, nil
		}
		parent := filepath.Dir(folder)
		if parent == folder {
			return "", fmt.Errorf("there is no %s in %s or any parent folder", projectFileName, dir)
		}
		folder = parent
	}
}

// start replaces this process with the command, so the command owns the
// terminal, the signals and the exit status. It returns only on failure.
func start(command, environment []string) error {
	path, err := exec.LookPath(command[0])
	if err != nil {
		var lookup *exec.Error
		if errors.As(err, &lookup) {
			return lookup.Err
		}
		return err
	}
	return syscall.Exec(path, command, environment)
}
