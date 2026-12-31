#!/bin/bash
# Render the real meeting detail off screen with made-up words and empty media.
set -euo pipefail
cd "$(dirname "$0")/../.."
dir=$(mktemp -d)
trap 'rm -rf "$dir"' EXIT
MEETING_SHOTS="$dir" swift test "$@" --filter MeetingFilmTests/testMeetingFilm
ffmpeg -loglevel error -framerate 1/3 -i "$dir/frame%d.png" -vf 'scale=1280:720:flags=lanczos,fps=24,format=yuv420p' -t 12 -c:v libx264 -crf 18 -an -movflags +faststart -y Resources/HowTo/Films/meetings.mp4
