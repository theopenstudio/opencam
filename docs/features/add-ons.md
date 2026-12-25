# Add-ons

Parts of OpenCam you add only if you want them.

## Rules

- Settings, Add-ons lists each one with what it does, its size, its license (a link), who made it, and Add or Remove. There are three: Transcripts (Bark), Clear voice (DeepFilterNet's program) and Guest calls, which is in the app already and only turned on.
- Nothing is downloaded without a click, and the size shows before it. That goes for the first transcript, the Sound tab, an export and the words of a reel too.
- One list says everything about them: `AddOn.all`. The page, every button that offers one, the downloader and the update read that list, so a size or a version is written once.
- Each file has a fixed address, version, size and SHA-256. A file that isn't exactly that one is thrown away, and a message says so.
- A download goes to a folder of its own, is checked there, a program is started once to see that macOS runs it, and then the folder is moved into place in one step. Cancel, no internet, a full disk and quitting leave nothing behind. What a crash leaves is removed the next time OpenCam opens.
- OpenCam never takes a security mark off a file. If macOS doesn't let a program run, the add-on is not added, and OpenCam says so.
- An add-on works as soon as it is there, also in a take that is open. No restart.
- Remove takes only the add-on's own folder. It never touches a recording, a transcript or a take's settings. It is refused while the add-on is working.
- A take that asks for an add-on that isn't there opens, plays and keeps asking for it. The control stays where it is, and offers Add under it. A voice that was made before goes on playing and exporting.
- An export never leaves Clear voice out quietly. It asks first: add it, and the export goes on by itself, or export without it. Saving several takes asks once and names them. The raw package has the voice as recorded, so it doesn't ask.
- Apple's own speech model needs no add-on. A copy of Bark from before add-ons counts as added.
- Clear voice came inside the app until 1.99.30. Its program is kept when the app is replaced: by `scripts/bundle.sh`, by the update inside OpenCam, and, when the older version did the switching, from the copy in `Update/Old` the first time the new one opens. When OpenCam is replaced by hand, from the zip, there is nothing left to take it from. Then someone who used Clear voice sees one message with an Add button, until they add it or close it.
- The first time OpenCam opens on a Mac that never had it, one page shows the same list, all off, with an Add for each and Skip. It comes after the question about the studio folder and once macOS has asked about the camera and the mic, before the short tour, and shows once. After an Add, Skip says Done, and a download goes on after the page is closed.
- "Never had it" means none of these is there: OpenCam's settings file, its folder in Application Support, its logs, `~/Recordings/Recorder`, `~/.footage` or `~/OpenCam`. Only whether each is there is looked at. One is enough to count as used. It is decided once, before OpenCam writes anything, and kept.
- Guest calls go by the same answer: off where OpenCam was new, on for everyone else, whether or not they filled in the call settings. Its row says No download, that a call uses your own LiveKit account, and links to the call settings and the setup guide.
- Turning guest calls off is only a switch. The call settings, the keys, the rooms and what was recorded stay, and a take with a guest opens and exports as before. It is refused while a call is on or still gets a guest's recording. While they are off, the Studio records you alone, nothing asks for the key or the call server, and Copy Link offers to turn them on. Links don't end by it, and the question before turning off says so: a link still opens its waiting page, where the guest sees and hears nothing.
- Keep it small: no outside code is loaded into OpenCam, and this is not a store or a package manager.

## How to

1. Open Settings, Add-ons.
2. Click Add. The bar shows how far it is, and Cancel stops it.
3. To free up space, click Remove. You can add it again whenever you want. Guest calls has Turn off instead.

Settings: Settings, Add-ons. The [Sound](editing/sound.md), [Transcript](editing/transcript.md) and [Calls](../CALLS.md) settings link here, and this page links back to them.

## Decisions

| Date | What was wrong or missing | What changed |
|---|---|---|
| 2026-12-24 | Someone new to OpenCam had to find the add-ons in Settings, and saw guest calls they may never use. | One page the first time OpenCam opens, with the list from Settings, and guest calls as an add-on without a download. |
| 2026-12-24 | Going by the call settings would turn guest calls off for someone who uses OpenCam but hasn't entered their key yet. | They are off only where OpenCam was never used, by the same answer as the page, decided once. |
| 2026-12-24 | Clear voice made the app 27 MB bigger for everyone, and the speech model downloaded itself. Ariel wants parts like LiveKit's server to be modules people can download to add more. | One list of add-ons and a page in Settings. Clear voice left the app, and Transcripts asks first. The list has room for one that only needs a key and one that runs a server, and neither is built. |
| 2026-12-24 | The build signs every program inside the app again, so the Clear voice inside an installed app doesn't have the checksum it was released with. | The list also has a checksum of the program without its signature. It is used only for a copy that comes from an older app, never for a download. |
| 2026-12-24 | Bark was got from whatever was newest. | It is a fixed version, and each file is checked. |

## Code

`AddOn` in `Sources/Document` is the list. `AddOns` adds, removes, checks and carries over, and `AddOnDownload` downloads. `Bark.fetch` gets the speech model through FluidAudio. `AddOnStore` is what the window sees, and `AddOnViews` has the list, the page in Settings, the first-open page, the offer and the message. `FirstOpen` decides whether OpenCam was used here before, called from `main.swift`. `CallModel.isAdded` is where a call asks whether guest calls are on. The questions before an export and a first transcript are in `TakeActions.swift`. Tests: `AddOnTests`, against a small server on this Mac, `FirstOpenTests`, `CallRoomTests` and `GuestTests`.
