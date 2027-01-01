# Jobs

Every AI feature run is a job. Jobs brings the work of OpenCam, Footage, background Claude and connected sessions together. The feature that starts a run keeps control of it. Only a Rough take, which goes on in the background, can be stopped here.

## How to give product feedback

Choose Feedback in the sidebar, pick a type, describe one change and click Queue feedback. Avoid private details. With the nightly service enabled, the note goes to Linear for review and possible automation. Refresh checks local results. What's New shows completed changes with their version.

## Feature runs

- Frame expansion is one run for the room options from each request. Each script angle, continuation and style request has a record. Clean up, custom cuts, repeats, fillers, transcripts, caption face checks, live words, Follow Voice and Home answers appear as they run. A live speech session gets one record. No speech, images or Home conversations go into these records.
- A Rough take is one run with its steps: Listening, Finding the story, Writing, and Waits until your take is over. It is the one feature run that can be stopped here. Done, it says how many takes to record there are, and See them opens their cards. [Rough take](rough-take.md).
- Footage writes a job per transcription batch, description and section sorting batch. The app reads them even if it was closed during import.
- The page and studio log list distinct tools and skills with a path, service or location when known. Reported entries come from the agent. An approved budget alone never counts as use. An external session can only show what it reports. A missing cost is marked unavailable.
- Each rating goes to Training, independent of approving a version or sending a change. Moving an example to Current or Past records how you organize training. It does not train a model.

The rules below cover background work.

## Background rules

- Off until the person turns on **Let Claude work in the background**, in Settings, AI, Overlays. Off, nothing can start one: not the app, and not an AI program over MCP. Turning it off stops what is working, and it can be continued later.
- Skill jobs, Home answers and overlays with external assets use the selected Claude plan model. The Claude model is read when the request starts.
- Make Overlays supports ChatGPT for captions, zooms, timed conversations and reaction GIFs. Codex receives the brief, selected skill instructions, transcript, layers and previews as needed. OpenCam handles GIF searches and local rendering. Skill jobs can additionally request cut marks. No shell tools are enabled for Codex.
- If plan fallback is enabled and Claude Code is available, a checkbox offers a full Claude retry on a first-request Codex plan limit. It is off until checked for that job. Subsequent limits never switch providers. Claude skill jobs never restart automatically on another provider after acting.
- Two work at once, and the rest wait for their turn. Settings has 1 to 4. Only one renders at a time, and none renders while a take is being recorded.
- Jobs are in their own room, across all projects. What needs the person is on top, then what works, then the rest by day. Search looks in what was asked, the changes, the skill and the takes' names. Filters also cover work from outside the queue.
- Several jobs from one sentence are one row. It shows the one that needs the person first, and a click shows the rest. Stop on that row stops the ones that aren't done.
- A question is answered right in the row, with a file, a short answer or typed words. Other jobs go on meanwhile.
- A job's page shows the video and every version, the steps as plain sentences, the summary and what it couldn't do, the files, and the cost. A step opens to show what went in and what came out. The steps grow while it works.
- Clips and takes a job found for the person are pictures on its page, with the moment and why. A click opens one. If nothing had to be made, the answer is the summary, and there is no file.
- Claude's cost is measured. Paid tools are shown apart, as the skill reported them, against the limit. With a plan, Claude's part isn't paid, and the page says so.
- Saying what to change on the page makes a new version of the same job. The words are also kept as a lesson for that skill, in the [Training folder](saving/training-data.md), so the next job reads them first.
- A finished video goes in the take's exports as `<take>_<kind>_vN`, like every edit. The old version stays.
- A job that lays overlays makes no video. Its page plays the take with them on it, says how many there are, and has Open in Cutting room. Its row says the same.
- A job that lays overlays can't finish before it has looked at the video with them on it. If Claude just stops, the job is marked as failed, with Continue. See [Overlays](editing/overlays.md).
- Nothing is thrown away by itself. A stopped job keeps its files and its log. Move to Trash takes the job's folder, only on a click, and leaves finished videos in the exports.
- Quitting stops the jobs that work and marks them stopped, with Continue. After a crash the next start does the same, and ends what Claude still had running. A job that waited goes on by itself.
- A session of the person's own can start a job with `start_job`. It shows up here as outside. The app starts nothing for it and can't hold it to the limits below, because it runs with the person's own settings. Stop only tells it to stop.
- Tiles show a file in Finder. Something a job fetched is never opened by a click, and a program or a web page can't be opened from here at all. Links in a summary are plain words.
- A take whose job is working can't be moved or trashed, and neither can its project.

## The limits

macOS holds these, not the words Claude is given. Claude reads transcripts and web pages, so it is treated as if any of them could tell it to do harm.

