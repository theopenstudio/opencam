"""Which tests one of the parallel jobs runs.

Reads `swift test list` on the input and prints a `swift test --filter` for part N of M.
Every test class goes to exactly one part, so the parts together are every test, a new one too.
The seconds below only even the parts out: a class not named counts a fifth of a second a test.
"""

import re
import sys

SECONDS = {
    "MasksFollowTests": 924, "RoomFlowTests": 500, "ExportSizeTests": 467, "SoundTests": 320,
    "ImportTests": 280, "GlideEdgeTests": 197, "SoundLiveTests": 197, "PlaceOnPictureTests": 170,
    "CardTests": 134, "ColorPanelTests": 90, "RoomTests": 84, "NoteUITests": 82,
    "CallSafetyTests": 68, "CutShortTests": 62, "GlideTests": 58, "CallTests": 58,
    "SecondCameraTests": 58, "AngleTests": 53, "InsertFootageTests": 52, "ClearVoiceTests": 46,
    "AddOnTests": 46, "GuestTests": 44, "TileUITests": 42, "OverlayGuardTests": 40,
    "StopOpensTakeTests": 35, "ContentTests": 35, "SceneTests": 33, "NoteBoxTests": 32,
    "CaptionPlaceTests": 29, "SnippetRecordingTests": 28, "GradeTests": 28, "LayerRenderTests": 27,
    "MonitorTakeTests": 26, "PreviewHandoffTests": 25, "CallRoomTests": 24, "BlurTests": 24,
    "JoinTests": 23, "CaptionKitTests": 22, "RoomLinkTests": 22, "TakeNoteTests": 21,
    "FilmVersionTests": 19, "JobEngineTests": 17, "PresentMonitorsTests": 17, "ColumnTests": 15,
    "FrameFitTests": 14, "PausedPlaybackTests": 14, "PresentTests": 13, "EditorChatTests": 13,
    "BackgroundTests": 13, "DropTests": 12,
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
for name in sorted(tests, key=lambda n: (-SECONDS.get(n.split(".")[1], 0.2 * tests[n]), n)):
    least = load.index(min(load))
    load[least] += SECONDS.get(name.split(".")[1], 0.2 * tests[name])
    if least == part - 1:
        mine.append(name)

print(f"{sum(tests[n] for n in mine)} of {sum(tests.values())} tests, about {load[part - 1]:.0f} s",
      file=sys.stderr)
print(sum(tests[n] for n in mine), "^(" + "|".join(re.escape(n) for n in sorted(mine)) + ")/")
