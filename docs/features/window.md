# The window

Everything fits, at any size. One wallpaper, with glass on it.

## Rules

- The sidebar on the left has the rooms: Home, Ideas, Record, Cutting room and [Jobs](jobs.md), then the [Library](library.md)'s, then Skills and Styles under Know-how. Only rooms that work are listed. [When Home, Ideas, Skills and Styles are there](ideas.md). No dimmed rows, nothing says "coming soon". Below them are the last take, How to and Settings. In a window under about 1180 points wide, or 720 high, it shows only icons.
- A button beside the app's name folds the sidebar to icons, for more room, and the app remembers it. It never opens by itself when the mouse is on it. The name of the icon under the mouse shows beside it at once, without macOS's wait.
- A new room is a row in the sidebar. Inside a room the old rule holds: no new top-level button unless it is essential.
- The wallpaper is behind the whole window, up to its edges, with macOS's three buttons in the sidebar. Dusk is the standard one, then Dune, Night, or a picture of the person's, picked in Settings, Look. Their picture is copied, and the original is never changed.
- Glass never blurs live: each wallpaper is blurred once, when it is picked. Nothing about the look costs time while recording.
- White words on glass are at least 4.5 to 1 on every wallpaper, also a white photo: the glass is darkened until they are. With Reduce Transparency panels are solid, and with Increase Contrast they are darker, with a clearer edge.
- The camera's picture is never tinted, and no glass lies on it. In [full screen](recording/basics.md) the buttons have nowhere else to go, so they lie over it, and go when the mouse rests.
- Motion answers a click, takes 150 to 250 ms and never bounces. What a key does is instant.
- On Home, the date is at the left of the status row, above the greeting. The upper right has separate labeled Camera and Mic controls, Wi-Fi, a single AI status control for engines and connected Claude clients, Jobs while work is unfinished, and Storage with a connected/total count for configured or explicitly registered drives. Hovering immediately shows a white pill with dark words directly below the control. Camera and Mic show their connection states and offer device choices on click. Camera offers turning the preview off and registration settings. Mic offers mute and unmute and sound input settings. During a take, the device choices and camera-off action are disabled. The other controls open their relevant settings or Jobs. Storage shows low recording disk space.
- Leaving Record or the Home device check for another room rests the camera. Coming back shows camera choices when the preview is off, and selecting a camera or pressing `R` wakes it. During a take the rooms can't be changed.

