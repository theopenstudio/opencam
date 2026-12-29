# Finding keys and passwords in a screen recording (ARI-1288)

Approved by the owner on 28 Dec 2026: "cover the sure ones, ask about the rest".

## What it does

1. A recording that has a screen in it is stopped. OpenCam reads the text in the screen's picture, on this Mac only.
2. It looks for API keys, tokens, sign-in and recovery codes, card numbers, and what stands next to words like "password".
3. What it is sure of is covered by itself for as long as it shows, also while the page scrolls. **Show it** takes the cover off.
4. What only looks like a password is listed with **Cover** and **Leave it**.
5. The recording never changes. What is exported, dragged or copied has the covers. Raw files and separate tracks don't, and those screens say so.

## Approaches

| | What happens | Why, or why not |
|---|---|---|
| Cover the sure ones, ask about the rest | As above | Picked. A key that is forgotten is worse than a cover too many, and one click undoes it |
| Only list them | Nothing is covered until clicked | One forgotten click and the key is out |
| Only when asked | A button looks for them | Nobody presses it on the day it matters |

## Where a cover lives

On the screen's own picture, not on the finished frame. A cover is kept by the screen file it is in, in that file's own time, as fractions of that file's picture. It is drawn on the screen before the layout is, so it is right in every layout, zoom, move, added part and cut, now and later.

It is kept in the take's edit, beside `finds` and `turns` and apart from the timeline: Undo never uncovers a key. A choice (Cover, Leave it, Show it) stays, also after Check again.

The secret itself is never saved or logged. Kept are only: what kind it is, when, where, and what was chosen. The list shows a small picture cut live from the recording.

A cover is one solid color. Blurred or pixelated text can sometimes be worked out.

## Finding

- Look when the picture changed, at most about twice a second, and also at what was still right before it goes away.
- Text recognition swaps letters in small text (l and 1, O and 0). So a key is known by its shape and the word beside it, never by exact letters.
- Between two looks, each found thing is followed picture by picture, forwards and backwards, so it is covered while it scrolls or its window is dragged.
- A little before and after what was seen is covered too. When it is not sure where it was between two looks, it covers both places.

## When

By itself in the background after a recording with a screen, and when a take with a screen that was not looked at is opened. Never while something is recorded. An export waits for it, says how far it is, and can go on without it. It can be turned off in Settings.

## Said plainly

"Found on this Mac. An ordinary password in plain text can be missed, so look before you post."

## Not in this version

Covering live on a call. Passwords said out loud. Dragging a cover by hand: Show it, and draw a mask.

## Done when

On a made-up screen recording with planted keys, codes and passwords, each known shape is covered for the whole time it shows, and nothing of it can be read in the export. What was found is listed and can be removed or changed. Nothing of the screen leaves the Mac.
