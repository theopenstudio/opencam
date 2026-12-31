#!/bin/bash
# App layout with drawn people. No live call or screen capture.
set -euo pipefail
cd "$(dirname "$0")/../.."
STACK_FILM=1 FILM_LOOK="${1:-}" swift test --filter PeopleFilm/testFilm
