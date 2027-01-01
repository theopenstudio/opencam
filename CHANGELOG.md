# Changelog

Everything that changed, newest first. Why it changed is in [docs/features](docs/features/README.md), under Decisions. What works today is in [docs/CAPABILITIES.md](docs/CAPABILITIES.md).

## 1.161 (2027-01-01)

- Hide and restore the Presenter sidebar and stack guest faces from it.
- Start meetings from Meetings and Studio, copy links and choose previous invitees by name or email.

## 1.160 (2027-01-01)

- When a guest leaves, a short notice replaces their tile and the remaining picture fills the stage.
- See the latest incoming share on stage, switch between guests, or hide a preview for yourself.
- Share a display, app, window or area from Studio or the Presenter controls. Presenter mode requires a selected share.

## 1.159 (2027-01-01)

- Remove Camera 2 from its thumbnail or menu.
- Queue feedback from the sidebar and see results from the nightly service in What's New.

## 1.158 (2026-12-31)

- Combined editor tools in one centered tab strip. Added Edit with AI approvals, overlay styles, AI Re-cut previews and per-take history.

## 1.157 (2026-12-31)

- Fixed layout buttons that ignored clicks on takes with a desk camera and multiple displays. Rapid clicks keep the last choice.
- End Session now replaces the Presenter and floating controls with explicit choices. Keep Recording and Stay Paused return to the same take.

- Follow Recorded Mouse in the editor uses shared source history from new takes, independently of the live presentation. Undo reverses the pass.
- Presenter shows compact or expanded previews, per-source recording status, Follow me, pinned views, automatic focus on new screens and a wider glow around shared displays. Choose a speaker with a screen or switch manually.
- Click a Studio tile or a thumbnail above the picture to bring it forward. Drag selection handles against the edge to scroll the recording bar.
- Choose a named source in Studio or the editor. Focus one, return to the layout, or drag the divider between two screens. Each keeps at least a quarter of the available space.
- The first page of What's new summarizes recording, folders, sources and AI editing.

## 1.156 (2026-12-31)

- Add an angle between camera and mic, even in a paused solo take. Picture groups controls by camera. Removing Camera 2 keeps its recorded frames.
- Start a recording from the top bar, pause or resume, and confirm End in place.
- Create a project in the saved recording’s Project menu. Only live rooms appear as destinations. Screen recordings and Stream are available even when empty.

## 1.155 (2026-12-31)

- Choose a task under Edit to see relevant skills. ChatGPT can read the selected skill, mark cuts in a skill job, lay reaction GIFs and render scrolling conversations. Ask for black and white bubbles to color just the speaker names.
- Approve All includes eligible suggestions. Revision checkboxes appear only when revising. Copy for T3 places the reviewed brief on the clipboard.

## 1.154 (2026-12-31)

- Open AI Overlays beside the cut. Choose timing separately, start from a quick prompt and review each suggestion with Approve and Reject on its right.

## 1.153 (2026-12-31)

- Make Overlays checks the selected plan before Start and links to AI settings from the editor and Jobs.
- Limit live edits to the open take and version, keep earlier assets for Undo, and protect hidden selections when filtering the library.
- Pin takes, click to select several, drag to projects or confirmed Trash, or stack alternate recordings under a shared name. Each keeps its files, title, history and versions.
- The Cutting room and All footage group takes by day. Compare saved words and cuts, hover to skim silently, mark Editing or No edit planned, pick, pass and tag groups. Resume an edit or start a separate shoot.
- Start a live Claude edit in Overlays without notes. Follow reported steps and timeline batches, stop, undo or request a revision.
- Right-click the picture or a timeline bar and choose Add Another Note Here. Overlapping notes have separate text and end times (ARI-1440).

## 1.151 (2026-12-31)

- The new What's New guide opens once and can be replayed from Help.
- In Settings → AI → Connections, choose the Claude and ChatGPT models, see which tasks use each, and override individual choices.
- Overlays saves drafts and chat by version. Set your style, ask for revisions and approve each change. Choose Claude for full overlay work or ChatGPT for captions and zooms.
- Edit with skill in the Cutting room attaches the open take. Choose a skill, review your instructions and start the edit, then follow it in Jobs.
- Name a saved take, choose or create a project and optionally save a version. Done follows the Studio preference. The editor shows which version is open, marks changes and compares frames in Version history.

## 1.150 (2026-12-30)

- In Cutting room → Overlays, Suggest Notes uses your connected AI to propose logos, graphics, headlines and B-roll from the transcript you kept. Jump to each moment, edit the suggestion and approve or reject it as it arrives. Make Approved Overlays opens a brief with only your picks. Nothing is made until you click Start.

## 1.149 (2026-12-30)

- ARI-1411. Confirm discard beside the recording controls when closing a room or solo Studio. Recover the recording from Trash. Studio reuses its room and lists only live rooms in the sidebar.
- Recording controls float automatically outside Studio, even while paused. Confirm End Session without switching apps.
- Presenter keeps selected Studio shares and hidden faces in place. Add screen opens after Studio hides, even with no current share.
- The sidebar follows the take you just saved and gives it a separate trash button. Confirm beside it or see what needs to finish before trying again (ARI-1412).

## 1.148 (2026-12-30)

- Settings, Storage makes separate, verified copies of the full recording library on demand or after saving a recording. The backup log and restore guide explain how to check and reopen a copy (ARI-1406).

## 1.147 (2026-12-30)

- ARI-1405. Stack six faces in Studio or Presenter, choose who shows, and preview and edit opt-in guest screen recordings separately.

## 1.146 (2026-12-30)

- End Session asks before saving in Studio and Presenter. Float the controls over another app, choose Just me or current screens, and add several displays during a take (ARI-1404).

## 1.145 (2026-12-30)

- Meetings keeps solo and guest recordings with their files, speaker transcripts, optional AI summaries and editable notes. Add older takes and read meetings through MCP (ARI-1403).

## 1.144 (2026-12-30)

- Jobs groups work by video. Open a Clean up request to see its parts and compare expanded logs on the right. Search gateway work by ChatGPT or Claude. Stopped cleanup attempts now leave a summary.

## 1.143 (2026-12-30)

- AI settings show saved choices and disconnected providers. Apply one plan to all three pages and retry plan limits once on the other connected subscription (ARI-1400).

## 1.142 (2026-12-29)

- Hide a row under the timeline, or one piece, without deleting it: captions with the banners and names shown live, pictures, graphics, B-roll, zooms and transitions. Click the eye by the row's name, or right-click, Hide This.
- Hidden is not in the preview or in any export. It stays on the timeline, faded, to move or show again. Undo takes it back.
- `get_layers` and `set_layers` show and keep `hidden`. A raw package keeps what is hidden, marked.
- A take thrown away the moment it was saved always comes back whole with Put it back. A late note could take its place before.

## 1.141 (2026-12-29)

- A recording never ends by accident. Only you end one, on purpose, and every question about it has Keep Recording first. The recording, the sound and the clock go on while it asks.
- In a room there is one big button: Record, then Pause, then Continue. It is in the same order in the Studio, on the pill, in the menu bar, in the Dock and in the bar on other pages, and Control Option R does the same from any app. It never ends a recording.
- End in a room is small, apart from it, and asks "End this recording?". Cancel moved to the menus, and asks too. Alone, Stop is still one click.
- Marker is beside Pause everywhere, also while paused, with a key for any app: Control Option M.
- Home, the Library, the Cutting room and Settings can be opened while you record. A bar at the top shows the time, the room, Pause, Marker, End and a way back. In a room the call goes on.
- Leaving a room while recording asks, and Keep Recording takes you out of it with everything going on. Closing the room, deleting it and going into another one ask too.
- Closing the window while recording hides it. Quitting, logging out and restarting for an update ask first.
- E, and Control Option R when you are alone, ask before they end a recording. The same key again is yes. The question goes away by itself.
- A second click or press within a second of Record is taken as the same one. It made three short takes before.
- A paused recording says Paused with an orange time in every place that shows it. It is saved again every minute, and never ends by itself.
- An unplugged camera or mic no longer ends a recording. It goes on with what is left, says so, and takes the device back in the same file.
- After sleep the recording goes on in the same take, or asks, with Continue Recording first. In a room it goes on as the next recording.
- An almost full disk warns about 15 minutes before the recording has to be saved.
- A program connected through the agent tools can't end or cancel a recording. It can ask, and only your click does it.
- The program started with an option it doesn't know, such as `--help`, prints one line and stops. It opened the app before.

## 1.140 (2026-12-29)

- Take the words with you: Copy Transcript and Save Transcript... on a take's right-click menu, in the Transcript panel's menu, and in the line after a call that says it's saved. If there is no transcript yet, it is made first.
- The text says who spoke at each turn, with the time, and has the room's chat at the end. Private messages are marked.
- After a call the transcript is made by itself, on this Mac, when the speech model is already here. A recording stops it and it goes on after.
- Speakers have names everywhere: the name a guest came in with or was renamed to, yours from Settings, Calls, and Sam and Sam 2 when two share one. In the Transcript panel each name has that person's chat color.
- An AI program you connect gets the speaker with every line and word, and the chat. It can ask for the readable text.
- Exported packages say who said each word. A raw package now has transcript.json too.

## 1.139 (2026-12-29)

- The chat of a room is a small window of its own that floats over everything while the call runs: over the picture in the Studio, over every other page, and over your monitors in presenter mode. Drag it anywhere and make it any size.
- Minimize it to a bubble that counts new messages. Rest the mouse on the bubble to peek at the last ones. A right-click hides it or puts it in a corner.
- It stays through layouts, takes, presenter mode and pages, and is where you left it for each set of monitors. It is in no recording and no shared screen, and no shortcut fires while you write.
- In a room, rest the mouse on anybody in the picture, you too, to make them a little ball or hide them. Drag a ball anywhere. Also while you record, with Undo, and afterwards in the editor.
- Whoever is hidden is still in the call, heard and recorded whole. A sign with their name brings them back.
- In presenter mode each guest's face is dragged by itself, and only the circle catches a click.
- Gone: the Chat tab of the Side panel and the chat that hung on the pill, as there is one chat now.
- Fixed: in presenter mode, where you put the second guest and up was forgotten.

## 1.138.1 (2026-12-29)

- In a room, a recording starts by itself when the first guest comes in, in presenter mode and in the Studio. One line says "Ana is here. Recording." with Pause. Somebody still at the door starts nothing, and neither does an empty room.
- Once you stop or cancel a recording, only you start the next one, until you go into the room again. A paused recording never goes on by itself. The switch is in Settings, Calls: Start recording when a guest comes in.
- With a guest there and nothing recording, the pill, the menu bar and the Studio say Not recording in orange, with a red Record. If a recording can't start, the line says why and stays.
- Record pressed just before presenter mode is turned off is no longer lost: the recording starts all the same.
- The guest's page says in red that it is recording, to everybody in the call, also to who comes later and in a browser that can't make a copy of its own.

## 1.138 (2026-12-29)

- Your iPhone as a second camera has a job. Click Picture, or the camera menu, and choose Another angle, Desk from above or Whiteboard.
- A desk or a board fills the picture with your face over it, like a screen: the same layouts and number keys, also while you record, and all of it can be changed on the View row later.
- Desk from above uses the iPhone's Desk View. One phone can film you and your desk at the same time. Line up the phone opens Apple's window for it.
- A whiteboard is made straight by itself. Drag its corners, turn it, or turn off Easier to read, before, during or after a take. The recording stays as it was filmed.
- A phone that drops out never stops the take. What it filmed is kept, and it comes back by itself.

## 1.137 (2026-12-29)

- In a room the Side panel shows who is at the door, who is in, and who you invited and are still waiting for (ARI-1364).
- Mute and Remove are on each guest's card, and Invite again on each invite.
- Leave, Close room (red) and the rest are at the bottom of the panel, under every tab. The bar above the picture has the room's name with how many are in it, and one button for the panel.
- Active rooms under Studio say how many are inside, or Empty, and have an x to close.

## 1.136 (2026-12-29)

- Turning presenter mode on records nothing (ARI-1363). The pill says Presenting and has a Record button, and the menu bar shows the presenter symbol: green, or red with the time while you record.
- In a room, presenter mode stays on when a take ends, and you can record again. Alone, the take opens as before.
- The Presenter mode button is green and at the far right of the bar. During a take there is one of it.
- In a middle window the bar of a room no longer runs off the right edge.

## 1.135.2 (2026-12-29)

- Delete what you just recorded (ARI-1365): a Delete button on the line that says a take is saved, in a room and in the Studio alone. It goes to the Trash at once, with Put it back.
- In a room, the line under the recording bar now says Take 1, saved, with Open and Delete. A right-click on the bar has them too, and the bar empties when its take is deleted or moved.
- The last take card at the bottom left has a trash can and a right-click menu. It asks first.
- A take can't be deleted while a guest's part of it is still coming in, and the room only says that it is coming while it is.

## 1.135.1 (2026-12-29)

- The pill of presenter mode sits right under your face, in the middle (ARI-1353). It was above a face that is low on the monitor, and to the side of one near an edge.
- For that your face stays just far enough from the edges, on the monitor and in the video. With the pill in a place of its own your face still goes all the way into a corner.
- Let go of the pill near its place under your face, and it is there again.

## 1.135 (2026-12-29)

- The pill of presenter mode can be dragged anywhere on the monitor, and onto another one (ARI-1353). It stays there when you move your face, and the next time too.
- Right-click the pill for a corner, or for By My Face, which puts it back. Move the Pill in the menu bar's menu has the same.
- The pill shows your camera, small and live, also while your face is hidden. With no camera it has a sign that says so. The pill is a little higher for it.
- The first time, one line at the pill says that it can be moved.

## 1.134 (2026-12-29)

- C splits everything under the playhead in one step (ARI-1346): the picture and voice, the View row, and every layer, caption, mask and note that is there. S and the Split button do the same. A split changes nothing in the video or the sound.
- Right-click one thing to split only that: Split Voice Here, Split Picture Here, Split View Here, or Split Here on the bar of a layer, caption, mask or note.
- A piece of the voice can be silenced, and a piece of the picture hidden: it is black there, and the voice, captions and layers go on. Join with the Part Before takes a split of one row away.
- Show original is now U. It was C.

## 1.133.1 (2026-12-29)

- Presenter mode works with no camera connected (ARI-1345): your screen and your voice are recorded, and OpenCam says so once. Before, it waited eight seconds for a camera and then put everything back.
- OpenCam's window goes away as soon as your monitors are shared, not only once the take runs. The pill says Starting until then. If the take can't start, the window comes back and says why.

## 1.133 (2026-12-29)

- Keys and passwords are covered in the four pictures of a clip that Claude gets to describe it (ARI-1336). OpenCam finds and covers them on this Mac, at full size, before the pictures are made small and sent. Footage uses the installed app for it.
- When the pictures can't be checked, only the words are sent. A clip with no words then waits and is tried again.
- A picture made before this is never sent again, and is deleted once a covered one is made.

## 1.132.1 (2026-12-29)

- The tour stops at Presenter mode, Add screen, Open a room and the View row (ARI-1327). In 1.132 they were passed over, because they sit inside a bigger part that has a stop of its own.
- A tall card of the tour no longer touches the button it is about.
- How to says Studio and Presenter mode where it still said Record and Present.

## 1.132 (2026-12-28)

