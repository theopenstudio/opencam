# Present

Show a whole monitor, or several, while you talk, without OpenCam's window on them. Your face floats on a monitor, and the take has both. To show one window or app and stay in Record, see [Screen sharing](screen-sharing.md). To send somebody a piece of your screen, see [Quick screen recording](quick-screen.md).

## Rules

- **A take is never ended, cut or lost by it.** Present and Back to OpenCam only add the monitors to the take that is going on, and take them out again. The recording goes on in the same file, without a gap.
- The Present button is beside Add screen on the bar over the picture, in Record only. With one monitor, a click starts it. With more, it asks **Which monitors do you present?** with a picture and the name of each. Tick one or more, or click All monitors, then Present. Return does the same. Your ticks are remembered. The first time, the monitor OpenCam's window is on is ticked, and it comes first.
- With two or more monitors connected, a right-click on the button, the menu bar icon or the Dock icon also starts on one of them or on all, without the list.
- With no take running, it starts one the normal way. A paused take stays paused.
- Everything that can be in the way is checked while OpenCam's window is still there: macOS's Screen Recording switch, a call or the Studio, a quick screen recording, recording into a take, and a take that is still being saved. One line says what it is. The window goes away only once the monitors are in the take. If one of the monitors you chose can't be recorded, presenting doesn't start, and OpenCam says which one and why.
- OpenCam's window is hidden, never closed. If it fills the display, it leaves that first.
- If one of several monitors is unplugged, or macOS stops sharing it, the take goes on with the others and OpenCam says so: "<name> was unplugged. Your take goes on without it." One that is plugged in again is not added again by itself.
- If the only monitor left goes, the camera and the mic go on, OpenCam comes back and says why.
- Your face starts at the bottom right of a monitor, and after that where it was last time. Where it is on the monitor is where it is in the video, and it moves in the video when you move it. On the monitor it is a mirror. In the video it is the right way around.
- With one monitor the layout is Round me in the corner, with your place in it. It is saved like any other layout, so all of it can be changed in the editor. Your camera and each monitor are saved whole, each in a file of its own. What the video shows is only the layout.
- With several, **Show** says how they share the video. It is picked in the list once two are ticked, and remembered:
  - **Follow my mouse** (the usual one): one monitor fills the video. It goes to another monitor after the mouse stayed there about a second, so passing over one changes nothing.
  - **Side by side**: all of them, the same size.
  - **Staggered**: the mouse's monitor big, the others smaller over its corner.
- While you record, change it under Show in the menu on your face, the menu bar or the Dock.
- Your face floats on the monitor the mouse is on, and moves over with it. Drag it to another monitor and that one is the main one, until the mouse stays somewhere else.
- In a vertical video the monitor is a narrow band, so there your face is never smaller than 30% of the width.
- `Control+Option` with a number changes the layout, as always. In a layout where your face isn't over a monitor, such as Side by side or Screen beside me, the layout says where you are in the video, and dragging your face only moves it on the monitor.
- Hide My Face is the layout Only screen. With several monitors shown side by side or staggered, they stay as they are, without you. The camera is still recorded.
- Move the mouse over your face for stop and pause. Right-click it for the rest: Pause, Stop and Save, the mic, which camera it is, the size of your face, Hide My Face, Back to OpenCam, and either Monitor (go over to another one, while one is recorded) or Show (while several are). The menu bar and the Dock have the same menu.
- A take keeps its camera, so the menu only says which one it is.
- The menu bar shows a red dot and the time, orange when paused, also if OpenCam is not in the menu bar otherwise. A left click there goes back to OpenCam. A right-click shows the menu. When you don't present, a click shows the usual menu.
- `Control+Option+R` stops and saves, and `Control+Option+P` pauses, as in a quick screen recording. With the keys turned off in Settings, they are off here too.
- Back to OpenCam leaves just you in the picture. A window that was shared before is not shared again by itself.
- Stop does what Stop always does: the take opens, or you stay in Record, as set in Settings, General.
- None of OpenCam is ever in the picture: the lines around the monitors, your face as you see it, the menu or its windows.
- The small windows never take the front from the app you are in, and are on every desktop and over apps that fill the display. Clicks go through the lines.
- There is one line around each monitor that is recorded. It is thin, soft and slow. With Reduce Motion it stands still. macOS turns its colors, OpenCam draws nothing for each frame, and nothing runs when it isn't shown.

Not in it: several monitors in the Studio, a call or a quick screen recording, adding a monitor to several while you record, and changing the camera in the middle of a take.

## How to

1. In Record, hover over the picture and click Present, before or during a take.
2. With more than one monitor, tick the ones you want, or click All monitors. With two or more, pick Show: Follow my mouse, Side by side or Staggered. Click Present, or press Return.
3. The first time, macOS wants its Screen Recording switch turned on. Click Open the list, switch on OpenCam, and click Present again.
4. Drag your face to where you want it in the video. For another size, right-click it and choose Face Size.
5. Pause with `Control+Option+P`, or with the button on your face.
6. To go on without the monitors, click OpenCam in the menu bar. The take goes on in Record.
7. To end the take, right-click your face and choose Stop and Save, or press `Control+Option+R`.
8. To change where you and the monitors are, open the take and use the Screen row. See [Screen sharing](screen-sharing.md).
9. With several monitors, the layout menus there also have **Monitors, Whole Take** and **Main Monitor, This Part**. See [Rearrange the editor](../editing/layout.md#several-monitors).

The size of your face and where it was are remembered. The keys and the menu bar are in Settings, General.

## Not checked yet

All of it is tested with a made-up camera and made-up monitors, and the pictures were drawn in memory. **Two real monitors with a real camera have not been tried yet.** On a real Mac, still to try: that the recorded monitors have none of OpenCam in them, the window going away and coming back, also from full screen, your face over an app that fills the display, dragging it, also to another monitor, the video following the mouse, unplugging a monitor, and what the lines and several recordings at once cost.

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
| 2026-12-28 | Only one monitor could be in a take. | Several at once (ARI-1244), ticked in the list. Each is saved whole in its own file, so which one shows is only a layout and can be changed later. |
| 2026-12-28 | With several monitors, which one should the video show? | Three ways, switched while recording or later. Follow my mouse is the usual one. |
| 2026-12-28 | A mouse that only passes over a monitor would make the video jump. | It goes over after the mouse stayed about a second. |
| 2026-12-28 | One of several monitors can be unplugged in the middle. | The take goes on with the others and says so. One that comes back is not added by itself. |
| 2026-12-28 | Starting with fewer monitors than were ticked would be a surprise found only later. | If one can't be recorded at the start, presenting doesn't start and says why. |

## Code

`Sources/App/Present`: `PresentModel` has the steps, what can be in the way, following the mouse, and the sums for the place of your face (`PresentPlaces`). It owns no recording: `AppModel` has the take and `SceneModel` the screens and the layout, with one `ScreenCapture` for each monitor. `PresentWindows` has the face and a line for each monitor, and hides the big window, `PresentRim` draws a line, `PresentMenu` is the menu, and `PresentButton` the button and the list of monitors. The ways and the places of several monitors are in `Sources/Document/Monitors.swift`. From `Sources/App/Snippet` it uses `SnippetPanel`, `SnippetFaceView`, `SnippetMenu`, `SnippetPlaces`, the stop and pause buttons, and the card about macOS's switch. In `Capture`, `ScreenCapture.share` takes a monitor without the picker, and `CaptureEngine.faceDisplay` shows the camera a second time. Tests: `PresentMonitorsTests`, `MonitorTakeTests` and `EditorMonitorsTests`.
