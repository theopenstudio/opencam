import { POINT, position } from '../core/pointer.ts';
// The guest page: what someone opens from a link to be on a call with an OpenCam user.
//
// The guest sees and hears the host. While the host records, this page records the guest's own camera
// and mic here, at full quality, and sends the pieces to the host as they talk. Pieces wait on this
// device until the host has them, so a reload or a dropped call loses nothing.

import { DisplayShare } from './display.ts';
import {
  ConnectionError,
  ConnectionErrorReason,
  ConnectionState,
  DisconnectReason,
  Room,
  RoomEvent,
  RpcError,
  Track,
  LocalAudioTrack,
  type LocalTrack,
  LocalVideoTrack,
  VideoPresets,
  isBrowserSupported,
  type RemoteParticipant,
  type RemoteTrack,
  type RemoteTrackPublication,
  type TrackPublication,
  type Participant,
} from 'livekit-client';
import {
  HOST_IDENTITY,
  MAX_CHUNK_BYTES,
  RPC,
  TOPIC,
  TOPIC_FULL,
  VERSION,
  chunkAttributes,
  chunkKey,
  inviteFragment,
  now,
  parseInvite,
  readToken,
  shortCode,
  takeAllowed,
  type GuestNote,
  type Hello,
  chatText,
  REACTIONS,
  type ChatTo,
  type HelloReply,
  PROOF,
  roomClosed,
  type HostNote,
  codeForAll,
  DOOR_IDENTITY,
  type Invite,
  type InviteProblem,
  type RecordOrder,
  type StopOrder,
} from '../core/protocol.ts';
import { FACE, KEEP, keepIdentity, MAIL, passIdentity, readDoorAnswer, readDoorReply } from '../core/door.ts';
import { cleanEmail, emailCheck, emailProof } from '../core/email.ts';
import { pickMime, videoBitrate } from '../core/recorder.ts';
import { openStore, type Store, type Stored } from '../core/store.ts';
import { Uploader, type Progress } from '../core/uploader.ts';
import { smallFace } from './face.ts';
import { links } from './links.ts';
import { awake, isPhone, wholeScreen, wirePhone } from './phone.ts';
import { GuestRecorder } from './recorder.ts';

// ---------------------------------------------------------------- Page helpers

const $ = <T extends HTMLElement = HTMLElement>(id: string): T => document.getElementById(id) as T;

/** With `?debug` in the address, the page says what it does in the browser's console. */
const debugging = new URLSearchParams(location.search).has('debug');
function log(...what: unknown[]): void {
  if (debugging) console.log('[opencam]', ...what);
}

/** The code of an emailed invite, after `#i=`. It is only ever sent to the site, which made it. */
const invitation = new URLSearchParams(location.hash.slice(1)).get('i') ?? '';

type Screen = 'lobby' | 'call' | 'message';
function show(screen: Screen): void {
  for (const s of ['lobby', 'call', 'message'] as Screen[]) $(s).hidden = s !== screen;
  document.body.classList.toggle('in-call', screen === 'call');
  // Safari's own bars take their colour from the page.
  document.documentElement.classList.toggle('dark', screen === 'call');
  document.querySelector('meta[name="theme-color"]')?.setAttribute('content', screen === 'call' ? '#0b0d12' : '#0b5f95');
}

function size(bytes: number): string {
  if (bytes < 1e6) return `${Math.max(1, Math.round(bytes / 1e3))} KB`;
  if (bytes < 1e9) return `${(bytes / 1e6).toFixed(bytes < 1e7 ? 1 : 0)} MB`;
  return `${(bytes / 1e9).toFixed(1)} GB`;
}

function remember(key: string, value?: string): string | null {
  try {
    if (value !== undefined) localStorage.setItem(key, value);
    return localStorage.getItem(key);
  } catch {
    return null;
  }
}

function tell(title: string, text: string, action?: { label: string; run: () => void }): void {
  $('message-title').textContent = title;
  $('message-text').textContent = text;
  $('message-text').hidden = !text;
  const button = $<HTMLButtonElement>('message-action');
  button.hidden = !action;
  if (action) {
    button.textContent = action.label;
    button.onclick = action.run;
  }
  show('message');
  updateSending();
}

// ---------------------------------------------------------------- State

const page = {
  invite: null as Invite | null,
  host: 'The host',
  room: null as Room | null,
  /** The one link of a room: they wait here, in a room of its own, and `room` is empty meanwhile. */
  door: null as Room | null,
  /** The link stopped working while they waited. */
  shut: false,
  roomName: '',
  identity: '',
  store: null as Store | null,
  uploader: null as Uploader | null,
  mime: pickMime(),
  camera: null as MediaStreamTrack | null,
  mic: null as MediaStreamTrack | null,
  recording: null as null | {
    order: RecordOrder;
    segment: number;
    recorder: GuestRecorder;
    at: number;
    mime: string;
    chunks: number;
    bytes: number;
    /** When it last handed over something. */
    heard: number;
    /** The camera lay on its side when it began. null: its picture isn't there yet. */
    wide: boolean | null;
  },
  /** The part the host records, also while this page can't: after a phone was locked it goes on in a new piece. */
  due: null as RecordOrder | null,
  /** The host ended the call. */
  ended: false,
  /** The room was closed for good, and not only left. */
  closed: false,
  /** In the room, and not let in yet: the host sees them, and they see and hear nothing. */
  waiting: false,
  /** This visit came with the pass from before, and waits since OpenCam took that away. */
  wasPutBack: false,
  /** Was let in once. */
  inside: false,
  /** What they show OpenCam: the email they typed is the one the link is for. */
  proof: '',
  /** What the site sealed for the host, shown at the door. */
  mail: '',
  /** The invite's code is good: no email is asked for. */
  invited: false,
  /** The host is gone, and didn't come back in time. */
  gone: false,
  /** The host took this guest out. */
  removed: false,
  goneTimer: null as ReturnType<typeof setTimeout> | null,
  /** Which of their own devices are off. */
  off: { camera: false, mic: false },
  /** Which of their devices stopped, and didn't open again. */
  lost: { camera: false, mic: false },
  /** How often in a row a recorder gave nothing. */
  mute: 0,
  /** The take this guest was told is being recorded. */
  told: '',
  /** This link was opened on another device, and the call is there now. */
  elsewhere: false,
  /** A device is being swapped. */
  swapping: false,
  /** The guest left. */
  left: false,
  /** Joined at least once; the next joins are rejoins. */
  joined: false,
  progress: { chunks: 0, bytes: 0, sent: 0 } as Progress,
  wakeLock: null as { release(): Promise<void> } | null,
  meter: null as null | { context: AudioContext; frame: number },
};

// For tests: what the page is doing, read only.
Object.defineProperty(window, '__guest', {
  value: {
    get state() {
      return {
        joined: page.joined,
        connected: page.room?.state === ConnectionState.Connected,
        recording: page.recording ? { ...page.recording.order, segment: page.recording.segment } : null,
        progress: page.progress,
        ended: page.ended,
        gone: page.gone,
        removed: page.removed,
        left: page.left,
        waiting: page.waiting,
        closed: page.closed,
        mime: page.mime,
      };
    },
  },
});

// ---------------------------------------------------------------- Start

const problems: Record<InviteProblem | 'busy', [string, string]> = {
  closed: ['Client room closed', 'Check the agreed hours and time zone with your host. They must be in the room with the current link.'],
  missing: ['This link is not complete', 'Part of the link is missing. Ask for it again, and open all of it.'],
  version: ['This link is newer than this page', 'Reload the page. If you still see this, ask for a new link.'],
  server: ['This link does not look right', 'Ask for a new link.'],
  token: ['This link does not look right', 'Part of the link is missing. Ask for it again, and open all of it.'],
  expired: ['This link has expired', 'Ask for a new one.'],
  setup: ["This link isn't set up yet", 'Let the host know: the site still needs its settings.'],
  offline: ["Couldn't open this link", 'Check your connection, then try again.'],
  busy: ["Couldn't open this link", 'A lot of people are opening it. Wait a minute, then try again.'],
};

/** A long link carries everything after `#`. A short one, `/j/<code>`, is checked by the site, which answers the same. */
async function readInvite(): Promise<Invite | { problem: InviteProblem | 'busy' }> {
  const code = shortCode(location.pathname);
  if (!code) return parseInvite(location.hash);
  if (codeForAll(code)) return askSite(code);
  let reply: { url?: unknown; token?: unknown; host?: unknown; check?: unknown; problem?: unknown };
  try {
    const response = await fetch(`/api/join?c=${encodeURIComponent(code)}`, { cache: 'no-store', credentials: 'omit' });
    reply = await response.json();
  } catch {
    return { problem: 'offline' };
  }
  if (typeof reply?.url === 'string' && typeof reply.token === 'string') {
    return parseInvite('#' + inviteFragment({ url: reply.url, token: reply.token, host: typeof reply.host === 'string' ? reply.host : '', check: typeof reply.check === 'string' ? reply.check : undefined }));
  }
  return { problem: reply?.problem === 'expired' ? 'expired' : reply?.problem === 'setup' ? 'setup' : 'token' };
}

/** The one link of a room. The site answers with a pass for the door, and with what gives this browser the same name there again. */
async function askSite(code: string): Promise<(Invite & { room: string }) | { problem: InviteProblem | 'busy' }> {
  let reply: { problem?: unknown };
  const stop = new AbortController(), late = setTimeout(() => stop.abort(), 15_000);
  try {
    // Never in the address: only in what is sent.
    const response = await fetch('/api/join', {
      method: 'POST',
      headers: { 'content-type': 'application/json' },
      body: JSON.stringify({
        c: code,
        keep: page.invite?.room ? kept(page.invite.room) : keptFor(code),
        email: cleanEmail($<HTMLInputElement>('email').value) ?? undefined,
        invite: invitation || undefined,
      }),
      cache: 'no-store',
      credentials: 'omit',
      signal: stop.signal,
    });
    reply = await response.json();
  } catch {
    return { problem: 'offline' };
  } finally {
    clearTimeout(late);
  }
  const good = readDoorReply(reply);
  if (good) {
    keep(good.invite.room, good.keep);
    // For the pass that came with it: it is sealed for that name at the door.
    page.mail = good.mail ?? '';
    page.invited = !!good.invited;
    return good.invite;
  }
  const why = reply?.problem;
  return { problem: why === 'closed' || why === 'expired' || why === 'setup' || why === 'busy' ? why : 'token' };
}

/** What gives this browser the same name at the door again. It says nothing about the person, and lets nobody in. */
const keeps = new Map<string, string>();
function keep(room: string, value: string): void {
  keeps.set(room, value);
  remember(`oc.keep|${room}`, value);
}
function kept(room: string): string | undefined {
  const value = keeps.get(room) ?? remember(`oc.keep|${room}`);
  return value && keepIdentity(value) ? value : undefined;
}
/** The room is in the code, after its first byte. */
function keptFor(code: string): string | undefined {
  try {
    const bytes = atob(code.slice(0, 12).replace(/-/g, '+').replace(/_/g, '/'));
    return kept('oc-' + [...bytes.slice(1, 9)].map((c) => c.charCodeAt(0).toString(16).padStart(2, '0')).join(''));
  } catch {
    return undefined;
  }
}