- Record and Studio are one Studio, with your active rooms under it in the sidebar (ARI-1290). Home has Record now, Enter studio and Open a room.
- Add screen adds as many as four screens, windows or apps, each saved as its own file and with its own X.
- Presenter mode is one button, also on Control Option F from any app (ARI-1325). Turning it off gives back the screen and layout you had, and the take remembers when it was on.
- The editor's Layout row is now View, with set views for one part, the presenter parts or the whole take.
- In presenter mode you can draw on the screen (ARI-1326): click the pen by your face or press Control Option D. The lines are in the video, and guests see them.
- Open a room is one card, and Leave and Close room are two buttons in the room (ARI-1324). Each room has a list of people by email. People you let in before, and the first browser to open an emailed invite, come straight in while you're there. Everybody else waits for Let in. An invite needs your own email in Settings, Calls.
- A guest page of your own has to be put online again for that. An older page still works, and then everybody waits for Let in.
- The tour has stops for all of this and for covered passwords (ARI-1327). Someone who saw it before gets only the new ones, once.
- `docs/OPEN-SOURCE.md` compares OpenCam with other open source recorders. The words about guests' recordings now say what they are: made on their own computer, apart from the call.
- Undo while recording never takes presenter mode or a new screen out of the take.
- Checked with a made-up camera, monitors and people. Not tried yet: drawing on a real screen, two real windows at once, two real monitors, and the new door with real people.

## 1.131 (2026-12-28)

- Keys and passwords in a screen recording are covered (ARI-1288). After you record, OpenCam reads the screen's text on this Mac, covers keys, tokens, codes, card numbers and passwords it is sure of for as long as they show, also while the page scrolls, and asks about what only looks like a password.
- Items, Masking lists what was found: Cover, Leave it, Show it, Size and Check again.
- Covers are solid and are in what is exported, dragged or copied. The recording, the raw package and the separate tracks show everything.
- An export waits for the look and asks about what is left. The quick recording card says how many are covered.
- Settings, General: Cover keys and passwords.
- It can miss things, an ordinary password in plain text most of all. Tried on made-up recordings only.

## 1.130 (2026-12-28)

- **Email it** sends the invite (ARI-1305). With a guest page of your own that is set up for mail, your site sends it from invite@opencam.studio, through Resend: one mail to each person, with a Join button. Before a stream and in the pill's controls. The addresses go to your site and to Resend.
- When the site isn't set up, can't be reached or says no, the ready mail opens in your mail app as before, with one sentence that says why. After a send that got no clear answer nothing is sent again by itself: the button says Open mail.
- Settings, Calls has **Replies to your invites go to**, shown with a guest page of your own. Empty: none.
- Without a guest page of your own, Email it works as before.
- The site has a second function, `/api/invite`.
- Checked with a pretend site and a pretend Resend. No real mail has been sent.
- Tests only: a program that a test makes and runs stays for an hour instead of being removed at once. macOS's program checker could crash on it (ARI-1323). The keychain test now asks with a program of its own, because macOS stops a copy of `security` by itself.

## 1.129 (2026-12-28)

- While you present or stream, a small pill of clear glass by your face has the time, pause, stop, cancel, the chat and an arrow for everything else (ARI-1302). It goes along with your face. What opens closes with a click elsewhere. The panel at the side and the buttons on your face are gone.
- Chat, notices and who is at the door show right at the pill, in the same glass. The chat opens only when you click it and stays until you close it. A new message shows for a moment and is counted.
- Web addresses in the chat are links, while you present and in the Studio.
- Whoever opens a stream's link reads "stream" instead of "call": Join, You left, The stream has ended, and that the host left the stream (ARI-1300). A Studio room's link says "call" as before. The mail with a stream's link says "the link to my stream".
- On the guest's page a web address in the chat can be clicked too, and opens in a new tab. Only http and https. The message reads as it was sent. The lines about the call server now just say "server", and "call settings" says "settings".
- The shapes of the faces are small pictures. A right-click on a face has only its shape, its size, hide, and Cancel Recording.
- Home's camera is on while Home is open (ARI-1303). The power button turns it off, and it stays off until you turn it on.
- Record on Home films right there. The picture grows and Record's buttons come under it, with Open in Record for the whole page. After Cancel you are back on Home.
- Home shows the last one or two takes you edited, each with Open.
- Checked with a pretend camera, made-up monitors and people, and pictures drawn off screen. Not tried with a real camera or a real screen yet.

## 1.128 (2026-12-28)

- How to is a library (ARI-1298). Each how-to says its features and since which version, and Features lists every feature by area with its how-tos. The search finds a how-to by its feature too.
- Films in How to: click the picture and it plays there, without sound. The first shows an app being hidden from a shared screen. It is two real recordings by OpenCam, of made-up apps.
- Hiding an app is measured in a real recording now: gone after 0.5 to 1 second, and nothing else in the picture changes.
- For who builds the app: `docs/FEATURES.md` and the help catalog are the source, `scripts/howto.py` makes the data, a test fails when a how-to has no feature, and the skill `add-to-how-to` says how to add one and film it.

## 1.127.1 (2026-12-28)

- Cancel while you present or stream (ARI-1301): Cancel Recording in the menu on your face and in the menu bar, and a trash button beside Stop in the panel. The take stops and goes to the Trash, OpenCam's window comes back, and Put it back is there.

## 1.127 (2026-12-28)

- Hide apps and windows from the shared screen (ARI-1287): in calls, streams, takes and quick screen recordings. Viewers see what is behind, and what is hidden is not recorded at all.
- Password managers are on the list from the start. An app stays hidden until you show it again, a window until it closes or OpenCam quits.
- The menu is on the Screen pill, on a right-click on the shared screen, on a line for each screen in the Studio's Side panel, and under Hide from Screen while you present. Settings, General has the list.
- A hidden window's other tabs, sheets and menus stay hidden with it. A new window that opens over it does too, until it is moved away.
- Tested with made-up apps and windows. Not tried on a real screen yet.

## 1.126 (2026-12-28)

- Home with the camera off shows your takes instead of a black box (ARI-1291): today's takes with no cuts as big pictures with a Cut button, or the latest ones, and All takes.
- With the camera or a screen on, the picture is there with the mic level at its corner, and the takes are one row under it.
- The camera button in Home's row says Turn on camera, and offers each camera, Both and the camera's own card. A power button beside it turns it off.
- The right panel shows Working now and To review first, then three new clips and three ideas, each with All, and fits a 1440 by 900 window.
- Checked with made-up takes, a pretend camera and pictures drawn off screen. Not tried with a real camera yet.

## 1.124 (2026-12-28)

- Start a stream from Home (ARI-1283): above the picture, outside it and always there, are Camera, Mic, Add screen, Record and Start stream. Record starts the take in one click.
- Start stream, and Stream in Record, open Invite people first: the link with Copy link, an email line for one or more people, and which monitors. Nothing is recorded and nobody can come in before Start streaming. Email it opens a ready mail in your own mail app.
- A dark see-through panel along the side of your monitor while you stream: the time, Pause and Stop, who is in and who waits, the link, the shape of the faces and your screens. Clicks go through it everywhere but on its buttons. Hide leaves the time in the corner. Never in the video.
- Screens go in and out of a take while it runs. Each is saved whole in a file of its own.
- Faces over a screen can be Circle, Square or Wide, for everybody at once, also while recording and later in the editor, for each part. Older takes look as they did.
- Rest the mouse on a way to start, or on a button above Home's picture, and a small moving picture shows what it does.
- Choosing a camera on Home stays on Home. It opened Record before.
- Checked with made-up monitors, people and pictures drawn off screen. Not tried with real people, or on a real screen, yet.

## 1.122 (2026-12-28)

- Timeline rows (ARI-1282): under the Layout row there is a row for each person and each screen. A bar means it is in the video there, an empty stretch that it was recorded and is hidden, stripes that there is no recording of it.
- A click on a bar selects it. Hide, the Delete key or a right-click hides exactly that bar, also over several layouts, in one undo step. The last one in the picture stays.
- A click on an empty stretch switches to that screen, shows it or adds the person, for as long as the dashed outline says. With a screen picked, Show both adds the other one.
- The row is called Layout in every take, never Screen, and a click opens the layouts there. Its bars are gray, people are one color and screens another.
- The arrow beside Layout folds the rows away. With all of the take in view, scrolling up and down over the timeline scrolls the part it is in.
- Nothing about recording or saved files changed, so older takes have the rows too.
- Checked with made-up takes and pictures drawn off screen. Not tried by hand yet.

## 1.121 (2026-12-28)

- Chat while you stream (ARI-1280): a small frosted block on your monitor with what everyone writes, each name in a color of its own, and the time. Write back in it without leaving the app you are in.
- Drag it, resize it from any side, hide it. It comes up with the first message. While it is hidden, a small number at your face counts what is new. It is never in the video.
- Each take keeps the chat written while it ran in a file of its own beside it, with the clock time and the time in the take. The raw package has it too, without private messages.
- The Studio's chat has the same colors, and the time.
- Not tried with real people yet.

## 1.120 (2026-12-28)

- Stream (ARI-1278): present, and people join by a link. You let each one in from a card on your monitor, and they see the monitor you are on.
- Several people can join, at any time, also in the middle of a take, all with the same link. Each floats beside the others, has a place of their own in the video and a recording of their own. Up to four are in the picture at once: anyone after that is heard and recorded.
- View, switched while recording: faces over, beside or above the screen, only the people, or only the screen.
- A stream can start in the middle of a take. If guest calls are off or not set up, Stream says what is missing and opens that place in Settings.
- Where your mouse pointer was and what you clicked is saved beside the take. No keys.
- Record's bar, when nothing records: three big buttons, Record, Present and Stream, each with a line that says what it is. The buttons of a take show only during one, and the bar keeps its height.
- Present is in the Studio's Control bar, and the people of the room come along. The small Present button over the picture shows only during a take.
- Not tried with real people yet.

## 1.119.1 (2026-12-28)

- On a Mac with few cores, reading several sounds at once could stop for good: a take that never finished opening, or a timeline with no waveform, until OpenCam was quit. Sound is now read on threads of its own, four at a time (ARI-1277).

## 1.119 (2026-12-28)

- Present several monitors at once (ARI-1244): tick one or more, or All monitors, then Present. Your ticks are remembered. Each monitor is saved whole in its own file.
- Show them three ways: Follow my mouse (the usual one), Side by side, or Staggered. Switch while recording under Show, on your face, in the menu bar or in the Dock.
- Your face floats on the monitor the mouse is on and moves with it, and dragging it to another monitor makes that one the main one. A soft line runs around each recorded monitor.
- One unplugged: the take goes on with the others and says so. If one can't be recorded at the start, presenting doesn't start and says why.
- In the editor, the layout menus have Monitors, Whole Take and Main Monitor, This Part. Separate Tracks and the raw package have each monitor on a track of its own. Older takes are unchanged.
- Under the hood: `--selftest monitors` records a camera and two monitors at once and counts lost pictures.
- Tested with made-up monitors. Two real monitors with a real camera have not been tried yet.

## 1.118 (2026-12-28)

- Right after you stop, a Project menu in the bar, and in the line in Record, puts the new take in a project or in Unsorted. The take stays open. Your next takes go to that project too, and Move back undoes it (ARI-1264).
- New project from this...: name a project and the take moves into it, marked as its rough draft. Nothing is sent to an AI.
- Rough take on a take in no project makes a project named after it first. A take recorded from one of its cards goes to that project.
- A take is no longer moved, renamed into another project or dragged away while a frame expansion is being made for it, files are being copied into its project, or, for a call's take, while the call is on.

## 1.117.1 (2026-12-28)

- Guest calls: a guest who drops out or reloads and comes back while the same part records has a call copy for each visit. Before, the copy ended where they dropped, and for a guest whose browser can't record itself that was all there was (ARI-1102).
- Guest calls: each call copy says when it started, so Separate Tracks puts it at its own place in the take and not at the start of the part. The copy of a guest whose browser can't record itself is in that list too. Takes from before stay as they are.
- Guest calls: one more call copy, after a return or a pause, no longer makes OpenCam say that some of a guest's own recording is missing. It still says so for a part that only the call has a copy of. That can be a guest whose camera and mic were both off for all of it.
- Under the hood: `npm run build -- --check` in `Web/`, also part of `npm test`, fails when the call page in the app is not what `Web/` builds.

## 1.117 (2026-12-28)

- Update ready, restart (ARI-1260): when a newer OpenCam is built while yours is open, it waits, and a button at the top of the window switches to it. It is in the menu bar's menu too. Click it and OpenCam closes and opens again as the new version. Or just quit, and you have it next time.
- The button stays away while you record, export, import, are in a call, or a job is working, and comes back when that is done.
- `scripts/bundle.sh` no longer stops when OpenCam is open. With OpenCam closed it installs at once, as before.

## 1.116 (2026-12-27)

- The script chat is in the editor too (ARI-1241). Click Chat above the words and ask about the script of the take you are cutting, or for a better line. It opens in the side panel, beside the words, moves and sizes like every other part, and stays open in the next take.
- It is the same chat as in Record. What you asked in one place is there in the other, and each has its own box for what you are typing. Use this changes the script's file and keeps the old version first. It never touches the video, its words or its cuts, and the chat says so under the suggestion.
- If the script's file isn't there any more, the chat is about the lines you recorded with. With no script, it is about what you say in the video, as it is cut now. Both only answer: the panel says Read only, and there is no Use this.
- In Record: a question you are typing now stays with its script when you open another one, and an answer on its way goes on and lands in the chat it was asked in. Before, it was stopped.
- In a small window the transcript's text size buttons are in its three dots when they don't fit beside Chat, so the words keep their lines.

## 1.115 (2026-12-27)

- Present (ARI-1243): show a whole monitor without OpenCam's window on it. The button is beside Add screen, before or during a take. With more than one monitor it shows a picture of each to pick from.
- The window goes away and the same take goes on, with that monitor as its screen. Your face floats on it in a circle, and where you drag it is where it is in the video. It is saved as the layout Round me in the corner, so the editor can change it. Saved files are as before.
- A soft moving line around the monitor shows what is recorded. It takes no clicks, and stands still with Reduce Motion. The menu bar shows the time.
- Right-click your face, the menu bar or the Dock for pause, stop, the mic, the size of your face, Hide My Face, another monitor and Back to OpenCam. `Control+Option+R` and `Control+Option+P` stop and pause.
- A click on OpenCam in the menu bar goes back to Record, with the take still going. If the monitor is unplugged or macOS stops sharing it, OpenCam comes back by itself and says why.

## 1.114 (2026-12-27)

- Rearrange the editor (ARI-1238). The words, the picture, the side panel, the timeline and the tools are tiles now. Drag the small grip on one to put it beside, over or under another, in up to three rows of up to three, or at the side of two or all of the rows. A white bar and a small map show where it lands, and Esc puts it back.
- Right-click the grip for the same without dragging: move it, Full Width, Half, Third, Small, Full Height, Two Rows High and Reset Layout. VoiceOver has the same list. View has Reset Editor Layout.
- The layout is remembered for every take, once for wide videos and once for tall ones. Until you move something the editor is as it was, and the widths you dragged before stay.
- Every part works at full width, as a half, as a third and small: with little room the play bar, the timeline and the tools show their essentials.
- In the smallest windows with the Footage panel open, the video was about 20 points high. It is about 125 now: the play bar takes one line, with the less used buttons behind three dots.

## 1.113 (2026-12-27)

- Chat with an AI about the script that is open (ARI-1241). Chat, above the script, opens it beside or under the script. It knows the script and what was said before. A suggestion shows the old and the new lines, and nothing changes until you click Use this. Undo takes it back, and the whole script from before each change is kept. If the old lines are not there any more, it says so and changes nothing.
- The chat works with no take running and in a paused take. While the camera rolls you can read it, and Pause is right there. Each script has its own chat, kept after a restart. Clear chat has a way back.
- Your own instructions for it: `_Playbook/script-partner/` in your content library, with `AGENTS.md` and `reads.md`. Only .md and .txt files inside the library are read. Settings, AI, Scripts lists what is read and what was left out.
- Scripts are written from your studio folder when you picked no content library folder and the studio has a `_Playbook` folder in it. Until now your types, styles, audiences, playbook and voice were skipped without a word (ARI-1242). Rough take reads them from there too. A folder you picked always wins, also when it can't be found. Settings, AI, Scripts says which folder is used and why.

