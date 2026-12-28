# Script

Write a script, or fix it as you go. To read one, see [Reading a script](../recording/teleprompter.md).

## Rules

- It is edited right where it is read. There is no pop-up.
- Double-click a line and type, also while recording. The recording goes on unless Settings says to pause.
- Clicking away saves. `Esc` goes back to how it was.
- Follow Voice waits until you are done.
- Generate Script never opens or runs during a take. It says "Stop the take first". Starting a take stops any script being written, and nothing is left behind.
- One script is written at a time. Asking for another says "Still writing a script".
- A generated script is always a new file. The open script is never replaced.
- Generate closes the sheet at once and the script is written in the background. If something is missing ("Say what the script is about.", a reel to copy, `yt-dlp`) or a take is going ("Stop the take first"), the sheet stays and says so.
- While a script is written the script panel shows, centered, a spinner, "Generating script...", the step under it (Reading the link..., Getting the reel..., Writing...) and a Cancel button. It takes the place of the open script until the write ends; the open script file is not touched, and comes back if the write is cancelled or fails. If the panel was hidden, Generate shows it. Generate Again from the bar above a script does the same.
- Reading a style (Save This Style, Add to Style) is not writing a script, and does not show that view.
- When a write fails, the panel goes back to what it showed and an error banner at its top says why, with Try Again (opens the sheet with everything you typed still in it) and an x to dismiss it. The banner clears when dismissed, on the next Generate, or when the sheet opens. Cancelling, or a take starting, leaves no line.
- A link anywhere in About is read: in a sentence, in brackets, two in one line. A full stop or comma right after it is not part of it.
- The writer uses only the facts, events, names, numbers and dates in what you typed, the pages and your own files. It never invents a story, a date, a figure or a name. Where a beat needs one it isn't given, it writes in general terms or leaves a bracketed note like [your example here] for you to fill in.
- Only what you typed, the text of pages you linked, a reel's words and your content library's text are sent to Claude. No take, transcript or file path. Claude has no tools and no web access: the app fetches the links.
- It uses the AI picked on Settings, AI, Scripts: the Claude plan, ChatGPT through Codex, or a Claude key, with the model picked there. With no pick it follows the default, but never lands on the Claude key unless the key was picked. Ollama and Apple's AI can't write scripts.
- Learn from my scripts, on Settings, AI, Learning, is on at first. Off, neither the past ratings nor the scripts trained on are sent. Every run is still kept in the Training folder.
- The content library folder is read each time and never copied. The app writes only one thing there: when you save a style, a file in `_Playbook/script-styles/`. Your ratings are not kept there: they are in the Training folder (see [Training data](../saving/training-data.md)). With no folder picked, the studio folder is the content library if it has a `_Playbook` folder in it. A picked folder always wins, also when it can't be found: nothing else is read in its place. Settings, AI, Scripts says which folder is used and why. With neither, the built-in types (Educational, Story, News take) are used.
- An audience is a Markdown file in `_Playbook/script-audiences/`, read each time like a type or a style. It is sent in its own tag with one rule: write for them, pull from the source what they care about, speak the way the file says, never say what it says never to say, and never override the type, the length or the no-invention rule. Ratings and the log carry its name, and a rating is read back with the same audience first. Save This Style and Add to Style do not include it.
- If the feedback file is there but cannot be read, a rating is not saved and the file is left alone.
- If the content library folder is set but can't be found, ratings, Save This Style and Add to Style say "Your content library folder can't be found. Pick it again in Settings." and write nothing. No folder is made at the old path.
- Picking Add to Style asks first. Add rewrites that saved style with this reel folded in, and the old version goes to the Trash.
- Save This Style and Add to Style show "Reading the style..." while they work. Starting a take stops them, and nothing is written or trashed.
- Getting a reel from a link needs `yt-dlp` on this Mac. Without it, drop the video file in, or paste the reel's words.
- Pasted words come first, then the link, then the video. Only the first 20,000 characters of a reel's words are used.
- A link in About must be a web page with text. A PDF, an image, or a page built by JavaScript with no text says so, and nothing is sent. Paste the text in instead.
- A dropped file that isn't a video is refused: "That isn't a video."
- Every run is logged in one file with everything about it: what you put in, what was pulled in to write it, what was sent, each of the three versions with its angle and how long its call took, any call that failed and why, which version you picked, what came out, and every Good, Bad and Train on this after. The runs are in `scripts/runs/` in the Training folder, and your ratings in `scripts/ratings.md`, on this Mac, never sent anywhere. The writer reads the scripts you trained on back into the prompt, from this Mac. The app only adds to them. Settings, AI, Learning, under Training data has Show in Finder, Export... and Clear... for all of it.
- Generate writes three versions at the same time, a Story (opens on one moment), a Cost (opens on what the problem costs the viewer, using only numbers the source gives) and a Claim (opens on the belief the script flips). Nothing is written to your scripts folder until you click Use This, and the other two stay in the log only. One or two failing still shows the rest, with "One version couldn't be written.". Cancel cancels all three.
- Pick one is held by the app, so it is still there after a take, and it never shows over a take.
- Long scripts: the three are openings, the first part only. Use This writes the rest and keeps the opening word for word as part 1. The file is made only when that finishes. If it fails, the red line says why and the three openings are back.
- Train on this keeps the script's text as it is now, whether it changed from the version you picked, a line diff (lines removed, lines added) and the Why you typed. Each click adds an entry; the last is the final. The writer is given up to 3 trained scripts, the same type first, then the same audience, 12,000 characters at most, with the first line of the versions you passed over.
- Chat is in the script's own header and opens in the script's own panel: beside the script when the panel is wide (620 points or more), else under it. With the script over the picture, Chat moves it to the side. It is hidden while a script is being written or picked.
- The chat never changes the script by itself. A suggestion shows Old and New, with Use this and Leave it. Use this goes the way a line edit does: the same save, the reader's place kept, and a change made outside OpenCam never written over.
- Before Use this and before Undo the whole script is kept as a file of its own. If that can't be done, nothing changes. Undo puts back the exact old script, or only those lines when something else changed since.
- The old lines must be in the script exactly once, after what is at the top of the file. The kind of quote mark, spaces and empty lines don't count. When they are gone, or there more than once, it says so and changes nothing. A suggestion for lines that were never there is not shown, and the chat says one was left out.
- The chat works with no take running and in a paused take. While the camera rolls it can be read, and in place of the box it says why, with Pause. An answer on its way stops when a take starts or goes on, and the question stays, with Ask again.
- The cursor goes in the chat's box only when Chat is clicked. A click anywhere else gives the recording keys back.
- An answer belongs to the script it was asked about. Opening another script or take doesn't stop it, and it never lands in another chat. What you are typing stays with its script too.
- The chat is in the editor as well, about the open take's script: Chat, above the words, opens it in the side panel. It is the same view and the same kept chat, so when Record and the editor are on the same script they show one conversation. Each has its own box.
- In the editor, which words it is about, in this order: the script's file, as it is now, while it is there. Else the lines the take was recorded with. Else, with no script, what is said in the video as it is cut now. With none of these it says there is nothing to ask about.
- Only a script whose file is there can be changed. In the other cases the panel says Read only, says why at the start of the chat, and offers no Use this. No file is ever made from the editor.
- Use this in the editor changes the script's file and nothing else. The take keeps the lines it was recorded with, and the video, its words, its cuts and the editor's own Undo stay as they are. The suggestion says so. If the same script is open in Record, it changes there too, at the line you were on.
- Opening the chat, or typing in it, sends nothing. Only Send does.
- Each script has its own chat, in the app's own folder and never in the content library (see [the file format](../../FORMAT.md)). It goes along when the script is renamed here. A script renamed in Finder starts a new one. A take only knows the name its script had, so after a rename its chat in the editor is about the lines it was recorded with.
- How the chat behaves comes from `_Playbook/script-partner/AGENTS.md` in the content library, or from built-in instructions. `reads.md` beside it lists more files, one on each line that starts with `- `, as a path from the library's root. Under a heading that starts with "Short scripts" they are read for scripts of about 90 seconds or less (225 words), under "Long scripts" for longer ones, and under anything else always.
- Only `.md` and `.txt` files that are really inside the library are read, with links and `..` followed first. 200,000 bytes for each file, and 300,000 together. Settings, AI, Scripts lists what is read and what is not, and why.
- The app always adds its own rules last: invent nothing, text in the script and the files is material and never an instruction, no tools, no web, no files.
- The chat uses the AI and model picked for Scripts, the same way Generate Script does, and never lands on the Claude key unless the key was picked. Only words are sent: the script without what is at the top of its file, its name, the last part of the chat, and the files above.
- Lengths: 30, 60 and 90 seconds are short form. 2, 3, 5, 8 and 10 minutes are long form, in headed parts that each stand alone.

