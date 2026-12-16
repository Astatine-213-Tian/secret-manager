# Every client enrols, with a role

Status: accepted, 2026-12-15. Replaces "use is open to the tailnet"
(2026-12-13), under which any device on one private network could use a Secret
without proving anything.

Every caller but a health check proves which Enrolled Device it is, on any
network, the service's own machine included. A device is approved once, by its
Fingerprint, and the approver gives it one role:

| Role | Title | May |
|---|---|---|
| `manage` | Full access | List, view, change and import Secrets; approve, rename and remove devices |
| `read` | Read only | Fetch real values by project and name, and list a project's names |
| `run` | Run only | List a project's names, and be handed what its Deliveries give a development machine |

The old rule leaned on one private network to say who was calling. The service
now answers behind whatever provides HTTPS, possibly on the internet, so the
network says nothing. Proof costs one approval per machine and no prompt per
use, so a command an agent starts still needs no login.

A role is stored with the device and checked by the service alone. Roles do
not nest: `manage` cannot call `/run`, so a credential does only what its
holder was approved for. Changing a role is removing the device and approving
it again.

A credential is a random secret the device keeps: the Mac app in a Keychain
item gated by Touch ID or the login password, the `secrets` CLI in an
owner-only file. The store holds its Fingerprint, so enrolment moves nothing
secret. The first device is enrolled by the service's own command, run as the
account that owns the data folder; it always gets `manage`. Nothing an
unproven caller sends is stored.

A credential leaves a device only over HTTPS, whose certificate proves the
service, or over plain HTTP to the same machine. It belongs to one address and
is never sent to another, so no client follows a redirect.

Rejected:

- **Trusting a private network such as a tailnet.** It would be a second rule
  beside HTTPS, for one vendor's address ranges.
- **A role in the enrolment request.** The device would choose its own
  standing and the approver would have to notice.
- **Prompt or approval per use.** It stands in front of every agent run, and
  an agent that can use the CLI can use the login.
- **Enrolment requests the service collects for approval.** They give any
  caller something to write and the user a list to check against.

Accepted costs: the CLI's credential is readable by any process of its user,
which could then read every Injected value and spend every Forwarded Secret
until the device is removed. A `read` device can fetch any value it can name.