async function start(): Promise<void> {
  // Also over a link that doesn't open.
  document.title = 'Join the call';
  $('lobby-title').textContent = 'Join the call';
  $('join').textContent = 'Join call';
  const invite = await readInvite();
  if ('problem' in invite) {
    const [title, text] = problems[invite.problem];
    tell(title, text, invite.problem === 'closed' || invite.problem === 'offline' || invite.problem === 'busy' ? { label: 'Try again', run: () => location.reload() } : undefined);
    return;
  }
  page.invite = invite;
  page.host = invite.host || 'The host';
  const claims = readToken(invite.token)!;
  // Pieces wait under the call's room, whichever door they come through.
  page.roomName = invite.room ?? claims.room;
  page.identity = claims.identity;

  if (!isBrowserSupported() || !navigator.mediaDevices?.getUserMedia) {
    tell("This browser can't join calls", 'Open the link in Chrome or Safari.');
    return;
  }

  page.store = await openStore();
  page.uploader = new Uploader(page.store, page.roomName, { send: sendPiece }, onProgress, () => {
    banner('This browser is out of space. Keep this page open until everything is sent.');
  });
  await page.uploader.load();

  document.title = invite.host ? `Call with ${invite.host}` : 'Join the call';
  $('lobby-title').textContent = invite.host ? `Join ${invite.host}'s call` : 'Join the call';
  $('lobby-lead').textContent = page.mime
    ? `${page.host} records this call with OpenCam. Your camera and mic are recorded on this device at full quality and sent to ${invite.host || 'the host'} while you talk.`
    : `${page.host} records this call with OpenCam. This browser can join, but it can't make the full quality copy of you. Chrome or Safari can.`;
  $<HTMLInputElement>('name').value = remember('oc.name') ?? '';
  $('email-field').hidden = !invite.check;
  if (invite.check) {
    $<HTMLInputElement>('email').value = remember('oc.email') ?? '';
    $('join').textContent = 'Ask to join';
  }
  if (invite.room) {
    $<HTMLInputElement>('name').placeholder = 'You can leave this empty';
    $('join').textContent = 'Ask to join';
    // With a site behind the link, the host is told who asks. An invite already says it. A long link has no site: a name only.
    if (shortCode(location.pathname) && !page.invited) {
      $('email-field').hidden = false;
      $<HTMLInputElement>('email').value = remember('oc.email') ?? '';
      $<HTMLInputElement>('email').placeholder = `So ${invite.host || 'the host'} knows who is asking`;
    }
    if (page.invited) $('join').textContent = 'Join';
  }
  $<HTMLInputElement>('headphones').checked = remember('oc.headphones') === '1';
  lobbyNote();

  wireDevices();
  wireCall();
  wireView();
  wireAway();
  window.addEventListener('beforeunload', (event) => {
    if (page.recording || (page.progress.chunks > 0 && !page.left)) {
      event.preventDefault();
      event.returnValue = '';
    }
    if (!page.recording) return;
    // A recorder hands over its last seconds only when it stops. Whoever stays goes on in a new file.
    void stopRecording(null, 'The page may be going.');
    setTimeout(() => void (page.due && !page.recording && !over() && startRecording(page.due)), 500);
  });
  // Really going, so the host sees it at once.
  window.addEventListener('pagehide', () => {
    stopDisplay();
    for (const room of [page.room, page.door]) void room?.disconnect().catch(() => undefined);
  });
  // The Back button can bring this page back as it was, with a call and a camera that are gone.
  window.addEventListener('pageshow', (event) => event.persisted && location.reload());

  show('lobby');
  await preview();
}

function lobbyNote(): void {
  const { bytes } = page.progress;
  $('lobby-note').textContent = bytes > 0
    ? `${size(bytes)} of your recording from before is still on this device. It is sent ${page.invite?.room ? `once ${page.invite.host || 'the host'} lets you in` : 'when you join'}.`
    : isPhone() ? 'Nothing to install. Keep this page open and your phone unlocked until the call is over. Turn it sideways to see a shared screen big.'
      : 'Nothing to install. Keep this page open until the call is over.';
}

// ---------------------------------------------------------------- Camera, mic and speaker
//
// One set of controls, in the lobby before the call and in Settings during it.

/** How long the host can be away before the call counts as over. */
const HOST_GRACE = 20_000;

function wanted(kind: 'camera' | 'mic'): MediaTrackConstraints {
  const id = $<HTMLSelectElement>(kind).value || remember(`oc.${kind}`) || undefined;
  const device: MediaTrackConstraints = id ? { deviceId: page.joined ? { exact: id } : { ideal: id } } : {};
  if (kind === 'camera') return { width: { ideal: 1920 }, height: { ideal: 1080 }, frameRate: { ideal: 30 }, ...device };
  const headphones = $<HTMLInputElement>('headphones').checked;
  return {
    echoCancellation: !headphones,
    noiseSuppression: !headphones,
    autoGainControl: false,
    channelCount: { ideal: 1 },
    sampleRate: { ideal: 48000 },
    ...device,
  };
}

function use(kind: 'camera' | 'mic', track: MediaStreamTrack | null): void {
  page[kind] = track;
  if (track) track.enabled = !page.off[kind];
  track?.addEventListener('ended', () => {
    if (page[kind] === track) onTrackEnded(kind);
  });
}

/** Opens both, before the call. */
async function preview(): Promise<void> {
  stopMeter();
  for (const track of [page.camera, page.mic]) track?.stop();
  page.camera = page.mic = null;
  $('lobby-problem').hidden = true;
  const video = wanted('camera'), audio = wanted('mic');
  let stream: MediaStream | null = null;
  try {
    stream = await navigator.mediaDevices.getUserMedia({ video, audio });
  } catch (error) {
    const name = (error as DOMException)?.name;
    if (name === 'NotFoundError' || name === 'OverconstrainedError' || name === 'NotReadableError') {
      // No camera, or it is busy: a voice alone is still a guest. And the other way around.
      stream = await navigator.mediaDevices.getUserMedia({ audio }).catch(() => null) ?? await navigator.mediaDevices.getUserMedia({ video }).catch(() => null);
    }
    if (!stream) {
      problem(name === 'NotAllowedError' || name === 'SecurityError'
        ? isPhone() ? 'Your phone is blocking the camera and mic for this page. Allow them, then try again. If this page opened inside another app, open the link in Safari or Chrome.'
          : 'Your browser is blocking the camera and mic for this page. Allow them in the address bar, then try again.'
        : 'No camera or mic could be opened. Check that one is plugged in and not used by another app, then try again.');
      $<HTMLButtonElement>('join').disabled = true;
      return;
    }
  }
  use('camera', stream.getVideoTracks()[0] ?? null);
  use('mic', stream.getAudioTracks()[0] ?? null);
  showPreview();
  await listDevices();
  startMeter();
  $<HTMLButtonElement>('join').disabled = !page.mic && !page.camera;
}

function showOff(): void {
  const none = page.off.camera || !page.camera;
  $('self-placeholder').hidden = !none;
  $('preview-off').hidden = !none;
  $('preview-off').textContent = page.camera ? 'Your camera is off' : 'No camera';
}

function showPreview(): void {
  const stream = page.camera ? new MediaStream([page.camera]) : null;
  for (const id of ['preview', 'self-video']) {
    const video = $<HTMLVideoElement>(id);
    video.srcObject = stream;
    // The camera at the back of a phone is no mirror.
    video.classList.toggle('back', page.camera?.getSettings().facingMode === 'environment');
    if (stream) void video.play().catch(() => undefined);
  }
  showOff();
  const { width, height, frameRate } = page.camera?.getSettings() ?? {};
  $('quality').textContent = !page.camera ? 'Only your voice is recorded.'
    : !width || !height ? '' : `${page.mime ? 'You are recorded at' : 'Your camera gives'} ${width} x ${height}${frameRate ? `, ${Math.round(frameRate)} frames a second` : ''}.`;
}

/** While a part is being recorded, another camera or mic would break it. One that stopped working can always be replaced. */
function held(kind: 'camera' | 'mic'): boolean {
  return !!page.recording && page[kind]?.readyState === 'live';
}

function showHeld(): void {
  const on = !!page.recording, camera = held('camera'), mic = held('mic');
  for (const [id, stop] of [['camera', camera], ['mic', mic], ['headphones', mic]] as const) {
    const control = $<HTMLSelectElement | HTMLInputElement>(id);
    control.disabled = stop || page.swapping || (control instanceof HTMLSelectElement && control.options.length < (page[id as 'camera' | 'mic'] ? 2 : 1));
  }
  $('held').hidden = !(on && (camera || mic));
  $('held').textContent = `You are being recorded, so your camera and mic stay as they are. You can change them when ${page.invite?.host || 'the host'} pauses or stops.`;
}

/**
 * Another camera or mic in the middle of the call. The old one goes on until the new one is there.
 * `broken`: it gives nothing any more, so it is opened again, also while it is recorded.
 */
async function change(kind: 'camera' | 'mic', broken = false): Promise<void> {
  if (!page.joined) return preview();
  const stays = () => !broken && held(kind);
  if (page.swapping || stays()) return void listDevices();
  page.swapping = true;
  showHeld();
  $('lobby-problem').hidden = true;
  const old = page[kind];
  const open = async () => {
    const stream = await navigator.mediaDevices.getUserMedia(kind === 'camera' ? { video: wanted(kind) } : { audio: wanted(kind) });
    return stream.getTracks()[0];
  };
  let track: MediaStreamTrack | null = null, unanswered = false;
  try {
    // Some browsers open only one at a time.
    track = await open().catch(async (error) => {
      if (!old || stays()) throw error;
      old.stop();
      return open();
    });
    // Recording started meanwhile, with the old one. Or they left, and nothing goes on again after that.
    if (stays() || over()) {
      track.stop();
      return;
    }
    const was = page.recording;
    page.lost[kind] = false;
    use(kind, track);
    const source = kind === 'camera' ? Track.Source.Camera : Track.Source.Microphone;
    const room = page.room, sent = room?.localParticipant.getTrackPublication(source)?.track as LocalTrack | undefined;
    const swap = async () => {
      if (sent) {
        await sent.replaceTrack(track!, true);
        // The call turned it off by itself when the old one stopped.
        if (!page.off[kind]) await setMuted(source, false);
      } else if (room?.state === ConnectionState.Connected && !(page.waiting && kind === 'mic')) await send(room, kind, track!);
    };
    // A browser never answers when the connection closes in the middle of this. The recording doesn't wait for it.
    // And a call that is just connecting again may refuse it. That says nothing about the camera: it goes out once there is a call.
    if (room) unanswered = !(await within(SWAP, swap()).catch((error) => {
      if (page.room === room && room.state === ConnectionState.Connected) {
        old?.stop();
        throw error;
      }
      return false;
    }));
    old?.stop();
    if (over()) return void track.stop();
    // The one being recorded had stopped working: the part goes on in a new file.
    if (was && !coming && page.recording === was) await goOn();
  } catch (error) {
    log('change', kind, error);
    problem(kind === 'camera' ? "That camera couldn't be opened. Another app may be using it." : "That mic couldn't be opened. Another app may be using it.");
    if (!track && old?.readyState === 'ended') use(kind, null);
    if (broken) page.lost[kind] = true;
  } finally {
    page.swapping = false;
    if (unanswered && page.room) void sendNew(page.room);
    showPreview();
    await listDevices();
    stopMeter();
    startMeter();
  }
}

/** The longest the page waits for the call to take another camera or mic. */
const SWAP = 3000;

/** false: it isn't done in time, and may never be. */
async function within(ms: number, work: Promise<unknown>): Promise<boolean> {
  let timer: ReturnType<typeof setTimeout> | undefined;
  const late = new Promise<false>((resolve) => (timer = setTimeout(() => resolve(false), ms)));
  work.catch((error) => log('late', error));
  try {
    return await Promise.race([work.then(() => true), late]);
  } finally {
    clearTimeout(timer);
  }
}

