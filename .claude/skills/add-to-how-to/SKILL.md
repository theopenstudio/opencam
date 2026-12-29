---
name: add-to-how-to
description: Add to How To. Puts a feature, idea, function or button in OpenCam's How to library, with its feature tags and a short film. Use every time something people can see or do is built, changed, renamed or removed in this repo, before the commit, and when somebody says "add to how to", "add this to the how-to library", "make a how-to", "film this feature", "tag the how-tos" or "which features have no how-to".
---

# Add to How To

The How to card (`?` in the app) is the library. Every how-to in it has metadata, so it can be found, sorted and edited later.

| What | Where | Who writes it |
|---|---|---|
| The words | `Sources/App/UI/HelpCatalog.swift` | You |
| The features | `docs/FEATURES.md`, one row each | You |
| The features as data, which the app reads | `Resources/HowTo/features.json` | `scripts/howto.py`, never by hand |
| Metadata of each how-to: id, section, features, version added, version changed, film | `Resources/HowTo/howto.json` | `scripts/howto.py`. You set the features and the film |
| The films | `Resources/HowTo/Films/NAME.mp4` | A script in `scripts/film/` |

## Each time

1. **Feature.** Find its row in `docs/FEATURES.md`. A new feature gets a new row: name, what it does, status, a link to its page. Plain words, no semicolon or dash as punctuation, since people read it in the Features tab.
2. **How-to.** Add or change the entry in `HelpCatalog.swift`, in the section where somebody would look. Name buttons as they are on screen. A thing with more than one step gets an entry named "..., step by step" with numbered steps. A big feature also gets a row in "What you can do" and a line in "What's new".
3. **Sync.** `scripts/sync-help.sh`. It copies the words to `docs/CAPABILITIES.md`, makes the feature data, sets the version of what changed, and lists new how-tos that need a tag.
4. **Tag.** `python3 scripts/howto.py tag ID FEATURE [FEATURE...]`. One to three, the closest first. Find the ids with `python3 scripts/howto.py list --feature FEATURE` and in `features.json`.
5. **Film.** A new feature, or one that is hard to see from words, gets one. See below. A small button or setting doesn't need one: say so in your report.
6. **Tour.** Everything new gets onboarding: a stop in the tour of the screen it is on, which opens by itself the first time. Add it to `tourStops` in `HelpCatalog.swift` (one or two sentences, and `learn` is the name of the how-to), and mark the part on screen with `.tourStop(...)`. A new screen gets a tour of its own. A small setting that needs none says why: `python3 scripts/howto.py no-tour ID WHY`.
7. **Check.** `python3 scripts/howto.py check`, then `swift test --filter 'HowToLibraryTests|TourTests|WhatsNewTests|HowToShowTests'`.
8. **Look at it.** `HOWTO_SHOTS=/some/folder swift test --filter HowToLibraryTests/testShots` draws the card off screen. Open the pictures.
9. Put it all in the same commit as the feature. Say in your report which how-tos you added, their features, whether there is a film, and which tour shows it. Send the owner the pictures of the new how-tos.

An id never changes, also when the name does. After a rename, sync lists one removed and one new: put the old `id`, `features` and `added` on the new line.

## The film

8 to 15 seconds, 1280 by 720, no sound, under 6 MB. It shows the thing really working, with a line of words at the bottom that says what to do. The first picture has to explain it when nothing plays.

- **Record the real thing.** Use the app's own recorder and views. `scripts/film/hide-from-screen.sh` with `Tests/RecorderTests/HideFilm.swift` is the example to copy: two real recordings, joined in one picture with the app's own menu.
- **Nobody's screen.** Only made-up apps and made-up words, never somebody's desktop, names, takes or messages. The repo and the app are public.
- **Nothing shows on the Mac, and no sound.** `scripts/film/DemoApp.swift` puts made-up windows just under the desktop picture. Views are drawn off screen.
- **Check what was filmed.** The example stops when another window or the mouse comes where it films, and measures that the feature did what the words say. A new film does the same. Then look at a picture of each second yourself.
- Name the script after the film, so the film can be made again when the feature changes. A film that shows an old look is wrong: make it again or take it out.
- `python3 scripts/howto.py film ID NAME` puts it on its how-to.

If it can't be filmed on this Mac, for example because it needs a camera or another person, leave the film out and say why. Never show a drawing as if it were a recording.

## Going through the library later

- `python3 scripts/howto.py list` shows all of it. Add `--feature ID`, `--section TITLE`, `--since VERSION` or `--no-film`.
- To change a how-to, edit its words in `HelpCatalog.swift` and run the sync.
- To take one out, delete its entry, run the sync, and delete its film and script if nothing else uses them.
