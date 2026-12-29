# Stack

Local-only tool for macOS. No hosted services, accounts, keys or webhooks.

| Piece | Where | Personal data |
|---|---|---|
| Footage library | `<library drive>/Footage Library`, drive set by `library_volume_name` | Yes: the owner's video and audio |
| Footage archive | `<archive drive>/Footage Archive`, drive set by `archive_volume_name` | Yes |
| Index, plans, notes, transcripts, thumbnails, config | `~/.footage/` | Yes: file paths, transcripts, thumbnails |
| Previews | `~/.footage/previews/<clip id>.mp4`, short side 540, made by local ffmpeg | Yes: a small copy of every clip, picture and sound. Never leaves the Mac |
| Takes listed in place | Read from the recording app's own folder, never written. The list is in `~/.footage/library.db` | Their transcript text and 4 checked frames go to Anthropic for a description, as for any clip |
| Clip list for other apps | `footage clips --json` and `footage search --json`, printed on request | File paths and titles, to whichever local program asks |
| Review server | `127.0.0.1:8765` (next free port up to 8784), stops itself when idle | Serves the above to the local browser only |
| Library server | `127.0.0.1:8770`, URL with token in `~/.footage/library.url`, stops after an idle hour | Same |
| launchd agent | `~/Library/LaunchAgents/local.footage.auto.plist`, runs `footage auto` on every mount | n/a |
| Transcription | faster-whisper, model `small`, in `~/.footage/whisper` or else `~/.cache/whisperx-env` (`whisper_python` in config for another place) | Runs locally |
| Clip descriptions | `claude -p`, Sonnet unless `footage ai --model` says otherwise, isolated (no tools, MCP or settings) | Transcript text and 4 frames per clip go to Anthropic through the local Claude CLI. Frames go only after the password check below; without it, only the text |
| Clip descriptions, with the owner's own AI gateway | Off by default. `footage ai --gateway=URL`, the key in the keychain (`opencam.footage.gateway`) | The same text and frames go to that address, and on to whoever it asks |
| Password check on frames | `OpenCam --cover-keys`, the installed app, before any frame is sent | Runs locally. The full-size stills are temporary and removed; the covered sheet is kept in `~/.footage/sheets/` |
| ffmpeg / ffprobe | Homebrew | n/a |
| xxhash (Python) | PyPI | n/a |

Environment variables: `FOOTAGE_STATE_DIR` (optional, moves `~/.footage`).

Backups: none offsite, by design. The index is rebuildable from the sidecars on the library drive (`footage reindex`). The library drive is the only copy of footage once the card is cleared, by `clear_cards` or by hand.
