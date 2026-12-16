# Secret Manager

The Secret Manager keeps a user's real values in one store, out of every
checkout and away from agents. It is a server and its clients: a Go service,
the `secrets` command and a Mac app. These docs are the authority for its
design.

## Scope

- It serves one user on several of their own devices, over any network, for
  any project on those machines.
- The service assumes nothing about where it runs or what provides HTTPS in
  front of it, and a client knows only the address it enrolled with. No
  machine, network or vendor is named in code. One user's installation is
  documented where that user keeps it, not here.
- The machine the service runs on is trusted
  ([ADR 0002](docs/adr/0002-the-service-decrypts-and-its-host-is-trusted.md)).
- It protects against an agent reading a value by ordinary means: a file, a
  process's environment, the pasteboard, the CLI, or the service's HTTP
  surface.
- Not protected against, by the user's decision: an agent using a key it
  cannot read, driving the Mac app or forging its signature, or deploying code
  that leaks a value from a service that legitimately holds it.
- It holds Secrets only. How a repository keeps its non-secret configuration
  is that repository's choice.
- Left out by the user's decision; do not add one unasked: a web UI, a prompt
  or approval per use, end-to-end encryption, an intercepting proxy, a backup or
  recovery key, and a hosted or third-party store in its place.
- Not built, with no need so far: logins held by tools such as `gh`, token
  refresh, request signing, separate dev and prod values, history or
  rollback, output masking, and more than one user.

## Context map

