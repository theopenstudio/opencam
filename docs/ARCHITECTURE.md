# Architecture

How OpenCam is built, and why. The file format is in [FORMAT.md](FORMAT.md). How each feature must behave, why, and where its code is: [features](features/README.md).

## The parts

Each one is a Swift package target, in a folder of `Sources/`. `Package.swift` says what each may use, and the compiler holds it to that.

| Part | Job | Uses |
|---|---|---|
| `Document` | What is saved: projects, takes, the edit and its undo history, and the Training folder: the one home of what the AI features learn from the person (where it is, its README, moving the old places in, export and clear). Also the list of add-ons, and adding and removing them. And `BlockingRead`: a Swift task never reads samples with `AVAssetReader` itself, it goes through this, on a thread of its own, or the app can stop for good on a Mac with few cores | Nothing |
| `Editing` | Every way to change an edit: cuts, words, blurs | `Document` |
| `Capture` | Camera, mic and screen, written as files on one timeline, and the marks made meanwhile | `Document` |
| `Call` | A call with guests who join from a link: the short links and the call's passes, what the call page and OpenCam tell each other (checked here, since guests' names become folders), each guest's own recording kept piece by piece as it arrives and joined when whole, and lining it up with the take by the Mac's clock | `Document` |
| `Transcription` | Speech to words, one voice file at a time (`TranscriptQueue`) | `Document`, and FluidAudio, the only outside code |
| `Render` | Turns an edit into something that plays or exports, color, the voice's sound and rooms included (the room picture, its lining up and light, the saved rooms, and what was said is off with a room, kept in the Training folder). It also reads a screen file for keys and passwords with Apple's Vision, and draws the covers over them | `Document` |
| `Interop` | Files for other editing programs, the list of a take's separate tracks (`TakeTracks`) and saving them (`TrackSaver`), what happens after a take, and everything asked of Footage | `Document`, `Editing`, `Render` |
| `Assist` | Asks a language model which parts to cut and what was said twice: Apple's or Ollama's on this Mac, Claude or ChatGPT, keeps the Clean up run log, writes the person's Clean up decisions in the Training folder, and builds each prompt from the app's instructions, the person's own, and what they decided before. It also writes a script from the person's content library, their ratings and a style, and keeps the generation log of every script it wrote and their ratings, in the Training folder, and reads the scripts the person trained on back into the next prompt, on this Mac. The chat about the open script is here too: what it reads and sends, finding a suggestion's lines, and the kept chats; the app does the changing, through the same save as a line edit. Also the KIE client that makes rooms, and the words it is told. `AIRoute` decides which AI each feature uses | `Document`, `Editing` |
| `Ideas` | The person's ideas, skills and styles, which are Markdown files in folders they picked, and the studio folder around them. The only code that reads or writes an idea | Nothing |
| `Jobs` | AI history, usage summaries and job feedback. Work Claude does in the background: the job's folder and log, the sandbox around it, its two ways out, the queue, the runs, and whose turn it is to render | `Document`, and `JobsC`, three calls to macOS that Swift can't make |
| `Agents` | What an AI program on this Mac may read (also `TakeTranscript`, the one readable text of a take, which Copy Transcript uses too), the notes it leaves, the ideas it adds, and the tools for jobs | `Document`, `Editing`, `Ideas`, `Jobs`, `Render`, `Transcription` |
| `MCP` | `opencam-mcp`, the program an AI program starts. It is inside the app | `Agents`, `Document`, `Ideas`, `Interop`, `Jobs` |
| `App` | Windows, the models behind them, and the prompter | All of them |

The Training folder is in `Document` because both `Assist` (scripts, ratings, Clean up decisions) and `Render` (room feedback) write in it and cannot see each other. One home, grouped by feature, so the whole of what the AI learned can be taken, understood and cleared in one place.

Only `App` may use SwiftUI or AppKit. `testNoInterfaceInTheCore` checks.

## From the camera to the file

