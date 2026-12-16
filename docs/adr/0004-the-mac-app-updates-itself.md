# The Mac app updates itself, and carries the command

Status: accepted, 2026-12-16.

One version number covers the `secrets` command and the Mac app, and one
GitHub release publishes both. The app carries the command inside it, so on a
Mac with the app one update brings the two to the same version. A released app
looks for an update once a day with [Sparkle](https://sparkle-project.org),
downloads it, and installs it as the app quits.

An update replaces the program that holds a Full access credential, so who can
publish one matters more than how it arrives:

- **A key of its own signs every update and the feed.** The app carries the
  public half and checks it before it unpacks anything. Write access to the
  GitHub repository is therefore not enough to reach an installed app. The
  private half is in the login keychain of the Mac that makes releases.
- **Releases are made on that Mac, not in CI**, which would need the update
  key and the signing certificate as stored secrets.
- **Only a release looks for updates.** A build from a checkout names no feed:
  it is someone's own build, perhaps under another team, whose Keychain item a
  released app could not read.
- **No package updates.** Sparkle's `.pkg` route can run as root and the app
  has no use for it.

The app is signed for development, because Developer ID needs a paid Apple
membership. So a released app opens only on the Macs its provisioning profile
lists, and stops opening when that profile expires, a year after it was made;
an update brings a new one. The profile is inside the download and shows the
team's name and those Macs' hardware identifiers. With Developer ID both
limits go, and updates and the Keychain item carry over, because the team
stays the same.

Rejected:

- **Homebrew.** The two would update when someone runs `brew upgrade`, not by
  themselves.
- **A command that replaces itself.** It would need its own check of a
  signature, to do what the app already does.

Accepted costs: whoever holds the update key can replace the app on every Mac
that runs a release. Losing it means installing the next release by hand. The
app can be newer than the service, so the service is deployed first.
