# Guests and calls: engineering brief

For the build sessions on Ariel's Mac. Written 2026-12-17 by the "Record calls and podcast guests" thread.
Linear: ARI-500 (parent), ARI-501, ARI-502, ARI-503, plus ARI-711 "Record a Zoom, Meet or FaceTime call" (new).
Repo: theopencam/opencam. Read AGENTS.md, docs/ARCHITECTURE.md, docs/FORMAT.md, docs/FEATURES.md and the feature pages named below before changing anything.

## What Ariel asked (2026-12-17)

> I was just on a Zoom call, a Google Meet, how would I be able to record that with this? Use the same camera. I should be able to funnel and use the same camera while still on the call. Is that possible? ... Maybe it's about that time to go and create that podcast link that I told you about to get both people. Go develop it.

Two outcomes:

1. **Record any call** (Zoom, Meet, FaceTime, Teams): OpenCam records him at full quality on the same camera the call uses, and records the other person from the call window and the call's sound, on its own voice track, side by side with him.
2. **The podcast link** (ARI-500): he sends a link, the guest joins from Chrome or Safari with nothing to install, they see and hear each other inside OpenCam, and the guest's own browser records them at full quality and sends it to his Mac during the call.

## Facts already in the code (checked 2026-12-17 on main, 1.79 build 91)

