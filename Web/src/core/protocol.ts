// Everything the guest page, the host page and OpenCam say to each other. Three hops:
//
// - The link: what the guest page reads after `#` in its address.
// - The call: the guest page and the host page, over LiveKit (RPC, data messages and byte streams).
// - The bridge: the host page and OpenCam's Swift code, inside the app's window.
//
// Times are milliseconds on the sender's own clock, `now()` below. Only the host page turns a
// guest's time into its own, with the offset its clock checks measured. docs/features/recording/guests.md
// has the whole design; README.md in this folder has the messages as a table.

/** Bump when a message changes in a way an older page can't read. */
export const VERSION = 1;
/** The newest link this page reads. 2: it is for one email, and whoever opens it waits until the host lets them in. 3: one link for everybody, and each of them waits at the door (door.ts). */
export const LINK_VERSION = 3;

/** Milliseconds since 1970, from the page's steady clock, with fractions. */
export function now(): number {
  return performance.timeOrigin + performance.now();
}

// ---------------------------------------------------------------- The link

export interface Invite {
  /** The call server, `wss://…`. */
  url: string;
  /** The guest's LiveKit token. */
  token: string;
  /** The host's first name, shown to the guest. Can be empty. */
  host: string;
  /** The check of the email the link is for (email.ts). Missing: whoever has the link comes straight in. */
  check?: string;
  /** The one link of a room: the call's room. `token` only opens the door then, and the host lets each one in. */
  room?: string;
}

/** `setup`: the site's call settings are missing. `offline`: the site couldn't be asked about a short link. */
export type InviteProblem = 'closed' | 'missing' | 'version' | 'server' | 'token' | 'expired' | 'setup' | 'offline';

/** A short link's code: `/j/<code>`, anywhere in the path. */
export function shortCode(path: string): string | null {
  return /\/j\/([A-Za-z0-9_-]{20,200})\/?$/.exec(path)?.[1] ?? null;
}

/** A call's room, as OpenCam names it. */
export const ROOM = /^oc-[0-9a-f]{16}$/;

/** Everybody with a long link is this at the door, until OpenCam gives them a name of their own. Never let in under this one. */
export const DOOR_IDENTITY = 'guest-door';

/** A door is `<call room>-<link id>`. true: `door` is one of this room's. */
export function linkOf(door: string, room: string): boolean {
  return door.length === room.length + 9 && door.startsWith(`${room}-`) && /^[A-Za-z0-9_-]{8}$/.test(door.slice(room.length + 1));
}

/** Whether a short link's code is the one link of a room, version 3. The site checks the rest. */
export function codeForAll(code: string): boolean {
  // Its first byte is 3: six bits of 0, then 11.
  return /^A[w-z0-9_-]/.test(code) || /^B[A-P][A-Za-z0-9_-]{41,}$/.test(code);
}

