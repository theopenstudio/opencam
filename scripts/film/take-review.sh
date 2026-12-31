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
mkdir -p "$dir/organize"
for i in 0 1 2 3 4; do cp "$dir/frame$((i+7)).png" "$dir/organize/frame$i.png"; done
ffmpeg -loglevel error -framerate 2/5 -i "$dir/organize/frame%d.png" \
    -vf 'scale=1280:720:flags=lanczos,fps=24,format=yuv420p' -c:v libx264 -crf 16 -an \
    -movflags +faststart "$dir/organize-takes.mp4"
mv "$dir/organize-takes.mp4" Resources/HowTo/Films/
if [[ -n "${1:-}" ]]; then
    mkdir -p "$1"
    cp "$dir"/frame*.png "$1/"
fi
mv "$dir/take-review.mp4" Resources/HowTo/Films/
