package store

import (
	"context"
	"crypto/hmac"
	"database/sql"
	"encoding/hex"
	"errors"
	"regexp"
	"slices"
	"strings"
	"time"
	"unicode"
	"unicode/utf8"

	"github.com/Astatine-213-Tian/secret-manager/internal/access"
)

// ApprovedByRoot is a Device's approver when it was enrolled by the local
// command instead of by another device.
const ApprovedByRoot = "root"

// Device is an Enrolled Device. The store keeps only the fingerprint of its
// credential, so a copy of the database cannot be used to sign in.
type Device struct {
	Fingerprint string
	Name        string
	Role        access.Role
	ApprovedBy  string
	EnrolledAt  time.Time
}

var fingerprintPattern = regexp.MustCompile(`^[0-9a-f]{64}$`)

func checkDevice(device Device) error {
	if !fingerprintPattern.MatchString(device.Fingerprint) {
		return invalid("a fingerprint is 64 hexadecimal characters")
	}
	if device.ApprovedBy != ApprovedByRoot && !fingerprintPattern.MatchString(device.ApprovedBy) {
		return invalid("a device is approved by root or by an enrolled device")
	}
	if !slices.Contains(access.Roles, device.Role) {
		return invalid("a device's role is manage, read or run")
	}
	return checkDeviceName(device.Name)
}

func checkDeviceName(name string) error {
	if name == "" || name != strings.TrimSpace(name) || utf8.RuneCountInString(name) > 64 || !utf8.ValidString(name) ||
		strings.ContainsFunc(name, unicode.IsControl) {
		return invalid("a device name is 1 to 64 printable characters")
	}
	return nil
}

// Enrol records a device; EnrolledAt is set by the store. It refuses a
// fingerprint that is already enrolled.
func (s *Store) Enrol(ctx context.Context, device Device) error {
	if err := checkDevice(device); err != nil {
		return err
	}
	result, err := s.db.ExecContext(ctx, `
		INSERT INTO devices (fingerprint, name, role, approved_by, enrolled_at) VALUES (?, ?, ?, ?, ?) ON CONFLICT DO NOTHING`,
		device.Fingerprint, device.Name, device.Role, device.ApprovedBy, now())
	return affected(result, err, ErrExists)
}

func (s *Store) Devices(ctx context.Context) ([]Device, error) {
	rows, err := s.db.QueryContext(ctx, `SELECT fingerprint, name, role, approved_by, enrolled_at FROM devices ORDER BY enrolled_at, fingerprint`)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	devices := []Device{}
	for rows.Next() {
		device, err := scanDevice(rows.Scan)
		if err != nil {
			return nil, err
		}
		devices = append(devices, device)
	}
	return devices, rows.Err()
}

// Device returns the Enrolled Device with this fingerprint, or ErrNotFound.
func (s *Store) Device(ctx context.Context, fingerprint string) (Device, error) {
	device, err := scanDevice(s.db.QueryRowContext(ctx,
		`SELECT fingerprint, name, role, approved_by, enrolled_at FROM devices WHERE fingerprint = ?`, fingerprint).Scan)
	if errors.Is(err, sql.ErrNoRows) {
		return Device{}, ErrNotFound
	}
	return device, err
}

// RenameDevice changes what a device is called and nothing else: it keeps its
// role, and the Placeholders it was handed stay good.
func (s *Store) RenameDevice(ctx context.Context, fingerprint, name string) error {
	if err := checkDeviceName(name); err != nil {
		return err
	}
	result, err := s.db.ExecContext(ctx, `UPDATE devices SET name = ? WHERE fingerprint = ?`, name, fingerprint)
	return affected(result, err, ErrNotFound)
}

func (s *Store) RemoveDevice(ctx context.Context, fingerprint string) error {
	result, err := s.db.ExecContext(ctx, `DELETE FROM devices WHERE fingerprint = ?`, fingerprint)
	return affected(result, err, ErrNotFound)
}

func scanDevice(scan func(dest ...any) error) (Device, error) {
	var (
		device   Device
		enrolled string
	)
	if err := scan(&device.Fingerprint, &device.Name, &device.Role, &device.ApprovedBy, &enrolled); err != nil {
		return Device{}, err
	}
	var err error
	device.EnrolledAt, err = parseTime(enrolled)
	return device, err
}

// Role returns the role fingerprint is enrolled with, and false when it is not
// enrolled.
func (s *Store) Role(ctx context.Context, fingerprint string) (access.Role, bool, error) {
	device, err := s.Device(ctx, fingerprint)
	if errors.Is(err, ErrNotFound) {
		return "", false, nil
	}
	return device.Role, err == nil, err
}

// Placeholder is what the device with this fingerprint is handed, in place of
// the value, for the Secret project sees under name.
func (s *Store) Placeholder(ctx context.Context, fingerprint, project, name string) (string, error) {
	device, err := s.Device(ctx, fingerprint)
	if err != nil {
		return "", err
	}
	return hex.EncodeToString(s.sealer.placeholder(device, project, name)), nil
}

// PlaceholderDevice returns the device that was handed one of presented for
// the Secret project sees under name. Only a device that holds the Run role
// now counts, so removing a device ends its Placeholders.
func (s *Store) PlaceholderDevice(ctx context.Context, project, name string, presented []string) (string, bool, error) {
	devices, err := s.Devices(ctx)
	if err != nil {
		return "", false, err
	}
	for _, device := range devices {
		if device.Role != access.Run {
			continue
		}
		handed := []byte(hex.EncodeToString(s.sealer.placeholder(device, project, name)))
		for _, candidate := range presented {
			if hmac.Equal(handed, []byte(candidate)) {
				return device.Fingerprint, true, nil
			}
		}
	}
	return "", false, nil
}