/** What the call still sends is an older camera or mic than the page has: that one goes out instead. */
async function sendNew(room: Room): Promise<void> {
  for (const kind of ['camera', 'mic'] as const) {
    const now = () => page.room === room && room.state === ConnectionState.Connected && !over() && page[kind];
    const sent = room.localParticipant.getTrackPublication(kind === 'camera' ? Track.Source.Camera : Track.Source.Microphone)?.track as LocalTrack | undefined;
    if (!now() || page.swapping || !sent || sent.mediaStreamTrack === page[kind]) continue;
    await room.localParticipant.unpublishTrack(sent, false).catch(() => undefined);
    const media = now();
    if (media && !(page.waiting && kind === 'mic')) await send(room, kind, media).catch((error) => log('send new', error));
  }
}

/** The part goes on in a new file, if the host still records it. */
async function goOn(): Promise<void> {
  await stopRecording(null, 'Goes on in a new file.');
  if (page.due && !over()) await startRecording(page.due);
}

/** `retry`: opening the camera and mic again may help. Otherwise the page's own button is the way on. */
function problem(text: string, retry = true): void {
  $('retry').hidden = !retry;
  $('lobby-problem-text').textContent = text;
  $('lobby-problem').hidden = false;
}

async function listDevices(): Promise<void> {
  const devices = await navigator.mediaDevices.enumerateDevices().catch(() => [] as MediaDeviceInfo[]);
  const fill = (id: string, kind: MediaDeviceKind, track: MediaStreamTrack | null) => {
    const select = $<HTMLSelectElement>(id);
    const current = track?.getSettings().deviceId ?? '';
    select.replaceChildren();
    let n = 0;
    for (const d of devices) {
      if (d.kind !== kind || !d.deviceId || d.deviceId === 'default' || d.deviceId === 'communications') continue;
      const option = document.createElement('option');
      option.value = d.deviceId;
      option.textContent = d.label || `${kind === 'videoinput' ? 'Camera' : 'Mic'} ${++n}`;
      option.selected = d.deviceId === current;
      select.append(option);
    }
    if (!select.options.length) {
      const option = document.createElement('option');
      option.textContent = kind === 'videoinput' ? 'No camera' : 'No mic';
      option.value = '';
      select.append(option);
    }
  };
  fill('camera', 'videoinput', page.camera);
  fill('mic', 'audioinput', page.mic);
  listSpeakers(devices.filter((d) => d.kind === 'audiooutput' && d.deviceId && d.deviceId !== 'communications'));
  showHeld();
}

/** Not every browser lets a page pick the speaker. Then it says so, and the test still works. */
const picksSpeaker = typeof HTMLMediaElement !== 'undefined' && 'setSinkId' in HTMLMediaElement.prototype;

function listSpeakers(devices: MediaDeviceInfo[]): void {
  const select = $<HTMLSelectElement>('speaker'), saved = remember('oc.speaker') ?? '';
  const all = picksSpeaker ? devices : [];
  const usual = { deviceId: '', label: isPhone() ? "Your phone's own choice" : all.length ? "Your computer's own choice" : 'Picked in your computer\'s settings' };
  select.replaceChildren(...[usual, ...all.filter((d) => d.deviceId !== 'default')].map((d, i) => {
    const option = document.createElement('option');
    option.value = d.deviceId;
    option.textContent = d.label || `Speaker ${i}`;
    option.selected = d.deviceId === saved;
    return option;
  }));
  select.disabled = select.options.length < 2;
}

async function useSpeaker(room: Room | null): Promise<void> {
  if (!picksSpeaker || !room) return;
  await room.switchActiveDevice('audiooutput', $<HTMLSelectElement>('speaker').value || 'default').catch((error) => log('speaker', error));
}

/** Three soft notes, through the speaker that is picked. */
async function testSpeaker(): Promise<void> {
  const button = $<HTMLButtonElement>('speaker-test');
  button.disabled = true;
  const context = new AudioContext();
  const audio = new Audio();
  try {
    const out = context.createMediaStreamDestination();
    [523, 659, 784].forEach((hz, i) => {
      const note = context.createOscillator(), volume = context.createGain(), at = context.currentTime + 0.1 + i * 0.25;
      note.frequency.value = hz;
      volume.gain.setValueAtTime(0, at);
      volume.gain.linearRampToValueAtTime(0.15, at + 0.03);
      volume.gain.exponentialRampToValueAtTime(0.001, at + 0.5);
      note.connect(volume).connect(out);
      note.start(at);
      note.stop(at + 0.55);
    });
    audio.srcObject = out.stream;
    const id = $<HTMLSelectElement>('speaker').value;
    if (id && picksSpeaker) await (audio as HTMLAudioElement & { setSinkId(id: string): Promise<void> }).setSinkId(id);
    await audio.play();
    await new Promise((resolve) => setTimeout(resolve, 1400));
  } catch (error) {
    log('speaker test', error);
    problem("That speaker couldn't play. Pick another one.");
  } finally {
    audio.srcObject = null;
    void context.close().catch(() => undefined);
    button.disabled = false;
  }
}

function startMeter(): void {
  if (!page.mic || typeof AudioContext === 'undefined') return;
  try {
    const context = new AudioContext();
    const source = context.createMediaStreamSource(new MediaStream([page.mic]));
    const analyser = context.createAnalyser();
    analyser.fftSize = 1024;
    source.connect(analyser);
    const samples = new Float32Array(analyser.fftSize);
    const level = $('level');
    const tick = () => {
      analyser.getFloatTimeDomainData(samples);
      let peak = 0;
      for (const s of samples) peak = Math.max(peak, Math.abs(s));
      const db = 20 * Math.log10(Math.max(peak, 1e-5));
      level.style.setProperty('width', `${Math.round(Math.min(1, Math.max(0, (db + 60) / 60)) * 100)}%`);
      if (page.meter) page.meter.frame = requestAnimationFrame(tick);
    };
    page.meter = { context, frame: requestAnimationFrame(tick) };
  } catch {
    page.meter = null;
  }
}

function stopMeter(): void {
  if (!page.meter) return;
  cancelAnimationFrame(page.meter.frame);
  void page.meter.context.close().catch(() => undefined);
  page.meter = null;
}

function wireDevices(): void {
  for (const kind of ['camera', 'mic'] as const) {
    $<HTMLSelectElement>(kind).onchange = (e) => {
      remember(`oc.${kind}`, (e.target as HTMLSelectElement).value);
      void change(kind);
    };
  }
  $<HTMLInputElement>('headphones').onchange = (e) => {
    remember('oc.headphones', (e.target as HTMLInputElement).checked ? '1' : '0');
    void change('mic');
  };
  $<HTMLSelectElement>('speaker').onchange = (e) => {
    remember('oc.speaker', (e.target as HTMLSelectElement).value);
    void useSpeaker(page.room);
  };
  $('speaker-test').onclick = () => void testSpeaker();
  // One was plugged in or taken out.
  navigator.mediaDevices.addEventListener?.('devicechange', () => {
    if (!page.ended && !page.left && !page.swapping) void listDevices();
  });
  $('retry').onclick = () => {
    if (!page.joined) return void preview();
    $('lobby-problem').hidden = true;
    void listDevices();
  };
  for (const id of ['name', 'email']) {
    $<HTMLInputElement>(id).onkeydown = (e) => {
      if (e.key === 'Enter' && !$<HTMLButtonElement>('join').disabled) void join();
    };
  }
  $('join').onclick = () => void join();
  $('wait-stop').onclick = () => void leave();
}

// ---------------------------------------------------------------- Joining

function guestName(): string {
  const name = $<HTMLInputElement>('name').value.trim().slice(0, 40);
  if (name) remember('oc.name', name);
  return name || 'Guest';
}

/** The one link of a room, where the site asks for an email. true: there is one, or none is asked for. */
function emailGiven(): boolean {
  if ($('email-field').hidden) return true;
  const email = cleanEmail($<HTMLInputElement>('email').value);
  if (!email) {
    problem('Type your email address.', false);
    $('email').focus();
    return false;
  }
  remember('oc.email', email);
  return true;
}

/** The link is for one email. true: it's the one they typed. */
async function emailFits(invite: Invite): Promise<boolean> {
  if (!invite.check) return true;
  const email = cleanEmail($<HTMLInputElement>('email').value);
  if (!email) {
    problem('Type the email your invite was sent to.', false);
    $('email').focus();
    return false;
  }
  if (await emailCheck(email, page.identity) !== invite.check) {
    problem(`This link is for someone else. Use the email your invite was sent to, or ask ${page.invite?.host || 'the host'} for a link of your own.`, false);
    $('email').focus();
    return false;
  }
  remember('oc.email', email);
  page.proof = await emailProof(email, page.identity);
  return true;
}

async function join(): Promise<void> {
  const invite = page.invite!;
  if (invite.room) return emailGiven() ? askToJoin() : undefined;
  if (!await emailFits(invite)) return;
  $('lobby-problem').hidden = true;
  $<HTMLButtonElement>('join').disabled = true;
  $('join').textContent = 'Joining';
  stopMeter();
  page.left = false;
  const room = makeRoom();
  page.room = room;
  // Sound needs a click to start in most browsers, and this is one.
  void room.startAudio().catch(() => undefined);
  try {
    await room.connect(invite.url, invite.token);
  } catch (error) {
    page.room = null;
    $('join').textContent = invite.check ? 'Ask to join' : 'Join call';
    $<HTMLButtonElement>('join').disabled = false;
    problem(connectProblem(error), false);
    startMeter();
    show('lobby');
    return;
  }
  page.joined = true;
  await useSpeaker(room);
  await arrive(room);
  if (page.waiting) showWaiting();
  void keepAwake();
}

/** Connected: says who they are, and sends what they may. Whoever waits shows only their camera, and only to the host. */
async function arrive(room: Room): Promise<void> {
  page.wasPutBack = false;
  page.waiting = room.localParticipant.permissions?.canSubscribe === false;
  if (page.waiting) room.localParticipant.setTrackSubscriptionPermissions(false, [{ participantIdentity: HOST_IDENTITY, allowAll: true }]);
  await room.localParticipant.setName(guestName()).catch(() => undefined);
  if (page.proof) await room.localParticipant.setAttributes({ [PROOF]: page.proof }).catch(() => undefined);
  await publish(room);
  if (page.room !== room) return;
  if (roomClosed(room.metadata)) return void callEnded(false);
  // Let in while the camera was on its way.
  if (page.waiting && room.localParticipant.permissions?.canSubscribe) return letIn(room);
  if (!page.waiting) here(room);
}

const display = new DisplayShare();

function displayButton(): void {
  const button = $<HTMLButtonElement>('share-display');
  button.disabled = false;
  button.textContent = display.active ? 'Stop sharing' : 'Share screen';
  button.classList.toggle('danger', display.active);
}

function stopDisplay(): void {
  display.stop();
  displayButton();
}

async function shareDisplay(room: Room): Promise<void> {
  if (display.active) return stopDisplay();
  const allowed = () => page.room === room && page.inside && !page.waiting && !over() && room.remoteParticipants.has(HOST_IDENTITY);
  if (!allowed()) return banner('Wait for the host before sharing.');
  try {
    await display.start(
      allowed,
      () => confirm('Everyone in the room may see what you choose. The host can record it separately, including notifications. No screen audio is shared. Choose a tab or window to limit what you show.'),
      options => {
        $<HTMLButtonElement>('share-display').disabled = true;
        return navigator.mediaDevices.getDisplayMedia(options);
      },
      track => room.localParticipant.publishTrack(track, { source: Track.Source.ScreenShare, name: 'screen' }),
      track => room.localParticipant.unpublishTrack(track),
      displayButton,
    );
  } catch (error) {
    if (!(error instanceof DOMException && error.name === 'NotAllowedError')) banner('Could not share your screen. Check browser permissions and try again.');
  }
}

