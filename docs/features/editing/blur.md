# Blur

Hide something in the picture.

## Rules

- The picture changes while the mouse moves.
- It stays on what it covers. Move, resize, crop or hide your face or the screen, or change the layout, and the mask goes along, as one undo with the change.
- When it isn't sure what was covered, it covers more, never less, and the panel says so. What isn't shown now is covered again when it shows.
- A mask nothing was changed under is drawn exactly as it always was.
- Its settings show only when a blur is selected, in the [Items panel](items.md) under Blurs.
- Right-click duplicates or deletes it.
- It is in the export only. The recording still shows everything, and the app says so.
- API keys, codes and many passwords in a screen recording are covered without drawing anything: [Keys and passwords](keys.md).

## How to

1. Press `B` and drag over what to hide. For an oval or your own shape, use the Masking button at the bottom.
2. Drag it, or its dots, to change it. Drag the ends of its purple bar to change when it shows.
3. Click it, or choose Blur Settings under Masking, to set how strong it is.
4. To follow something that moves, turn on It moves, go to another moment, and drag it to where the thing is now.
5. Move your face or the screen, or pick another layout. The mask stays on what it hides, also while one layout glides into the next. If it hid something on both, drag one of its outlines to change only that one. Draw or pick a mask in the middle of such a move, and the playhead first goes to where the move ends.

## Decisions

| Date | What was wrong or missing | What changed |
|---|---|---|
| 2026-12-07 | Dragging a blur showed nothing until it was let go. | It follows the mouse. |
| 2026-12-07 | Its settings were on top of the list of cuts. | They are under Blurs, and can change several at once. |
| 2026-12-08 | The Blur menu was in the top bar, away from the other tools. | It is the Masking button, in the row at the bottom. |
| 2026-12-23 | A mask stayed where it was drawn when the face or the screen under it was moved, so what it hid could show in the export. | The mask remembers the layouts it was drawn over, and covers the same content in the new ones. Tying it to one source when it is drawn was not enough: one mask can cover both, or run through parts with other layouts. Dragging it by hand gives that part its own mask, and the rest goes on following. (ARI-1006) |
| 2026-12-28 | A key on the screen had to be seen and masked by hand. | [Keys and passwords](keys.md) finds and covers them, listed above the masks in Items (ARI-1288). |

## Not yet

- Changing the frame's shape, or flipping a picture with a screen, doesn't move masks. The app says to check them.
- OpenCam before 1.99.25 shows a mask that followed something in its old place.

## Code

`MaskFollow.swift` in `Document` works out where what it covers is now. `EditorModel+Masks.swift`, `BlurView.swift`, `LiveBlur.swift`, and `BlurDrawing` in `Render`.
