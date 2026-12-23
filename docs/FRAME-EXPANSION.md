# Frame expansion: the engineer's guide

**Frame expansion** widens the take's picture: AI paints a bigger scene around the camera's frame, so a take filmed in a corner looks like it was filmed in a full studio. Only the area around the frame is new; the real video is never redrawn, and the recording file is never changed.

**Names.** The feature is Frame expansion. One picture it makes, saved on this Mac, is an *expansion*. The *standard room* is a style reference. The camera frame determines what fits. In the app it is **Frame: expanded** in the Frame menu, the **Expansion** tab and the **Expand the Frame** button. The code and the files on disk still say Room, from before the feature was renamed: `Room`, `Rooms`, `RoomCanvas`, `RoomMaker`, `RoomPanel`, the folder `~/Library/Application Support/Free the Cam/Rooms/` (room feedback now lives in `Training/frame-expansion/`), and `timeline.room` in a take. Those names stay, so saved expansions and takes keep working.

This page is how it works and where everything is, for whoever changes it next. Two other pages go with it:

- [features/editing/rooms.md](features/editing/rooms.md): how it must look and feel, and the Decisions (what was tried, and why it is the way it is). Read it before changing anything people can see.
- [FORMAT.md](FORMAT.md), sections **Rooms** and **Training data** (Room feedback): the files on disk, field by field.

## In one picture

```
Expand the Frame (Expansion tab)
  -> camera 1 frame at the playhead, plus a copy with the take's blurs drawn on it
  -> canvas 3840 x 2160: frame in the middle, flat gray around it, flat brown desk shape under it
  -> mask: solid over the frame (keep), clear everywhere else (paint)
  -> upload 4 pictures to KIE: canvas, mask, room.jpg (standard room), mic.jpg (his mic on its stand)
  -> 2 KIE jobs at once, same prompt (the model picked in Settings, AI, Frame expansion: GPT Image 2.6 by default, or Nano Banana 3; 4K, with the mask)
  -> each answer: lined up with the canvas, lit back to the real frame, desk and mic fixed at the frame's bottom edge, matte made
  -> sorted by how well it joins the frame; the best is saved and put on the take, the other waits behind Other version
  -> playback and export: the expansion is drawn behind the camera at 3840 x 2160, the take's grade over both
```

**Vertical.** A take framed vertical (`Frame: vertical`, `FrameShape.tall`) gets a vertical expansion: the same steps with a 2160 x 3840 canvas, asked of KIE as 9:16 (4K gives 2160 x 3840). The camera is cut in at its sides by the size (`RoomSize.tallShape`: Small the whole camera, Medium 4:3, Large 1:1, a centered crop, as the Frame already crops), and the cut part spans the canvas's whole width, its top at 45% of the free height (`RoomCanvas.place(camera:size:in:)`, `tallCrop`). A camera that is tall already is held to 70% of the height. The desk shape is a full-width rectangle under it. Nothing is faded, stepped or measured on a side that is the canvas's edge. The room says it is vertical in `room.json` (`tall`), and a horizontal room does not fit a vertical take and the reverse (`EditorModel.roomFits` checks the shape first), so a click on a tile makes it again for the take's shape. The words: `KIE.guideTall` and `KIE.defaultRoomTall` (the wall above and the desk below are made; the poster, plant and bookcase are beside the view and not added). Own words are sent as they are for both shapes.

## The prompt: where it is and how to change it

Everything KIE is told is in **`Sources/Assist/KIE.swift`**. It is plain Swift string constants, put together by one function:

| Piece | What it says |
|---|---|
| `KIE.guide` / `guideTall` | Identify the person and infer scale and perspective from the real photo. Preserve the frame, carry its edges and light onward, and follow the brown desk guide. |
| `KIE.microphone` | Follow the crossing point and foreground scale of a visible mic. Image 3 guides only the parts that fit. The stand can stay out of view. |
| `KIE.reference` | Image 2 suggests style. Keep props at plausible sizes. Close, crop or omit the laptop if there is little space. |
| `KIE.defaultRoom` / `defaultRoomTall` | Continue the actual room. Wide shots can borrow decor where it fits. Vertical shots stay narrow. |
| `KIE.ownRoom` | A description replaces default decor suggestions while the camera and mic rules still apply. |
| `KIE.roomDescription(_:)` | Empty means the current default. Exact old built-in descriptions saved in `room.json` count as empty on regeneration. Preserve custom descriptions. |
| `KIE.words(_:tall:)` | Assemble guide, microphone, reference and room description for the chosen shape. |

