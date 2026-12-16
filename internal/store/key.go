package store

import (
	"crypto/aes"
	"crypto/cipher"
	"crypto/hkdf"
	"crypto/hmac"
	"crypto/rand"
	"crypto/sha256"
	"encoding/hex"
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"strings"
	"time"
)

const dataKeyBytes = 32

// sealer encrypts values with the data key. Each value is bound to the scope
// and name it is stored under, so a row copied over another does not decrypt.
type sealer struct {
	aead           cipher.AEAD
	placeholderKey []byte
	check          string
}

func newSealer(dataKey []byte) (*sealer, error) {
	valueKey, err := hkdf.Key(sha256.New, dataKey, nil, "secret-manager/values/v1", 32)
	if err != nil {
		return nil, err
	}
	placeholderKey, err := hkdf.Key(sha256.New, dataKey, nil, "secret-manager/placeholders/v1", 32)
	if err != nil {
		return nil, err
	}
	check, err := hkdf.Key(sha256.New, dataKey, nil, "secret-manager/key-check/v1", 16)
	if err != nil {
		return nil, err
	}
	block, err := aes.NewCipher(valueKey)
	if err != nil {
		return nil, err
	}
	aead, err := cipher.NewGCMWithRandomNonce(block)
	if err != nil {
		return nil, err
	}
	return &sealer{aead: aead, placeholderKey: placeholderKey, check: hex.EncodeToString(check)}, nil
}

func (s *sealer) seal(project, name, value string) []byte {
	return s.aead.Seal(nil, nil, []byte(value), binding(project, name))
}

func (s *sealer) open(project, name string, sealed []byte) (string, error) {
	value, err := s.aead.Open(nil, nil, sealed, binding(project, name))
	if err != nil {
		return "", fmt.Errorf("decrypt %s: the stored value does not match the data key", name)
	}
	return string(value), nil
}

// placeholder is what a device is handed for a Forwarded Secret. It is
// derived, not stored: the service recognises it for as long as this enrolment
// lasts, and it reveals neither key nor credential. The time of enrolment is in
// it so that approving a removed device again revives no old Placeholder.
func (s *sealer) placeholder(device Device, project, name string) []byte {
	mac := hmac.New(sha256.New, s.placeholderKey)
	mac.Write([]byte(device.Fingerprint + "\x00" + device.EnrolledAt.UTC().Format(time.RFC3339) + "\x00" + project + "\x00" + name))
	return mac.Sum(nil)
}

func binding(project, name string) []byte {
	return []byte(project + "\x00" + name)
}

// loadDataKey reads the key file, creating it only for a store that has no
// database yet: a new key beside an existing database would leave every stored
// value unreadable while looking healthy.
func loadDataKey(path string, databaseExists bool) ([]byte, error) {
	if _, err := os.Stat(path); errors.Is(err, os.ErrNotExist) {
		if databaseExists {
			return nil, fmt.Errorf("%w: %s", ErrKeyMissing, path)
		}
		if err := createDataKey(path); err != nil {
			return nil, fmt.Errorf("create key file: %w", err)
		}
	}
	info, err := os.Stat(path)
	if err != nil {
		return nil, err
	}
	if err := requireOwnerOnly(path, info); err != nil {
		return nil, err
	}
	encoded, err := os.ReadFile(path)
	if err != nil {
		return nil, err
	}
	key, err := hex.DecodeString(strings.TrimSpace(string(encoded)))
	if err != nil || len(key) != dataKeyBytes {
		return nil, fmt.Errorf("key file %s does not hold a %d-byte key", path, dataKeyBytes)
	}
	return key, nil
}

// createDataKey writes a new key to a draft and links it into place, so the
// key file is either absent or whole. Of two processes starting an empty
// store together, the second finds the name taken and reads the first one's
// key.
func createDataKey(path string) error {
	key := make([]byte, dataKeyBytes)
	if _, err := rand.Read(key); err != nil {
		return err
	}
	draft, err := os.CreateTemp(filepath.Dir(path), keyFile+".draft-*")
	if err != nil {
		return err
	}
	defer os.Remove(draft.Name())
	_, err = draft.WriteString(hex.EncodeToString(key) + "\n")
	if err == nil {
		err = draft.Sync()
	}
	if closeErr := draft.Close(); err == nil {
		err = closeErr
	}
	if err != nil {
		return err
	}
	if err := os.Link(draft.Name(), path); err != nil && !errors.Is(err, os.ErrExist) {
		return err
	}
	return syncDirectory(filepath.Dir(path))
}

func syncDirectory(dir string) error {
	handle, err := os.Open(dir)
	if err != nil {
		return err
	}
	defer handle.Close()
	return handle.Sync()
}

func requireOwnerOnly(path string, info os.FileInfo) error {
	if info.Mode().Perm()&0o077 != 0 {
		return fmt.Errorf("%s is open to other accounts (mode %04o); it must be owner-only", path, info.Mode().Perm())
	}
	return nil
}
