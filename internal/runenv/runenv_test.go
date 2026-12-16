package runenv

import (
	"maps"
	"slices"
	"strings"
	"testing"
)

const (
	address     = "http://vault:800/forward/demo/OPENROUTER_API_KEY"
	placeholder = "0000000000000000"
	value       = "injected-value-marker-77c0"
)

func parse(t *testing.T, content string) ProjectFile {
	t.Helper()
	file, err := ParseProjectFile([]byte(content))
	if err != nil {
		t.Fatal(err)
	}
	return file
}

func TestBuildHandsEachSecretOverByItsDelivery(t *testing.T) {
	file := parse(t, `{
		"project": "demo",
		"forward": {
			"OPENROUTER_API_KEY": {"address": "OPENROUTER_BASE_URL", "path": "/api/v1"},
			"TMDB_API_TOKEN": {"address": "TMDB_BASE_URL"}
		}
	}`)
	environment, err := Build(file, Answer{HasOwnSecrets: true, Secrets: []Delivered{
		{Name: "BLOG_TOKEN", Delivery: "injected", Value: value},
		{Name: "GMAIL_CLIENT_SECRET", Delivery: "injected", Value: "another-" + value},
		{Name: "GALLERY_API_KEY", Delivery: "host-only"},
		// Forwarded, and not wired by the file: the command gets nothing for it.
		{Name: "NOTION_API_TOKEN", Delivery: "forwarded", Address: "http://vault:800/forward/demo/NOTION_API_TOKEN", Placeholder: placeholder},
		{Name: "OPENROUTER_API_KEY", Delivery: "forwarded", Address: address, Placeholder: placeholder},
		// A value in a Forwarded or Host-only answer is not what the command is handed.
		{Name: "TMDB_API_TOKEN", Delivery: "forwarded", Address: "http://vault:800/forward/demo/TMDB_API_TOKEN", Placeholder: placeholder, Value: "stray-" + value},
		{Name: "ZEBRA_KEY", Delivery: "host-only", Value: "stray-" + value},
	}})
	if err != nil {
		t.Fatal(err)
	}
	want := map[string]string{
		"BLOG_TOKEN":          value,
		"GMAIL_CLIENT_SECRET": "another-" + value,
		"OPENROUTER_API_KEY":  placeholder,
		"OPENROUTER_BASE_URL": address + "/api/v1",
		"TMDB_API_TOKEN":      placeholder,
		"TMDB_BASE_URL":       "http://vault:800/forward/demo/TMDB_API_TOKEN",
	}
	if !maps.Equal(environment.Set, want) {
		t.Errorf("Set = %v, want %v", environment.Set, want)
	}
	if environment.OnlyGlobal {
		t.Error("a project with Secrets of its own is reported as holding none")
	}
}

func TestAProjectFileThatOnlyNamesItsProjectIsEnough(t *testing.T) {
	file := parse(t, `{"project": "blog"}`)
	answer := Answer{Secrets: []Delivered{
		{Name: "BLOG_TOKEN", Delivery: "injected", Value: value},
		{Name: "OPENROUTER_API_KEY", Delivery: "forwarded", Address: address, Placeholder: placeholder},
	}}
	environment, err := Build(file, answer)
	if err != nil || !maps.Equal(environment.Set, map[string]string{"BLOG_TOKEN": value}) {
		t.Errorf("Build = %v, %v", environment.Set, err)
	}
	if !environment.OnlyGlobal {
		t.Error("a project the Secret Manager holds no Secret for is not reported")
	}
	if environment, err := Build(file, Answer{}); err != nil || len(environment.Set) != 0 {
		t.Errorf("no Secret at all: %v, %v", environment, err)
	}
}

