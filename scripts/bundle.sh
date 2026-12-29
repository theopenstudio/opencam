#!/bin/bash
# Build OpenCam.app and install it to ~/Applications. If OpenCam is open, the new version waits in it: scripts/place.sh.
# Signed with this Mac's own key, so macOS keeps the camera, mic and screen switches after an update: scripts/signing.sh.
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/signing.sh
source scripts/place.sh
swift build -c release
# Put together out of sight, so there is never a second OpenCam to open by mistake.
BUILD=$(mktemp -d)
trap 'rm -rf "$BUILD"' EXIT
APP="$BUILD/OpenCam.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/Recorder .build/release/opencam-mcp "$APP/Contents/MacOS/"
cp scripts/Info.plist "$APP/Contents/Info.plist"
iconutil -c icns -o "$APP/Contents/Resources/AppIcon.icns" Resources/Icon/AppIcon.iconset
# The sheet with the laptop, the mug and the bookshelf every room is made with.
cp -R Resources/Room "$APP/Contents/Resources/Room"
# The open fonts captions are drawn with, and their licenses.
cp -R Resources/Fonts "$APP/Contents/Resources/Fonts"
# The call page for guests who come by link (built from Web/ with build.mjs --app).
cp -R Resources/Call "$APP/Contents/Resources/Call"
# The features, what is known about each how-to, and the short films.
cp -R Resources/HowTo "$APP/Contents/Resources/HowTo"
sign_app "$APP"
place_app "$APP" "${INSTALL_DIR:-$HOME/Applications}/OpenCam.app" "$HOME/Library/Application Support/Free the Cam/Update"
