# File format

Everything is plain files: JSON, QuickTime video and WAV sound. Other programs are welcome to read them.

Under Application Support/Free the Cam, Feedback.json is an array of notes with string id (UUID), date (ISO 8601 UTC), version, category and text. The optional feedback-results.json contains schema 1, updated and notes with id, state and optional version. Neither file belongs to a take.

The optional `<take>.meeting.json` beside a movie contains strings `notes`, `transcript` (timestamped speaker turns), `summary`, `provider` and `status`, an array of participant names `participants` and a Boolean `pending`. Files resolve from the take and its edit. SafeFile journals updates. Permission to send speech is local to the app and never travels with a project.

The optional scene file array `pointerHistory` stores transitions in source time. Each entry has `at` in seconds and an optional `screen`, the zero based capture number. A missing screen leaves the existing layout in effect. The history is independent of presenter focus and edits. Sampling skips pauses and stores no window identifiers, text or coordinates in this array. Older scene files omit it.

For two screens in the `monitors` layout, the optional scene field `monitorSplit` stores the first screen’s share of available space, clamped to 0.25 through 0.75. Without it the original layout applies. Focus uses existing scene changes. The editor’s Restore Layout shortcut is session-only.

## A project

```
Course.ftc/
  project.json            the project's id and name
  room.json               only for a room in the Studio: its links, guests and chat
  media/                  recordings, never changed
    REC_20261206_171430.mov          camera
    REC_20261206_171430.meeting.json meeting notes and processing state
    REC_20261206_171430.WAV          mic, 48 kHz, 24-bit
    REC_20261206_171430.screen.mov   screen, if there was one
    REC_20261206_171430.2.screen.mov a screen of another size, later in the same take
    REC_20261206_171430.monitor2.screen.mov   a second monitor, recorded at the same time as .screen.mov
    REC_20261206_171430.monitor2.2.screen.mov the second monitor at another size, later. A desk or a whiteboard that a second camera films is a monitor here too: see `filmed`
    REC_20261206_171430.monitor3.screen.mov   a third monitor, and so on
    REC_20261206_171430.pointer.json where the pointer was and what was clicked, if a monitor was recorded
    REC_20261206_171430.chat.json    what was written in the call's chat during the take, if anything was
  takes/
    REC_20261206_171430.json         the take's document
    REC_20261206_171430.progress.json  posting status, review plan, rating and local tags
  exports/                finished videos, numbered, never replaced
  guests/                 what guests on a call sent, by take and guest (1.100)
  cache/                  safe to delete
```

Takes with no project are in `Inbox.ftc`, which the app shows as Unsorted. A project is an ordinary folder that you can copy or back up.

While a take is being recorded, a hidden `.recording_<take>.json` is in the recordings folder, beside the projects. It has the movie's path, the camera and mic, the second camera's file and its time against the take, the take it goes into, the notes written on the picture so far (`notes`, as in the take's timeline), and which app on which Mac is recording it (for disks that can't lock files). It is gone once the take is saved. One that is left over is a take that was cut short: the app finishes it at the next start, so leave it there.

## The pointer

`<take>.pointer.json`, beside the movie, has where the pointer was and what was clicked while a whole monitor was in the take, so zooms and highlights can be made later. The pointer is in the screen's video too, as before. `schema` is `freethecam.pointer/1`. A take with no monitor in it has no such file, and neither has one of a shared window or app, a quick screen recording, or a take from before it was there. The take opens the same without it, also when it can't be read. It has no keys, no text and no window names. A click on OpenCam's own windows isn't in it: they are left out of the video. It is not in the take document's `media`, so older versions still read the document.

```json
{
  "schema": "freethecam.pointer/1",
  "screens": [{"n": 0, "from": 0, "to": 42.5, "w": 1920, "h": 1080}],
  "moves": {"t": [1.017, 1.033, 6.2], "n": [0, 0, -1], "x": [0.5, 0.5042, 0], "y": [0.25, 0.2556, 0]},
  "events": [
    {"t": 2.4, "k": "down", "n": 0, "x": 0.5042, "y": 0.2556, "b": 0, "c": 1},
    {"t": 2.5, "k": "up", "n": 0, "x": 0.5042, "y": 0.2556, "b": 0, "c": 1},
    {"t": 3.1, "k": "scroll", "n": 0, "x": 0.5042, "y": 0.2556, "dx": 0, "dy": -48}
  ]
}
```

Times are the take's: seconds from the start, with pauses left out, to the millisecond. `n` is which monitor, as the screen files are numbered: 0 is `.screen.mov`, 1 is `.monitor2.screen.mov`. `x` and `y` are fractions of that monitor from its top left, 0 to 1.

| Key | What it is |
|---|---|
| `screens` | Each stretch a monitor was recorded: `n`, `from`, `to`, and its size in points, `w` and `h`. One that goes and comes back, or changes size, has another entry |
| `moves` | Four lists of the same length, one place in each for a sample. Up to 60 a second, and only when the pointer moved more than half a point. An `n` of -1: it left every recorded monitor, and nothing about it is kept until it is back. Between two samples at most 0.1 s apart it moved from one to the other; further apart, it stood where the first says |
| `events` | In order of `t`. `k` is `down`, `up` or `scroll`. Of a button, `b` is 0 left, 1 right, 2 another, and `c` how many clicks, 2 for a double click. A scroll is one entry for a whole burst (less than 0.25 s between its steps), with where and when it began, and `dx` and `dy` added up as macOS gave them |

Only what happened over a recorded monitor is there, so a drag that ends elsewhere has no `up`. Clicks on OpenCam's own windows are there too, though those windows are not in the screen's video.

While the take records, `<take>.pointer.log` gets the same things a line at a time, at least once a second: `s n from w h` (a monitor comes), `e n to` (it goes), `m t n x y`, and `c t kind n x y button count dx dy`. Stop makes the `.json` from it and removes it. A take that was cut short gets its `.json` at the next start, ending where the video ends. In a raw package both are in `Pointer/`.

## The chat of a take

`<take>.chat.json`, beside the movie, has what you and your guests wrote in the call's chat while the take ran. `schema` is `freethecam.chat/1`. A take where nothing was written has no such file. What is written outside a take is only in the room (`room.json`, which also still keeps all of it). A take that was recorded alone and gets people in the middle has its chat from then on. Like the pointer file it is not in the take document's `media`.

```json
{
  "schema": "freethecam.chat/1",
  "lines": [
    {"t": 12.4, "at": "2026-12-28T15:02:11Z", "from": "guest-4f2a", "name": "Sam", "text": "Can you hear the fan?", "only": false},
    {"t": 15, "at": "2026-12-28T15:02:14Z", "to": "guest-4f2a", "name": "Ariel", "text": "A little", "only": true}
  ]
}
```

`t` is the take's time, as in the pointer file: seconds from the start, with pauses left out. A line written while the take was paused has the time it is paused at. `at` is the clock time. `from` is the guest who wrote it, missing when it was you. `only` is true for a private line, between you and one guest: the one in `to` when you wrote it, the one in `from` when they did. The words are as other people wrote them, only without control characters and at most 1000 characters. It has names and private messages in it, so look before you pass a take on. In a raw package it is in `Chat/`, without the private lines.


`schema` is `freethecam.project/1`. Also `id`, `name` and `created_at`.

## room.json

A project with this file is a room in the Studio. `schema` is `freethecam.room/1`. Times are ISO 8601.

| Key | What it is |
|---|---|
| `id` | The call server's name for the room, `oc-` and 16 hex digits |
| `made`, `last`, `closed` | When it was made, when you were last in it, and when you closed it |
| `state` | `active`, `closed`, or `deleted`: off the list, with its recordings still in the project |
| `studioName` | Optional since 1.149. Reuse this Studio room while its project still has this name. Older and explicitly named rooms have no marker. |
| `stream` | `true` on the room OpenCam made for Stream, before 1.132. It is an ordinary room now and counts toward the five. Nothing writes it any more |
| `link` | The room's one link: `id` (8 letters, a part of the link), `made` and `until`. The link itself isn't saved: it is made again from this and the secret in the keychain. Missing until the first Copy Link |
| `oldLinks` | The `id` of each link that New Link replaced, so whoever still comes with one is told |
| `link.shared` | `true` once somebody came with the long form of the link, since 1.132. By that link nobody comes in without a click any more |
| `guests` | Whoever was let in by the room's link: `identity` (who they are in the call), `name`, `number` (the 2 of Guest 2), `joined` (first let in), `email` (when the site or an invite said it) and `link` (the id of the link they came by). Only somebody whose `link` is the current one comes back in without a click |
| `people` | Everybody on the room's list by email, since 1.132: `email`, `name`, `invited` (when an invite last went out), `turn` (which time round they are on the list: it goes up when they are taken off, turned away or removed, and with a new link, and an invite of an earlier turn lets nobody in by itself), `off` (when you took them off) and `opened` (for each invite that was used, its id and the `identity` of the first browser that opened it) |
| `refused` | The `identity` of each one you turned away or took out. They wait until you let them in |
| `invites` | Personal links from before rooms had one link: `guest`, `email`, `name`, `sent`, `until`, `joined` (first let in) and `ended` (you ended their link). Nothing adds to it any more |
| `chat` | What was written: `at`, `from` and `to` (a guest, or missing for you and for everyone), `name`, `text` and `only` (between the two of you) |
| `events` | The session log, oldest first. It is only ever added to. Missing in a room from before it was kept |

Each of the `events` has `at` and `kind`. Where it applies it also has `who` (the guest, as in `guests` or `invites`; missing for you), `name` (what they called themselves then), `take` and `why`. No link, key or secret is in it. A `kind` that isn't known here is kept as it is.

| `kind` | What happened |
|---|---|
| `entered`, `exited`, `closed` | You went in, went out, closed the room |
| `asked`, `let_in` | A guest waited at the door, and you let them in |
| `turned_away` | `why` is `you` (Deny), or for a personal link `email` (not the one you invited) or `link` (it has ended) |
| `joined`, `left`, `removed` | A guest came into the call, went, or was taken out by you |
| `reconnected` | A guest was back in the same visit of yours. With no `who`, your own connection was back |
| `weak` | Pieces of a guest's sound or picture were missing in the call |
| `record`, `pause`, `resume`, `stop` | The take, in `take`. A stopped one that was thrown away has `why` `thrown` |
| `screen_on`, `screen_off` | You shared your screen, or stopped |
| `arrived`, `missing` | All of a guest's own recording of `take` was here, or the call was over and some of it wasn't. `arrived` can come after `missing`, when the rest came another day |

It has your guests' names and email addresses in it. Take it out before you give the project to somebody else. A `room.json` that can't be read is left as it is. Every key added in 1.132 is optional: a room from before opens as it is, and an older OpenCam reads the file and leaves those keys out when it next writes it.

## The take document

`schema` is `freethecam.take/1`. All times are seconds from the start of the recording, with pauses left out.

