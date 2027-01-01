<img src="docs/images/icon.png" width="112" alt="The OpenCam icon: a glass camera on a blue to orange sky">

# OpenCam

![OpenCam](docs/images/film-title.jpg)

**Cut mistakes while you record.**

You sit down to film a two minute video. You flub a line, say it again, lose your place, say it again. Now you have twelve minutes, and the two good ones are somewhere inside.

![You just wanted to make one video.](docs/images/film-takes.jpg)

So you open an editor and watch all of it again, just to find the mistakes you already knew about when you made them. That's most of the work in editing a talking video. It isn't creative. It's taking things out.

OpenCam takes them out as you go. Flub a sentence, press `X`, say it again, keep talking. When you stop, the bad ones are already cut. One click finds the pauses, the ums and the lines you said twice.

Why on earth do we have to spend so much money to record ourselves? You have an iPhone and a mic. The basics of getting a good video out should be free. So this is a free recording studio for your Mac, with no subscription, and your recordings are saved on your own computer.

It aims to replace the apps you'd pay for to record yourself or your screen, like Screen Studio and Loom. It doesn't do everything they do: there are no share links, automatic zooms or cursor effects.

![A take in the editor. It found two lines that were said twice, and kept the last try of each.](docs/images/editor.jpg)

## What's new

- **Choose a model for each plan.** Open Settings → AI → Connections. Check which tasks follow each plan and override individual choices.
- **Live overlays.** Describe an edit in the Cutting room and click Start live edit. Follow Claude’s reported steps, move layers as they arrive and send changes to the same job.
- **Refine your overlays.** Save your style, select ideas and ask for revisions. Your drafts and conversation stay with that version. Review the changes before starting the job.

- **A new look.** Record in one room, cut in the other, with every take as a card. Pick a wallpaper, or use your own picture.
- **You don't lose a take.** If the app crashes, the camera freezes or the Mac goes to sleep, it's saved up to that moment.
- **Frame expansion for vertical videos.** Your take stays vertical, with the bigger scene painted above and below you.
- **Overlays.** Open AI Overlays beside the picture. Pick a time and a prompt, or write your own instructions. Review suggestions as they arrive and choose which overlays to make.
- **Recording and versions.** Name and file a take when you stop. Save versions and compare them side by side before switching.
- **Scripts in threes.** Say what the video is about, get three versions, pick one and read it.

Every version is in the [changelog](CHANGELOG.md).

## What it does

Start a meeting from Meetings or Studio. Copy the link or pick recent invitees and send an invitation.

Use Feedback to queue a bug or idea for the optional nightly service and track the result in OpenCam.

In the Cutting room and All footage, compare takes by date, saved words and cut time. Hover to preview silently, mark picks or passes and tag a group. Pin favorites, drag recordings into projects or stack alternate takes under a shared name. Resume an edit or choose New shoot to record separately.

In the Cutting room, [Edit with skill](docs/features/editing/basics.md) attaches the open take to your selected Claude or ChatGPT plan. Use Edit to tighten a cut, make a short or add overlays. Choose a skill, describe the edit and review it before starting.

Every saved take becomes a [meeting](docs/features/meetings.md) with the original files, a speaker-labeled transcript and editable notes. Online summaries require permission.

### Record it once

Hover over the preview to choose camera, mic, Picture, screen and frame. Name your take and pick its project in the bar above; script actions are in the script header.

![Recording. The red part was scrapped, and the dashes show what X would cut next.](docs/images/record.jpg)

