# Hide apps and windows

Keep an app or a window out of what you share and record: a call, a stream, a take and a quick screen recording. It goes with [Screen sharing](screen-sharing.md), [Present](present.md) and [Quick screen recording](quick-screen.md).

## Rules

- Something on the list must never show, not for a moment: when sharing starts, when the app is opened during a take, or while the list is changed. OpenCam never says something is hidden when it isn't.
- Viewers see what is behind a hidden window. No box, and nothing that says something is hidden.
- It is gone from everything OpenCam makes of that screen. The recording doesn't have it, so **it can't be brought back**.
- An app stays hidden until it is shown again, also after OpenCam restarts, with every window it opens later. A window is hidden until it closes or OpenCam quits.
- A hidden window's other tabs, its sheets and its menus are windows of their own to macOS. They stay hidden with it. A new window of the same app that opens over a hidden one stays hidden too, until it is moved away or clicked off in the menu. OpenCam looks before it lets the next picture through.
- Password managers are on the list from the start: Apple Passwords, Keychain Access, 1Password, Bitwarden, LastPass, KeePassXC, MacPass, Enpass, Keeper, NordPass and Proton Pass. They can be taken off, and an update doesn't put them back.
- A list that can't be read is never taken as an empty one. The password managers all come back, with whatever else could be read.
- What is hidden is left out from the very first picture. When a hidden app is opened during a take, or the list changes, the last good picture stays until macOS confirms. The take's time goes on. If it can't be applied, the picture stays still and OpenCam says why. A take is never ended or cut by it.
- It works for whole monitors and areas of one. If you pick one window or app to share, you get what you picked, also when it is on the list, and OpenCam says so in one line.
- It needs macOS's Screen Recording switch, as Present does. Without it, picking a whole monitor asks: Open the List, Share Anyway or Cancel. Share Anyway counts until OpenCam quits, and the screen says Nothing is hidden.
- A hidden app's sound is left out of the screen's sound. Sound goes on while only a window is hidden or something is shown again. When an app is put on the list it is silent until macOS confirms.
- Waiting never goes on for ever without a word: no answer from macOS in five seconds counts as a failure, OpenCam says so once, tries again, and takes the message back when it is fine.
- A take doesn't save what was hidden, because the names alone can be private.
- It is the same menu and the same list everywhere, also in the menu bar while a quick recording runs. It shows the screen with a red dot while a take records, and how many hidden things are open.

## What it can't do

- An app's name can still show in the menu bar, and its icon in the Dock. A window you minimize can show as a small picture in the Dock.
- A tab you pull out of a hidden window can show, as it is a window of its own then.
- An app that is opened can be heard for the moment until macOS leaves it out. It can't be seen.
- A password manager's popup inside a browser is part of the browser's window, so it shows.
- One tab of a browser can't be hidden. macOS only knows whole windows.
- Notification banners are not covered.
- A password or a key inside an app that does show is not hidden while you share. In a recording it is looked for afterwards, see [Keys and passwords](../editing/keys.md).

## How to

1. Share or present a whole monitor.
2. Open the menu where the screen is:
   - In Record, click **Screen** on the picture, or right-click the shared screen.
   - In the Studio, click the screen's line in the Side panel, under People.
   - While you present, stream or make a quick screen recording, choose **Hide from Screen** in the menu bar or in the Dock. While you present it is under the arrow on the pill by your face too.
3. Choose **Hide an App** or **Hide a Window**, and click what to hide. **Choose Another App...** picks one that isn't open.
4. To show it again, click it once more.
5. The list of hidden apps is in Settings, General. Take one off with its x, or add one with **Add App...**.

## Not checked yet

Tried in real recordings of a real monitor, with made-up apps on it: a hidden app was gone from the recording and what is behind it showed, 0.5 to 1 second after it was hidden, on a very busy Mac. The rest of the picture stayed the same. Until then the last picture stands still, so the app shows in it for that long. With one app on the list macOS answers in about a quarter of a second, with every app on the Mac on it in about two. `scripts/film/hide-from-screen.sh` makes these recordings again and measures them. They are the film in How to.

Still to try by hand: a stream, an app opened during a take, hiding one window while nothing moves, the menus with a real mouse, the red dot, Settings opening from the menus, Choose Another App, and the question without the Screen Recording switch.

## Decisions

| Date | What was wrong or missing | What changed |
|---|---|---|
| 2026-12-28 | "There should also be a way that we can have specific windows or specific apps completely hidden, not shown at all on the screen." | One list of hidden apps and windows (ARI-1287). macOS leaves them out, so OpenCam never gets their pictures. |
| 2026-12-28 | A box over a window is a step behind it when it moves, and shows that something is there. | No box. Viewers see what is behind. The price is that it can't be brought back. |
| 2026-12-28 | Where it shows that a screen is recorded, a little icon should say so, with a right-click for its settings. | The screen icon with a red dot, the number hidden and the menu, on the Screen pill and on a line in the Studio. No new button. |
| 2026-12-28 | Password managers are the first thing nobody wants to show. | They are on the list from the start. Only the ones whose ids could be checked. Dashlane's couldn't. |
| 2026-12-28 | Thirteen password managers would bury the two you have. | Settings and the menu show the ones on this Mac. The rest are behind one button. |
| 2026-12-28 | Another tab of a hidden window showed, and so did its sheets. | OpenCam looks at every new window of an app with a hidden one before the next picture. |
| 2026-12-28 | OpenCam waited for 15 processes of 1Password that never have a window, for the whole take. | It waits only for what macOS knows as an app. |
| 2026-12-28 | Every change made a hole in the sound. | Only an app that goes on the list does. |
| 2026-12-28 | Without the Screen Recording switch nothing can be left out. | OpenCam asks before it shares, and then says Nothing is hidden, never a number. |

## Code

`Sources/Capture/HideList.swift` has the list every picture of a monitor goes by. `Sources/App/Screen/HiddenFromScreen.swift` keeps and saves it and watches what is open, `HideMenu.swift` is the menu and the line, and `HideSettings.swift` the part of Settings. `HideWatch.swift` and `HideGate.swift` hold a capture's pictures until macOS confirmed. The saved form is in [the format page](../../FORMAT.md). Tests: `HideListTests`, `HideGateTests` and `HiddenFromScreenTests`.
| 2026-12-28 | Words alone did not show what viewers see. | A film in How to, made of two real recordings side by side: your screen, and what everyone else sees. |