## 1.111 (2026-12-27)

- Rough take (ARI-1239): talk an idea through, click Rough take in the bar after you stop or in the take's menu, and get one long take and a few short ones to record, each with a script in your own words. The AI picked for Scripts does it, and only gets the words. Jobs shows Listening, Finding the story and Writing, can stop it, and opens the cards when it's done.
- The lens says how a rough take was read: Business, Educational, Point of view, or a type or audience from your content library. Pick another above the cards for a new set.
- A rough take run waits while you record and goes on after. Stopped, failed or quit half way, it leaves nothing.
- To record, a page of cards in Ideas (ARI-1240): the takes that were found in a rough take, the long one first. A card says how long it is, how the rough take was read and whether it is recorded. Open one for its script, a scratch pad, and links and pictures to show on screen.
- Hear the original: click a part of a card's script, and the rough take plays where you said it.
- An idea's script keeps its older versions. Older versions, beside the word Script, brings one back, and keeps the one that was there.
- A take recorded from a card says that it came from a rough take.
- Under the hood: new `ftc_` fields in an idea's file. Files that are there stay as they are, and a whole set of ideas is saved together or not at all.

## 1.110 (2026-12-27)

- Stop opens the take you just recorded in the editor, at its start (ARI-1237). Before, Record showed "Choose a camera" with the finished take's timeline and numbers still there, and nothing said that the take was saved.
- A bar over the editor says that the take is saved, with its name and length, and offers Continue recording, New recording and Trash. It goes away with its x, with the first edit, or when another take is opened.
- Record is clear once a take is done: its timeline, time and size are gone.
- Settings, General, When you stop a take: open it in the editor, or stay in Record. In Record, a line says that the take is saved, with a button to open it.
- Restart, Cancel, Insert, Record over, continued takes, takes that ended early and the Studio work as before. `R` while a take is still saving goes straight on to the next one.

## 1.109.2 (2026-12-27)

- Any camera you plug in, or an iPhone, is there by itself. Since 1.99.12 a new camera had to be registered first, so an iPhone that was plugged in was not used (ARI-1228), and an Osmo at another USB port was gone (ARI-982).
- The camera you chose still comes first. When it isn't connected, OpenCam uses another one that is.
- Settings, Cameras lists what is connected. Hide keeps one out of the way, and Show brings it back. This replaces Register and Forget.

## 1.109.1 (2026-12-27)

- Quick screen recording: OpenCam kept asking for macOS's Screen Recording switch after an update, while the list showed it on. macOS had kept the switch for the build before. Open the list now clears that old entry first, once for each build, so the switch you turn on is the right one (ARI-1195).
- `scripts/bundle.sh` and `scripts/test-copy.sh` sign with one key of this Mac, made once in a keychain of its own, so the camera, mic and screen switches stay on after an update. The first build with it asks for them one more time. The public download is still signed without a key.

## 1.109 (2026-12-27)

- Use your own AI gateway (ARI-1183). For people who run one address for all their AI. In Settings, AI, Connections, at the bottom: a switch, off at first, an address and a key. On, Clean up, fillers and repeats, scripts and footage descriptions go through it instead of Claude Code and Codex, each with its own name in the gateway's log.
- When the gateway doesn't answer or says no, the feature stops and says why. Nothing goes another way by itself.
- The keys stay in the keychain. The address must be https, or http on this Mac.
- Footage: `footage ai --gateway=URL`, with the key on its input, or `--gateway=off`.
- Overlays, jobs and answers on Home still use Claude Code, because they need OpenCam's own tools.

## 1.108 (2026-12-27)

- Quick screen recording: X never throws a recording away by itself. It pauses and asks: Save it, Keep recording, Start over or Throw away. What you threw away can be put back from the menu until OpenCam quits.
- Quick screen recording: pick another area, window or screen in the middle of it. It pauses, and goes on as soon as you have picked, in the same video.
- Quick screen recording: Stop is only an icon now, with pause beside it. While it is paused, that is an orange play button.
- Quick screen recording: stopped by accident? Continue on the card goes on in the same recording.
- Editor: the + at the end of a screen recording says Continue as a screen recording. It opens the same tools, adds what you record to that recording, and opens it again.
- Editor: a trash can beside the name moves the whole take to the Trash. It asks first, and Put it back works. It is in the Take menu too, and when you right-click the name.
- Says No camera connected when there is none, in the picker, the menu, Home and Record, and which one it knows. A camera that is plugged in but not registered is one click away.
- Settings, General: pick your own keys for recording the screen and for pausing.
- The area is changed with macOS's real recorder in a test. A real camera has not been tried.

## 1.107.1 (2026-12-26)

- Quick screen recording: the Close button on a card without a recording no longer says that your recording stays saved.
- Tried in the installed app: the menu on the Dock icon, the card about macOS's Screen Recording switch, and staying open with the window closed.

## 1.107 (2026-12-26)

- Quick screen recording (ARI-1155). Click OpenCam in the menu bar, right-click it in the Dock, or press Control Option R in any app. Pick an area, a window or a whole screen, and it records right away. A small pill has stop, pause, mic, start over and cancel.
- Quick screen recording: your face in a circle, your mic and the Mac's sound are each on or off. Drag your face to where you want it in the video, also while it records.
- Quick screen recording: when you stop, a card has the finished video to drag into a message, copy, edit, show in Finder or throw away.
- It is saved as a normal take in the project Screen recordings, so everything in the Cutting room works on it. There the pictures are called Screen and Me, and the Layout row has five ways to show them.
- Cancel and Start over put the recording in the Trash. Nothing asks first, and Cancel has a Put it back button.
- Changed: OpenCam is in the menu bar now, and closing its window no longer quits it. Settings, General, Show OpenCam in the menu bar turns that off. A take that is recording still ends with its window.
- macOS's Screen Recording switch is needed once. Without it, macOS's own picker works for one window.
- It stops and saves by itself when the window closes, the disk is almost full, or the Mac goes to sleep.
- Tested with made-up pictures and sound. Not tried yet with a real screen, camera, mic and Mac sound.

## 1.106 (2026-12-25)

- Studio: a new room takes one click (ARI-1127). New room is also beside Active, above your rooms. There is no name to fill in first: it is called Room 1, Room 2 and so on, and is ready to enter, with Copy link and Rename on its card. Guests still wait until you click Let in.

## 1.105 (2026-12-25)

- Guest calls: a room has one link for everybody. Click Copy Link and send it. There is no name or email to type, for you or for your guest, and nobody comes in until you click Let in (ARI-1109).
- Guest calls: New Link in the room's menu replaces the link. The old one stops at once, and people in the call stay.
- Guest calls: guests wait in a waiting room of their own. They see and hear nobody there, and can't tell who is in the room or who else is waiting. Their pass into the call is made when you click Let in, and works once.
- Guest calls: whoever waits is in one short list, with a small picture and a name. Somebody who types no name is Guest 1, Guest 2. At most twelve can wait at once.
- Guest calls: personal links that were sent before still work, with their email.
- Guest calls: somebody who came with the room's link and drops out goes on recording for two minutes while they wait, and then stops. All of it is kept, and it goes on in a new file if you let them in while you still record.
- If you have a guest page of your own, put it online again before you send a new link. An older page can't open it.

## 1.104 (2026-12-25)

- Studio: several watermarks (ARI-1104). The logo is now called Watermark, and the ones you added are in a strip in the Show tab: click one to show it, again to take it off. It goes in a corner, the top middle or the bottom middle, right at the edges whatever its shape, and is on again the next time.
- Studio: a background picture behind the people and the screen (ARI-1104). It shows in the margins, between the pictures and beside a screen that doesn't fill its place. Change it while you record, or for any part in the editor. It is in nobody's recording, and takes without one look as before.

## 1.103 (2026-12-24)

- Guests on a phone: the guest page has a phone view (ARI-1099). Sideways, the shared screen fills the display, two fingers zoom into it, and the buttons leave by themselves. The people are small pictures to move to a corner or hide. Upright, the people are above the screen. It changes only what that guest sees.
- A guest whose phone was locked, or who opened another app, is told so. Their camera and mic are opened again and their recording goes on in a new piece. Turning the phone while it records starts a new piece too, so no part of it lies on its side.
- A guest's camera and mic stay off once they left, were taken out, or opened the link on another device, also when a phone was just opening them again. A phone that was away asks the host before it records again.
- A camera or mic turned off before joining goes into the call already off. It used to be on for a moment.
- A guest whose connection dropped while the host stopped no longer goes on recording. A phone whose recorder gives nothing says "Not recording", with a button to try again. A camera goes off the moment a guest leaves, and a full browser still sends what an earlier visit left in it.
- Guest calls: somebody you take out sees and hears nobody from that moment, whatever their page does, and what they recorded still comes. They are let go when it is here, when nothing came for two minutes, or after 30 minutes. Before, a changed page could stay and go on seeing and hearing the other guests (ARI-1092).
- Guest calls: a call that is ending closes when a guest has sent nothing for two minutes, also when their page says there is more. What is left stays with them.
- Guest calls: the host's pass is never written to the log.
- Guest calls: nobody comes in or comes back without your click. Let in is now for one visit: after a longer drop, a reload, or the link opened in another tab, the card says that they ask to come back in. Before, they came back by themselves while you were in the room. A short drop still needs no click. Their page goes on recording while they wait. A guest's page could also keep the pass it had once and come back past the door, for as long as the link works: that is cut off at once.
- Guest calls: a guest whose connection is lost for longer goes on recording, in the same file. Before, their camera and mic went off with the connection, and the recording ended there.
- Guests on a phone: after a lock so long that they need Let in again, their recording goes on while they wait. Before, it stopped until your click, and that time was lost (ARI-1099).
- Guest calls: a guest who taps Leave while they wait to come back in is told that the rest of their recording is kept in their browser, and it is sent once you let them in again. Before, it said it was being sent, and it never was.
- Guest calls: a guest who presses reload or close and then chooses to stay is still in the call. Before, they were out of it, without a word.
- Guests on a phone: a phone that comes back while the call is still connecting no longer goes on recording a dead picture.
- Guest calls: your picture, sound and screen go only to who you let in, from the first moment of the call.
- Guest calls: somebody you took out who comes back is cut off again at once.
- Guest calls: a guest can put 100 GB in one take, and with less than 10 GB free nothing of theirs is saved. It stays on their computer until there is room, and OpenCam says so once.
- Guest calls: a guest who was let in can't flood OpenCam. Only so many of their pieces are held in memory at a time, and word of their recorder has a rate. What isn't taken comes again by itself.
- The guest page asks at the door again when OpenCam was opened again in the middle of a call, instead of saying that the guest was removed.
- Turning guest calls off says that links don't end by it. Close a room first to end its links.
- Repository branding: add the OpenCam social preview and update project and installation links for Open Studio.

## 1.102 (2026-12-24)

- The first time OpenCam opens on a Mac that never had it, one page shows the add-ons, each with its size and what it does. All are off. Add what you want, or Skip. Nothing is downloaded without a click. It shows once, after the question about the studio folder and after macOS has asked about the camera and the mic. Whoever already uses OpenCam never sees it.
- Guest calls are an add-on, with nothing to download. They stay on for everyone who used OpenCam before, also without call settings, and are off only where OpenCam is new. When they are off, the Studio records you alone, and Invite offers to turn them on. Turning them off keeps your call settings, keys, rooms and recordings, and takes with a guest still open and export.
- Invite has a button to the call settings when they aren't filled in yet.

## 1.101 (2026-12-24)

- When the layout changes in a take, you, your guests and your screen glide from the old places to the new ones, in 0.4 seconds, slow at both ends (ARI-1081). Place, size, round corners and margins move together. What comes or goes fades, and what goes is a still of its last picture, so nothing from after you hid it shows. The editor and the export show the same.
- Layout Changes, in the same menus as Margins in the editor, is Cut or Smooth, for the whole take. It is one undo.
- New recordings start on Smooth. Takes from before stay on Cut and look exactly as they did. While you record, the live picture still switches at once.
- A place you cut away makes no move, and a box you dragged while recording plays as you dragged it. Masks stay on what they cover all the way.
- Click your face or the screen, pick a layout, or draw a mask, in the middle of a move, and the playhead goes to where the move ends.
- A take with a screen recorded beside it always saves its layouts, also when only you showed.
## 1.100 (2026-12-24)

