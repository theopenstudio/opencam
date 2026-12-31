# Transcript

Cut the video by deleting words.

## Rules

- It is made on the Mac, by Bark unless Apple's was picked in Settings. Bark is the Transcripts [add-on](../add-ons.md). The first time someone asks for a transcript, OpenCam asks before it downloads it and shows the size, and after that nothing goes over the internet. Without macOS 15 and an Apple chip it's Apple's, which needs macOS 26.
- Make it again replaces a transcript. Cuts are times, so they stay. If it fails, the old one stays.
- The words on the recording bar are Apple's, which hears as you talk.
- Cut words stay, crossed out. Clicking one puts it back.
- Filler words are shown before any is cut.
- Its text can be 9 to 40 points. The size is kept.
- Cutting a word cuts that word, and not the silence before it.
- Words are put onto their sound when they come in, in one place (`WordTimes.settled`), and not saved: the saved transcript keeps the model's times. A word with (nearly) no sound in its own range moves to the nearest edge of sound within half a second, the following onset winning when about equally near. A word that already has sound stays, except for a share of the sound with a moved neighbor, by letter count. Order, count and text never change, and no word is left with no length. A word with no sound near stays. The peaks may come after the words, so whichever is later does it. It uses the same quiet level as the pause finder.
- Cuts made from silence (Pause) hold no speech, so they never cross out a word, and they never hide one. Cuts made by hand or for fillers and repeats do. Clicking a crossed-out word takes it out of every cut over it.
- A cut that begins in one recording and ends in the next is one cut in the take's time: it plays nothing in either, and strikes the words in both.
- Words to get right (Settings, AI, Transcripts): one row for each word or short phrase, with an optional "Also heard as" field of single words with commas between. It comes with Claude (cloth, clod), phishing (fishing) and OpenCam. Add, delete and Reset to prefilled. Everything in "Also heard as" is replaced wherever it is heard, so the hint tells people to leave out words they really use. For that reason the prefilled values only count when the take's prompter script has the right word. Values the person typed, or edited in a prefilled row, always count. A phrase in "Also heard as" is ignored, and a row whose word is a phrase is a hint only.
- The take's script is also evidence, with or without the list: where the transcript lines up with the script, one word differs from the script's word and sounds much like it (a few letters apart, or the same Soundex key for short words, and at least four letters), and the words right before and after match the script exactly, the script's word is used. Never a word added, taken out or moved. Two wrong words in a row, a word next to something said off the script, and anything said off the script are left as heard. The script may be only part of the take.
- A correction changes the text only. It keeps the word's punctuation and its capitals style (SHOUTED, Capitalized or plain). A name that has capitals of its own, like Claude, keeps them. Times, how many words there are, and cuts (which are times) never change.
- The saved transcript is never rewritten. It is corrected each time it is read (`WordsToGetRight.apply`): the editor, the agent tools and so on, and so the finished video and raw package words, which come from the editor. Changing the list changes an open take at once and older takes without listening again. The person cannot edit single words by hand yet. If that is added, their edit must win over this.
- The words on the recording bar get the person's typed values too, and no script.
- Apple's speech model is given the list as hints (`contextualStrings`), when it listens. Bark has none: FluidAudio's word boosting needs a second model that is not on the Mac, and nothing is downloaded for it.

