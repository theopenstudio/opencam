# The AI OpenCam uses

Every AI the app can use, what it does, where it runs and how to get it. You can record, cut by hand and export with none of them.

[Meetings](features/meetings.md) reuses the installed transcript model and the Clean up choice for summaries (Ollama, Claude or ChatGPT). Online summaries require separate permission for the destination, including a configured gateway. Only timestamped speaker turns are sent. There is no automatic retry through another provider. Summaries of long recordings are written in sections.

In [Overlays](features/editing/overlays.md), Suggest Notes asks your connected AI for ideas using the transcript of the parts you kept and any direction you give. You can review suggestions as they arrive. Revise notes sends the selected draft text, style and recent conversation to the Scripts provider. Making overlays is a separate job that starts when you click Start.

Make with lets Claude or ChatGPT work from your selected skill. OpenAI can receive the SKILL.md text, brief, transcript, layer information and preview frames. ChatGPT uses Codex without shell access. OpenCam provides scoped tools for captions, zooms, scrolling conversation graphics, online GIF search and frame checks. Only a separate Edit with skill job may request cuts, subject to direct editing permissions. Claude can run scripts in the job sandbox. An optional retry sends the request to Claude only with your explicit consent on that overlay run before any edits.

Live edit with Claude is a separate Claude Code session. It sends your request and the material Claude reads to Anthropic. Keep the take and version open while it works. The editor reports tool activity and accepted layer changes. Live editing does not publish an export. Stop prevents future batches and Undo reverses the last editor action.

## Set it up

```bash
scripts/setup-ai.sh
```

The same script gets [Footage](../Footage/README.md), which copies your camera's card and fills the Library. It shows what is already on your Mac and what is missing, and how big it is. It gets nothing until you say yes. `--check` only shows. Run it again whenever you like: what is there is left alone. Missing programs come from [Homebrew](https://brew.sh), so get that first.

Signing in to Claude is the one thing it can't do for you: `claude auth login`.

## On your Mac

Nothing you say or film leaves your Mac for these.

