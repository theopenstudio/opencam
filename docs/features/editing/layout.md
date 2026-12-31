# Rearrange the editor

Everything under the editor's header is a tile: the words (with the other tabs), the picture with its play bar, the side panel, the timeline and the tools. Put them where you like, in any size that works. Like a bento box: no gaps, nothing on top of anything else.

## Rules

- There are up to three rows, and a row holds one, two or three tiles. By default two share a row as halves and three as thirds. A fourth tile in a row, or a fourth row, is never offered.
- One tile can stand at the left or the right of two rows, or of all of them. That is where a tall picture is until it is moved.
- Any tile can be small: as narrow and as low as it still works, with its essentials. In a row of its own it is low, beside others it is narrow.
- The header stays at the top. Click **AI Overlays** in the header to open or close the overlay inspector. The side panel is only there while something is open in it: Footage, the chat about the take's script, or a selected layer's settings. While it is closed the others share its room, and it never stands in the way of a move.
- Each tile has a small grip with four dots in its upper edge, which shows while the mouse is on the tile. The picture's grip is in the gap under it. Drag it to move the tile.
- While you drag, a white bar shows in the gap where the tile lands, and a small map beside the mouse shows what the editor becomes. Neither goes over the picture. Where it can't land the map says Stays here. Esc puts it back.
- Right-click the grip for the same without dragging: Move Left, Move Right, Move Up, Move Down, Full Width, Half, Third, Small, Full Height, Two Rows High and Reset Layout. What can't be done is dimmed, and a tick shows what it is now. VoiceOver has the same list, as actions of the grip.
- The handles in the gaps are the ones that were there before. They trade room between two tiles, and double-click puts the usual size back. A layout nobody changed keeps the widths and the timeline's height that were dragged before 1.114.
- The layout is remembered, once for wide videos and once for tall ones, in every take and after a restart. A take never holds a layout.
- Until something is moved the editor is as it always was. Reset Layout, in the grip's menu, or Reset Editor Layout in the View menu, goes back to that, sizes included.
- Moving a tile never stops the video, and what you typed and where you scrolled to stay.
- The picture always fits inside its tile, in its own shape. It is never stretched, cut off, tinted or drawn over by any of this.
- Nothing is off the screen or too small to reach, in any layout, down to a window of 800 by 600 with the side panel open. When it gets tight, room is given up in this order: the rows that share the height, down to their least; then the timeline; then the tools. What is in those two scrolls then. In less than that everything shrinks by the same part.
- Beside a tall picture there can be too little room for the words and the side panel. Then they take turns in one place, as before.

