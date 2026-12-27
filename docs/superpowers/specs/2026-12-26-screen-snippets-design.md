# Quick screen recording

26 Dec 2026. Issue ARI-1155.

**Why.** Recording a piece of the screen to send to somebody should take a few seconds, from any app, without opening OpenCam's window. OpenCam then replaces Screen Studio and Loom for that.

**What.** One menu, in the menu bar and on the Dock icon. Pick an area, a window or a whole screen. A small pill shows what is recorded and for how long: stop, pause, mic, start over, cancel. Your face (a round picture you can drag), your mic and the Mac's sound are each on or off. After Stop a card has the finished video to drag, copy, edit, show in Finder or throw away.

**Not in this version.** Links to share, zooms on clicks, a drawn cursor, countdown, iPhone screens.

**Approaches.**
1. Reuse the Record room's engine with the screen in place of the camera. Rejected: it needs a camera and the main window, and starting is slow.
2. A separate file type for snippets. Rejected: cutting, captions and export would have to be made twice.
3. Chosen: a recorder of its own that saves a normal take. The screen is the take's main picture, the face is camera 2, the Mac's sound is another voice. Everything the Cutting room does works on it.

**Rules.**
- No questions. Cancel and Start over go to the Trash, with a way back.
- Our own small windows are never in the picture.
- The face is in the video where it was on the screen, and moves when it is moved.
- A screen where nothing moves is still recorded at 30 pictures a second.
- A recording that is cut short is found and saved at the next start, like any take.
- With OpenCam in the menu bar, closing its window doesn't quit it.
