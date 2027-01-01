# Screen sharing

## Choose a display, window, app or area

Click **Add screen** in Studio, **Share screen** in a room, or **Add screen** under the Presenter arrow. Choose a single display and click **Add selected**. To share part of it, click **Choose area…**, drag over the preview and click **Add area**. To share a window, open **Window or app** and click a desktop window, or open the macOS picker. To remove a source, click its x. The chooser and its preview remain private.


Show your screen while you talk. Everything about the shared screen is here, also what you can change afterwards in the editor. To show a whole monitor with OpenCam's window out of the way, see [Present](present.md). To keep apps and windows out of it, see [Hide apps and windows](hide-from-screen.md).

## Rules

- A screen can be added, changed or removed at any time, also while recording.
- Add screen adds one more with every click: a window, an app or a monitor, up to four, before a take or during one, in every kind of session. Each has its own capture, its own file and its own x. Two or more stand side by side with your face kept.
- In a horizontal or camera-shaped frame the floating box takes the shape of what is shared.
- In a vertical frame the camera and screen each fill a full-width panel. The screen starts at the shared window’s aspect ratio, within the range of the divider. Resize crops the image to fill the new panel without stretching it. Double-click either panel to drag its contents, keeping the panel filled.
- While a screen is shared, a row of small pictures above the recording buttons shows the layouts, in the order of their number keys. One click switches, also while recording. The one on is outlined. With no screen there is no row. In a small window its pictures get smaller, then the row scrolls. It never gets taller.
- The row only offers what looks right in the frame, and only what fits what is there. It knows what there is to lay out, never which room it is in.
- A layout never changes what is recorded: the camera and the screen are each saved whole, whichever layout is on.
- In the layouts where the two share the picture, all of the screen shows unless Fill is on, and a camera that is cut to its place keeps the face in it. Side by side layouts have no overlap.
- Side by side, Stacked and Side by side with the screen wider have the same space around the pictures as between them, and the same round corners on all of them. What is behind them is the dark backdrop, never anything that tints a picture. One picture alone fills the frame. The space can be turned off, and a take from before it was there stays edge to edge.
- With Layout Changes on Smooth, a new layout in the finished video is a move of 0.4 seconds, slow at both ends: place, size, round corners and space go together, and what comes or goes fades. What goes is a still of its last picture from before the change, so nothing filmed after you hid it shows. One whose recording had already ended was gone before, so nothing changes for it. Guests and camera 2 move the same way. Into or out of a frame expansion, one picture fades into the other. It is one choice for the whole take. The live picture always switches at once.
- A place that was cut away makes no move, and a box dragged while recording plays as it was dragged. A mask stays on what it covers during a move.
- New recordings start on Smooth. A take from before it was there cuts, and looks exactly as it did.
- The row, the Screen menu, the right-click menu and the editor use the same list, names and order.
- A frame expansion is only drawn around Just me and Screen over me.
- The screen is recorded at every pixel it has, as its own video, and a new size gets its own file.
- The X on the picture removes it. Right-click has the rest.
- The layout is data. The Layout row in the editor changes when and how the screen shows, after recording. Under it, you and each screen have [a row of your own](../editing/layout.md#a-row-for-each-person-and-screen).
- After recording, you and the screen can each be moved, resized, cropped, hidden and put in front, right on the picture. The shape of a place is the layout's own. Some of it always stays on the picture, so it can't be lost.
- What is done by hand sits on top of the layout. Reset takes it off. Picking a layout starts from that layout's own places.
- A change goes to the part of the Layout row at the playhead, which is outlined. Only Use for the Whole Take changes more.
- One drag is one undo. A take nobody touched looks exactly as it did.
- The editor's picture, the export, the small pictures and the versions of a film use the same sums.

## How to

In the editor, move the playhead to the part you want to change. Hover over a picture under the preview for its name. Click it or press the number shown. With three or more screens in a horizontal take, try 3 for all side by side, 4 for a large view with a stack beside it, or 5 for you beside the main screen. A desk camera counts as a screen here.

Right-click a bar in the editor’s View row and select **Follow Recorded Mouse**. For a new take with mouse history, this switches screens over kept footage. Spans without a shared source keep their layout. Use Cmd Z to undo the entire pass.

Click a picture to focus it. Click a small preview above the frame to bring back a screen or second angle. Open Screen for named choices. Privacy counts excluded apps and windows.

In Studio, click **Sources** to choose a camera, desk or screen. **Show all** brings the inputs back together. While recording this changes the layout and leaves each input running. In the editor, pause on a View section, choose **Sources**, then pick a recorded input. This changes the exported view for that section. **Restore Layout** returns to its previous arrangement while that unchanged section is still open in this editing session. Undo also works.

With two screens in **Side by side**, drag the divider to trade space. Each side keeps at least 25% of the available room. Double-click the divider to reset. For free placement, drag a card or its corner in the paused editor.

Tick displays and click Add selected, or choose App or window. Add screen works during a take.

1. Click Add screen: in the Studio's bar, on Home above the picture, or over the picture. Tick displays and click Add selected. When a screen is selected, the Screen menu holds the layout, change, remove and Fill controls. Frame stays at the right of the shared hover bar.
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
   - Swap sides, in the Screen menu or with a right-click on the picture, puts you on the other side in 4 to 8. Fill lets the screen cover its place. Margins, in the same menus, is the space between the pictures in 5 and 6.
3. In a vertical frame, choose Screen above me or Me above screen. Drag the shared edge up or down to resize both panels. Drag either panel across the divider to swap their positions. Double-click either panel, then drag its contents to choose what shows. Click outside the panel to finish. Right-click and choose Reset Size to return to the starting sizes and centers. In other frames, drag the floating rectangle to move it, or a corner to resize it.
4. Click the X on one to remove it. The Screen menu also has Remove for each and Remove all screens. You can do all of this while recording.
5. After recording, open the take and use the Layout row of the timeline to change when and how it shows, or the row of the screen under it to hide or show it with a click. Right-click a bar for every layout, Swap Sides, Fill and Margins. Right-click an empty part of the row to start one there, also in a take where you never switched. It goes on until the next bar, or for 5 seconds. Drag its ends.
   - Layout Changes, in the same menu, is how one layout becomes the next in the whole take: Smooth glides, Cut switches at once.
6. To place things yourself, click your face or the screen on the editor's picture.
   - Drag it to move it, or a corner to resize it. Hold Command to stop it from snapping. The arrow keys move it a little, with Shift more.
   - Crop: drag the picture inside its place, and use the slider to zoom. Done, Return or Escape finishes.
   - To front, To back, Hide and Reset are next to it, or right-click it. Delete hides it too.
   - In the middle of a smooth move, the playhead first goes to where the move ends.
7. The row under the video changes the layout at the playhead. In This part: Use for the Whole Take, Split View Here to change only what comes after, Join with the Part Before, Swap Sides, Fill, Margins, Reset Places, and Layout Changes for the whole take. In a small window, all of it is in the Layout menu next to Original.

## Decisions

- 2027-01-01. Use one picker for Studio, room sharing and Presenter. Confirm the display or area explicitly, or pick one desktop window.

- 2026-12-31. The row passes the displayed choice directly to the editor. Rebuilding a different list for a desk camera dropped clicks. The latest choice wins if face detection is still running.

- 2026-12-31. Remember shared source changes independently of the live pin. Offer one reversible editing pass on takes with matching video.

- 2026-12-31. Put source selection before removal. Keep offscreen sources accessible from the header.

**1.157** Named source choices let people go directly to a picture. A bounded divider keeps the neighboring screen reachable.

| Date | What was wrong or missing | What changed |
|---|---|---|
| 2026-12-30 | The system picker offered only one source at a time. | Tick displays and click Add selected, or choose App or window. Add screen works during a take. |
| 2026-12-29 | "I should be able to move the cameras of both me and the participant." Placing people by hand was only in the editor, after the take | While it is live too, with a guest there: a face that floats, or a little ball, is dragged on the picture. See [Move, shrink and hide people](podcast.md#move-shrink-and-hide-people) |
| 2026-12-28 | Only one screen could be added, and more only by presenting. | Every click of Add screen adds one more, up to four, each with its own file and X. The button is in the Studio's bar too (ARI-1290). |
| 2026-12-17 | The separate camera and screen rows reduced the picture area. | Screen and Frame live in the single camera hover bar. |
| 2026-12-06 | There was no way to show a screen. | Screen over me, and Me over screen, on keys 1 to 3. |
| 2026-12-07 | A thin window sat in a full-size box with black around it, and was not sharp. | The box takes the window's shape, and the recording has every pixel. Fill covers the whole picture. |
| 2026-12-07 | A screen could not be taken away while recording. | The X, the right-click menu, and Change screen. |
| 2026-12-07 | A window that was resized lost quality. | Each size is a file of its own. |
| 2026-12-07 | A layout picked by mistake could not be fixed. | The Screen row. |
| 2026-12-17 | Ariel wanted vertical screen sharing to fill the edges, with the full desktop above or below his face, a draggable divider and a way to choose the center of a crop. | New vertical layouts use two edge-to-edge panels. Drag the divider to resize, either panel to swap, or double-click a panel to reframe its contents. The original recordings are kept and existing saved layouts still play as before. |
| 2026-12-23 | Ariel wanted you and the screen side by side, in Record and in the Studio, with a click on a small picture of each layout. Only a floating box was possible. After recording, he wanted to choose what shows: him, the screen, or both. | Five layouts with both side by side or cut to a shape, and Only screen, on keys 4 to 9. A row of pictures of all of them while a screen is shared, Swap sides, and the same list in the editor. It uses the arrangements made for the Studio, so both save the same words. |
| 2026-12-23 | In the narrow layouts a face near the side of the camera's picture sat against the edge of its place. | There the face goes to the middle. |
| 2026-12-23 | Ariel recorded with a screen and wanted to say afterwards where the face and the screen go, and what shows, as in a studio on the screen. Only the layouts could be picked, from a right-click menu. | Click either one on the picture to move, resize, crop, hide or put it in front, and the row of layouts under the video. Kept with each card of the layout, so there is one kind of layout and one row. Older versions show the layout's own places. |
| 2026-12-24 | The pictures of the side by side layouts touched each other and the edges, with square corners. Ariel: "make the cubes rounded with margins from bounds and each other, symmetric". | Even space and round corners, on for new recordings, in the live picture and the export. It is a mark saved with the layout, so masks and cards placed by hand in older takes stay where they were. The two panels of a vertical frame still fill it edge to edge, as he asked on 2026-12-17. |
| 2026-12-24 | In the finished video, one layout jumped to the next. | Smooth moves (ARI-1081), on for new recordings, with one choice for the whole take: Cut or Smooth. Only the finished video moves: the live picture and what is recorded are as before. It is a mark saved with the take, so older takes look the same. |
| 2026-12-24 | A hidden screen kept playing while it faded, so something private opened right after could show for a moment. | What leaves is a still from right before it left, in the editor and the export. The same for you, a guest and camera 2. |
| 2026-12-23 | In a small window the row of layouts left almost no room for the video. | There it is one menu next to Original. |
| 2026-12-28 | Whatever was on a shared screen showed, a password manager too. | The Screen menu and a right-click on the screen have [Hide an App and Hide a Window](hide-from-screen.md), and the Studio has a line for each shared screen (ARI-1287). |


## Code

`ScreenCapture` and `ScreenWriter` record. `SceneModel` holds the layout. `Cards.swift` says where each picture goes, for the live picture, the export and the small pictures alike. `LayoutChoices.row` is the list, `LayoutRow` the row. `SceneCompositor` draws it. `Glide` has the sums for a smooth move and `GlideDrawing` draws it. The Layout row is in `EditTimeline`, and the rows of people and screens in `EditorItemRows.swift`. `CardPlaces.swift` has what is changed by hand and its sums. `CardsOnPicture` is the view to select and drag with: it gets a layout, the sizes and a callback, and never knows which room it is in, so Record and the Studio can use it. `CardLayer` puts it on the editor's picture, and `EditorModel+Cards` makes the changes.
