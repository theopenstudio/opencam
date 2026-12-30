# Layers

Everything laid over a take: zooms, captions, B-roll, pictures, graphics, transitions and sounds. Claude adds them, and each stays its own piece, so the person can move, trim, change or delete one without making the video again.

## Rules

- There are seven kinds, each with its own row under the timeline and its own color. A row with nothing in it doesn't show. It isn't a free multitrack: no rows to add, name or stack.
- A layer shows in four places: a chip in the words, a bar under the timeline, an outline on the picture, and its panel. Selecting it in one selects it in all, solid in its color.
- A row or one piece can be hidden, and nothing is deleted. Each row's name has an eye: it is there under the mouse, and stays, crossed out, while the row is hidden. Hide Captions and Show Captions, and the same for each kind, are in the right-click menu of the name and of the row's empty space. Right-click one piece, its bar, chip or the picture, for Hide This and Show This. One piece can be selected at a time.
- Captions, and the banners and names that were shown live, are one row and one eye. A logo, watermark, overlay or picture that was shown is under Pictures.
- Hidden is not on the editor's picture and not in any export, reel or finished package, which are all drawn by the same code. It stays on the timeline, faded, where it can be clicked, moved, trimmed, split and shown again. A raw package keeps it, marked `hidden` in `cuts.json`.
- Hiding is about the picture. The Sounds row has no eye, and a clip's own sound goes by its volume, as before. A hidden one whose file is missing and gives no sound doesn't stop an export.
- A hidden piece is not counted when captions are placed around pictures, and Bring Forward and Send Backward pass over it.
- Chips never make the words hard to read. When there are many, they are dots, and only the selected one is written out. The words it covers are underlined.
- Dragging a bar moves it, and dragging an end trims it. One drag is one Undo. Trimming the start of B-roll keeps the same moment showing.
- `C` splits every layer under the playhead with the take, and Split Here in the menu of its bar splits that one. Both halves keep everything, the second goes on where the first was, and while they touch they play as one: nothing fades, pops or starts again at the split.
- On the picture, drag to move and drag a corner to resize. The shape stays. With a zoom selected, dragging the picture chooses what it's on.
- The panel is beside the words on a vertical take and beside the picture on a horizontal one. It has only what that kind can change.
- What's inside a graphic was made by Claude, and the app says so: to change it, ask Claude, which makes that one clip again.
- A caption has its words beside its clip. Once its words or style are changed, the clip is out of date, and the app writes the words itself in a plain version of the style.
- Layers are listed by who added them, in Items and in the panel. Take back all removes everything one job added, in one Undo, and brings back the notes it was made for. Cuts, and what anyone else added, stay.
- Layers follow the recording, as notes and masks do: a cut hides the part it covers, and moving, copying, inserting and recording over carry them along.
- The preview and the export are drawn by the same code.
- A file that isn't there shows as Missing, with the reason and what to do. Export stops and says which layer it is. It never puts a small preview copy in a video.
- B-roll holds the library clip's id, never a path or a copy.
- B-roll lies over a whole sentence, and the voice goes on underneath. **Footage**, at the top, opens the library beside them: the same list as the Library, with search, sections and Not used yet, and In this video for what is there already. In a small window it takes the words' place until it's closed.
- The Footage panel has All footage, Assets and In this video. It stays open from take to take until Footage is clicked again. Selecting a layer shows its settings in the same place, and the panel comes back after.
- An archive is one line above the clips there, and opens with a click. One that isn't plugged in says Not connected. A clip in this video whose drive isn't plugged in says so under In this video.
- A picture or a video can be dropped from Finder on the picture, the timeline or the panel. On the picture it shows where it was dropped, from the playhead. On the timeline it starts where it was dropped, in the middle of the picture. Where the take is split, it goes in between instead: see [Arrange](arrange.md). On the panel, or beside the picture, it is only kept.
- While something is dragged over the timeline, a dashed outline and Lies on top show where it would cover the take. How long a file from Finder is isn't known until it is dropped, so then there is only a line.
- A picture shows for 10 seconds of the finished video, also when there are cuts in between. A video shows for its own length, with its sound off.
- What is dropped is copied into the project's assets, once, also when it has another name. The original stays. Undo takes it off the video and leaves it in the assets.
- Files dropped together come one after another, in one Undo. What the app can't show is left out, and it says so.
- A clip from the library that is dropped keeps its id and isn't copied.
- Cover lays a clip over the words that are selected, takes the place of the B-roll that is selected, or else covers the sentence at the playhead. A part that was cut or added can't be covered, and a click says so.
- The clips get the panel. Nothing explains itself in a line that is always there: the help is behind the ? at the top, the tags are one row that scrolls sideways, Cover is on the clip's picture, and a running job is one line.
- Where the words, the video, the panel and the timeline are can be changed too: [Rearrange the editor](layout.md).
- The words, the video and the panel are resized with a handle in the gap between them, and the timeline with the one above it. All of them look the same: a white bar that shows on any wallpaper, brighter and thicker under the mouse and while it is dragged. Sizes stay from take to take, no part gets too narrow to use, and a double-click puts back the usual size.
- Dragging a clip onto the words marks the sentence it would cover. Nothing else that is dragged there is taken.
- One sentence has one clip over the same seconds: another takes its place. A clip that is shorter than the sentence covers its first part, and the app says so. It never loops or slows down.
- A clip that was found by its words starts at the moment they were said.
- The panel plays from the small preview when the drive is out. An export wants the original, and names the drive before it starts.
- Laying a clip over a take adds the take to the clip's Used in. When the last one goes, or the take is trashed, it's taken off. If Footage is too old for that, or isn't there, the layer works all the same.
- **Nothing fits? Make one**, the sparkles beside the search, comes after the person's own footage, never before it. It shows the likely cost before the click, and that the person's KIE credits pay it. It starts a [job](../jobs.md), so it's off until Let Claude work in the background is on. With no KIE key it says where to set one.
- A clip made with AI always says Made by AI, in the panel and in the Library. Make Another makes a new one in the same place, and the old one stays in the Library.

