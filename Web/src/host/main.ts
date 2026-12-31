import { POINT, readPoint } from '../core/pointer.ts';
// The host page: the call as OpenCam runs it, inside the guest card of its window.
//
// It shows and plays the guests, sends the host's camera and mic, tells guests when to record and
// takes in the pieces of their own recordings, which OpenCam writes to the take. It also records a
// call quality copy of each guest here, as a spare. OpenCam drives it through the bridge (bridge.ts);
// every message is in ../core/protocol.ts.

import {
  ConnectionState,
  DisconnectReason,
  Room,
  RoomEvent,
  Track,
  VideoPresets,
  VideoQuality,
  type RemoteParticipant,
  type RemoteTrack,
  type RemoteTrackPublication,
  RpcError,
} from 'livekit-client';
import { ClockEstimate } from '../core/clock.ts';
import { Quality } from '../core/quality.ts';
import {
  HOST_IDENTITY,
  MAX_CHUNK_BYTES,
  RPC,
  TOPIC,
  TOPIC_FULL,
  VERSION,
  chunkKey,
  guestAllowed,
  now,
  readChunkAttributes,
  takeAllowed,
  readVisits,
  whoSees,
  type CameraSource,
  type Fit,
  type FromApp,
  type Place,
  type GuestNote,
  type GuestState,
  type Hello,
  type HelloReply,
  PROOF,
  chatText,
  REACTIONS,
  type HostNote,
  type MicSource,
  type RecordOrder,
  type RoomState,
  type ScreenSource,
  type Visit,
} from '../core/protocol.ts';
import { readFace } from '../core/door.ts';
import { HELLOS_MOST, Intake, LATER_MOST, NOTES_MOST, Rate, readUpTo } from '../core/limits.ts';
import { drawFit } from './draw.ts';
import { PieceRecorder, type Piece } from '../core/recorder.ts';
import { listen, toApp } from './bridge.ts';
import { CallCopy } from './callcopy.ts';
import { openCamera, openMic, openScreen, type Feed, type ScreenFeed } from './media.ts';

interface CopyRun {
  take: string;
  part: number;
  at: number;
  mime: string;
  width: number;
  height: number;
}

interface Guest {
  identity: string;
  /** Which time they came. LiveKit can put a new visit into the same participant without a word. */
  visit: string;
  participant: RemoteParticipant;
  tile: HTMLElement;
  video: HTMLVideoElement;
  placeholder: HTMLElement;
  initial: HTMLElement;
  words: HTMLElement;
  audioTrack: MediaStreamTrack | null;
  clock: ClockEstimate;
  pings: number;
  pingTimer: ReturnType<typeof setTimeout> | null;
  told: { offset: number; error: number } | null;
  hello: Hello | null;
  /** Chat for them from before their hello: until then their page may not hear anything yet. */
  later: HostNote[];
  copy: CallCopy;
  /** What each segment of the call copy belongs to. */
  copyRuns: Map<number, CopyRun>;
  screen?: { track: RemoteTrack; video: HTMLVideoElement; timer: ReturnType<typeof setInterval>; recorder?: PieceRecorder };
  /** The part the call copy is recording now. */
  copyPart: { take: string; part: number } | null;
  /** Keys to answer, sent together. */
  acks: string[];
  ackTimer: ReturnType<typeof setTimeout> | null;
  /** One thing at a time to OpenCam, so pieces arrive in order. */
  queue: Promise<void>;
  /** The host took them out: not seen or heard any more, and what they recorded keeps coming. */
  removed: boolean;
  /** Plays their sound. */
  audio?: HTMLMediaElement;
  /** How loud the host hears them, on top of `page.volume`. */
  volume: number;
  /** Whether their connection has been weak long enough to say so. */
  line: Quality;
  /** Pieces of theirs in memory here. */
  intake: Intake;
  /** Word of their recorder. */
  points: Rate;
  notes: Rate;
  /** What is left to come, as they said last. OpenCam hears it now and then, however often they say it. */
  left: { chunks: number; bytes: number; sent: number } | null;
  /** When they wrote lately. */
  wrote: number[];
  /** When they sent reactions lately. */
  reacted: number[];
}

/** Somebody who waits. Their camera is small and hidden here, and goes to OpenCam as a picture now and then. */
interface Knock {
  visit: string;
  participant: RemoteParticipant;
  video: HTMLVideoElement;
  timer: ReturnType<typeof setInterval>;
}

const page = {
  room: null as Room | null,
  camera: null as Feed | null,
  mic: null as MediaStreamTrack | null,
  /** What the host shares, and the picture of it that goes out. */
  sharing: null as ScreenSource | null,
  screen: null as ScreenFeed | null,
  /** Whom OpenCam let in, and which visit of theirs. Nobody else sees or hears the host, and nothing is taken from them. */
  allowed: new Map<string, string>(),
  /** In the call without that, with a pass their page kept from another time. OpenCam has the call server let them go. */
  strangers: new Map<string, { participant: RemoteParticipant; visit: string }>(),
  /** How often each of them says hello, whether they were let in or not. */
  hellos: new Map<string, Rate>(),
  /** Guests who were taken out. Their link still opens, so they stay out by name. */
  removed: new Set<string>(),
  /** The camera and mic OpenCam asked for last, and the ones that go out. */
  wants: { camera: { kind: 'none' } as CameraSource, mic: null as MicSource | null },
  sends: { camera: '', mic: '' },
  cameraMuted: false,
  micMuted: false,
  volume: 1,
  /** Where OpenCam says each guest is drawn, and in circles or not. null: in a grid. */
  places: null as Record<string, Place> | null,
  round: false,
  recording: null as RecordOrder | null,
  ended: false,
  guests: new Map<string, Guest>(),
  /** The next segment of each guest's call copy. It outlives their visits, so one who comes back in the same part gets new names. */
  copySegments: new Map<string, number>(),
  /** Who opened their link and isn't let in yet: only OpenCam sees them. */
  knocks: new Map<string, Knock>(),
  why: '' as string,
};

const $ = (id: string) => document.getElementById(id)!;

// ---------------------------------------------------------------- From OpenCam

