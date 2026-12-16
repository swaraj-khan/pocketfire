#!/bin/sh
# Regenerates the README / website images in docs/assets.
#
# 1. Builds Pocketfire for the Simulator.
# 2. Launches each screen in debug "demo mode" (sample data; see Pocketfire/Mock/DemoMode.swift).
# 3. Renders the banner and screenshot strips with SwiftUI (scripts/render-marketing.swift).
#
# Usage: scripts/screenshots.sh ["iPhone 18 Pro"]
set -eu
cd "$(dirname "$0")/.."
DEVICE="${1:-iPhone 18 Pro}"
DERIVED="${TMPDIR:-/tmp}/pocketfire-shots-build"
SHOTS="${TMPDIR:-/tmp}/pocketfire-shots"
BUNDLE_ID="com.swarajkhan.pocketfire"

xcodebuild -project Pocketfire.xcodeproj -scheme Pocketfire -configuration Debug \
  -destination "platform=iOS Simulator,name=$DEVICE" -derivedDataPath "$DERIVED" build -quiet

UDID=$(xcrun simctl list devices available | grep -F "    $DEVICE (" | head -1 | sed -E 's/.*\(([0-9A-F-]{36})\).*/\1/')
xcrun simctl boot "$UDID" 2>/dev/null || true
xcrun simctl bootstatus "$UDID" -b >/dev/null
xcrun simctl status_bar "$UDID" override --time 9:41 --batteryState charged --batteryLevel 100 \
  --cellularBars 4 --wifiBars 3 --dataNetwork hide
xcrun simctl install "$UDID" "$DERIVED/Build/Products/Debug-iphonesimulator/Pocketfire.app"

mkdir -p "$SHOTS"
for screen in onboarding chat chats models library; do
  for mode in light dark; do
    xcrun simctl ui "$UDID" appearance "$mode"
    xcrun simctl terminate "$UDID" "$BUNDLE_ID" 2>/dev/null || true
    xcrun simctl launch "$UDID" "$BUNDLE_ID" -demo "$screen" >/dev/null
    sleep 4
    xcrun simctl io "$UDID" screenshot "$SHOTS/$screen-$mode.png" >/dev/null 2>&1
  done
done
xcrun simctl ui "$UDID" appearance light

swiftc -O -parse-as-library -o "$SHOTS/render" scripts/render-marketing.swift
"$SHOTS/render" "$SHOTS" docs/assets

# The banner and social preview have no transparency, so JPEG keeps them small.
sips -s format jpeg -s formatOptions 88 docs/assets/banner.png --out docs/assets/banner.jpg >/dev/null
sips -s format jpeg -s formatOptions 90 docs/assets/social-preview.png --out docs/assets/social-preview.jpg >/dev/null
rm docs/assets/banner.png docs/assets/social-preview.png