/** In the call, for the first time or again. */
function here(room: Room): void {
  const button = $('share-display');
  button.hidden = !navigator.mediaDevices?.getDisplayMedia;
  button.onclick = () => void shareDisplay(room);
  if (!page.inside) {
    page.inside = true;
    stopMeter();
    enterCall();
  }
  if (room.remoteParticipants.has(HOST_IDENTITY)) void hostArrived();
  else hostAway(false);
}

/**
 * LiveKit joined again by itself, with the pass from before, and that is a new visit nobody let in. OpenCam takes away all but the
 * camera, as for anybody at the door. Somebody who is taken out can still send, and hears that in another way.
 */
function putBack(room: Room): void {
  const now = room.localParticipant.permissions;
  if (page.room !== room || !page.inside || page.waiting || over() || !now || now.canSubscribe || now.canPublishData) return;
  stopDisplay();
  // With the one link the door is a room of its own.
  if (page.invite?.room) {
    page.room = null;
    page.uploader?.hostHere(false);
    waitForHost(false);
    void room.disconnect(false).catch(() => undefined);
    return void toDoor();
  }
  page.waiting = page.wasPutBack = true;
  page.uploader?.hostHere(false);
  room.localParticipant.setTrackSubscriptionPermissions(false, [{ participantIdentity: HOST_IDENTITY, allowAll: true }]);
  showWaiting();
}

let letting = false;
async function letIn(room: Room): Promise<void> {
  if (!page.waiting || letting || page.room !== room) return;
  letting = true;
  page.waiting = false;
  room.localParticipant.setTrackSubscriptionPermissions(true);
  await publish(room);
  letting = false;
  if (page.room !== room || page.removed || page.elsewhere) return;
  // They left while they waited: what is still here goes out now.
  if (over()) return void (await hostArrived());
  banner(null);
  here(room);
}

/** The same camera and mic controls stay, with word on who they wait for. */
function showWaiting(): void {
  if (page.inside) {
    banner(`Waiting for ${page.invite?.host || 'the host'} to let you in again.${page.due ? ' You are still being recorded.' : ''}`, undefined, true);
    if (!coming) void keepOn();
    return;
  }
  $('lobby-title').textContent = `Waiting for ${page.invite?.host || 'the host'} to let you in`;
  $('lobby-lead').textContent = page.invite?.room
    ? `You can't see or hear the room yet, and they can't see or hear you. Only ${page.invite.host || 'the host'} sees a small picture of you and your name. Keep this page open.`
    : `You can't see or hear the room yet. Only ${page.invite?.host || 'the host'} can see you. Keep this page open.`;
  $('who').hidden = true;
  $('waiting').hidden = false;
  if (!page.meter) startMeter();
}

function connectProblem(error: unknown): string {
  const text = String((error as Error)?.message ?? error);
  if (/401|unauthorized|token/i.test(text)) return 'The server did not accept this link. It may have expired. Ask for a new one.';
  return "Couldn't reach the server. Check your internet connection, then try again.";
}

/** Computers have a chip for H.264, so a sharp picture doesn't slow down the recording next to it. */
function sendsH264(): boolean {
  return !!globalThis.RTCRtpSender?.getCapabilities?.('video')?.codecs.some((c) => /h264/i.test(c.mimeType));
}

function makeRoom(): Room {
  // The host takes the biggest copy: the camera's own size, up to 1080p. The smaller ones are for a weak connection.
  const { width = 0, height = 0 } = page.camera?.getSettings() ?? {};
  const full = Math.min(width, height) > 720;
  const room = new Room({
    adaptiveStream: { pixelDensity: 'screen' },
    dynacast: true,
    // Else a lost connection, or being let go, turns the camera and mic off, and the recording here ends with them. `hangUp` does
    // that itself for whoever leaves or is taken out.
    stopLocalTrackOnUnpublish: false,
    // LiveKit would leave the call before somebody answers "Leave site?", also when they stay. See `pagehide`.
    disconnectOnPageLeave: false,
    publishDefaults: {
      videoCodec: sendsH264() ? 'h264' : 'vp8',
      simulcast: true,
      videoEncoding: { maxBitrate: full ? 4_500_000 : 2_500_000, maxFramerate: 30 },
      videoSimulcastLayers: full ? [VideoPresets.h360, VideoPresets.h720] : [VideoPresets.h180, VideoPresets.h360],
      red: true,
      dtx: false,
    },
  });

  room.registerRpcMethod(RPC.time, async (data) => {
    if (data.callerIdentity !== HOST_IDENTITY) throw new RpcError(1, 'Only the host asks.');
    return String(now());
  });
  room.registerRpcMethod(RPC.record, async (data) => {
    if (data.callerIdentity !== HOST_IDENTITY) throw new RpcError(1, 'Only the host asks.');
    const order = JSON.parse(data.payload) as RecordOrder;
    if (!takeAllowed(order.take) || !Number.isInteger(order.part) || order.part < 0) throw new RpcError(2, 'Not a part.');
    const segment = await startRecording(order);
    return JSON.stringify({ segment });
  });
  room.registerRpcMethod(RPC.stop, async (data) => {
    if (data.callerIdentity !== HOST_IDENTITY) throw new RpcError(1, 'Only the host asks.');
    const order = JSON.parse(data.payload) as StopOrder;
    await stopRecording(order);
    return '{}';
  });

  room.on(RoomEvent.DataReceived, (payload, participant, _kind, topic) => {
    if (topic !== TOPIC || participant?.identity !== HOST_IDENTITY) return;
    let note: HostNote;
    try {
      note = JSON.parse(new TextDecoder().decode(payload));
    } catch {
      return;
    }
    log('from host', note);
    if (note.t === 'ack' && Array.isArray(note.keys)) void page.uploader?.ack(note.keys.filter((k) => typeof k === 'string'));
    if (note.t === 'end') void callEnded(note.open === true);
    if (note.t === 'removed') void takenOut();
    if (note.t === 'chat') heard(note);
    if (note.t === 'react') rise(note.emoji);
    if (note.t === 'mute' && !page.off.mic) {
      document.querySelector<HTMLButtonElement>('[data-switch="mic"]')?.click();
      banner(`${page.host} turned your mic off.`, { label: 'Turn it on', run: () => { banner(null); if (page.off.mic) document.querySelector<HTMLButtonElement>('[data-switch="mic"]')?.click(); } });
    }
  });
  room.on(RoomEvent.ParticipantPermissionsChanged, (_before, p) => {
    if (p !== room.localParticipant) return;
    if (page.invite?.room) return putBack(room);
    if (room.localParticipant.permissions?.canSubscribe) void letIn(room);
    else putBack(room);
  });
  room.on(RoomEvent.RoomMetadataChanged, (metadata) => {
    if (page.waiting && roomClosed(metadata)) void callEnded(false);
    else if (roomClosed(metadata)) page.closed = true;
  });
  room.on(RoomEvent.ParticipantConnected, (p) => {
    if (p.identity !== HOST_IDENTITY) return;
    if (!page.waiting) void hostArrived();
    else waitForHost(false);
  });
  room.on(RoomEvent.ParticipantDisconnected, (p) => {
    // Also for somebody who was in the call and waits to come back: a host who is gone for good ends it.
    if (p.identity === HOST_IDENTITY && (!page.waiting || page.inside)) hostAway(true);
  });
  room.on(RoomEvent.TrackSubscribed, onTrack);
  room.on(RoomEvent.TrackUnsubscribed, (track) => {
    track.detach().forEach((el) => el.tagName === 'AUDIO' && el.remove());
    // The track is still on its publication while this runs.
    setTimeout(() => { showHost(); showScreen(); }, 0);
  });
  room.on(RoomEvent.TrackUnpublished, () => setTimeout(() => { showHost(); showScreen(); }, 0));
  room.on(RoomEvent.TrackMuted, (_pub: TrackPublication, p: Participant) => p.identity === HOST_IDENTITY && showHost());
  room.on(RoomEvent.TrackUnmuted, (_pub: TrackPublication, p: Participant) => p.identity === HOST_IDENTITY && showHost());
  room.on(RoomEvent.ParticipantNameChanged, () => showHost());
  room.on(RoomEvent.AudioPlaybackStatusChanged, () => soundBanner());
  room.on(RoomEvent.Reconnecting, () => {
    if (page.room === room) stopDisplay();
    // LiveKit says that everybody left when it joins again. It's this page that is away, and the host may be there.
    waitForHost(false);
    banner('Connection lost. Trying again.');
  });
  room.on(RoomEvent.Reconnected, () => {
    banner(null);
    void sendNew(room);
    const here = room.remoteParticipants.has(HOST_IDENTITY);
    if (!here && (!page.waiting || page.inside)) hostAway(true);
    else if (!page.waiting) void hostArrived();
    else if (page.inside) showWaiting();
  });
  room.on(RoomEvent.Disconnected, (reason) => void onDisconnected(room, reason));
  return room;
}

async function publish(room: Room): Promise<void> {
  const sent = (source: Track.Source) => !!room.localParticipant.getTrackPublication(source);
  // The camera goes out as it is. LiveKit sends smaller copies to whoever needs them; the full
  // size stays for the recording here.
  if (page.camera && !sent(Track.Source.Camera)) {
    await send(room, 'camera', page.camera).catch(() => undefined);
  }
  if (page.mic && !page.waiting && !sent(Track.Source.Microphone)) {
    await send(room, 'mic', page.mic).catch(() => undefined);
  }
  // Turned off, or on, while it went out.
  if (page.off.camera) await setMuted(Track.Source.Camera, true);
  if (page.off.mic) await setMuted(Track.Source.Microphone, true);
}

/** Into the call. What is off goes in already off: turned off afterwards, it would be on for a moment. */
async function send(room: Room, kind: 'camera' | 'mic', media: MediaStreamTrack): Promise<void> {
  const off = page.off[kind];
  const track = kind === 'camera' ? new LocalVideoTrack(media, undefined, true) : new LocalAudioTrack(media, undefined, true);
  if (off) await track.mute();
  const source = kind === 'camera' ? Track.Source.Camera : Track.Source.Microphone;
  await room.localParticipant.publishTrack(track, { source, name: kind });
  // Switched while it went out.
  if (page.off[kind] !== off) await setMuted(source, page.off[kind]);
}

function onTrack(track: RemoteTrack, pub: RemoteTrackPublication, participant: RemoteParticipant): void {
  if (track.kind === Track.Kind.Audio) {
    const audio = track.attach();
    audio.hidden = true;
    document.body.append(audio);
  } else if (track.kind === Track.Kind.Video && participant.identity === HOST_IDENTITY) {
    track.attach($<HTMLVideoElement>(pub.source === Track.Source.ScreenShare ? 'screen-video' : 'host-video'));
  }
  showHost();
  showScreen();
}

function hostParticipant(): RemoteParticipant | undefined {
  return page.room?.remoteParticipants.get(HOST_IDENTITY);
}

function showHost(): void {
  const host = hostParticipant();
  const name = host?.name || page.invite?.host || 'Host';
  const camera = host?.getTrackPublication(Track.Source.Camera);
  const seen = !!camera?.track && !camera.isMuted;
  $('host-placeholder').hidden = seen;
  $('host-initial').textContent = host ? name.slice(0, 1).toUpperCase() : '';
  $('host-wait').textContent = !host && page.waiting && page.invite?.room
    ? `You see ${page.invite.host || 'the host'} again once they let you in.`
    : !host
    ? `Waiting for ${page.invite?.host || 'the host'} to join.`
    : camera?.isMuted ? `${name}'s camera is off.` : name;
}

