#!/bin/bash
# Build dist/OpenCam-<version>.zip, to download. Publishes nothing.
set -euo pipefail
cd "$(dirname "$0")/.."
scripts/get-deep-filter.sh
BUILD=$(mktemp -d)
trap 'rm -rf "$BUILD"' EXIT
# The last flags keep this Mac's folder names out of the app.
swift build -c release --scratch-path "$BUILD/b" -Xswiftc -file-prefix-map -Xswiftc "$PWD=." -Xswiftc -gnone
APP="$BUILD/OpenCam.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" dist
cp "$BUILD/b/release/Recorder" "$APP/Contents/MacOS/Recorder"
cp "$BUILD/b/release/opencam-mcp" "$APP/Contents/MacOS/opencam-mcp"
strip -S -x "$APP/Contents/MacOS/"*
# The program Clear voice runs, and its licence. Copied after the app's own programs are ready, so it stays as it was released.
cp .build/tools/deep-filter "$APP/Contents/MacOS/deep-filter"
cp scripts/Info.plist "$APP/Contents/Info.plist"
iconutil -c icns -o "$APP/Contents/Resources/AppIcon.icns" Resources/Icon/AppIcon.iconset
cp -R Resources/Room "$APP/Contents/Resources/Room"
# The caption fonts. Their OFL licenses are in the same folder, so they ship with them.
cp -R Resources/Fonts "$APP/Contents/Resources/Fonts"
# The call page for guests who come by link (built from Web/ with build.mjs --app).
cp -R Resources/Call "$APP/Contents/Resources/Call"
cp LICENSE "$APP/Contents/Resources/"
mkdir "$APP/Contents/Resources/Licenses"
cp -R "$BUILD/b/checkouts/FluidAudio/LICENSE" "$BUILD/b/checkouts/FluidAudio/ThirdPartyLicenses" "$APP/Contents/Resources/Licenses/"
cp Resources/Licenses/DeepFilterNet-LICENSE-MIT "$APP/Contents/Resources/Licenses/"
codesign --force --deep -s "${SIGN_IDENTITY:--}" "$APP"
if cat "$APP/Contents/MacOS/"* | strings - | grep -F "$HOME"; then echo "The app has this Mac's folder names in it." >&2; exit 1; fi
VERSION=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" scripts/Info.plist)
ZIP="dist/OpenCam-$VERSION.zip"
rm -f "$ZIP"
ditto -c -k --keepParent --norsrc --noextattr "$APP" "$ZIP"
echo "$ZIP"
