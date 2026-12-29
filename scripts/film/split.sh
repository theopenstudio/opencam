#!/bin/bash
# Makes the How to film "Split one thing": the app's own timeline with a made-up take, drawn off screen after each step.
# Nothing shows on this Mac and there is no sound. Usage: split.sh [folder for pictures to check]
set -euo pipefail
cd "$(dirname "$0")/../.."
SPLIT_FILM=1 FILM_LOOK="${1:-}" swift test --filter SplitFilm 2>&1 | grep -E "error:|Executed|film:"
