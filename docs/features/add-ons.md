# Add-ons

Parts of OpenCam you download only if you want them.

## Rules

- Settings, Add-ons lists each one with what it does, its size, its license (a link), who made it, and Add or Remove. There are two: Transcripts (Bark) and Clear voice (DeepFilterNet's program).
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
- Keep it small: no outside code is loaded into OpenCam, and this is not a store or a package manager.

## How to

1. Open Settings, Add-ons.
2. Click Add. The bar shows how far it is, and Cancel stops it.
3. To free up space, click Remove. You can add it again whenever you want.

Settings: Settings, Add-ons. The [Sound](editing/sound.md) and [Transcript](editing/transcript.md) settings link here, and this page links back to them.

## Decisions

| Date | What was wrong or missing | What changed |
|---|---|---|
| 2026-12-24 | Clear voice made the app 27 MB bigger for everyone, and the speech model downloaded itself. Ariel wants parts like LiveKit's server to be modules people can download to add more. | One list of add-ons and a page in Settings. Clear voice left the app, and Transcripts asks first. The list has room for one that only needs a key and one that runs a server, and neither is built. |
| 2026-12-24 | The build signs every program inside the app again, so the Clear voice inside an installed app doesn't have the checksum it was released with. | The list also has a checksum of the program without its signature. It is used only for a copy that comes from an older app, never for a download. |
| 2026-12-24 | Bark was got from whatever was newest. | It is a fixed version, and each file is checked. |

## Code

`AddOn` in `Sources/Document` is the list. `AddOns` adds, removes, checks and carries over, and `AddOnDownload` downloads. `Bark.fetch` gets the speech model through FluidAudio. `AddOnStore` is what the window sees, and `AddOnViews` has the page, the offer and the message. The questions before an export and a first transcript are in `TakeActions.swift`. Tests: `AddOnTests`, against a small server on this Mac.