**Every part of the editor is a tile.** It must work at full width, as a half, as a third and small. A new part that doesn't isn't finished. How to add one is in [ARCHITECTURE.md](../../ARCHITECTURE.md#19-the-editor-is-made-of-tiles).

What each one shows with little room:

| Tile | Full | A half or a third | Small |
|---|---|---|---|
| Words and the other tabs | Everything | The tabs and the search share fewer lines | The tabs, and what is in them scrolls |
| Picture | The video, with all of the play bar | The play bar without its less used buttons, which are behind three dots | The video, with Play, the time and the three dots |
| Side panel | Everything | The same, it was always this wide | Footage has its tabs and search in one line. The chat has its name, its box and what was said last. The rest scrolls |
| Timeline | Every row, with its name | Icons for the names of the rows, and Settings behind one button | The same with lower rows, and the rest scrolls |
| Tools | Buttons with their name and key | Two lines of buttons, or icons only | Icons only. The name shows when the mouse rests on one |

## The View row

The timeline's View row says what the video shows at each moment, and changes it.

- A bar has the name of its view: **Recorder view** (you, or you and guests, no screen), **Presenter view** (faces over the screen), Beside, Above, Only the screen, Side by side, Staggered, and the layout's own name for anything else. A bar too narrow for its name says it under the mouse.
- A thin line under the row marks where presenter mode was on.
- A click on a bar offers the set views, each with a small picture: Recorder view, Presenter view in each corner, Presenter view with the screen full and no face, faces beside, and above. More views has all the other layouts.
- It goes to **This part**, to **Presenter parts** (everywhere presenter mode was on) or to the **Whole take**, as one undo step. The preview and the export follow.
- The set views are for a take with a screen in it. A take with only you, and a quick screen recording, keep the menus they had.

## Several monitors

For a take with several monitors in it (see [Presenter mode](../recording/present.md)). Every one is whole in its own file, so all of this only changes layouts, and each change can be undone.

- The layout menus, under More views and on a right-click of the View row, have **Monitors, Whole Take**: Follow My Mouse, Side by Side and Staggered. It changes the way everywhere in the take and keeps when each monitor was the main one.
- **Main Monitor, This Part** picks which monitor the part at the playhead is about: the one that fills the picture, or the big one in Staggered. The monitors are called Screen, Screen 2 and so on.
- The View row says the monitor's name on a part that follows the mouse, "Staggered, screen 2 big" for a staggered one, and Monitors side by side for the third way. A part too short for the words says the number.
- The small pictures of the layouts have the monitors' numbers in them, and include Monitors side by side and Monitors staggered.
- A take with one screen has the menus it always had.

## The shape of the faces

Where faces float over a screen (Round me in the corner, and several monitors side by side or staggered), they are circles, squares or wide (16 to 9).

- **Faces** is beside Margins: in This part, on a right-click of the picture or the View row, and over the View row of a podcast take. It is offered only where faces float.
- It changes the part it was opened on, as one undo step, and everybody in it at once.
- All three are as high as each other. A face that was put by hand keeps its height and its middle.
- While recording, it is in the Screen menu, on a right-click of the picture, and in the Studio's Layout menu. The video changes at that moment.
- **Little ball**, in the bar beside somebody you clicked on the picture and with a right-click, makes only that one a small circle that goes anywhere, in any layout, for that part. **Big again** puts them back. It is the same ball as in a [room](../recording/podcast.md#move-shrink-and-hide-people), so one that was made while recording can be moved or undone here.
- Older takes keep circles. See [FORMAT.md](../../FORMAT.md).

### How to

Choose a tool by name or icon above the transcript. AI Overlays and Footage open in this same tile. Choose Overlays → Edit style to set the direction before Suggest Notes. Use Edit with AI from any tool to review a proposed action in chat. AI Re-cut uses kept speech to suggest alternate stories. Preview the order, then apply or keep the current cut. Open History to inspect changes and expand grouped edits.

Open a take with a screen and your face over it. Click This part under the video, or right-click the picture, and pick Faces.

## A row for each person and screen

Under the View row of the timeline there is a row for each item in the take: Me, each guest by name, Camera 2 where it is part of the layout (Studio takes), and each screen. In a screen recording with your face they are Me and Screen. A take with only you has no rows, and its timeline is as it was.

- A bar means it is in the video there. Plain empty means it was recorded and is hidden. Stripes mean there is no recording of it there, like a guest who came later (Not here yet, or No recording). Nothing can be shown on stripes.
- A click only selects: the bar gets an outline, the item gets one on the picture, and the playhead goes there. Selecting it on the picture outlines its bar at the playhead. It stays picked at that time while the playhead moves on.
- Hide (the button, the Delete key, or a right-click) hides exactly the outlined bar, also over several layouts, as one undo step. The others fill the space. The last one in the picture stays: Hide is off and its tooltip says why. Where only part of a bar has something else to show, it is hidden there and stays in the rest.
- Point at an empty stretch and a dashed outline says what a click does, for as long as it is: Switch to Screen 2, Show Screen 2, or Add and the person's name.
- One screen fits most layouts, so a click on another screen's row takes its place. Side by side and Staggered show several, so there it is added. A picked screen has Show both (Show all screens with three or more) where only one shows.
- A plain drag moves the playhead everywhere. A click is a press without a drag.
- An end of a bar can be dragged where the View row has an end at the same place, and does exactly what it does there.
- The row over them is called View in every take, and a click on it opens the views for that spot. Its bars are gray. People have one color and screens another, neither used by a layer.
- The arrow beside View folds the rows away. Open the first time, then remembered.
- The rows are part of the timeline's height. The picture and voice rows get lower first, then the timeline scrolls. With all of the take in view, scrolling up and down over it scrolls it.
- VoiceOver reads each row by name and each bar with its times, with Select, Hide, Show, Switch and Add as actions.
- Nothing about recording or saved files changes, so older takes have the rows too. Monitor names aren't saved with a take, so they are Screen 1 and Screen 2.

### How to

Open a take with a screen, a guest or a second camera. Click a bar to select it, then Hide or press Delete. Click an empty stretch to switch to that screen, show it or add that person. Right-click a bar for the same from a menu.

## How to

Move the mouse over a part of the editor. A small grip with four dots shows in its upper edge. Under the picture it is in the gap. Drag it: the white bar and the small map show where the part goes. Let go to put it there, or press Esc to leave it.

Or right-click the grip and pick where it goes and how wide it is. Small makes it as small as it still works. Pick Small again for its usual size.

To start over, pick Reset Layout there, or Reset Editor Layout in the View menu.

## Decisions

- 2026-12-31. One editor panel replaces simultaneous transcript and inspector columns. The tab strip stays on one line and collapses to a named menu in narrow tiles. The older inspector slot remains readable in saved layouts.

| Date | What was wrong or missing | What changed |
|---|---|---|
| 2026-12-31 | Reviewing suggestions displaced the transcript. | Open AI Overlays at the right on wide layouts. Reuse the inspector space at compact sizes. |
| 2026-12-29 | "They can become little balls." One person couldn't be a circle by themselves, only everybody at once over a screen | Little ball for the one you clicked, for each part, as while recording |
| 2026-12-27 | Ariel: "In edit, for the editor, I should be able to rearrange the screen. I should always be able to place every item either as a small item on the bottom, half, or left, right, or a third item, up to three rows. It should be Bento-style." Only the widths and the timeline's height could change. | Every part is a tile that can be moved, and be full, a half, a third or small. |
| 2026-12-27 | A tall video stands beside all three rows, which rows alone can't say. | One tile may stand beside two or all of the rows, and the menu has Full Height and Two Rows High for it. |
| 2026-12-27 | A see-through copy of the tile under the mouse would lie over the picture. | A bar in the gap and a small map that keeps off the picture. |
| 2026-12-27 | Where the script chat goes: a sixth tile, or something the side panel shows. | In the side panel, next to Footage. Three rows of three would be full in a small window with a sixth, and saved layouts stay as they are. So the chat moves and sizes with the side panel, and it and Footage take turns. A selected layer's settings take its place, and it comes back. |
| 2026-12-27 | Where its button goes. The header has enough buttons. | Chat, above the words, as it is above the script in Record. With little room it is in the three dots there. |
| 2026-12-27 | In the smallest window, with the Footage panel open, the video was about 20 points high. | The play bar takes one line there, with the less used buttons behind three dots. This is the one change for someone who never moves anything. |
| 2026-12-28 | A take can have several monitors, and what the video showed while recording may not be what is wanted. | In the layout menus: the way for the whole take, and the main monitor of one part (ARI-1244). |
| 2026-12-28 | Following the mouse makes many short parts that all looked the same on the Screen row. | A part says its monitor, or its number when it is short. |
| 2026-12-28 | The owner: "one screen, two screens, all different items on the screen are their own row", to select what screen is there. One row said which layout played, not who or what was in it. | A row for each person and screen under Layout: click a bar to select and hide it, click an empty stretch to switch, show or add (ARI-1282). The Screen row is called Layout in every take, and its bars are gray so color says who. |
| 2026-12-28 | Faces over a screen could only be circles. | Faces, beside Margins: Circle, Square or Wide, for each part of the layout (ARI-1283). |
| 2026-12-28 | The row said which layout played, in words about layouts, and nothing said where presenter mode was on. | The row is View. A bar says its view, presenter mode is marked, and a click offers the set views for that part, the presenter parts or the whole take (ARI-1290). |

## Code

`EditorTiles.swift` has the rules, with no drawing in it: `EditorPart` is the list of tiles with the least and the small size of each, `EditorTiles` is a layout (what can move where, and `plan`, the sums), and `EditorTileStore` keeps it, see [FORMAT.md](../../FORMAT.md). `EditorTileViews.swift` draws it: `TileLayout` places, `TileGrip` and `TileMenu` move, `TileHandle` resizes, and `TileDragMarks` is what shows during a drag. A part reads how much room it has from `\.tile`. Tests: `EditorTilesTests` for the rules, with 8,000 made-up moves in a row and each layout checked in the smallest window and a large one, `TileUITests` with made-up mouse moves, and `TileShots`, which draws every tile in every size when `TILE_SHOTS` names a folder.

The rows: `Sources/Document/ItemRows.swift` says what shows, is hidden or was never recorded, `EditorItemRows.swift` draws them, and `EditorModel+Cards.swift` hides, shows and switches. Tests: `ItemRowsTests` and `ItemRowsModelTests`, which also draws the timeline when `ITEM_SHOTS` names a folder.

The View row: `ViewPicker.swift` has the set views, tested in `ViewRowTests`.

Several monitors: `EditorModel+Monitors.swift` and `Sources/Document/Monitors.swift`, tested in `EditorMonitorsTests`.
