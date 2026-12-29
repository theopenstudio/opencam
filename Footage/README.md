# Footage

The part of [OpenCam](../README.md) that handles your camera's card. It copies your clips onto one drive, checks every copy byte for byte, writes down what is said in each one, and gives it a title, a description and sections. OpenCam's Library is where you see, search and play all of it. Footage also works alone, from the command line and a page in your browser.

It runs on your Mac. Your videos and photos never leave it. If you let Claude describe your clips, it gets the words and four still pictures of each one, with anything that looks like a key or password covered first. If your Mac can't check them (that takes a current OpenCam), it gets only the words. [Every AI it uses](../docs/AI.md).

## Set it up

From the main folder of this repository:

```bash
scripts/setup-ai.sh
```

It shows what is missing and asks before it gets anything. It also asks what your drive is called, and whether the Library should open when you plug in a card. With only the app and no repository:

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/theopenstudio/opencam/main/scripts/setup-ai.sh)
```

By hand, with [uv](https://docs.astral.sh/uv/) and ffmpeg: run `uv tool install .` in this folder. After an update, run `uv tool install --reinstall .`.

To take it off: `footage agent off`, then `uv tool uninstall footage-os`. Your clips stay on your drive. What it wrote down about them is in `~/.footage`.

## What happens to your files

- **Nothing is copied until you choose.** Plug in a card, play the takes, and keep or delete each one. A take you don't choose stays on the card.
- **A copy is read back and checked** before Footage counts it as safe.
- **The card is left alone.** To have a clip deleted from the card by itself once its copy on the drive checks out, put `clear_cards = true` in the settings below. That delete is for good, not to the Trash.
- **What you delete goes to the Trash**, after a question.
- **Takes you record in OpenCam are only read.** Footage never moves, changes or deletes one.
- **There is no other backup.** If you empty the card, the library drive has the only copy. Keep a second one.

## Settings

All optional, in `~/.footage/config.toml`. Every key is at the top of `src/footage/config.py`.

```toml
library_volume_name = "MyDrive"     # as it is called in Finder. "Footage Library" if you leave it out
archive_volume_name = "MyArchive"   # a second drive, for clips you want out of the way
ask_before_import = true            # false: copy every new clip without asking
clear_cards = false                 # true: delete a clip from the card once its copy checks out
ideas_dirs = ["~/Notes/ideas"]      # folders of ideas a clip can be linked to

[cameras.mycard]                    # the card's name, a folder name or a camera model
label = "Osmo"
about = "DJI Osmo, a handheld camera"
card = "Osmo card"
```

On the drive, each day and camera gets a folder, and file names stay as the camera wrote them:

```
Footage Library/
  2026/
    2026-10-11_mycard/
      DJI_20261011171153_0005_D.MP4    the original
      DJI_20261011171153_0005_D.WAV    the camera's mic
      DJI_20261011171153_0005_D.json   what is known about it
```

## Commands

```bash
footage status        # what is plugged in
footage agent on      # open the Library when a card is plugged in. off stops it
footage open          # the Library in OpenCam, or the page if OpenCam isn't here
footage library       # the page
footage search "b-roll sunset"
footage scan          # find clips everywhere, then approve what happens to each one
footage previews      # make the small copies that play with the drive unplugged
footage reindex       # rebuild the list from the notes on the drive
footage ai            # what the AI does by itself, and what Claude is told
```

`footage --help` has the rest.

## For other programs

`footage clips --json` is every clip, with its file if the drive is in, its preview and its thumbnail. `footage search --json` finds some. `footage drives`, `photos`, `transcript` and `ideas` print what else the Library shows. The files in `~/.footage` are private and can change, so don't read them.

Changes have the same checks as the page: `footage edit`, `describe`, `used`, `transcript`, `move`, `delete`, `card` and `photos`. Moving and deleting need `--confirmed`, which means a person clicked and confirmed. Without it, nothing is touched.

`footage takes <folder>` lists the takes a recording app keeps, where they are, with nothing copied.

To work on it, read [AGENTS.md](AGENTS.md) first. It has the rules that keep people's footage safe.
