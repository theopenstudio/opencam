#!/bin/bash
# Makes the How to film "Cover keys and passwords": a made-up screen recording, the real look for keys and the real export.
# Nothing shows on this Mac and there is no sound. Usage: cover-keys.sh [folder for pictures to check]
set -euo pipefail
cd "$(dirname "$0")/../.."
KEYS_FILM=1 FILM_LOOK="${1:-}" swift test --filter KeysFilm 2>&1 | grep -E "error:|Executed|film:"
