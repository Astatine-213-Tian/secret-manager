# Forwarding in place of an intercepting proxy

Status: accepted, 2026-12-13; the Placeholder changed on 2026-12-15, when
every client came to enrol
([ADR 0001](0001-every-client-enrols-with-a-role.md)).

A command that only sends a key in an HTTP header never holds the key. Under
`secrets run` the key's variable holds a Placeholder and a second variable
holds a Forwarding Address on the Secret Manager. The consumer sends its
requests there; the Secret Manager attaches the real value and passes each
request to the one upstream the Secret's Forwarding Rule names. The
destination belongs to the Secret, not to the request: the caller chooses the
path, query, headers and body, and nothing it sends can change the scheme,
host or port.

A key is Forwarded only if its upstream cannot reveal or mint credentials with
it; otherwise forwarding hands the key out.

Settled while building:

- **HTTPS, or a listed local host.** A plain-HTTP upstream is refused
  unless `serve -local-upstreams` lists its host. List only a host no other
  account can stand in for while its service is stopped: a container name on a
  network the Secret Manager shares, never a loopback port above 1023.
- **A redirect is refused, not passed on.** Following it would send the value
  wherever the upstream points. Passing it on would send the client off the
  Forwarding Address, where the Placeholder fails with an error that names
  nothing.
- **A request must carry the header its rule replaces.** A consumer always
  does, holding the Placeholder. A web page cannot: a browser sends a page's
  image or link as a `GET` with no `Origin`, which the guard lets through, and
  lets a page set no such header on it. Without this rule a page could spend a
  Forwarded Secret blind. A rule on a header a browser does send for a page,
  `Cookie` above all, forwards nothing: a cookie set by any service on a
  host's name goes to every port of that name.
- **Six methods, and no Device Credential.** `TRACE` is refused because an
  upstream that answers it echoes the attached header back. A Device
  Credential is refused because it would travel on to the upstream whenever
  the rule attaches another header.
- **The base path lives in the Project File.** A rule's upstream is a scheme,
  host and port, which is all that pins the destination. A path such as
  `/api/v1` is part of what one consumer calls its base address, and it
  restricts nothing, so `secrets run` appends the Project File's `path` to the
  Forwarding Address.
- **The Project File names the project and wires its Forwarded Secrets,
  nothing more.** `secrets run` asks for every Secret the project sees and
  hands over each by its Delivery, so adding a Secret in the app is all it
  takes. Only a Forwarded Secret needs the checkout: the file gives the
  variable that receives its Forwarding Address, and one it does not wire
  sets nothing, since a Placeholder without that address reaches the real
  upstream and fails there.
- **Nothing in the Project File says where a key is sent.** It can name no
  upstream, header or template, and its `path` may only lengthen the Secret's
  own Forwarding Address: a dot segment, an empty one or an escape is
  refused, because a client that tidies its address would leave for another
  Secret's.
- **The Placeholder proves the caller.** A consumer sends only its key, so
  the Placeholder in the key's place is what says which device is calling. It
  is an HMAC, under a key derived from the Data Key, of the device's
  Fingerprint, the project and the Secret's name: good for forwarding through
  that one Secret, worthless to the upstream, gone when the device is removed,
  and nothing to store. It is 64 hexadecimal characters, the one shape a
  consumer is known to check. It is taken from any header, so a consumer that
  sends its key in the wrong one is told which header is missing.
- **The service gives a path, the CLI the address.** Behind a proxy the
  service does not know the address it was reached by.
- **No time limit of the service's own.** A model call runs for minutes. It
  ends when the upstream finishes or the caller leaves, and a caller that
  leaves cancels the upstream request.

Rejected:

- **An intercepting proxy** (`HTTPS_PROXY` and a private CA). Every runtime on
  every machine must trust the CA, the proxy sees all of a command's traffic,
  and which key joins a request is decided by matching its host. Forwarding
  needs no CA and touches only what a consumer aims at it.
- **A base path in the Forwarding Rule.** It changes the store, the admin
  surface and the app for something that is not a boundary.
- **A Placeholder that describes itself.** It fails a consumer that checks
  its key's shape.
- **A Project File that lists every Secret its project uses.** Built first:
  each new Secret then took a change in the app and another in every
  checkout.
- **A list of variable names `secrets run` will not set.** It is never
  complete: every runtime reads variables of its own.

Accepted costs: a consumer must read its service address from a variable; the
upstream sees the Secret Manager's address, and every forwarded call passes
through it. A copied Placeholder lets its holder use that one Secret, from
anywhere that reaches the service, until the device is removed. Every command
in a project is handed every Injected value of that project and of the global
scope, whether it reads them or not: `secrets run` sets whatever Injected
names it is answered with, so the answer decides how the command runs. That is
why `secrets` takes an answer only from the address it enrolled with, over
HTTPS or from its own machine.
