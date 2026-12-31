#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
dir=$(mktemp -d)
trap 'rm -rf "$dir"' EXIT
TILE_SHOTS="$dir" swift test --filter TileShots/testEditorPanelGuide
ffmpeg -loglevel error -framerate 1/3 -i "$dir/panel-%d.png" -vf 'scale=1280:720:flags=lanczos,fps=24,format=yuv420p' -an -c:v libx264 -crf 16 -movflags +faststart "$dir/editor-panel.mp4"
if [[ -n "${1:-}" ]]; then mkdir -p "$1"; cp "$dir"/*.png "$1/"; fi
mv "$dir/editor-panel.mp4" Resources/HowTo/Films/