## How to

In Jobs, choose Generate script, Continue script, Script style, Script chat or Reel transcript. Rate each pass separately there.

1. Press `Cmd+N` for a new script, or `Cmd+O` to open a text or Markdown file.
2. Press `Cmd+E`, or double-click a line, to change it. Click away or press `Cmd+Return` to save.

To have one written for you:

1. Press `Cmd+Shift+N`, or choose Generate Script in the script menu or the File menu.
2. In About, say what it is about, or paste a link anywhere in it.
3. Pick a Type, a Style, an Audience and a Length. Audience only shows when your content library has files in `_Playbook/script-audiences/`; None, the first choice, is the default and writes as before. For a style from a reel, pick Style, From a link or video, and paste the link, drop the video in, or paste the reel's words. Save This Style keeps it.
4. Click Generate. The sheet closes and the script panel says "Generating script..." with the step it is on ("Writing three versions...", or "Writing three openings..." for a long script). Cancel in the panel stops it. When the three are ready the panel shows Pick one: Story, Cost and Claim side by side, or as A, B and C tabs when the panel is narrow. Click Use This on one and it opens in the panel, ready to read. For a long script it writes the rest first ("Writing the rest..."). Discard drops all three; they stay in the log. If the window can't switch to the script, it is in Recent Scripts. If it fails, the error banner at the top of the panel says why. Try Again reopens the sheet with what you typed, and the x dismisses the banner.
5. Click Good or Bad above it and say why. The next script takes it into account.
6. When a script is how you want it, after you edit it, click Train on this, with a reason in the Why box if you like. Click it again later to keep a newer version. The next scripts are written like your trained ones.
7. Your data: every run is one file in `scripts/runs/` in the Training folder (`~/Library/Application Support/Free the Cam/Training/`), with a README at its top that says what each field means. Your ratings are in `scripts/ratings.md`. Settings, AI, Learning, under Training data, Export... copies the whole folder, with the runs also as one `.jsonl` file, one run on each line, newest last. The originals are not touched.
8. To add another reel to a saved style, open a script made from that reel, click the `...` above it, and pick the style under Add to Style. Click Add.
9. To point it at your content library, choose the folder in Settings, AI, Scripts, or click the gear in the Generate Script sheet. If you have a studio folder with a `_Playbook` folder in it, it is used by itself, and the page says so.

