# Rearrange the editor

Everything under the editor's header is a tile: the words (with the other tabs), the picture with its play bar, the side panel, the timeline and the tools. Put them where you like, in any size that works. Like a bento box: no gaps, nothing on top of anything else.

## Rules

- There are up to three rows, and a row holds one, two or three tiles. By default two share a row as halves and three as thirds. A fourth tile in a row, or a fourth row, is never offered.
- One tile can stand at the left or the right of two rows, or of all of them. That is where a tall picture is until it is moved.
- Any tile can be small: as narrow and as low as it still works, with its essentials. In a row of its own it is low, beside others it is narrow.
- The header stays at the top. The side panel is only there while something is open in it: Footage, the chat about the take's script, or a selected layer's settings. While it is closed the others share its room, and it never stands in the way of a move.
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

## Several monitors

For a take with several monitors in it (see [Present](../recording/present.md)). Every one is whole in its own file, so all of this only changes layouts, and each change can be undone.

- The layout menus, under This part and on a right-click of the Screen row, have **Monitors, Whole Take**: Follow My Mouse, Side by Side and Staggered. It changes the way everywhere in the take and keeps when each monitor was the main one.
- **Main Monitor, This Part** picks which monitor the part at the playhead is about: the one that fills the picture, or the big one in Staggered. The monitors are called Screen, Screen 2 and so on.
- The Screen row says the monitor's name on a part that follows the mouse, "Staggered, screen 2 big" for a staggered one, and Monitors side by side for the third way. A part too short for the words says the number.
- The small pictures of the layouts have the monitors' numbers in them, and include Monitors side by side and Monitors staggered.
- A take with one screen has the menus it always had.

## How to

Move the mouse over a part of the editor. A small grip with four dots shows in its upper edge. Under the picture it is in the gap. Drag it: the white bar and the small map show where the part goes. Let go to put it there, or press Esc to leave it.

Or right-click the grip and pick where it goes and how wide it is. Small makes it as small as it still works. Pick Small again for its usual size.

To start over, pick Reset Layout there, or Reset Editor Layout in the View menu.

## Decisions

| Date | What was wrong or missing | What changed |
|---|---|---|
| 2026-12-27 | Ariel: "In edit, for the editor, I should be able to rearrange the screen. I should always be able to place every item either as a small item on the bottom, half, or left, right, or a third item, up to three rows. It should be Bento-style." Only the widths and the timeline's height could change. | Every part is a tile that can be moved, and be full, a half, a third or small. |
| 2026-12-27 | A tall video stands beside all three rows, which rows alone can't say. | One tile may stand beside two or all of the rows, and the menu has Full Height and Two Rows High for it. |
| 2026-12-27 | A see-through copy of the tile under the mouse would lie over the picture. | A bar in the gap and a small map that keeps off the picture. |
| 2026-12-27 | Where the script chat goes: a sixth tile, or something the side panel shows. | In the side panel, next to Footage. Three rows of three would be full in a small window with a sixth, and saved layouts stay as they are. So the chat moves and sizes with the side panel, and it and Footage take turns. A selected layer's settings take its place, and it comes back. |
| 2026-12-27 | Where its button goes. The header has enough buttons. | Chat, above the words, as it is above the script in Record. With little room it is in the three dots there. |
| 2026-12-27 | In the smallest window, with the Footage panel open, the video was about 20 points high. | The play bar takes one line there, with the less used buttons behind three dots. This is the one change for someone who never moves anything. |
| 2026-12-28 | A take can have several monitors, and what the video showed while recording may not be what is wanted. | In the layout menus: the way for the whole take, and the main monitor of one part (ARI-1244). |
| 2026-12-28 | Following the mouse makes many short parts that all looked the same on the Screen row. | A part says its monitor, or its number when it is short. |

## Code

`EditorTiles.swift` has the rules, with no drawing in it: `EditorPart` is the list of tiles with the least and the small size of each, `EditorTiles` is a layout (what can move where, and `plan`, the sums), and `EditorTileStore` keeps it, see [FORMAT.md](../../FORMAT.md). `EditorTileViews.swift` draws it: `TileLayout` places, `TileGrip` and `TileMenu` move, `TileHandle` resizes, and `TileDragMarks` is what shows during a drag. A part reads how much room it has from `\.tile`. Tests: `EditorTilesTests` for the rules, with 8,000 made-up moves in a row and each layout checked in the smallest window and a large one, `TileUITests` with made-up mouse moves, and `TileShots`, which draws every tile in every size when `TILE_SHOTS` names a folder.

Several monitors: `EditorModel+Monitors.swift` and `Sources/Document/Monitors.swift`, tested in `EditorMonitorsTests`.
