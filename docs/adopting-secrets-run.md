# Adopt `secrets run` in a project

Any folder on an enrolled machine works: it needs a `secrets.json` and nothing
else from this repository.

## Once per machine

1. Install the command: [from a release](releasing.md#install-a-release-on-a-mac),
   or from this repository with `make install-cli`. That installs `secrets`
   into `~/.local/bin`; `BINDIR=` names another folder.
2. `secrets enrol https://secrets.example.com`, with your service's address.
   It shows this machine's Fingerprint.
3. **User**, in the Mac app: **Devices**, **Approve Device**, and give it
   **Run only**.

`secrets enrol` with the same address shows the Fingerprint again; another
address replaces the enrolment. It is kept in
`~/.config/secret-manager/enrolment.json`, owner-only. `SECRETS_ENROLMENT`
names another file, for a second enrolment on one machine.

## Per project

1. **User**, in the Mac app: add each Secret under the project's name, or
   globally, and set its Delivery. A Forwarded Secret also takes its
   Forwarding Rule. A Secret added later needs no change in the checkout
   unless it is Forwarded. Renaming a Secret renames the variable too: change
   what reads it, and the Project File if it is Forwarded.
2. Check in a Project File, `secrets.json`, at the project root:

   ```json
   {
     "project": "task-tracker",
     "forward": {
       "OPENROUTER_API_KEY": { "address": "OPENROUTER_BASE_URL", "path": "/api/v1" }
     }
   }
   ```

   - `project` is the name the Secrets are stored under. Its commands are
     handed its Secrets and the global ones; its own wins where both have a
     name.
   - `forward` lists only the Forwarded Secrets the project's commands use,
     by name. Without any, the whole file is `{ "project": "blog" }`.
   - `address` names the variable that receives the Forwarding Address. Every
     entry needs it, and it is never the name of a Secret.
   - `path` is appended to that address. Give the path of the consumer's own
     default address: `/api/v1` when the default is
     `https://openrouter.ai/api/v1`. It is segments of letters, digits, `.`,
     `_`, `~` and `-`, none starting with a dot; a final `/` is allowed.
   - The file holds no value and no part of a Forwarding Rule: where a key
     may be sent is set in the app alone. Any other field is refused.
3. Make each consumer of a Forwarded Secret read its service address from the
   `address` variable when it is set, and use its default otherwise. It keeps
   sending the key as before: a request without the header the Forwarding
   Rule replaces is refused.
4. Run the project's commands as `secrets run -- <command>`. Never print the
   environment it provides.

## What the command gets

| Secret | Variables |
|---|---|
| Injected | The real value in the Secret's variable |
| Forwarded, under `forward` | The Placeholder in the Secret's variable; the Forwarding Address, then `path`, in the `address` variable |
| Forwarded, not under `forward` | Nothing |
| Host-only | Nothing |

- `secrets run` uses the nearest `secrets.json`, in the current folder or a
  parent. A run inside another adds to it, so a command can sit under two
  projects.
- The command replaces `secrets`: its exit status, signals and terminal are
  its own.
- The command does not start when the machine is not enrolled or approved, when
  the Secret Manager is unreachable, when
  `forward` names a Secret that neither the project nor the global scope
  holds or one that is not Forwarded, or when an `address` variable is also a
  Secret's name. `secrets` names the Secret or what is missing and exits 125.
- When the project holds no Secret of its own, `secrets run` says so in one
  line on standard error and starts the command. A project that uses only
  global Secrets and a mistyped `project` look the same.
- `secrets` asks only the address it enrolled with: over HTTPS, or over plain
  HTTP when that address is the machine itself.
- `secrets list` names what the project sees and each Delivery, without a
  value; `secrets list PROJECT` does so from any folder.

## Where to store a Secret

Every command run in a project is handed every Injected value of that project
and of the global scope, whether it reads them or not.

- Store an Injected Secret under the one project that needs it.
- Use the global scope for a Forwarded key several projects share: a command
  gets nothing for it until its Project File wires it, and then the
  Placeholder.
- A global Injected Secret reaches every command of every project.
- Never name a Secret after a variable a shell or a runtime reads, such as
  `PATH` or `NODE_OPTIONS`: an Injected one becomes that variable.

## Which Secrets can be Forwarded

Only a key that is sent in one HTTP header to one upstream, where that
upstream cannot reveal or mint credentials with it. The header must be one a
browser does not send by itself: `Authorization` or an API's own, never
`Cookie`. Check the upstream's current documentation before setting the
Delivery
([ADR 0003](adr/0003-forwarding-in-place-of-an-intercepting-proxy.md)).