- The whole take can be taken out as one text: Copy Transcript and Save Transcript (a take's menu, the Transcript panel's menu, and the line after a call). It is made in one place, `TakeTranscript`, which AI programs read too: title, date, length, who was there, turns as `[00:12] Name: words` in order of time, then the chat written during the take, private lines marked. It is the whole recording, not the cut video. Words to get right apply. Nothing leaves the Mac.
- Every voice file is listened to by itself, so who spoke is never guessed from a mix. A speaker is the name a guest came in with or was last renamed to, yours from Settings, Calls (the Mac user's first name until one is typed, You with neither), Guest with no name, and a number after a name two people share.
- After a solo or guest take the transcript is made by itself for [Meetings](../meetings.md), once any guest recordings are in, and only when the speech model is already here. It never downloads by itself. It stops for a recording and goes on after it.

## How to

Choose Transcript for word edits. Choose Script chat to discuss the script, or Edit with AI to approve changes. In AI Re-cut, describe a new direction, click Suggest Storylines and preview an option before applying it.

Open Meetings to read the named transcript after a recording. If a speech model was missing, set it up and click Refresh.

Choose Transcript in Jobs to see the speech tool and rate the pass. Live words has its own session record.

1. Open a take and click Transcript, then Make transcript. The first time, it asks to download a speech model. Or add Transcripts ahead of time in Settings, Add-ons.
2. Drag over words and press `Delete` to cut them. Click a crossed-out word to put it back, or select several crossed-out words and press `Delete` to restore them together.
3. To fix a name it gets wrong, open Settings, AI, Transcripts, and add it under Words to get right. The gear beside Make transcript opens that page.
4. To take the words with you, right-click a take and choose Copy Transcript, or Save Transcript... for a file. Paste it into an AI or a note.

## Decisions

- 2026-12-31. Chat proposals are validated against the transcript. Re-cut operates on kept excerpts and can be undone as one change.

| Date | What was wrong or missing | What changed |
|---|---|---|
| 2026-12-07 | Cutting a word also took the silence before it. | A word starts where its sound starts. |
| 2026-12-07 | The text was very big, and could not be made smaller. | Buttons for smaller and larger text, here and above the script. |
| 2026-12-07 | Apple's transcript left out ums and words said twice, which are what people want to cut. | Bark 3.0, a Parakeet model that keeps them, through FluidAudio. On a real 17-minute take it found 5 ums to Apple's 1 and 16 doubled words to Apple's 1, took 6 seconds, and used less than 0.5 GB of memory. It writes numbers as words. Its times come in steps of 0.08 seconds, so they're still moved to where the sound is. |
| 2026-12-08 | On a 10-minute take about 9 in 100 words sat up to 0.3 seconds off, wholly in silence. Pause cuts crossed out words that still played, and some filler cuts took only silence, so the filler played. | Words are moved onto their sound before use. Pause cuts never cross out a word. Tests cover both directions: a word is crossed out exactly when its middle does not play. |
| 2026-12-08 | The speech model writes names wrong, like phishing as fishing and Claude as cloth. | Words to get right in the AI settings, and the take's script as evidence. Corrected when read, so nothing saved changes. Replacing "fishing" everywhere would break a person who really talks about fishing, so what came with the app waits for the script. |
| 2026-12-13 | Transcript settings were in the middle of one long AI tab. | Transcripts has its own page: Bark or Apple's, and Words to get right. Its gears open it. |
| 2026-12-17 | Speech runs were missing from Jobs. | Track runs without logging spoken words. |
| 2026-12-17 | On long takes the editor checked every word against every cut after each edit. | Look up cuts by time and added parts by ID. Keep pause cuts out of the words as before. |
| 2026-12-24 | Make transcript started a big download by itself. | It asks first, with the size, and can be cancelled. The speech model is an [add-on](../add-ons.md). |
| 2026-12-29 | The owner: "the transcript afterwards should be easily accessible to for like analysis." It was made by hand in the editor and only left in a package or a finished export. | Copy and Save Transcript, made first if need be, and by itself after a call. |
| 2026-12-29 | The owner: "AI should be able to see the transcript annotated by who said what, especially when a guest comes with a name." | Names at every turn, in the text, the panel, the packages and as a field of their own for AI programs. |
| 2026-12-30 | Solo takes also need a transcript. | Meetings uses the same speech queue and installation checks for everyone. |

## Code

`TranscriptView.swift`, `WordsSettings.swift` and the `Transcription` target (`WordsToGetRight.swift`).
