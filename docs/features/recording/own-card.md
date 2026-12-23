# Camera records to its own card

Use the script, the mic and the marks here, while the picture is recorded by a camera that isn't plugged in.

## Rules

- It is off until it is picked, at the bottom of the camera menu. Picking a camera turns it off.
- Recording, Record over, Insert and all marks work as always. A one-line reminder says to press record on the camera first. Nothing makes a sound.
- The picture here is for reference only, and says so. It is the Mac's own camera, another one, or none. With Off, the take has a black picture.
- A reference picture that doesn't come never stops a recording. After 3 seconds of nothing, or at once when the Mac's lid is closed, the take gets a black picture. A grey line says so, and nothing red. Unplugging it doesn't end the take. Turning the camera on again tries again.
- The reminder and clip offer can be dismissed with the x, until the app is opened again.
- The reference picture is saved small: HEVC that fits in 720p, whatever the codec setting. This is the only picture that is scaled. A part recorded into a bigger take is saved at the camera's size, to fit it.
- Each take made this way says Waiting for camera file until its whole length has the camera's picture. A part recorded into a take counts too.
- When a clip from the time of a waiting take turns up, imported, in Footage or on a card, a message offers to attach it. It opens [Replace the picture](../editing/replace-picture.md), which lines it up by sound and asks before anything changes.
- That is the only message about clips. Importing from Footage is in the Import menu.
- A video that's already imported into the same project is offered first. Attaching it makes it a part of the take, and nothing is copied. From anywhere else, it's copied once.
- An imported video that fits a waiting take has an Attach button. It, or a video in Finder, can also be dragged onto the waiting take.
- One clip can go with several takes. One take can need several clips, because cameras split long files.
- Stop Waiting, in the take's menu, keeps the picture it has.
- Exporting before the camera's file is attached asks first.

## How to

1. In the camera menu at the top, choose Camera records to its own card.
2. Press record on your camera, then press `R` here.
3. Talk, mark mistakes and read your script as usual. Stop both when you are done.
4. Open the take. It says Waiting for camera file. When the clip turns up, click Attach, check that the two pictures match, and click Use This Picture.

5. Click the x on the reminder or clip offer if you want to dismiss it.

## Decisions

| Date | What was wrong or missing | What changed |
|---|---|---|
| 2026-12-17 | The reminder and clip offer had different dismiss buttons. | Both use the shared notification banner. |
| 2026-12-07 | Recording needed a camera plugged in, also when its card has the better picture. | This mode. |
| 2026-12-07 | Nothing said which takes still needed the camera's file. | A label on the take, and an offer when the file turns up. |
| 2026-12-07 | Two messages about the same clip, Attach and Import. Importing made a second take. | One message. An imported video can be attached, without another copy. |
| 2026-12-07 | A picture only meant for reference took 35 GB. | It is saved small. |
| 2026-12-08 | With the Mac's lid closed, its camera sent nothing, and recording was refused with a red warning about the picture. | It goes on with a black picture. |

## Code

`CaptureEngine.ownCard` and `StandIn` record. `Edit.waiting` and `Edit.missing` say what is needed. `AppModel.offer` picks the clip.
