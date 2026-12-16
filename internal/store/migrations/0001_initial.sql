-- project is '' for the global scope.
CREATE TABLE secrets (
    project TEXT NOT NULL,
    name TEXT NOT NULL,
    delivery TEXT NOT NULL CHECK (delivery IN ('host-only', 'injected', 'forwarded')),
    forward_upstream TEXT,
    forward_header TEXT,
    forward_template TEXT,
    value BLOB NOT NULL,
    updated_at TEXT NOT NULL,
    PRIMARY KEY (project, name),
    CHECK ((delivery = 'forwarded') = (forward_upstream IS NOT NULL)),
    CHECK ((forward_upstream IS NULL) = (forward_header IS NULL)),
    CHECK ((forward_upstream IS NULL) = (forward_template IS NULL))
) STRICT, WITHOUT ROWID;

CREATE TABLE devices (
    fingerprint TEXT PRIMARY KEY,
    name TEXT NOT NULL,
    approved_by TEXT NOT NULL,
    enrolled_at TEXT NOT NULL
) STRICT, WITHOUT ROWID;

CREATE TABLE meta (
    key TEXT PRIMARY KEY,
    value TEXT NOT NULL
) STRICT, WITHOUT ROWID;
