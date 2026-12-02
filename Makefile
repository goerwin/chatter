SHELL := /bin/bash

VERSION ?= 0.0.0
CONFIGURATION ?= release
BUILD_DIR ?= .build/app
DIST_DIR ?= dist
APP_BUNDLE := $(BUILD_DIR)/Chatter.app
CODE_SIGNING_IDENTITY ?=
DOTFILES_DIR ?= $(HOME)/Projects/dotfiles

.PHONY: help test docs assets build dev-app install release release-patch release-minor release-major clean

help:
	@printf '%s\n' \
		'make test          Run the Swift test suite' \
		'make docs          Write the README settings and shortcuts tables' \
		'make dev-app       Quit, rebuild, and launch the local app without tests' \
		'make assets        Regenerate app and README icons from the source SVG' \
		'make build         Build Chatter.app' \
		'make install       Install Chatter.app in /Applications' \
		'make release       Build a versioned release DMG' \
		'make release-patch Create and push the next patch release tag' \
		'make release-minor Create and push the next minor release tag' \
		'make release-major Create and push the next major release tag'

test:
	Scripts/swiftpm.sh test --scratch-path "$(CURDIR)/.build/SwiftPM"

docs:
	Scripts/build-app.sh debug
	Scripts/docs.sh

assets:
	python3 Scripts/generate-assets.py

build:
	CHATTER_VERSION="$(VERSION)" CODE_SIGNING_IDENTITY="$(CODE_SIGNING_IDENTITY)" Scripts/build-app.sh "$(CONFIGURATION)"

dev-app:
	bash Scripts/dev.sh

install:
	CODE_SIGNING_IDENTITY="$(CODE_SIGNING_IDENTITY)" Scripts/install.zsh

release:
	CHATTER_VERSION="$(VERSION)" CODE_SIGNING_IDENTITY="$(CODE_SIGNING_IDENTITY)" Scripts/build-app.sh release
	"$(DOTFILES_DIR)/lib/mac-release/dmg.zsh" "$(APP_BUNDLE)" "$(DIST_DIR)"

release-patch release-minor release-major:
	"$(DOTFILES_DIR)/lib/mac-release/tag.zsh" $(@:release-%=%)

clean:
	rm -rf .build "$(BUILD_DIR)" "$(DIST_DIR)"