| Key | What it is |
|---|---|
| `id` | The name of the take |
| `media` | Each file: `role` (camera, mic or screen), `file`, `bytes`, `fingerprint`. Every monitor has the role `screen`, so older versions still open the take; the file's name says which one it is |
| `recording` | What happened while recording, as it was. `schema` is `recorder.take/1` |
| `edit` | What was changed later. `schema` is `recorder.edit/1` |
| `scene` | Frame shape and layout changes. `schema` is `recorder.scene/1`, or `recorder.scene/2` with an `arrangement` in it |

Any of them can be missing.

**fingerprint** is the SHA-256, in hex, of three things in a row: the file's size in bytes as text, its first megabyte (1,048,576 bytes) and its last. A file smaller than a megabyte counts twice.

**recording**: `started_at`, `duration_s`, `video`, `audio`, `camera`, `script`, `segments`, `mutes`, `line_times`, and `marks`. A mark is `{"type": "cut", "start", "end", "reason"}` or `{"type": "keeper", "at"}`. `splits`, optional, new in 1.47: points where the take was split while recording, in seconds. The editor starts its `timeline.splits` from them. `removed_marks` and `removed_splits`, optional, new in 1.47: marks and splits taken away while recording, kept so nothing is lost. A removed cut opens in the editor as a cut that is off. Files without them are fine. Older versions ignore `splits`, `removed_marks` and `removed_splits`, and may drop them when they save the take's document.

A take from the Studio also has `studio`: `"podcast"`, and `markers`: moments marked while recording, in seconds, sorted. Both are optional and new in 1.100. `reactions`, also optional and new in 1.100: what was sent with React while recording, each with `at` in seconds, `emoji`, and `from`, the guest's name, missing when it was you. After Stop each one is also a `picture` layer in `timeline.layers`, and that is what is drawn. `shown`, optional and new in 1.100: the banners, logo, overlay and pictures that were over the picture while recording, as layers (see Layers), a banner as a `caption`, a sound that was played as a `sound`, and the rest as a `picture`. After Stop they are copied to `timeline.layers`, and those are what is drawn. Other takes are written as before.

**edit**: `title`, `timeline` and `more`. Also `finds` (new in 1.35): what was looked for in the transcript already, so it is not asked twice. `finds.local` is a fingerprint of the transcript's words (a hash of the text, not the times) when repeats, slips and fillers were found on this Mac. `finds.ai` is the fingerprint when a model that reads found repeats and slips, and `finds.by` is which one, like Claude plan. A look made on other words is out of date and is done again. What was found is kept in `finds.cuts`, as cuts with `on` false and a `hint`, so undo never takes one away (older files keep them in `timeline.cuts`, which still works). `finds.joins` (new in 1.36) is a fingerprint of the words, the parts they are in and where recordings went on, for the last look at where added parts meet the recording. Finds made there are in `finds.cuts` like the others, with `hint.join` true, so a look at joins replaces only those. Older versions ignore `finds` and may drop it when they save, which only means the look is made again. It is not part of undo. `timeline.declined`, optional, is a list of `{start, end, why}` for finds the person said Don't cut to, where `why` is the kind as in a cut's `why` (Repeat, Filler, Pause, Clean up). Those are not found again. It is part of undo. Files without it are fine.
- `timeline.cuts`: each has `id`, `start`, `end`, `why` and `on`. If `fill` is there, `fill.parts` of the recording named `fill.file` plays in place of the cut. When `start` equals `end`, the fill is added there. Fills added at the same point play in the order they are listed. When `fill.file` is `.`, it is part of this same take, moved or copied, and its times are this take's. When it starts with `library/`, it is the clip with that id in the footage library, and with `made/`, it is `made/<job>/<file>`: a file in that job's assets, or in the project's own when the job is `you`. `why` is then its name. Versions before 1.90 leave such a part out. `fill.whole` is the stretch it was made from.
- `timeline.quiet` is where the voice is silenced. `splits` and `stars` are points.
- `timeline.voiceSplits` and `timeline.pictureSplits`, optional, new in 1.134: points where only the Voice row or only the Picture row is split, in seconds. A point in `splits` is for both. They change nothing in the video.
- `timeline.dark`, optional, new in 1.134: stretches, as in `quiet`, where the picture is black. The voice and the layers go on. Older versions ignore these three, show the picture, and drop them when they save.
- `voiceOn`, `pictureOn`, `volume`, `clean` and `frame` apply to the whole take.
- `timeline.sound` is how the voice sounds: `{name, target, evenness, loudness, strength, adjust}`. `target` is the level in dB of each of 26 third-octave bands, 50 to 16000 Hz, that the voice is moved toward; `evenness` (0 to 1) is how much loudness is evened out; `loudness` is the aim in LUFS (-14 when missing); `strength` (0 to 1, 1 when missing) is how far to move toward `target`; `adjust` is `rumble`, `body`, `box`, `clarity`, `presence` and `air` in dB, each 0 when missing. It applies only when `clean` is true: a sound needs Remove noise, so with `clean` false the voice is as recorded and `sound` is kept for when Remove noise is on again. When `sound` is missing the voice is as recorded. A `target` that is not 26 numbers changes no tone. Values read from the file are held in range: `evenness` and `strength` 0 to 1, `loudness` -30 to -6, and each `adjust` -12 to 12; a value that is not a number reads as its default. Older versions ignore it and drop it when they save. New in 1.38.
- `timeline.clearVoice`, optional: true when the noise is taken out from under the words before Remove noise and the sound. It counts only when `clean` is true. When it is missing, the voice is made as before. A copy of OpenCam built without the program that does it plays plain Remove noise and keeps the field. Older versions ignore it and drop it when they save. New in 1.99.29.
- A cut with a `hint` was suggested. While its `on` is false, it is only a suggestion. A hint has a `reason`, and for something said several times `keep` (the stretch that stays) and `group` (shared by its tries). Since 1.13, `by` is the program outside the app that suggested it. Since 1.15, `done` is true if that program made the cut itself. Since 1.36, `better` is optional: a few words from the AI saying an earlier try was better. It changes nothing, and is dropped when the person picks a try. Tries at one line are grouped when the file is read, from the `keep` ranges, so the file has no new group structure and older versions ignore `better`. New in 1.11. Older versions show it as a cut that is off.
- A cut with `gone` was deleted: it isn't shown any more. With `settled`, what the fill replaced was deleted.
- `timeline.blurs`: each has `id`, `start`, `end`, `shape` (`box`, `round`, `oval` or `drawn`), `points` (a drawn shape's corners, as fractions of its box), `strength` and `feather` (0 to 1), `pixels` (squares instead of blur), `moves`, and `keys`. A key has a time, `at`, and a `box`: `x`, `y`, `width` and `height` as fractions of the frame from the top left. Between keys the box moves in a straight line. Two more can be there, new in 1.99.25:
  - `follows`, written the first time a layout under the mask changes: the layouts it was drawn over. `layouts` has the changes of each recording it is on, by file name, as in a take's `scene`, and `start` and `end` are the times it had then. What the mask covered in those layouts is what it covers in the layouts of now. `skip` lists the sources (`me`, `screen`) that have a mask of their own since, changed by hand. Without `follows`, or where the layout is the same, the mask is where `keys` says. A version before 1.99.25 draws it there always, and drops `follows` when it saves.
  - `grown`: how many times bigger what it covers is than when the mask was drawn, for a mask changed by hand after that. The blur is as much stronger.
- `timeline.notes`: words written on the picture for whoever edits it later. Each has `id`, `text`, `start` and `end` (seconds in the recording, like blurs: no `end` means until the take ends), `x`, `y`, `width` and `height` (fractions of the frame from the top left), and a tag that can be missing. `tag` is `photo`, `logo`, `headline`, `text` or `broll`. The newer ones, `screenshot`, `graphic`, `sound` and `zoom`, and `transition` since 1.85, are in `newTag` instead (new in 1.30), because version 1.28 fails to open an edit with a `tag` it doesn't know. Any other id is a tag the person added in Notes Settings (new in 1.33). A note can also have (new in 1.34) `link`, a web address (http or https) that is the article or photo to show, and `placement`, `full`, `beside` or `on` for full screen, beside the person and on the person. Both are left out when there is none, and `placement` missing means whoever edits decides. A placement this version does not know reads as none. Older versions ignore both keys. A Transition note can have `style` (new in 1.85), one of those in **Layers**. Missing: its words say it, or it is `bar-door`. It is saved in `newTag` too, and is kept as it is when its tag is deleted or not known, so the note keeps it. What a tag is called and means is not in the take: it is in the app's settings (below). `sized` (new in 1.94) is `true` when the person set the box's size, so it stays that size and longer words scroll in it. Left out otherwise. Older versions ignore it. They are never in an export's picture. New in 1.26. Older versions leave them out when they save.
- `timeline.layers`: what is laid over the take. See **Layers**, below. New in the version with ARI-643.
- `timeline.generalNotes`: free text about editing the whole video, one for each take (new in 1.33). Left out when there is none: the take then shows the template from the app's settings, and the first change the person makes saves their own copy here. An empty string is their own, and means none. Older takes load without it, and an older app version ignores the key.
- `timeline.flipped`: true when the camera's picture is flipped left to right. Screen shares aren't. New in 1.14.
- `timeline.pictures`: another camera's picture in place of the recorded one. For each recording's file name, a list of `file` (a video in `media/`), `offset` (seconds: the same moment in that video is the recording's time plus this) `sound` (its sound plays too), and since 1.8 `length` (seconds) and `from` (the file's name before it was copied). Since 1.10, `start` and `end` limit it to a part of the recording, in seconds. Versions 1.7 to 1.9 ignore them and show the wrong moment. The last one that covers a moment is used. Versions before 1.7 ignore this.
- `timeline.angles`: a second camera's files, in the same form as `pictures`, for each recording's file name. They play only where `angleRanges` says, and never bring their own sound: the voice stays the take's own mic. New in 1.27. Older versions ignore it and show camera 1.
- A camera 2 recorded live is `<take>_cam2.mov` beside the take, with a take document of its own and `partOf` set to the take. It has no sound file. `offset` is worked out from the first frames of both cameras on the same clock. New in 1.28.
- `timeline.guests`: the other people in a podcast take, in order. New in 1.100, missing when there are none. Each has an `id` (also in the layouts, as `guest:<id>`), a `name`, `voices`: the files with their voice for each recording's file name, in the same form as `pictures`, and `pictures`: the files with their picture, the same way, or missing when they are on the shared screen. Optional: `volume` (0 to 2, 1 if missing), `muted`, `quiet` (a list of `start` and `end` in the take's time where only they are silent), `clean` (Remove Noise), `sound`, and `color` (new in 1.140: which of the chat's colors they had in the call, a number from 0, missing when not known). Their files count as used by the take. Older versions ignore it and play only your voice.
- The voice of a recorded call is `<take>.guest-1.WAV` beside the take: 48 kHz, mono, as long as the take, with silence where nothing came.
- `turns`: who talks when, for each recording's file name: a list of `who` (`me` or a guest's `id`), `start` and `end`, in that recording's own seconds. They can overlap. Worked out from how loud each voice is. Nothing is cut by it. New in 1.100.
- `timeline.angleRanges`: for each recording's file name, a list of `start` and `end`, in that recording's own seconds, where camera 2 plays. Everywhere else camera 1 plays: the recording, or the file in `pictures`. A part that was moved or copied follows the recording it was made from. Camera 2's files count as used, for deleting and finding unused parts. New in 1.27.
- `timeline.grade` and `timeline.grade2`: the color of camera 1 and of camera 2, a **grade**. Missing: as recorded. A grade has `look` (a palette: `natural`, `golden`, `tealOrange`, `moody`, `film`, `pastel`, `earth` or `noir`, or missing), `intensity` (0 to 1, of the look and the LUT, 1 if missing), `lut` (a file name in the LUTs folder, below) and the sliders `exposure`, `contrast`, `highlights`, `shadows`, `warmth`, `tint` and `saturation`, each from -1 to 1 and 0 if missing. The order is LUT, then look, then sliders. A grade with no look and no LUT and every slider at 0, or with an intensity of 0 and no sliders, changes nothing. Color is only in what plays and in exports: the recording is never changed. New in 1.29. Older versions ignore it and show the picture as recorded, and drop it when they save. A look or a key this version doesn't know is left out.
- `timeline.gradeParts`: for each recording's file name, a list of `range` (`start` and `end`, in that recording's own seconds) and `grade`: a part's own color, which wins over `grade` and `grade2` there, whichever camera plays. A part that was moved or copied follows the recording it was made from, like `angleRanges`. A `grade` that changes nothing there means as recorded. New in 1.29.
- `timeline.shapes`: for each recording's file name, a list of stretches whose frames were stretched to the file's size, because the camera was switched to another shape while it was filmed. Each has `from` (seconds, in that file's own time, not the edited video's), `to` (seconds, missing: to the end of the file), and `width` and `height`: the shape the frames really had, such as 16 and 9, or 4 and 3. From `from` on, the frames are drawn at that shape and fill the frame. Missing: nothing is stretched. Left out when empty. An entry whose `width` or `height` isn't above zero is ignored, and so are keys it doesn't know. The recording is never changed. New in 1.31. Older versions ignore it and show the stretched picture.
- `timeline.room`: the room the take sits in: `id` (the room's id, see **Rooms**), `name` (its name when it was put on, shown if the room is gone) and `at` (the camera 1 time, in recording seconds, of the frame the room's light is matched to). Missing: no room. A room whose folder is missing is not applied. New in 1.38. Older versions ignore it and show the picture as before, and drop it when they save.
- `timeline.smooth`: how one layout becomes the next in the edited video, for the whole take. True: it glides there. False: it cuts. Missing: as recorded, which is `smooth` in the **scene** of the first recording in the take that has a screen or a scene (no scene there: it cuts). New in 1.101. Older versions ignore it and cut.
- `timeline.scenes`: layouts changed after recording. For each video's file name, a list of `changes` like those in **scene**, used in place of them, `arrangement` and `cards` included.
- `history`: `past` and `future`, the steps that can be undone and redone. Each has a `name` and the `state` (`timeline` and `more`) on the other side of it.
- `waiting`: recordings, as `file` and `length`, whose real picture is on a camera's own card. They need it until `timeline.pictures` covers them. New in 1.8.
- `partOf`: the name of the take this was recorded into.
- `more`: recordings that carry on after this one, as `file` and `length`. Their marks and splits are added to the host timeline at the preceding recorded length. A removed cut is carried over as a cut with `on` false. The part keeps its own recording file and metadata.
- With no `timeline`, the cuts and stars are the marks in `recording`.

