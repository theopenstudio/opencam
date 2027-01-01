# Two camera angles

Filmed with two cameras? Keep the second camera's file, and say which camera shows when.

## Rules

- Add Second Camera is in the take's menu and the right-click menu of Picture, beside Replace Picture. Remove Second Camera is in the Picture menu.
- The file is lined up by sound, exactly as Replace Picture does it, part by part if you paused, and copied into the project. Adding it changes nothing that plays.
- Camera 1 is the recording's own picture, or the file that replaced it. Camera 2 is the new file. A take has one camera 2.
- With a camera 2, an Angle lane is the last row of the timeline. Orange marks where camera 2 plays.
- Click a part of the timeline and press 1 or 2 to choose its camera. With nothing selected, 1 or 2 switches from the playhead until the next switch. Parts have Use Camera 1 and Use Camera 2 in their right-click menu.
- 1 and 2 are only taken in the editor when the take has a camera 2. Recording still uses them for layouts.
- Your voice is always the take's own mic, in the preview, the export and the raw package. Camera 2 never brings a sound. Only a guest in a podcast take adds a voice, on a track of its own.
- The preview, the export and the raw package, with its FCPXML, follow the angle.
- A part that was moved, copied or put in plays the same moment of the same recording, so it shows the same camera there.
- Where camera 2's file doesn't reach, or can't be found, camera 1 shows.
- Metadata only. Nothing is re-encoded, overwritten or moved. Each switch is one Undo step.
- Camera 2's files count as used: they aren't offered as unused parts, and deleting a take counts them.

## How to

1. Right-click the take and choose Add Second Camera, then pick the other camera's video. Or choose **Add camera** beside the mic before or during a solo take. In **Picture > Camera 2**, toggle the preview or choose **Remove camera**. The recorded section stays on the take. You can add one second angle per take.
2. Click a part of the timeline and press `1` or `2` to choose its camera.
3. With nothing selected, `1` or `2` switches from the playhead until the next switch.
4. Check the Angle lane under the timeline to see where camera 2 plays.

### Remove Camera 2

Hover over the preview and click ×, or right-click and choose Remove Camera 2. Its menu next to the microphone also offers removal. Hide preview only keeps the camera connected. When removal is locked, the preview can still be hidden.

## Decisions

- 1.159. Move removal onto the preview because it was hard to reach inside Picture.

| Date | What was wrong or missing | What changed |
|---|---|---|
| 2026-12-31 | A second angle had to be chosen before recording. | Allow one synchronized section per solo take and keep it after removal. |
| 2026-12-29 | A second camera can film a desk or a whiteboard. | That is a screen, not camera 2, so it has no Angle row. Another angle stays as it was. See [Desk and whiteboard](../recording/desk.md). |
| 2026-12-08 | Two cameras filmed one take, and only one picture could show. | Camera 2 is kept as a list of times in the take. Camera 1 plays everywhere else. |
| 2026-12-08 | Camera 2's own sound would fight the mic when switching. | Camera 2 never brings its sound. |
| 2026-12-08 | A switch kept as one list for the whole take broke when parts were moved. | Times are kept per recording, in that recording's time, so moved parts follow. |

| 2026-12-08 | Lining up by sound is needed only when the second camera filmed on its own. | A second camera chosen in Picture records with the take. Its place is worked out from the first frames of both, on one clock, so pauses are kept in step. |
| 2026-12-08 | A second camera that fails must not hurt the take. | The take goes on, a message says so, and what camera 2 filmed is kept and added. |

Not done yet: showing the lane for a part recorded over by another take. Live recording of camera 2 works for new takes, continued parts and recorded-over parts, and is skipped when the camera records to its own card.

## Code

Live: `SecondCapture` runs the second camera's own session, `SecondWriter` writes its movie on the first writer's timeline, and `SecondResult.attach` and `keep` add it to the take.

`Timeline.angles` and `Timeline.angleRanges` save it. `Timeline.playing` turns them into the pictures that play, and `EditMedia.shots` uses that, so playing, export and `raw` follow. `EditorModel.switchCamera` makes each switch. `LineUpModel` with `second` lines the file up.
