#!/bin/bash
# Build OpenCam.app and install it to ~/Applications.
# SIGN_IDENTITY defaults to ad-hoc (-). macOS asks for camera and mic again after each ad-hoc rebuild.
set -euo pipefail
cd "$(dirname "$0")/.."
scripts/get-deep-filter.sh
swift build -c release
# Put together out of sight, so there is never a second OpenCam to open by mistake.
BUILD=$(mktemp -d)
trap 'rm -rf "$BUILD"' EXIT
APP="$BUILD/OpenCam.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/Recorder .build/release/opencam-mcp "$APP/Contents/MacOS/"
# The program Clear voice runs, and its licence. Copied after the app's own programs are ready, so it stays as it was released.
cp .build/tools/deep-filter "$APP/Contents/MacOS/deep-filter"
mkdir "$APP/Contents/Resources/Licenses"
cp Resources/Licenses/DeepFilterNet-LICENSE-MIT "$APP/Contents/Resources/Licenses/"
cp scripts/Info.plist "$APP/Contents/Info.plist"
iconutil -c icns -o "$APP/Contents/Resources/AppIcon.icns" Resources/Icon/AppIcon.iconset
# The sheet with the laptop, the mug and the bookshelf every room is made with.
cp -R Resources/Room "$APP/Contents/Resources/Room"
# The open fonts captions are drawn with, and their licenses.
cp -R Resources/Fonts "$APP/Contents/Resources/Fonts"
# The call page for guests who come by link (built from Web/ with build.mjs --app).
cp -R Resources/Call "$APP/Contents/Resources/Call"
codesign --force --deep -s "${SIGN_IDENTITY:--}" "$APP"
if pgrep -f "$HOME/Applications/(OpenCam|Free the Cam|Recorder).app/Contents/MacOS/Recorder" >/dev/null; then
  echo "OpenCam is open. Quit it first, then run this again." >&2
  exit 1
fi
DEST="${INSTALL_DIR:-$HOME/Applications}/OpenCam.app"
mkdir -p "$(dirname "$DEST")"
rm -rf "$DEST"
ditto "$APP" "$DEST"
# The app was Free the Cam until 1.71. Its old copy goes to the Trash, so there is only one.
OLD="$(dirname "$DEST")/Free the Cam.app"
if [ -d "$OLD" ]; then mv "$OLD" "$HOME/.Trash/Free the Cam $(date +%Y%m%d-%H%M%S).app"; fi
echo "Installed $DEST"