listen(async (message: FromApp) => {
  switch (message.type) {
    case 'connect':
      return connect(message.url, message.token, message.camera, message.mic, message.fit);
    case 'record':
      return record({ take: message.take, part: message.part, videoKbps: message.videoKbps });
    case 'stop':
      return stop(message.take, message.part);
    case 'ack':
      return ack(message.guest, message.key);
    case 'mute':
      return mute(message.mic, message.camera);
    case 'devices':
      page.wants = { camera: message.camera, mic: message.mic };
      return own();
    case 'volume': {
      const value = Math.min(Math.max(Number(message.value) || 0, 0), 1), one = message.guest ? page.guests.get(message.guest) : undefined;
      if (one) one.volume = value;
      else if (message.guest) return;
      else page.volume = value;
      for (const guest of page.guests.values()) loud(guest);
      return;
    }
    case 'hush':
      for (const guest of page.guests.values()) {
        if (!guest.removed && (message.guest === null || guest.identity === message.guest)) void tellGuest(guest.identity, { t: 'mute' });
      }
      return;
    case 'fit':
      return setFit(message.fit);
    case 'places':
      page.places = message.places;
      page.round = message.round;
      return layout();
    case 'screen':
      page.sharing = message.screen;
      return share();
    case 'picture':
      return page.screen?.next();
    case 'chat':
      return chat(message.to, message.but, message.name, message.text);
    case 'react':
      return react(message.emoji, message.but);
    case 'face':
      return face(message.guest, message.data);
    case 'let':
      return allow(message.guests);
    case 'remove':
      return remove(message.guest);
    case 'end':
      return end(message.open === true);
    case 'leave':
      return leave(message.open === true);
  }
});

toApp({ type: 'ready', version: VERSION });

// ---------------------------------------------------------------- Connecting

async function connect(url: string, token: string, camera: CameraSource, mic: MicSource | null, fit?: Fit): Promise<void> {
  if (page.room) await leave();
  page.ended = false;
  page.removed.clear();
  page.why = '';
  page.wants = { camera, mic };
  if (fit) setFit(fit);
  const room = new Room({
    // The host wants each guest at their best, whatever size the card is: the spare copy is made from it.
    adaptiveStream: false,
    dynacast: true,
    publishDefaults: {
      videoCodec: 'h264',
      simulcast: true,
      videoEncoding: { maxBitrate: 4_500_000, maxFramerate: 30 },
      videoSimulcastLayers: [VideoPresets.h360, VideoPresets.h720],
      red: true,
      dtx: false,
    },
  });
  page.room = room;
  // Before anything goes out: LiveKit starts with everybody allowed.
  letSee();
  wire(room);
  emptyText('Starting the call');
  report();
  try {
    await room.connect(url, token);
  } catch (error) {
    page.room = null;
    page.why = String((error as Error)?.message ?? error);
    toApp({ type: 'error', code: 'connect', message: page.why });
    emptyText("Couldn't reach the call server");
    report();
    return;
  }
  letSee();
  void room.startAudio().catch(() => undefined);
  for (const participant of room.remoteParticipants.values()) arrived(participant);
  layout();
  report();
  await own();
  await share();
  report();
}

function wire(room: Room): void {
  room.registerRpcMethod(RPC.hello, async (data) => {
    const hellos = page.hellos.get(data.callerIdentity) ?? new Rate(HELLOS_MOST, 10_000);
    page.hellos.set(data.callerIdentity, hellos);
    if (!hellos.ok(now())) throw new RpcError(1, 'Too often.');
    const participant = room.remoteParticipants.get(data.callerIdentity);
    // LiveKit may tell this page about them a few seconds later than it lets them ask.
    if (!participant && guestAllowed(data.callerIdentity)) return JSON.stringify({ version: VERSION, recording: null, ended: page.ended, waits: true } satisfies HelloReply);
    if (!participant || !guestAllowed(participant.identity)) {
      return JSON.stringify({ version: VERSION, recording: null, ended: page.ended, chat: true, react: true } satisfies HelloReply);
    }
    const guest = came(participant);
    if (!guest) return JSON.stringify({ version: VERSION, recording: null, ended: page.ended, waits: true } satisfies HelloReply);
    guest.hello = readHello(data.payload);
    report();
    const reply: HelloReply = { version: VERSION, recording: page.ended || guest.removed ? null : page.recording, ended: page.ended, removed: guest.removed, chat: true, react: true };
    // After the answer, on the same line.
    setTimeout(() => guest.later.splice(0).forEach((note) => void tellGuest(guest.identity, note)), 0);
    return JSON.stringify(reply);
  });

  room.registerByteStreamHandler(TOPIC_FULL, async (reader, sender) => {
    const info = readChunkAttributes(reader.info.attributes);
    sameVisits();
    // LiveKit says nothing about the size of a piece of 0 bytes, and the last one of every recording is that. So whoever says
    // no size may send nothing.
    const guest = page.guests.get(sender.identity), size = reader.info.size ?? 0;
    // Too much at a time is dropped, and comes again.
    if (!guest || !info || size > MAX_CHUNK_BYTES || !guest.intake.take(size)) {
      await readUpTo(reader, 0);
      return;
    }
    let parts: Uint8Array[] | null = null;
    try {
      parts = await readUpTo(reader, size);
    } finally {
      if (!parts) guest.intake.done(size);
    }
    if (!parts) return;
    const blob = new Blob(parts as BlobPart[], { type: 'video/mp4' });
    send(guest, async () => {
      try {
        toApp({ type: 'full', guest: guest.identity, key: chunkKey(info), ...info, data: await base64(blob) });
      } finally {
        guest.intake.done(size);
      }
    });
  });

  room.on(RoomEvent.DataReceived, (payload, participant, _kind, topic) => {
    if (topic === POINT && participant && room === page.room && !page.ended) {
      const guest = page.guests.get(participant.identity);
      if (!guest || guest.removed || page.removed.has(guest.identity) || guest.visit !== participant.sid ||
          page.allowed.get(guest.identity) !== participant.sid || !guest.points.ok(now()) || !page.screen?.is(page.sharing)) return;
      const point = readPoint(payload, page.sharing?.share);
      if (point) toApp({ type: 'point', guest: guest.identity, visit: guest.visit, ...point });
      return;
    }
    if (topic !== TOPIC || !participant || participant.identity === HOST_IDENTITY) return;
    sameVisits();
    const guest = page.guests.get(participant.identity);
    if (!guest) return;
    let note: GuestNote;
    try {
      note = JSON.parse(new TextDecoder().decode(payload));
    } catch {
      return;
    }
    void onNote(guest, note);
  });

  room.on(RoomEvent.ParticipantConnected, (p) => {
    // First of all: somebody new under a name that was let in gets nothing of the host.
    letSee();
    arrived(p);
    layout();
    report();
  });
  room.on(RoomEvent.ParticipantAttributesChanged, (_changed, p) => page.knocks.has(p.identity) && report());
  room.on(RoomEvent.ParticipantDisconnected, (p) => {
    noKnock(p.identity);
    page.strangers.delete(p.identity);
    letSee();
    void removeGuest(p.identity);
    report();
  });
  room.on(RoomEvent.TrackSubscribed, (track, pub, p) => onTrack(track, pub, p));
  room.on(RoomEvent.TrackUnsubscribed, (track, _pub, p) => {
    track.detach().forEach((el) => el.tagName === 'AUDIO' && el.remove());
    const guest = page.guests.get(p.identity);
    if (guest?.screen?.track === track) void dropScreen(guest);
    if (guest && track.kind === Track.Kind.Audio && guest.audioTrack === track.mediaStreamTrack) guest.audioTrack = null;
    if (guest) showGuest(guest);
    report();
  });
  room.on(RoomEvent.TrackMuted, (_pub, p) => refresh(p.identity));
  room.on(RoomEvent.TrackUnmuted, (_pub, p) => refresh(p.identity));
  room.on(RoomEvent.ParticipantNameChanged, (_name, p) => refresh(p.identity));
  room.on(RoomEvent.ConnectionStateChanged, () => report());
  room.on(RoomEvent.Reconnected, () => {
    // Guests may have missed a part starting while this page was away.
    letSee();
    if (page.recording) for (const guest of page.guests.values()) void orderRecord(guest, page.recording);
  });
  room.on(RoomEvent.Disconnected, (reason) => {
    if (page.room !== room) return;
    page.why = reason === undefined ? '' : DisconnectReason[reason] ?? String(reason);
    page.room = null;
    for (const identity of [...page.knocks.keys()]) noKnock(identity);
    page.strangers.clear();
    for (const identity of [...page.guests.keys()]) void removeGuest(identity);
    closeOwn();
    emptyText('The call has ended');
    report();
  });
}

