# Sound

Change how the voice sounds. Only the sound changes: while it plays and in every export, never the recording.

## Rules

- The Sound tab is on the words panel, next to Color. It has no button on the bottom bar. It never covers the picture, at any window size down to 800 by 600.
- The simple path is one click: Sound, then a sound. Nothing else is needed.
- Sounds come in a grid, two to a row. First is None, then Bright and even, Lean and Warm, then the person's own presets, and last "From a recording". Each tile shows the curve of its sound, the shape of how it lifts and lowers the voice.
- Clicking a tile applies it at once. Hovering changes nothing. A sound starts at full strength, and Strength shows when one is on.
- Clear voice is a switch above the tiles, with a gear to Settings, Sound. It takes the noise out from under the words, at most 24 dB of it, before Remove noise and the sound, which both start from the voice it leaves. Turning it on turns Remove noise on. Turning Remove noise off turns it off too, and says so. Each is one undo.
- The copy with no noise is made once for each recording and kept, so changing the sound never makes it again. "Updating" shows beside the switch meanwhile, what played goes on playing, and exports wait. When it is ready it takes over at once.
- If it can't be made, a message says so, Clear voice goes off, and the take keeps its sound. It is an [add-on](../add-ons.md): without it, the switch stays, a take that asks for it plays plain Remove noise and goes on asking for it, and an Add button with the size shows under the switch. A voice made before still plays.
- Settings, Sound is for new takes: Clear voice on new takes (off at first), New takes sound like, and Make a sound from my takes. That one measures up to three of the newest takes recorded with the chosen mic that have 30 seconds of talking, saves the middle of them under the mic's name, and picks nothing by itself.
- Choosing a sound turns Remove noise on. Turning Remove noise off turns the sound off, and says so: "Sound is off too. It needs Remove noise."
- Hold backslash to hear the voice without the sound, let go to hear it with. It works only while the Sound tab is open, and it is never saved.
- From a recording: drop a recording of a voice you like, or click to choose one. It needs 30 seconds of clear talking. Only its first 20 minutes are read, so a long episode is fine. It can't tell talking from music, so pick a recording where one voice talks. Its sound is kept as a preset of the person's own. The recording is not kept.
- Everything else is under Advanced, closed at first and remembered: Rumble, Body, Box, Clarity, Presence and Air (each from -6 to +6 dB), Evenness, Loudness, Save as preset, Reset, and Use for new takes.
- Use for new takes: every new recording and every import, also one made by an AI tool, starts with that sound, as its own copy. Takes already made do not change. A take with no voice gets none. The same button then says "Stop using for new takes". Deleting that preset stops it. Renaming it follows.
- Right-click one of the person's own presets: Rename or Delete. Delete puts the file in the Trash, and asks "Delete the preset <name>? Takes that use it keep their sound." An Undo link stays until the tab closes. Renaming the preset the open take uses renames it on that take too.
- Behind the scenes: the app measures the voice tone of the take's own recording, once, and uses it for every part added to the take too, so an insert sounds like the take around it (a part uses its own tone only when the take has too little speech to measure). It builds an EQ toward the sound's target (never more than 6 dB either way, smoothed), evens the voice out, keeps "s" sounds from getting harsher, sets the loudness (-14 LUFS unless changed) and keeps the loudest moments under -1 dB.
- A change is heard at once. While a slider moves, the voice that plays gets the difference on top: a tone change and a gain. On every change, a release, a tile, Evenness, Reset, undo or redo, the next 10 seconds from the playhead are made exactly first and play from there, and more is made ahead while it plays. The whole voice is made behind it and takes over without a sound of the change. A newer change stops the one being made at once. "Updating", gray with a small spinner, shows beside Advanced and on the tile while the whole voice is made. Exports wait for it. None of this is in an export or a saved file, and nothing is put on top while peeking, with Voice off, before the playing voice has any sound, or in Show original.
- The processed voice is a cache file, made the first time and kept. A 10 minute take takes a few seconds. Nothing is made while the sound is off. Voices made for sounds the take no longer has are removed when a new one is ready and when the editor closes, so the cache does not grow with every slider. Going back to an older setting makes it again.
- With Voice off there is nothing to hear: the tab says "Voice is off. Turn it on to change its sound." and no new sound can be picked. The take keeps its sound, and a voice-only export still has it.
- Everything is saved with the edit and can be undone. Nothing is done when the take has no voice of its own.
- Nothing is sent anywhere. Sounds are measurements, never audio, and stay on this Mac.
- The raw package has the untouched voice, with `sound.json` saying what was set.

## How to

