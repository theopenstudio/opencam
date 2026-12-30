# Arrange

Change the order of a take, copy a part of it, or make a part shorter.

## Rules

- A plain drag anywhere on the timeline moves the playhead, over parts, gaps, the ruler and the empty rows. It follows the mouse and stops at both ends.
- Hold Cmd or Shift and drag a part to move it. The key counts when the drag starts. Letting go of it mid-drag does not turn the drag into a playhead drag. The part goes between two other parts, or to the start or end. A yellow line shows where.
- Hovering a part says so. The open hand shows while Cmd or Shift is held over it. The bars of notes and blurs work the same way. Only their ends are dragged without a key.
- Clicking only selects, and still moves the playhead to the click.
- A copy goes right after the original, with a visible gap between them.
- Drag a part's left or right edge to make it shorter or longer. On the recording itself that makes a cut, so it can be dragged back. Copies and moved parts are trimmed on their own.
- Cuts can be hidden (`H`). They take no room then, on the timeline only. The video is the same.
- The timeline keeps its scale while an edge is dragged.
- Blurs, silences, shared screens and words go with the part they are in.
- A clip, a video or a picture that is dropped on the Picture or Voice row within about 10 points of a split goes in between, and what follows plays later. The start and the end of the take count too. Further away, and on the rows below, it lies on top, as a [layer](layers.md). In a narrow part only the outer thirds count as near, so there is always room to lie on top.
- While dragging, a yellow line and Goes in between show the place, as when a part is moved.
- What goes in plays for its own length with its own sound, and a picture for 10 seconds, up to a minute. A GIF that moves plays through once. It fills the frame. It gets no color, mirroring or expanded frame from the take, and its silence is never a pause.
- A clip from the library keeps its id and isn't copied. A file is copied into the project's assets. If the real file isn't there, an export stops and says which one.
- The recording itself is never changed, and everything can be undone.

## How to

1. Hold `Cmd` or `Shift` and drag a part to move it. The yellow line shows where it lands.
2. Click a part and press `Cmd+D` to duplicate it. The copy goes right after it.
3. Drag a part's left or right edge to make it shorter or longer.
4. To put a clip in between, press `C` where it should go, then drag the clip from Footage or Finder onto the split.
5. Press `H` to hide the red cuts. Drag across the timeline to review what stays, then press `H` again to see the cuts.

## Decisions

| Date | What was wrong or missing | What changed |
|---|---|---|
| 2026-12-07 | Parts could not be put in another order. | Drag and drop, with a right-click menu. |
| 2026-12-07 | Dragging anywhere on the timeline moved the playhead, which is what moving a part needs. | Parts are dragged. The ruler and the playhead itself still move the playhead. |
| 2026-12-08 | A plain drag on a part moved it, so the playhead could not be dragged across the picture and voice rows. | A plain drag moves the playhead everywhere. Parts move with Cmd or Shift held. Replaces the 2026-12-07 row where parts were dragged without a key. |
| 2026-12-07 | Red cuts were always in the way. | Show cuts, or `H`. |
| 2026-12-07 | A part could only be made shorter where it met a cut. | Every edge can be dragged. |
| 2026-12-07 | Zooming was two small buttons. | A slider, `Cmd +`, `Cmd -` and `Cmd 0`. The handle above the timeline changes its height. |
| 2026-12-17 | Footage dropped on the timeline always lay on top, also when it was dropped exactly where the take was split. | On a split it goes in between. Anywhere else it lies on top. What is drawn while dragging says which (ARI-720). |
| 2026-12-17 | Every pixel of the waveform had to count all the hidden cuts and inserted parts. | Index the seams and inserted parts once so a drag can jump straight to the right recording time. |
| 2026-12-29 | A row under the timeline could not be left out of the video without deleting what was on it. | Each row has an eye. Hidden bars stay, faded, and still move and trim ([Layers](layers.md), 1.142). |

## Code

`Sections.swift` in the `Editing` target. A moved part is a deleted stretch, and an added part that plays that stretch of the same take. Its `fill.file` is `.`, see [FORMAT.md](../../FORMAT.md). `EditTimeline` handles the mouse.

Footage between parts: `DropOnTime` in `EditorModel+Assets.swift` decides and draws the marks, `EditorModel.gap` finds the split, `EditorModel.insert` puts it in. `EditMedia.openFootage` finds its file, and `StillMovie.swift` makes a picture into a short video in the caches. Tests: `InsertFootageTests`.
