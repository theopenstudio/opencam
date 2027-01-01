#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
dir=$(mktemp -d)
trap 'rm -rf "$dir"' EXIT
FEEDBACK_SHOTS="$dir" swift test --filter ProductFeedbackTests/testFeedbackGuide
ffmpeg -loglevel error -framerate 1/3 -i "$dir/feedback-%d.png" -vf 'scale=1280:720:flags=lanczos,fps=24,format=yuv420p' -an -c:v libx264 -crf 16 -movflags +faststart "$dir/feedback.mp4"
if [[ -n "${1:-}" ]]; then mkdir -p "$1"; cp "$dir"/*.png "$1/"; fi
mv "$dir/feedback.mp4" Resources/HowTo/Films/