**scene**: `frame` is `native`, `wide` or `tall`. Each of `changes` has `at` and a `scene`: a `mode` (`camera`, `overlay` or `background`) and a `box`, the center and width of what floats, as fractions of the frame from the top left. If `crop` is there (`[[x, y], [width, height]]`), only that part of the screen's video is shown, as fractions from its top left. `source` says which file of the first screen (`screen:0`) it is: 0, or missing, is `.screen.mov`, 1 is `.2.screen.mov`, and so on. Those are one screen at different sizes, one after the other. `source` and `crop` are only about `screen:0`. For the other monitors, `files` (optional, new in 1.119) is a list of numbers, the first for `screen:1` (0 is `.monitor2.screen.mov`, 1 is `.monitor2.2.screen.mov`), the second for `screen:2` (`.monitor3.screen.mov` and so on). Missing: the first file of each. With `fill` true, a screen behind the camera covers the frame and its edges are cut off. Since 1.99.3, an optional `stack` is the vertical split layout. Its `height` is the screen share of the frame height (0.12 to 0.88, missing means fit the screen’s aspect ratio within that range), and `screenPan` and `cameraPan` are points from -1 to 1 on each axis, left/top to right/bottom. Mode `overlay` puts the screen above the camera, and `background` puts it below. Each image fills its panel. Old takes without `stack` use the floating layout. Older versions ignore this key.

`smooth`, next to `frame` and `changes`, is true when the layouts glide into each other in the edited video (new in 1.101). New recordings have it. Missing or false: they cut, as before. `timeline.smooth` goes before it. The move itself is not saved: `changes` has only when each layout starts. Older versions ignore it and cut. Since 1.101 a take with a screen recorded beside it always has its scene saved, also when only `camera` showed. Before, a take in the `native` frame with only `camera`, not zoomed or moved, had none.

`presenter`, on an entry in `changes`, is true from that moment to the next one while presenter mode was on: a whole monitor in the picture, OpenCam's window away (new in 1.132). Missing: it wasn't. The editor marks those stretches on the View row, and can lay all of them out at once. Older versions ignore it, and drop it when they save.

`filmed` (optional, new in 1.138), beside `changes`: which of the take's screens a camera filmed, a desk or a whiteboard, and how each is looked at. Its file is `.monitor2.screen.mov` or up, never `.screen.mov`, at the camera's own size and as it was filmed. Each has:

| Key | What it is |
|---|---|
| `screen` | Its number: 1 is `screen:1` |
| `kind` | `desk` or `board`. One that isn't known is shown as a desk |
| `turns` | Quarter turns to the right, 1 to 3. Missing: none |
| `corners` | The four corners of the board in the picture as filmed, `[x, y]` as fractions from its top left: top left, top right, bottom right, bottom left. Missing, or four that make no shape: the whole picture |
| `clear` | `true`: easier to read |

`box` and `crop` in the layouts are about the picture after that. Changed in the editor, the whole list is in `timeline.filmed`, for each recording's file name, and that one counts. An older OpenCam opens the take and shows such a screen as one more monitor, as it was filmed. When the camera stopped for a while, its file has its last picture for that time.

A `scene` can have an `arrangement` (new in 1.99.19): `solo`, `side`, `stack`, `speaker`, `stage`, `beside` (the screen big, people in a column next to it), `wider` (side by side, the screen on two thirds), `round` (the screen whole, people in circles in a corner) or `edge` (people upright over the side of the screen), `monitors` (several monitors the same size, in the order of their numbers, people in circles over the main one) or `staggered` (the main monitor big, the others smaller over its corner, people in circles over the main one), both new in 1.119. It is never there together with `stack`. Then `cards` lists what shares the picture, the first one being the big one in `speaker`. Each has a `source`: `me` (camera 1), `camera2`, `screen:0`, `screen:1` and up (a monitor recorded beside the first), or `guest:<id>`. Record writes only `me` and screens. The Studio also writes `camera2` and guests with a picture of their own (1.100). `hidden` is true for one that isn't shown. `face` is where the face is in that camera's picture as filmed, as fractions from the top left, so it is kept when the picture is cut to fit. `screenSide` says which end the shared screen is at: `first` is left or on top, `last` is right or at the bottom, and in `round` it is the end you are not at. Missing: the layout's own way, `last` in `side`, `stack` and `stage`, `first` in the others. `gaps` true (new after 1.99.29) means even space around and between the cards of `side`, `stack` and `wider`, with round corners: a fortieth of the frame's shorter side, for both. Missing or false: edge to edge, as before. Older versions ignore it and show them edge to edge. `faces` (new in 1.123) says how the faces that float over a screen are cut, in `round`, `monitors` and `staggered`, all of them the same: `square` or `wide` (16 to 9). Missing, or a word this version doesn't know: circles, as in every take from before it was there. The three are as high as each other, so a wide one is wider. A card's `box.width` is the width of the face as drawn. Older versions ignore it and show circles. `behind` is the picture behind the cards, by its file name in the project's `assets/` folder, the same folder as for a layer whose `job` is `you`. It fills the frame, cut evenly, wherever no card is. It can be there without an `arrangement` too, and then shows beside a screen that doesn't fill the frame. Only takes from the Studio get one while recording. Missing, or a file that isn't there: the plain color, as before. Older versions ignore it, show the plain color, and drop it when they save. `mode` is still there, as what older versions show instead. An `arrangement` or a card this version doesn't know is left out, and `mode` applies. Without an `arrangement`, `schema` stays `recorder.scene/1`.

**Several monitors** (new in 1.119). The first screen in `cards`, shown or not, is the main monitor: the one the mouse was on. It is noted in every way of showing them, also `monitors` and `staggered`, so one can become another later. Follow my mouse is `round` (or `solo` without you) with the main monitor's card shown.

Versions before 1.119 play only `.screen.mov` and its later sizes. They don't know `monitors` and `staggered` and show what `mode` says, a part that follows the mouse to another monitor shows without it, and they drop `files` when they save. The names of the other monitors end in `.screen.mov` too, so those versions don't list them as takes. They don't show them, and take them along when they move or delete the take.

A card can have what was changed by hand after recording (new in 1.99.23): `box`, the center and width of its place as fractions of the frame from the top left, whose shape is always the layout's own; `crop`, with `x` and `y`, the middle of what shows as fractions of the picture as filmed, and `zoom`, 1 to 8 times just filling the place; and `level`, where higher is in front. Missing: the layout's own place, crop and order. A scene without an `arrangement` can then have `cards` too, only for these: `mode`, `box` and `stack` still say where each thing starts from. An entry in `changes` with `starts` true begins a part of its own on the Screen row, even if it looks like the one before it. None of these are written unless used. Older versions ignore them, show the layout's own places, and drop them when they save.

A card can also have `circle`, optional, new in 1.107: true draws it as a circle where it is one of the small ones in `speaker`, as your face is on a quick screen recording. Its `box` then has the circle's center and width. With no `box` it is three tenths of the frame's shorter side, in the bottom right corner. Missing or false: the shape of its picture. Other arrangements ignore it. Older versions ignore it, show the whole picture in that place with round corners, and drop it when they save.

A card can also have `ball`, optional, new in 1.139: true draws that person as a small circle over the picture, in any arrangement, and the others share the room as if they weren't there. Its `box` has the circle's center and width. With no `box` it is a fifth of the frame's shorter side (28% in a vertical frame), along the bottom from the right. It counts only for a person, and only while something else is in the picture. Missing or false: a tile of the arrangement. Older versions ignore it, show the person in their place in the arrangement, and drop it when they save.

A card can also have `whole`, optional, new in 1.107: true shows all of its picture, never cut to fill its place, as the screen is on a quick screen recording. Missing or false: cut to fit, as before. Older versions ignore it, cut the picture to fit, and drop it when they save.

## A quick screen recording

