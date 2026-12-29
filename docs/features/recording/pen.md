# The pen

Draw on the monitor while you present, to point at what you are talking about. The lines are in the video, and the people with you see them as you draw. It is part of [Present](present.md) and of [Stream](stream.md).

## Rules

- **On or off is plain.** The pen on the pill is filled while it is on, and the strip with its colors is open. `Control+Option+D` turns it on and off from any app, and so does Draw on the Screen in the menu bar's menu.
- **On, a drag draws. Off, a click goes to the app.** With the pen on, the recorded monitors take the mouse. With it off, every click goes through to what is under it. Drawing never takes the front from the app you are in.
- **What you drew stays** until Clear, or until presenting ends. Turning the pen off, taking a monitor out and putting it back, or one that is unplugged and switched on again, doesn't lose a line.
- Four colors: red, yellow, green and blue, each line with a thin dark edge, so it reads on a light page and on a dark one. Two widths, thin and thick. The last color and width are remembered.
- With Shift held, the line is straight, from where you started.
- **Undo** takes the last line away, also with `Command+Z`. **Clear** takes all of them.
- **Esc** turns the pen off. While the pen is on, Esc and `Command+Z` are the pen's and no other app gets them. Off, every app has them again.
- The strip opens right at the pill, on the far side from your face, and never over the pill's own buttons. It goes along when you drag your face or the pill, and what opens from the pill opens past it.
- **The pen's window is the one window of OpenCam that is in the picture.** The pill, the strip, your face as you see it and everything else of OpenCam stay out, and so does what is on the [Hide from Screen](hide-from-screen.md) list.
- One clear window over each recorded monitor. It is above other apps and the Dock, under your face and the pill, on every desktop and over apps that fill the display.
- The menu bar is above the pen, so you can't draw on it, and Draw on the Screen in it works while the pen is on.
- With the keys turned off in Settings, General, `Control+Option+D` is off too: use the pill or the menu. Esc and `Command+Z` still work while the pen is on. The pen's key can be changed there.
- The lines are only in the screen's video. They are not saved apart from it, so they can't be taken out later.
- Nothing is drawn again while nothing changes, and nothing moves by itself, also with Reduce Motion.

Not in it: the pen in a quick screen recording or with a shared window, more colors, shapes, text, and lines that fade by themselves.

## How to

1. While you present, click the pen on the pill by your face, or press `Control+Option+D`.
2. Drag to draw. Hold Shift for a straight line.
3. Pick a color and a width in the strip by the pill.
4. Press `Command+Z` or the arrow to take the last line away, or the eraser to take all of them.
5. Press `Esc`, or click the pen again, to use your apps again. What you drew stays.

## Not checked yet

The pen is tested with made-up monitors, and the pictures were drawn in memory. A real recording on one Mac, with every window under the desktop picture, showed that the pen's line is in the file and the pill and other windows of OpenCam are not, that a pen window added during a recording comes into it, and that macOS gives a click to the pen's window only while the pen is on. On a real Mac, still to try: drawing with a real mouse and a trackpad, how the line follows the hand, the pointer turning into a dot, over an app that fills the display, on a second monitor, the pen's keys in other apps, and drawing while people are in a stream.

## Decisions

| Date | What was wrong or missing | What changed |
|---|---|---|
| 2026-12-28 | To point at something you could only move the mouse over it. | A pen: a clear window over each recorded monitor, left in the picture while the rest of OpenCam stays out (ARI-1290). |
| 2026-12-28 | Should the lines be a layer that can be taken off later? | No. They are in the screen's video, which is what you and your guests saw. Nothing new is saved. |
| 2026-12-28 | Should the lines fade by themselves? | No. They stay until Clear, so nothing goes while you still talk about it. |
| 2026-12-28 | A pen that covers the menu bar would cover the menu that turns it off. | It stays under the menu bar. |

## Code

`Sources/App/Present`: `PenModel` has on and off, the lines, the keys, the windows and the strip, `PenCanvas` the clear window over a monitor, `PenInk` the colors, the widths, the look of a line and the pointer, and `PenStrip` the strip. `PillPlaces.strip` says where the strip goes. The exception that keeps the pen's window in the picture is in `HideList.plan` and `HideWatch`, in `Sources/Capture`. The pointer is a dot by a call of macOS that is not public (`PenPointer.allow`): if it is ever gone, the pointer stays an arrow. Tests: `PenTests`, and `PenCaptureTests`, which makes the real recording when `PEN_CAPTURE=1`.
