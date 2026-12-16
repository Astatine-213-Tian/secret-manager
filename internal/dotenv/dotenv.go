// Package dotenv reads and writes the environment-file format the deployment
// tooling validates: one unquoted NAME=value entry per line.
package dotenv

import (
	"bytes"
	"errors"
	"fmt"
	"io"
	"strings"
	"unicode/utf8"
)

const (
	MaxNameBytes  = 128
	MaxValueBytes = 64 << 10
)

type Entry struct {
	Name  string
	Value string
}

// ValidName reports whether name can head an entry: an upper-case letter, then
// upper-case letters, digits and underscores.
func ValidName(name string) bool {
	if name == "" || len(name) > MaxNameBytes {
		return false
	}
	for i := 0; i < len(name); i++ {
		c := name[i]
		switch {
		case c >= 'A' && c <= 'Z':
		case i > 0 && (c >= '0' && c <= '9' || c == '_'):
		default:
			return false
		}
	}
	return true
}

// CheckValue says why value cannot be written as one entry, or returns nil.
// It never quotes the value.
func CheckValue(value string) error {
	switch {
	case value == "":
		return errors.New("the value is empty")
	case len(value) > MaxValueBytes:
		return fmt.Errorf("the value is longer than %d bytes", MaxValueBytes)
	case !utf8.ValidString(value):
		return errors.New("the value is not valid UTF-8")
	case strings.ContainsAny(value, "\n\r\x00"):
		return errors.New("the value spans more than one line")
	}
	return nil
}

// Parse reads entries in file order. Blank lines and lines starting with # are
// skipped. Errors name the line and never repeat its content.
func Parse(content []byte) ([]Entry, error) {
	var entries []Entry
	seen := map[string]bool{}
	for number, line := range bytes.Split(content, []byte("\n")) {
		line = bytes.TrimSuffix(line, []byte("\r"))
		trimmed := bytes.TrimLeft(line, " \t")
		if len(trimmed) == 0 || trimmed[0] == '#' {
			continue
		}
		name, value, found := strings.Cut(string(line), "=")
		if !found || !ValidName(name) {
			return nil, fmt.Errorf("line %d is not a NAME=value entry", number+1)
		}
		if seen[name] {
			return nil, fmt.Errorf("line %d repeats %s", number+1, name)
		}
		if err := CheckValue(value); err != nil {
			return nil, fmt.Errorf("line %d: %s: %w", number+1, name, err)
		}
		seen[name] = true
		entries = append(entries, Entry{Name: name, Value: value})
	}
	return entries, nil
}

// Write emits one NAME=value line per entry.
func Write(w io.Writer, entries []Entry) error {
	for _, entry := range entries {
		if _, err := fmt.Fprintf(w, "%s=%s\n", entry.Name, entry.Value); err != nil {
			return err
		}
	}
	return nil
}
