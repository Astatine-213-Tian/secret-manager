package client

import (
	"context"
	"crypto/x509"
	"errors"
	"io"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
	"sync"
	"testing"
)

// The app's ServiceAddressTests holds the same cases: the two clients must
// not differ in where they send a credential.
func TestAnAddressIsHTTPSOrThisMachine(t *testing.T) {
	for text, want := range map[string]string{
		"https://secrets.example.com":       "https://secrets.example.com",
		"HTTPS://Secrets.Example.com:9443/": "https://secrets.example.com:9443",
		" https://100.64.0.1:9443 ":         "https://100.64.0.1:9443",
		"https://secrets.example.com:443":   "https://secrets.example.com",
		"https://[2001:DB8::1]:9443":        "https://[2001:db8::1]:9443",
		"http://127.0.0.1:800":              "http://127.0.0.1:800",
		"http://127.0.0.1:80/":              "http://127.0.0.1",
		"http://localhost:800":              "http://localhost:800",
		"http://[::1]:800":                  "http://[::1]:800",
	} {
		if got, err := ParseAddress(text); got != want || err != nil {
			t.Errorf("ParseAddress(%q) = %q, %v; want %q", text, got, err, want)
		}
		if got, err := ParseAddress(want); got != want || err != nil {
			t.Errorf("ParseAddress(%q) reads back as %q, %v", want, got, err)
		}
	}
	for _, text := range []string{
		"http://secrets.example.com",
		"http://100.64.0.1:800",
		"http://192.168.1.2:800",
		"http://localhost.example.com",
		"http://127.0.0.1.example.com",
		"http://127.1:800",
		"http://2130706433:800",
		"http://0x7f000001:800",
		"http://127.0.0.01:800",
		"http://127.0.0.2:800",
		"http://localhost.:800",
		"http://[::ffff:127.0.0.1]:800",
	} {
		if got, err := ParseAddress(text); err == nil || !strings.Contains(err.Error(), "plain HTTP") {
			t.Errorf("ParseAddress(%q) = %q, %v; want it refused as plain HTTP", text, got, err)
		}
	}
	for _, text := range []string{
		"",
		"secrets.example.com",
		"secrets.example.com:800",
		"ftp://secrets.example.com",
		"https://",
		"https://user@secrets.example.com",
		"http://127.0.0.1@secrets.example.com",
		"https://secrets.example.com/path",
		"https://secrets.example.com?a=b",
		"https://secrets.example.com?",
		"https://secrets.example.com#",
		"https://evil.example%2f.secrets.example.com",
		"http://[::1%25lo0]:800",
		"https://[fe80::1%25en0]",
		"https://secrets.example.com:port",
	} {
		if got, err := ParseAddress(text); err == nil {
			t.Errorf("ParseAddress(%q) = %q, want it refused", text, got)
		}
	}
}

func TestACredentialBelongsToOneAddress(t *testing.T) {
	path := filepath.Join(t.TempDir(), "kept", "enrolment.json")
	if _, err := Load(path); !errors.Is(err, ErrNotEnrolled) {
		t.Fatalf("Load before enrolling: %v", err)
	}
	first, err := Enrol(path, "https://secrets.example.com")
	if err != nil {
		t.Fatal(err)
	}
	if info, err := os.Stat(path); err != nil || info.Mode().Perm() != 0o600 {
		t.Fatalf("the enrolment is kept with %v, %v", info.Mode(), err)
	}
	if again, err := Enrol(path, "https://secrets.example.com/"); err != nil || again.Fingerprint() != first.Fingerprint() {
		t.Errorf("enrolling again made %s, %v; want %s", again.Fingerprint(), err, first.Fingerprint())
	}
	if loaded, err := Load(path); err != nil || loaded.Fingerprint() != first.Fingerprint() || loaded.Address() != "https://secrets.example.com" {
		t.Errorf("Load = %s at %s, %v", loaded.Fingerprint(), loaded.Address(), err)
	}
	elsewhere, err := Enrol(path, "https://other.example.com")
	if err != nil || elsewhere.Fingerprint() == first.Fingerprint() {
		t.Errorf("another address was given the same credential (%v)", err)
	}

	if err := os.Chmod(path, 0o644); err != nil {
		t.Fatal(err)
	}
	if _, err := Load(path); err == nil {
		t.Error("loaded an enrolment other accounts can read")
	}
	for name, content := range map[string]string{
		"not JSON":      "made-up",
		"no credential": `{"address": "https://secrets.example.com"}`,
		"plain HTTP":    `{"address": "http://secrets.example.com", "credential": "` + strings.Repeat("ab", 32) + `"}`,
	} {
		other := filepath.Join(t.TempDir(), "enrolment.json")
		if err := os.WriteFile(other, []byte(content), 0o600); err != nil {
			t.Fatal(err)
		}
		if _, err := Load(other); err == nil || strings.Contains(err.Error(), strings.Repeat("ab", 32)) {
			t.Errorf("%s: %v", name, err)
		}
	}
}