Also in that file: `KIE.ImageModel`, the models a room can be made with, picked under the `roomModel` setting (`gpt-image-2-6/sunburst-image-to-image`, the default and `KIE.model`, with `input_urls`, 16:9, 4K, high quality, PNG, and a mask that is clear where it paints; or `nano-banana-3`, with `image_input`, aspect ratio auto as a mask needs, 4K, PNG, and a mask that is white where it paints, `RoomCanvas.mask(white:)`); each room saves the model it was made with, and the names of the two reference pictures, `KIE.sheet = "room"` and `KIE.mic = "mic"`.

**He can override it in the app.** Settings, AI, Frame expansion shows the full text and lets you edit it. An edited prompt is sent as it is, in place of `KIE.words(...)`, and the description field is ignored. It is kept in `UserDefaults` under `roomPrompt` (`RoomJob.promptKey` in `Sources/App/Editor/RoomPanel.swift`). Reset clears it. If he has an override, changes you make in `KIE.swift` do not reach him until he presses Reset.

**To change the prompt:**

1. Edit the constant in `KIE.swift`. Keep the order the images are named in (canvas, reference room, mic sheet); it must match the upload order in `RoomMaker.make`.
2. Run `swift test --filter KIETests` (`testWordsForTheDefaultRoomAndAWish` checks how the pieces are put together) and `swift test --filter Room`.
3. Try it for real with `--room-check` (below). This costs money (about 25 to 50 cents an expansion).
4. Add a line to the Decisions in `docs/features/editing/rooms.md` saying what came back wrong and what line fixed it. The comment above each constant in `KIE.swift` says the same, short.

## What goes in

Four pictures and one prompt, for each expansion. Both KIE jobs share them, uploaded once.

| # | What | Made by | Notes |
|---|---|---|---|
| 1 | **Canvas**, JPEG, 3840 x 2160 | `RoomCanvas.canvas` | The frame at `RoomCanvas.place`: its height is 0.5, 0.6 or 0.7 of the canvas (Small, Medium, Large, `RoomSize`), centered, its top 17% down. Flat mid gray (128) around it, and the desk's top as a flat dark brown shape (`RoomCanvas.deskShape`) under it. The brown tells KIE where the desk's far edge goes. |
| 2 | **Mask**, PNG, same size | `RoomCanvas.mask` | Solid black exactly over the frame (kept), clear everywhere else (painted). |
| 3 | **Standard room**, `Resources/Room/room.jpg` | A file in the repo | His favorite first room: walnut desk, Cut The Edge MacBook left, notebook and black Cut The Edge mug right, poster, plant, bookcase with a statue. The gray opening is ignored. It gives no placement or scale information. |
| 4 | **Mic sheet**, `Resources/Room/mic.jpg` | A file in the repo | His mic, whole, on its slim stand, made from the mic in his own takes as his camera sees it. It gives the design of visible hardware only. Do not force the whole assembly into the picture. |

The frame in the canvas is the copy with the take's blurs drawn on it (`EditorModel.roomFrame()`, which uses `RoomCanvas.inCamera` and `RoomCanvas.withBlurs`), so anything he blurred never leaves the Mac. The saved expansion keeps the real frame.

Each upload gets a name of its own (`canvas-<8 chars>.jpg` and so on), because KIE keeps a file by its name: two makes with one name got each other's pictures.

The two reference pictures are read by `RoomThings` (`Sources/App/Editor/RoomThings.swift`): from the app bundle's `Contents/Resources/Room`, or from the repo's `Resources/Room` when run with `swift run` or the tests. `scripts/bundle.sh` copies the folder into the app. To change the standard room or the mic, replace the JPEG and keep its name.

**The key.** KIE needs his key, from Settings, AI (`RoomKeySettings` in `Sources/App/UI/AISettings.swift`). It is kept in the login keychain, service `local.recorder.kie`, account `key` (`KIEKey` in `KIE.swift`). Never print it.

## How it works, step by step

### 1. Asking KIE (`Sources/App/Editor/RoomMaker.swift`, `Sources/Assist/KIE.swift`)

- `RoomJob.start` (in `RoomPanel.swift`) takes camera 1 at the playhead and calls `RoomMaker.make`. Nothing is sent before a click; while a make runs, every other click that could send is ignored.
- `RoomMaker.make` builds the canvas and mask off the main thread, uploads the four pictures (`KIE.upload`), then runs **two jobs at once** in a task group. Each job: `KIE.start` -> `KIE.wait` (polls every 5 s, up to 5 minutes, survives up to 3 bad polls in a row) -> `KIE.download`.
- All network access goes through `KIE.Send`, so tests pass a fake and never touch the network.
- Errors KIE gives (key, credits, busy) are turned into plain sentences in `KIE.Problem`.

