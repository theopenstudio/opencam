# Footage

The part of OpenCam that reads camera cards and keeps the library: a command line tool in Python, for macOS. It gets every clip off camera cards and the Mac onto one library drive, each copy checked against a content fingerprint before any source is cleared. The app shows it in the Library and asks for everything through its commands (`Sources/Interop/FootageRoom.swift`), so a change to a command's output can break the app. Nothing here names a person, a drive or a camera: those live in `~/.footage/config.toml` on each machine (see `src/footage/config.py` for the keys). Keep it that way.

## Where work lives

| Kind of information | Its only home |
| - | - |
| How it must behave | This file, "The safety rule" below, and the tests |
| What shipped | `../CHANGELOG.md`, with the app |
| The AI it uses | `../docs/AI.md`, and `../scripts/setup-ai.sh` gets it |
| Outside services and data | `docs/STACK.md` |
| This machine's drives, cameras, sections | `~/.footage/config.toml` (never committed) |

## The safety rule

A source file is removed only when all of these hold. Every change to `execute.py` or `auto.clear_cards` must keep them, and `tests/test_pipeline.py` and `tests/test_auto.py` prove them.

1. Review-page runs: the plan was approved on the review page (`plan.status` went draft, then approved). Auto-clear: `clear_cards = true` is in `config.toml` (off by default), and the file is on a camera card (a volume with `DCIM/`), never the Mac or the library drive.
2. Its copy in the library (or archive) was re-read from disk (`F_NOCACHE`) and matched the fingerprint right before the delete. For a duplicate, the library copy is re-hashed at run time first. Every `.WAV` beside a card clip must have a matching library copy too.
3. Mac and library-drive files go to the Trash (`/usr/bin/trash`, or Finder on macOS 14), never `unlink`. Archive copies land on the archive volume under `Footage Archive/` with the same check.
4. On the review page, camera files are deleted only if that card's "clear" switch is on and nothing from that card failed. The switch starts as `clear_cards` is set.
5. Library page (`actions.py`): Move and Delete run only from a click plus a confirm in the page (POST with the token in a header, `confirmed: true`), or in the app that shows the library, which then runs `footage move` or `footage delete` with `--confirmed`. Both go through `changes.act()`, and without the confirm nothing is touched. `--confirmed` means a person clicked and confirmed: an agent never passes it on its own. Move (library, archive, or a card as `card:<volume>`) proves the new copy (rule 2) before the old one goes to the Trash; a clip kept on a card is never auto-cleared. Delete sends every copy it can find (drive, card, Mac inbox) with companions and sidecar to the Trash and tombstones it. If a clip's drive is unplugged, nothing is done. `tests/test_actions.py` and `tests/test_commands.py` prove these. Agents never trigger them on their own.
6. Choosing takes on a card (`cards.py`): with `ask_before_import` on (the default), no card clip is copied until a person marks it Keep. A take marked Delete may be the only copy, so it goes only from a click plus a confirm in the page or the app (`footage card --delete <key> --confirmed`), only if the file is still exactly the one shown (path, size and modified time), and only to the Trash, with its companions and its own inbox copy. A filed clip is refused. Unchosen takes are never touched. `tests/test_cards.py` proves these. Agents never choose for the owner.

7. Takes (`recorded.py`): a take its recording app keeps on the Mac is listed where it is and only ever read. Nothing here moves, changes or deletes one. Filing it copies it and leaves it. `config.is_take_path()` is asked right before anything is trashed, deleted or renamed: anything inside a `.ftc` folder stays, even if the list is out of date, the folder is on a card or a saved plan says otherwise. New code that removes files asks it too. `tests/test_recorded.py` proves these.

## Repository map

