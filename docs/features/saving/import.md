# Import

Bring in videos filmed somewhere else, and edit them like any take.

## Rules

- Import Video is in the File menu, in the Import menu above the takes, and in the project's menu. Dragging videos or folders into the window does the same when no take is open. With a take open, what is dropped is for that take: see [Layers](../editing/layers.md).
- With a camera card plugged in, the file picker opens on the card.
- Videos are copied into the project on screen. The originals are only read: never moved, changed or deleted.
- Nothing is encoded again. A MOV is copied as it is, and an MP4 is put in a MOV with the same picture and sound.
- Half a copy is never shown. It becomes a take once it is whole and its size and length have been checked.
- The take gets the file's name and the time it was filmed. With one video, it opens in the editor.
- Import from Footage lists what Footage has, newest first. The list is Footage's own (`footage clips --json`), so a change inside Footage can't break it. Nothing of Footage's is changed. If a drive isn't plugged in, it says which.
- Each clip in that list also carries Footage's small preview copy on this Mac, when Footage has made one. The [Library](../library.md) plays it when the drive is out.
- Nothing asks you to import. A clip from a take that's waiting for one is offered for that take instead.

## How to

1. In the Cutting room, click Import and choose Import Video, or drag the files into the window with no take open. A camera card is offered first.
2. Each file becomes a take. The original stays where it is.
3. To use a real camera's video in place of the picture you recorded here, right-click the take, choose Replace Picture with Camera File, and pick the video. See [Replace the picture](../editing/replace-picture.md).

Click the x on the import progress or result notification to hide it. An import continues when its notice is dismissed.

## Decisions

| Date | What was wrong or missing | What changed |
|---|---|---|
| 2026-12-17 | Import progress and results had different dismissal controls. | They use the shared notification banner. |
| 2026-12-07 | Videos recorded on the camera's own card could not be opened here. | Import, from a card, Footage or anywhere else. |
| 2026-12-15 | The app read Footage's database and settings file directly, so a change inside Footage could empty the list without a word. | It asks Footage for its list. An older Footage with no list is read the old way (ARI-633). |
| 2026-12-16 | A picture or a clip that was meant for the open take became a take of its own, or nothing. | With a take open, files dropped in the window go to that project's assets (ARI-705). |

## Code

`Importer` makes the take. `FootageLibrary` asks Footage for its list (`listed`), and reads its files only when there is no list. `Importing.swift` and `ImportViews.swift` are the rest.
