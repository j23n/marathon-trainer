# Marathon Trainer: every command a contributor, an agent and CI run (j23n/apple-ci, README.md).
# The settings, the shared rules (.apple-ci/apple.mk, a copy of apple-ci's make/apple.mk), then
# test, ci-linux and ci-macos.

SHELL := /bin/bash

PROJECT_SPEC := project.yml
XCODEPROJ := MarathonTrainer.xcodeproj
SCHEME := MarathonTrainer
PLATFORMS := ios
SWIFT_PACKAGES := TrainerCore
# The folders, whose dates change when a file comes or goes, because the project lists each file.
PROJECT_INPUTS := Config/Project.xcconfig $(shell find App Shared Widgets AppTests -name '*.xcassets' -prune -o -type d -print)

include .apple-ci/apple.mk

.PHONY: help bootstrap test screenshots ci-linux ci-macos clean

help:
	@echo "make bootstrap  XcodeGen and the Xcode project"
	@echo "make test       the training logic's tests (macOS and Linux)"
	@echo "make build      the app for the iOS Simulator, unsigned"
	@echo "make test-app   the app's tests in the iOS Simulator"
	@echo "make screenshots  pictures of the demo screens, in .build/Screenshots"
	@echo "make ci-linux | ci-macos   what CI runs"

bootstrap: tools project

test: swift-test

screenshots: build
	./scripts/screenshots.sh '$(DERIVED_DATA)/Build/Products/$(CONFIG)-iphonesimulator/MarathonTrainer.app' .build/Screenshots

ci-linux: test

ci-macos: test build test-app

clean:
	rm -rf $(XCODEPROJ) .build TrainerCore/.build
