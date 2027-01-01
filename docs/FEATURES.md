# Features

Every feature of OpenCam, one line each, grouped by area. This is the tracked list: a new or changed feature updates its line here and its **How to** in the same commit.

**Status.** *Built* means the code is in and automated tests cover it. *Built, checked by hand* means [CAPABILITIES.md](CAPABILITIES.md) records that it was also tried for real. *Planned* means it is on the list and nothing is built. Line by line, with what is not checked yet: [CAPABILITIES.md](CAPABILITIES.md). What changed, by version: [CHANGELOG.md](../CHANGELOG.md). Where the app saves things: [FORMAT.md](FORMAT.md).

Each feature links to its page in [docs/features](features/README.md). The page has the rules, why it works that way, and a short **How to** where there are steps.

## Ideas

| Feature | What it does | Status |
|---|---|---|
| [Product feedback](features/jobs.md) | Queue a suggestion for the nightly service and see its status and release version | Built |
| [Home](features/ideas.md) | The chosen camera is on while Home is open, until you turn it off. A row with the camera, Mic, Add screen, then Record now, Enter studio and Open a room. Record now films right there, with the recording buttons under the picture. Under it the last one or two takes you edited. With the camera off, the takes are big pictures. A prompt below, and jobs, new clips and ideas in a right panel | Tested with a pretend camera, looked at in pictures with made-up takes. Not tried with a real camera |
| [Start a job from Home](features/ideas.md) | The box on Home, Use it, Use this style and Start an edit. Says why when jobs can't start | Built |
| [Attach a take, clip or file](features/ideas.md) | Attach under the box, or drag onto it. A job with a take works in its project and may edit it | Built, what a job gets tested |
| [Ask a question on Home](features/ideas.md) | The answer comes right under the box, with the clips it found as pictures. Claude can only look. Works with background work off. Jobs keeps only run metadata | Built, tested, also once with the real Claude Code |
| [Ideas](features/ideas.md) | Your ideas from your own folders, by stage. Write the thought and the script, move it on, and see what is linked | Works |
| [Edit or delete an idea](features/ideas.md) | The three dots on an idea, on Home and in Ideas: edit, move to another stage, show in Finder, or delete to the Trash with a way back | Built, files tested |
| [Rough take](features/rough-take.md) | Talk an idea through, and get one long take and a few short ones to record, with scripts in your own words. In the bar after you stop and in the take's menu. A take in no project gets one first | Built, tested with made-up AI answers, not yet with a real AI |
| [Lens](features/rough-take.md) | How a rough take is read: Business, Educational, Point of view, or a type or audience of yours. Pick another to get a new set | Built, tested with made-up AI answers |
| [Takes to record](features/ideas.md) | To record in Ideas: a card for each take found in a rough take, the long one first. Open one for its script, scratch pad, links and pictures, and record it | Built, tested, layout checked at 800 by 600 and 1440 by 900 |
| [Hear the original](features/ideas.md) | Click a part of a card's script to play where it was said in the rough take | Built, tested without sound |
| [Older versions of a script](features/ideas.md) | An idea's script keeps the ones before, and any can come back | Built, tested |
| [Script or recording from an idea](features/ideas.md) | Generate Script with the idea in it, or its script beside the camera. The take is linked to the idea | Works |
| [Skills](features/ideas.md) | What each of your Claude skills does, and the lessons in it | Works |
| [Styles](features/ideas.md) | Looks taken from videos you liked, and where each came from | Works |
| [The studio folder](features/ideas.md) | One folder for ideas, skills, styles and logs, with a guide for Claude in each step (ICM). The app makes it, you pick where, when it first opens or in Settings, Content. A folder that is laid out like that already is used as it is | Built |
| [Logs of every job](features/ideas.md) | A page for each job that ended, in the studio's logs: the process, tools and skills with locations, each step, files and any known cost | Built |
| [Content folders](features/ideas.md) | Settings, Content: the same folders one by one, for who wants them in other places | Built |
| [Ideas through Claude](features/editing/agents.md) | Claude reads your ideas and adds one. Changing one needs Let agents edit directly | Built |

## Recording

