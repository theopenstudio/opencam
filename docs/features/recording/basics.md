# Basic controls

Record, pause, stop, mute, throw away.

## Rules

- One key for each thing, and it works without clicking anywhere first.
- The picture is recorded at the camera's own size. Nothing is scaled.
- HEVC is saved at 25 Mb/s for 4K at 30 frames a second, about 190 MB a minute, and less for smaller pictures (never under 8 Mb/s). HEVC, most detail is 60 Mb/s, about 450 MB a minute. A second camera is saved like HEVC.
- Auto uses the biggest picture that works. It goes to a smaller one only when nothing arrives, and says so.
- With an Osmo, Camera settings says it sends only 720p, 1080p or 4K over USB, wide or tall, and that 2.7K or 3K means recording to its own card, with a button for that.
- Home and Record offer camera choices when the camera and mic are off. Selecting a camera starts them, and on Home it also opens Record. The camera and the shared screen are always on the screen that is showing, however often you switch. They go off after a take, in the editor, when the window is hidden, when the Mac sleeps, and after 2 minutes without activity. Click the picture to wake them again. Follow Voice stops only the idle timeout.
- Zoom, in Picture, works during a take too, noted at that moment. Its sliders stick to 1x and the button steps. It zooms in on the middle of any camera's picture, 1x to 4x, with sliders to look left, right, up and down. It is kept for each camera. macOS gives apps no lens zoom, so it is done on the picture: the camera still records all of it, at its own size, and only the finished video is cropped. In the preview, the editor and every export it is the same. A big zoom is a smaller part of the camera's picture, so it looks softer, and Picture says how much is shown.
- The zoom buttons are named as the iPhone's own camera names them, and the one in use is filled in, never greyed out. 1x is every camera's whole picture.
- An iPhone with two lenses also gets 0.5x. It changes the lens itself, so the recording is wider too, and it waits for a take to end. On 0.5x the zoom numbers are half, as on the phone. The Mac remembers the lens. macOS has no public call for it, so the app asks the way the Mac's Video menu does, and the button goes away if an update takes that away.
- The filled-in lens has to be true. The app says the lens again when the camera starts and when it comes back from a pause, and clicking the filled-in button says it again. Never during a take, and not with Center Stage, which frames the picture itself.
- Camera look, also in Picture, shows only what the camera in use can do. macOS gives apps no focus, exposure or white balance for a camera (checked on an iPhone: it reports none). What is offered: Wider view, which turns on Center Stage (an iPhone's wide lens, keeping you in the picture), and a button for the Mac's Video Effects panel (Studio Light, portrait, reactions). A camera that can do none shows nothing.
- Center Stage is the Mac's setting, shared with Control Center: a change there shows when Picture opens. It does not change the size the picture is recorded at.
- Pressing Record with the camera off turns it on, and starts when picture and sound arrive.
- Mirror flips a camera's picture for new takes. It only says so in the take's edit.
- Full screen is the same picture made bigger, never a second one. It shows all of what is recorded, black around it where the shapes differ, and going in or out never touches a recording.
- In full screen the buttons are the ones from the window. Nothing lies over the picture: while they show, it sits between the bars, smaller and in the middle. When they go it is as big as the display. While recording it stays still, between where the bars are, whether they show or not. They go 3 seconds after the mouse stops, but not from under the mouse, with a menu or Picture open, or with VoiceOver. While recording, REC and the time always show, once: in the recording's bar, or in a strip under the picture when the bars are gone. A warning that something is wrong always shows too. None of it is recorded.
- The camera, mic and screen row floats at the top on its own glass, with the same margins as the big buttons, and is never cut off by what is beside the picture. Full screen is one of the big buttons, and says Exit full screen while it's on.
- In full screen a script beside the picture has its own column: it never covers what is recorded.
- Esc leaves full screen last, after everything else it closes. If macOS full screen was on before, it stays on.
- A pause leaves no gap: one take is one video.
- When a take ends early, it is saved up to that moment and shows in the list, and a message says why it stopped. In Record, Continue Recording carries on with the saved take after the camera and mic are ready. Go to Cut opens it for editing. New Recording starts a new take.
- If the app or the Mac stops, the next start finishes the take: its length, mirror, sound, second camera and name are as if Stop had been pressed, and it is copied or sent like any other. The message says how long it is and where. A part that was going into an older take becomes a take of its own.
- A frozen camera doesn't stop a take while sound arrives. The last picture is held, so the voice stays in the video. When neither arrives for 10 seconds, the take is stopped and saved.
- Your voice is recorded by the mic chosen in the Mic menu. With none chosen, a separate mic on a cable (USB, Thunderbolt) comes first, then a camera's own mic, then the Mac's, and Bluetooth last. A separate mic that records becomes the choice by itself. Its name is kept with it, so the same mic is found again at another plug.
- Nobody records with a lesser mic without being told. When the chosen mic is a separate one, is not connected, and a camera's, the Mac's or a Bluetooth mic records instead, a message names both. A chosen headset or camera mic that is away is not worth a message. When one of those records while a separate mic is connected, the message offers that mic, and closing it keeps the one in use for good. The Audio line names the mic and says when it is the camera's own. A take never changes its mic: a mic plugged in during a take is used from the next one, and the message says so.
- A mic that goes quiet doesn't stop a take, but a message says your voice isn't being recorded. The video gets silence there, because a movie waits for its sound: without it, nothing more reaches the disk.
- A Mac that goes to sleep stops and saves the take first. It never carries on by itself after waking.
- Mute writes silence, so sound and picture stay together.
- Restart and Cancel sit right above the record button, and only show while recording. What they throw away goes to the Trash and can be put back.
- Nobody waits for a take to be copied before recording the next one.
- Second camera: in Picture, choose another camera than the first. None is the default, it is remembered, and the same camera can't be both. It films at its own best size, with no sound, and is only for takes, not when the camera records to its own card. Both cameras go off when the first one does.
- Its file is saved beside the take and added as camera 2. Nothing switches by itself: see [Two camera angles](../editing/angles.md). It works for new takes, for continued parts and for parts recorded over.
- A small live picture of it shows in the corner while you record. It isn't recorded.
- From Record to Stop the camera's settings are held, so another app that opens it can't change its size.
- If another app changes the camera's size during a take anyway, the take goes on at its first size. A frame of another size is fitted into the file's size, centered with black bars, and never stretched. Frames of the usual size go in untouched. The second camera's file does the same.
- While it lasts, a message on the recording bar says so and how big the picture is now. It says another app only when macOS says another app has the camera. It goes away when the size is back. No sound.
- The app sets the chosen format again, at most 3 times in a take, about 4 seconds apart, without stopping the session, and stops when the size is back. Each try and the change are in `camera.log`. A rotated picture, pause and resume are not changes.
- A note on the take's timeline marks where it changed and where it came back. Notes are never in an export. Recording over part of a take adds none.
- If the second camera fails (unplugged, no picture, no room), a short message says so, the take goes on, and what it filmed is kept.

## Rules (paused)

- New takes and continued parts are small editors while paused. Insert and Record over use the ordinary recording pause.
- Play while paused is separate from recording's pause. It shows in the camera's place, mirrored, zoomed and framed as the live picture is, so nothing jumps, and never records. A screen in the picture stays live.
- Return or Continue recording records again at the end, as one video. Stop still stops.
- Clicking an older part of the bar while recording pauses.
- Splits, and cuts or splits taken away, are saved in the take. Nothing taken away is thrown away.

## How to

1. Hover over the camera preview on Home or Record to pick camera, mic, Picture, screen and Frame within one row. The preview waits for a camera choice and sleeps after inactivity. If the preview is off or unavailable, choose an available camera, Both, or Don't use camera. If none is there it says No camera connected, and names the one you chose. A camera you plug in, or an iPhone, shows up by itself. The top-right Camera and Mic controls show each connected device and let you turn off the preview, select a mic, or mute it. Hide a camera you never use in Settings, Cameras. A closed Mac notebook camera is treated as unavailable. A camera that stops sending is retried automatically while the preview is visible and idle. Click Picture for draggable settings inside the frame; click outside to close them. Name the next take in the bar above the video and choose a Project.
2. Press `R`. The camera and mic turn on if they were off, and recording starts when picture and sound arrive.
3. Press `Space` to pause and again to carry on. Press `M` to mute.
4. Press `Cmd+.` to stop and save. Press `Cmd+R` to throw this try away and go again, or `Cmd+Delete` to stop and keep nothing.
5. To record a second camera too, click Picture and choose a Second camera. To film to your camera's own card instead, see [Camera records to its own card](own-card.md).
6. To save a take as vertical, change Frame before you record, or later in the editor.
7. While a new take is paused, click the recording bar and press `Space` to watch it back. `S` splits where you are, click a cut and press `Delete` to bring it back, `H` hides the cuts. Press `Return` to continue recording.
8. Press `E` while recording to go back and fix something. Press `E` again to open Record for that take, then `R` to keep recording as one video.
9. If your camera is held one way and set to send its picture the other way up, it puts black bars above and below your picture, or at the sides. Before you record, OpenCam sees the bars and sets the same size turned around, so your whole picture comes through sharp. A message at the top says so.
10. To zoom, click Picture and move Zoom, or click 1x, 1.5x, 2x or 3x. With an iPhone, 0.5x is its wider lens. Move Left and right and Up and down to look somewhere else. For a wider view from an iPhone, turn on Wider view. Video Effects opens the Mac's panel for Studio Light and portrait.
11. If the camera was unplugged or another problem stopped the take, reconnect the camera and click Continue Recording to append from the end. If the camera or mic is still unavailable, check the picture and sound, then click Continue Recording again. Or click Go to Cut to edit it. After a restart, the take is in the Cutting room, up to where it stopped. If it was on a disk that came loose, plug the disk back in.

12. Click the x at the right of a warning to dismiss it. The 4K reminder stays hidden while the same camera and picture size are selected, including when you visit another room.
13. To see the picture as big as your display, press `F`, or click **Full screen** at the end of the big buttons. Move the mouse for the buttons. Press `F` or `Esc` to go back.
14. To choose the mic, click Mic at the top right, or hover over the picture and click the mic's name. The Audio line under the picture names the mic that records. If a message says a camera's own mic records your voice, click Use and your mic's name, or plug your mic in.

## Decisions

| Date | What was wrong or missing | What changed |
|---|---|---|
| 2026-12-27 | An iPhone was plugged in and OpenCam did not use it, because a new camera had to be registered first. Ariel: "If it senses the camera, it should sense the camera." | Registering is gone. Every camera the Mac reports is used by itself, the chosen one first. Settings, Cameras can hide one (ARI-1228, ARI-982). |
| 2026-12-27 | With no camera plugged in it said No registered camera available, which didn't say what to do. | It says No camera connected and names the one it knows. One that is plugged in but not registered is a button. |
| 2026-12-23 | A take was recorded by the Osmo's own mic, with a RØDE used for every take before it, and sounded muffled. Ariel: "I should have quality audio." Any mic named Osmo or DJI came before every other mic that had not been chosen by hand, and nothing said which mic recorded. | A separate mic comes before a camera's own mic. The chosen mic is remembered by name too, a separate mic becomes the choice by itself, and a message says so when a lesser mic records. Mics are also looked for every 4 seconds, like cameras (ARI-1004). |
| 2026-12-23 | The picture was never bigger than the window left it. Ariel: "being able to record and see everything in full screen". | `F` fills the display with the same picture and lays the same buttons over it. The script beside it got its own column, because over the picture it hid a part of what is recorded. |
| 2026-12-23 | Going from Home to Record left the picture blank, camera and shared screen both. They share one view, and Home took it back as it closed. | The view goes only to the screen that is showing, and that screen takes it back if it is missing. |
| 2026-12-24 | In full screen the row at the top was a flat strip against the edge, cut off by the panel, and the button for it a small icon. Ariel: "not good at the top", and the full screen button "bigger and better". | The row floats like the other bars, in the window too. Full screen is a big button with its name and key, next to the others. |
| 2026-12-24 | In full screen the bars covered the bottom of the picture, and REC showed twice, once on the picture. | The picture makes room for the bars while they show, and fills the display when they go. While recording it stays still, since your own picture growing and shrinking takes your eye off the camera. REC shows once, never on the picture. The video itself doesn't change. |
| 2026-12-17 | The controls above Record took vertical space and Home used a different preview. | The shared preview has one hover control bar and a draggable Picture panel. The camera starts on entering Home or Record and still rests when idle. The title and project go in a separate recording information bar. |
| 2026-12-18 | Opening a room turned the preview on without a camera choice. | Wait for a selection, and offer device selection and mute or camera-off actions in the status row. |
| 2026-12-18 | A missing camera picture required manual intervention. | The idle preview retries automatically. The blank picture shows available registered devices as direct choices, with small options for two cameras and no camera. Settings, Cameras lets the person add or forget devices. |
| 2026-12-18 | Home had empty space below the device check. | The camera preview expands to fill the central space. |
| 2026-12-17 | There was no device check on Home. | A live preview with camera and mic controls and incoming levels uses the recorder session. |
| 2026-12-17 | A take cut short left only the ordinary Record button. | Continue Recording and Go to Cut let you work on the saved take from Record. |
| 2026-12-17 | The 4K reminder had no close button. | The shared notification banner dismisses it for the current camera and size. |
| 2026-12-06 | Keys the app does not use made a beep. | They are silent. |
| 2026-12-07 | A bad start had to be stopped, found in the list and trashed. | Restart and Cancel recording. |
| 2026-12-07 | Recording and trashing waited for the last take to be copied. | Copying happens in the background. Trashing a take stops it. |
| 2026-12-07 | With an Osmo Pocket 3, Auto picked 4K at 60, which gave no picture. It sends that as H.264, and macOS dropped every frame. | 4K above 30 is left out for it, so Auto is 4K at 30. |
| 2026-12-07 | A black picture gave no clue whether frames arrived. | A message, Copy Camera Details and `camera.log`. |
| 2026-12-07 | Only the size could be picked, and a missing picture gave no way on. | Camera settings with size, speed and type, Reconnect, and Auto goes down a size when nothing arrives. Every combination can be picked by hand, also ones Auto avoids. |
| 2026-12-07 | The camera and mic ran the whole time the app was open, also while editing, and used battery. | They are off unless you record or turn them on. |
| 2026-12-08 | Two cameras filmed one take, and the second one's file had to be lined up by sound afterwards. | A second camera can record at the same time, on the same clock, so its place is known exactly. With None, recording is as before. |
| 2026-12-08 | Another app opened the same camera in the middle of a take and macOS changed its size. The new frames were stretched into the file for the rest of the take, and nobody was told. | Frames of another size are fitted with bars, never stretched. A message, tries to set the format again, and notes on the timeline. |
| 2026-12-10 | 2.7K and 3K were missing from the Osmo's sizes, and nothing said why. The Osmo doesn't send them over USB. | A line in Camera settings says so, with a button to record to its own card. |
| 2026-12-10 | 4K HEVC took 450 MB a minute, and the only way to shrink it was a smaller picture, which the Osmo doesn't send. On a real 4K take, 25 Mb/s looked the same as 60 and scored almost the same. | HEVC is 25 Mb/s at 4K, under half the size. The old rate is HEVC, most detail. A saved HEVC setting gets the smaller files. |
| 2026-12-12 | Zoom was locked while recording, with the whole Picture panel greyed, so there was no way back to Wide mid-take, and the slider was hard to land exactly on 1x. | Picture opens during a take with only Zoom live, and the sliders stick to Wide, the button steps and the middle. |
| 2026-12-12 | Wanting to zoom in or go wide with a plugged-in iPhone. macOS gives apps no zoom, focus or exposure for cameras, so the first try (Camera look) offered Center Stage and an iPhone's Desk View instead, and no zoom. | Zoom, done on the picture: the recording keeps the whole picture and only the finished video is cropped, so it can still be changed. Desk View was taken out, since moving the camera does the same. Center Stage stays as Wider view. |
| 2026-12-12 | An Osmo held sideways was set to 1080p tall. It sent a 1080x607 picture between black bands in a tall frame, so with you over the screen the camera floated as a tall box with black ends, and the small picture was blown up and soft. | Before a take, black bands at both ends of the picture for 3 seconds set the same size turned around, at the same speed and type, and say so. It turns once for each setting, so a camera that bands both ways is not turned back and forth. |
| 2026-12-07 | ProRes made a 17 minute take 35 GB, and nothing said the setting was why. | Someone on ProRes is asked once whether to switch to HEVC. The setting never changes by itself. |
| 2026-12-12 | A paused take could not be checked or fixed until it was stopped and opened. | While a new take is paused, it plays back, splits, brings cuts back, hides the cuts, and continues at the end. |
| 2026-12-12 | Paused playback showed the raw file over the preview: not mirrored, zoomed or framed, so the picture jumped when it started. | It plays in the camera's own place, with the same mirror, zoom, frame and corners as the live picture. The screen part stays live. |
| 2026-12-12 | Space after playing to the end, or with the playhead in the last second or two before the pause, played the whole take from 0:00. That last bit is still being saved. | After the end, Space plays your last sentence again. In the part still being saved, it plays from 2 seconds before what is saved ends. |
| 2026-12-14 | An iPhone couldn't be set to 0.5x: the phone's screen has no lens choice, the app had no button for it, and no click on 0.5 had reached the phone. The first zoom button was called Wide, so there was no 1x to go back to, and it was greyed out when in use. | A 0.5x button for iPhones with two lenses, Wide is now 1x, and the one in use is filled in. |
| 2026-12-15 | Whatever happens mid-take, nothing may be lost. After a crash the video played, but up to 2 seconds were gone, its length was wrong, the second camera wasn't attached and nothing said so. When the camera froze, what was said after it was not in the video. Sleep during a take did nothing. | Half-second pieces, silence for a mic that stopped, a note that lets the next start finish the take, the last picture held, and a stop before sleep. Carrying on after waking was left out: the camera can come back as another one. |
| 2026-12-15 | 0.5x stayed filled in while the picture had gone back to a closer view, and clicking it did nothing, so the only way out was 1x and then 0.5x. The phone's own camera restarts (a pause on the phone is one way) without the app being told, and it only hears a lens when the Mac's choice changes. | Picks the other lens and then the right one, a second apart, once the picture has been steady for 2 seconds after a start or a pause, and when the filled-in button is clicked. A short switch in the preview is the price. Reading the lens back from the phone isn't possible: the app only sees what the Mac remembers. |

## Code

`Capture` records. `AppModel` decides what the keys do. Which mic records is `MicChoice.swift`: the order, what counts as a camera's own mic, and what to say about it. It has no devices in it, so `MicChoiceTests` runs it with made-up mics. `swift run Recorder --selftest mics` lists the real ones and the one it would pick, and opens none. The buttons are `ControlBar` in `ContentView.swift`. Full screen is `FullPicture.swift`: when it is on, and when its buttons show. `StageLayout` places it as `.full`. It knows nothing about recording or rooms.