/** Says hello, and does what the host answers. `sure`: they said once before that nothing is recorded. */
async function hostArrived(sure = false): Promise<void> {
  waitForHost(false);
  showHost();
  // With the one link they are in the call a moment before the host's page knows that they were let in. It takes nothing until
  // then, and what it doesn't take comes again only much later. So nothing goes out before it has answered.
  const answers = !!page.invite?.room;
  if (!answers) page.uploader?.hostHere(true);
  const room = page.room;
  if (!room) return;
  const hello: Hello = {
    version: VERSION,
    name: page.invite?.room ? room.localParticipant.name || 'Guest' : guestName(),
    canRecord: !!page.mime,
    mime: page.mime,
    pending: { chunks: page.progress.chunks, bytes: page.progress.bytes },
  };
  for (let attempt = 0; attempt < (answers ? 30 : 5); attempt++) {
    const due = page.due;
    try {
      const answer = await room.localParticipant.performRpc({
        destinationIdentity: HOST_IDENTITY,
        method: RPC.hello,
        payload: JSON.stringify(hello),
      });
      const reply = JSON.parse(answer) as HelloReply;
      // Not let in this time: the call server ends this in a moment, and the page goes to the door. The recording goes on.
      if (reply.waits) {
        await new Promise((resolve) => setTimeout(resolve, 1000));
        if (page.room !== room) return;
        continue;
      }
      if (answers && page.room === room) page.uploader?.hostHere(true);
      $('chat-toggle').hidden = reply.chat !== true;
      $('react-toggle').hidden = reply.react !== true;
      if (reply.removed) await takenOut();
      else if (reply.ended) await callEnded(true);
      else if (page.gone) hostIsBack();
      else if (over()) return;
      else if (reply.recording) await startRecording(reply.recording);
      else if (page.due === due) {
        // They stopped while this page couldn't hear it. Or OpenCam's window was opened again, and is about to say
        // that the part goes on: whoever is still recording asks once more before stopping.
        if (page.recording && !sure) setTimeout(() => page.room === room && page.recording && page.due === due && void hostArrived(true), 5000);
        else {
          page.due = null;
          await stopRecording(null, 'The host had stopped.');
        }
      }
      return;
    } catch {
      if (!room.remoteParticipants.has(HOST_IDENTITY) || page.room !== room) return;
      await new Promise((resolve) => setTimeout(resolve, 2000));
    }
  }
}

function hostAway(left: boolean): void {
  stopDisplay();
  page.uploader?.hostHere(false);
  showHost();
  showScreen();
  if (!left || over()) return;
  banner(`${page.host} lost the connection. Waiting for them to come back.`);
  waitForHost(true);
}

/** The call is over here, one way or another. */
function over(): boolean {
  return page.ended || page.gone || page.left || page.removed || page.elsewhere;
}

/** A dropped connection comes back in seconds. After that, the host has closed the call without a word. */
function waitForHost(on: boolean): void {
  if (page.goneTimer) clearTimeout(page.goneTimer);
  page.goneTimer = on ? setTimeout(() => void hostGone(), HOST_GRACE) : null;
}

async function hostGone(): Promise<void> {
  if (over()) return;
  page.gone = true;
  await hangUp();
  page.uploader!.rate.unlimited = true;
  tell('The call has ended', '', { label: 'Join again', run: () => location.reload() });
  if (page.progress.chunks === 0) await finish();
}

/** Only while something is still to be sent: else the page has left. */
function hostIsBack(): void {
  tell(`${page.host} is back`, '', { label: 'Join again', run: () => location.reload() });
}

async function takenOut(): Promise<void> {
  if (page.removed) return;
  page.removed = true;
  await hangUp();
  page.uploader!.rate.unlimited = true;
  tell('You were removed from the call', '');
  if (page.progress.chunks === 0) await finish();
}

async function onDisconnected(room: Room, reason?: DisconnectReason): Promise<void> {
  if (page.room === room) stopDisplay();
  if (page.room !== room) return;
  page.uploader?.hostHere(false);
  waitForHost(false);
  page.room = null;
  // LiveKit leaves by itself when the browser puts the page to sleep, as a phone may. It takes the camera and mic too: `comeBack`.
  if (reason === DisconnectReason.CLIENT_INITIATED) return over() ? undefined : rejoin();
  if (reason === DisconnectReason.DUPLICATE_IDENTITY) return openElsewhere();
  if (page.waiting && !page.wasPutBack && reason === DisconnectReason.PARTICIPANT_REMOVED) {
    page.removed = true;
    await hangUp();
    tell(`${page.host} didn't let you in`, '', { label: 'Ask again', run: () => location.reload() });
    return;
  }
  // The host left while they waited: the room is there again as soon as they are.
  if (page.waiting && !page.inside && reason === DisconnectReason.ROOM_DELETED && !roomClosed(room.metadata)) return rejoin();
  if (reason === DisconnectReason.PARTICIPANT_REMOVED) {
    // The host's word comes first when they take somebody out. Without it, this is a new visit that nobody let in yet, after a
    // dropped connection or because OpenCam was opened again: back to the door, and the recording goes on here.
    if (!page.removed && doored()) return rejoin();
    await takenOut();
    return;
  }
  if (reason === DisconnectReason.ROOM_DELETED) {
    await callEnded(!page.closed && doored());
    return;
  }
  if (over()) return void updateSending();
  // Gone for another reason, most often the network. The recording goes on here; join again.
  if (page.inside) banner('Connection lost. Joining again.');
  await rejoin();
}

/** Whoever opens this link has to be let in. */
function doored(): boolean {
  return !!(page.invite?.check || page.invite?.room);
}

async function openElsewhere(): Promise<void> {
  page.elsewhere = true;
  await hangUp();
  tell('This call is open somewhere else', 'This link was opened in another tab or on another device. Use that one.');
}

async function rejoin(): Promise<void> {
  if (page.invite?.room) return toDoor(1000);
  for (let attempt = 0; !over(); attempt++) {
    await new Promise((resolve) => setTimeout(resolve, Math.min(15_000, 2000 * (attempt + 1))));
    if (over() || page.room) return;
    const room = makeRoom();
    page.room = room;
    try {
      await room.connect(page.invite!.url, page.invite!.token);
      banner(null);
      await arrive(room);
      if (page.waiting) {
        if (room.remoteParticipants.has(HOST_IDENTITY)) waitForHost(false);
        else if (page.inside) hostAway(true);
        showWaiting();
      } else if (!room.remoteParticipants.has(HOST_IDENTITY)) hostAway(true);
      return;
    } catch {
      page.room = null;
    }
  }
}

// ---------------------------------------------------------------- At the door, with the one link of a room
//
// The door is a LiveKit room of its own. The page sends no media there, sees nobody and is seen by nobody: it only puts a
// small picture and a name where OpenCam looks (core/door.ts). OpenCam answers with a pass for the call, and that is Let in.
// Whoever drops out of the call comes back here, and the recording goes on meanwhile.

/** A new number each time the page goes to the door, or stops: whatever is still on its way for an older one is dropped. */
let turn = 0;
let faceTimer: ReturnType<typeof setInterval> | null = null;
/** The pass this page is at the door with. */
let doorToken = '';

const FACE_EVERY = 10_000;
/** How long the recording goes on at the door. Nothing there says whether the host is still recording, or there at all. */
const DOOR_GRACE = 120_000;
let doorTimer: ReturnType<typeof setTimeout> | null = null;

/** Too long at the door: it stops, and all of it is kept. Let in again while the host still records, it goes on in a new file. */
async function enoughAtDoor(): Promise<void> {
  doorTimer = null;
  if (over() || !page.waiting) return;
  page.due = null;
  doorWord();
  await stopRecording(null, 'Too long at the door.');
}
const FULL = 'A lot of people are waiting. Trying again.';
const pause = (ms: number) => new Promise((resolve) => setTimeout(resolve, ms));

/** Typed, or empty. OpenCam finds a name for whoever has none. */
function typedName(): string {
  const name = $<HTMLInputElement>('name').value.trim().slice(0, 40).trim();
  remember('oc.name', name);
  return name;
}

async function askToJoin(): Promise<void> {
  $('lobby-problem').hidden = true;
  $<HTMLButtonElement>('join').disabled = true;
  $('join').textContent = 'Asking';
  page.left = false;
  // Kept from here on, also when they reload before they are at the door.
  typedName();
  await toDoor();
  if (page.joined) void keepAwake();
}

/** What the person at the door reads: under the title before the call, and in the call's own bar when they were in it. */
function doorWord(text = ''): void {
  $('wait-text').textContent = text || 'Asked to join';
  if (!page.inside || over()) return;
  if (text) banner(`${text}${page.due ? ' You are still being recorded.' : ''}`, undefined, true);
  else showWaiting();
}

/** Goes to the door and stays until OpenCam answers. `own`: the pass OpenCam gave them for it. */
async function toDoor(after = 0, own = ''): Promise<void> {
  const mine = ++turn, stale = () => mine !== turn || over();
  page.waiting = true;
  if (page.inside) {
    doorTimer ??= setTimeout(() => void enoughAtDoor(), DOOR_GRACE);
    showHost();
    showScreen();
    if (!coming) void keepOn();
  }
  if (after) await pause(after);
  for (let attempt = 0; !stale(); attempt++) {
    let word = '';
    const given = own, pass = given || await freshPass();
    own = '';
    if (stale()) return;
    if (typeof pass === 'string') {
      const door = makeDoor();
      try {
        await door.connect(page.invite!.url, pass);
        if (door.state !== ConnectionState.Connected) throw new Error('Gone again.');
        if (stale()) return void door.disconnect(false).catch(() => undefined);
        return atDoor(door, pass);
      } catch (error) {
        log('door', error);
        void door.disconnect(false).catch(() => undefined);
        if (stale()) return;
        const why = refused(error);
        // A new pass that isn't taken: asking again gives the same.
        if (why === 'pass' && !given) return page.joined ? shut("This link doesn't work any more", `Ask ${page.invite?.host || 'the host'} for a new one.`) : cantAsk(error);
        if (why === 'full') word = FULL;
      }
    } else if (pass.problem === 'busy') word = FULL;
    else if (pass.problem !== 'offline') {
      const [title, text] = problems[pass.problem];
      return shut(title, text);
    }
    if (word) {
      // They have asked, and wait like the others.
      if (!page.inside) showWaiting();
      doorWord(word);
    } else if (!page.joined && !attempt) return cantAsk('');
    else doorWord('No connection. Trying again.');
    await pause(Math.min(30_000, 3000 * 1.6 ** attempt) * (0.8 + Math.random() * 0.4));
  }
}

/** The first try didn't reach anything: the button is theirs again. */
function cantAsk(error: unknown): void {
  page.waiting = false;
  $('join').textContent = 'Ask to join';
  $<HTMLButtonElement>('join').disabled = false;
  problem(connectProblem(error), false);
  if (!page.meter) startMeter();
}

/** A pass lasts an hour, so each time there is a new one. A long link has its own, as good as the link. */
async function freshPass(): Promise<string | { problem: InviteProblem | 'busy' }> {
  const code = shortCode(location.pathname);
  if (!code) return page.invite!.token;
  const answer = await askSite(code);
  if ('problem' in answer) return answer;
  // Another room under the same link can't be.
  if (answer.room !== page.invite!.room) return { problem: 'token' };
  page.invite!.url = answer.url;
  return answer.token;
}

