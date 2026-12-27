# Add to a take

Three ways to record more. It must be obvious whether something gets replaced.

## Rules

- **Continue recording** (`E`, or the + at the far right) opens Record for this take. Pick the camera and mic, change the picture or screen layout and set up the script. Continue Recording (`R`) starts after a short countdown and always adds to the end.
- For a screen recording, the + says **Continue as a screen recording**, and opens the tools for that instead of Record: [Quick screen recording](../recording/quick-screen.md).
- **Insert** (`A`) splits the take where you are and adds a part there. It never replaces anything.
- **Record over** (`N`) replaces. The original is kept, and undo brings it back.
- Record over always starts at the playhead. It replaces only as much as you record, and the rest stays.
- Insert and Record over ask first. "Don't ask again" turns that off, and Settings turns it back on. Near the very end, they also offer to add to the end.
- For Insert and Record over, you stay in the editor. The camera shows where the video was, and the bottom bar becomes the recording controls. For Continue Recording, the full Recorder is shown with the existing timeline before you start. While filming, the recording bar shows the new part, including live words, scrubbing, marks and paused playback. The new part’s splits and brought-back cuts are kept when it is added.
- While inserting or recording over, the new part grows in red on the take's own timeline. Once it reaches the middle, the timeline slides left.
- Stopping puts the part in right there. No take is added to the list, and the editor is not reopened.
- `Esc` cancels. The take stays as it was, what was recorded goes to the Trash, and Put it back undoes that.
- A recorded part is as wide as it is long, however much it replaced. It looks like any other part.

## How to

1. To replace a part, move the playhead there and press `N`. Talk, then press `Cmd+.`. Only as much as you record is replaced.
2. To add a part, press `A` where it should go. Nothing is removed.
3. To carry on from the end, press `E` or click the + at the end of the timeline. Set up the Recorder and click Continue Recording or press `R`. Stop returns to the Cutting room with the new part attached. Go to Cut returns before recording.
4. Press `Esc` to cancel. Undo brings the original back.

## Decisions

| Date | What was wrong or missing | What changed |
|---|---|---|
| 2026-12-27 | The + of a screen recording opened Record and wanted a camera. | It says Continue as a screen recording, and does that. |
| 2026-12-17 | Continuing from the + used the editor’s header and started a countdown before you could set up the recording. | Continue Recording opens the full Recorder and waits for you to start. |
| 2026-12-06 | Parts were recorded inside the editor, which missed some of the recorder's controls. | The full recorder is used. |
| 2026-12-07 | Adding to the middle asked: add to the end, or record over? | The question is gone. Each button does one thing. |
| 2026-12-07 | Retake did not say whether it replaces anything. | It is called Record over. |
| 2026-12-07 | A new part was a thin blue line. | Full blocks, tagged New. |
| 2026-12-07 | You could not see where the recording was going. | The strip with the growing red block. |
| 2026-12-07 | Record over opened another screen, added a take to the list, then merged it. The part was tagged New, and drawn as wide as what it replaced. | It all happens on the editor's timeline, after one question. This reverses the 2026-12-06 decision. The tags are gone. |
| 2026-12-07 | A long part that happened to be selected was replaced whole. | Record over starts at the playhead and replaces only what you record. |

## Code

`AppModel.over` says where the recording goes. `EditorModel.record` saves it. `AppModel.asking` is the question. `EditorModel.growing` and `EditTimeline` show the part for Insert or Record over. `TimelineStrip` shows a continuation as it is recorded, and `EditorModel.landed` puts the new part in.
