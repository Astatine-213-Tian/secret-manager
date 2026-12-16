# Operations

Running the service, on any machine. The machine is trusted, and keeping it so
is its operator's job
([ADR 0002](adr/0002-the-service-decrypts-and-its-host-is-trusted.md)).

## Run the service

`make dist` builds `dist/secret-manager`, a static linux/amd64 binary with no
dependency.

```bash
secret-manager serve -data /srv/secret-manager -listen 127.0.0.1:8080 -hosts secrets.example.com,127.0.0.1
```

- `-data` is a folder the service's account owns, mode `0700`. The service
  does not create it, and creates `store.db` and `data.key` in it.
- `-hosts` lists every name and address a client reaches the service by; any
  other `Host` is refused. Include `127.0.0.1` for clients on the same
  machine.
- Give the service an account of its own. In a container, run it as an id no
  other service has, with a read-only root filesystem and no capabilities.
- It listens on loopback unless `-listen` says otherwise. Publish the port on
  loopback alone, or on a network only the proxy shares,
  and below 1024 where other accounts of the machine could otherwise listen on
  it while the service is stopped.

## HTTPS

The service speaks plain HTTP and is meant to sit behind something that
provides HTTPS. Clients refuse plain HTTP to any other machine.

| In front | Reached from |
|---|---|
| `tailscale serve --bg --https=9443 http://127.0.0.1:8080` | Your tailnet only. Never `tailscale funnel`, which is public |
| `caddy reverse-proxy --from secrets.example.com --to 127.0.0.1:8080` | Wherever that name resolves |
| A tunnel such as `cloudflared` | The internet |

- The proxy must pass the `Host` header on as it came, and stream answers.
- Every route but `/health` needs an Enrolled Device's proof, so the address
  may be public. A private one is still the smaller target.
- Moving the service: stop it, copy the data folder with both files, start it
  elsewhere. A client's enrolment is bound to the address, so keep the name or
  enrol each client again.

## Enrol the first device

Open the Mac app, enter the service's address and click **Enrol This Mac**.
**Copy Command** copies `secret-manager enrol FINGERPRINT "DEVICE NAME"`
filled in. Run it as the account that owns the data folder, beside the running
service; add `-data` unless the folder is the default. Nothing in it is
secret. It gives **Full access**, also to a device approved for less, and is
the way back in when no device with Full access is left.

## Enrol another client

Approve its Fingerprint in an app with Full access, under **Devices**:

| Client | Shows its Fingerprint with | Give it |
|---|---|---|
| The app on another Mac | **Enrol This Mac** | Full access |
| `secrets` on a development machine | `secrets enrol ADDRESS` | Run only |
| A server that fetches values | Its own tool: the SHA-256 of 32 random bytes | Read only |

**Edit** changes a device's name and nothing else. To change a role, remove the
device and approve it again. Removing a device
ends its credential and its Placeholders; an answer already streaming runs to
its end, and no old Placeholder works again after a new approval.

A credential that may have leaked is replaced, not approved again: remove the
device, delete its enrolment file, or choose **Discard Credential** in the
app, and enrol anew.

A server keeps its credential in a file only the reading account can open, and
calls [`POST /values/{project}`](http-surface.md#values).

## Local upstreams

Forwarding requires HTTPS unless the upstream's host is listed in
`serve -local-upstreams`, a comma-separated list that starts empty. List a
host only if no other account can stand in for it while its service is
stopped: a container name on a network the Secret Manager shares, never a
loopback port above 1023
([ADR 0003](adr/0003-forwarding-in-place-of-an-intercepting-proxy.md)).

## Data folder and key file

- `store.db` holds every Secret with its value encrypted, and the Fingerprint
  and role of each Enrolled Device. `data.key` holds the Data Key. A copy of
  the database alone is useless.
- The folder is `0700` and both files `0600`. The service refuses to start if
  any of them is open to another account, if the database is present without
  its key file, or if the key file belongs to another database.
- There is no master password: the service starts unattended.
- Nothing backs the store up. A backup copies `store.db` anywhere and keeps
  `data.key` somewhere else.
- A migration is applied at start and an older binary cannot open the result:
  copy both files before an upgrade.

## Rebuild after the store is lost

Losing `data.key`, `store.db` or both loses every value.

1. Stop the service, remove `store.db`, `store.db-journal` and `data.key`, and
   start it: it creates an empty store.
2. [Enrol the first device](#enrol-the-first-device), then every other client.
3. Create each Secret again in the app, issuing new keys at each provider.

## Logs

Each request a route takes is one line on standard error: route, status,
project, Secret name, and the caller's role and Fingerprint. A path no route
takes is logged with its path, and a refused `Origin` or `Host` is a `refused`
line; what the caller wrote is cut at 200 bytes. A forward whose upstream did
not answer adds a `forward failed` line with the cause. A forwarded request's
path and query are not logged. Values, Device Credentials
and Placeholders are never logged.