function readHello(payload: string): Hello | null {
  try {
    const h = JSON.parse(payload) as Hello;
    return {
      version: Number(h.version) || 0,
      name: String(h.name ?? '').slice(0, 40),
      canRecord: h.canRecord === true,
      mime: String(h.mime ?? '').slice(0, 120),
      pending: { chunks: Number(h.pending?.chunks) || 0, bytes: Number(h.pending?.bytes) || 0 },
    };
  } catch {
    return null;
  }
}

// ---------------------------------------------------------------- Guests

/**
 * Somebody opened their link. They wait until they say hello or send their mic: the call server lets nobody
 * do either before OpenCam has let them in. It doesn't tell this page what each of them may do.
 */
function arrived(participant: RemoteParticipant): void {
  if (guestAllowed(participant.identity) && !page.guests.has(participant.identity)) knock(participant);
}

/** They can say hello or send a mic, so the call server has them in. null: OpenCam doesn't, and is told that they are here. */
function came(participant: RemoteParticipant): Guest | null {
  if (page.allowed.get(participant.identity) !== participant.sid) {
    noKnock(participant.identity);
    page.strangers.set(participant.identity, { participant, visit: participant.sid });
    for (const pub of participant.trackPublications.values()) (pub as RemoteTrackPublication).setSubscribed(false);
    report();
    return null;
  }
  // Here before OpenCam said which visit it let in: what they send was turned away until now.
  if (page.strangers.delete(participant.identity)) for (const pub of participant.trackPublications.values()) (pub as RemoteTrackPublication).setSubscribed(true);
  const known = page.guests.get(participant.identity);
  noKnock(participant.identity);
  const guest = addGuest(participant);
  if (known) return guest;
  // What they sent while they waited is here already.
  for (const pub of participant.trackPublications.values()) {
    if (pub.track) onTrack(pub.track as RemoteTrack, pub as RemoteTrackPublication, participant);
    else if (pub.source === Track.Source.ScreenShare) (pub as RemoteTrackPublication).setSubscribed(true);
  }
  layout();
  return guest;
}

function knock(participant: RemoteParticipant): void {
  const known = page.knocks.get(participant.identity);
  if (known) return void (known.participant = participant);
  const video = document.createElement('video');
  video.muted = video.playsInline = video.autoplay = true;
  video.className = 'knock';
  document.body.append(video);
  const canvas = document.createElement('canvas');
  const timer = setInterval(() => {
    const { videoWidth: w, videoHeight: h } = video;
    if (!w || !h || video.readyState < 2) return;
    canvas.width = 320;
    canvas.height = Math.round((320 * h) / w);
    canvas.getContext('2d')!.drawImage(video, 0, 0, canvas.width, canvas.height);
    toApp({ type: 'knock', guest: participant.identity, picture: canvas.toDataURL('image/jpeg', 0.7).split(',')[1] ?? '' });
  }, 1000);
  page.knocks.set(participant.identity, { visit: participant.sid, participant, video, timer });
  for (const pub of participant.trackPublications.values()) {
    if (pub.track) onTrack(pub.track as RemoteTrack, pub as RemoteTrackPublication, participant);
  }
}

/** Faces being opened. One at a time for each, and never many: what is dropped comes again in ten seconds. */
const faces = new Set<string>();
const FACES_MOST = 24;

