# Hide apps and windows from the shared screen

Linear: ARI-1287. Branch: `ariel/hide-from-screen`, on top of `ariel/timeline-rows` (Stream and the timeline rows, installed as 1.122, not merged yet). Finding passwords and keys after recording is the next step, ARI-1288, with a design of its own.

Size: a small to medium change. One list, one place that applies it, and the same menu in each place a screen is shown.

## Why

Ariel, 2026-12-28: "There should also be a way that we can have specific windows or specific apps completely hidden, not shown at all on the screen, blocked from being shown on the screen." And before that: where it shows that a screen is recorded, a little icon that says so, with a right-click for its settings.

## Goals

- An app or window that is hidden is never in the shared picture: not in a call or stream, not in the recording, not in the finished video.
- Hiding and showing takes two clicks, before and during a take, without a gap in the take.
- You always see that a screen is being recorded, and how many things are hidden from it.

## Non-goals

- Finding passwords or keys inside an app that does show (ARI-1288), and covering them live.
- One tab of a browser. macOS only knows whole windows.
- Notification banners. Worth a look later: if macOS lets them be left out in the same way, they become one more line in the list.

## Anti-goals (a failure even if it works)

- Something on the list shows for a moment: when sharing starts, when the app is opened during a take, or while the list is changed.
- OpenCam says something is hidden and it isn't.
- Watching the list slows down the recording, or a change ends or cuts a take.

## Approaches

| Way | Trade-off |
|---|---|
| **macOS leaves them out (picked)** | OpenCam never gets the pixels, so there is nothing to detect and nothing to miss. OpenCam already does this for its own windows. It can't be brought back afterwards |
| Draw a box over the window while recording | Could be undone later, but it is always a step behind a window that moves, and shows that something is there |
| Share only chosen apps | Nothing new can ever appear, but the desktop and the Dock are gone too, and every new app has to be added by hand |

Order, picked by Ariel on the decision board on 2026-12-28: hidden apps first, then find keys after recording. Live covering comes last.

## What you see

Where a screen shows as shared, a small screen icon with a red dot while it records, and the number of hidden things that are open:

```
[screen icon, red dot] Main monitor · 2 hidden
   right-click, or click:
     Hide an App       >  1Password (on), Messages, Mail, Choose Another App...
     Hide a Window     >  "Bank" Safari, "Notes" Notes
     Hidden Apps Settings...
```

- In the Studio it is a line in the Side panel, under People, for each shared screen.
- In Record it is the Screen pill that is already on the picture's bar, and a right-click on the shared screen. No new button.
- In Present and Stream it is one submenu, **Hide from Screen**, in the menu on your face, the menu bar and the Dock.
- Settings has the list of hidden apps, with add and remove. It and the How to link to each other.

It is the same menu and the same list everywhere, also for a quick screen recording of a screen or an area.

## Rules

1. Viewers see what is behind a hidden window. No box, and nothing that says something is hidden.
2. It is gone from everything OpenCam makes of that screen. The recording doesn't have it, so it can't be brought back, and the help says so.
3. An app stays hidden until it is shown again, also after OpenCam restarts, with every window it opens later. A window is hidden until it closes or OpenCam quits.
4. Password managers are on the list from the start (Apple Passwords, Keychain Access, 1Password, Bitwarden, Dashlane, LastPass, KeePassXC and the like). They can be taken off, and an update doesn't put them back.
5. What is hidden is left out from the very first picture. Today a screen from the macOS picker starts whole and OpenCam's own windows go a moment later. With this, nothing is shown or written until the list is applied.
6. When a hidden app is opened during a take, or the list changes, the last good picture stays until macOS confirms the new list. The take's time goes on.
7. When it can't be applied, the picture holds and OpenCam says why. It never goes on with the hidden app showing.
8. It works for whole monitors and areas of one. If you pick one window or app to share, you get what you picked, also when it is on the list, and OpenCam says so in one line.
9. It needs macOS's Screen Recording switch, as Present does. Without it, sharing a whole monitor from the picker says that hidden apps would show, with Open the List and Share Anyway.
10. Sound from a hidden app is left out of the screen's own sound as well.
11. A take doesn't save what was hidden, because the names alone can be private.

## Limits the help has to say

- An app's name can still show in the menu bar, and its icon in the Dock.
- A password manager's popup inside a browser is part of the browser's window, so it shows.

## Left to the builder

- Where the list lives in code, as long as one place makes the filter for Record, the Studio, Present, Stream and quick recordings. Today that is two places, `ScreenCapture` and `SnippetRecorder`.
- How an opened app is noticed. The usual macOS notice is not sent for apps without a Dock icon, so watching running apps has to cover those too.
- The exact words and icons, within the kit in `Sources/App/Look`.

## How it is checked

- Made-up apps and windows in tests: the filter that comes out for each case, rules 3 to 9, and that no picture is written between a change and macOS's answer.
- Nothing is opened on Ariel's screen for it, so a real hidden app in a real recording is one check by Ariel in the installed app: hide Notes, record ten seconds while opening it, and look at the take.
- `swift test`, the synthetic selftest, and the pages, capabilities, help and changelog in the same commits.
