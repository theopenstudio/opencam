#!/bin/bash
# Copies the How to card's words into docs/CAPABILITIES.md. Anything after the name goes to swift test.
cd "$(dirname "$0")/.."
new=$(mktemp)
trap 'rm -f "$new"' EXIT
log=$(HELP_OUT="$new" swift test --filter testDocsCarry "$@" 2>&1)
[ -s "$new" ] || { echo "$log" | grep "error:"; exit 1; }
python3 - "$new" <<'P'
import sys
new, path = open(sys.argv[1]).read().rstrip(), "docs/CAPABILITIES.md"
doc = open(path).read()
a, b = doc.index("### What you can do"), doc.index("## Where a take goes")
open(path, "w").write(doc[:a] + new + "\n\n" + doc[b:])
P
python3 scripts/howto.py sync
