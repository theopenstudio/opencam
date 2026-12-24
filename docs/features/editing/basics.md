# Editing basics

Play a take, cut it, undo.

## Rules

- The recording is never changed. Every edit is saved by itself and can be undone, after quitting too.
- Undo says what it undid.
- Cuts stay where they are on the timeline, in red, unless they are hidden. Deleted parts are gone from it.
- The strip above the timeline is always the whole take, with a frame around what the timeline shows. Zoomed out, dragging in it moves the playhead instead.
- `Cmd` and scroll zooms around the mouse. Scroll alone moves along.
- The top bar only says what the take is and how it is shown. Tools are in the row at the bottom.
- An edge that can be dragged lights up, and shows the time while dragged.

## How to

1. Click a take to open it. Press `Space` to play. The cuts are skipped.
2. Press `I` where a cut starts and `O` where it ends. Press `S` to split, then click a side and press `Delete`.
3. Drag a red edge to adjust a cut. To keep the part after all, click Don't cut.
4. Press `M` to silence the voice and keep the picture.
5. `Cmd+Z` undoes, `Shift+Cmd+Z` does it again. Zoom with `Cmd++` and `Cmd+-`. Drag the white frame in the overview to move along a long take. Zoom all the way out and drag there to move the playhead.
6. Turn on Remove noise, beside the timeline, for a voice with less room in it. If the noise is under your words too, turn on Clear voice in the [Sound](sound.md) tab.

## Decisions

| Date | What was wrong or missing | What changed |
|---|---|---|
| 2026-12-06 | Undo forgot everything on quitting, and did not cover recordings. | A history saved with each take, 10 steps or as many as you set. |
| 2026-12-07 | It was not clear what could be dragged. | Edges light up. |
| 2026-12-08 | The top bar had Continue recording, which the + at the end of the timeline does, and Blur, which is a tool. Zoomed in, it was slow to get far. | Continue recording left the top bar, Blur is Masking at the bottom, and Send to Footage is at the far right. An overview strip, and `Cmd` scroll to zoom. Clean, beside the timeline, is Remove noise. |
| 2026-12-17 | Scrolling and playback repeatedly rebuilt the same timeline and measured the whole waveform. | Reuse the timeline layout until the edit, media or cut visibility changes. Keep the waveform height with its peaks. |
| 2026-12-24 | Remove noise left the noise under the words. | Clear voice, in the [Sound](sound.md) tab, takes that out first. Remove noise is as it was. |

## Code

`EditorModel` and `EditTimeline`. The edits themselves are in the `Editing` target.
