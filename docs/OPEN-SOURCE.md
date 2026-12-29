# OpenCam and open source

Looked at on 28 Dec 2026. Each claim about another project comes from its own repository or docs. Stars, releases and licenses come from GitHub the same day.

## Where OpenCam stands

Of the projects looked at here, OpenCam is the only one found that puts all of this in one Mac app: cutting a flubbed line while you talk, editing the take, your face on your screen, and guests recorded on their own computers. The single parts are not ours alone: [Cap](https://github.com/CapSoftware/Cap) draws on the screen and edits by words, and VDO.Ninja, p2p.video, Creekside and Tributary record guests on their own computers, several of these on Windows and Linux too. Others are ahead on share links, automatic zooms, lossless guest audio, live streaming to platforms and a download that macOS opens without a warning, while our stream is new and our pen is still being built.

## Features against projects

"no" means it was not found in the project's readme, docs or source. That is not proof that it can't. "1.132" means it is being built now, and is not in the app yet.

The names across the top: [OpenCam](https://github.com/theopenstudio/opencam), [OBS](https://github.com/obsproject/obs-studio), [Cap](https://github.com/CapSoftware/Cap), [OpenScreen](https://github.com/getopenscreen/openscreen), [Recordly](https://github.com/webadderallorg/Recordly), [Screenity](https://github.com/alyssaxuu/screenity), [Takes](https://github.com/marvtub/takes-public), [VDO.Ninja](https://github.com/steveseguin/vdo.ninja), [p2p.video](https://github.com/omniharmonic/p2p.video), [Tributary](https://github.com/Realmullens/tributary), [Creekside](https://github.com/meetjames24/creekside), [Jitsi](https://github.com/jitsi/jitsi-meet) (with [Jibri](https://github.com/jitsi/jibri)), [BBB](https://github.com/bigbluebutton/bigbluebutton) (BigBlueButton), [Hopp](https://github.com/gethopp/hopp).

| Feature | OpenCam | OBS | Cap | OpenScreen | Recordly | Screenity | Takes | VDO.Ninja | p2p.video | Tributary | Creekside | Jitsi | BBB | Hopp |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| Records to your own computer | yes[^oc-rec] | yes[^obs-rec] | yes[^cap-studio] | yes[^os] | yes[^rl] | yes[^sc] | yes[^tk] | yes[^vdo-rec] | yes[^p2p] | yes[^tr] | partly[^cr] | partly[^ji-local] | no | no |
| Camera and screen as separate files | yes[^oc-rec] | partly[^obs-tracks] | yes[^cap-studio] | yes[^os] | yes[^rl] | no | yes[^tk] | partly[^vdo-rec] | yes[^p2p] | yes[^tr] | partly[^cr] | no | partly[^bbb-rec] | no |
| Guests join from a browser by link | yes[^oc-room] | no | no | no | no | no | no | yes[^vdo] | yes[^p2p] | yes[^tr] | yes[^cr] | yes[^ji] | yes[^bbb] | no |
| Each guest recorded on their own computer | yes[^oc-room] | no | no | no | no | no | no | yes[^vdo-rec] | yes[^p2p] | yes[^tr] | yes[^cr] | partly[^ji-local] | no | no |
| Your face over your screen | yes[^oc-present] | yes[^obs] | yes[^cap-cam] | yes[^os] | yes[^rl] | yes[^sc-pr] | partly[^tk] | no | no | no | no | no | no | partly[^hp-cam] |
| Change the view after recording | yes[^oc-layout] | no | yes[^cap-studio] | yes[^os] | partly[^rl] | no | partly[^tk] | no | no | no | partly[^cr] | no | no | no |
| Pen on the screen while recording or sharing | 1.132 | no | yes[^cap-070] | no | no | yes[^sc] | no | no | no | no | no | no | partly[^bbb] | yes[^hp-draw] |
| Script beside the camera | yes[^oc-prompt] | no | yes[^cap-prompt] | no | no | yes[^sc-pr] | yes[^tk] | partly[^vdo-prompt] | yes[^p2p] | yes[^tr] | no | no | no | no |
| Mark a flub while recording, and it is cut | yes[^oc-marks] | no | partly[^cap-063] | no | no | no | partly[^tk] | no | no | no | partly[^cr] | no | no | no |
| Edit by deleting words | yes[^oc-words] | no | yes[^cap-063] | yes[^os] | no | no | partly[^tk] | no | no | yes[^tr] | no | no | no | no |
| Hide chosen apps from the capture | yes[^oc-hide] | no | yes[^cap-hide] | no | no | partly[^sc] | no | no | no | no | no | no | no | yes[^hp-veil] |
| Automatic zooms on your clicks | no | no | yes[^cap-studio] | yes[^os] | yes[^rl] | partly[^sc] | partly[^tk-zoom] | no | no | no | no | no | no | no |
| Share link to a finished video | no | no | yes[^cap] | no | yes[^rl] | partly[^sc] | no | no | no | no | no | no | yes[^bbb-rec] | no |
| Live stream to YouTube and others | no | yes[^obs] | no | no | no | no | no | partly[^vdo-ways] | partly[^p2p-live] | yes[^tr] | no | yes[^jibri] | no | no |
| Host app runs beyond the Mac | no | yes[^obs-plugins] | yes[^cap] | yes[^os] | yes[^rl] | yes[^sc] | no | yes[^vdo] | no | yes[^tr] | yes[^cr] | yes[^ji] | yes[^bbb] | partly[^hp] |

## The projects, their license and whether they are alive

Read the license before reading code. **AGPL, GPL and LGPL code can't be copied into OpenCam, which is MIT.** Ideas are fine. Code from an MIT or Apache-2.0 project would need its notice kept.

| Project | License | Last release, or last push |
|---|---|---|
| OBS Studio | GPL-2.0-or-later | 33.0.3, 22 Nov 2026 |
| Cap | AGPL-3.0, except the `cap-camera*` and `scap-*` crates (MIT) | 0.7.1, 13 Dec 2026 |
| OpenScreen ([getopenscreen](https://github.com/getopenscreen/openscreen)) | MIT | 2.5.0, 11 Dec 2026. The [original](https://github.com/siddharthvaddem/openscreen) is archived |
| Recordly | AGPL-3.0 | 2.0.0, 12 Dec 2026 |
| Screenity | GPL-3.0 | 4.8.4, 24 Dec 2026 |
| [Kap](https://github.com/wulkano/Kap) | MIT | 3.6.0, 27 Oct 2022. No push since Nov 2024 |
| Takes | MIT | 2026.12.24 |
| VDO.Ninja | AGPL-3.0 | 30.2, 12 May 2026. Pushed Dec 2026 |
| p2p.video | AGPL-3.0 | 1.0.0, 27 Oct 2026. New, no stars yet |
| Tributary | MIT | No release. Pushed Jul 2026 |
| Creekside | MIT | No release. Pushed Dec 2026 |
| [Multitake](https://github.com/farshadfazaeli/multitake) | AGPL-3.0 (its recorder package: MIT) | No release, early alpha. Pushed Dec 2026 |
| [Vessel](https://github.com/megistusXYZ/Remote-Record-Studio) | AGPL-3.0-or-later | No release. Pushed Dec 2026 |
| Jitsi Meet, Jibri | Apache-2.0 | Jitsi stable 11653, 21 Dec 2026. Jibri has no releases, pushed Dec 2026 |
| [LiveKit Meet](https://github.com/livekit-examples/meet), [Egress](https://github.com/livekit/egress) | Apache-2.0 | Meet has no releases, pushed Dec 2026. Egress 1.16.0, 23 Dec 2026 |
| BigBlueButton | LGPL-3.0 | 4.0.8, 14 Dec 2026 |
| Hopp | AGPL-3.0 | 0.1.34, 20 Dec 2026 |
| [DrawPen](https://github.com/DmytroVasin/DrawPen) | MIT | 0.0.65, 11 Dec 2026 |
| [gromit-mpx](https://github.com/bk138/gromit-mpx) | GPL-2.0 | 1.9.0, 18 Mar 2026 |
| [Reelbird](https://github.com/btahir/reelbird) | MIT | 0.4.2, 16 Dec 2026 |
| [Relay](https://github.com/saassteve/relay-studio) | MIT | 0.7.2, 18 Nov 2026 |
| [Reframed](https://github.com/jkuri/Reframed) | MIT | 0.14.7, 16 Apr 2026 |
| [Clipy](https://github.com/clipy-recorder/clipy) | Apache-2.0 | 1.1.121, 25 Dec 2026 |
| [Kdenlive](https://github.com/KDE/kdenlive), [Shotcut](https://github.com/mltframework/shotcut) | GPL-3.0 | General editors, both active in Dec 2026. Not compared |
| [audapolis](https://github.com/bugbakery/audapolis) | AGPL-3.0 | 0.3.1, 26 Nov 2025 |
| [CutScript](https://github.com/DataAnts-AI/CutScript) | MIT | No release. Pushed Mar 2026 |

## What each does better, and is worth learning from

- **OBS:** streams to any platform, runs on three systems, records up to 6 audio tracks, and has years of work behind odd hardware.
- **Cap:** a link the moment you stop, comments on it, automatic zooms, cursor smoothing, masks and text tracks. Its pen draws into the recording while the tools never show.
- **OpenScreen:** zooms that follow the cursor, speed changes per part, a command line, the same editor on three systems, and a notarized build.
- **Recordly:** cursor effects, and a scan on your own machine that finds email addresses, phone numbers and faces to mask.
- **Screenity:** nothing to install but a browser extension. Draw, add arrows and text, and blur part of a page.
- **Takes:** the closest to our talking-head side. Its teleprompter follows your voice too, and it carries on to the posts: a preview per platform and scheduling. It has an iPhone app and a notarized download.
- **VDO.Ninja:** the longest list of ways to bring someone in: phones, OBS, self-hosting, lossless audio recording, recordings in split parts.
- **p2p.video:** needs no LiveKit account, the host Mac is the server. A phone as a second camera by QR, a link where a guest records alone, and a written list of what was tried on real devices and what was not.
- **Tributary:** guests' audio as 48 kHz WAV, speaker names from the separate tracks, and a test that kills the tab in the middle of a recording.
- **Creekside:** up to 4K and WAV per person, uploads straight to the host's own storage, and a page where a guest gets back a recording after a crash.
- **Jitsi and BigBlueButton:** large calls, phone apps, polls, breakout rooms, whiteboards. Built for meetings, not for video you post.
- **Hopp:** a pointer and control of the other person's computer, very low delay, drawings that fade by themselves.
- **DrawPen and gromit-mpx:** pens that do one thing well: fading ink, a laser pointer, shapes, keys for everything.

Kap still records a part of the screen simply, but has had no release since 2022.

## Worth adding, at most eight

1. **Lossless guest audio, and a higher picture choice.** A guest's voice is the weakest file we save: today their browser records compressed mono audio and asks for 1080p. Shown by Tributary, Creekside and p2p.video.
2. **A signed and notarized download.** "Open Anyway" in System Settings loses people before they see the app. Shown by OpenScreen, Takes, Reelbird and Relay.
3. **Automatic zooms from the clicks we already save.** Presenter takes keep where the pointer was and what was clicked, so most of the data is there. Shown by Cap, OpenScreen and Recordly.
4. **A share link into your own storage.** Sending the video is the step after recording it, and it is what people use Loom for. Shown by Cap and Reelbird.
5. **Fading ink and a laser pointer for the pen.** Most pointing on a screen should leave nothing behind. Shown by Hopp and DrawPen.
6. **Find private things on the screen and offer to mask them.** Hiding apps does not cover an email address on a web page. Shown by Recordly and Reelbird.
7. **A guest's pointer on your screen.** Already planned as two mice on one screen; it turns watching into working together. Shown by Hopp.
8. **Stream out to YouTube and others.** Our "Stream" today reaches only the people you let in. Shown by OBS, Tributary and Jitsi.

[^oc-rec]: [Record with your camera](features/recording/basics.md), [what is saved](FORMAT.md)
[^oc-room]: [The Studio](features/recording/podcast.md), [guest calls](CALLS.md). Needs a free LiveKit account and a guest page of your own.
[^oc-present]: [Present](features/recording/present.md)
[^oc-layout]: [Screen sharing](features/recording/screen-sharing.md)
[^oc-prompt]: [Teleprompter](features/recording/teleprompter.md)
[^oc-marks]: [Marks](features/recording/marks.md)
[^oc-words]: [Transcript](features/editing/transcript.md)
[^oc-hide]: [Hide from screen](features/recording/hide-from-screen.md)
[^obs-rec]: [OBS, recording guide](https://obsproject.com/kb/advanced-recording-guide-and-multi-track-audio)
[^obs-tracks]: Several audio tracks in one file ([OBS guide](https://obsproject.com/kb/advanced-recording-guide-and-multi-track-audio)). A file per source needs a plugin, [Source Record](https://obsproject.com/forum/resources/source-record.1285/).
[^obs]: [OBS readme](https://github.com/obsproject/obs-studio): capturing, compositing, recording and streaming.
[^obs-plugins]: [OBS capture plugins for macOS, Windows and Linux](https://github.com/obsproject/obs-studio/tree/master/plugins)
[^cap]: [Cap readme](https://github.com/CapSoftware/Cap#readme)
[^cap-studio]: [Cap Studio Mode](https://github.com/CapSoftware/Cap/blob/main/apps/web/content/docs/recording/studio-mode.mdx)
[^cap-cam]: [Cap camera](https://github.com/CapSoftware/Cap/blob/main/apps/web/content/docs/recording/camera-and-mic.mdx)
[^cap-070]: [Cap 0.7.0](https://github.com/CapSoftware/Cap/releases/tag/cap-v0.7.0): draw on screen, on macOS and Linux X11.
[^cap-063]: [Cap 0.6.3](https://github.com/CapSoftware/Cap/releases/tag/cap-v0.6.3): edit by transcript, and marks while you record. The marks don't cut by themselves.
[^cap-prompt]: [Cap's teleprompter window, in its source](https://github.com/CapSoftware/Cap/blob/main/apps/desktop-gpui/src/teleprompter_window.rs)
[^cap-hide]: [Cap's excluded windows, in its source](https://github.com/CapSoftware/Cap/blob/main/apps/desktop-gpui/src/recording.rs)
[^os]: [OpenScreen readme](https://github.com/getopenscreen/openscreen#readme)
[^rl]: [Recordly readme](https://github.com/webadderallorg/Recordly#readme)
[^sc]: [Screenity readme](https://github.com/alyssaxuu/screenity#readme). The camera is burned into the video, zooms and click highlights are not planned for you, the blur is for web pages, and the link is through Google Drive.
[^sc-pr]: [Screenity's teleprompter and camera, in its source](https://github.com/alyssaxuu/screenity/tree/master/src/pages/Content/teleprompter)
[^tk]: [Takes readme](https://github.com/marvtub/takes-public#readme). Edits are done by asking an agent, and you star the good take.
[^tk-zoom]: [Takes' screen zoom effect](https://github.com/marvtub/takes-public/tree/main/effects/screen-zoom)
[^vdo]: [VDO.Ninja readme](https://github.com/steveseguin/vdo.ninja#readme)
[^vdo-rec]: [VDO.Ninja, `&record`](https://docs.vdo.ninja/advanced-settings/recording-parameters/and-record): a guest's recording lands in their own download folder.
[^vdo-ways]: [VDO.Ninja, ways to record](https://docs.vdo.ninja/guides/options-to-record-streams): sends out through WHIP or OBS.
[^vdo-prompt]: [VDO.Ninja's teleprompter page](https://github.com/steveseguin/vdo.ninja/blob/develop/teleprompter.html)
[^p2p]: [p2p.video readme](https://github.com/omniharmonic/p2p.video#readme)
[^p2p-live]: [p2p.video parity list](https://github.com/omniharmonic/p2p.video/blob/main/docs/PARITY.md): tested only against local servers, not yet a real YouTube stream.
[^tr]: [Tributary readme](https://github.com/Realmullens/tributary#readme)
[^cr]: [Creekside readme](https://github.com/meetjames24/creekside#readme). Records on each device, then uploads to your own storage. Its `M` markers don't cut.
[^ji]: [Jitsi Meet readme](https://github.com/jitsi/jitsi-meet#readme)
[^ji-local]: [Jitsi local recording, in its source](https://github.com/jitsi/jitsi-meet/blob/master/react/features/recording/components/Recording/LocalRecordingManager.web.ts): the meeting's mix, or only yourself if you start it.
[^jibri]: [Jibri readme](https://github.com/jitsi/jibri#readme)
[^bbb]: [BigBlueButton readme](https://github.com/bigbluebutton/bigbluebutton#readme). Annotations are on slides and a whiteboard.
[^bbb-rec]: [BigBlueButton recording](https://docs.bigbluebutton.org/development/recording): the server keeps webcams and the shared screen apart and publishes a playback.
[^hp]: [Hopp readme](https://github.com/gethopp/hopp#readme): macOS, Windows in alpha.
[^hp-cam]: [Hopp camera](https://github.com/gethopp/hopp/blob/main/docs/src/content/docs/features/camera.mdx): a camera window during a call, not a recording.
[^hp-draw]: [Hopp drawing](https://github.com/gethopp/hopp/blob/main/docs/src/content/docs/features/drawing.mdx)
[^hp-veil]: [Hopp App Veil](https://github.com/gethopp/hopp/blob/main/docs/src/content/docs/features/app-veil.mdx)
