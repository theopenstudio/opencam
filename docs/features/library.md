# Library

Everything you filmed, in one place: all footage, B-roll, finished videos and photos.

## Rules

- Footage copies, describes and keeps the clips. The Library only runs the `footage` command. It never reads Footage's database or settings. What Footage's own page does can be done here too, and that page stays.
- Moving or deleting takes a click and then a click on the question. The question says what happens to which clips, and where they go. No key answers it, and no agent can ask it. Footage refuses both without `--confirmed`.
- Takes open in the editor. Deleting an original take here opens OpenCam's own Trash question, with Put it back and the choice to delete copies in Footage if it has any. If the clip is a filed copy, open its original in the Cutting room to delete it. Select takes and other clips separately to delete them.
- Everything that is deleted goes to the macOS Trash.
- The title and the description look like boxes to type in. Return, or a click somewhere else, saves.
- Describe Again asks Claude for one clip at a time, and other changes can go on. What was typed by hand stays. If Claude doesn't answer, the old words stay and a line says so.
- What the AI does with footage by itself is set in Settings, AI, Footage. See [AI instructions](editing/ai-instructions.md).
- The grid has every clip that can be opened now and isn't in an archive. The counts, sections, filters and search are about those.
- An archive is never mixed in. It is one line above the clips, and opens with a click. Inside it, the same grid shows only what is in it.
- Anything on a drive or card that isn't plugged in doesn't show, also when a small copy of it is on this Mac. Its drive is one line, marked Not connected, that can't be opened and gives no count. It comes back by itself.
- These hold everywhere footage is listed: the rooms, the Cutting room's panel, Home, clips linked to an idea, Import from Footage, and Claude's search.
- A clip plays from its file, or from the small preview on this Mac if the file can't be read. A video that uses a clip still shows its small copy with the drive out.
- An original OpenCam take with continuations shows the combined recorded duration and plays every part in order, before the cuts. A filed copy and a clip used as footage in another video play the source file.
- The Library is rooms in the sidebar: All footage, B-roll, Finished videos and Photos, each with its count. B-roll and Photos come from Footage, so without it they have no row.
- Opening a take, starting a recording or importing leaves the Library, and what played there stops. The camera rests while you are in it, and only a click or `R` brings it back.
- The Storage control at the top right counts only the configured Footage library/archive, an external recording destination and explicitly registered disks. Hover to see each name and connection state, click to open Storage settings. Camera cards and other loose footage drives are still visible in the Library.
- Search looks in titles, tags and what was said. A clip found by its words opens at that moment.
- All footage and B-roll have one row of filters: All, Label (the clip's sections), Location, Camera, Status and Sort. B-roll also has Not used yet. All clears the filters, and each menu can be cleared on its own. Import beside the room title opens the video picker directly. Export beside it copies selected original footage into a folder you choose. A continued take has its original parts numbered in a folder, in recording order. If an original is unavailable, the export reports that clip and still saves any other selected originals. Existing files are never replaced.
- With no Footage, the Library has your own takes and finished videos. That is not an error. An older Footage shows what it can. If Footage is slow or fails, what was there stays and a line says what happened.
- Pictures are read off the main thread and kept, and only for the cards on screen.
- A card that is plugged in opens the app on the Library, with one line: which card, how many new clips, what is happening. Never while recording: it waits, and shows after the take. A take that is open or a script being written is not replaced: the line shows over it, with Show Library.
- Nothing on a card is imported or deleted from the choosing card until its button is clicked.
- A clip Claude made with AI is in B-roll with the rest, marked Made by AI, with the words it was made from and its job. It belongs to the job, so it can't be edited, moved or deleted from here.
- Used in is kept by Footage, in the clip's own note. The app only says which take uses a clip and when it stops. Nothing else in the note changes.
- The [Cutting room's panel](editing/layers.md) shows this same list. There is no second one.
- Current, Recorded, Editing, No edit planned, Edited, Done, Picks, Pass and All stages narrow All footage. Unassociated footage remains in Current and All stages. Marking a take as posted moves it and all of its finished videos into Done. The editor’s footage panel still offers every source clip.
- Finished videos are the exports the app already lists on each take. Raw packages are not videos, so they are not there.

## How to

### Organize takes

1. Hover over an original recording. Click the pin to keep it in Pinned, or the folder to move it to a project. Click the pin again to undo. Use Newest first in All footage to see the groups.
2. Click a corner circle, then click more cards to select or deselect them. Choose Add to project for an existing folder, Group for a new one, or Trash to review before confirming.
3. Drag to a folder at the top, to Trash for confirmation, or onto another take to name a new project for both. Escape cancels the drag. A take waiting for its camera file keeps its attachment target.
4. For alternate recordings choose Stack and enter a shared title. Browse and edit each separately. Select the members and choose Mark, Remove from stack to undo. A pinned member appears in Pinned with its stack title.

### Review takes

1. Browse newest first. Today and Yesterday come first, then the previous five days by weekday, then Older. Compare the time, active cut count, time removed and a short excerpt from a saved meeting or local transcript. No transcription or remote job starts.
2. Rest on the picture for a silent preview of the source file. Move sideways to skim and leave to stop. Open the take to see all continuations and the actual edit.
3. Click the stage for Editing or No edit planned. Automatic status restores Recorded, Editing with saved history or Edited after export. Posted takes stay Done until moved back to Current.
4. Click thumbs up to Pick or thumbs down to Pass. Repeat to clear. Use Picks or Pass to find them again. Neither deletes a recording.
5. Select circles, then Mark a group or enter a local tag in Tag takes and press Return. Remove it in the status menu. Select none clears the selection.
6. Choose Editing and Resume edit to reopen a cut. New shoot opens Studio for a separate recording. Continue recording adds to the previous take.

### Library backups

1. In Settings, Storage, choose an existing parent folder for each destination. Use a synced Google Drive folder or a mounted R2 folder under Custom. No account keys go into OpenCam.
2. Click Back up beside one folder or Back up all. After each saved recording is off initially. Turning it on makes full snapshots, so plan space accordingly. Cancel stops the batch. Starting a recording also interrupts it. Retry after changes to the library settle.
3. Look for Verified in Backup log. Wait for your provider to confirm any cloud upload separately. Only the current recordings folder is included. Back up external assets separately.
4. To restore, download a verified Library folder from OpenCam Backups. Copy the entire folder to a new, empty location and name the copy OpenCam. In Settings, General, choose this folder under Recordings go in. Check project names, play a take and inspect versions. Select the previous folder to go back. Never merge folders or restore an incomplete copy.

### Registered storage

Hover over Storage in the upper right to see the tracked drives and their connection state. Click it to open Settings, Storage, where Register drive adds an external disk and Forget removes its registration.

In Jobs, choose Footage transcript, Footage description or Footage sections to review a pass and leave feedback.

1. Choose Library in the File menu, press `Cmd+L`, or click All footage on the left.
2. Choose Label, Location, Camera or Status to narrow the clips. Click All to clear these choices, or Sort to change the order. Click Import beside the title to bring in video files.
3. After posting, right-click a take and choose Mark as Posted (Done), or click Mark Take as Posted on its finished video. Choose Done to find it later. Right-click to move it back to Current.
4. Click the checkmark on each clip or Cmd-click to select footage. Click Export beside Import and choose a folder.
5. Click a clip to play it. A take you continued plays its full recording, including the parts recorded later. Click a line of what was said to jump there, and right-click one to correct it.
6. Type in Title or Description to change it. The round arrow has Claude write them again, and the gear opens what Claude is told. Sections, tags, status and idea are beside the picture. `Cmd`-click several clips to change them together.
7. To move, archive or delete, right-click a clip or open Change on its page. Deleting original takes uses the same question as the Cutting room. If you see a filed copy, delete its original in the Cutting room. You can also select original takes and press Delete.
8. Click Storage in the upper right to see the configured and registered drives.

9. Click the x on a Library notice to dismiss it. Try Again and Show Library are still available while their notice is open.

## Decisions

- 1.153. Hide source pictures and hover playback on protected or unverified linked takes. Clear selection on filter changes and follow day sections with the arrow keys. Prefer a saved meeting summary, otherwise extract sentences locally from up to 60,000 transcript characters and 500 sentences. Refresh after saves.

- 1.153. Stacks are named sections of separate recordings. Membership never combines media or replaces an edit or a saved version. Project moves and Trash continue through the existing checks.

- 1.153. Keep edit plans, ratings and local tags separate from posted status and the media. Use one delayed, silent source preview across both grids and read only existing words on demand.

- 1.148. Keep each backup independent of the per-take handoff. Publish only after reading every file back. Restore by choosing a separate library so the current one stays intact.

| Date | What was wrong or missing | What changed |
|---|---|---|
| 2026-12-18 | Posted and ongoing takes appeared together. | Workflow views in All footage and Finished videos follow a take’s posting status, shared with the Cutting room. |
| 2026-12-18 | Every mounted volume cluttered the status row. | Storage counts configured and explicitly registered destinations, with names and states in Settings. |
| 2026-12-18 | Drive and card names were slow to appear. | An immediate label beneath each status icon shows its name and connection state. |
| 2026-12-17 | Only the main library drive had a persistent status. | The window status row names each drive and card and opens the library drive list. |
| 2026-12-17 | Library notices had different close controls, and some could not be dismissed. | Library notices and card arrivals use the shared notification banner. |
| 2026-12-15 | Clips were in Footage's page in a browser, and takes in the app. | The Library, with the same clips, changes and questions as the page (ARI-634). |
| 2026-12-15 | What was said beside the details made the page wider than a small window. | It sits under the picture. |
| 2026-12-15 | Plugging in a card opened the browser. | Footage opens `freethecam://library?plugged=<card>`. Without OpenCam, the old page still opens. |
| 2026-12-15 | The Library had its own list of rooms over the window, opened with a film button. The new look has a sidebar for that. | Its rooms are rows in the sidebar, with the drive line at the bottom. The film button and the second list are gone. |
| 2026-12-15 | Used in was always empty, so Not used yet showed everything. | The editor tells Footage, with `footage used`. |
| 2026-12-15 | Ariel: "make it so I can edit the title, the text of the description". They could be edited, but were plain text with no sign of it. | Each is a box with its name above it, and Edit Title and Description is in the right-click menu (ARI-653). |
| 2026-12-15 | New instructions only counted for new clips, so there was no way to try them. | Describe Again with Claude, for a clip or several (ARI-653). |
| 2026-12-16 | Ariel: "The whole point is that they have access to footage". The app was public and Footage was not, so nobody else had a Library of their camera's clips. | Footage is in this repository, in `Footage/`, and the setup script installs it. When it is missing, Settings, AI, Footage links to how to get it. |
| 2026-12-16 | Footage always deleted a clip from the card once its copy checked out. That suits someone who asked for it, not someone trying it for the first time. | `clear_cards` in Footage's settings, off at first. |
| 2026-12-17 | Ariel: "If the archive that's holding all the photos is not plugged in, then it shouldn't show the photos inside of the footage. It should show that it's an archive, but it should show that it's inaccessible." 30 of 43 clips had a picture and nothing to play. | Archives and drives that are out stand apart, each on its own line. Before, clips of a drive that was out stayed in the grid and played small copies (ARI-716). |
| 2026-12-17 | All footage offered Delete on an original take, but clicking it only sent the person to the Cutting room. | Delete opens the same OpenCam question for the original, with its choice of copies and Put it back. |
| 2026-12-17 | Ariel continued an 8-minute take to 24 minutes, but All footage showed only the first file. | All footage shows and plays the whole original recording, including continuations. |
| 2026-12-18 | Footage could be imported from the library but not exported directly. | Select clips and click Export beside Import to copy the original videos to a chosen folder. |
| 2026-12-18 | All footage had category pills below a separate Filter menu, and Import alongside the filters. | One row with Label, Location, Camera, Status and Sort. All resets the filters. Import is beside the title. |
| 2026-12-17 | Automatic AI passes were hard to audit. | Footage records each batch or description in Jobs. |

## Code

`FootageRoom` (in `Interop`) is every question and change sent to Footage, behind `FootageAsking`, so tests use a made-up one. `LibrarySearch` finds clips and moments. `Sources/App/Rooms/` has the rest: `LibraryModel` is what is shown and done, `Confirming` the only place that makes a `PersonConfirmed`, without which nothing can be moved or deleted. `LibraryRoom` is the room on screen. The rooms are cases of `AppRoom` in `Sidebar.swift`, and `AppModel.room` tells `LibraryModel` which one is open, or that it was left. `AppModel+Covers.swift` and `MadeClips.swift`: what the editor needs from it, and the clips jobs made.
