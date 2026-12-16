GO := mise exec -- go
.PHONY: build test race-test lint verify dist install-cli release fmt \
	app-cli app-project app-build app-test app-verify app-keychain-check app-install app-lsp \
	app-fixture-build app-fixture app-icon app-update-check

# One version for the `secrets` command and the Mac app. A release names it; any
# other build says which release its checkout comes after.
VERSION ?= $(patsubst v%,%,$(or $(shell git describe --tags --dirty --match 'v[0-9]*' 2>/dev/null),v0.0.0-dev))
CLI_LDFLAGS = -s -w -X main.version=$(VERSION)

# Focused loop: `make test PKG=store` tests ./internal/store/...; a value
# containing `/` is used as a package pattern. Only `verify` pays for the race
# detector.
PKG ?=

build:
	$(GO) build ./...
test:
	@$(if $(PKG),:,$(error pass PKG=<package>, e.g. PKG=store; make verify runs every package))
	$(GO) test $(if $(findstring /,$(PKG)),$(PKG),./internal/$(PKG)/...)
race-test:
	$(GO) test -race ./...
lint:
	$(GO) vet ./...
	@files=$$($(GO) run mvdan.cc/gofumpt@v0.11.0 -l .) || exit 1; \
		if [ -n "$$files" ]; then printf 'Unformatted files:\n%s\n' "$$files"; exit 1; fi
verify: lint race-test
dist: verify
	mise exec -- env GOOS=linux GOARCH=amd64 go build -trimpath -ldflags='-s -w' -o dist/secret-manager ./cmd/secret-manager
# The secrets CLI for this machine. BINDIR must be on PATH.
BINDIR ?= $(HOME)/.local/bin
install-cli: verify
	$(GO) build -trimpath -ldflags='$(CLI_LDFLAGS)' -o dist/secrets ./cmd/secrets
	install -d "$(BINDIR)"
	install -m 755 dist/secrets "$(BINDIR)/secrets"
# Publishes one version of the command and the app: `make release VERSION=1.2.3`.
release:
	scripts/release "$(VERSION)"
fmt:
	$(GO) run mvdan.cc/gofumpt@v0.11.0 -w .

# The Mac app (app/). Its targets are apart from `verify`: they need Xcode and
# a signing identity, and the Go gate must run without either. None of them
# shows an unlock prompt.
APP_CONFIGURATION ?= Debug
APP_INSTALL_DIR ?= /Applications
APP_DERIVED_DATA := $(CURDIR)/app/DerivedData
# macOS takes numbers alone.
APP_VERSION = $(firstword $(subst -, ,$(VERSION)))
# Where the app looks for updates and the key they must be signed with. Only
# `make release` sets them: a build from a checkout never replaces itself.
UPDATE_FEED ?=
UPDATE_KEY ?=
APP = $(APP_DERIVED_DATA)/Build/Products/$(APP_CONFIGURATION)/Secret Manager.app

# The app carries the `secrets` command, so that one update brings both. Like
# the app, it is for Apple silicon.
app-cli:
	mise exec -- env GOOS=darwin GOARCH=arm64 go build -trimpath -ldflags='$(CLI_LDFLAGS)' -o dist/app-cli/secrets ./cmd/secrets
app-project: app-cli
	cd app/SecretManager && xcodegen generate --quiet
# -allowProvisioningUpdates lets Xcode create or renew the provisioning profile
# that authorises the app's keychain access group.
app-build: app-project
	cd app/SecretManager && xcodebuild -quiet -scheme SecretManager -destination 'platform=macOS' \
		-configuration $(APP_CONFIGURATION) -derivedDataPath "$(APP_DERIVED_DATA)" -allowProvisioningUpdates \
		MARKETING_VERSION=$(APP_VERSION) CURRENT_PROJECT_VERSION=$(APP_VERSION) \
		UPDATE_FEED='$(UPDATE_FEED)' UPDATE_KEY='$(UPDATE_KEY)' build
app-test:
	app/scripts/test-service swift test --package-path app/SecretManagerCore
app-verify: app-test app-build app-fixture-build
# The fixture: the same window on made-up Secrets, with a throwaway service on
# this Mac and no Keychain item or prompt. It is signed ad hoc, so it builds
# without the team's identity. `app-fixture` returns when the app quits.
app-fixture-build: app-project
	cd app/SecretManager && xcodebuild -quiet -scheme SecretManagerFixture -destination 'platform=macOS' \
		-configuration Debug -derivedDataPath "$(APP_DERIVED_DATA)" build
app-fixture: app-fixture-build
	app/scripts/fixture "$(APP_DERIVED_DATA)/Build/Products/Debug/Secret Manager Fixture.app"
# Proves the signed build can keep a gated Keychain item, on an item
# of its own.
app-keychain-check: app-build
	"$(APP)/Contents/MacOS/Secret Manager" --check-keychain
# Proves the Release build replaces itself with an update signed with its key,
# and with no other, on copies of its own and a feed on this Mac.
app-update-check:
	$(MAKE) app-build APP_CONFIGURATION=Release
	app/scripts/update-check "$(APP_DERIVED_DATA)"
# ditto keeps the build folder's date; without a new one the Dock may go on
# showing the icon of the build before.
app-install:
	$(MAKE) app-build APP_CONFIGURATION=Release
	rm -rf "$(APP_INSTALL_DIR)/Secret Manager.app"
	ditto "$(APP_DERIVED_DATA)/Build/Products/Release/Secret Manager.app" "$(APP_INSTALL_DIR)/Secret Manager.app"
	touch "$(APP_INSTALL_DIR)/Secret Manager.app"
# After a change to app/SecretManager/AppIcon.svg.
app-icon:
	app/scripts/app-icon
app-lsp: app-project
	cd app/SecretManager && xcode-build-server config -project SecretManager.xcodeproj -scheme SecretManager \
		--build_root "$(APP_DERIVED_DATA)"
