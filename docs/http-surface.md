# HTTP surface

What the service answers: a health check, the routes behind `secrets run` and
`secrets list`, the route a server fetches values by, and the admin surface
the Mac app uses. [ADR 0001](adr/0001-every-client-enrols-with-a-role.md)
explains who may call what.

## Every request

- The service speaks plain HTTP. A client reaches it at the HTTPS address of
  the [proxy in front of it](operations.md#https), or over loopback on its own
  machine.
- A request whose `Host` is not one of `serve -hosts` answers
  `403 host_refused`. A request carrying an `Origin` header answers
  `403 origin_refused`, so a client must leave `Origin` unset.
- Outside [`/forward`](#forward), bodies and answers are JSON, and a body is
  at most 1 MiB. A body with a field the route does not know is refused.
- Every answer of the service's own carries `Cache-Control: no-store`. A
  forwarded answer carries its upstream's headers and no other.
- An error is `{"error": {"code": "...", "message": "..."}}`. Messages name
  fields and rules and never repeat a value; a request that breaks several
  rules is told the first.

| Status | Code | Meaning |
|---|---|---|
| 400 | `invalid_request` | The message says which rule the request broke. |
| 400 | `header_missing` | `/forward`: the request lacks the header the Forwarding Rule replaces. |
| 401 | `device_credential_required` | No `Authorization` header. |
| 401 | `device_not_enrolled` | An `Authorization` header was sent and it is not an Enrolled Device's credential. |
| 401 | `placeholder_required` | `/forward`: no Placeholder of an Enrolled Device for this Secret. The same whether or not the Secret exists. |
| 403 | `host_refused`, `origin_refused` | See above. |
| 403 | `role_refused` | The device's role does not allow this route. The message names the role. |
| 403 | `device_credential_refused` | `/forward`: `Authorization` holds an Enrolled Device's credential. |
| 403 | `not_forwarded`, `plain_http_refused`, `header_refused` | `/forward`: the Secret is not Forwarded, or its rule names plain HTTP to a host that is not a local upstream, or a header a browser sends. |
| 404 | `not_found` | No such Secret, device or route. A known path with another method is `not_found` too. |
| 409 | `already_exists` | The scope already holds that name, or the device is enrolled. |
| 413 | `too_large` | The body is over 1 MiB. |
| 502 | `redirect_refused`, `upstream_unreachable` | `/forward`: the upstream answered with a redirect, or did not answer. |

## Device Credential

- A Device Credential is 32 random bytes. A request carries it as
  `Authorization: Bearer <64 lower-case hexadecimal characters>`.
- Its Fingerprint is the SHA-256 of those 32 bytes, written as 64 hexadecimal
  characters. Where a Fingerprint is typed or pasted, either case is accepted,
  with spaces, colons or hyphens between groups.
- The service stores Fingerprints only. To learn whether a credential is
  enrolled, call a route its role allows: `401 device_not_enrolled` means not
  yet.
- A client sends its credential to the address it enrolled with, over HTTPS or
  loopback, and follows no redirect.

Each route below names the [roles](adr/0001-every-client-enrols-with-a-role.md)
that may call it.

## Health

`GET /health` answers `{"status": "ok"}` to any caller.

## Use

Project and Secret names follow the [rules below](#secrets), and a project
sees its own Secret before a global one of the same name.

### Names

`GET /names/{project}`, for `run` and `read`, lists what the project sees:
each of its own Secrets, and each global one whose name it does not hold.

```json
{ "has_own_secrets": true, "secrets": [{ "name": "BLOG_TOKEN", "delivery": "injected" }] }
```

- `secrets` is sorted by name, and is an empty list when the project sees
  none.
- `has_own_secrets` is `false` when no Secret is stored under the project's
  name: a project that uses only global Secrets, or a mistyped name. Both
  answer `200`.
- The route lists no projects: a caller names the one it asks about.

### Values

`POST /values/{project}`, for `read`, takes `{"names": ["API_KEY", "DB_URL"]}`
and answers `{"values": {"API_KEY": "…", "DB_URL": "…"}}` with the real value
the project sees under each name, whatever its Delivery. If any is missing it
gives none: `404 not_found`, naming each missing one.

### Run

`GET /run/{project}`, for `run`, says what a development machine is handed for
every Secret the project sees.

```json
{
  "has_own_secrets": true,
  "secrets": [
    { "name": "BLOG_TOKEN", "delivery": "injected", "value": "…" },
    { "name": "GALLERY_API_KEY", "delivery": "host-only" },
    {
      "name": "OPENROUTER_API_KEY",
      "delivery": "forwarded",
      "path": "/forward/task-tracker/OPENROUTER_API_KEY",
      "placeholder": "5f2c…"
    }
  ]
}
```

- `has_own_secrets`, the order and an empty list are as in [Names](#names).
- Forwarded: the caller appends `path` to the address it reached the service
  by, which gives the Forwarding Address. `placeholder` is the Placeholder: 64
  hexadecimal characters, of this device and this Secret alone, the same on
  every call until the device is removed.
- Injected: `value` is the real value. It is the only value this route gives.
- Host-only: nothing more. The Secret is not available on that machine.
- The route reads no query: one changes nothing.
- The answer carries no Forwarding Rule.

### Forward

`/forward/{project}/{name}/…` takes `GET`, `HEAD`, `POST`, `PUT`, `PATCH` and
`DELETE`; any other method is `404 not_found`.

- The Secret must be Forwarded. The request goes to its Forwarding Rule's
  upstream, with the rule's header set to the template filled with the value.
- The request carries the header the rule sets, which is replaced, and the
  Placeholder `/run` gave for this Secret: in that header, as a consumer sends
  its key, alone, after other text, or encoded as `Basic` does. Without a
  valid Placeholder the answer is `401 placeholder_required`, and without the
  rule's header `400 header_missing`.
- A rule on a header a browser sends for a web page, such as `Cookie`,
  `Accept` or `User-Agent`, forwards nothing: `403 header_refused`.
- `Authorization` holding a Device Credential is refused. One sent in any
  other header is passed on like the rest: never put it there.
- Scheme, host and port come from the rule alone. The method, the path after
  the name, the query, the other headers and the body pass through; the body
  has no size limit here.
- Hop-by-hop headers are dropped, and so is what a proxy in front adds to say
  who called: `Forwarded`, `X-Forwarded-*`, `X-Real-IP`, `True-Client-IP`,
  `Via`, `CDN-Loop`, `CF-*` and `Tailscale-*`. A protocol switch such as
  WebSocket is not forwarded.
- A request's headers together hold at most 32 KiB, on every route.
- The upstream's status, headers and body come back as they arrive, streamed
  and in the encoding the upstream chose.
- The upstream must be HTTPS unless its host is listed in
  [`serve -local-upstreams`](operations.md#local-upstreams).
- A redirect from the upstream, any `3xx` but `304`, is neither followed nor
  passed on: the answer is `502 redirect_refused`.
- The service sets no time limit on the call: it ends when the upstream
  finishes or the caller leaves, and a caller that leaves cancels the upstream
  request. Connecting has Go's limits: 30 s to connect, 10 s for TLS.
- A path holding `//`, `.` or `..` segments is first redirected to its clean
  form.

## Secrets

Every route below is for `manage`. A scope is `/admin/global` or
`/admin/projects/{project}`; a project name uses lower-case letters, digits
and single hyphens, up to 64 characters.

A Secret is described as:

```json
{
  "project": "task-tracker",
  "name": "OPENROUTER_API_KEY",
  "delivery": "forwarded",
  "forwarding_rule": {
    "upstream": "https://openrouter.ai",
    "header": "Authorization",
    "template": "Bearer {value}"
  },
  "updated_at": "2026-12-14T06:00:00Z"
}
```

`project` is `null` in the global scope. `delivery` is `host-only`, `injected`
or `forwarded`; `forwarding_rule` is set exactly when it is `forwarded`. Only a
view carries `value`.

| Route | Body | Answer |
|---|---|---|
| `GET /admin/secrets` | | `200 {"secrets": [...]}`: every scope, global first, without values |
| `POST {scope}/secrets` | `name`, `value`, optional `delivery` (default `host-only`), `forwarding_rule` | `201` and the Secret, without its value |
| `GET {scope}/secrets/{name}` | | `200` and the Secret with `value` |
| `PUT {scope}/secrets/{name}` | `delivery`, `forwarding_rule`, optional `name`: the new name, optional `value` | `200` and the Secret, without its value |
| `DELETE {scope}/secrets/{name}` | | `204` |
| `POST {scope}/import` | `content`: the text of a `NAME=value` file | `200 {"added": [...], "updated": [...]}` |
| `POST /admin/projects/{project}/rename` | `name`: the new project name | `204` |
| `DELETE /admin/projects/{project}` | | `204` |

- A name starts with an upper-case letter and uses upper-case letters, digits
  and underscores, up to 128 characters. A Secret keeps its scope; to move
  one, add it again and delete the old one.
- A value is one non-empty line of UTF-8, up to 64 KiB.
- An edit replaces the Delivery and the Forwarding Rule together, so send
  both every time. It keeps the stored name and value unless `name` or
  `value` is sent, and applies all of it or nothing. A name the scope already
  holds answers `409 already_exists`.
- A new name is another Secret to whatever uses it: a command is handed it
  under that name, a Project File and `/values` must ask for it, and a
  Placeholder handed out under the old name forwards nothing.
- A Forwarding Rule's `upstream` is a scheme, host and optional port; its
  `template` is one line holding `{value}` once.
- A project exists while it holds a Secret. A rename moves every Secret of
  the project to a name that holds none, all or none, and answers `409
  already_exists` when the new name holds one. A delete removes every Secret
  of the project. Both answer `404` for a project that holds none; the global
  scope has neither.
- Reading by scope is exact: a view of a project's Secret does not fall back
  to the global one. Only [Use](#use) applies the project-over-global rule.

### Import

`content` holds one unquoted `NAME=value` per line, blank lines and `#` comment lines skipped. Quotes and an `export` prefix
are not understood. An import stores every entry or none: a new name becomes
a Host-only Secret, an existing one keeps its Delivery and Forwarding Rule and
takes the new value.

## Devices

For `manage`.

| Route | Body | Answer |
|---|---|---|
| `GET /admin/devices` | | `200 {"devices": [...]}` |
| `POST /admin/devices` | `name`, `fingerprint`, `role` | `201` and the device |
| `PUT /admin/devices/{fingerprint}` | `name`: the new name | `200` and the device |
| `DELETE /admin/devices/{fingerprint}` | | `204` |

A device is described as:

```json
{
  "fingerprint": "5f2c…",
  "name": "Studio Mac",
  "role": "manage",
  "approved_by": "root",
  "enrolled_at": "2026-12-14T06:00:00Z",
  "current": true
}
```

`role` is `manage`, `read` or `run`. `approved_by` is `root`, for the
service's own command, or the Fingerprint of the device that approved it;
`current` marks the caller. A device name is 1 to 64 printable characters. A
rename changes the name alone: the device keeps its role and its Placeholders,
and a body that names a `role` is refused. A device may remove any device,
itself included; after the last one with `manage` is removed, only the
[service's own command](operations.md#enrol-the-first-device) can enrol
another.
