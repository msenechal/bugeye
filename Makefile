# Bugeye. `make test-core` is what Linux runs; everything else needs a Mac with Xcode (spec §6).
SHELL := /bin/bash

# Where `make install` puts the app. Not /Applications while the first build's Bugeye.app lives there.
INSTALL_DIR ?= $(HOME)/Applications
SIGN_IDENTITY ?= Bugeye Dev

.PHONY: build test test-core lint format guards ownership icon bundle cert install fixture check-release-symbols clean

# Every target, test targets included, in one build (so `make test` after it builds nothing).
build:
	swift build --build-tests

test:
	swift test

# The portable targets' list is in scripts/test-core.sh (CI's Linux job runs the scripts without make).
test-core:
	scripts/test-core.sh

lint:
	scripts/format.sh lint

format:
	scripts/format.sh format

guards:
	scripts/check-guards.sh

# Folder ownership of an epic branch against BASE (contracts spec §3).
BASE ?= origin/main
ownership:
	scripts/ownership.sh $(BASE)

# macOS only from here on.

icon:
	swift run -c release --scratch-path=.build/release-scratch BugeyeIconTool build/icon

bundle:
	scripts/bundle.sh

cert:
	scripts/cert.sh

install:
	SIGN_IDENTITY="$(SIGN_IDENTITY)" scripts/bundle.sh
	scripts/install.sh "$(INSTALL_DIR)"

fixture:
	swift run BugeyeFixture

check-release-symbols:
	scripts/check-release-symbols.sh

clean:
	rm -rf .build build