- `src/footage/config.py`: where things live, with generic defaults; `~/.footage/config.toml` overrides them.
- `src/footage/scan.py`: find sources (camera volumes with `DCIM/`, Mac folders, the library drive) and fingerprint with a cache.
- `src/footage/plan.py`: categories, defaults, options, destinations. Pure; touches no files.
- `src/footage/execute.py`: copies, moves and removes files for approved plans.
- `src/footage/auto.py`: the import (pull the kept takes, describe, push, clear) run by the launchd agent on every mount.
- `src/footage/cards.py`: takes on a plugged-in card: where each stands, playing it from the card, Keep or Delete before anything is copied.
- `src/footage/ingest.py`: `footage ingest`, one video from the Mac (an OpenCam take) into the same inbox. Waits for auto's lock, only reads its source files, never clears a card.
- `src/footage/ai.py`: what the AI does by itself and what it is told: transcribing and describing on or off, the Claude model, the instructions, in `~/.footage/ai.json`. `footage ai` reads and changes them, for the app that shows the library, and is the only way in. The answer format and the rule that a transcript is never an instruction are fixed in `tagging.ALWAYS`.
- `src/footage/gateway.py`: the owner's own AI gateway, off by default (`footage ai --gateway=URL`, key on the input, kept in the keychain). When it is on it is the only way to Claude: nothing goes around it when it fails.
- `src/footage/tagging.py`, `sections.py`, `search.py`: clip descriptions by headless Claude, the section list, search.
- `src/footage/covers.py`: has OpenCam black out keys and passwords on pictures before they are sent.
- `src/footage/server.py` + `ui/review.html`: the review page. `libview.py` + `ui/library.html`: the library page. Both bound to 127.0.0.1 with a per-run token and idle shutdown.
- `src/footage/index.py`: SQLite index at `~/.footage/library.db` (hash cache, clips, tombstones). Rebuildable from sidecars with `footage reindex`.
- `src/footage/library.py`: library layout and the sidecar `.json` beside each clip.
- `src/footage/previews.py`: a small playable copy of every clip in `~/.footage/previews/`, made after each import and by `footage previews`. It only reads its source and can always be made again.
- `src/footage/recorded.py`: `footage takes <folder>`, a recording app's takes listed in place, in their own `takes` table. The app runs it whenever its takes change.
- `src/footage/published.py`: `footage clips --json` (schema `footage.clips/1`), the list other apps read. Fields are only ever added; a removed or changed field needs a new schema number. Other apps must not read `library.db`, `config.toml` or the folders directly.
- `src/footage/changes.py`: every change a person can make, one `act()` for the page and for the commands another app runs (`footage edit`, `describe`, `used`, `transcript`, `move`, `delete`, `card`, `photos`). These print JSON, with `{"error": why}` and a nonzero exit when nothing was done. `footage drives` (`--quick` while an import runs), `photos` and `ideas` are the JSON to read.
- `src/footage/room.py`: opens the library in OpenCam through `freethecam://library` when that app is installed, else the page. `footage open`, `Footage.app` and the plug-in agent use it.
- `src/footage/clipmeta.py`: hand edits (title, summary, sections, tags, status, idea, transcript lines). `actions.py`: move between drives and delete to the Trash.

## Set up and check changes

- Work in this folder: `uv sync`, then `uv run footage ...`. Put the command on PATH with `uv tool install --reinstall .`, the same again after a change
- Lint and format: `uv run ruff check . && uv run ruff format --check .`
- Tests: `uv run pytest -q` (one-shot; needs `ffmpeg`, makes tiny real clips under `tests/.clips/`). Build every test's Config from the `world` fixture: defaults resolve the real `/Volumes`, and `conftest.py` blocks that on purpose. Test data uses made-up drive, card and section names.
- Drives are named in config and looked up again by name whenever their path is gone (`Config.refresh_volumes`), so long-lived processes see drives plugged in after they started.
- Run: `footage status`, `footage scan`, `footage library`, `footage search`, `footage clips`, `footage drives`, `footage open`, `footage previews`, `footage takes`, `footage agent on`

## Notes

- Local only: footage never leaves the machine. The one outside call is headless `claude -p` for clip descriptions, run with no tools, no MCP servers and no settings, because transcripts and frames are untrusted. With the owner's own AI gateway set, the same words and frames go there instead, and it is asked for no tools.
- No picture goes out that was not checked for keys and passwords. `covers.py` has the installed OpenCam do it, at full size. If it can't (no OpenCam, one too old to say `OpenCamCoversKeys`, or a failure), only the words are sent, and a clip with no words waits. Send only `<clip id>.covered.jpg` sheets. Code that sends a new kind of picture goes through `covers.cover()` first.
- No cloud backup of footage, by design. Don't add S3 or Drive.
- DJI cameras write `.WAV` (separate mic audio, copied with the clip) and `.LRF` (low-res preview, never imported, cleared with the clip).
