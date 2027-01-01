# What OpenCam can do

The one list of what the app does today. Updated with every change. Last updated 2026-12-28.

**Status words:** *Tested* means checked by automated tests or a generated test recording. *Built* means the code is in but nobody has confirmed it in real use. The first real take (70 seconds from a phone camera, with pauses and marks) was recorded on 2026-12-06.

## Home, ideas, skills and styles

Each has a row in the sidebar once there is something to show. Tested with made-up folders and never on screen: going between the rooms, writing in an idea and quitting before it saves, and putting its script beside the camera. Not tested: recording from an idea, and clicking and typing by hand.

| What | How | Status |
|---|---|---|
| Make one studio folder, with a guide in each step, and use one that is there without changing it | The first time the app opens, or Settings, Content | Making and using tested, the question built |
| Write a page about each job that ended | `logs` in the studio folder | Tested with made-up jobs |
| Tell a job how you sound and your rules | `_config` in the studio folder | Built, never with the real Claude |
| Read ideas from your own folders, one for each stage, and see changes by themselves | Settings, Content | Tested with made-up files |
| Write an idea's title, thought and script, saved by itself, changing nothing else in the file | Ideas | Saving tested, typing built |
| Keep your words and the file's when both changed, and ask | Keep mine, Use the file's | Tested, buttons built |
| Keep what you wrote when an idea's folder goes away, and save it when it is back | Try again, Drop my changes | Tested by moving the folder away, not with a real disk |
| Move an idea to another stage, which moves its file | The stages on its page | Tested, buttons built |
| Delete an idea to the Trash, with everything in its folder, and put it back | The three dots or a right-click on Home and in Ideas, Delete on its page | Tested with made-up files and a made-up Trash, clicking built |
| Two programs changing ideas at the same time lose nothing | Automatic | Tested with two real programs |
| Write a script from an idea, and put it in the idea | Write a script | Tested without calling an AI, button built |
| Read an idea's script beside the camera, and link the take to it | Record it | Linking tested, not with a live recording |
| See what each skill does and its lessons, and the styles you saved | Skills, Styles | Reading tested, screens built |
| Say what needs you, with real numbers, and hide what is empty | Home, recent clips in the full-height right panel and Claude prompt at the bottom | Layout checked in large and compact window pictures |
| Show the last edited takes as pictures, or those waiting to be cut when none was edited, and open one with one click | Home. One low row with one or two under the camera's picture, big pictures while the camera is off | Which takes and when tested, layout looked at in pictures. Clicking not tried by hand |
| See your camera and mic level as soon as Home is open. Off by hand it stays off | Home. The power button turns it off | When it comes on and when it doesn't tested with a pretend camera. Live camera not tested |
| Record right on Home, with Stop, Pause, Mute, the marks, Restart and Cancel under the picture | Record on Home. Open in Record for the whole page | Tested with a pretend camera, pictures looked at. Live camera not tested |
| Show what is being worked on, what is ready to look at and what was filmed in the last month | Home | Built, tests written, not run yet |
| Start a job with a sentence, a skill, a style or an idea, and say why when it can't | The box on Home, Use it, Use this style, Start an edit | Built, tests written, not run yet. Never with the real Claude |
| Give Claude a take, a clip or a file to work with | Attach, under the box on Home, or drag it onto the box | What a job gets tested. The menu and dragging built, not tried by hand |
| Answer a question about your takes, footage and ideas, with a read-only Home answer and a metadata-only job | The box on Home, with a question | Which words are a question, the list of tools and the sandbox tested with a made-up Claude. Once with the real one, with made-up footage |
| Show the clips and takes Claude found as pictures, and open one at its moment | Under an answer on Home, and on a job's page | What is kept tested, the tiles built |
| Find the takes worth recording in a rough take, one long and up to six short, and write their scripts | Rough take, in the bar after you stop or in the take's menu | Tested with made-up AI answers: order, moments outside the take, no long or no short one, too short, failure. Not yet with a real AI or a real rough take |
| See its step in Jobs, stop it there, and open what it made | Jobs, Rough take | Tested. Pictures checked, clicking built |
| Keep a rough take run while you record: it waits and goes on after | By itself | Tested with made-up AI answers |
| Read a rough take with another lens, which adds a new set | The lens above the cards | Tested with made-up AI answers. The menu built |
| Show the takes to record as cards, all of them or one run's, the long one first | To record in Ideas | Order and grouping tested, pictures checked, clicking built |
| Play the rough take where a part of a script was said, and stop at its end | A click on a part, in a card | Tested with a made-up take and no sound |
| Keep the script an idea had before, and bring one back without losing the one that is there | Older versions, beside Script | Tested, menu built |
| Remember links and pictures to show in a take | Show on screen, in a card | Saving tested, choosing and dropping built |
| Say on a take that it came from a rough take | Record it, from a card | Tested without a live recording |
| Put a take from no project into its own before a rough take, once, and keep the run going while it moves | Rough take | Tested with made-up takes and AI answers |
| Record a card's take into the rough take's project | Record it, from a card | Tested without a live recording |
| Let Claude read and add ideas, and change them if you allow it | `list_ideas`, `get_idea`, `add_idea`, `update_idea` | Tested without an AI program |

## Record

| What | How | Status |
|---|---|---|
| Record the camera at its own size, never scaled | `R` | Tested with generated 4K video, and used for a real take |
| Stop and save. In a room it is End, and asks first | `Cmd+.` | Used for a real take. The question tested |
| Ask before a recording is thrown away, started over, or ended by a key, by quitting or by an update. It goes on while it asks, and Return, Esc and no answer keep it | Automatic | Tested with a made-up camera, pictures looked at. A real log out not tried |
| Take a click or a key within a second of Record as the same press | Automatic | Tested with fast clicks and keys |
| Go on recording while you look at another page, with the time, Pause, Marker, End and the way back in a bar at the top | Any page at the left | Tested with a made-up camera, pictures looked at. Not tried in a real call |
| Go on recording with the window closed, with the time in the menu bar | The red button. Click OpenCam in the menu bar or the Dock to have it back | Tested with a made-up camera. Not tried by hand |
| Say Paused, with the time in orange, wherever the recording shows, and save a paused take again every minute | Automatic | Tested, pictures looked at. Forced quits during a pause with a made-up camera lost under 0.2 seconds |
| Open the new take in the editor after Stop, at its start | Automatic, or Settings, When you stop a take | Tested with made-up takes. Not tried with a real camera |
| Say that the take is saved, with Continue recording, New recording and Trash, or with Open it when you stay in Record | A bar at the top, after Stop | Tested with made-up takes, buttons built |
| Clear the timeline and the numbers in Record once a take is done | Automatic | Tested with made-up takes |
| Pause and resume in one file, with the gap removed | `Space` | Tested |
| Mute the mic, which writes silence so sound stays in sync | `M` | Tested |
| Save the mic as its own 48 kHz, 24-bit WAV | Automatic | Tested |
| Keep a take if the app or the Mac stops while recording, and finish it at the next start | Automatic | Tested with a made-up camera: forced quits at 1.5, 8 and 18 seconds, each missing about half a second or less of video. Not tried with a real camera or a real power cut |
| Keep a take when its disk is pulled out, and finish it when the disk is back | Automatic | Tested with a made-up camera and a disk image |
| Keep your sound in the video when the camera freezes, with the last picture held | Automatic | Tested with made-up picture and sound |
| Keep saving the video when the mic goes quiet, and say so | Automatic | Saving tested with made-up picture and sound, the message built |
| Save when the Mac goes to sleep, and after waking go on in the same take, or ask with Continue Recording first | Automatic | When it goes on and when it asks tested. A real sleep not tried |
| Go on when neither picture nor sound arrives, with the last picture and silence, and ask the devices again | Automatic | The file tested with made-up picture and sound. Asking real devices not tried |
| Pick the camera, mic and picture size | Menus at the top | Built |
| A camera that sends its picture the other way up, between black bands, is set to the same size turned around before a take, with a message | Automatic | Band finding tested with generated frames and a real frame from an Osmo held sideways at 1080x1920. The turn itself not yet tried with a live camera |
| Pick the landscape picture when the same size comes both ways up | Format set to Auto | Tested |
| Record with the mic you chose. With none chosen, a separate mic on a cable comes before a camera's own mic, then the Mac's, and Bluetooth only when nothing else is there | Automatic | The order tested with made-up mics, and the pick checked with a real RØDE and Osmo |
| Say which mic records when your separate mic is not connected and a lesser one records, or a lesser one records while a separate mic is connected | A message at the top, with a button to use the separate mic | The words tested with made-up mics, the message built |
| Save as HEVC or ProRes 422 HQ | Settings | HEVC tested, ProRes used for a real take |
| Go on when the camera or mic is unplugged, say so, and take it back in the same file. Another mic helps out meanwhile | Automatic | What it decides, the clock and the file tested with made-up devices. A real cable not tried |
| Ask before quitting while recording, and save first | Automatic | Tested with a made-up camera |
| Warn under 10 GB free, and about 15 minutes before the disk is full. Save and stop under 2 GB | Automatic | The minutes and the words tested, a full disk not tried |
| Pick size, frames a second and type, reconnect, see the USB speed | Camera settings | Choosing tested, panel and reconnecting built |
| Zoom in on any camera, 1x to 4x, and move the zoomed picture left, right, up and down. Kept for each camera. The recording keeps the whole picture; only the finished video is zoomed, in the preview, the editor and every export | Picture, Zoom | Placement, the picture drawn, and a whole export checked by pixels with generated video. Real camera not tried by hand |
| Set an iPhone with two lenses to 0.5x, its wider lens, or back to 1x. Not during a take | Picture, Zoom | Names and lens choice tested with made-up cameras. The lens switch checked on an iPhone 15 Pro. Uses a macOS call that is not public |
| Tell that iPhone its lens again after the camera starts, after a pause on the phone, and when the filled-in button is clicked, so the picture matches it. Not during a take, or with Center Stage | On its own, and Picture, Zoom | When to say it tested with a made-up clock. Not yet tried on a real iPhone |
| Show what a camera can change: Center Stage (wider view) on or off, and the Mac's Video Effects panel. Nothing for a camera that has neither | Picture | Which camera gets which row tested with made-up cameras. Checked on a real iPhone only for what it reports |
| Go down a size when nothing arrives | Automatic, in Auto | Which size is tested, the rest built |
| Camera and mic off when not recording | Automatic, click the picture to turn on | When they go off is tested, with a real camera built |
| Mirror a camera for new takes | Picture panel | Built |
| Keep the take's shape when another app changes the camera's size: bars instead of stretching, a message, tries to set your size again, notes on the timeline | Automatic | Fitting and the tries tested with generated video. Not tried with a real camera or a second app |
| Say when no picture arrives, and copy the camera details | Message, Help menu | Built |

## See what is happening

Everything fits in the window at any size down to 800 by 600. Tested at six sizes, without a camera.

All built: a How to card, tooltips on everything, `?` to read more about what the mouse is on, live preview, picture size and real frame rate, dropped frames, file size, free space, mic level with a clip warning, a red banner while muted, a timeline of pauses, mutes, cuts and stars, and a list of saved takes.

### Rooms and wallpaper

| What | How | Status |
|---|---|---|
| Go between Record and the Cutting room. The camera rests in the Cutting room | The sidebar | Built |
| See camera, microphone, network, AI, active jobs and registered storage throughout the app | Hover for immediate labels or click the top-right status icons | Layout checked in room pictures |
| Use any connected camera or iPhone by itself, hide one, and register drives for the storage count | Settings, Cameras and Storage | Camera choice, availability and storage filtering tested with fixtures. Live hardware not tested |
| Fold the sidebar to icons, with the name of the one under the mouse shown at once | The button beside OpenCam, or `Ctrl Cmd S` | Folding tested and looked at in pictures. The names not tried with a mouse |
| Dismiss notification banners, including the 4K reminder, independently of their settings and action buttons | Click the x at the right of the banner | Shared button, actions and event changes tested with a simulated click |
| Open the take you recorded last | The card at the bottom left | Built |
| Only one OpenCam open, also with two copies of the app. A test copy is another app and opens beside it | Automatic | The locks are tested. Opening the two together not tried by hand |
| Put Dusk, Dune, Night or your own picture behind the window | Settings, Look | Tested: words are readable on each, also on a white photo |
| Solid panels, stronger contrast, no motion | macOS's Accessibility settings | Contrast tested, the rest built |

### Tour and help

| What | How | Status |
|---|---|---|
| A tour of the recording screen: camera, mic and picture, the picture, record and the recording bar, the script, screen sharing, the takes. Shows once by itself, also once for people who update | Opens by itself, then Help, Show Tour | Order, skipping, remembering and keys tested, drawing built |
| A tour of the editor, shown the first time a take is opened: timeline, cut, insert and record over, masking, notes, Items, Transcript, Color, Sound, Export | Opens by itself, then Help, Show Tour | Order, skipping, remembering and keys tested, drawing built |
| A short tour of notes: add, move, end, tags, links, the whole video, sending to Claude | Help, Show Notes Tour, or the Notes section of the How to card | Built |
| Never turns the camera on, starts a recording or changes a take, and never opens while recording | Automatic | Tested |
| Skip is remembered, separately for recording and editing | Skip, or Esc | Tested |
| Each stop has Learn more, which opens the How to card at that entry | Learn more | Links tested |
| Search the How to card by name, words or key | Search field in the card | Tested |
| Open the How to card from Settings | General, How to | Built |
| Every how-to has its features and since which version, and the search finds it by its feature | Under each how-to | The data and the search tested, clicking a feature built |
| Every feature by area, with its how-tos | Features, at the top of the How to card | Looked at in pictures, clicking built |
| Short films without sound, played where they are | Click the picture. A play sign marks a how-to that has one | The files tested, playing built |
| What's new guide: a page and a small picture for each recent change, and how to plan an edit with notes. Opens once per edition, after the tour, never while recording. Arrow keys page, Esc closes | Opens by itself, then Help, What's New in OpenCam, Settings, General, or the How to card's What's new | Words and once-per-edition tested, drawing built |

## Teleprompter

| What | How | Status |
|---|---|---|
| Write or edit a script right in the panel, also while recording, keeping your place | `Cmd+N`, `Cmd+E`, or double-click a line | Tested without a camera |
| Reopen a recent script | Script menu | Built |
| Choose where new scripts are saved | Settings | Built |
| Open a `.md` or `.txt` script, with formatting removed | `Cmd+O` | Tested |
| Show it at the side, in a box over the picture, or not at all | `T` | Built |
| Move the box and resize it, both ways | Drag it, its corners or its edges | Tested without a camera |
| Move one line | `Up`, `Down` | Built |
| Jump to a line | Click it | Built |
| Change the script's text size | Buttons above the script, or `+`, `-` | Sizes tested, buttons built |
| Follow Voice, processed on this Mac, not listening while a paused take plays back | `V`, or the switch above the script | Matching tested. The playback hold is built, not tried by hand |
| Write a script from what you say or a link, a type, a style and a length, as a new file that opens ready to read | `Cmd+Shift+N`, script menu, File menu | Built, not tried with Claude |
| Say "Stop the take first" during a take, and "Still writing a script" while one is being written. Starting a take stops it | Automatic | Built |
| Long scripts in headed parts that each stand alone | Length 2 to 10 minutes | Built, not tried with Claude |
| Good or Bad with a reason, kept in `scripts/ratings.md` in the Training folder and used for the next script | Above a generated script | Built, not tried with Claude |
| Copy a style from a reel's link, a dropped video or its pasted words, and save it in `_Playbook/script-styles/`. Add to Style asks first and moves the old version to the Trash | Style, From a link or video | Built. A link needs `yt-dlp` |
| Read types and styles from your content library folder each time, never copy it | Settings, AI, Scripts | Built |
| Use the studio folder as the content library when no folder is picked and it has a `_Playbook` folder. A picked folder always wins, also when it can't be found. The page says which is used and why | Automatic. Settings, AI, Scripts | Tested with made-up folders |
| Chat with an AI about the open script, beside or under it. It gets the script and the chat so far, and answers in words | Chat, above the script | Tested with made-up answers, and pictures looked at narrow and wide. Not tried with a real AI, and clicking not tried by hand |
| Put a suggestion in the script with Use this, and take it back with Undo. Old lines that are gone, or there more than once, change nothing. The script from before is kept each time | Under a suggestion | Tested |
| Say why the chat can't be used while the camera rolls, with Pause, and stop an answer when a take starts or goes on | Automatic | Tested without a camera |
| Keep each script's chat after a restart and through a new name, clear it, and bring it back | Automatic. Clear chat, in the chat's menu | Tested |
| Go on with the chat in the editor, about the open take's script. The same chat as in Record, never two that write over each other. Which words it is about: the script's file, else the lines recorded with, else what is said in the video | Chat, above the words | Tested with made-up answers, and pictures looked at in every size, wide and tall, large and 800 by 600. Not tried with a real AI, and clicking not tried by hand |
| Use this from the editor: only the script's file changes, also where it is open in Record. Never the video, its words, cuts or Undo. Read only when the file is gone or there is no script | Under a suggestion | Tested |
| Type in the editor's chat without setting off the editor's keys, and get them back with a click elsewhere | Automatic | Tested with made-up keys and clicks |
| Keep an answer on its way, and the question being typed, with its script when you open another script or take | Automatic | Tested |
| Give the chat your own instructions and files from `_Playbook/script-partner/`, for all, short or long scripts. Only .md and .txt files inside the content library are read, also behind links | Settings, AI, Scripts shows what is read and what is not | Tested with made-up folders |
| Keep every generated script in the Training folder on this Mac, `scripts/runs/`: what you put in, what was pulled in, what was sent, what came out and each rating, one file each, never deleted by the app | Settings, AI, Training data, Show in Finder | Built |
| Keep everything the AI features learn from you in one folder on this Mac, a folder for each, with a README. Show it, export a copy (with the script runs as one .jsonl file), or clear it to the Trash. Older places are moved in at launch | Settings, AI, Training data | Moving in, export, clear and the README tested with made-up files. The buttons not tried by hand |

## Mark cuts while recording

Marks are notes saved with the take. They never change the video.

| What | How | Status |
|---|---|---|
| Cut the last sentence, and again for the one before | `X` | Tested |
| See what Scrap would cut | Red dashes on the recording bar | Logic tested, view built |
| See your words as you talk (macOS 26) | On the recording bar | Tested with a recording, not with a live mic |
| Cut from here to there | `I`, then `O` | Tested |
| Go back a line and cut the bad try | `B`, or click an earlier line | Tested |
| Star a good moment | `K` | Tested |
| Undo and redo marks | `Cmd+Z`, `Shift+Cmd+Z` | Tested |
| Look back on the recording bar: scroll, zoom, whole take | Scroll, pinch, `Cmd +`, `Cmd -`, `Cmd 0` | Logic tested, controls built |
| Cut an older part while recording | Click a sentence, then `Delete` | Logic tested, controls built |
| Move a mark | `Option` and an arrow, or drag it on the timeline | Logic tested, controls built |
| Scrap again goes back a sentence each press, past what is already cut, to the start; the bar zooms out | `X` again | Logic tested, built. Not tried by hand |
| Paused take or continued part: play back from a click, in the camera's place, mirrored, zoomed and framed like it | Click the bar, `Space` | Logic tested, built. Not tried by hand |
| Paused take or continued part: continue recording at the end | `Return`, or Continue recording | Logic tested, built. Not tried by hand |
| Paused take or continued part: split, remove a split, bring a cut back | `C` or `S`, `Delete`, Don't cut | Logic tested, built. Not tried by hand |
| Paused take or continued part: hide the cuts, playback skips them | `H`, Show cuts | Logic tested, built. Not tried by hand |
| Splits and taken-away cuts saved with the take | Automatic | Logic tested. Not tried by hand |
| Write a note on the picture while recording or paused. Recording goes on | Double-click the picture (Option-double-click with a vertical screen share) | Typing, keys, clicks, saving and the moment tested in parts. Not tried on a real take by hand |
| End a note at this moment of the take | End now, on its card or its label | Clicks and saving tested. Not tried on a real take by hand |
| Notes survive a crash in the middle of a take | Automatic | Tested with a made-up cut-short take |
| Set how far a button reaches | Right-click Scrap, Cut in, Cut out or Back line | Logic tested, controls built |

## Screen and frame

The camera and the screen are saved as separate videos at full size (`<take>.mov` and `<take>.screen.mov`, and `<take>.monitor2.screen.mov` and up for more monitors). Layout changes are saved with the edits. Export puts them together.

| What | How | Status |
|---|---|---|
| Pick a screen, window or app to record while you talk | Add screen | Saving tested, picking and capturing built |
| Fill the display with the live picture, idle, recording or paused, with all of what is recorded in view | `F`, or Full screen with the big buttons | Layout, keys and the unchanged recording state tested with made-up pictures. macOS full screen and a live camera not tried |
| In full screen, show the buttons when the mouse moves and hide them 3 seconds after it stops, never under the mouse or with a menu or Picture open | Move the mouse | Tested. VoiceOver built, not tried |
| Leave full screen, back to how the window was | `F`, `Esc`, the green button, the menu bar, or going to another room | Logic tested. The real green button and menu bar not tried |
| Just you, screen over you, or you over the screen, switched while recording | `1`, `2`, `3` | Playback and export tested with generated video, keys built |
| Show you and the screen side by side, half and half or the screen wider, you in a circle or over the screen's edge, or only the screen | The row of pictures above the recording buttons, `4` to `9` | Places, switching during a take, undo and export tested with generated video. Row and live picture looked at in pictures. Not tried with a live camera and screen, keys built |
| Put yourself on the other side | Swap sides, in the Screen menu or right-click | Tested, menus built |
| The screen's box takes the window's own shape, also when you resize it | Add screen | Shape tested, live windows not |
| Let the screen cover the whole picture behind you, or its place next to you | Fill | Tested |
| Even space and round corners between the pictures in the side by side layouts, on or off, also after recording. Takes from before stay edge to edge | Margins | Tested, with masks on both, and pictures of every old layout compared pixel for pixel |
| Keep several watermarks and show one, in a corner or in the middle of the top or bottom. The one used last is on again next time | Watermark, under Brand in the Studio's Show tab | Saving, the six places and the layer after Stop tested. The strip looked at in pictures. Not tried in a live recording |
| A picture behind the people and the screen, in the margins, between them and beside a screen that doesn't fill its place. It can change while recording, and for any part afterwards. A file that is gone leaves the plain color, and takes without one look as before | Background, under Brand in the Studio's Show tab. In the editor, right-click the Layout row, or This part | Saving, switching during a take, the drawn picture, smooth moves and a missing file tested with made-up pictures. Record never has it, also tested. Not tried in a live recording |
| You, your guests and the screen glide to their new places when the layout changes, in 0.4 seconds, and what comes or goes fades, in the editor and the export. One choice for the whole take. Takes from before cut, as they did | Layout Changes: Cut or Smooth, right-click the Layout row, or This part | Tested with made-up takes, wide and tall, guests included. Old takes compared frame by frame. Not yet with a real recording |
| Record every screen at its own size, also after switching or resizing a window | Automatic | Files and export tested, not with a live screen |
| Remove the screen, or right-click it for more | The X on it | Built |
| Change when and how the screen shows, after recording, with every layout, also when it never showed | Layout row in the editor | Changes and export tested, dragging built |
| See every person and screen on a row of its own, with a bar where it is in the video, empty where hidden and stripes where not recorded. Click a bar to select it and Hide exactly that bar. Click an empty stretch to switch to that screen, show it or add the person, and Show both. One undo step each | [Timeline rows](features/editing/layout.md), under the Layout row | Tested with made-up takes: what the rows say, hiding, switching, showing, clicks and drags. Looked at in pictures drawn off screen. Not tried by hand, with VoiceOver or with a real recording |
| Move, resize and crop your face or the screen after recording, with snapping, or nudge it with the arrow keys | Click it on the editor's picture | Tested with made-up takes and a simulated mouse, horizontal, vertical and camera-shaped, editor against export |
| Put either one in front, hide it, or put it back where the layout has it | The buttons next to it, or right-click it | Tested |
| Pick another layout for the part at the playhead, or for the whole take, and split a part | The row under the video, and This part. In a small window, Layout next to Original | Tested |
| Move and resize the floating rectangle while recording | Drag it, or a corner | Built |
| Vertical screen sharing fills the frame with two panels, screen above or below the camera | Screen above me, Me above screen | Placement and compositing tested with generated images, live dragging built |
| Resize the vertical panels, swap them and reframe their contents | Drag the divider, drag either panel, or double-click a panel and drag its picture | Placement and compositing tested, live dragging built |
| Switch from any app | `Control+Option+1`, `2`, `3`, and `Space` to pause | Built |
| Horizontal, vertical or camera-shaped video | Frame menu | Export tested, menu built |
| Frame expansion: widen the take with a bigger scene made by AI, keep it, and use it on any take | Frame: expanded, then the Expansion tab | Built |
| Your frame sets the perspective and scale. The room picture guides style. The laptop can be closed, cropped or omitted | Automatic | Built |
| A mic crossing the bottom edge continues at its original position and scale. The stand and base may stay out of shot | Automatic | Built |
| An ordinary desk with corners, and a square room | Automatic | Built |
| A laptop or mug in front of a corner of your frame stays whole | Automatic | Built |
| See and change what the AI is told | Settings, AI, Frame expansion | Built |
| A take framed vertical gets a vertical expansion: the video stays 9:16, 2160 by 3840, with the AI scene above and below the camera, and the camera cut in at its sides for Medium and Large | Frame: vertical, then the Expansion tab | The picture, the canvas, the mask and the saved file are tested; one real KIE render on a real vertical take was checked by eye |
| Say what is off with an expansion. It is kept on this Mac with its pictures, for later fixes, and nothing is sent | Expansion tab, Give feedback... | What is kept and the list are tested, the box is built |
| The expansion has the take's own color, and the grade covers both | Automatic | Built |
| Rooms in the raw package | Export, Raw package | Built |

With Add screen, OpenCam's own window shows up if you record the whole screen it is on. Pick one window or app instead, or use Present.

## Hide apps and windows

Apps and windows that stay out of what is shared and recorded. Tested with made-up apps and windows, and in real recordings of a real monitor. **Not tried in a stream or by hand yet.** What is hidden is not recorded, so it can't be brought back. A name in the menu bar, an icon in the Dock and a password manager's popup inside a browser still show.

| What | How | Status |
|---|---|---|
| Leave hidden apps and windows out of a whole monitor or an area, from the first picture, with their sound | Automatic | Tested in a real recording of made-up apps, the sound built |
| Hold the last good picture until macOS confirms a changed list, and say why if it can't | Automatic | Tested, about a second in a real recording |
| Password managers hidden from the start, and one taken off stays off | Automatic | Tested |
| Keep the list of apps after a restart. Windows until they close or OpenCam quits | Automatic | Tested with made-up windows |
| Hide or show an app or a window, before or during a take | Screen on the picture, a right-click on the screen, the line in the Studio's Side panel, or Hide from Screen while presenting | What is in the menu tested, clicking built |
| Say how many hidden things are open, with a red dot while a take records | The Screen pill and the line in the Studio | Tested, the pictures drawn off screen |
| Add an app that isn't open, and take one off | Settings, General, Add App... and the x | The list tested, the buttons built |
| Say so when you pick one window or app that is on the list, which then shows | Automatic | Tested with made-up apps |
| Ask before sharing a monitor without the Screen Recording switch: Open the List, Share Anyway or Cancel | Automatic | The answers tested, the question built |

## Keys and passwords

Keys, codes and passwords in a screen recording are found and covered. The recording keeps them. Tested with made-up recordings. **Not tried on a real recording by a person yet.** It can miss things, an ordinary password in plain text most of all.

| What | How | Status |
|---|---|---|
| Read the screen's text on this Mac and cover API keys, tokens, codes, card numbers and passwords it is sure of, for as long as they show, also while the page scrolls | Automatic, after a recording with a screen | Tested: nothing planted in a made-up recording can be read in its export |
| Keep what a key says out of every saved file, and leave the recording as it was | Automatic | Tested |
| Ask about what only looks like a password | Items, Masking: Cover or Leave it. Before an export too | Built |
| Take a cover off, or make it bigger or smaller | Show it, Size | Built |
| Read the whole recording again, keeping what was chosen | Check again | Built |
| Wait for the look before an export, or go on without it | Automatic | Built |
| Cover them in the four pictures of a clip before Claude gets them, or send no picture | Automatic, with Footage | Tested with a made-up clip from start to end |
| Say how many are covered on the quick recording card | Automatic | Built, the card drawn off screen |
| Turn it off | Settings, General, Cover keys and passwords | Built |

## Present

A whole monitor, or several, shown with your face on it, with OpenCam's window out of the way. Turning it on records nothing. Tested with a made-up camera and made-up monitors. **Real monitors with a real camera have not been tried yet.**

