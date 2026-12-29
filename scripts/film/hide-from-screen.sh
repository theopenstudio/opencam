#!/bin/bash
# Makes the How to film "Hide apps and windows": two real OpenCam recordings of made-up apps behind the desktop picture.
# Nothing shows on this Mac, and everything else that is open is on the hidden list. Usage: hide-from-screen.sh [folder for pictures to check]
set -euo pipefail
cd "$(dirname "$0")/../.."
OUT=$(mktemp -d)
PIDS=()
trap '[ ${#PIDS[@]} -eq 0 ] || kill "${PIDS[@]}" 2>/dev/null || true; rm -rf "$OUT"' EXIT
swift build --build-tests 2>&1 | grep -E "error:" || true
swiftc -swift-version 5 scripts/film/DemoApp.swift -o "$OUT/demo"
export FILM_SCREEN=$("$OUT/demo" screen)
start() {
  local app="$OUT/$1.app/Contents"
  mkdir -p "$app/MacOS"
  cp "$OUT/demo" "$app/MacOS/$1"
  plutil -create xml1 "$app/Info.plist"
  plutil -insert CFBundleIdentifier -string "film.demo.$1" "$app/Info.plist"
  plutil -insert CFBundleExecutable -string "$1" "$app/Info.plist"
  plutil -insert CFBundleName -string "$1" "$app/Info.plist"
  "$app/MacOS/$1" "$@" "$OUT/go" 2>/dev/null & PIDS+=($!)
}
# In points from the bottom left of the monitor.
start desk 980 420 800 500; sleep 0.4
start plan 1016 456 500 420; sleep 0.4
start chat 1440 490 300 330
sleep 1.5
FILM_WORK="$OUT" FILM_LOOK="${1:-}" swift test --skip-build --filter HideFilm 2>&1 | grep -E "error:|Executed|film:" 