### Transitions

- A transition opens the film: Bar door (two black panels part, one up and one down), Fade, Blur or Push in.
- The app draws it over the whole finished frame, whatever its shape, on top of every other layer, in the preview and the export. It has no place or size, so it can't cover only a part.
- It lasts from its start to its end, exactly, and leaves nothing behind. When part of it is cut, it still opens fully by its end.
- It comes from a note with the tag Transition. The styles are on the note's card, where the places are for other notes, with Use now beside them. A style that wasn't picked is read from the note's words. A note with no end makes it 2 seconds long.
- Its panel has the four styles.

### Captions

They have a page of their own: [Captions](captions.md).

### Order

- B-roll, pictures, graphics and captions share one stack, and the order is saved with each layer as `z`. Order has Bring Forward, Send Backward, Bring to Front and Send to Back, and sits in the same menus as Duplicate and Delete, and in the panel. Forward and Backward pass the next layer that shows at the same time, so one click is always something that can be seen. A layer with no `z` goes by its kind, as before: B-roll, picture, graphic, caption. Zooms stay under all of them and a transition over all.
- The preview and the export sort the layers by the same number (`Layer.depth`), and a click on the picture goes to the one on top.

## How to

1. Ask Claude for what you want over your take, for example captions and a few zooms. It needs Let agents edit directly, in Settings, AI, Overlays.
2. Click a chip in the words, or a bar under the timeline. Its settings open in the panel. When layers show as dots, click a dot to read its label.
3. Drag the bar to move it, or an end to trim it. Pause where it shows to drag it on the picture.
4. Delete removes it. Right-click for Duplicate, or for Split Here, which cuts it in two where the mouse is on its bar.
5. To take back everything Claude added, open Items, find the list it added, and click Take back all.
6. To show a picture or a video of your own, drag it from Finder onto the picture or the timeline. Drag it to move it. It is also under Footage, Assets.
7. To cover a sentence, click Footage at the top, then drag a clip onto the sentence. Or click a word, then Cover.
8. To put another clip there, select it and click Swap Clip.
9. To open the film with a transition, write a note where it starts, pick Transition and a style, end the note where the film should be open, and click Use now.
10. If nothing fits, click the sparkles beside the search, say what it should show, and check the cost.
11. For captions, see [Captions](captions.md): adding them, every option, splitting one and taking a word out.
12. To put a picture over a caption, right-click the picture and pick Order, then Bring Forward or Bring to Front. Send Backward puts it under again.
13. To leave something out of the video but keep it, point at the row's name under the timeline and click the eye, or right-click one bar and click Hide This. Click the crossed eye, or Show This, to bring it back.

## Decisions