| What | How | Status |
|---|---|---|
| Start by one of four big buttons, each with a line that says what it is. The bar is as high as in a take | Record, Add screen, Open a room, and a green Presenter mode at the far right, when nothing records | Tested with a made-up camera |
| Presenter mode on and off with nothing recorded: no take and no file | The green button, or `Control+Option+F` | Tested with made-up monitors |
| Turn presenter mode off while a recording is starting: it starts all the same | By itself, with a camera | Tested with a made-up camera |
| Record from the pill, or stay presenting. The take is in presenter mode from its first moment | Record on the pill, `Control+Option+R`, or Start Recording in the menu | Tested with a made-up camera |
| In a room, stay in presenter mode when a take ends, and record again. Alone, the take opens | Automatic | Tested with made-up people |
| Present one or more monitors, before or during a take. The same take goes on in the same file | The green button at the far right of the Control bar | Tested, the window going away built |
| Present with no camera connected: the screen and the voice are recorded, no face floats, and it says so once | Presenter mode, with no camera | Tested with made-up monitors |
| Tick monitors in a list with a picture and the name of each, or All monitors. Ticks are remembered | Click, then Present or Return, with more than one monitor | Tested, the pictures built |
| Every chosen monitor saved whole, in a file of its own | Automatic | Tested with made-up monitors |
| Show them Follow my mouse (the video goes where the mouse stayed about a second), Side by side, or Staggered | The list, or Show in the menu while recording | Tested with a made-up mouse |
| Your face in a circle on the monitor the mouse is on, in the video where it is on the monitor. Dragged to another monitor, that one is the main one | Drag it | Its place in the layout tested, dragging built |
| Three shapes and three sizes of your face, and hiding it | Right-click your face, or the arrow on the pill by it | Tested |
| Go over to another monitor while one is recorded | The menu bar or the Dock | Tested |
| The time and the recording's buttons in a small pill by your face, and everything else behind its arrow. In a room one big Record, Pause and Continue, Marker, and End, which asks | The pill, `Control+Option+R`, `Control+Option+P`, `Control+Option+M`, or the menu bar | Tested with made-up monitors, pictures looked at. The real blur and clicks in other apps not tried |
| Move the pill anywhere on the monitor, or onto another one. It is there the next time too | Drag it by the camera or the time, or right-click it for a corner or By My Face | Where it goes, the menu and what it is dragged by tested with made-up monitors. Not dragged by hand yet |
| The pill sits right under your face, in the middle. Your face stays just far enough from the edges for it | Automatic, until the pill is dragged somewhere else. Let go near your face, it is back | Tested on six sizes of made-up monitors. Not tried on a real one |
| Your camera in the pill, small and live, also while your face is hidden | Automatic | Pictures looked at, not tried with a real camera |
| A soft moving line around each recorded monitor. It takes no clicks, and stands still with Reduce Motion | Automatic | Tested |
| The presenter symbol in the menu bar: green with Presenting, red with the time while recording, orange with Paused and the time while paused | Automatic | Words and colors tested, not looked at in the menu bar |
| Go back to the Studio, with a running take still going and only you in it | A click on OpenCam in the menu bar | Tested, the window coming back built |
| With several, go on with the others when one is unplugged or macOS stops sharing it, and say which. It is not added again by itself | Automatic | Tested with made-up monitors |
| Go on with camera and mic when the last monitor is unplugged or macOS stops sharing it, and say why | Automatic | Tested |
| Not start at all if one of the chosen monitors can't be recorded, and say why | Automatic | Tested with made-up monitors |
| After recording: the way for the whole take, and the main monitor of a part | The layout menus, Monitors, Whole Take and Main Monitor, This Part | Tested with made-up monitors |
| Each monitor as a track of its own in Separate Tracks and the raw package | Export | Tested with made-up monitors |

## Stream

Present, with people who join by a link. **Not tried with real people yet.**

| What | How | Status |
|---|---|---|
| Start a stream, before a take or in the middle of one. The link is copied | Stream, or Let Someone Join in the menu, or People can join in the list of monitors | Built |
| Say "stream" on the guest's page, and in the mail "the link to my stream". A Studio room's link says "call" | A stream's link, which ends in `#stream` | Tested in headless Chrome |
| Say what is missing when guest calls are off or not set up, and open that place in Settings. Present still works | Stream | Tested, opening Settings built |
| Send the invite from your own guest page's site, through Resend: one mail to each address, with a Join button. Your mail app has it ready when the site can't, and nothing is sent twice after an unclear answer | Email it, before a stream or under the arrow on the pill, with a guest page of your own that is set up for mail | Tested with a pretend site and a pretend Resend. Not tested with a real mail |
| Say where answers to an invite go | Settings, Calls, Replies to your invites go to | Built |
| See and write the chat on your monitor while you present: a colored dot at each name, the time, links you can click, a new message shown for a moment and a count of what is new | The chat button on the pill by your face | Tested with made-up people, pictures looked at. The real blur and typing over another app not tried |
| Keep the chat of each take in a file of its own, with the clock time and the time in the take. Private messages stay out of the raw package | Automatic | Tested with made-up people |
| Let a guest click a web address in the chat, in a stream or a Studio room. It opens in a new tab | The guest's page, Chat | Tested in headless Chrome |
| Several people join with the same link, at any time, also in the middle of a take. Each waits until you let them in | At the pill by your face: Let in or Not now | Built |
| Each person let in floats beside the others and has a place of their own in the video. Up to four at once, the others are heard and recorded | Automatic | Built |
| Faces over, beside or above the screen, only the people, or only the screen, switched while recording | View in the menu | Built |
| They see the monitor you are on, and only monitors you ticked | Automatic | Built |
| Every camera, mic, monitor and guest recorded on its own, each guest from when they came | Automatic | Built |
| Where the pointer was and what was clicked, beside the take. Never keys | Automatic | Built |
| Go back with everybody still there, in the Studio. The call goes on after Stop, until you leave the room | Back to OpenCam | Built |
| Say what is in the way before the window goes: macOS's switch, a call, a quick screen recording, a take still being saved | Automatic | Tested |
| Leave all of OpenCam out of the picture | Automatic | Built |

## Quick screen recording

A piece of the screen, from the menu bar or the Dock, with OpenCam's window open or closed. A real screen was recorded through macOS, with another area picked in the middle. The rest is tested with made-up pictures and sound. **A real camera has not been tried yet.**

| What | How | Status |
|---|---|---|
| The same menu in the menu bar and on the Dock icon | Click OpenCam in the menu bar, or right-click it in the Dock | What is in it tested, and the Dock's tried in the app |
| Pick an area, a window or a whole screen, on any display | `1`, `2`, `3`, then `Return` or a click. `Esc` goes back | The sums for dragging, resizing and more displays tested, the picker built |
| Move an area, and record the one from last time | Arrows, with `Shift` more. Record Same Area Again | Staying on its display tested, keys and menu built |
| Record from any app, stop and save, and pause | `Control+Option+R`, `Control+Option+P`. A switch in Settings, General | Built |
| Pick keys of your own for both | Settings, General. Click the keys and type others | What is accepted tested, the field built |
| Pick another area, window or screen in the middle of it. It pauses, and goes on in the same video | The corners on the pill, or Record Something Else in the menu | Tested with a real screen, the buttons built |
| Say No camera connected or No mic connected, and use any camera that is plugged in | Automatic, in the picker and the menu | How it looks tested, plugging one in built |
| Record the screen at every pixel it has, with the mouse pointer | Automatic | Built |
| A screen where nothing moves is still recorded at 30 pictures a second | Automatic | Tested with one made-up picture |
| Pause with no gap, and silence while the mic is off | The small pill, or the menu | Tested with made-up sound, buttons built |
| Your face in a circle, in the video where it was on the screen | My Face in the menu, or the person in the picker. Drag it, also while recording | Its place, its round shape and the finished video tested with made-up pictures. Live camera and dragging built |
| Your mic, and what the Mac plays as a voice of its own | Mic and Mac sound, in the menu or the picker | Built |
| Leave out OpenCam's own small windows: the pill, your face and the line around the area | Automatic | Built |
| Save it as a normal take in the project Screen recordings, with an MP4 that has a name people can read | Stop | Tested |
| Drag the video into another app, copy it, edit it, show it in Finder or throw it away | The card in the corner | Built |
| Ask before anything is thrown away: Save it, Keep recording, Start over or Throw away | X on the pill, or Cancel or Start Over in the menu | Tested, buttons built |
| Throw away to the Trash, and put it back, also later | Throw away, then Put it back on the card or in the menu | Tested, buttons built |
| Go on after an accidental Stop, in the same recording | Continue on the card | Tested with made-up pictures, button built |
| Add to a screen recording later, with the same tools, and open it again | Continue as a screen recording, the + in the editor, or `E` | Joining tested with made-up pictures. Not tried by hand |
| Start over with the same pick. The first try goes to the Trash | Start over | The Trash and the way back tested, recording again built |
| Throw one away while its video is still being made | The trash can on the card | Tested |
| Change when your face shows, in the words for a screen: Screen and Me, five layouts and no Angle row | The Layout row in the editor | Names and layouts tested, clicking built |
| Save it before the app quits | Automatic | Tested |
| Stop and save when the window closes, the display goes, the disk has under 2 GB left, or the Mac goes to sleep | Automatic | Built |
| Finish one that was cut short by a crash, at the next start, with its name and the Mac's sound | Automatic | Tested with a made-up recording |
| Do what After each take says, in Settings | Automatic | Built |
| Say so when macOS's Screen Recording switch is off, and go on once it is on | A card, Open the list | The card tried in the app, going on built |
| Get the switch back after an update, when macOS's list shows it on but it no longer counts | Open the list, on the same card | Once for each build is tested, macOS's own list built |
| Record one window without that switch | macOS's own picker, from the same card | Built |
| Stay open in the menu bar when the window is closed. On at first | Settings, General, Show OpenCam in the menu bar | Tried in the app, the switch built |

It doesn't start while a take is being recorded, on a call in the Studio, or with less than 2 GB free. While it records, Record says to stop it first. After each take, in Settings, is done for these too, but not for ones you throw away. OpenCam's main window is in the picture if it is open where you record.

## Studio

A room of its own for two people. The Record room has none of this.

| What | How | Status |
|---|---|---|
| Rooms in the Studio: a lobby, up to five open, each with one link, its own project, guests and chat until you close it | Open a room, the rows under Active rooms in the sidebar, the room's name above the picture | Making (also with one click, its name and Rename), entering, leaving, closing, deleting, the sixth one, and what is on disk tested. From invite to closed tested with OpenCam's own call page, a call server on this Mac and a made-up guest in Chrome. Its pictures looked at. Not tried by hand |
| Start recording by itself when the first guest is in the room, in the Studio and in presenter mode, and say so with Pause. Never for somebody at the door or an empty room, and not again in that visit once you stopped or cancelled one. A paused take stays paused | By itself. Settings, Calls, Start recording when a guest comes in | Tested with a made-up camera and made-up people. Not tried in a real call |
| Say Not recording while a guest is there and nothing records, with Record, and why when a recording can't start | On the pill, in the menu bar and in the Studio's picture, and a line that stays until Record, the x, or the last guest leaves | Tested the same way, pictures looked at |
| Tell each guest that the call is recorded, also one who comes later and one whose browser makes no copy of its own | A red label on the guest's page, and one line | Tested in Chrome with a call server on this Mac |
| A session log for each room: who asked, came, left and came back, weak connections, the recording, your screen, and whether each guest's own recording is all here | The room's three dots in the lobby, or its menu above the picture, Session Log | What is written and its words tested with a made-up call. Not tried with a real guest |
| Let guests in: whoever opens the room's link waits in a waiting room, where they see, hear and learn nothing. Nobody comes in or comes back without your click, also not with a pass their page kept | The waiting list in the Side panel, Let in or Deny | Tested with OpenCam's own rooms code, a call server on this Mac and made-up guests in Chrome: waiting, Let in, Deny, a reload, a full waiting room and a replaced link. Not tried on LiveKit Cloud or a real phone |
| Invite guests with the room's one link, with no name or email: each of you recorded on your own computer, picture and voice apart, theirs sent here during the call and put in the take, lined up by the Mac's clock | Copy Link, in the lobby or in a room. New Link in the room's menu. Settings, Calls | Tested the same way: two guests with the same name on one link, each recorded apart, one of them through a reload. The call's own copy of a guest who comes back in the same part is tested in two halves: in Chrome, and with made-up pieces in the app. Not tried on LiveKit Cloud |
| Send the link while recording: they are recorded from the moment you let them in, also after a pause | The same, during a take | Which part starts when, and the lining up through a pause, tested with made-up clocks. Not tried with a real call |
| In a room, one button to record, pause and continue, in the same place in the Studio, on the pill, in the menus and on other pages. End is apart and asks | The first button, `R`, or `Control+Option+R` | Tested with a made-up camera and made-up people, pictures looked at. The menus not looked at on screen |
| Leave a room and keep recording in it: the room, the call and the recording go on | Leave, then Keep Recording | Tested with a made-up camera and made-up people. Not tried in a real call |
| Keep everybody's own recording lined up through a long pause, with guests coming and going | Automatic | Tested with made-up clocks and sound |
| Leave a room at any time, on leaving the Studio and on quitting. Take out one guest | The bottom of the Side panel, the menu on the room's name, Remove on a guest's card. More, Leave Room | Telling the guest, sending the rest, and closing the call tested, with a host and guests in Chrome and a call server on this Mac. The questions and quitting not tried by hand |
| Who is at the door, in the room and invited, Mute and Remove on a guest's card, Invite again, and how many are in each active room | The People tab, the sidebar | Which list each is in, the counts and the words tested with made-up people, and drawn pictures. Not tried in a live call |
| A take whose files are gone leaves the list when you come back to OpenCam, and clicking it says so | By itself | Tested with a made-up take |
| Your guest sees the screen you share, and places it their own way | By itself, once you share | Size, colours, layouts and a guest who joins later tested with a call server on this Mac and a made-up screen. Not tried with a real shared screen |
| Your guest picks camera, mic and speaker, before joining and between takes | On the guest's page | Changing the mic, and holding it during a take, tested in Chrome. Changing the camera not tested, as the test has only one |
| Your guest joins on a phone: your screen fills it sideways, with zoom, and pictures to move or hide. After a lock or a turn, their recording goes on in a new piece, also while they wait to be let in again | By itself, on a phone | Tested with a made-up camera and mic, in Chrome set to the size and touch of an iPhone and a Pixel, and in Safari on Apple's iPhone simulator. Not tried on a real phone |
| The Studio in full screen, with a Side panel you can resize or hide | `F`, then drag the panel's edge | Tried on a real display: in, out and dragging the panel. Not with a guest or a shared screen |
| Fold the Bottom panel in steps: the numbers, then the words, then only a handle. Small icons under the words open Mic and sound, People and Script | Drag its top edge, or click the handle | The steps tested, and pictures looked at in a small and a big window. Dragging not tried by hand |
| Names of tabs and buttons turn into icons when they don't fit | By itself | Tabs tested at four widths, the rest looked at in pictures |
| Hear about a guest's weak connection only when sound or picture is really missing | By itself, on their card | The rule tested with made-up numbers. Not tried on a bad line |
| Put the camera back to its own size when another app makes it smaller between takes | By itself | When it tries tested with made-up sizes. Not tried with a real camera |
| See who is in the studio and how each is recorded | Side panel | Its pictures looked at with made-up guests. Not tried with a real call |
| Record's row of layouts, for whoever is here: you, a guest, camera 2, the screen | The small pictures in the Side panel, under People, or `1` to `9` | Which ones show, switching and the keys in the window tested. The keys in other apps not |
| Change the shared screen, its layout, side and Fill while recording | Screen menu, when you hover over the picture. The same as in Record | Saving, undo and export tested. Not tried by hand |
| Record a Zoom, Meet or FaceTime call with the guest's voice as its own track | People, Share a call's window | Writing it in time with the mic through pauses tested with made-up sound. Not tried with a real call |
| Keep the camera's settings when a call uses the same camera | By itself, from Record to Stop | Holding and letting go tested with a made-up camera. Not tried with a real call |
| Add the video a guest recorded, lined up by sound or by a clap | Guest, Add Guest | Adding, removing and undo tested with made-up video. The panel not tried by hand |
| Change the guest's name, volume, silence and voice by themselves | Guest, under the editor's picture | Volume, silence, voice off and cuts tested in exported sound. Remove Noise and Sound built |
| Copy or save a take's whole transcript as text, with names, times and the chat. Made first if it isn't there | A take's right-click menu, the Transcript panel's menu, the line after a call | Tested with made-up takes and a stand-in for the speech model. Menus not clicked in the app, no real speech |
| The transcript of a call is made by itself when the speech model is already here, and a recording stops it | By itself after a take with guests | Tested with made-up takes and a stand-in for the speech model. Not after a real call |
| Who said what, by name, for AI programs you connect and in exported packages | get_transcript, Export | Tested with made-up takes |
| See who said what in the transcript, and each voice as its own file, track and role in a raw package | Transcript, Export Raw Package | The package tested. Two people's real speech not tried |
| Save who talks when, for editing later | By itself when a podcast take ends | Tested with made-up sound |
| You, camera 2 and the screen together: Side by side, Stacked, Speaker, Screen beside, Screen stage, or one alone | The row of layouts, or right-click a picture | Every layout exported in every frame and its pixels checked. Not tried with live cameras |
| Keep the face when a camera is cut to fit | Automatic | The sums tested, finding a live face not |
| Mark a moment to come back to | `D`, or Marker | Saving and undo tested |
| Change the layout after recording | Layout row in the editor | Changes, undo and export tested, clicking and dragging built |

## Edit a take

Edits are saved in a small file, apart from the recording. The recording itself is never changed.

