// The door: what the guest page and OpenCam say to each other before somebody is let in with the one link of a room.
//
// The door is a LiveKit room of its own, where everybody is hidden and nobody can send media or messages. The page puts a
// small picture and a name on its own participant, and OpenCam answers in that participant's metadata. Everything here comes
// from outside, so all of it is checked.

import { base64UrlDecode, DOOR_IDENTITY, linkOf, readToken, ROOM, serverAllowed, type Invite } from './protocol.ts';

const OWN = /^guest-[A-Za-z0-9_-]{12}$/;

/** Attributes of whoever waits. `mail`: what the site sealed for the host alone, their email and their invite. */
export const FACE = 'face', KEEP = 'keep', MAIL = 'mail';
/** Longer than any the site makes. */
const SEALED = /^[A-Za-z0-9_-]{40,700}$/;
/** A face is a JPEG of at most this. */
export const FACE_WIDTH = 160, FACE_BYTES = 12 * 1024;

/** Who made a pass, for which room and whom. */
interface Pass {
  room: string;
  identity: string;
  issuer: string;
}

function readPass(token: unknown): Pass | null {
  if (typeof token !== 'string' || token.length > 4096) return null;
  const claims = readToken(token);
  if (!claims) return null;
  const issuer = JSON.parse(base64UrlDecode(token.split('.')[1]!)).iss;
  return typeof issuer === 'string' && issuer ? { room: claims.room, identity: claims.identity, issuer } : null;
}

/** The identity in a keep, if it looks like one. Whether it is real is for the site or OpenCam to say. */
export function keepIdentity(keep: unknown): string | null {
  const identity = typeof keep === 'string' ? /^(.+)\.[A-Za-z0-9_-]{22}$/.exec(keep)?.[1] : undefined;
  return identity && OWN.test(identity) ? identity : null;
}

/** What the site answered for a short link. null: not something this page can use. Its end isn't looked at: this computer's clock may be wrong. */
export function readDoorReply(reply: unknown): { invite: Invite & { room: string }; keep: string; mail?: string; invited?: true } | null {
  const r = (reply && typeof reply === 'object' ? reply : {}) as Record<string, unknown>;
  const pass = readPass(r.token);
  if (!pass || typeof r.url !== 'string' || !serverAllowed(r.url) || typeof r.room !== 'string' || !ROOM.test(r.room)) return null;
  if (!linkOf(pass.room, r.room) || typeof r.keep !== 'string' || keepIdentity(r.keep) !== pass.identity) return null;
  return {
    invite: { url: r.url, token: r.token as string, host: typeof r.host === 'string' ? r.host.trim().slice(0, 40) : '', room: r.room },
    keep: r.keep,
    ...(typeof r.mail === 'string' && SEALED.test(r.mail) ? { mail: r.mail } : {}),
    ...(r.invited === true ? { invited: true as const } : {}),
  };
}

/** `door`: a name of their own, and the same door again. `pass`: they are let in. */
export type DoorAnswer = { door: string; keep: string } | { pass: string };

/** What OpenCam said to this visit. null: nothing, or not for this visit, this door, this room or this server. */
export function readDoorAnswer(metadata: string | undefined, visit: string, token: string, room: string): DoorAnswer | null {
  const mine = readPass(token);
  if (!mine || !metadata || !visit) return null;
  let said: Record<string, unknown>;
  try {
    said = JSON.parse(metadata);
  } catch {
    return null;
  }
  if (!said || typeof said !== 'object' || said.visit !== visit) return null;
  if ('pass' in said) {
    const pass = readPass(said.pass);
    // Nobody comes in under the name everybody shares.
    return pass && OWN.test(mine.identity) && pass.identity === mine.identity && pass.room === room && pass.issuer === mine.issuer ? { pass: said.pass as string } : null;
  }
  const pass = readPass(said.door);
  if (!pass || mine.identity !== DOOR_IDENTITY || pass.room !== mine.room || pass.issuer !== mine.issuer) return null;
  return typeof said.keep === 'string' && keepIdentity(said.keep) === pass.identity ? { door: said.door as string, keep: said.keep } : null;
}

export function passIdentity(token: string): string {
  return readPass(token)?.identity ?? '';
}

/** Longer than any face the guest page sends, and too short to hold the host page up. */
const FACE_TEXT = 24 * 1024;

/** A stranger's picture, as bytes, if it is a small JPEG that says a small size. Asked before a browser opens it: a few bytes can say they are a huge picture. */
export function readFace(data: unknown): Uint8Array<ArrayBuffer> | null {
  if (typeof data !== 'string' || !data || data.length > FACE_TEXT || !/^[A-Za-z0-9+/]+={0,2}$/.test(data)) return null;
  let bytes: Uint8Array<ArrayBuffer>;
  try {
    bytes = Uint8Array.from(atob(data), (c) => c.charCodeAt(0));
  } catch {
    return null;
  }
  const size = jpegSize(bytes);
  return size && size.width > 0 && size.height > 0 && size.width <= 640 && size.height <= 1280 ? bytes : null;
}

function jpegSize(b: Uint8Array): { width: number; height: number } | null {
  if (b[0] !== 0xff || b[1] !== 0xd8) return null;
  for (let i = 2; i + 9 < b.length; ) {
    if (b[i] !== 0xff) return null;
    const mark = b[i + 1]!;
    if (mark === 0xff) {
      i += 1;
      continue;
    }
    // The start of the picture itself comes after its size.
    if (mark === 0xda || mark === 0xd9) return null;
    if (mark >= 0xc0 && mark <= 0xcf && mark !== 0xc4 && mark !== 0xc8 && mark !== 0xcc) return { height: (b[i + 5]! << 8) | b[i + 6]!, width: (b[i + 7]! << 8) | b[i + 8]! };
    const length = (b[i + 2]! << 8) | b[i + 3]!;
    if (length < 2) return null;
    i += 2 + length;
  }
  return null;
}
