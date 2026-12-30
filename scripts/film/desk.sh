#!/bin/bash
# Makes the How to film "Your iPhone as a second camera": a drawn desk and a drawn whiteboard go through the app's own recorder, layouts and export,
# beside the app's own panel. No camera is used, nothing shows on this Mac and there is no sound. Usage: desk.sh [folder for pictures to check]
set -euo pipefail
cd "$(dirname "$0")/../.."
DESK_FILM=1 FILM_LOOK="${1:-}" swift test --filter DeskFilm 2>&1 | grep -E "error:|Executed|film:"
