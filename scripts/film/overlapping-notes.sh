#!/bin/bash
# Optional argument keeps the offscreen frames for visual review.
set -euo pipefail
cd "$(dirname "$0")/../.."
dir=$(mktemp -d)
trap 'rm -rf "$dir"' EXIT
RECORDER_SHOTS="$dir" swift test --filter NoteBoxTests/testOverlappingPreviewClicks
ffmpeg -loglevel error -framerate 2/5 -i "$dir/frame%d.png" \
    -vf 'scale=1280:720:flags=lanczos,fps=24,format=yuv420p' -c:v libx264 -crf 16 -an \
    -movflags +faststart "$dir/overlapping-notes.mp4"
if [[ -n "${1:-}" ]]; then
    mkdir -p "$1"
    cp "$dir"/frame*.png "$1/"
fi
mv "$dir/overlapping-notes.mp4" Resources/HowTo/Films/