| What | How | Status |
|---|---|---|
| Open a take | Click it in the list | Tested with a copy of a real take, click built |
| Play with the cuts skipped | `Space` | Tested |
| Split everything at the playhead: picture, voice, view, layers, captions, masks and notes | `C` or `S`, Split, or right-click and Split Everything Here | Tested: one step, one Undo, and the pictures and the sound are the same after it. Not tried by hand |
| Split one of them, silence a piece of the voice, hide a piece of the picture, join two pieces | Right-click it on the timeline | Tested, an export with a hidden picture too. The menus built, not tried by hand |
| Cut, split, undo, show the original | `I` and `O`, `C` or `S`, `Delete`, `Cmd+Z`, `U` | Cut, split and put back tested, the rest built |
| Adjust a cut | Drag its red edges, or click Don't cut in the Items panel | Logic tested, dragging built |
| Record over from any point, and switch back to the original | `N` | Saving, playing and exporting tested, recording it in the app built |
| Go back and edit in the middle of recording | `E` | Built |
| See the new part grow inside the take while you record it | On the editor's timeline | Where it goes is tested, the view is built |
| Continue recording, as one video, with the full Recorder controls | `E` in the editor or the +, then Continue Recording | Saving, playing and exporting tested, recorder navigation tested |
| Continue or edit a take that ended early | Continue Recording or Go to Cut in Record | Navigation tested, live-camera interruption not yet tried |
| Add a new part, and hold Cmd or Shift and drag it to move it | `A` | Saving, playing and exporting tested, recording and dragging built |
| Move a part to the start, the end or between two others | Hold Cmd or Shift and drag it, or right-click | Logic, playing and raw package tested, not tried by hand with a mouse |
| Duplicate a part | `Cmd+D`, or right-click | Logic and playing tested, menu built |
| Put a clip, a video or a picture in between two parts | Drop it on a split, from Footage or Finder | Where it goes, the marks, undo, opening it again, the picture, its sound, an export and the raw package tested with made-up files and a made-up drag. Not dragged with a mouse |
| Make a part shorter or longer | Drag its edges | Logic tested, not tried by hand with a mouse |
| Show or hide the cuts | `H`, or Show cuts | Timeline tested, switch built |
| Zoom, and change the timeline's height | `Cmd +`, `Cmd -`, `Cmd 0`, pinch, `Cmd` scroll, slider, the handle above | `Cmd` scroll tested, the rest built |
| See the whole take while zoomed in, and drag to any point | The strip above the timeline | Built |
| Silence the voice and keep the picture | `M` | Tested |
| See the picture and sound of every part, also added ones | Editor timeline | Tested with generated video |
| Turn picture or voice off, set the volume | Beside the timeline | Built |
| Remove noise from the voice | Remove noise, beside the timeline | Tested with generated sound, not a real voice |
| Take the noise out from under the words too, on this Mac | Clear voice, at the top of the Sound tab | Tested, with the real program and with a stand-in: less noise, the same length, in sync, long takes in pieces, stopping, undo, export and a failure. Tried on copies of two real takes by measurement, not by ear |
| Add and remove parts of OpenCam: Transcripts and Clear voice. Nothing downloads without a click, each file is checked, and an export asks before it leaves Clear voice out | Settings, Add-ons, and where one is needed | Tested against a server on this Mac: adding, a wrong file, cancel, no internet, a full disk, quitting, removing, in use, taking Clear voice from an older app. Clear voice downloaded once for real. Not tried on a Mac that has never seen it, or on Intel |
| Show the add-ons once on a Mac that never had OpenCam, all off, with Add and Skip | The first time the app opens | Tested with made-up homes: each sign of earlier use, once only, nothing downloaded by itself. The page drawn, not clicked through on a new Mac |
| Turn guest calls on or off, with nothing to download. Off only where OpenCam is new | Settings, Add-ons, the first-open page, and Invite | Tested with made-up calls: a new Mac, an existing one without call settings, the Studio alone, turning on from Copy Link, and a take with a guest opened and exported while they are off |
| List what is found and not cut yet, and what is cut, for repeats, pauses, fillers and slips, with a count of only what is left. Cut one or all, Undo one or all, Check again | Items panel | Tested, panel pictures looked at |
| Your own cuts, blurs and stars, and change several at once | Items panel, My cuts below it | Selecting and changing tested, panel built |
| Repeats, slips and fillers are found by themselves once a take has a transcript, kept with the take, and used by Clean up. A model that sends text off the Mac does it only with the switch on (it starts on) and after it was picked or used once | Items panel, and Find repeats as soon as a take is ready in the AI settings | Tested with made-up answers, not with a real model |
| After Insert, Record over or Keep recording, about 8 seconds on each side of each join are read for the same words said again (the copy in the original recording is the find) and for a sentence left unfinished. Words only, no AI. Listed under Repeats and Slips, redone when a part is added, changed or removed, cut by Clean up, kept apart from the other finds | Items panel | Tested with made-up words and a made-up take, not with real takes |
| Clean up in one click, or cut what you ask for, with Apple's AI on this Mac | Items panel | Tested |
| The same with Claude, with your own API key | Settings, then Items panel | Tested without calling Claude |
| The same with ChatGPT and your ChatGPT plan, or a model in Ollama | Settings, then Items panel | Tested with both, on a few made-up sentences |
| Find what was said twice, also in other words or half way through a long run, with Claude, ChatGPT or Ollama, in Clean up and Check again | Items panel | Tested with made-up answers, not yet with a real model on a real take |
| All the tries at one line are one row in Repeats, "Said 3 times, kept the last", before cutting and in Already cut. Click a try to hear it, Keep this one keeps another, Cut, Don't cut and Undo act on the row, and the chip counts rows. A model may add a note that an earlier try was better, which changes nothing. Hovering or selecting a row marks its tries on the timeline | Items panel, Repeats | Grouping of 2, 3 and 4 tries, an unfinished last try, swapping before and after cutting with one undo, and a missing note tested. Panel pictures looked at. Hover and play not tried by hand |
| Choose what Clean up runs: a switch for Repeats, Slips, Fillers and Pauses in the gear next to it, with the settings each kind already has. It runs in that order, as one undo, never over hand cuts or declined finds, and the line under the button says what is off | Items panel, the gear next to Clean up | Switches, order, hand cuts, declined finds and one undo tested with a made-up take. The gear drawn in dark mode, not clicked by hand |
| Pick which Claude or ChatGPT model reads, and see which one did | Settings, then the note after a run | Tested with a made-up Codex. Not tried against a real Codex |
| A log of every Clean up, Check again and find by itself, on this Mac | Show log, in Settings and under the result | Tested |
| Write a note about yourself that goes with every AI action, and change the instructions for Clean up, Cut what I ask, Repeats and Fillers. The answer format stays fixed. Reset to default, and an edited mark | AI settings, under Make it fit you | Tested with made-up models that keep what they were asked. The settings drawn in dark mode, not clicked by hand |
| Keep your decisions on the AI's finds on this Mac and, after 20 for an action, add a few as examples. A switch, Show and Clear | AI settings, under Make it fit you | Tested, including undo, the switch, the size limit and the editor's actions. Not tried against a real model |
| The Clean up log says whether default or edited instructions, About you and examples were used | Show log | Tested |
| Let an AI program on this Mac read transcripts, cut, put back, star and rename | Connect, in the AI settings | Tested without an AI program. Settings changes and distinct backups tested, the buttons built |
| Let an AI program start a recording, after a countdown you can cancel, and pause it. To end one it can only ask you | Let agents start recordings, in the AI settings. Off at first | Everything but the recording itself tested. Not tried with a real camera yet |
| Let an AI program import a video, or attach a camera file to a take | Connect, in the AI settings | Tested with generated video, without an AI program |
| Review AI work from OpenCam and Footage, including Frame expansion, with tool and skill locations | Jobs, Any process and Filters | Built. Tested with simulated expansion and tool events |
| Rate any job Good or Bad, add a note and track training stages | Jobs, Leave feedback | Storage and filters tested with temporary data |
| Claude works in the background on a job: two at once, one render at a time, none while recording, stop, continue, questions, new versions, and nothing lost by quitting or a crash | Jobs, on the left. Off until Let Claude work in the background is on, in the AI settings | Tested with a made-up Claude. Once with the real one, for a small text file. No real video was made by a job yet |
| A job writes only in its own folder, can't change a recording, reaches only Claude and a few picture places, and can't read passwords. No sandbox, no job | Automatic | Tested with real child programs, links, second names and renamed folders |
| A job asks before paid tools go over $5 | The question in its row | Tested. What a tool costs is what the skill reports |
| See a job's steps, files, versions, summary and cost, and say what to change | A job's page | The model tested, the page built |
| An AI program on this Mac writes its own work down as a job | Connect, in the AI settings | Tested without an AI program |
| Find sentences said more than once, and cut them | Items panel, under Repeats | Tested |
| Shorten or remove pauses, also where two parts meet, down to 0.2 seconds. With a transcript, a faint, short noise where nobody speaks does not end a pause. No silent scrap is left next to another cut or at the end | Items panel, under Pauses | Finding and cutting tested, finding also on six real takes, one pause at a time tested, buttons built |
| Export H.264 video, HEVC video or just the voice | Export | Tested with generated 4K video and a copy of a real take |
| Pick the size of the finished video: same as the camera, 1080p or 4K, for wide, vertical and square. Says when it keeps a shared screen sharper | Export, Size | Every size, shape and layout exported and compared with made-up takes, and default exports the same as before. The menu's words looked at as pictures, not clicked by hand |
| Go back to recording | `R` | Built |
| Make a transcript on the Mac | Transcript tab, needs macOS 15 and an Apple chip, or macOS 26 | Tested with one real take, and with the model checked file by file and put in place as an add-on. Downloading it from inside the app built, not tried again since |
| Words are moved onto their sound, so a crossed-out word never still plays, and a filler cut takes the filler's sound | Transcript tab, automatic, not saved | Tested with made-up sound. Not yet on a real take |
| Fix names the speech model mishears, from a list in Settings and from the take's script. Only the text of a word changes, and the saved transcript never does | AI settings, under Words to get right, and the take's script | Tested with made-up sentences, in the editor, the settings rows and the agent tools. The hints to Apple's speech model are built, not heard. Bark takes no hints |
| Cut, put back and find words in it | Select words, `Delete` | Tested with made-up words, selecting built |
| Make its text smaller or larger | Buttons beside Search | Tested |
| Find fillers by what is around them, and ums in the sound | Items, under Fillers | Tested, and counted on one real 17-minute take with Claude. Cutting them by ear not checked yet |
| Undo and redo everything, 10 steps or as many as you set, after quitting too | `Cmd+Z`, `Shift+Cmd+Z` | Tested with a copy of a real take |
| Save a version of the whole edit, under a name | Save version, or `Cmd+S` | Tested in the editor and on disk. The question for the name not clicked by hand |
| Open another version, with what was changed saved first, and the playhead where it was | The versions menu in an open take | Tested, pictures of it looked at, the menu not clicked by hand |
| Rename or delete a version. Deleting asks first, and it goes to the Trash | The same menu | Saving tested, menu and question built |
| See how many versions a take has | Its card in All footage and the Cutting room | Counting tested, a picture of All footage looked at |
| Keep every recording a version needs when unused parts are cleaned up | By itself | Tested |
| Claude lists, saves and opens versions | `list_versions`, `save_version`, `switch_version` | Listing and refusing tested. Not run from Claude itself |
| Delete a part outright | `Delete` | Tested |
| Move unused parts to the Trash | Clean up unused parts | Finding them tested, button built |
| Export a raw package for an editor | Export | Files tested, also that they fill a vertical frame, not yet opened in other editing programs |
| Copy the finished video, with notes and words in its time, for Claude | Export, Copy Finished Video for Claude | Folder, times, reuse, cancel and prompt tested with made-up data. The export itself not run from the menu |
| Copy the raw files handoff for Claude | Export, Copy Raw Files for Claude | Prompt tested |
| See everything exported from a take, also a reel Claude made: play it, copy its caption, show it in Finder | Take menu, Exports | Reading names, kinds, versions, order, videos and caption tested with made-up folders. The same list read from the real takes through the installed app. The menu itself built, not opened by hand yet |
| Tell Claude where each take's video and exports folder are | `list_takes` | Tested |
| An export of any kind moves and goes to the Trash with its take | Take menu, Move to Project or Move to Trash | Which files go with the take tested |
| Export names end with the take's title | Export | Tested |
| Blur part of the picture: box, rounded box, oval or drawn, still or moving | `B`, or Masking | Export tested with generated video, drawing on the picture built. Staying on what it covers when a layout changes tested in the editor picture and exports, with made-up takes |
| Drag a blur and see it change in the picture | Drag it, or a dot | Tested with generated video |
| Duplicate or delete a blur | Right-click it | Duplicating tested, menu built |
| Show which edges can be dragged, and the time while dragging | Mouse over a cut's edge or a blur | Built |
| Write a note on the picture at the playhead, with an optional tag | Double-click the picture, `W`, or Note | Adding, undo and the empty and Esc cases tested, typing on the picture built |
| Drag a note, also while typing it or recording, resize it by a corner or side, or drag its edges on the Notes row | Drag it, its edge or grip while typing, a dot, or its bar | On the picture tested with made-up mouse events in a window nobody sees. The bar tested through the editor |
| Make a note smaller than its words and scroll in it. It never grows past 45% of the picture's height by itself | Drag a dot, then the wheel | Tested the same way, and looked at in pictures |
| End a note at the playhead, or remove one just started | X on the note, or Delete | Tested |
| Clear every showing note at once | Clear screen | Tested |
| Tag a note, with a tooltip on each tag | Chips under the note, or right-click it | Tagging tested, chips and menu built |
| End a note here, or duplicate it | End here under the note, or right-click it, on the picture or its bar | Tested through the editor, button looked at in pictures, menu built |
| Read a note's words on its bar | Hover the bar | White card built and looked at in a picture |
| Say where a note's picture goes: Full screen, Beside me, On me, You decide | Chips under the note, or right-click, Where It Goes | Setting, undo, copies, typing and the exports tested. Chips and menu built and looked at in pictures |
| Give a note a link to the article or photo to show | Link chip, or right-click, Add Link | Checking, undo, closing and the exports tested. The small field built and looked at in a picture |
| Show short notes for a minimum time in exports, 2 s to start | Notes Settings, Shortest note. Dashed end on the bar | Extending, the video's end, the saved note unchanged and old settings tested. Setting and bar looked at in pictures |
| A picture of the finished video at each note's start, in the finished folder | Export, Copy Finished Video for Claude | Pictures made from a made-up video with the box drawn, skipped when one fails, cancel, reuse and the prompt tested. Not run from the menu |
| Overlays: the notes, the button and what Claude made in one tab, with your instructions and the lessons Claude adds read first | Overlays tab; Settings, AI, Overlays | The files and the message tested, and a result saved the way it says listed with its caption. The tab built, not opened by hand yet |
| Captions for the whole video: one word at a time, or up to five rows of one word each, in three sizes and five styles, with the words that matter larger, and your own colors in every style | Overlays tab, Add Captions; a caption's panel; Claude with `set_layers` | The words, rows, sizes, timing with cuts and the saved settings tested, and every style and size looked at in pictures. Add Captions and Change All tested through the editor. The colors tested in every style, with undo, and that files without them look as before. The controls built and looked at in pictures, not tried by hand. How well the basic list picks the words that matter: not tried on a real take yet |
| Where captions go: by the person's face, or at the bottom, middle, top, left or right, for all of them or one. Put All Captions Here | Overlays tab, Place; right-click a caption on the picture, its bar or its chip; Claude with `place_captions` | The places tested for every size in wide and tall pictures, and that Smart never covers a face. Finding the face tested with Apple's own finder on drawn people, through the editor and for Claude, with undo. Looked at in pictures. Not tried on a real take, and the menus not clicked by hand |
| Lay zooms, captions, pictures, graphics, sounds and B-roll over a take | Claude adds them with `set_layers` | Each kind tested in the preview and an export with made-up clips, and a clip from HyperFrames looked at in both. Sounds tested in a file, never played |
| Change one layer: move, trim, resize, its words, style, how it comes in, duplicate, delete | Its bar, its chip, the picture, or the panel | Tested through the editor, with undo. Dragging with a mouse is built, not tried by hand. The window looked at in pictures |
| Split a caption at a word, or at the playhead, and take one word out of a caption. Each part is a caption of its own | Right-click a caption on the picture, its bar or its chip, or Split in its panel | The text cut, with `*stars*` kept in pairs, the times, what each part keeps, saving and undoing tested with made-up captions, and through the editor. The menus are built, not clicked by hand yet. Nothing on disk but the layers is changed |
| Put a picture over or under a caption: Bring Forward, Send Backward, Bring to Front, Send to Back | Right-click a picture, B-roll, graphic or caption, or Order in its panel | The order, which layers it passes, saving, and that the preview and the export sort the same way (`Layer.depth`) tested with made-up layers, and through the editor, with undo. A picture over a caption and back under it: tested in the preview and an export. The menus are built, not clicked by hand yet |
| Take back everything one job added | Items, or the panel, Take back all | Tested |
| Hide a row of the timeline, or one piece, without deleting it: captions and banners, pictures, graphics, B-roll, zooms and transitions. It stays faded on the timeline | The eye by a row's name, or right-click, Hide This; `hidden` in `set_layers` | Hiding, showing, undo, saving, split, copy, the agent tools, and an exported made-up video whose frames show a caption and a banner gone and back. The rows looked at in pictures. The eye and menus not clicked by hand |
| Say which layer's file is missing, and stop an export | By itself | Tested, also when only a small copy is there |
| Layers survive a save by an older version of the app | By itself | Tested with the key taken out, as an older version does |
| Cover a sentence with a clip from your library, and swap it | Footage, at the top. Drag a clip onto a sentence, or click Cover | Tested through the editor. Not dragged with a mouse |
| Your library and the project's assets beside the editor, left open from take to take | Footage, at the top, or right-click the picture | Tested, and looked at in pictures |
| Make the words, the video or the Footage panel wider or narrower | Drag the handle between them. Double-click it for the usual size | Tested with made-up mouse moves, off screen. Not dragged with a mouse |
| Put the parts of the editor where you want them: up to three rows, up to three in a row, or one beside two or all rows. Each at full width, half, a third or small | Drag the grip in a part's upper edge, or right-click it. Reset Layout is there and in the View menu | The rules tested with 8,000 made-up moves in a row, each layout in the smallest window and a large one. The drag, Esc, the handles, VoiceOver's list and that the player goes on tested with made-up mouse moves, off screen. Every size looked at in pictures. Not dragged with a mouse, and the right-click menu not clicked by hand |
| The editor's layout stays, once for wide videos and once for tall ones | By itself | Tested, also with a broken layout and one from before a part was there |
| Drop a picture or a video on the picture, the timeline or the panel. It is kept once in the project's assets | Drag from Finder or the Footage panel | Tested with made-up drags over the editor, off screen. Not dragged with a mouse |
| Used in, on a clip, follows the takes it lies over | By itself. Needs a Footage with `footage used` | Footage's side tested. The app's side written, with tests that haven't run yet |
| Have a clip made with AI, after its likely cost is shown, and make another | Footage, Nothing fits? Make one | The job's tool tested against a made-up KIE. No real clip was ever made. The panel is written, not built yet |
| Claude searches your own footage | `search_footage` | Tested with made-up clips. Not run from Claude itself |
| Overlays made in the background, as layers | Make Overlays, then Start | What the job is asked is tested. One real job with Claude laid its 4 overlays |
| A note goes away when the overlay made for it lands, and comes back with Undo or Take back all | By itself | Tested, also on a copy of a real take. Not tried with Claude yet |
| Make Overlays shows every note Claude will get before it starts, marks the ones it can't use, or says why it can't start | Overlays tab, the button over the timeline, Export | What is shown, what is sent and what a click does are tested. The page looked at in pictures, not clicked through |
| Claude reads and sets a take's layers | `get_layers`, `set_layers` | Tested, also that paths, links and other jobs' files are refused. Not run from Claude itself |
| Open the film with a transition over the whole frame: Bar door, Fade, Blur or Push in | Tag a note Transition, pick a style, Use now. Or Make Overlays | Every style drawn in every frame shape, with its corners and edges measured. The card looked at in pictures, not clicked through |
| Take a sharp picture of a post on X, TikTok or LinkedIn, or of a web page | By itself, in a job (`capture_post`) | Tested on one real post of each and a page, and on posts that don't exist. Not run from Claude itself |
| Get a real GIF or meme from GIPHY, Tenor or a page | By itself, in a job (`get_gif`) | Tested on the real sites, and once with the real Claude on a copy of a real take |
| A GIF moves on the video, plays again when it ends, and keeps its see-through parts | By itself | Tested in the finished frames |
| Get a real sound from Myinstants, YouTube or a link, cut to the words asked for, at an even loudness | By itself, in a job (`find_sound`). Videos need `yt-dlp` | Tested on the real sites, and once with the real Claude on a copy of a real take. X, TikTok and other video places not tried |
| Open any public web page and download any picture, video, sound or file, at most 300 MB each. Uploads, posts, forms and sign-ins are refused | By itself, in a job (`download`, or `http://` from a program). Films from YouTube, X, TikTok and such need `yt-dlp` | Tested on real sites (`JobWebTests`), from inside the sandbox (`JobEngineTests`), and once with the real Claude on a copy of a real take, which got a scene from YouTube |
| Measure a sound against the voice in the finished video | By itself, in a job (`check_layers`) | Tested in that same job |
| A job goes on when Claude Code's sign-in ran out | By itself | Tested, and once with a real sign-in that had run out |
| A job looks at the video with its overlays before it can finish | By itself (`check_layers`) | Tested, also with the real Claude on a copy of a real take |
| A job's page plays the take with its overlays | Jobs, click one | What it plays and says is tested |
| Write notes about editing the whole video, one for each take, with a template for new videos | Right-click Note, then Notes for the Whole Video | Saving, template and own copy, one undo step, nothing lost on close and the exports tested. The page is built |
| Change what the tags are called and mean, add, delete, reorder, reset, and edit the template | Right-click Note, then Notes Settings, or Settings, Notes | Tag rules, saved settings and the exports tested. The tab is built |
| Change how the picture looks with one click: a palette, shown on your own frame. Each palette is a film-like look done on the picture's light, with skin kept | Color, at the right | Picking, undo, saving and loading tested. Every look checked on two frames of a real take; hue under contrast, highlight roll-off, smooth bright colors and cube speed tested. Not yet watched playing in the app |
| Make a palette from a photo, save your own, import or export a LUT | From a photo, Advanced | Tested with a made-up engine, the real colors not checked yet |
| Fix light and color in one click, and match camera 2 to camera 1 | Color | Tested with a made-up engine, the real result not checked yet |
| Exposure, contrast, highlights, shadows, warmth, tint and saturation, live while it plays | Advanced, under Color | Updates at most 20 times a second without a new player, tested. Highlights down on a blown-out lamp checked on a frame of a real take, and tested |
| Color for one camera, or only for the selected part, which follows the part | Advanced, camera tabs | Tested, mouse not tried by hand |
| See the picture without color while a key is held | `\` | Tested, including losing focus |
| Change how your voice sounds with one click: None, Bright and even, Lean, Warm or your own, with a curve on each tile and a Strength slider | Sound, at the right | Picking, undo, saving, renaming, deleting and loading tested. How it sounds is waiting for a listening check by ear |
| One tone per take: parts added or recorded over get the take's tone change, even a short one. Old sound files are removed as you go. Sound is off while Voice is off, and comes back with it | Sound, at the right | Tested |
| Make a sound from a recording of a voice you like (30 seconds of clear talking), kept as measurements only | From a recording, Sound | Tested with generated sound, a real voice not tried by ear yet |
| Start every new take with Clear voice, or with a sound, and make a sound from takes you have | Settings, Sound | Settings on new takes tested, the page looked at |
| Tone sliders (Rumble, Body, Box, Clarity, Presence, Air), Evenness and Loudness, Save as preset and Reset | Advanced, under Sound | Tested, how it sounds waiting for a listening check |
| Hear a sound change at once while it plays: a preview while a slider moves, the next 10 seconds made exactly from the playhead on any change (tiles, Reset, undo, the first pick from None; matching the whole voice to about -76 dB), presets measured ahead when a take opens, changes crossfaded over 10 ms, Updating while the whole voice is made, which takes over at a pause or jump, a newer change stops the older one, exports wait | Sound and Advanced, while the take plays | Tested with generated sound, offline through the real playback chain, and timed read-only on a real 10.6 min take. By ear (the preview, the crossfades, the swap) not tested |
| Every new or imported take starts with the sound you picked, as its own copy, and a take with no voice gets none | Use for new takes, Advanced | Tested |
| Hear the voice without the sound while a key is held, only while Sound is open | `\` | Tested, the mouse and the key not tried by hand |
| The raw package says the sound that was set, in `sound.json`, with the raw voice unchanged | Raw Package | Tested |

Exports are saved in the project's `exports` folder (beside the take, for older ones) as `<take>_edit_v1`, `_v2` and so on. They never replace an older one.

Record over and Insert stay in the editor and ask first. Continue Recording opens Record with the take’s timeline, then waits for you to start. While adding the new part, the normal recording bar and paused editing are available. All three use a 3-2-1 countdown that plays the 2 seconds before. `Esc` cancels, and moves what was recorded to the Trash. Parts recorded into a take are not listed as takes of their own. All of this is built, not yet tried with a live camera.

**Check by hand: no beeps.** Press every letter, number and arrow, and Delete, Return and Esc, in the recorder and in the editor. None may beep. Then type in the script panel and a rename box: typing must work.

## Projects and takes

| What | How | Status |
|---|---|---|
| See every take as a card, with its length, size and version | Cutting room | Pictures of it tested at four sizes, clicks built |
| Move between takes with the arrow keys, and open one | Arrows, `Return` | Built |
| Sort takes into projects, each one a folder | The project's name at the top | Tested |
| Rename a take | Click its name in the editor, or double-click it in the list | Saving tested, typing built |
| Move takes and their parts to another project, and back | Right-click, or the three dots | Tested, menu and Move back built |
| Put the new take in a project, or start a new one from it, right after Stop, with the take still open, and undo it | Project, in the bar after you stop or in the line in Record | Tested with made-up takes. Pictures checked at three widths, not clicked by hand |
| Trash the whole take you are editing | The trash can beside its name, a right-click on the name, or the Take menu. Asks first | Built |
| Show, save, send or trash takes and projects from a menu | Right-click, or the three dots | Built |
| Put a whole project in the Trash, and back | The project's three dots. Asks first | Built |
| Put a take and its parts in the Trash, and back | The trash can in the Cutting room, right-click an original take in All footage, or `Delete`. Asks first | Files, text and routing to the take question tested, dialog built |
| Trash Footage's copies of takes too, and put them back | Delete Everywhere, when Footage has copies | Talking to Footage tested with a stand-in, question built. Needs a Footage with `footage trash` |
| Select several takes and trash them together | `Cmd`-click, `Shift`-click, `Cmd+A` | Selecting tested, clicks built |
| Cancel a recording, or start it over, with the script back at the top. Both ask first | `Cmd+Delete`, `Cmd+R` | Tested with a made-up camera |
| Record or trash while takes are still being copied or sent | `R`, or the trash can | Stopping a copy tested, the rest built |

## Storage

| What | How | Status |
|---|---|---|
| Choose the recordings folder | Settings | Built |
| Copy each take to a second folder or drive, checked against the original | Settings, After each take | Tested, switch built |
| List every take in Footage where it is, with no copy, when Footage is installed. Takes from before projects, in plain dated folders, are not listed. New, gone, moved and renamed takes are kept up to date | Settings, List takes in Footage. On by default | When it is told is tested, and so is Footage's side: takes are only read |
| Copy every take to Footage by itself, when Footage is installed. Not from a menu | Settings, Copy every take to Footage. Off by default | Copying each take used for real before; only the switch's name changed |
| See, play and search everything Footage has, and change its details | Library, in the File menu | Tested with a made-up Footage. Screens looked at as pictures, not clicked through |
| Filter clips by label, location, camera and status, and sort them | All footage, the row below its title | Filter logic tested, buttons built |
| Track takes from editing through export to posting | Current, Editing, Edited, Done and All stages in the Cutting room and All footage. Mark as Posted in the take menu or Finished videos | Persistence and filters tested |
| Export selected original footage to a folder | All footage or B-roll, Export beside Import | File copying tested, controls looked at as pictures |
| Play a clip from its preview when its drive is out, and from the moment a word was said | Library | Tested with generated video |
| Play a continued take for its full recorded duration | All footage | Tested with generated video |
| Move, archive and delete clips and photos, only after a question | Library, right-click | Tested. Clips also once against the real Footage with a made-up library |
| Describe a clip again with Claude, keeping what was typed by hand | Library, right-click, or the arrow by Description | Tested with a made-up Footage, and Footage's side with a made-up clip |
| Set what Claude is told about footage, which Claude, and what runs by itself | Settings, AI, Footage and By itself | Tested with a made-up Footage. Screens looked at as pictures |
| Finished videos, with Copy Caption | Library | Listing tested, buttons built |
| Open on the Library when a camera's card is plugged in, and wait while recording | By itself, with Footage's automatic import | Waiting and the line tested, opening by the link built |
| Import videos from a card, a folder or Footage | Import above the takes, or drag them in | Copying tested, with one real camera file. The buttons are built. Reading Footage's own list of clips tested |
| Flip the picture left to right | Right-click a take, Flip Picture | Tested with generated video |
| Fix a picture a camera stretched when it switched shape in the middle of a recording, from one moment on, snapped to the switch | Right-click the picture, the Picture row or a part, Fix Stretched Picture | Drawing, times with cuts and several recordings, snapping and undo tested with generated video. Real camera files not tried |
| Save a small reference picture when the camera films on its own card | Automatic | Tested with generated video |
| Record a second camera at the same time, no sound, added as camera 2 | Picture, Second camera | Writing both files on one clock, through pauses and failures, tested with generated video. Real cameras built, not tried |
| Choose what a second camera is for: another angle, your desk from above, or a whiteboard | Picture or the camera menu, Second camera | Choosing, what can work and the advice tested with made-up cameras. Not tried with a real phone |
| Show your desk or a whiteboard big with your face over it, in every layout, before, during and after a take | The row of layouts, or `1` to `9` | Live layout, files, editor and export tested with drawn pictures. Not tried with a real phone |
| Straighten a whiteboard by itself or by its corners, turn it, make it easier to read | Picture, right-click the picture, or This part in the editor | Finding, drawing and that the export is as shown tested with drawn boards. Dragging built |
| A phone that stops in the middle of a take costs nothing, and comes back by itself | Automatic | Tested with a made-up phone. Not with a real call or cable |
| Add a second camera's file, lined up by sound, and switch between the two cameras for a part or from the playhead | Right-click a take or Picture, Add Second Camera. `1` and `2` in the editor | Tested with generated video |
| Use a camera's own file as the picture, lined up by sound | Right-click a take, Replace Picture | Tested with generated video, and the sound of one real take with nine pauses |
| Record while the camera films on its own card, then attach its file | Camera menu, Camera records to its own card | Choosing the clip and the black picture tested, recording it in the app built |
| Save the finished video into a go-to folder, or any folder, which joins the list | Right-click, Save To | The list of folders tested, the menu built |
| List what a take is made of and save each part as it was recorded, or all of them | Right-click, Separate Tracks. Editor, Export, Separate Tracks | The list, exact copies, taken names, failed and cancelled saves, and Save All tested with made-up takes. The menus built, real takes not tried |
| Ask before an export leaves out most of a take | Any export | Finding it tested, dialog built |
| Copy a message for an agent that will edit the take, for the finished video or for the raw files | Export menu, under For an AI agent | Text tested, buttons built |
| Run your own command on each take | Settings, After each take | Tested, switch built |

## How to use it

The same words as the How to card in the app.

### What you can do

Everything the app does, by area. Click a row to read how.

- **Review a shoot**: Find similar takes by date and words, preview silently, mark picks and return to a cut.
- **Library backups**: Keep a verified copy of your recordings, projects and edits on a disk or in a synced folder.
- **Meeting notes**: Keep each recording with its files, named transcript, summary and your own notes.
- **Recording and fixing as you go**: Record, cut a flub with X, scrub back along the recording bar, record over it with E, then carry on. Nothing is deleted.
- **Screen sharing**: Show a window or app while you talk, over you, under you or side by side. Switch any time, even while recording.
- **Your desk or a whiteboard, with your iPhone**: Your iPhone films your desk from above, or a whiteboard, and it fills the picture with your face over it, as a screen does.
- **Record outside Studio**: Float the timer and controls while using another app.
- **Show a whole monitor**: Presenter mode: OpenCam gets out of the way, your face floats on the monitor, and both go into your take. With several monitors, take more than one.
- **People in a room**: Arrange up to six faces and preview a guest’s shared screen. Open a room, and people join by a link. You see each other and talk, in presenter mode too, and everyone is recorded apart.
- **Quick screen recording**: Record an area, a window or a whole screen from the menu bar, and drag the video into a message.
- **Hide apps from your screen**: Keep an app or a window out of a shared or recorded screen. Password managers are hidden from the start.
- **Keys and passwords covered**: Keys, codes and passwords in a screen recording are covered in the videos you share.
- **Import a video you filmed separately**: Bring in a video from another camera and line it up with the mic recorded here.
- **Editing: insert, record over, masking**: Cut parts, add something you forgot, replace a part with a better try, and hide faces or names.
- **Edit with skill**: Choose a skill for the open take and review the job before it starts.
- **Recording and versions**: Name a take, file it and compare edits before switching.
- **Edit live with Claude**: Describe overlays for the open take and watch them appear on the timeline.
- **Overlay ideas**: Review ideas from your transcript as they arrive and choose which overlays to make.
- **Notes**: Write on the picture for whoever edits the video next. A note is never in the exported picture.
- **Tags**: Mark what each note should become, such as a photo, a logo or b-roll, and where it goes.
- **Cleaning up (Items)**: Items lists every cut and everything left to check. Clean up finds repeats, long pauses and fillers for you.
- **Editing with the transcript**: Make a transcript, then cut your video by deleting words.
- **A call as text**: Copy who said what, and the chat, to paste into an AI or a note.
- **Color and palettes**: Pick a palette, or make one from a photo. Fix light and color in one click.
- **Sound for your voice**: Pick a sound for your voice, or make one from a recording you like.
- **Two cameras**: Film with a second camera, then switch between them on the timeline.
- **Export and Claude, AI**: Save a final video or a raw package. Copy your video to Claude, or let it clean up your cuts.
- **Take the tour**: A short walk around the window. It points at each part and says what it does.

### Start here

Recording and editing should be simple. This gets you the best raw footage, without the fidgeting.

- **1. Record** (`R`): While Home is open your camera is on. Pick your camera and mic there and click Record now, which starts the take right there. In the Studio, press R to start, Space to pause and Cmd . to stop.
- **2. Messed up? Mark it** (`X`): Press X, then say it again. The sentence you just said is marked to cut. Or press E to go back and fix it right away, then E again and R to keep recording.
- **3. Fix it**: Open the Cutting room and click a take. Cut a part, record over it, or add something you forgot. Your recording is never changed, so you can always undo.
- **4. Get help with the cuts**: In the take, click Make transcript. Then click Items and Clean up. It cuts repeats, long pauses and ums for you, and Cmd Z brings them back.
- **5. Send it off**: Click Export. Final video is ready to post. Raw package is for an editor.
- **Show the tour**: Under Help, choose Show Tour. It points at each part of the window and says what it does. There is one for recording and one for editing a take. Show Notes Tour is only about notes.
- **What's new guide**: Under Help, choose What's New in OpenCam. See how to pick a model, edit with a skill, refine overlay ideas and compare cuts. It opens by itself once after an update, and Settings, General has it too.
- **Not sure what something does?** (`?`): Rest the mouse on it to find out. Then press ? to read more about it here.

#### The window

- **Studio and Cutting room**: Everything is on the left. The Studio is where you film, alone or with people. The Cutting room has every take, and it's where you edit them. Home, Ideas, Skills and Styles show up there too, once there is something in them. Under Studio are your active rooms. A recording goes on while you look at another page.
- **Window status**: The top right shows separate Camera and Mic controls, Wi-Fi, AI, active Jobs and registered Storage in every room. Hover for the selected device, its connection state and other available choices. Click Camera to choose a camera or turn it off. Click Mic to select a microphone or mute it. Storage shows the connected count and disk space warnings.
- **Fold the side panel** (`Ctrl Cmd S`): Click the panel button beside the name OpenCam. Only the icons stay, so your video and footage get more room. Put the mouse on an icon to see its name at once. Click the button again to bring the names back. OpenCam remembers it. In a small window it is always icons.
- **Dismiss notifications**: Click the x at the right of any notification banner to hide it. Use its other buttons to open settings or take action. A new event can show a new banner. The 4K reminder stays hidden at the same camera and picture size, even when you visit another room.
- **Films and features**: In How to, a play sign beside a name means there is a short film. Click the picture to play it where it is, without sound. Click it again to pause. Features, at the top, lists everything OpenCam does, by area. Click a how-to there to read it, or a feature's name under a how-to to see the others about it.
- **Last take**: The card at the bottom left opens the take you recorded last. Click its trash can to review the take and confirm beside the button. If it is busy, wait for the work shown there and click Try Again. Put it back restores it from the Trash. Right-click the card to show it in Finder.
- **Wallpaper**: In Settings, Look. Dusk, Dune, Night, or a picture of yours behind the window. It is never in a recording or a video, and your camera's picture is never tinted by it.

### Recording

#### Record

- **Record** (`R`): Starts a new take, or starts the next part when continuing a take. You don't have to wait for the last one to be copied or sent. A second click or press right after it is taken as the same one, so it never stops what just began.
- **Pause, Resume** (`Space`): Nothing is recorded while paused. Resume continues the same video with no gap. The time is orange and says Paused, everywhere it shows. A paused take is safe on disk and never ends by itself. In a room the big button is Record, then Pause, then Continue, and Control Option R does the same from any app. While a new take or continued part is paused, Space plays it back instead, and Continue recording records again.
- **Continue recording after a pause** (`Return`): While a new take or continued part is paused, records again at the end of the take, as one video. The recording bar goes back to what you are recording.
- **Play back while paused** (`Space`): While a new take or continued part is paused, click the recording bar where to start, then press Space or click Play. The take plays where the camera picture was, mirrored, zoomed and framed the same, with sound. With nothing clicked, or after it played to the end, it plays from the start of your last sentence. The last second or two before the pause is still being saved, so a click there plays from just before it. Press Space again to stop. Playing never records.
- **Stop** (`Cmd .`): At the top, use Record to start, pause or resume. Click End, then confirm to save or click X to cancel. Trash asks before discarding. For a regular solo recording, click Done to open the editor at the start or stay in the Studio, as chosen in Settings. While it's still saving, R goes straight on to a new take. In a room it is End, and it asks first. The keys that are easy to hit by mistake ask too: E, and Control Option R from any app. Press the same key again for yes, or do nothing and the recording goes on.
- **Keep recording on another page**: 1. While you record, click Home, the Cutting room or any other page. The recording goes on, and so does the call when you are in a room.
2. The floating controls show the time, Pause or Resume, Marker and End Session.
3. Click the return arrow or Studio at the left to see the recording again.

Closing the window only hides it: the menu bar shows the time, and a click on OpenCam in the Dock brings the window back. Quitting asks first. What can't work beside a recording, such as an export, waits and says so.
- **After you stop**: Your recording is already saved. Change the take name, open Project and choose a folder or New Project… to name a new one, and tick Save version to keep the first edit. Done opens the editor unless you chose Stay in the Studio. Close leaves the recording in All footage. In the editor a bar at the top says it's saved, with its name and length. Continue recording adds to the end of it. Studio returns to setup. New recording at the top starts a separate take. Project puts it in a project, or New project from this... makes one that starts from it, and your next takes go there too. Move back undoes that. Trash moves it to the Mac's Trash, and Put it back gets it out again. The bar goes away with its x, with your first edit, or when you open another take. Recording many takes in a row? Pick Stay in the Studio in Settings, and the Studio says that the take is saved, with Open it, Delete and the same Project menu. In a room, the line has Separate tracks and Delete, and under the recording bar the take says it is saved, with Open and Delete.
- **If something goes wrong**: Your take is saved while you record. If the camera or the mic is unplugged, the recording goes on with what is left, a message says so, and the device is back in the same take when you plug it in again. If the camera freezes, your sound is still saved, with the last picture held. If your Mac sleeps, the take is saved first, and on waking it goes on in the same take, or asks Go on recording? About 15 minutes before the disk is full a message says so, and with 2 GB left the take is saved and stopped. If the app or your Mac stops, open OpenCam again: the take is in the Cutting room, up to where it stopped. If a take did end early, click Continue Recording to carry on, Go to Cut to edit it, or New Recording for a separate one.
- **Restart** (`Cmd R`): Throws away what you're recording and starts again right away, from the top of your script. It asks first, and the recording goes on while it asks. The old try goes to the Trash.
- **Cancel recording** (`Cmd Delete`): The question opens beside Cancel recording, More or the floating controls, including with Cmd Delete. The recording goes on while it asks, and Return or Esc keeps it. Throw Away ends it. Your script goes back to the top, and the recording goes to the Trash, where Put it back gets it. In a room it is in the More menu and in the menu bar.
- **Mute** (`M`): The video keeps recording, with silence. It stays muted until you press M again. In a call, your guest doesn't hear you either.

#### Camera and sound

- **Camera, mic and format**: While the preview is off, the Studio shows the available cameras in the picture: select one to start it, Both when two are available, or Don't use camera to keep it off. On Home, click Turn on camera in the row at the top and pick a camera or Both. You stay on Home. In the Studio, hover over the picture for its camera and mic menus. The menus show your current devices. The picture is never scaled. The main camera and mic stay fixed during a take. Add camera appears between them when another is available.
- **Your cameras**: Plug in a camera, or bring your iPhone near, and it shows up by itself. The camera you chose comes first. When it isn't connected, OpenCam uses another one that is. Settings, Cameras lists what is connected. Click Hide on one you never want to use, and Show to get it back. A built-in camera is unavailable when a Mac notebook is closed.
- **Camera on and off**: While Home is open, the camera you chose is on. Click the power button beside it to turn it off, and it stays off until you turn it on again. In the Studio, select a camera in the picture or press R. To save battery the camera and mic also go off when you edit, on pages that don't film, when the window is hidden, and after 2 minutes without activity. On Home they come back when you do.
- **Camera settings**: Hover over the camera and click Picture. Expand Camera 2 for its preview and removal. Expand Camera 1 to choose the size, frames a second and type in a panel inside the preview. Drag its header to move it. Click outside it when done. Auto uses the best your camera offers, and tries a smaller one if nothing arrives. If your camera sends its picture the other way up, with black bars, the size is turned around for you before you record. A green dot means the picture is arriving. An Osmo sends only 720p, 1080p or 4K over USB, wide or tall. For 2.7K or 3K, click Use its card to record to its own card.
- **Zoom the picture**: In Picture, the Zoom slider zooms in on the middle of your camera's picture, from 1x (all of it) up to 4x. The buttons jump to 1x, 1.5x, 2x or 3x, and the one you are on is filled in. With an iPhone that has two lenses there is also 0.5x, its wider lens. Choose it here, as the phone's own screen has no lens choice. The lens can't change during a take. Each time the camera starts, or comes back after a pause on the phone, the app tells the iPhone its lens again, so the picture switches once for a moment. If it still doesn't match the filled-in button, click that button. When you are zoomed in, two more sliders move left and right and up and down. Zoom is kept for each camera. Your recording always keeps the whole picture: only the finished video is zoomed, so you can change it later in the editor. A big zoom looks softer, because it is a smaller part of the picture. Zoom works with any camera.
- **Camera look**: In Picture, when your camera can do it. Wider view turns on Center Stage, which uses an iPhone's wide lens and keeps you in the picture. It is also in Control Center. Video Effects opens the Mac's panel for Studio Light, portrait and reactions. Your Mac does not let an app change a camera's zoom or focus, so zoom is done on the picture.
- **Another app took the camera**: If another app opens your camera while you record, macOS may make the picture smaller. OpenCam keeps recording at the first size and puts the smaller picture in the middle with black bars, so nothing is stretched. It says so at the top, tries to set your size again, and adds a note to the take's timeline where it happened. Notes never show in an export.
- **Frame**: Makes the video horizontal, vertical, or the camera's own shape. Pick it before recording, or change it later in the editor. In the editor, Frame: expanded widens your frame with a bigger scene made by AI.
- **Full screen** (`F`): The live picture fills your display, before or while you record. Press F, or click Full screen at the end of the big buttons. Move the mouse to see the buttons: the picture gets a little smaller, so they never cover it. They go again after 3 seconds, and none of it is in your video. While you record, the picture stays still, and a small mark and the time show under it. A script beside the picture stays beside it. Press F or Esc to leave.
- **Mirror**: In the Picture panel. Flips what this camera shows left to right, for new takes. The recording isn't changed, so Flip Picture takes it back.
- **Levels**: The Audio bar under the picture is how loud you are. If it says CLIP, you're too loud: turn the mic down or move back. Drops are frames the Mac couldn't keep up with. There should be none. In the Studio, everyone's meter is on their card in the Side panel.
- **Which mic records**: Your voice is recorded by the mic you choose in the Mic menu, and OpenCam remembers it. Until you choose, a separate mic on a cable, like a USB mic, comes first and becomes your choice. Then a camera's own mic, then the Mac's, and Bluetooth last. The Audio line under the picture names the mic, and says when it is the camera's own. If your separate mic is not connected and a camera's, the Mac's or a Bluetooth mic records instead, a message names both. If one of those records while a separate mic is connected, the message has a button to use that one. Close the message to keep the mic you have. A take stays on the mic it began with.
- **No picture**: OpenCam automatically retries an available camera that stops sending while the preview is visible and idle. If no camera is available, the picture says so. Select one of the available cameras to switch to it. If necessary, turn the camera off, unplug it, wait 10 seconds, plug it in and turn it on. On an Osmo, tap Webcam on its screen. Copy Camera Details, in the Help menu, copies what the camera was asked for and what it sends.

#### Notes while you record

Write on the picture the moment you think of it. Recording goes on. The notes are in the take when you open it.

- **Add a note while recording**: While you record, or while the take is paused, double-click the picture where the note should go. With a vertical screen share, hold Option while you double-click, or right-click and choose Add Note Here. Type it and press Enter. Option or Shift Enter starts a new line, and Esc drops it. The note starts at the moment you double-clicked, however long you type. Drag its edge, or the grip at its top, to move it. Under it you can pick a tag and where it goes. The recording keys wait while you type. Notes are only on your screen, never in the video.
- **End a note while recording**: A note you wrote stays on the picture as a small label. Click End now on it, and the note stops at that moment. Recording goes on. If you don't, the note lasts until the take ends, and you can end it later in the editor.

#### Marking mistakes

Mark what went wrong while you record. Nothing is deleted, and you can put it back later.

- **Scrap** (`X`): Press it right after you flub a sentence to mark that sentence to cut. Press it again, any time before you say something new, to go back another sentence, as far as the start. It goes past parts that are already cut, so every press cuts something new. The bar zooms out to show where it starts. The red dashes on the recording bar show what it cuts. If it can't find where the sentence starts, it cuts 10 seconds.
- **Cut in** (`I`): Marks where a bad part starts. Press Cut out where it ends.
- **Cut out** (`O`): Marks where the bad part ends. Press Cut in first.
- **Back line** (`B`): Redo a line of your script. The script goes back one line, and your last try at that line is marked to cut. To go back further, click an earlier line.
- **Star** (`K`): Marks a moment you liked.
- **Undo** (`Cmd Z`): Takes back your last mark or layout change. Shift Cmd Z does it again.
- **Cut an older part** (`Delete`): Click a sentence on the recording bar, or drag over any part of it. Clicking an older part pauses the take. Its words show below. Click Cut this, or press Delete. Cmd Z puts it back. Scrap still cuts the last thing you said.
- **The recording bar**: Your video as you record it. Each blue block is a sentence, with your words in it. Red is cut, gray is muted, a yellow line is where you paused. The thin bar below is the whole take. Words need macOS 26. Without them you see your sound.
- **Show cuts** (`H`): Hide the cut parts to see only what stays. They are still there. Playing back while they are hidden skips them.
- **Split while paused** (`C`, `S`): While a new take or continued part is paused, click the recording bar, then press C or S, or click Split. The take is split there, and the editor shows it. With nothing clicked, it splits where you paused. On a split, the button says Remove split and takes it away. Cmd Z puts it back.
- **Bring a cut back** (`Delete`): While a new take or continued part is paused, click a red cut on the recording bar, then click Don't cut or press Delete. That part stays in the video after all. Cmd Z cuts it again. Delete brings back only a cut you clicked, so pressing it twice never undoes the cut it just made.
- **See the whole take** (`Cmd 0`, `Cmd +`, `Cmd -`): Hover over either end of a selection and drag. Hold near the edge to keep scrolling or scroll sideways while holding the handle. While recording or paused, scroll on the recording bar to look back, or drag the thin bar below it. Pinch or use the slider to zoom. Whole take shows everything so far. Back to live follows what you're recording again.
- **Adjust a mark** (`Option Left`, `Option Right`): A new mark has a white outline for 6 seconds. These keys move its start, and adding Shift moves its end. You can also drag marks on the timeline during a take.
- **Change what a button does**: Right-click Scrap, Cut in, Cut out or Back line to set how far it goes.

#### Script

Read from a script while you record. You can fix the words as you go.

- **New Script** (`Cmd N`): An empty script, ready to type or paste into. It saves itself when you click away.
- **Generate Script** (`Cmd Shift N`): Say what it's about, or paste a link anywhere in it. Pick a type, a style and a length, and click Generate. If your content library has audiences, an Audience menu picks who it is for, and None leaves it out. The sheet closes and the script panel shows the writing. It writes three versions at the same time, a Story, a Cost and a Claim, and shows them under Pick one. Click Use This on one and it opens ready to read. Discard drops all three, and they stay in your training data. For long scripts the three are only openings: Use This writes the rest after the one you pick, keeping it word for word. Cancel in the panel stops it. It uses your Claude plan.
- **Rate a script**: Click Good or Bad above a script that was written for you, and say why. It is kept in your training data, and the next one takes it into account.
- **Train on this**: Under a script that was written for you, click Train on this when it is how you want it, after you have edited it. Type why in the Why box first if you like. It keeps the script as it is now, what you changed from the version you picked, and your reason, in your training data on this Mac. Click it again later to keep a newer version. The next scripts are written with your trained ones as examples. Settings, AI, Learning, under Training data has Export... to copy everything for you to use. Nothing is sent anywhere.
- **Copy a style**: In Generate Script, pick Style, From a link or video. Paste a reel's link or drop its video in, or paste its words. The script copies how that reel is written, never its words. Save This Style keeps it in the Style menu. Add to Style adds the reel to a saved style. It asks first, and the old version goes to the Trash.
- **Content library folder**: In Settings, AI, Scripts. Your playbook, script types and styles are read from this folder each time. If you pick none, your studio folder is used when it has a _Playbook folder in it. With neither, the built-in types are used. The page says which folder is used and why. Every script the app writes is also kept in your training data, with what went in and how you rated it. Your ratings are kept there too, never in this folder. Settings, AI, Learning, under Training data has Show in Finder for it.
- **Edit Script** (`Cmd E`): Double-click a line and type. You can do it while recording too. Click away or press Cmd Return to save, or Esc to go back to how it was. Follow Voice waits until you're done.
- **Chat about your script**: Click Chat above your script. Ask what is unclear, or ask for a better line. The answer knows the script that is open and what you said before. When it suggests wording, you see the old lines and the new ones. Use this puts the new ones in your script, and Leave it keeps yours. Undo takes them out again, and the script from before is always kept: see Older versions in the chat's menu. It works before a take and while you are paused. While the camera rolls you can read it, and Pause lets you ask. Each script has its own chat, which is still there tomorrow, and you can go on with it in the editor. Clear chat empties it, and you can bring it back. It uses the AI picked for Scripts in Settings, AI.
- **What the script chat reads**: Your script, the chat, and files you choose. Put a folder called script-partner in _Playbook in your content library. AGENTS.md in it says how the chat should behave. reads.md lists more files to read, one on each line, like this: - voice/how-i-talk.md. Files under a heading that starts with Short scripts are read only for scripts of about 90 seconds or less, and under Long scripts only for longer ones. Only .md and .txt files inside your content library are read. Settings, AI, Scripts shows what is read and what was left out. With no such folder, the chat has built-in instructions.
- **Open Script** (`Cmd O`): Opens a text or Markdown file. Recent ones are in the Script menu.
- **Name a script**: Click its name, above the script. Files you keep in other folders can't be renamed here.
- **Script: side, box, off** (`T`): Shows the script beside the picture, in a box over it, or not at all.
- **Move the script box**: Drag the box anywhere on the picture. Drag a corner or an edge to make it wider, taller or smaller. Double-click its top bar to put it back. The box is never in your video.
- **Move a line** (`Up`, `Down`): Moves without marking a cut. You can also click a line.
- **Text size** (`+`, `-`): Makes the script larger or smaller. The two letter buttons above the script do the same.
- **Follow Voice** (`V`): Follow Voice moves the script for you as you read it aloud. It listens on this Mac only, in English, also while you are paused or muted. It ignores the take playing back, so watching it never moves the script. It only moves forward, and it never changes the recording.

#### Screen sharing

Record your screen while you talk. There are nine layouts, and you can switch at any time, even while recording.

- **Share your screen, step by step**: 1. Click Add screen: in the Studio's bar, on Home above the picture, or over the picture.
2. Tick displays and click Add selected, or choose App or window.
3. Click Add screen again for the next one. Up to four, side by side, with your face kept.
4. Press R to record. You can add, remove and change layouts while recording.
5. Stop. You and every screen are saved as videos of their own.
To change when one shows, open the take and use the View row of the timeline.
- **Focus a source**: In Studio, click a picture or choose it by name in Sources. Click a thumbnail above the preview to bring a hidden screen back. Privacy counts excluded apps and windows. Show all brings the pictures back. Each input keeps recording. In the editor, pause over a View section and choose Sources to change that section in the export. Restore Layout is available for unchanged focused sections until you close the editor. You can also undo. With two screens side by side, drag the divider to give one more room. Each keeps at least a quarter. Double-click the divider to reset.
- **Add screen**: Tick one or more displays and click Add selected, or click App or window to use the Mac picker. Each source has its own file. You can add up to four before or during a take. Remove a source with its x.
- **Screen over me** (`2`): You fill the picture, and your screen floats over you in a rounded rectangle. In a vertical frame, Screen above me puts the whole screen across the top and the camera below it.
- **Me over screen** (`3`): Your screen sits behind you, and you float over it. In a vertical frame, Me above screen puts you on top and the screen below.
- **Just me** (`1`): Hides the screen. Press 2 or 3 to bring it back.
- **Layouts** (`1 to 9`): While you share a screen, each small picture above the recording buttons is a layout. In the Studio they are in the Side panel, under People. Click one, or press its number. After the first three come Screen beside me, Side by side, Side by side with the screen wider, Round me in the corner, Me on the edge, and Only screen. A vertical frame has five. Your camera and screen are always saved whole, so you can pick another layout later.
- **Swap sides**: In the Screen menu, or right-click the picture. Puts you on the other side when you and your screen share the picture.
- **Fill**: Your screen covers its whole place and its edges may be cut off. Off shows all of it. It's there when you are over the screen or next to it.
- **Margins**: Even space around and between the pictures in Side by side, Stacked, and Side by side with the screen wider, with round corners. It's on for new recordings. To turn it off, right-click the picture, or use the Screen menu. After recording, right-click a bar on the View row, or use This part under the video. The other layouts have their own space, and one picture alone fills the frame. In the Studio, a Background can show there. Older takes stay edge to edge until you turn it on or pick one of these layouts again.
- **Faces**: Circle, Square or Wide: how the faces are cut where they float over your screen, in Round me in the corner and with several monitors side by side or staggered. It's the same for everybody. A wide face is 16 to 9. All three are as high as each other, so a face never gets smaller, unless several wide ones have to fit in a row. While you record, pick it in the Screen menu, or right-click the picture. In presenter mode, use Face Shape on your face, in the menu bar or in the Dock. After recording, use Faces for any part, on the View row or This part under the video. It's remembered for the next take.
- **Move it**: Drag the floating rectangle to move it, or a corner to resize it. In a vertical frame, drag the dividing edge to change the sizes, or drag either panel across it to swap them. Double-click a panel, drag the picture inside it to reframe, then click outside the panel to finish. Right-click and choose Reset Size to fit the screen again. Moves you make while recording are in the video.
- **Remove screen**: The x on a screen takes that one away, and right-click has more. With several, the Screen menu has Remove for each and Remove all screens. You can add, change or remove a screen while recording, and the video goes on.
- **From another app** (`Control Option 1`, `to 9`): Switches while you're in the app you're showing. Control Option Space pauses.
- **Change it later**: Open the take. On the View row of the timeline, drag the ends of a bar to change when your screen shows. Right-click a bar for the other layouts, only you, or only the screen. Right-click an empty part of the row to show your screen there. Under it, you and your screen each have a row, where a click hides or shows one.
- **Move your face and the screen** (`Arrows`): After recording, open the take and click your face or the screen on the picture. Drag it to move it, or drag a corner to resize it. It snaps to the edges, the middle and the margins: hold Command to turn that off. The arrow keys move it a little, and with Shift more. Crop zooms in and lets you drag what shows inside. To front, Hide and Reset are next to it, and in the right-click menu. Delete hides it. Your recordings never change.
- **Layout for a part or the whole take**: The small pictures under the video choose what shows: only you, only the screen, or both. Click one, or press its number. With three or more screens in a horizontal take, 3 puts them side by side, 4 enlarges one with the rest stacked beside it, and 5 puts you beside the main screen. It changes the part of the View row at the playhead. In This part, choose Use for the Whole Take to change all of it, or Split View Here to change only what comes after the playhead. Reset Places puts everything back where the layout has it.
- **Monitors after recording**: To change the view after recording, right-click the View row and choose Follow Recorded Mouse. It uses shared sources under your pointer during kept footage. Unshared intervals keep their layout. Cmd Z reverses it. This choice needs a take with recorded mouse history. For a take with several monitors, open This part, or right-click a bar on the View row. Under Monitors, Whole Take, pick Follow My Mouse, Side by Side or Staggered. Under Main Monitor, This Part, pick the monitor that part is about. The View row says which monitor each part shows.
- **Layout Changes**: How one layout becomes the next in the finished video. Smooth moves you and your screen to their new places in under half a second, and what comes or goes fades. Cut switches at once. After recording, right-click a bar on the View row, or use This part under the video. It's one choice for the whole take. New recordings start on Smooth, and older takes stay on Cut until you change it. While you record, the picture always switches at once.
- **What gets saved**: Two separate videos, you and your screen. Export puts them together.

#### Desk and whiteboard

A second camera, such as your iPhone, films what you show. It works like a screen: the same layouts and the same number keys.

- **Your iPhone as a second camera, step by step**: 1. Lock your iPhone and bring it near your Mac, or plug it in.
2. Hover over the picture and click Picture. Under Second camera are three small pictures: Another angle, Desk from above and Whiteboard. Click one. They are in the camera menu too.
3. The desk or the board fills the picture, with your face over it. Press R to record.
4. While you record, press 1 for only you, 2 for the desk with your face over it, and 7 for only the desk. The small pictures show the rest. With a screen shared too, or in a vertical frame, the last picture is only the desk.
5. Stop. Both cameras are saved whole, so you can change what shows later, on the View row.
- **Film your desk from above**: Click Picture, then Desk from above. An iPhone 11 or later, except the 16e and SE, has Desk View: put it upright on top of your screen with its back cameras toward you, and it shows the desk in front of you. Line up the phone opens Apple's window, which draws the part of the desk that is filmed. The iPhone can be your camera and film your desk at the same time, or only film the desk next to another camera. With any other camera, hang it above the desk, looking down.
- **Film a whiteboard**: Click Picture, then Whiteboard, and point the camera at the board with all four corners in the picture. OpenCam looks for the corners and makes the board straight, and Easier to read is on. An iPhone that is already your camera can't film a board too: pick another camera for you first.
- **Straighten a whiteboard**: For a desk or a board: click Picture, or right-click the picture. Straighten shows the whole picture with four corners. Drag them onto the corners of the board, or click Find it. Whole picture takes it away. Rotate turns it a quarter. Easier to read makes the white whiter and the ink darker, and adds nothing. All of it changes only how it shows, during a take too. The file keeps what the camera saw, so you can change it in the editor: right-click the desk or the board, or use This part.
- **If the phone stops**: A call, a loose cable or walking away with it stops its picture. Your take goes on, you fill the picture, and what the phone filmed is kept. When it is back, so is your layout. In its own file, its last picture stays for the time it was away.

#### Presenter mode

Show a whole monitor, or several, while you talk, without OpenCam's window on them. Your face floats on a monitor, and in the video it is where you put it.

- **Presenter mode, step by step** (`Control Option F`): 1. Click Presenter mode or press Control Option F. Use the sidebar icon to hide the sources and the arrow to reveal them. Show and stack all faces resets positions and reveals hidden guests. Choose New session or an active room. During a take you stay in the current session.
2. Choose Just me for no screen. This stops current shares. Or tick the current screens to keep and click Use selected. Click Add screen even before sharing to pick displays, an app or a window.
3. With no screens shared, tick monitors and click Turn On. Click Record on the pill to start recording if needed.
4. Click a thumbnail to make it large. A new screen comes forward unless pinned. Choose Follow me to switch among shared displays or click a shared window on macOS 15.2 or later. Click the pin on a source to stay there. Dim pictures stay connected. Expand the stack for bigger previews or choose Active speaker and screen. Show all brings everyone back.
5. Check Recording under each picture. Paused and Waiting mean no new frames are being written. The glowing edge marks a shared display, even before recording.
6. Back to Studio keeps the recording running or paused. End Session changes the pill to End and Save or Keep Recording.
- **Presenter mode** (`Control Option F`): Choose a session and what to share. Just me puts the controls and your face on the desktop without capturing a monitor. You can keep selected screens or add more during the same take.
- **Several monitors**: Each is saved whole in its own file. With two or more ticked, pick Show. Follow my mouse shows the monitor the mouse stayed on for about a second. Side by side shows all of them the same size. Staggered shows the mouse's monitor big and the others over its corner. Change it while recording under Show, in the menu bar or in the Dock. Your face moves with the mouse, and dragging it to another monitor makes that one the main one. If one is unplugged, your take goes on without it, and it isn't added again when you plug it back in. If one can't be recorded at the start, presenter mode doesn't start and says why.
- **Draw on the screen** (`Control Option D`): 1. In presenter mode, click the pen on the pill by your face, or press Control Option D from any app.
2. Drag to draw. The line is on the monitor, in the video, and there for the people with you. Hold Shift for a straight line.
3. In the small strip by the pill, pick one of four colors, and a thin or a thick line. The last one is remembered.
4. Undo takes the last line away, also with Command Z, and Clear takes all of them.
5. Press Esc, or click the pen again, and your clicks go to your apps again. What you drew stays until Clear, or until presenter mode is off.

While the pen is on, Esc and Command Z are the pen's, in every app. You can't draw on the menu bar, and the pen isn't there in a quick screen recording. With the keys turned off in Settings, General, the pen is on the pill and in the menu bar.
- **In presenter mode** (`Control Option R`, `Control Option P`, `Control Option F`): Drag the pill by the time. Click Record to begin, then pause, resume, mute, mark a moment, add screens or copy a screenshot. The arrow opens more controls. Back to Studio keeps your session. End Session asks before saving. Change the keyboard shortcuts in Settings, General.
- **Cancel in presenter mode**: Right-click your face, or OpenCam in the menu bar, and choose Cancel Recording. It asks Throw this recording away? and the recording goes on until you click Throw Away. It goes to the Trash. Alone, OpenCam's window comes back with Put it back. In a room presenter mode stays on, and the pill says that the recording is in the Trash.
- **Turn off presenter mode** (`Control Option F`): Click Back to Studio on the pill, press Control Option F, or click OpenCam in the menu bar. OpenCam's window comes back. With nothing recording, that is all: no take and no file. Your take keeps running or stays paused. Screens kept with Use selected stay live. Monitors chosen with Turn On stop when you go back. If a window was closed meanwhile, the take goes on without it and OpenCam says so. When people are with you, they are all still there. The same happens when the last monitor is unplugged or macOS stops sharing it. After recording, the View row marks where presenter mode was on.

#### Presenting with people

A room: people join by one link. In presenter mode they see your monitor.

- **Open a room, step by step**: 1. Once: set up guest calls, in Settings, Calls. The card says what is missing and takes you there.
2. Click Open a room, on Home or in the Studio. Use Studio again or type another name for a separate room. Check the link before sharing.
3. Click Copy link, or type email addresses and click Email it: your site sends the invite, or your mail app opens a ready mail and you send it.
4. Click Open room. You are in it.
5. When somebody opens the link, their picture and name show in the People panel, and by the pill at your face in presenter mode. Click Let in. Somebody who opens an invite your site mailed comes straight in.
6. When the first guest is in, the recording starts by itself, and a line says so, with Pause. If it says Not recording, click Record.
7. At the bottom of the Side panel, click Leave to keep the room for next time, or Close room to end its link.
- **Open a room**: A room is people in the Studio: a name, one link, a list of who can come in, and everything recorded in it. Use Studio again or type a new name for a separate room. The card has the link, a line for email addresses and your rooms from before: Go in for a saved one, Open again for a closed one, which gets a new link. Five can have open links at once. It starts no take and no presenter mode. A recording starts when the first guest comes in.
- **Recording with a guest**: 1. Let your guest in. When the first one is in the room and nothing records, a recording starts by itself, in the Studio and in presenter mode. A line says Ana is here. Recording., with Pause.
2. To hold it, click Pause. It goes on only when you say so.
3. Once you stop or cancel a recording, only you start the next one, until you go into the room again.
4. If it says Not recording in orange, a guest is there and nothing is recorded. Click the red Record. If a recording couldn't start, the line says why.

Somebody still at the door starts nothing. When your last guest leaves, the recording goes on until you end it. Your guest's page says in red that it is recording. To start every recording yourself, turn off Start recording when a guest comes in, in Settings, Calls.
- **End a room's recording** (`Cmd .`): 1. Click the red End Session beside the timer in Studio or Presenter.
2. In Presenter and the floating bar, choose End and Save in the same bar. Keep Recording or Stay Paused cancels. Alone, click the trash button to discard and close Studio. Confirm to move it to Trash and return Home. Put it back restores it. Return, Esc or no answer keeps recording.
3. You stay in the room. Leave Room is separate. When your guest leaves, recording continues, or stays paused until you resume.
- **Email an invite**: Type one or more email addresses, with a comma or a space between them, and click Email it, in Open a room or under the arrow on the pill. You can also add one under Invited, in the People panel. Your own email is needed first: Settings, Calls, under You. With a guest page of your own that is set up for mail, your site sends each person their own mail, from invite@opencam.studio unless you set another sender there, with a Join button and your name, and the first browser that opens it comes straight in while you are in the room. The addresses go to your site and to Resend, the service that sends it. Neither OpenCam nor your site keeps a list. Ten addresses at a time. Without a guest page of your own, or when the site can't, your mail app opens a ready mail and you send it. If the site gave no clear answer, the mail may have gone: nothing is sent again unless you click Open mail.
- **Let someone join during a take**: Somebody can be let in at any moment. In presenter mode, click the arrow on the pill by your face and then Copy link, or choose Let Someone Join in the menu bar or in the Dock. The take goes on in the same file. If the call can't open, the take goes on without it, and one line says why.
- **Who comes in**: Everyone opens the same link, at any time, also in the middle of a take. Somebody new waits, with their picture and name in the People panel and by the pill at your face, until you click Let in. Nobody comes in while you are not in the room. With a guest page of your own, two kinds of visitor come in without a click: a browser you let in before, while its person is still on the room's list, and the first browser that opens an emailed invite. An email somebody types never opens the door: it shows as Says they are. Taking somebody off the list, turning them away, removing them, a new link or a closed room ends that. In presenter mode, everyone in the room floats beside the others and has a place of their own in the video. The room fits you and five guests.
- **Views in presenter mode**: Changes how you, your guests and the monitor share the video, also while recording. Pick it under View: click the arrow on the pill by your face, or use the menu bar or the Dock. Faces Over the Screen puts the faces over your monitor. Faces Beside the Screen and Faces Above the Screen give them their own room, so nothing covers the monitor. Just Us shows only the people, and Only the Screen only the monitor. With nobody there it says Face and Just Me. You can change it later in the editor.
- **The pill by your face**: In presenter mode, a small glass pill sits right under your face, in the middle, and goes along when you drag your face. Your face stays just far enough from the edges of the monitor for it. Only with a guest right under your face is it above. Drag the pill itself and it stays where you put it. It has your camera, small and live, the time, orange with Paused while paused, and the buttons. In a room those are one big Record, Pause and Continue button, a marker, and a small square at the end that asks before it ends the recording. Alone they are pause, a marker, stop and cancel. While nothing records it says Presenting, or Not recording in orange when a guest is there. It also has the pen, the button for the chat when people are with you, the button that turns presenter mode off, and an arrow. The arrow opens everything else: Copy link and Email it, who is there, the shape of the faces as small pictures, the view, your screens, the mic and Hide from Screen. A click on the arrow or anywhere else closes it. When somebody is hidden from the picture, a crossed-out eye says so, and a click brings them back. What OpenCam has to tell you, such as Link copied or a new message, shows for a moment right at the pill. It is never in the video.
- **Floating controls**: Switch apps, minimize OpenCam or visit another page during a recording or pause. The controls float automatically until you return to Studio. Click the window icon beside End Session to hide Studio yourself. Drag the grip to move the controls. Pause or resume, mute, add a marker, enter Presenter mode or add screens. The camera copies a screenshot of the display under the pointer. The return arrow brings back Studio without ending your take. End Session changes this bar in place. End and Save finishes the take. Keep Recording or Stay Paused returns to the controls. Alone, the trash button asks before discarding.
- **Move the pill**: 1. In presenter mode, press on the small picture of your camera on the pill, or on the time, and drag it anywhere on the monitor.
2. For a corner, right-click the pill and choose Top Left, Top Right, Bottom Left or Bottom Right. Move the Pill in the menu bar's menu has the same.
3. By My Face puts it back right under your face, and it goes along with it again. Letting go of it near there does the same.

It stays there when you drag your face, and it is there the next time too. Let go of it on another monitor of the take, and that one is the main one. The pill is never in the video. Only when it goes back under a face at the edge of the monitor does your face move in a little, in the video too.
- **Screens**: Every connected monitor is listed under the arrow on the pill, and in the menu bar's menu under Screens. Click one to add it to the take or take it out, without stopping. The last one stays on. If one can't be recorded, a line at the pill says why and the take goes on.
- **What people in a room see**: Each other, and in presenter mode, the monitor you are on, live. They see only monitors you ticked, never one you left out. They need only Chrome, Safari or Edge, with nothing to install.
- **What a take with people saves**: Each on its own: your camera, your mic, every monitor, and every guest's own recording from the moment they came, made on their computer, apart from the call. Theirs come to this Mac during the call. Where your mouse pointer was and what you clicked is saved beside the take, as data, and so is what was written in the chat while it ran, with the times. No keys are ever recorded. The pointer is also drawn in the screen's video, as before.

#### Hide apps and windows

Keep an app or a window out of a shared or recorded screen. Password managers are on the list from the start. It takes effect within about a second.

- **Hide from your screen, step by step**: 1. Share or present a whole monitor.
2. In Record, click Screen on the picture, or right-click the shared screen. In the Studio, click the screen's line in the Side panel. While you present, stream or make a quick screen recording, choose Hide from Screen in the menu bar or in the Dock. When you present, it is under the arrow on the pill by your face too.
3. Choose Hide an App or Hide a Window, and click what to hide. Choose Another App... picks one that isn't open.
4. To show it again, click it once more. Settings, General has the list of hidden apps.
- **Hide from a shared screen**: Viewers see what is behind a hidden window, with no box and nothing that says so. The screen's icon has a red dot while a take records, and the number of hidden things that are open. It works for calls, streams, takes and quick screen recordings. What is hidden is not recorded at all, so it can't be brought back afterwards. A hidden app's sound is left out of the screen's sound too.
- **What stays hidden**: An app stays hidden until you show it again, also after OpenCam restarts, with every window it opens later. A window is hidden until it closes or OpenCam quits, with its other tabs, its sheets and its menus. A new window that opens over it stays hidden too, until you move it away. Password managers are hidden from the start: take any of them off the list, and an update doesn't put it back.
- **What hiding can't do**: An app's name can still show in the menu bar, and its icon in the Dock, where a window you minimize can show as a small picture. A tab you pull out of a hidden window can show. A password manager's popup inside a browser is part of the browser's window, so it shows. One tab of a browser can't be hidden. If you pick one window or app to share, you get what you picked, also when it is on the list, and OpenCam says so. It needs macOS's Screen Recording switch: without it, sharing a whole monitor asks you first.

#### Quick screen recording

Record a piece of your screen to send to somebody, from any app. OpenCam's own window doesn't have to be open.

- **Record your screen, step by step** (`Control Option R`): 1. Click OpenCam in the menu bar, or right-click it in the Dock. From any app, Control Option R does what you picked last.
2. Choose Record Area, Record Window or Record Whole Screen.
3. For an area, drag over it and press Return. For a window or a screen, click it. Recording starts right away.
4. Click the red button on the small pill, or press Control Option R again.
5. A card comes up in the corner. When the video is ready, drag its picture into a message, or click Copy and paste it.
- **Pick what to record** (`1`, `2`, `3`, `Return`, `Esc`, `Arrows`): The screen goes darker while you pick. 1 is an area, 2 a window, 3 a whole screen. Drag inside an area to move it, or drag its edge to change its size. The arrow keys move it a little, and with Shift more. Click a window to start with an area of its size. Return records. Esc takes the area away, and closes this when there is none. No camera connected means macOS sees none: plug one in, or bring your iPhone near, and it shows up by itself. Record Same Area Again, in the menu, starts recording the area you used last right away.
- **While it records your screen** (`Control Option R`, `Control Option P`): Drag the small pill anywhere. The red button stops and saves. The one beside it pauses, and is orange with a play sign until you go on. Control Option R and Control Option P do the same from any app. The pill also has your mic, Record something else and the X, and so does the menu.
- **Record something else in the same video**: Click the viewfinder on the pill. It pauses, and you pick another area, window or screen. Let go of the mouse and it goes on by itself, in the same video. Esc goes on with what you had. The video keeps its shape, so something of another shape gets black bars.
- **Cancel a screen recording**: Click the X. Nothing is lost by it: it pauses and asks. Save it stops and saves. Keep recording goes on. Start over throws this one in the Trash and records the same again. Throw away puts it in the Trash. Return saves it and Esc goes back to how it was. After Throw away the card has Put it back, and the menu has Put Back the One You Threw Away until you quit OpenCam.
- **Your face, your mic and your Mac's sound**: Turn each one on or off while you pick, or in the menu. OpenCam remembers it. Your face is a round picture: drag it to where you want it in the video, also while you record. You see yourself as in a mirror, and the video has you the right way around. Mac sound records what your Mac plays, as a voice of its own named Computer sound.
- **The card after a screen recording**: It has the finished video. Drag the picture into a message, a mail or a folder, or click Copy. Edit opens it in the Cutting room, Finder shows its file, and the trash can throws it away, with a way back. Stopped too soon? Continue goes on recording the same thing, in the same video. The card goes by itself after 12 seconds, but not while your mouse is on it. The recording stays saved.
- **Edit a screen recording**: It is a take like any other, in the project Screen recordings. Cut it, add captions, or mask something. With your face in it, the View row has five ways: Only the screen, Me in the corner, Side by side, Stacked and Only me.
- **Let OpenCam record your screen**: macOS wants one switch turned on. The first time, a card says so. Click Open the list, switch on OpenCam, and say yes if macOS asks to reopen it. If the card comes back after an update, do the same again: the old switch was for the version before. Without the switch, the link on that card opens macOS's own picker, for one window.
- **OpenCam in the menu bar**: While OpenCam is in the menu bar, closing its window doesn't quit it, so you can record your screen at any time. To quit, choose Quit OpenCam in that menu. A take that is recording goes on when you close the window, and the menu bar shows its time. Settings, General has a switch for the menu bar and one for the keys.

#### Studio

One place to record, alone or with people.

- **Studio**: Where you record, alone or with people. Click Studio on the left, or Enter studio on Home. Alone, nothing changes: open it and press Record. Its bar has Record, Add screen and Open a room, then Mute, Script and Full screen, and at the far right the green Presenter mode. With people you are in a room. Live rooms under Studio shows your room and other occupied rooms. Open a room also lists saved and closed rooms. The number on Studio is how many people are in your rooms. Click a room to go in, the x to close it, or right-click it for more.
- **Bottom panel**: Under the Stage, once you are in a room: your words as you talk, and the numbers of the picture. Drag its top edge down and it folds in steps: first the numbers go, then the words, and a thin handle stays. Click the handle, or drag it up, to bring it back. It stays the way you left it. The small icons under your words open the Side panel at Mic and sound, People or Script.
- **Side panel**: The panel beside the Stage, which is the picture with everyone in it. Its tabs are People, Script and Show. The bubble beside them opens the chat while people can be with you, and the gear has the Studio's settings. People has who is in the studio, the layouts, and how each of you is recorded. Drag the panel's edge to make it narrower or wider: when the names of the tabs don't fit, they are icons, and each says its name under the mouse. The button at the right end of the bar above the Stage hides the panel and shows it again. While it is hidden and somebody waits or wrote, that button says so. In a room, Leave, Close room and a menu with the rest are at the bottom of the panel, under every tab. Double-click the edge for the usual size.
- **What you can change while recording**: At any time: the layout, the screen and how it is shown, who is in the picture, mute, markers, Star and Scrap, and inviting a guest. Held until you stop: the camera, its size and frame rate, the mic and Frame, so your recording stays one video of one size.
- **The Control bar in the Studio**: Alone: Record, Pause, Mute, Add screen, Marker, Star, Scrap, Undo, and at the far right the green Presenter mode. In a room: one big button that is Record, then Pause, then Continue, with Marker beside it, and End Session by the timer, which asks first. Presenter mode shows your monitor, and the people in the room come along. It records nothing by itself. More has the rest: Cut In, Cut Out and Back Line, where your script shows, and starting over. Their keys work as always.
- **Studio layouts** (`1 to 9`): The same small pictures as outside a room, in the Side panel under People, for whoever is there: you, your guest, a second camera and the screen. Click one, or press its number, also while recording. With you, a guest and a screen: 1 is just you, 2 the screen over you, 3 you over the screen, 4 the screen beside you both, 5 side by side, 6 stacked, 7 your guest big, 8 the screen as a stage and 9 only the screen. Swap sides and Fill are in the Screen menu. Right-click a picture for more ways. Your face is kept in the picture.
- **Show only one**: Right-click a picture and choose Full Screen to show only that one, or Hide to take it away. Show brings it back. Everything is still recorded.
- **Marker** (`D`): Marks this moment while you record, or while you are paused, to find it again when you edit. It cuts nothing. Cmd Z takes it back. From any app, and in presenter mode, press Control Option M.
- **Rooms**: Open a room reuses Studio. Type another name for a separate room. Leave keeps the link, so previously admitted guests can return. Close room ends that link. Opening it again gives it a new one. In Your rooms, choose Go in for a saved room or Open again for a closed one. Right-click for the session log or recordings. Up to five rooms can have open links. The sidebar shows only your room and other occupied rooms.
- **Session log**: Everything that happened in a room, with the time: who asked to come in, joined and left, when a connection was weak, when you recorded, paused and shared your screen, and when each guest's own recording was all here. Click the three dots at the bottom of the Side panel, or the room's name above the picture, then Session Log, or right-click a room in the Open a room card. It starts by itself and is saved with the room.
- **Let a guest in**: Whoever opens your room's link types their name, and their email when your page has a site, and waits. They see and hear nothing of the room, and nobody else who waits. When you are in the room, the Side panel lists who is waiting, with their name and a small picture: click Let in or Deny. Nobody new comes in without your click: see Who comes in. If you click Deny, they don't show up again until you leave the room. For somebody who keeps coming back as someone new, choose New Link behind the three dots: the old link stops working at once, and people in the call stay. A short drop in their connection is picked up again by itself. If they are gone for longer, or reload the page, the browser you let in comes back by itself while you are in the room. Until then their page goes on recording and says so, also after a phone was locked, and what is left comes after you let them in. If they leave instead, it is kept in their browser until they open the link again and come in. With less than 10 GB free on this Mac, their recordings wait on their own computers until you make room.
- **Invite with a link**: Each room has one link, for everyone. Click Copy link, in the People panel or in Open a room, and send it any way you like. Invite by Email, in the menu on the room's name, opens the card for it. Whoever opens it waits until you let them in. It is the same link every time, for a year or until you close the room. If it got to somebody it shouldn't have, choose New Link: the old one stops working at once, people in the call stay, and invites sent before let nobody in by themselves. Links you made for one person before this still work with their email. End one under Personal Links. Your guest needs only Chrome, Safari or Edge, with nothing to install. Each of you is recorded on your own computer, apart from the call, in separate files, and theirs comes to this Mac while you talk. People can come in while you record too: they are recorded from the moment you let them in. If guest calls are off, Copy link offers to turn them on. The first time, set up guest calls: click here for how.
- **Leave a room**: Click Leave at the bottom of the Side panel. It asks once: Leave, keep it active, Leave and close it, or Stay. While you record it asks something else: Keep Recording takes you out of it and the room, the call and the recording go on, Stop and Save, Then Leave saves first, and Stay does nothing. The return arrow on the floating controls brings you back. The call ends for your guests, and the rest of their recording still comes to this Mac. An active room's link works again when you are back. Close room ends this link. While recording or paused, choose Keep Recording, Stop, Save and Close Room, or Discard Recording and Close Room. Confirm discard to move this take to Trash and return Home. Put it back restores the take. With the panel hidden, both are in the menu on the room's name above the picture. Delete Room is last in the three dots. Going to another part of OpenCam while you record asks nothing: everybody stays, and the recording goes on. When nothing records it asks the same, and quitting leaves the room active. To take out one guest, click Remove on their card. To take somebody off the room's list, click the x beside them under Invited, or Take Off the List in the three dots on a guest's card.
- **Who is in, waiting and invited**: The People tab of the Side panel, top to bottom. At the door has whoever waits, with Let in and Deny. In the room has you and each guest, with Mute and Remove on their card. Mute turns their mic off and says Muted while it is off. Invited has everybody on the room's list who isn't in: Waiting for them, Not invited yet or Was here. Invite again mails them the link once more, and the x takes them off the list. Add an email under it invites somebody new.
- **React**: Send an emoji without talking. During a call, click React in the bottom row and pick one. Your guests have the same button. Everyone sees it for a moment. It is on nobody's recording: after you stop, each one sent while recording is a picture on the take, which you can move, make longer or delete in the Cutting room.
- **Banners**: A line of words over the bottom of the picture, like a name or a topic. In the Studio, click Show at the top of the Side panel, type it, and click Add. Show puts it on the picture and Hide takes it away. One shows at a time. The three dots have Edit, Remove, and how long it stays. Put a word in *stars* to give it the second color. After you stop, each one is a caption on the take, to change, move or delete.
- **Watermark**: Under Brand in the Show tab of the Studio. Click Watermark to open a row of your logos, then the plus to add one, or drop a picture on it. Click one to put it on the picture, and click it again to take it off. One shows at a time. The small drawing of the frame moves it: a corner, the top middle or the bottom middle. Right-click one to remove it, or to have it hide by itself. The one you used last is on again the next time you open OpenCam. It is on nobody's recording. After you stop, it is a picture on the take, to move or delete.
- **Overlay**: Under Brand in the Show tab. An overlay is a see-through picture as large as the frame, like a border. Show it before you record and it is there from the start. It is on nobody's recording. After you stop, it is a picture on the take, to move or delete.
- **Background**: A picture behind the people and the screen in the Studio. It is under Brand in the Show tab: click Background, then the plus to add a picture, and click one to use it. None is the plain dark color. It shows in the margins, between the pictures and beside a screen that doesn't fill its place, and never over anyone. Picking one turns Margins on. When one picture fills the frame, there is nothing behind it to see. You can change it while you record, and it is on nobody's recording. After recording, change it or take it away for any part: right-click a bar on the View row and choose Background, or use This part under the video. The one you used last is there again the next time.
- **Show a picture**: Under Pictures in the Show tab. Add pictures, or drop them on the panel, and click Show when you talk about one. It is drawn over the live picture and is on nobody's recording. After you stop, it is a picture on the take, at the moment you showed it.
- **Music and sounds**: In the Show tab, add songs and sound effects, then click Play when you want one. The three dots have its volume and Repeat. Only you hear it while recording, not your guests, and it is mixed into nobody's voice. After you stop, it is on the sounds row of the take at the same moment, to move, turn down or delete. Wear headphones, or your mic hears it too.
- **Studio settings**: The settings you need most while you set up, beside the picture. Click the gear at the top of the Side panel. Pick the size, frames a second and video codec, turn on Clear voice, or have the Studio go full screen when recording starts. They are the same settings as in the camera's own panel and in Settings, so a change in one place is a change in both. Picture and sound wait while you record.
- **Hear and mute your guests**: Each guest's card in the Side panel has a sound meter and a slider for how loud you hear them. The slider changes nothing in their recording. To turn a guest's mic off, click the three dots on their card, then Mute. Mute All Guests is behind the three dots at the bottom of the panel. They are told, and can turn it on again. While their mic is off, their recording is silent.
- **Arrange faces and screens, step by step**: 1. In People or under the Presenter arrow, choose Faces, then Stack vertically. Drag one face at a time.
2. Choose Only beside a name, Show both or Show all. Hide one from their own menu. Their recording continues.
3. A guest clicks Share screen, reads the notice and chooses what to share. Stop sharing ends it. Screen audio stays off.
4. Hover over Screens to compare shares. In the editor, add the guest’s screen from its own row and drag it into place.
- **Move, shrink and hide people**: 1. In a room, rest the mouse on yourself or a guest in the picture. Two small buttons show: a ball and a crossed-out eye.
2. Click the ball, and they are a small circle that you can drag anywhere on the picture. The same button makes them big again. Anybody who doesn't fill the picture can be dragged as they are too, and pulled by a corner to be bigger or smaller.
3. Click the eye, and they are out of the picture. They are still in the call, you still hear them, and they are still recorded whole. Their name with a crossed-out eye stays at the top left of the picture: click it to bring them back.
4. In presenter mode, drag each face by itself, and right-click it for Little Ball and Hide.

All of it works while you record, and Undo takes it back. The video shows everybody where they were at each moment, and in the editor you can change it afterwards: click somebody on the picture. The menu with three dots on each card in the Side panel has the same.
- **Chat**: Write to your guests during a call, without talking. The chat is a small window of its own that floats over everything: the picture, every other page of OpenCam, and your monitors in presenter mode. It is there as long as the call runs and never closes by itself. Everyone sees what you write, or only the one you pick above the line. Your guests write back from their page. Each name has a dot in a color of its own, and web addresses can be clicked. It is in no recording and no shared screen, and makes no sound. The room keeps it, so it is there the next time you enter.
- **Move, shrink and peek into the chat**: 1. Drag the chat by its top to anywhere, also onto another monitor. Pull an edge or a corner to make it bigger or smaller.
2. Click the minus in its corner. It is a small bubble now, with the number of new messages on it. Drag the bubble anywhere too.
3. Rest the mouse on the bubble to peek: the last messages show, and new ones as they come. Move away and it folds back. Click it to open the chat.
4. Click Message to write, and press Return to send. While you write, no key records, stops or marks anything. Esc gives the keys back.
5. Right-click the chat for a corner, or for Hide Chat. The chat button at the top of the Side panel, or on the pill in presenter mode, brings it back.

Its place, its size and whether it is open are remembered for each set of monitors.
- **Your guest sees your screen**: Share a screen, window or app in the Studio, and your guest sees it too, sharp enough to read. On their page they pick how: the screen big with the two of you beside it, side by side, only people, and which side. They can drag the line between them. It changes only what they see. Share a window when you can. If you share the whole display that OpenCam is on, your guest may see OpenCam in it.
- **What your guest can set**: Before joining, your guest picks their camera, mic and speaker, tests the speaker, sees how loud their mic is and the size they will be recorded at. They can come in with their camera or mic off. In the call, the settings button has the same. While you record, their camera and mic stay as they are. They can change them when you pause or stop.
- **Guests on a phone**: Your guest can open their link on a phone, in Safari or Chrome. With the phone sideways, your screen fills it: two fingers zoom in, and a tap shows the buttons. They drag the small pictures of the two of you to a corner, or hide them with the layout button. It changes only what they see. Ask them to keep the page open and the phone unlocked: a locked phone stops its camera until they come back.
- **The Studio in full screen** (`F`): Fills the display with the picture, as outside a room. The buttons come when you move the mouse. The Side panel stays beside the picture: drag its edge to resize it, or hide it for the biggest picture. Esc or F goes back.
- **Set up guest calls**: Once, before your first link. 1: make a free LiveKit account at cloud.livekit.io, and copy your project's address, API key and API secret. The call goes through it. 2: fill in Settings, Calls: your name, and the LiveKit address, key and secret. That's all. Your guests open OpenCam's guest page. You can put a page of your own online, for shorter links with your address. Every step, with what to type, is in docs/CALLS.md on OpenCam's GitHub page. Your guests set up nothing.
- **Record a call**: Start your Zoom, Meet or FaceTime call first, with the same camera if you like. In the Studio, click Share a call's window in the Side panel, and pick the call's window. The two of you share the picture, and the call's sound is recorded as your guest's own voice, apart from yours. Wear headphones, or your mic hears them too. To turn that sound off, or on for another app, right-click the call's picture and click Record Its Sound. Tell your guest you are recording.
- **Your guest's voice**: In a podcast take, click Guest under the picture. Rename them, change how loud they are, remove noise, pick a sound, turn them off, or silence them in the part you selected. None of it changes your own voice. A cut takes both of you.
- **Add a guest**: Did your guest record themselves? Open the podcast take, click Guest and choose Add Guest, then pick their video. It's copied into the project and lined up by sound. If it can't tell, drag their waveform until the two fit, or click Line up the clap. If they were on a call, their own video and voice take the call's place. Remove Guest takes it away, and Undo brings it back.
- **View row**: Open a take with a screen or a second camera. The View row of the timeline says the view of each stretch, and a colored line under it shows where presenter mode was on. Click a bar for the views, each with a small picture: Recorder view, Presenter view in each corner or with no face, faces beside the screen or above it. Pick This part, Presenter parts or Whole take. Right-click a bar for every other way. Drag the ends of a bar to change when it starts and stops. Each change can be undone.
- **Timeline rows**: Under the View row there is a row for each person and each screen. A bar means it is in the video there, an empty stretch means it is hidden, and stripes mean there is no recording of it there. Click a bar to select it, and Hide or the Delete key hides exactly that bar. Point at an empty stretch and an outline says what a click does: switch to that screen, show it, or add that person. With a screen selected, Show both puts the other one there too. The arrow beside View folds the rows away. Each change can be undone.

#### Meetings

One meeting per saved take, alone or with guests.

- **Meetings, step by step**: 1. Click Start meeting in Meetings or Studio. Copy the link or type a name or email. Choose a recent address to add it, then send when ready. Click Open room to enter. In a live room, Invite people opens the same link. Stop recording and open Meetings in the sidebar. For older recordings, click Add take or select takes in the Cutting room and right click Make Meetings.
2. Choose a meeting. Transcript shows who spoke and when. Files reveals originals in Finder. Open take goes to the editor.
3. Use the gear to choose the Clean up AI. For online summaries click Allow summaries only with everyone's permission. This sends names and speech for this and future meetings. Turn off sharing stops future requests.
4. In Notes, type and click Save notes. Refresh retries missing words or a summary and keeps your notes. Connected agents can read meetings with list_meetings and get_meeting_notes.

### Editing

#### Cut

Open a take to edit it. Edits save themselves, and your recording is never changed.

- **Edit with skill, step by step**: 1. Open a take and click Edit. Choose Tighten the cut or Make a short for matching skills. Add overlays opens AI Review.
2. All skills shows your library. Pick a folder in Settings, Content if empty.
3. Describe the change. Click Review and check the take, skill, plan and instructions. ChatGPT can request cuts and layers but cannot run external scripts.
4. Click Start job, then Open Jobs to follow the edit.
- **Cut in and Cut out** (`I`, `O`): Cuts from one point to another. Drag the red edges to adjust a cut. To keep that part after all, click Don't cut in the Items panel.
- **Split** (`C`, `S`): Splits everything at the white line: the picture, the voice, the view, and every layer, caption, mask and note that is there. Then click a side to change, move or delete only that. A split changes nothing in the video by itself, and one Undo takes all of it back. A caption is split only between two words. To split one thing and leave the rest, right-click it.
- **Split one thing, step by step**: 1. Right-click what you want to split, at the spot where you want it: the Picture row, the Voice row, a bar in the View row, or the bar of a layer, a caption, a mask or a note. 2. Click Split Voice Here, Split Picture Here, Split View Here or Split Here. The rest stays in one piece. 3. The second half is selected. Press Delete on a piece of the voice to silence it, or on a piece of the picture to hide it. 4. To put two halves of a row together again, right-click the second one and click Join with the Part Before.
- **Hide the picture for a part**: Right-click the Picture row and click Hide Picture. It is black there, and your voice, captions and layers go on. Split the picture first to hide only a piece. The row says hidden. Right-click it and click Bring Picture Back to show it again. Your recording is never changed.
- **Delete or Don't cut** (`Delete`): Deletes the part you clicked. If you clicked a red cut, that part stays in the video after all.
- **Undo an edit** (`Cmd Z`): Takes back your last change, even one you recorded over, and even after you quit. Shift Cmd Z does it again. You get 10 steps, or more in Settings.
- **Play, Pause** (`Space`): Plays the take with the cuts taken out.
- **Show original** (`U`): Plays everything you recorded, cuts included.
- **Move around** (`Left`, `Right`): One frame at a time. Add Shift for a second. Or drag the numbers above the timeline, or the white line.
- **Zoom** (`Cmd +`, `Cmd -`, `Cmd 0`): Zoom in for small cuts, or out to see more. You can also pinch, hold Cmd and scroll, or use the slider beside the timeline. Cmd 0 shows the whole take. Drag the handle above the timeline to change its height.
- **Overview**: The strip above the timeline shows the whole take. When zoomed in, drag the white frame to move along the take. When zoomed out, drag to move the playhead.
- **Silence** (`M`): Silences the voice and keeps the picture, for the part you clicked or from Cut in to here. To silence only a piece, right-click the Voice row where it starts and click Split Voice Here, and again where it ends. Then click the piece and press M.
- **Remove noise**: The switch beside the timeline. Takes out rumble and room noise and evens out your voice. Sound, beside Color, needs it on. Turn it off to compare.
- **Picture and Voice**: The switches beside the timeline turn each one off, here and in the export. The slider is how loud your voice is.
- **Switch cameras** (`1`, `2`): With a second camera added, an Angle lane shows which one plays. Click a part of the timeline and press 1 or 2 to choose its camera. With nothing selected, 1 or 2 switches from the playhead until the next switch. Your voice always stays the mic OpenCam recorded.
- **Back to recording** (`R`): Goes back to the camera. Press it again to start a new take.

#### Versions

Keep the film as it is now, then try something else. You can go back and forth. Your recording is never copied or changed.

- **Save a version** (`Cmd S`): Click Save version at the top of an open take, and give it a name if you like. It keeps everything you did: cuts, cuts in the transcript, notes, layers, color, sound, the frame and added parts.
- **Compare versions, step by step**: 1. Click the version name and choose Version history.
2. Pick a saved version. Move the slider to compare it on the right with your working edit on the left.
3. Click Open version to switch or Close to keep editing. OpenCam saves any new changes before switching.
- **Go to another version**: Click the current version name at the top, then the one you want. Changed means the open edit differs from that version. If you changed something since you last saved, that is saved first, as Autosave before switching. Each version has its own undo steps. The take keeps its name.
- **Rename or delete a version**: In the same menu, under Rename and Delete. A deleted version goes to the Trash. The film you have open and your other versions stay.
- **Where you see versions**: A take with versions says how many, like 3 versions, on its picture in All footage and in the Cutting room. The v2 in the other corner is something else: the newest video you exported.

#### Add and move parts

Forgot something, or want to say it better? To move a part, split the take with C first.

- **Record over** (`N`): Replaces the take from where you are, for as long as you record. It asks first. You stay in the editor, hear the last 2 seconds, and see the new part grow on the timeline. Press Cmd . when done, or Esc to cancel. The original is kept, so you can undo.
- **Insert** (`A`): Splits the take where you are and adds a new part there, right on the timeline. It asks first, and nothing is removed.
- **Continue recording** (`E`): Press E or click the + at the end of the timeline to open the full Recorder for this take. Set up the camera, mic, picture and script, then click Continue Recording or press R. The new part is added to the end. Go to Cut returns to the editor.
- **Continue a screen recording** (`E`): A screen recording goes on as a screen recording. Press E, or click Continue as a screen recording at the end of the timeline. OpenCam's window goes away, and the picker opens with the same area ready. Press Return, or pick something else. When you stop, the new part is at the end of this recording, and it's open in front of you. Record over and Insert work the same way. A different shape gets black bars.
- **Move a part**: Hold Cmd or Shift and drag it on the timeline. The yellow line shows where it lands. A plain drag moves the playhead. Or right-click it and choose Move to Start or Move to End.
- **Duplicate a part** (`Cmd D`): Click a part and press Cmd D, or right-click it. The copy goes right after it.
- **Shorten a part**: Drag its left or right edge. Drag it back out to get the rest again.
- **Delete a part** (`Delete`): Click a part and press Delete. It's gone from the video. For a part you recorded over, click it: the Items panel can go back to the original, or delete the original and keep the new one.
- **Show or hide cuts** (`H`): Press H to hide the red cuts and drag through just the parts that play. Press H again to show the cuts.
- **Clean up unused parts**: Moves recordings you deleted or undid to the Trash, to free up space. The button shows up once undo can't bring them back.

#### Transcript

Cut your video by deleting words. Open a take: the words are beside the picture, under Transcript. It's made on this Mac, in English, and needs macOS 15 and an Apple chip.

- **Make transcript**: Turns what you said into text. It uses the Transcripts add-on, a free speech model that keeps your ums and repeats. The first time, it asks before it downloads it, and shows the size. Parts you add or record over are included.
- **Cut words** (`Delete`, `X`): Drag over the words and press Delete or X. Cut words stay crossed out. Click one to put it back.
- **Put words back**: Click a crossed-out word, or select several and press Delete.
- **Go to a word**: Click it. The word being said is green.
- **Search**: Type in the box and press Return for the next match. Esc goes back.
- **Copy the transcript**: Copy Transcript puts the whole take on the clipboard as text: title, date, length, who was there, then each turn as [time] name: words, and the room's chat at the end. It is on a take's right-click menu, in the line after a call that says it's saved, and in the Transcript panel's menu (the three dots). Save Transcript... writes the same text to a file. If there is no transcript yet, it is made first, on this Mac. For Meetings it is made automatically after solo and guest recordings when the speech model is installed. Online summaries need separate permission.
- **Who said what**: In a take with guests, each person's voice is heard by itself, so the transcript never guesses who spoke. Guests have the name they came in with, or the one you gave them since (click Guest under the picture, then Rename). Two with one name are told apart, such as Sam and Sam 2, and with no name it says Guest. Your words have your name from Settings, Calls. The Transcript panel shows each name in that person's chat color, and an AI program you connect gets the name with every line and word.
- **Transcript text size**: The two letter buttons beside Search make the words smaller or larger. Your size is kept.
- **Make it again**: Listens to this take again and replaces the transcript. Your cuts stay. Use it for takes you made a transcript of before version 1.18.
- **Words to get right**: In Settings, AI, Transcripts. For names the speech model mishears, like Claude written as cloth. Type the right word, and in Also heard as what it writes instead, with commas between. Everything in Also heard as is replaced wherever it is heard, so leave out words you really use. The ones that came with the app are only replaced when the take's script has the right word. It changes the words you see and export, never the times or your cuts, and takes you already made are fixed too.

#### Items

Everything you did to a take is listed at the right: finds, cuts, masking, stars and more.

- **Editor panel, step by step**: 1. Open a take in Cutting room. Hover over a tab for its name or click the current tool name for the full list. Transcript, Items, Overlays, B-roll, Captions, Color and Sound share one panel.\n2. Pick Overlays, AI Review and Edit style. Try Speech rhythm, Captions or B-roll. Adjust the prompt and click Suggest Notes. Review each idea before making overlays.\n3. Choose Edit with AI from any tool. Describe a change and review the proposed action in chat. Approve it to change the take or reject it. Older messages are condensed for the AI.\n4. Choose AI Re-cut and Suggest Storylines. Compare the proposed orders, preview one, then apply it or keep your current cut. Save a version first to keep both edits.\n5. Open History for this take’s saved changes. Turn off Group repeated edits for individual actions. Cmd Z undoes the last edit.
- **Pick a type**: Repeats, Pauses, Fillers and Slips list what was found to cut, with a number for how many are still left. Under each is Already cut. Masking and stars are next to them. Click one to see its list. My cuts, the ones you made, is a button by the picture, next to Show cuts.
- **Pick several** (`Cmd click`, `Shift click`): Click one to go there. Hold Cmd or Shift and click more, then press Delete.
- **Cut it or not**: A part with a dashed edge was found and is not cut yet. Click Cut to take it out of the video, or Don't cut to keep it. It is not found again, also after Check again or Clean up. Show declined, in the gear, brings it back. Click a row to hear it play from a second before.
- **Cut long pauses**: Under Pauses. The gear sets how long a silence has to be. They are found by themselves in the video as it is now, so a silence where two parts meet counts too. With a transcript, a faint noise where nobody speaks, like a tick or a chair, counts as silence. Click Cut on one, or Cut all. The number counts only the ones left.
- **Shorten or remove**: Shorten leaves a little of each pause, so it sounds natural. Remove takes out almost all of it.
- **Cut repeats**: Under Repeats. Sentences you said more than once are found by themselves, also when you stopped halfway and started over. All the tries at one line are one row, like Said 3 times, kept the last. Click a try to hear it, and Keep this one if you like it better. Click Cut on the row, or Cut all, and the other tries are cut. The number counts rows left. With Claude, ChatGPT or Ollama picked, a model reads your words for them too, and it may say an earlier try was better, but it never decides. The gear sets how close together and how alike the rule has to be.
- **Keep this one**: In a row of tries at one line. Click a try to hear it, then Keep this one. That try stays and the others are cut. It works before you cut and after, in Already cut, and Undo brings the old choice back. If the AI thinks an earlier try was better, a short note says so, but the last whole try stays until you choose.
- **Cut all**: Cuts every find in this list that is not cut yet, as one undo step.
- **Already cut**: Under each list. Shows what is cut of that kind. Undo puts one back in the video, and Undo all puts every one back, as one step. A cut that was found goes back to the list of finds.
- **Undo a cut**: Takes a cut out of the video again. If it was found, it goes back to the list of finds. A cut you made yourself is just removed.
- **Check again**: The round arrow next to the gear. Looks again at the video as it is now, for this list only. Repeats and slips use the AI you picked, so the text of your transcript goes to it when that is Claude or ChatGPT. Pauses are counted again.
- **Where a part meets the recording**: After you insert, record over or keep recording, the few seconds on each side of where the new part meets the recording are checked, by the words alone. Words the new part says again are listed under Repeats, and the copy in the original recording is the one to cut, because the new part is the newest. A sentence left unfinished at the join is listed under Slips. Nothing is cut and nothing is sent anywhere. They are listed again when a part is added, changed or removed. Check again on Repeats or Slips looks again. Clean up cuts them too, and Don't cut keeps them out.
- **My cuts**: By the picture, next to Show cuts. It lists the cuts you made yourself, by hand or by deleting words in the transcript. Undo takes one out, and Undo all takes every one out. Click a cut on the timeline to see it in Items too.
- **Show declined**: In the gear of each list. Finds you said Don't cut to are not found again. This puts them back in the list.

#### Layers

Everything that is laid over your take: zooms, captions, B-roll, pictures, graphics, transitions and sounds. Claude adds them, and you change each one by hand. Your recording stays as it is.

- **Layers**: Each layer is a chip in the words and a bar under the timeline, one row for each kind. Click one to select it everywhere and change it in the panel beside it. Rows you don't use don't show.
- **Move or trim a layer**: Under the timeline, drag its bar to move it, or drag an end to trim it. B-roll keeps showing the same moment when you trim its start. One Undo takes back the whole drag.
- **Place a layer on the picture**: Pause where it shows. Drag it to move it, or drag a corner to make it larger or smaller. With a zoom selected, drag the picture to choose what it's on. One that covers the whole picture is selected in the words or under the timeline.
- **Captions**: Captions come one word at a time, as you say them, and never as a sentence. Rows puts up to five words on top of each other, one in each row. In AI Overlays under Manual, pick Show, Size, Style and Place, then click Add Captions: it puts them on everything you say. Numbers, words like never and money, and the main word of a phrase are larger by themselves. Change All gives every caption another look.
- **Caption colors**: Every style can have your own colors. Click the box beside Most words or Words that matter and pick one. In AI Overlays under Manual they are for new captions and for Change All. In a caption's panel they are for that one, and Use for All gives them to the others. In Soft pill, Words that matter is the color of the pill. Reset to Style Colors goes back. One Undo takes a change back.
- **Where captions go**: Pick a Place in AI Overlays under Manual. Smart finds your face in the video and puts the words just under your chin, or beside you if there is no room there. Bottom, Middle and Top are the same place for every caption. Left of me and Right of me are beside your head, as you see it in the picture. To choose a spot yourself, drag one caption on the picture, right-click it and click Put All Captions Here. One Undo takes it back.
- **Change a caption**: Select it, fix its words, and pick how it shows, its size, its style and its colors. Put stars around a word, like *this*, to make that the large one. The stars never show. Use for All gives the others the same look. If Claude made a clip for it, the app then writes the words itself. Ask Claude to make it again if you want that back.
- **Split a caption**: Right-click a caption, on the picture, its bar or its chip, or open Split in its panel. Split at Playhead, or Split Here on its bar, cuts it there, between two words. Split Before cuts it before the word you pick, where that word is said. Each part is a caption of its own: move it, trim it or delete it. Delete Word takes one word out and keeps the rest. Undo takes it back, and your recording is never changed.
- **Order layers**: Pictures, B-roll, graphics and captions lie over each other. Right-click one, or open Order in its panel, and pick Bring Forward or Send Backward to pass the next one that shows at the same time, or Bring to Front and Send to Back. Put a picture over a caption, or a caption over a picture. The preview and the export draw them the same way. Zooms stay under everything, and a transition over everything.
- **Hide on the timeline**: Under the timeline, point at a row's name and click its eye to hide the whole row: captions and the banners and names shown live, pictures, graphics, B-roll, zooms or transitions. Right-click one bar for Hide This. What is hidden is not in the preview or in any video you export, and stays on the timeline, faded, to move or show again. Nothing is deleted. A clip's sound goes by its volume, as before.
- **Hide on the timeline, step by step**: 1. Open the take. Under the timeline there is a row for each kind: captions and banners share Captions, and a logo or picture you showed is under Pictures. 2. Point at the row's name and click the eye, or right-click the name and click Hide Captions. The eye stays, crossed out, while the row is hidden. 3. For one piece only, right-click its bar, its chip in the words or the picture itself, and click Hide This. 4. To bring it back, click the crossed eye, or right-click a faded bar and click Show This. 5. One Undo takes either back.
- **Change a graphic**: You can move, resize, trim or delete it. What's inside was made by Claude: to change that, ask Claude, which makes this one clip again.
- **Footage beside the editor**: Click Footage at the top. All footage is your Library, and Assets is what you added to this project. The panel stays open in the next take too, until you click Footage again. Drag something from it onto the picture or the timeline. Rest the mouse on the ? at its top for the short version. The tags are one row: scroll it sideways for more.
- **Chat about a take's script**: Click Chat above the words. It opens in the side panel, beside the words, and stays open in the next take until you close it. It is the same chat as in Record, about the script this take was recorded with. Use this changes the script, never your video, its words or its cuts, and Undo takes it back. If the script's file isn't there any more, the chat is about the lines you recorded with. With no script, it is about what you say in the video. Then it only answers, and changes nothing. Move and resize it like the other parts.
- **Resize the editor's parts**: Drag the white handle between two parts to make one wider and the other narrower: the words and the other tabs on the left, the video, and the side panel with Footage or the chat. The one above the timeline changes its height. Double-click a handle for the usual size. Every take keeps the sizes you picked.
- **Rearrange the editor**: Rest the mouse on a part of the editor: the words, the picture, the side panel with Footage or the chat, the timeline or the tools. A small grip with four dots shows in its upper edge, and for the picture in the gap under it. Drag it. A white bar and a small map show where the part goes. Let go to put it there, or press Esc to leave it. Right-click the grip for the same without dragging: Move Left, Right, Up or Down, Full Width, Half, Third and Small. There are up to three rows, with up to three parts in each. The editor remembers it for every take, once for wide videos and once for tall ones. Reset Layout, there or in the View menu, puts everything back.
- **Drop between two parts**: Press C to split the take where you want a clip. Then drag the clip from Footage or Finder onto the split. A yellow line and Goes in between show that it will go in there, and everything after it plays later. The start and the end of the take work the same way. Anywhere else on the timeline, a dashed outline and Lies on top show that it will cover the take instead. What goes in between plays with its own sound. A picture stays for 10 seconds: drag its edge for up to a minute. A GIF plays through once. Undo takes it out.
- **Drop a picture or a video**: Drag a file from Finder onto the picture. A picture shows where you dropped it, from the playhead, for 10 seconds. A video shows for as long as it is, with its sound off. Then drag it to move it, or a corner to resize it. Drop it on the timeline to start it there, where the take is split to put it in between, or on the Footage panel to only keep it. Each file is copied once into the project's assets, and Undo takes it off the video. PNG, JPG, HEIC, GIF, MOV, MP4 and M4V. A GIF shows as a still picture.
- **Cover with B-roll**: Click Footage at the top. Your library opens beside the words. Drag a clip onto a sentence, or click Cover: it lies over the sentence at the playhead, or the words you selected. Your voice goes on underneath. Select B-roll and click Swap Clip to put another one in its place. Nothing is copied: the video points at the clip in your library.
- **Make a clip with AI**: In the Footage panel, click the sparkles beside the search, and say what it should show. You see what it's likely to cost before you click. Claude makes it in Jobs, with your KIE key, and lays it over the same words. It's marked Made by AI, and stays in your Library to use again. Make Another makes a new one in its place. It needs Let Claude work in the background.
- **Take back what Claude added**: In Items, or in the panel beside the words, layers are listed by who added them. Take back all removes everything that job added in one step. Your cuts and what you added stay, and Undo brings it all back.
- **A layer's file is missing**: It shows as Missing on the picture, with a warning under the timeline. Select it to read why, such as which drive to connect, then click Look again. Export stops until it's there or you delete it, and never puts a small copy in your video.

#### Masking

Hide a face, a name or anything else in the picture. It's hidden in the videos you export. Your recording still shows it, so don't share that one.

- **Hide something, step by step**: 1. Open the take and go to where the thing shows.
2. Press B and drag over it. For an oval or your own shape, click Masking at the bottom.
3. Drag the mask to move it. Drag its dots to change its shape.
4. Drag the ends of its purple bar to set when it shows.
5. If the thing moves, go to another moment and drag the mask to it.
It is hidden in the videos you export. Your recording is never changed.
- **Masking** (`B`): Press B and drag over what to hide. For an oval or your own shape, use the Masking button at the bottom.
- **Draw it**: Draw around the thing, or click its corners and double-click to finish.
- **Move and resize**: Drag the mask on the picture. Drag its dots to change its shape. The picture changes as you drag.
- **When it shows**: It starts where you are and lasts 5 seconds. Drag the ends of its purple bar to change that.
- **How it looks**: Click the mask, or choose Masking Settings under Masking. At the right you can set how strong it is, how soft its edge is, or squares instead.
- **It moves**: Turn it on, go to another moment, and drag the mask to where the thing is now. The mask glides between the two.
- **Stays on what it hides**: Move, resize or crop your face or the screen, or pick another layout, and the mask goes along. If what it hides isn't shown, it waits and covers it again later. A mask over both hides its part of each. Drag one and only that one changes, in that part of the take. After changing the frame's shape or flipping the picture, check your masks.
- **Duplicate a mask**: Right-click the mask, on the picture or on its purple bar, and choose Duplicate.
- **Change several masks**: Under Masking, hold Cmd and click the ones you want. How strong they are, the soft edge and squares change for all of them.
- **Remove masking** (`Delete`): Removes the mask you clicked. Or right-click it and choose Delete.
- **Cover keys and passwords, step by step**: 1. Record your screen, then stop.
2. OpenCam reads the text in it on this Mac and covers the keys and codes it is sure of.
3. Open the take and click Items, then Masking.
4. For each thing it asks about, click Cover or Leave it.
5. Export, drag or copy the video. The covers are in it.
Look before you post. An ordinary password in plain text can be missed.
- **Keys and passwords**: OpenCam reads the text in your screen recordings on this Mac and covers API keys, tokens and codes with a solid box, before you share anything. What it isn't sure of, it asks about. Open the take, click Items, then Masking. Cover or Leave it for what it asks, Show it for a cover you don't want, Size to make one bigger. Check again reads the whole recording again. An ordinary password in plain text can be missed, so look before you post. Your recording is never changed, so don't share the raw files or separate tracks. Turn it off in Settings with Cover keys and passwords.

#### Notes

Write on the picture for whoever edits the video later. A note is never in the exported picture, but every export comes with a list of them.

- **Live overlays, step by step**: 1. With Claude selected, open AI Overlays in the Cutting room. Under Live with Claude, describe what to add and when. No notes are needed.
2. Check the take name. Anthropic receives your instructions and material Claude reads. Start live edit enables background jobs if off. Direct editing must be enabled separately in AI settings.
3. Click Start live edit and keep this take and version open. Watch Claude’s updates and the new layers under the timeline. You can move or delete them.
4. Use Stop to halt the job. Undo reverses the latest editor action, one at a time. After Stop or completion, type a revision and click Send change. Answer questions here or open Jobs for approvals.
- **Suggest Notes, step by step**: 1. Click AI Overlays in the editor header. Choose AI Review. Choose Whole video or Near playhead for up to five seconds of kept speech on either side. Click a quick prompt or type at the bottom.
2. Click Suggest Notes. Your connected AI reads the transcript of the parts you kept.
3. As ideas for logos, graphics, headlines and B-roll appear, click a timestamp to jump to that moment.
4. Choose Revise notes from New suggestions. Check numbers to limit changes, or leave them unchecked to discuss all. Send a change, then use Approve or Reject on the right of each idea. Approve All includes eligible drafts. Revised notes need approval again.
5. Click Make Approved Overlays to review only the suggestions you approved. Choose a skill and check the model before Start. Copy for T3 puts the brief on your clipboard without starting a job.
- **Add a note, step by step**: 1. Open the take and go to where the note should show.
2. Press W, or double-click the picture.
3. Type what should go there, then press Enter.
4. Drag it to move it. Drag a dot to make it smaller or larger, and scroll in it if the words don't fit.
5. Under it, click a tag like Photo, and where it goes, like Full screen.
6. To add another at the same time, press W or click Note again. You can also right-click the picture or a note bar and choose Add Another Note Here.
7. Move to where one should stop, select its box or bar and click End here.
A note is never in the exported picture.
- **Note** (`W`): Double-click the picture, press W, or click Note. Type what should go there, like “photo of my dog”, then press Enter. The box grows with your words, up to about half the picture, and then they scroll. Option or Shift Enter starts a new line. Esc drops it. It shows from where you are. Drag it to move it, also while you type: by its edge, or the small grip at its top. Drag its dots to make it any size, as small as you like, and scroll in it to read the rest. Right-click a note or its bar and choose Add Another Note Here to start a separate note. Click away to deselect. Double-click a box or bar to change only its words.
- **End a note** (`Delete`): A note lasts until the take ends, or until you end it. Play or move to where it should stop, click the note, and click End here in the strip under it. Or click the X on a note, or select it and press Delete. It stops at the playhead and stays on its bar under the timeline. Right after it starts, the X removes it instead. Right-click a note and choose End Here to stop it at the playhead without ever removing it.
- **Tag a note**: Tell whoever edits what to put there. Click a tag under the note while you type or after, or right-click it and pick one. Photo, Screenshot, Logo, Graphic, Headline, Text, B-roll, Sound, Zoom or Transition, or tags you made in Notes Settings. Hover a tag to see what it means. None is just a note: it still comes with the export, and whoever edits decides.
- **Transition**: Opens your film with an effect over the whole picture, whatever its shape. Write a note where it should start, pick the Transition tag, then a style: Bar door, Fade, Blur or Push in. End the note where the film should be fully open. Click Use now, or let Make Overlays do it with the rest. OpenCam draws it, so it is as long as your note, to the frame. After that it is a layer: drag its ends, change its style or delete it.
- **Where a note goes**: Tell whoever edits where the picture should be on the screen. Click Full screen, Beside me or On me in the strip under the note, or right-click it and open Where It Goes. You decide, which is the start, leaves it to them. It is separate from the tag, so a Photo can be full screen or small on you. Hover one to see what it means.
- **Link a note**: A link is the web address of the article or photo to show. Click Link in the strip under the note, or right-click it and choose Add Link. Paste the address and press Enter. Esc leaves it as it was. Empty takes it off. Right-click and Remove Link does too. A small link mark shows on a note that has one.
- **Shortest note**: In Notes Settings, 2 seconds to start. A note shorter than this shows for this long in exports, so there is time to read it, but never past the end of the video. Your note is not changed, and its bar on the Notes row shows a dashed end for how far it reaches. 0 turns it off.
- **Duplicate a note**: Right-click a note, on the picture or on its bar, and choose Duplicate. The copy starts at the playhead, a little to the side, with the same words, tag, size and length. Cmd Z takes it back.
- **Delete a note**: Right-click it, on the picture or on its bar, and choose Delete Note.
- **Clear screen**: Shows when two or more notes are on. It ends all of them at the playhead, in one step.
- **Notes for the whole video**: Right-click Note and choose Notes for the Whole Video. Write how the whole video should be edited, such as the style, captions and music. It is the first thing whoever edits next reads, and it is never in the picture. A video you have not written in shows your template. Click Template to read or change it, for all your new videos. The first change you make to a video becomes its own copy, and changing the template never changes a video that has its own. Start over from template goes back, and Cmd Z takes that back.
- **Notes settings**: Right-click Note and choose Notes Settings. Rename each tag and say what it means, add tags, delete them, change their order, or reset to the standard ones. Notes keep their tag when you rename it, and a deleted tag keeps its last name on the notes that have it. The shortest note is here, and so is your template for notes about the whole video.

#### Color

Change how the picture looks. Only the picture changes, in the editor and in every export. Your recording never does, and Cmd Z takes any change back.

- **Color**: Opens Color at the right. Pick a palette and you are done. Everything else is under Advanced.
- **Palettes**: Each tile is your own picture with that palette on, and its five colors under it. Click one to use it. Click None to take it off.
- **Your palettes**: Palettes you saved, imported or made from a photo. They are kept on this Mac for every take.
- **Palette from a photo**: Drop a photo here, paste one with right-click and Paste a Photo, or click to choose one. Your picture gets that photo's colors, and they are kept as a palette. The photo stays on this Mac.
- **Strength**: How much of the palette shows. Double-click to put it back to full.
- **Fix light and color**: Looks at the picture on screen and sets exposure, contrast and color so it looks right. You can change it after.
- **Match camera 2**: With two cameras, gives camera 2 the look camera 1 has where the playhead is, so cutting between them doesn't jump.
- **Color for a camera**: With two cameras, each has its own color. It follows the camera at the playhead, and you can click the other one.
- **See it without color** (`\`): Hold the backslash key to see the picture without color. Let go and it comes back. Nothing is changed or saved.
- **Advanced color**: Sliders for light and color, LUT files, and color for only a part of the take. Closed until you open it, and it stays as you leave it.
- **Color sliders**: Exposure, Contrast, Highlights, Shadows, Warmth, Tint and Saturation, from minus 100 to 100. Highlights below 0 dims a bright lamp or window. The picture changes as you drag, also while it plays. Double-click one to put it back to 0. One drag is one undo.
- **Whole take or this part**: Select a part on the timeline, then pick This part to give only it its own color. Pick Whole take to go back to the take's color.
- **Own color**: This part has a color of its own, in place of the take's. It follows the part if you move or copy it. Use the take's color takes it off.
- **Import LUT**: Brings in a .cube file, for example from a colorist. It is kept as one of your palettes and used right away.
- **Export LUT**: Saves the color as a .cube file, to use in another editor.
- **Save palette**: Gives the color you made a name, and puts it with your palettes for every take.
- **Reset color**: Takes the palette and the sliders off, for what the panel is for now.

#### Sound

Change how your voice sounds. Only the sound changes, in the editor and in every export. Your recording never does, and Cmd Z takes any change back.

- **Sound**: Opens Sound at the right. Pick a sound and your voice changes, in the editor and in every export. Your recording never changes.
- **Clear voice**: The switch at the top of the Sound tab. Takes the noise out from under your words, not only between them. It turns Remove noise on, and turning Remove noise off turns it off too. The first time takes a moment, and Updating shows until it is done. It is an add-on: without it, the switch stays and offers to add it, and an export asks first. Your recording never changes, and nothing leaves this Mac.
- **Clear voice on new takes**: In Settings, Sound. Every new take and import starts with Clear voice on. Off at first. Takes you already have are not changed, and you can turn it off on any take.
- **Make a sound from my takes**: In Settings, Sound. Measures up to three of your newest takes recorded with the mic you chose, each with 30 seconds of talking or more, and saves how they sound as a preset with the mic's name. Your takes are only read. Pick the preset under New takes sound like, or in the Sound tab.
- **Sounds**: None, Bright and even, Lean and Warm come with the app, and each tile shows the shape of its sound. Click one to use it. Click None to take it off. Choosing a sound turns Remove noise on, and turning Remove noise off turns the sound off too.
- **Your presets**: Sounds you made, as presets. They are kept on this Mac for every take. Right-click one to rename it or delete it. Delete puts it in the Trash, takes that use it keep their sound, and an Undo link stays until you close the tab. Rename the preset the open take uses and the take follows.
- **From a recording**: Drop a recording of a voice you like here, or click to choose one. It needs 30 seconds of clear talking, from one voice. Only the first 20 minutes are read. Your voice gets that voice's sound, and it is kept as one of your presets. The recording is not kept.
- **Sound strength**: How much of the sound shows. Double-click to put it back to full.
- **Hear it without the sound** (`\`): Hold the backslash key to hear your voice without the sound, while Sound is open. Let go and it comes back. Nothing is changed or saved.
- **Advanced sound**: Rumble, Body, Box, Clarity, Presence and Air, each from minus 6 to 6 dB. Evenness and Loudness. Save as preset, Reset, and Use for new takes. Closed until you open it, and it stays as you leave it.
- **Loudness**: How loud your voice ends up. Minus 14 is what most sites play at. The loudest moments always stay under minus 1 dB. Double-click to put it back.
- **Save as preset**: Gives the sound you made a name, and puts it with your presets for every take.
- **Use for new takes**: Every new recording and every import starts with this sound, as its own copy. You can also pick it in Settings, Sound. Takes you already have are not changed, and a take with no voice gets none. Stop using for new takes ends it. Deleting that preset ends it too, and renaming it does not.
- **Reset sound**: Takes the changes you made off, back to the sound as you picked it.
- **Hear changes at once**: Move a slider, click a sound, Reset or undo while the take plays and you hear the change right away, even on the first pick from None. The next 10 seconds from the playhead are made exactly within a moment, and more as it plays. Updating, with a small spinner, shows while the whole voice is made, which takes over at the next pause or jump. Exports wait for it.

#### Frame expansion

Widen your take with a bigger scene made by AI. Only the area around your frame is made new, and your recording is never changed.

- **Frame expansion**: Pick Frame: expanded in the Frame menu to open Expansion at the right. Pick a moment where you sit still with your arms in, and click Expand the Frame. One still frame of your camera, with your blurs on it, and the words for it go to KIE, and in about a minute your take is widened into a bigger scene. It costs about 25 cents, up to 50 if a picture has to be made again. Your position and size in the shot set the scale. The room picture guides the style. The laptop can be closed, cropped or left out. If only the mic tip shows, the rest can stay out of shot. Other version shows the second result for free. Try again generates a new pair at the usual cost. Under Options, describe the room or pick Small, Medium or Large. In Settings, AI, Frame expansion, pick GPT Image 2.6 or Nano Banana 3, edit the prompt or choose Reset to default. Your own prompt replaces all built-in instructions. Vertical takes stay vertical. The scene extends above and below your camera. Small shows the full width, Medium crops to 4:3 and Large to a square. Click a saved expansion under Settings to reuse it for free if it fits. A different framing or orientation requires a new expansion at the usual cost. Check the tooltip first. The color applies to the whole picture. Remove expansion or choose another Frame to take it off. Right-click to rename it or move it to the Trash. Give feedback saves your comments and pictures on this Mac. Nothing is sent. Add your KIE key in Settings, AI, Connections.

#### Jobs

Follow AI work, see which tools and skills it used, and rate the result.

- **Let Claude work in the background**: In Settings, AI, Overlays. It's off until you turn it on, and needs Claude Code on this Mac. A job can read the takes you give it, search your footage by title, tags and what was said, and save only in its own folder. It can't change a recording, post, or send for you. What it reads and finds goes to Anthropic.
- **Feedback, step by step**: 1. Click Feedback above How to. Choose Improvement, Bug or Idea.
2. Describe one change without private details. Click Queue feedback or press Command Return. Only the note, type, date, ID and version are queued on this Mac.
3. With the nightly service enabled, notes go to Linear for review and possible automatic fixes. Click Refresh to see the latest status. What's New shows the version when a fix ships.
- **Jobs**: Open a video to see its jobs. Expand a new Clean up run to see its parts. Click a job to read its log on the right. Open Related jobs to compare runs. Search for ChatGPT or Claude, even through the AI gateway. Choose a process and a state. Use Filters to narrow the list by type, tool, skill, take, latest rating or training stage. Choose Tools and skills summary in Filters to count matching jobs by tool, skill and location. Search includes tool locations and feedback. The switch for background work only controls Claude jobs.
- **Leave feedback**: Open any job, choose Good or Bad, add an optional note and click Save. Each rating starts in Needs training. Use its menu to move it to Current or Past, or show its file in Finder. These labels organize your examples. Saving never runs a model or requests changes.
- **Answer a question**: A job that says Needs you has a question. Answer right in its row: choose a file, pick an answer, or type one. Other jobs go on meanwhile.
- **A job's page**: Click a job, then Full job. Open Related jobs to read other logs together. Play every version, read what Claude did step by step, and click a step to see what went in and what came out. The summary lists tools and skills with their locations when known. Reported means the agent supplied that information. Feature jobs show the result and any reported cost.
- **Change what a job made**: Say what to change at the bottom of its page, and Claude makes a new version. The old one stays. Overlays are changed on your take itself. If Claude can't start, it says why there. Your words are kept as a lesson for that skill, so you don't say them twice.
- **Stop a job**: For background jobs, click the red button. Feature jobs are controlled where you started them, and a Rough take can be stopped here too. Only that job stops, and what it made is kept. Continue goes on where it was. Quitting OpenCam stops jobs too.
- **What a job costs**: Claude's part is measured. With a plan you don't pay it. Paid tools are listed as the skill reported them, and a job asks you before they go over $5.

### AI

#### Cut with AI

It reads your transcript and cuts what you don't need. Cmd Z brings it all back, and your recording is never changed. Make a transcript first.

- **Clean up**: At the top of Items. One click cuts what was found and what is missing: repeats, slips, fillers and long pauses, in that order. The gear next to it has a switch for each. Then look through Already cut and click Undo on anything you want back.
- **Tell it what to cut**: The gear next to Clean up. Write it in your own words, like “cut everything about my dog” or “keep only the part about sleep”, then click Cut this, or the big Clean up. It cuts only that, and the switches are not used. Leave it empty for a normal clean up.
- **Clean up kinds**: In the gear next to Clean up. Repeats, Slips, Fillers and Pauses each have a switch, and the arrow shows the settings that kind already has under its own gear. They are the same settings. All on is a normal clean up. A kind that is off is named under the Clean up button, like Pauses off. It never cuts over what you cut by hand or said Don't cut to, and one Cmd Z takes all of it back. AI settings at the bottom opens who reads your transcript.
- **Cut fillers**: Under Fillers. Ums, stammers, restarts and words like "you know" are found, but only where they mean nothing. It also listens for ums the transcript left out. Click Cut on one, or Cut all.
- **How tight**: The gear under Fillers. Light finds only what anyone would. Normal adds filler words. Tight adds small ones, like a So that opens a sentence. Click Check again after you change it.
- **Keep breaths**: On, the pause after a filler stays, which sounds natural. Off, it's cut too.

#### Set up AI

All of this is optional. Use the AI you already have, or a free one on your Mac.

- **AI settings**: Click Settings at the bottom left, then AI. The list on the left has Connections, About you, By itself, a page for each feature, and Learning. Every gear next to an AI feature opens its own page.
- **Show the run log**: In Settings, AI, Clean up, and under the result of a clean up. Shows a file on this Mac that lists what each run cut, which model read your words, and how long it took. It never leaves this Mac.
- **Connect an AI**: In Settings, AI, Connections, choose a default plan and set the Claude and ChatGPT models. Apply the plan and model to all text features to clear individual choices. Automatic plan fallback retries a usage limit once with the other connected plan through the same connection. Turn it off to keep requests on one plan. Claude and ChatGPT are best. They use the plan you already pay for, through Claude Code or Codex on your Mac, with no key, or Claude with your own API key, which Anthropic charges. They get the words of your transcript and script, but not your video or sound. Ollama is free and nothing leaves this Mac, but it misses more. The KIE key, for frame expansion, goes here too. Each one says whether it is connected. Default AI is what every feature uses unless its own page picks another. With nothing connected, Apple's AI is used for what it can do.
- **Use your own AI gateway**: In Settings, AI, at the bottom of Connections. Off until you turn it on, and most people don't need it. A gateway is one address that you run for all your own apps: it asks Claude and ChatGPT for them and keeps a log. Turn it on, add its address and the key it made for OpenCam, and Clean up, fillers and repeats, scripts and footage descriptions go through it instead of Claude Code and Codex. It gets what the AI gets: words, and for a clip in your footage four still pictures, with keys and passwords covered. If it doesn't answer, they stop and say so, and nothing goes another way by itself. Overlays, jobs and answers on Home still use Claude Code. docs/AI.md on GitHub says what a gateway has to answer.
- **Pick the AI for a feature**: At the top of each feature's page in Settings, AI: Clean up, Fillers and repeats, and Scripts. Uses lists Default and each supported AI with its connection status, and Model picks which of its models this feature uses. Choose Default to follow the plan model again. If the one you picked isn't connected, the page says what is used instead. An Ollama you picked that isn't open is never swapped for one that sends your words. Under Clean up, the question mark opens Clean up's page.
- **Find repeats by themselves**: In Settings, AI, Clean up. On, repeats and slips are looked for as soon as a take has a transcript, and listed in Items. Nothing is cut. With Claude or ChatGPT, the text of your transcript and script is then sent by itself to the AI you picked, never your video or sound. It starts only after you pick that AI, as the default or on a page, or use Clean up with it once. Pauses and fillers are always found on this Mac.
- **Tell the AI about you**: In Settings, AI, About you. Write your habits, what to never cut and words the transcript gets wrong. It is sent with every AI action to the AI you picked, along with your transcript. Apple's AI doesn't use it.
- **Edit the AI's instructions**: On the page of the feature they belong to, in Settings, AI: Clean up and Cut what I ask on Clean up, Repeats and Fillers on Fillers and repeats. Click Edit to read and change them. Your change is used the next time it runs, and an edited mark shows. Reset to default puts the app's own back. Only the instructions change. How the AI answers stays fixed, so an edit can't break it. The Clean up log says which were used, not what they say.
- **AI that runs by itself**: In Settings, AI, By itself. A list of every AI step that runs without a click, each with its switch: writing down what is said in your footage, describing it, and finding repeats in your takes. Everything else starts only when you ask.
- **AI for your footage**: In Settings, AI, Footage. Whisper writes down what is said in every new clip, on this Mac. Then Claude writes its title, its description and its sections, from the words and four still pictures, never the video. OpenCam first covers the keys and passwords it finds in those pictures, on this Mac. If it can't check them, only the words are sent. It can miss one, and a password you say out loud is in the words. Read and change what Claude is told, pick which Claude, or turn either step off. It is followed also while OpenCam is closed. A change is for new clips. Right-click a clip and choose Describe Again with Claude to use it on one you have. Reset to default brings back the first instructions. It needs Footage.
- **Learn from my edits**: In Settings, AI, Learning, on until you turn it off. Your decisions are kept on this Mac: what the AI cut that you kept or put back, what you cut yourself, which try you chose, and words you add to Words to get right. Once an action has 20 of them, a few are sent to the AI you picked, with the words they are about, along with your transcript. Only words, never video or sound. Off, nothing is saved or sent. Show opens the file, in your training data, and Clear moves it to the Trash after you confirm.
- **Learn from my scripts**: In Settings, AI, Learning, on until you turn it off. Your Good and Bad ratings, with why, and the scripts you trained on go to the writer with each new script. Off, neither is sent, and every run is still kept in your training data on this Mac.
- **Training data**: In Settings, AI, Learning, under Training data. One folder on this Mac holds everything the AI features learn from you, a folder for each: the scripts it wrote with how you rated them, what you decided about Clean up, room feedback and your ratings from Jobs. A README in it says what every file is. Show in Finder opens it. Export... copies the whole folder to a place you pick, with the script runs as one .jsonl file. Clear... moves it all to the Trash after you confirm, and the app carries on with none of it. It is never sent anywhere by the app.
- **Pick who listens**: For transcripts. Bark is best for cutting ums. Apple's is built into macOS 26, and leaves most of them out. With both, nothing you say leaves this Mac.
- **Connect Claude**: In Settings, AI, Overlays, click Connect beside Claude Code or the Claude app. Then start a new Claude Code session, or quit the Claude app and open it again. Disconnect takes it out.
- **Ask Claude**: Make a transcript of your take first. Then ask Claude something like “read my newest take in OpenCam and cut the fillers”. The transcript goes to Claude. Your video and sound don't.
- **Check what Claude suggests**: It shows up by itself in Items, with a dashed edge and a reason. Nothing is cut until you click Cut. If OpenCam is closed, the suggestions wait until you open it.
- **Let agents edit directly**: In Settings, AI, Overlays. On, Claude can cut, and add layers such as captions and zooms, by itself when you ask. All of it is in Items, and Undo takes it back. Off, it can only suggest.
- **Let agents start recordings**: In Settings, AI, Overlays. It's off until you turn it on. On, you can ask Claude to record while OpenCam is open. The window comes to the front and counts 3, 2, 1, and Esc cancels. Claude can also pause and stop.
- **Ask Claude to import**: Ask Claude to import a video and say where the file is. It's copied into a project, and the original stays. Claude can also attach a camera file to a take. You check it before anything changes, unless agents may edit directly and every part matched.
- **Cuts by Claude**: What Claude cut by itself says Claude, and why. Click Don't cut to keep one, or Undo Claude's cuts to keep all of them.
- **Overlays**: Click AI Overlays in the editor header to open or close the panel. Choose Manual for captions and notes. Use Suggest Notes for ideas from your transcript, then Make Approved Overlays for the ones you approve. For your own notes, press W on the picture and choose Make Overlays in Manual. Review the notes, timing and plan before you click Start. Exact Message shows what will be sent. ChatGPT can make timed conversation graphics, reaction GIFs, captions and zooms. Choose Claude for custom scripts. A selected skill shares its instructions with that plan. If your plan is unavailable, open AI settings from Overlays and check the connection. Follow progress in Jobs. Move, change or take back the resulting layers in the editor. Unfulfilled notes stay on the take. Undo or Take back all restores notes. Making overlays does not export a finished video.
- **Copy finished video for Claude**: Under Export. For when you want to work with Claude yourself, outside OpenCam. It saves your finished video in a new folder in the exports folder, with your notes, what is said and a picture at each note, and copies a message to paste into Claude. It isn't in Jobs. What Claude makes shows as Overlays in the take's Exports. It uses the folder it made before if you haven't changed the take.
- **Sounds from the internet**: Write a note where you want the sound, like: Shia LaBeouf saying "just do it". Or paste a link to a video or a sound. Then Make Overlays. OpenCam finds the real one, keeps only those words, and lays it on your take as a sound you can move, trim or make quieter. Sounds out of videos need yt-dlp: brew install yt-dlp.
- **Anything from the internet**: A job can open any public web page, and download pictures, videos and sounds for your video. Say what you want in a note, or paste a link. It can only download. It can't upload, post, send a form or sign in, so a page behind a login can't be had. OpenCam does the downloading, without your cookies, and the job's steps show where things came from. Check that you may use what it finds.
- **Overlay instructions**: In Settings, AI, Overlays. A file of how you want overlays made, for example short captions and nothing over your face. Claude reads it before every round. The app makes it once and never writes over it.
- **Overlay lessons**: In Settings, AI, Overlays. Every note you give Claude on an overlays result, one dated line each, newest first. Claude adds them and reads them first, so you never say the same thing twice. It is in your Training data.
- **Copy raw files for Claude**: For when you want Claude to edit from the original files. It copies a message that says where the take, the raw files, your cuts and the transcript are. If there's no up to date raw package, it makes one first.

### Content

#### Ideas, skills and styles

Your ideas, what Claude knows how to do, and looks you liked, read from folders you pick in Settings, Content. Each one shows up once its folder is picked.

- **The studio folder**: One folder for your ideas, skills, styles and the logs of every job. OpenCam makes it: you only pick the place, when you first open the app or in Settings, Content. If you pick a folder that has these stages already, it is used as it is, and only what is missing is added. Nothing in it is ever replaced.
- **How the studio is laid out**: It follows ICM, the Interpretable Context Methodology by Jake Van Clief and David McDermott: folders with numbers are the steps, and a short CONTEXT.md in each says what to read, what to do and what to leave there. So Claude, or any AI you open the folder with, knows where it is. In ICM each step hands on files. Here the whole idea moves to the next folder.
- **Logs of every job**: When a job ends, the studio logs folder gets a page with the process, tools, skills, locations, steps, files and any known cost. Ratings stay in Training. Passwords and keys that can be recognized are taken out. The page is written again if the job goes on.
- **Home**: Your camera is on while Home is open, with your mic level at the picture's bottom right. The power button turns it off, and it stays off until you turn it on. Under the picture are the last one or two takes you edited: click Open to go on. With none edited, they are the newest. The row above has your camera, Mic and Add screen on the left, and Record now, Enter studio and Open a room on the right. Record now starts the take right there: the picture grows and the recording buttons come under it. Open in Studio shows the whole Studio page, and the take goes on. After you cancel, you are back on Home with Put it back. Enter studio goes to the Studio and records nothing yet. Open a room makes a room and its link, and nothing is recorded until you start. Rest the mouse on a button to see what it does. Hover over the picture for Picture and the frame. Ask Claude in the box at the bottom. The panel on the right shows work, new clips and ideas, and All opens the whole list.
- **Ask a question on Home**: Type a question in the box, like What have I not used yet? or Find every clip where I talk about coffee. Claude looks in your takes, your footage and your ideas, and answers right there. It can only look. Click a clip it found to open it at that moment. Make it a job gives it more time. It needs Claude Code and works with background work off. Jobs keeps the time, outcome and tools used. The question and answer disappear when closed.
- **Attach a take, clip or file**: Click Attach under the box: your latest take, other recent takes, new clips, or a file. Or drag one onto the box. A job with a take goes in that take's project. It can edit that take, and what it makes goes in the take's exports.
- **Start a job from Home**: Type what Claude should make, and press Return. Pick a skill, or let Claude pick. Use it on a skill, Use this style, and Start an edit on an idea start one too. If jobs are off, it says so, with a button to Settings.
- **Ideas**: Every idea is a file of yours. Write the thought and the script right here, and it saves itself a moment after you stop. If something else changed the file meanwhile, you pick whose words stay. If its folder is on a disk that was unplugged, your words wait here until it's back.
- **Write down an idea**: Click New idea and give it a title. It becomes a Markdown file in your folder for new ideas.
- **Edit or delete an idea**: Click the three dots on an idea, on Home or in Ideas, or right-click it. Edit opens it with the cursor in its title. Move to puts it in another stage. Delete moves its file, or its whole folder, to the Trash, and Put it back undoes that. A new title is written in the file. The folder keeps its name, because your clips point at it.
- **Script from an idea**: Write a script opens Generate Script with the idea in it. The one you use goes into the idea.
- **Record an idea**: Record it puts the idea's script beside the camera. The take you record is linked to the idea.
- **Rough take**: Talk an idea through in one take, without a script. Then click Rough take, in the bar after you stop or in the take's menu. A take in no project first gets one of its own, and takes you record from its cards go there. OpenCam finds the takes worth recording in it and writes a script for each, in your own words: one long one with the whole story, and a few short ones. If there is no long one or no short one in it, it says so. Jobs shows how far it is, and Stop there ends it with nothing saved. If you start recording meanwhile, it waits and goes on after. Your rough take is never changed. Only the words you said go to the AI you picked for Scripts, never your video, sound or file names.
- **Lens**: How a rough take was read: Business, Educational, Point of view, or a type or audience from your content library. OpenCam picks the one that fits, and the cards say which. Pick another above the cards to look again. You get a new set, and the old one stays.
- **Takes to record**: Click To record in Ideas. Each card is a take that was found in a rough take, with its title, its first line, how long it is, how the rough take was read, and whether you recorded it. The long one comes first. Click a card for its script. Record it puts the script beside the camera, and the new take says that it came from a rough take. A card is an idea like the others, so it is a file of yours too. Only you delete one, and Put it back undoes that.
- **Hear the original**: In a card, click a part of the script. The rough take plays where you said it, and stops where that part ends. Click it again to stop it sooner. A part with no play mark was not said, such as a note in brackets.
- **Older versions of a script**: When an idea's script changes, the one before is kept. Older versions, beside the word Script, lists them by date. Pick one to bring it back. The one that was there is kept too, so nothing is lost.
- **Links and pictures for a take**: In a card, under Show on screen. Add a link or a picture you want at hand for this take, or drop it there. A picture stays where it is on your Mac. Right-click one to take it off.
- **Ideas folders**: One folder for each stage: new ideas, in progress and published. Moving an idea to another stage moves its file.
- **Skills folder**: The folder with your Claude skills, each a folder with a SKILL.md in it. Skills shows what each one does and the lessons in it. Edit opens its file.
- **Styles folder**: The folder with styles taken from videos you liked. Each one is a folder with a STYLE.md in it.
- **Ideas through Claude**: Claude can read your ideas and add one when it's connected. Changing or moving one needs Let agents edit directly. It can never delete one.

### Saving

#### Takes

- **What a take is**: One recording, with its edits. The video file is never changed, so you can always go back.
- **Organize takes, step by step**: 1. In the Cutting room or All footage, hover over an original take. Click the pin to keep it above the dates in Newest first. Click again to unpin. The folder moves it to a project.
2. Click corner circles to select, then click more takes. Click again to deselect. Add to project moves the selection. Group creates a project. Trash asks before moving anything.
3. Choose Stack and type a shared title for alternate recordings. Open each separately. Select them and choose Mark, Remove from stack to undo. Original titles, edits and versions stay with each recording.
4. Drag one take onto another to name a new project for both. Or drop on a folder at the top. Drop on Trash to review the names before confirming. Press Esc to cancel a drag.
- **Review takes, step by step**: 1. In the Cutting room or All footage, use Newest first to browse by day. Compare times, cuts and a line from saved meeting notes or speech. No new transcription or AI request runs.
2. Rest on a picture to play the source silently. Move across it to skim. Leave to stop. Protected or unverified linked takes hide the source preview. Changing filters clears the selection.
3. Open the status to choose Editing or No edit planned. Automatic status follows your edits and exports. Click thumbs up for Pick or thumbs down for Pass. Click again to clear. Pass keeps the recording.
4. Click the circles to select or deselect takes. Use Mark for the group or type in Tag takes and press Return. Remove a tag in the status menu.
5. Choose Editing and Resume edit to reopen the saved cut. For a separate recording, choose New shoot and record in Studio. Continue recording adds to the old take.
- **Open a take**: Takes are in the Cutting room, on the left. Click one to play and edit it. Each one shows its length and size, and which version of the finished video it is at, like v2. The arrow keys move between them, and Return opens one. The arrow at the top left goes back.
- **Track posted videos**: Current shows all unposted takes. Automatic status shows Recorded until you edit, Editing with saved edit history and Edited with a finished video. Your manual choice lasts until you choose Automatic status. When you have posted a take, right-click it in the Cutting room or All footage and choose Mark as Posted (Done), or click Mark Take as Posted in Finished videos. The take and its exports move to Done across the three rooms. Choose All stages to see everything, or Move Back to Current to reopen a take.
- **Rename a take**: Click its name at the top, or double-click its name in the Cutting room. Return saves it.
- **Take menu**: Right-click a take, or click its three dots. Show it in Finder, see its exports, save the finished video to a folder, send it to Footage, move it to another project or put it in the Trash. With several takes selected, it does it to all of them.
- **Select several takes** (`Cmd A`): Click a corner circle, then click more takes to select or deselect. Cmd-click also works, or Shift-click to select everything in between. Cmd A selects all of them, and Esc none. Then delete them together.
- **Delete what you just recorded**: Recorded something by accident? In a room, click Delete on the line that says it is saved, or next to Take 1, saved under the recording bar (or right-click the bar). On your own, Delete is beside Open it, or Trash in the bar above the editor. Those move it to the Mac's Trash at once, and Put it back gets it out. The trash can at the bottom left asks beside the card. Click Cancel to keep the take or Move to Trash to confirm. A finished copy in another folder stays. While somebody's part of the take is still coming in, OpenCam says so and keeps it.
- **Delete the take you are editing**: Click the trash can beside its name, at the top of the editor. Or right-click the name, or use the Take menu. The whole recording goes to the Trash, with its parts and exports. You're asked first, and you can put it back. To delete only a piece, click it on the timeline and press Delete.
- **Trash a take** (`Delete`): Click the trash can on it in the Cutting room, right-click an original take in All footage and choose Delete, or select takes and press Delete. You're asked first. The take, its parts, exports and edits go to the Mac's Trash, and the space is free once you empty it. You can put it back. Copies on another drive stay. So do copies in Footage, unless you pick Delete Everywhere.
- **Delete everywhere**: If Footage has copies of what you delete, you can pick Only from OpenCam, or Delete Everywhere. Everywhere also moves Footage's copies to the Trash, on its drive or this Mac. You see what goes, and Put it back brings back both. Nothing on a camera's card is touched.
- **Exports**: In a take's menu, when it has some. Everything exported from the take, newest first: videos, raw packages, folders for Claude, and finished edits Claude made, like a reel. Click one to play it. Copy Caption, right under it, copies its caption for posting. Show in Finder opens the folder. They move and go to the Trash with the take.
- **Save To**: In a take's menu. Saves the finished video, with your cuts, into one of your go-to folders in one click. Other Folder... picks any folder, and it joins the list, last used first. The recording itself is always saved on its own. This makes the finished video.
- **Takes in Footage**: If you have Footage, it lists your takes where they are, so you can search them with your other clips. Nothing is copied. Footage writes down the words on this Mac, then sends them and four pictures to Claude for a summary, with the keys and passwords it finds in the pictures covered. Turn List takes in Footage off in Settings to stop that. Copy every take to Footage, also there, keeps a second copy.

#### Projects

- **What a project is**: A folder for takes that belong together. In Finder its name ends in .ftc. It has your recordings in media and your exports in exports.
- **Projects**: Only live rooms appear as destinations. A screen capture suggests Screen recordings if you have no project. Stream stays empty until you file a take there. Your projects are folders across the top of the Cutting room, with how many takes each has. Click one to see its takes, or All Takes for every take. Name the next take in the bar above the camera. The folder pill says Project until you choose one, then shows the chosen project. New takes are saved there, or in Unsorted if none is picked. Right-click a folder to rename it or delete it.
- **Project menu**: Click the three dots at the top of the Cutting room. Show it in Finder, save or move all its takes, or move the project to the Trash.
- **Move to a project**: Drag a take onto a project folder at the top of the Cutting room. To move several, select them with Cmd-click and drag one of them. Or right-click and choose Move to Project. Its parts, edits and exports go with it. Click Move back to undo it. Right after you stop, the Project menu in the bar does the same for the new take, and can make a new project from it.
- **Unsorted**: Where takes go when no project is picked. In Finder, it's the folder called Inbox.ftc.
- **The exports folder**: Finished videos and raw packages go here, inside each project. A new export never replaces an older one.

#### Library

Everything you filmed, in one place. Most of it comes from Footage, the free part of OpenCam that copies and describes what is on your camera's card. Settings, AI, Footage has a link to get it. Without Footage, the Library has your own takes and finished videos.

- **The Library** (`Cmd L`): Every clip you have, with its section, its length and how many videos it is in. Click one to play it. Click All footage on the left, or choose Library in the File menu.
- **Search your footage**: Type words from a title, a tag, or anything said in a clip. A clip where the words were said opens at that moment.
- **Filter your footage**: Choose a Label, Location, Camera or Status from the row of menus. Sort changes the order. Click All to clear the filters. In the Cutting room’s Footage panel, click a section to see only those clips.
- **Export selected footage**: Click the checkmarks on clips, or Cmd-click them, then click Export beside the room title. Choose a folder. The original videos are copied at their full quality. A continued take gets a folder with every recorded part in order. Existing files are kept.
- **Play a clip** (`Space`): Click a clip to play it. An original take plays its full recording, including any parts you recorded later. Click a line of what was said to jump there, and right-click one to correct it. The left and right arrows go to the next clip. If its drive isn't plugged in, the small preview on this Mac plays.
- **Edit a clip**: On a clip's page, type in the Title and Description boxes. Return saves, and so does clicking somewhere else. Or right-click a clip and choose Edit Title and Description. Status, idea, sections and tags are there too. To change several clips, Cmd-click them and click Change.
- **Describe a clip again**: Right-click a clip and choose Describe Again with Claude, or click the round arrow beside Description. Claude writes the title, the description and the sections again, with your instructions from Settings, AI, Footage. What you typed yourself stays. It gets the clip's words and four still pictures, with keys and passwords covered, never the video.
- **Move or delete a clip**: Right-click a clip and choose Move to, or Delete. You're asked first. A moved clip is copied and checked before the old copy goes to the Trash. A deleted camera clip goes to the Trash from everywhere. Its drives must be plugged in. An original take opens OpenCam's usual Trash question, with Put it back. If you see a filed copy, open the original in the Cutting room to delete it. Select takes and other clips separately to delete them.
- **B-roll room**: Your clips in the B-roll section, and the ones Claude made for you with AI, marked Made by AI. Give a clip that section on its page.
- **Not used yet**: Shows only clips that are in none of your videos. When you lay a clip over a take, that take is added to its Used in, and taken off when the last one goes.
- **Finished videos**: Videos exported from your takes, newest first. Current shows videos from open takes. Done shows videos from takes you marked as posted. Play a video, copy its caption, mark its take as posted, or show it in Finder.
- **Photos**: Photos from your cameras, by day. Click one to see it large. Select some to save the originals to Downloads, or to delete them.
- **Drives and cards**: Storage at the top right shows the connected and total registered storage drives. Hover for each name and connection state. Click Storage to open its settings. Camera cards and loose drives can still be browsed in the Library.
- **Registered storage**: In Settings, Storage, see your external recording destination, Footage library and archive, and drives you registered. Click Register drive to add a drive to the list you monitor. Forget removes its registration. The top-right count only includes these drives.
- **Archives**: An archive is never mixed in with your footage. It has its own line above the clips: click it to see what is in it, and All footage to go back. A drive that isn't plugged in says Not connected and can't be opened, and nothing on it shows, also not in search or in the counts. Plug it in and it can be opened. One that is in a video already says Not connected under In this video.
- **Plug in a camera's card**: OpenCam opens on the Library and says how many new clips there are and what is being copied. While you record, nothing changes: it waits until your take is done. This needs Footage, with its automatic import on.
- **Choose what to keep from a card** (`K`, `D`): If Footage is set to ask, the card's takes show when you plug it in. Keep or delete each one, or press K or D. Nothing happens until you click the button at the bottom, and you're asked before anything is deleted.

#### Import

Filmed something with another camera? Bring it in. It's copied, and the original stays where it is.

- **Import a video**: Click Import beside the All footage title, or in the Cutting room choose Import Video from Import. Pick the files. Or drag them into the window with no take open. Each one becomes a take you can edit like any other.
- **Line up a video you filmed separately**: Your mic was recorded here while another camera filmed you.
1. Record here as usual. The mic is saved in the take.
2. Right-click that take and choose Replace Picture with Camera File.
3. Pick the video from the other camera. It is lined up by sound.
4. Check that the two pictures match, then click Use This Picture.
Your mic, cuts and notes stay. Undo brings the old picture back.
- **Import from Footage**: If you have Footage, choose Import from Footage in the File menu or the Cutting room’s Import menu. Pick clips and click Import. If a drive isn't plugged in, it says which one.
- **Camera records to its own card**: In the camera menu at the top, choose Camera records to its own card. Press record on your camera, then press R here. Film and mark mistakes as usual, then stop both. To see yourself here, click Picture and choose a reference picture.
- **Reference picture**: What the Mac's camera sees while your real camera films. It lets you see yourself, edit before the camera's file is attached, and have something if the camera fails. It's saved small, at 720p or less. Choose Off in the Picture panel to save only sound.
- **Attach the camera file**: Takes filmed that way say Waiting for camera file. Put the card in your Mac, or import the clip. When OpenCam offers to attach it, click Attach, check that the two pictures match, and click Use This Picture.
- **Replace the picture**: Recorded here while another camera filmed you too? Right-click the take, choose Replace Picture with Camera File and pick its video. It's lined up by sound, part by part if you paused. Your cuts stay, and Undo brings the old picture back.
- **Second camera while recording**: Click Add camera between the camera and mic and pick a different device. You can add one angle during a solo take, even while paused. Hover over its preview and click × or right-click Remove Camera 2. Hide preview only keeps it connected. Expand Camera 2 in Picture to show or hide its preview, or click Remove camera. Its recorded section stays in the take. Choose another device on your next take. It films at the same time with no sound, and is added to the take as camera 2. A small live picture of it shows in the corner while you record, and is not recorded. If it fails, your take goes on and what it filmed is kept. It isn't used when your camera records to its own card. Press 1 or 2 in the editor to switch. To show a desk or a whiteboard big while you record, see Desk and whiteboard.
- **Second camera**: Filmed with two cameras? Right-click the take or the Picture row and choose Add Second Camera, then pick the other camera's video. It's lined up by sound and nothing changes yet. Remove Second Camera in the same menu takes it away, and Undo brings it back.
- **Flip the picture**: Is your picture the wrong way around? Right-click the take and choose Flip Picture. In the editor, it's in the Picture menu. Screen shares aren't flipped, and Undo takes it back. A raw package keeps the picture as it was recorded.
- **Fix a stretched picture**: Did another app switch your camera to a different shape in the middle of a take, so faces look too tall from one moment on? Move the playhead there, right-click the picture and choose Fix Stretched Picture. Pick the shape the camera had, Wide (16:9) or 4:3. It sticks to the moment the camera switched if that was close. It fixes that recording from there to its end, and the picture fills the frame. Remove the Fix and Undo take it back. The recording isn't changed.

#### Export

- **Export**: Final video saves your edit. Raw package saves the camera files as you recorded them, for editing software: not cropped to your frame, and with no color. To post a video, choose Video for posting. Both go in the project's exports folder, and their names end with the title you gave the take. For older takes, they're next to the recording.
- **Size of the video**: Click Export, then Size. Same as camera is what you get if you change nothing. 1080p and 4K keep your frame's shape, and the menu shows the exact pixels.
Pick 4K if you shared a screen that is sharper than your camera: the video is drawn again from your recordings, so small text stays sharp. Export says when that helps. If nothing in the take has more detail, a bigger size only makes a bigger file. 4K takes longer to export.
OpenCam remembers what you pick, for every finished video: Save To, Separate Tracks and Copy Finished Video for Claude too. The raw package and the separate tracks stay as they were recorded.
- **Raw package**: One folder with every video and mic recording, the transcript, and your cuts in files that Final Cut Pro, DaVinci Resolve and Premiere Pro open. Those files fill your frame, vertical or horizontal, like the app does. The videos themselves are whole and have no color, so opened on their own they look different from your edit. Zooms and blurs aren't in it. If the take has a frame expansion, it is in a room folder.
- **Separate tracks**: Get the camera, the screen, the mic and the transcript of a take as files of their own.
1. Right-click the take and choose Separate Tracks. In the editor, it's under Export.
2. You see everything the take is made of, with its length and size.
3. Click Save on one, or Save All for all of them in a new folder, and pick where.
Each file is an exact copy of what was recorded, before any cuts. If you added to the take, its pieces are numbered files in a folder. Everyone together is the finished video, with your cuts. If a take has no sound file of its own, you get the sound that is inside the video. Nothing is replaced: a name that is taken gets a number.
- **Most of it left out**: If more than half of what you recorded wouldn't be in an export, you're asked first and shown what's missing.

### More

#### Library backups

A snapshot includes every file in your current recordings folder. Media stored elsewhere needs its own backup.

- **Back up your library, step by step**: 1. Open Settings, Storage. Click Choose beside External disk, Google Drive or Custom. For Drive, pick a synced folder. For R2, use a mounted folder.
2. Click Back up for one folder or Back up all. After each saved recording makes a new full copy automatically. Allow space for each copy.
3. Check Backup log for Verified. This checks local files. Confirm uploads in your sync tool. If a take starts, the copy stops. Retry failed or cancelled copies.
- **Restore your library, step by step**: 1. Find a verified Library folder in OpenCam Backups. Download it fully. Ignore incomplete folders.
2. Copy the whole folder to a new empty location on your Mac. Name the copy OpenCam. Never merge it with existing recordings.
3. In Settings, General, click Choose beside Recordings go in and select that OpenCam folder. Open a project, play an original and check its versions. Choose your previous folder to switch back.

#### Settings

Click Settings at the bottom left, or press Cmd comma. For AI, see Set up AI. For note tags, the template and the shortest note, see the Notes tab or Notes settings under Notes.

- **Where takes go**: The folder your recordings are saved in. Takes you already have stay where they are.
- **When you stop a take**: In General. Open it in the editor shows the take you just recorded. Stay in the Studio is for many takes in a row: the Studio says that the take is saved, with a button to open it.
- **After each take**: Copy every take to a second drive, run your own command, or do nothing.
- **Video codec**: How the video is saved. HEVC is right for nearly everyone: at 4K a minute is about 190 MB, and it looks the same for talking to camera. HEVC, most detail is about 450 MB a minute. ProRes is 2 GB a minute or more.
- **Ask before Record over and Insert**: On, they ask before they start. Off, they start right after the countdown. The Don't ask again box in the question does the same.
- **Undo steps**: How many changes you can take back in each take. They're kept after you quit.
- **Update ready, restart**: Shows up at the top of the window, and in the menu bar, when a newer OpenCam is ready on your Mac. Click it: OpenCam closes and opens again as the new version. Or just quit, and you have it next time. It stays away while you record, export or something else is still running.
- **Scripts**: The folder new scripts go in, and whether recording pauses while you edit one.
- **Menu bar and the screen recording keys**: In General. Show OpenCam in the menu bar keeps it there for quick screen recordings, also when its window is closed. Turned off, closing the window quits OpenCam, but never while you record. The other switch is for the keys that work from any app. At first they are Control Option R to record, Control Option P to pause, Control Option M for a marker, and Control Option F for presenter mode. To use others, click them and press the keys you want. Both switches are on at first.

#### Add-ons

In Settings, Add-ons. Parts of OpenCam you download only if you want them. Nothing is downloaded until you click, and the size shows first.

- **Add-ons when OpenCam first opens**: The first time OpenCam opens on a Mac that never had it, one page shows the add-ons with their sizes. All are off. Click Add on what you want, or Skip. It shows once. After that they are in Settings, Add-ons.
- **Add-ons**: Click Add to download one. It is checked before it is put in place, and works right away, also in a take that is open. Cancel stops it and leaves nothing behind.
- **Remove an add-on**: Takes it off this Mac and frees its space. Your recordings, transcripts and what you set on your takes stay. It can't be removed while it is working.
- **Turn guest calls on or off**: Guest calls are in the app already, so there is no download. Click Add, or click Copy link in the Studio and turn them on there. A call uses your own LiveKit account, which you set up once. Turning them off keeps your call settings, your keys, your rooms and everything you recorded, and the Studio still records you alone. Guests can't come in until you turn them on again. A room's link doesn't end, though: it still opens its waiting page, where your guest sees and hears nothing. To end it, close the room before you turn guest calls off.
- **Export without an add-on**: When a take asks for Clear voice and it isn't added, the export asks first. Add it and the export goes on by itself, or export with plain Remove noise. A take that had its voice made before still has it.

#### What's new

The last few versions. The full list is in the changelog on GitHub.

- **Version 1.160**: Start a meeting in Meetings or Studio, copy its link and invite people you have emailed before.
- **Version 1.159**: Queue product feedback from the sidebar and see which version includes your fix.
- **Version 1.158**: Switch tools in one editor panel, approve AI edits in chat, preview alternate cuts and inspect edit history.
- **Version 1.157**: Switch cameras and screens in Studio, Presenter and the editor. Check each recording, resize two screens or drag a selection past the edge.
- **Version 1.156**: Add a second angle beside the mic, manage it in Picture and create a project when you finish.
- **Version 1.155**: Choose Edit for task-specific skills, approve suggestions in bulk and build conversation graphics with ChatGPT.
- **Version 1.154**: Open AI Overlays beside your cut. Pick when to add something, edit a quick prompt and approve or reject on the right of each idea.
- **Version 1.153**: Pin, group and stack recordings. Preview silently, mark Picks and Pass, and choose which edits to resume. Start live Claude overlays in the editor.
- **Version 1.151**: Choose a plan and model in AI Connections. Start an edit with a skill, refine overlay drafts in conversation and compare saved cuts. The updated guide opens once.
- **Version 1.150**: In Overlays, click Suggest Notes to get ideas from the words you kept. Review each idea as it arrives. Only the ones you approve go into Make Approved Overlays.
- **Version 1.149**: Studio reuses its room. Only occupied rooms and your current room appear under Studio. Discard a take when closing a room or ending a solo session, with a second confirmation and a way back from Trash.
- **Version 1.148**: In Settings, Storage, back up your whole recording library to a disk, Drive or a folder of your choice. Each copy is checked and kept separately.
- **Version 1.147**: Arrange six faces, preview guest screens and edit each shared picture separately.
- **Version 1.146**: End Session asks before saving. Float the controls, present without a screen or add several displays mid-take.
- **Version 1.145**: Meetings brings each saved take together with the files, a transcript by speaker, your notes and an optional AI summary.
- **Version 1.142**: Hide a row of the timeline, or one piece: the captions, banners and names shown live, pictures and graphics. Click the eye by the row's name, or right-click and pick Hide This. It stays on the timeline, faded, and nothing is deleted.
- **Version 1.141**: A recording never ends by accident. In a room one big button records, pauses and continues, and End is small and asks first. Go to any other page, or close the window, and the recording goes on, with the time and a way back always in sight. An unplugged camera or mic no longer ends it. Throwing away, leaving and quitting ask, with Keep Recording first.
- **Version 1.140**: Take a call's words with you: right-click a take, then Copy Transcript or Save Transcript. Each line says who spoke, by name, with the chat at the end.
- **Version 1.139**: The chat floats over everything while people are with you. Drag it anywhere, shrink it to a bubble that counts new messages, or rest the mouse on it to peek. And everybody in the picture can be moved, made a little ball or hidden, you too, also while you record.
- **Version 1.138.1**: With a guest in your room, a recording starts by itself, and a line says so. If nothing is recording while a guest is there, OpenCam says Not recording in orange, with a red Record. The switch is in Settings, Calls.
- **Version 1.138**: Your iPhone films your desk or a whiteboard. Click Picture, then Desk from above or Whiteboard: it fills the picture with your face over it, and the number keys switch while you record. A whiteboard is made straight and easier to read by itself.
- **Version 1.137**: In a room, the panel shows who is in, who waits and who you invited and are still waiting for. Mute and Remove are on each guest's card, and Invite again on each invite. Leave and Close room are at the bottom of the panel, and Active rooms under Studio say how many are in each.
- **Version 1.136**: Presenter mode records nothing until you click Record. The pill says Presenting, the menu bar does too, and the green button is at the far right. In a room it stays on when a recording ends.
- **Version 1.135.2**: Delete what you just recorded. After you stop, click Delete on the saved line or under the recording bar, and Put it back brings it back. The last take card has a trash can too.
- **Version 1.135**: The pill of presenter mode goes where you want it. Drag it anywhere, or right-click it for a corner, and it stays there. It shows your camera too, small and live.
- **Version 1.134**: Split anything. C splits everything at the white line in one go: picture, voice, view, layers, captions, masks and notes. Right-click one of them to split only that. A piece of the voice can be silenced, and a piece of the picture hidden. S still splits, and Show original is now U.
- **Version 1.133.1**: Presenter mode works with no camera connected: your screen and your voice are recorded. And OpenCam's window goes away as soon as you turn it on.
- **Version 1.133**: Keys and passwords are covered in the four pictures of a clip that Claude gets to describe it. OpenCam finds them on this Mac and paints them black before anything is sent. If the pictures can't be checked, only the words are sent. It can miss one, and what you say out loud is not covered.
- **Version 1.132.1**: The short tour now stops at Presenter mode, Add screen, Open a room and the View row. If you saw the tour before, you get only these, once.
- **Version 1.132**: One Studio. Home has Record now, Enter studio and Open a room. The Studio has Record, Presenter mode, Add screen and Open a room, with your active rooms under it at the left. Presenter mode is one button, on or off, with a pen to draw on the screen. The plus adds as many as four screens. The editor's View row changes how a part looks. A short tour shows all of it.
- **Version 1.131**: Keys and passwords in a screen recording are covered. OpenCam reads the screen on this Mac after you record, covers the keys and codes it is sure of, and asks about what only looks like a password. Items, Masking lists them. Your recording keeps them.
- **Version 1.130**: Email it can send the invite for you, from your own guest page's site once it is set up for mail. Type the addresses and click: each person gets a mail with a Join button. When the site can't, your mail app has it ready as before.
- **Version 1.129**: Home films in place. Your camera is on when you open Home, with your last edited takes under it, and Record starts right there with the buttons under the picture. While you present or stream, a small glass pill by your face has the time, pause, stop, cancel and the chat, and an arrow opens the rest. The panel at the side is gone. Chat opens right at the pill, with links you can click.
- **Version 1.128**: How to is a library now. Features lists everything OpenCam does, with the how-tos for each. Under each how-to are its features and since which version it is there. The first film shows an app being hidden from a shared screen. Click it to play.
- **Version 1.127.1**: Cancel a recording while you present or stream. Right-click your face and choose Cancel Recording, or click the trash button in the panel. It goes to the Trash, and you can put it back.
- **Version 1.127**: Hide apps and windows from your screen. Password managers are hidden from the start. Click Screen on the picture, the screen's line in the Studio, or Hide from Screen while you present. What is hidden is never recorded.
- **Version 1.124**: Start a stream from Home. Record and Start stream are above the picture, with Camera, Mic and Add screen. Start stream opens the invite first: copy the link or email it, then start. While you stream, a dark panel at the side of your monitor has the time, who is there, the link, the shape of the faces and your screens. Rest the mouse on a button to see what it does.
- **Version 1.122**: A row for every person and every screen. Under the Layout row you see who and what is in the video, and when. Click a bar to select it and Hide takes exactly that away. Click an empty stretch to switch to the other screen, show it, or add a person.
- **Version 1.121**: Chat while you stream. What people write floats on your monitor in a small frosted block, each name in its own color. Drag it, resize it or hide it, and write back. Each take saves its chat apart, with the times.
- **Version 1.120**: Stream. Present, and people join by a link: you let each one in, they see your monitor and float beside you, and everyone is recorded apart. Record now starts with three big buttons: Record, Present and Stream. Present is in the Studio's Control bar too.
- **Version 1.119**: Present several monitors at once. Tick them, or All monitors. Each is saved whole, and the video follows your mouse, or shows them side by side or staggered. Change it while recording or later in the editor.
- **Version 1.118**: Right after you stop, click Project in the bar to put the take in a project, or make a new project that starts from it. Rough take on a take in no project makes its project first, and takes you record from its cards go there.
- **Version 1.116**: The script chat is in the editor too. Click Chat above the words and ask about the script of the take you are cutting. It is the same chat as in Record, and Use this changes the script, never the video.
- **Version 1.115**: Present. Click it beside Add screen and OpenCam's window goes away. Your take has the whole monitor in it, and your face floats where you drag it. Click OpenCam in the menu bar to come back. Right-click your face to pause, stop or hide it.
- **Version 1.114**: Arrange the editor your way. Rest the mouse on the words, the picture, the timeline or the tools, and drag the small grip that shows. Put parts side by side, on top of each other, or small at the bottom, in up to three rows. Right-click the grip for the same without dragging, and for Reset Layout.
- **Version 1.113**: Chat with an AI about the script that is open. Click Chat above it and ask what is unclear, or for a better line. You see the old and the new lines, and nothing changes until you click Use this. Scripts also use the playbook and styles in your studio folder when you picked no content library.
- **Version 1.111**: Talk an idea through, then click Rough take. OpenCam finds the takes worth recording in it, one long and a few short, and writes their scripts in your own words. They are cards in Ideas, under To record. Click a part of a script to hear where you said it. A script keeps its older versions.
- **Version 1.110**: When you stop, your take opens. A bar at the top says it's saved, with Continue recording, New recording and Trash. Recording many takes in a row? Settings, General can keep you in Record instead.
- **Version 1.109.2**: Plug in a camera or your iPhone and OpenCam uses it. You no longer register cameras first.
- **Version 1.109.1**: If OpenCam asks for the Screen Recording switch while it is on, click Open the list. The old switch goes away, and the new one works.
- **Version 1.109**: If you run your own AI gateway, OpenCam can ask Claude and ChatGPT through it. It is off, at the bottom of Connections in the AI settings.
- **Version 1.108**: Your screen recordings are safer and go on. The X asks first, and nothing is lost by it. Continue on the card goes on when you stopped too soon. Pick another area while it records, and it goes on in the same video. In the editor, a screen recording continues as a screen recording, and a trash can deletes the whole take. Pick your own keys in Settings, General. And when no camera is connected, OpenCam says so.
- **Version 1.107**: Quick screen recording. Click OpenCam in the menu bar, or press Control Option R in any app, and record an area, a window or a whole screen, with your face, your mic and your Mac's sound if you want them. When you stop, drag the video into a message. OpenCam now stays in the menu bar when you close its window. Settings, General turns that off.
- **Version 1.106**: A new room takes one click. Click New room, at the bottom of the lobby or above your rooms, and it is ready: enter it, or copy its link. It is called Room 1, Room 2 and so on until you click Rename.
- **Version 1.105**: Each room has one link for everybody. Click Copy link and send it: there is no name or email to type. Whoever opens it waits until you click Let in. New Link, behind the three dots, stops the old one. Links you sent before still work.
- **Version 1.104**: Your watermark and your own background, in the Studio. Keep several logos in a strip in the Show tab and click one to show it, in a corner or the middle of the top or bottom. Put a picture behind the two of you and your screen: it shows in the margins and never over anyone. Change it while you record, or later for any part. Both are on again the next time.
- **Version 1.103**: Guests on a phone get a view of their own: sideways, your screen fills the display. Let in counts for one visit, and the card says when somebody asks to come back in. A guest's recording goes on through a lost connection. One take from a guest can be 100 GB at most, and nothing of theirs is saved here while less than 10 GB is free, so guests can't fill your disk.
- **Version 1.102**: Guest calls are an add-on now, with nothing to download. If you already used OpenCam, they are still on. Turn them off in Settings, Add-ons, if you only record yourself. Your call settings and recordings stay.
- **Version 1.101**: When the layout changes, you and your screen glide to their new places, in the editor and in the exported video. Layout Changes turns it off, for the whole take. Older takes look as they did.
- **Version 1.100**: The Studio, a room for recording two people. Invite a guest with a link, and each of you is recorded on your own computer, apart. Or record your Zoom, Meet or FaceTime call with your guest's voice on its own track, or add the video they made. The two of you and your screen share the picture, with the same row of layouts as Record, and D marks a moment to come back to.
- **Version 1.99.32**: The side by side layouts have round corners and even space around and between the pictures. Margins turns it off, while you record or later. Older takes look as they did.
- **Version 1.99.31**: Add-ons, in Settings: add Transcripts or Clear voice when you want them, and remove them to free up space. Clear voice comes along if you had it.
- **Version 1.99.30**: Full screen has a big button next to Record and the others, or press F. The buttons never cover the picture any more: it gets a little smaller while they show.
- **Version 1.99.29**: Clear voice takes the noise out from under your words, not only between them. Turn it on in the Sound tab, or for every new take in the new Sound page in Settings.
- **Version 1.99.28**: A separate mic, like a USB mic, now comes before a camera's own mic, such as an Osmo's. A message tells you when the mic you chose is not connected, and which mic records your voice instead.
- **Version 1.99.27**: Pick the size of your video under Export: same as your camera, 1080p or 4K. 4K keeps the text on a shared screen sharp, also with a 1080p camera.
- **Version 1.99.25**: Masks stay on what they hide when you move, resize or crop your face or the screen, or pick another layout.
- **Version 1.99.23**: Move, resize and crop your face and the screen after recording. Open a take and click either one on the picture. Pick another layout under the video, for one part or the whole take.
- **Version 1.99.21**: Save the camera, the screen, the mic and the transcript of any take as separate files. Right-click the take, or click Export, and choose Separate Tracks.
- **Version 1.99.20**: Press F and the live picture fills your display, also while you record. Move the mouse to see the buttons, and press F or Esc to leave.
- **Version 1.99.19**: Show yourself and your screen side by side. While you share a screen, click a small picture above the recording buttons, or press 1 to 9. Swap sides, or pick another layout after recording.
- **Version 1.99.18**: Click your camera on Home and Record opens with your camera and shared screen showing. They no longer go blank when you go from Home to Record.
- **Version 1.99.17**: Edit, move or delete an idea from the three dots on it, on Home and in Ideas. Its files change with it, and a deleted idea can be put back.
- **Version 1.99.14**: Choose a camera before starting the preview. Camera and Mic status controls offer device selection, turning the camera off, and muting the microphone.
- **Version 1.99.12**: The status row has clear labels, a single AI control and a registered storage count. The preview automatically retries the camera and shows available camera choices when it is unavailable or off.
- **Version 1.99.11**: The status icons show their names and connection state immediately when you hover. Footage and Claude connections share one integration icon.
- **Version 1.99.10**: Home and Record share the camera preview and its hover controls. Picture settings can move inside the frame. Name the take and choose its project above the video.
- **Version 1.99.8**: Home makes more room for the camera check and library panel. The date shares the top row with the status icons.
- **Version 1.99.7**: Home has a camera and mic check, a prompt at the bottom and recent library clips on the right. The status icons at the top right stay visible as you change rooms.
- **Version 1.99.3**: Vertical screen sharing puts your screen above or below your camera, edge to edge. Drag the divider to resize them, drag either panel to swap them, or double-click to reframe it.
- **Version 1.99.1**: Jobs now includes AI work across the app, including Frame expansion. Filter runs, see which tools and skills they used and leave Good or Bad feedback for training.
- **Version 1.99**: Split a caption at a word, or take one word out of it, and put a picture over or under a caption. Right-click a caption or a picture, then Split or Order.
- **Version 1.98**: A new caption style, Fun: white handwriting, with the words that matter in a gold marker. And you can change the colors of every style, for all captions or for one.
- **Version 1.97**: A What's new guide, in the Help menu: a page with a picture for each change, from project folders and the Footage panel to notes, Make Overlays and captions, and how to plan an edit with notes. It opens by itself once.
- **Version 1.96**: Captions stay off your face. Pick Smart, and they go just under your chin or beside you, wherever your head is. Or pick Bottom, Middle, Top, Left of me or Right of me. Drag one where you want it, right-click it, and Put All Captions Here moves the rest.
- **Version 1.95**: Jobs can use the whole internet. Claude can open any public page and download pictures, videos and sounds for your video. It can only download, never upload, post or sign in.
- **Version 1.94**: Make a note as small as you like and put it at the side. Words that don't fit scroll. And you can drag a note right after you place it, while you type.
- **Version 1.92**: Ask for a sound in a note, like Shia LaBeouf saying just do it, and Claude puts the real one on your video. Jobs no longer stop when Claude's sign-in has to be renewed.
- **Version 1.91**: Captions, one word at a time. Or up to five rows, one word each. Small, medium or large, in four styles with their own fonts, and the words that matter are larger. Add Captions, in the Overlays tab, puts them on your whole video.
- **Version 1.90**: Drop a clip where your take is split and it goes in between, and the rest plays later. Anywhere else it lies on top. While you drag, the timeline shows which one it will be.
- **Version 1.89**: Ask for a GIF in a note, and Claude puts the real one on your video, moving. Say what to change on a job takes your clicks again, and changes the overlays on your take. Jobs and Home show a frame with the overlays on it.
- **Version 1.88**: Versions of a film. Click Save version, try something else, and go back whenever you want. Nothing is lost when you switch, and All footage says how many versions a take has.
- **Version 1.87**: The handles between the parts of the editor are easy to see now: between the words and the video, beside the Footage panel, and above the timeline. They light up under the mouse. Drag one to resize, double-click it for the usual size.
- **Version 1.86**: Projects are folders at the top of the Cutting room. All Takes shows everything you filmed, and you drag takes onto a folder to move them.
- **Version 1.85**: Transitions: tag a note Transition, pick Bar door, Fade, Blur or Push in, and it opens the whole film. Claude shows the real post when you ask for a tweet, and has to look at your video with its overlays before it can say it is done.
- **Version 1.84**: Your archive has its own line above your footage, and opens with a click. If its drive isn't plugged in it says Not connected, and nothing on it shows.
- **Version 1.83**: More room for your clips in the Footage panel, with the tags in one row and the help behind a ?. Drag the handles between the words, the video and the footage to resize them.
- **Version 1.82**: When Claude has made an overlay, its note goes away, so you see the overlay. Before, the note stayed right on top of it.
- **Version 1.80**: Make Overlays makes only what your notes ask for, right on your take. Before it starts, you see every note Claude will get.
- **Version 1.79**: Footage beside the editor. Drop a picture or a video on the picture or the timeline, and it shows there. Everything you drop is kept in the project's assets, in the Footage panel. The side panel on the left folds to icons.
- **Version 1.78**: Make Overlays asks if Claude should work here, in the background, when that is off. When a job starts, a line at the top opens it in Jobs.
- **Version 1.77**: Double-click the picture while you record to write a note right there. Recording goes on, and the note is in the take when you open it. Click End now when it should stop. In the editor, End here is on the note's card too.
- **Version 1.75**: The box on Home does more. Attach a take, a clip or a file, and Claude works on it. Ask a question and the answer is right there, with the clips it found as pictures.
- **Version 1.74**: One studio folder: OpenCam makes the folders for your ideas, skills and styles, and you pick where. Each has a short guide for Claude, and every job leaves a page with its steps and cost in logs.
- **Version 1.73**: Footage, which copies your camera's card and fills the Library, now comes with OpenCam's code, free for everyone. If you don't have it, Settings, AI, Footage has a link to get it.
- **Version 1.72**: Free the Cam is now OpenCam, with a new icon. Your takes and settings are where they were. If Claude was connected, start a new Claude session.
- **Version 1.71**: Home, Ideas, Skills and Styles, on the left once you pick their folders in Settings, Content. Write an idea down, see what is being made, and ask Claude to start an edit.
- **Version 1.70**: B-roll while you edit: open your library beside the words, and drag a clip onto a sentence to cover it. Nothing fits? Have one made, with the cost shown first. Make Overlays can now work in the background, and lays each piece on your take.
- **Version 1.69**: Layers: what Claude puts over your take stays in pieces. Click a caption, zoom, picture, graphic or sound to move, trim, change or delete it, or take back everything Claude added.
- **Version 1.68**: You are in charge of the AI that describes your footage. Settings, AI, Footage has what Claude is told, for you to change, and which Claude does it: Sonnet, unless you pick another. Settings, AI, By itself lists every AI step that runs without a click, with its switch. On a clip's page, the title and the description are boxes to type in, and Claude can write them again.
- **Version 1.67**: Jobs: Claude can make things from your takes in the background. Follow every step, answer its questions, see what it cost and ask for changes. Turn on Let Claude work in the background in Settings, AI, Overlays.
- **Version 1.66**: The Library, on the left: everything you filmed, B-roll, finished videos and photos. Search for anything you said and it plays from there. Plugging in a camera's card opens it.
- **Version 1.65**: A new look. Record and the Cutting room are on the left, every take is a card in the Cutting room, and the words are beside the picture while you edit. Pick a wallpaper in Settings, Look.
- **Version 1.62**: Frame expansion works on vertical takes. Pick Frame: vertical, then Expand the Frame: the video stays vertical, with the scene made above and below your camera. It costs about 25 cents, like any expansion.
- **Version 1.60**: Whatever happens while you record, your take is saved up to that moment. If the app or your Mac stops, open OpenCam again and the take is in the list. If the camera freezes, your voice is still in the video.
- **Version 1.53**: Overlays: the last stage of editing has its own name and its own tab. Write notes, then Make Overlays with Claude. Claude reads your instructions and lessons first, and what it makes shows in the take's Exports.
- **Version 1.51**: The AI settings have a list on the left. Connections is the one place to connect Claude, ChatGPT, Ollama and KIE, and shows what is connected. Clean up, Fillers and repeats, and Scripts each pick their own AI and model, with their instructions on the same page. Learning has a switch for edits and one for scripts. Every gear opens its own page.
- **Version 1.50**: Training data. Everything the AI learns from you, the scripts and your ratings, your Clean up decisions and your room feedback, is now in one folder on this Mac, a folder for each feature. Settings, AI, Training data shows it, exports a copy, or clears it. What you had before is moved in by itself.
- **Version 1.48**: Save To keeps your go-to folders for finished videos. Exports is one menu: click to play, Copy Caption right under it.
- **Version 1.47**: Scrap keeps going back a sentence each time you press it. While a new take is paused, you can play it back, split it, bring a cut back and hide the cuts, then continue recording.
- **Version 1.46**: Exports, in a take's menu: everything exported from it, newest first, also a reel Claude made from it. Play it, copy its caption, or show it in Finder.
- **Version 1.45**: Generate Script writes three versions to pick from, a Story, a Cost and a Claim. Use This turns the one you pick into your script. Train on this, beside Good and Bad, keeps a script you edited so the next ones are written like it. Settings, AI, Scripts has Export Training Data... for all of it.
- **Version 1.44**: Frame expansion: widen your take with a bigger scene made by AI. Pick Frame: expanded and click Expand the Frame. Every expansion is kept as a setting for any take, and made again to fit a take framed differently. Your own picture is always the real one. Every expansion shows the same standard room, with the same desk, laptop and mug. It needs a KIE key, in Settings, AI, and an expansion costs about 25 cents, up to 50 if a picture has to be made again.
- **Version 1.43**: Generate Script can write for an audience. Add a file for each one to your content library, and pick it in the new Audience menu.
- **Version 1.42**: Generate Script writes a script for you from a link or your notes, in the type, style and length you pick. Rate it Good or Bad and the next one learns. It can copy the style of a reel you like.
- **Version 1.41**: Zoom, in Picture. Zoom in on the middle of any camera, up to 4x, and move left, right, up and down. The recording keeps the whole picture. With an iPhone you can also turn on Center Stage for a wider view, and Video Effects opens the Mac's panel for Studio Light and portrait.
- **Version 1.39**: Moody blue is a cool, quiet look now. The whole room goes cool, colors are soft and blacks stay deep, while skin stays warm.
- **Version 1.38**: Sound, beside Color, makes your voice sound the way you pick. Start from Bright and even, Lean or Warm, or make your own from a recording you like. One can be used for every new take.
- **Version 1.37**: Color looks professional. Each palette is a film-like look instead of a tint, skin stays natural, and bright parts roll off softly.
- **Version 1.36**: Every retake is one group, and you pick which try to keep. The gear beside Clean up picks what it runs. Added parts are checked for words said twice. In the AI settings, you can tell the AI about you, and it can learn from your edits.
- **Version 1.35**: A cleaner Items panel. Repeats, pauses and fillers are found by themselves, and the numbers show only what is left. Your own cuts are in My cuts, next to Show cuts. Show Tour, in the Help menu, shows you around.
- **Version 1.34**: Notes can say where they go, such as Full screen or Beside me, and can have a link. Claude also gets a picture for each note. Words to get right, in the AI settings, fixes names the transcript gets wrong.
- **Version 1.33**: Copy Finished Video for Claude, under Export, hands over the video with your cuts in it. Right-click Note to write notes for the whole video, and to change your tags and template. Exports end with the title you gave the video.
- **Version 1.32**: Finds much more of what you said twice, also in other words or in the middle of a sentence. You can pick the AI model, and a log shows which one read and what it cut.

## Where a take goes

1. **The Mac, while recording:** `~/Recordings/Recorder/<project>.ftc/`, or `Inbox.ftc` with no project. You can pick another folder in Settings. The videos and sound are in `media`, edits in `takes`, and finished videos in `exports`. See [FORMAT.md](FORMAT.md). Takes made before this stay in the folders they were in.
2. **After Stop:** by default the take stays in step 1 and the list says "Saved on this Mac". Settings can copy it to another folder, run a command, or copy it to Footage. Steps 3 to 5 are only for Footage. With Footage installed, OpenCam runs `footage takes <recordings folder>`, and Footage lists the take where it is, with no copy. With Copy every take to Footage on, it also runs `footage ingest`: Footage copies the movie and WAV to `~/.footage/inbox/` and checks that the movie copy matches the original.
3. **Transcript and description:** Footage transcribes the take on the Mac. It then sends the transcript and four frames, with the keys and passwords it finds covered by OpenCam, to Claude for a title, summary and tags.
4. **The library drive:** only for a take that was copied to Footage, or that you file from its page (the take itself stays). Footage files it on the library drive, by date and camera, and checks the copy before removing its own inbox copy. If the drive is unplugged, the take waits in the inbox until it is plugged in.
5. **Footage library page:** the take can be searched there like any other clip.

Good to know:

- OpenCam and Footage ingest never delete the originals in `~/Recordings/Recorder/` by themselves. They stay until you remove them or put them in the Trash, so they use Mac space.
- There is no built-in cloud backup, but After each take can copy to a synced folder. Video is not in GitHub.
- If the hand-off fails, the take stays in step 1 and the Takes list shows why. Logs: `~/Library/Logs/Recorder/`.
- The cut marks are stored with the clip in Footage, but the library page does not show them yet.
- A real take has been through the import and was transcribed and described.

## Known limits

- Recording over a part needs the same picture size as the take. The new part is a file of its own, and is needed.
- The Osmo Pocket 3 offers 4K at up to 30 fps over USB as MJPEG. It also lists 48 to 60, but macOS drops all of those frames, so Auto leaves them out. 4K at 30 is not yet confirmed with a live camera.
- Clean loads the whole voice file, so very long takes use a lot of memory.
- The camera and voice share one mic, so there is one sound track to edit.
- Going back to edit ends that recording file, so one video can be made of several files. Each goes to Footage separately.
- Silence can't be used on a part that was moved or copied. Silence it first, then move it.
- A silence or blur shows on every copy of the part it is in.
- Camera 2 plays without the room: it fills the picture, with its own color.
- A room costs about 25 cents, up to 50 if a picture has to be made again. One still of you, with your blurs on it, and the room's words go to KIE to make it.
- While a room is on, the picture is 3840 by 2160, and the camera in it is a little smaller than recorded.
- Blurs on a take framed horizontal or vertical move when a room goes on or comes off, and the app says so.
- A blur stays at its place in the frame. If you change the frame or the layout, or move your face or the screen, check it still covers things.
- With a frame expansion, you can move the screen but not your face.
- A blur over a part added from another recording covers that whole part, if it covers the spot where the part was added.
- A quick screen recording has no share links, no automatic zooms and no cursor effects.
- Not built: titles and effects, joining old takes, more than two cameras, streaming, cloud upload.