1. `CaptureEngine` runs the camera and the mic. Its public calls are for the main thread. Samples arrive on one queue, and changes to the session happen on another. Which mic it records with is decided in `MicChoice`, from plain facts about each mic and no devices. `CameraHold` keeps the camera's settings locked from Record to Stop.
2. `TakeWriter` writes the movie and the WAV. Time zero is the first video frame. A pause is a stretch of the capture clock: what was captured in it is left out, and everything later moves back. Both files get the same sound samples, so they can't drift apart. A second camera, if one is chosen, has its own session and `SecondWriter`: picture only, each frame placed by the first writer's timeline, and nothing it does can stop the take.
3. `ScreenCapture` shows what was picked in the macOS picker, and `ScreenWriter` writes it as a third file on the same timeline. In the Studio a call's sound comes from the same stream, and `VoiceWriter` writes it as a WAV of its own, placed by the first writer's timeline. The layout is not drawn into any file. `SceneModel` notes each change and when it was made.
4. `TakeSession` collects the pauses, mutes, marks and script lines. It has no clock: it is told the time, so tests can run it without a camera.
5. When it's done, `AppModel` saves the take's document, and what comes after a take (a copy, or a command) runs in the background. Nobody waits for it to record again.

A quick screen recording doesn't go this way. `SnippetRecorder`, also in `Capture`, takes the picture from ScreenCaptureKit and hands it to the same `TakeWriter`, as if the screen were the camera. macOS sends a picture only when something changed, so a timer writes the last one again, 30 times a second. `SecondCapture` and `SecondWriter` film the face, and `VoiceWriter` writes the Mac's sound. All of them are on the Mac's own clock. See decision 18.

What stays off a shared screen is one list, `HideBoard` in `Capture`. The app fills it (`HiddenFromScreen`), saves the apps and says when an app opens, and every capture of a whole monitor goes by it. See [Hide apps and windows](features/recording/hide-from-screen.md).

`AppModel` is the window's model, and decides what the keys do. It knows which room is open (`AppRoom`: Record, Cutting room, or one of the Library's). The recorder stays in the window behind the other rooms. Home and Record attach the same native preview. On Home the chosen camera wakes by itself (`wakeAtHome`), unless it was turned off by hand; Record waits for a choice. The camera rests in other rooms and after inactivity. A take started on Home has `room == .record` like any other, with `filmsAtHome` on top: the keys, saving and everything that asks for the recorder work unchanged, and only the view, the sidebar and `previewAtHome` follow the flag. WindowStatusModel monitors networking and AI clients; StorageRegistry observes external mounts and matches configured destinations or explicit registrations. The persistent window status row combines these with individual camera, microphone and Jobs controls. Things that change many times a second, such as the mic level, the clock and the playhead, are objects of their own, so only they redraw.

## From an edit to a video

