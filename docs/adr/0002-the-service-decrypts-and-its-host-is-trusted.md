# The service decrypts, and its host is trusted

Status: accepted, 2026-12-15.

Values are encrypted at rest with AES-256-GCM under a random Data Key kept in
a file beside the database, each bound to its project and name. The service
decrypts to answer. No client holds the Data Key: a client holds only its own
Device Credential, and values reach it over HTTPS.

The machine that runs the service is trusted, and keeping it so is its
operator's responsibility. Encryption at rest protects a database copied
without its key file. It does not protect against that machine's root, its
disk taken whole, or code the operator deploys.

Forwarding needs this: the service attaches a value to a request while no
client is present to decrypt it. Services also start unattended, with no
person to type a password.

Rejected:

- **End-to-end encryption, as a password manager does it.** The service could
  not forward, every client would hold a key that opens everything, and a lost
  key would need a recovery scheme. It protects against an untrusted host,
  which is out of scope.
- **A master password or a sealed start.** A restart would wait for a person.

Accepted costs: whoever controls the host has every value. Losing the key file
loses every value.