/** A picture from somebody at the door, whom this page never sees. It is opened here and drawn anew, so OpenCam gets one this page made. */
async function face(guest: unknown, data: unknown): Promise<void> {
  if (!guestAllowed(guest) || faces.has(guest) || faces.size >= FACES_MOST) return;
  const bytes = readFace(data);
  if (!bytes) return;
  faces.add(guest);
  try {
    const picture = await createImageBitmap(new Blob([bytes], { type: 'image/jpeg' }));
    try {
      const { width, height } = picture, canvas = document.createElement('canvas');
      if (!width || !height || width > 640 || height > 1280) return;
      canvas.width = Math.min(320, width);
      canvas.height = Math.max(1, Math.round((canvas.width * height) / width));
      canvas.getContext('2d')!.drawImage(picture, 0, 0, canvas.width, canvas.height);
      const made = canvas.toDataURL('image/jpeg', 0.7).split(',')[1];
      if (made) toApp({ type: 'knock', guest, picture: made });
    } finally {
      picture.close();
    }
  } catch {
    // Not a picture. Whoever sent it gets no answer, and nothing here changes.
  } finally {
    faces.delete(guest);
  }
}

function noKnock(identity: string): void {
  const one = page.knocks.get(identity);
  if (!one) return;
  clearInterval(one.timer);
  one.video.srcObject = null;
  one.video.remove();
  page.knocks.delete(identity);
}

function addGuest(participant: RemoteParticipant): Guest {
  const known = page.guests.get(participant.identity);
  if (known) {
    known.participant = participant;
    return known;
  }
  const tile = document.createElement('div');
  tile.className = 'tile';
  const video = document.createElement('video');
  video.autoplay = true;
  video.playsInline = true;
  video.muted = true;
  const placeholder = document.createElement('div');
  placeholder.className = 'placeholder';
  const initial = document.createElement('div');
  initial.className = 'initial';
  const words = document.createElement('p');
  placeholder.append(initial, words);
  tile.append(video, placeholder);
  $('guests').append(tile);
  const guest: Guest = {
    identity: participant.identity,
    visit: participant.sid,
    participant,
    tile,
    video,
    placeholder,
    initial,
    words,
    audioTrack: null,
    clock: new ClockEstimate(),
    pings: 0,
    pingTimer: null,
    told: null,
    hello: null,
    later: [],
    copy: null as unknown as CallCopy,
    copyRuns: new Map(),
    copyPart: null,
    acks: [],
    ackTimer: null,
    queue: Promise.resolve(),
    removed: page.removed.has(participant.identity),
    volume: 1,
    line: new Quality(),
    intake: new Intake(),
    points: new Rate(32, 1000),
    notes: new Rate(NOTES_MOST, 10_000),
    left: null,
    wrote: [],
    reacted: [],
  };
  guest.copy = new CallCopy(video, () => guestName(guest), () => showsPicture(guest), () => nextCopySegment(guest.identity), {
    started(segment, at, mime, width, height) {
      const part = guest.copyPart;
      if (part) guest.copyRuns.set(segment, { ...part, at, mime, width, height });
    },
    piece(segment, piece) {
      const run = guest.copyRuns.get(segment);
      if (run) sendBackup(guest, segment, run, piece);
    },
    stopped() {},
  });
  page.guests.set(guest.identity, guest);
  layout();
  showGuest(guest);
  void ping(guest);
  return guest;
}

async function removeGuest(identity: string): Promise<void> {
  const guest = page.guests.get(identity);
  if (!guest) return;
  page.guests.delete(identity);
  if (guest.pingTimer) clearTimeout(guest.pingTimer);
  flushAcks(guest);
  await dropScreen(guest);
  await guest.copy.stop();
  guest.copyPart = null;
  guest.video.srcObject = null;
  guest.tile.remove();
  layout();
  report();
}

function onTrack(track: RemoteTrack, pub: RemoteTrackPublication, participant: RemoteParticipant): void {
  if (!guestAllowed(participant.identity)) return;
  sameVisits();
  if (page.strangers.has(participant.identity)) return pub.setSubscribed(false);
  if (pub.source === Track.Source.ScreenShare) {
    const owner = page.guests.get(participant.identity);
    if (!owner || owner.removed || owner.visit !== participant.sid || page.allowed.get(owner.identity) !== owner.visit || track.kind !== Track.Kind.Video) return pub.setSubscribed(false);
    if (owner.screen?.track !== track) {
      pub.setVideoQuality(VideoQuality.HIGH);
      watchScreen(owner, track);
    }
    return;
  }
  if (pub.source !== Track.Source.Camera && pub.source !== Track.Source.Microphone) return pub.setSubscribed(false);
  if (!page.guests.has(participant.identity)) {
    if (track.kind !== Track.Kind.Video) return void came(participant);
    knock(participant);
    pub.setVideoQuality(VideoQuality.LOW);
    track.attach(page.knocks.get(participant.identity)!.video);
    return;
  }
  const guest = page.guests.get(participant.identity)!;
  if (guest.removed) return pub.setSubscribed(false);
  if (track.kind === Track.Kind.Video) {
    pub.setVideoQuality(VideoQuality.HIGH);
    track.attach(guest.video);
  } else if (track.kind === Track.Kind.Audio) {
    const audio = track.attach();
    audio.hidden = true;
    document.body.append(audio);
    guest.audio = audio;
    loud(guest);
    guest.audioTrack = track.mediaStreamTrack;
    if (guest.copy.running) void guest.copy.restart(guest.audioTrack);
  }
  showGuest(guest);
  // A guest's picture and sound come one after the other: the copy starts once both had a moment.
  if (page.recording && !guest.copy.running) setTimeout(() => startCopy(guest), 500);
  layout();
  report();
}

function loud(guest: Guest): void {
  if (guest.audio) guest.audio.volume = page.volume * guest.volume;
}

/** Each guest's level, as it comes in: before the host's own volume for them. From the sound's statistics, as browsers leave the quicker reading empty. */
async function level(guest: Guest): Promise<number> {
  const mic = guest.participant.getTrackPublication(Track.Source.Microphone);
  const receiver = (mic?.track as RemoteTrack | undefined)?.receiver;
  if (!receiver || mic?.isMuted) return 0;
  let loudest = 0;
  (await receiver.getStats()).forEach((one) => {
    if (one.type === 'inbound-rtp') loudest = Math.max(loudest, Number(one.audioLevel) || 0);
  });
  return Math.round(Math.min(loudest, 1) * 1000) / 1000;
}