| Limit | How it is held |
|---|---|
| It writes only in the job's own folder | The whole tree of programs runs in macOS's sandbox (`sandbox-exec`), which starts from nothing allowed. Before each round the app tries to write outside, and if that works, or the sandbox can't be made, the job doesn't start. The app itself moves what is finished into the take's exports, so Claude can't write there either |
| Recordings are only read | The take's folder in its project can be read and not written, also through a link, a second name or a renamed folder. For an older take in an ordinary folder, like Desktop, only its own files and exports can be read, never what lies beside them |
| Nothing is posted, sent or published | Claude gets only OpenCam's tools, and none of the person's settings, hooks, plugins or connectors. Two small doors in the app are the only way out: Claude's own service, for Claude Code alone, and one for what the job gets. That one lets programs connect to a short list of places for icons, fonts and pictures. Anything else on the public internet the app downloads itself (`download`, or `http://` from a program): always a GET of its own, without the job's headers, the person's sign-ins or cookies. A request that carries anything, and any other method, is refused. Every address is kept in the job's `.app/web.txt`. Pictures of posts and pages are taken by the app (`capture_post`), never with the person's sign-ins, and GIFs (`get_gif`) and sounds (`find_sound`) are fetched by it. The sound of a video is taken by `yt-dlp`, only from a short list of video places. Nothing on either may come from an address on this Mac or its network |
| Passwords and keys stay shut | Keychain, ssh, GitHub, cloud settings and `.env` can't be read. Claude Code alone may ask the keychain, to sign in. Keys that show up in a log are taken out before it's written |
| Paid tools up to $5 a job | A job asks with `may_spend`. Over the limit it waits for the person. A clip is made by the app itself (`make_clip`), which checks the limit against the known price before it asks KIE. If the price isn't known, the person is always asked |

What stays possible:

- What Claude reads goes to Anthropic, also what it finds in your footage: titles, tags and the words that were said, never a path. So do the words of a web search.
- A web address can carry words. A job that was tricked could put some in the address of an icon, for the picture places only. A web page is only opened for a picture if its address came from the person or from the job's own web search, so nothing can be added to it. A post is opened by its number alone. A public name that secretly points at this network isn't recognized.
- Names and sizes of files anywhere on the Mac can be seen, not what is in them. Programs in `/Applications`, `/usr` and `/opt` can be read and run.
- OpenCam's tools let a job list all takes and read their transcripts and notes, not only its own. It can change only its own. The same goes for [ideas](ideas.md): it can read all of them, and can't add or change one.
- A job can read its skill's folder and, if that lies in a folder called `skills`, the skills beside it. A job without a skill can read the folders of all skills in the folder picked in Settings, Content, because Claude picks one. Every job can read `_config` in the studio folder, if there is one: how the person sounds, and their rules.
- The $5 depends on the skill being honest about its costs. What holds it today is that the paid tools can't be reached from a background job and their keys can't be read. The one paid thing it can ask for, a clip, is bought by the app, and not on the job's word.
- Cuts a job makes go through the app like any agent's: only on its own takes, only with Let agents edit directly on, and Undo takes them back.

## How to

Choose a plan and model in Settings, AI, Connections. In the editor, click Edit and choose a task, then a skill. Review the job before starting. Home jobs still use Claude.

1. Open Jobs on the left. Pick a process and a state. Open Filters to choose type, tool, skill, take, latest rating or training stage. Choose Tools and skills summary in Filters for counts by location across matching jobs. Search matches locations and notes. The X clears everything.
2. Open a video, then a Clean up request to see each part. Older runs have no request ID and appear directly under the video. Select a job to read its log on the right. Expand Related jobs to compare steps. Search ChatGPT or Claude to find gateway work. Click Full job and choose Good or Bad under Leave feedback. Add an optional explanation and click Save. Use the stage menu beside any rating to change its folder or show the file in Finder. The gear opens Learning. For background Claude work, turn on Let Claude work in the background in Settings, AI, Overlays.
3. If one needs you, answer it in its row.
4. Choose Full job to play what it made and see every step. Say what to change at the bottom.
5. Click Looks good when you're happy with it.

If Claude is unavailable, click Open Settings on the banner to fix it, or click the x to dismiss the banner.

## Making a clip

A job can ask the app for a short video clip: what it shows, how many seconds and what shape. The app checks the limit, makes it with Kling 3.0 from KIE and the person's own key, puts it in the job's `assets`, and writes the tool, the words, the cost and the file in the log. The job never sees the key. A clip that was paid for and didn't arrive, after a stop or a crash, is waited for again and not bought twice. The job is told to search the person's own footage first, with `search_footage`.

## Not there yet

- Skills that save in folders of their own, or need a paid tool, can't finish inside these walls.
- A render with a browser was not proven. ffmpeg was, without the Mac's video chip.

