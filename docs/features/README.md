# Features

How each feature is meant to feel, and why it ended up that way. One page for each, grouped the same way as the How to card in the app.

| Looking for | Read |
|---|---|
| How to use a feature | The How to card in the app, or [the same words here](../CAPABILITIES.md#how-to-use-it) |
| How it must behave, and why | These pages |
| How the code works | [ARCHITECTURE.md](../ARCHITECTURE.md) |

**Recording:** [Meetings](meetings.md) · [Basic controls](recording/basics.md) · [Camera records to its own card](recording/own-card.md) · [Screen sharing](recording/screen-sharing.md) · [Desk and whiteboard](recording/desk.md) · [Hide apps and windows](recording/hide-from-screen.md) · [Present](recording/present.md) · [Stream](recording/stream.md) · [Quick screen recording](recording/quick-screen.md) · [Studio](recording/podcast.md) · [Reading a script and Follow Voice](recording/teleprompter.md) · [Marking mistakes](recording/marks.md) · [Notes while you record](recording/notes.md)

**Editing:** [Editing basics](editing/basics.md) · [Rearrange the editor](editing/layout.md) · [Versions](editing/versions.md) · [Arrange](editing/arrange.md) · [Add to a take](editing/add-to-a-take.md) · [Replace the picture](editing/replace-picture.md) · [Two camera angles](editing/angles.md) · [Fix Stretched Picture](editing/fix-stretched-picture.md) · [Items](editing/items.md) · [AI instructions and learning](editing/ai-instructions.md) · [Transcript](editing/transcript.md) · [Frame expansion](editing/rooms.md) · [Blur](editing/blur.md) · [Keys and passwords](editing/keys.md) · [Notes](editing/notes.md) · [Color](editing/color.md) · [Sound](editing/sound.md) · [Script](editing/script.md) · [Overlays](editing/overlays.md) · [Captions](editing/captions.md) · [Layers](editing/layers.md) · [Agents](editing/agents.md)

**Jobs:** [Jobs](jobs.md)

**Saving:** [Takes and projects](saving/takes.md) · [Import](saving/import.md) · [Export](saving/export.md) · [Training data](saving/training-data.md)

**Before you record:** [Home, Ideas, Skills and Styles](ideas.md) · [Rough take](rough-take.md)

**Library:** [Library](library.md)

**Everywhere:** [The window](window.md) · [Add-ons](add-ons.md)

**The whole list, one line each:** [FEATURES.md](../FEATURES.md)

## Where they stand

"Tested" here means automated tests and generated video. Line by line: [CAPABILITIES.md](../CAPABILITIES.md). What changed, by version: [CHANGELOG.md](../../CHANGELOG.md).

| Feature | Tested | Not checked yet |
|---|---|---|
| Basic controls | Recording, pausing, muting, crash recovery. Used for real takes | Restart and Cancel with a live camera |
| Camera records to its own card | The black picture, which takes wait, which clip is offered | A real take with a real camera |
| Screen sharing | Files, layouts and export | Capturing a live screen, the Layout row with a mouse |
| Present | Starting in a take and with none, one and several monitors, the three ways, following the mouse, one unplugged, your face in the layout, Back, stop, pause, the keys, the menu, no permission, in a call, and the editor and export, with made-up monitors | Two real monitors with a real camera, dragging by hand, full screen, what the lines and several recordings at once cost |
| Quick screen recording | The sums for areas and displays, a still screen, pause, mute, saving as a take, the MP4, your face in it, X and its answers, Put it back, going on in the same recording, saving before quitting, with made-up pictures and sound. A real screen, with another area picked in the middle | A real camera, macOS's own picker, dragging the video into another app, Continue as a screen recording by hand |
| Studio | Every layout exported in every frame, undo, markers saved, a guest who joins in the middle of a take | A real call, two live cameras side by side, the Layout row with a mouse |
| Reading a script, Follow Voice | Finding your place | Real speech |
| Marking mistakes | All marks, words from a recording | Words from a live mic, dragging marks with a mouse |
| Notes while you record | Typing, keys and clicks in the card, saving, after a crash, into a take | A real take with a camera |
| Two camera angles | Adding by sound, switching a part or from the playhead, export, raw package, undo, save | Switching with a mouse, a moved part with its own cameras |
| Color | Palettes, per camera, per part, undo, save, the held key, no new player while it plays | How it looks with the real color engine, dragging by hand |
| Sound | Picking, strength, undo, save, rename, delete, use for new takes, the raw package, the cache | How it sounds by ear, the held key by hand |
| Editing basics | Cuts, undo, playing, clean voice | Dragging with a mouse |
| Rearrange the editor | 8,000 made-up moves in a row, each layout in the smallest window and a large one. Dragging, Esc, handles and VoiceOver with made-up mouse moves, saving | Dragging with a real mouse, the menu by hand |
| Versions | Saving, switching, renaming, deleting, damaged files, which recordings stay, in the editor and in both kinds of folder | Clicking through the menu and the questions by hand, Claude's tools with the app open |
| Arrange | Moving, copying, trimming, hiding cuts, playing, raw package | Using a real mouse, and how it feels |
| Add to a take | Saving, playing, export, where the new part goes | Recording with a live camera |
| Items | Selecting, changing and deleting several | Clicking through it by hand |
| Transcript | One real take, cutting and finding words | Selecting words with a mouse |
| Blur | Export, live picture, changing several | Drawing by hand |
| Script | Editing and saving | Editing during a live recording |
| Agents | Reading, suggesting, cutting, undo | Real use with Claude |
| Jobs | The limits, the queue, stopping, quitting, a crash, questions, changes, with a made-up Claude. One tiny job with the real one | A real video made by a job, clicking through the pages |
| Takes and projects | Renaming, moving, projects, Trash | Typing a new name in the editor |
| Captions | Adding, places, colors, splitting, taking a word out, order, undo, in the preview and an export | Clicking through the menus by hand, a real take |
| Library | Reading, searching, changing, moving and deleting, against a made-up Footage and once against the real one with a made-up library. Playing from a moment and from a preview | A real card and the link that opens the app, clicking through it by hand, a library of thousands of clips |
| Import | Copying, sound, reading Footage's list, one real 4K camera file | Dragging files in with a mouse |
| Replace the picture | Matching made-up sound, playing, undo, raw package | A real take filmed by two cameras |
| Export | Video, voice and raw package files | Opening a raw package in other programs |
| Training data | Where each AI feature writes, moving the old places in, export, clear, the README | Show, Export... and Clear... by hand |
| Home, Ideas, Skills and Styles | Reading, saving, two programs at once, conflicts, linking takes, which parts show | Clicking through it by hand, a real take from an idea, jobs and library clips |
| Add-ons | Adding, a wrong file, cancel, no internet, a full disk, removing, taking Clear voice from an older app, a first transcript, an export without it, the first-open page, guest calls on and off | A Mac that has never seen the program, an Intel Mac, clicking through it by hand |
| The window | Six sizes, editor and recorder | Long camera names and a live take in the smallest window |

Not built yet: a second mic, more than two cameras, titles and effects, joining old takes, streaming, cloud upload.

## When you change something

Change its page in the same commit. Fix the rules, and add a line to Decisions with the date, what was wrong and what changed. Leave old decisions there: they say what was already tried.
