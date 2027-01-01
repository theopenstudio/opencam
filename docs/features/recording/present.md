# Presenter mode

Show a whole monitor, or several, while you talk, without OpenCam's window on them. Your face floats on a monitor, and a take has both. It is one button, **Presenter mode**, on or off at any time, and it records nothing by itself. In a room, people join by a link: see [Stream](stream.md). To draw on the monitor as you talk, see [The pen](pen.md). To show one window or app and keep OpenCam's window, see [Screen sharing](screen-sharing.md). To send somebody a piece of your screen, see [Quick screen recording](quick-screen.md).

## How to arrange the sidebar

Use the sidebar icon to collapse the sources. Click the remaining arrow to reveal them. With guests, choose Show and stack all faces to restore a neat column and reveal hidden guests. The sidebar stays anchored except when it must avoid a control or a face.

## Rules

- **Turning it on never records.** A take starts only with Record: on the pill, with `Control+Option+R`, with Start Recording in the menu, or one that was running already. Turned off with nothing recorded, there is no take and no file.
- **A take is never ended, cut or lost by it.** Turning presenter mode on and off only adds the monitors to the take that is going on, and takes them out again. The recording goes on in the same files, without a gap, however often it is switched.
- **The take knows when it was on.** Each change of view made while it is on is marked, and the editor shows where ([FORMAT.md](../../FORMAT.md)).
- **One button, green.** It is at the far right of the Studio's bar, past Full screen, before a take, during one and in a room. In a tight row the others lose their words first. It is solid while on, and says Starting while the monitors come. Before a take, the line under it says **Your screen, with your face on it**. What works only during a take (Pause, Scrap, Cut in, Cut out, Star, Undo) is not there before one. The bar is as high as during a take, so the picture doesn't jump when recording starts.
- **One key.** `Control+Option+F` turns it on and off, from any app. It is changed in Settings, General, with the keys for record and pause, and is off when those are.
- Choose screens each time. The last connected monitors are ticked for convenience.
- With two or more monitors connected, a right-click on the button has **Choose Monitors**, each monitor by itself, all of them, and how they show. So has a right-click on the menu bar icon or the Dock icon.
- With no take running, the monitors are shared, the window goes away, and nothing is recorded. The camera comes on for your face. People in a room see the monitor at once. A paused take stays paused.
- **Record** on the pill starts a take the normal way, in presenter mode from its first moment. It says Starting until the take runs. If it can't start, presenter mode stays on and the reason is said at the pill.
- Everything that can be in the way is checked while OpenCam's window is still there: macOS's Screen Recording switch, a quick screen recording, recording into a take, and a take that is still being saved. One line says what it is. If one of the monitors you chose can't be recorded, presenter mode doesn't start, and OpenCam says which one and why.
- **The window goes away at once.** As soon as the monitors are shared, OpenCam's window is gone and the lines and the pill are there, also while a camera still warms up.
- **No camera is needed.** With none connected, a take in presenter mode records your screen and your voice, and says so once. No face floats, and what is about your face isn't offered. A normal Record with no camera still says that none is connected.
- OpenCam's window is hidden, never closed. If it fills the display, it leaves that first.
- If one of several monitors is unplugged, or macOS stops sharing it, the take goes on with the others and OpenCam says so: "<name> was unplugged. Your take goes on without it." With no take it says that presenter mode goes on without it. One that is plugged in again is not added again by itself.
- If the only monitor left goes, the camera and the mic of a take go on, OpenCam comes back and says why. With no take, presenter mode is off.
- Your face starts at the bottom right of a monitor, and after that where it was last time. Where it is on the monitor is where it is in the video, and it moves in the video when you move it. On the monitor it is a mirror. In the video it is the right way around.
- **Little Ball**, with a right-click on a face, makes it a small circle that goes anywhere on the monitor, whatever the shape of the others. See [Move, shrink and hide people](stream.md#move-shrink-and-hide-people).
- **Face Shape**, with a right-click on your face, under the arrow on the pill, and in the menu bar and the Dock, is Circle, Square or Wide, for everybody at once. It is there while faces float over a screen. All three are as high as each other, so your face never gets smaller. It keeps its middle and moves only as far as it must to stay on the monitor and off another face. The video changes at that moment, and on the monitor a face has the shape it has in the video. It is remembered for the next take.
- With one monitor the layout is Round me in the corner, with your place in it. It is saved like any other layout, so all of it can be changed in the editor. Your camera and each monitor are saved whole, each in a file of its own. What the video shows is only the layout.
- With several, **Show** says how they share the video. It is picked in the list once two are ticked, and remembered:
  - **Follow my mouse** (the usual one): one monitor fills the video. It goes to another monitor after the mouse stayed there about a second, so passing over one changes nothing.
  - **Side by side**: all of them, the same size.
  - **Staggered**: the mouse's monitor big, the others smaller over its corner.
- While you record, change it under the arrow on the pill by your face, or under Show in the menu bar or the Dock.
- Your face floats on the monitor the mouse is on, and moves over with it. Drag it to another monitor and that one is the main one, until the mouse stays somewhere else.
- In a vertical video the monitor is a narrow band, so there your face is never smaller than 30% of the width.
- `Control+Option` with a number changes the layout, as always. In a layout where your face isn't over a monitor, such as Side by side or Screen beside me, the layout says where you are in the video, and dragging your face only moves it on the monitor.
- Hide My Face is the layout Only screen. With several monitors shown side by side or staggered, they stay as they are, without you. The camera is still recorded.
- Drag the pill by its camera or clock. End Session asks for confirmation. Back to Studio leaves a running or paused recording alone. The chevron opens more controls. Cancel Recording is in the menu bar.
- **Presenter mode is another way to look at the same recording.** Turned on or off, a recording that runs goes on, and a paused one stays paused.
- A question about the recording shows at the pill, with Keep Recording first. The recording goes on while it asks.
- A take keeps its camera, so the menu only says which one it is.
- The menu bar shows the presenter symbol: green with **Presenting**, orange with **Not recording** while a guest is there and nothing records, red with the time while you record, orange with **Paused** and the time while paused, also if OpenCam is not in the menu bar otherwise. A quick screen recording waits until presenter mode is off. A left click there turns presenter mode off. A right-click shows the menu, which has **Turn Off Presenter Mode**. With presenter mode off, a click shows the usual menu.
- `Control+Option+R` starts a take. In a room it then pauses and continues it, and never ends it. Alone it asks before it stops, and the same key again is yes. `Control+Option+P` pauses and `Control+Option+M` sets a marker. With the keys turned off in Settings, they are off here too.
- **Off gives back what was there.** A running take goes on, OpenCam's window is back, and the layout is the one from before. A screen or window shared with Add screen before is shared and shown again, without asking you to pick it. If it is gone by then, OpenCam says so and the take goes on without it. Screens added beside the first one were recorded all along, only not shown.
- **When a take ends, alone:** as Stop always does, the window comes back and the take opens, or you stay in Record, as set in Settings, General. **In a room,** presenter mode stays on, the people are still there, and the pill says Presenting again, with Saved or The recording is in the Trash for a moment. Record says Saving until the last take is saved. If a take ends because of a problem, presenter mode is off and the reason shows.
- Leaving or closing the room, or its call ending, turns it off when nothing is recorded.
- Turned off while a recording is starting, the recording starts all the same, in the Studio. Only with no camera is the start taken back, as there would be nothing to film.
- **Hide from Screen**, under the arrow on the pill, and in the menu bar and the Dock, keeps [apps and windows](hide-from-screen.md) out of the picture.
- None of OpenCam is in the picture but what you draw with [the pen](pen.md): not the lines around the monitors, your face as you see it, the menu, the chat or its windows.
- The small windows never take the front from the app you are in, and are on every desktop and over apps that fill the display. Clicks go through the lines.
- There is one line around each monitor that is recorded. It is thin, soft and slow. With Reduce Motion it stands still. macOS turns its colors, OpenCam draws nothing for each frame, and nothing runs when it isn't shown.

Not in it: several monitors in a quick screen recording, adding a monitor to several while you record, and changing the camera in the middle of a take.

## How to

Click **End Session**, then **End and Save** in the same pill. **Keep Recording** or **Stay Paused** returns to the take.

Check the glowing edge around a shared display. Click a thumbnail to feature a face, desk or screen. A new share comes forward automatically unless you pin a view. Choose Follow me to follow shared displays. On macOS 15.2 or later, click a shared window or app to feature that source. Pin a camera or screen to stay on it. Expand the stack or choose Active speaker and screen. Check Recording for each local source. A paused or waiting input is not writing new frames. Show all restores the group.

Use **Add screen** in Studio or **Share screen** in a room to pick one source. Click **Presenter mode**, or press `Control+Option+F`, then click **Use selected** with the sources you want to keep. The current recording or room continues.

1. Choose a shared display, window, app or area before turning on Presenter mode.
2. To add another source, open the pill’s arrow and click **Add screen**. Click the x on a source in the thumbnail rail to stop sharing it.
3. To pick a window directly on the desktop or capture a display area, allow OpenCam to record the screen in macOS settings.
4. To record, click **Record** on the pill by your face, or press `Control+Option+R`.
5. Drag your face to where you want it in the video. For another size, right-click it and choose Face Size. For a square or a wide face, choose Face Shape.
6. Pause and continue with the button on the pill by your face, or with `Control+Option+P`. The bookmark beside it, or `Control+Option+M`, sets a marker.
7. To turn it off, and go on with a running take, click Back to Studio, press `Control+Option+F`, or click OpenCam in the menu bar.
8. Click End Session and confirm End and Save. To cancel a recording use the menu bar.
9. To change where you and the monitors are, open the take and use the View row, or the row of each screen under it. See [Rearrange the editor](../editing/layout.md#the-view-row).
10. With several monitors, the layout menus there also have **Monitors, Whole Take** and **Main Monitor, This Part**. See [Rearrange the editor](../editing/layout.md#several-monitors).

The size of your face and where it was are remembered. The keys and the menu bar are in Settings, General.

## Not checked yet

Presenter mode is tested with a made-up camera and made-up monitors, and the pictures were drawn in memory. **Two real monitors with a real camera have not been tried yet.** On a real Mac, still to try: that the recorded monitors have none of OpenCam in them, the window going away and coming back, also from full screen, `Control+Option+F` from another app, a window picked in macOS's picker coming back after presenter mode, your face over an app that fills the display, dragging it, also to another monitor, the video following the mouse, unplugging a monitor, and what the lines and several recordings at once cost.

## Decisions

- 1.161. Give the sources an explicit hide and reveal control and offer face stacking beside Follow me.

- 2027-01-01. Use the Studio picker from the floating controls so a presenter can add a window, app or selected display.

- 2026-12-31. The pill itself asks for confirmation so the answers stay next to the timer.

- 2026-12-31. Separate preview focus from recording status. Use successful file writes for local badges and include displays that came from Studio in the illuminated borders.

| Date | What was wrong or missing | What changed |
|---|---|---|
| 2026-12-30 | The screen picker could open before Studio hid and face controls assumed a monitor was shared. | Open the picker after hiding Studio. Keep the same captures and use Studio face controls even without a shared screen. |
| 2026-12-30 | Presenter used to share a display automatically. | Choose New session or an active room. A running or paused take keeps its session. Use Just me to stop all screen shares, or tick current sources to keep. Add screen lets you share more. |
| 2026-12-29 | "Presenter mode is just an automatic mode to go full screen." The pill had other buttons than the Studio, and Stop and the trash ended a call's recording with one click. | The same buttons in the same order. In a room End asks, and Cancel is in the menus. Cancel asks everywhere now, which replaces "it doesn't ask first" of 2026-12-28. |
| 2026-12-29 | "They can become little balls." Your face had three sizes, all of them large on a full screen | Little Ball in its menu, under half the size, and it can go into any corner. See [the other decisions](stream.md#decisions) |
| 2026-12-29 | "It shouldn't stop the recording if I go from presenter mode to regular mode." A call of 16 minutes was not recorded: the pill said only Presenting. No path was found that stops a running take, but Record pressed just before presenter mode was turned off was lost. | That recording starts now. With a guest there and nothing recording it says Not recording, and a recording starts by itself: see [Recording with a guest](podcast.md#recording-with-a-guest). |
| 2026-12-29 | "When I'm in presenter mode, it doesn't necessarily have to be recording. I could enter presenter mode and escape presenter mode, and there should be a little tab when I'm in it that can identify that I am inside of it. And maybe the camera button for OpenCam could turn into a presenter when I'm in that position." A click on Presenter mode started a take. | Turning it on records nothing. Record is on the pill, the menu bar says Presenting with the presenter symbol, and in a room it stays on after a take (ARI-1363). This replaces starting a take with it. |
| 2026-12-29 | "The presenter mode button should be more easily seen... put it in the far right, make it a green color, beyond Full screen." | Green, at the far right of the bar, one button during a take (ARI-1363). |
| 2026-12-29 | "I clicked Presenter Mode, and it keeps OpenCam, the app, open." With no camera connected the take waited eight seconds for one, and then everything went back. | Presenter mode works without a camera: your screen and your voice are recorded, and OpenCam says so once (ARI-1345). |
| 2026-12-29 | The window stayed until the take was running, so a click seemed to do nothing. | It goes away as soon as the monitors are shared, and comes back with the reason if the take can't start (ARI-1345). This replaces "the monitor is in the take before the window goes away": macOS has already said yes by then. |
| 2026-12-28 | "You can enter presenter mode, it should be a very clear button, toggled on and off, and the recording itself recognizes that." Present and Back to OpenCam read as two different things. | One button, Presenter mode, filled while on, the same one on the pill, and `Control+Option+F` from any app. The take marks where it was on (ARI-1290). |
| 2026-12-28 | Asking for the monitors every time made turning it on slow. | The same ones as last time, at once. A right-click picks others, and it asks when one of them is gone (ARI-1290). |
| 2026-12-28 | Turning it off left only you: a shared window was lost. | Off gives back what was there, with the screen or window shared again (ARI-1290). This replaces the answer of 2026-12-27: it was asked for. |
| 2026-12-28 | Stop and pause showed only under the mouse, and the rest was one long menu on the face. | A pill by the face, always there and small, with the rest behind its arrow. The menu on the face has only what changes the face, and Cancel (ARI-1302). |
| 2026-12-28 | "I just need a way to cancel." While presenting there was only Stop and Save, so a try that went wrong was always saved. | Cancel Recording in the face's menu and the menu bar, and a trash button beside Stop in the panel (ARI-1301). The same Cancel as in Record: to the Trash, with Put it back. It doesn't ask first, as nothing is lost. |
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
| 2026-12-28 | "Make the UI more understandable for how to record and how to enter presenter mode, maybe it should be in record." Present was a small button that showed only under the mouse. | Three big buttons in Record when nothing records: Record, Present and Stream, each with a line that says what it is. The small Present button shows only during a take. |
| 2026-12-28 | Before a take, six buttons of the bar did nothing. | They show only during a take. The bar keeps its height, so the picture doesn't jump. |
| 2026-12-28 | Could the list of monitors open twice with four buttons for it? | It opens on the one that was pressed, and only there. |
| 2026-12-28 | Presenting showed every app on the monitor. | **Hide from Screen** in the menu, with the [same list](hide-from-screen.md) as everywhere (ARI-1287). |
| 2026-12-28 | A circle was the only way a face could float over the screen. | Face Shape: Circle, Square or Wide, the same for everybody, changed at any time, and kept as part of the layout (ARI-1283). |
| 2026-12-28 | To point at something you could only move the mouse over it. | [The pen](pen.md): draw on the monitor, with `Control+Option+D` or the pen on the pill. It is the one window of OpenCam that is in the picture. |
| 2026-12-29 | A second camera can film your desk while you present. | Your monitor is what shows, and the desk is recorded beside it, so it can be shown later. See [Desk and whiteboard](desk.md). |

## Code

`Sources/App/Present`: `PresentModel` has the steps, what can be in the way, following the mouse, and the sums for the place of your face (`PresentPlaces`). It owns no recording: `AppModel` has the take and `SceneModel` the screens and the layout, with one `ScreenCapture` for each monitor. `PresentWindows` has the face and a line for each monitor, and hides the big window, `PresentRim` draws a line, `PresentMenu` is the menu, `PresentPill` and `PresentDrop` are the pill and what opens from it, and `PresentButton` the Presenter mode button in its sizes and the list of monitors. `NotRecording` starts the recording when a guest comes in, and says when nothing records. The bar is `ControlBar` in `Sources/App/UI/ContentView.swift`, and `StreamFlow` opens a room. The ways and the places of several monitors are in `Sources/Document/Monitors.swift`. From `Sources/App/Snippet` it uses `SnippetPanel`, `SnippetFaceView`, `SnippetMenu`, `SnippetPlaces`, and the card about macOS's switch. In `Capture`, `ScreenCapture.share` takes a monitor without the picker, and `CaptureEngine.faceDisplay` shows the camera a second time. Tests: `StreamStartTests`, `PresentMonitorsTests`, `MonitorTakeTests`, `EditorMonitorsTests`, `PresenterModeTests`, `PresenterIdleTests` and `NotRecordingTests`.
