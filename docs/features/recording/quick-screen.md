# Quick screen recording

Record a piece of your screen to send to somebody. From any app, in a few seconds, without opening OpenCam's window. To show your screen while you talk to the camera, see [Screen sharing](screen-sharing.md).

## Rules

- One menu, the same in the menu bar and on the Dock icon. Record Area, Record Window and Record Whole Screen, then the same area again, then Mic, My Face and Mac Sound. While it records, the menu has Stop and Save, Pause, the mic, Start Over and Cancel Recording instead.
- `Control+Option+R` works in any app. It does what was picked last, closes the picker if that is open, and stops and saves while it records. `Control+Option+P` pauses and goes on, and is only taken while it records. One switch in Settings turns both off.
- There is no countdown, and there are no questions. A click on a window or a screen, or Return on an area, records.
- The mic and the camera go on when the picker opens, so the first word and the first look are in it. They go off after it.
- The small windows never take the front from the app you are in, and are on every desktop.
- OpenCam's own small windows are never in the picture: the pill, your face as you see it, and the line around the area. The main window is, if it is open where you record.
- The video has the shape of what was picked, at every pixel it has, with the mouse pointer. It is 30 pictures a second, also of a screen where nothing moves. It is always HEVC, whatever the codec setting.
- An area is at least 40 by 40 points and stays on one display.
- The face is a circle. Where it is on the screen is where it is in the video, and it moves in the video when you move it. It starts at the bottom left, and after that where it was last time. On the screen it is a mirror. In the video it is the right way around.
- The camera and the mic are the ones you use in OpenCam, unless you pick others for this. What is on or off is remembered. At first the mic is on, and your face and the Mac's sound are off.
- The Mac's sound is a voice of its own, named Computer sound, so its volume can be changed later. OpenCam's own sounds are not in it.
- If the mic or the camera stops, the screen goes on, and the pill says so.
- If the window closes, the display goes, the disk has under 2 GB left or the Mac goes to sleep, it stops, and everything up to then is saved. A recording cut short by a crash is finished at the next start, like any take.
- It is saved as a normal take in the project Screen recordings. Its name is the app, the screen or Screen area, and the time.
- The video on the card is made by the same export as in the editor. It is in the project's exports too. The one you drag or copy has a name people can read.
- The card goes by itself 12 seconds after the video is ready, never while the mouse is on it.
- Cancel and Start over put what was recorded in the Trash. The card after Cancel has Put it back. After Start over, Put it back is in OpenCam's window for 15 seconds, and the recording is in the Trash after that.
- It doesn't start while a take is being recorded, on a call in the Studio, or with less than 2 GB free. While it records, Record doesn't start a take.
- After each take, in Settings, is done for these too, but not for ones you cancel.
- While one is recorded, or its video is being made, its project can't be renamed and its files can't be moved. The trash can on the card works then too: the video stops being made first.
- If macOS doesn't let OpenCam use the mic or the camera, the picker says so and has the way to the switch.
- With OpenCam in the menu bar, closing its window doesn't quit it. A take that is recording still ends with its window. Quitting saves a quick recording first.
- In the editor the pictures are called Screen and Me. The Layout row has Only the screen, Me in the corner, Side by side, Stacked and Only me. There is no Angle row.

Not in it: links to share, zooms on clicks, a drawn cursor, a countdown, iPhone screens.

## How to

1. Click OpenCam in the menu bar, or right-click it in the Dock, and choose Record Area, Record Window or Record Whole Screen. Or press `Control+Option+R` in any app.
2. The first time, macOS wants its Screen Recording switch turned on. Click Open the list, switch on OpenCam, and say yes if macOS asks to reopen it. Or click the link under it to use macOS's own picker, for one window.
3. In the row at the bottom, turn your mic, your face and Mac sound on or off. The arrow beside one picks another device.
4. Pick what to record. `1`, `2` and `3` switch between an area, a window and a whole screen.
   - Area: drag over it. Drag inside it to move it, or its edge to change its size. The arrow keys move it a little, with `Shift` more. A click on a window starts with its size. Then press `Return`, or click Record.
   - Window or whole screen: click it.
   - `Esc` takes the area away, and closes the picker when there is none.
5. Drag your face to where you want it, before or while it records.
6. Pause with `Control+Option+P` or on the pill. Start over records the same again. Cancel stops without saving.
7. Click Stop, or press `Control+Option+R`.
8. On the card, drag the picture into a message, a mail or a folder, or click Copy and paste it. Edit opens it in the Cutting room.
9. To record the same area another time, choose Record Same Area Again in the menu. It starts at once.
10. To take OpenCam out of the menu bar, or to free the keys for another app, open Settings, General.

## Not checked yet

Recording a real screen, camera, mic and the Mac's sound through macOS has not been tried on a real Mac. Nor have macOS's permission and its own picker, the keys from another app, or dragging the video into one. The tests use made-up pictures and sound: the sums for areas and displays, a still screen, pause and mute, saving as a take, the MP4, the face in it, Cancel and Put it back, and saving before quitting.

## Decisions

| Date | What was wrong or missing | What changed |
|---|---|---|
| 2026-12-26 | Sending somebody a piece of the screen needed another app, such as Screen Studio or Loom. Here it took the main window and a camera. | Quick screen recording, from the menu bar, the Dock or a key (ARI-1155). |
| 2026-12-26 | Every question or countdown makes a short recording slower to start. | No countdown and no questions. The click that picks is the click that records, and the settings are the ones from last time. |
| 2026-12-26 | Without a question, a wrong click on Cancel could lose a recording. | Cancel goes to the Trash, and the card has Put it back. The way back is quicker than a question. |
| 2026-12-26 | A file type of its own would need cutting, captions and export made twice. | It is saved as a normal take. The screen is the main picture, the face is camera 2, and the Mac's sound is another voice. |
| 2026-12-26 | The pill, the face in its window and the line around the area are over what is recorded. | They are never in the picture. The face is put in by the layout, so it can be moved or taken out later. |
| 2026-12-26 | Closing the window quit OpenCam, and the menu bar with it. | With OpenCam in the menu bar it stays open. The switch is on at first, in Settings, General. |
| 2026-12-26 | macOS's own picker also offered a whole screen, and the pill would have been in that picture. | It offers one window only. For a screen or an area the switch is needed. |
| 2026-12-26 | Should the app count how often this is used? | No. The app sends no analytics, by an earlier decision, and this adds none. |

## Code

`Sources/App/Snippet`: `SnippetModel` has the steps and the saving, `SnippetMenu` the menu and the keys, `SnippetOverlay` the picker, `SnippetViews` the row, the pill and the card, `SnippetWindows` the panels they are in, and `SnippetPlaces` the sums. `SnippetRecorder` in `Capture` writes the files. `LayoutChoices.ofScreen` has the five layouts, and `Card.circle` makes the face round. What is saved: [FORMAT.md](../../FORMAT.md#a-quick-screen-recording). `SnippetTests` has the tests.
