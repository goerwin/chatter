SHELL := /bin/bash

VERSION ?= 0.0.0
CONFIGURATION ?= release
BUILD_DIR ?= .build/app
DIST_DIR ?= dist
APP_BUNDLE := $(BUILD_DIR)/Chatter.app
SPM_SCRATCH_DIR := .build/SwiftPM
SPM_CACHE_DIR := .build/spm-cache
SPM_CONFIG_DIR := .build/spm-config
SPM_SECURITY_DIR := .build/spm-security
MODULE_CACHE_DIR := .build/module-cache
CODE_SIGNING_IDENTITY ?=
SWIFT_ENV = SWIFTPM_MODULECACHE_OVERRIDE="$(CURDIR)/$(MODULE_CACHE_DIR)"
SWIFTPM_ARGS = --package-path "$(CURDIR)" \
	--scratch-path "$(CURDIR)/$(SPM_SCRATCH_DIR)" \
	--cache-path "$(CURDIR)/$(SPM_CACHE_DIR)" \
	--config-path "$(CURDIR)/$(SPM_CONFIG_DIR)" \
	--security-path "$(CURDIR)/$(SPM_SECURITY_DIR)" \
	--manifest-cache local \
	--disable-sandbox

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
	@mkdir -p "$(SPM_SCRATCH_DIR)" "$(SPM_CACHE_DIR)" "$(SPM_CONFIG_DIR)" "$(SPM_SECURITY_DIR)" "$(MODULE_CACHE_DIR)"
	$(SWIFT_ENV) swift test $(SWIFTPM_ARGS)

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
	@mkdir -p "$(DIST_DIR)"
	CHATTER_VERSION="$(VERSION)" CODE_SIGNING_IDENTITY="$(CODE_SIGNING_IDENTITY)" Scripts/build-app.sh release
	DIST_DIR="$(DIST_DIR)" Scripts/make-dmg.sh "$(APP_BUNDLE)"
	cd "$(DIST_DIR)" && shasum -a 256 "Chatter-$(VERSION).dmg" > "Chatter-$(VERSION)-SHA256SUMS"

release-patch:
	Scripts/release.sh patch

release-minor:
	Scripts/release.sh minor

release-major:
	Scripts/release.sh major

clean:
	rm -rf .build "$(BUILD_DIR)" "$(DIST_DIR)"
