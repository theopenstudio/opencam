# Screen sharing

Show your screen while you talk. Everything about the shared screen is here, also what you can change afterwards in the editor.

## Rules

- A screen can be added, changed or removed at any time, also while recording.
- In a horizontal or camera-shaped frame the floating box takes the shape of what is shared.
- In a vertical frame the camera and screen each fill a full-width panel. The screen starts at the shared window’s aspect ratio, within the range of the divider. Resize crops the image to fill the new panel without stretching it. Double-click either panel to drag its contents, keeping the panel filled.
- While a screen is shared, a row of small pictures above the recording buttons shows the layouts, in the order of their number keys. One click switches, also while recording. The one on is outlined. With no screen there is no row. In a small window its pictures get smaller, then the row scrolls. It never gets taller.
- The row only offers what looks right in the frame, and only what fits what is there. It knows what there is to lay out, never which room it is in.
- A layout never changes what is recorded: the camera and the screen are each saved whole, whichever layout is on.
- In the layouts where the two share the picture, all of the screen shows unless Fill is on, and a camera that is cut to its place keeps the face in it. Side by side layouts have no overlap.
- The row, the Screen menu, the right-click menu and the editor use the same list, names and order.
- A frame expansion is only drawn around Just me and Screen over me.
- The screen is recorded at every pixel it has, as its own video, and a new size gets its own file.
- The X on the picture removes it. Right-click has the rest.
- The layout is data. The Screen row in the editor changes when and how the screen shows, after recording.

## How to

1. Hover over the picture and click Add screen. When a screen is selected, the Screen menu holds the layout, change, remove and Fill controls. Frame stays at the right of the shared hover bar.
2. Click a layout in the row above the recording buttons, or press its number. From another app, hold Control and Option with the number.
   - `1` Just me.
   - `2` Screen over me, `3` Me over screen.
   - `4` Screen beside me: the screen big, you in a small tile next to it.
   - `5` Side by side: half and half.
   - `6` Side by side, screen wider: two thirds and one third.
   - `7` Round me in the corner: the screen fills the picture, you are in a small circle.
   - `8` Me on the edge: you are upright over the side of the screen.
   - `9` Only screen.
   - A vertical frame has five: Just me, Screen above me, Me above screen, Round me in the corner, Only screen.
   - Swap sides, in the Screen menu or with a right-click on the picture, puts you on the other side in 4 to 8. Fill lets the screen cover its place.
3. In a vertical frame, choose Screen above me or Me above screen. Drag the shared edge up or down to resize both panels. Drag either panel across the divider to swap their positions. Double-click either panel, then drag its contents to choose what shows. Click outside the panel to finish. Right-click and choose Reset Size to return to the starting sizes and centers. In other frames, drag the floating rectangle to move it, or a corner to resize it.
4. Click the X on it to remove it. You can do all of this while recording.
5. After recording, open the take and use the Screen row of the timeline to change when and how it shows. Right-click a bar for every layout, Swap Sides and Fill. Right-click an empty part of the row to start one there, also in a take where you never switched. It goes on until the next bar, or for 5 seconds. Drag its ends.

## Decisions

| Date | What was wrong or missing | What changed |
|---|---|---|
| 2026-12-17 | The separate camera and screen rows reduced the picture area. | Screen and Frame live in the single camera hover bar. |
| 2026-12-06 | There was no way to show a screen. | Screen over me, and Me over screen, on keys 1 to 3. |
| 2026-12-07 | A thin window sat in a full-size box with black around it, and was not sharp. | The box takes the window's shape, and the recording has every pixel. Fill covers the whole picture. |
| 2026-12-07 | A screen could not be taken away while recording. | The X, the right-click menu, and Change screen. |
| 2026-12-07 | A window that was resized lost quality. | Each size is a file of its own. |
| 2026-12-07 | A layout picked by mistake could not be fixed. | The Screen row. |
| 2026-12-17 | Ariel wanted vertical screen sharing to fill the edges, with the full desktop above or below his face, a draggable divider and a way to choose the center of a crop. | New vertical layouts use two edge-to-edge panels. Drag the divider to resize, either panel to swap, or double-click a panel to reframe its contents. The original recordings are kept and existing saved layouts still play as before. |
| 2026-12-23 | Ariel wanted you and the screen side by side, in Record and in the Studio, with a click on a small picture of each layout. Only a floating box was possible. After recording, he wanted to choose what shows: him, the screen, or both. | Five layouts with both side by side or cut to a shape, and Only screen, on keys 4 to 9. A row of pictures of all of them while a screen is shared, Swap sides, and the same list in the editor. It uses the arrangements made for the Studio, so both save the same words. |
| 2026-12-23 | In the narrow layouts a face near the side of the camera's picture sat against the edge of its place. | There the face goes to the middle. |

## Code

`ScreenCapture` and `ScreenWriter` record. `SceneModel` holds the layout. `Cards.swift` says where each picture goes, for the live picture, the export and the small pictures alike. `LayoutChoices.row` is the list, `LayoutRow` the row. `SceneCompositor` draws it. The Screen row is in `EditTimeline`.
