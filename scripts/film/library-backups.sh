#!/bin/bash
# Only in-memory views and a temporary, synthetic .ftc project.
set -euo pipefail
cd "$(dirname "$0")/../.."
dir=$(mktemp -d)
trap 'rm -rf "$dir"' EXIT
BACKUP_SHOTS="$dir" swift test --filter LibraryBackupTests/testFilm
ffmpeg -loglevel error -framerate 1/3 -i "$dir/frame%d.png" -vf 'scale=1280:720:flags=lanczos,fps=24,format=yuv420p' -t 12 -c:v libx264 -crf 18 -an -movflags +faststart -y Resources/HowTo/Films/library-backups.mp4