- A new room, Studio, for recording two people. It has the same camera, mic and keys as Record, which is unchanged (ARI-501).
- In it, you, your guest, a second camera and your screen can share the picture. The layouts are the ones Record has, as the same small pictures, for whoever is there. It can change at any time, also while recording.
- The Studio opens in a lobby, where only you see your camera, and a meter shows that your mic works. The camera and mic you used last come on by themselves there. In it are your rooms. A room keeps the same links, its guests, its chat and everything recorded in it, in a project of its own, until you close it. Five can be open at once, and closed ones stay in a list.
- Session log: every room writes down what happened, with the time. Who asked to come in, was let in or turned away, joined, left or came back, weak connections, Record, Pause, Resume and Stop, your screen, and when each guest's own recording was all here. Read it from the room's three dots.
- Each guest has a link of their own that works only with their email. They wait until you click Let in, and see and hear nothing before that.
- Takes whose files were moved or thrown away outside OpenCam go from the list when you come back to it.
- Invite a guest with a link (ARI-503). They join in their browser, with nothing to install. Each of you is recorded on your own computer at full quality, so your camera, your mic, theirs and theirs are four separate files. Theirs comes to this Mac while you talk, and after Stop it goes into the take by itself, lined up with yours. Set up once in Settings, Calls (LiveKit Cloud, and the guest page's site).
- A guide for setting up guest calls with your own LiveKit account: docs/CALLS.md. A guest page of your own is a choice: without one, links open the page everyone can use. Set up guest calls, in How to and in Settings, Calls, has the short version.
- The parts of the Studio have names: the Stage and its tiles, the Side panel, the Bottom panel, the Control bar and the Take bar.
- The Bottom panel folds in steps when you drag it down: first the numbers go, then the words, and a thin handle stays. Small icons under your words open Mic and sound, People and Script. Each person's meter is on their card, so the big one is gone here. Record is as before.
- The layouts are in the Side panel, under People. Invite and Share a call's window are small buttons.
- Names that don't fit turn into icons, in tabs and buttons, in every room.
- Weak connection shows only when a guest's sound or picture is really missing pieces.
- A browser tab with the same camera can no longer leave it at a smaller size between takes. OpenCam puts it back.
- A Side panel beside the picture: invite with a link or share a call's window, you and each guest, how each is recorded, and how much of theirs is here. Script is its other tab. It can be hidden, and then People above the picture says how the call is.
- A guest can be invited while you record. They are recorded from the moment they join, and pausing and resuming keeps everybody lined up.
- Leave room works at any time, with or without a recording: in the Side panel, in More, on your guest's picture and in the room's menu. While you record it asks first, then stops and saves the recording. Leaving the Studio or quitting OpenCam does the same, and OpenCam says what it waits for. The call is also closed on the server, so nobody is left in it. Close room ends its links for good.
- Remove, on a guest's card, takes one guest out. What they recorded still comes.
- Your guest is told when the call has ended, also when OpenCam quits or stops without a word. If some of their recording is still on its way, their page says how much.
- Show: banners, your logo, an overlay and pictures over the live picture. Each is a layer on the take afterwards, never in a recording.
- After a recording in the Studio, Separate tracks is one click away.
- Music and sounds in Show: play them while recording, and they are on the take's sounds row afterwards.
- The Studio has its own settings, behind the gear beside the tabs: picture, codec, Clear voice, and full screen when recording starts.
- Each guest has a sound meter, a volume for your ears, and Mute. Mute All Guests and Email a Guest Link are in the Side panel.
- React: send an emoji during a call. It's a layer on the take afterwards, never in a recording.
- Chat, beside People: write to everyone or to one guest while you record. It makes no sound and is in no recording.
- The call goes on when other windows cover OpenCam. Mute, and a camera picked during the call, reach your guests too.
- Your guest sees the screen you share, at up to 1920 by 1200. They pick how they see it: screen big, side by side or only people, on either side, and drag the line between.
- Your guest picks their camera, mic and speaker before joining and during the call, with a speaker test, a mic level and the size they're recorded at. They can join with camera or mic off. Camera and mic are held while you record.
- Your guest's camera comes through the call at up to 1080p, when their connection can carry it. Their own recording is full quality either way.
- Your camera stays on during a call. It used to go off after two minutes without a key or the mouse. The Side panel says when it's off.
- In full screen the Side panel is beside the picture. Drag its edge to resize it, in the window too.
- The number keys follow that row, as in Record. With you, a guest and a screen: 1 Just me, 2 Screen over me, 3 Me over screen, 4 Screen beside, 5 Side by side, 6 Stacked, 7 your guest big, 8 Screen stage, 9 Only screen. D stays Marker.
- The Screen menu is the same in both rooms: change or remove the screen, its layouts, Swap sides and Fill. In the Studio it also has Record its sound. Undo takes a Fill change back while recording as well.
- With a guest and a shared screen, the layout starts as Screen Beside, and the screen stays when a guest joins.
- The Studio's bottom row has what is pressed in the middle of a talk: Stop, Pause, Mute, Marker, Star, Scrap and Undo. The rest keep their keys and are in More. What is held until you stop says so.
- Record a Zoom, Meet or FaceTime call: share its window in the Studio, and its sound is recorded as your guest's own voice, apart from yours. The two of you are laid out side by side. Record Its Sound on the picture's menu turns it on or off for any app (ARI-711).
- Your camera can be used by the call at the same time. Its settings are held from Record to Stop, in every room, so the call can't make your picture smaller.
- Add Guest puts in a video your guest recorded themselves, lined up by sound, by hand or by a clap (ARI-502).
- Guest, under the editor's picture: name, volume, voice off, silence in one part, Remove Noise and Sound, for them only. Remove Guest puts the take back.
- The transcript says who said what, and no pause is cut while somebody talks. A raw package has each voice as its own file, track and role.
- Who talks when is saved with the take, for editing later. Nothing uses it yet.
- A right-click on a picture also shows only that one, hides it or brings it back.
- D, or Marker, marks a moment while you record a podcast. It shows on the bar and above the editor's timeline, and is saved in the take.
- A podcast take has a Layout row in the editor, with the same layouts. Click a stretch to pick another one, drag an end to change when it starts or stops. Each is one Undo step. Other takes keep their Screen row.
- Separate Tracks lists each guest too: their camera, their sound and the call's copy of them, by name, after yours.
- A guest's picture can be moved, resized, cropped and masked in the editor like yours. A mask on it stays on it when it moves, or when the layout changes.
- A camera cut to fit its place keeps the face in it.
- A raw package has camera 2 as a track of its own where both show.
- `swift run Recorder --selftest layouts <folder>` exports every layout in every frame and checks the pixels.
- A test copy of the app opens beside the real OpenCam. Each app is still open only once, and a test copy no longer picks up what Claude sends to the real one.

## 1.99.32 (2026-12-24)

- Side by side, Stacked and Side by side with the screen wider have even space around and between the pictures, and round corners, in new recordings and their exports (ARI-1053).
- Margins, next to Fill, turns it off, while you record or later in the editor.
- Older takes look exactly as before until you turn Margins on or pick one of these layouts again. One picture alone, and the two panels of a vertical frame, still go edge to edge.

## 1.99.31 (2026-12-24)

- Add-ons (ARI-1041). Settings has an Add-ons page, with parts of OpenCam you download only if you want them: Transcripts (436 MB) and Clear voice (28 MB). Each shows what it does, its size, its license, and Add or Remove.
- Nothing downloads without a click. The first transcript used to start downloading the speech model by itself. Now it asks, and shows the size. A speech model you already have counts as added.
- The app is about 27 MB smaller: Clear voice's program is no longer inside it. If you have it, it comes along when OpenCam updates itself or is built and installed from source. If you put a new OpenCam in place by hand, a message offers to add it again.
- A take that asks for Clear voice without the add-on plays with plain Remove noise, and the Sound tab offers to add it. An export asks first: add it, or export without it. A voice that was made before still plays and exports.
- Every download is checked against a fixed version and checksum before it is put in place. Cancel, no internet, a full disk or quitting leaves nothing half made.
- An add-on works right away, also in a take that is open. Removing one never touches a recording, a transcript or a take's settings.
- Reading the words of a reel asks you to add Transcripts first, instead of downloading it.

## 1.99.30 (2026-12-24)

- Full screen is one of the big buttons now (ARI-1046), with its name and F, in the window and in full screen. It was a small icon at the right of the picture's bar.
- The camera, mic and screen row floats at the top with the same margins as the big buttons, and nothing beside the picture cuts it off.
- In full screen nothing lies over the picture. While the buttons show, it sits between them, a little smaller. When they go, it fills the display. While you record it stays still, so it doesn't move as you look at the camera.
- The Picture panel ends above the buttons in full screen, so all of it can be reached in a small window.
- REC and the time show once: in the recording's bar, or in a strip under the picture when the buttons are gone. MUTED is there too. None of this changes your video.

## 1.99.29 (2026-12-24)

- Clear voice takes the noise out from under your words, not only between them (ARI-1010). Turn it on at the top of the Sound tab. Remove noise only turned the room down while nobody talks, so the noise under the words stayed. Clear voice makes a copy without it first, and Remove noise and your sound start from that copy.
- Settings has a Sound page. Clear voice on new takes (off at first), the sound new takes start with, and Make a sound from my takes, which measures up to three of your newest takes with the mic you chose and saves how they sound under the mic's name.
- It runs on this Mac with DeepFilterNet's own program, which comes inside the app. Nothing is sent anywhere, and your recording never changes. Turning Remove noise off turns Clear voice off too, as it does a sound.
- If the copy can't be made, OpenCam says so, turns Clear voice off, and the take keeps its sound. Takes that don't use Clear voice play and export exactly as before.
- Building from source gets that program once, about 28 MB, and checks it before it is used.

## 1.99.28 (2026-12-23)

- A separate mic now comes before a camera's own mic (ARI-1004). An Osmo's own mic used to come before every mic that had not been chosen by hand, so a take could be recorded by it with a USB mic on the same Mac, and sound muffled. The order is now: the mic you chose, a separate mic on a cable, a camera's own mic, the Mac's, and Bluetooth last.
- A message says which mic records when it is not the one you would expect. If your separate mic is not connected and a camera's, the Mac's or a Bluetooth mic records instead, it names both. If one of those records while a separate mic is connected, it has a button to use that one, and closing it keeps the mic you have.
- The Audio line under the picture says when the mic is the camera's own. The Mic control at the top right is yellow while there is something to say about the mic, and says it when you hover.
- The mic you chose is remembered by name too, so the same mic is found again at another plug. A separate mic that records becomes your choice by itself.
- A mic that is plugged in or unplugged is noticed within 4 seconds, also if macOS doesn't say so. A take stays on the mic it began with.

## 1.99.27 (2026-12-23)

- Pick the size of the finished video (ARI-1007). Export, Size: Same as camera, 1080p or 4K, with the exact pixels next to each. The shape of your frame stays, wide, vertical or square.
- 4K keeps the text on a shared screen sharp when the camera is 1080p. The video is drawn at that size from your recordings, never made larger afterwards. Captions, pictures, masks, frame expansions, transitions and corners look the same at every size.
- Export says in one line when a bigger size helps, and when it only makes the file bigger.
- Same as camera is the default, and makes the same video as before. What you pick is remembered, and goes for Save To, Everyone together in Separate Tracks, and Copy Finished Video for Claude too.
- When the disk fills up during an export, OpenCam says so. Nothing half made is left.

## 1.99.25 (2026-12-23)

- Masks stay on what they cover (ARI-1006). Move, resize, crop or hide your face or the screen, or pick another layout, and a mask goes along with what is under it, in the editor and in the exported video. Before, it stayed where it was drawn, and what it hid could show. Undo takes back the move and the mask in one step.
- A mask over both your face and the screen covers its part of each. One over the background stays where it is. One that moves, or that runs through parts with different layouts, covers the same things in all of them, also after Use for the Whole Take.
- When what it covers isn't shown, the mask waits, and covers it again when it shows. If one mask could have covered two things, both are covered. The panel says so.
- A mask on something that got bigger gets stronger too, so words can't be read through it.
- Takes you don't change look exactly as before. An older OpenCam shows these masks in their old places, so check them there before you export.
- Changing the frame's shape or flipping the picture still doesn't move masks on a layout. OpenCam tells you to check them, as before.

## 1.99.23 (2026-12-23)

- Place your face and the screen after recording (ARI-1005). In the editor, click either one on the picture, drag it, or drag a corner. It snaps to the edges, the middle and the margins with a guide line, and Command turns that off. Works for every take with a screen, old ones too.
- Crop zooms into either one. All of the picture shows faintly around the crop while you choose the part.
- To front, To back, Hide and Reset are next to what you selected and in its right-click menu. The arrow keys nudge it, Shift makes the steps bigger, and Delete hides it. One drag is one undo.
- The row of layout pictures from Record is under the video. A click or a number key changes the part of the Screen row at the playhead. This part has Use for the Whole Take, Split Here and Reset Places.
- The recordings are never changed, and takes you don't touch look exactly as before. An older OpenCam shows a take you changed in its layout's own places, and drops the changes if it saves.

## 1.99.21 (2026-12-23)

- Separate Tracks: everything a take is made of in one list, each with its own Save, and Save All (ARI-1003). Everyone together, the camera, camera 2, the screen, the mic and the transcript, with a picture or waveform, the length and the size. It is in a take's right-click menu and under Export in the editor, and works for old takes.
- A saved track is an exact copy of what was recorded. A track in several pieces is saved as numbered files in a folder. Sound that is only inside a video is taken out as it is, and the row says so.
- A missing, damaged or still recording file says so and has no Save. A name that is taken gets a number, and a save that fails or is cancelled leaves nothing half saved.

## 1.99.20 (2026-12-23)

- Full screen for the live picture (ARI-1002). Press F, or click the arrows at the right of the picture's bar, and it fills the display, before, during or while pausing a recording. All of what is recorded shows, with black around it if the shapes differ.
- The recording buttons, the layouts, the name and the time lie over the picture when you move the mouse, and go after 3 seconds. They stay under the mouse, while a menu or Picture is open, and with VoiceOver. While you record, a small mark and the time always show. None of it is in the video.
- A script beside the picture keeps its own column, so it never covers what is recorded.
- F or Esc leaves, and so do the green button and the menu bar. A window that was already in macOS full screen stays in it. Going in or out never touches the recording.

## 1.99.19 (2026-12-23)

- Record can show you and your screen side by side (ARI-1001). New layouts: Screen beside me, Side by side, Side by side with the screen wider, Round me in the corner, Me on the edge, and Only screen.
- While a screen is shared, a row of small pictures of the layouts sits above the recording buttons. One click or its number key switches, also while recording, and Control Option with the number works from other apps. The Screen menu and the right-click menu have the same list.
- Swap sides puts you on the other side. Fill now also works where the screen is next to you.
- The Screen row in the editor has all of them, for any take with a screen, also one where you never switched while recording.
- A layout from a newer version no longer stops a take from opening. It shows the closest older one.

## 1.99.18 (2026-12-23)

- Going from Home to Record no longer leaves the camera and the shared screen blank. Since 1.99.6 Home took the picture back as it closed (ARI-999).
- Choosing a camera, or Both, on Home opens Record. Don't use camera stays on Home.

## 1.99.17 (2026-12-23)

- Edit, move and delete ideas in the app: three dots on each idea on Home and in Ideas, a right-click, and Delete on its page. The files in the studio folder change with it. A deleted idea goes to the Trash whole, and Put it back returns it.

## 1.99.16 (2026-12-23)

- Only one OpenCam can be open. Opening another copy brings the open one to the front.
- `scripts/bundle.sh` no longer leaves a second OpenCam in `dist`.
- Builds with Xcode 27.3: one line in the editor named a take in a way its compiler no longer accepts. Nothing in the app changes.

## 1.99.15 (2026-12-18)

- Current, Editing, Edited and Done workflow views in the Cutting room and All footage, and Current and Done in Finished videos. Mark a take as posted or reopen it from any of these rooms.

## 1.99.14 (2026-12-18)

- The camera preview waits for an explicit camera selection, Both, or Don't use camera. Camera and microphone status controls show the connected devices and offer selection, turning the preview off and microphone mute.
- Docs: captions have a page of their own, with every control explained by itself and a first lesson for a tour or a tutorial.

## 1.99.13 (2026-12-18)

- Export selected original footage directly from All footage and B-roll into a folder, keeping every recorded part of a continued take.

## 1.99.12 (2026-12-18)

- Clear labeled status controls consolidate AI connections and count configured or explicitly registered external storage. Storage settings lets you register drives.
- The shared camera preview retries an unavailable idle camera automatically and presents available registered camera choices, including two cameras and no camera. Settings, Cameras manages registrations, and a closed or suspended built-in camera is excluded.

## 1.99.11 (2026-12-18)

- Status icons show immediate high-contrast labels beneath the pointer. Footage and Claude clients share one integration symbol.

## 1.99.10 (2026-12-18)

- Home and Record share the camera preview with a single hover control bar, draggable Picture settings, automatic preview wake and the existing idle sleep. The recording name and Project pill sit above the video; script controls live in its own header, which reaches the top beside the picture. (ARI-777)

## 1.99.9 (2026-12-18)

- All footage puts Label, Location, Camera, Status and Sort in one row beside All. Import sits beside the title and opens the video picker.

## 1.99.8 (2026-12-18)

- Home uses the available height for the camera check and right activity panel, groups device controls with the preview, and puts the date in the top status row.

## 1.99.7 (2026-12-18)

- Home has a central camera and mic check, a prompt along the bottom and recent library clips and activity on the right. Persistent status symbols in the upper right link to network, AI, jobs, integrations and drives.

## 1.99.6 (2026-12-17)

- Faster transcript edits, zooming and scrubbing in the Cutting room, especially on long takes with hundreds of cuts.

## 1.99.4 (2026-12-17)

- Continue Recording and Go to Cut after an interrupted take. The Cutting room timeline + opens the full Recorder with the existing take selected, ready to append when you press Continue Recording. Live marks, splits and paused playback work on the new part.

## 1.99.3 (2026-12-17)

- Vertical screen sharing uses a full-width screen and camera split. Drag the divider to resize the panels, drag either panel across it to swap them, and double-click to reframe the screen or camera inside its panel. Right-click and choose Reset Size to fit again. Option-double-click adds a note while recording in this layout.

## 1.99.2 (2026-12-17)

- Every notification banner has a close button, with optional actions and settings links. The 4K reminder stays dismissed for the same camera and picture size.

## 1.99.1 (2026-12-17)

- The Overlays tab is always there, so you can add captions whenever you want. With no notes, it tells you to add one before asking Claude to make overlays.
- Jobs includes AI runs across OpenCam and Footage, including Frame expansion. Filter by process, type, tools, skills, take, rating and training stage. Each page lists tool and skill locations and takes Good or Bad feedback with an optional note.

## 1.99 (2026-12-17)

- All footage shows the full recorded length of a take you continued, and plays all its recorded parts in order.
- Claude app settings backups have unique names, so rapid connection changes keep every backup.
- Delete an original OpenCam take right from All footage. It asks the same question as the Cutting room, with Put it back and the choice to delete copies in Footage too.
- Frame expansion now asks the AI to follow your position, scale and perspective. It can close, crop or skip the laptop and show only the part of the mic that fits the shot.
- Split a caption, and take a word out. Right-click a caption, on the picture, its bar or its chip (or open Split in its panel): Split at Playhead, Split Before a word, or Delete Word. Each part is a caption of its own, and the rest stays. Undo joins them again. Your recording is never changed.
- Pictures can go over captions. Right-click a picture, B-roll, graphic or caption (or open Order in its panel): Bring Forward, Send Backward, Bring to Front, Send to Back. B-roll, pictures, graphics and captions now share one order, saved as `z` on each layer. Zooms stay under all and a transition over all. The preview and the export use the same order.
- Layers made before this one are drawn as they were.

## 1.98 (2026-12-17)

- A new caption style, Fun, from the designer page: handwriting (Caveat) in white, and the words that matter in a gold marker (Permanent Marker) (ARI-744).
- Change the colors of any caption style: one color for most words, one for the words that matter. In the Overlays tab for new captions and Change All, and in a caption's own panel. In Soft pill the second one is the pill's.
- Reset to Style Colors goes back. Captions that are there already look as they did.
- For agents: `set_layers` takes `textColor` and `accentColor`.

## 1.97 (2026-12-17)

- What's new in OpenCam: a guide with a page and a small picture for each change of the last versions, and how to work now. Project folders, the editor's handles and folding side panel, the Footage panel and dropping in between or on top, the archive, versions, notes while recording, how to plan an edit with notes, Make Overlays, reviewing and changing a job, and one-word captions with your own style.
- It opens by itself once, after the tour, in place of the How to card. Help, What's New in OpenCam, Settings, General and the How to card's What's new open it again. The arrow keys page through it, and Esc closes it.
- The guide also covers smaller notes (1.94), downloads from any public page (1.95), sounds (1.92) and caption placement (1.96).

## 1.96 (2026-12-17)

- Captions go where you want them. Pick a Place in the Overlays tab: Smart, Bottom, Middle, Top, Left of me or Right of me. It works with Add Captions and Change All (ARI-732).
- Smart finds your face in the video, on this Mac. The words go just under your chin, or beside your head where there is more room, and never over your face or another picture.
- Put All Captions Here: drag one caption where you want it, right-click it, and every caption goes there. One Undo takes it back. Place, in the same menu, moves only that one.
- Captions that are there already stay where they are until you pick a place.
- For agents: `place_captions` moves all captions or some, and OpenCam works out where they go.

## 1.95 (2026-12-17)

- Jobs can use the whole public internet. Claude can open any page and download any picture, video or sound for your video, and tries another site when one doesn't work (ARI-734).
- Nothing can be sent: no uploads, posts, forms or sign-ins. OpenCam does every download itself, without your cookies, and keeps a list of every address. Your recordings stay on this Mac.
- Films can be taken from YouTube, X, TikTok, Instagram, Vimeo and Reddit, with `yt-dlp`.
- For agents in a job: `download`.

## 1.94 (2026-12-17)

- Make a note as small as you like and put it at the side: drag a corner, or now a side too. Words that don't fit scroll in the box. Its size is saved with the note (ARI-735).
- A note with many words never covers the picture by itself anymore. It grows to a bit under half the picture's height, and scrolls from there. Older notes too.
- Drag a note right after you place it, while you type in it, by its edge or the small grip at its top. Before, it moved only once the typing was over. Its dots resize it then too.
- A long note that had grown as tall as the picture could not be dragged up or down. It can now.
- While recording, the box you type in and the label of a note can be dragged too.

## 1.92 (2026-12-17)

- Ask for a sound in a note, like a line someone is known for, and Claude gets the real one from Myinstants, YouTube or a link. OpenCam fetches it, keeps only the words you asked for, and listens to it to check (ARI-722).
- Sounds come at an even loudness, without silence around them. Claude measures how loud one is against your voice in the finished video before it can finish.
- A job no longer stops when Claude Code's sign-in has to be renewed, which happens every few hours. OpenCam renews it and the job goes on. The same goes for questions on Home.
- `scripts/setup-ai.sh` gets `yt-dlp`, which takes the sound out of a video on YouTube and other places.

## 1.91 (2026-12-17)

- Captions come one word at a time, as you say them, and never as a sentence. Or pick Rows: up to five, one word each, that build up as you talk (ARI-721).
- Small, Medium or Large, in four styles with their own fonts: Editorial, Magazine, Soft pill and Warm serif.
- Words that matter are larger: numbers, power words, and the ones you put between *stars*.
- Add Captions, in the Overlays tab, puts them on everything you say. Change All gives them another look in one click.
- For agents: `show` and `size` on a caption.

## 1.90 (2026-12-17)

- Drop footage where your take is split, or at its start or end, and it goes in between. Everything after it plays later. Anywhere else on the timeline it lies on top, as before (ARI-720).
- While you drag, the timeline shows which one it will be: a yellow line with Goes in between, or a dashed outline with Lies on top.
- What goes in between plays for its own length with its own sound, and a picture for 10 seconds. A GIF plays through once. Trim, move, split or delete it like any part. One Undo takes it out again.
- It shows as it is: the take's color, mirroring and expanded frame are not put on it, and its silences are not cut as pauses.
- An export stops and says so when the real file of such a part isn't there, as it does for layers.

## 1.89 (2026-12-17)

- Ask for a GIF or a meme in a note, and Claude gets the real one from GIPHY, Tenor or the web. It moves on your video, and plays again until the note ends (ARI-715).
- A GIF you add yourself moves too. Before, it stood still on its first picture. See-through parts stay see-through.
- Say what to change works again: clicks in the box and on its arrow never got through. The same went for the box where you answer Claude. If Claude can't start, it says why under the box, and what you typed stays.
- A change to overlays is made on your take: Claude moves or remakes what you said, and leaves the rest.
- In Jobs and on Home, a job with overlays shows a frame of your video with them on it, with a short title like "Overlays on Return in motion". Jobs from before this version do too.
- Home shows the whole frame of a wide video under To review. It used to cut the sides off, and the overlays with them.
- For agents: `get_gif`.

## 1.88 (2026-12-17)

- Versions of a film. Click Save version at the top of an open take, or press Cmd S, and everything you did is kept: cuts, notes, layers, color, sound, the frame and added parts (ARI-717).
- The menu beside it lists your versions with their names and times. Click one to open it. What you changed since is saved first, so nothing is lost. Rename and delete are there too.
- A take says how many versions it has, like 3 versions, in All footage and in the Cutting room.
- Clean up unused parts leaves every recording that a saved version needs.
- For agents: `list_versions`, `save_version` and `switch_version`.

## 1.87 (2026-12-17)

- The handles that resize the editor are easy to see: between the words and the video, between the video and Footage, and above the timeline. They light up under the mouse and while you drag, and there is more room to grab them (ARI-718).
- Double-click the handle above the timeline for its usual height, as with the others.
- In a small window the Footage panel covered its own handle. It no longer does.

## 1.86 (2026-12-17)

- Projects are folders across the top of the Cutting room: All Takes, Unsorted and each project, with how many takes are in it. Click one to see its takes. The small project button there is gone; Record still has it.
- All Takes lists every take in every project, newest first, and each card says which project it is in. New takes still go to the project you picked.
- Drag a take onto a folder to move it there. With several selected, dragging one of them moves them all. Move back undoes it.
- Right-click a folder to rename it, show it in Finder or move it to the Trash. New Project is at the end of the row.

## 1.85 (2026-12-17)

- Transition is a tag for notes, with four styles: Bar door, Fade, Blur and Push in. OpenCam draws it over the whole finished frame, in any shape, on top of everything, for exactly as long as the note. Use now puts it on at once, and Make Overlays does it with the rest (ARI-715).
- Claude shows real posts. It takes a sharp picture of a post on X, TikTok or LinkedIn, or of a web page, without an account. It says so when a post is gone, and makes no stand-in.
- A job can't finish before it has looked at your video with its overlays on it. OpenCam also checks by itself for soft pictures, graphics that don't cover the frame and overlays that a note hides. What is left over is in the job's summary, whatever Claude says.
- Claude can't lay anything that no note asked for, unless you wrote notes for the whole video.
- The job's page plays your take with the overlays on it and says how many there are, with Open in Cutting room. It no longer says that no video was made.
- For agents: `check_layers` and `capture_post`, and the layer kind `transition`.

## 1.84 (2026-12-17)

- An archive is never mixed in with your footage. It has its own line above the clips in All footage, B-roll, Photos, the editor's Footage panel and Import from Footage. Click it to see what is in it (ARI-716).
- A drive that isn't plugged in says Not connected and can't be opened. Nothing on it shows: no clips, photos, tags or counts, also not in search or on Home. Plug it in and it comes back by itself.
- A clip that is in a video already, on a drive that isn't plugged in, says Not connected under In this video.
- Claude's search of your footage leaves out clips on a drive that isn't plugged in, since they would lay an empty picture over the video.

## 1.83 (2026-12-17)

- The Footage panel is mostly clips. The help is behind a ? at its top, the tags are one row that scrolls sideways, and the line that said what is covered is gone. Cover is on the clip's picture, and a running job is one line (ARI-713).
- Nothing fits? Make one is the sparkles button beside the search.
- Drag the handles between the words, the video and the Footage panel to resize them. The sizes stay from take to take. Double-click a handle for the usual size.
- The warning that the camera offers less than 4K is gone. If the camera does have 4K and isn't using it, only Record says so.

## 1.82 (2026-12-16)

- When Claude makes an overlay for a note, that note goes away. Before, it stayed on the picture, right on top of the overlay, so a finished job looked like it had done nothing (ARI-714).
- A note Claude didn't do stays. Undo, or Take back all, brings the others back.
- The Overlays tab stays when all notes are done, and says how many became overlays.
- For agents: `get_notes` gives each note's id, and a layer in `set_layers` can say which `note` it was made for.

## 1.80 (2026-12-16)

- Make Overlays has one way: Claude makes only what your notes ask for, as layers on the take. The choice between that and a message with the finished video is gone (ARI-710).
- Before it starts, What Claude will get shows every note with its time, tag, words, link and place, and the notes for the whole video. Notes with nothing on them, or in a part you cut, are marked and not sent. Exact Message shows the words that are sent.
- A note's tag, link and place are now in the message itself. Before, only its time and words were, and an unfilled notes template was sent as if you wrote it.
- If background work is off, Start turns it on and says so. Without Claude Code on the Mac, it says so and nothing starts.
- Copy Finished Video for Claude is its own line under Export.

## 1.79 (2026-12-16)

- Drop a picture or a video on the picture or the timeline of an open take, and it shows there. A picture shows for 10 seconds. Move, resize and trim it like any layer (ARI-705).
- What you drop is copied once into the project's assets. Assets is a new tab in the Footage panel, and you can drag from it again.
- The Footage panel opens from Footage at the top, in place of B-roll above the words, and stays open from take to take.
- The side panel on the left folds to icons, with a button beside the app's name or Ctrl Cmd S, and stays that way. The name of the icon under the mouse shows at once.
- With a take open, files dropped beside the picture go to the assets. Before, a video became a take of its own.

## 1.78 (2026-12-16)

- Make Overlays never goes quiet. With Let Claude work in the background off, it made a finished video and copied a message, said only "Copied", and nothing showed up in Jobs. Now it asks: Turn On and Make, or Copy for Claude Instead (ARI-707).
- When a job starts, a line at the top says so, with Open in Jobs.
- Without Claude Code on the Mac, it says so before it gets the video ready. While a take is opening or its voice is being cleaned, a click says what it waits for.

## 1.77 (2026-12-16)

- Double-click the picture while you record to write a note right there. Recording goes on, the recording keys wait while you type, and the note is in the take when you open it. It also works while the take is paused, and the notes are kept if the app stops in the middle of a take (ARI-706).
- End now ends a note at that moment of the take. It is on the card while you type, and on the small label the note leaves on the picture.
- In the editor, End here is on the note's card, beside where it goes. It is dimmed until the playhead is past the note's start.
- Shift Enter starts a new line in a note, as How to always said. It was keeping the note instead.

## 1.75 (2026-12-16)

- The box on Home takes a take, a clip or a file. Pick one under Attach, or drag it in. A job with a take works in that take's project, may edit that take, and its video goes in the take's exports (ARI-689).
- A question gets its answer right under the box, as it is written, with what Claude looked at. Claude can only look: it can't run programs, change files or go on the web. It doesn't need jobs to be on. Make it a job gives the same question more time.
- Clips and takes that Claude finds are shown as pictures with the moment and why, in an answer and on a job's page. A click opens one there.
- Jobs say in plain words when they search your footage, lay layers, ask for a clip or look at ideas.
- A job that was only asked something answers in its summary, and doesn't make a file for it.

## 1.74 (2026-12-16)

- One studio folder. OpenCam makes the folders for ideas, skills, styles and logs, and asks once where they should go, when it first opens. Also in Settings, Content (ARI-680).
- A folder that has these stages already is used as it is. The question lists what will be added before anything is made, and nothing is ever replaced.
- The layout follows ICM, the Interpretable Context Methodology: each step has a short CONTEXT.md that says what to read, what to do and what to leave there, so any AI program can work in the folder. How to explains it.
- Every job that ends leaves a page in the studio's `logs`: what was asked, each step, the files, the cost and what came out, without passwords and keys.
- Jobs read `_config`, where you write how you sound and your rules.

## 1.73 (2026-12-16)

- Footage is part of OpenCam. The tool that copies your camera's card, checks every copy and describes your clips is in `Footage/`, under the same license (ARI-657).
- `scripts/setup-ai.sh` installs Footage too. It asks what your drive is called, and if the Library should open when a card is plugged in. It also works for people who only downloaded the app.
- If Footage isn't on the Mac, Settings, AI, Footage links to how to get it.
- Footage leaves the camera's card alone unless you say otherwise: `clear_cards = true` in `~/.footage/config.toml` deletes a clip from the card once its copy on the drive checks out. Before, it always did.
- Footage can move files to the Trash on macOS 14, through Finder.
- The downloaded app has the room pictures, so Frame expansion works in it. It no longer has the folder names of the Mac it was built on (ARI-510).

## 1.72 (2026-12-16)

- Free the Cam is now OpenCam: the app, its window, menus, help and docs (ARI-652).
- A new icon: a glass camera on a blue to orange sky.
- An update renames the app's file by itself, once. Takes, settings, keys, expansions and everything else the app saved stay where they were, so their folder in Application Support still has the old name.
- Claude Code and the Claude app, if you connected them, are moved to the new name the first time it opens. Start a new Claude session after that.
- The program for Claude is now `opencam-mcp`, and its tools start with `mcp__opencam__`.
- The code is at github.com/theopencam/opencam. The old links still work.
- The README pictures show OpenCam 1.72.

## 1.71 (2026-12-16)

- Home, Ideas, Skills and Styles: four new rooms, read from folders you pick in Settings, Content. Each gets a row in the sidebar once there is something to show. The app opens at Home if Home had something last time, else at Record as before. Home also has the Library's new clips and your jobs: what is being worked on, what has a question, and what is ready to look at.
- What you type in Home's box starts a job. So do Use it on a skill, Use this style, and Start an edit on an idea, which gives Claude the idea with its takes and clips. If jobs are off, the app says so there, with Open Settings, and keeps your words.
- A job without a skill is told which skills you have, and picks one. It can read those folders, and no others of yours.
- A skill's page lists the last jobs that used it.
- An idea is your own Markdown file. The app changes only the lines it has to, gives it a permanent id the first time it saves something to it, and never deletes one. What is in it: FORMAT.md, An idea.
- A title written as a heading at the top of an idea's file is the title only, not the start of the thought too. A new title changes that heading.
- If an idea's folder goes away while you write, your words stay on the page with the reason, and are saved when it is back.
- Claude can list, read and add ideas. Changing or moving one needs Let agents edit directly.
- A script that has no file yet can be edited in the script panel without losing its words.

## 1.70 (2026-12-16)

- B-roll while you edit. B-roll, above the words, opens your library beside them. Drag a clip onto a sentence, or click Cover, and it lies over it while you keep talking. Swap it, trim it, undo it. The take holds the clip's id, never a copy or a path. An export names the drive to plug in before it starts.
- Used in: a clip says which takes it lies over, and Not used yet is right. Needs a Footage with `footage used`. With an older one, covering works and Used in stays as it was.
- Nothing fits? Make one: say what a clip should show, see its likely cost, and a job makes it with Kling 3.0 from KIE and your own key, then lays it over the same words. Marked Made by AI, kept in the Library to use again, with Make Another.
- For Claude: `search_footage` finds your own clips, without saying where the files are, and is meant to come first. Inside a job, `make_clip` asks the app for a clip. The app checks the job's limit before anything is bought.
- Make Overlays starts a job when Let Claude work in the background is on, and lays each piece on the take. Off, it copies a message for Claude, as before. Who added a layer links to its job.

## 1.69 (2026-12-16)

- Layers: zooms, captions, B-roll, pictures, graphics and sounds over a take, each its own piece. They are chips in the words, rows under the timeline and outlines on the picture. Click one to move, trim, resize, change or delete it.
- Take back all, in Items and in the panel, removes everything one job added in one step.
- `get_layers` and `set_layers` for Claude, under Let agents edit directly. Files come only from the job's own folder.
- Clips with a see-through background (ProRes 4444 or HEVC with alpha) are drawn over the take the same in the preview and the export.
- An export stops, and says which layer and what to do, when a layer's file is missing. It never uses a small preview copy.
- `timeline.layers` is in the take's document, with a copy in `<take>.layers.json` because older versions drop it.
- B-roll from the footage library shows as missing until the library panel is in (ARI-635).

## 1.68 (2026-12-15)

- Settings, AI, Footage: what Claude is told about every clip, to read and change, with Reset to default, which Claude does it, and a switch each for writing down what is said and for describing (ARI-653). Footage follows it also while the app is closed. Needs a Footage with `footage ai`.
- Claude Sonnet describes your footage, not Haiku, unless you pick another.
- `docs/AI.md` lists every AI the app can use, what it is for, what is sent and how to get it. `scripts/setup-ai.sh` shows what is missing on a Mac and gets it after a yes.
- Settings, AI, By itself: every AI step that runs without a click, with its switch.
- A clip's title and description are boxes with a name above them. They could be changed before, but nothing showed it. Right-click a clip and choose Edit Title and Description to go straight there.
- Describe Again with Claude, on a clip's page and in its menu, writes its title, description and sections again. What you typed yourself stays. Needs a Footage with `footage describe`.

## 1.67 (2026-12-15)

- Jobs. Claude can make something from your takes in the background, and a new room shows all of it: what is working, what needs you, every step, every file and what it cost. Say what to change and it makes a new version. Off until you turn on Let Claude work in the background, in Settings, AI, Overlays. It needs Claude Code.
- A job runs inside macOS's sandbox. It writes only in its own folder, can't change a recording, reaches only Claude's service and a few places for icons and fonts, and can't read passwords. If the sandbox can't be made, the job doesn't start.
- Two jobs at once, one render at a time, and no render while you record.
- AI programs get `start_job`, `log_step`, `may_spend`, `ask_person`, `finish_job`, `list_jobs` and `get_job`, so what a session of your own makes shows up in Jobs too.
- What you ask to change in a job is kept as a lesson for its skill, in the Training folder, `jobs/`.

## 1.66 (2026-12-15)

- The Library: everything you filmed, in the app. All footage, B-roll, Finished videos and Photos, on the left, or with `Cmd+L`. Play a clip, read what was said, search for a word and land where it was said, change titles, sections, tags, status and idea, and move, archive or delete with a question first. Needs a Footage with `footage edit`, `move`, `delete`, `photos` and `drives`. Without Footage it has your takes and finished videos.
- With the drives unplugged, clips play from Footage's previews on this Mac.
- Plugging in a camera's card opens the Library and says what is being copied, where it used to open a page in the browser. Never during a take: it waits. The app now answers to `freethecam://library`.

## 1.65 (2026-12-15)

- A new look for the whole app (ARI-641): a wallpaper behind the window, and glass panels on it. The camera's picture is never tinted or covered by it.
- A sidebar on the left with two rooms, Record and Cutting room, your last take, How to and Settings. The gear and the takes list at the side are gone from the old places.
- The Cutting room is where your takes are: a tall card each, with its length, and which version of the finished video it is at. The arrow keys move between them, Return opens one, and R starts a new recording.
- In the editor the words are beside the picture, and Transcript is the first tab. Play, the frame, Original, Show cuts and My cuts are under the picture. Export is at the top.
- Settings, Look has the wallpaper: Dusk, Dune, Night, or a picture of yours. Free the Cam keeps its own copy of your picture.
- Words on glass can be read over any wallpaper, also a white photo. Reduce Transparency, Increase Contrast and Reduce Motion in System Settings are followed.
- The README starts with the problem the app solves, says what each feature gets you in one line, and has pictures of the new look and from the launch film (ARI-648).
- Free the Cam is now called OpenCam. The README and the GitHub address are changed, and old links still work. The app itself still says Free the Cam, and changes in a later version.

## 1.64 (2026-12-15)

- If you have Footage, it lists your takes where they are, so you can search them with your other clips (ARI-639). Nothing is copied, and Footage can't move or delete a take. It keeps up when a take is recorded, renamed, moved or trashed. To describe a take, Footage sends its words and four pictures to Claude. The switch is List takes in Footage, in Settings. Needs a Footage with `footage takes`.
- The old switch is called Copy every take to Footage now, and is still off unless you turned it on.

## 1.63 (2026-12-15)

- Import from Footage asks Footage for its list of clips, where it used to read Footage's own files. A change inside Footage can no longer empty the list. Nothing looks different. Needs a Footage with `footage clips`; an older one is read the old way (ARI-633).

## 1.62 (2026-12-15)

- Frame expansion for vertical takes (ARI-626). On a take framed vertical, Frame expansion keeps the video vertical and paints the AI scene above and below your camera, in the editor and in export. The camera is cut in at its sides by the size: Small shows all of it, Medium the middle 4:3, Large the middle square. A horizontal expansion is made again for a vertical take, and the other way round.
- The AI settings page, Frame expansion, shows what KIE is told for a vertical take.
- `room.json` has `tall` for a vertical expansion. Horizontal ones are written as before.

## 1.61 (2026-12-15)

- An iPhone's 0.5x and 1x now hold. The app tells the phone its lens again after the camera starts or comes back from a pause, and clicking the filled-in button does too. Before, 0.5x could stay filled in over a closer picture (ARI-610).

## 1.60 (2026-12-15)

- Whatever happens while you record, the take is saved up to that moment (ARI-623). If the app or the Mac stops, the next start finishes the take, puts it in the list and says how long it is. At most about half a second is missing, where it used to be up to 2 seconds. A power cut can cost up to the last 5 seconds or so.
- If the camera freezes while you talk, your sound goes on in the video, with the last picture held. Before, the video ended where the picture did. A message says so, with Stop and save.
- If the mic goes quiet while the camera goes on, the video keeps being saved, and a message says your voice isn't recorded. Before, a crash after that lost everything since the mic stopped, and nothing said so.
- If neither picture nor sound arrives for 10 seconds, the take is stopped and saved.
- If the Mac goes to sleep during a take, it is stopped and saved first.
- Quitting right after recording into an older take waits until the new part is in it, up to 10 seconds.
- A take that ends because its disk is full or gone says how long it really is.

## 1.59 (2026-12-15)

- Color, Highlights below 0 brings a blown-out lamp or window down as one soft glow. Before, pure white hardly moved while the rest went grey, which left a patch with a bright rim (ARI-627).
- Moody blue no longer draws a yellow-green ring around a bright lamp. Takes already on Moody blue, or with Highlights below 0, look a little different in their brightest parts.

## 1.58 (2026-12-15)

- A raw package's edit files for Final Cut Pro, DaVinci Resolve and Premiere Pro now fill your frame with the camera. Before, a vertical take opened as the whole 4:3 picture with bars (ARI-625).
- A raw package no longer says Exported when it is done. It says the raw files are saved and that it is not the finished video. The Export menu and the README in the package say so too.

## 1.57 (2026-12-15)

- Clean up and Pauses no longer leave little empty pieces. With a transcript, a faint, short noise where nobody speaks counts as silence, so a long silence with ticks in it is one pause (ARI-622).
- A pause next to a filler or repeat that was cut leaves no silent scrap between the two cuts. Nor does one at the end of a take.

## 1.56 (2026-12-15)

- Scrap pressed again always cuts a sentence that was not cut yet. It goes past parts that are already red, so it no longer gets stuck on them after you said something again and scrapped that too.
- Pressing Scrap quickly keeps going back, also when you are still finishing a word or the room is noisy. Before, any sound started a new cut over the same sentence.
- Cuts that overlap are one red on the recording bar, not a darker red. With everything before it cut, Scrap says Nothing left to cut.

## 1.55 (2026-12-14)

- Picture, with an iPhone that has two lenses: a 0.5x button for its wider lens. Before, nothing in the app could choose it (ARI-610).
- Picture, Zoom: the Wide button is now 1x, and the zoom you are on is filled in instead of greyed out.

## 1.54 (2026-12-13)

- Settings, AI, Frame expansion: Uses (KIE) and Model, GPT Image 2.6 (the default) or Nano Banana 3. Both paint only around your frame. Each expansion keeps the model it was made with.
- Higgsfield is not offered: its image models for apps take no mask, so they redraw the frame and the video would not line up with the room.

## 1.53 (2026-12-13)

- Overlays: the last stage of editing has its own name. Claude adds captions, logos, graphics, b-roll and sound effects on top of the finished cut, as the notes ask.
- An Overlays tab at the right of the editor, once a take has a note: the notes in time order, Make Overlays with Claude, and what Claude made, to play with its caption to copy. Right-click Note, Overlays... opens it.
- Copy Finished Video for Claude is now Make Overlays with Claude. The message points Claude at your instructions and lessons, and asks it to save its result as `<take>_overlays_vN` with `caption.md`, which shows under Exports.
- Settings, AI, Claude edit is now Overlays, with Your instructions and Lessons, two files in the Training folder. Claude adds every note you give on a result to the lessons.

## 1.52 (2026-12-13)

- The line under Clean up says when the Ollama you picked isn't open (Uses Ollama, which isn't open), instead of Apple's AI.
- The note after a clean up names only the AIs that read: with fillers and repeats off, only Clean up's AI; with only pauses, none.
- The note and the run log show each page's own Ollama model when Clean up and Fillers and repeats pick different ones.