| AI | What it does | How to get it | Size | License |
|---|---|---|---|---|
| [Underdog Bark 3.0](https://huggingface.co/FluidInference/bark-3.0-coreml), run by [FluidAudio](https://github.com/FluidInference/FluidAudio) | The transcript of a take | An add-on: Settings, Add-ons, or the first transcript, which asks. Needs macOS 15 | 436 MB | CC BY 4.0, FluidAudio is Apache 2.0 |
| [Whisper small](https://huggingface.co/Systran/faster-whisper-small) by OpenAI, run by [faster-whisper](https://github.com/SYSTRAN/faster-whisper) | Writes down what is said in the footage in your Library | `scripts/setup-ai.sh` | About 480 MB, and 190 MB for what runs it | MIT |
| Apple's speech | Teleprompter that follows your voice, words as you talk, and transcripts if you pick it | Comes with macOS | | |
| Apple's Vision | Finds your face, so captions stay off it. Finds the four corners of a whiteboard that a second camera films. Reads the text in your screen recordings, and in the four pictures of a clip before they are sent to Claude, to cover keys and passwords. Vision only reads. Fixed rules in OpenCam decide what is a key, and nothing is trained | Comes with macOS | | |
| Apple's AI | Finds lines you said twice, when no other AI is connected | Comes with macOS 26, with Apple Intelligence on | | |
| [DeepFilterNet](https://github.com/Rikorose/DeepFilterNet) 0.5.6 | Clear voice: takes the noise out from under your words | An add-on: Settings, Add-ons. To work on OpenCam from source, `scripts/get-deep-filter.sh` | 28 MB | MIT or Apache 2.0 |
| [Ollama](https://ollama.com), with a model you choose | Clean up, fillers and repeats. It doesn't write scripts or talk about them | Install Ollama, then get a model in it | Depends on the model | Depends on the model |

## With your own account

These run on the company's servers. You pick them in Settings, AI.

| AI | What it does | What is sent | How to get it |
|---|---|---|---|
| Claude, through [Claude Code](https://code.claude.com/docs/en/setup) and your Claude plan | Titles, descriptions and sections for your footage, with Claude Sonnet unless you pick another. Clean up, fillers and repeats, scripts and the chat about them, overlays and jobs. Answers to questions on Home, with Claude Sonnet | Words. For a clip in your footage, also four still pictures, with the keys and passwords found in them covered on this Mac first. Never the video, except that a job may look at pictures from your take | `scripts/setup-ai.sh`, then `claude auth login` |
| ChatGPT, through [Codex](https://github.com/openai/codex) and your ChatGPT plan | Clean up, fillers and repeats, scripts and the chat about them | Words | Install Codex and sign in |
| Claude, with an API key | Clean up, fillers and repeats, scripts and the chat about them | Words | Put the key in Settings, AI. Anthropic charges for each use |
| GPT Image 2.6 or Nano Banana 3, through [KIE](https://kie.ai) | Paints the room in Frame expansion | A still picture from your take | Put a KIE key in Settings, AI. A room costs about 25 to 50 cents |
| Kling 3.0, through [KIE](https://kie.ai) | Makes a B-roll clip when none of yours fits | The words that say what the clip should show | The same KIE key. About 10 cents a second, and you see the likely cost first |

## What a rough take sends

Rough take uses the AI picked for Scripts, in Settings, AI, Scripts. First it gets the words of the take, one numbered line for each sentence, and the lenses to choose from. Then, for each take it found, only the lines that take is made of, with your playbook, voice, ratings and trained scripts, as Generate Script does. The words come from the transcript, which is made on your Mac. The video, the sound, the take's title and file paths are never sent. Nothing is asked while you record, and the Claude API key is used only if you picked it.

## Plan limits

In Settings → AI → Connections, choose Default AI, Claude model and ChatGPT model. Both subscriptions keep a model, including for a retry. Claude offers Opus, Sonnet and Haiku. ChatGPT offers Best available and models listed by the installed Codex. When the gateway is on, it picks its own ChatGPT model for text requests.

Open **Which model does each task use?** for effective settings. Clean up, Fillers and repeats and Scripts each have Uses and Model overrides. Choose Default in either menu to restore inheritance for that choice. **Use this plan and model for all text features** clears the provider overrides and the selected plan's model overrides. Other plans keep their model settings. Scripts also covers Rough take, script chat and Suggest Notes. Online meeting summaries still require destination permission and cannot fall back to another plan. Transcripts, Footage and Frame expansion have their own settings.

Automatic plan fallback retries a usage limit once with the other connected plan through the same connection. Turn it off to keep requests on one plan. The other provider receives the same text. This is on by default and never selects a paid API key for a retry.

## Your own AI gateway

Off unless you turn it on. If you run one address that asks AI for all your own apps, OpenCam can use it: Settings, AI, Connections, Use my own AI gateway. Then Clean up, fillers and repeats, scripts and footage descriptions go through it instead of Claude Code and Codex. The same words are sent, and for a clip in your footage the same four still pictures, covered the same way. Your gateway may keep a log of them. Overlays, jobs, answers on Home, an API key of your own, KIE and everything on your Mac don't go through it.

The address must be https, or http on this Mac. The key is in your keychain, and Footage keeps its own copy there because it also works with OpenCam closed. If the gateway fails, the feature stops and says why.

What it has to answer, both with `Authorization: Bearer <key>`:

| Request | Answer |
|---|---|
| `GET /v1/models` | `{"data": [{"id": "sonnet"}, ...]}`: which of `opus`, `sonnet`, `haiku` and `chatgpt` OpenCam may use |
| `POST /v1/ask` with `model`, `system`, `input`, `label` (what it is for), and sometimes `effort`, `seconds`, `schema` (a JSON Schema) and `images` (`[{"type": "image/jpeg", "base64": "..."}]`) | `{"output": "...", "model": "..."}`. With a `schema`, `output` is JSON text that fits it. When it fails, another status and `{"error": "why"}` |

## Footage

[Footage](../Footage/README.md) copies your camera's card, and runs Whisper and the descriptions. It's in this repository, and `scripts/setup-ai.sh` installs it. Without it, the Library shows your takes and finished videos, and you need neither Whisper nor ffmpeg.

## Reviewing runs

Open Jobs to filter by process, tool, skill or type and leave feedback on any run. Feature runs include rough takes, live speech sessions, transcription, face placement, script and style generation, cleanup passes, Home answers and room expansion. Footage records Whisper batches, descriptions and section sorting. Background jobs include overlays and generated clips. A tool an outside session reports appears as reported. Logging adds no model calls. Ratings stay in Training until you move or clear them.

## Who decides what runs

Settings, AI, By itself lists every AI step that runs without a click, with a switch for each. Settings, AI, Footage has exactly what Claude is told about your footage, and you can change it.
