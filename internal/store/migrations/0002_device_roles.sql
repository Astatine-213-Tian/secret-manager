-- Every device enrolled before roles existed could do everything. The column
-- has no default, so a device is never enrolled without choosing its role.
CREATE TABLE devices_with_role (
    fingerprint TEXT PRIMARY KEY,
    name TEXT NOT NULL,
    role TEXT NOT NULL CHECK (role IN ('manage', 'read', 'run')),
    approved_by TEXT NOT NULL,
    enrolled_at TEXT NOT NULL
) STRICT, WITHOUT ROWID;

INSERT INTO devices_with_role (fingerprint, name, role, approved_by, enrolled_at)
SELECT fingerprint, name, 'manage', approved_by, enrolled_at FROM devices;

DROP TABLE devices;

ALTER TABLE devices_with_role RENAME TO devices;