func TestBuildRefusesWhatWouldLeaveTheCommandWithoutWhatTheFileWires(t *testing.T) {
	file := parse(t, `{"project": "demo", "forward": {"OPENROUTER_API_KEY": {"address": "OPENROUTER_BASE_URL"}, "ZEBRA_KEY": {"address": "ZEBRA_URL"}}}`)
	injected := Delivered{Name: "BLOG_TOKEN", Delivery: "injected", Value: value}
	forwarded := Delivered{Name: "OPENROUTER_API_KEY", Delivery: "forwarded", Address: address, Placeholder: placeholder}
	zebra := Delivered{Name: "ZEBRA_KEY", Delivery: "forwarded", Address: address, Placeholder: placeholder}

	for name, tc := range map[string]struct {
		answer []Delivered
		want   string
	}{
		"wired Secrets that do not exist": {[]Delivered{injected}, `"forward" names OPENROUTER_API_KEY, ZEBRA_KEY: neither project demo nor the global scope holds`},
		"a wired Secret that is Injected": {[]Delivered{forwarded, {Name: "ZEBRA_KEY", Delivery: "injected", Value: value}}, `"forward" names ZEBRA_KEY, whose Delivery is injected`},
		"a wired Secret, Host-only":       {[]Delivered{forwarded, {Name: "ZEBRA_KEY", Delivery: "host-only"}}, `"forward" names ZEBRA_KEY, whose Delivery is host-only`},
		"forwarded, nothing to set":       {[]Delivered{forwarded, {Name: "ZEBRA_KEY", Delivery: "forwarded"}}, "answer for ZEBRA_KEY has no forwarding address or placeholder"},
		"an address that is Injected":     {[]Delivered{forwarded, zebra, {Name: "ZEBRA_URL", Delivery: "injected", Value: value}}, "ZEBRA_KEY: its address variable ZEBRA_URL is also a Secret"},
		"an address that is Host-only":    {[]Delivered{forwarded, zebra, {Name: "ZEBRA_URL", Delivery: "host-only"}}, "ZEBRA_KEY: its address variable ZEBRA_URL is also a Secret"},
		"injected, no value":              {[]Delivered{forwarded, zebra, {Name: "BLOG_TOKEN", Delivery: "injected"}}, "answer for BLOG_TOKEN has no value"},
		"a Delivery from the future":      {[]Delivered{forwarded, zebra, {Name: "UNRELATED_KEY", Delivery: "brokered", Value: value}}, `UNRELATED_KEY has a Delivery this secrets CLI does not know: "brokered"`},
		"a name that is no variable":      {[]Delivered{forwarded, zebra, {Name: "LD_PRELOAD=x", Delivery: "injected", Value: value}}, "is not a Secret name"},
		"a lower-case name":               {[]Delivered{forwarded, zebra, {Name: "path", Delivery: "injected", Value: value}}, "is not a Secret name"},
		"a name answered twice":           {[]Delivered{forwarded, zebra, injected, injected}, "names BLOG_TOKEN twice"},
	} {
		environment, err := Build(file, Answer{HasOwnSecrets: true, Secrets: tc.answer})
		if err == nil || !strings.Contains(err.Error(), tc.want) {
			t.Errorf("%s: %v, want an error holding %q", name, err, tc.want)
		}
		if err != nil && strings.Contains(err.Error(), value) {
			t.Errorf("%s: the error repeats a value: %v", name, err)
		}
		if len(environment.Set) != 0 {
			t.Errorf("%s: variables were handed over all the same: %v", name, environment.Set)
		}
	}
}

func TestAProjectFileIsRefusedWhenItCannotBeActedOn(t *testing.T) {
	wired := func(wiring string) string {
		return `{"project": "demo", "forward": {"TMDB_API_TOKEN": ` + wiring + `}}`
	}
	for name, content := range map[string]string{
		"not JSON":                         `project = demo`,
		"no project":                       `{"forward": {"TMDB_API_TOKEN": {"address": "TMDB_URL"}}}`,
		"a second document":                `{"project": "demo"} {"project": "other"}`,
		"a project in upper case":          `{"project": "Demo"}`,
		"a project with a slash":           `{"project": "demo/../other"}`,
		"a project that is a dot segment":  `{"project": ".."}`,
		"a project with an escape":         `{"project": "%64emo"}`,
		"a project of 65 characters":       `{"project": "` + strings.Repeat("a", 65) + `"}`,
		"the list of Secrets it once held": `{"project": "demo", "secrets": {"BLOG_TOKEN": {}}}`,
		"an unknown field":                 `{"project": "demo", "service": "http://elsewhere.example"}`,
		"a value":                          wired(`{"address": "TMDB_URL", "value": "x"}`),
		"a lower-case Secret":              `{"project": "demo", "forward": {"tmdb_api_token": {"address": "TMDB_URL"}}}`,
		"a wiring without an address":      wired(`{}`),
		"a path without an address":        wired(`{"path": "/3"}`),
		"an address with a dash":           wired(`{"address": "TMDB-URL"}`),
		"an address holding an entry":      wired(`{"address": "TMDB_URL=x"}`),
		"an address that is wired too":     `{"project": "demo", "forward": {"TMDB_API_TOKEN": {"address": "OPENROUTER_API_KEY"}, "OPENROUTER_API_KEY": {"address": "BASE_URL"}}}`,
		"a shared address":                 `{"project": "demo", "forward": {"TMDB_API_TOKEN": {"address": "BASE_URL"}, "OPENROUTER_API_KEY": {"address": "BASE_URL"}}}`,
	} {
		if file, err := ParseProjectFile([]byte(content)); err == nil {
			t.Errorf("%s was accepted as %+v", name, file)
		}
	}
}