## Decisions

- 1.155. Distinguish cut permission in a skill job from overlay-only work. Keep the selected provider during retries.

| Date | What was wrong or missing | What changed |
|---|---|---|
| 2027-01-01 | Job ratings did not collect product ideas. | Add a separate opt-in feedback queue with version tracking. |
| 2026-12-31 | Jobs and Home could use a different model than the selected plan. | Use plan models at request time and offer a restricted Codex pass for native overlays with separate consent before any fallback. |
| 2026-12-17 | The jobs connection notice could not be dismissed. | Uses the shared notification banner. |
| 2026-12-15 | Claude worked in a Terminal window, and nobody could see what it did, what it fetched or what it cost. | Jobs, each a folder with its whole story. |
| 2026-12-15 | A prompt that says "don't touch the recordings" is a wish. | The sandbox, for every program a job starts. No sandbox, no job. |
| 2026-12-15 | Claude Code's own sandbox covers what it runs, not Claude Code itself. | macOS's, around all of it. |
| 2026-12-15 | In the sandbox Claude Code couldn't sign in. | It alone may start the one program that reads its sign-in. What it runs can start neither. |
| 2026-12-15 | A list of tools a job may not use leaves every new tool open. | A list of the ones it may use. A test fails until a new tool is on one side. |
| 2026-12-15 | An older take on the Desktop gave its job the whole Desktop to read. | Only that take's own files. |
| 2026-12-15 | A job couldn't make a clip without opening the paid places, and then nothing would hold it to the limit. | The app makes it. The places stay shut. |
| 2026-12-15 | Small words were hard to read over the bright part of the wallpaper. | Rows and columns have a darker glass. |
| 2026-12-15 | Without a skill picked, a job could not see any, so Claude could not pick. | It gets the list, and may read them. |
| 2026-12-16 | A job asked to find clips wrote a list of names into a file (ARI-689). | `show_clips`: the app shows them. The job says the rest in its summary. |
| 2026-12-16 | A question on Home needed the switch for background work, though nobody leaves while waiting for an answer. | [Quick answers](ideas.md) aren't jobs and don't need it. They run in the same sandbox, with eight tools that only look. |
| 2026-12-17 | A job for overlays was called done when nobody had looked at them, and its page said no video was made. | It has to look at the real frames first, and the page plays the take with the overlays (ARI-715). |
| 2026-12-17 | Say what to change took no clicks, and a refusal was a box that went away. | The line around it lets clicks through, and why it can't start stays under it. |
| 2026-12-17 | A job with overlays was a film icon and the whole prompt, in Jobs and on Home. | A frame with the overlays on it, and a short title. Older jobs too: what they laid is read from the take. |
| 2026-12-17 | Every job failed with "isn't signed in" some hours after Claude Code was last used. It can read its sign-in inside the walls, but renewing goes through a shell, and no shell may go near the keychain there. | The walls stay. OpenCam starts Claude Code once outside, with no tools and nothing to do, so it renews. Then the job goes on by itself, once. Only for a sign-in that ran out (ARI-722). |
| 2026-12-17 | Jobs could reach seven sites, and each new kind of thing needed a door of its own. Ariel: "Your Claude should know how to do all this with the internet." | Open downloads, block sending (ARI-734). A wider list couldn't do that: a secure connection hides whether a program gets or sends. So the app does the asking. What is left open: an address itself can carry some words out (2000 characters at most), as a web search always could. The job is told never to do that, and every address is kept. WebFetch stays off, since it goes around the app. |
| 2026-12-17 | AI work outside the Claude queue was missing. | Feature runs, process and usage filters and independent staged feedback on every job. |
| 2026-12-27 | A run with parts only said what it was, and what it made was somewhere else (ARI-1239). | A run can name its steps, be stopped from here and open what it made. |

## Code

`Jobs` has the folder and its log (`JobStore`, `JobLog`), the walls (`JobSandbox`), the ways out (`JobDoors`), the queue and the runs (`JobEngine`), whose turn it is to render (`RenderTurn`), what Claude's tools do to a job (`JobDesk`), what a job with overlays has laid and looked at (`JobOverlays`), pictures of posts (`PostCamera`; `PostShot` in the app takes them), and buying a clip (`JobClips`; `KIEClips` in the app does it with KIE). `ClaudeRun` is what a job and a quick answer (`QuickAsk`) share in starting Claude Code. `AgentServer+Jobs.swift` has the tools. In the app, `Sources/App/Jobs`: `JobCenter` is the list and starts jobs (`JobStarter` is what another screen calls), `JobPage` is one job, `JobsRoom` and `JobPageView` draw them. Files: [FORMAT.md](../FORMAT.md), A job.
