// A guest's LiveKit token, made by the site's function from a short link's code. The same claims OpenCam
// puts in a long link's token (README.md, Tokens).

import { createHmac } from 'node:crypto';

export interface GuestTokenOptions {
  key: string;
  secret: string;
  room: string;
  identity: string;
  /** Seconds since 1970. */
  expires: number;
  /** Seconds since 1970. */
  now: number;
  /** The link is for one email: until the host lets them in, they only show their camera, and see and hear nothing. */
  waits?: boolean;
}

export function guestToken(o: GuestTokenOptions): string {
  return sign({
    iss: o.key,
    sub: o.identity,
    nbf: o.now - 10,
    exp: o.expires,
    video: {
      room: o.room,
      roomJoin: true,
      canPublish: true,
      canSubscribe: !o.waits,
      canPublishData: !o.waits,
      canUpdateOwnMetadata: true,
      canPublishSources: o.waits ? ['camera'] : ['camera', 'microphone', 'screen_share'],
    },
  }, o.secret);
}

export interface DoorPassOptions {
  key: string;
  secret: string;
  /** The waiting room: `<call room>-<link id>`. */
  door: string;
  identity: string;
  /** When it stops working, in seconds since 1970. */
  expires: number;
  now: number;
}

/** Lets somebody wait at the door and nothing else. They are hidden, so nobody there sees anybody, and they send no media or messages. */
export function doorPass(o: DoorPassOptions): string {
  return sign({
    iss: o.key,
    sub: o.identity,
    nbf: o.now - 10,
    exp: o.expires,
    video: { room: o.door, roomJoin: true, hidden: true, canPublish: false, canSubscribe: false, canPublishData: false, canUpdateOwnMetadata: true },
    roomConfig: { maxParticipants: 12, emptyTimeout: 60, departureTimeout: 20 },
  }, o.secret);
}

function sign(payload: object, secret: string): string {
  const header = { alg: 'HS256', typ: 'JWT' };
  const part = (value: object) => Buffer.from(JSON.stringify(value)).toString('base64url');
  const data = `${part(header)}.${part(payload)}`;
  return `${data}.${createHmac('sha256', secret).update(data).digest('base64url')}`;
}

/** Only the authenticated host in this call supplies hours. Never trust guest attributes or a cached policy. */
export async function hostPolicy(url: string, key: string, secret: string, room: string): Promise<unknown> {
  const endpoint = new URL('/twirp/livekit.RoomService/GetParticipant', url);
  endpoint.protocol = endpoint.protocol === 'wss:' ? 'https:' : 'http:';
  const now = Math.floor(Date.now() / 1000);
  const token = sign({ iss: key, sub: 'host', nbf: now - 10, exp: now + 30, video: { room, roomAdmin: true } }, secret);
  const response = await fetch(endpoint, {
    method: 'POST', redirect: 'error', cache: 'no-store', signal: AbortSignal.timeout(4000),
    headers: { authorization: 'Bearer ' + token, 'content-type': 'application/json' },
    body: JSON.stringify({ room, identity: 'host' }),
  });
  if (!response.ok) return null;
  const host = await response.json();
  if (host.identity !== 'host' || !['ACTIVE', 2].includes(host.state) || typeof host.metadata !== 'string') return null;
  return JSON.parse(host.metadata);
}