/** Reads `#v=1&u=…&t=…&h=…`, `v=2` with `&c=…`, or `v=3` with `&r=…`. */
export function parseInvite(fragment: string, at = Date.now()): Invite | { problem: InviteProblem } {
  const params = new URLSearchParams(fragment.replace(/^#/, ''));
  const url = params.get('u') ?? '', token = params.get('t') ?? '';
  if (!url || !token) return { problem: 'missing' };
  const version = Number(params.get('v') ?? '1');
  if (!Number.isInteger(version) || version > LINK_VERSION) return { problem: 'version' };
  if (!serverAllowed(url)) return { problem: 'server' };
  const claims = readToken(token);
  if (!claims) return { problem: 'token' };
  if (claims.expires !== undefined && claims.expires < at) return { problem: 'expired' };
  const host = (params.get('h') ?? '').trim().slice(0, 40), check = params.get('c') ?? '';
  if (version < 2) return { url, token, host };
  if (version === 3) {
    const room = params.get('r') ?? '';
    return ROOM.test(room) && linkOf(claims.room, room) && claims.identity === DOOR_IDENTITY ? { url, token, host, room } : { problem: 'token' };
  }
  return /^[0-9a-f]{4}$/.test(check) ? { url, token, host, check } : { problem: 'token' };
}

/** What goes after `#` in a guest link. The app makes these; this is here for tests and for reading. */
export function inviteFragment(invite: Invite): string {
  const params = new URLSearchParams({ v: invite.room ? '3' : invite.check ? '2' : '1', u: invite.url, t: invite.token });
  if (invite.host) params.set('h', invite.host);
  if (invite.check) params.set('c', invite.check);
  if (invite.room) params.set('r', invite.room);
  return params.toString();
}

/** Only `wss://`, or `ws://` to this same computer for tests. */
export function serverAllowed(url: string): boolean {
  try {
    const u = new URL(url);
    if (u.protocol === 'wss:') return true;
    return u.protocol === 'ws:' && (u.hostname === 'localhost' || u.hostname === '127.0.0.1');
  } catch {
    return false;
  }
}

export interface TokenClaims {
  identity: string;
  room: string;
  name?: string;
  /** Milliseconds since 1970. */
  expires?: number;
}

/** What a LiveKit token says about itself. It is not checked here: the call server does that. */
export function readToken(token: string): TokenClaims | null {
  const parts = token.split('.');
  if (parts.length !== 3) return null;
  try {
    const json = JSON.parse(base64UrlDecode(parts[1]));
    const identity = typeof json.sub === 'string' ? json.sub : '';
    const room = typeof json.video?.room === 'string' ? json.video.room : '';
    if (!identity || !room) return null;
    return {
      identity,
      room,
      name: typeof json.name === 'string' ? json.name : undefined,
      expires: typeof json.exp === 'number' ? json.exp * 1000 : undefined,
    };
  } catch {
    return null;
  }
}

export function base64UrlDecode(text: string): string {
  const b64 = text.replace(/-/g, '+').replace(/_/g, '/') + '==='.slice((text.length + 3) % 4);
  const bytes = Uint8Array.from(atob(b64), (c) => c.charCodeAt(0));
  return new TextDecoder().decode(bytes);
}

// ---------------------------------------------------------------- The call

export const HOST_IDENTITY = 'host';

/** Guests are `guest-` and a few letters the app picks. OpenCam names a folder after it, so nothing else counts. */
export function guestAllowed(identity: unknown): identity is string {
  return typeof identity === 'string' && /^guest-[A-Za-z0-9_-]{1,40}$/.test(identity);
}
/** Data messages, JSON, both ways. */
export const TOPIC = 'oc';
/** Byte streams: the guest's own recording, one chunk each. */
export const TOPIC_FULL = 'oc.full';

export const RPC = {
  /** Host to guest: what time is it on your clock? Answers `now()` as text. */
  time: 'oc.time',
  /** Host to guest: record this part. Payload `RecordOrder`. */
  record: 'oc.record',
  /** Host to guest: stop that part. Payload `StopOrder`. */
  stop: 'oc.stop',
  /** Guest to host: here I am. Payload `Hello`, answer `HelloReply`. */
  hello: 'oc.hello',
} as const;

export interface RecordOrder {
  /** The take, as OpenCam names it. Opaque here. */
  take: string;
  /** Which part of the take: a part ends when the take pauses or stops. */
  part: number;
  /** Bitrate of the guest's own copy, in kbit/s. The guest picks one for its size when missing. */
  videoKbps?: number;
}

export interface StopOrder {
  take: string;
  part: number;
}

export interface Hello {
  version: number;
  name: string;
  /** Whether this browser can make the full quality copy (an MP4). */
  canRecord: boolean;
  /** What it records, like `video/mp4;codecs=avc1,mp4a.40.2`. Empty when it can't. */
  mime: string;
  /** What it still has to send from before. */
  pending: { chunks: number; bytes: number };
}

export interface HelloReply {
  version: number;
  /** The part being recorded now, so a guest who joins or comes back mid-part starts at once. */
  recording: RecordOrder | null;
  /** True once the host ended the call: the guest only sends what is left. */
  ended: boolean;
  /** True when the host took this guest out. */
  removed?: boolean;
  /** True when this OpenCam has a chat. An older one doesn't say. */
  chat?: boolean;
  /** True when it takes reactions. */
  react?: boolean;
  /** True when the host didn't let this visit in: the call server ends it in a moment, and the guest asks at the door. */
  waits?: boolean;
}

/** What a guest tells the host, as a data message. */
export type GuestNote =
  | { t: 'started'; take: string; part: number; segment: number; at: number; mime: string; width: number; height: number }
  | { t: 'stopped'; take: string; part: number; segment: number; at: number; chunks: number; bytes: number; why: string }
  | { t: 'failed'; take: string; part: number; why: string }
  | { t: 'progress'; chunks: number; bytes: number; sent: number }
  /** Something they wrote. Guests write only to the host, and OpenCam passes on what is for everyone. */
  | { t: 'chat'; to: ChatTo; text: string }
  /** One of `REACTIONS`. */
  | { t: 'react'; emoji: string };

/** What can be sent as a reaction. The same list is in OpenCam (`Reaction.all`). */
export const REACTIONS = ['👍', '👏', '😂', '❤️', '🎉', '🔥'];

/** Everyone in the call, or only the host. */
export type ChatTo = 'all' | 'host';

export const CHAT_MOST = 1000;

/** What somebody wrote, as plain text. null: nothing worth sending. */
export function chatText(value: unknown): string | null {
  if (typeof value !== 'string') return null;
  // No control characters, and none that turn the writing direction around.
  const text = value.replace(/[\u0000-\u0009\u000b-\u001f\u007f\u202a-\u202e\u2066-\u2069]/g, ' ').trim();
  return text ? [...text].slice(0, CHAT_MOST).join('') : null;
}

/** What the host tells a guest, as a data message. */
export type HostNote =
  | { t: 'ack'; keys: string[] }
  /** The host ended the call for everyone. `open`: they left, and the room and its links stay. */
  | { t: 'end'; open?: boolean }
  /** The host took this guest out. They still send what they have. */
  | { t: 'removed' }
  /** Somebody wrote this. `only`: just for you. */
  | { t: 'chat'; name: string; text: string; only: boolean }
  /** The host turned this guest's mic off. They can turn it on again. */
  | { t: 'mute' }
  | { t: 'react'; emoji: string };

/**
 * One piece of a guest's own recording. A segment is one run of the guest's recorder: normally a
 * part has one, and it has more when the guest's page was reloaded or rejoined in the middle.
 * Pieces of a segment in order, joined, are one MP4 file.
 */
export interface ChunkInfo {
  take: string;
  part: number;
  segment: number;
  seq: number;
  /** The last piece of its segment. */
  final: boolean;
  mime: string;
  /** When the segment started, on the guest's clock. */
  at: number;
}

export function chunkKey(c: Pick<ChunkInfo, 'take' | 'part' | 'segment' | 'seq'>): string {
  return `${c.take}/${c.part}/${c.segment}/${c.seq}`;
}

/** Byte stream attributes are text only. */
export function chunkAttributes(c: ChunkInfo): Record<string, string> {
  return {
    take: c.take,
    part: String(c.part),
    segment: String(c.segment),
    seq: String(c.seq),
    final: c.final ? '1' : '0',
    mime: c.mime,
    at: String(c.at),
  };
}

const TAKE = /^[A-Za-z0-9._-]{1,120}$/;

export function takeAllowed(take: unknown): take is string {
  return typeof take === 'string' && TAKE.test(take) && take !== '.' && take !== '..';
}

function count(text: string | undefined, max: number): number | null {
  if (text === undefined || !/^\d{1,9}$/.test(text)) return null;
  const n = Number(text);
  return n <= max ? n : null;
}

/** Checks what a guest sent. Anything odd is dropped: OpenCam turns these into file names. */
export function readChunkAttributes(a: Record<string, string> | undefined): ChunkInfo | null {
  if (!a || !takeAllowed(a.take)) return null;
  const part = count(a.part, 100_000), segment = count(a.segment, 10_000), seq = count(a.seq, 10_000_000);
  const at = Number(a.at);
  if (part === null || segment === null || seq === null || !Number.isFinite(at)) return null;
  if (a.final !== '0' && a.final !== '1') return null;
  const mime = typeof a.mime === 'string' && a.mime.length <= 120 && /^video\/mp4/.test(a.mime) ? a.mime : null;
  if (!mime) return null;
  return { take: a.take, part, segment, seq, final: a.final === '1', mime, at };
}

/** A whole chunk is at most this big. A two second chunk at 20 Mbit/s is 5 MB. */
export const MAX_CHUNK_BYTES = 64 * 1024 * 1024;

// ---------------------------------------------------------------- The bridge

/** Where the host page gets the picture it sends to the guests. */
export type CameraSource =
  /** A camera, picked by its name. With width, height and fps, the page asks for exactly the size OpenCam set. */
  | { kind: 'device'; label?: string; width?: number; height?: number; fps?: number }
  /** Pictures OpenCam serves at `url`, one JPEG or PNG per request. */
  | { kind: 'frames'; url: string; fps?: number; width?: number; height?: number }
  | { kind: 'none' };

/** The screen, window or app the host shares. OpenCam serves its picture at `url`, and answers 204 while it is the same as last time. */
export interface ScreenSource {
  share?: string;
  url: string;
  width: number;
  height: number;
  fps: number;
}

export interface MicSource {
  /** A mic, picked by its name. The system's mic when missing or not found. */
  label?: string;
}

export interface Place {
  x: number;
  y: number;
  width: number;
  height: number;
}

/** What OpenCam tells the host page, with `window.opencam.receive(message)`. */
export type FromApp =
  | { type: 'connect'; url: string; token: string; camera: CameraSource; mic: MicSource | null; fit?: Fit; name?: string }
  | { type: 'record'; take: string; part: number; videoKbps?: number }
  | { type: 'stop'; take: string; part: number }
  | { type: 'ack'; guest: string; key: string }
  | { type: 'mute'; mic?: boolean; camera?: boolean }
  /** The host's camera or mic changed, came on or went off during the call. */
  | { type: 'devices'; camera: CameraSource; mic: MicSource | null }
  /** How loud the host hears one guest, or everyone when `guest` is missing. It changes no recording. */
  | { type: 'volume'; value: number; guest?: string }
  /** Turns the mic off for one guest, or for everyone when null. */
  | { type: 'hush'; guest: string | null }
  | { type: 'fit'; fit: Fit }
  /** Where to draw each guest, as fractions of the page from its top left, and in circles or not. Whoever has no place is not drawn and is heard all the same. null: all of them in a grid. */
  | { type: 'places'; places: Record<string, Place> | null; round: boolean }
  /** What the host shares now, sent to the guests as a picture of its own. null: nothing. */
  | { type: 'screen'; screen: ScreenSource | null }
  /** There is a new picture of it. OpenCam says so, as a covered page's own timers are slowed down. */
  | { type: 'picture' }
  /** Passes on what somebody wrote. `to`: one guest, or everyone when null. `but`: whoever wrote it has it already. */
  | { type: 'chat'; to: string | null; but?: string; name: string; text: string }
  /** Shows a reaction to every guest. `but`: whoever sent it shows it already. */
  | { type: 'react'; emoji: string; but?: string }
  /** Everybody the host let in, and which visit of theirs (`GuestState.visit`), as one list each time. Nobody else gets anything of the host, and nothing is taken from them. */
  | { type: 'let'; guests: Visit[] }
  /** Takes one guest out. What they recorded keeps coming. */
  | { type: 'remove'; guest: string }
  /** The call is over: guests are told, the host's camera and mic stop, and what guests still have keeps coming. */
  | { type: 'end'; open?: boolean }
  /** What somebody at the door sent as their picture, base64. The page makes a picture of its own from it, and answers `knock`. */
  | { type: 'face'; guest: string; data: string }
  /** Leave the call now. */
  | { type: 'leave'; open?: boolean };

export type Fit = 'cover' | 'contain';

export type RoomState = 'idle' | 'connecting' | 'connected' | 'reconnecting' | 'disconnected';

export interface GuestState {
  identity: string;
  name: string;
  camera: boolean;
  mic: boolean;
  /** Whether the guest's browser makes the full quality copy. */
  canRecord: boolean;
  /** `poor` once their connection has been weak for a while (quality.ts), else `good`. */
  quality: string;
  /** The call server's own name for this time they came. */
  visit: string;
}

/** One time a guest came. The call server's name for it stays through a short drop, and is new after a reload, in another tab or after a longer drop. */
export interface Visit {
  guest: string;
  visit: string;
}

/** OpenCam's list, checked. */
export function readVisits(list: unknown): Map<string, string> {
  const all = Array.isArray(list) ? (list as Partial<Visit>[]) : [];
  return new Map(all.filter((v) => guestAllowed(v?.guest) && v.guest !== DOOR_IDENTITY && typeof v.visit === 'string').map((v) => [v.guest!, v.visit!]));
}

/**
 * Who gets the host's picture, sound and screen: whoever is here in the visit that was let in, without who was taken out.
 * LiveKit's track permissions go by name, so a name is only on the list while that visit is here.
 */
export function whoSees(allowed: ReadonlyMap<string, string>, removed: ReadonlySet<string>, here: Iterable<Visit>): { participantIdentity: string; allowAll: true }[] {
  return [...here]
    .filter((v) => guestAllowed(v.guest) && allowed.get(v.guest) === v.visit && !removed.has(v.guest))
    .map((v) => ({ participantIdentity: v.guest, allowAll: true }));
}

/** Somebody who opened their link and asks to come in. */
export interface KnockState {
  identity: string;
  name: string;
  /** Made from the email they typed (email.ts). Empty until their page has said it. */
  proof: string;
  /** The call server's own name for this time they came: a quick return is a new visit. */
  visit: string;
}

/** Where a waiting guest's page puts its proof: a LiveKit attribute of theirs. */
export const PROOF = 'proof';

/** The room's LiveKit metadata once the host closed it for good. */
export function roomClosed(metadata: string | undefined): boolean {
  try {
    return JSON.parse(metadata || '{}')?.closed === true;
  } catch {
    return false;
  }
}

/** What the host page tells OpenCam, through `window.webkit.messageHandlers.opencam`. */
export type ToApp =
  | { type: 'ready'; version: number }
  | { type: 'state'; room: RoomState; guests: GuestState[]; waiting: KnockState[]; mic: boolean; camera: boolean; why?: string }
  /** How the guest's clock relates to this page's: host time = guest time + offset, give or take error. */
  | { type: 'clock'; guest: string; offset: number; error: number }
  /** A guest's recorder started a segment. `at` is on this page's clock. */
  | { type: 'guestRecording'; guest: string; take: string; part: number; segment: number; at: number; error: number; mime: string; width: number; height: number }
  | { type: 'guestStopped'; guest: string; take: string; part: number; segment: number; chunks: number; bytes: number; why: string }
  /** One chunk of a guest's own recording. Write it, then answer `ack` with its key. */
  | ({ type: 'full'; guest: string; key: string; data: string } & ChunkInfo)
  /** One chunk of the call quality copy this page records of a guest. `at` is on this page's clock. */
  | { type: 'point'; guest: string; visit: string; share: string; x: number; y: number; click: boolean }
  | { type: 'screenPreview'; guest: string; picture: string }
  | { type: 'backup' | 'screenPiece'; guest: string; take: string; part: number; segment: number; seq: number; final: boolean; mime: string; at: number; width: number; height: number; data: string }
  /** What a guest still has to send. */
  | { type: 'upload'; guest: string; chunks: number; bytes: number; sent: number }
  /** A guest wrote something. */
  | { type: 'chat'; guest: string; to: ChatTo; text: string }
  /** How loud each guest is now, 0 to 1. Sent a few times a second while somebody can be heard. */
  | { type: 'levels'; levels: Record<string, number> }
  /** How somebody who waits looks now: a small JPEG, base64. */
  | { type: 'knock'; guest: string; picture: string }
  /** A guest sent a reaction. */
  | { type: 'react'; guest: string; emoji: string }
  | { type: 'error'; code: string; message: string; guest?: string }
  | { type: 'log'; message: string };
