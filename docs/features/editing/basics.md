# Editing basics

Play a take, cut it, undo.

## Rules

- The recording is never changed. Every edit is saved by itself and can be undone, after quitting too.
- Undo says what it undid.
- Cuts stay where they are on the timeline, in red, unless they are hidden. Deleted parts are gone from it.
- The strip above the timeline is always the whole take, with a frame around what the timeline shows. Zoomed out, dragging in it moves the playhead instead.
- `Cmd` and scroll zooms around the mouse. Scroll alone moves along.
- The top bar only says what the take is and how it is shown. Tools are in the row at the bottom.
- `C`, `S` and Split split everything under the playhead, in one step: the picture and the voice, the View row, and every layer, caption, mask and note that is there. What is too close to its start or end, or a caption with no word on one side, is left whole.
- A right-click splits one thing, where the mouse is: the Picture row, the Voice row, the View row, or one bar. The rest stays in one piece.
- A split changes nothing in the video or the sound. Two halves that still touch play as one, so nothing comes in twice.
- A piece of the voice can be silenced, and a piece of the picture hidden. A hidden picture is black, under the layers, and the voice goes on. Neither takes time out of the video: for that, delete the part.
- Join with the Part Before takes a split of one row away. The two are then what the first was: heard or silent, shown or hidden.
- Footage that was put in has its picture and voice as one, so there a right-click splits the part.
- An edge that can be dragged lights up, and shows the time while dragged.

## How to

Click **Edit** in the header. Choose **Tighten the cut** or **Make a short** to see matching skills. **All skills** shows the configured library. **Add overlays** opens AI Review. The original **Edit with skill** command also remains on the take name. Pick a skill from Settings → Content, describe the change and click **Review**. Check the attached take, skill and prompt. Click **Back** to revise or **Start job** to confirm. **Open Jobs** shows progress.

1. Click a take to open it. Press `Space` to play. The cuts are skipped.
2. Press `I` where a cut starts and `O` where it ends. Press `C` (or `S`) to split everything there, then click a side and press `Delete`.
3. Drag a red edge to adjust a cut. To keep the part after all, click Don't cut.
4. Press `M` to silence the voice and keep the picture.
5. To split one thing, right-click it where you want the split: Split Voice Here, Split Picture Here, Split View Here, or Split Here on a bar. The second half is selected. `Delete` silences a piece of the voice and hides a piece of the picture.
6. `Cmd+Z` undoes, `Shift+Cmd+Z` does it again. Zoom with `Cmd++` and `Cmd+-`. Drag the white frame in the overview to move along a long take. Zoom all the way out and drag there to move the playhead.
7. Turn on Remove noise, beside the timeline, for a voice with less room in it. If the noise is under your words too, turn on Clear voice in the [Sound](sound.md) tab.

## Decisions

- 1.155. Offer a task first, filter by installed skill IDs, and show the plan and model before running the selected skill.

- 2026-12-31. Edit with skill uses Home’s skill picker and attaches only the open take. The title menu keeps it available even when the header has no room for the button.

| Date | What was wrong or missing | What changed |
|---|---|---|
| 2026-12-06 | Undo forgot everything on quitting, and did not cover recordings. | A history saved with each take, 10 steps or as many as you set. |
| 2026-12-07 | It was not clear what could be dragged. | Edges light up. |
| 2026-12-08 | The top bar had Continue recording, which the + at the end of the timeline does, and Blur, which is a tool. Zoomed in, it was slow to get far. | Continue recording left the top bar, Blur is Masking at the bottom, and Send to Footage is at the far right. An overview strip, and `Cmd` scroll to zoom. Clean, beside the timeline, is Remove noise. |
| 2026-12-17 | Scrolling and playback repeatedly rebuilt the same timeline and measured the whole waveform. | Reuse the timeline layout until the edit, media or cut visibility changes. Keep the waveform height with its peaks. |
| 2026-12-24 | Remove noise left the noise under the words. | Clear voice, in the [Sound](sound.md) tab, takes that out first. Remove noise is as it was. |
| 2026-12-29 | Ariel: "I should be able to right-click and split a specific element, whether it's the voice or recording view or a view, whatever." And: "just hitting C. If I do a split, it should cut down all elements that the time thing is on." Split only split the take, and only captions had a split of their own. | C, S and Split split everything under the playhead in one step. A right-click splits one thing: the picture, the voice, the view, a layer, a mask or a note. With that, a piece of the picture can be hidden. Show original moved from C to U (ARI-1346). |

## Code

`EditorModel` and `EditTimeline`. The edits themselves are in the `Editing` target.

Splits: `Splits.swift` in `Editing` is what each split does, `EditorModel+Splits.swift` the commands, and `Timeline.joinedLayers` in `Layer.swift` makes two halves that touch play as one. Tests: `SplitTests`.
