#!/bin/bash
# Gets deep-filter, the program Clear voice runs, for this Mac's chip into .build/tools, once, for work on OpenCam from the source folder.
# The app itself has it as an add-on: see Sources/Document/AddOn.swift, which has the same version and checksums.
# It is DeepFilterNet's own release, MIT or Apache 2.0, about 28 MB.
set -euo pipefail
cd "$(dirname "$0")/.."
VERSION=0.5.6
case "$(uname -m)" in
  arm64) CHIP=aarch64; SUM=4601e7f4e4c03e59a4c5b5000216ef3add3e808799cfccd95e14e83ea4611081 ;;
  x86_64) CHIP=x86_64; SUM=d3be84003acb7c23e738ad7f70a158ec779a8d233a82e7fa3e717d112eb5b50f ;;
  *) echo "There is no deep-filter for this chip: $(uname -m)" >&2; exit 1 ;;
esac
TOOL=.build/tools/deep-filter
matches() { [ "$(shasum -a 256 "$1" | cut -d' ' -f1)" = "$SUM" ]; }
if [ -f "$TOOL" ] && matches "$TOOL"; then exit 0; fi
mkdir -p .build/tools
NEW=$(mktemp .build/tools/new.XXXXXX)
trap 'rm -f "$NEW"' EXIT
echo "Getting deep-filter $VERSION (about 28 MB)..." >&2
curl -fsSL --retry 3 -o "$NEW" "https://github.com/Rikorose/DeepFilterNet/releases/download/v$VERSION/deep-filter-$VERSION-$CHIP-apple-darwin" \
  || { echo "Could not get deep-filter. Check the internet connection, then run this again." >&2; exit 1; }
if ! matches "$NEW"; then echo "The deep-filter that was downloaded is not the one expected, so it was thrown away. Nothing was built." >&2; exit 1; fi
chmod 755 "$NEW"
mv "$NEW" "$TOOL"
