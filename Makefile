SHELL := /bin/zsh
.PHONY: validate lint format test test-macos test-ios
DERIVED_DATA_PATH ?= .build/DerivedData
OUTPUT_DIR ?= ../outputs/HabitQuest

# Use the active local Xcode unless the caller (e.g. hosted CI) pins one.
export DEVELOPER_DIR ?= $(shell /usr/bin/xcode-select -p)

# Hosted Xcode 27.2 still provisions iPhone 17; local validation uses iOS 27.3.
ifeq ($(GITHUB_ACTIONS),true)
IOS_DESTINATION ?= platform=iOS Simulator,name=iPhone 17
else
IOS_DESTINATION ?= platform=iOS Simulator,name=iPhone 18 Pro - iOS 27.3,OS=27.3
endif

validate:
	@.ci/agent_validate.sh

lint:
	@swiftlint --strict

format:
	@swiftformat . --config .swiftformat

# Explicit sequencing still stops on failure under make -j.
test:
	+$(MAKE) test-macos
	+$(MAKE) test-ios

test-macos:
	@mkdir -p "$(OUTPUT_DIR)" && rm -rf "$(OUTPUT_DIR)/TestResults_macOS.xcresult"
	xcodebuild test \
		-project HabitQuest.xcodeproj \
		-scheme HabitQuest \
		-testPlan HabitQuest \
		-xcconfig Config/NativeTest.xcconfig \
		-derivedDataPath "$(DERIVED_DATA_PATH)/macOS" \
		-destination 'platform=macOS,arch=arm64' \
		-parallel-testing-enabled NO \
		-resultBundlePath "$(OUTPUT_DIR)/TestResults_macOS.xcresult"

# Native XCUITest covers the UI; the simulator still runs the complete iOS unit target.
test-ios:
	@mkdir -p "$(OUTPUT_DIR)" && rm -rf "$(OUTPUT_DIR)/TestResults_iOS.xcresult"
	xcodebuild test \
		-project HabitQuest.xcodeproj \
		-scheme HabitQuest \
		-testPlan HabitQuest \
		-xcconfig Config/Test.xcconfig \
		-derivedDataPath "$(DERIVED_DATA_PATH)/iOS" \
		-destination '$(IOS_DESTINATION)' \
		-parallel-testing-enabled NO \
		-only-testing:HabitQuestTests \
		-enableCodeCoverage YES \
		-resultBundlePath "$(OUTPUT_DIR)/TestResults_iOS.xcresult"
