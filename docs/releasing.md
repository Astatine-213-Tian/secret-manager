# Releasing

One version covers the `secrets` command and the Mac app. Why it works this
way: [ADR 0004](adr/0004-the-mac-app-updates-itself.md).

## Make a release

1. Merge and push everything to `main`.
2. Deploy the service from the same commit if it changed. Installed apps
   update themselves and may call a route an older service does not have.
3. `make release VERSION=1.2.3`. It runs every gate, builds, signs, and
   publishes `v1.2.3` with the app, the command for macOS and Linux, the
   update feed and checksums. It changes nothing on GitHub before the last
   step.

It needs what `make app-build` needs, `gh` signed in, and the update key in
the login keychain. macOS may ask to let `generate_appcast` use that key.

Release at least once a year: an installed app stops opening when the
provisioning profile it came with expires.

## The update key

`scripts/release key` makes it once and writes its public half to
`app/update-key.pub`, which is committed. An installed app accepts no other
key. To release from another Mac, move it with Sparkle's `generate_keys -x`
and `-f`, and delete the file in between. Whoever has it can replace the app.

## Install a release on a Mac

The app is for Apple silicon. The Mac must be registered with the team: build the app there once with
`make app-build`, then make a release, whose profile lists it. Quit the app if
it is open, then:

```bash
gh release download --repo OWNER/REPOSITORY --pattern 'Secret-Manager-*.zip' --output /tmp/secret-manager.zip
rm -rf '/Applications/Secret Manager.app'
ditto -x -k /tmp/secret-manager.zip /Applications
ln -sf '/Applications/Secret Manager.app/Contents/Helpers/secrets' ~/.local/bin/secrets
```

`gh` and `curl` leave the download unmarked; a browser marks it and macOS then
refuses to open it. From here the app updates itself, and the command with it:
**Secret Manager > Check for Updates…** looks at once, and `secrets version`
says which one is installed.

A machine without the app takes `secrets-VERSION-SYSTEM-ARCH.tar.gz` from the
release, and a newer one by hand.