let wasHeard = false;
async function levels(): Promise<void> {
  const here = [...page.guests.values()].filter((g) => !g.removed);
  const all = Object.fromEntries(await Promise.all(here.map(async (g) => [g.identity, await level(g).catch(() => 0)] as const)));
  // Silence is said once.
  const heard = Object.values(all).some((v) => v > 0);
  if (heard || wasHeard) toApp({ type: 'levels', levels: all });
  wasHeard = heard;
}
void (async () => {
  for (;;) {
    await levels();
    await new Promise((done) => setTimeout(done, 150));
  }
})();

/** What came and what went missing on the way from a guest, and how many pictures a second. */
async function checkLine(guest: Guest): Promise<boolean> {
  let received = 0;
  let lost = 0;
  let fps: number | null = null;
  for (const source of [Track.Source.Microphone, Track.Source.Camera]) {
    const pub = guest.participant.getTrackPublication(source);
    const receiver = (pub?.track as RemoteTrack | undefined)?.receiver;
    if (!receiver || pub?.isMuted) continue;
    (await receiver.getStats()).forEach((one) => {
      if (one.type !== 'inbound-rtp') return;
      received += Number(one.packetsReceived) || 0;
      lost += Math.max(0, Number(one.packetsLost) || 0);
      if (source === Track.Source.Camera && typeof one.framesPerSecond === 'number') fps = one.framesPerSecond;
    });
  }
  return guest.line.add(now(), { word: String(guest.participant.connectionQuality), received, lost, fps });
}
setInterval(() => {
  for (const guest of page.guests.values()) {
    if (!guest.removed) void checkLine(guest).then((changed) => changed && report()).catch(() => undefined);
  }
}, 2000);

function guestName(guest: Guest): string {
  return guest.participant.name || guest.hello?.name || 'Guest';
}

function showsPicture(guest: Guest): boolean {
  const camera = guest.participant.getTrackPublication(Track.Source.Camera);
  return !!camera?.track && !camera.isMuted;
}

function refresh(identity: string): void {
  const guest = page.guests.get(identity);
  if (guest) showGuest(guest);
  report();
}

function showGuest(guest: Guest): void {
  const seen = showsPicture(guest);
  guest.placeholder.hidden = seen;
  const name = guestName(guest);
  guest.initial.textContent = name.slice(0, 1).toUpperCase();
  const camera = guest.participant.getTrackPublication(Track.Source.Camera);
  guest.words.textContent = camera?.isMuted ? `${name}'s camera is off` : name;
}

function layout(): void {
  const count = [...page.guests.values()].filter((g) => !g.removed).length;
  const places = page.places;
  $('guests').style.setProperty('--columns', String(count <= 1 ? 1 : count <= 4 ? 2 : 3));
  document.documentElement.classList.toggle('placed', !!places);
  document.documentElement.classList.toggle('round', !!places && page.round);
  for (const { identity, tile, removed } of page.guests.values()) {
    const at = places?.[identity];
    tile.hidden = removed;
    // Kept, very small, so the browser goes on decoding it: the spare copy is made from its picture.
    tile.classList.toggle('unplaced', !!places && !at);
    const percent = (v: number | undefined) => (v === undefined ? '' : `${v * 100}%`);
    Object.assign(tile.style, { left: percent(at?.x), top: percent(at?.y), width: percent(at?.width), height: percent(at?.height) });
  }
  $('empty').hidden = count > 0 || !!places;
  if (!count && page.room?.state === ConnectionState.Connected) emptyText(page.ended ? 'The call has ended' : 'Waiting for your guest');
}

function emptyText(text: string): void {
  $('empty-text').textContent = text;
}

function setFit(fit: Fit): void {
  document.body.classList.toggle('fit-cover', fit !== 'contain');
  document.body.classList.toggle('fit-contain', fit === 'contain');
}

// ---------------------------------------------------------------- Clocks

async function ping(guest: Guest): Promise<void> {
  const room = page.room;
  if (!room || !page.guests.has(guest.identity)) return;
  const sent = now();
  try {
    const answer = await room.localParticipant.performRpc({ destinationIdentity: guest.identity, method: RPC.time, payload: '', responseTimeout: 8000 });
    guest.clock.add(sent, Number(answer), now());
    const best = guest.clock.best;
    if (best && (!guest.told || Math.abs(best.offset - guest.told.offset) > 2 || best.error < guest.told.error - 1)) {
      guest.told = { offset: best.offset, error: best.error };
      toApp({ type: 'clock', guest: guest.identity, offset: best.offset, error: best.error });
    }
  } catch {
    // A guest who hasn't joined fully yet. The next ping will do.
  }
  guest.pings++;
  if (page.guests.get(guest.identity) === guest) guest.pingTimer = setTimeout(() => void ping(guest), guest.pings < 10 ? 1000 : 10_000);
}

async function onHostClock(guest: Guest, guestTime: number): Promise<{ at: number; error: number }> {
  if (!guest.clock.count) await ping(guest);
  return guest.clock.toHost(guestTime) ?? { at: now(), error: 5000 };
}

// ---------------------------------------------------------------- Recording

async function record(order: RecordOrder): Promise<void> {
  if (!takeAllowed(order.take) || !Number.isInteger(order.part) || order.part < 0) {
    toApp({ type: 'error', code: 'record', message: 'Not a take or part this page can use.' });
    return;
  }
  if (page.recording) await stop(page.recording.take, page.recording.part);
  page.recording = order;
  for (const guest of page.guests.values()) {
    void orderRecord(guest, order);
    startCopy(guest);
    recordScreen(guest);
  }
}

async function orderRecord(guest: Guest, order: RecordOrder): Promise<void> {
  // Also to a browser that can't make a copy of its own: the call is recorded, and their page says so.
  if (guest.removed) return;
  for (let attempt = 0; attempt < 3; attempt++) {
    const room = page.room;
    if (!room || page.recording !== order || !page.guests.has(guest.identity)) return;
    try {
      await room.localParticipant.performRpc({ destinationIdentity: guest.identity, method: RPC.record, payload: JSON.stringify(order) });
      return;
    } catch (error) {
      if (attempt === 2) toApp({ type: 'error', code: 'guest-record', guest: guest.identity, message: String((error as Error)?.message ?? error) });
      await new Promise((resolve) => setTimeout(resolve, 1000));
    }
  }
}