/** Why the door didn't open. A full one answers that the pass is good, and then doesn't take them. */
function refused(error: unknown): 'full' | 'pass' | 'away' {
  const reason = error instanceof ConnectionError ? error.reason : undefined;
  return reason === ConnectionErrorReason.WebSocket ? 'full' : reason === ConnectionErrorReason.NotAllowed ? 'pass' : 'away';
}

function makeDoor(): Room {
  const door = new Room({ disconnectOnPageLeave: false });
  door.on(RoomEvent.ParticipantMetadataChanged, (_before, p) => p === door.localParticipant && answered(door));
  door.on(RoomEvent.Reconnecting, () => page.door === door && doorWord('Connection lost. Trying again.'));
  door.on(RoomEvent.Reconnected, () => {
    if (page.door !== door) return;
    // LiveKit may have joined anew, and then nobody there knows them.
    void sayWho(door);
    doorWord();
    answered(door);
  });
  door.on(RoomEvent.Disconnected, (reason) => void offDoor(door, reason));
  return door;
}

function atDoor(door: Room, pass: string): void {
  page.door = door;
  doorToken = pass;
  page.identity = passIdentity(pass);
  page.joined = true;
  if (!page.inside) showWaiting();
  doorWord();
  void sayWho(door);
  if (faceTimer) clearInterval(faceTimer);
  faceTimer = setInterval(() => void showFace(), FACE_EVERY);
  answered(door);
}

async function sayWho(door: Room): Promise<void> {
  const name = typedName(), back = page.identity === DOOR_IDENTITY ? kept(page.roomName) : undefined;
  // Each by itself: one that is refused doesn't take the other with it.
  if (name) void door.localParticipant.setName(name).catch(() => undefined);
  if (back) void door.localParticipant.setAttributes({ [KEEP]: back }).catch(() => undefined);
  if (page.mail) void door.localParticipant.setAttributes({ [MAIL]: page.mail }).catch(() => undefined);
  await showFace();
}

/** The picture the host sees of them. None with the camera off, also when there was one before. */
async function showFace(): Promise<void> {
  const door = page.door;
  if (door?.state !== ConnectionState.Connected) return;
  const face = page.camera && !page.off.camera ? smallFace($<HTMLVideoElement>(page.inside ? 'self-video' : 'preview')) : '';
  if (!face && !door.localParticipant.attributes[FACE]) return;
  await door.localParticipant.setAttributes({ [FACE]: face }).catch(() => undefined);
}

/** Away from the door by this page's own doing. */
function leaveDoor(): Promise<void> {
  const door = page.door;
  page.door = null;
  if (faceTimer) clearInterval(faceTimer);
  faceTimer = null;
  return door?.disconnect(false).catch(() => undefined) ?? Promise.resolve();
}

function answered(door: Room): void {
  if (page.door !== door) return;
  const answer = readDoorAnswer(door.localParticipant.metadata, door.localParticipant.sid, doorToken, page.roomName);
  // Somebody who left may still be let in: what is left of their recording goes out then.
  if (!answer || page.removed || page.elsewhere || page.ended || page.gone) return;
  if ('door' in answer) keep(page.roomName, answer.keep);
  const gone = leaveDoor();
  if ('pass' in answer) void gone.then(() => comeIn(answer.pass));
  else if (!over()) void gone.then(() => toDoor(0, answer.door));
}

/** The pass is good for two minutes and one visit. When it doesn't work, they ask again. */
async function comeIn(pass: string): Promise<void> {
  const mine = ++turn;
  for (let attempt = 0; attempt < 3 && mine === turn; attempt++) {
    if (attempt) await pause(1000);
    if (mine !== turn) return;
    const room = makeRoom();
    page.room = room;
    try {
      await room.connect(page.invite!.url, pass);
    } catch (error) {
      log('come in', error);
      if (page.room !== room) return;
      page.room = null;
      continue;
    }
    if (page.room !== room) return void room.disconnect(false).catch(() => undefined);
    page.waiting = false;
    if (doorTimer) clearTimeout(doorTimer);
    doorTimer = null;
    void room.startAudio().catch(() => undefined);
    await useSpeaker(room);
    await publish(room);
    if (page.room !== room) return;
    if (roomClosed(room.metadata)) return void callEnded(false);
    banner(null);
    updateSending();
    // They left while they waited: what is still here goes out now.
    if (over()) return void (await hostArrived());
    const back = page.inside;
    here(room);
    if (back && !room.remoteParticipants.has(HOST_IDENTITY)) hostAway(true);
    return;
  }
  if (mine === turn && !over()) await toDoor();
}

async function offDoor(door: Room, reason?: DisconnectReason): Promise<void> {
  if (page.door !== door) return;
  void leaveDoor();
  if (reason === DisconnectReason.DUPLICATE_IDENTITY) {
    // Everybody with a long link has the same name until OpenCam gives them their own, so this may be somebody else.
    if (page.identity === DOOR_IDENTITY) return over() ? updateSending() : toDoor(4000 + Math.random() * 8000);
    return openElsewhere();
  }
  if (reason === DisconnectReason.PARTICIPANT_REMOVED) {
    page.removed = true;
    await hangUp();
    tell(`${page.host} didn't let you in`, '', { label: 'Ask again', run: () => location.reload() });
    return;
  }
  if (reason === DisconnectReason.ROOM_DELETED) return shut("This link doesn't work any more", `Ask ${page.invite?.host || 'the host'} for a new one.`);
  if (over()) return updateSending();
  doorWord('Connection lost. Trying again.');
  await toDoor(1000);
}

/** This link leads nowhere now. What was recorded stays in this browser. */
async function shut(title: string, text: string): Promise<void> {
  turn++;
  page.ended = page.shut = true;
  await hangUp();
  tell(title, text);
}

// ---------------------------------------------------------------- Recording

function nextSegment(take: string, part: number): number {
  const key = `oc.seg|${page.roomName}|${take}|${part}`;
  const last = Number(remember(key) ?? '-1');
  const next = Number.isInteger(last) ? last + 1 : 0;
  remember(key, String(next));
  return next;
}

async function startRecording(order: RecordOrder): Promise<number> {
  if (over()) return -1;
  page.due = order;
  const current = page.recording;
  if (current && current.order.take === order.take && current.order.part === order.part) return current.segment;
  if (current) {
    await stopRecording(null, 'A new part started.');
    // Meanwhile the host stopped this one, they left, or it was asked for twice and is running.
    if (over() || page.due?.take !== order.take || page.due.part !== order.part) return -1;
    const now = page.recording as typeof current | null;
    if (now) return now.segment;
  }
  if (!page.mime) {
    // The host knows from the start that this browser can't, and records the call.
    showRecording();
    return -1;
  }
  const tracks = [page.camera, page.mic].filter((t): t is MediaStreamTrack => !!t && t.readyState === 'live');
  if (!tracks.length) {
    note({ t: 'failed', take: order.take, part: order.part, why: 'No camera or mic.' });
    showRecording();
    return -1;
  }
  const settings = page.camera?.getSettings() ?? {};
  const width = settings.width ?? 0, height = settings.height ?? 0;
  const segment = nextSegment(order.take, order.part);
  const recording = {
    order: { take: order.take, part: order.part, videoKbps: order.videoKbps },
    segment,
    recorder: null as unknown as GuestRecorder,
    at: now(),
    mime: page.mime,
    chunks: 0,
    bytes: 0,
    heard: now(),
    wide: lying(),
  };
  recording.recorder = new GuestRecorder(
    new MediaStream(tracks),
    { mime: page.mime, videoBitsPerSecond: videoBitrate(width, height, order.videoKbps) },
    {
      started(at, mime) {
        recording.at = at;
        recording.mime = mime.startsWith('video/mp4') ? mime : page.mime;
        note({ t: 'started', take: order.take, part: order.part, segment, at, mime: recording.mime, width, height });
      },
      piece(piece) {
        log('piece', segment, piece.seq, piece.data.size, piece.final ? 'final' : '');
        if (piece.data.size > MAX_CHUNK_BYTES) return;
        if (!piece.final) {
          recording.heard = now();
          const silent = page.mute > 1;
          page.mute = 0;
          if (silent) showRecording();
        }
        recording.chunks++;
        recording.bytes += piece.data.size;
        const item: Stored = {
          key: chunkKey({ take: order.take, part: order.part, segment, seq: piece.seq }),
          room: page.roomName,
          take: order.take,
          part: order.part,
          segment,
          seq: piece.seq,
          final: piece.final,
          mime: recording.mime,
          at: recording.at,
          size: piece.data.size,
          order: now(),
        };
        void page.uploader?.add(item, piece.data);
      },
      stopped(why) {
        note({ t: 'stopped', take: order.take, part: order.part, segment, at: now(), chunks: recording.chunks, bytes: recording.bytes, why });
        if (page.recording === recording) page.recording = null;
        showRecording();
      },
    },
  );
  page.recording = recording;
  try {
    recording.recorder.start();
  } catch (error) {
    page.recording = null;
    note({ t: 'failed', take: order.take, part: order.part, why: String((error as Error)?.message ?? error) });
    showRecording();
    return -1;
  }
  showRecording();
  return segment;
}

/** Whether the camera's picture lies on its side. null: there is none yet. */
function lying(): boolean | null {
  const { videoWidth, videoHeight } = $<HTMLVideoElement>('self-video');
  return videoWidth ? videoWidth > videoHeight : null;
}

/** Stops the part being recorded. With an order, only if it is that part. */
async function stopRecording(order: StopOrder | null, why = ''): Promise<void> {
  if (order && page.due?.take === order.take && page.due.part === order.part) page.due = null;
  const current = page.recording;
  if (!current) return showRecording();
  if (order && (current.order.take !== order.take || current.order.part !== order.part)) return;
  page.recording = null;
  void why;
  await current.recorder.stop();
  showRecording();
}

function onTrackEnded(kind: 'camera' | 'mic'): void {
  if (!page.joined) return;
  if (over()) return;
  // Nothing was unplugged: a phone takes them back when it locks or rings.
  if (isPhone()) return void (document.hidden || comeBack());
  showHeld();
  banner(kind === 'camera' ? 'Your camera stopped. Plug it in again, or pick another.' : 'Your mic stopped. Plug it in again, or pick another.', { label: 'Settings', run: () => { banner(null); settings(true); } });
}

// ---------------------------------------------------------------- A phone that was locked, or in another app
//
// It takes the camera away meanwhile, and often the mic, and no page can stop that. So once the page is
// back, whatever didn't come back by itself is opened again, and the recording goes on in a new piece.

let coming = false, sooner = false;

async function comeBack(): Promise<void> {
  if (document.hidden || !page.joined || over()) return;
  // Locked again before it was done: once more after this.
  if (coming) return void (sooner = true);
  coming = true;
  try {
    // Most come back by themselves in a moment.
    await new Promise((resolve) => setTimeout(resolve, 1200));
    const kinds = ['camera', 'mic'] as const;
    let opened = false;
    for (const kind of kinds) {
      const track = page[kind];
      if (document.hidden || over()) return;
      if (page.lost[kind] || (track && (track.readyState === 'ended' || track.muted))) {
        await change(kind, true);
        opened ||= !page.lost[kind];
      }
    }
    if (over()) return;
    const dead = kinds.find((kind) => page.lost[kind]);
    if (dead) banner(dead === 'camera' ? 'Your camera is still off. Tap to turn it on again.' : 'Your mic is still off. Tap to turn it on again.', { label: 'Turn on', run: () => { banner(null); void comeBack(); } });
    if (opened) await stopRecording(null, 'Goes on in a new file.');
    if (page.waiting || !page.room) return void (await keepOn());
    // The host may have stopped meanwhile, and this page didn't hear it. So it asks, and records only what it is told to.
    // Without a connection it asks once there is one again.
    if (page.room?.state === ConnectionState.Connected && hostParticipant()) await hostArrived();
  } finally {
    coming = false;
    if (sooner) {
      sooner = false;
      void comeBack();
    } else {
      void keepOn();
      turned();
    }
  }
}

