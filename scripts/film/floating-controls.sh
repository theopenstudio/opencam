#!/bin/bash
# Render the real transport and confirmation with a pretend take. No windows or audio.
set -euo pipefail
cd "$(dirname "$0")/../.."
frames=$(mktemp -d)
trap 'rm -rf "$frames"' EXIT
SESSION_FILM="$frames" swift test --filter TakeEndingTests/testSessionFilm
ffmpeg -loglevel error -y -framerate 1/2 -i "$frames/frame-%d.png" -r 24 -c:v libx264 -pix_fmt yuv420p -an -movflags +faststart "$frames/film.mp4"
mv "$frames/film.mp4" Resources/HowTo/Films/floating-controls.mp4
