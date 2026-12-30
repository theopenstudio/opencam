# Export

Get the video out.

## Rules

- What you see in the editor is what is exported.
- A finished video has the [keys and passwords](../editing/keys.md) in its screen covered. It waits for that look, and asks about what is left. The raw package and the separate tracks show everything.
- What is [hidden on the timeline](../editing/layers.md) is in no finished video. A raw package keeps it, marked as hidden.
- An export never replaces an earlier one.
- Size: Same as camera (the default), 1080p or 4K. The frame keeps its shape: 1080p fits in 1920 x 1080 and 4K in 3840 x 2160, lying or standing, so a square is 1080 x 1080 or 2160 x 2160. The menu shows the real pixels of this take.
- A chosen size is drawn from the original recordings, never made larger from a smaller picture. Everything on the picture is placed by its share of the frame, so it looks the same at every size. Same as camera is made exactly as it was before there was a choice.
- One plain line says when a size keeps more detail, and only when something shown in the take has it. Otherwise it says a bigger size only makes a bigger file. A screen that is hidden doesn't count.
- With a frame expansion the video is 3840 x 2160 already. There, 4K draws your picture inside it from the recordings at the size it shows, where Same as camera draws it at the camera's size first.
- The size is one setting of the app, like the other export settings, and goes for every finished video: Export, Save To, Everyone together in Separate Tracks, and Copy Finished Video for Claude. The raw package, the separate tracks, and what goes to Footage are as recorded.
- The encoder picks the bitrate for the size, as before. If the disk fills up, it says so and leaves nothing half made.
- A raw package has everything that was recorded, with the cuts, for an editor. Its videos are the camera files as they are: whole, uncut, no color. Its edit files for Final Cut Pro, DaVinci Resolve and Premiere Pro scale the camera to fill the take's frame, as the app does. Zooms are not in them. With several monitors, each is on a track of its own.
- A raw package never looks like a finished video: not in the Export menu, not in what the app says when it is done (Raw files saved, never Exported), and not in its README.
- Separate Tracks lists what any take is made of: Everyone together, Camera, Camera 2, Screen (and Screen 2 and up, for each other monitor), Microphone or Sound, Transcript. Only what exists is listed. A file that is missing, damaged or still being recorded says so, and has no Save.
- A saved track is the file as it was recorded, copied byte for byte: no cuts, color or cleanup, nothing encoded again. The original is only read.
- A track in several pieces (added to later, or recorded over) is saved as `Part 1`, `Part 2` in a folder. They are not joined, because pieces from different cameras or sizes can't be joined without encoding. If a piece is missing, the rest is saved and the row says so.
- Microphone is the mic's own WAV. The sound of a video that was brought in is called Sound. If there is no sound file at all, Sound is taken out of the video as it is, into an `.m4a`, and the row says there is no separate file.
- Everyone together is the ordinary export, as Save To makes it. Transcript is what is said in the finished video, with times.
- Saving a track never replaces a file: a name that is taken gets a number. What is saved shows up only when it is whole. It can't go in the folder of the takes, where it would be mistaken for one.
- If more than half of the recording would be left out, it asks first and lists the longest stretches and why.
- Save To exports the final MP4 of one take, or several in turn, into a go-to folder in one click. Other Folder... picks any folder, and it joins the list: the last 6 folders used, last first, with Movies when there are none. A folder that is gone is left out. Two folders with the same name show their parent. Clear List empties it. The recording is always saved by itself; Save To is for the finished video.
- Copy Finished Video for Claude (part of [Make Overlays](../editing/overlays.md) from 1.53 to 1.79) is for when the person is done editing. It exports the finished video the ordinary way into a folder `<take>_for-claude_vN`, with `notes.md` and `notes.json` (if there are notes) and `transcript.txt` and `transcript.json` (if there is a transcript), all in the finished video's time, and copies a short message that says where they are. For each note it also makes `stills/note-01.png` and so on: the finished video at the note's start with the note's box outlined, read from the finished file once it is written, one at a time and off the main thread. A still that fails is skipped, and none are sent anywhere. It has no cut lists, no raw files and no brackets.
- It reuses the newest such folder if the take hasn't changed since, and the notes still say the same (not counting which stills were made), and otherwise makes a new version. Notes shorter than the shortest note in Notes Settings last that long in the notes of every export, never past the end of the video. It shows progress and can be cancelled like any export. A cancelled or failed one copies nothing and leaves no folder.
- Copy Raw Files for Claude is the older handoff, for an agent that edits from the original files. It uses the newest raw package, or makes one if the take was changed since. The two are labeled so they can't be confused: finished video, or raw files.
- Exports, in a take's right-click and "..." menu, lists everything exported from that take, newest first, with its kind, version, title and date: videos, voice, raw packages, folders for Claude, and finished edits other programs left in the project's exports folder, like a reel Claude made (`<take>_reel_v1`). It is one level. Clicking an export plays it (a raw package, with no video of its own, shows in Finder). Copy Caption sits right under the export it belongs to. An export with several videos, as in a test with versions, shows its name and then each video to play. Show in Finder at the bottom opens the folder. It is there only when the take has exports, and only for one take. It reads the folder each time the menu opens, so an edit Claude just made shows without restarting.
- Claude learns each take's exports folder from `list_takes`, and is told to put a finished edit there as a new numbered folder and never replace one.
- An export of any kind moves to another project with its take and goes to the Trash with it.
- Every export's name ends with the title the person gave the take, and versions keep counting across titles. Older names are still found, and never renamed.

