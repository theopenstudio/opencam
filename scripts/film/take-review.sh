#!/bin/bash
# Optional argument keeps the offscreen frames for visual review.
set -euo pipefail
cd "$(dirname "$0")/../.."
dir=$(mktemp -d)
trap 'rm -rf "$dir"' EXIT
REVIEW_FRAMES="$dir" swift test --filter TakeReviewFilm/testFrames
mkdir -p "$dir/shots"
cp "$dir"/frame[0-4].png "$dir/shots/"
ffmpeg -loglevel error -framerate 2/5 -i "$dir/shots/frame%d.png" \
    -t 12.5 -vf 'scale=1280:720:flags=lanczos,fps=24,format=yuv420p' -c:v libx264 -crf 16 -an \
    -movflags +faststart "$dir/take-review.mp4"
if [[ -n "${1:-}" ]]; then
    mkdir -p "$1"
    cp "$dir"/frame*.png "$1/"
fi
mv "$dir/take-review.mp4" Resources/HowTo/Films/
