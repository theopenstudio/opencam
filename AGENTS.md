# OpenCam

Native Mac app for talking-head takes. Called Recorder at first: the code, the bundle id and `~/Recordings/Recorder/` keep that name, so saved takes and settings still work.

## Rapid development

OpenCam is in rapid development. Push, merge and test live.

- When it builds and the check at the bottom of this page passes, always merge to `main` and install it, in one go. Never ask first, don't wait for a review, and don't hold a change back to polish it.
- Keep pull requests small, one thing each. The real test is using the installed app.
- Something wrong after a merge: fix it forward with a small pull request, or revert it. Don't stop the other work for it.
- What stays: the hard rules below, a passing check before every merge, and a copy of the installed app before it is replaced. `scripts/bundle.sh` works with the app open too: the new version then waits in it, and the person sees Update ready, restart (raise the version first, or it is not offered). So don't quit it for an install. If you have to quit it for something else, do it the normal way and open it again, never during a recording or an export. Fast is fine because a recording is never at risk.
- Calls and the podcast studio are the exception: they are merged after the owner has tried them.

`docs/CAPABILITIES.md` is the list of what the app does. Update it in the same commit as any change to behavior, and mark things Tested only when they were.

Hard rules: record at the camera's own size (set `activeFormat`, never a session preset, never scale); never overwrite a recording, and never delete one unless the person does (then to the macOS Trash, with a way back); cut marks are metadata only; mute writes silence; no em dashes in UI text.

`docs/ARCHITECTURE.md` is how it is built and why. `docs/FRAME-EXPANSION.md` is the engineer's guide to Frame expansion (called Room in the code): how an expansion is made, where the prompt is, what goes to KIE, and every file involved. `docs/FORMAT.md` is what is on disk: update it with any change to a saved file.

`docs/FEATURES.md` is the tracked list of every feature, one line each, with its status. A new or changed feature updates its line there and its **How to** on its `docs/features/` page in the same commit. The README's "What it does" says the same in plain words.

Keep the window simple. Controls that act on a specific component belong inside its own frame or header: camera controls in the shared camera preview, script controls in the script component. Reuse the component across screens. A selection pill shows the chosen value; if nothing is selected, use the category name as the prompt (Project). The rooms are in the sidebar, and only rooms that work are listed, never "coming soon". Inside a room, no new top-level button unless it is essential: group related actions into menus, dropdowns and right-click menus. Show an option only when it matters (camera 2 only with two cameras). Every feature links to its settings and its how-to, and settings link back. Before a release, look at every changed screen for clutter.

Every part of the editor is a tile and must work at full width, half, a third and small. A new part that doesn't isn't finished. The rules are in `docs/features/editing/layout.md`, and how to add one is in `docs/ARCHITECTURE.md`, decision 19.

The look comes from one kit, `Sources/App/Look`: the wallpaper, `.glass()`, `.pill`, `RoomTitle`, `KitLabel`, `KitTabs`, `.kitField()`, `CornerPill`. No screen draws its own glass, and nothing is ever drawn over or behind the camera's picture that tints it.

`docs/AI.md` lists every AI the app uses, and `scripts/setup-ai.sh` gets them. A new model, or a changed default, updates both in the same commit.

`docs/features/` is how each feature must feel, and what was tried before. Read its page before changing one. Every change people can see updates that page and adds a line to its Decisions, in the same commit.

`CHANGELOG.md` is the rolling log: every change adds a line under its version, newest version first. Bigger versions also get a line in What's new, in the help catalog.

Every new feature, idea, function or button, and every change to one, goes in the How to library in the same commit: use the skill `add-to-how-to` (`.claude/skills/add-to-how-to/SKILL.md`). It adds the how-to, tags it by feature and, for a new feature, makes a short film. Everything new also gets onboarding: a stop in the tour that opens the first time somebody is on that screen. `python3 scripts/howto.py check` says what is missing, and a test fails on it.

- `Footage/`: the Python tool that reads camera cards and keeps the library. Read `Footage/AGENTS.md` before changing it: its safety rule is what keeps people's footage from being lost. Check: `uv run pytest -q` and `uv run ruff check .` in that folder. No drive name, camera or section of one person goes in it.
- `Sources/`: one folder for each part. The table in `docs/ARCHITECTURE.md` says what each does and may use.
- `Sources/App/UI/HelpCatalog.swift`: the words in the How to card and the tooltips. After a change, run `scripts/sync-help.sh`, which copies them into `docs/CAPABILITIES.md` and keeps `Resources/HowTo/howto.json` in step.

Tests and builds must never make sound on the user's Mac: no `say`, test tones, beeps or playback through the speakers. Anything that plays in a test is muted, and test sound is only ever rendered to a file.

Check: `swift test`, then `swift run Recorder --selftest synthetic /tmp/x` (no camera needed). Install: `scripts/bundle.sh`.
