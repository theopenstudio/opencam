# Two mice on one screen: scope (ARI-1281)

**To talk about. Nothing here is approved or built.** Asked by the owner on 2026-12-28: work together on the screen while it is shared and recorded, with two separate mice, and the other person can see it.

It builds on Stream (ARI-1278), which has to be in first: guests already see the monitor you are on, live.

## What people would see

- You stream your screen. A guest moves their mouse over it on their page, and a second pointer moves on your real screen, with their name and a color of their own.
- You see both mice. So does every guest, and so does the video.
- Your own mouse works exactly as before.

## Three steps, each useful alone

| Step | What the guest can do | What it needs |
|---|---|---|
| 1. Point | Move a pointer over your screen. A click shows a ring | Nothing new from macOS. It works over any app, as it touches none |
| 2. Draw | Hold and draw a line or a circle, which fades | The same |
| 3. Control | Really click, scroll and maybe type on your Mac | macOS's Accessibility switch, a mode you hand over, and a test first |

**Recommended:** build 1, use it in a real recording, then decide on 3. Step 1 is most of what a viewer sees, and step 3 needs all of it anyway.

## Step 1, how it could work

- **The guest's page** knows where the mouse is on the shared picture. It sends that as a fraction of the picture, not pixels, with bars and zoom taken out, up to 30 times a second. A lost one doesn't matter, the next is on its way.
- **Which monitor.** Each place says which shared picture it was on. Your screen can go to another monitor a moment before the guest sees it, and a place on the old one is dropped, never drawn on the wrong monitor. Only your mouse decides which monitor shows.
- **On your Mac** a see-through window draws the pointer. Clicks go through it, and it never takes the front.
- **The other guests** get the same places from OpenCam, each with its name and color. Nobody waits for their own pointer: their page draws it at once.
- **In the video.** OpenCam's windows are left out of the recorded monitor. So the guest's pointer is saved as data beside the take, as yours is, and drawn in the preview and the export. That means it can be hidden, made bigger or restyled later, and the monitor's own file stays clean.
- **Your pointer** stays in the monitor's video, as now.
- **Who can.** Only guests you let in. Pointers on or off for everybody, and off for one guest.
- **On a phone** a finger zooms and moves the picture already, so pointing needs a gesture of its own, such as hold and drag.

The guest page changes, so it has to be put online again. A guest on an older page simply has no pointer.

## Step 3, the hard part

macOS has one real mouse. There are two ways to let a guest click:

| | Take turns | Truly two mice |
|---|---|---|
| How | OpenCam moves the real mouse to the guest's place, clicks, and puts it back | The click goes straight to the app, and the real mouse stays put |
| Good | Works in nearly every app | You both work at once |
| Bad | Your mouse jumps if you use it at that moment | Apple doesn't document all of it. A window that isn't in front can ignore the first click. Dragging and some apps are weak |

Even with two mice there is one keyboard focus: two people can't dependably type in two apps at once. So typing would stay with one person at a time.

A throwaway test comes before any promise: click, scroll and drag in five everyday apps while you use your own mouse, and count what fails.

**Safety.** Whoever has the link can ask to come in, so letting someone in must never let them click.

- Control is off, and is handed to one guest, for that visit only.
- It shows the whole time who has it, on your screen and theirs.
- One key takes it back at once. So does the end of the take or the call, or a dropped connection.
- Best kept to one app, not the whole Mac. No typing unless you allow that too.

## Approaches

1. **Point first, control later.** Recommended. Soon useful and no risk to the Mac.
2. **Control from the start.** Closer to "work on it together", but it waits for the test, the safety rules and a macOS permission.
3. **Work together inside a page or whiteboard of ours.** Dropped: it only works for what is on that page, not for your real screen.

## Known limits

- The guest sees your screen a moment late, so on something that moves they point at where it was.
- Guest pointers are for a whole monitor in a stream. A shared window, the Studio and quick screen recording are not in the first version.

## Others who do it

Tuple, Pop, CoScreen, Drovio and Hopp give each person a cursor on a shared screen. They are made for working together, not for making a video of it. Hopp is open source under AGPL-3.0: its code can't be copied into OpenCam, which is MIT.

## Still open

- Who is the other person in these recordings, and is pointing enough or do they have to click?