// Where a key may be sent is its Forwarding Rule's, in the store. A Project
// File can name no part of a rule, and its path only lengthens the Secret's
// own forwarding address.
func TestNothingInAProjectFileSaysWhereAKeyIsSent(t *testing.T) {
	wired := func(wiring string) string {
		return `{"project": "demo", "forward": {"OPENROUTER_API_KEY": ` + wiring + `}}`
	}
	for name, content := range map[string]string{
		"an upstream":              wired(`{"address": "OPENROUTER_BASE_URL", "upstream": "https://elsewhere.example"}`),
		"a header":                 wired(`{"address": "OPENROUTER_BASE_URL", "header": "X-Api-Key"}`),
		"a template":               wired(`{"address": "OPENROUTER_BASE_URL", "template": "{value}"}`),
		"a Forwarding Rule":        wired(`{"address": "OPENROUTER_BASE_URL", "forwarding_rule": {"upstream": "https://elsewhere.example"}}`),
		"an upstream for the file": `{"project": "demo", "upstream": "https://elsewhere.example"}`,
		"a path without a slash":   wired(`{"address": "OPENROUTER_BASE_URL", "path": "api"}`),
		"a path with a query":      wired(`{"address": "OPENROUTER_BASE_URL", "path": "/api?key=x"}`),
		"a path with a fragment":   wired(`{"address": "OPENROUTER_BASE_URL", "path": "/api#x"}`),
		"a path naming a host":     wired(`{"address": "OPENROUTER_BASE_URL", "path": "//elsewhere.example/api"}`),
		"a path with a login":      wired(`{"address": "OPENROUTER_BASE_URL", "path": "@elsewhere.example/api"}`),
		"a path with a port":       wired(`{"address": "OPENROUTER_BASE_URL", "path": ":443/api"}`),
		"a path that climbs":       wired(`{"address": "OPENROUTER_BASE_URL", "path": "/../../other/OTHER_KEY"}`),
		"a path that climbs later": wired(`{"address": "OPENROUTER_BASE_URL", "path": "/api/../../OTHER_KEY"}`),
		"an escaped climb":         wired(`{"address": "OPENROUTER_BASE_URL", "path": "/%2e%2e/%2E%2E/other/OTHER_KEY"}`),
		"a backslash":              wired(`{"address": "OPENROUTER_BASE_URL", "path": "/..\\..\\other"}`),
		"a dot segment":            wired(`{"address": "OPENROUTER_BASE_URL", "path": "/./api"}`),
		"a hidden segment":         wired(`{"address": "OPENROUTER_BASE_URL", "path": "/.api"}`),
		"an empty segment":         wired(`{"address": "OPENROUTER_BASE_URL", "path": "/api//v1"}`),
		"only a slash":             wired(`{"address": "OPENROUTER_BASE_URL", "path": "/"}`),
	} {
		if file, err := ParseProjectFile([]byte(content)); err == nil {
			t.Errorf("%s was accepted as %+v", name, file)
		}
	}

	delivered := Delivered{Name: "OPENROUTER_API_KEY", Delivery: "forwarded", Address: address, Placeholder: placeholder}
	for _, path := range []string{"", "/api/v1", "/api/v1/", "/v1beta/openai", "/3", "/a.b/c_d/e-f~g"} {
		file := parse(t, wired(`{"address": "OPENROUTER_BASE_URL", "path": "`+path+`"}`))
		environment, err := Build(file, Answer{HasOwnSecrets: true, Secrets: []Delivered{delivered}})
		if err != nil {
			t.Errorf("path %q: %v", path, err)
			continue
		}
		// The variable holds the address the Secret Manager gave for this
		// Secret, then the path: nothing else can stand in it.
		if got := environment.Set["OPENROUTER_BASE_URL"]; got != address+path || len(environment.Set) != 2 {
			t.Errorf("path %q: the command is handed %v", path, environment.Set)
		}
	}
}

func TestApplyAddsToTheInheritedEnvironmentAndReplacesByName(t *testing.T) {
	got := Apply(
		[]string{"PATH=/usr/bin", "BLOG_TOKEN=from-an-outer-run", "BLOG_TOKEN_EXTRA=kept", "EMPTY="},
		map[string]string{"BLOG_TOKEN": value, "ADDED": "1"},
	)
	want := []string{"PATH=/usr/bin", "BLOG_TOKEN_EXTRA=kept", "EMPTY=", "ADDED=1", "BLOG_TOKEN=" + value}
	if !slices.Equal(got, want) {
		t.Errorf("Apply = %v, want %v", got, want)
	}
}
