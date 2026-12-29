# Keys and passwords

A screen recording is read on this Mac, and the keys and passwords in it are covered before anything is shared. It goes with [Blur](blur.md), [Quick screen recording](../recording/quick-screen.md) and [Export](../saving/export.md).

## Rules

- After a recording with a screen in it, OpenCam reads the text in the screen's picture, on this Mac only. A take that was not looked at is looked at when it is opened. Never while something is being recorded.
- It looks for API keys and tokens, private keys, passwords inside web addresses, sign-in and recovery codes, card numbers, and what stands next to words like "password" or "secret".
- What it is sure of is covered by itself for as long as it shows, also while the page scrolls. **Show it** takes a cover off.
- What only looks like a password is listed with **Cover** and **Leave it**.
- A cover is one solid color. Blurred text can sometimes be worked out.
- Covers are in what is exported, dragged or copied, and in the pictures OpenCam shows of the take. The recording never changes: the raw package and the separate tracks show everything. The package's README and the Separate Tracks list say so.
- No video and no picture of a quick screen recording is made before it was looked at. An export waits for the look, says how far it is, can go on without it, and asks about what is left.
- Undo never uncovers a key. A choice stays, also after **Check again**.
- What a key says is never saved or logged: only what kind it is, when and where it shows, and what was chosen.
- When a screen could not be checked, it says so. It never says nothing was found when nothing was looked at.
- It can miss things, an ordinary password in plain text most of all. The app says so, and to look before posting.

## How to

1. Record your screen as always, then stop. The quick recording card says how many are covered.
2. Open the take and click **Items**, then **Masking**.
3. For each thing it asks about, click **Cover** or **Leave it**.
4. To take a cover off, click **Show it**. To make one bigger or smaller, click its line and drag **Size**.
5. **Check again** reads the whole recording again.
6. To stop it looking, turn off **Cover keys and passwords** in Settings, General. Covers already made stay.

## Decisions

| Date | What was wrong or missing | What changed |
|---|---|---|
| 2026-12-28 | A key on the screen showed in the video unless somebody saw it and drew a mask over it. | The screen is read on this Mac, what it is sure of is covered and the rest is asked about (ARI-1288). |
| 2026-12-28 | Only listing them would leave a key out after one forgotten click. | The sure ones are covered by themselves. A cover too many takes one click to undo. |
| 2026-12-28 | A cover on the finished frame would be wrong after a new layout, zoom or cut. | It is kept on the screen file's own picture, in that file's time, and drawn before anything else. |

## Not yet

- Covering live, on a call, a stream or while presenting.
- Passwords said out loud.
- Dragging a cover by hand: choose **Show it**, then draw a [mask](blur.md).
- While the screen zooms with an animation, a cover can be off for a moment.
- Tried on made-up recordings only. Nobody has tried it on a real one yet.

## Code

`FoundKeys.swift` in `Document` is what is kept. `KeyScan.swift` in `Render` reads a screen file and follows what it found, `KeyRules.swift` says what is a key, and `KeyCovers.swift` draws the covers. `KeyFinder.swift` and `KeysSection.swift` in the app's `Editor`, and `KeyExport.swift` in `Library`, run the looks, list what was found and ask before an export. The saved form is in [the format page](../../FORMAT.md). Tests: `KeyRulesTests`, `KeyScanTests`, `KeyCoversTests`, `KeyFinderTests` and `KeysEndToEndTests`.
