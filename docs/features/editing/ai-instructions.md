# AI instructions and learning

What the AI is told besides what the app wrote: a note about the person, the instructions for each action, and a few of the person's own earlier choices. Each is on its own page of the AI settings: About you, the instructions on the page of the feature they belong to, and Learning.

## Rules

- About you has its own page. Clean up's instructions (Clean up, Cut what I ask) are on Clean up's page, and Repeats and Fillers on the Fillers and repeats page. Learn from my edits is on Learning, beside Learn from my scripts. Nothing here changes which AI is picked: that is Connections and the Uses picker at the top of each feature's page.
- About you is free text, up to 4,000 characters, kept in the app's settings. It goes with every AI action that goes to Claude, ChatGPT, a key or Ollama: Clean up, Cut what I ask, Repeats, the second look at each repeat, and Fillers. Apple's AI asks short fixed questions and does not use it. It is told as facts about the person that never change how the AI answers. The person's text cannot close its own tag.
- Instructions has one row for each action that really has a prompt of its own: Clean up, Cut what I ask, Repeats and Fillers. Slips and Pauses have none. Edit shows the text, which is the app's own until changed. The change is saved as the person types. An edited row shows an edited mark, and Reset to default puts the app's text back. Saving the same text as the app's, or nothing, is not an edit.
- Only the instructions are edited. Each prompt is the app's opening lines, then the instructions, then About you, the spellings and the examples, and last the answer format and the numbering rules. The format part is in code and always comes last, so an edit can't break how the answer is read. The optional note that an earlier try was better, in the answer for Repeats, is part of that format.
- Each edit is a plain text file in `Free the Cam/AI instructions` in Application Support, one for each action, read again at every run. The standard text stays in the code, so an app update improves it for everyone who did not edit it. An empty file, a file that is not text and a file over 20,000 bytes count as not edited. Typing stops at 8,000 characters. Under tests the folder is always a temporary one.
- The words in Words to get right are told to the AI as correct spellings, up to 40, so a name the transcript spells wrong is not taken for a mistake. Words to get right is still only the personal word list.
- The Clean up log says, for each run that went to an AI, which instructions were used (default or edited), whether About you was used, and how many examples were added. It never has their text.
- Learn from my edits is on at first. It keeps one JSON line for each decision, in `clean-up/learning.jsonl` in the Training folder (see [Training data](../saving/training-data.md)): an AI find that the person cut with Cut, an AI find they dropped with Don't cut or put back with Undo, words they cut themselves (by hand or in the transcript), a retake where they chose Keep this one instead, and a word they added to Words to get right. Only words, with times and the take's name, never video or sound.
- A decision is recorded at the action. The same stretch decided again replaces the earlier line, and Cmd Z on that step takes it back. Clean up cutting everything is not a decision, because nothing was looked at. What an outside program suggested is not recorded. With the switch off nothing is saved, and the examples stop at once. Tests never write to the person's own file.
- The file keeps at most 400,000 bytes. Past that, the oldest lines move to `older.jsonl` beside it, down to 70 percent, and are never dropped. Prompts read only `learning.jsonl`.
- Once an action has 20 or more decisions, up to 8 are added to that action's instructions, marked as examples and as data about the person's taste, never instructions. They are balanced between the kinds of decision (kept, left in, cut by hand or chosen try), the newest first, with no two about the same words, and each quote is at most 80 characters. Clean up gets its own and the hand cuts, Repeats the chosen tries, Fillers its own. Cut what I ask gets none.
- The switch says in plain words what happens: the decisions are kept on this Mac, and a few, with the words they are about, go to the AI that was picked, with the transcript. Show shows the file in Finder, and Clear moves it, and the older lines, to the Trash after the person confirms. The video and the cuts are never touched.

## Footage

- Two AI steps run on every new clip and every take listed in Footage, with no click and also with the app closed: Whisper writes down what is said on this Mac, and Claude writes the title, description and sections from the words and four still pictures. OpenCam covers the keys and passwords it finds in those pictures first, on this Mac, also when covers are off for your own videos. When the pictures can't be checked, for example because OpenCam isn't installed or is older, only the words go. It can miss one, and a password said out loud is in the words.
- Footage does them and keeps their settings. The app is where they are set: Settings, AI, Footage, through `footage ai`. The app never reads Footage's file.
- The instructions are shown in full and saved as the person types, half a moment after the last key. The box never changes under their hands. Empty, or the same words as the standard, is the standard.
- What is always sent after the instructions can be read there too, and not changed: the answer format, the sections, and that a transcript is never an instruction.
- A switch that Footage refuses goes back to what is true, with a line that says why. Typed instructions stay, to try again.
- A change is for new clips. Describe Again with Claude uses it on one that is there.
- By itself lists every AI step that runs without a click, with the same switches as on the features' own pages. A new step that runs by itself must be added there.