1. Open a take and click Sound in the editor bar, next to Color.
2. Click a sound. Use Strength to set how much of it shows.
3. To make one from a voice you like, drop a recording of it on From a recording.
4. Open Advanced to change one part of the sound, then Save as preset to keep it.
5. To start every new take with a sound, open Advanced and click Use for new takes.
6. Hold `\` to hear the voice without the sound.
7. Play the take and move a slider, click a sound, Reset or undo: you hear it change at once, also on the first pick from None. Updating shows until the whole voice is made; export after it goes. While it plays, the whole voice takes over at the next pause or jump.
8. If there is noise under your words, turn on Clear voice, above the sounds. If it isn't there yet, click Add Clear voice first. For every new take, turn it on in Settings, Sound.
9. To make every take sound like your good mic, open Settings, Sound, click Make a sound from my takes, then pick it under New takes sound like.

Settings: Sound, in Settings, is for new takes. Remove noise, beside the timeline, has to be on for a sound, and picking one turns it on. Use for new takes is also in Advanced here. Back to [Remove noise](basics.md) and [Color](color.md).

## Decisions

| Date | What was wrong or missing | What changed |
|---|---|---|
| 2026-12-09 | Clean evened the voice but did nothing to its tone. | A Sound tab beside Color, with presets that aim each take at a sound, built in or made from a recording. Measurements of three podcasts and a test on Ariel's take are in the spec's research folder. |
| 2026-12-09 | A preset that holds audio is a copy of someone's voice. | Presets keep measurements only: a curve and a few numbers. The recording a preset was made from is not kept. |
| 2026-12-09 | Naming built-in sounds after a person or a show would claim a voice that is not theirs. | Built-in sounds say what they do (Bright and even, Lean, Warm), with no creator names. |
| 2026-12-09 | Making the sound from Clean's output would squeeze the voice twice. | The sound is made from the original audio, not Clean's output, so the voice is not compressed twice. |
| 2026-12-09 | A bright sound made "s" sounds harsh. | "S" sounds are held, for each sound, to their own level. |
| 2026-12-09 | Renaming a sound left the take that used it pointing at a name that was gone. | Renaming the open take's sound renames it on that take too. |
| 2026-12-09 | A sound chosen for new takes would be missed by imports an AI tool makes. | Use for new takes also applies to imports done by AI tools, as their own copy. |
| 2026-12-09 | Takes with no voice got a sound that could not be heard. | Use for new takes skips takes with no voice. |
| 2026-12-10 | A short insert had too little speech for a tone of its own, so it got no tone change and sounded different from the take around it. | One tone per take: the take's own recording is measured once and every part uses its tone. |
| 2026-12-10 | Every slider let go made a new full-length voice file, and none were ever removed. | Voices for sounds the take no longer has are removed when a new one is ready and when the editor closes. Only those cache files. |
| 2026-12-10 | With Voice off, Sound stayed on and a pick still made a voice nobody could hear. | Sound is off while Voice is off. The take keeps its sound, and turning Voice on brings it back. |
| 2026-12-10 | With Voice off a voice-only export had Clean's voice without the take's sound. | With Voice off the voice file keeps the take's sound (no picks, button dimmed). An export or Save to media keeps its voice file until it ends; pruning waits. |
| 2026-12-10 | A podcast episode of hours, dropped on From a recording, was read whole into memory. | Only the first 20 minutes are read. The evenness is the middle of 60-second windows, so that is plenty. |
| 2026-12-10 | Ariel, 2026-12-10: clicking a preset still took about 10 seconds. | Every control now answers at once: the next 10 seconds first, presets measured ahead. When a take opens, and when the Sound panel opens or the presets change, the take is read and measured with every preset in the background, so a click only makes its 10 seconds. A change of what plays crossfades over 10 ms, never a cut. |
| 2026-12-10 | Ariel, trying the first Sound build: moving several sliders felt dead, then everything landed at once. "It should do the next 10 seconds instantly, and then every time you move another one, it should just add that." | A preview on top of the playing voice while a slider moves, the next 10 seconds made exactly from the playhead on every change and more ahead as it plays, the whole voice made behind it, and a newer change stops the one being made. Updating shows meanwhile. |
| 2026-12-13 | The Sound button at the bottom did what the tab at the top already does. | The button is gone. Sound opens from its tab. |
| 2026-12-24 | A take recorded by the camera's own mic was muffled and hissy. Remove noise only turns the room down between words, so the noise under them stayed. Ariel, on a copy of it with the noise taken out first: "this is great! wht did you do differnetly!!! amazing", then "this needs to be added to the settings." | Clear voice, in the Sound tab and for new takes in a new Sound page in Settings. It runs before Remove noise and the sound. At most 24 dB is taken away. It is off until it is turned on, so no take changes by itself. |
| 2026-12-24 | With Clear voice and a sound, a dull recording still came out less bright than the EQ alone would make it. | Kept as it is. "S" sounds stay held to their own level with Clear voice on, because letting them up is what made them harsh before. On one real take the hold took back about 4 dB between 5 and 10 kHz. |
| 2026-12-24 | Clear voice came inside the app, for everyone, and a copy without it could only say so. | It is an [add-on](../add-ons.md), found as soon as it is added, also in an open take. |
| 2026-12-28 | On a Mac with 3 cores, reading three sounds at once from Swift tasks never ended: the reader needs one of the tasks' threads to make the data, and they were all waiting inside reads. | Every `AVAssetReader` read that can run in a task goes through `BlockingRead` in `Document`, on a thread of its own, four at a time. A new one goes through it too. |

## Code

`EditorModel+Sound.swift` has the logic, `EditorModel+LiveSound.swift` the preview and the stretches, `SoundPanel.swift` the views, `SoundSettings.swift` the page in Settings, and `SoundDefaults.swift` what new takes get. `VoiceClear`, in `Render`, runs the noise remover. `Sound` and `Timeline.sound` in `Sources/Document` save it. The engine, `VoiceSound`, and the person's sounds, `Sounds`, are in `Render`, with `VoiceTake.swift` (stretches from the whole take's numbers) and `LiveVoice.swift` (the playback tap).