func TestFirstEnrolmentsAtOnceShowTheFingerprintThatIsKept(t *testing.T) {
	path := filepath.Join(t.TempDir(), "enrolment.json")
	shown := make([]string, 16)
	var enrolling sync.WaitGroup
	for i := range shown {
		enrolling.Go(func() {
			enrolment, err := Enrol(path, "https://secrets.example.com")
			if err != nil {
				t.Error(err)
				return
			}
			shown[i] = enrolment.Fingerprint()
		})
	}
	enrolling.Wait()
	kept, err := Load(path)
	if err != nil {
		t.Fatal(err)
	}
	for _, fingerprint := range shown {
		if fingerprint != kept.Fingerprint() {
			t.Errorf("shown %s, kept %s", fingerprint, kept.Fingerprint())
		}
	}
	if left, err := os.ReadDir(filepath.Dir(path)); err != nil || len(left) != 1 {
		t.Errorf("enrolling left %v, %v", left, err)
	}
}

func TestOverHTTPSTheCertificateProvesTheService(t *testing.T) {
	var asked int
	service := httptest.NewTLSServer(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
		asked++
		io.WriteString(w, `{"has_own_secrets": true, "secrets": [{"name": "API_KEY", "delivery": "forwarded", "path": "/forward/demo/API_KEY", "placeholder": "made-up"}]}`)
	}))
	t.Cleanup(service.Close)
	service.Config.ErrorLog = nil
	enrolment, err := Enrol(filepath.Join(t.TempDir(), "enrolment.json"), service.URL)
	if err != nil {
		t.Fatal(err)
	}

	if _, err := enrolment.Delivery(context.Background(), "demo"); err == nil || !strings.Contains(err.Error(), "certificate") {
		t.Errorf("a service whose certificate nothing vouches for: %v", err)
	}
	if asked != 0 {
		t.Fatal("the credential was sent to an unproven service")
	}

	roots = x509.NewCertPool()
	roots.AddCert(service.Certificate())
	t.Cleanup(func() { roots = nil })
	answer, err := enrolment.Delivery(context.Background(), "demo")
	if err != nil || len(answer.Secrets) != 1 || answer.Secrets[0].Address != service.URL+"/forward/demo/API_KEY" {
		t.Errorf("Delivery = %+v, %v", answer, err)
	}
}

func TestPlainHTTPStaysOnThisMachineWhateverTheNameResolvesTo(t *testing.T) {
	// A name only a tampered hosts file gives another address is not at
	// hand, so the enrolment is built past ParseAddress. 192.0.2.0/24 is
	// reserved for documentation and routed nowhere.
	_, err := Enrolment{address: "http://192.0.2.1:800"}.Delivery(context.Background(), "demo")
	if err == nil || !strings.Contains(err.Error(), "192.0.2.1:800, which is not this machine") {
		t.Errorf("Delivery = %v", err)
	}
}
