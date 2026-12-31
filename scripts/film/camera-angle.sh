#!/bin/bash
# Draw the actual camera controls using two simulated devices, with no live input.
set -euo pipefail
cd "$(dirname "$0")/../.."
dir=$(mktemp -d)
trap 'rm -rf "$dir"' EXIT
DESK_SHOTS="$dir" swift test --filter DeskShots/testAngleGuide
ffmpeg -loglevel error -framerate 1/4 -i "$dir/angle-%d.png" \
    -vf 'scale=1280:720:flags=lanczos,fps=24,format=yuv420p' -c:v libx264 -crf 16 -an \
    -movflags +faststart "$dir/camera-angle.mp4"
if [[ -n "${1:-}" ]]; then
    mkdir -p "$1"
    cp "$dir"/angle-*.png "$1/"
fi
mv "$dir/camera-angle.mp4" Resources/HowTo/Films/