A piece of the screen recorded from the menu bar (new in 1.107) is a normal take in the project `Screen recordings` (`Screen recordings.ftc/`). It has no format of its own. What is different is what its files hold:

| File | What it has |
|---|---|
| `<take>.mov` | The screen. It is the take's main picture, so `me` in a layout is the screen here. HEVC, 30 pictures a second, at every pixel of what was picked |
| `<take>.WAV` | Your mic. Silence if there was none |
| `<take>_cam2.mov` | Your face, if it was on: camera 2, in `timeline.angles`, with a take document of its own and `partOf`, like any camera 2 |
| `<take>.guest-1.WAV` | What the Mac played, if that was on: a guest's voice in `timeline.guests`, with the `name` `Computer sound` and no `pictures` |

`recording.camera` is `Screen recording`. That is how OpenCam knows such a take, so it says Screen and Me, and has no Angle row. `recording.audio.device` is `No mic` when there was none. With your face in it, the **scene** has the `arrangement` `speaker` with two cards: `me`, and `camera2` with `circle` true and a `box`. The `me` card has `whole` true. Each time the face is moved while recording is one of the `changes`. One recorded without a face has no layouts.

`recording.screen` is optional, new in 1.108: what was recorded, so more of it can be recorded the same way. `kind` is `area`, `window` or `screen`. `area` has x, y, width and height in macOS's own points, only for an area. `own` is true if OpenCam's own window was in the picture. It is what was picked last, when something else was picked in the middle. Missing: made before 1.108. Older versions ignore it.

Something else picked in the middle changes no files: the video keeps its size, and the new picture is in it whole, with black beside it. A part that is recorded into one later is a part like any other, in `more`, with files of its own and `partOf`.

Older versions open it as a take with two cameras.

## Keys found in a screen

New in 1.131. The take's edit has `keys`, optional, beside `finds` and `turns` and apart from the timeline, so Undo never changes it. Missing: nothing was looked at.

| Key | What it is |
|---|---|
| `files` | One entry for each screen file that was looked at, by its file name |
| `version` | Of the look. A file looked at by an older one is looked at again |
| `found` | What was found: `id`, `kind` (`key`, `token`, `code`, `card`, `password`, `link`, `privateKey` or `other`; an unknown one reads as `other`), `name` (a few words, like Stripe key), `sure`, `choice` (`cover` or `show`; missing: a sure one is covered and the rest is asked about), `spans` and `grown` (the size set by hand, 1 is as found) |
| `spans` | Each time it shows: `start` and `end`, and `places`, each with `at` and `box`. Between two places it glides |

Times are seconds in that screen file's own time, and boxes are fractions of its picture from the top left, so they are right in every layout and cut. **The text itself is never saved.** A file with nothing found has an empty `found`.

## Take progress

`<take>.progress.json` in `takes/` (or beside a legacy recording) has an optional `postedAt` date, encoded as seconds since the Apple reference date (2001-01-01 UTC). Since 1.153 the same object can hold optional `plan` ("editing" or "noEdit"), `rating` ("pick" or "pass") and `tags` (strings). Optional `pinned` (boolean) and `stack` (object with UUID `id` and string `title`) control display only. Absence means unpinned or unstacked. Stack membership follows each take across project moves. Missing fields mean automatic status, unrated and no local tags. Posted takes remain Done. Otherwise the plan takes precedence over automatic status, which is Edited for a finished video, Editing for saved undo or redo history and Recorded otherwise. A posted take and its finished exports are Done until reopened. Reopening saves the file with no `postedAt`. The progress file moves and goes to Trash with the take. A take without this file loads as usual. New in 1.99.15.

`roughAt` is when the person said that this is a rough draft, a date like `postedAt`: with Rough take, or, since 1.118, with New project from this... right after stopping. It does not say that takes to record were looked for in it. New in 1.111.

`roughTake` is the name of the rough take this one was planned from, when it was recorded from a card in To record. New in 1.111.

## Layers

`timeline.layers` is a list. Zooms are drawn first, then B-roll, pictures, graphics and captions by their `z` (or their kind), and a transition last. Every layer has `id`, `kind`, `start` and `end` (seconds in the recording, like notes) and `by`: `you`, or the id of the job that added it. `name` is optional.

| Key | For | What it is |
|---|---|---|
| `box` | caption, broll, picture, graphic | `x`, `y`, `width`, `height` as shares of the picture from its top left. Missing: the whole picture |
| `enter` | the same | How it comes in: `cut` (if missing), `fade`, `pop` or `slide` |
| `asset` | all but zoom and transition | `job` and `file`: a file in that job's `jobs/<job>/assets/` folder, in the project, or beside a take in an ordinary folder. Never a full path, `..` or a link. `job` is `you` for what the person added: a file in the project's `assets/` folder, or in `assets/` beside a take in an ordinary folder. Since 1.79. Its name is the original one, `-`, the first 12 hex digits of the file's SHA-256, and its ending, like `Logo-1a2b3c4d5e6f.png`, so the same file is there once. Earlier versions show it as missing |
| `amount`, `x`, `y` | zoom | How far, 1 to 4, around a point in shares of the picture |
| `style` | transition | `bar-door`, `fade`, `blur` or `push-in`. It covers the whole frame, over every other layer, from `start` to `end`. It has no `box`. Since 1.85 |
| `text`, `style` | caption | Its words and the name of its style. `asset` then also has `text` and `style`: what its clip was made with. If they differ, the clip isn't used and the app writes the words |
| `show`, `size` | caption | `show`: `word` (one word at a time) or `rows` (up to five rows of one word each). `size`: `small`, `medium` or `large`; missing is `medium`. The words are timed from the transcript, which is not saved here. With no `show`, the styles Editorial, Magazine, Soft pill, Warm serif and Fun (since 1.98) show one word, and any other style stays a line of text, as before. A caption with `show` is written by the app, also when it has a clip. Since 1.91 |
| `textColor`, `accentColor` | caption | The person's own colors, as `#RRGGBB` in sRGB: most words, and the words that matter. In Soft pill, `accentColor` is the pill. Missing, or anything that isn't six hex digits: the style's own color. A caption with one is written by the app, also when it has a clip. Since 1.98; earlier versions keep them and draw the style's colors |
| `z` | caption, broll, picture, graphic | Where it lies in the stack of those four kinds: a higher number is drawn over a lower one, in the preview and the export. Missing: by its kind, B-roll under pictures under graphics under captions, as before. The app writes it for every one of the four when the person changes the order. A zoom is always under them and a transition over them. Older versions ignore it, and keep it in the copy beside the take. Since 1.99 |
| `clip` | broll | The clip's id in the footage library (`id` in `footage clips --json`), in place of `asset`. Never a path. A clip that isn't in the library any more shows as missing |
| `from` | broll, graphic, sound | Seconds into its own clip where it starts. How long it runs is `end` less `start`. Past the clip's end, its last frame holds |
| `volume` | broll, sound | 0 to 1. Missing: 1 for a sound, 0 for the rest |
| `note` | any | The id of the note it was made for, as its job said. Since 1.82 |
| `answered` | any | That note as it was, in the same form as in `notes`, from when the layer took its place. Written by the app, and put back in `notes` when the job's layers are taken back. Since 1.82 |
| `goesOn` | any | The id of the layer it was split from, when it is the second half. While the two touch and are otherwise the same, they are drawn and heard as one, so nothing comes in twice. Since 1.134; older versions ignore it, and the second half comes in by itself |
| `whole` | caption | The words of the caption before it was split, so both halves together can be drawn as it was. Since 1.134 |
| `hidden` | all but sound | `true`: kept on the timeline and not drawn, in the preview or an export. A sound it brings still plays by its `volume`. Left out when it is shown. Splitting, duplicating, versions and undo keep it, `get_layers` gives it, and `set_layers` keeps it for a layer sent again with the same id unless it says `false`. In a raw package it is in `cuts.json`, under `edit.layers`. Older versions keep the key and show the layer. New in 1.142 |

A caption cut in two at a word is two layers: the first keeps the `id`, `start` and everything else, with the words before the cut and `end` at the cut. The second has a new `id`, the rest of the words and `start` at the cut. Both keep `box`, `style`, `show`, `size`, the colors and `by`. A `*starred*` stretch that is cut is closed in the first and opened again in the second. A word taken out of a caption is gone from its `text`. Nothing else is saved for either, and the recording is not changed. Since 1.99.

A clip with a see-through background is ProRes 4444 or HEVC with alpha. A kind or a key this version doesn't know is kept as it was and not drawn, also after a save.

**The copy beside it.** Versions before this one drop `timeline.layers` when they save a take, because they drop every key they don't know. So the layers are also in `<take>.layers.json`, beside the take's document: `schema` is `freethecam.layers/1`, with `layers` as above. When a take's document has no `layers` key at all, they are read from there. An empty list means there are none. An older version can't show layers, and the undo steps it saved come back with the layers there are now, not the ones each step had.

**Used in.** Where a library clip is used is kept by Footage, in the clip's own note, not by the app. The app runs `footage used <clip id>... --video <take> --title <title> --on` (or `--off`) `--json`. An older Footage doesn't know the command, and nothing else depends on it.

## Saved versions of a film

In `<take>.versions/`, a folder beside the take's document (`takes/`), or beside the recording in an ordinary folder. New in 1.88. It moves and goes to the Trash with the take.

- `versions.json`: `schema` (`freethecam.versions/1`), `current` (the `id` of the version that was saved or opened last, missing if it was deleted) and `versions`, oldest first. Each has `id`, `name`, `created_at` (ISO 8601), `auto` (true when the app saved it before opening another one) and `files` (the names of the recordings it needs, its undo steps included).
- `<id>.json`: the whole **edit** as it was, with `timeline`, `more`, `history` and `finds`, as in the take's document. Its layers are always in it.

- `overlay-working.json` or `overlay-<version UUID>.json` (optional, 1.151) stores a review beside the edit. Schema 1 has the optional version UUID, kept recording ranges, creative direction, numbered draft notes including timing validity and approval, and completed chat turns. The app writes each file atomically. An older take starts empty. Unreadable or unknown review data stays untouched. A changed set of kept ranges clears approvals on load. The review never renders as part of a version. Style fields live separately in the Mac's preferences under `editor.overlayStyle.v1`.

Opening a version copies its edit into the take's document. `title`, `partOf` and `waiting` stay as the take has them now. Media is never copied. A program that removes recordings must also keep the ones in `files`, and remove none if `versions.json` is there and can't be read.

### Edit history

`edit-history.json` in the same `<take>.versions/` folder is the whole take's editing activity, including changes made after opening an earlier version. Its `schema` is `opencam.edit-history/1`. Its `entries` array is in save order. Each entry has a UUID `id`, an ISO 8601 date `at`, the action `name`, and its `kind` (`edit`, `ai`, `undo`, `redo` or `version`). Entries are added after the edit saves. The file has action labels and dates, no edit snapshots or media. The app reads the existing entries before appending and writes the result atomically. A take without this file starts with an empty activity list. Unreadable files and unknown schemas stay in place. The compact view combines consecutive entries with the same action and kind for display. Full history still shows each one separately.

## Journals

