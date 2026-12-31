# Versions

Keep the film as it is now, try something else, and go back and forth.

## Rules

- A version is the whole edit: cuts (also the ones made in the transcript), splits, notes, the notes for the whole video, layers with their captions and B-roll, masking, color, sound, the frame and its expansion, layouts, camera switches, added parts, and its own undo steps.
- The take's name, what it was recorded into and a camera file it still waits for belong to the take. They are the same in every version.
- Recordings are never copied. A version names the ones it needs, and Clean up unused parts and the Trash leave those alone.
- Going to another version loses nothing. If the film isn't the same as any saved version, it is saved first, as Autosave before switching.
- Nothing is saved twice: a film that is the same as a version isn't saved again when you switch.
- Deleting asks first. The version goes to the Trash, and the open film and the other versions stay.
- A list of versions that can't be read, or is from a newer OpenCam, is never replaced. Then nothing counts as unused either.
- No saving or switching while the take is recorded into, exported, worked on by a job, or having a frame expansion made. The app says why.
- A take with versions says how many on its card in All footage and the Cutting room. The v2 in the other corner is the newest exported video, not one of these.
- The words that were heard are made from the recording, so they are the same in every version. What differs is which of them are cut.
- Claude can list versions. Saving and switching go through the app, and need Let agents edit directly. A job in the background can only list them.

## How to

Choose History in the editor panel to review saved changes across versions. Turn off Group repeated edits to see every recorded action. Save version keeps a cut you want to revisit.

1. Open a take and click Save version, or press `Cmd+S`. Type a name, or leave it for Version 1, 2, 3.
2. Go on editing.
3. Click the current name. Changed means the working edit differs from that version. Choose Version history, pick a version and drag the slider to compare playback time side by side. Open version switches. Close leaves the working edit alone.
4. Rename and Delete are in the same menu.

## Decisions

- 2026-12-31. History starts when this release records an action. The compact view groups repeated labels without removing events.

| Date | What was wrong or missing | What changed |
|---|---|---|
| 2026-12-31 | The version count did not identify the open edit. | Show its saved name and Changed. Render both edits independently before switching. |
| 2026-12-17 | Ariel: "we should definitely have a way to version a film." Trying another cut meant undoing, at most 10 steps, or giving up the first one. | Save version and the Versions menu, with the count on the take (ARI-717). |

## Not covered

A version points at saved frame expansions, files in a job's or project's assets and clips in your library. If you delete one of those, every version that used it misses it.

## Code

`FilmVersions` in `Document` keeps them, see [FORMAT.md](../../FORMAT.md). `Sources/App/Editor/Versions.swift` is the button, the menu, the questions and what the app does: it saves what the editor has in hand, and after a switch opens the take again at the same moment. `EditorModel.settled()` gives the edit as it is this moment.
