// Command secret-manager is the Secret Manager service and the local command
// its store's owner enrols the first device with.
package main

import (
	"context"
	"errors"
	"flag"
	"fmt"
	"io"
	"log/slog"
	"net/http"
	"os"
	"os/signal"
	"slices"
	"strings"
	"syscall"
	"time"

	"github.com/Astatine-213-Tian/secret-manager/internal/access"
	"github.com/Astatine-213-Tian/secret-manager/internal/api"
	"github.com/Astatine-213-Tian/secret-manager/internal/forward"
	"github.com/Astatine-213-Tian/secret-manager/internal/store"
)

// defaultDataFolder is where the service's container mounts the data folder.
const defaultDataFolder = "/data"

const usage = `usage: secret-manager serve  [-data DIR] [-listen ADDRESS] [-local-upstreams HOST[,HOST...]] -hosts NAME[,NAME...]
       secret-manager enrol  [-data DIR] FINGERPRINT DEVICE-NAME

serve answers plain HTTP: put a proxy that provides HTTPS in front of it.
enrol is a local command for the account that owns the data folder. It gives
the device Full access, whatever it was enrolled with before; enrol every
other device from the app.
`

func main() {
	// Every file this process creates is closed to other accounts.
	syscall.Umask(0o077)
	os.Exit(run(os.Args[1:], os.Stdout, os.Stderr, localCaller, serve))
}

// serveOptions is what `serve` was asked for. localUpstreams are the
// hosts forwarding may reach over plain HTTP: none unless named.
type serveOptions struct {
	data, listen          string
	hosts, localUpstreams []string
}

func list(commaSeparated string) []string {
	return slices.DeleteFunc(strings.Split(commaSeparated, ","), func(item string) bool { return strings.TrimSpace(item) == "" })
}

// identify names whoever runs a local command against the store in data.
type identify func(data string) (access.Caller, error)

func localCaller(data string) (access.Caller, error) {
	info, err := os.Stat(data)
	if err != nil {
		return access.Caller{}, fmt.Errorf("data folder: %w", err)
	}
	owner, ok := info.Sys().(*syscall.Stat_t)
	if !ok {
		return access.Caller{}, nil
	}
	return access.Local(uint32(os.Geteuid()), owner.Uid), nil
}

func run(args []string, stdout, stderr io.Writer, who identify, serve func(serveOptions, io.Writer) error) int {
	if len(args) == 0 {
		fmt.Fprint(stderr, usage)
		return 2
	}
	flags := flag.NewFlagSet(args[0], flag.ContinueOnError)
	flags.SetOutput(stderr)
	flags.Usage = func() { fmt.Fprint(stderr, usage) }
	data := flags.String("data", defaultDataFolder, "folder holding the database and the key file")
	var err error
	switch args[0] {
	case "serve":
		listen := flags.String("listen", "127.0.0.1:8080", "listen address")
		hosts := flags.String("hosts", "", "comma-separated names and addresses requests may be sent to")
		localUpstreams := flags.String("local-upstreams", "", "comma-separated hosts a Forwarding Rule may name over plain HTTP")
		if flags.Parse(args[1:]) != nil || flags.NArg() != 0 {
			return 2
		}
		err = serve(serveOptions{data: *data, listen: *listen, hosts: list(*hosts), localUpstreams: list(*localUpstreams)}, stderr)
	case "enrol":
		if flags.Parse(args[1:]) != nil || flags.NArg() != 2 {
			fmt.Fprint(stderr, usage)
			return 2
		}
		err = enrol(who, *data, flags.Arg(0), flags.Arg(1), stdout)
	default:
		fmt.Fprint(stderr, usage)
		return 2
	}
	if err != nil {
		fmt.Fprintf(stderr, "secret-manager %s: %s\n", args[0], strings.TrimPrefix(err.Error(), store.ErrInvalid.Error()+": "))
		return 1
	}
	return 0
}

func serve(options serveOptions, logs io.Writer) error {
	if len(options.hosts) == 0 {
		return errors.New("-hosts must name at least one address requests may be sent to")
	}
	st, err := store.Open(options.data)
	if err != nil {
		return err
	}
	defer st.Close()
	log := slog.New(slog.NewJSONHandler(logs, nil))
	server := &http.Server{
		Addr:    options.listen,
		Handler: api.New(st, options.hosts, forward.New(options.localUpstreams, log), log),
		// Go's own answer to `OPTIONS *` would skip the handler's guard.
		DisableGeneralOptionsHandler: true,
		MaxHeaderBytes:               32 << 10,
		ReadHeaderTimeout:            10 * time.Second,
		ReadTimeout:                  30 * time.Second,
		WriteTimeout:                 30 * time.Second,
		IdleTimeout:                  2 * time.Minute,
	}
	stop, cancel := signal.NotifyContext(context.Background(), syscall.SIGINT, syscall.SIGTERM)
	defer cancel()
	failed := make(chan error, 1)
	go func() { failed <- server.ListenAndServe() }()
	log.Info("listening", "address", options.listen, "hosts", options.hosts, "local_upstreams", options.localUpstreams)
	select {
	case err := <-failed:
		return err
	case <-stop.Done():
	}
	drain, release := context.WithTimeout(context.Background(), 10*time.Second)
	defer release()
	return server.Shutdown(drain)
}

// openLocal opens the store for a local command, which only the store's
// owner may run.
func openLocal(who identify, action access.Action, data string) (*store.Store, error) {
	caller, err := who(data)
	if err != nil {
		return nil, err
	}
	if !access.May(caller, action) {
		return nil, errors.New("refused: this command is for the account that owns the data folder")
	}
	return store.Open(data)
}

func enrol(who identify, data, fingerprintText, name string, stdout io.Writer) error {
	st, err := openLocal(who, access.EnrolDevice, data)
	if err != nil {
		return err
	}
	defer st.Close()
	fingerprint, err := access.ParseFingerprint(fingerprintText)
	if err != nil {
		return err
	}
	ctx := context.Background()
	before, err := st.Device(ctx, fingerprint)
	switch {
	case err == nil && before.Role == access.Manage:
		fmt.Fprintf(stdout, "Already enrolled as %q.\n", before.Name)
		return nil
	case err == nil:
		// This command is the way back in, so a device the app approved for
		// less is enrolled again.
		if err := st.RemoveDevice(ctx, fingerprint); err != nil {
			return err
		}
		fmt.Fprintf(stdout, "%q was enrolled as %s.\n", before.Name, before.Role.Title())
	case !errors.Is(err, store.ErrNotFound):
		return err
	}
	if err := st.Enrol(ctx, store.Device{Fingerprint: fingerprint, Name: name, Role: access.Manage, ApprovedBy: store.ApprovedByRoot}); err != nil {
		return err
	}
	fmt.Fprintf(stdout, "Enrolled %q with Full access.\n", name)
	return nil
}
