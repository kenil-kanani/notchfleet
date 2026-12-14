# Common tasks. Run `make help` to list them.

SWIFT_FLAGS ?=
FORMAT_PATHS := Package.swift Sources Tests scripts

# With only the Command Line Tools selected, the compiler can't find the macro plugins for
# Swift Testing and SwiftUI. Point it at them. Full Xcode doesn't need this.
SELECTED_DEVELOPER_DIR := $(shell xcode-select --print-path 2>/dev/null)
XCODE_PLUGINS := /Applications/Xcode.app/Contents/Developer/Platforms/MacOSX.platform/Developer/usr/lib/swift/host/plugins
ifneq (,$(findstring CommandLineTools,$(SELECTED_DEVELOPER_DIR)))
SWIFT_FLAGS += -Xswiftc -plugin-path -Xswiftc $(SELECTED_DEVELOPER_DIR)/usr/lib/swift/host/plugins/testing
SWIFT_FLAGS += -Xswiftc -plugin-path -Xswiftc $(XCODE_PLUGINS)
endif

.PHONY: help build test lint format app run icon release clean

help: ## List the tasks
	@grep -E '^[a-z]+:.*## ' $(MAKEFILE_LIST) | awk 'BEGIN {FS = ":.*## "} {printf "  make %-8s %s\n", $$1, $$2}'

build: ## Build the package
	swift build $(SWIFT_FLAGS)

test: ## Run the tests
	swift test $(SWIFT_FLAGS)

lint: ## Check formatting
	swift format lint --strict --recursive $(FORMAT_PATHS)

format: ## Fix formatting
	swift format --in-place --recursive $(FORMAT_PATHS)

app: ## Build dist/NotchFleet.app
	SWIFT_FLAGS="$(SWIFT_FLAGS)" scripts/build-app.sh

run: app ## Build the app and open it
	open dist/NotchFleet.app

release: ## Build, notarize and publish a release: make release VERSION=0.2.0
	@test -n "$(VERSION)" || (echo "Usage: make release VERSION=0.2.0" && exit 1)
	scripts/release.sh "$(VERSION)"

icon: ## Redraw Support/AppIcon.icns
	swift scripts/make-icon.swift

clean: ## Remove build output
	rm -rf .build dist
