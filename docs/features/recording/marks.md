# Marking mistakes

Note a mistake while recording, and fix it later.

## Rules

- A mark never changes the video. It becomes a cut that can be kept with Don't cut.
- Marks made while recording show up in the [Items panel](../editing/items.md) when the take is opened.
- What Scrap is about to cut is always on the recording bar, before it is pressed. What it shows is what it cuts.
- Scrap pressed again, any time before you say something new, makes the same cut longer by a sentence, as far back as the start. Each press is one Undo.
- Every press of Scrap cuts a sentence that was not cut yet. It goes past any part that is already red, however it was cut. With nothing left, it says so.
- Cuts that overlap show as one red.
- A sentence starts after a pause in the sound, or after the end of a sentence in the words, whichever is later.
- Words are heard on this Mac. Recording never starts a download: without the speech model, the bar shows sound.
- All of the current recording can be seen while recording and while paused: scroll back, zoom, or Whole take, which keeps fitting as it grows. The bar follows the recording until you scroll. Back to live follows it again.
- Clicking a sentence, or dragging over a part, picks it and shows its words. Cut this or Delete cuts it. Scrap still cuts what was said last, so a click never changes it.
- While paused, Show cuts (beside the zoom buttons) can be turned off: the cut parts close up and the bar shows only what stays. Turning it off is a view only, the cuts are still there. Picking and cutting still work. Marks cannot be dragged while the cuts are closed. While recording, cuts always show. It is remembered.
- Right-clicking a mark button sets how far it reaches.

## How to

Hover over either edge of the selection. Drag toward the edge of the recording bar and hold to scroll. You can also scroll sideways with the trackpad during the drag.

1. Flubbed a sentence? Press `X` right away and say it again. Press `X` again to take in the sentence before.
2. For a longer bad part, press `I` where it starts and `O` where it ends.
3. Press `B` to go back a line of your script and mark the bad try.
4. Press `K` to star a moment you liked.
5. To cut an older sentence, scroll back on the recording bar, click it, and press `Delete`.
6. `Cmd+Z` takes back your last mark. `Option+Left` and `Option+Right` move the mark you just made.
7. Press `X` again to go back another sentence, as far as the start.
8. While a new take or continued part is paused, click the bar and press `Space` to play from there, `S` to split, click a cut and press `Delete` to bring it back, then `Return` to continue.
9. While paused, turn off Show cuts, beside the zoom buttons, to see only what stays.

## Decisions

- 2026-12-31. Keep changing the selection while the pointer rests near an edge. Stop at the beginning and end of the take.

| Date | What was wrong or missing | What changed |
|---|---|---|
| 2026-12-17 | Continuing a take used a read-only recording timeline. | The new part has the normal live recording bar. Its marks, splits and brought-back cuts are carried into the original take. |
| 2026-12-15 | Scrap still got stuck: after saying it again and scrapping that too, the next presses went back through the older cut and only made it a darker red. Quick presses with any sound between them cut the same sentence again. | Scrap looks at every cut, not only the newest, and goes on to what is not cut yet. A press within a second of the last one always goes further back. |
| 2026-12-12 | While paused, Delete on a picked part cut it, and a second Delete, or holding the key, brought it straight back. A Scrap made just before pausing stayed selected the whole pause, so Delete brought it back too. | Delete brings back only a cut you clicked. A held key does it once. A cut the app selected for you lets go after a few seconds, paused or not. |
| 2026-12-12 | Splitting with nothing clicked did nothing visible, and a cut taken away while recording was lost. | S splits at the end of the take and shows once recording continues. Splits and taken-away cuts are saved. A taken-away cut opens as a cut that is off. |
| 2026-12-12 | While paused, cut parts took up room, so what stays was hard to judge. | Show cuts, only while paused. Off closes the cuts up. |
| 2026-12-12 | With words on, a quick false start and then Scrap stretched the old cut back over one more good sentence, since the new words were not written yet. | Speaking again counts as something new right away, so that Scrap is a cut of its own. |
| 2026-12-11 | Pressing Scrap again after a moment started a new cut over the same sentence, so it seemed to stop. | It keeps going back until you say something new, and the bar zooms out to show where it starts. |
| 2026-12-07 | Scrap cut something, but you couldn't tell what until you were editing. | Your words are on the bar as you talk, and red dashes show what Scrap would cut. |
| 2026-12-07 | The blue bar didn't look like the video. | A block for each sentence, with small pictures, words and times. A thin bar shows the whole take. |
| 2026-12-07 | The bar only showed the last seconds, even while paused, so only those could be seen and cut. | Scroll, zoom and Whole take. Any part can be picked and cut. The thin bar now moves the view instead of marks. |
| 2026-12-06 | A mark in the wrong place was stuck there. | New marks can be moved with keys or the mouse. |

## Code

`TakeSession` collects marks and finds sentences. `LiveWords` listens. `TimelineStrip` is the recording bar. `MarkSettings` is what right-click changes.
