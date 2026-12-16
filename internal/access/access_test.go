package access

import (
	"context"
	"encoding/base64"
	"encoding/hex"
	"errors"
	"slices"
	"strings"
	"testing"
)

func TestMay(t *testing.T) {
	callers := map[string]Caller{
		"anyone":      {},
		"manage":      {Kind: Device, Role: Manage},
		"read":        {Kind: Device, Role: Read},
		"run":         {Kind: Device, Role: Run},
		"no role":     {Kind: Device},
		"placeholder": {Kind: Placeholder},
		"root":        {Kind: Root},
	}
	rules := map[Action]string{
		CheckHealth:    "anyone manage read run no-role placeholder root",
		ListSecrets:    "manage",
		ViewValue:      "manage",
		AddSecret:      "manage",
		EditSecret:     "manage",
		DeleteSecret:   "manage",
		ImportSecrets:  "manage",
		RenameProject:  "manage",
		DeleteProject:  "manage",
		ListDevices:    "manage",
		ApproveDevice:  "manage",
		RenameDevice:   "manage",
		RemoveDevice:   "manage",
		EnrolDevice:    "root",
		AskNames:       "read run",
		AskDelivery:    "run",
		FetchValues:    "read",
		ForwardRequest: "placeholder",
	}
	if len(rules) != len(granted) {
		t.Fatalf("the table covers %d of %d Actions", len(rules), len(granted))
	}
	for action := range granted {
		allowed, covered := rules[action]
		if !covered {
			t.Errorf("Action %d has no row", action)
			continue
		}
		for name, caller := range callers {
			want := slices.Contains(strings.Fields(allowed), strings.ReplaceAll(name, " ", "-"))
			if got := May(caller, action); got != want {
				t.Errorf("May(%s, Action %d) = %v, want %v", name, action, got, want)
			}
		}
	}
	for name, caller := range callers {
		if May(caller, Action(len(granted))) {
			t.Errorf("%s may perform an Action outside the table", name)
		}
	}
}

type enrolment struct {
	fingerprint string
	err         error
}

func (e enrolment) Role(_ context.Context, fingerprint string) (Role, bool, error) {
	if fingerprint != e.fingerprint {
		return "", false, e.err
	}
	return Read, true, e.err
}

func TestFromAuthorization(t *testing.T) {
	credential := []byte(strings.Repeat("k", CredentialBytes))
	encoded := hex.EncodeToString(credential)
	enrolled := enrolment{fingerprint: Fingerprint(credential)}
	device := Caller{Kind: Device, Role: Read, Fingerprint: Fingerprint(credential)}

	for name, tc := range map[string]struct {
		header string
		want   Caller
	}{
		"no header":            {"", Caller{}},
		"enrolled credential":  {"Bearer " + encoded, device},
		"scheme in lower case": {"bearer " + encoded, device},
		"another scheme":       {"Basic " + encoded, Caller{}},
		"not hexadecimal":      {"Bearer " + strings.Repeat("z", 64), Caller{}},
		"too short":            {"Bearer " + encoded[:62], Caller{}},
		"unknown credential":   {"Bearer " + strings.Repeat("00", CredentialBytes), Caller{}},
		"the fingerprint":      {"Bearer " + Fingerprint(credential), Caller{}},
	} {
		got, err := FromAuthorization(context.Background(), tc.header, enrolled)
		if err != nil || got != tc.want {
			t.Errorf("%s: %+v, %v; want %+v", name, got, err, tc.want)
		}
	}

	failing := enrolment{fingerprint: Fingerprint(credential), err: errors.New("store unavailable")}
	if got, err := FromAuthorization(context.Background(), "Bearer "+encoded, failing); err == nil || got.Kind != Anyone {
		t.Errorf("a failed lookup named the caller %+v (error %v)", got, err)
	}
}

func TestParseFingerprintAcceptsHowPeopleCopyIt(t *testing.T) {
	want := Fingerprint([]byte("credential"))
	grouped := strings.ToUpper(want[:16]) + " " + want[16:32] + ":" + want[32:48] + "-" + want[48:] + "\n"
	if got, err := ParseFingerprint(grouped); err != nil || got != want {
		t.Fatalf("ParseFingerprint = %q, %v; want %q", got, err, want)
	}
	for _, bad := range []string{"", want[:60], want + "00", strings.Repeat("g", 64)} {
		if _, err := ParseFingerprint(bad); err == nil {
			t.Errorf("accepted %q", bad)
		}
	}
}

func TestLocalCallerIsRootOnlyAsTheStoresOwner(t *testing.T) {
	const serviceID = 400001
	if got := Local(serviceID, serviceID); got.Kind != Root {
		t.Errorf("the store's owner is %s, want root", got.Kind)
	}
	for _, user := range []uint32{0, 1026} {
		if got := Local(user, serviceID); got.Kind != Anyone {
			t.Errorf("uid %d against the service's store is %s, want anyone", user, got.Kind)
		}
	}
}

type placeholders struct{ handed string }

func (p placeholders) PlaceholderDevice(_ context.Context, _, _ string, presented []string) (string, bool, error) {
	if slices.Contains(presented, p.handed) {
		return "a1", true, nil
	}
	return "", false, nil
}

func TestAPlaceholderIsFoundWhereverAConsumerPutsItsKey(t *testing.T) {
	handed := strings.Repeat("5f", 32)
	basic := func(text string) string { return "Basic " + base64.StdEncoding.EncodeToString([]byte(text)) }
	for value, want := range map[string]Kind{
		"Bearer " + handed:                  Placeholder,
		handed:                              Placeholder,
		"sk_" + handed:                      Placeholder,
		basic(handed + ":"):                 Placeholder,
		basic("user:" + handed):             Placeholder,
		"Bearer " + handed + "00":           Anyone,
		"Bearer " + handed[2:]:              Anyone,
		"Basic not base64":                  Anyone,
		"Bearer " + strings.ToUpper(handed): Anyone,
		"":                                  Anyone,
	} {
		caller, err := FromPlaceholder(context.Background(), map[string][]string{"X-Key": {value}}, "demo", "API_KEY", placeholders{handed})
		if err != nil || caller.Kind != want {
			t.Errorf("%q is %s, %v; want %s", value, caller.Kind, err, want)
		}
	}
}