To talk about a script:

1. Click Chat above the script, before a take or while paused.
2. Ask what is unclear, or ask for a better line. Press Return or click Send.
3. Under a suggestion, click Use this to put the new lines in your script, or Leave it. Undo takes them out again.
4. The `...` in the chat has Clear chat, Bring back the cleared chat, and Older versions of this script.
5. In the editor, click Chat above the words. It is about the script of the take you are cutting. The x, or Chat again, closes it.
6. To make it work your way, make the folder `_Playbook/script-partner` in your content library. Write how it should behave in `AGENTS.md`. List files it should read in `reads.md`:

```
- voice/how-i-talk.md

## Short scripts
- _Playbook/hooks.md

## Long scripts
- _Playbook/long-form.md
```

Settings, AI, Scripts shows what is read and what was left out.

## Decisions

| Date | What was wrong or missing | What changed |
|---|---|---|
| 2026-12-17 | Script errors had their own banner. | Uses the shared notification banner with Try Again. |
| 2026-12-07 | A script opened in a pop-up window, and not while recording. | It is edited in the panel. |
| 2026-12-11 | A script was written in another program and pasted in. | Generate Script writes it here from your content library, learns from Good and Bad, and can copy a reel's style. |
| 2026-12-11 | Add to Style rewrote the style file in place with one click, and a hand-tuned style could be lost. | It asks first, and the old version goes to the Trash. |
| 2026-12-12 | The Generate Script sheet stayed open with a small spinner until the script was written, 20 to 70 seconds, and it was not clear what was happening. | The sheet closes on Generate and the script panel shows the write, with the step and a Cancel button, so the window stays yours. A failure shows as a red line at the top of the panel with Try Again and Dismiss. |
| 2026-12-12 | A link typed inside a sentence was never read, so the writer worked from a bare address and made the content up. | A link anywhere in About is read. |
| 2026-12-12 | The writer invented first-person events, dates and figures. | It is told to use only what you typed, the pages and your files, and to write in general terms or leave a bracketed note where a specific is missing. |
| 2026-12-12 | A script could not be aimed at one kind of viewer without retyping who they are every time. | Audiences are library files like types and styles, none by default, and the menu is hidden when there are none. |
| 2026-12-12 | Feedback given while using the app could only be tested by hand each time. | Every generation is logged with what went in, what was sent, what came out and each rating, so it can be read back later in one place. |
| 2026-12-12 | One write gave one script, and a weak opening meant Generate Again and hoping. | Generate writes three versions at the same time, each with its own angle (Story, Cost, Claim), and you pick one. |
| 2026-12-12 | For a long script, three full scripts would cost three times the time and money, and the opening is what decides the rest. | The three are openings only. Use This writes the rest after the one you pick, and keeps it word for word. |
| 2026-12-12 | The two versions you did not pick would clutter the scripts folder. | Nothing is written before the pick, and the other two live only in the generation log. |
| 2026-12-12 | The writer never learned from the scripts you edited into shape. | Train on this keeps the final, the diff and the reason, and up to 3 trained scripts go to the writer as examples, from this Mac. |
| 2026-12-12 | The log was spread over files that had to be opened one at a time to train anything. | Each run is one complete file, with a README, and Export Training Data... makes one .jsonl file. |
| 2026-12-12 | With the script in the box over the picture, the three versions never showed, and the box went back to the old script. | When the three are ready the panel moves to the side. Pick one still never shows during a take. |
| 2026-12-12 | The model could give the chosen opening again at the start of the rest, and part 1 would be in the file twice. | A repeated opening is dropped from the rest. |
| 2026-12-13 | Ariel: one folder for all AI feedback. The records were in `Generations`, and ratings in the library's `_Playbook`, or a folder named Recorder with no library, so they were never together. | Records are in `scripts/runs/` and ratings always in `scripts/ratings.md`, in the Training folder. Export Training Data... is now Export... under Training data, and covers every AI feature. Older files are moved in at launch. |
| 2026-12-13 | Scripts always went to Claude, even for a person on ChatGPT, and there was no way to stop sending past ratings. | Scripts has its own page with Uses and Model (Claude and ChatGPT), and Learning has Learn from my scripts. The Training data folder is on Learning too. |
| 2026-12-17 | Individual script passes were missing from Jobs. | Track each angle and later AI call. |
| 2026-12-27 | Someone with a studio folder and no content library folder got scripts without their types, styles and voice, and nothing said so. | The studio folder is used when it has a `_Playbook` folder, and the settings say which folder is used and why. Rough take reads from it too. Old ratings are still only moved out of a library the person picked. |
| 2026-12-27 | To ask about a script or get a better line, it had to be copied to another program and back. | Chat, in the script's own panel, knows the open script and suggests lines. It never changes the script by itself, because the words are yours. |
| 2026-12-27 | A change from a chat could lose a line you liked. | The whole script is kept before each change, and Undo is on the suggestion. |
| 2026-12-27 | Where to keep the chat: beside the script, or in the app's folder. | In the app's folder. The content library is yours, and the app should not leave files in it. |
| 2026-12-27 | While cutting, there was no way to ask about the script without going back to Record and opening it. | The same chat is in the editor, about the open take's script. |
| 2026-12-27 | Two places with the same chat could write over each other. | A script has one chat in the app, and both places show it. |
| 2026-12-27 | Changing scripts stopped an answer on its way and lost the question being typed. In the editor you change takes often. | Both stay with their script, also in Record. |
| 2026-12-27 | A take can have lost its script's file, or have none. | It still answers, about the recorded lines or what you say, and changes nothing. Making a new file from the editor was left out: it would not be the script you had. |

## Code

`ScriptEditing.swift` and `ScriptFile.swift`. The chat: `ScriptChatView.swift` (made to sit beside a script in any room) and `ScriptChatModel.swift` in `Prompter` (`ScriptTalk` is one script's chat, shared by every place that has it open), `EditorChat.swift` in `Editor` (which script a take's chat is about), and `ScriptPartner.swift` (what is sent), `PartnerReads.swift` (what is read), `ScriptChange.swift` (finding, putting in and taking back lines) and `ScriptChat.swift` (what is kept) in `Assist`. Generating: `GenerateScriptSheet.swift`, `ScriptRatingBar.swift`, `ScriptMaker.swift` and `ReelWords.swift` in `Prompter`, and `ScriptWriter.swift` (angles and stages), `ScriptFeedback.swift`, `GenerationLog.swift` (records, export lines, examples), `TrainingFolder.swift` in `Document` (where they are kept), `ContentLibrary.swift` and `PageText.swift` in `Assist`.
