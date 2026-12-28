"""Which tests one of the parallel jobs runs.

Reads `swift test list` on the input and prints a `swift test --filter` for part N of M.
Every test class goes to exactly one part, so the parts together are every test, a new one too.
The seconds below only even the parts out: a class not named counts two seconds a test.
"""

import re
import sys

SECONDS = {
    "ExportSizeTests": 425, "CardTests": 109, "ColorPanelTests": 73, "CallSafetyTests": 65,
    "CutShortTests": 58, "CallTests": 55, "AngleTests": 50, "AddOnTests": 39,
    "ClearVoiceTests": 34, "BlurTests": 22, "CallRoomTests": 22, "CaptionPlaceTests": 20,
    "FilmVersionTests": 19, "CaptionKitTests": 15, "FrameFitTests": 12,
}

part, parts = int(sys.argv[1]), int(sys.argv[2])
tests: dict[str, int] = {}
for line in sys.stdin:
    found = re.match(r"(\w+\.\w+)/\w+", line.strip())
    if found:
        tests[found[1]] = tests.get(found[1], 0) + 1
if not tests:
    sys.exit("No tests were listed")

# The longest first, each into the part with the least so far. Every part works out the same.
load = [0] * parts
mine: list[str] = []
for name in sorted(tests, key=lambda n: (-SECONDS.get(n.split(".")[1], 2 * tests[n]), n)):
    least = load.index(min(load))
    load[least] += SECONDS.get(name.split(".")[1], 2 * tests[name])
    if least == part - 1:
        mine.append(name)

print(f"{sum(tests[n] for n in mine)} of {sum(tests.values())} tests, about {load[part - 1]} s",
      file=sys.stderr)
print(sum(tests[n] for n in mine), "^(" + "|".join(re.escape(n) for n in sorted(mine)) + ")/")
