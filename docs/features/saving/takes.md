# Takes and projects

Find, name, sort and trash what you recorded.

## Rules

- A take is renamed by clicking its name above the picture. In the list, double-click it or right-click.
- The name is always visible.
- The video file keeps its own name, so nothing that points to it breaks.
- The take that is open in the editor has a trash can beside its name, for all of it. It is also in the Take menu, and when you right-click the name. The editor closes after it, and Put it back works.
- Trashing from the Cutting room or All footage always asks first. It names the takes, and says how much space they use and whether Footage has copies.
- Cmd-click selects one more take, Shift-click everything up to it, Cmd A all in the project. With a selection, a plain click toggles another take. With no selection it opens one.
- Delete trashes the selected takes, unless something is selected in the editor. Put it back brings all of them back.
- Trash means the macOS Trash. Put it back works.
- Trashing a take takes everything the app made for it: video, sound, screens, parts, exports, edits and saved transcripts. A part another take plays stays.
- The message says how much space emptying the Trash frees. If Footage has a copy on this Mac, it says so and shows it in Finder.
- If Footage has copies of takes that are being deleted, the person picks: only from OpenCam, which is the default, or everywhere. The question lists what goes and how much space it takes, with a warning in red.
- Everywhere runs Footage's own `footage trash`, which checks that each copy is byte for byte the same, and moves it to the Trash. Footage's copies go first. If one can't, nothing is deleted. Put it back brings back both.
- Nothing on a camera's card is touched. Only the person's click does this, never an agent. A Footage that can't do it isn't asked, and then this isn't offered.
- Takes are cards in the Cutting room: the picture fills the card, the length is in a corner, the version of the finished video (v2) in another once there is one, and how many [versions](../editing/versions.md) you saved in a third. A selection circle stays visible and the menu appears on hover.
- Parts recorded into a take are not takes of their own.
- Right-clicking a take and its "..." button show the same menu. With several selected, it applies to all of them. A project has one too.
- Moving takes to another project moves their parts, edits and exports, also what another program exported from them, like a reel from Claude. Files are renamed, never copied, all or nothing. If the Mac stops halfway, the next start puts them back. Move back undoes it.
- Right after you stop, one Project menu puts the new take in a project, in Unsorted, or in a new project made from it. It is in the bar over the editor and in the line in Record, and its face shows the project's name.
- New project from this... asks for a name, filled with the take's name. The take moves in and is marked as the project's rough draft (the Rough take mark). Nothing is sent to an AI.
- Picking or making a project there also picks it for the next takes.
- The take stays open while it moves, at the same place, with the bar. An edit made just before is saved first, and later ones are saved where the take is now.
- Move back undoes it: the take, the mark if this put it there, the project that was picked before, and a project made only for this, if nothing at all is left in it.
- A move that can't be done leaves the take where it was and says why: no name, a name that is taken, a file in the way, or the take still being used (a video being made, a copy or send, a job, a frame expansion, files being copied in, or a call that is on, for a call's take). No empty project is left behind.
- Deleting a project asks first. It is refused while a take in another project plays something in it.
- Projects are folders in a row at the top of the Cutting room: All Takes, Unsorted, each project, then New Project. Each says how many takes it has. The one shown is filled.
- A take is in exactly one project, because a project is a real folder on disk. Overlap, like a series that is also motivational, is what tags are for.
- All Takes lists takes from every project, newest first, and each card says its project. Current shows unposted takes, Editing shows active edits, Edited shows automatic takes with a finished video, Done shows takes marked as posted, and All stages shows every take. It only changes what is listed: new takes and imports still go to the project picked last, which Record's button shows.
- Dropping a take on a folder moves it there. If it is one of the selected takes, all selected takes move. All Takes takes no drops.
- Right-clicking a folder renames it, shows it in Finder or moves it to the Trash, with the same questions as the project menu.
- Takes with no project are called Unsorted. Their folder is still `Inbox.ftc`, so nothing that points to it breaks.
- Footage lists every take where it is, with List takes in Footage on in Settings (it is on at first). Nothing is copied, and Footage only reads a take: it can't move or delete one. It hears about takes that are new, gone, moved or renamed, never about cuts. If it can't be told, nobody is bothered: the log says why.
- Listing a take has Footage write down its words on the Mac, then send them and four pictures to Claude for a summary. Keys and passwords found in the pictures are covered first. Settings and How to say so. Turning the switch off stops that at once.
- A take is copied to Footage only with Copy every take to Footage on (off at first), or when it is filed on a drive from Footage's own page. There is no Send to Footage in the menus: Footage is one person's archive, not something every person has. Takes that Footage has say so. Without Footage installed, none of this shows.

## How to

In Recording saved, choose **Project > New Project…**, type a folder name and click Done. Switch back to an existing project to cancel creation. A solo screen capture suggests **Screen recordings** unless you already chose a project. **Stream** is an empty destination until you file something there. Duration and private calls never count as broadcasts. Only live rooms are offered. Earlier takes remain in All Takes.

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

Click the trash can beside the last take above How to. Check its name, then click Move to Trash or Cancel. If the take is busy, wait for the work shown there to finish and click Try Again. A separate folder copy stays. Put it back restores the original.

In Record, edit the suggested next take name before recording. Click the folder pill labeled Project if no folder is selected; after selecting one it displays that folder name. New unassigned takes still go to Unsorted.

