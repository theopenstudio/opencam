#!/bin/bash
# Build OpenCam.app and install it to ~/Applications.
# Signed with this Mac's own key, so macOS keeps the camera, mic and screen switches after an update: scripts/signing.sh.
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/signing.sh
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
sign_app "$APP"
if pgrep -f "$HOME/Applications/(OpenCam|Free the Cam|Recorder).app/Contents/MacOS/Recorder" >/dev/null; then
  echo "OpenCam is open. Quit it first, then run this again." >&2
  exit 1
fi
DEST="${INSTALL_DIR:-$HOME/Applications}/OpenCam.app"
mkdir -p "$(dirname "$DEST")"
# Clear voice came inside the app until 1.99.30. Its program goes to the add-on's folder before that app is replaced.
if [ -e "$DEST/Contents/MacOS/deep-filter" ]; then
  "$APP/Contents/MacOS/Recorder" --carry-over "$DEST" || echo "Clear voice could not be kept. OpenCam offers to add it again." >&2
fi
rm -rf "$DEST"
ditto "$APP" "$DEST"
# The app was Free the Cam until 1.71. Its old copy goes to the Trash, so there is only one.
OLD="$(dirname "$DEST")/Free the Cam.app"
if [ -d "$OLD" ]; then mv "$OLD" "$HOME/.Trash/Free the Cam $(date +%Y%m%d-%H%M%S).app"; fi
echo "Installed $DEST"
