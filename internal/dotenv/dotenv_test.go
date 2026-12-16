package dotenv

import (
	"bytes"
	"strings"
	"testing"
)

func TestParseReadsEntriesAndSkipsCommentsAndBlankLines(t *testing.T) {
	content := "# comment\n\nFIRST=one\r\n  # indented comment\nSECOND=a=b c #d\n"
	entries, err := Parse([]byte(content))
	if err != nil {
		t.Fatal(err)
	}
	want := []Entry{{"FIRST", "one"}, {"SECOND", "a=b c #d"}}
	if len(entries) != len(want) {
		t.Fatalf("entries = %v, want %v", entries, want)
	}
	for i := range want {
		if entries[i] != want[i] {
			t.Errorf("entry %d = %v, want %v", i, entries[i], want[i])
		}
	}
}

func TestParseRefusesMalformedContentWithoutRepeatingIt(t *testing.T) {
	for name, content := range map[string]string{
		"no separator":   "FIRST=one\nsk-live-value\n",
		"lower-case":     "first=sk-live-value\n",
		"export prefix":  "export FIRST=sk-live-value\n",
		"empty value":    "FIRST=\n",
		"repeated name":  "FIRST=one\nFIRST=sk-live-value\n",
		"leading digit":  "1FIRST=sk-live-value\n",
		"invalid UTF-8":  "FIRST=\xff\n",
		"embedded NUL":   "FIRST=a\x00b\n",
		"carriage break": "FIRST=a\rb\n",
	} {
		t.Run(name, func(t *testing.T) {
			_, err := Parse([]byte(content))
			if err == nil {
				t.Fatal("Parse accepted malformed content")
			}
			if strings.Contains(err.Error(), "sk-live-value") {
				t.Fatalf("error repeats the line: %v", err)
			}
		})
	}
}

func TestWriteRoundTripsThroughParse(t *testing.T) {
	entries := []Entry{{"FIRST", "one"}, {"SECOND", "two words = kept"}}
	var out bytes.Buffer
	if err := Write(&out, entries); err != nil {
		t.Fatal(err)
	}
	parsed, err := Parse(out.Bytes())
	if err != nil {
		t.Fatal(err)
	}
	if len(parsed) != 2 || parsed[0] != entries[0] || parsed[1] != entries[1] {
		t.Fatalf("round trip = %v, want %v", parsed, entries)
	}
}

func TestCheckValueRefusesWhatOneLineCannotHold(t *testing.T) {
	for name, value := range map[string]string{
		"empty":     "",
		"two lines": "a\nb",
		"too long":  strings.Repeat("x", MaxValueBytes+1),
	} {
		if CheckValue(value) == nil {
			t.Errorf("%s value accepted", name)
		}
	}
	if err := CheckValue("Bearer abc def"); err != nil {
		t.Errorf("ordinary value refused: %v", err)
	}
}
