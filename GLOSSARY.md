# Secret Manager

The Secret Manager keeps the real values its user's projects need in one
store, so no checkout holds a value and no agent can read one.

## Language

**Secret**:
A named value in the store.
_Avoid_: env var, key

**Project**:
The name a set of Secrets belongs to: a deploy package, a scheduled task, or
any folder with a Project File.

**Scope**:
Where a Secret applies: global, or one Project. A Project's Secret wins over a
global one with the same name.

**Delivery**:
What a development machine is handed for a Secret: Forwarded, Injected or
Host-only. It is set per Secret; a Read only device receives the real value
whatever it is.

**Forwarded**:
The Delivery in which a command gets a placeholder and the Secret Manager
attaches the real value to the requests it passes on to one upstream.

**Injected**:
The Delivery in which a command gets the real value. A labelled exception: an
agent can read it.

**Host-only**:
The default Delivery: a development machine gets nothing.

**Forwarding Rule**:
For a Forwarded Secret: the upstream, and the header and value template that
attach the Secret to a request.

**Forwarding Address**:
The address on the Secret Manager that a consumer of a Forwarded Secret sends
its requests to, in place of the upstream's own.

**Placeholder**:
What a Forwarded Secret's variable holds on a development machine. It is one
device's, for one Secret: the Secret Manager takes it as proof to forward, and
no upstream accepts it.

**Project File**:
A checked-in `secrets.json` naming the Project a folder's commands run under
and, for each Forwarded Secret they use, the variable that receives its
Forwarding Address. It lists no other Secret and holds no value.

**Enrolled Device**:
A client holding a Device Credential the store recognises: a Mac app, the
`secrets` command on one machine, or a server. One machine can be several.

**Role**:
What an Enrolled Device may do, chosen by its approver: Full access, Read only
or Run only.
_Avoid_: permission, scope

**Device Credential**:
The secret an Enrolled Device proves itself with. It stays on that device and
in its requests to the one address it enrolled with.
_Avoid_: login, token, password

**Fingerprint**:
The public name of a Device Credential. Enrolment passes the Fingerprint, never
the credential.

**Service Host**:
The machine the service runs on. It is trusted.

**Data Key**:
The random key that encrypts every stored value, kept in a file apart from the
database.
_Avoid_: master key, master password