- macOS lets two apps use one camera. `CaptureEngine.watchPicture` and `PictureWatch` already handle "another app opened the same camera and changed its size": a notice, a note on the timeline, and up to 3 tries to set the chosen format again. Today the device lock is released right after the format is set (`useCamera`, `putPictureBack`).
- `AVError.deviceLockedForConfigurationByAnotherProcess` exists: while OpenCam holds `lockForConfiguration`, another process cannot change the camera's format. Apple: "Only hold the device lock if your app requires settable device properties to remain unchanged. Holding the device lock unnecessarily may degrade capture quality in other apps sharing the device." During a take we do require it.
- `ScreenCapture` (SCContentSharingPicker, SCStream) records picture only. No `capturesAudio`. The call's sound is not recorded today.
- The layout is `SceneLayout` (`Sources/Document/Scene.swift`): one `mode` (camera, overlay, background), a box, crop, fill, source index, zoom. Drawn by `SceneCompositor` for preview and export (one path).
- "The voice is always the take's own mic" (angles.md). ARI-502 changes that rule, and that page must say so.
- `LineUp` (Render) and `LineUpModel` (App) line a file up by sound, part by part.
- The app is ad-hoc signed (`scripts/bundle.sh`, SIGN_IDENTITY defaults to `-`). So a virtual "OpenCam camera" for Zoom (a CoreMediaIO camera extension) is not possible: system extensions need a Developer ID and a provisioning profile. Not needed either, since the camera can be shared.
- No analytics in the app. Do not add PostHog for this (open source app; ARI-503's analytics line is dropped from v1 unless Ariel asks).

## Order of work, one PR each, merged in order

1. **Cards and arrangements** (ARI-501).
2. **Record a call** (ARI-711) with the guest model and two voices from ARI-502 that it needs.
3. **Add a guest from a file** (rest of ARI-502: Add Guest, lining up, Line up panel).
4. **The guest link** (ARI-503), with the web client the cloud thread builds (see part 4).

Each PR: its own branch from the newest main in a new worktree, its own version bump, CHANGELOG, FEATURES, CAPABILITIES (Tested only when tested), FORMAT when a saved file changes, the feature page's How to and Decisions, help catalog plus `scripts/sync-help.sh`, README "What it does" for user-visible features. `swift test` and `swift run Recorder --selftest synthetic /tmp/x` pass before merge.

## Part 1: Cards and arrangements (ARI-501)

Build it as ARI-501 says (read the issue in Linear for the full done list and tests). Summary:

- Every source in the live window is a card: me (camera 1), camera 2, the screen, and (from part 2) each guest. Right-click a card: Hide, Remove, Full screen, Side by side, Stacked.
- Arrangements: Solo (any one card fills), Side by side (two equal), Stacked (two, top and bottom, the default for a vertical frame), Speaker (one big, the others small in a corner), Screen stage (screen in the middle, people in a row above). Screen over me and Me over screen stay exactly as they are.
- Each arrangement works for horizontal, vertical and the camera's own frame. Cards keep their shape and never get black bars. Where a card must be cropped to fit, crop from the middle and keep the face in.
- Keys 1 to 3 keep their meaning while recording. Arrangements get a submenu in the Picture menu.
- Editor: the Screen row becomes the Layout row. Click a stretch to change it, one Undo step each. Moved and copied parts keep their layout.
- Saved data: `SceneLayout` grows from one `mode` to an arrangement plus a list of cards (source, hidden). Make the card source an enum that already has a guest case (`me`, `camera2`, `screen(index)`, `guest(id)`), so parts 2 to 4 need no second format change for cards. Older takes read exactly as before. Bump the scene schema and update FORMAT.md.
- Tests: decode of last release's JSON, round trips, box math for every arrangement and frame shape (inside the frame, shape kept, no overlap except Speaker and the overlays, Hide removes the card), Layout row undo, golden frames rendered to files through `SceneCompositor`, an old take exporting identical frames, and `--selftest layouts /tmp/x`.

## Part 2: Record a call (ARI-711)

### What Ariel sees

1. He starts a Zoom, Meet or FaceTime call, with the same camera picked there and in OpenCam. Nothing else to set.
2. In Record he clicks Add screen and picks the call's window.
3. Because the window belongs to a call app, OpenCam also records that window's sound as his guest's voice, and switches once to Side by side (Stacked in a vertical frame): him on one card, the call on the other. One line says: "Recording the call's sound as your guest's voice. Use headphones so their voice stays off your mic."
4. He drags on the call card to crop it to the other person's tile (the crop that exists today).
5. He records. His camera keeps its full size even though the call app is using it.
6. In the editor the guest has their own voice track: their own volume and mute, and their words in the transcript under their name ("Guest" until renamed in the take menu or on the card).

### How

- **Hold the camera during a take.** Take `lockForConfiguration` on the camera at `start` (and Continue, Insert, Record over, which share the path), keep it through pauses, release it at `end`, cancel and failure, balanced on every path. Keep `PictureWatch` and `putPictureBack` as the fallback (lockForConfiguration is per process, so our own re-lock must still work; verify). Log in `CameraReport` when the device `isInUseByAnotherApplication` at the start of a take ("Shared with another app; holding its settings"). Unit test the lock life cycle with a fake device behind the existing `Interfaces.swift` protocols.
- **The call's sound.** In `ScreenCapture`, when sound is on: `SCStreamConfiguration.capturesAudio = true`, `excludesCurrentProcessAudio = true`, `sampleRate = 48_000`, `channelCount = 1` (or 2 and mix down). Add the `.audio` stream output. Write it as its own 48 kHz WAV per take on the take's timeline, using the same clock and pause handling as the screen frames and the mic (`time` closure; drop what arrives during a pause; fill a gap with silence so it never drifts). Never inside the screen movie, so `VoiceSound`, `LiveVoice` and transcription can treat it as a voice.
  - With a window filter, ScreenCaptureKit gives the sound of the app that owns the window. With a display filter, all sound except OpenCam's. Verify the window case on the Mac.
  - If SCStream audio proves unreliable for some app, the fallback is a Core Audio process tap (`CATapDescription`, macOS 14.2+) on the call app's process. Only if needed.
- **Call apps**, sound on by default: bundle ids `us.zoom.xos`, `com.apple.FaceTime`, `com.microsoft.teams2`, `com.microsoft.teams`, `com.tinyspeck.slackmacgap`, `com.hnc.Discord`, `net.whatsapp.WhatsApp`, `desktop.WhatsApp`, `com.cisco.webexmeetingsapp`, `Cisco-Systems.Spark`; and browsers (`com.google.Chrome`, `com.apple.Safari`, `company.thebrowser.Browser`, `com.microsoft.edgemac`, `com.brave.Browser`, `org.mozilla.firefox`) when the window title has Meet, Zoom, Teams, Webex, Whereby, Riverside or StreamYard in it. Any other window: off. The screen card's right-click has "Record Its Sound" to turn it on or off at any time, also while recording.
- **The guest model** (from ARI-502, the part this needs): the take keeps a list `guests`, each with an id, a name, where their picture comes from (for a call: the shared screen's files; for a file or a link: their own files with an offset per part), their voice files with offsets, and their voice settings (volume, mutes, Remove noise, Sound). A list, so more guests can come later. FORMAT.md and a version bump.
- **Two voices** (from ARI-502): the guest's voice is its own track in the preview, the export, the raw package (its own WAV) and the FCPXML (its own audio role). Mute writes silence on that person's track only. Volume, Remove noise and Sound work per person. `VoiceSound` caches and the `LiveVoice` tap work per voice. Takes with no guest export exactly as before (test it with a reference render).
- **Transcript:** each voice is transcribed on its own, and every word carries who said it. A cut removes that stretch for both people, as cuts always do.
- **Headphones:** while the call's sound is recorded and the default output is the Mac's built-in speakers, show the one line above (no sound, nothing red). With headphones or AirPods, nothing.
- **Tests:** a synthetic call: a made-up SCStream-like audio source with tone bursts at known times, written beside a synthetic take with pauses, checked to line up within one audio buffer and to have silence where it paused. Two-voice mix rendered to files: each track holds only its own tone, mute silences only one. Format round trip and an old take unchanged. All sound rendered to files only, never played.
- **By hand (Ariel):** a real Meet or Zoom call with headphones, 2 minutes, Side by side, export horizontal and vertical. Check his picture stayed at full size and both voices are there.

## Part 3: Add a guest from a file (rest of ARI-502)

As ARI-502 says: Add Guest in the take menu and the Picture right-click menu, next to Add Second Camera. Pick a video with sound and a name. Copied into the project, never changed. Lined up by sound part by part with `LineUp`; when the match is weak, the Line up panel opens with both waveforms, a nudge and a clap option. The guest is a card in every arrangement. Remove Guest puts the take back. This is the same lining up the link needs in part 4, so build it so part 4 can call it with "this file, against this call-quality copy".

## Part 4: The guest link (ARI-503), decisions taken

Ariel is asked on a decision card which call service to use. Recommended, and the default this brief is written for: **LiveKit** (LiveKit Cloud free tier, or a self-hosted LiveKit server). If he picks "Direct, no account", only the transport file in the web client changes; everything in Swift stays.

### Shape

- **No server of ours.** OpenCam keeps the LiveKit URL, API key and API secret (secret in the Keychain) in Settings, Guests. The app makes the access tokens itself: JWT, HS256, CryptoKit HMAC. Host token: identity `host`, its name, room join, publish, subscribe, publish data. Guest token: identity `guest-<random>`, room join, publish, subscribe, publish data, update own metadata (so the page can set the name they type). Both last 12 hours. One room per invite (`oc-<16 random hex>`), not per take: the guest stays through several takes.
- **The link:** `https://theopencam.github.io/opencam/guest/#v=1&u=<LiveKit wss URL>&t=<guest token>&h=<host's first name>`. Everything after `#` never reaches a server. The base URL is a setting with that default. Do not use or mention any custom domain.
- **The guest page** is static, in `Web/` of the repo, built with esbuild, deployed to GitHub Pages by a workflow on pushes to main (enable Pages with build type "workflow" via `gh api`). The cloud thread writes `Web/` and its tests; part 4's session adds it to the repo, wires the workflow and checks the deploy.
- **The host side runs the same web client, in host mode, inside a WKWebView in OpenCam.** One code base for the call (connect, publish, record commands, clock, uploads), tested headless in Chrome and WebKit in the cloud. The host page and its script are bundled in the app (`Resources/Call/`, copied by `scripts/bundle.sh` and `scripts/release.sh`), loaded from the bundle with `loadFileURL`, which is a secure context so `getUserMedia` works. Grant camera and mic in `WKUIDelegate.webView(_:requestMediaCapturePermissionFor:initiatedByFrame:type:decisionHandler:)` only for that file origin. If the bundle origin turns out not to be a secure context on macOS 14, fall back to `loadHTMLString(_:baseURL:)` with the GitHub Pages URL as base.
- **The guest's card in the Record room is that web view**, showing only the guest's video, full bleed (`object-fit: cover`). Their sound plays through it to the Mac's output (headphones). It is a card like any other in part 1's arrangements. WebKit is only used in `App` (UI).
- **The host's camera and mic in the call:** the web view opens them with getUserMedia, picking the devices whose labels match OpenCam's camera and mic, and asking for the same size and rate OpenCam uses, so the format never changes. The take's own recording is untouched: OpenCam still records them itself at full size. Part 2's camera hold protects it anyway.

### The bridge (JS to Swift, `window.webkit.messageHandlers.opencam.postMessage`)

The cloud thread fixes the exact JSON in `Web/src/protocol.ts`; the shape:

- `state`: `waiting | joined | live | reconnecting | left | ended`, with the guest's id and name.
- `clock`: the guest's clock offset and round trip, as they improve.
- `guestRecording`: a guest part started or ended (`rec`, part number, the guest's time of start and end, mime type, width, height, rate).
- `backup`: a piece of the call-quality copy (MP4 from MediaRecorder on the guest's tracks in WebKit), `rec`, part, seq, base64.
- `full`: a piece of the guest's full-quality file, `rec`, part, seq, last, base64.
- `upload`: progress, `received` and `expected` per part.
- `error`: a short message for a notice.

Swift to JS (`evaluateJavaScript`, one `opencam.command({...})` entry point): `connect` (URL, host token, camera and mic labels, size, rate), `record` (rec id, the host clock now), `pause`, `resume`, `stop`, `ack` (rec, part, seq written), `end` (leave the room).

### Files and lining up

- Swift writes every incoming piece as its own file first (`<take folder>/guests/<guest id>/full/<part>/<seq>.part`, atomic), then acks. When a part has all its pieces it joins them into `<base>.guest-<n>-full-<part>.mp4`, a new file. Nothing is ever overwritten. If AVFoundation reads Chrome's fragmented MP4 badly (duration 0), copy it once into a plain MP4 (passthrough) next to it and keep both.
- The call-quality copy goes to `<base>.guest-<n>-call-<part>.mp4` the same way, as it records, so a crash keeps all but the last piece.
- One guest file per recorded part: on Pause the guest's recorder stops that part, on Resume it starts the next. So lining up is part by part, like Add Second Camera.
- First guess from the clock (host and guest exchange pings over LiveKit data); then checked by sound against the call-quality copy with part 3's lining up, within one frame. Where the full file doesn't reach, the call-quality copy is used. The take says "Guest: full quality" or "Guest: call quality (2 of 3 parts)".

### Done means

As ARI-503, minus analytics. A guest on another network joins from the link in Chrome and Safari; a 20 minute take ends with their full-quality file lined up within one frame; closing their tab mid-call loses at most one piece and the call copy fills the gap; a drop and rejoin never stops or damages the take; with headphones neither track has the other voice.

## Rules for every session

- Work in a new git worktree from the newest main. Never touch another thread's branch.
- Never leave a window, test app or browser page open on the Mac. Screenshots offscreen. Close everything you open.
- Tests and builds never make sound. Anything that plays is muted; test sound is rendered to files.
- No em dashes in UI text, docs or messages.
- Commits and PRs never say "Generated with Claude Code". PR bodies start with the two attribution lines this thread gives you.
- Install only from main, one session at a time, with a backup zip of the installed app first. If OpenCam is open, put the new build where the app's updater finds it so Ariel gets "Restart now"; never quit the app for him.
- A real camera, mic or call test needs Ariel. Ask in the report, do not start one.
