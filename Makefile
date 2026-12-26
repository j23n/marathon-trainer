# `make test` checks the training logic, `make build` builds the app for the simulator.
.PHONY: project test build

project:
	xcodegen --quiet

test:
	cd TrainerCore && swift test

build: project
	xcodebuild -project MarathonTrainer.xcodeproj -scheme MarathonTrainer -configuration Debug \
		-destination 'generic/platform=iOS Simulator' -derivedDataPath build \
		CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual ARCHS=arm64 -quiet build