1. `EditorModel` opens a take. It holds the `Timeline`, and changes it with `change`, or `drag` and `endDrag`.
2. `Timeline` works out the pieces to play. Cuts are skipped, and recorded parts play in place of what they replace.
3. `EditMedia.build` turns the pieces into an AVFoundation composition, with the files each one is from.
4. `SceneCompositor` draws each frame: camera, screen, blurs, then the [layers](features/editing/layers.md). Each stretch carries its own layout, and its own color: a `Grade` becomes one 33 point cube (`GradeTools.cube`, made once per grade, never per frame) that is applied to the camera's picture alone, before the layout, the screen and the blurs. In a take with smooth moves, `EditMedia.glides` lists how each layout is come to (a move, the same layout being dragged, or a cut), `Glide` works out where each picture is on the way from the places the layouts give, and `GlideDrawing` draws it and keeps the masks on what they cover. It is all worked out at drawing time, so the saved layouts don't change, and without smooth moves none of it runs. A picture behind the tiles comes from `Ground`, which makes it as large as the frame once and keeps it. The live picture uses the same one. The compositor is only added when something is graded, and it writes frames back in the color space they came in, so a neutral grade moves nothing. `Auto`, `Match` and photo looks are worked out from a small copy of a picture, on the CPU, with the same math as the cube.
5. The voice is made apart from the picture: `VoiceTone` measures the take's tone, `VoiceSound` makes the voice's sound from the original audio into a cache file (never from Clean's output), and the composition plays that file in place of the mic. The export uses the same file. `Sounds` (in `Render`) keeps the person's presets, and `Sound` (in `Document`) is what a take saves. Only the voice's file changes; the recording does not. With Clear voice on, `VoiceClear` first makes a copy with no noise, by running `deep-filter`, the Clear voice add-on, and Clean, `VoiceTone`, `VoiceSound` and the stretches all start from that copy (`EditorModel.source`).
   While the editor plays, a change to the sound is heard before that file is made. `EditMedia.build(live:)` puts a tap (`LiveVoice`, an `MTAudioProcessingTap` before the volume, so the fades at the cuts still apply) on the voice track and returns where each stretch of the voice comes from. The tap does two things, without locks that wait or memory it allocates: a preview, a bank of peaking filters and a gain for the difference between the sound asked for and the one the playing file was made with, moving at most half a dB a millisecond; and stretches, the voice made exactly with the new sound for the next 10 seconds from the playhead, crossfaded in over 10 ms in place of the file. The tap keeps two lanes of stretches, each with its own preview filter: when the set heard changes (a newer sound, none, the preview off), the old lane fades out still reading its own stretches while the new one fades in, so nothing is ever cut. A stretch is made by `VoiceSound.Take` from what no sound changes (the rumble cut, the room gate, the lift, made once for each recording and kept while the editor is open), the numbers only the whole take can tell (its loudness after the compressor, the tone that sets the correction, the loudness before the last gain), measured once for each sound, and the samples a few seconds around it. When a take opens, and when the Sound panel opens or the presets change, the take is read and measured with its sound and every preset at utility priority, so a click only makes its stretch. The base costs 4 bytes a sample, about 120 MB for 10 minutes, kept until the editor closes; the numbers are a few hundred bytes a sound. It matches the whole voice to about -76 dB. The whole voice is still made by `VoiceSound.render` (unchanged, and a `Stop` ends it at once for a newer change), and takes over when it is ready, at the next pause or jump while it plays (at once for a voice with no sound). The voice the player still plays is kept from pruning until then. Exports never have the tap, and wait for the whole voice.
6. The editor plays that, or the export saves it.

## Checks outside the tests

- `TIMELINE_SPEED=1 swift test -c release --filter TimelineSpeedTests` measures transcript rebuilding, crossed-out words and waveform positions on a synthetic 30-minute take with 4,800 words and 600 cuts. Compare medians on the same Mac. These timings exclude drawing and decoding.
- `swift run Recorder --selftest synthetic /tmp/x` records and edits a made-up take with no camera, and checks what comes out. Run it after `swift test`.
- `swift run Recorder --room-check <movie> <seconds> <out-folder> [--again <saved room folder>] [--answer <png>] [words]` makes a real room with KIE from camera 1 at that time (with `--again`, makes that saved room again for this take, from a copy, at its size and with its words), saves it in `<out-folder>/Rooms`, writes what was sent (`canvas.jpg`, its mask `mask.png` and the words, `prompt.txt`), each answer as KIE gave it (`answer-1.png` and so on), both choices with where the camera shows (`choice-1.png`, `choice-1-matte.png`), and a 10 second `room-check.mp4` with the room on. With `--answer`, nothing is sent and nothing is paid: that picture stands in for KIE's answer, so the steps after it (lining up, the light, the join) can be changed and tried again on a saved answer. It must be an answer made from the same take at the same time. It uses the KIE key from `KIE_KEY` or Settings, so it costs money: it is never run by `swift test`, and it refuses an out folder that already has files from an earlier run. The code is `Sources/App/RoomCheck.swift`. How Frame expansion works, step by step, and where the prompt is: [FRAME-EXPANSION.md](FRAME-EXPANSION.md).

## Three kinds of time

Mixing these up is the easiest mistake to make here.

| Time | What it is | Where |
|---|---|---|
| Recording | Seconds in the recording, pauses left out. Everything saved uses it | `Timeline`, `Take`, `SceneFile` |
| View | Where something is on the editor's timeline. Deleted parts take no room, nor do hidden cuts, and added parts do. A moved or copied part is an added part that plays this same take, see [Arrange](features/editing/arrange.md) | `Timeline.Axis` changes one to the other |
| Edited | Seconds in the finished video | `EditMedia.build`. `Timeline.source` changes it back to recording time |

A part that was recorded later is a file of its own, with its own recording time and its own layouts.

## Decisions

### 1. Recordings are never changed
Every edit is data about a recording. Nothing rewrites, scales or deletes one. Undoing is always possible, and a bug in the editor cannot cost anyone footage. The price is disk space: everything recorded over is kept.

### 2. One document per take
A take in a project has one JSON file with what was recorded, the edit and the layouts. `TakeStore.update` is the only way to change it: one writer at a time, read, change, replace the file in one step. A crash leaves the old file or the new one, never half of one. Each save is first forced onto the disk in a journal beside it, in case the power goes: `SafeFile` reads that when the file itself is broken or older. While recording it is saved every 5 seconds, and the video is written in half-second pieces (`TakeWriter.piece`), so all but the last one plays after a crash. With each save the video and the sound are forced onto the disk too.

A take that is being recorded has a small note beside the projects, `.recording_<take>.json` (`LiveNote`, in `Capture/CutShort.swift`). The app holds a lock on it, which macOS lets go of however the app ends, and takes it away when everything about the take is saved. At a start, and when a disk is plugged in, `CutShort.find` finishes every take whose note nobody holds: it closes the take at the last picture that plays, corrects the length in the WAV's header, and `AppModel.finishCutShort` then does what Stop would have done. Try it without a camera: `swift run Recorder --selftest synthetic /tmp/x hold`, kill it, then `--selftest recover /tmp/x`.

A file that cannot be read, or was saved by a newer version, is never replaced.

*Instead of:* several small files per take, which is what came before. They could disagree.

### 3. Older takes stay where they are
Takes recorded before projects existed are read from their ordinary folders. They are not moved or converted. Edits to them are saved in the same `.edit.json` beside them as before.

*Instead of:* converting them when the app opens. Moving someone's only copy of their footage is not worth a tidier folder.

### 4. Edits are values, and undo keeps old ones
`Timeline` is a plain value. `EditorModel.change` is the only way to edit it: it adds a named step with the old value to the take's history, saves, and rebuilds the player. The history is saved with the take.

*Instead of:* a command object for each kind of edit, with code to undo it. Timelines are tiny, so keeping whole copies is simpler, and undo cannot be wrong.

### 5. One way to build the video
`EditMedia.build` makes what plays in the editor and what is exported. `SceneCompositor` draws both. What you see is what you get. A finished video can be drawn larger or smaller (`ExportSize`): the same instructions, with the original recordings scaled straight to the chosen size.

### 6. A target for each part
Names other parts may use are marked `package`. Everything else stays inside.

*Instead of:* folders in one target, which is what came before. A test had to guard the borders, and it could only guess.

### 7. The screen is its own file, and the layout is data
The camera and the screen are recorded separately, whole. How they share the picture is a list of changes, each with a time. So when the screen shows, and how, can be changed after recording: the changed list goes in the edit, and the one made while recording stays as it was.

A screen can come and go during a take. A video file has one size, so when the screen's size changes, because another one was picked or a window was resized, `ScreenCapture` starts another file. Every one starts at the beginning of the take, so times mean the same in all of them, and each layout says which file it is about. While a window is being resized, the layout also says which part of the picture is the window.

*Instead of:* one file as big as the biggest screen. Editors who get the raw files would see a small window in a sea of black.

*Instead of:* drawing the finished picture while recording. It is simpler, but a layout picked by mistake would be permanent.

### 8. One recorder
Continue, Insert and Record over use the same keys and code as a new take, with the editor's timeline left on screen. `AppModel.over` says where the recording goes when it's done. If it is cancelled, the take is as it was, and what was recorded goes to the Trash.

*Instead of:* a second recorder for the editor, which is what came before. Two ways to record meant that each one was missing things.

### 9. One selection, seen from three places
`EditorModel.selection` is the one thing that is selected on the timeline and the picture. `picked` is what is selected in the Items panel, which can be several. Setting one sets the other, so they never disagree. The panel itself holds nothing: `items(_:)` lists one kind from the `Timeline`, so undo and redo need no extra code.

### 10. The window shrinks by one number
`ContentView` works out `fit` from the size of the window, and every view reads it from the environment. `Flow` wraps rows of controls. A view that needs a fixed width takes it from `fit`. `testShots` lays out the whole window at six sizes and fails if it needs more room than there is.

*Instead of:* hiding buttons in a menu when there's no room. People look for a button where they last saw it.

### 11. Throwing away means the Trash
Restart, Cancel and Trash move files to the macOS Trash. The app never erases a recording.

### 12. One place decides which AI does what

Clean up, Fillers and repeats, and Scripts each ask `AIRoute.resolve` which AI to use, with what `AIConnections` (in the app) last found connected. Nothing else reads the old picks or the engines' global models: the route hands each engine the model its feature uses. The rules are in [docs/features/editing/items.md](features/editing/items.md). Why: there were three places to connect Claude, scripts ignored the pick, and a model change for one feature changed all of them. One place makes the consent rule (a run nobody clicked only sends with an AI the person chose) hold for every feature at once.

With the person's own AI gateway on (`Gateway` in `Sources/Assist`, off by default), `Gateway.way` answers for the Claude plan and ChatGPT before `ClaudeCode.run` and `Codex.run` are reached, and `AIConnections` asks it what it lets through. Footage keeps the address itself (`footage ai --gateway`), because it also runs with the app closed.

### 13. One kit draws the look
`Sources/App/Look/` is the only place that knows what the app looks like. `Kit` has the sizes, corners and colors, `Font.kit` the type, and the rest are pieces: `.glass()` for a panel, `.floatingGlass()` for a card over the window, `.plate()` for a card or a field on a panel, `.buttonStyle(.pill)` and `.round`, `PillMenu`, `CornerPill` for the corner of a picture, `RoomTitle`, `KitLabel`. `NoticeRow` is the shared notification banner: severity, optional actions, a built-in dismiss button, and an event identity that controls when the dismissed banner can return. A screen never draws its own glass, and quieter words are `.quiet`, never `.secondary`, which is too faint on glass.

Glass is not a live blur. `WallpaperMaker` makes each wallpaper's blurred copy once, held under a brightness that white words can always be read on, and each panel shows its own part of it. So it costs nothing while the camera records, and a white photo behind the window is as readable as a night sky. For a panel to find its part, the window sets `\.windowSize` and the `WindowSpace.name` coordinate space. Without them, as in a sheet, or with Reduce Transparency on, glass is a solid color.

*Instead of:* macOS's own materials, which blur what is behind them on every frame, change with the system's version, and can't promise the words on them are readable.

### 14. The Library asks Footage, and a click is a value

Footage is in this repository too, in `Footage/`: a Python tool that works without the app. It is installed by itself with `scripts/setup-ai.sh`, not put inside the app, because it also runs when the app is closed.

`FootageRoom` in `Interop` sends every question and change through `footage` and its JSON, behind `FootageAsking`. Each answer is read field by field, so an older or newer Footage leaves gaps, not an empty room. Moving and deleting take a `PersonConfirmed`, which only the question card makes when its button is clicked. A test reads the code to keep it so. The command writes to a file, not a pipe, because an import it starts goes on after it and would hold a pipe open. Footage opens the app with `freethecam://library?plugged=<card>`, and nothing else can be asked through that link.

*Instead of:* reading Footage's database, which broke when Footage changed, or its page's server, which needs its token.

### AI history

Features call `Document.AIActivity` at the operation boundary. Footage emits the same metadata from its workers. `JobHistory` combines those runs with project jobs for the window and studio pages. Only project jobs reach `JobEngine`. This keeps a local transcript or a room expansion independent of the background Claude switch. `JobFeedback` keeps ratings exclusively under Training. The job page and filters read them back by job ID.

### 15. A job is held by macOS, not by its prompt

Claude reads transcripts and web pages, so anything in them could tell it what to do. `JobSandbox` writes a `sandbox-exec` profile that starts with nothing allowed, and every program a job starts is inside it. The profile is tried before each round: a write outside that works means no job. The app does the two things Claude can't: it carries the traffic to a short list of places (`JobDoor`), and it moves what is finished into the take's exports. The folders are the truth, and the list is made again from them. What stays possible is in [Jobs](features/jobs.md#the-limits).

`sandbox-exec` is old and Apple calls it deprecated, but it is the only one that covers a tree of programs the app didn't build. If a macOS takes it away, jobs stop starting. They don't start without it.

### 16. A clip is an id, and the app holds the purse

B-roll from the library is saved as the clip's id, and `LayerLibrary.assets` turns it into a file when one is needed: a preview to look at, the original to export. So a clip that is moved is still found, and a drive that is out has a name to ask for. Clips made with AI are read from the jobs' folders into the same `LibraryModel`, so the Library and the Cutting room's panel show one list.

A job that wants a clip asks the app with `make_clip`. `ClipMaker` is a value with the price and the calls, so tests put a made-up one in, and the app puts KIE in. The limit is checked and the money set aside before KIE is asked, and what was paid for is written down in `.app/`, where the job can't write.

*Instead of:* letting jobs reach KIE, which would put the key and the limit in the hands of what Claude reads.

### 17. An idea is the person's own file

Ideas were there before the app, as Markdown files that people and other programs write in too. So the app has no database of them. It reads the folders each time, changes only the lines it has to, and gives a file a permanent id the first time it saves something to it. Everything else (a take, a job, a finished video) points at that id, so a file can be renamed or moved.

The stage is the folder, because that is how the person already sorts them, and one fact in two places would differ one day. What an idea has to say about the app's things is in fields that start with `ftc_`, so it can't mean something else to another program.

The app and the MCP program write at the same time. They take turns with a lock on the folders, and a change says what to add or take away rather than giving a whole new file, so both changes are there after. `testTwoProgramsAtOnce` checks it with real programs.

### 18. A quick screen recording is a normal take with its own recorder

`SnippetModel` (in `Sources/App/Snippet`) has the steps from picking to the finished video, and `SnippetRecorder` writes the files. What comes out is a take: the screen is its main picture, the face is camera 2 and the Mac's sound is a guest's voice. So cutting, captions, layouts and export work on it with no code of their own. `Take.isOfScreen` changes only words and which layouts are offered. The MP4 on the card is made by the same export as the editor's.

This is a second recorder, which decision 8 is against. That one is about recording into a take, where two ways had drifted apart. This one shares the writers, the note that saves a recording that was cut short, and everything after Stop. It doesn't share `CaptureEngine`, which needs a camera and the main window.

The small windows are `SnippetWindows`: panels that never take the front from the app you are in. `sync` makes them what the model says. The recorder is told which ones to leave out of the picture. `SnippetPlaces` has all the sums and no windows, so they are tested without a screen. `SnippetMenu` makes the menu for the menu bar and the Dock.

Going over to another area or window keeps the writer and its files. `SnippetRecorder.change(to:)` starts a second stream of the same size, and swaps when its first picture has come. If that fails, the first one is still there. A part that is added later is recorded as a take of its own first, and then `AppModel.put` puts it in with the same `EditorModel.record` that Continue recording uses. So a part that can't be put in is still a recording.

*Instead of:* the Record room's engine with the screen in place of the camera. It needs a camera and the window, and is slow to start.

*Instead of:* a file type of its own. Cutting, captions and export would have to be made twice.

### 19. The editor is made of tiles

Everything under the editor's header is a tile. `EditorTiles` is a value with the whole layout and its rules: up to three rows of up to three, and at most one tile beside several rows. It says what each move makes of it, or that it can't be done, and `plan` works out every frame. It knows nothing of views, so the tests can make thousands of moves and check each layout. `TileLayout`, a SwiftUI `Layout`, only places what `plan` says.

The tiles are always the same views in the same order in one container. Only their places change, so a move never makes the player, a list or a text field anew. For the same reason a side panel that covers the words leaves them there, out of sight.

What the side panel shows is `Inspector`: a layer's settings, Footage or the script chat. Something new that is read beside the words goes there before it becomes a sixth tile.

*Instead of:* stacks in stacks, one for each arrangement. Moving a view to another stack makes it a new view, which stops the video and loses what was typed.

*Instead of:* a grid with a size for every tile. A few rows and shares fit any window by themselves, and there is no layout with a hole in it.

To add a tile:

1. Add a case to `EditorPart` in `EditorTiles.swift`, with its `name`, the `least` it works in and its `small` size, whether it `hugs` (is only as high as what is in it), and its place in `fillers`. Three of them must still fit beside and over each other in 800 by 600, and `testNoMoveEverLosesAPart` says if they don't.
2. Put it in `EditorTiles.usual` for wide and for tall. Layouts that were saved before get it by themselves, from `completed`: at the bottom, or say in `adding` where it belongs.
3. Add its view to `EditorTilesView` with `FlexibleTile`, or `HuggingTile` for one that hugs. The grip, the menu, the handles and VoiceOver come with it.
4. In the view, read `\.tile` for how much room there is, and show the essentials when it is `small`, `slim` or low. Never measure the window.
5. Look at it at every size: `TILE_SHOTS=<folder> swift test --filter TileShots` draws each tile at full width, half, a third and small, in a small and a large window. Fix what is cut off.
6. Add a line for it to the table in [Rearrange the editor](features/editing/layout.md).

### 20. Present is the take that is going on

`PresentModel` (in `Sources/App/Present`) records nothing. It gives `ScreenCapture` a monitor instead of what the macOS picker gives it, sets a layout in `SceneModel`, and hides the window. So with one monitor the take, its files and the editor are the same as with Add screen, and whatever goes wrong with a monitor can't reach the camera or the mic. With no camera connected, `CaptureEngine.goWithoutCamera` puts a black picture as big as the monitor in the camera's place for that take, so the take's files are the same as ever, and your card is in no layout. `--selftest nocamera <dir>` tries it with the real recorder and a muted mic. It uses the small windows, the menu and the keys of quick screen recording, and only one of the two can be on.

With several monitors, each has its own capture and writer: `SceneModel` keeps one more `ScreenCapture` for each beside the first, all on the take's clock. The first is `screen:0` as always, the others `screen:1` and up, in `.monitor2.screen.mov` and up (see [FORMAT.md](FORMAT.md)). What the video shows is only layouts, so it can all be changed later. To play and export, each extra monitor is drawn on a card track of its own, filled only where it shows, so a hidden one is not decoded. `--selftest monitors <dir>` records a made-up 4K camera and two monitors at once (real ones when macOS has them and allows it, else made up) and counts lost pictures. `--selftest layouts` draws the layouts with two monitors.

*Instead of:* a quick screen recording with the face on. That is another recorder and another kind of take, and it can't start in the middle of one.

### 21. A stream is the Studio's call and the take's recording

Stream is Present with people in it (see [Stream](features/recording/stream.md)). There is one call system, the Studio's: a stream is a room that OpenCam makes and uses again (`StreamFlow`), so the door, the guests' own recordings and their transfer are the same code. There is one recording, the take's. Present only changes how it is shown.

The call is a web page in WebKit, and WebKit slows pages it thinks nobody sees. Measured with a hidden app on 2026-12-28: a page in a hidden window runs its timers at half speed or less and draws nothing. In a panel with `canHide = false`, also a see-through one, it runs at full speed. So while you present, the call's page is always in a window that stays, moved there before OpenCam's window hides.

*Instead of:* a call of its own inside Present, which would be a second door, a second recorder and a second set of files. Or inviting only from a room of the Studio, where one has to know beforehand that somebody comes.

### 22. A cover for a key is on the screen file's picture

Keys and passwords found in a screen recording (see [Keys and passwords](features/editing/keys.md)) are kept by the screen file they show in, in that file's own time, as fractions of its picture. The covers are drawn on that picture before the layout, crop, zoom or cut, so they are right in every one of them, and in the parts added later. They are in the take's edit apart from the timeline, so Undo never uncovers a key. The recording is never changed, and what the text says is never saved.

Still pictures use the same reading and rules. Footage runs the installed app with `--cover-keys`, which opens no window, because it is a Python tool and Vision is not. It reads `OpenCamCoversKeys` in the app's Info.plist first: an older app doesn't know the option and would open its window.

*Instead of:* a mask like the ones drawn by hand. That is in the finished frame and in the edit's time, so it would have to follow every layout, move and cut.

### 23. A desk is a screen that a camera films

A second camera that films a desk or a whiteboard is one more screen (see [Desk and whiteboard](features/recording/desk.md)). `SceneModel` gives it a `ScreenCapture` with a number of 1 or more, and the pictures of the second camera go into that instead of a monitor's. So the layouts, the number keys, holding still pictures, the row in the editor, the raw package and what happens after a crash are the screens' own code. Its number is never 0, as `screen:0` can be another file at another size, with a crop of its own.

Straight, turned and easier to read is a value, `FilmedScreen`, and one function draws it, `FilmedPicture.draw`: on the live picture, in the editor and in the export. The covers over keys are drawn on the file's picture first.

*Instead of:* camera 2 with a big layout. Camera 2 has its place in `angles`, its own switch, and no part in a layout with one person, so all of that would have been made a second time. Or writing the straightened picture to the file, which can't be undone.

### 24. One gate ends a take

Whatever wants to end the take that runs, a button, a key, quitting, sleep or a program, calls `AppModel.end(_:by:)` in `TakeEnding.swift` with its reason. `TakeEnd.rule(inRoom:)` says whether that ends it, asks first, or only pauses. The functions that really end it are called from that file only, and `TakeEndingTests` reads the sources and fails on any other caller, so a new button can't skip the question. The list of reasons is in [Basic controls](features/recording/basics.md#how-a-recording-ends).

Going to another page while a take runs changes `looking`, not `room`: the take's page stays in the window, out of sight, with the call's web page in it, so nothing of the take or the call is taken apart. A closed window is hidden the same way.

A device that goes doesn't end the session. `TakeDevices` decides what to do, and `TakeClock` goes on counting on the Mac's clock when the session loses the device that kept its time, so a take stays one file with one timeline.

*Instead of:* a check at each button. There were more than twenty places that could end a take, and each had its own idea of when to ask.

### The floating chat, and people on the picture

There is one `ChatModel` and one window for it, `FloatingChat`, made when a call starts and closed when it ends. It is a `SnippetPanel`, like the windows of presenter mode, so it is left out of recordings and of a shared screen in the same way, and takes keys only after a click in its line. The buttons in the Side panel and in the pill only open and close it. `ChatPlaces` holds the sums: where it is, kept as parts of a monitor and per set of monitors, and always inside one.

A little ball is `ball` on a card (`Balls.swift`), so the preview, the editor, the export and the guest's page all draw it from the same `SceneLayout.places`. Moving, shrinking and hiding are one more layout at that moment in `SceneFile.changes`, never a change to anybody's recording. In presenter mode each face is also a window of its own on your monitors. It says in the layout where it is, so hiding one takes them off the monitor and out of the video together.

### Shared camera preview

`PreviewArea` uses `CameraSurface` on Home and Record. The native `PreviewNSView` and its capture session stay alive; only the active host attaches the view. `PreviewHost` takes it only when `AppModel.previewAtHome` says its screen is showing, and looks again on every change of the model, because SwiftUI updates the screen being left after the new one has the view. `CameraControls` and the draggable inline `CameraPanel` belong to the frame. Record metadata and script controls live in their respective components. CaptureEngine offers every connected, non-suspended camera the person has not hidden (`CameraFacts.pick` chooses), excluding the notebook camera when its lid is closed. In the idle visible preview AppModel retries a silent camera after allowing the engine its format fallback. PreviewCameraChoices offers the available cameras directly and reuses the existing second-camera capture. Full screen (`FullPicture`) is one more `StageLayout` state with that same view in it, so it never touches the session or a recording.
