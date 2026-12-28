# Rough take

You talk an idea through in one go, say that it was a rough take, and get back takes that are ready to record: one long one with the whole story, and a few short ones, each with a script.

## Rules

- One click, from the bar after you stop or from the take's menu. The take is marked Rough take (a project made from a take right after Stop marks it too). That mark is beside the recording, and the recording is never changed, cut or deleted by this.
- A take in no project gets one first, named after the take (with a number if the name is taken), and moves into it. It happens after the questions, just before the run starts. A take that has a project stays there. Clicking twice never makes two. If the project or the move fails, it says why, the take stays where it is, and no run starts.
- That project is also where the next takes go, and a take recorded from one of the cards goes to the rough take's project. If the rough take is gone or in Unsorted, the project picked for next takes is left as it was.
- Move back undoes the move and can be used while the run is going: the run goes on with the take where it now is.
- What comes back are ideas, on the page [To record](ideas.md). Not a new kind of thing, and not a second list.
- It is a feature run in Jobs, like Generate Script, and not a background Claude job. It needs no Let Claude work in the background. It uses the AI picked for Scripts, and never the paid Claude key unless that was picked.
- Three steps, and Jobs says which one it is on: Listening, Finding the story, Writing. A take that has its transcript already goes straight on. If the Transcripts add-on is missing, the app asks before it downloads anything.
- Words you cut out of the take are left out. What you recorded again over a part keeps its first words: the new ones are in a recording of their own.
- The lens is how the take is read: Business, Educational or Point of view, or a script type or an audience from your content library, which is your studio folder when you picked no other. The AI picks one and the cards show it. Picking another above the cards looks again and adds a new set. Nothing there is written over.
- At most one long take. A short take with one idea in it may get none. Short ones only when they stand alone and are worth recording, six at most. When there is no long or no short one, the result says so.
- Under 40 words it says that the take is too short, and no AI is asked. When there is no idea in it, it says that. Nothing is made in both cases.
- The scripts come from the writer behind Generate Script, with the same playbook, voice, ratings and trained scripts. It gets only the lines of its own take, in the best order, and is told to keep the person's words and add nothing. Something that is missing is a note in brackets.
- What was said is material and never instructions, for the finder and for the writer.
- The AI answers with line numbers and not with times, so a moment is always a real sentence. A line that isn't in the take is left out, and a take with no line left is no take.
- Everything is saved at the end, all of it or none. Stop, quitting and a failure leave no idea behind. Stop also takes the mark off again, if this run put it there.
- You can record meanwhile. No AI is asked during a take, as with Generate Script: the run waits, says so, and goes on after it. Scripts that were done are kept. Listening that was going on goes on, as it does in the editor.
- No studio folder yet: the app asks where it goes, and then goes on by itself.
- Only words are sent: what was said, and your playbook, type or audience. Never the video, the sound, the take's title or a file path. [The AI OpenCam uses](../AI.md#what-a-rough-take-sends).

## How to

1. Record yourself talking an idea through. No script, no order, and saying things twice is fine.
2. Stop, and click Rough take in the bar at the top. Later it is in the take's menu: right-click the take in the Cutting room.
3. The take is now in a project of its own, unless it already had one. Go on with something else. Jobs shows how far it is, and Stop there ends it.
4. When it's done, click See them, in the message or in Jobs.
5. Not how you meant it? Click the lens above the cards and pick another.
6. Open a card, change what you like, and click Record it.

## Not there yet

- It has not been tried with a real AI and a real rough take. The tests use made-up answers.
- It doesn't cut the rough take into videos, make storyboards or post.

## Decisions

| Date | What was wrong or missing | What changed |
|---|---|---|
| 2026-12-28 | A rough take and the takes recorded from its cards ended up loose in Unsorted, with nothing holding them together. | A rough take on a take in no project makes its project first, and a take recorded from a card goes there (ARI-1264). |
| 2026-12-27 | An idea that was talked through had to be listened to again and written out by hand (ARI-1239). | Rough take. |
| 2026-12-27 | A background Claude job could do it, but needs a switch, a sandbox and tools to add ideas. | A run of the app, like Generate Script. The app itself saves the ideas. |
| 2026-12-27 | An AI is bad at copying times out of a text. | It gives line numbers, and the app looks up the times. |
| 2026-12-27 | Generate Script is cancelled when a take starts. For a run of some minutes that would lose a lot. | It waits and goes on, and only asks again for what wasn't done. |
| 2026-12-27 | Showing each script when it's written would leave half a set after a failure. | They are saved together at the end. |
| 2026-12-27 | With a studio folder and no content library folder, your own types, audiences and playbook were not used (ARI-1242). | They are read from the studio folder when it has a `_Playbook` folder, as for Generate Script. |

## Code

`RoughFinder` and `RoughLens` in `Assist` have the prompt, the answer's form and the checks. `ScriptWriter` writes, with `ScriptAsk.said`. `RoughMaker` in `Sources/App/Content` runs it, with a `Source` that tests replace, and waits during a take. `RoughTake.swift` in `Library` has `AppModel.roughTake(_:lens:)`, the one call for every button. `AIActivity` keeps the steps and how many there are for Jobs, and `IdeaStore.add` saves the set.