/** At the door again, or without a connection, there is nobody to ask. What was being recorded goes on, as after any lost connection. */
async function keepOn(): Promise<void> {
  if (page.inside && (page.waiting || !page.room) && page.due && !page.recording && !over()) await startRecording(page.due);
}

/** Turned while it records: a movie has one shape, so the other one gets a new piece. */
function turned(): void {
  const now = page.recording, wide = lying();
  if (!now || !isPhone() || wide === null || now.wide === wide || page.swapping || coming) return;
  if (now.wide === null) now.wide = wide;
  else void goOn();
}

/** A piece comes every two seconds. Without one, nothing is being recorded, whatever the recorder says. */
const NOTHING = 9000;

/** iPhone Safari's recorder can start and give nothing: it waits for a mic that never says a word. */
function listenToRecorder(): void {
  const current = page.recording;
  if (!current || !isPhone() || coming || page.swapping) return;
  // Time away doesn't count.
  if (document.hidden) return void (current.heard = now());
  if (now() - current.heard < NOTHING) return;
  current.heard = now();
  page.mute++;
  if (page.mute === 1) return void goOn();
  showRecording();
  banner(`Your phone isn't recording you. ${page.host} still sees and hears you. Tap to try again.`, { label: 'Try again', run: () => { banner(null); void again(); } });
}

/** The camera and mic opened anew, and then the recorder. */
async function again(): Promise<void> {
  for (const kind of ['camera', 'mic'] as const) if (page[kind]) page.lost[kind] = true;
  await comeBack();
}

function wireAway(): void {
  setInterval(listenToRecorder, 1000);
  let recorded = false;
  document.addEventListener('visibilitychange', () => {
    if (document.hidden) {
      recorded = !!page.recording;
      return;
    }
    if (!page.joined || over()) return;
    // The browser lets the display sleep again once the page was away.
    void keepAwake();
    if (!isPhone()) return;
    if (recorded) banner('Your phone may have stopped your camera and mic while you were away. Keep this page open while you talk.', { label: 'OK', run: () => (page.waiting ? showWaiting() : banner(null)) });
    recorded = false;
    void comeBack();
  });
  $('self-video').addEventListener('resize', turned);
}

// ---------------------------------------------------------------- Sending

async function sendPiece(item: Stored, data: Blob): Promise<void> {
  log('send', item.key, data.size);
  const room = page.room;
  if (!room || room.state !== ConnectionState.Connected || !room.remoteParticipants.has(HOST_IDENTITY)) {
    throw new Error('The host is not here.');
  }
  const bytes = new Uint8Array(await data.arrayBuffer());
  await room.localParticipant.sendBytes(bytes, {
    topic: TOPIC_FULL,
    destinationIdentities: [HOST_IDENTITY],
    attributes: chunkAttributes(item),
    name: item.key,
    mimeType: item.mime.split(';')[0],
    compress: false,
  });
}

let lastProgressNote = 0;
function onProgress(progress: Progress): void {
  log('progress', progress.chunks, progress.bytes, progress.sent);
  page.progress = progress;
  updateSending();
  const t = performance.now();
  if (t - lastProgressNote > 2000 || progress.chunks === 0) {
    lastProgressNote = t;
    note({ t: 'progress', chunks: progress.chunks, bytes: progress.bytes, sent: progress.sent });
  }
  if (progress.chunks === 0 && over() && page.room) void finish();
}

function updateSending(): void {
  const { chunks, bytes, sent } = page.progress;
  const pill = $('send');
  if (chunks > 0) {
    pill.hidden = false;
    $('send-text').textContent = page.waiting ? `${size(bytes)} kept here` : `Sending ${size(bytes)}`;
  } else {
    pill.hidden = sent === 0;
    $('send-text').textContent = 'All sent';
  }
  if (!over()) return;
  const line = $('message-send'), host = page.invite?.host || 'the host';
  line.hidden = false;
  if (chunks === 0) line.textContent = sent > 0 ? 'Your recording is sent. You can close this page.' : 'You can close this page.';
  else if (page.shut) line.textContent = `${size(bytes)} of your recording isn't with ${host} yet. It is kept in this browser. Open ${host === 'the host' ? 'the' : `${host}'s`} new link in this same browser, and it is sent once ${host} lets you in.`;
  // Nothing goes out at the door.
  else if (page.waiting) line.textContent = `${size(bytes)} of your recording isn't with ${host} yet. It is kept in this browser, and is sent once ${host} lets you in again. Keep this page open, or open your link again later in this browser.`;
  else if (page.room && hostParticipant()) line.textContent = `Your recording is still being sent to ${host}: ${size(bytes)} left. Keep this page open until it is done.`;
  else line.textContent = `${size(bytes)} of your recording isn't with ${host} yet. It is kept in this browser. Keep this page open, and it is sent if they come back.`;
}

/** false: the host isn't there, so it wasn't sent. */
function note(message: GuestNote): boolean {
  const room = page.room;
  if (!room || room.state !== ConnectionState.Connected || !room.remoteParticipants.has(HOST_IDENTITY)) return false;
  const data = new TextEncoder().encode(JSON.stringify(message));
  void room.localParticipant.publishData(data, { reliable: true, topic: TOPIC, destinationIdentities: [HOST_IDENTITY] }).catch(() => undefined);
  return true;
}

// ---------------------------------------------------------------- In the call

function enterCall(): void {
  show('call');
  // The same controls, in Settings from here on.
  $('settings-home').append($('devices'));
  showPreview();
  showHost();
  showScreen();
  showRecording();
  soundBanner();
}

function showRecording(): void {
  // The host records everybody in the call, so it says so also when this browser makes no copy of its own, or nothing comes
  // out of its recorder. Then it says that only the call is recorded.
  const own = !!page.recording && page.mute < 2, on = own || !!page.due;
  $('rec').classList.toggle('on', on);
  $('rec-text').textContent = own ? 'Recording' : on ? 'Recording the call' : 'Not recording';
  // Once for each take, also to whoever comes in the middle of it. Never over something that has to be read or clicked.
  if (page.due && page.told !== page.due.take && $('banner').hidden) {
    page.told = page.due.take;
    banner(`${page.host} is recording this call.`);
  }
  if (page.joined) showHeld();
}

let bannerTimer: ReturnType<typeof setTimeout> | null = null;
/** It leaves by itself without a button, unless it has to `stay`. */
function banner(text: string | null, action?: { label: string; run: () => void }, stay = false): void {
  if (bannerTimer) clearTimeout(bannerTimer);
  $('banner').hidden = !text;
  $('banner-text').textContent = text ?? '';
  const button = $<HTMLButtonElement>('banner-action');
  button.hidden = !action;
  if (action) {
    button.textContent = action.label;
    button.onclick = action.run;
  } else if (text && !stay) {
    bannerTimer = setTimeout(() => ($('banner').hidden = true), 8000);
  }
}

function soundBanner(): void {
  const room = page.room;
  if (room && !room.canPlaybackAudio) {
    banner('Your browser paused the sound.', { label: 'Turn on sound', run: () => void room.startAudio().then(() => banner(null)) });
  }
}

function wireCall(): void {
  // The same two switches are in the call's bar and on the preview, before the call too.
  const switches = [...document.querySelectorAll<HTMLButtonElement>('[data-switch]')];
  for (const button of switches) {
    const kind = button.dataset.switch as 'camera' | 'mic';
    button.onclick = () => {
      const off = !page.off[kind];
      page.off[kind] = off;
      const track = page[kind];
      if (track) track.enabled = !off;
      void setMuted(kind === 'mic' ? Track.Source.Microphone : Track.Source.Camera, off);
      for (const same of switches.filter((b) => b.dataset.switch === kind)) {
        same.setAttribute('aria-pressed', String(off));
        same.title = kind === 'mic' ? (off ? 'Turn your mic on' : 'Mute your mic') : off ? 'Turn your camera on' : 'Turn your camera off';
      }
      showOff();
      if (kind === 'camera' && page.door) void showFace();
    };
  }
  $('settings-toggle').onclick = () => settings(!!$('settings').hidden);
  $('settings-done').onclick = () => settings(false);
  wireChat();
  wireReactions();
  document.addEventListener('keydown', (e) => {
    if (e.key === 'Escape') {
      settings(false);
      views(false);
      chat(false);
      reactions(false);
    }
  });
  $('stage').onclick = () => {
    settings(false);
    views(false);
  };
  let sure: ReturnType<typeof setTimeout> | null = null;
  $('leave').onclick = () => {
    const button = $('leave');
    if (page.recording && !sure) {
      button.textContent = isPhone() ? 'Sure?' : 'Leave while recording?';
      button.classList.add('sure');
      sure = setTimeout(() => {
        sure = null;
        button.textContent = 'Leave';
        button.classList.remove('sure');
      }, 4000);
      return;
    }
    if (sure) clearTimeout(sure);
    sure = null;
    button.textContent = 'Leave';
    button.classList.remove('sure');
    void leave();
  };
}

function sheet(name: 'settings' | 'views' | 'chat' | 'reactions', toggle: string, on: boolean): void {
  $(name).hidden = !on;
  $(toggle).setAttribute('aria-expanded', String(on));
}

function settings(on: boolean): void {
  if (on === !$('settings').hidden) return;
  sheet('settings', 'settings-toggle', on);
  if (!on) return stopMeter();
  views(false);
  chat(false);
  reactions(false);
  $('lobby-problem').hidden = true;
  showPreview();
  void listDevices();
  startMeter();
}

function views(on: boolean): void {
  sheet('views', 'view-toggle', on);
  if (on) {
    settings(false);
    chat(false);
    reactions(false);
  }
}

// ---------------------------------------------------------------- Chat. It goes through the host, and is on no recording.

const talk = { to: 'all' as ChatTo, unread: 0 };

function chat(on: boolean): void {
  if (on === !$('chat').hidden) return;
  sheet('chat', 'chat-toggle', on);
  if (!on) return;
  settings(false);
  views(false);
  reactions(false);
  talk.unread = 0;
  showUnread();
  const list = $('chat-list');
  list.scrollTop = list.scrollHeight;
  $('chat-text').focus();
}

// ---------------------------------------------------------------- Reactions. They show for a moment, and are on no recording.

function reactions(on: boolean): void {
  if (on === !$('reactions').hidden) return;
  sheet('reactions', 'react-toggle', on);
  if (!on) return;
  settings(false);
  views(false);
  chat(false);
}

function wireReactions(): void {
  $('react-toggle').onclick = () => reactions(!!$('reactions').hidden);
  for (const emoji of REACTIONS) {
    const button = document.createElement('button');
    button.type = 'button';
    button.textContent = emoji;
    button.onclick = () => {
      if (note({ t: 'react', emoji })) rise(emoji);
    };
    $('reactions').append(button);
  }
}

function rise(emoji: string): void {
  const air = $('air');
  if (!REACTIONS.includes(emoji) || air.childElementCount >= 30) return;
  const one = document.createElement('span');
  one.textContent = emoji;
  one.className = `at${air.childElementCount % 5}`;
  air.append(one);
  setTimeout(() => one.remove(), 2500);
}

function showUnread(): void {
  $('chat-count').hidden = talk.unread === 0;
  $('chat-count').textContent = talk.unread > 9 ? '9+' : String(talk.unread);
  $('chat-toggle').setAttribute('aria-label', talk.unread ? `Chat, ${talk.unread} new` : 'Chat');
}