| Feature | What it does | Status |
|---|---|---|
| [Meetings](features/meetings.md) | Start from Meetings or Studio, copy a link or invite recent contacts. Keep recordings with named transcripts, optional summaries and editable notes. Add older takes and let connected agents read meeting notes | Built |
| [Record with your camera](features/recording/basics.md) | Records your camera at its own size, never scaled, with your mic in a separate 48 kHz WAV | Built, checked by hand |
| [Floating controls](features/recording/basics.md) | Controls float when you switch apps, minimize OpenCam or visit another page, even while paused. Drag the timer, pause, resume, mute, mark, present, add screens, copy a screenshot or return | Built |
| [Pause, resume and stop](features/recording/basics.md) | Start, pause, resume and confirm End from the top bar. End Session confirms inside the floating bar and Presenter pill. A separate question protects discarded takes. A paused take says Paused in orange everywhere, and is safe on disk for hours | Built |
| [A recording never ends by accident](features/recording/basics.md) | Only you end a recording. Leaving a room, throwing away and quitting ask first, with Keep Recording as the answer Return gives, and the recording goes on while it asks. It goes on while you are elsewhere in OpenCam or its window is closed, with the time and a way back always in sight. An unplugged camera or mic does not end it. In a room one big button records, pauses and continues, and End is apart and asks | Built. Tested with a made-up camera and made-up people, not tried with a real cable, a closed lid or a real call |
| [After you stop](features/recording/basics.md) | Choose New Project in the Project menu of a saved recording, optionally save a version and click Done to open the editor or stay in Studio. The editor has a bar that says it's saved and offers Rough take, Continue recording, New recording, Project and Trash. Project puts the take in a project or makes one from it. Or stay in Record, with a line that says so. What you just recorded can be deleted from that line, from under the recording bar in a room, and from the last take card. Settings, When you stop a take | Tested with made-up takes. Not tried with a real camera |
| [Mute](features/recording/basics.md) | Keeps recording, with silence, so sound and picture stay together | Built |
| [Restart and Cancel](features/recording/basics.md) | Confirm beside the recording controls to restart or cancel. It goes to the Trash, and Put it back undoes it | Built |
| [Camera, mic and picture size](features/recording/basics.md) | Add camera sits between the main camera and mic. Picture groups settings by camera. Picture settings are draggable inside the preview. Auto uses the best size that works. The idle preview retries automatically, and available cameras are direct choices when the preview is off or unavailable. The preview waits for selection, and choosing a camera on Home opens Record. Settings, Cameras can hide a device. A camera sending its picture the other way up, between black bars, is turned around before a take. With an Osmo, says 2.7K and 3K are only on its own card. A separate mic comes before a camera's own mic, and a message says which mic records when the one you chose is not connected | Built |
| [Your cameras](features/recording/basics.md) | Any camera or iPhone that is connected shows up by itself, the chosen one first. Settings, Cameras can hide one. With none there it says No camera connected. A closed Mac notebook camera is unavailable | Choice and availability tested. Live devices not tested |
| [Zoom](features/recording/basics.md) | Zoom in on any camera, 1x to 4x, and move left, right, up and down, in Picture. The recording keeps the whole picture, and only the finished video is zoomed. An iPhone with two lenses can also be set to 0.5x, its wider lens, and is told its lens again after the camera starts or pauses, so the picture matches the button | Built |
| [Camera look](features/recording/basics.md) | Under Picture, only what the camera can do: Center Stage for a wider view with an iPhone, and the Mac's Video Effects. No focus or exposure, which macOS does not give apps | Built |
| [Camera and mic off when idle](features/recording/basics.md) | They only run when you need them, to save battery. Press R and recording starts when they are ready | Built |
| [Frame and Mirror](features/recording/basics.md) | Horizontal, vertical or the camera's own shape, and a mirrored picture for new takes | Built |
| [Full screen](features/recording/basics.md) | `F` or the Full screen button makes the live picture fill the display, idle, recording or paused. The picture makes room for the buttons, which go when the mouse rests, and a script beside it keeps its own column | Layout, keys and showing tested. Not tried on a real display or with a live camera |
| [Video codec](features/recording/basics.md) | HEVC (about 190 MB a minute at 4K), HEVC, most detail, or ProRes if you want it. Asks once if you record ProRes | Built, checked by hand |
| [Saved whatever happens](features/recording/basics.md) | If the app or the Mac stops, the camera freezes, the Mac sleeps or the disk goes, the take is saved up to that moment, and finished at the next start | Built, checked by hand |
| [Levels, drops and disk space](features/recording/basics.md) | Mic level with CLIP, dropped frames, file size, and a warning when the disk is nearly full | Built |
| [Another app takes your camera](features/recording/basics.md) | The take keeps its shape, nothing is stretched, a message says so, and a note marks the spot on the timeline | Built |
| [No picture, and camera details](features/recording/basics.md) | Says when no picture arrives, automatically retries while idle, and offers available camera choices. Copy Camera Details in the Help menu | Built |
| [Second camera while recording](features/editing/angles.md) | Add one silent angle at native size before or during a solo take. Remove it from the preview or camera menu without losing what it filmed | Built |
| [Desk from above](features/recording/desk.md) | A second camera, such as an iPhone with Desk View, films your desk. It fills the picture with your face over it, with the layouts and number keys of a screen, live and afterwards | Tested with made-up cameras. Not tried with a real phone |
| [Whiteboard](features/recording/desk.md) | A second camera films a whiteboard. Its corners are found by itself and it is shown straight and easier to read. Corners, turning and reading aid can be changed later | Tested with drawn boards. Not tried with a real one |
| [Camera records to its own card](features/recording/own-card.md) | Records your voice, script and marks here while a camera that is not plugged in films. A small reference picture is saved. Takes wait for the camera file | Built |
| [Teleprompter](features/recording/teleprompter.md) | Your script beside the picture, in a box over it that you can move and resize, or off. Text size from 12 to 96 | Built |
| [Follow Voice](features/recording/teleprompter.md) | The script scrolls as you read it aloud, on your Mac only | Built |
| [Write and open scripts](features/editing/script.md) | Write, paste or open a text or Markdown file. Edit a line while recording. Recent scripts | Built |
| [Generate a script](features/editing/script.md) | Say what it is about or paste a link, pick a type, a style, an audience (when your library has any) and a length, and three versions are written at the same time, a Story, a Cost and a Claim, from your content library. The sheet closes on Generate and the script panel shows the write, with Cancel, then Pick one: Use This on a version makes it your script and opens it, Discard drops all three. A link anywhere in what you type is read. Long ones come in parts that each stand alone: the three are openings, and Use This writes the rest after the one you pick. Never during a take | Built |
| [Chat about your script](features/editing/script.md) | Ask an AI about the open script, or for a better line. It shows the old and the new lines, and only Use this changes the script, with Undo. Your own instructions come from your content library | Built, tested without a real AI |
| [Chat about a take's script](features/editing/script.md) | The same chat in the editor, in the side panel, about the script of the open take. Use this changes the script, never the video. With the file gone, or no script, it only answers, about the recorded lines or what you say | Built, tested without a real AI |
| [Rate a script](features/editing/script.md) | Good or Bad, and why, above a script that was written for you. The next one takes it into account | Built |
| [Train on this](features/editing/script.md) | Beside Good and Bad: keeps a script as you left it, what you changed from the version you picked and why, so the next scripts are written like it. Stays on this Mac | Built |
| [Generation log](features/editing/script.md) | Every script the app writes is kept in one file in the Training folder, `scripts/runs/`, with everything about the run: what went in, what was sent, the three versions and how long each took, which failed, what was picked, each rating and each Train on this. Stays on this Mac | Built |
| [Copy a style from a reel](features/editing/script.md) | Paste a reel's link, drop its video in, or paste its words, and the script copies how it is written, never its words. Save This Style keeps it in the Style menu. Add to Style asks first and puts the old version in the Trash | Built |
| [Focus a source](features/recording/screen-sharing.md) | Choose a camera or screen by name in Studio or the editor. Drag the divider between two screens to trade space within limits | Built |
| [Screen sharing](features/recording/screen-sharing.md) | Record a screen, window or app while you talk. A row of small pictures of the layouts, one click or a number key each, also while recording: just you, screen over you, you over the screen, screen beside you, side by side, screen wider, round you in the corner, you on the edge, only the screen. Swap sides, Fill, Margins between the pictures, move and resize. Vertical split with a draggable divider, panel swap and reframing | Built |
| [Hide apps and windows](features/recording/hide-from-screen.md) | Keep an app or a window out of a call, a stream, a take and a quick screen recording. Password managers are on the list from the start. The same menu on the Screen pill, a right-click on the screen, a line in the Studio and Hide from Screen while presenting. A red dot while recording and the number hidden | Built, tested with made-up apps and windows, not tried on a real screen |
| [Keys and passwords](features/editing/keys.md) | A screen recording is read on this Mac, and API keys, codes and passwords in it are covered in every finished video. It asks about what it is not sure of. The recording keeps them | Tested with made-up recordings, not tried on a real one by hand |
| [Presenter mode](features/recording/present.md) | Hide and reveal the source sidebar or stack faces. Choose a new session or an active room and present with Just me, current screens or new monitors, also `Control+Option+F` from any app and also in the middle of a take. It records nothing by itself: Record on the pill starts a take. On: OpenCam's window goes away at once, you can show a monitor or several, each saved whole in a take, and your face floats on the one the mouse is on, in the video where you put it. Back to Studio keeps selected shares live and leaves a paused take paused. The menu bar says Presenting, or shows the time in red while you record. In a room it stays on when a take ends. The take remembers when it was on. Several monitors show as Follow my mouse, Side by side or Staggered. A wider glow identifies shared displays. Follow the pointer, pin a view, click a source in the thumbnail stack, expand previews, follow a speaker beside the screen or check each recording status. The buttons are on a small pill by your face. With no camera connected it records the screen and the voice | Tested with made-up monitors, not tried on real ones yet |
| [Draw on the screen](features/recording/pen.md) | A pen in presenter mode, on the pill by your face or `Control+Option+D` from any app. Draw with the mouse over whatever is on the monitor: colors, thickness, a straight line with Shift, undo, clear. The lines are in the video and your guests see them | Tested with made-up monitors, not drawn by hand on a real screen yet |
| [Ways to start](features/recording/present.md) | Home has Record now, Enter studio and Open a room. The Studio has Record, Add screen, Open a room and, at the far right, a green Presenter mode, each with a line that says what it is. The bar keeps its height when recording starts | Tested with a made-up camera |
| [Add screen](features/recording/screen-sharing.md) | Tick several displays or choose an app or window, as many as four, before a take or during one. Each is saved as its own file and has its own X | Tested with made-up screens, not tried with two real windows yet |
| [Presenting with people](features/recording/stream.md) | Presenter mode in a room: whoever is with you sees the monitor you are on, you and five guests can stack vertically, and each is recorded apart, on their own computer. Views switched while recording | Built. A first real one was held on 28 December 2026, before rooms and their door changed |
| [Open a room](features/recording/stream.md#the-invite) | One card, from Home or the Studio: the room's link, a line for email addresses, and your rooms from before, to go in or open again. Nothing is recorded. Email it sends the invite from your own site through Resend when that is set up, or opens a ready mail in your mail app. Your own email in Settings, Calls is needed first, so answers reach you | Tested with made-up people and drawn pictures, not tried live |
| [The pill by your face](features/recording/stream.md#the-pill-by-your-face) | While you present or stream: your camera, small and live, the time, pause and continue, a marker, end, the chat and an arrow for everything else, in a small pill of clear glass at your face. Drag it anywhere, or right-click it for a corner, and it stays there. Notices and who is at the door show right at it. Closes with a click elsewhere. Never in the video | Tested with made-up monitors and people and drawn pictures, not tried on a real screen |
| [Shape of the faces](features/recording/stream.md#the-shape-of-the-faces) | Faces over a screen as Circle, Square or Wide, for everybody at once, while recording and later in the editor, for each part | Tested with made-up takes, not tried live |
| [Pictures that show it](features/window.md) | Rest the mouse on a way to start, or on a button above Home's picture, and a small moving picture shows what it does | Tested with drawn pictures |
| [Quick screen recording](features/recording/quick-screen.md) | From the menu bar, the Dock icon or `Control+Option+R` in any app: an area, a window or a whole screen, with a small pill to stop, pause, record something else in the same video or cancel. X asks before anything is thrown away. Then a card with the video to drag, copy, edit or continue. Saved as a normal take in the project Screen recordings | Built. Recording a real screen and changing the area in the middle tested |
| [Continue a screen recording](features/recording/quick-screen.md) | From its card after an accidental Stop, or later with the + in the editor, which says Continue as a screen recording. The new part goes into the same recording, and it opens again | Joining tested with made-up pictures, not tried by hand yet |
| [Keys of your own for screen recording](features/recording/quick-screen.md) | Settings, General: the keys to record and stop, and to pause, from any app | What can be picked tested |
| [Your face, mic and Mac sound in a screen recording](features/recording/quick-screen.md) | Each one on or off. Your face is a circle you drag to where you want it in the video. The Mac's sound is a voice of its own | Built, not tried with a real camera, mic or Mac sound yet |
| [OpenCam in the menu bar](features/recording/quick-screen.md) | On at first. OpenCam stays open when you close its window, for the next screen recording. It says No camera connected when there is none. Settings, General has a switch for it and one for the keys | Built, not tried by hand yet |
| [Studio](features/recording/podcast.md) | The one place to record, alone or with people. The sidebar shows your current room and other occupied rooms. With people in it, a Side panel says who waits, who is in and how each is recorded, and who you invited, and a Bottom panel with your words and the numbers folds away in steps | Built, tested with a made-up camera |
| [Studio layouts](features/recording/podcast.md) | The same row of layouts and number keys as Record, for you, your guest, a second camera and the screen. While recording, and later on the View row | Built |
| [Screen menu](features/recording/podcast.md) | The same as in Record: change the shared screen, its layouts, Swap sides and Fill. In the Studio also Record its sound | Built |
| [Rooms](features/recording/podcast.md) | A room is people in the Studio. Each keeps the same link, its list of people, its chat and its recordings until you close it. Studio reuses its room. Find saved links and closed rooms in Open a room | Tested with made-up people |
| [Recording with a guest](features/recording/podcast.md#recording-with-a-guest) | A recording starts by itself when the first guest comes in, with a line that says so and Pause. With a guest there and nothing recording, the pill, the menu bar and the Studio say Not recording, with a red Record. A switch in Settings, Calls. The guest's page says that it records | Tested with a made-up camera and made-up people, and the guest's page in Chrome with a call server on this Mac. Not tried in a real call |
| [Session log](features/recording/podcast.md) | Each room writes down who came and left, what was recorded and whether each guest's recording is all here. Session Log, in the room's menu | Built |
| [Let a guest in](features/recording/podcast.md) | Whoever is new waits, seeing and hearing nothing and nobody. You see their name and a small picture, and they come in when you click Let in. Somebody you let in before, and the first browser to open an emailed invite, come straight in while you are there. A typed email never opens the door. Taking somebody off the list ends it | Tested with made-up people and a pretend site |
| [Invite guests with a link](features/recording/podcast.md) | One link for each room: Copy link, and send it, or email it to the people on the room's list. New Link stops the old one. Each of you is recorded on your own computer, and theirs comes in during the call, into the take. Also in the middle of a recording | Built |
| [Leave a room](features/recording/podcast.md) | Two buttons with words at the bottom of the Side panel. Leave asks whether the room stays active or is closed. Close room ends its link. Save or confirm discard to Trash and return Home. Put it back restores the take. Remove takes out one guest. Guests are told, and the rest of their recording still comes | Tested with made-up people |
| [Chat](features/recording/stream.md#chat) | Write to every guest, or to one, while you talk. A small window of its own that floats over everything while the call runs, in the Studio and in presenter mode. Drag and resize it, make it a bubble that counts new messages, or rest the mouse on the bubble to peek. Its place is remembered for each set of monitors. In no recording and no shared screen, kept with the room, and saved beside each take | Built, tested with made-up people and drawn pictures. Not tried in a real call |
| [Guest screen sharing](features/recording/podcast.md#move-shrink-and-hide-people) | Guests choose what to share in their browser. Hover over Screens to compare shares and add each separate video in the editor | Built, awaits a live call |
| [Move, shrink and hide people](features/recording/podcast.md#move-shrink-and-hide-people) | In Faces, stack six people or show one, both or all. Drag yourself or a guest on the picture, make them a little ball, or hide them. Also in presenter mode, one face at a time, and while recording. Whoever is hidden is still heard and recorded, with a sign that brings them back. Can be changed in the editor | Built, tested with made-up people and drawn pictures. Not tried in a real call |
| [Reactions](features/recording/podcast.md) | You and your guests send an emoji that shows for a moment. On the take each one is a picture layer, to move or delete | Built |
| [Show](features/recording/podcast.md) | Banners, a watermark from the ones you added, an overlay and pictures over the live picture, one click each. The watermark goes in a corner or the middle of the top or bottom, and is on again next time. On no recording: after Stop each is a layer on the take, to change, move or delete | Built |
| [Background](features/recording/podcast.md) | A picture behind the people and the screen in the Studio, in the margins and wherever nothing covers it. Change it while recording, or for any part in the editor. On no recording | Tested with made-up pictures, not in a live recording |
| [Music and sounds](features/recording/podcast.md) | Play songs and effects while recording. Each is on the sounds row of the take afterwards, never mixed into a mic. Guests don't hear them live | Built |
| [Studio settings](features/recording/podcast.md) | Size, frames a second, codec, Clear voice and full screen when recording starts, behind the gear beside the tabs. The same settings as everywhere else | Built |
| [Hear and mute your guests](features/recording/podcast.md) | A sound meter and a volume for each guest, Mute for one or for all | Built |
| [Your guest sees your screen](features/recording/podcast.md) | The screen you share goes to your guests, sharp, and each picks how they see it | Built |
| [Two mice on one screen](superpowers/specs/2026-12-28-two-pointers-scope.md) | A guest has a pointer of their own on the screen you share, with their name and color. You both see both, and so does the video. Pointing first, really clicking on your Mac maybe later | Planned |
| [What your guest can set](features/recording/podcast.md) | Camera, mic and speaker, before joining and in the call, held while you record | Built |
| [Guests on a phone](features/recording/podcast.md) | Sideways, your screen fills their phone and two fingers zoom in. They move or hide the small pictures of the two of you. Their recording goes on after a lock | Built |
| [The Studio in full screen](features/recording/podcast.md) | Record's full screen, with the Side panel beside it. The panel can be resized or hidden | Built |
| [Set up guest calls](CALLS.md) | A guide for your own LiveKit account, and for a guest page of your own if you want one, with a short version in How to and Settings, Calls | Built |
| [Record a call](features/recording/podcast.md) | Records a Zoom, Meet or FaceTime window with its sound as your guest's own voice track | Built |
| [Add a guest's video](features/recording/podcast.md) | Adds the video your guest recorded, lined up by sound, as their picture and voice | Built |
| [Your guest's voice](features/recording/podcast.md) | Name, volume, silence, Remove Noise and Sound for your guest only | Built |
| [Who talks when](features/recording/podcast.md) | Saved with a podcast take, for editing later | Built |
| [Markers](features/recording/podcast.md) | D marks a moment of a podcast to come back to | Built |
| [Words as you talk](features/recording/marks.md) | Your words show on the recording bar as you speak, on macOS 26 | Built |

## Fixing while you record

| Feature | What it does | Status |
|---|---|---|
| [Scrap](features/recording/marks.md) | Marks the sentence you just flubbed to cut. Press again for the one before. Red dashes show what it will cut | Built |
| [Cut in and Cut out](features/recording/marks.md) | Mark a longer bad part, start and end | Built |
| [Back line](features/recording/marks.md) | Go back a line of your script and mark the bad try | Built |
| [Star](features/recording/marks.md) | Mark a moment you liked | Built |
| [Move or undo a mark](features/recording/marks.md) | Undo the last mark, or move the one you just made with the keys or by dragging | Built |
| [Scrap goes back as far as you press](features/recording/marks.md) | Pressing Scrap again keeps extending the cut back a sentence at a time, past parts already cut, to the start, until you say something new. The bar zooms out to show it | Built |
| [Edit while paused](features/recording/basics.md) | While a new take or continued part is paused: play it back from where you click, split, bring a cut back, then continue recording at the end | Built |
| [Show cuts while paused](features/recording/marks.md) | While paused, hide the cut parts on the recording bar to see only what stays. They are still there. Remembered | Built |
| [Scrub back and cut an older part](features/recording/marks.md) | Drag a selection handle to either edge to scroll, scroll sideways while dragging, zoom, click a sentence or drag over any part, and cut it | Built |
| [Pause to edit, then carry on](features/recording/basics.md) | `E` goes back to edit right now, and `E` again opens the Recorder to continue the same video | Built |
| [Record over](features/editing/add-to-a-take.md) | Replaces the take from the playhead, for as long as you record. The original is kept | Built |
| [Insert](features/editing/add-to-a-take.md) | Splits the take where you are and adds a new part. Nothing is removed | Built |
| [Continue recording](features/editing/add-to-a-take.md) | Opens the full Recorder from the + or E and appends to the same take when you start | Built, navigation tested |
| [Continue an interrupted take](features/recording/basics.md) | After the take is saved, Continue Recording resumes it and Go to Cut opens it in the editor | Built, navigation tested |
| [Countdown and asking first](features/editing/add-to-a-take.md) | A 3, 2, 1 countdown that replays the last 2 seconds. Record over and Insert ask first, and you can turn that off in Settings | Built |

## Library

| Feature | What it does | Status |
|---|---|---|
| [All footage](features/library.md) | Every clip that can be opened now and isn't in an archive, with its section, length and how many videos it is in. Label, Location, Camera, Status and Sort on one row, with All to reset. Recorded, Editing, No edit planned, Edited, Done, Picks and Pass filters for take workflow. Import beside the title | Built, filter logic tested |
| [Export selected footage](features/library.md) | Select clips, choose a folder, and copy original videos without overwriting. A continued take includes all original recorded parts | File copying tested, controls built |
| [Play a clip](features/library.md) | With its words, title, sections, tags, status and idea. An original take shows and plays its full recorded duration, including continuations. Other clips play the preview on this Mac if their file can't be read | Built, tested |
| [Describe a clip again](features/library.md) | Claude writes its title, description and sections again. What you typed stays | Built, tested |
| [Search your footage](features/library.md) | Titles, tags and what was said. Opens at the moment it was said | Built, tested |
| [Edit, move, archive and delete clips](features/library.md) | Done by Footage. Moving and deleting ask first, and deleted clips go to the Trash. Original takes use OpenCam's Trash question | Built, tested |
| [Archives apart](features/library.md) | An archive is one line above the footage, and opens with a click. A drive that isn't plugged in says Not connected, and nothing on it shows anywhere | Built, tested, not tried with a real drive |
| [B-roll](features/library.md) | Only B-roll, and what isn't used yet. The clips Claude made for you are here too, marked Made by AI. Used in follows the takes a clip lies over | Written, not built yet |
| [Finished videos](features/library.md) | Every finished video from your takes. Current and Done, Mark Take as Posted, Play, Copy Caption, Show in Finder | Built, filter logic tested |
| [Photos](features/library.md) | By day, large, save to Downloads, delete | Built |
| [Drives and cards](features/library.md) | What is plugged in, how much is free, and which takes on a card to keep. Storage counts configured and registered storage destinations | Built, tested |
| [Library backups](features/library.md) | Keep verified copies of the recordings folder on disk, in Drive or in a custom folder and restore a copy separately | Built |
| [Registered storage](features/library.md) | Settings, Storage monitors configured and explicitly registered external disks. The window shows the connected/total count | Filtering and layout tested |
| [A card opens the app](features/library.md) | Plug in a camera's card and the Library shows what is copied. Waits while you record | Built, not tried with a real card |

## Importing

| Feature | What it does | Status |
|---|---|---|
| [Import a video](features/saving/import.md) | From a camera card, a folder or Footage, or drag it into the window with no take open. It is copied and the original stays | Built |
| [Replace the picture with a camera file](features/editing/replace-picture.md) | Use what a real camera filmed in place of the picture recorded here, lined up with the mic recorded here by sound, part by part if you paused. Check each part, and line it up again if needed | Built |
| [Attach a camera file](features/recording/own-card.md) | Takes waiting for a camera file offer the clip when it turns up. Drag a video onto a waiting take | Built |
| [Add a second camera's video](features/editing/angles.md) | Add a second camera's file to a take, lined up by sound | Built |

## Editing

| Feature | What it does | Status |
|---|---|---|
| [Edit with skill](features/editing/basics.md) | Choose an editing task and a matching skill for Claude or ChatGPT. Review the request and follow the edit in Jobs | Built |
| [Timeline and playing](features/editing/basics.md) | Play with the cuts skipped, show the original, scrub and zoom on long takes, drag the overview strip, and change the timeline height | Built |
| [Cut, split and delete](features/editing/basics.md) | Cut from here to there, delete a part, or keep a cut with Don't cut. C or S splits everything at the playhead: picture, voice, view, layers, captions, masks and notes | Built |
| [Split one thing](features/editing/basics.md) | Right-click the picture, the voice, the view, or the bar of a layer, a caption, a mask or a note to split only that. Silence a piece of the voice, or hide a piece of the picture | Built, tested |
| [Undo history](features/editing/basics.md) | Undo and redo everything, 10 steps or as many as you set, kept after you quit | Built |
| [Save a version](features/editing/versions.md) | Save version, or `Cmd+S`, keeps the whole edit under a name: cuts, notes, layers, color, sound, frame and parts | Built |
| [Compare versions](features/editing/versions.md) | See the current version and Changed, compare two pictures at the same time and open a saved edit from Version history | Built |
| [Go to another version](features/editing/versions.md) | The menu beside it opens any version, and saves what you changed first. Rename and delete there. A take says "3 versions" in All footage and the Cutting room | Built |
| [Move and duplicate parts](features/editing/arrange.md) | Hold Cmd or Shift and drag a part, or use the right-click menu. Duplicate with `Cmd+D` | Built |
| [Trim a part](features/editing/arrange.md) | Drag a part's edges to make it shorter or longer | Built |
| [Show or hide cuts](features/editing/arrange.md) | Press H to hide the red cuts and scrub through what stays | Built |
| [Silence](features/editing/basics.md) | Silence the voice and keep the picture | Built |
| [Remove noise and set the voice](features/editing/basics.md) | Takes out rumble and room noise. Turn picture or voice off, and set the volume | Built |
| [Clear voice](features/editing/sound.md) | Takes the noise out from under your words, on this Mac. One switch in the Sound tab. An add-on | Built |
| [Frame expansion](features/editing/rooms.md) | Each run appears in Jobs. Expand the Frame: one click widens a take, with a bigger scene made by AI around the frame. The image model (GPT Image 2.6 or Nano Banana 3, on KIE) is picked in Settings, AI, Frame expansion. Rooms are kept as settings for any take, made again to fit a take framed differently. Only the area around your frame is made new. Your frame sets the perspective and scale. The reference guides style, the laptop can close or stay out of shot, and the mic can be partly visible. You can see and change the prompt. Give feedback keeps what is off with a room on this Mac, with the room's pictures, for the next round of fixes. A take framed vertical gets a vertical expansion: the video stays 9:16 (2160 by 3840) with the AI scene above and below the camera | Built |
| [Masking](features/editing/blur.md) | Hide part of the picture with a box, oval or your own shape, still or moving, in the export only. It stays on what it covers when your face or the screen is moved | Built, tested |
| [Flip the picture](features/editing/replace-picture.md) | Turn a take's camera picture around, left to right. Undo takes it back | Built |
| [Fix Stretched Picture](features/editing/fix-stretched-picture.md) | For a take where another app made the camera change shape in the middle. Pick Wide or 4:3 from the moment it started | Built |
| [Notes while you record](features/recording/notes.md) | Double-click the picture while recording or paused to write a note there, at that moment. Option-double-click with a vertical screen share. Recording goes on. Drag it out of the way. Tags, where it goes, and End now to end it | Built |
| [Timeline rows](features/editing/layout.md) | A row for every person and screen under Layout: see who and what is in the video, click a bar to select and hide it, click an empty stretch to switch screens, show one or add a person, Show both screens | Tested with made-up takes and simulated clicks, looked at in pictures. Not tried by hand |
| [View row](features/recording/screen-sharing.md) | Numbered layout buttons and keys share the same choices for desk and display recordings. Follow Recorded Mouse rebuilds the view from shared source changes, with Undo. The view of each part, in the editor's timeline, with a colored line where presenter mode was on. Change it after recording: set views for one part, for the parts in presenter mode or for the whole take, every layout, Swap Sides, Fill, Margins, split and join. Layout Changes: smooth moves from one layout to the next, or cuts, for the whole take | Changes and export tested, smooth moves tested with made-up takes, dragging its ends built |
| [Place on the picture](features/recording/screen-sharing.md) | After recording, click your face or the screen on the picture to move, resize, crop, hide or put it in front. A row of layouts under the video, for one part or the whole take | Tested with made-up takes and a simulated mouse. Not tried by hand on a real take |
| [Rename a take](features/saving/takes.md) | Click its name | Built |
| [Clean up unused parts](features/editing/add-to-a-take.md) | Moves recordings nothing uses to the Trash | Built |

## Notes

| Feature | What it does | Status |
|---|---|---|
| [Write a note](features/editing/notes.md) | Write several notes at the same time and edit or end each separately. Notes stay out of the exported picture | Built |
| [Move, resize, end and duplicate](features/editing/notes.md) | Drag a note, also while typing it, make its box any size and scroll the words in it, end it at the playhead with End here on its card, or duplicate it. Notes have their own row | Built |
| [Tags](features/editing/notes.md) | Photo, Screenshot, Logo, Graphic, Headline, Text, B-roll, Sound and Zoom, and your own | Built |
| [Placement](features/editing/notes.md) | Say where a note goes: Full screen, Beside me, On me or You decide | Built |
| [Links](features/editing/notes.md) | Put the address of an article or photo on a note | Built |
| [Notes for the whole video and the template](features/editing/notes.md) | Write how the whole video should be edited. New videos start from your template | Built |
| [Notes Settings](features/editing/notes.md) | Rename tags and say what they mean, add, delete, reorder, reset, and set the shortest note | Built |
| [Export notes](features/editing/notes.md) | Every export comes with the notes and a shot list. In the raw package they are markers in Final Cut Pro | Built |

## Clean up and Items

| Feature | What it does | Status |
|---|---|---|
| [Editor panel](features/editing/layout.md) | One tool at a time, with contextual Edit with AI, reviewable changes, style prompts, AI Re-cut story previews and a per-take change history | Built |
| [Items](features/editing/items.md) | One list for every cut, by type: Repeats, Pauses, Fillers and Slips, with masking and stars. My cuts is a button next to Show cuts. Don't cut holds, and nothing already cut is listed. Change several at once | Built |
| [Clean up](features/editing/items.md) | One click cuts repeats, slips, fillers and long pauses, in that order. The gear has a switch for each kind, with the settings it already has. `Cmd+Z` brings it all back | Built |
| [Cut repeats](features/editing/items.md) | Finds what you said twice, also in other words or half way through a sentence. All tries at one line are one row: click one to hear it, and Keep this one to keep another, before or after cutting | Built |
| [Where a part meets the recording](features/editing/items.md) | After Insert, Record over or Keep recording, finds what the new part says again, and a sentence left unfinished at the join, by the words alone. The old copy is the one to cut | Built |
| [Cut fillers](features/editing/items.md) | Cuts ums, stammers and restarts by what is around them, with Light, Normal or Tight and Keep breaths | Built |
| [Pauses](features/editing/items.md) | Shorten or remove long pauses, down to 0.2 seconds, also where two parts meet and when faint noises are in them. No silent scraps are left next to other cuts | Built |
| [Say what to cut](features/editing/items.md) | Write what to cut in your own words | Built |
| [Run log](features/editing/items.md) | A file on your Mac of what each run cut, which model read, and how long it took | Built |

## Transcript

| Feature | What it does | Status |
|---|---|---|
| [Transcript](features/editing/transcript.md) | Your take as text, made on your Mac. Delete words to cut them, click a crossed-out word to put it back, jump to a word or search | Built |
| [Speech models](features/editing/transcript.md) | Bark 3 keeps your ums and repeats, and is an add-on. Apple's is built into macOS 26. Make it again to redo a transcript | Built |
| [Who said what](features/editing/transcript.md) | After a call the transcript is made by itself, each line with the name of who said it, from the name your guest came in with. Copy it in one click, with the times and the chat. AI programs read the same text, with the speakers | Built |
| [Words to get right](features/editing/transcript.md) | List names the transcript gets wrong. They are fixed in every take, and your script helps too | Built |
| [Copy or save the transcript](features/editing/transcript.md) | The whole take as readable text, with title, date, length, who was there and the room's chat, on the clipboard or in a file. Made first if it isn't there, and by itself after a call | Tested with made-up takes |

## Color

| Feature | What it does | Status |
|---|---|---|
| [Palettes](features/editing/color.md) | Pick a palette, shown on your own picture, and set its strength. Each one is a film-like look, done on the picture's light, with skin kept natural | Built |
| [Palette from a photo](features/editing/color.md) | Drop a picture and its colors become a palette you keep | Built |
| [Fix light and color](features/editing/color.md) | The basics in one click. Match camera 2 to camera 1 | Built |
| [Sliders, LUTs and color for one part](features/editing/color.md) | Seven sliders, import and export `.cube` files, save your own palettes, color for only one part | Built |
| [See without color](features/editing/color.md) | Hold `\` to see the picture as recorded | Built |

## Sound

| Feature | What it does | Status |
|---|---|---|
| [Sounds](features/editing/sound.md) | Pick None, Bright and even, Lean, Warm or one of your own, and set its strength | Built |
| [Sound from a recording](features/editing/sound.md) | Drop a recording of a voice you like and its sound becomes one you keep | Built |
| [Advanced sound](features/editing/sound.md) | Six tone sliders, Evenness, Loudness, Save as preset, Reset, rename and delete | Built |
| [Hear sound changes at once](features/editing/sound.md) | A preview while a slider moves, the next 10 seconds made exactly from the playhead on any change (tiles, Reset, undo, the first pick from None), presets measured ahead, Updating while the whole voice is made | Built |
| [Use for new takes](features/editing/sound.md) | Every new or imported take starts with the sound you picked | Built |
| [Sound settings](features/editing/sound.md) | A page in Settings: Clear voice on new takes, the sound they start with, and a sound made from your own takes | Built |
| [Hear without the sound](features/editing/sound.md) | Hold `\` to hear the voice as recorded | Built |

## Add-ons

| Feature | What it does | Status |
|---|---|---|
| [Add-ons](features/add-ons.md) | A page in Settings to download Transcripts and Clear voice, with sizes, progress, Cancel and Remove. A first transcript and an export ask before they download or leave something out | Built, tested |
| [The first-open page](features/add-ons.md) | Once, on a Mac that never had OpenCam: the add-ons with their sizes, all off, Add for each, or Skip | Built, the choice and the page tested |
| [Guest calls on or off](features/add-ons.md) | An add-on with no download. Off only where OpenCam is new. Copy Link offers to turn them on, and turning them off keeps keys, rooms and recordings | Built, tested without a real call |

## Two angles

| Feature | What it does | Status |
|---|---|---|
| [Two camera angles](features/editing/angles.md) | Choose which camera shows, for a part or from the playhead, with `1` and `2`. An Angle lane shows where camera 2 plays. Your voice stays the mic recorded here | Built |

## Export

| Feature | What it does | Status |
|---|---|---|
| [Final video](features/saving/export.md) | A finished MP4 for posting, a best quality MOV, or voice only, with a name that ends in the title you gave the take | Built |
| [Size of the video](features/saving/export.md) | Same as camera, 1080p or 4K, in the frame's own shape, drawn from the recordings so a shared screen's text stays sharp. Says when a bigger size helps | Built, tested with made-up takes |
| [Live overlays](features/editing/overlays.md) | Describe overlays to Claude, watch batches arrive on the timeline, stop and revise the same job | Built, awaits live trial |
| [Overlays](features/editing/overlays.md) | Open AI Overlays beside the cut. Pick a time and edit a quick prompt. Approve individually or in bulk. Choose an overlay skill or copy the brief for T3. Check the selected plan and connection before Start. Open AI settings directly from the editor. Write notes with W or click Suggest Notes for ideas from the transcript you kept. Review ideas as they arrive. Make Approved Overlays shows only your approved suggestions before you click Start. Captions are optional. Claude adds only what notes ask for, on top of your finished cut, as layers. Each note goes away when its overlay lands. Claude shows real posts, and can't finish before it has looked at the result | Built, tested. AI suggestions await a live trial. One real job made its overlays, before 1.85. The look at the frames and the real posts: not tried with Claude yet |
| [Captions](features/editing/captions.md) | What you say, on the picture, one word at a time or in rows. Five styles, three sizes, your own colors, and places that stay off your face. Change them all or one, split one at a word, take a word out, and put pictures over or under them. Every control is explained by itself | Built |
| [Layers](features/editing/layers.md) | Zooms, captions, B-roll, pictures, graphics and sounds over your take, each its own piece. Select a dot in the transcript to read its label. Captions come one word at a time or in rows of one word each, in five font styles and three sizes, in the colors you pick, and stay off your face or go where you put them. Move, trim, resize, change or delete one in the words, under the timeline or on the picture, split a caption at a word or take a word out, put a picture over or under a caption (Order), and take back all of a job at once. | Built |
| [Hide a row in the timeline](features/editing/layers.md) | Hide the captions, or the banners and names that were shown live, for the whole video or one piece, without deleting them. Show them again at any time | Built |
| [Transitions](features/editing/layers.md#transitions) | Opens the film with Bar door, Fade, Blur or Push in, over the whole frame in any shape, as long as your note. Tag a note Transition, then Use now | Built, tested |
| [Footage beside the editor](features/editing/layers.md) | A panel with your library and this project's assets. It opens from Footage at the top, and stays open in the next take | Built |
| [Drop a picture or a video](features/editing/layers.md) | From Finder or the panel onto the picture, the timeline or the panel. A picture shows for 10 seconds where it was dropped. Each file is kept once in the project's assets | Built |
| [Resize the editor's parts](features/editing/layers.md) | Drag the white handles between the words, the video and the Footage panel, and above the timeline. The sizes stay from take to take | Built, tested |
| [Rearrange the editor](features/editing/layout.md) | Drag the grip on the words, the picture, the side panel, the timeline or the tools to put it anywhere in up to three rows, or right-click it: Full Width, Half, Third, Small. Remembered for wide and for tall videos | Built, tested |
| [Drop between two parts](features/editing/arrange.md) | Drop a clip or a picture where the take is split and it goes in between, with its own sound, and the rest plays later. The timeline shows which it will be while you drag | Built, tested |
| [Cover with B-roll](features/editing/layers.md) | Your library beside the words. Drag a clip onto a sentence, or click Cover, and swap it later. Nothing is copied | Written, not built yet |
| [Make a clip with AI](features/editing/layers.md) | Nothing fits? Say what it should show, see the likely cost, and a job makes it with your KIE key and lays it over the same words. Make Another | Written, not built yet. No real clip made |
| [Overlay instructions and lessons](features/editing/overlays.md) | How you want overlays made, and every note you gave on a result, in the Training folder. Claude reads both first and adds the lessons itself | Built |
| [Raw files for Claude](features/saving/export.md) | A message that says where the take, the raw files, your cuts and the transcript are | Built |
| [Exports on the take](features/saving/export.md) | Everything exported from a take, newest first, in its menu, one level: click to play, Copy Caption under it, Show in Finder. Includes reels and other edits Claude made from the take | Built |
| [Raw package](features/saving/export.md) | Every recording, the transcript and your cuts for Final Cut Pro, DaVinci Resolve and Premiere Pro, filling your frame, with color as LUT files and the sound as `sound.json` | Built |
| [Ask before leaving most out](features/saving/export.md) | An export that would leave out more than half asks first | Built |
| [Save To](features/saving/export.md) | Saves the finished video into one of your go-to folders in one click, or any folder, which joins the list | Built |
| [Separate tracks](features/saving/export.md) | Everything a take is made of, each with its own Save, and Save All: the finished video, camera, camera 2, screen, mic, transcript. Exact copies of what was recorded | Built, tested with made-up takes |

## AI and Claude

| Feature | What it does | Status |
|---|---|---|
| [Connections](features/window.md) | One page to connect Claude (plan or API key), ChatGPT, Ollama and KIE, with whether each is connected, and the default AI. Automatic plan fallback retries a limit once on the other connected plan. Apple's AI is used only when nothing else is connected | Built |
| [Your own AI gateway](features/window.md) | Off by default. Sends Clean up, fillers and repeats, scripts and footage descriptions through an address and key of your own, instead of Claude Code and Codex. Stops and says why when it fails | Built, tested |
| [Pick who helps](features/editing/items.md) | Pick one model per plan and inspect the model each task uses. Clean up, Fillers and repeats, and Scripts each have a page that picks its own AI and model with connection status, with its instructions beside it | Built |
| [Learn from my scripts](features/editing/script.md) | A switch on Learning: off, past ratings and scripts trained on are not sent to the writer | Built |
| [About you](features/editing/ai-instructions.md) | A note about your habits, what to never cut and words the transcript gets wrong, sent with every AI action | Built |
| [Edit the AI's instructions](features/editing/ai-instructions.md) | Change what Clean up, Cut what I ask, Repeats and Fillers are told to look for, with Reset to default. The answer format can't be edited | Built |
| [AI for your footage](features/editing/ai-instructions.md) | What Claude is told about every clip, which Claude, and a switch for each step, in Settings, AI, Footage. Keys and passwords found in the four pictures are covered on this Mac before Claude gets them | Built, tested |
| [AI that runs by itself](features/editing/ai-instructions.md) | Every AI step that runs without a click, with its switch, in Settings, AI, By itself | Built, tested |
| [Learn from my edits](features/editing/ai-instructions.md) | Keeps your decisions on your Mac, and after 20 for an action sends a few, with their words, to the AI you picked. Show, Clear, and a switch, on Settings, AI, Learning | Built |
| [Training data](features/saving/training-data.md) | One folder on this Mac for everything the AI features learn from you, a folder for each: scripts and their ratings, your Clean up decisions, your frame expansion feedback and staged job ratings. A README says what every file is. Settings, AI, Learning, under Training data: Show in Finder, Export... (a copy of the whole folder, with the script runs as one .jsonl file) and Clear... (to the Trash). Older places are moved in at launch | Built, not tested by hand |
| [Connect Claude over MCP](features/editing/agents.md) | One click in Settings. Claude can read your takes and transcripts, suggest cuts, and cut, star and rename if you allow it. Claude app settings changes keep distinct backups | Built |
| [Versions through Claude](features/editing/versions.md) | `list_versions`, `save_version` and `switch_version`. The last two need Let agents edit directly and the app open | Built, not run from Claude itself |
| [Agents add layers](features/editing/agents.md) | `get_layers` and `set_layers`: Claude lays what it made over your take, only from its own job's folder. `place_captions` moves the captions | Built |
| [Agents show real posts](features/editing/overlays.md) | `capture_post`: a sharp picture of a post on X, TikTok or LinkedIn, or of a web page, for a job's overlays. No account | Built, tested on one real post of each |
| [Agents get real GIFs](features/editing/overlays.md) | `get_gif`: finds a GIF or a meme on GIPHY and Tenor, or takes the one on a page, for a job's overlays. It moves, and plays again when it ends | Built, tested on the real sites |
| [Agents get real sounds](features/editing/overlays.md) | `find_sound`: finds a line or an effect on Myinstants and YouTube, or takes it from a link, and keeps only the words asked for. `check_layers` measures it against your voice | Built, tested on the real sites and in a real job |
| [Agents get anything from the web](features/jobs.md) | `download`: any public page, picture, video or sound, fetched by the app. Nothing can be sent | Built, tested |
| [Agents look at their work](features/editing/overlays.md) | `check_layers`: the finished video's own frames with the layers on them, and what the app finds wrong | Built, tested |
| [Agents search your footage](features/editing/agents.md) | `search_footage`: Claude looks through your own clips first, by title, tag and what was said. It never gets a file's place | Built, tested |
| [Agents edit](features/editing/agents.md) | Let agents edit directly. What Claude cut is in Items, with one button to undo it all | Built |
| [Agents record](features/editing/agents.md) | Let agents start recordings, off until you turn it on. The window comes to the front and counts down from 3 | Built |
| [Agents import](features/editing/agents.md) | Claude imports a video you name, or attaches a camera file to a take | Built |
| [Agents read notes and color](features/editing/agents.md) | Claude reads and adds notes, and reads and sets color | Built |

## Jobs

| Feature | What it does | Status |
|---|---|---|
| [Jobs](features/jobs.md) | AI jobs grouped by video and request. Open a log on the right and compare related jobs. Filter by process, type, tool, skill, take, rating, stage or state. See tool and skill counts for matching jobs. Claude background work has its own switch | Built, tested. Started from [Home, an idea, a skill or a style](features/ideas.md), by Make Overlays and by Make a clip with AI |
| [Leave feedback](features/jobs.md) | Keep Good or Bad, an optional explanation and the job context. Move individual ratings between Needs training, Current and Past | Built |
| [Limits on a job](features/jobs.md#the-limits) | macOS's sandbox: it writes only in its own folder, can't change a recording, can't send or post, can't read passwords | Built, tested, also once with the real Claude Code |
| [Clips a job found](features/jobs.md) | Pictures on the job's page, with the moment and why. A click opens one | Built, what is kept tested |
| [Answer and change](features/jobs.md) | A question is answered in its row. Say what to change for a new version, kept as a lesson for that skill | Built, tested |
| [Jobs from your own sessions](features/editing/agents.md) | An AI program writes down what it makes, and it shows up in Jobs | Built, tested |

## Takes, projects and settings

| Feature | What it does | Status |
|---|---|---|
| [Takes and projects](features/saving/takes.md) | Projects are plain folders ending in `.ftc` that you can copy or back up ([what is in them](FORMAT.md)). The recording information bar shows the editable next take name and Project pill, with the selected folder name when set. Takes with no project are Unsorted. Move takes between them, with Move back. Right after Stop, one Project menu files the new take or makes a project from it | Built. Filing after Stop tested with made-up takes, not tried by hand |
| [Project folders](features/saving/takes.md) | Across the top of the Cutting room: All Takes, Unsorted, personal projects, live rooms, Screen recordings and Stream, with counts. Click to see one, drag one or several takes onto a folder to move them | Built |
| [Organize takes](features/saving/takes.md) | Pin a take, move a selection to a project or Trash, or stack alternate recordings under a shared title without combining files | Built |
| [Review takes](features/saving/takes.md) | Browse by day, skim silently, see saved words and cuts, rate and tag takes, set an edit plan and resume or start a new shoot | Built |
| [Posting workflow](features/saving/takes.md) | Recorded, Editing, No edit planned, Edited, Done, Picks and Pass filters across the Cutting room and All footage. Mark a take as posted from either room or Finished videos, and move it back to Current | Built, persistence and filters tested |
| [Delete](features/saving/takes.md) | Confirm beside the last take in the sidebar or see why it is busy. Trash the take you are editing with the trash can beside its name, a take or several from the Cutting room, or original takes from All footage, or a project from the Cutting room. Delete Everywhere also trashes Footage's copies, and Put it back brings both back | Built |
| [Takes in Footage](features/saving/takes.md) | Footage lists every take where it is, so it can be searched, with nothing copied. A switch in Settings, on at first. Another, off at first, also copies every take there. Only when Footage is installed | Built, tested |
| [After each take](features/saving/takes.md) | Copy each take to a second folder, run your own command, or do nothing | Built |
| [Updates](features/window.md) | An Update ready, restart button switches to a newer version that is ready on your Mac. A build made while OpenCam is open waits for it | Built |
| [One at a time](features/window.md) | Opening OpenCam when it is open brings its window to the front, also from another copy of the app | Built |
| [Dismiss notifications](features/window.md) | Every notification banner has an x to hide it and may offer actions or settings. The 4K reminder stays hidden for the current camera and size | Built |
| [Rooms](features/window.md) | A sidebar with Record, the Cutting room and the Library, the last take with a separate trash button, How to and Settings. Only icons in a small window | Built |
| [Window status](features/window.md) | Date on Home and persistent camera and mic status controls, Wi-Fi, AI, active Jobs and registered Storage count. Device menus offer selection, preview off and mic mute. Immediate labels below each control | Layout checked in room pictures |
| [Fold the side panel](features/window.md) | Only icons, for more room, with each name shown at once beside the mouse. Remembered | Built |
| [Wallpaper](features/window.md) | Dusk, Dune, Night or your own picture behind the window, in Settings, Look. Never in a recording | Built |
| [The window and the How to card](features/window.md) | Fits down to 800 by 600. A How to card, tooltips on everything, and `?` to read more | Built |
| [How to library](features/window.md) | Every how-to is tagged by feature and says since which version. Short films play in the card, without sound. The Features tab lists every feature with its how-tos, and the search finds both | The data, the films and the search tested, the card looked at in pictures. Clicking not tried yet |
| [What's new guide](features/window.md) | An illustrated guide to models, skills, overlay review and comparing versions. Opens once per edition, then from Help, Settings and the How to card | Built |