A `.journal` file beside a take's document or `.edit.json` is a save that did not finish. If it is whole, and the file itself is broken or older, it is used instead. The next save removes it.

## A move that did not finish

`.moving.json`, beside the projects, lists the files of a move that was cut off. The next start puts them back and removes it.

## A raw package

A folder named `<take>_raw_v1`, then `_v2` and so on (see Names of exports, below): `Video/`, `Screen/`, `Audio/`, `edit.fcpxml`, `edit-premiere.xml`, `edit.edl`, `transcript.txt`, `transcript.json` (new in 1.140, with the transcript: `schema` `freethecam.transcript/1`, `take` and every word with `text`, `start` and `end` in the edited video's seconds, `speaker` by name, and `cut` true where it was cut), `README.txt`, and `cuts.json`. With several monitors, `Screen/` has the files of all of them, each monitor is on a track of its own in the edit files, and a part in `cuts.json` has an optional `monitors` (new in 1.119): a list with the file of the second monitor, of the third, and so on, `null` where one has none. `screen` is still the first. When the take has color there are `color.json` and `color-camera-1.cube` and `color-camera-2.cube` (the ones that are set), and with none they are not written. When the take has a sound there is `sound.json`, and with none it is not written. When the take has a room whose folder is still there, there is a `room/` folder with `room.png`, `desk.png` (only when the room has one), `matte.png` (only when the room has one) and `room.json`, copied as they are, so another program can rebuild the picture. A take with no room, or whose room is gone, has no `room/` folder. With a room, the frame size in `edit.fcpxml`, `edit-premiere.xml` and `cuts.json` is still the camera's, as without a room, since the files are the recordings as they are. New in 1.38. Where a camera's file has another shape or size than the frame, `edit.fcpxml` (`adjust-transform`, counted from the clip fitted in the frame) and `edit-premiere.xml` (Basic Motion, Scale, counted from the clip's own size) scale it to fill the frame, centered. Zooms are not in them, and `edit.edl` can't say it. New in 1.58. When the take has notes there are two more files, and with none they are not written: `notes.json` and `shot-list.md`. Its `schema` is `freethecam.cuts/1`. Each of `parts` is one stretch of the edited video: the files, `start` and `end` in them, `at` in the edited video, and where the voice is `heard`. With another camera's picture, `videoShift` and `audioShift` are seconds to add to `start`, `end` and `heard` to get times in the video and sound files.

## Names of exports

Other programs may leave finished edits of a take in the same exports folder, named the same way with their own word for what it is: `<take>_<kind>_vN`, then optionally ` - ` and the title, like `REC_1_reel_v1`. A kind is letters, numbers, `-` and `_`. Such a folder holds the videos (`.mp4`, `.mov`, `.m4v`, `.m4a`) and may hold the caption for posting as a Markdown file with `caption` in its name. A `---` block at the start of the caption is left out when it is copied. The app lists these with its own exports, moves them with the take and trashes them with it, and never changes them. New in 1.46.

Every export's name is the take's file name, what it is, a version, and then ` - ` and the title the person gave the take: `REC_1_raw_v2 - My Title`, `REC_1_edit_v1 - My Title.mp4`. With no title, or a title that is only the take's file name, there is no ` - ` part. The title has no `/`, `:` or control characters, no dot at the start, and is at most 60 letters. The version counts on from the highest one there is, whatever title it has, and `REC_1` never counts `REC_12`. A finished video whose name already begins with the title doesn't get it twice. Existing exports are never renamed, and names without a title are still found.

## A finished video for Claude

A folder named `<take>_for-claude_v1`, then `_v2` and so on, in the exports folder. It has the finished video, made like an ordinary export, with the cuts, color, frame, blurs and clean voice in it and no notes in the picture. Then, only when there are any: `notes.md` and `notes.json` (the notes as in a raw package, with `start` and `end` in this video's seconds, and a note cut away whole left out; `notes.md` has a table, Where each note goes, with the number, times, tag, placement, link, still, words and where on the picture), `stills/` with `note-01.png` and so on (a PNG of this finished video at each note's start, with the note's box outlined and its number on it, numbered as in the notes, made once the video is written; one that could not be made is missing, is not named in `notes.md` or `notes.json`, and when none could be made there is no folder), and `transcript.txt` (a time at the start of each sentence or pause) and `transcript.json` (`schema` `freethecam.transcript/1`, `take` and `words`, each with `text`, `start` and `end` in this video's seconds, and `speaker`, the name of who said it, new in 1.140). When more than one person spoke, each line of `transcript.txt` has the name too. Only the words that still play are in them, in the order they play, with no brackets. It is made in a hidden folder and renamed when it is done, so a cancelled or failed one leaves nothing.

