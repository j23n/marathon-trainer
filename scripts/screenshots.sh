#!/bin/bash
# Takes pictures of the app's demo screens in a simulator of its own (make screenshots).
# Usage: screenshots.sh <the built .app> <folder for the pictures>
set -euo pipefail
app=$1 folder=$2
bundle=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$app/Info.plist")
mkdir -p "$folder"

device=$(xcrun simctl create "Screenshots" "iPhone 17")
trap 'xcrun simctl delete "$device"' EXIT
xcrun simctl bootstatus "$device" -b >/dev/null
xcrun simctl install "$device" "$app"

# A name, then the launch arguments (README, "Look at any day").
picture() {
  local name=$1; shift
  xcrun simctl launch --terminate-running-process "$device" "$bundle" "$@" >/dev/null
  sleep 6
  xcrun simctl io "$device" screenshot "$folder/$name.png" 2>/dev/null
  echo "$name.png"
}

# The first launch is slow, so its picture is taken again below.
picture today -demo 57; sleep 10
picture today -demo 57
picture missed -demo 58 -missed
picture easy-run -demo 58 -run
picture easy-run-review -demo 58 -done -review
picture threshold-run -demo 85 -run
picture zones -demo 57 -settings -end
picture zones-beginner -demo 3 -beginner -settings -end
picture plan -demo 57 -plan
picture progress -demo 63 -progress
picture setup-week -setup -step 4
picture setup-ready -setup -step 6 -end