async function stop(take: string, part: number): Promise<void> {
  const order = page.recording;
  if (!order || order.take !== take || order.part !== part) return;
  page.recording = null;
  const room = page.room;
  await Promise.all(
    [...page.guests.values()].map(async (guest) => {
      const screenStopped = stopScreenRecording(guest);
      if (room) {
        await room.localParticipant
          .performRpc({ destinationIdentity: guest.identity, method: RPC.stop, payload: JSON.stringify({ take, part }) })
          .catch(() => undefined);
      }
      await Promise.all([stopCopy(guest), screenStopped]);
    }),
  );
}

// Screen video never attaches to the camera tile or enters the microphone stream.
function watchScreen(guest: Guest, track: RemoteTrack): void {
  void dropScreen(guest);
  const video = document.createElement('video');
  video.muted = video.autoplay = video.playsInline = true;
  track.attach(video);
  const canvas = document.createElement('canvas');
  canvas.width = 480;
  canvas.height = 270;
  const timer = setInterval(() => {
    if (!video.videoWidth || video.readyState < 2 || guest.screen?.track !== track) return;
    const ctx = canvas.getContext('2d')!;
    ctx.clearRect(0, 0, canvas.width, canvas.height);
    drawFit(ctx, video, video.videoWidth, video.videoHeight, canvas.width, canvas.height, 'contain');
    toApp({ type: 'screenPreview', guest: guest.identity, picture: canvas.toDataURL('image/jpeg', 0.75).split(',')[1]! });
  }, 500);
  guest.screen = { video, track, timer };
  recordScreen(guest);
}

async function stopScreenRecording(guest: Guest): Promise<void> {
  const screen = guest.screen;
  if (!screen) return;
  const recorder = screen.recorder;
  delete screen.recorder;
  await recorder?.stop();
  await guest.queue;
}

async function dropScreen(guest: Guest): Promise<void> {
  const screen = guest.screen;
  if (!screen) return;
  const stopped = stopScreenRecording(guest);
  delete guest.screen;
  clearInterval(screen.timer);
  screen.track.detach(screen.video);
  toApp({ type: 'screenPreview', guest: guest.identity, picture: '' });
  await stopped;
}

function recordScreen(guest: Guest): void {
  const screen = guest.screen, order = page.recording;
  if (!order || !screen || guest.removed || screen.recorder) return;
  const segment = nextCopySegment('screen:' + guest.identity);
  const run = { take: order.take, part: order.part, at: 0, mime: 'video/mp4', width: screen.video.videoWidth, height: screen.video.videoHeight };
  const failed = () => toApp({ type: 'error', code: 'record', guest: guest.identity, message: 'Could not record the shared screen.' });
  try {
    screen.recorder = new PieceRecorder(new MediaStream([screen.track.mediaStreamTrack]), { mime: 'video/mp4', videoBitsPerSecond: 6000000 }, {
      started(at, mime) { Object.assign(run, { at, mime }); },
      piece(piece) { sendBackup(guest, segment, run, piece, 'screenPiece'); },
      stopped(why) { if (why) failed(); },
    });
    screen.recorder.start();
  } catch {
    delete screen.recorder;
    failed();
  }
}

function nextCopySegment(identity: string): number {
  const next = page.copySegments.get(identity) ?? 0;
  page.copySegments.set(identity, next + 1);
  return next;
}

function startCopy(guest: Guest): void {
  const order = page.recording;
  if (!order || guest.removed || guest.copy.running || page.guests.get(guest.identity) !== guest) return;
  guest.copyPart = { take: order.take, part: order.part };
  guest.copy.start(guest.audioTrack);
}

async function stopCopy(guest: Guest): Promise<void> {
  await guest.copy.stop();
  guest.copyPart = null;
}

function sendBackup(guest: Guest, segment: number, run: CopyRun, piece: Piece, type: 'backup' | 'screenPiece' = 'backup'): void {
  send(guest, async () => {
    toApp({
      type,
      guest: guest.identity,
      take: run.take,
      part: run.part,
      segment,
      seq: piece.seq,
      final: piece.final,
      mime: run.mime,
      at: run.at,
      width: run.width,
      height: run.height,
      data: await base64(piece.data),
    });
  });
}

async function onNote(guest: Guest, note: GuestNote): Promise<void> {
  const number = (v: unknown) => (typeof v === 'number' && Number.isFinite(v) ? v : 0);
  if ((note.t === 'started' || note.t === 'stopped' || note.t === 'failed') && !guest.notes.ok(now())) return;
  switch (note.t) {
    case 'started': {
      if (!takeAllowed(note.take)) return;
      const { at, error } = await onHostClock(guest, number(note.at));
      toApp({
        type: 'guestRecording',
        guest: guest.identity,
        take: note.take,
        part: number(note.part),
        segment: number(note.segment),
        at,
        error,
        mime: String(note.mime).slice(0, 120),
        width: number(note.width),
        height: number(note.height),
      });
      return;
    }
    case 'stopped':
      if (!takeAllowed(note.take)) return;
      toApp({
        type: 'guestStopped',
        guest: guest.identity,
        take: note.take,
        part: number(note.part),
        segment: number(note.segment),
        chunks: number(note.chunks),
        bytes: number(note.bytes),
        why: String(note.why ?? '').slice(0, 200),
      });
      return;
    case 'failed':
      toApp({ type: 'error', code: 'guest-record', guest: guest.identity, message: String(note.why ?? '').slice(0, 200) });
      return;
    case 'progress':
      if (!guest.left) setTimeout(() => {
        if (guest.left) toApp({ type: 'upload', guest: guest.identity, ...guest.left });
        guest.left = null;
      }, 200);
      guest.left = { chunks: number(note.chunks), bytes: number(note.bytes), sent: number(note.sent) };
      return;
    case 'react': {
      const at = now();
      guest.reacted = guest.reacted.filter((t) => at - t < 5_000);
      if (!REACTIONS.includes(note.emoji) || guest.removed || guest.reacted.length >= 15) return;
      guest.reacted.push(at);
      toApp({ type: 'react', guest: guest.identity, emoji: note.emoji });
      return;
    }
    case 'chat': {
      const text = chatText(note.text), at = now();
      guest.wrote = guest.wrote.filter((t) => at - t < 10_000);
      // Nobody types this fast.
      if (!text || guest.removed || guest.wrote.length >= 20) return;
      guest.wrote.push(at);
      toApp({ type: 'chat', guest: guest.identity, to: note.to === 'host' ? 'host' : 'all', text });
      return;
    }
  }
}

