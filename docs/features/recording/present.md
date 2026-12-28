# Present

Show a whole monitor while you talk, without OpenCam's window on it. Your face floats on that monitor, and the take has both. To show one window or app and stay in Record, see [Screen sharing](screen-sharing.md). To send somebody a piece of your screen, see [Quick screen recording](quick-screen.md).

## Rules

- **A take is never ended, cut or lost by it.** Present and Back to OpenCam only add the monitor to the take that is going on, and take it out again. The recording goes on in the same file, without a gap.
- The Present button is beside Add screen on the bar over the picture, in Record only. With one monitor, a click starts it. With more, it shows a picture and the name of each, and one click picks. The one OpenCam's window is on comes first.
- With no take running, it starts one the normal way. A paused take stays paused.
- Everything that can be in the way is checked while OpenCam's window is still there: macOS's Screen Recording switch, a call or the Studio, a quick screen recording, recording into a take, and a take that is still being saved. One line says what it is. The window goes away only once the monitor is in the take.
- OpenCam's window is hidden, never closed. If it fills the display, it leaves that first.
- If the monitor is unplugged, or macOS stops sharing it, the camera and the mic go on, OpenCam comes back and says why.
- Your face starts at the bottom right, and after that where it was last time. Where it is on the monitor is where it is in the video, and it moves in the video when you move it. On the monitor it is a mirror. In the video it is the right way around.
- The layout is Round me in the corner, with your place in it. It is saved like any other layout, so all of it can be changed in the editor. Your camera and the monitor are each saved whole.
- In a vertical video the monitor is a narrow band, so there your face is never smaller than 30% of the width.
- `Control+Option` with a number changes the layout, as always. In a layout other than the round one, that layout says where you are in the video, and dragging your face only moves it on the monitor.
- Hide My Face is the layout Only screen. The camera is still recorded.
- Move the mouse over your face for stop and pause. Right-click it for the rest: Pause, Stop and Save, the mic, which camera it is, the size of your face, Hide My Face, another monitor and Back to OpenCam. The menu bar and the Dock have the same menu.
- A take keeps its camera, so the menu only says which one it is.
- The menu bar shows a red dot and the time, orange when paused, also if OpenCam is not in the menu bar otherwise. A left click there goes back to OpenCam. A right-click shows the menu. When you don't present, a click shows the usual menu.
- `Control+Option+R` stops and saves, and `Control+Option+P` pauses, as in a quick screen recording. With the keys turned off in Settings, they are off here too.
- Back to OpenCam leaves just you in the picture. A window that was shared before is not shared again by itself.
- Stop does what Stop always does: the take opens, or you stay in Record, as set in Settings, General.
- None of OpenCam is ever in the picture: the line around the monitor, your face as you see it, the menu or its windows.
- The small windows never take the front from the app you are in, and are on every desktop and over apps that fill the display. Clicks go through the line.
- The line is thin, soft and slow. With Reduce Motion it stands still. macOS turns its colors, OpenCam draws nothing for each frame, and nothing runs when it isn't shown.

Not in it: several monitors in one take, changing the camera in the middle of a take, the Studio and calls.

## How to

1. In Record, hover over the picture and click Present, before or during a take.
2. With more than one monitor, click the one you want.
3. The first time, macOS wants its Screen Recording switch turned on. Click Open the list, switch on OpenCam, and click Present again.
4. Drag your face to where you want it in the video. For another size, right-click it and choose Face Size.
5. Pause with `Control+Option+P`, or with the button on your face.
6. To go on without the monitor, click OpenCam in the menu bar. The take goes on in Record.
7. To end the take, right-click your face and choose Stop and Save, or press `Control+Option+R`.
8. To change where you and the monitor are, open the take and use the Screen row. See [Screen sharing](screen-sharing.md).

The size of your face and where it was are remembered. The keys and the menu bar are in Settings, General.

## Not checked yet

All of it is tested with a made-up camera and made-up monitors, and the pictures were drawn in memory. On a real Mac, still to try: that the recorded monitor has none of OpenCam in it, the window going away and coming back, also from full screen, your face over an app that fills the display, dragging it, unplugging a monitor, and what the line costs.

## Decisions

| Date | What was wrong or missing | What changed |
|---|---|---|
| 2026-12-27 | To show a whole monitor you had to share it with Add screen, and OpenCam's own window was in the picture. | Present (ARI-1243). The window goes away, and all of OpenCam is left out of the picture. |
| 2026-12-27 | A recording of its own for this would be a second kind of take. | It is the take that is going on, with the monitor as its screen and a layout that was already there. Nothing new is saved. |
| 2026-12-27 | Hiding the window first and then finding out that macOS says no would leave the person with nothing. | The monitor is in the take before the window goes away. |
| 2026-12-27 | With the window gone, it is easy to forget what is recorded. | A soft moving line around that monitor, and the time in the menu bar. |
| 2026-12-27 | Quick screen recording had the round face, the small windows, the menu bar and the keys already. | Both use the same ones. |
| 2026-12-27 | Should another camera be possible from the menu? | No. A take has one camera from start to end. The menu says which one it is. |
| 2026-12-27 | Should Back share the window again that was shared before Present? | No. It would show something nobody asked for at that moment. Add screen is one click. |

## Code

`Sources/App/Present`: `PresentModel` has the steps, what can be in the way, and the sums for the place of your face (`PresentPlaces`). It owns no recording: `AppModel` has the take and `SceneModel` the screen and the layout. `PresentWindows` has the two small windows and hides the big one, `PresentRim` the line, `PresentMenu` the menu, and `PresentButton` the button and the list of monitors. `monitors` is a list with one in it, so there can be more later. From `Sources/App/Snippet` it uses `SnippetPanel`, `SnippetFaceView`, `SnippetMenu`, `SnippetPlaces`, the stop and pause buttons, and the card about macOS's switch. In `Capture`, `ScreenCapture.share` takes a monitor without the picker, and `CaptureEngine.faceDisplay` shows the camera a second time.