function line(who: string, text: string, only: string | null, own: boolean): void {
  const list = $('chat-list'), row = document.createElement('li'), head = document.createElement('small'), body = document.createElement('p');
  row.classList.toggle('own', own);
  head.textContent = only ? `${who}, ${only}` : who;
  // Made here, never from HTML: what somebody wrote stays text.
  body.append(...links(text).map((part) => {
    if (!part.href) return document.createTextNode(part.text);
    const a = document.createElement('a');
    a.href = part.href;
    a.target = '_blank';
    a.rel = 'noopener noreferrer';
    a.textContent = part.text;
    return a;
  }));
  row.append(head, body);
  list.append(row);
  while (list.children.length > 300) list.firstElementChild!.remove();
  $('chat-none').hidden = true;
  list.scrollTop = list.scrollHeight;
}

function heard(note: { name: unknown; text: unknown; only: unknown }): void {
  const text = chatText(note.text);
  if (!text) return;
  line(String(note.name || page.host).slice(0, 80), text, note.only === true ? 'only to you' : null, false);
  if (!$('chat').hidden) return;
  talk.unread += 1;
  showUnread();
}

function wireChat(): void {
  const host = page.host, box = $<HTMLInputElement>('chat-text');
  $('chat-toggle').onclick = () => chat(!!$('chat').hidden);
  $('chat-done').onclick = () => chat(false);
  $('chat-host').textContent = `Only ${host}`;
  for (const button of document.querySelectorAll<HTMLButtonElement>('[data-to]')) {
    button.onclick = () => {
      talk.to = button.dataset.to as ChatTo;
      for (const b of document.querySelectorAll('[data-to]')) b.setAttribute('aria-pressed', String(b === button));
      box.focus();
    };
  }
  $<HTMLFormElement>('chat-form').onsubmit = (e) => {
    e.preventDefault();
    const text = chatText(box.value);
    if (!text) return;
    // What wasn't sent stays in the box.
    if (!note({ t: 'chat', to: talk.to, text })) return void ($('chat-problem').hidden = false);
    $('chat-problem').hidden = true;
    line('You', text, talk.to === 'host' ? `only to ${host}` : null, true);
    box.value = '';
  };
}

// ---------------------------------------------------------------- The shared screen, as this guest wants to see it

type View = 'stage' | 'side' | 'people';
/** Which of the small pictures a phone shows. */
const seen = { host: true, self: true };
/** Kept in this browser. It changes nothing for anybody else, and nothing in the recording. */
const look = { view: 'stage' as View, side: 'left' as 'left' | 'right', share: 0 };

const stage = (): HTMLElement => $('stage');

let pointing = false, lastPoint = -Infinity, pointingTrack = '';
function setPointing(active: boolean) {
  pointing = active;
  $('point').textContent = active ? 'Stop pointing' : 'Point';
  $('point').setAttribute('aria-pressed', String(active));
  $('screen-video').style.cursor = active ? 'crosshair' : '';
}

function sendPoint(event: PointerEvent) {
  const room = page.room, video = $<HTMLVideoElement>('screen-video');
  if (!pointing || !room || !page.inside || over() || event.pointerType === 'touch' || !pointingTrack) return;
  const click = event.type === 'pointerdown', at = performance.now();
  if (!click && at - lastPoint < 35) return;
  const box = video.getBoundingClientRect();
  const point = position(box.width, box.height, video.videoWidth, video.videoHeight, event.clientX - box.left, event.clientY - box.top);
  if (!point) return;
  lastPoint = at;
  const data = new TextEncoder().encode(JSON.stringify({ ...point, click, share: pointingTrack.slice(6) }));
  void room.localParticipant.publishData(data, { topic: POINT, reliable: false, destinationIdentities: [HOST_IDENTITY] }).catch(() => undefined);
}

function showScreen(): void {
  const pub = hostParticipant()?.getTrackPublication(Track.Source.ScreenShare);
  const phone = isPhone(), was = stage().classList.contains('sharing');
  const there = !!pub?.track && !over(), on = there && (phone || look.view !== 'people');
  $('view-toggle').hidden = !there && !phone;
  if (!there && !phone) views(false);
  stage().classList.toggle('sharing', on);
  $('shared').hidden = !on;
  const track = on && !phone && pub?.trackName.startsWith('point-') ? pub.trackName : '';
  if (track !== pointingTrack) { pointingTrack = track; setPointing(false); }
  $('point').hidden = !track;
  $('grip').hidden = !on || phone;
  // The host is the call itself while no screen is shared, so then only your own picture can go.
  stage().classList.toggle('no-host', phone && on && !seen.host);
  stage().classList.toggle('no-self', phone && !seen.self);
  $('see-host').hidden = !on;
  $('see-host').textContent = page.host;
  for (const who of ['host', 'self'] as const) $(`see-${who}`).setAttribute('aria-pressed', String(seen[who]));
  if (was !== on) {
    wholeScreen();
    awake();
  }
  stage().dataset.side = look.side;
  if (look.share) stage().style.setProperty('--share', `${look.share}%`);
  else if (look.view === 'side') stage().style.setProperty('--share', '50%');
  else stage().style.removeProperty('--share');
  $('grip').setAttribute('aria-valuenow', String(Math.round(look.share || (look.view === 'side' ? 50 : 78))));
  for (const button of document.querySelectorAll<HTMLButtonElement>('[data-view]')) button.setAttribute('aria-pressed', String(button.dataset.view === look.view));
  $<HTMLButtonElement>('flip').disabled = look.view === 'people';
}

function wireView(): void {
  const view = remember('oc.view'), side = remember('oc.side'), share = Number(remember('oc.share'));
  if (view === 'stage' || view === 'side' || view === 'people') look.view = view;
  if (side === 'right') look.side = side;
  if (share >= 25 && share <= 90) look.share = share;
  const keep = () => {
    remember('oc.view', look.view);
    remember('oc.side', look.side);
    remember('oc.share', String(look.share));
    showScreen();
  };
  $('point').onclick = () => setPointing(!pointing);
  $('screen-video').onpointermove = sendPoint;
  $('screen-video').onpointerdown = sendPoint;
  $('view-toggle').onclick = () => views(!!$('views').hidden);
  for (const button of document.querySelectorAll<HTMLButtonElement>('[data-view]')) {
    button.onclick = () => {
      look.view = button.dataset.view as View;
      look.share = 0;
      keep();
    };
  }
  $('flip').onclick = () => {
    look.side = look.side === 'left' ? 'right' : 'left';
    keep();
  };
  for (const who of ['host', 'self'] as const) {
    seen[who] = remember(`oc.see.${who}`) !== '0';
    $(`see-${who}`).onclick = () => {
      seen[who] = !seen[who];
      remember(`oc.see.${who}`, seen[who] ? '1' : '0');
      showScreen();
    };
  }
  // iPhone Safari may not let a page do this: then turning the phone is the way.
  $('fill').hidden = !document.fullscreenEnabled;
  $('fill').onclick = () => {
    void (document.fullscreenElement ? document.exitFullscreen() : document.documentElement.requestFullscreen()).catch(() => undefined);
    views(false);
  };
  document.addEventListener('fullscreenchange', () => ($('fill').textContent = document.fullscreenElement ? 'Leave full screen' : 'Full screen'));
  $('picks-toggle').onclick = () => {
    const open = $('devices').classList.toggle('picking');
    $('picks-toggle').setAttribute('aria-expanded', String(open));
  };
  wirePhone({ changed: showScreen, open: () => ['settings', 'views', 'chat', 'reactions'].some((id) => !$(id).hidden) });
  // The line between the two is dragged. A double-click puts it back.
  const grip = $('grip'), stage = $('stage');
  const upright = () => matchMedia('(orientation: portrait)').matches;
  const to = (share: number) => (look.share = Math.min(90, Math.max(25, share)));
  grip.onpointerdown = (e) => {
    grip.setPointerCapture(e.pointerId);
    stage.classList.add('dragging');
    e.preventDefault();
  };
  grip.onpointermove = (e) => {
    if (!grip.hasPointerCapture(e.pointerId)) return;
    const box = stage.getBoundingClientRect();
    const at = upright() ? (e.clientY - box.top) / box.height : (e.clientX - box.left) / box.width;
    to((look.side === 'left' ? at : 1 - at) * 100);
    showScreen();
  };
  grip.onpointerup = grip.onpointercancel = () => {
    stage.classList.remove('dragging');
    keep();
  };
  grip.ondblclick = () => {
    look.share = 0;
    keep();
  };
  grip.onkeydown = (e) => {
    const step = { ArrowLeft: -2, ArrowUp: -2, ArrowRight: 2, ArrowDown: 2 }[e.key];
    if (!step) return;
    to((look.share || (look.view === 'side' ? 50 : 78)) + (look.side === 'left' ? step : -step));
    keep();
    e.preventDefault();
  };
}

async function setMuted(source: Track.Source, muted: boolean): Promise<void> {
  // A muted camera records black and a muted mic records silence, here and in the call.
  const pub = page.room?.localParticipant.getTrackPublication(source);
  if (!pub?.track) return;
  await (muted ? pub.track.mute() : pub.track.unmute()).catch(() => undefined);
}

/** Camera and mic off, and out of the call. What is left to send keeps going. */
async function hangUp(): Promise<void> {
  stopDisplay();
  waitForHost(false);
  settings(false);
  views(false);
  page.due = null;
  const last = stopRecording(null, 'Left the call.');
  // Off at once: the recorder may take a moment to hand over the end.
  const room = page.room, tracks = [page.camera, page.mic].filter((t) => t !== null);
  for (const track of tracks) track.stop();
  page.camera = page.mic = null;
  void showFace();
  await last;
  if (room) for (const track of tracks) await room.localParticipant.unpublishTrack(track, false).catch(() => undefined);
  for (const el of document.querySelectorAll('audio')) el.remove();
  void page.wakeLock?.release().catch(() => undefined);
  page.wakeLock = null;
}

async function leave(): Promise<void> {
  page.left = true;
  await hangUp();
  page.uploader!.rate.unlimited = true;
  tell('You left the call', '', { label: 'Join again', run: () => location.reload() });
  if (page.progress.chunks === 0) await finish();
}

/** `open`: the host left, and this link works again next time. */
async function callEnded(open: boolean): Promise<void> {
  if (page.ended || page.removed) return;
  page.ended = true;
  await hangUp();
  page.uploader!.rate.unlimited = true;
  const link = doored();
  if (link && open) tell(`${page.host} left the room`, 'Your link still works. You can wait for them here.', { label: 'Wait in the room', run: () => location.reload() });
  else if (link) tell('This room is closed', `Ask ${page.invite?.host || 'the host'} for a new link to talk again.`);
  else tell('The call has ended', '');
  if (page.progress.chunks === 0) await finish();
}

/** Everything is sent: out of the call for good. */
async function finish(): Promise<void> {
  log('finish');
  const room = page.room;
  turn++;
  void leaveDoor();
  page.room = null;
  page.uploader?.stop();
  await room?.disconnect(false).catch(() => undefined);
  updateSending();
}

async function keepAwake(): Promise<void> {
  try {
    const lock = await (navigator as Navigator & { wakeLock?: { request(type: 'screen'): Promise<{ release(): Promise<void> }> } }).wakeLock?.request('screen');
    page.wakeLock = lock ?? null;
  } catch {
    page.wakeLock = null;
  }
}

// Quality of the connection sets the sending speed.
setInterval(() => {
  const room = page.room;
  if (room?.state === ConnectionState.Connected) page.uploader?.rate.quality(String(room.localParticipant.connectionQuality));
}, 5000);

void start();