function react(emoji: string, but?: string): void {
  if (!REACTIONS.includes(emoji)) return;
  for (const guest of page.guests.values()) if (!guest.removed && guest.identity !== but) void tellGuest(guest.identity, { t: 'react', emoji });
}

function chat(to: string | null, but: string | undefined, name: string, text: string): void {
  for (const guest of page.guests.values()) {
    if (guest.removed || guest.identity === but || (to !== null && guest.identity !== to)) continue;
    const note: HostNote = { t: 'chat', name, text, only: to !== null };
    if (guest.hello) void tellGuest(guest.identity, note);
    else if (guest.later.length < LATER_MOST) guest.later.push(note);
  }
}

// ---------------------------------------------------------------- Answers

function ack(identity: string, key: string): void {
  const guest = page.guests.get(identity);
  if (!guest || typeof key !== 'string') return;
  guest.acks.push(key);
  if (guest.acks.length >= 100) flushAcks(guest);
  else guest.ackTimer ??= setTimeout(() => flushAcks(guest), 100);
}

function flushAcks(guest: Guest): void {
  if (guest.ackTimer) clearTimeout(guest.ackTimer);
  guest.ackTimer = null;
  const keys = guest.acks.splice(0);
  if (keys.length) void tellGuest(guest.identity, { t: 'ack', keys });
}

async function tellGuest(identity: string | null, note: HostNote): Promise<void> {
  const room = page.room;
  if (!room || room.state !== ConnectionState.Connected) return;
  // Never to somebody who waits.
  const to = identity ? [identity] : [...page.guests.keys()];
  if (!to.length) return;
  const data = new TextEncoder().encode(JSON.stringify(note));
  await room.localParticipant
    .publishData(data, { reliable: true, topic: TOPIC, destinationIdentities: to })
    .catch(() => undefined);
}

// ---------------------------------------------------------------- The host's own camera and mic

async function mute(mic?: boolean, camera?: boolean): Promise<void> {
  const local = page.room?.localParticipant;
  if (typeof mic === 'boolean') {
    page.micMuted = mic;
    const pub = local?.getTrackPublication(Track.Source.Microphone);
    if (pub?.track) await (mic ? pub.track.mute() : pub.track.unmute()).catch(() => undefined);
  }
  if (typeof camera === 'boolean') {
    page.cameraMuted = camera;
    const pub = local?.getTrackPublication(Track.Source.Camera);
    if (pub?.track) await (camera ? pub.track.mute() : pub.track.unmute()).catch(() => undefined);
  }
  report();
}

/** Sends the camera and mic OpenCam wants now. One change at a time, and one that is already going out is left alone. */
let owns: Promise<void> = Promise.resolve();
function own(): Promise<void> {
  owns = owns.then(async () => {
    const room = page.room;
    const here = () => page.room === room && !page.ended && room?.state === ConnectionState.Connected;
    if (!room || !here()) return;
    const camera = page.wants.camera, cameraKey = JSON.stringify(camera);
    if (page.sends.camera !== cameraKey) {
      const old = page.camera;
      page.camera = null;
      page.sends.camera = cameraKey;
      if (old) {
        await room.localParticipant.unpublishTrack(old.track, false).catch(() => undefined);
        old.close();
      }
      try {
        const feed = await openCamera(camera);
        if (!here()) return feed?.close();
        page.camera = feed;
        if (feed) await room.localParticipant.publishTrack(feed.track, { source: Track.Source.Camera, name: 'camera' });
      } catch (error) {
        page.camera?.close();
        page.camera = null;
        page.sends.camera = '';
        toApp({ type: 'error', code: 'camera', message: String((error as Error)?.message ?? error) });
      }
    }
    const mic = page.wants.mic, micKey = JSON.stringify(mic);
    if (page.sends.mic !== micKey) {
      const old = page.mic;
      page.mic = null;
      page.sends.mic = micKey;
      if (old) {
        await room.localParticipant.unpublishTrack(old, false).catch(() => undefined);
        old.stop();
      }
      try {
        const track = await openMic(mic);
        if (!here()) return track?.stop();
        page.mic = track;
        // Muted before anybody can hear it.
        if (track) {
          track.enabled = !page.micMuted;
          await room.localParticipant.publishTrack(track, { source: Track.Source.Microphone, name: 'mic' });
        }
      } catch (error) {
        page.mic?.stop();
        page.mic = null;
        page.sends.mic = '';
        toApp({ type: 'error', code: 'mic', message: String((error as Error)?.message ?? error) });
      }
    }
    if (page.cameraMuted || page.micMuted) await mute(page.micMuted, page.cameraMuted);
    report();
  });
  return owns;
}

function closeOwn(): void {
  page.sends = { camera: '', mic: '' };
  page.camera?.close();
  page.camera = null;
  page.mic?.stop();
  page.mic = null;
  page.screen?.close();
  page.screen = null;
}

/** The shared screen, as a picture of its own beside the host's camera. Called again when it changes size, or is another one. */
let shares: Promise<void> = Promise.resolve();
function share(): Promise<void> {
  shares = shares.then(async () => {
    const room = page.room, want = page.ended ? null : page.sharing;
    if (!room || room.state !== ConnectionState.Connected) return;
    if (page.screen && page.screen.is(want)) return;
    const old = page.screen;
    page.screen = null;
    if (old) {
      await room.localParticipant.unpublishTrack(old.track, false).catch(() => undefined);
      old.close();
    }
    if (!want) return;
    const feed = openScreen(want);
    page.screen = feed;
    try {
      await room.localParticipant.publishTrack(feed.track, {
        source: Track.Source.ScreenShare,
        name: want.share ? 'point-' + want.share : 'screen',
        // One size, the sharp one: small text is no use smaller.
        simulcast: false,
        videoEncoding: { maxBitrate: 6_000_000, maxFramerate: want.fps },
        degradationPreference: 'maintain-resolution',
      });
    } catch (error) {
      feed.close();
      if (page.screen === feed) page.screen = null;
      toApp({ type: 'error', code: 'screen', message: String((error as Error)?.message ?? error) });
    }
  });
  return shares;
}