- **Scrap.** Press `X` and the sentence you just flubbed is cut. Press it again for the one before.
- **Go back and fix it.** Pause, play it back, record over a part, then carry on. If a take ends early, Continue Recording lets you reconnect and append to it, or Go to Cut opens it for editing.
- **Your take opens when you stop.** A bar says it's saved, and lets you continue it, record a new one, put it in a project (or start one from it) or put it in the Trash. Or stay in Record, if you make many in a row.
- **Teleprompter.** Read your script beside the picture or over it. It scrolls as you talk.
- **Script chat.** Ask about the script you have open, or for a better line. You see the old and the new words, and nothing changes until you say so. It is beside your words in the editor too, about the script of the take you are cutting.
- **Script writer.** Give it a link or your notes, and get a script to read. Rate it, and the next one is closer to how you talk.
- **Screen sharing.** Show a screen, a window or an app, and switch between it and you while you record, with one click on a small picture of each layout: side by side, one over the other, you in a small circle, only you or only the screen. Change your mind after recording: pick another layout, or drag, resize and crop your face and the screen on the picture. In vertical video, stack the screen above or below you, resize the panels, and reframe either picture.
- **Hide apps and windows.** Keep a password manager, a chat or one window out of what you share and record. Viewers see what is behind it. Password managers are hidden from the start. It takes effect within about a second.
- **Keys and passwords covered.** After you record your screen, OpenCam reads it on your Mac, covers the API keys, codes and passwords it is sure of, and asks about the rest. The covers are in what you export, drag or copy. Your recording keeps everything. It can miss things, so look before you post.
- **One Studio.** Record alone or with people, in the same place. Home has Record now, Enter studio and Open a room. The Studio has Record, Add screen, Open a room and, at the far right, a green Presenter mode, each with a line that says what it is, and a small moving picture when you rest the mouse on it. Your active rooms are under Studio at the left.
- **Floating controls.** Switch apps, minimize OpenCam or visit another page and the controls float until you return, even while paused. The window icon beside the timer hides Studio. Pause, mute, mark a moment or copy a screenshot from any app. End Session asks before saving. Leave Room is separate.
- **Add screen.** Select multiple displays or pick a window or an app, as many as four, also in the middle of a take. Each is saved as its own file.
- **Edit in one panel.** Switch tabs, choose an overlay style, review AI suggestions and preview alternate storylines. History groups repeated changes.
- **Switch views.** In the editor, click a layout under the video or press its number, including on takes with a desk camera. Click a Studio picture or a thumbnail above it. Presenter shows which inputs are recording. Choose Follow me, pin a camera or screen, or follow a speaker beside a screen. Drag a selection to the edge of the recording bar to scroll. In the editor, use Follow Recorded Mouse to switch among recorded screens after the fact.
- **Draw on the screen.** In presenter mode, click the pen by your face or press `Control+Option+D` in any app. The lines are in the video, and your guests see them.
- **Presenter mode.** One green button, on or off, also `Control+Option+F` in any app and also while you record. It records nothing until you click Record on the pill by your face. Choose a new session or an active room. Use Just me without a screen, keep current screens live when you return to Studio or add displays, apps and windows. OpenCam's window goes away: your face floats on a monitor in a circle, a square or a wide frame, and where you drag it is where it is in the video. With no camera connected, your screen and your voice are recorded. With several, each is saved whole, and the video follows your mouse, or shows them side by side or staggered. Turn it off and the screen and layout you had come back, and a take that is running goes on. In the editor, the View row shows where it was on, and changes the view of a part or of the whole take.
- **Rooms.** Open a room, copy its link or email it, and people come in from their browser, also in the middle of a take. Somebody new waits until you let them in. Somebody you let in before comes and goes while you are there. Studio reuses the same room by default. Saved rooms stay in Open a room, and only live rooms show in the sidebar. Leave keeps the link. Close room ends it and lets you save or discard the current take. Alone, use End Session to discard and close Studio. Confirm before it goes to Trash, then use Put it back to recover it. In presenter mode, people see the monitor you are on and float beside you. With your own guest page set up for mail, it sends the invite for you, and the addresses then go to your site and to [Resend](https://resend.com). Everybody in the picture can be made a little ball, moved or hidden while you record, and is still heard and recorded. The chat is a small window that floats over everything, to drag, minimize or peek into. A small glass pill by your face has the time, pause, stop and cancel, and an arrow opens the rest: the link, who is there, the shape of the faces and your screens. Up to four are in the picture at once, and everyone is heard and recorded on their own computer. Uses guest calls, so set those up first. One real session so far, before the last changes to rooms.
- **Quick screen recording.** Click OpenCam in the menu bar, or press `Control+Option+R` in any app. Drag over a part of the screen, or click a window or a whole screen, and it records. Add your face in a circle, your mic or your Mac's sound. Pick another area in the middle, and it goes on in the same video. When you stop, copy the video, drag it into a message, or open it and cut it like any take. Stopped too soon? Continue. The keys can be your own. It's new, and not tested with a real camera yet.
- **Full screen.** Press `F` and your picture fills the display, also while you record. Move the mouse for the buttons.
- **Up to six people.** Stack faces from the People panel or Presenter. Guests can choose a screen to share. Hover over Screens to compare shares and add each guest screen separately in the editor.
- **Recording with guests.** Each of you is recorded on your own computer, apart from the call, and theirs comes to your Mac while you talk. They see the screen you share, and pick their own camera, mic and view. Or record your Zoom, Meet or FaceTime call with your guest's voice on its own track, or add the video they made. Both share the picture, side by side, stacked, one big with the other small, or next to the screen you share. Change it with one key while you record. Put your watermark on the picture and your own background behind it. A guest can join in the middle. D marks a moment to come back to. Links need a free LiveKit account and a guest page of your own: [how to set them up](docs/CALLS.md).
- **Sources.** Pick the camera, desk or screen you want to feature. In a two-screen layout drag the divider to give one more room.
- **Two cameras.** Choose Add camera beside the mic, even mid-take. Pick the angle later with 1 and 2. Use the top bar to pause, resume or end. Choose Project > New Project… when saving to start a folder.
- **Your desk or a whiteboard.** Your iPhone films your desk from above, or a whiteboard, and it fills the picture with your face over it. Switch with the number keys while you record. A whiteboard is made straight and easier to read by itself, and you can change that later.
- **Dismiss notifications.** Click the x on any notification banner. The 4K reminder stays dismissed for the current camera and picture size.
- **Your camera's full picture.** It records at the camera's own size, with your mic in its own file, so nothing is lost before the edit. A separate mic comes before a camera's own mic, and a message tells you if the mic you chose isn't the one recording.

### Cut it without hunting for mistakes

![The Cutting room, with every take as a card](docs/images/cutting-room.jpg)

- **Posted videos.** Keep your current takes separate from work you finished. Mark a take as posted from the Cutting room, All footage or Finished videos, then find it in Done.
- **Projects.** Your takes sit in project folders across the top: a series, a client, a theme. Drag takes onto one to file them, or look at All Takes.
- **AI settings.** In Settings, AI, Connections, choose Default AI and set a model for each plan. Expand **Which model does each task use?** to check the result. Click **Use this plan and model for all text features** to reset individual choices for Clean up, Fillers and Scripts. Automatic plan fallback retries a usage limit once with the other connected plan through the same connection. Turn it off to keep requests on one plan.
- **Clean up.** One click cuts the pauses, repeats, ums and slips. You can see each one, and put back what you want.
- **Transcript.** Delete words to cut them from the video. Click a crossed-out word to restore it.
- **Timeline.** Cut, split, move, trim and duplicate parts. Press C to split everything where you are, or right-click the voice, the picture, a caption or a mask to split only that. Press H to hide cuts and scrub through what stays. Undo anything, even after you quit.
- **Versions.** Save the film as it is, try another cut, and go back and forth. Switching never loses anything.
- **Your own layout.** Drag the words, the picture, the timeline and the tools where you want them: side by side, on top of each other, or small at the bottom. The editor remembers it.
- **Insert, continue and record over.** Forgot a line? Add it where it belongs. Use the timeline + to return to the Recorder and add to the end with all your recording controls.
- **Bring in other footage.** Filmed on a real camera? Drop the file in. It's lined up by sound with the mic you recorded here.

Your recording is never changed. Every cut can come back.

### Find anything you filmed

- **Library backups.** In Settings, Storage, make a verified copy of the whole recordings folder on an external disk, in Google Drive or in a custom folder. Each run keeps earlier copies. [Restore a library](docs/features/library.md#how-to).
- **The Library.** Everything you filmed is there to play and search by what was said, even with the drive unplugged. Label, Location, Camera, Status and Sort are in one row. Select clips and click Export to copy their original videos to a folder. A take you continued shows and plays its full recorded length. The camera part is done by [Footage](Footage/README.md), which is in this repository. It copies what's on your card and describes it. Without it, you see your takes and finished videos.
- **Trash a take.** Click the trash can on the last take in the sidebar, or right-click an original take in All footage or the Cutting room. OpenCam asks first, and you can put it back from the Trash.
- **Plug in a card.** The Library opens and shows what is being copied. Never during a take.

### Make it look and sound good

![Tiny bedroom? What tiny bedroom? Frames from our launch film, to show the idea of Frame expansion.](docs/images/film-bedroom.jpg)

*The idea of Frame expansion, from our launch film. The office was made for the film. The app paints its own.*

- **Color.** Pick a look and see it on your own picture, or make one from a photo you like.
- **Sound.** Pick a sound and your voice is even and clear. Or match a recording of a voice you like. Clear voice takes the noise out from under your words, on your Mac.
- **Add only what you want.** Transcripts and Clear voice are add-ons. You see how big each one is, add it with one click, and remove it whenever you want. Guest calls can be turned on or off there too, with nothing to download.
- **Frame expansion.** Film in a corner and look like you're in a big office. AI extends the view from your camera, using your position and size to judge what fits. The room picture guides the style, so the laptop can be closed or left out and the mic can stay partly out of shot. It needs a KIE key, and a room costs about 25 to 50 cents.
- **Masking.** Hide a face, a name or a screen. It can follow what it hides, and it stays on it when you change the layout.

### Hand it off

![Notes on the picture say what goes where, and Claude makes it](docs/images/notes.jpg)

- **Export.** A finished video ready to post, at your camera's size, 1080p or 4K, or just the voice.
- **Separate tracks.** Save the camera, the screen, the mic or the transcript of any take on its own, exactly as recorded.
- **Raw package.** Everything you recorded with your cuts in place, for Final Cut Pro, DaVinci Resolve and Premiere Pro.
- **Notes.** Leave several instructions at the same moment and end each separately. You can also write notes while recording. Your editor gets a shot list, and the notes never show in the video.
- **Overlays.** Press W to write a note or click Suggest Notes for logo, graphic, headline and B-roll ideas. Click a timestamp to check the moment, then edit, approve or reject the idea. Make Approved Overlays shows only your picks. Check the plan and model before you click Start.
- **Layers.** What Claude puts over your take stays in pieces. Click one to move, trim, change or delete it, or take back everything Claude added.
- **Drop it in.** Drag a picture or a video onto your take and it shows there. Move it, resize it or trim it. Drop it where the take is split and it goes in between instead. Everything you drop is kept with the project.
- **B-roll.** Open your library beside the words and drag a clip onto a sentence to cover it. If nothing fits, have one made with AI. You see the likely cost first, and your own KIE key pays it.

### Use the AI you already have

- **Your plan or a free one.** Use the Claude or ChatGPT plan you already pay for, or a free model on your Mac.
- **Claude can do the editing.** Connect it, and it can read your takes and cut them. You see what it cut and why, and one button undoes it all.
- **Home.** Open it and your camera is on, with the mic level, until you turn it off. Click Record and it films right there. The last takes you edited are under the picture: one click opens one. See work, new library clips and ideas in the right panel, and ask Claude at the bottom. The preview retries available cameras automatically and offers direct choices of available cameras when it is off. A new camera or iPhone shows up by itself. Labeled Camera and Mic status controls offer device selection, camera off and mute. Wi-Fi, AI, active jobs and registered storage also show their status. Hover for immediate detail.
- **Ask about your footage.** Type a question on Home, like where you talk about coffee, and the answer is right there with the clips as pictures. Claude can only look.
- **Review AI work in Jobs.** Open a video and a run, then click a job to read its log on the right. Expand related jobs to compare attempts. Find a room expansion, transcript, script or background edit by process, tool or skill. See how many jobs used each tool and where it ran. Rate a job Good or Bad and explain why. Organize ratings in Training under Needs training, Current or Past.
- **Claude can work in the background.** Turn it on, attach a take, a clip or a file, and Claude makes things from it while you do something else. Jobs shows every step, every file and what it cost. It can't change a recording, post, or send for you. It needs Claude Code.
- **Rough take.** Talk an idea through in one go and click Rough take. OpenCam finds what is worth recording in it, one long take and a few short ones, and writes each a script in your own words. It reads it as Business, Educational or Point of view, or your own way, and you can change that. It uses your own Claude or ChatGPT, and only the words are sent.
- **Takes to record.** In Ideas, To record is a page of cards for the takes that came out of a rough one. Each has a script, a scratch pad, and links and pictures to show. Click a part of the script to hear how you said it the first time. A script keeps its older versions.
- **One studio folder.** Pick a place, and OpenCam makes the folders for your ideas, skills, styles and a log of every job. They are plain files, laid out the [ICM](https://arxiv.org/abs/2603.16021) way, so any AI you open the folder with knows what to do there.
- **You know what is sent.** Transcripts are made on your Mac. Clean up sends only words to the AI you picked, never the video. Describing footage sends its words and four stills to Claude, with the keys and passwords OpenCam finds in them covered first. Frame expansion sends a still from your take to KIE.
- **You know what it uses.** Bark and Whisper listen, Claude Sonnet describes your footage, and you pick the rest. [Every AI, what it's for and how to get it](docs/AI.md).

![Pick a wallpaper in Settings. It's never in your video.](docs/images/look.png)

Every feature, with a how to for each: [docs/FEATURES.md](docs/FEATURES.md).

## What it isn't

It's not a full video editor like Final Cut Pro. Here's how I use it. I record in here and get it to the most ideal raw footage for my editor. Then I send it out to them, and they handle it.

The man in these pictures isn't real. He was made with AI for our launch film. The app around him is the real one.

## The keys

You can do all of it without the mouse. In the app, click How to for what every button does.

<details>
<summary>Show the keys</summary>

| Key | Does |
|---|---|
| `R` | Record at your camera's own size |
| `Space` | Pause and resume, all in one video |
| `Cmd+.` | Stop and save. The take opens, ready to edit |
| `Cmd+R` | Restart: throw this try away and go again |
| `Cmd+Delete` | Cancel: stop and don't keep it |
| `E` | Go back and edit, right now |
| `1` to `9` | While you share a screen, the layouts in the row above the buttons: just you, your screen over you, you over your screen, side by side and more. Add or remove a screen at any time, even while recording |
| `M` | Mute the mic |
| `X` | Scrap: mark the sentence you just flubbed (again and again for the ones before) |
| `I`, `O` | Mark a longer bad part, start and end |
| `K` | Star a good moment |
| Double-click the picture | Write a note there, for the edit. Recording goes on. With a vertical screen share, Option-double-click instead |
| `B` | Go back a line in your script and mark the bad try |
| `Cmd+Z` | Undo the last mark |
| `Option+Left`, `Option+Right` | Move the mark you just made (add `Shift` for its end) |
| `Cmd+N`, `Cmd+E`, `Cmd+O` | Write, edit or open a script. Double-click a line to edit it, even while recording |
| `T` | Teleprompter at the side, in a box over the picture that you can move and resize, or off |
| `Up`, `Down` | Move the script a line |
| `+`, `-` | Teleprompter text size |
| `V` | Follow Voice: the script scrolls as you read, on your Mac only |

In any app, to record your screen:

| Key | Does |
|---|---|
| `Control+Option+R` | Pick what to record. While it records: stop and save |
| `Control+Option+P` | Pause and go on, while it records |
| `1`, `2`, `3` | While you pick: an area, a window or a whole screen |
| `Return` | Record what you picked |
| `Esc` | Take the area away, or close the picker |
| Arrows | Move the area a little. Add `Shift` for more |

Click a saved take to edit it:

| Key | Does |
|---|---|
| `Space` | Play and pause, with the cuts skipped |
| `I`, `O` | Cut from here to there |
| `C` or `S`, `Delete` | Split everything where you are, then delete the part you clicked |
| Drag a part | Move it. Drag its edges to make it shorter |
| `Cmd+D` | Duplicate the part you clicked |
| `H` | Hide or show the cuts |
| `Cmd++`, `Cmd+-`, `Cmd+0` | Zoom in, zoom out, show the whole take |
| `Cmd+Z`, `Shift+Cmd+Z` | Undo and redo |
| `Cmd+S` | Save a version |
| `?` | Explain what the mouse is on |
| `M` | Silence the voice and keep the picture |
| `N` | Record over it from where you are |
| `A` | Insert: split the take where you are and add a new part. Nothing is removed |
| `B` | Masking: hide part of the picture |
| `W` | Write a note on the picture |
| `U` | Show the original |
| `E` | Open the Recorder to continue from the end of this take, or click the + at the end of the timeline |
| `Left`, `Right` | One frame back or forward. Add `Shift` for a second |
| `X` | Cut the words you selected in the transcript |
| `1`, `2` | With two cameras: choose which one shows, for the part you clicked or from here |
| `\` | Hold it to see the picture without color, or with Sound open, to hear the voice without the sound |
| `R` | Back to the camera, for a new take |

Click a take's name to rename it. The panel at the right has Items, Transcript, Color and Sound. Items lists what was found to cut, masking, stars and more, one type at a time, and you can change several at once. My cuts, the ones you made, is a button next to Show cuts.

Marks are notes for your edit. Marks and edits never change your recording.

</details>

## What you need

- A Mac with Apple Silicon, on macOS 14 or newer (15 for transcripts)
- An iPhone, webcam or USB camera, and a mic
- Only to invite guests with a link: a free LiveKit account of your own, [set up once](docs/CALLS.md)

## Install

OpenCam used to be called Free the Cam.

1. Download the zip from the [latest release](https://github.com/theopenstudio/opencam/releases/latest) and open it.
2. Drag the app into your Applications folder.
3. Open it. macOS says it can't check the app, because it isn't signed with a paid Apple account. Click Done.
4. Open System Settings, then Privacy & Security. Scroll down and click Open Anyway. You only do this once for each version.

Say yes when macOS asks for the camera and mic.

To record your screen from the menu bar, macOS wants one more switch: turn on OpenCam in System Settings, Privacy & Security, under Screen & System Audio Recording (Screen Recording on older versions). The first time, OpenCam shows a button that opens that list. If it asks again after an update, click that button and turn it on again. Without it you can still record one window, with macOS's own picker.

OpenCam stays in the menu bar when you close its window. To quit it, choose Quit OpenCam there, or press `Cmd+Q`. You can turn this off in Settings, General.

### Or build it yourself

This gets you the newest version. The download is often older, so some of what's on this page may not be in it yet. You need Xcode.

```bash
git clone https://github.com/theopenstudio/opencam.git
cd opencam
scripts/bundle.sh
open ~/Applications/"OpenCam.app"
```

macOS may ask for the camera and mic again after you rebuild. If OpenCam is open while you build, it stays open and shows Update ready, restart when the new version is there.

### Get Footage and the AI tools

You can record and cut without any of this. To bring in your camera's card, and for the AI parts, run this from the folder you cloned. It shows what's missing and how big it is, and asks before it downloads anything.

```bash
scripts/setup-ai.sh
```

Only downloaded the app? Run this instead:

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/theopenstudio/opencam/main/scripts/setup-ai.sh)
```

Then sign in to Claude with `claude auth login`. [What each one is for](docs/AI.md).

## Where your videos go

`~/Recordings/Recorder/`, one folder for each project ([what's in it](docs/FORMAT.md)). Each take is a video, a separate WAV of your mic, and a small file with your marks and edits.

Pick a different folder in Settings. You can also choose what happens after each take:

- **Nothing:** it stays in that folder.
- **Copy to a folder:** a second drive, or a Dropbox, iCloud or Google Drive folder.
- **Run a command:** for your own storage system.

## Help build it

Found a bug? Open an issue. Fixed it? Send a pull request. `swift test` runs the tests.

- [How it's built, and why](docs/ARCHITECTURE.md)
- [How every feature works, and why it works that way](docs/features/README.md)
- [What gets saved on your Mac](docs/FORMAT.md)
- [Every feature, one line each](docs/FEATURES.md)
- [Everything it can do](docs/CAPABILITIES.md)
- [The AI it uses](docs/AI.md)
- [Footage, the part that reads camera cards](Footage/README.md)
- [What changed](CHANGELOG.md)

## Thanks

- [Underdog Bark 3.0](https://huggingface.co/FluidInference/bark-3.0-coreml) by Conway Research makes the transcripts. It's an add-on the app downloads when you ask for it, under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/).
- [FluidAudio](https://github.com/FluidInference/FluidAudio) runs it on your Mac (Apache 2.0).
- [DeepFilterNet](https://github.com/Rikorose/DeepFilterNet) by Hendrik Schröter takes the noise out for Clear voice, an add-on (MIT or Apache 2.0).
- [Whisper](https://github.com/openai/whisper) by OpenAI and [faster-whisper](https://github.com/SYSTRAN/faster-whisper) by SYSTRAN write down what's said in your footage (MIT).

## License

[MIT](LICENSE). Download it, change it, do whatever you want with it.
