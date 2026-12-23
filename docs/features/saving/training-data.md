# Training data

One folder on this Mac that holds everything the AI features learn from the person, grouped by feature, so it can be taken whole, understood, and cleared.

## Rules

- The folder is `~/Library/Application Support/Free the Cam/Training/`. It has one folder for each AI feature: `scripts/` (what Generate Script wrote and how the person rated it), `clean-up/` (what the person decided about Clean up's finds) `frame-expansion/` (what the person said is off with a room) and `jobs/` (what the person asked to change in a [job](../jobs.md), a file for each skill). Files and fields: Training data in [FORMAT.md](../../FORMAT.md).
- It stays on this Mac. The app never sends it anywhere. Parts of it go into a later prompt: the newest ratings and the scripts trained on into Generate Script, a few decisions into Clean up. Only what the person gave there, never a take, a video or a sound.
- A `README.md` at the top says in plain words what every folder and file is and every field. The app owns it and rewrites it when a new version changes its words.
- Ratings are always in `scripts/ratings.md`, never in the content library. Styles and audiences stay in the library: they are what the person gives the AI, not what they said about it.
- Decisions past the size limit move to `clean-up/older.jsonl`. Nothing is dropped. Prompts read only `learning.jsonl`.
- Every writer gets its place from one helper, `TrainingFolder` in `Document`, so there is one place to look and one place to change.
- At every launch the app moves what older versions wrote elsewhere into the folder: the generation records, both old ratings files (merged, no duplicates, newest first, the old files go to the Trash), the Clean up decisions and the room feedback. Nothing is copied and forgotten. If a move fails, the old thing stays and is tried again next launch. It does nothing, and costs nothing, when there is nothing to move, and never starts during a take.
- In Settings, AI, Learning, under Training data: Show in Finder opens the folder. Export... copies the whole folder to a place the person picks, as `opencam-training-yyyy-MM-dd`, with `scripts/runs.jsonl` inside it, one run on each line. A second export the same day gets ` 2`. Clear... asks first, then moves everything except the README to the Trash. The app keeps working with none of it.
- Learn from my edits, in the same tab, has Show and Clear for the decisions alone. Clear there moves both Clean up files to the Trash.
- `clean-up.log`, the run log, is not training data and stays with the logs.
- Under tests the folder is always a temporary one, and nothing goes to the person's Trash.

## How to

In Jobs, open a job, choose Good or Bad, add an optional note and click Save. Under Training/jobs/feedback, pending holds new ratings. Use each rating’s menu to move it to current or past. The next folder groups ratings by process or skill.

1. Open Settings, then AI, then Learning, and find Training data.
2. Click Show in Finder to look at the folder. Open the README first.
3. Click Export..., pick where the copy goes, and take the folder it makes.
4. Click Clear... to start over. It asks first, and what it clears goes to the Trash.

## Decisions

| Date | What was wrong or missing | What changed |
|---|---|---|
| 2026-12-13 | Ariel: one folder for all AI feedback, grouped by AI feature, kept on this Mac, with a way to export it and clear it. The feedback was in four places (generation records, a ratings file in the library or in the old Recorder folder, the Clean up decisions in the logs folder, and room feedback), and Export Training Data... only had the scripts. | One Training folder, a folder for each feature, a README, and Show in Finder, Export... and Clear... in Settings, AI. Older places are moved in at launch. Ratings are always in the Training folder. Decisions past the limit go to `older.jsonl` instead of being dropped. |
| 2026-12-13 | Export picks a place, not a file name. | The panel chooses a folder, and the copy is a new folder named for the day, so nothing is written over. |
| 2026-12-13 | The AI settings got a page per feature, with Learning for everything that trains. | Training data sits on the Learning page, under the two learning switches. |
| 2026-12-17 | Job changes were the only feedback kept for background work. | Save each rating independently with context and stage. |

## Code

`TrainingFolder.swift` in `Document` (places, README, moving in, export, clear). Writers: `GenerationLog.swift`, `ScriptFeedback.swift` and `Learning.swift` in `Assist`, `RoomFeedback.swift` in `Render`. Settings: `TrainingSettings.swift`, and the start-up call in `RecorderApp.swift`. Tests: `TrainingFolderTests.swift`, with `GenerationLogTests`, `ScriptFeedbackTests`, `AIGuideTests` and `RoomFeedbackTests`.