The raw files are never graded. `color.json` has `schema` (`freethecam.color/1`), `take`, `camera1` and `camera2` (a grade, as above, when set), `parts` (for each recording's file name, a list of `start`, `end` and `grade`, in that recording's seconds) and `cubes` (which `.cube` file has each camera's color). The cubes are 33 point 3D LUTs of the whole grade, in sRGB and Rec.709 encoded values, for a program that grades; a part's own color is only in `color.json`. A file is never written over one that is there. New in 1.29.

`notes.json` has `schema` (`freethecam.notes/1`), `take`, `general` (the notes about the whole video, as a string, empty when there are none), `tags`, `placements` and `notes`. `placements` has `id` (`full`, `beside`, `on` or `none`), `name` and `meaning` for each placement the notes use, and is empty when no note chose one. `tags` has `id`, `name` and `meaning` for each tag the notes use, as the person has them now, also one they deleted. Files written before 1.33 have neither `general` nor `tags`. Each note is `text`, `tag` (can be missing, and is a tag's `id`: one of the nine standard ones, `photo`, `screenshot`, `logo`, `graphic`, `headline`, `text`, `broll`, `sound` or `zoom`, or one the person added), `start` and `end` in seconds in the edited video, and `x`, `y`, `w` and `h` as fractions of the frame from the top left. Notes written by newer versions also have `number` (from 1, in the order of the list), `placement` in words (`Full screen`, `Beside me`, `On me` or `You decide`), `link` and `still`, the last two left out when there is none. `still` is a path relative to the folder that has the file, like `stills/note-01.png`. A note cut away whole is left out. A note shorter than the shortest note set in the app's settings has its `end` moved later, never past the end of the video, only in the exports. In `edit.fcpxml` each note is a marker, named with its tag and text, in the clip where it starts. `shot-list.md` has, in order, the general notes under a heading, what the used tags mean, and a row for each note: its number, from, to (minutes:seconds in the edited video), tag (by its name), placement, link and text. A finished video's folder adds a Still column. The general notes are left out when they are empty or are the template's untouched starter. The same files are written when there are general notes and no timed ones. In `edit.fcpxml` the marker names the tag by its name. Every exported video of a take with notes or general notes has the same two beside it, named `<video name>.notes.json` and `<video name>.shot-list.md`. An existing file is never replaced.

`sound.json` has `schema` (`freethecam.sound/1`), `take` and `sound`, the take's `timeline.sound` as above. The raw voice has no sound change, so this says what was set. New in 1.38.


### What Claude makes, `<take>_overlays_vN`

The message asks Claude to save its result as a new folder `<take>_overlays_v1`, `_v2` and so on, beside the finished folder, never replacing one: the video as an `.mp4` and the caption for posting as `caption.md`. The app only reads it, as Overlays vN under Exports. New in 1.53.

## Feature jobs

OpenCam and Footage share `~/Library/Application Support/Free the Cam/AI Jobs/AI_<uuid>/run.json`. Each run replaces its own JSON atomically. Since 1.144 the optional UUID requestID links the separate readings from one Clean up request. Earlier records stay separate. Fields include `process`, `title`, optional `take` path, `tool`, `location`, optional `model`, `pid`, `started` and optional `ended` (Unix seconds), `state` (working, done, stopped or failed), optional `result`, `tools` (calls on Home) and `dollars` (Claude plan equivalent). A Rough take run also has, since 1.111, `steps` (each a `name` and when it started, `at`), `stops` (it can be stopped from Jobs) and `toRecord` (how many takes to record it made). The ideas it made have its folder's name in `ftc_rough_set`. Home questions, answers, raw speech and images stay out. An unfinished run whose process ended shows as stopped. Feature jobs never enter the Claude queue.

## A job

What Claude makes in the background, `<Project>.ftc/jobs/<id>/`. The id is the date, the time and a few characters. The list in the app is made from these folders, so a project that is copied takes its jobs along.

```
jobs/<id>/
  job.json          what was asked, and where it stands
  log.jsonl         every step, one on each line. Only added to
  raw.jsonl         everything Claude Code said, one message on each line. Only added to
  summary.md        what was made, then "## Could not do"
  assets/           what it fetched or made on the way
  work/             its own working files
  result/           what is finished, until the app moves it to the exports
  results/          where finished work goes when there is no take
  .app/             what the app made for Claude Code: its settings and tools. clips/ has what was paid for and isn't here yet. web.txt: every address a program of the job downloaded from, since 1.95
  .session/ .home/ .tmp/   Claude Code's own, so a job can go on later
```

Only the app writes `job.json`, `log.jsonl`, `raw.jsonl`, `summary.md`, `results/` and `.app/`. The sandbox keeps the job from changing them.

- Live layer assets use content-addressed snapshots under `jobs/<id>/assets/live-revisions/`. Earlier revisions remain available for Undo when the working asset changes.
- Live jobs store the initial instructions in `overlays.liveRequest`, the optional saved version UUID in `liveVersion` and the last app-accepted layer per ID in `liveBaseline`. Baselines survive deletions and restarts so a repeated batch cannot restore a deleted layer.
- `overlays.codexModel` in job.json pins a Codex edit or overlay run. Optional `overlays.skillEdit` enables cut requests only for a single-take job explicitly started from Edit with skill. Older jobs default to overlay actions only. Chat graphics are silent transparent movies under the job’s assets folder. `overlays.allowClaudeRetry` stores one-run consent for a Claude retry and is consumed before the first request. Older jobs omit both fields and retain their Claude workflow.
- `job.json`: `schema` (`freethecam.job/1`), `id`, `sentence`, `skill` (`name`, `folder`), `inputs` (each a `kind` of `take`, `clip`, `idea` or `file`, with `id`, `path` and `title`; pointed to, never copied, and looked up again by name when a take was moved), `group`, `state` (`waiting`, `working`, `needs you`, `to review`, `done`, `stopped`, `failed`), `by`, `outside` (a session of the person's own does it), `created_at`, `queued_at`, `started_at`, `ended_at`, `worked` (seconds, all rounds), `doing`, `progress` (0 to 1), `money` (`claude`, `paid`, `promised`, `limit`, in dollars, and `unpriced`: how many clips the person allowed without a known price), `question`, `results` (`version`, `path` in the project, `made`, `note`), `changes` (`text`, `at`), `clips` (made with AI: `file` in `assets/`, `prompt`, `seconds`, `shape`, `tool`, `dollars` if known, `made`), `shown` (the person's own clips and takes it found, with `show_clips`: `id` from Footage or a take's, `start` in seconds if one moment matters, `note`; pointed to, never copied, new in 1.75), `overlays` (only for overlays on a take, kept by the app, new in 1.85: the `notes` that were sent, `whole` if there were notes for the whole video, and by take id what was `laid`, what Claude has `unseen`, the notes it `answered` and the `problems` the app found), `session` (Claude Code's own id, to go on), `owner` (the program that works on it) and `next` (what to say to Claude next). Every change is written to a file beside it first.
- `log.jsonl`: `step`, `at`, `kind` (`skill`, `file`, `search`, `command`, `tool`, `render`, `question`, `answer`, `note`, `said`, `state`), `title`, `in`, `out`, `seconds`, `dollars`, `source` (`measured` or `reported`), `failed`, `open`, `files`, `from`. A step that takes a while has two lines with the same `step`. A line that was cut off by a crash is skipped.
- Steps can also carry optional `tool`, `skill` and `location`. A closing step inherits missing values from the opening step. Studio pages summarize the distinct tools and skills, including their source and location.
- Passwords and keys that can be recognized are taken out of both logs before they are written.

A finished round is moved to the take's exports as `<take>_<kind>_vN`, see Names of exports.

## Sounds

`~/Library/Application Support/Free the Cam/Sounds/` has the person's own sounds, one JSON file for each. The file name, without `.json`, is the sound's name. A file has the same fields as `timeline.sound` (`target`, `evenness`, `loudness`, `strength`, `adjust`), measurements only and never audio. A file over 64 KB or one that cannot be read is skipped, and the names of the built-in sounds and "None" cannot be used. A sound is added by saving it in the app or copying a file in, and an existing file is never written over: the same sound keeps its name, and a different one gets a number added. Delete moves the file to the Trash. New in 1.38.

The sound new takes start with is one key, `soundForNewTakes`, in the app's settings: the name of a built-in sound or one in this folder. It is forgotten when that name no longer loads. New in 1.38. `clearVoiceForNewTakes`, true or false, is whether they start with Clear voice. New in 1.99.29.

## Add-ons

In `~/Library/Application Support/Free the Cam/`: Transcripts is `Models/bark-3.0/`, where it always was, and Clear voice is `Add-ons/clear-voice/`, with the program `deep-filter` and its license. An add-on is there when all its files are. A folder named `.working-<number>-...` is one being added, and is removed when OpenCam quits or the next time it opens. The key `clearVoiceNotMissed` in the app's settings is set once the message about Clear voice after an update was closed, or it was removed by hand. New in 1.99.31.

Guest calls has no files, only keys in the app's settings. `firstOpenWasNew`, true or false, is whether OpenCam was new on this Mac the first time a version with this key opened. It is written once and never changed. `addOnsPageShown` is true once the first-open page was shown. `guestCallsOn`, true or false, is there once somebody turned guest calls on or off. Without it they are on, unless `firstOpenWasNew` is true.

## LUTs

`~/Library/Application Support/Free the Cam/LUTs/` has the LUT files a grade's `lut` names, as 3D `.cube` files (`LUT_3D_SIZE` 2 to 65, `DOMAIN_MIN` and `DOMAIN_MAX`, comments with `#`, red changing fastest). A LUT is added by copying a file in, and an existing file is never replaced: the same bytes keep the name, a different file gets a number (`Warm 2.cube`). A look made from a photo is saved the same way. A line `# PALETTE r g b r g b ...` (five colors from 0 to 1, dark to light) says what it looks like. A name is a plain file name: one with a folder, `..` or a leading dot is never used. A LUT that is missing or can't be read is not applied. New in 1.29.

## Rooms

`~/Library/Application Support/Free the Cam/Rooms/<id>/` is one room, where `<id>` is a UUID made when the room is made, so renaming a room never takes it off the takes that use it. It has:

- `room.png`: the room, full size, with the reference frame inside it. 3840 by 2160, or 2160 by 3840 for a vertical expansion.
- `desk.png`: the desk layer, with transparency. Only if there is one.
- `matte.png`: where the camera's picture shows over the room, the room's size, gray: white shows the camera, black the room, and between them they mix. White over the frame, fading to black at its left, right and top edges, a little inside an edge where the AI painted over the frame there. Missing in a room made before it (1.38, 11 Dec 2026), which fades at the frame's own edges. Used only for a take whose camera fills the room's frame.
- `room.json`: `schema` (`freethecam.room/1`), `id`, `name`, `made` (a date, ISO 8601), `frame` (where the camera goes: `x`, `y`, `width` and `height`, as fractions of the room from the top left), `desk` (where the desk layer starts, as a fraction of the height; missing when there is none), `camera` (the camera size it was made from: `width` and `height` in pixels), `size` (`small`, `medium` or `large`: the camera's height is 0.5, 0.6 or 0.7 of the room's), `words` (the trimmed room description, empty to use the current default for the shape. Older files can contain the built-in description verbatim, which also selects the current default when made again), `model` (the AI model that made it: `gpt-image-2-6/sunburst-image-to-image` or `nano-banana-3`) and `from` (for a room made again for a take framed differently: the `id` of the saved room it was made from, always the original; missing for a room of its own, and in files written before it, which read as a room of its own) and `tall` (`true` for a vertical expansion: the room is 2160 by 3840, its `frame` spans the whole width, and `camera` is the camera cut in at its sides as `size` says; missing for a horizontal room, and in files written before 1.62, which read as horizontal).
- `reference.jpg`: the frame it was made from, for the fit check and for making it again.

Renaming changes only `name` in `room.json`. A name is shown, never used as a path. Two rooms may not share a name: the same name again gets a number (`Office 2`). A room folder is never written over, and deleting a room moves its folder to the Trash. Rooms whose `from` names it stay, and keep working for the takes that use them. New in 1.38.

## Guests on a call

A guest who comes by a link is recorded on their own computer, and the recording comes to OpenCam in pieces of about two seconds while they talk. It is kept in the take's project, `guests/<take>/<guest>/`, where `<guest>` is their name in the call (`guest-` and letters):

```
full/<part>/<segment>/<seq>.part   a piece of their own recording, written once and never again
full/<part>/<segment>/<seq>.end    the last piece came: the segment is whole up to here
backup/...                         the call quality copy OpenCam's page makes of them, the same way
full-p<part>-s<segment>.mp4        a whole segment, its pieces joined in order
backup-p<part>-s<segment>.mp4      the same, of the call quality copy
guest.json                         who they are and where each segment goes
```

A part is one stretch of the take, from Record or Resume to Pause or Stop. A segment is one run of their recorder in a part: one, or more if their page reloaded, or if their phone was locked or turned. The call quality copy has segments of its own, counted apart: a new one for each part, when the guest's sound changes, and when they come back into the call. The count goes on while the host page is open, so a later part need not start at 0. A host page that loads again starts at 0, also in the middle of a part: names that are on the disk already are then not written again, so that part's copy can miss what came after. Pieces are MP4 fragments: joined in order, they are one MP4 file.

`guest.json`: `guest`, `name` (what they typed), `room` (the call), `take`, `movie` (the take's movie file), `parts` (each part's `start` and `end` in the take's time and its `clock`: the Mac's clock minus the take's time while it recorded, in seconds), and `segments` (each one's `part`, `segment`, `at`: when it started on the Mac's clock, give or take `error`, both in seconds, its `mime`, `width` and `height`, and once it is whole, `file` and `length`, `added`: the movie made of it in the take, and `backup` and `backupAt`: the call quality copy with that number, and when it started on the Mac's clock, in seconds). `backupAt` is written since 1.117.1. Without it a copy goes where its part starts.

A whole segment is copied into `media/` as a take of its own that is part of the guest's take, as Add Guest does, and named in the take's `timeline.guests` with `offset`, `start` and `end` from `guest.json`: the take's time plus `offset` is the same moment in their movie. The pieces stay.

## Versions

The number at the end of `schema` goes up only when older versions could misread the file. New keys that can be missing don't need a new number. A program that finds a number it doesn't know should not write the file.

## Older takes

Before projects, each take was files side by side in an ordinary folder: `.mov`, `.WAV`, `.take.json` (recording), `.edit.json`, `.scene.json` and `.screen.mov`. The folder was the project, or the date. OpenCam still reads and edits them there.

## Cameras, in the app's settings

`hiddenCameras` is a list of capture-device unique ids the person hid. Every other camera macOS reports is used. New in 1.109.2.

`registeredCameras` is a dictionary of unique ids to the last known name of each camera seen, to name one that is away. From 1.99.12 to 1.109.1 it was the list of cameras that could be used. It no longer decides that.

## The editor's layout, in the app's settings

Not in a take. `editorTilesWide` and `editorTilesTall` hold JSON, the layout for wide and for tall videos: `version` (1) and `tiles`, with

- `rows`: one to three, each with `tiles` (one to three of `words`, `picture`, `inspector`, `timeline`, `tools`), `even` (they share the row equally) and, once a handle was dragged, `height` (how much it gets of the height that rows share, as a weight).
- `beside`: missing, or the one that stands beside several rows: `tile`, `leading`, and the `first` and `last` row.
- `sizes`: for each tile that was given one, `small`, `share` (a part of the row) or `points` (what a handle was dragged to).

A key is missing until something was moved. One that can't be read, or makes no sense, counts as missing. A tile that is missing in it gets a place by itself. The widths dragged in a layout nobody moved stay where they were, in `editorWordsWidth`, `editorTallWidth` and `editorPanelWidth`, and the timeline's height is `timelineSize` in every layout. New in 1.114.

## Registered storage, in the app's settings

The `hiddenFromScreen` key holds a dictionary, the list of apps kept out of a shared screen: `version` (1), `apps` (each with `id`, the bundle id, and `name`) and `added` (the ids of the password managers that were ever put on the list, so one taken off stays off). A list that is broken or of a newer version is read as what can be read plus all the password managers, never as empty, and is not written over until the person changes it. Hidden windows are not saved, and no take says what was hidden. New in 1.123.

The `registeredStorage` key holds JSON, a list of disks explicitly registered in Settings, Storage. Each entry has `id` (the volume UUID when available, otherwise the mount path) and `name` (its last known display name). The value is missing or empty before a disk is registered. Configured recording and Footage destinations are derived from their own settings; nothing about the recording format changes. New in 1.99.12.

## Note tags and the template, in the app's settings

Not in a take. One key, `noteKit`, in the app's settings, holds JSON with `tags` (in order: `id`, `name`, `meaning`, `color` as `RRGGBB`, and `symbol`, an SF Symbol name), `retired` (tags the person deleted, with the same fields, kept out of sight so notes that still have one keep its last name), `template` (the starter text for general notes, missing while it is the untouched starter, which is never exported) and `minimumNoteLength` (seconds, 2 when missing, and left out while it is 2; how long an export shows a shorter note). The key is missing when everything is standard. New in 1.33, `minimumNoteLength` in 1.34.

## Words to get right, in the app's settings

Not in a take, and the saved transcript is never changed by it. One key, `wordsToGetRight`, in the app's settings, holds JSON: a list of `word` (the right word or phrase), `alsoHeard` (single words with commas between, what the speech model writes instead), `typed` (true when the person wrote `alsoHeard`, so it is replaced everywhere, and false for the values that came with the app, which only count when the take's script has the word) and `id`. The key is missing until the person changes the list, and then the prefilled list is used. Older readers ignore the key. New in 1.34.

## AI instructions, what you told the AI and what it learned, in the app's own folders

Not in a take. Edited instructions are plain text files in `~/Library/Application Support/Free the Cam/AI instructions/`: `clean-up.txt`, `cut-what-i-ask.txt`, `repeats.txt` and `fillers.txt`. A file is there only while that action is edited, holds only the instructions (never the answer format), is read again at every run, and is ignored when it is empty, not text or over 20,000 bytes. Delete one to go back to the app's own. About you is one key, `aiAboutYou`, in the app's settings, and the switch is `learnFromEdits`, true when missing.

What it learned is `clean-up/learning.jsonl` in the Training folder (see Training data below). Older readers ignore it. New in 1.36.

## Scripts that were written for you, in the content library

Not in a take. The content library is the folder in the app's setting `contentLibraryFolder`. When that is empty, it is the studio folder (`studioFolder`), if there is a `_Playbook` folder in it. Since 1.113. The chat about a script reads `_Playbook/script-partner/AGENTS.md`, `reads.md` beside it, and the files that lists; it writes nothing there. A generated script is an ordinary Markdown file in the scripts folder. It has no title inside: the title is the file name. A script with one part has no heading, just the spoken lines; one with several parts has a `##` heading for each part, with the spoken lines under it. Ratings are in `scripts/ratings.md` in the Training folder (see Training data below), never in the content library. An audience is `_Playbook/script-audiences/<name>.md`, read the way styles are; the app never writes there. A style saved with Save This Style is `_Playbook/script-styles/<name>.md`, and a new style never replaces one with the same name. Add to Style moves the style file you chose to the macOS Trash, then writes the new one in its place, with its front matter kept on top. When the content library folder is set and can't be found, no style is written, and no folder is made at the old path; a rating is still saved. The app reads the rest of the library and never writes in it. New in 1.40.

What was each generated script made from is one key, `generatedScripts`, in the app's settings: for each generated script, by its path, its type, style, audience (absent when none), length, what it was about (the first 20,000 characters), the reel's words when a style was copied (the first 20,000 characters) its links, and the id of its record in `scripts/runs/` (the generation log) when one was written. It is app state, not feedback: it only links a script file to its record. The newest 100 are kept. It is what Good and Bad, Generate Again and Save This Style read. New in 1.40.

## Chats about a script

Not in a take, and never in the content library. `~/Library/Application Support/Free the Cam/Script chats/<name>-<hash>/` is one script's chat. The hash is the first 16 characters of the SHA-256 of the script file's full path, or of `title:` and the title while the script has no file. Since 1.116 it can also be `take:` and the take's file name without its ending: the chat in the editor about a take with no script, or with recorded lines that have no file and no title. A script renamed in OpenCam takes its folder along; one renamed or moved in Finder starts a new one. Under tests it is a temporary folder. New in 1.113.

- `chat.json`: `schema` (`opencam.scriptchat/1`), `script` (the path the folder is for) and `lines`. A line has `id`, `at` (ISO 8601), `who` (`person` or `ai`), `text`, `missed` (suggestions left out because their lines were not in the script) and `suggestions`. A suggestion has `id`, `old` and `new` (lists of lines), `state` (`open`, `used` or `left`) and, when used, `swap`: `found` and `put` (the exact text taken out and put in), `version` (the file from before) and `after` (SHA-256 of the script right after).
- `before <date>.md`: the whole script as it was before one Use this or Undo. The app never removes them.
- `cleared.json`: the chat Clear chat put aside. Bring it back puts its lines first again. The next Clear moves it to the Trash.
- `chat unreadable.json`: a chat this version can't read, set aside before a new one is written.

A folder that was already at a new name is renamed to end in `before`.

## The Studio's own list

`~/Library/Application Support/Free the Cam/Studio/studio.json` has what the Show tab offers in every project, with its files beside it. It is not part of a take: what was shown is copied into the take's project.

- `items`: each has `id`, `kind` (`banner`, `logo`, `overlay`, `picture` or `sound`), `text`, and when used `file`, `name`, `seconds`, `volume` and `repeats`. A `logo` is what the app calls a watermark. There can be several.
- `style`, `textColor` and `accentColor`: how banners look.
- `corner`: `topLeft`, `topRight`, `bottomLeft` or `bottomRight`, where the watermark is. `middle`, optional: `top` or `bottom`, when it is in the middle there. It goes before `corner`, which then has the right corner of the same edge, for older versions.
- `logo`, optional: the `id` of the watermark that was on, to have it on the next time.
- `backgrounds`: the pictures to have behind the cards, written like `items`, with the kind `picture`. `background`, optional: the `id` of the one that is on.

Older versions read the file and ignore `middle`, `logo`, `background` and `backgrounds`. When they save, those four are dropped. The files stay. A file that can't be read is kept under another name.

## The studio folder

One folder, where the person picked, with what isn't a recording. The app's setting `studioFolder` has its path. The layout follows [ICM, the Interpretable Context Methodology](https://arxiv.org/abs/2603.16021) by Jake Van Clief and David McDermott: numbered folders are the steps, and plain Markdown files say what to do in each.

```
OpenCam/
  AGENTS.md           where am I. CLAUDE.md only points to it
  CONTEXT.md          where do I go
  00-ideas/           each stage has a CONTEXT.md: inputs, process, outputs, checkpoint
  01-in-progress/
  02-published/
  _config/            voice.md and rules.md: how the person sounds, and what always holds
  skills/ styles/     each in a folder of its own, with a SKILL.md or a STYLE.md
  logs/               <job id>.md, one page for each job that ended
```

- Different from ICM: its steps hand files on through `output/` folders. Here the idea itself moves, whole, to the next stage.
- A folder with two of the three stages in it is a studio already, also with the names `ideas`, `in-progress` and `published`, or numbered from 01. It is used as it is. Only missing stages, `logs/` and missing guides are added, and neither `AGENTS.md` nor `CLAUDE.md` if one of them is there. Nothing is replaced.
- Any other folder gets a new one in it, named `OpenCam`.
- A page in `logs/` starts with `made_by: OpenCam`, the job's id, its state and the date. It has the request, the skill, what it worked from, the time, the money, the summary, what was made and every step. Passwords and keys that can be recognized are taken out. The app writes it again when the job changes, and never over a file that doesn't start like that. The job's own `log.jsonl` stays the truth.
- The app never makes `logs/` when writing a page, so a disk that isn't plugged in gets no folder in its place. Missing pages are written the next time the app opens.

## An idea

An idea is one Markdown file with fields at its top, in a folder the person picked. `ftc_schema` is `freethecam.idea/1`. OpenCam and its MCP program read and write it with the same code, `Sources/Ideas`.

**Where.** There is a folder for each stage, picked in Settings: ideas, in progress, published. The stage is the folder the idea is in, and nothing in the file says it. An idea is either `<name>.md`, or a folder `<name>/` with an `index.md` and whatever else belongs to it, which moves along whole. A loose file that has a `type` counts only if it is `idea`. A folder whose `index.md` has the `type` `index` or `reference` doesn't count, nor does a folder without one. `README.md`, `AGENTS.md`, `CLAUDE.md`, `CONTEXT.md`, a loose `index.md`, hidden files and links never do. A link inside the folders is never followed.

| Field | What it is |
|---|---|
| `title` | The title. Without one: `name`, the first big heading (`# ...`) above the script, or the file's name |
| `source` | Where it came from: words or a web address |
| `created` | The day it was written. `date` is read too |
| `type` | `idea`, in files the app makes |
| `ftc_schema` | `freethecam.idea/1`. A file with another one is read and never changed |
| `ftc_id` | `idea_` and a UUID. It stays the same when the file is renamed or moves to another stage. Takes and jobs point at this, never at the path |
| `ftc_added` | When it was added, to the second |
| `ftc_added_by` | The program that added it, such as Claude. Missing: the person |
| `ftc_links` | Web addresses |
| `ftc_pictures` | Pictures on this Mac to show on screen in this take, by where they are. They are never copied or moved. New in 1.111 |
| `ftc_clips`, `ftc_takes`, `ftc_jobs`, `ftc_videos` | Ids of what belongs to it: clips in the library, takes, jobs, finished videos. A take's is its name, `REC_...`, without its project, so it stays when the take goes to another one |

A take to record is an idea with these fields too. New in 1.111, all of them optional, and only `ftc_rough_take` makes it one:

| Field | What it is |
|---|---|
| `ftc_rough_take` | The rough take it was found in, by its name, like `ftc_takes` |
| `ftc_rough_set` | The run that made it. Every card of one run has the same, and a second run of the same rough take has another |
| `ftc_length` | `long` or `short`. Anything else counts as short |
| `ftc_seconds` | About how long it is when it is spoken |
| `ftc_lens` | How the rough take was read, such as `Business` |
| `ftc_hook` | The first thing to say |
| `ftc_moments` | Where it was said, a list of `start-end` in seconds of the rough take, such as `12.0-40.5`, in the order of the script. The clock is the whole take with what was recorded after it. A line that isn't a stretch of time is left alone |

`ftc_script_versions` is the scripts an idea had before, oldest first: the time another one took its place, a space, and the whole script. New in 1.111. The app adds one when a script changes, and never takes one out. The same text is kept once. While the person writes, a save follows every pause, so the script that was there is kept at the first save, and then again after ten minutes or when more than about 40 letters of it are gone. A field with this name in another shape stops the change.

The lists are YAML lists, one thing on a line. `ftc_storyboard` and a heading `## Storyboard` are kept free for later.

**The text.** The thought is everything from the fields to a heading that only says Script, without the heading that is the title. That is the first big heading, if no field says the title, or if the field says the same words. A heading with other words than `title` belongs to the thought. Changing the thought or the script leaves that heading as it is, byte for byte. Changing the title changes the words in the heading and in the field, whichever are there, so a file never has two titles that disagree. The script is what comes under that heading, up to the next heading that is as big, or up to a line `<!-- end of script -->`, which is written only if the script has such headings itself. What comes after stays as it is.

**Files that were there before** open as they are. They have no id, so until something is first saved they are asked for by their place, like `file:idea/<name>`. The first save adds `ftc_schema` and `ftc_id`. A save changes only the lines of what was changed: other fields, comments, empty lines, spaces and the kind of line ending all stay, byte for byte. A file with fields in another form (`+++`) is read and never changed. A `title`, `source` or `ftc_` list written in a shape the app can't read, such as `source` as a list or with fields of its own, is never written over: that change is refused and the file stays as it was. If two files have the same `ftc_id`, as when one was copied, neither is changed by that id.

**Deleting.** Only the person can, in the app. The file, or the whole folder, goes to the macOS Trash. A new title never renames the file or folder, because clips name their idea by it.

**Several at once.** The ideas of one run are all written under hidden names first (`.new-...`), then get their real names one after the other. If one can't, those that were made are taken away again.

**Saving.** The new file is written beside the old one, forced onto the disk, and takes its place in one step, with the old one's rights, tags and date made. Programs take turns with a lock (`flock`) on the stage folders themselves, so no lock file is left. Just before the new file takes its place the old one is read again: if an editor saved meanwhile, the change is made again on what is there now. Words only take the place of words for someone who has read them: `version`, from the title, the thought, the script and `source`, has to be the one that was read.

## Training data

Not in a take. `~/Library/Application Support/Free the Cam/Training/` is the one home of everything the AI features learn from the person, a folder for each feature. It stays on this Mac and the app never sends it anywhere. Under tests it is always a temporary folder. New in 1.50; before that each part had its own place (see Moving the old places in).

```
Training/
  README.md                 what everything is; the app rewrites it when its text differs
  scripts/runs/             one JSON file for each generated script (the generation log)
  scripts/ratings.md        Good and Bad, and why
  clean-up/learning.jsonl   what was decided about Clean up's finds
  clean-up/older.jsonl      decisions past the size limit
  frame-expansion/          what he said is off with a room, one folder each
  overlays/instructions.md  how he wants overlays made, his to edit
  overlays/lessons.md       every note on an overlays result, added by Claude
  jobs/<skill>.md           what he asked to change in a job that used that skill
```

`README.md` says in plain words what each folder and file is and every field. It is app-owned: it is written when it is not there or when it says something other than what the app would write, so a new version can change it.

### Generate Script runs, `scripts/runs/`

One JSON file for each run, holding everything about it. Named `yyyy-MM-dd-HHmmss-` and the first 8 characters of its id, then `-` and the title as a short slug (lower case, at most 40 characters, left out when there is no title), then `.json`; a file moved in from an older place that clashed has ` 2` before `.json`. Older files have no slug; files are found by what is inside them, never by name. A file has: `version` (1), `id`, `kind` (`script`), `at`, `app` (the app version and build, such as `1.50 (60)`, `test` under tests; absent in older records), `again` (the id of the record Generate Again started from, if it did), `input` (what the person chose: for a script, `about`, `type`, `style`, `audience` (the name, or `None`; absent in older records), `length`, `seconds`, `styleSource` as `none`, `saved`, `pasted`, `link` or `video`, and `links`, one in each line), `pulled` (each piece that went in, in the order it is sent: `role` of `type`, `style`, `audience`, `playbook`, `page`, `reel`, `feedback` or `examples`, its `name`, and its length in `characters`), `sent` (the `system` text, once, the `text` before any angle line and, for a long script, before the "Write only the first part." line, and `reader`, `plan` or `key`), `output` (the `title`, the script's `file` name, its `text` and how many `seconds` the model took; all empty until a version is picked) and `feedback`. Since 1.45, all optional and added to the same version: `drafts` (the versions that came back, in the order Story, Cost, Claim: `angle`, `title`, `text`, the `user` text sent for that call, which is the `sent.text` and the angle line, and `seconds` that call took; for a long script a draft is only the opening, with its heading), `failed` (calls that did not come back: `angle`, `message`, `seconds` and the `text` that call sent; an angle of `Rest` is the second call of a long script, added when it fails), `picked` (the angle used), `rest` (a long script's second call: the `text` sent, with the chosen opening in `<chosen_opening>`, and `seconds`) and `trained` (each Train on this: `at`, `final`, the script file's text then, `changed`, whether it differs from `output.text`, `removed` and `added`, the lines that went and the lines that came, ignoring empty lines, and `why`). The record is written when the versions come back; picking sets `picked` and `output`, and `output.seconds` is the picked call plus the rest. Each time a script is rated, an entry is added to `feedback`: `at`, `good`, `why`, and `edited`, the script's text at that moment, only when the person had changed it since it was written. Dates are ISO 8601 and the file is pretty printed with sorted keys, so it reads and compares well. The app only adds files and adds to a file's lists, which it rewrites whole; it never deletes anything, and a file it can't read is left alone. A log that can't be written never stops a script from being made. Since 1.45 the writer reads it back: up to 3 `trained` scripts (the same `type` first, then the same `audience`, then the newest), at most 12,000 characters of final text and passed-over opening lines, older dropped first, go into the system text in `<approved_examples>`, still on this Mac and sent only as part of that prompt. New in 1.40; three versions and Train on this in 1.45.

### Ratings, `scripts/ratings.md`

`# Script feedback`, then one entry for each rating, newest first, as `## date | Good or Bad | type | style | length`, with ` | audience` added after the length when the script had one (a line without it reads as no audience), then `Script: file name` and `Why: one line`. `Script:` and `Why:` are read with or without a space after the colon. Anything that is not a readable entry stays exactly where it is. A rating for the same script file replaces the earlier one. The newest 6 for the same type, style and audience, then 4 others, go into the next prompt. It is always here: never in the content library's `_Playbook`. A file that is there but can't be read is never written over. Styles and audiences stay in the content library (`_Playbook/script-styles`, `_Playbook/script-audiences`): they are what the person gives the AI, not what they said about it.

### What was decided about Clean up, `clean-up/learning.jsonl`

One JSON object on each line with `at` (time), `action` (`cleanUp`, `repeats`, `fillers` or `words`), `choice` (`kept`, `declined`, `byHand`, `swapped` or `word`), `take` (its name), `start` and `end` (seconds, when there are any), `words` (up to 200 characters), `other` (the other try of a swap, or what the transcript writes instead of a word), `by` (which AI found it, when one did) and `key` (what a new decision about the same thing replaces). It never has video or sound. It keeps at most 400,000 bytes: past that, the oldest lines are appended to `clean-up/older.jsonl` (the same format, oldest first), down to 70 percent of the limit, and never dropped. Prompts read only `learning.jsonl`. Clear in Settings moves both files to the Trash. `clean-up.log`, the run log, is not training data and stays in `~/Library/Logs/Recorder/`. New in 1.36; in this folder, and `older.jsonl`, in 1.50.

### Overlays, `overlays/`

Two Markdown files Make Overlays and Copy Finished Video for Claude point Claude at. `instructions.md` is how the person wants overlays made; `lessons.md` is every note given on a result, one dated line each, newest first, added by Claude. The app writes each only when it is missing, with a starting text, and never writes over one. New in 1.53.

### Ratings, `jobs/feedback/<stage>/<process or skill>/<uuid>.json`

One file per save. Stage is the containing folder, one of `pending`, `current` and `past`. The file has `id`, `at` (ISO 8601), `job`, `process`, `title`, `state`, optional `version`, `model`, `result` and primary `skill`, `usage` (kind, name, location, reported), `good` and `note`. Feedback is local and independent of approval, prompts and the studio log. Training export and clear include these files.

### Jobs, `jobs/`

One Markdown file for each skill a job used, by its name (lower case, anything but letters, digits, `-` and `_` written as `-`; `no-skill` without one). Every time the person says what to change on a job's page, the app adds `- yyyy-MM-dd: their words` on top. The lines starting with `- ` are read into the next job with that skill. Other lines are the person's, and stay.

### Room feedback, `frame-expansion/`

`frame-expansion/<yyyy-MM-dd HH.mm.ss> <room name>/` is one thing he said is off with a room, written by Give feedback... in the Room tab. The time is this Mac's clock when it was saved. In the room's name a slash, a backslash or a colon is written as `-`, and it is cut at 80 letters. If the folder is there already it gets a number (` 2`, ` 3`), so one is never written over. It has:

- `feedback.json`: `schema` (`freethecam.roomfeedback/1`), `note` (his words, trimmed at the ends), `date` (ISO 8601, with parts of a second), `take` (the take's movie file name; missing if not known), `time` (the playhead, in recording seconds; missing if not known), `room` (the room it is about: `id`, `name`, `size`, `words`, `model` and `camera` with `width` and `height`, as in its `room.json`), `prompt` (what the AI would be told for this room when he wrote it: his own prompt if he set one, else the app's words for the room's `words`) and `app` (the app's version; missing if it has none).
- `room.png`: a copy of the room's `room.png`.
- `frame.jpg`: a copy of the room's `reference.jpg`, the frame it was made from. Only if the room has one.
- `desk.png`, `matte.png`: copies of the room's. Only if the room has them.
- `room.json`: a copy of the room's, for where the frame sits and where the desk starts.

The copies are the files as they are on disk, never encoded again. The room's own folder is only read. The app shows no list of it: it is for whoever fixes how rooms are made next. `RoomFeedback.all()` reads them, newest first. A folder with no readable `feedback.json` is skipped. New in 1.38; in this folder in 1.50.

### Moving the old places in

At every launch, early, and cheap when there is nothing to move, what older versions wrote elsewhere is moved in. Nothing is copied and forgotten, and a move that fails leaves the old thing where it is and is tried again next launch.

- Each `Free the Cam/Generations/*.json` moves to `scripts/runs/`. A file with a name that is taken there keeps both: ` 2` is added before `.json`. The old `README.md` is dropped, and the empty old folder removed.
- The ratings in `Application Support/Recorder/script-feedback.md` and in the content library's `_Playbook/script-feedback.md` (when a library folder is set and there) are merged into `scripts/ratings.md`. An entry the same in date, Good or Bad, type, style, length, audience, script and why is kept once; the rest are newest first. Text in an old file that is not an entry is kept at the bottom under `## Kept from <old path>`. Each old file then goes to the macOS Trash.
- `~/Library/Logs/Recorder/learning.jsonl` moves to `clean-up/learning.jsonl`. If both are there, the old lines go first.
- Each folder in `Free the Cam/Room feedback/` moves to `frame-expansion/`, with ` 2` added when the name is taken, and the empty old folder is removed.

### Export and clear

Settings, AI, Learning, under Training data has three buttons. Show in Finder opens the folder. Export... copies the whole folder to a place the person picks, as `opencam-training-yyyy-MM-dd/` (` 2`, ` 3` when that is there), and adds `scripts/runs.jsonl` inside the copy: one run on each line, the same fields as a run file, compact with sorted keys, oldest first so the newest is last. The folder itself is only read. Clear... asks first, then moves everything in the folder except `README.md` to the macOS Trash; the app goes on, and every writer makes its folder again when it next writes.


### Guest screen video in 1.147

The host records incoming display video on its own clock. Each part uses the guest store’s full segment format with the identity `guest-screen-<guest suffix>`. The timeline has a separate picture card with that ID and no voice files. Adding the card in the editor leaves the original camera and screen recordings intact.

## Library backups (1.148)

Each selected parent has an OpenCam Backups folder. A published `Library <UTC timestamp> <UUID>` directory contains the recordings root contents directly, including hidden entries, empty directories, project packages, originals and version files. No paths in these files are rewritten. Verification covers names and file bytes, not filesystem attributes or provider uploads. A hidden `.incomplete-<UUID>` is unpublished staging, never a restore source. Links, special files, nested volumes and read errors fail the copy. The app stores target paths and identities, automatic preference and last 50 log entries in local defaults.

The universal editor chat keeps its own local `Edit chats/<take folder>/chat.json` beside Script chats. The key uses the recording name, which stays the same when a take is retitled. The JSON array retains requests, replies, proposed actions with transcript targets and approval decisions. Context selection sends bounded excerpts of recent and relevant earlier exchanges. It never truncates the local conversation.
