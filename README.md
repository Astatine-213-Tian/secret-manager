# Secret Manager

One place for the API keys and passwords your projects need, so none of them
sits in a checkout, a `.env` file or an agent's context.

- **A service** you run on a machine you trust. It keeps every value
  encrypted on disk and answers behind an HTTPS address of your choice.
- **A Mac app** to add, change and look at values, locked behind Touch ID.
- **The `secrets` command**, which starts a program with what its project
  needs: `secrets run -- npm start`.

![The Mac app: a project's Secrets, and one of them Forwarded to a single API](docs/images/secrets.png)

## How a program gets a key

You choose per Secret what a development machine is handed:

| Delivery | The program gets |
|---|---|
| Host-only (the default) | Nothing |
| Forwarded | A stand-in key and an address on the service, which attaches the real key and passes the request on to that key's one API |
| Injected | The real value |

## Who can use it

Every client enrols once and is approved in the app with one role:

| Role | For | Can |
|---|---|---|
| Full access | The Mac app | See and change everything, approve devices |
| Read only | A server | Fetch real values by name |
| Run only | The `secrets` command | Run programs with what each project delivers |

![The Mac app: the enrolled devices and the role each one has](docs/images/devices.png)

## Start

1. [Run the service](docs/operations.md#run-the-service) and put
   [HTTPS](docs/operations.md#https) in front of it.
2. `make app-install`, open the app, enter the address, and
   [enrol it as the first device](docs/operations.md#enrol-the-first-device).
3. `make install-cli`, then
   [adopt `secrets run`](docs/adopting-secrets-run.md) in a project.

Building needs [mise](https://mise.jdx.dev) for Go, and Xcode 27 with XcodeGen
2.47 or later for the app. The app keeps its credential in a Keychain item
that only a build signed by a development team can reach: set your own team
and bundle identifier in `app/SecretManager/project.yml`.

Each [release](https://github.com/Astatine-213-Tian/secret-manager/releases) has
the `secrets` command for macOS and Linux. The app in it opens only on its
author's Macs, where it [updates itself](docs/releasing.md); build your own.

The machine that runs the service can read every value: trust it, and keep a
copy of its key file. [GLOSSARY.md](GLOSSARY.md) defines the terms, and
[docs/adr](docs/adr) records why it works this way.
