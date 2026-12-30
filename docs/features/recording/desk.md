# Desk and whiteboard

A second camera, such as an iPhone, has a job: another angle of you, your desk from above, or a whiteboard. A desk or a board fills the picture with your face over it, as a screen does.

## Rules

- A desk or a board is a screen that a camera films. It uses the layouts, number keys, View row, crop, export and recovery that screens have. Nothing was built beside them.
- The jobs are in the Picture panel, under Second camera, with a small drawing of each, and in the camera menu, which has room for them in any window. They show when a second camera is chosen, or when an iPhone is there that has nothing to do yet. One click turns the camera on for that job.
- A job that can't work is dimmed, and one line says why and what to do.
- **Another angle** is camera 2, exactly as before: see [Two camera angles](../editing/angles.md). In a room it is always this one.
- **Desk from above** uses the phone's Desk View where it has that: a picture of its own, made by the iPhone from its wide lens. **Line up the phone** opens Apple's window for it. Any other camera above the desk works too.
- **Whiteboard** looks for the four corners by itself, once a second, and takes them when it has found the same ones twice. When it finds none it says so, and never guesses. Easier to read is on from the start.
- What was filmed is saved at the camera's own size and is never changed. Straighten, Rotate and Easier to read are kept beside it, are the same live, in the editor and in the export, and can be changed later and undone.
- Easier to read evens out the light, makes the white whiter and the ink darker. It draws nothing and guesses nothing.
- Before a take, a desk or a board comes big, with you in the corner. During a take nothing changes under your hands: it waits for a number key.
- With only a desk, `1` is only you, `2` is you over the desk, and `7` is only the desk. With a screen shared too, the screen and the desk each have a number of their own that stays the same.
- The x turns the camera's job off. During a take it only hides the desk, which goes on being recorded.
- A phone that stops (a call, a cable, out of range) never touches the take. You fill the picture, a message says so, and what it filmed is kept. It is looked for every 3 seconds. When it is back, so is your layout, unless you picked another one since. In its file its last picture is held for the time it was away, so it stays in step.
- In presenter mode your monitor is what shows. The desk goes on being recorded, so it can be shown later on the View row, and it is back when you turn presenter mode off.
- It is not used when your camera records to its own card.

## What Apple's Desk View can and can't do

| | |
|---|---|
| Which phones | iPhone 11 or later, not the 16e or SE ([Apple](https://support.apple.com/en-us/121541)) |
| The desk and your face from one phone, at the same time | Yes. Desk View is a camera of its own beside the phone's ([Apple, WWDC22](https://developer.apple.com/videos/play/wwdc2022/10018/)) |
| Only the desk from the phone, and you from another camera | Yes |
| Another angle or a whiteboard from a phone that is already your camera | No. That is the same picture, and it can't look two ways |
| Size | 1920 by 1440, at most 30 frames a second. In a horizontal video it has dark bars at the sides, or turn on Fill |

## How to

1. Lock your iPhone and bring it near your Mac, or plug it in.
2. Hover over the picture, click **Picture**, and click **Desk from above** or **Whiteboard**.
3. For a desk, put the phone upright on top of your screen, with its back cameras toward you. **Line up the phone** shows what is filmed. For a board, get all four corners in the picture.
4. Press `R`. While you record, press `1` for only you, `2` for both, and `7` for only the desk.
5. To straighten by hand, click **Straighten** and drag the four corners. **Whole picture** takes it away.
6. After recording, change what shows on the View row. Right-click the desk or the board, or use **This part**, for Straighten, Rotate and Easier to Read.

## Decisions

| Date | What was wrong or missing | What changed |
|---|---|---|
| 2026-12-29 | An iPhone could be a second camera, but only small in the corner while recording. Wanted: a whiteboard, another angle, or the phone as a projector over the desk. | Three jobs. A desk and a board are big, with your face over them. |
| 2026-12-29 | Showing camera 2 big while recording would have needed layouts, keys, menus and an export of its own. | A desk is one more screen, with its own number and file. All of that was there already. |
| 2026-12-29 | Desk View was taken out on 2026-12-12, since moving the camera did the same. | It is back, with a job. Then it replaced your face. Now it is beside it. |
| 2026-12-29 | A straightened recording can't be made crooked again. | The file is as filmed. Straightening is only how it is shown. |
| 2026-12-29 | Should the desk fill a horizontal video, with its top and bottom cut off? | No, all of it shows. What you write could be at the edge. Fill is one click. |
| 2026-12-29 | In a small window the corners were too close together to drag. | The corners open over the whole window. |
| 2026-12-29 | Should a desk show in a room? | Not yet. In a room the second camera is another angle, as before. |

## Code

`FilmedScreen` (in `Document`) is the job, and how a desk or a board is looked at. `FilmJob` (in `Capture`) says what a camera can do and notices when it stops. `FilmedPicture` (in `Render`) draws it, the one place for the preview, the editor and the export, and `BoardFinder` finds the corners with Apple's Vision, on this Mac. `SceneModel+Film` puts it with the screens, `AppModel+Film` connects it to the camera, `CameraJobs` and `CornersPanel` are what you see, and `EditorModel+Film` changes it after the take. `FilmedScreenTests` and `FilmedTakeTests` use drawn pictures. `DESK_SHOTS=<folder> swift test --filter DeskShots` draws every screen of it, with no camera and no window.
