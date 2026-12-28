# Hide from Screen: plan

**Spec:** `docs/superpowers/specs/2026-12-28-hide-from-screen-design.md`. Its rules are the requirements. Linear ARI-1287.
**Base:** `99e1d8f`, which is the installed 1.122 (build 170).

**How it is built:** `HideBoard.shared` (`Sources/Capture/HideList.swift`, done) holds the one list. The app fills it and says when an app opens. Every capture of a whole monitor watches it, asks `HideList.plan` what to leave out, and has a gate that lets no picture through while macOS hasn't confirmed.

## Global constraints

- `Capture` may not use AppKit or SwiftUI (`testNoInterfaceInTheCore`).
- No em dashes anywhere. Plain words in UI text. The kit in `Sources/App/Look` only.
- Nothing opens on this Mac: no app, no window, no picker, no sound. Tests use made-up apps and windows.
- A take is never ended, cut or changed by any of this. No work on the capture queue that can wait.
- Another session changes `PresentMenu`, `PresentModel`, `StudioPanel`, `SceneModel`, `PreviewView` and `HelpCatalog` on `ariel/stream-start*`. Edits there are a few lines, and everything else goes in new files.

## Task A: no picture before macOS agrees (Capture)

Files: new `Sources/Capture/HideGate.swift`, `ScreenCapture.swift`, `SnippetRecorder.swift`, new `Tests/RecorderTests/HideGateTests.swift`.

`HideGate`, one per capture, safe from any thread:

- `hold()`: no picture from now on.
- `applied(leavingOut: Set<pid_t>, at: CMTime)`: macOS confirmed. Pictures count from that host time on. One made earlier is still from the old list, and is dropped.
- `expect(_ pid: pid_t)`: opened, and not left out yet. Pictures pass as long as that process has no window on screen. Once it has one, the gate holds and calls `onSeen` once.
- `lets(_ time: CMTime) -> Bool`: asked for every picture. The window check runs only while something is expected.
- The window check is injected. The real one is `CGWindowListCopyWindowInfo`.

`ScreenCapture`:

- One function makes the filter for a whole monitor, for `share`, `still`, the picker and `hideOwnApp`. OpenCam's own windows stay out exactly when they do today.
- The filter is ready before `startCapture`, also for a monitor from the picker (rule 5).
- News from the board: hold, make the filter, `updateContentFilter`, `applied`. An answer to an older change is ignored. Several changes in a row end with the newest.
- A picture that isn't let through goes nowhere: not to `got`, `onPicture`, `display` or `onChange`. The file goes on with the last good one.
- macOS sends no new picture of a still screen. When none came 0.5 s after `applied`, ask again with `updateConfiguration`, so what was just hidden doesn't stay in the held picture.
- When it fails, keep holding, say so once through `onProblem`, and try again every second. Words: "OpenCam could not hide an app from your screen, so the picture stands still. It is trying again."
- `onAsk: ((@escaping (Bool) -> Void) -> Void)?`: a whole monitor from the picker, the list isn't empty, and no Screen Recording switch. true shares it as it is. No `onAsk`: it isn't shared.
- `hidesNow: Bool` and `onHides`: whether the list is applied to what is shared.

`SnippetRecorder`: `.display` and `.area` go through the same function and a gate. `.window` and `.picked` give what was picked, except a picked whole monitor, which is treated as in `ScreenCapture`.

Tests: `testNothingPassesWhileHeld`, `testAPictureFromBeforeTheAnswerIsDropped`, `testAnOpenedAppHoldsOnlyOnceItHasAWindow`, `testNoWindowCheckWithNothingExpected`, `testOnlyTheNewestChangeCounts`, `testAFailureKeepsHoldingAndTriesAgain`, `testAStillScreenIsAskedForANewPicture`. macOS is behind a small protocol so these run without it.

## Task B: the list, the menu and the settings (App)

Files: new `Sources/App/Screen/HiddenFromScreen.swift` (model), `HideMenu.swift` (menu and line), `HideSettings.swift`, new `Tests/RecorderTests/HiddenFromScreenTests.swift`, a few lines in the screens below, docs and help.

`@MainActor final class HiddenFromScreen: ObservableObject`: apps saved in UserDefaults, windows only in memory. Fills `HideBoard`. Watches `NSWorkspace.shared.runningApplications` with KVO, as the launch notice is not sent for apps without a Dock icon.

- `hide(app:)`, `show(app:)`, `hide(window:)`, `show(window:)`, `openApps`, `openWindows`, `count` (hidden things that are open now), `add()` (Choose Another App).
- Password managers are added once each. The ids that were ever added this way are saved, so one that was taken off stays off, and a new one in an update comes in. Only ids that were checked.
- A window that closes leaves the list, as macOS uses its number again.

The menu, one content for SwiftUI and `NSMenu`: Hide an App, Hide a Window, Hidden Apps Settings... Places: the Screen pill and a right-click on the shared screen in Record, a line for each shared screen in the Studio's Side panel under People, **Hide from Screen** in `PresentMenu`, and Settings, General. The icon has a red dot only while a take records. For a shared window or app the two submenus are replaced by one line: "Hiding works when you share a whole monitor."

Rule 8's line: "You picked <app>, so it shows, also while it is on your hidden list." Rule 9's question: "OpenCam can't hide apps yet", "macOS has to allow OpenCam to record the screen first. Until then, apps on your hidden list show.", with Open the List, Share Anyway (kept until OpenCam quits) and Cancel.

Tests: saved and read back, a default taken off stays off, windows aren't saved, a closed window leaves, `count`, both menus have the same items, the line for a shared window.

Docs: a new `docs/features/recording/hide-from-screen.md` with rules, how to, limits and Decisions, links from Screen sharing, Present and Quick screen, `FEATURES.md`, `CAPABILITIES.md`, README, `CHANGELOG.md` (1.123), help and What's new, then `scripts/sync-help.sh`.

## After both

Join, one full `swift test`, the synthetic selftest, an independent review, join with whatever is installed by then, install, and Ariel's check with Notes.

## Review focus

- Hiding a window that shows right now, on a screen where nothing else moves.
- An app on the list opened, quit and opened again during a take.
- Hiding, showing and hiding again quickly.
- A monitor unplugged, or the take stopped, while the gate holds.
- Several monitors: the list goes to each, and a window dragged to another monitor stays out.
