SHELL := /bin/bash

VERSION ?= 0.0.0
CONFIGURATION ?= release
BUILD_DIR ?= .build/app
DIST_DIR ?= dist
APP_BUNDLE := $(BUILD_DIR)/Chatter.app
CODE_SIGNING_IDENTITY ?=
DOTFILES_DIR ?= $(HOME)/Projects/dotfiles

.PHONY: ci build test e2e docs icons dev-app install release release-patch release-minor release-major clean

build:
	CHATTER_VERSION="$(VERSION)" CODE_SIGNING_IDENTITY="$(CODE_SIGNING_IDENTITY)" Scripts/build-app.sh "$(CONFIGURATION)"

# Not the e2e tests: they need the screen, so on GitHub they're a workflow of their own, started by
# hand (.github/workflows/ui-tests.yml).
ci: test build

test:
	Scripts/swiftpm.sh test --scratch-path "$(CURDIR)/.build/SwiftPM"

e2e:
	Scripts/e2e.sh

docs:
	Scripts/build-app.sh debug
	Scripts/docs.sh

icons:
	swift "$(DOTFILES_DIR)/lib/make-icons.swift" Resources/ChatterIcon.svg \
		--icns Resources/Generated/Chatter.icns --png 256:Resources/Generated/readme-icon.png

dev-app:
	bash Scripts/dev.sh

install:
	CODE_SIGNING_IDENTITY="$(CODE_SIGNING_IDENTITY)" Scripts/install.zsh

release:
	CHATTER_VERSION="$(VERSION)" CODE_SIGNING_IDENTITY="$(CODE_SIGNING_IDENTITY)" Scripts/build-app.sh release
	"$(DOTFILES_DIR)/lib/mac-release/dmg.zsh" "$(APP_BUNDLE)" "$(DIST_DIR)"

# Needs a passing full run of the UI tests on the commit.
release-patch release-minor release-major:
	"$(DOTFILES_DIR)/lib/mac-release/tag.zsh" $(@:release-%=%) --needs ui-tests.yml

clean:
	rm -rf .build "$(BUILD_DIR)" "$(DIST_DIR)"
