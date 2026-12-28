# Start a stream from Home, invite right away, and a stream panel (ARI-1283)

Asked by the owner on 2026-12-28, sketched the same day, and approved on the decision board: build it as sketched. Record and Studio as one room comes later (ARI-1290) and is not part of this.

## What people see

### Home

- Above the picture, outside it and always there, one row. Left: **Camera**, **Mic**, **Add screen**. Right: **Record** (red) and **Start stream** (white). Small, one line, nothing to hover for.
- Camera and Mic are menus with the same choices as today, and show the name of what is picked when there is room. Add screen is today's Add screen; with a screen there it is the Screen menu, with a small x to take it out.
- **Record** goes to Record and starts the take, in one click. Not a page where you click Record again.
- **Start stream** opens the invite.
- What the row has leaves the bar that comes up under the mouse on Home: camera, mic, Record and the screen. What is left there (picture settings, turning the camera off, the frame's shape) stays.
- In a small window the names go first, then the row wraps. Record and Start stream keep their words.

### The invite

- A dark card in the middle of the window: **Invite people**, "They open the link in a browser. You let each one in."
- The link with **Copy link** (it says Copied for a moment), and an email field with **Email it**. Several addresses, with a comma or a space between them. It opens a ready mail in the person's own mail app, and they send it. An address that isn't one is said under the field. OpenCam sends nothing itself and keeps no list.
- With more than one monitor: which ones, with their pictures, ticked as last time. A whole monitor added on Home is ticked.
- **Cancel** and **Start streaming**. Nothing is recorded, no call is open and nobody can come in before Start streaming. Return starts, Esc cancels.
- Start streaming doesn't touch the clipboard: the link was copied, or something else is there by now. If the link was neither copied nor mailed, it is copied then, as Stream did before.
- When guest calls are off or not set up, the card says what is missing with the button to that place in Settings, as today, and no link.
- The Stream button in Record opens the same card. In the middle of a take the list of monitors with **Just me** and **People can join** stays as it is.

### The stream panel

- One dark see-through strip along the side of the monitor your face is on, as high as the monitor. Black glass: solid enough to read white words over a white page, and every edge that isn't the monitor's own fades out. No frame, no title bar.
- From the top: a red dot and the time, and **Hide**. **Pause** and **Stop**. **People**: you, everybody who is in, and whoever waits, with their picture, **Let in** and **Not now**. **Invite**: Copy link, Email it. **Faces**: Circle, Square, Wide. **Screens**: each monitor that is connected, on or off.
- It comes up by itself in a stream. Presenting alone, it is in the menu: Show Panel. Hidden, there is a small pill with the dot and the time in the corner, and a click brings it back. Hidden is remembered for this stream only.
- It is on the right. Your face and your guests' never move because of it: where they are is where they are in the video. They lie over the panel's empty part. If one lies over its buttons, the panel is at the left side instead. That is decided when a drag ends, not during it.
- While the panel is up, somebody at the door shows in it and not on a card of their own. Hidden, the card near your face comes up as today, and the pill has the number of people waiting.
- It is never in the video or in what guests see, never takes the front from the app you are in, and is on every desktop. The email field takes keys only while you type in it, as the chat's Message does.
- Screens: a click adds that monitor to the take or takes it out, in the same file. The last one can't be turned off. One that can't be recorded is said there, and the take goes on.
- Email from the panel opens the mail app on the screen that is being recorded. The tooltip says so.

### The shape of the faces

- **Circle**, **Square** or **Wide** (16 to 9), for everybody at once, changed at any time. The video changes at that moment. Same height, so a face never gets smaller. The middle stays where it is, and moves only as far as it must to stay on the monitor and off another face.
- On the monitor a face has the shape it has in the video.
- It counts wherever faces float over a screen: Round me in the corner, several monitors side by side, and staggered. In the other layouts it changes nothing, and the choice isn't offered.
- Remembered for the next take. In the editor it can be changed for each part of the layout, with Faces in the layout's menus. One undo step.
- Saved as `faces` in the layout: `square` or `wide`. Missing: circles, so older takes look as they did. Older versions ignore it and show circles.

### Tooltips that show it

- Resting the mouse on Camera, Mic, Add screen, Record or Start stream (Home), and on Record, Present or Stream (Record), shows a small dark card: a little moving picture of what will happen, the name, and one line. About half a second after the mouse stops, and away the moment it leaves, on a click or a key.
- The pictures are drawn by the app, not video files: they are sharp, small and in the app's own look. Start stream: OpenCam's window goes away, your face stays, "Link copied", and a second face joins.
- With Reduce Motion it is one still picture. Nothing runs while no card is shown. It takes no clicks and never the front. VoiceOver reads the words the button has today. The ? key works as before.

## Rules

- A take is never ended, cut or lost by any of this.
- Every camera, every guest, every mic and every monitor is recorded whole in a file of its own, as today. The shape is only a layout, so it can be changed later.
- No email address, name or link goes anywhere but the person's own mail app.
- No test shows a window or makes a sound. `SnippetWindows.isOff` is true in tests, and pictures are drawn in memory.

## Not in it

Record and Studio as one room. Mail sent by OpenCam. Two mice (ARI-1281). A different shape for each person.

## Parts

| Part | Where |
|---|---|
| The shape: places, drawing, the monitor's faces, the editor, the saved form | `Sources/Document`, `Sources/App/Screen`, `Present`, `Editor` |
| Home's row, the invite, the moving tooltips | `Sources/App/Content`, `Present/StreamInvite.swift`, `UI/HowToShow.swift` |
| The panel | `Present/PresentPanel.swift` and `PresentWindows` |
