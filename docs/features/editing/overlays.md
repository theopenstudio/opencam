# Overlays

The last stage of editing. Once the cuts, color and sound are done, Claude adds overlays on top of the finished cut: captions, logos, graphics, b-roll and sound effects, as the notes ask. "Edit" means everything in the app, so this stage has its own name.

Live edit with Claude takes a direct request instead of a note list. It requires the Claude plan selected in Connections, Claude Code signed in on this Mac and direct editing permission.

## Rules

- Overlays only ever add on top. The cuts, color and timing are the person's and stay as they are.
- The notes are the instructions. A note on the picture says what goes where (a logo, a photo, a headline); the notes for the whole video say the style.
- AI Overlays opens from the editor header. Choose Manual for caption and note tools. Captions can be added there at any time. Press W on the picture to write a note or use Suggest Notes to ask your connected AI for ideas based on the transcript of the parts you kept.
- The tab has: one line on what overlays are; the Make Overlays button; the take's jobs, each a click from its page; the notes in time order, each a click away from its place; Whole Video... for the notes for the whole video; what Claude made, each to play with Copy Caption beside it; and How Claude makes them..., which opens Settings, AI, Overlays.
- Make Overlays shows the chosen provider, model and notes. Start starts a [background job](../jobs.md) with that provider. It makes only what the notes ask for, and lays each piece on the take as a [layer](layers.md). It makes no video. Cuts and timing stay. Who added a layer links to its job.
- A click always says what it did. When the job starts, a line at the top of the room says so, with Open in Jobs. While the take is opening or its voice is being cleaned, it says what it waits for.
- Make Approved Overlays opens the same brief with only the approved suggestions. Unreviewed and rejected ideas and manual notes stay out of that brief. Approving a suggestion never starts a job.
- The review lists every included note with its time, tag, words, link, placement and place, then the notes for the whole video, with Your Instructions and Lessons to open. A note with nothing on it, or in a part that is cut, is marked and not sent. A note with only a tag or a link is marked and sent. With nothing to make, Start is off.
- A note that is done goes away as its overlay lands, in the same Undo. Notes are drawn over the picture, so one that stayed would cover its overlay. Claude says which note each layer is for, by its id. A note no layer names stays, and the app never guesses by time or place.
- Take back all brings back the notes those layers were made for. Deleting one layer doesn't: that is the person's choice, and Undo is there.
- The tab stays while the take has overlays a job made, also with no notes left.
- The page and the message to Claude are made from the same thing (`OverlayBrief`), so what is shown is what is sent. Exact Message shows it word for word.
- The instructions and lessons say how things look and sound, never what else to add.
- A note about how the film looks is an effect on the whole picture, never a title or a card about it. A [Transition](layers.md#transitions) note is the app's own work: Start lays it at once, as long as the note, without asking Claude.
- Claude lays only what a note asks for. A layer that names no open note is refused, unless the person wrote notes for the whole video. If it can't do a note, it leaves it and says so under Could not do.
- A post is the real one. `capture_post` takes a sharp picture of a post on X, TikTok or LinkedIn, or of a web page, in no window and without an account. A post that is gone, or behind a login, gives no picture, and nothing is made up in its place.
- A sound is the real one, never a person's voice made by AI. `find_sound` searches Myinstants and YouTube or takes a link, cuts out the words asked for, and listens again before Claude gets it. It comes at -16 LUFS without silence around it. Claude lays it at about 0.4 while the person talks, and louder in a pause.
- A still picture has at least twice the pixels it shows with, counted on a video 1080 pixels on its short side. A moving graphic has at least the pixels it shows with.
- Claude can't finish before it has looked. `check_layers` sends back the real frames of the finished video, with the start, middle and end of every layer, after the last change to any of them. The app checks by itself for pictures that are too small, graphics for the whole frame that leave the sides open, files that can't be drawn, and notes that lie on top of an overlay. What is still wrong, or not done, goes in the job's summary, whatever Claude wrote.
- The job's page plays the take with the overlays on it and says how many there are, with Open in Cutting room.
- When background work is off, the review explains that Start enables it for all jobs.
- Start waits for the selected local client to confirm sign-in. A text gateway connection alone does not provide access to direct overlay tools.
- Copy Finished Video for Claude, under Export, is the way outside the app: it saves the finished video in a new `<take>_for-claude_vN` folder in the exports folder, with the notes, what is said and a picture at each note, and copies a message to paste into Claude. It reuses the last folder when the take hasn't changed.
- That message points Claude at two files in the Training folder, `overlays/instructions.md` (how the person wants overlays made, theirs to edit) and `overlays/lessons.md` (every note on an earlier result, newest first), and tells it to read both first.
- It tells Claude to save the result in a new folder `<take>_overlays_vN` in the same exports folder, counting up and never replacing one, with the video and `caption.md`. That shows as Overlays vN in the take's Exports and in the tab, with its caption ready to copy.
- It tells Claude to add every note the person gives on a result to the top of the lessons file as a dated line, so the same note is never needed twice.
- The app makes the two files when they are missing and never writes over them. Clear in Training data moves them to the Trash with the rest; the instructions come back as the starting text.
- Settings, AI, Overlays has the Claude connection (Connect and Disconnect, and the two switches for agents) and How Claude makes them, with Open for each file.

- Overlays is how a job starts. What a job leaves can also be [layers](layers.md), which the person changes by hand in the editor. A finished video Claude made still shows under Exports and in this tab, as before.


## How to

Choose Overlays → AI Review → Edit style. Try Speech rhythm, B-roll or Captions. Review the brief and timing before Suggest Notes. Edit with AI can also prepare a brief or place a headline after approval.

Choose **AI settings** at the top of Overlays or in Jobs. Set **Default AI** and the model. A job keeps its provider. If a previous job used a different provider, start a new review from the take instead of clicking Continue.

Under Live edit with Claude, describe timing and content, check the take and click Start live edit. Start enables background work if needed. Keep that take and version open. Watch the reported steps and editable layers. Stop halts the job. Undo names the most recent editor action, including your manual edits. Live edits use the selected take only. To search your footage library for B-roll, use Make Overlays with Claude. Send change after Stop or completion to revise that same job. Answer ordinary questions here and handle approvals in Jobs.

Review the model beside **Make with**. Choose a Skill to supply its instructions. ChatGPT supports editable captions, zooms, web GIF reactions and timed conversation graphics. Ask for black and white bubbles with colored names to keep the dialogue easy to read. Claude can also run scripts for custom assets. **Copy for T3** copies the reviewed instructions locally. Paste them in the intended T3 chat yourself. It does not connect a server or start an edit.

### Review suggestions as they arrive

1. In the Cutting room, open **AI Overlays**. In **AI Review**, choose **Whole video** or **Near playhead**. The latter uses up to five seconds of kept speech on each side, stopping at cuts. Click a quick prompt to fill the message without sending it, then adjust the wording.
2. Click Suggest Notes. Your connected AI reads the transcript of the parts you kept.
3. As ideas for logos, graphics, headlines and B-roll arrive, click a timestamp to see that moment in the cut.
4. Edit the wording as needed and use Approve or Reject at the right. Approve All includes eligible drafts. Checkboxes under Revise notes only select revision targets.
5. Click Make Approved Overlays. Check the provider, model and approved suggestions, then click Start when you're ready to make them.

### Refine an idea in the editor

1. In Overlays, open **My overlay style** to describe logos, type and colors, motion and examples. OpenCam remembers this on this Mac across takes. Suggest Notes and chat use the style.
2. Click **Suggest Notes** and wait for the pass to finish or cancel it to work on the notes so far. Check the numbers of notes to discuss, or leave them unchecked to include all valid drafts. Up to 80 notes fit in one request.
3. Open **New suggestions** and choose **Revise notes**. Try “Make #2 a diagram beside me” and click **Send**. The Scripts AI receives those notes, your direction, style, the last six exchanges and overlay-plan if available. **Clear Chat** clears the local thread. A new pass also clears the thread after confirmation.
4. Review the answer and the revised instructions. Revisions keep the same timing. Only changed notes need approval again. A late response cannot replace changes made while it was working. Chat cannot cut footage, approve a note or start a render.
5. Reopen this take to resume. Saving a version carries the current review forward. Changing versions opens the review for that version. Cuts reset approvals and block suggestions that no longer fit.

### Add captions or write your own notes

1. Open AI Overlays and choose Manual whenever you want to add captions. Pick Show, Size, Style and Place, then click Add Captions.
2. To have Claude make overlays, press `W` on the picture wherever something should go and write what: a logo, a photo, a headline. Tag it if you like. Right-click Note for notes about the whole video, such as the caption style.
3. Choose AI Overlays, then Manual and Make Overlays. Check the notes it shows, then click Start. The selected plan works in the background, and each overlay lands on the take in place of its note. Click one to change it. A note that stays wasn't done: the job says why.
4. A note marked in the list isn't sent. Click Cancel, write on it or delete it, and click Make Overlays again. Open in Jobs at the top shows progress.
5. To work with Claude yourself instead, choose Copy Finished Video for Claude under Export and paste the message. That result is in the Overlays tab and in the take's Exports. Click it to play it, and Copy Caption to post.
6. Tell Claude what to change. It adds each note to your lessons, so the next video starts from them.
7. To change how Claude makes overlays for every video, open Settings, AI, Overlays, then Open beside Your instructions.

Caption rules Claude follows (they are in `LayerReader.about`, which it reads with `set_layers`): Editorial unless you picked a style; one word at a time, or rows for a hook or the key claim, and at most five words in one caption; sentence case, stars only on the power word or the main idea; one thought per caption, held until the next, no gaps; `place_captions` with smart after laying them, so the app puts the text just under the chin, on the chest, and off the face; fixed for the phrase, clear of gestures; no on-screen text that repeats a caption; captions keep running over B-roll; real logos and screenshots, never rebuilt fakes.

## Decisions

- 2026-12-31. Overlay review shares the editor panel with the transcript. It keeps its own drafts while you switch tools.

- 1.155. Keep revision selection separate from approval. Restrict changes in overlay-only jobs to layers. The skill picker lists overlay recipes first.

- 1.154. Keep the transcript available during review. Separate timing from the request and place decisions at the right of each draft so they cannot be confused with the next draft.

- 2026-12-31. A failed Claude job could continue after the default changed to ChatGPT. Show the actual provider in the take and Jobs, check direct sign-in before Start, block unsupported requests, and require a new review if the plan or notes change.

- Live jobs can read the supplied take and its instructions. They cannot browse other takes or publish an export. Each revision of a file gets its own protected copy so Undo brings back the same picture. OpenCam checks that it saved a live edit before it marks the layer as added.

- 1.153. A separate live request works without approving suggestions. Apply batches on the editor thread and compare each ID with its last accepted layer to protect manual changes and deletions. Show only public step titles and user replies.

| Date | What was wrong or missing | What changed |
|---|---|---|
| 2026-12-31 | Drafts disappeared on close, visual preferences had to be repeated and refining one suggestion restarted the pass. | Keep a review with each take and version, remember style on this Mac, and let chat revise only the chosen suggestions before approval. |
| 2026-12-30 | Finding every place for an overlay meant writing each note by hand. | Review AI suggestions as they arrive, with a timestamp for each. Approval selects ideas for the brief. Start remains a separate choice, and W still adds a manual note. |
| 2026-12-17 | Captions were available only in the Overlays tab, but that tab disappeared until a note or Claude-made overlay existed. | Keep Overlays visible at all times. Captions are optional and independent; when there are no notes, explain that a note is needed for Claude-made overlays. |
| 2026-12-13 | "Edit with Claude" sounded like all of editing, which also means cutting, cleaning up, masking, color and sound. Starting it was hidden in the Export menu, apart from the notes it acts on, and nothing kept the person's notes on a result for the next video. | Named Overlays. Its own tab with the notes, the button and the results. Settings, AI, Overlays has the person's instructions and the lessons Claude adds, both in the Training folder. |
| 2026-12-15 | What Claude made was one finished video, so a small change meant another round. | The tab is the way to start a job. Claude can lay what it makes over the take as [layers](layers.md), each changed or deleted on its own. Finished videos still show in Exports. |
| 2026-12-15 | Making overlays meant leaving the app, pasting a message and waiting there. | When jobs are on, the button starts one. The old way stays for when they're off. |
| 2026-12-16 | With jobs off, the button made a video, copied a message and said "Copied" for a second. The person looked in Jobs and found nothing. | It asks, with Turn On and Make first. What it did stays at the top, and a job is one click away. |
| 2026-12-16 | The choice between making it here and getting the whole video was one more thing to decide, and nothing showed whether Claude had read the notes, tags and links. | One way: only the edits the notes ask for. The page before it starts shows every note as Claude gets it, and marks those it can't use. The whole video is its own line under Export. |
| 2026-12-16 | The first real job made every overlay, and none could be seen. Each lay exactly where and when its note was, under the note's dark box. | Each layer says which note it was made for, and that note goes away as the layer lands. |
| 2026-12-17 | The first real evening of overlays went wrong in eight ways. | Below, one by one (ARI-715). |
| 2026-12-17 | A job couldn't get a GIF that a note asked for, and a GIF stood still on the video. | The app fetches it for the job, and plays it (ARI-715). |
| 2026-12-17 | A job could get a GIF of someone saying a line, but not the line. | `find_sound`: the app fetches it, keeps only the words asked for, and listens to the result (ARI-722). |
| 2026-12-17 | Claude's captions covered faces, jumped around, repeated words on screen and left 1 or 2 words alone. | Ariel's edit rules for captions are now in what Claude reads with `set_layers`: Editorial by default, one word at a time, text under the chin and fixed per phrase, no duplicates. |

## What went wrong on 2026-12-16, and why it can't again

The first evening that Make Overlays was used on a real take. Each line has a test in `OverlayGuardTests`, unless it names another.

| What happened | Why | What holds it now |
|---|---|---|
| Make Overlays made no job. It copied a message, and Jobs was empty | With background work off, the button quietly did the older thing | There is one way. It starts a job, or it says what is missing (`testNoSilentFallback`, `OverlaysTests`) |
| The overlays were made, and none could be seen | A note is drawn over the picture, and each overlay lay exactly under the note it was made for | The note goes away as its overlay lands. The app also finds an overlay that any other note hides |
| A black bar door transition came back as a small title card that said "Return in motion" | There was no such thing as a transition, so the job made the nearest thing it could, a graphic. The note's place, On me, made it small. Nothing compared the result with the note | Transition is its own tag and its own layer, drawn by the app. The job is told that a look is an effect, and it sees the frame beside the words of the note |
| It said it couldn't open X, TikTok or LinkedIn, and made cards out of text | Jobs are shut off from the internet, apart from a list of places for icons and pictures. The job had found the real posts by search, and had no way to show them | `capture_post` (`PostShotTests`, on the real sites) |
| A card quoted a person about something else | The note gave that name as an example, and the job filled the time with more cards instead of one that fit | Layers that no note asked for are refused. Examples are examples, and one strong one is better than several. Whether a quote fits is still Claude's judgment: no test can hold that |
| The cards were soft | They were pictures of made-up cards. Why they looked soft in the preview was never found: the one that was measured had enough pixels | Real posts at twice the size or more, and the app measures every picture |
| The first bar door covered a box in the middle, and the sides stayed open | It was made in the shape of the recording, 4:3, and the finished frame was wider | The app draws transitions on the finished frame. Every style is tested in every shape, at each corner and edge. Any other graphic for the whole frame is measured against it |
| The job's page said "No video was made" | The page only knew jobs that make a video file. This one laid its work on the take | The page plays the take with the overlays on it |
| "Get the whole GIF of Shia LaBeouf" came back as "I couldn't get it" | Jobs are shut off from the internet, and there was no door for GIFs. Behind that was a second fault: OpenCam showed a GIF as its first picture | `get_gif` (`GifTests`, on the real sites too). A GIF is played as a film, and again when it ends |
| A sound from the internet couldn't be had at all | There was a door for posts and one for GIFs, and none for sound | `find_sound` (`SoundFinderTests`, on the real sites too). A sound can't be seen, so `check_layers` measures it against the voice |
| Say what to change did nothing | The thin line around the box was drawn over it, and took every click. Typing was only ever tested in code, never with a click | No line around a box takes clicks. `JobChangeTests` clicks in the box and on the arrow, as a person does |

One thing lay behind most of them: the job said it was done, and nobody had looked. Now it can't finish until it has, and what the app finds by itself isn't left to its word.

## Code

`OverlaysPanel.swift` (the tab), `OverlayJob.swift` (what a click does, the job and what it's asked; tests in `BrollEditorTests`), `OverlaySettings.swift` and the Overlays page in `AIPages.swift`, `Handoff.finishedPrompt` and `overlaysLines` in `TakeActions.swift`, the overlays files in `TrainingFolder.swift`. Tests: `OverlaysTests` and `OverlayGuardTests`. What a job must do before it finishes is `JobOverlays.swift` in `Jobs`, what it looks at is `AgentLooks.swift` in `Agents` and `LayerCheck.swift` in `Render`, and real posts are `PostCamera.swift` in `Jobs` and `PostShot.swift` in the app.