| Task | Read |
|---|---|
| Use or add a domain term | [`GLOSSARY.md`](GLOSSARY.md) |
| Change who may do what, add a role, or open a route | [ADR 0001](docs/adr/0001-every-client-enrols-with-a-role.md) |
| Change how values are encrypted, or what the host is trusted with | [ADR 0002](docs/adr/0002-the-service-decrypts-and-its-host-is-trusted.md) |
| Change what forwarding sends, where it may send it, or what `secrets run` hands a command | [ADR 0003](docs/adr/0003-forwarding-in-place-of-an-intercepting-proxy.md) |
| Call or change a route, the Device Credential or the import format | [HTTP surface](docs/http-surface.md); update it in the same change |
| Run a project's commands under `secrets run`, or write a Project File | [Adopt `secrets run`](docs/adopting-secrets-run.md) |
| Run or move the service, put HTTPS in front, enrol a client, handle the key file or a lost store | [Operations](docs/operations.md) |
| Build, sign, install or change the Mac app | [Mac app](#mac-app) |
| Use or refresh Apple's agent skills | [Agent skills](#agent-skills) |
| Make a release, or change how the app updates | [Releasing](docs/releasing.md), [ADR 0004](docs/adr/0004-the-mac-app-updates-itself.md) |

Each package states what it owns in its `// Package` comment.

## Invariants

- A value leaves the store four ways only: a view by a `manage` device,
  `POST /values` by a `read` device, the answer to `/run` for an Injected
  Secret, and the header of a request forwarded to a Forwarded Secret's
  upstream. Lists, errors and logs carry names.
- Every route but `/health` needs an Enrolled Device's proof: its Device
  Credential, or for `/forward` the Placeholder of that device and Secret.
  The service's own machine and its network prove nothing.
- A client sends its credential only to the address it enrolled with, over
  HTTPS or over plain HTTP to its own machine, and follows no redirect. No
  setting turns that off, and no network is an exception. `internal/client`
  and the app's `ServiceAddress` each hold the rule; change both together.
- A forwarded request goes to its Forwarding Rule's upstream and nowhere
  else: nothing the caller sends, nothing in a Project File, and no redirect,
  changes the scheme, host or port.
- A forward is refused unless the request carries the Placeholder and the
  header its rule replaces, and that header is one a browser does not send for
  a page; that is what keeps a web page from spending a Forwarded Secret.
- No `secrets` command prints or edits a value: `list` gives names, and `run`
  hands values to the command it starts.
- Access is the only place that grants. A route is registered through
  `server.route` with its Action and a local command asks `access.May`; a new
  caller or operation is a row in `access.granted` and in its table test.
- Every request passes the `Origin` and `Host` guard before routing.
- The data folder is `0700` and its files `0600`, owned by the id the service
  runs as. The store refuses to open anything looser.
- A value is one line, so every Secret can be written as `NAME=value`.
- Tests and examples use made-up values and made-up hosts.

## Verification

The gate is `make verify`; `make dist` runs it.

| Changed | While editing |
|---|---|
| `internal/<package>` | `make test PKG=<package>` |
| `cmd/secret-manager` | `make test PKG=./cmd/secret-manager` |
| `cmd/secrets` | `make test PKG=./cmd/secrets` |
| `app/SecretManagerCore` | `make app-test` |
| `app/SecretManager` | `make app-build`; look at it with `make app-fixture`, drive it with `app/scripts/fixture-drive` |
| The Keychain item, entitlements or signing | `make app-keychain-check`: every line `ok` |
| `Updates.swift`, Sparkle, its Info.plist keys or entitlements | `make app-update-check`: both lines `ok` |
| Docs only | wording and link check |

A change to `cmd/secrets`, `internal/client` or `internal/runenv` is delivered
with `make install-cli` on each development machine.

The gate for `app/` is `make app-verify`: the package's tests, the signed
build, then the fixture's. It needs Xcode, `xcodegen` and the team's signing
identity, and shows no unlock prompt. Only the **user** can check an unlock.

## Mac app

`app/` is the app of a device with Full access, macOS only. `SecretManagerCore` is a
UI-free Swift package (model, HTTP client, state, Keychain) and holds every
test; `SecretManager` is the SwiftUI window, generated by XcodeGen from
`project.yml`. It shares no code with the Go module and speaks only the
[HTTP surface](docs/http-surface.md).

- The window is three columns: sidebar, list, and a detail pane that shows a
  Secret or a device and edits it after Edit; of a device, the name alone.
  While it is edited, its title is the field its name is typed into
  (`NameHeader`). `WindowState` holds what the window shows, the edit
  included, so the menu bar reaches it.
- An edit fetches the stored value into its field and drops it when the edit
  ends; choosing another Secret ends it.
- A readable value is typed into `SecretField`, never into a system text
  field: that would give the selection in plain to Copy, a drag, Services and
  Look Up. Its editor sends Copy and Cut through `AppModel.copy` and takes no
  autocorrection or Writing Tools. The menu bar takes no
  `TextEditingCommands` or `TextFormattingCommands`: their items act on that
  editor.
- Search (⌘F) reads the names of Projects and Secrets and fetches no value;
  `SearchHit.matching` decides what a text finds.
- Buttons, inputs, the segmented control, sheets and confirmations are the
  app's own, in `Shared/` and `Shared/Controls/`; a new screen uses them, not
  a system style. Lists, menus and the file panel stay the system's.
- The Forwarded editor offers only what the service accepts. `DeliveryDraft`
  and `ForwardingRule` mirror `checkDelivery` and `browserSends`; change both
  sides together, and `ForwardingRuleTests` holds them to each other.
- The Device Credential is a data protection keychain item gated by Touch ID,
  or by the Mac's login password where Touch ID cannot be used (lid closed),
  one per service address. Only a build signed with the team's provisioning
  profile reaches it; an ad-hoc build cannot enrol. Never add an ungated or
  file-based fallback.
- The app has no built-in address: it asks for one on first launch and keeps
  the user's choice.
- One unlock prompt per launch: `AppModel.start` reads the item once and
  the credential stays in memory until the app quits or the user locks it.
  Nothing else reads the item's value.
- Values live in memory only: `SecretValue` and `DeviceCredential` describe
  themselves as redacted, the URL session keeps no cache, the window is not
  restored and nothing is logged. A value reaches the pasteboard only through
  `AppModel.copy`, concealed and for one paste: the first program to read it
  gets it, and it is gone right after. Lock and quit clear one nobody read.
- Import takes a file or pasted `NAME=value` entries and stores every one as
  a Secret. `EnvFile` also parts the entries of one line at a comma that a
  name and `=` follow, and sends the service its own format, one per line.
  What a repository keeps outside the store is not the app's concern.
- The app reads the pasteboard only when the user pastes into the list or
  the Import sheet, and afterwards clears the imported lines from it if they
  are still there.
- Only a released build looks for updates. Never give a checkout's build a feed,
  and never replace or print the update key: installed apps accept no other.
- The app carries the `secrets` command in `Contents/Helpers`, built from the
  same checkout by `make app-cli`.
- Install a checkout's build with `make app-install`. The Release build drops
  `get-task-allow`, which would let any process of the user read the app's
  memory.
- The icon is drawn in `app/SecretManager/AppIcon.svg`. After changing it,
  run `make app-icon` and commit the sizes it writes. The fixture names no
  icon, which tells the two apart in the Dock.
- Tests never touch the Keychain, the unlock prompt, the user's pasteboard or
  an installed service: `make app-test` runs them against a throwaway service built from
  this checkout.
- An agent looks at and drives the fixture, never the installed app, which
  shows real values. `make app-fixture` opens `Secret Manager Fixture`: the
  same window on made-up Secrets, with a throwaway service and neither a
  Keychain item nor a prompt. Ask for control of that app by its full name,
  or work it with `app/scripts/fixture-drive`: clicks, keys, menu choices and
  a capture of its window, with no access to grant.
- Never paste into the fixture: that reads the user's own clipboard. What it
  copies goes to a pasteboard of its own.
- `Fixture/` replaces `Main.swift` and `AppDelegate.swift`, adds the driver,
  and nothing else. The fixture takes no service address but `127.0.0.1` and
  is signed outside the keychain access group; keep both.
- `sourcekit-lsp` finds the package by itself; `make app-lsp` writes the app
  target's `buildServer.json`.

## Agent skills

`.agents/skills` holds skills Apple ships with Xcode 27, copied unchanged;
`.claude/skills` links to it.

- `swiftui-specialist` and `swiftui-whats-new-27`: writing and reviewing the
  window.
- `modernize-tests`: keeping `SecretManagerCore`'s Swift Testing suites to
  Apple's recommended patterns.
- `audit-xcode-security-settings`: hardening build settings and entitlements.
- `xctrace`: profiling with Instruments.

Where a skill and this file differ, this file holds:

- The `.xcodeproj` is generated. A build setting or entitlement goes in
  `project.yml` or `Package.swift`, never in `project.pbxproj`.
- The Xcode tools a skill names belong to Xcode's own agent. Here, read a
  target's settings with `xcodebuild -showBuildSettings`.
- A change to signing or entitlements passes the checks under
  [Verification](#verification).

Don't edit a skill here. To refresh them after an Xcode update, run
`xcrun agent skills export --output-dir <empty folder>`, which opens Xcode,
and copy these five folders over the old ones.

## Database migrations

The store applies the numbered files in `internal/store/migrations/` past the
database's `user_version` at startup. Applied files stay immutable; a schema
change is the next number.
