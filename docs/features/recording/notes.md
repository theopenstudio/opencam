# Notes while you record

Write down what should go on the picture the moment you think of it, without stopping.

## Rules

- Double-click the picture while recording, or while the take is paused. With a vertical screen share, hold Option while double-clicking or right-click and choose Add Note Here. A box opens there. Recording never stops or pauses for it.
- The note's time is the moment of the double-click, however long the typing takes. Its place is where you clicked, kept inside the frame. While paused and looking back, it is the moment on screen.
- A double-click on the picture makes a note (Option-double-click with a vertical screen share). On the script it still edits the line, and the floating camera or screen box is still dragged.
- Enter keeps it, Option or Shift Enter starts a new line, Esc or no words drops it. Clicking away keeps it, and so does stopping the take.
- While you type, the recording keys (`X`, `K`, `Space`, `R` and the rest) are only letters. Stop (`Cmd+.`) and Restart (`Cmd+R`) still work.
- Under the box are the tags, where it goes and End now, the same strip as [in the editor](../editing/notes.md). Picking one leaves the box open. There is no Link while recording: add it in the editor.
- A note that is on stays on the picture as a small label with its first words and End now. Clicking End now ends it at that moment of the take. It never stops or pauses the recording, and takes no keys.
- Drag the box by its edge or the grip at its top while you type, and the label anywhere but End now. The box stops growing at 45% of the picture's height and scrolls from there.
- A note that is never ended lasts until the take ends, like a note written in the editor.
- The box and the label are only on this screen, never in the recording, and they never tint the picture around them.
- When the take is saved, the notes are ordinary notes in it, and everything in the editor works on them.
- A take that was thrown away keeps no notes. If the app or the Mac stops in the middle of a take, its notes are saved with it at the next start.
- Recording into a take that is there already: notes on a part added at the end keep their times. Notes on a part that goes inside the take show for that whole part, from its start, since a part has no times of its own on the timeline.

## How to

1. While recording, double-click the picture where the note should go. With a vertical screen share, Option-double-click or right-click and choose Add Note Here.
2. Type it, and pick a tag or where it goes if you like. Press `Enter`.
3. When it should stop, click End now on its label. Or leave it, and end it later in the editor.
4. Stop the take and open it. The note is on the picture and on the Notes row.

## Decisions

| Date | What was wrong or missing | What changed |
|---|---|---|
| 2026-12-16 | An idea for the edit came up while talking, and there was nowhere to put it until the take was over. | Double-click the picture to write a note there, at that moment. |
| 2026-12-16 | Nothing on a note's card said how to end it. | End now is on the card and on the note's label. In the editor it is End here. |
| 2026-12-17 | The box and the label could not be moved out of the way. | Both can be dragged (ARI-735). |
| 2026-12-17 | Double-click in a vertical screen share now reframes a panel. | Option-double-click or Add Note Here in the right-click menu writes a note there. |

## Code

`TakeNotes.swift` has the box, the label and the rules for keys and clicks. `AppModel` keeps `liveNotes` and writes them to the `.recording_` file as they change. `Edit.keep` puts them in the take, also after a crash, from `CutShort`. `EditorModel.record` puts them in a take that is recorded into.
