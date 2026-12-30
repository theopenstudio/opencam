#!/bin/bash
# Makes the How to film "The floating chat, and little balls": drawn people in the app's own layouts, with the app's own buttons and chat.
# No call is made, no camera is used, nothing shows on this Mac and there is no sound. Usage: floating-chat.sh [folder for pictures to check]
set -euo pipefail
cd "$(dirname "$0")/../.."
CHAT_FILM=1 FILM_LOOK="${1:-}" swift test --filter PeopleFilm/testFilm 2>&1 | grep -E "error:|Executed|film:"