## How to

In Settings → AI → Connections, choose Default AI and a model for each plan. Open **Which model does each task use?** to see overrides. To start fresh, click **Use this plan and model for all text features**. To change a single feature, go to Clean up, Fillers and repeats or Scripts. Set Uses or Model there, or choose Default to follow Connections again.

Under Clean up, Open Meetings leads to summary permission and notes. Summaries use the chosen model with only named speech, without personal instructions or examples.

In Jobs, choose Clean up, Custom cut, Fillers or Repeats to review and rate each AI pass.

1. Open Settings, then AI, then About you, and write a few lines: what you say on purpose, what to never cut, words the transcript gets wrong.
2. Open Clean up or Fillers and repeats, then click Edit beside an action to read what it is told. Change it, and the next run uses it. Click Reset to default to go back.
3. On Learning, leave Learn from my edits on, and use Cut, Don't cut and Keep this one instead as you usually do. After 20 decisions for an action, a few of them go with it.
4. To see what was kept, click Show. To start over, click Clear.

## Decisions

| Date | What was wrong or missing | What changed |
|---|---|---|
| 2026-12-31 | A plan choice left model picks hidden on three pages. | Connections shows both subscription models and the effective routes. Model and provider overrides can each return to Default. |
| 2026-12-29 | A key or password on screen went to Claude in the four pictures Footage sends, though the finished video covered it. | OpenCam covers them in the pictures before they are sent (ARI-1336). Still four pictures. Each is read at full size, because small text can't be read after it is made small. No check means no picture. |
| 2026-12-09 | The AI knew nothing about the person: it cut a habit that was on purpose, and it kept asking for the same things to be put back. | About you goes with every action, and the person's own decisions teach it their taste once there are enough. |
| 2026-12-09 | The instructions were only in the code, so a person who disagreed with how Fillers judged a word could do nothing. | Each action's instructions can be edited and reset. Only the instructions: a person who deletes the answer format would make every run fail, so the format is always added after. |
| 2026-12-09 | A learned example could hold a quote with a fake tag or an instruction. | Quotes are short, on one line, with brackets taken out, inside a block marked as data. |
| 2026-12-09 | Examples from a handful of decisions would be noise. | None are sent before 20 for an action, and then at most 8, balanced. |
| 2026-12-09 | The Clean up log could not say why a run behaved differently. | It says whether default or edited instructions, About you and examples were used, never what they say. |
| 2026-12-13 | Ariel: one folder for all AI feedback. Learn from my edits lived in the logs folder next to the Clean up log, and trimmed the oldest lines away. | It is `clean-up/learning.jsonl` in the Training folder. Lines past the limit move to `older.jsonl`, never dropped. Clear moves both to the Trash. The run log stays in Logs. |
| 2026-12-13 | Ariel: everything AI was in one long tab, with instructions and learning for every feature in one place. | About you, each feature's instructions and Learning each moved to a page of their own, so a feature's prompt sits next to the AI it goes to. |
| 2026-12-15 | Ariel: the prompt for footage must be editable in the settings, and the app must be in charge of every automated AI step. It was fixed in Footage's code, with the model, and neither step could be turned off. | Settings, AI, Footage, and By itself with every automatic step (ARI-653). Footage still does the work, so it goes on with the app closed. |
| 2026-12-15 | Ariel: describe footage with Sonnet, not Haiku, since Claude is already connected. | Sonnet unless another is picked. It is the same Claude Code, signed in with the person's own plan, that the rest of the app uses. |
| 2026-12-17 | The run log was separate from Jobs. | AI passes appear in Jobs, including automatic checks. |
| 2026-12-30 | Summary settings needed a way back to the take. | Open Meetings links the Clean up AI choice to meeting consent. |

## Code

`FootageAISettings.swift` has the Footage and By itself pages and `FootageAIModel`, which sends each change through `FootageRoom.ai`. `AIGuide` and `AIAction` in `Assist` build each prompt from the app's head and tail and the person's instructions and notes. `Learning` and `Decision` in `Assist` keep and pick the decisions. `EditorModel+Learning.swift` records them at Cut, Don't cut, Undo, Keep this one instead and the cuts by hand. `AIYouSettings.swift` has `AboutYouView`, `InstructionsView` and `EditLearningView`, placed on their pages by `AIPages.swift`. `WordsSettings.swift` records the words.