- Nothing is cut off, and no control is hidden, at any size down to 800 by 600. The window can't be made smaller.
- On the editor's bottom bar every button is the same size, with its icon over its name and key. A new button goes in that row (`ButtonRow`) and shares the space by itself. In a small window the row becomes two lines, still all one size.
- The bottom bar holds no button for something that has a tab on the words panel, or a place by the picture: Play, the frame and the cuts are under the picture, and Export is at the top.
- When there is less room, in this order: text, buttons and panels shrink, then rows of controls go onto more lines. The picture gives up its room first.
- Closing the window doesn't quit OpenCam while Show OpenCam in the menu bar is on (Settings, General). A take that is recording, a call, or a countdown still ends with its window, as before. See [Quick screen recording](recording/quick-screen.md).
- Only lists and long texts scroll. So do the AI and Notes tabs of Settings. The Cutting room scrolls its cards.
- Anything that changes many times a second (levels, clocks, the playhead) must not make the window measure itself again: put it in `apart()` or `SteadyText`. Hidden views get no updates.
- All notification banners use `NoticeRow` from the look kit. Each has an x to dismiss it, and may offer related actions or settings. Dismissal hides the banner. A new event can bring it back.
- Every control has a tooltip, and `?` explains what the mouse is on.
- A newer app in `~/Library/Application Support/Free the Cam/Update` is an update. It must have the same bundle id, a higher version and a whole signature. A Restart now button switches to it, and so does quitting. The old one stays in `Update/Old`. Nothing is downloaded, and nobody is asked: someone has to put it there.
- A first-run tour walks over the window: it dims it, lights the real part and shows a small card with a title, a sentence or two, Back, Next, Skip, "3 of 9" (the number of stops the part of the window on show has) and Learn more. Parts are marked with `.tourStop(area)`, never with fixed positions, and a stop whose part is not on screen is skipped. It is drawn over the window like the How to card, so the hotkeys keep working. While it is open the arrow keys, Return and Esc drive it and no other key reaches the recording commands.
- The recording tour shows once by itself, and the editor tour shows once, the first time a take is opened. People who update get each once too. Skip and finishing count the same, and each tour remembers on its own. It comes before the How to card, never on top of it. It never turns the camera on, starts a recording or changes a take, and it closes if a recording starts. Show Tour and Show Notes Tour are in the Help menu, and Show Tour is on the How to card.
- The words of every stop are in `HelpCatalog.tourStops`, with the entry Learn more opens. They are written for the new Items panel: what is left to check at the top of each kind, Already cut below it, and My cuts next to Show cuts.
- The How to card starts with What you can do: every feature by area, each row a link to its section. It has a search field over names, text and keys. Typing in it never fires a hotkey, and Esc clears it before it closes the card. Settings, General has a How to button.
- What's new in OpenCam is a guide drawn over the window like the How to card: a list of pages on the left, and on each page a lead, a small picture drawn from the kit's shapes (never a screenshot, so it can't go stale) and a few short steps. Read more in How to opens the long version. It opens by itself once for each edition (`WhatsNewGuide.edition`), after the tour and in place of the How to card, and never while recording. It closes if a recording, a tour or the How to card starts. In a small window its pictures get smaller as a whole. Help, What's New in OpenCam, Settings, General and the How to card's What's new open it again. While it is open, the arrow keys and Return page through it, Esc closes it, and no other key reaches the recording commands.
- Everything about AI is in one tab of Settings, with a list on the left: Connections, About you, Clean up, Fillers and repeats, Scripts, Transcripts, Frame expansion, Overlays, Learning. Every place that uses AI has a button to its own page. Connections is the only place to connect an AI, and shows whether Claude Code, Codex, Ollama and the keys are ready, asked once for the whole app (`AIConnections`), keeping only yes or no. Pickers elsewhere list only what is connected. Each page scrolls on its own.

## How to

On Home, look at the date at the upper left. Hover over an icon in the upper right for its name and status, shown immediately beneath it in a light pill. Click Camera to choose a device or turn off the preview. Click Mic to choose a microphone or mute it. Click an icon for the relevant settings or room. AI opens Connections, with access to Claude client settings. Storage opens the list of monitored drives and the registration controls.

Click the x at the right of a notification banner to put it away. Its other buttons take you to settings or perform the stated action. An import or export continues if you dismiss its progress banner.

## Decisions

| Date | What was wrong or missing | What changed |
|---|---|---|
| 2026-12-23 | Two OpenCams were open: one from Applications, one the build left in `dist`. macOS sees two copies in two places as two apps. Ariel: "You should never be able to open 2 of them." | A second one brings the open one to the front and ends. The build leaves no copy behind. |
| 2026-12-18 | Recording readiness hid the individual camera and mic states. | Separate camera and microphone symbols show availability and let the person select devices, turn off the preview, or mute. |
| 2026-12-18 | Symbols alone were unclear and included unrelated external disks. | Visible labels, one AI control and one registered storage count replaced the ambiguous symbols. |
| 2026-12-18 | Native tooltips took too long and several integration icons repeated the same destination. | An immediate high-contrast label appears below each icon. Footage and Claude integrations share the link icon. |
| 2026-12-18 | The date and status icons occupied separate rows on Home. | They share the top row, above the greeting and activity panel. |
| 2026-12-17 | Connection information was confined to Settings and one drive in the sidebar. | A persistent row of status symbols at the upper right shows the current network, AI, integrations, active jobs and individual drives. |
| 2026-12-17 | Warnings had several different layouts and some had no close button, including the 4K reminder. | A single dismissible notification banner in the look kit, used for warnings, errors, updates and progress. |
| 2026-12-17 | Many changes landed in one night (project folders, Footage panel, in between or on top, archive, versions, notes while recording, Make Overlays, one-word captions), and Ariel asked for one pop-up that explains them, the new structure, and how to plan and work. | A What's new guide with a page and a picture for each, and a page on planning an edit with notes. It opens once after the update and stays in the Help menu. |
| 2026-12-16 | With the words, the video and the footage panel side by side, the names in the sidebar took room the video needed. | It folds to icons. Ariel chose a fast name by the icon over a sidebar that pops open (ARI-705). |
| 2026-12-16 | Ariel chose a new name, OpenCam, and a new icon. | Every word people see has the new name. The bundle id, the saved settings, the keys, the `freethecam://` link, the names inside saved files and the Application Support folder keep the old one, because changing them would lose takes, settings or the link Footage uses. The app renames its own file once, before its window opens, and only if no other OpenCam is beside it. |
| 2026-12-15 | Ariel wanted the whole app to look like the one-content-app mockup, and more rooms are coming. The rule was "keep the window simple, no new top-level button". | The rule is bent for rooms only: the sidebar holds them, and each must work before it is listed. Inside a room the rule stands. The gear, the help button and the takes list moved into the sidebar and the Cutting room. |
| 2026-12-15 | The mockup's glass is blurred live, and its words are white on whatever is behind. | The wallpaper is blurred once, and darkened behind panels until white words can be read, so panels are a bit darker than in the mockup. |
| 2026-12-13 | On the editor's bottom bar the editing buttons were squeezed to "Cu..." and "Rec...", since all seven got the room of one. Color and Sound repeated the tabs above. | Color and Sound are gone from the bar, and the rest are one size, bigger, in a standard row. |
| 2026-12-10 | The Sound stop opened Items for a take with no voice, since the Sound tab is offered only for one with a voice. | The Sound stop is skipped for a take with no voice of its own. |
| 2026-12-10 | Sound was new and the editor tour did not mention it. | The editor tour has a Sound stop after Color, which opens the Sound tab. The editor tour is now up to 9 stops. |
| 2026-12-08 | Nothing showed a new person what the areas of the window were for, and the How to card only listed keys. | A tour of the recording screen and one of the editor, a short one for notes, a What you can do list and a search in the How to card. |
| 2026-12-08 | An update waited for the app to be closed, with nothing to show for it, and then gave up. Opening the app again brought back the old version. | The app switches by itself, and shows a button. |
| 2026-12-07 | Help had grown to seventeen lists, and AI was spread over several of them. The AI settings were in between the others. | The How to card has five steps, then Recording, Editing, AI and Saving. Settings has an AI tab. |
| 2026-12-07 | In a window of 1180 points, the side panels were cut off, and the take's name disappeared. | `Fit` and `Flow`, and a test of the whole window at six sizes. |
| 2026-12-07 | An old version was open, and nothing showed that. | The title bar shows the version. |
| 2026-12-07 | The window lagged while a take played: the sound level of the hidden recorder made the whole window measure itself 20 times a second. | The level only updates where it shows, and changing parts are set apart. Drawing the window went from 34% of a processor core to 11% while playing, and from 32% to 0% standing still. `SpeedTests` measures it. |
| 2026-12-13 | Ariel: connect Claude, ChatGPT or Ollama in one place at the top, see what is connected, and a list on the left for each AI feature. | The AI tab has a list on the left and a page each. Connections first, and every gear opens its own page. |
| 2026-12-13 | Claude edit in the AI list. | Overlays, with the Claude connection and how Claude makes overlays. |

## Code

`Sources/App/Look` is the kit: wallpaper, glass, pills and type. `Sidebar.swift` has the rooms (`AppRoom`) and puts macOS's buttons in place. `StageLayout.swift` places the picture, the side panel, the timeline and the buttons, for Record and for the editor. `LookSettings.swift` is Settings, Look. `RoomShotsTests` makes a picture of every room on every wallpaper, at four sizes.

`Fit.swift`, with `ButtonRow`. Views read `fit` from the environment: 1 in a big window, 0.6 in the smallest. `testShots` checks the sizes. `apart()` and `SteadyText` are in `MetersView.swift`. `Updater.swift` switches versions. `Tour.swift` has the tour and `.tourStop`. `WhatsNew.swift` has the What's new guide, its pages and pictures. `AISettings.swift` has the AI tab and `AISettingsButton`.