/** Whoever is here under a known name in another visit starts over: nothing of the last visit is theirs. */
function sameVisits(): void {
  const over = [...page.guests.values(), ...page.strangers.values(), ...page.knocks.values()].filter((one) => one.participant.sid !== one.visit);
  if (!over.length) return;
  letSee();
  for (const { participant } of over) {
    noKnock(participant.identity);
    page.strangers.delete(participant.identity);
    void removeGuest(participant.identity);
    if (page.room?.remoteParticipants.get(participant.identity) === participant) arrived(participant);
  }
  report();
}
setInterval(sameVisits, 250);

/** The host's sound, picture and screen go to whoever OpenCam let in and nobody else, whatever pass their page has. */
function letSee(): void {
  const room = page.room;
  if (!room) return;
  const here = [...room.remoteParticipants.values()].map((p) => ({ guest: p.identity, visit: p.sid }));
  room.localParticipant.setTrackSubscriptionPermissions(false, whoSees(page.allowed, page.removed, here));
}

function allow(guests: Visit[]): void {
  page.allowed = readVisits(guests);
  for (const guest of page.guests.values()) {
    if (guest.screen && page.allowed.get(guest.identity) !== guest.visit) void dropScreen(guest);
  }
  letSee();
  // Let in while they were here already.
  for (const [identity, { participant }] of [...page.strangers]) if (page.allowed.get(identity) === participant.sid) came(participant);
}

async function remove(identity: string): Promise<void> {
  const guest = page.guests.get(identity);
  if (!guestAllowed(identity)) return;
  page.removed.add(identity);
  letSee();
  if (!guest) return;
  guest.removed = true;
  await dropScreen(guest);
  await tellGuest(identity, { t: 'removed' });
  for (const pub of guest.participant.trackPublications.values()) (pub as RemoteTrackPublication).setSubscribed(false);
  await stopCopy(guest);
  guest.audioTrack = null;
  layout();
  report();
}

async function end(open: boolean): Promise<void> {
  const room = page.room;
  if (page.recording) await stop(page.recording.take, page.recording.part);
  page.ended = true;
  await tellGuest(null, { t: 'end', open });
  if (room) {
    for (const track of [page.camera?.track, page.mic, page.screen?.track]) if (track) await room.localParticipant.unpublishTrack(track, false).catch(() => undefined);
  }
  closeOwn();
  layout();
  report();
}

async function leave(open = false): Promise<void> {
  const room = page.room;
  if (page.recording) await stop(page.recording.take, page.recording.part);
  for (const guest of page.guests.values()) flushAcks(guest);
  // Whoever is still here is told, and the word needs a moment to go out.
  if (room && !page.ended) {
    page.ended = true;
    await tellGuest(null, { t: 'end', open });
    await new Promise((resolve) => setTimeout(resolve, 200));
  }
  page.room = null;
  for (const identity of [...page.knocks.keys()]) noKnock(identity);
  page.strangers.clear();
  for (const identity of [...page.guests.keys()]) await removeGuest(identity);
  closeOwn();
  await room?.disconnect(true).catch(() => undefined);
  emptyText('The call has ended');
  report();
}

// ---------------------------------------------------------------- To OpenCam

function roomState(): RoomState {
  const room = page.room;
  if (!room) return page.why || page.ended ? 'disconnected' : 'idle';
  switch (room.state) {
    case ConnectionState.Connected:
      return 'connected';
    case ConnectionState.Connecting:
      return 'connecting';
    case ConnectionState.Reconnecting:
    case ConnectionState.SignalReconnecting:
      return 'reconnecting';
    default:
      return 'disconnected';
  }
}

let reportTimer: ReturnType<typeof setTimeout> | null = null;
function report(): void {
  reportTimer ??= setTimeout(() => {
    reportTimer = null;
    sameVisits();
    const guests: GuestState[] = [...page.guests.values()].map((g) => ({
      identity: g.identity,
      name: guestName(g),
      camera: showsPicture(g),
      mic: !!g.participant.getTrackPublication(Track.Source.Microphone)?.track && !g.participant.getTrackPublication(Track.Source.Microphone)?.isMuted,
      canRecord: g.hello?.canRecord ?? false,
      quality: g.line.weak ? 'poor' : 'good',
      visit: g.visit,
    }));
    for (const { participant: p } of page.strangers.values()) guests.push({ identity: p.identity, name: p.name ?? '', camera: false, mic: false, canRecord: false, quality: 'good', visit: p.sid });
    toApp({
      type: 'state',
      room: roomState(),
      guests,
      waiting: [...page.knocks.values()].map(({ participant: p }) => ({ identity: p.identity, name: p.name ?? '', proof: p.attributes[PROOF] ?? '', visit: p.sid })),
      mic: !!page.mic && !page.micMuted,
      camera: !!page.camera && !page.cameraMuted,
      ...(page.why ? { why: page.why } : {}),
    });
  }, 50);
}

/** Pieces go to OpenCam one at a time, in the order they came. */
function send(guest: Guest, job: () => Promise<void>): void {
  guest.queue = guest.queue.then(job).catch((error) => {
    toApp({ type: 'error', code: 'page', guest: guest.identity, message: String((error as Error)?.message ?? error) });
  });
}

function base64(blob: Blob): Promise<string> {
  return new Promise((resolve, reject) => {
    const reader = new FileReader();
    reader.onload = () => {
      // The type can have commas in it (codecs=avc1,opus), so look for the end of the header itself.
      const url = String(reader.result), mark = ';base64,';
      const at = url.indexOf(mark);
      resolve(at < 0 ? '' : url.slice(at + mark.length));
    };
    reader.onerror = () => reject(reader.error);
    reader.readAsDataURL(blob);
  });
}