### 2. Lining the answer up (`Sources/Render/RoomCanvas.swift`)

KIE paints through the mask but redraws the frame a pixel or two off, and sometimes returns the picture shifted or scaled. We never trust where it put things; we measure.

- `register` finds where the canvas sits in the answer, from the frame area.
- `acceptable` throws the answer away if it is off by more than 1% in scale or turned more than 0.3 degrees. That job is then made **once more**; if that also fails, the job fails.
- `settled` prefers the answer laid straight over the canvas unless the measured fit is clearly better, so pixel jitter is not read as a shift.
- `aligned` redraws the answer at the canvas's size, the frame exactly where it was put.

### 3. Light and joins (`RoomMaker.finish`, all functions in `RoomCanvas`)

- `relight`: where KIE changed the light of the frame (a lamp made hotter), the whole answer is lit back to the real frame, and that light is carried out around it.
- `deskLine`: where KIE's desk starts in the frame's bottom rows. Saved as `Room.desk`, the start of the desk layer.
- `lightCube`: a color cube moving KIE's colors to the real frame's, for what is left.
- `layers` builds the room and the desk layer:
  - **Desk pull-up**, only when `carriedOn` says KIE carried the frame on below its bottom edge (a sleeve, a hand) in at least 45% of the columns (`deskCarried`), and `deskTop` finds the desk within 8% (`deskReach`) under the frame: the desk is pulled up to the frame's bottom edge with `lift`, so arms and hands go behind it. Without the `carriedOn` guard, the laptop and mic tops were taken for the desk's edge and the mic got cut.
  - `matchBelow`: what crosses the frame's bottom edge (the mic) is shifted column by column to start exactly where the real frame leaves it.
  - `carryBelow`: that crossing thing gets the real frame's tone just under the edge, so no line shows across the mic.
  - `matte`: where the camera shows over the room. White inside the frame, fading at its left, right and top edges; the fade moves up to 8% inside an edge where KIE painted over the frame, and further in by the bottom corners so a mug or laptop in front of a corner stays whole.
- `step` scores how much of the frame's outline KIE drew as a line (a wall stopping at the frame, a lamp's glow ending there). Low is good.

### 4. Keeping one (`RoomMaker.keep`, `Sources/Render/Rooms.swift`)

- The two answers are sorted by `step`, then by order. The first is saved and put on the take at once; the second waits behind **Other version** and is saved only if he picks it.
- `Rooms.save` writes a new folder `~/Library/Application Support/Free the Cam/Rooms/<UUID>/`: `room.png` (the room with the real frame inside), `reference.jpg` (the frame it was made from), `desk.png`, `matte.png`, `room.json`. A folder is never written over; deleting an expansion moves it to the Trash.
- The take only stores which expansion and when: `timeline.room = { id, name, at }` in the take's JSON (`Timeline.RoomRef` in `Sources/Document/Room.swift`). `at` is the camera 1 time its light is matched to. Set by `EditorModel.setRoom`, one undo step.

### 5. Playing and exporting (`Sources/Render/RoomLook.swift`, `EditMedia.swift`, `SceneCompositor.swift`)

- When the take opens or `timeline.room` changes, `EditorModel.prepareRoom` (in `EditorModel+Room.swift`) reads the expansion and makes a `RoomLook`: the picture with the camera box filled from around it (`RoomCanvas.emptied`), so no person from another session shows where this take's camera doesn't cover, and its light matched to this take's frame at `at` (`RoomCanvas.matchCube`). Made once, never per frame.
- `EditMedia.room` holds it. With an expansion, the picture is 3840 x 2160 (`EditMedia.frameSize`), and the camera is scaled into its place (`SceneCompositor.roomTarget`).
- `SceneCompositor` draws, per frame: the expansion, the camera through the matte, then the desk layer on top, then the take's grade over all of it, so he and the expansion are one picture. The graded expansion is cached while it and the grade stay the same.
- Not drawn in Background layout, or where camera 2 plays: there the picture is as without an expansion.
- Export waits for the expansion (`EditorModel.roomReady`), so what plays is what exports. The raw package copies the expansion's files into a `room/` folder.

### 6. Using an expansion on another take

The expansions he kept are the **settings**, the tiles in the Expansion tab. A click on one (`RoomJob.pick`):

- Already in use: nothing.
- Fits this take's framing (`RoomCanvas.fits`: the edges of the expansion's reference frame and this take's frame line up within 1%): put on at once, free.
- An expansion already made again from it fits: that one is put on, free.
- Otherwise it is **made again** for this take, at its size and with its words, and saved with `from` set to the original's id.