## 1.51 (2026-12-13)

- The AI settings have a list on the left: Connections, About you, Clean up, Fillers and repeats, Scripts, Transcripts, Frame expansion, Claude edit and Learning. Every gear next to an AI feature opens its own page.
- Connections is the one place to connect Claude (plan or API key), ChatGPT, Ollama and KIE, and shows whether each is connected. Default AI there is what every feature uses unless its page picks another. With nothing connected, Apple's AI is used for what it can do.
- Clean up, Fillers and repeats, and Scripts each pick their own AI and model, listing only what is connected. Slips and the general read go to Clean up's AI, fillers and what was said twice to Fillers and repeats'. The note and the run log name each.
- Scripts can be written with ChatGPT. With no pick they never go to the Claude key unless it was picked.
- An Ollama you picked that isn't open says so and never falls to an AI that sends your words. A find by itself only sends with an AI you picked or used once.
- Each feature's instructions sit on its own page. The frame expansion prompt moved from Options to Settings, AI, Frame expansion, and Options links to it.
- Learning has Learn from my edits and a new Learn from my scripts switch: off, your ratings and the scripts you trained on are not sent. The Training data folder (Show in Finder, Export, Clear) is on that page too.

## 1.50 (2026-12-13)

- Training data: one folder on this Mac, `~/Library/Application Support/Free the Cam/Training/`, for everything the AI features learn from you, with a folder for each: `scripts/` (every script run, and your Good and Bad ratings), `clean-up/` (your decisions about Clean up's finds) and `frame-expansion/` (what you said is off with a room). A README in it says what every file is.
- Settings, AI, Training data: Show in Finder, Export... (copies the whole folder to a place you pick, with the script runs as one .jsonl file) and Clear... (moves everything but the README to the Trash). It replaces Export Training Data..., which had only the scripts.
- Ratings are always in `scripts/ratings.md`, never in your content library's `_Playbook`. Styles and audiences stay in the library.
- Clean up decisions past the size limit move to `clean-up/older.jsonl` instead of being dropped. Prompts still read only the newest. Clear under Learn from my edits moves both to the Trash.
- Your ratings moved out of your content library's `_Playbook/script-feedback.md` into `Training/scripts/ratings.md`. The old file goes to the Trash after it is merged, so anything else that read it will not find it.
- What older versions wrote elsewhere (the Generations folder, both ratings files, learning.jsonl in the logs folder, and Room feedback) is moved in when the app starts. A rating file you had is merged, without duplicates, and its old file goes to the Trash. Anything that can't be moved stays and is tried again next time.

## 1.49 (2026-12-13)

- Editor: the Color and Sound buttons are gone from the bottom bar. Both are tabs at the top right.
- Editor: every button from Cut in to Export is now one size, bigger, with its full name. They are no longer cut to "Cu..." and "Rec...". In a small window they go onto two lines.

## 1.48 (2026-12-13)

- Save to Media is now Save To: your go-to folders, last used first, in one click. Other Folder... adds one. Clear List empties it. The folder you used before is the first on the list.
- Exports is one menu: click an export to play it, Copy Caption sits right under it, Show in Finder at the bottom.
- Fix Stretched Picture is only on the picture in the editor, not in the take's menu.
- Send to Footage is gone from the menus and the editor. The switch in Settings still sends every take.

## 1.47 (2026-12-12)

- Paused: Show cuts on the recording bar. Turn it off to see only what stays. The cuts are still there.
- Paused, a new take is a small editor. Space plays it back where the camera was, from where you click on the bar. Continue recording (Return) records again at the end. S splits, Don't cut brings a cut back, H shows or hides the cuts. Clicking an older part of the bar while recording pauses.
- Scrap pressed again keeps going back a sentence at a time, as far as the start of the take, until you say something new. The bar zooms out to show where the cut starts.
- With nothing clicked, S splits at the end of the take, and the split shows on the bar once recording continues.
- Splits, and cuts or splits you took away while recording, are saved with the take. A cut you took away opens in the editor as a cut that is off. Nothing you take away is thrown away.
- Paused, Delete brings back only a cut you clicked. Pressing it twice, or holding it, no longer cuts a part and then brings it straight back.
- Paused, Space after playing to the end plays your last sentence again, and a click in the last second or two plays from just before it, never from 0:00.
- Follow Voice ignores a paused take playing back, so watching it never moves the script past the line you mean to redo. Paused and not playing, it still listens.
- Scrap pressed again starts a new cut once you have started speaking again, even before your words are written out.

- Paused playback shows in the camera's place, mirrored, zoomed and framed like the live picture, so nothing jumps when it starts. A screen in the picture stays live.

## 1.46 (2026-12-12)

- Exports, in a take's right-click and "..." menu: everything exported from that take, newest first, also finished edits Claude left in the project, like a reel. Play it, copy its caption for posting, or show it in Finder. Only there when the take has exports.
- `list_takes` gives Claude each take's video, its exports folder and what is in it, and Claude is told to put a finished edit there as a new numbered folder, never replacing one.
- Any export of a take, also one another program made, moves to another project with the take and goes to the Trash with it.

## 1.45 (2026-12-12)

- Generate Script writes three versions at the same time, a Story, a Cost and a Claim, and shows them under Pick one: side by side, or as A, B and C when the panel is narrow. Use This turns the one you pick into your script and opens it. Discard drops all three. Nothing is written to your scripts folder before you pick, and the other two stay in the generation log. If one or two fail you still get the rest. Generate Again also makes three.
- Long scripts: the three are openings. Use This writes the rest after the one you pick and keeps it word for word. If that fails, the three openings come back.
- Train on this, beside Good and Bad: keeps the script as you left it, what you changed from the version you picked, and your reason. The next scripts are written with up to 3 of your trained scripts as examples, the same type first. It stays on this Mac.
- The generation log holds everything about a run in one file: the three versions and how long each took, the calls that failed, what was picked, each rating and each Train on this, with the app version. Files are named with the time and a short title. A README in the folder says what each field means.
- The three versions show in the side panel even when the script was in the box over the picture or hidden. A rest that gives the opening again no longer puts part 1 in the file twice. The generation log finds a run by its file name instead of reading every file.
- Settings, AI, Scripts has Export Training Data..., which saves every run as one .jsonl file.

## 1.44.1 (2026-12-12)

- Rooms is now Frame expansion. In the Frame menu pick Frame: expanded, then click Expand the Frame in the Expansion tab. Remove expansion takes it off. Your saved ones and takes work as before.

## 1.44 (2026-12-12)

- For engineers: docs/FRAME-EXPANSION.md explains how it works, where the prompt is kept, what goes to KIE, and every file that is part of it.
- Put your take in a bigger room. Pick Frame: room, say what the room looks like, and the AI makes it around your frame. Your own picture is never redrawn. Keep the room, and use it on any take, in any grade. Needs a KIE key, in Settings, AI. A room costs about 25 cents, up to 50 if a picture has to be made again. One still frame of you, with your blurs on it, and your description go to KIE.
- The room's desk starts right at the bottom edge of your frame, so your arms and hands go behind the desk. It is an ordinary desk with corners, and the floor shows beside it.
- The room is built square: straight walls and door frames, a flat ceiling, no fisheye.
- The mic and anything in front of the desk carry on below your frame to the desk.
- Rooms are made with GPT Image 2.6 on KIE, at 4K, with a mask, so the room looks real and your own picture is always the one that shows.
- Every room is your standard room: a walnut desk with your open Cut The Edge MacBook Pro on the left, a notebook and a black Cut The Edge mug on the right, a framed poster, a plant, and a bookcase with a small statue. The walls around you are your own, carried on from your picture. Nothing else is on the desk, and the mic never gets an arm. A room made again for another take keeps them all.
- Of the two rooms made each time, the one that joins your picture best goes on your take first.
- The mic carries on under your picture in one piece, with no line across it, and a doorway at the top of your picture is no longer cut partway.
- Your mic is now a known thing, like the mug and the laptop: under your picture it sits on its slim stand, a thin rod with a small round base and one thin cable. No more long tube, thick stand or thick cable. The AI is told the set that never changes and to show it from your take's exact camera position.
- Fixed the cut across the mic at the bottom of your picture: the laptop and the mic on the desk made the app move everything under your picture up, and the mic lost its knob.
- Prompt, under Options, shows everything the AI is told, and you can change it.
- Give feedback..., beside Remove room: write what is off with a room. It is kept on this Mac with the room's pictures, for the next round of fixes. Nothing is sent.
- The join between your picture and the room moves a little inside your frame where the AI painted over its edge, so no box shows. A mug or laptop on the desk is never cut at the desk line, or by the edge of your frame: if the AI stands one in front of a bottom corner of your picture, it stays whole and stands in front of it.
- The raw package has a `room` folder with the room's picture, its desk, where your picture shows over it, and how it was made.
- No box shows where your frame meets the room. Near the frame, the room takes on the frame's own light at its edge.
- One button, Expand the Room, makes a room for this take and puts you in it at once: no picking, naming or saving. Other version swaps to the second one. Your rooms are kept as Settings: click one and it is put on, free if it fits, or made again for this take with the same desk, about 25 cents.
- Nothing goes to KIE without a click on Expand the Room, Try again, or a setting that has to be made again. Where camera 2 plays, the picture is as without a room. A camera of another shape never shows the person from the session the room was made in.

## 1.43 (unreleased)

- Generate Script has an Audience menu, between Style and Length, when your content library has audiences. Each audience is a file in `_Playbook/script-audiences/`. None is the default and leaves the script as it was. Good and Bad are read back with the same audience first, and Generate Again keeps it.

## 1.42 (unreleased)

- Generate Script, with `Cmd+Shift+N` and in the script menu. Say what it is about or paste a link, pick a type, a style and a length from 30 seconds to 10 minutes, and a script is written and opens ready to read. It is always a new file, never during a take, and long ones come in parts that each stand alone. It uses your Claude plan.
- Generate closes the sheet at once and the script is written in the background. The script panel says "Generating script..." with the step it is on and a Cancel button, in place of the open script, which comes back if the write is cancelled or fails. A failure shows as a red line at the top of the panel with Try Again and Dismiss. Generate Again does the same.
- A link anywhere in what you type is read now, not only one alone on a line. The writer is told to use only what you gave it and to leave a bracketed note where a specific is missing, instead of inventing one.
- Good and Bad above a script that was written for you, with a reason. They are kept in `_Playbook/script-feedback.md`, and the next script takes them into account.
- Copy a style: paste a reel's link or drop its video in, and the script copies how it is written, never its words. Save This Style keeps it in the Style menu. A link needs `yt-dlp` on your Mac.
- Content library folder, in Settings, AI, Scripts. Types and styles are read from it each time and never copied. With no folder, the built-in types are used.
- A reel's words can be pasted as the style to copy. They come before the link and the video, and need no `yt-dlp`.
- Add to Style asks first, sends the style as it stands to be updated, keeps its front matter, and moves the old version to the Trash. Save This Style and Add to Style say Style saved or Style updated, and stop when a take starts.
- With the content library folder gone, ratings and style saves say so and write nothing, instead of making a new folder at the old path.
- A link that isn't a web page with text, such as a PDF, says so and nothing is sent. A dropped file that isn't a video is refused.
- The style file asks for real opening lines and the words a reel leans on and never uses, as the format says.
- Limits: a reel's words to 20,000 characters. Playbook text over 400,000 characters is refused with a message and nothing is sent. YouTube links fetch sound the app can open.
- A generation log. Every script the app writes is kept, with what you put in, what was pulled in, exactly what was sent, what came out and each Good or Bad you gave it, in one file each in `~/Library/Application Support/Free the Cam/Generations`. Settings, AI, Scripts has Show in Finder for it. It stays on this Mac, is never sent anywhere and is never deleted by the app.
- A new script goes in Recent Scripts first, and the app says so when it can't open it right away. A Why you typed is kept when you switch scripts or start a take.

## 1.41.1 (unreleased)

- Zoom can be changed while you record. Picture opens during a take and only Zoom is live; the rest waits. The change is noted at that moment, so the finished video zooms at the same point.
- The Zoom slider sticks to Wide, 1.5x, 2x and 3x, and the left, right, up and down sliders stick to the middle, so they are easy to land on.

## 1.41 (unreleased)

- Zoom, in Picture. Zoom in on the middle of any camera, from 1x to 4x, with sliders to look left, right, up and down. It is kept for each camera, and shows in the preview, the editor and every export. The recording keeps the whole picture at the camera's own size; only the finished video is zoomed. Picture says how much of the camera's picture is shown.
- Desk View is taken out of the camera menus. Moving the camera does the same.
- Camera look is now Wider view (Center Stage) and Video Effects, shown only for a camera that has them.

## 1.40 (2026-12-12)

- Camera look, in Picture. It shows only what the camera in use can do: Center Stage on or off (the wide lens, following you), an iPhone's Desk View as a camera with a way back, and a Video Effects button for the Mac's Studio Light, portrait and reactions panel. A camera that can do none shows nothing. The Mac gives apps no zoom or focus, so there are none.
- An iPhone's Desk View now shows in the camera menus, and can be the second camera.

## 1.39.1 (2026-12-12)

- A camera held sideways but set to send a tall picture puts black bars above and below you, and your picture is small. Free the Cam now sees the bars before you record and sets the same size turned around, so you come through whole and sharp. With you over the screen, the camera box is your picture again, not a tall box with black ends. A message at the top says what changed.

## 1.39 (2026-12-11)

- Moody blue is new: a cool, quiet look. The whole room goes cool, white walls too, colors are soft, blacks stay deep and contrast is gentle. Skin stays warm.
- Takes already on Moody blue show the new look. Nothing else changes.

## 1.38 (2026-12-10)

- Sound, beside Color. Pick a sound and your voice changes, in the editor and in every export. Your recording never changes.
- Bright and even, Lean and Warm come with the app. Make your own from a recording of a voice you like, or save what you set. Rename and delete them with a right-click.
- Use for new takes: every new or imported take starts with that sound.
- The raw package says what sound was set, in `sound.json`, when Remove noise is on. The raw voice has no sound change.
- A part you add or record over gets the same tone change as the rest of the take, even a short one.
- Old sound files are cleaned up as you go, so trying many settings does not fill your disk.
- With Voice off, Sound is off too. Turn Voice on and the sound comes back.
- From a recording reads the first 20 minutes, so a long episode works.
- Sound changes are heard at once. Move a slider while it plays and you hear it as you move; the next 10 seconds are made exactly right away, and more as it plays. Updating shows while the whole voice is made, and exports wait for it.
- Every Sound control answers at once: a click on any sound, Reset, undo and redo, and the first pick from None. Presets are measured ahead when a take opens.
- No click when what plays changes under the playhead: a newer sound, undo, Voice off or a peek crossfade over 10 ms. While it plays, the whole voice takes over at the next pause or jump, and the voice still playing is never removed.
- A newer sound change stops the one being made, so changes never queue up.
- Tests no longer leave files in your Library; the old ones were moved to the Trash.
- Camera settings says why an Osmo shows no 2.7K or 3K: over USB it sends only 720p, 1080p or 4K, wide or tall. Use its card switches to recording on the Osmo's own card.
- 4K takes are under half the size: HEVC is now about 190 MB a minute instead of 450, and looks the same for talking to camera. The second camera too. The old size is HEVC, most detail, in Settings.
- Looking for hums in the sound is faster, and the finds it holds up come in sooner. Two finder tests that failed on a busy Mac now wait for the finder and fail cleanly.
- Now true for every test: the ones that open takes wrote heard words and sound tones into `~/Library/Caches/Recorder`. In a test run that folder is now a temporary one of its own, removed when the run ends. The test files left there were moved to the Trash.

## 1.37 (2026-12-09)

- Color looks professional. The palettes are now looks like a film stock, not a tint: colors get richer or lean the way the look wants, skin stays natural, and bright parts like a lamp roll off softly instead of turning flat. Contrast no longer shifts colors. Same palettes and sliders, and your saved color still opens.

## 1.36 (2026-12-08)

- Retakes are one group. It says "Said 3 times, kept the last". Click a try to hear it, and Keep this one to keep it instead, also after cutting. If the AI thinks an earlier one was better, it tells you but doesn't change it.
- Choose what Clean up runs. Click the gear beside it to turn Repeats, Slips, Fillers or Pauses off, or change how strong each is.
- After Insert, Record over or Keep recording, the app checks the words on both sides. It finds what you said again and sentences that were cut off.
- Tell the AI about you, under Settings, AI. What you write goes along with every AI action. You can also change the instructions, and put them back.
- Learn from my edits. The app keeps what you cut and what you didn't on your Mac. After 20 choices of a kind, a few go to the AI you picked as examples, with the words they're about. Turn it off or clear it under Settings, AI.

## 1.35 (2026-12-08)

- A cleaner Items panel. The numbers show only what is left to cut. What is cut already is under Already cut, with Undo.
- Repeats, pauses, fillers and slips are found by themselves once a take has a transcript. Nothing is cut until you say so. With Claude or ChatGPT, the words are sent by themselves only if you picked that AI or used it once. Turn it off under Settings, AI.
- Don't cut sticks. What you said no to isn't found again.
- Your own cuts are in My cuts, next to Show cuts.
- A tour shows you around the window, the editor and notes. Open it again with Show Tour, in the Help menu.
- How to, under the question mark, starts with everything the app can do.
- Every feature is listed in docs/FEATURES.md, and the README has a part for each.

## 1.34 (2026-12-08)

- Say where a note goes: Full screen, Beside me, On me or You decide. They're under the tags.
- Put a link on a note, to the article or photo you want shown. Click Link under the note.
- Copy Finished Video for Claude also makes a picture of your video for each note, with the note's box drawn on it.
- A very short note lasts at least 2 seconds in exports. Change it in Notes settings.
- Words to get right, under Settings, AI. List names the transcript gets wrong, and they're fixed in every take. If you read from a script, it's used to fix misheard words too.

## 1.33 (2026-12-08)

- Copy Finished Video for Claude, under Export. It hands over the video as you finished it, with your cuts and color in it, your notes timed to it, and what is said. No cut lists and no crossed-out words. The old one is still there as Copy Raw Files for Claude.
- Exports end with the title you gave the video, so you can tell them apart. Exports you already have keep their names.
- Notes for the whole video. Right-click Note and write how the whole video should be edited. Every video starts from your template, which you can read and change at the top. They go to Claude with the video.
- Notes settings. Right-click Note to change the tags and what they mean, add your own, and write the template.

## 1.32 (2026-12-08)

- Clean up and Cut Repeats find much more of what you said twice. The AI you picked now reads the whole take only for that: lines you started over, also in other words, and restarts in the middle of a sentence. It reads each cut again before making it. Your script, if you had one, helps it see what you meant to say.
- Pick the AI model under Settings, AI. ChatGPT and Claude now take more time to think.
- A log shows each clean up: which model read, how long it took, and what it cut and why. Click Show log. It stays on your Mac.

## 1.31 (2026-12-08)

- Crossed out means cut. Some words in the transcript were crossed out but still played, because the speech model had timed them a little off, inside a pause. Words are now lined up with the sound, and removing pauses never crosses out a word.
- Fillers are cut where you say them. A few cuts took out the silence next to the filler instead.
- If another app takes your camera in the middle of a take and changes its picture, the recording keeps its shape and nothing is stretched. A message says so right away, the app tries to get your size back, and a note on the timeline marks the spot.
- Fix Stretched Picture, for a take where that already happened. Move the playhead to where it starts, right-click the picture and choose Fix Stretched Picture, then Wide (16:9) or 4:3.

## 1.30 (2026-12-08)

- Drag anywhere on the timeline to move the playhead. To move a part, a note or a blur, hold Cmd or Shift and drag it.
- Notes wrap while you type, and the box grows, so you always see all of it.
- On the timeline, a note's words stay inside its bar. Point at it to read all of it on a white card, and double-click it to change it.
- Right-click a note, on the picture or on the timeline: End Here ends it at the playhead, and Duplicate makes a copy that starts there.
- Four new tags: Screenshot, Graphic, Sound and Zoom. The tags show under a note you click, and each one says what it means. A tag is never needed.

## 1.29 (2026-12-08)

- Color. Click Color at the bottom and pick a palette: Natural, Golden hour, Teal and orange, Moody blue, Film, Pastel, Earth or Noir. Each one is shown on your own picture. Strength sets how much of it you want.
- Make a palette from a photo. Drop any picture on From a photo, and its colors become a palette you keep. It all happens on your Mac.
- Fix light and color does the basics in one click. With two cameras, camera 2 can be matched to camera 1.
- Sliders, LUT files, your own palettes and color for only one part are under Advanced. Hold \ to see the picture without color.
- Colors stay true in videos with a screen, a mask, a flip or a shape. Their middle tones came out a little too bright before.
- The raw package says what color you chose, with LUT files for your editor. The raw recordings never change. Claude can read and set color over MCP, if agents may edit.

## 1.28 (2026-12-08)

- Record two cameras at once. Click Picture and choose a Second camera. It films at its own full size, without sound, and is added to the take as camera 2. In the editor, press 1 or 2 to choose which one shows.
- A small live picture of camera 2 is in the corner while you record. It's never in your video. If camera 2 fails, the take goes on without it.

## 1.27 (2026-12-08)

- Two camera angles. Right-click a take and choose Add Second Camera, then pick the other camera's video. It's lined up by sound.
- In the editor, press 1 or 2 to choose which camera shows, for the part you clicked or from the playhead to the next switch. An Angle lane under the timeline shows where camera 2 plays. Your voice always stays the mic Free the Cam recorded.

## 1.26 (2026-12-08)

- Write notes on the picture. Double-click it, press W, or click Note, and type what should go there. The video waits while you type and goes on when you press Enter. Drag the note where you want it, and click its X when it should go away. Notes have their own row under the timeline, and a tag if you like: Photo, Logo, Headline, Text or B-roll.
- Every export of a take with notes comes with two files: the notes with their times and places, for programs, and a shot list to read. In the raw package they're also markers in Final Cut Pro. Notes are never in the video's picture.
- Claude can read your notes over MCP, and add some if agents may edit.

## 1.25 (2026-12-08)

- More pauses are found. A click or a lip smack in the middle of a silence no longer hides it.

## 1.24 (2026-12-08)

- Pauses are found in the video as it is now. A silence where two parts meet counts as one pause, so it's no longer missed. The button says how many there are and how long they are, and counts again after every edit.
- A pause can be as short as 0.2 seconds, with a slider or a number you type. Shorten leaves a little of each one, Remove takes it out.
- The top bar is cleaner. Continue recording is only the + at the end of the timeline, or E. Blur is called Masking and is at the bottom with the other tools. Send to Footage is at the right. Clean is called Remove noise.
- A strip above the timeline shows the whole take. Drag its frame to go anywhere when you're zoomed in. Hold Cmd and scroll to zoom where the mouse is.

## 1.23 (2026-12-08)

- Cutting is much simpler. The list has four kinds of cuts: Repeats, Pauses, Fillers and My cuts. A fifth, Slips, shows up only when Clean up or Claude cut something else. Click a cut to hear it. Each cut has one button, Don't cut. The on and off switches, select boxes, Turn on, Turn off, Put back and the Suggested list are gone.
- Clean up cuts right away: repeats, long pauses, fillers and slips, in one click. One Cmd Z brings it all back. Cut repeats and Cut fillers also cut right away.

## 1.22 (2026-12-08)

- When the script is over the picture, it's a box. Drag it anywhere, and drag its corners and edges to make it wider, taller or smaller. It sticks to the sides and the middle, stays where you put it, and is never in your video. Double-click its top bar to put it back.

## 1.21 (2026-12-08)

- When your camera records to its own card, you can always record. If the reference picture doesn't come, for example because the Mac's lid is closed, the take has a black one. No more red warning about a missing picture.
- The reminder to press record on your camera can be dismissed.
- When a newer version is ready on your Mac, a Restart now button switches to it. So does quitting.

## 1.20 (2026-12-07)

- Claude can record for you, over MCP: start, pause, resume and stop. It's off until you turn on Let agents start recordings in the AI settings. The window always comes to the front and counts down from 3, and Esc cancels.
- Claude can import a video you name, as a new take, and attach a camera file to a take. It says how well each part matched. You check it first, unless agents may edit directly and every part is sure.

## 1.19 (2026-12-07)

- Settings has an AI tab with everything about AI: who suggests cuts, what's ready on your Mac, transcripts, and connecting Claude. Every place that uses AI has a button to it.
- The How to card is shorter and in order: Start here in five steps, then Recording, Editing, AI and Saving.

## 1.18 (2026-12-07)

- Transcripts are made by Bark 3, a speech model that keeps your ums and repeats so you can cut them. It's free and runs on your Mac. The first time, it downloads 420 MB.
- Transcripts now work on macOS 15 too, with an Apple chip. Apple's is still there, in Settings.
- Make it again, above the transcript, redoes an older one. Your cuts stay.

## 1.17 (2026-12-07)

- When you delete takes that Footage has too, you pick: Only from Free the Cam, or Delete Everywhere. Everywhere also moves Footage's copies to the Trash, and Put it back brings back both. It needs a Footage with `footage trash`.

## 1.16 (2026-12-07)

- Clean up and Find fillers can use your ChatGPT plan, through Codex, with no API key. Pick it in Settings.
- They can also use your own models in Ollama, free and on this Mac. Ollama is less reliable than Claude or ChatGPT.

## 1.15 (2026-12-07)

- Find fillers understands what you said, instead of using a list of words. It finds ums, stammers, restarts and empty words, gives a reason for each, and leaves "like" alone when you mean it. Light, Normal or Tight.
- It also listens for ums the transcript left out, and cuts where it's quietest. Keep breaths leaves the pause after a filler.
- Clean up and Find fillers can use your Claude plan through Claude Code, with no API key. If Claude Code is on your Mac, that's what they use until you pick something else in Settings. The panel says so before you click.
- Connect, in Settings, sets up Claude Code or the Claude app with one click. Disconnect takes it out.
- Once connected, Claude can cut, put back, star and rename by itself when you ask. Everything it cut is in Items, under Edited by Claude, with one button to undo it all. Turn off Let agents edit directly to have it only suggest.

## 1.14 (2026-12-07)

- The camera and mic are off when you're not recording. Click the picture to turn them on, or press R and recording starts when they're ready.
- Flip Picture: right-click a take to turn its picture around, left to right. Mirror, in the Picture panel, does it for new takes.
- With Camera records to its own card, the Mac's picture is saved small instead of at full size.
- If you record in ProRes, you're asked once whether to switch to HEVC, which takes about a tenth of the space.

## 1.13 (2026-12-07)

- Agents, in Settings: let Claude on your Mac read your transcripts and suggest cuts. They show up in Items, under Suggested, and nothing is cut until you say so.
- Let agents apply cuts directly, also in Settings, is off. Turn it on and Claude can cut too. Undo takes it back.

## 1.12 (2026-12-07)

- Clean up, in Items under Suggested: reads your transcript and suggests what to cut, with a reason for each. Play it, then cut it or keep it.
- Tell it what to cut in your own words, like "cut everything about my dog".
- It uses Apple's AI on this Mac, free and offline. Or Claude, with your own API key, in Settings.

## 1.11 (2026-12-07)

- Find repeats, in Items: finds sentences you said more than once, also when you stopped halfway and started over. It suggests cutting the earlier tries. You can play both, and nothing is cut until you say so.

## 1.10 (2026-12-07)

- Replace Picture with Camera File works with takes you paused while the camera kept running. Each part between pauses is found by its own sound, and you can check and move each one.
- A take that was lined up wrong before says so, with a Line Up Again button. It uses the file that's already attached.
- One message instead of two when a take is waiting for a camera file: Attach, or Not this one. Importing from Footage is in the Import menu.
- A video you imported by mistake can be attached: click Attach on it, or drag it onto the take that's waiting. It isn't copied again. Videos from Finder can be dragged there too.

## 1.9 (2026-12-07)

- While recording or paused, scroll back on the recording bar, zoom in and out, or see the whole take.
- Click an older sentence, or drag over any part, and cut it. Before, only the last thing you said could be reached.

## 1.8 (2026-12-07)

- Camera records to its own card, in the camera menu: record your voice, script and marks here while a camera that isn't plugged in films.
- Those takes say Waiting for camera file. When the clip turns up, on a card, in Footage or imported, Free the Cam offers to attach it.
- Exporting asks first if the camera's file isn't attached yet.

## 1.7 (2026-12-07)

- Import videos: from a camera card, a folder or Footage, or drag them into the window. They're copied, and the originals stay where they are.
- A message when Footage has new clips.
- Replace Picture with Camera File: use what your camera saved on its card in place of the picture recorded here. It's lined up by sound, and your cuts stay.

## 1.6 (2026-12-07)

- Right-click a take, or click its three dots: show it in Finder, save the video to a folder, send it to Footage, move it to another project, or trash it. It works on several at once. Projects have a menu too.
- Moving a take brings its parts along, and Move back undoes it.
- Takes go to Footage only when you send them. A switch in Settings sends every take by itself, and it's off. If sending was on before, it's off now.
- Takes that are in Footage are marked.
- Exporting asks first if it would leave out more than half of what you recorded, and shows what.
- Copy Handoff Prompt for an Agent, in the Export menu.
- Takes with no project are called Unsorted.

## 1.5 (2026-12-07)

- Record over, Insert and Continue recording stay in the editor. The new part grows on the timeline while you record, and goes in when you stop.
- Record over and Insert ask first. You can turn that off.
- Record over starts at the playhead and replaces only as much as you record, whatever is selected.
- Parts you recorded over are drawn at their real length, and the New tags are gone.
- Cancelling moves what you recorded to the Trash, instead of adding a take to the list.

## 1.4.3 (2026-12-07)

- Restart and Cancel recording take your script back to the top.

## 1.4.2 (2026-12-07)

- Buttons for smaller and larger text, in the transcript and above the script. The script can be much smaller than before.
- Deleting a take asks first.
- Select several takes with Cmd-click, Shift-click or Cmd A, and delete them together.

## 1.4.1 (2026-12-07)

- Playing a take in the editor no longer makes the window lag. Drawing it takes about a third of the work it did, and nothing while the video is still.
- Trashing a take also trashes the parts recorded into it, and its saved transcript. The message says how much space that frees.
- If Footage still has a copy on this Mac, the message says so and can show it in Finder.

## 1.4 (2026-12-07)

- Your words show on the recording bar as you talk, on macOS 26.
- Red dashes show what Scrap would cut, before you press it. Press it again to go back another sentence.
- The recording bar looks like the video: a block for each sentence, small pictures, and times. A thin bar below shows the whole take.

## 1.3.3 (2026-12-07)

- Camera settings, beside the mic menu: pick the size, frames a second and type, and see what's arriving and how fast the USB connection is.
- Reconnect camera, and Try a lower setting, when no picture comes in.
- Auto tries a smaller picture when nothing arrives, and says so.

## 1.3.2 (2026-12-07)

- A message when no picture comes from the camera, or macOS interrupts it.
- Copy Camera Details, in the Help menu: the format in use, and the frames that arrive. Also kept in `~/Library/Logs/Recorder/camera.log`.
- When the camera has 4K and a smaller size is picked, the message says so. It said the camera had no 4K.

## 1.3.1 (2026-12-07)

- The Osmo Pocket 3 uses 4K at 30 fps. It was set to 4K at 60, which gives no picture.
- The title bar shows which version is open.

## 1.3 (2026-12-07)

- Drag a part of a take to move it: to the start, the end, or between two others. Right-click for more.
- Duplicate a part, with `Cmd+D` or a right-click. The copy goes right after it.
- Drag a part's left or right edge to make it shorter or longer.
- Hide the cuts on the timeline, with `H` or the Show cuts switch.
- Zoom with a slider, `Cmd +`, `Cmd -` and `Cmd 0`. Drag the handle above the timeline to change its height.
- Cut in, Cut out, Split and Insert now work inside parts you added, moved or copied.

## 1.2.1 (2026-12-07)

- What's new, Settings and Export have their own sections in the How to card.
- This changelog is sorted by version, newest first.
- Back line no longer says Retake.

## 1.2 (2026-12-07)

- Everything fits at any window size, down to 800 by 600.
- Rename a take by clicking its name in the editor.
- The panel at the right is called Items. Pick a type, such as cuts, blurs or stars, and change one or many at once.
- The How to card is grouped into Recording, Editing and Saving. `docs/features` says how each feature must behave, and why.

## 1.1.4 (2026-12-07)

- Continue recording always carries on from the end. To change the middle, use Insert or Record over.
- While you record into a take, you see the new part grow inside it.

## 1.1.3 (2026-12-07)

- Switch to another screen or resize a window while recording, and each one is recorded at its own full size.

## 1.1.2 (2026-12-07)

- Continue recording from the middle of a take asks: add to the end, or record over from there.

## 1.1.1 (2026-12-07)

- Parts you add show their picture and sound on the timeline.

## 1.1 (2026-12-07)

- An app icon.
- Blurs follow the mouse while you drag, resize or draw them, and while you change how they look.
- Right-click a blur to duplicate or delete it. Blurs can be resized from their sides too.
- The edges of cuts and blurs light up when they can be dragged, and show the time while you drag.
- Transcript: a word no longer includes the silence before it, so cutting one cuts only that word.
- Restart and Cancel recording, above the record button. What you throw away goes to the Trash, and Put it back undoes it.
- Trash a take with one click, even while it is being copied or sent. Press R while the last take is being saved, and the next one starts as soon as it can.
- A shared window's box takes the window's own shape, with no black bars. Screens are recorded at every pixel and shrunk more sharply. Fill lets the screen cover the picture.
- Edit the script right where you read it, even while recording. The pop-up window is gone.
- Recording into a take now switches fully to the recorder. Retake is called Record over, and the + at the end of the timeline continues the take.
- Every part of a take is its own block on the timeline, and parts you add take up room there.
- Remove a shared screen with the X on it, or right-click it for more. In the editor, the Screen row changes when and how it shows.

## 1.0 (2026-12-06)

- Recorder v1: native-size camera recording with a separate WAV, pause, mute, teleprompter, voice follow, cut marks, and automatic hand-off to Footage.
- Auto picture size prefers landscape when a camera offers the same size both ways up.
- Added `docs/CAPABILITIES.md`.
- How to card, shown when the app opens and from the question mark at the top left. Tooltips on every control.
- Write and edit scripts in the app, with a recent list.
- Right-click Scrap, Cut in, Cut out or Back line for settings.
- Marks can be moved during a take, by key or by dragging them on the timeline.
- Voice is now Follow Voice, a switch above the script.
- Works without Footage: takes stay on the Mac and the list says so.
- Editor: click a saved take to play it, cut, split, silence, clean the voice, cut long pauses and export. The recording is never changed.
- Takes list shows every saved take with its length, size and folder, sorted into projects.
- The How to card has a section list.
- Retake: redo one part of a take. The new part plays in its place and the original is kept.
- Renamed from Recorder to Free the Cam. Takes and settings stay where they were.
- Insert: record a new part and add it to a take, with nothing cut.
- Choose the recordings folder, and what happens after each take: nothing, copy to a folder, send to Footage, or run a command.
- Edit in the middle of recording: E goes back to edit, and E again keeps recording, as one video.
- Retake records over from any point, for as long as you talk.
- README and How to card: recording and editing should be simple.
- Record your screen while you talk: float it over the camera or put it behind you, move it and switch while recording.
- Horizontal or vertical videos, chosen before recording or later in the editor.
- How to card reorganized: basic controls, screen sharing, marking mistakes, script, Follow Voice, editing, redo and add, takes and saving.
- No more beeps from keys the app does not use.
- Retake, Insert and Keep recording happen inside the editor, after a 3-2-1 countdown. Parts no longer show up as separate takes.
- New takes are saved in project folders (`.ftc`), with one document for each take. Older takes stay where they are and work as before.
- Added `docs/ARCHITECTURE.md`, `docs/FORMAT.md` and `CONTRIBUTING.md`.
- Transcript: read a take as text, cut it by deleting words, find filler words, and search. Made on the Mac, needs macOS 26.
- Choose how long a pause has to be to get cut.
- Blur part of the picture: a box, an oval or a shape you draw, still or moving.
- Undo and redo for everything: edits, retakes, inserted parts, and marks and layouts while recording. 10 steps for each take, kept after you quit.
- Delete removes a part outright. Clean up unused parts moves recordings nothing uses to the Trash.
- Export a raw package: every recording, the transcript, and the cuts for Final Cut Pro, DaVinci Resolve and Premiere Pro.
- The transcript includes parts you add or record over.
- Edits survive a power cut while saving.
- The code is split into parts the compiler keeps apart.
- Tooltips on everything. Press `?` to read more about what the mouse is on.