1. Open the Cutting room, on the left. Click a take to edit it, or use the arrow keys and Return. Right-click a take, or click its three dots, to show it in Finder, see its exports, save the finished video to a folder, move it or trash it.
2. Choose Current, Editing, Edited, Done or All stages. After posting, right-click a take and choose Mark as Posted (Done). Choose Move Back to Current to reopen it. Its status follows it in All footage and Finished videos. Cmd-click or Shift-click to pick several takes.
3. Click a project folder at the top to see its takes, or All Takes and All stages to see everything. New takes are saved in the project you picked.
4. To move takes, drag one onto a folder. Cmd-click several first to move them together.
5. To trash the take you are editing, click the trash can beside its name. To trash one from the list, click the trash can in the Cutting room or right-click an original take in All footage and choose Delete. You are asked first, and Put it back brings it back. What you just recorded has a Delete button on the line that says it is saved, which does not ask, and the last take card at the bottom left has a trash can, which does. For a filed copy in All footage, open the original in the Cutting room to delete it.

6. Click the x to dismiss a move or Trash confirmation. Undo in the Cutting room still works while the confirmation is recent.
7. Right after you stop, click **Project** in the bar at the top (or in the line in Record). Pick a project, or **New project from this...** and name it. Click Move back to undo.

## Decisions

- 1.153. Stacks are named sections of separate recordings. Membership never combines media or replaces an edit or a saved version. Project moves and Trash continue through the existing checks.

- 1.153. Keep edit plans, ratings and local tags separate from posted status and the media. Use one delayed, silent source preview across both grids and read only existing words on demand.

| Date | What was wrong or missing | What changed |
|---|---|---|
| 2026-12-31 | Closed room folders crowded the project list. | Show only occupied rooms, keep ordinary folders and offer two built-in destinations. |
| 2026-12-30 | Clicking the last take’s trash can could appear to do nothing during a copy check. | Use the saved movie while the library refreshes. Give it a separate target and ask beside it. Show busy reasons there and check again before moving anything (ARI-1412). |
| 2026-12-29 | The four pictures of a take that go to Claude could show a password. | They are covered on the Mac first (ARI-1336). |
| 2026-12-28 | A new take could only be filed by going to the Cutting room and dragging it onto a folder, and a new project had to be made first, apart from the take. | A Project menu right after Stop, with New project from this... (ARI-1264). The project picked there is also where the next takes go. |
| 2026-12-27 | The take that was open in the editor could not be deleted there. You had to go back and find it. | A trash can beside its name, with the same question. |
| 2026-12-18 | Posted takes cluttered ongoing work. | A take can be marked as posted and reopened, with matching workflow views across the Cutting room, All footage and Finished videos. |
| 2026-12-17 | Unsorted on the recording bar described storage but did not invite a project choice. | Project is the empty selection prompt; a selected folder shows its own name, and the take title can be edited before recording. |
| 2026-12-17 | Move and Trash confirmations had no close button. | They use the shared notification banner. Undo remains available while the confirmation is recent. |
| 2026-12-15 | The takes were a narrow list beside the recorder, in the way while recording and small to look through. | They are cards in a room of their own, the Cutting room. The last take is always one click away in the sidebar (ARI-641). |
| 2026-12-06 | Parts showed up as separate takes. | They belong to the take they were recorded into. |
| 2026-12-07 | The name in the editor could not be changed, and disappeared in a small window. | Click to rename. It has a line of its own when there is little room. |
| 2026-12-07 | Deleted takes still filled the disk: parts stayed behind, and Footage had copies nobody could see. | Parts go too, and the message says what is left and where. |
| 2026-12-07 | One click deleted a take, and only one at a time. | It asks first, and several can be selected. |
| 2026-12-07 | Every take was copied to Footage by itself, which filled the disk. | Sending is by hand. The old automatic setting no longer counts, and a new switch is off. |
| 2026-12-07 | Takes could only be moved one at a time, with no way back, and their parts stayed behind. | Several at once, with their parts, and Move back. |
| 2026-12-07 | Deleting a take left Footage's copy, which had to be found and deleted there. | Delete Everywhere, through Footage, so its list stays right. |
| 2026-12-07 | Nobody knew what Inbox.ftc was. | It is shown as Unsorted, and How to explains it. |
| 2026-12-13 | The take menu had Fix Stretched Picture, a rare repair that did nothing on a click, and Send to Footage, which most people can't use. | Fix Stretched Picture is only on the picture in the editor. Send to Footage is only the switch in Settings. |
| 2026-12-15 | Takes were missing from Footage unless every one was copied there, and copying had filled the disk. | Footage lists them where they are, with no second copy. Copying is a separate switch, still off (ARI-639). |
| 2026-12-17 | Ariel wanted folders to organize what he filmed, and didn't know projects existed: they were hidden behind one small button. | Projects are a row of folders with counts, All Takes shows everything, and takes are dragged onto a folder. One project per take, Ariel's pick. |
| 2026-12-17 | Deleting an original take from All footage was refused even though its menu had Delete. | All footage opens the usual OpenCam Trash question for one or several original takes. |
| 2026-12-12 | A reel Claude left in a take's exports stayed behind when the take moved or went to the Trash. | Any export of the take, by its name, goes with it. |
| 2026-12-29 | A take recorded by accident had no easy way out. | Delete where the take says it is saved, and on the last take card. The first doesn't ask: the take is a moment old and Put it back follows. |
| 2026-12-29 | Getting a take's words out took an export. | Copy Transcript and Save Transcript... on the take's menu. |

## Code

`TakeLibrary`, `TakesList`, `ProjectFolders` and `TakeActions`. A title is saved in the take's edit: see [FORMAT.md](../../FORMAT.md).