| Date | What was wrong or missing | What changed |
|---|---|---|
| 2026-12-15 | Claude's overlays came back as one finished video. Moving one caption meant asking again and making all of it again. | Layers: each piece is its own, drawn by the app over the take. |
| 2026-12-15 | It wasn't known if a clip made in HyperFrames could be laid over a take without a dark or bright edge. | Tried first: ProRes 4444 and HEVC with alpha both come out clean in the preview and the export. |
| 2026-12-17 | A caption could only be deleted whole, so one wrong word meant making it again, and a picture always lay under the captions. | Captions split at a word or the playhead and lose a word without the rest, and B-roll, pictures, graphics and captions share one order, set with Order. Both are only layers: nothing is cut from a recording. |
| 2026-12-15 | Older versions of the app drop what they don't know when they save a take. | Layers are also in a file beside the take. If an older version dropped them, they come back. |
| 2026-12-15 | Ten chips in a paragraph made it unreadable. | Dots, with the selected one written out. |
| 2026-12-15 | A missing original could have been filled in by the small preview without anyone noticing. | Export opens the originals first, and stops if one is missing. |
| 2026-12-15 | Covering a sentence meant finding the clip in Finder and handing Claude its path. | The library beside the words. The take holds the clip's id, so a clip that is moved is still found. |
| 2026-12-15 | Nobody could see which clips were already in a video. | In this video, Not used yet, and Used in, which Footage keeps in the clip's own note. |
| 2026-12-15 | A made clip could cost money by surprise, or be taken for real footage. | The cost before the click, the job's limit checked by the app and not by Claude, and Made by AI wherever it shows. |
| 2026-12-16 | Only Claude could put a picture or a file over a take, and the footage panel closed with each take. | Drop files on the picture, the timeline or the panel, with the project's own assets. The panel opens from the top bar and stays (ARI-705). |
| 2026-12-17 | The help, the tags, what is covered and Make one left a sliver for the clips, and the panel could not be made wider. | All of that is behind a ?, on one row or on the clip. Handles resize the words, the video and the panel (ARI-713). |
| 2026-12-17 | A transition could only be a clip somebody made, so it had a shape of its own and left the sides of the film open. | Transition is a kind the app draws itself, on the finished frame (ARI-715). |
| 2026-12-17 | Ariel: "Where is room expansion...." The handles were there and too faint to find, and in a small window the Footage panel lay over its own. | One clear handle everywhere, and the panel is never narrower than what is in it (ARI-718). |
| 2026-12-17 | Each caption searched the transcript from the first word on every redraw. | Match layers to words in one pass and reuse the result while the words, layers and selection stay the same. |
| 2026-12-29 | Only a caption could be split. | Every layer can be: with everything else (`C`), or alone (right-click). See [Editing basics](basics.md) (ARI-1346). |
| 2026-12-29 | Ariel: "after a video conference, there should be a way to, in the timeline, you should be able to hide the caption underneath if it's a live thing". The only way to take a banner or a name off was to delete it. | An eye on each row, and Hide This on each piece. It stays on the timeline, faded (1.142). |

## Not yet

- A GIF shows as a still picture.
- Only files can be dropped, not a picture straight from a web page or from Photos.
- Assets can't be deleted from the panel. They are in the project's `assets` folder.
- A take that is moved to another project still uses the files in the first one's assets.
- A part that was inserted or recorded over has no words of its own to drop a clip on.
- A drop covers one sentence. For more, select the words first and click Cover, or drag the clip's end.
- A voice-only export has no sound layers.

## Code

`Layer.swift` and `LayerRuns.swift` in `Document`, `Layers.swift` in `Editing`, `LayerMedia.swift`, `LayerTracks.swift` and `LayerDrawing.swift` in `Render`, `AgentLayers.swift` in `Agents`. Captions: see [their page](captions.md#code). In the app: `EditorModel+Layers.swift`, `LayerStrip.swift`, `LayerChips.swift`, `LayerOnPicture.swift`, `LayerPanel.swift` and `LayerLook.swift`.

B-roll: `Cover.swift` in `Editing` is a clip laid over a sentence. In the app, `EditorModel+Broll.swift` decides what it covers, `FootagePanel.swift` is the panel and what a job that makes a clip is asked, and the drop is in `TranscriptView.swift`. `AppModel+Covers.swift` gives layers their files and keeps Used in, and `MadeClips.swift` reads the jobs' clips. Tests: `CoverTests`, `LibraryCoverTests`, `BrollEditorTests`.

Dropping: `ProjectAssets.swift` in `Document` keeps the files, `EditorModel+Assets.swift` is the drops and where each thing goes, and `Timeline.place` in `Layers.swift` finds the 10 seconds. Tests: `DropTests`.

Sizes: `EditorColumns.swift` has the widths and how a handle looks, and `EditorTiles` keeps them within the window. Tests: `ColumnTests`.

Transitions: `FilmTransition.swift` in `Document`, drawn in `LayerDrawing.swift`. Tests: `OverlayGuardTests`.

Tests of layers: `LayerTests`, `LayerRenderTests`, `LayerEditorTests`, `AgentTests.testLayers`, and `LayerSpeedTests`, which prints numbers when `LAYER_SPEED` is set.
