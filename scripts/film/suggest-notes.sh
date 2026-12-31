#!/bin/bash
# Optional argument keeps the offscreen frames for visual review.
set -euo pipefail
cd "$(dirname "$0")/../.."
dir=$(mktemp -d)
trap 'rm -rf "$dir"' EXIT
SUGGEST_FRAMES="$dir" swift test --filter SuggestNotesFilm/testFrames
# Fail on a missing capture instead of publishing a truncated walkthrough.
for frame in {0..6}; do
    test -s "$dir/frame$frame.png"
done
ffmpeg -loglevel error -framerate 1/2 -i "$dir/frame%d.png" \
    -vf 'scale=1280:720:flags=lanczos,fps=24,format=yuv420p' -c:v libx264 -crf 16 -an \
    -movflags +faststart "$dir/suggest-notes.mp4"
if [[ -n "${1:-}" ]]; then
    mkdir -p "$1"
    cp "$dir"/frame*.png "$1/"
fi
mv "$dir/suggest-notes.mp4" Resources/HowTo/Films/
