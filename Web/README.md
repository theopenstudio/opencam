# OpenCam call

Setting it up as a user: [docs/CALLS.md](../docs/CALLS.md).

The web half of the Studio's guest link. Two pages, built from the same code:

- **The guest page.** What a guest opens from the link Ariel sends. It runs in their browser (Chrome, Edge or Safari; Firefox can join but not record) and installs nothing. It is a static page, with one small function beside it for short links: on Vercel, a link looks like `https://<site>.vercel.app/j/<code>`. The same page also reads long links, which carry everything after `#` and need no function at all.
- **The host page.** The same call, run by OpenCam inside the Studio's guest card (a `WKWebView`). It is bundled with the app, in `Resources/Call/`, and never loaded from the web.

The call itself goes through [LiveKit](https://livekit.io) (LiveKit Cloud's free plan, or any LiveKit server). There is no server of our own for the call: OpenCam makes its own token from the API key and secret kept in its Settings. A short link's one function makes the guest's token from the same key and secret, set on the site, and keeps nothing.

While both talk, each guest's browser records the guest at full quality, on their own computer, and sends the file to OpenCam in two second pieces during the call. A dropped connection, a reload or a closed tab loses nothing: pieces wait in the guest's browser until OpenCam says it has written them. The host page also records a call quality copy of each guest, as a spare.

## What is here

| Path | What it is |
| --- | --- |
| `src/core/protocol.ts` | Every message between the guest page, the host page and OpenCam. Start here. |
| `src/core/clock.ts` | Works out how a guest's clock relates to the host page's. |
| `src/core/recorder.ts` | Records a stream into MP4 pieces with the browser's MediaRecorder. |
| `src/core/store.ts` | Where pieces wait in the guest's browser (IndexedDB, or memory when there is none). |
| `src/core/uploader.ts` | Sends the pieces to the host, paced, and sends again what had no answer. |
| `src/core/door.ts` | What the guest page and OpenCam say to each other at the door, with the one link of a room, and the checks on it. |
| `src/guest/` | The guest page: lobby, door, call, recording, sending. `phone.ts` is what is different on a phone, `recorder.ts` makes sure a recording always ends, and `face.ts` makes the small picture for the door. |
| `src/host/` | The host page: the call inside OpenCam, the bridge to Swift, the spare copy. |
| `src/server/` | The site's two functions. `/api/join` reads a short link's code and makes the guest's token, or a pass for the door. `/api/invite` mails the host's invite (below). |
| `build.mjs` | Builds `dist/site` (the guest page alone), `dist/vercel` (the guest page and its function, for short links) and `dist/host`. With `--app` it copies the host page into `../Resources/Call`, and the guest page into `../Resources/Call/guest`. |
| `test/unit/` | Unit tests (Node's own test runner). |
| `test/e2e/` | End to end tests: host and guests in real Chrome, through a LiveKit server on this computer. |
| `test/token.ts` | Makes LiveKit tokens the way OpenCam does. The reference for the Swift code. |

## How a call goes

1. Ariel opens the Studio and makes a guest link. OpenCam picks a room name for the call and a new guest name for each link, and makes its own token. A short link carries a signed code that the site turns into the guest's token; a long link carries the guest's token itself.
2. The guest opens the link. The page checks the link, shows their camera and mic, asks their name, and they press Join.
3. OpenCam's host page joins the same room. Both see and hear each other.
4. The host page asks each guest the time every second for ten seconds, then every ten seconds, to know how their clock relates to its own.
5. Ariel presses Record. OpenCam tells the host page `record` with the take and part; the host page tells each guest. Each guest's browser starts recording and says `started`, with when, on its clock. The host page turns that into its own clock and tells OpenCam `guestRecording`.
6. Every two seconds the guest's recorder hands over a piece. It is stored in the browser, then sent as a LiveKit byte stream. The host page hands it to OpenCam as `full`; OpenCam writes it and answers `ack`; the host page tells the guest, which deletes it.
7. Ariel pauses or stops. OpenCam tells `stop`; the guest's recorder stops and sends an empty last piece that marks the end of the segment.
8. Ariel ends the call. OpenCam tells `end`: the guests are told, the host's camera and mic stop, and whatever guests still have to send keeps coming, as fast as their connection allows. The guest page says how much is left and asks them to keep the page open. Once all is sent it says so and leaves. When they are gone, OpenCam closes the room on the server (`DeleteRoom`, with a token that lasts a minute), so nobody is left. A guest whose host is gone without a word waits 20 seconds, then is told the call has ended.
9. OpenCam joins each guest's pieces into one MP4 per segment and lines it up with Ariel's recording.

## The link

There are two kinds, short and long. Both open the same page and end in the same call. Each can be for one person (versions 1 and 2), or one link for everybody (version 3, or version 4 for a scheduled client room).

### A stream's link

Links made before OpenCam 1.132 for a stream end in `#stream` (or `&w=stream` on a long link). The page reads them like any other.

### Short links

`https://<site>/j/<code>`, about 90 characters, made by OpenCam. The page sends the code to `/api/join` on the same site, which checks it and answers with what a long link carries (the server, a guest token and the host's name), or with what is wrong: `setup` (the site has no call settings yet), `link` (not a code, or not signed with this secret) or `expired`. The page shows each in plain words.

The code is bytes, then base64url without padding (`src/server/invite.ts`):

| Bytes | What they are |
| --- | --- |
| 0 | Version, `1` |
| 1 to 8 | The room: the 16 hex digits after `oc-` |
| 9 to 14 | The guest: what follows `guest-`, as base64url (8 letters) |
| 15 to 18 | When the link stops working: seconds since 1970, big-endian |
| 19 | n: the length of the host's first name in UTF-8 bytes, at most 40 |
| 20 to 19+n | The host's first name, cut between letters |
| the last 12 | The first 12 bytes of HMAC-SHA256 over everything before them, with the key HMAC-SHA256(API secret, `opencam invite 1`) |

Nothing is stored anywhere: the code is the invite. Only something holding the API secret can make one, and a code changed anywhere is refused. `test/unit/invite.test.ts` has a fixed example for OpenCam's Swift code to match.

### Long links

`https://<guest page>#v=1&u=<server>&t=<token>&h=<host first name>`

Everything is after `#`, so it never reaches the site's server or any log. Values are URL encoded. They need no function, so any static host works, and so does `http://127.0.0.1` on the host's own Mac.

| Key | What it is |
| --- | --- |
| `v` | The link's version, `1`. A page too old for a link says so. |
| `u` | The LiveKit server, `wss://<project>.livekit.cloud`. Only `wss://` is accepted (and `ws://localhost` or `ws://127.0.0.1`, for tests). |
| `t` | The guest's LiveKit token. |
| `h` | The host's first name, shown to the guest. At most 40 characters. Can be left out. |

The page reads the token's room, name and expiry (without checking its signature; LiveKit does that) and says plainly when a link is broken, cut short or too old.

### Client hours and shared pointers (private trial)

Version 4 uses the signed version 3 layout with byte 0 set to 4. Only short links work. The join function reads the active host through LiveKit RoomService GetParticipant for the signed room. The host token carries JSON metadata with the current link ID and the hours defined in [the room format](../docs/FORMAT.md#trial-client-rooms). The API replies with HTTP 403 and `closed` if the lookup fails, the link differs or the current instant falls outside those hours. The site and host cap new passes at the next minute or earlier expiry. A guest already admitted can finish the session.

Whole monitors publish a track named `point-<share UUID>`. Desktop guests send lossy JSON `{share,x,y,click}` to the host on `opencam.point.1`, at most 200 bytes. Coordinates run from 0 to 1 from the top left of the picture. The host uses the LiveKit identity and visit, limits each guest separately and passes only current points to the Mac. Other viewers see the marks in the monitor video. There are no remote input commands.

### One link for everybody (version 3)

Everybody opens the same link and waits at the **door**, and the host lets each of them in. With a site behind the link they give an email, and a name if they like; a long link has no site, so a name only. Whoever the host's app knows comes in without a click: see "Who may come in" in `docs/CALLS.md`.

- **The door** is a LiveKit room of its own, `<call room>-<link id>`. Everybody there is hidden, and the call server lets nobody send media or messages, or see anybody. It takes 12 at a time. The call room itself never sees who waits.
- **The code** is the one above with byte 0 = `3`, and the link's id (6 random bytes, 8 letters) where the guest was. New Link makes another id.
- **The site** takes `POST /api/join` with `{"c": code, "keep"?: string, "email"?: string, "invite"?: string}`, at most 2 KB, and answers `{url, token, host, room, keep, mail?, invited?}`, or `{problem}` with `setup` (503), `link` (404), `expired` (410) or `busy` (429). `token` is a pass for the door, good for an hour. The page asks for a new one each time it goes there. One address can ask 20 times a minute, and all together 300. That is counted in the function's memory, so each running copy counts alone. `GET` answers `link` for these codes, and `POST` for the others.
- **`keep`** gives a browser the same identity at the door again: `<identity>.<base64url of the first 16 bytes of HMAC-SHA256(inviteKey, "opencam return 1|<call room>|<identity>")>`. The page has it in `localStorage` under the call's room, so it goes on after New Link. It is never in an address. By itself it lets nobody in.
- **The long one** is `#v=3&u=<server>&t=<door pass>&h=<host>&r=<call room>`. Everybody with it is `guest-door` until OpenCam gives them a pass of their own. When somebody else takes that name's place, the page asks again after 4 to 12 seconds.

At the door the page sets its name and its attributes: `face`, a JPEG in base64 (at most 160 wide and 12 KB, every 10 seconds, and empty once the camera is off), `keep`, only as `guest-door`, and `mail`, what the site answered for this name, if anything. OpenCam answers in that participant's metadata, always with `visit`, the call server's name for this time they came. The page ignores any other:

| Metadata | What the page does |
| --- | --- |
| `{visit, door, keep}` | Goes to the same door with a pass of its own, and stores `keep`. Only for `guest-door`. |
| `{visit, pass}` | Let in: leaves the door and joins the call with `pass`, which is for one visit within two minutes. |

A pass is used only when it is for this guest, this room and this server's key. Whoever drops out of the call, reloads, or comes back after a long lock is at the door again, and their recording goes on meanwhile, for two minutes at most. It waits under the call's room, and is sent after Let in.

### Sealed for the host (`src/server/seal.ts`, `Sources/Call/DoorSeal.swift`)

Everybody at the door can see each other's attributes, so an email is never put there as it is. The key is `HMAC-SHA256(LiveKit API secret, "opencam seal 1")`, and a sealed value is base64url of a 12 byte nonce, AES-256-GCM of the text, and the 16 byte tag. What it is about is the additional data.

| Value | About (additional data) | Text |
| --- | --- | --- |
| `mail`, from the site to the host | `opencam door 1|<call room>|<identity>` | `{"e": email}`, and with a good invite `{"e": email, "i": the invite's id, "t": turn}` |
| `invite`, the code in one mail | `opencam invite for 1|<call room>|<link id>` | `{"e": email, "t": turn}` |

The invite's id is the first 16 characters of base64url SHA-256 of its code. `turn` is which time round this person is on the room's list: taking them off ends the codes of the time before, and New Link ends every code of the old link. Which browser a code belongs to is decided by OpenCam, never by the site. Neither value is logged or stored by the site.

## Invite mail (`/api/invite`)

OpenCam asks your guest page's site to mail a room's invite (`src/server/invite-mail.ts`, `Sources/Call/InviteMail.swift`). Resend sends it. No packages: a plain `fetch` to `https://api.resend.com/emails`, one request for each address.

| Setting on the site | What it is |
| --- | --- |
| `RESEND_API_KEY` | A Resend key that may send. |
| `INVITE_FROM` | The sender. Default `OpenCam <invite@opencam.studio>`. Its domain has to be checked in Resend. |
| `INVITE_SITE` | The address in the mail's link, `https://…`. Default: `https://` and `VERCEL_PROJECT_PRODUCTION_URL`, which Vercel sets (with system environment variables exposed, as is the default). |
| `LIVEKIT_API_KEY`, `LIVEKIT_API_SECRET` | The same as for `/api/join`. |

`GET /api/invite` answers `{"ready": true|false}` and nothing else.

```
POST /api/invite
Authorization: Bearer <pass>
Content-Type: application/json

{"c":"<the room link's code>","reply":"me@example.com","to":["sam@example.com"],"n":[0]}
```

- `c` is a version 3 or 4 code, the one link of a room, not expired. `to`: 1 to 10 addresses. `reply` (optional) becomes `reply_to` when it is one address. `n` (optional) says, for each address, which time round that person is on the room's list, and goes into their code. A `w` from an app from before 1.132 is not read. At most 4 KB.
- **The pass** is a JWT signed HS256 with `LIVEKIT_API_SECRET`: `{"iss": <API key>, "oc": "opencam invite mail", "body": <SHA-256 of the exact body, hex>, "exp": <at most 300 s from now>}`. OpenCam makes it good for 120 s. A LiveKit token has no `oc` and no `body`, and one with `video` in it is refused.
- **The mail** is the site's own words, the host's name from the code, and the link `<site>/j/<c>#i=<code>`, a code of its own for that address, with a Join button and the link as text. Nothing else from the request is in it. Each address gets its own mail.
- **Answers:** `200 {"sent": n}`, with `failed` (didn't go) and `unsure` (no clear answer from Resend: a timeout, 409 or 5xx) when not all went. When none went: `{"problem": …}` with `setup` (503), `link` (404), `expired` (410), `busy` (429), `refused` (400, 401, 413) or `failed` (502), and the same two lists.
- **Limits:** 30 mails an hour, counted in one copy's memory only. Resend's 100 a day on the free plan is the hard stop. Each mail has an `Idempotency-Key` made from the mail and the minute, so the same one twice in a minute is sent once. 10 s for one mail, 15 s for all of them. No address is stored or logged.

## Tokens

A LiveKit token is a JWT signed with HS256 by the API secret. `test/token.ts` makes them exactly as OpenCam should, and `src/server/livekit.ts` makes a short link's guest token the same way. The secret is kept in OpenCam (Keychain) and, for short links, in the site's settings. It never goes in a link, a page or a log.

| Claim | Host (OpenCam) | Guest |
| --- | --- | --- |
| `iss` | API key | API key |
| `sub` | `host` | `guest-` and 8 to 12 random letters and digits, new for each link |
| `name` | Ariel's first name | Left out: the guest types it, and the page sets it |
| `nbf` | now minus 10 s | now minus 10 s |
| `exp` | now plus 6 hours | now plus 14 days, so a guest can come back later to send what is left |
| `video.room` | the room | the same room |
| `video.roomJoin`, `canPublish`, `canSubscribe`, `canPublishData` | `true` | `true` |
| `video.canUpdateOwnMetadata` | | `true`, to set their own name |
| `video.canPublishSources` | | `["camera", "microphone", "screen_share"]` |

Room names are `oc-` and 16 random hex digits, one room per link. The host must be `host`: guest pages only take orders from that name, and the host page only counts `guest-…` names as guests, because OpenCam makes folders from them.

## Messages over the call

Data messages are JSON on the topic `oc`, sent reliably and only to who they are for. RPC timeouts are at least 8 seconds.

| Name | From, to | Kind | What it carries |
| --- | --- | --- | --- |
| `oc.hello` | guest to host | RPC | `Hello`: version, name, whether it can record, what it records, what it still has to send. Answer `HelloReply`: the part being recorded now (so a guest who joins or comes back mid-part starts at once) and whether the call has ended. |
| `oc.time` | host to guest | RPC | No payload. Answers the guest's clock, in ms. |
| `oc.record` | host to guest | RPC | `RecordOrder`: take, part, and an optional bitrate in kbit/s. Doing it twice for the same part is fine. |
| `oc.stop` | host to guest | RPC | `StopOrder`: take and part. |
| `started` | guest to host | data | A segment started: take, part, segment, `at` on the guest's clock, mime, width, height. |
| `stopped` | guest to host | data | A segment stopped: pieces and bytes in it, and why (empty when asked to). |
| `failed` | guest to host | data | The guest's browser couldn't record. |
| `progress` | guest to host | data | What the guest still has to send, at most every 2 s. |
| `ack` | host to guest | data | Keys of pieces OpenCam wrote. Sent in batches (100 ms or 100 keys). |
| `end` | host to guest | data | The call is over: send what is left, then leave. |
| `removed` | host to guest | data | This guest was taken out: send what is left, then leave. |
| `react` | both ways | data | `emoji`, one of `REACTIONS`. Anything else is ignored. |
| `mute` | host to guest | data | The host turned this guest's mic off. They are told, and can turn it on again. |
| `chat` | both ways | data | A message, up to 1,000 characters. The guest page makes its `http` and `https` addresses links (`src/guest/links.ts`), in text nodes and `<a>` elements, never HTML. From a guest: `to` is `all` or `host`. From the host: `name`, `text`, and `only` when it's for this guest alone. |
| `oc.full` | guest to host | byte stream | One piece of the guest's own recording. Its attributes are `ChunkInfo`, as text. |

A **segment** is one run of the guest's recorder. A part normally has one; it has more when the guest's page was reloaded or rejoined in the middle. Its pieces, joined in order, are one MP4 file. The last piece of a segment is always empty and has `final` set: browsers can hand over more after being asked to stop, so only that marker says a segment is complete. A piece's key is `take/part/segment/seq`.

## Messages between the host page and OpenCam

OpenCam sends with `window.opencam.receive(message)` and gets messages through the script message handler named `opencam`. `window.opencam.now()` is the page's clock, the one every `at` it sends is on.

From OpenCam:

| `type` | Fields | What it does |
| --- | --- | --- |
| `connect` | `url`, `token`, `camera`, `mic`, `fit`, `name` | Joins the call. `camera` is `{kind: "device", label, width, height, fps}` (the page asks for exactly that size), `{kind: "frames", url, fps, width, height}` (pictures OpenCam serves, one per request) or `{kind: "none"}`. `mic` is `{label}` or `null`. |
| `record` | `take`, `part`, `videoKbps` | Every guest starts recording this part. A new part stops the last one first. |
| `stop` | `take`, `part` | Every guest stops this part. |
| `ack` | `guest`, `key` | OpenCam wrote this piece. |
| `mute` | `mic`, `camera` | Mutes or unmutes Ariel's mic or camera in the call. |
| `devices` | `camera`, `mic` | The camera or mic changed, came on or went off during the call. Same shapes as in `connect`. |
| `volume` | `value`, `guest` | How loud guests play, 0 to 1. With `guest`, only that one, on top of the volume for all. |
| `fit` | `fit` | `cover` (fill the card) or `contain` (whole picture). |
| `places` | `places`, `round` | Where each guest is drawn: `{guest: {x, y, width, height}}`, as fractions of the page from its top left, filled, in circles with `round`. A guest without a place is not drawn and is still heard. The page is see-through between them. `null`: all in a grid. Sent again after the page loads again. |
| `screen` | `screen`: `{url, width, height, fps}` or `null` | What Ariel shares now, sent to the guests as a screen track of its own. The page gets each picture from `url`: 200 with a JPEG, or 204 when it's still the same. |
| `picture` | | There is a new picture at that `url`. OpenCam says so because a covered page's own timers are slowed down. |
| `face` | `guest`, `data` | The picture somebody at the door sent, base64. The page opens it, draws a new one at most 320 wide and answers `knock`. What isn't a small JPEG is ignored. OpenCam never opens a stranger's picture itself. |
| `let` | `guests` (`guest`, `visit`) | Everybody the host let in, and which visit of theirs, as one list each time. Sent before `connect` and with every change. `visit` is the call server's name for one connection: the same through a short drop, new after a longer one, a reload or another tab. Ariel's camera, mic and screen go only to who is here in that visit. Anybody else who is in the call is in `state` and nothing is taken from them, so OpenCam can have the call server let them go. |
| `remove` | `guest` | Takes one guest out. They are told, stop seeing and hearing the call, and send what is left. |
| `react` | `emoji`, `but` | Shows a reaction to every guest but `but`. |
| `hush` | `guest` or `null` | Turns the mic off for one guest, or for all. |
| `chat` | `to`, `but`, `name`, `text` | Writes to one guest, or to all but `but`. |
| `end` | | Ends the call (see step 8 above). |
| `leave` | | Leaves now. |

To OpenCam:

| `type` | What it says |
| --- | --- |
| `ready` | The page is loaded. Send `connect` after this. |
| `state` | The room (`idle`, `connecting`, `connected`, `reconnecting`, `disconnected`), each guest (name, camera, mic, whether they record, connection quality, `visit`), Ariel's mic and camera, and why it disconnected. Sent after every change, at most every 50 ms. |
| `clock` | `guest`, `offset`, `error`: host page time = guest time + offset, give or take error. |
| `guestRecording` | A guest's segment started: take, part, segment, `at` (on the host page's clock), `error`, mime, width, height. |
| `guestStopped` | A guest's segment stopped: pieces, bytes, why. |
| `full` | One piece of a guest's own recording: `guest`, `key`, the `ChunkInfo` fields, and `data` in base64. Write it, then `ack` it. |
| `backup` | One piece of the call quality copy this page records of a guest: take, part, segment, seq, final, mime, `at` (when the segment started, on the host page's clock), width, height, `data` in base64. No ack. Segments are counted for each guest while this page is open, so one who comes back in the same part gets a new one. |
| `react` | A guest sent a reaction: `guest`, `emoji`. |
| `knock` | How somebody who waits looks now: `guest`, and `picture`, a small JPEG in base64. |
| `levels` | How loud each guest is, 0 to 1, a few times a second while somebody can be heard. |
| `chat` | A guest wrote: `guest`, `to`, `text`. |
| `upload` | What a guest still has to send: pieces, bytes, and bytes sent so far. |
| `error` | `code` (`connect`, `camera`, `mic`, `record`, `guest-record`, `page`), a message, and the guest when it is about one. |

## What OpenCam does with the pieces

Suggested layout, inside the take:

```
guests/<guest>/full/<part>/<segment>/<seq>.part      while pieces come in
guests/<guest>/backup/<part>/<segment>/<seq>.part    the spare copy, same way
guests/<guest>/guest.json                            name, mime, size, the clock, every segment's at and error
```

- Take only what `readChunkAttributes` would take: the host page already drops anything else, but the names become paths, so check again in Swift (`take` matches `^[A-Za-z0-9._-]{1,120}$` and is not `.` or `..`; `guest` matches `^guest-[A-Za-z0-9_-]{1,40}$`; numbers are plain digits).
- What one guest can have the host page do at a time is in `src/core/limits.ts`: 12 pieces or 256 MB in memory, 40 notes of their recorder and 20 hellos in ten seconds. A piece has to say how big it is, up to 64 MB. LiveKit gives no size for 0 bytes, which the last piece of every recording has, so a piece without a size may only be empty. Chat is 1,000 characters and 20 lines in ten seconds, reactions 15 in five. OpenCam holds 64 pieces or 512 MB of a guest until they are on the disk. A page sends six pieces at once.
- Take pieces only from guests who were let in. A guest can put 100 GB in one take, and nothing is saved with less than 10 GB free.
- Write the piece, then send `ack`. Not before: the guest deletes a piece once it is acked. A piece that wasn't written gets no answer, and comes again after a while.
- A piece can come twice (after a reconnect). If that key is already on disk, don't write it again; just `ack` again.
- A segment is complete when it has every piece from 0 up to the empty `final` one. Join them in order into one file (`full/part<part>-<segment>.mp4`), then remux it with AVFoundation (passthrough) so it is a plain MP4 with its duration set. Remove the pieces only once the joined file opens and its size is the sum of the pieces.
- A segment that never got its final piece (the guest closed the tab for good) can still be joined from the pieces it has, up to the first gap: the recorder makes a key frame every two seconds, so what is there plays.
- Use the spare copy for any stretch the full copy doesn't cover.

## Lining a guest up with the take

1. **By clock.** `guestRecording.at` is when the guest's segment started, on the host page's clock, to within `error` ms (usually under 20). At the start of each part, OpenCam asks `window.opencam.now()` and notes its own clock just before and after, the same way, to put that on its own timeline.
2. **By sound.** Then fine tune within plus or minus a second by matching the guest's voice in their own file against the guest's voice as it came through the call (in the spare copy, or in Ariel's recording if it picked up the speakers).
3. **Drift.** Two computers' clocks and sound cards run at slightly different speeds. On parts longer than a few minutes, match by sound at the start and at the end, and stretch the guest's track by the difference (usually under 0.01%).

## Running the host page inside OpenCam

```swift
let config = WKWebViewConfiguration()
config.mediaTypesRequiringUserActionForPlayback = []          // guests play without a click
// Resources/Call: Bundle.main.resourceURL/Call in the app, the repo's folder under `swift run`.
config.setURLSchemeHandler(PageFiles(folder: callFolder), forURLScheme: "opencam-call")
config.userContentController.add(bridge, name: "opencam")      // messages to OpenCam arrive here
let web = WKWebView(frame: .zero, configuration: config)
web.uiDelegate = bridge                                        // grants camera and mic, below

// WebKit lets a page use the camera and mic only over https or from localhost. A page opened as a file is
// neither, so the app hands the files to WebKit itself, under the name localhost.
web.load(URLRequest(url: URL(string: "opencam-call://localhost/index.html")!))

func webView(_ webView: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin,
             initiatedByFrame frame: WKFrameInfo, type: WKMediaCaptureType) async -> WKPermissionDecision {
    frame.isMainFrame && origin.protocol == "opencam-call" && origin.host == "localhost" ? .grant : .deny
}

// Sending a message:
try await web.callAsyncJavaScript("window.opencam.receive(message)", arguments: ["message": message], contentWorld: .page)
```

- Keep the web view in a window and on screen (the guest card), even small: a hidden one gets its timers and drawing slowed, which stalls the spare copy.
- OpenCam already has the camera open at its own size. macOS lets the page open the same camera at the same time; `connect` passes OpenCam's size so the page asks for exactly that and the camera is not switched to another format mid-take.
- For `{kind: "frames"}`, serve pictures from a `WKURLSchemeHandler` and answer with `Access-Control-Allow-Origin: *`.
- Pieces come as base64 in script messages, about 2 MB every 2 seconds per guest at 1080p. Decode and write them off the main thread.
- `scripts/bundle.sh` copies `Resources/Call` into the app, the way it copies `Resources/Room`.

## Browsers

| Guest's browser | In the call | Full quality copy |
| --- | --- | --- |
| Chrome or Edge on a Mac or Windows | Yes | MP4, H.264 and AAC |
| Safari 15 and up, on a Mac or iPhone | Yes | MP4, H.264 and AAC |
| Chrome on Linux | Yes | MP4, H.264 and Opus (Linux Chrome has no AAC) |
| Firefox | Yes | No (Firefox makes no MP4): only the spare copy |

The page names H.264 before plain `video/mp4`, because Chrome picks VP9 for plain MP4. Bitrate goes with the camera's size: 12 Mbit/s above 1080p, 6 at 1080p, 3.5 at 720p, 2 below, unless `record` says otherwise.

Sending is paced so the call stays smooth: it starts at 3 Mbit/s, goes up a quarter after 20 seconds of an excellent connection, halves on a poor one, and stays between 0.5 and 25 Mbit/s. Once the call has ended there is no limit.

## Cost on LiveKit Cloud's free plan

The free plan (as of December 2026) gives 5,000 participant minutes and 50 GB of data a month. A two person hour is 120 participant minutes. The guest's full copy at 1080p is about 2.8 GB an hour and goes through LiveKit, on top of the call video both ways, so an hour of a two person call at 1080p is roughly 7 GB. A shared screen adds up to 2.7 GB an hour, and far less when it's mostly still. Data runs out first: about 7 hours of calls a month. These are worked out from the bitrates, not measured. A lower `videoKbps` in `record` stretches it. Check the LiveKit dashboard after the first real call.

## Building and testing

```
npm ci
npm run check        # types
npm run test:unit    # 80 tests, no browser
npm run build        # dist/site (guest page), dist/vercel (short links) and dist/host (host page)
npm run test:e2e     # real Chrome and a LiveKit server on this computer
npm run build -- --app   # also copies the host and guest pages into ../Resources/Call
npm run build -- --check # fails if ../Resources/Call is not what this folder builds
```

The end to end tests need Google Chrome and `livekit-server` (from [LiveKit's releases](https://github.com/livekit/livekit/releases)) on the PATH, or `LIVEKIT_SERVER` set to it. They start both themselves. Chrome runs headless, with a fake camera and mic, and muted: nothing plays out loud.

Six tests run at a time, in rooms of their own on the same two servers. A test that depends on real time is tagged `@alone` and runs by itself after the others; to run it without the others: `npx playwright test --project alone --no-deps`. If another test fails first, it is listed as "did not run".

The page server is on port 4173 and LiveKit on 7880 to 7882. A server already on those ports is used as it is, even one from another copy of this folder. To run beside another run, pick free ports: `TEST_PAGE_PORT=4273 TEST_CALL_PORT=7990 npm run test:e2e` (LiveKit takes the port you give and the two after it).

After changing anything in `src/host` or `src/core`, run `npm run build -- --app` and commit `Resources/Call` with it, so the app builds without Node. `npm test` fails when that was forgotten.

## Publishing the guest page

The page has no analytics, no cookies and no third party scripts, and sends its address to no one (`no-referrer`). Nothing publishes it by itself: it goes online only when someone deploys it.

**The page first, then the app.** An OpenCam that asks about a guest at every return needs a page that knows this. The page from before it tells a guest who came back that they were removed, and stops their recording. So put the new page online before you install the app. The new page works with the app from before too.

**Short links, on Vercel.** Deploy the folder `dist/vercel` as it is (no build step, no packages): the page in `j/`, the function in `api/join.mjs`, and `vercel.json`, which sends `/j/<code>` to the page and sets the headers. Then give the project three environment variables: `LIVEKIT_URL` (`wss://<project>.livekit.cloud`), `LIVEKIT_API_KEY` and `LIVEKIT_API_SECRET`, the secret as Sensitive. Until they are set, short links say the site isn't set up. OpenCam needs the site's address (`https://<site>.vercel.app`) and the same key and secret.

**Long links** need only the page: `dist/site` works on any static host. Nothing publishes it: OpenCam's own links are short links, on Vercel.

## Still to check on a Mac

- AVFoundation opens a guest's file from Chrome on a Mac (H.264 and AAC), and from Chrome on Linux (H.264 and Opus in MP4).
- Safari as a guest hands over a piece every two seconds (not only at the end), and a segment cut short still plays.
- The host page in a `WKWebView`: the camera and mic permission is granted without a prompt, guests play with sound, and the spare copy's pieces arrive.
- The same camera open in OpenCam and in the host page at once, while recording, without the picture changing format. If it changes, use `{kind: "frames"}` instead.
- The host page's mic, with echo cancellation on for the call, leaves OpenCam's own recording of the same mic as it was (same level, no ducking). If not, turn echo cancellation off in `openMic` and ask Ariel to wear headphones.

## Trying it before the page is online

`npm run build && node test/serve.mjs` serves the guest page at `http://127.0.0.1:4173/guest/`, which a browser on the same Mac treats as secure, so camera and mic work. A long link made with that address joins the same call, which is enough to try everything with a second browser window on one Mac. It also serves short links at `http://127.0.0.1:4173/j/<code>`, the way Vercel would, with `/api/join` set up for `livekit-server --dev` (key `devkey`, secret `secret`), or for the server in `LIVEKIT_URL`, `LIVEKIT_API_KEY` and `LIVEKIT_API_SECRET` when they are set.
