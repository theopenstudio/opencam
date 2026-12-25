#!/bin/bash
# Build this branch as an app of its own, to try it beside the real one: scripts/test-copy.sh "OpenCam Podcast Test" podcast-test
# It has its own settings, its own camera permission and its own recordings folder. It is never updated, and never opened by this script.
set -euo pipefail
cd "$(dirname "$0")/.."
NAME="${1:?A name, like \"OpenCam Podcast Test\"}"
ID="local.recorder.${2:?A short word for its settings, like podcast-test}"
DEST="$HOME/Applications/$NAME.app"
if pgrep -f "$DEST/Contents/MacOS/Recorder" >/dev/null; then echo "$NAME is open. Quit it first, then run this again." >&2; exit 1; fi
swift build -c release
APP="dist/$NAME.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/Recorder .build/release/opencam-mcp "$APP/Contents/MacOS/"
cp scripts/Info.plist "$APP/Contents/Info.plist"
P="$APP/Contents/Info.plist"
# Another id: the updater only takes a version with the same one.
plutil -replace CFBundleIdentifier -string "$ID" "$P"
plutil -replace CFBundleName -string "$NAME" "$P"
plutil -replace CFBundleDisplayName -string "$NAME" "$P"
# The Library's link keeps opening the real app.
plutil -remove CFBundleURLTypes "$P"
iconutil -c icns -o "$APP/Contents/Resources/AppIcon.icns" Resources/Icon/AppIcon.iconset
cp -R Resources/Room "$APP/Contents/Resources/Room"
# The open fonts captions are drawn with, and their licenses.
cp -R Resources/Fonts "$APP/Contents/Resources/Fonts"
# The call page for guests who come by link (built from Web/ with build.mjs --app).
cp -R Resources/Call "$APP/Contents/Resources/Call"
codesign --force --deep -s "${SIGN_IDENTITY:--}" "$APP"
mkdir -p "$(dirname "$DEST")"
rm -rf "$DEST"
ditto "$APP" "$DEST"
# Unless one was picked in its settings already.
defaults read "$ID" recordingsFolder >/dev/null 2>&1 || defaults write "$ID" recordingsFolder "$HOME/Recordings/$NAME"
echo "Built $DEST. Recordings: $(defaults read "$ID" recordingsFolder)"
