# Stream: present with somebody in it (ARI-1278)

Asked by the owner on 2026-12-28, who chose inviting from Present itself and asked for it to be built and installed. "Discord style: someone can join a stream."

## What people see

- When nothing records, Record's Control bar has three ways to start: **Record** (you), **Present** (your screen, your face over it), **Stream** (the same, and people join with a link). What only works during a take is not shown there before one.
- **Stream**: the monitors are asked as in Present, the link is copied, OpenCam's window goes away and the take runs. Also in the middle of a take, and while you present: Let Someone Join.
- Who opens the link waits. A card on your monitor shows their picture and name: **Let in** or **Not now**.
- Their face floats beside yours, as in a video call. They see the monitor you are on, live.
- More people can join at any time, also in the middle of a take, with the same link. Each is let in, floats beside the others, has a place of their own in the video and a recording of their own from when they came.
- **View**, switched while recording: Over the screen, Beside the screen, Above the screen, Just us (Just me without a guest), Only the screen.
- In a room of the Studio, Present is in the Control bar. The room's guests come along.
- Back to OpenCam lands in the Studio with everybody still there. Stop saves the take, and the call goes on until you leave the room.
- Everything is saved by itself: each camera, each mic, each monitor, each guest's own recording, and new: where the pointer was and what was clicked.

## Approaches

1. **Chosen.** One call system (the Studio's), one recording (the take's). Present is only a way of showing the take. A stream is a room of the Studio that OpenCam makes and uses again.
2. Only from a room of the Studio. The person has to know beforehand that somebody comes.
3. A call of its own inside Present. Dropped: a second door, a second recorder and a second set of files.

## Rules

- A take is never ended, cut or lost by any of this. If the call can't open, the take and Present go on without it, and one line says why.
- Nobody comes in without Let in.
- Guests see only monitors that are ticked, and only the one you are on.
- WebKit was measured with a hidden app on 2026-12-28: a page in a hidden window runs its timers at half speed or less and draws nothing. In a panel with `canHide = false`, also a see-through one, it runs at full speed. So while presenting, the call's page is always in such a panel, moved there before the window hides.
- The pointer is still in the screen's video, as before. `<take>.pointer.json` has it as data beside it. No keys are ever recorded.

## Parts

| Part | Where |
|---|---|
| Opening and joining a stream | `Sources/App/Present/StreamFlow.swift`, `RoomsModel`, `CallRoom.stream` |
| The guest's face, the card at the door, the views | `Sources/App/Present` |
| Several guests in the picture | `CallModel.cards`, `CallModel.place`, `SceneModel`, `Web/src/host` |
| The monitor guests see | `AppModel.shareScreen`, `SceneModel` |
| The pointer | `Sources/Document/PointerTrack.swift`, `Sources/App/Screen/PointerRecorder.swift` |
| How to start | `ControlBar`, `PresentButton` |

## Not in it

Making versions from the transcript, the clicks and the pointer (later, with AI). More than four guests in the picture at once: the others are heard and recorded. Drawing the pointer anew. New words on the guest's own page: that is a site of its own, and is put online after the owner tried this.