### 7. Feedback

**Give feedback...**, beside Remove expansion, saves what he says is off with an expansion to `~/Library/Application Support/Free the Cam/Training/frame-expansion/<date> <room name>/`: `feedback.json` (his note, the take, the time, the expansion, the exact prompt) and copies of its pictures. `Sources/Render/RoomFeedback.swift`. Nothing is sent anywhere. It was in `Room feedback` before 1.50, and is moved in at launch. **Read these before changing the prompt or the picture math**: they are what he thought was wrong.

## Every file that is part of it

| File | What it holds |
|---|---|
| `Sources/Assist/KIE.swift` | The KIE client (upload, start, wait, download), the model, **the prompt**, and `KIEKey` |
| `Resources/Room/room.jpg` | The standard room picture (second image) |
| `Resources/Room/mic.jpg` | His mic on its stand (third image) |
| `Sources/App/Editor/RoomThings.swift` | Finds those two pictures in the app or the repo |
| `Sources/App/Editor/RoomMaker.swift` | One expansion: canvas, uploads, two jobs, line up, finish, keep |
| `Sources/App/Editor/RoomPanel.swift` | The Expansion tab: `RoomJob` (start, retry, pick, other version, own prompt, feedback) and `RoomPanel` (the view) |
| `Sources/App/Editor/EditorModel+Room.swift` | The take's side: set or remove an expansion, grab the frame, check one fits, prepare it for playback |
| `Sources/Render/RoomCanvas.swift` | All the picture math: canvas, mask, desk shape, lining up, relight, desk line, pull-up, mic joins, matte, scores, fits |
| `Sources/Render/RoomLook.swift` | An expansion made ready to draw behind one take |
| `Sources/Render/Rooms.swift` | Saved expansions on disk: list, find, save, rename, trash |
| `Sources/Render/RoomFeedback.swift` | Saved feedback on disk |
| `Sources/Render/SceneCompositor.swift`, `Sources/Render/EditMedia.swift` | Drawing the expansion behind the camera when playing and exporting |
| `Sources/Document/Room.swift` | `Room` (`room.json`), `RoomSize`, `Timeline.RoomRef` |
| `Sources/App/UI/AISettings.swift` | Where he puts his KIE key |
| `Sources/App/RoomCheck.swift` | The `--room-check` command |
| `Sources/App/UI/HelpCatalog.swift` | The words in How to and the tooltips for the Expansion tab |
| `Tests/RecorderTests/KIETests.swift` | The client and the prompt's assembly, with a fake network |
| `Tests/RecorderTests/RoomTests.swift` | The picture math and saved expansions |
| `Tests/RecorderTests/RoomFlowTests.swift` | A whole expansion with a fake KIE: what is uploaded, in what order, what is saved |
| `Tests/RecorderTests/RoomFeedbackTests.swift` | Saving feedback |

## Trying a change for real

`swift run Recorder --room-check <movie> <seconds> <out-folder> [--tall] [--again <saved room folder>] [--answer <png>] [words]`

`--tall` makes a vertical expansion (the take is framed vertical, 2160 x 3840, camera cut in at its sides); a room made again keeps its own shape.

Makes a real expansion from camera 1 at that time and writes everything into `<out-folder>`: `canvas.jpg`, `mask.png`, `prompt.txt` (what was sent), `answer-1.png`, `answer-2.png` (what KIE gave), `choice-1.png` and its matte, the saved expansion under `Rooms/`, and a 10 second `room-check.mp4` with it on.

- It uses `KIE_KEY` from the environment, or the key in Settings. **It costs money.** `swift test` never runs it.
- `--answer <png>` uses a saved answer in place of KIE: nothing is sent, nothing is paid. Use it when you change the lining up, light or join code, not the prompt. The answer must come from the same take at the same time.
- `--again <folder>` makes that saved expansion again for this take.
- It refuses an out folder that already has files in it.

Look at the result on his real takes, not only in a scratch folder: put the new expansion on the take he will open, and move expansions made by an older recipe to the Trash, so what he sees in the app is what you tested.

## Rules that must not break

- The frame is never redrawn. Whatever KIE returns, the real video is what shows inside the frame.
- Nothing is sent without a click, and each button says what it costs.
- Blurs are drawn on the frame before it leaves the Mac.
- An expansion's folder is never written over; deleting goes to the macOS Trash.
- Tests never touch the network: everything goes through `KIE.Send`.
- No em dashes in any text people see.
