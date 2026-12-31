#!/bin/bash
# Draw the actual source controls with example input pictures, with no live input.
set -euo pipefail
cd "$(dirname "$0")/../.."
dir=$(mktemp -d)
trap 'rm -rf "$dir"' EXIT
DESK_SHOTS="$dir" swift test --filter DeskShots/testSourcesGuide
ffmpeg -loglevel error -framerate 1/4 -i "$dir/sources-%d.png" \
    -vf 'scale=1280:720:flags=lanczos,fps=24,format=yuv420p' -c:v libx264 -crf 16 -an \
    -movflags +faststart "$dir/source-focus.mp4"
if [[ -n "${1:-}" ]]; then
    mkdir -p "$1"
    cp "$dir"/sources-*.png "$1/"
fi
mv "$dir/source-focus.mp4" Resources/HowTo/Films/
