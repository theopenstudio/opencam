# One Studio, with rooms under it

Version 1.132. Asked by Ariel on 28 Dec 2026 after the first real stream. Linear: ARI-1290 and its sub-issues.

> "Honestly no, we should just have the studio. One recording studio." "Under the studio you could have rooms." "If I leave the room, it should still be an active room, but if I choose to close the room, it should be obvious." "You can enter presenter mode, it should be a very clear button, toggled on and off, and the recording itself recognizes that." "In presenter mode, a pen, draw on the screen, right above my head, toggle on, toggle off, with a shortcut."

## The words

Use these everywhere people can read, and no others.

| Word | Means |
|---|---|
| **Studio** | The one place to record. Alone, or with people. There is no "Record" page and no "Lobby" any more. |
| **Room** | People in the Studio. It has a name, one link, a list of people and everything recorded in it. **Active** or **Closed**. |
| **Presenter mode** | A whole monitor is in the picture, OpenCam's window is away, your face floats there. On or off, at any time. |
| **Pen** | Draw on the screen in presenter mode. |
| **View** | What the video shows at a moment: Recorder view, Presenter view and so on. |

"Stream", "Start stream" and "Present" go away as names of buttons. In the code the old type names stay, unless a file is rewritten anyway.

## What somebody sees

**Home.** Three ways, in this order: **Record now** (red, starts at once, as today), **Enter studio** and **Open a room**.

**Sidebar.** One row, **Studio**. With active rooms it has their number and an arrow, and the rooms are under it: a green dot for the one you are in, its name, and in amber how many wait. A click goes in. A right-click has Go in, Copy link, Invite by email, Rename, Close room, Delete. With no active room: only Studio, no number, no arrow. In the narrow sidebar the count is in the name that shows under the mouse, and a click on Studio goes to the Studio.

**Studio, alone.** Today's Record page. Its bar before a take: **Record**, **Presenter mode**, **Add screen** with a plus, **Open a room**, then Mute, Script and Full screen. During a take, Presenter mode and Add screen stay there. Everything somebody needs to record only themselves is as it was: open, press Record.

**Add screen (+).** One click, pick a window, an app or a monitor, and it is in the picture. Again for the next one. Each has its own small x. Every screen, like every camera, mic and guest, is a file of its own, in every kind of session, always. In a take and before one.

**Open a room.** One card: the name (Room 1 is filled in), the link with Copy link, a line for emails, **Open room**. Rooms from before are in it too: active ones to go into, closed ones with **Open again**. No monitors in this card: that is presenter mode's.

**In a room.** The top bar says the room's name and that it is active, with two clear buttons with words: **Leave** and **Close room**. Leave asks once: **Leave, keep it active** (the default), **Leave and close it**, **Stay**. A take that runs is stopped and saved first, and the question says so. Closing says what it does: the link stops, nobody can come in, everything recorded stays. Back out you are in the Studio, alone.

**The people of a room.** Side panel, People: who is in, who waits, and **Can come in**: everybody on the room's list with name, email and whether they were invited, are in now, or were here. A person can be taken off, and an email can be added there, which invites them.

**Your email.** Settings, Calls, starts with You: name and email. Inviting by email needs your own address first; the card asks for it right there, once. Copying a link doesn't need it.

**Presenter mode.** One button with those words in the Studio's bar, filled while on, and the same button on the pill to turn it off. `Control+Option+F` does the same from any app. With no take it starts one and says so on the button's line. Turned off, you are back in the Studio as it was before, the take goes on, and screens you had added are there again. On again: the same monitors, without asking, and a right-click to choose others.

**Pen.** A pen on the pill in presenter mode, with its key: `Control+Option+D`. On: drag to draw, on the monitor and in the video. Four colors, a thin and a thick line, undo the last stroke, clear all, and off. Esc turns it off. Off: clicks go to the apps again, and what was drawn stays until Clear or presenter mode ends. Guests see it.

**The View row in the editor.** The timeline's Layout row is called **View**. A bar says its view: Recorder view, Presenter view, Only the screen, Side by side. Where presenter mode was on, it is marked. A click on a bar offers the set views, for that bar or the whole take. All parts are separate files, so any of it can be changed later.

**First time.** The Studio shows itself around once: record, add a screen, presenter mode, the pen, open a room, leave and close. The same tour can be opened from the How to card.

## Who may come in

- Somebody with the room's link says their name and email on the page, and waits. You let them in. From then on **that browser** comes and goes freely while you are in the room, until you take them off the list or close the room.
- An invite by email has a code of its own. The first browser that opens it is that person, and comes in without asking. A second browser with the same code waits at the door, as anybody can pass a mail on.
- A typed email alone never opens the door: anybody can type an address. On the door it says "says they are sam@example.com" beside somebody who isn't known.
- An email goes only to the host, sealed by the site with a key both have, so other people at the door can't read it. It is kept in the room's file on the host's Mac and nowhere else. It is never logged.
- With OpenCam's own page and no site, there is no email: name only, as before.
- Nobody comes in while you aren't in the room. They wait, and the sidebar says so.

## What is saved

- `room.json`: people with an email, invited or let in, when, and which browser. Everything new is optional, so older rooms open, and an older OpenCam leaves it alone.
- The take's layouts get a mark for where presenter mode was on. Missing means it wasn't.
- Everything new is in `docs/FORMAT.md`.

## Rules that stay

A take is never ended, cut or lost by any of this. Nothing is recorded or live before a click. Takes, rooms and links from before work as they did. No em dashes in words people read. The look comes from `Sources/App/Look`.

## Not in it

Two mice on one screen (ARI-1281). Drawings as a layer you can remove later: they are in the screen's video. Guests coming in while the host is away.

## Who builds what

Work on your own branch from `origin/ariel/one-studio`. Stay in your own files. `RoomActions.swift` already has the calls the parts share: `openRoom`, `askLeave`, `reopenRoom`, `backToStudio`, and `invite.open()` opens the Open a room card.

| Part | Owns |
|---|---|
| A. The Studio | `UI/Sidebar`, `UI/ContentView`, `UI/PreviewView`, `Content/Home*`, `Screen/SceneModel`, the rooms part of `UI/AppModel` |
| B. Rooms | `Sources/Call`, `App/Call`, `App/Studio`, `Present/StreamInvite`, `Present/StreamFlow`, `Web` |
| C. Presenter mode and View | the rest of `App/Present`, `Snippet/SnippetKey`, `Snippet/SnippetMenu`, `Document`, the timeline rows in `App/Editor` |
| D. The pen | new files `Present/Pen*`, `Capture/HideWatch` and `HideList`, and small hooks in `PresentPill`, `PresentModel`, `SnippetKey` |