## How to

1. Click Export.
2. For a video to post, choose Video for posting. For just the voice, choose Voice only.
3. To pick how big it is, open Size in the same menu first: Same as camera, 1080p or 4K. Choose 4K if you shared a screen with small text. It is remembered for next time.
4. For editing software, choose Raw Package. It is the camera files, not cropped to your frame and with no color, so don't post those.
5. For Claude to add graphics, b-roll and captions, open the Overlays tab, or choose Make Overlays under Export, check what Claude will get, and click Start. To work with Claude yourself, choose Copy Finished Video for Claude and paste what it copies.
6. To see what was exported, including a reel Claude made, right-click the take, or click its three dots, and open Exports. Click one to play it. Copy Caption is right under it.
7. To save the finished video somewhere, open Save To in the same menu and pick a folder, or Other Folder... to add one.
8. To get the camera, the screen or the mic on its own, choose Separate Tracks in the same menu, or under Export in the editor. Click Save on a track, or Save All, and pick a folder.

Click the x on the Save to progress or result notification to hide it. Saving continues when its notice is dismissed.

## Decisions

| Date | What was wrong or missing | What changed |
|---|---|---|
| 2026-12-28 | An export could be made before anybody saw a key in the screen. | Export waits for the look for [keys](../editing/keys.md), says how far it is, can go on without it, and asks about what is left (ARI-1288). |
| 2026-12-23 | The video was always the camera's size, so with a 1080p camera and a sharper screen the screen's text came out softer than it was recorded. | Size under Export, drawn from the recordings. The default stays, so nobody's exports change. It is a menu row, not a window, and it only recommends a size when the take has the detail for it. |
| 2026-12-17 | Save to progress could not be dismissed. | Progress and results use the shared notification banner. |
| 2026-12-06 | An editor needs the whole recording, not the cut one. | Raw package. |
| 2026-12-07 | A raw package left out nearly a whole talk. A 5 second Record over had replaced 68 seconds, and nothing said so. | Record over replaces only what is recorded, and the export asks before leaving out most of a take. |
| 2026-12-07 | Telling an agent where the files are took several copied paths. | Copy Handoff Prompt for an Agent. |
| 2026-12-08 | The handoff gave Claude the raw recording, cut lists and a transcript with cut words in brackets, but the person was done editing and wanted graphics, b-roll and captions on the finished video. | Copy Finished Video for Claude hands over the finished video, its notes and its words in the finished video's time. The raw handoff is now Copy Raw Files for Claude. |
| 2026-12-08 | Exports were hard to tell apart by file name. | Their names end with the take's title, and versions keep counting across titles. || 2026-12-08 | An agent adding a graphic or a photo had the words of a note but not where it sits on the picture. | The finished folder has a still of each note's box on the video, and its notes say placement and link. See [Notes](../editing/notes.md). |
| 2026-12-13 | Copy Finished Video for Claude named the file, not the job, and edit means all of editing. | Make Overlays with Claude. Claude saves its result as `<take>_overlays_vN`, which shows as Overlays under Exports. |

| 2026-12-12 | A reel Claude made from a take sat in the project's exports folder, but the only way to it was Finder, and Claude had to work out where that folder was. Moving or trashing the take left it behind. | Exports in the take's menu, `list_takes` gives the take's video and exports folder, and any export moves and goes to the Trash with its take. In the menu, not on screen, so the window stays simple. |
| 2026-12-13 | Exports had a menu inside a menu for each export, Copy Caption was two levels down, and Save to Media named nothing anyone knew. | Exports is one level, click to play, Copy Caption under its export. Save To keeps go-to folders, like Open Recent. |
| 2026-12-23 | The camera, the screen and the mic were always recorded separately, but the only way to get one was a whole raw package, made for editing software. | Separate Tracks lists them, each with its own Save. The list is one value in `Interop` that does not know which room a take came from, so a guest can be one more track and a backup can read the same list. |
| 2026-12-15 | Ariel exported a vertical take and got a "square" video that looked worse. It was a raw package, and the app said Exported, as for a finished video. Its edit files also never told the other program to fill the vertical frame. | The edit files fill the frame. The app, the menu and the README say a raw package is not the finished video. |
| 2026-12-29 | A package of a call didn't say in its data who spoke. | `transcript.json` has a speaker for each word, a raw package has one too, and the readable text names each line when two or more spoke. |
| 2026-12-29 | Something hidden in the editor had to be left out of every export, without being lost. | Exports leave hidden layers out, and the raw package keeps them, marked (1.142). |

## Code

`TakeTracks` (what a take is made of), `TrackSaver`, `TrackSaving` and `TracksSheet`, `Exports` (reads the folder), `ExportsMenu`, `SaveLocations` and `SaveToMenu`, `ExportSize` and `SizeGain` (the sizes, and what they are worth), `ExportSizeMenu`, `ExportJob`, `TakeActions`, `FinishedPackage`, `ExportName`, `Timeline.leftOut`, `EditMedia.build`, and the `Interop` target.
