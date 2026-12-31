// Short guest links: `https://<site>/j/<code>`. The code says which call, which guest, until when, and
// the host's first name. It is signed with a key made from the LiveKit API secret, so only OpenCam (which
// has the secret) can make one, and the site's one function (join.ts) can check it and give the guest a
// LiveKit token. Nothing is stored anywhere: the code carries it all.
//
// The bytes, then base64url without padding:
//
//   0       1   version: 1, 2 when the link is for one email, or 3 when it is one link for everybody
//   1       8   the room: the 16 hex digits after `oc-`
//   9       6   the guest: what follows `guest-`, as base64url (8 letters). Version 3: the link's own id
//   15      4   when the link stops working: seconds since 1970, big-endian
//   19      1   n: how long the host's first name is, in UTF-8 bytes, at most 40
//   20      n   the host's first name
//   20+n    2   version 2: the email's check (../core/email.ts)
//   then   12   the first 12 bytes of HMAC-SHA256(inviteKey(secret), every byte before)
//
// OpenCam's Swift code makes the same bytes. test/unit/invite.test.ts has a fixed example both must match.

import { createHmac, timingSafeEqual } from 'node:crypto';

export const CODE_VERSION = 1, CODE_FOR_EMAIL = 2, CODE_FOR_ALL = 3;
const MAC_BYTES = 12;
const NAME_MAX = 40;
const HEAD = 20;

export interface InviteCode {
  /** `oc-` and 16 hex digits. */
  room: string;
  /** `guest-` and 8 base64url letters. */
  guest: string;
  /** Seconds since 1970. */
  expires: number;
  /** The host's first name, shown to the guest. Can be empty. */
  host: string;
  /** The check of the email it is for, 4 hex digits. Missing: whoever has the link comes in. */
  check?: string;
}

const ROOM = /^oc-[0-9a-f]{16}$/;
const GUEST = /^guest-[A-Za-z0-9_-]{8}$/;

/** The key codes are signed with: made from the API secret, so the secret itself signs only tokens. */
export function inviteKey(secret: string): Buffer {
  return createHmac('sha256', secret).update('opencam invite 1').digest();
}

/** At most 40 bytes of UTF-8, cut between letters. */
export function nameBytes(name: string): Buffer {
  let out = Buffer.alloc(0);
  for (const letter of name.trim()) {
    const next = Buffer.concat([out, Buffer.from(letter, 'utf8')]);
    if (next.length > NAME_MAX) break;
    out = next;
  }
  return out;
}

export function makeCode(invite: InviteCode, secret: string): string {
  if (!ROOM.test(invite.room)) throw new Error('Not a room: ' + invite.room);
  if (!GUEST.test(invite.guest)) throw new Error('Not a guest: ' + invite.guest);
  const guest = Buffer.from(invite.guest.slice('guest-'.length), 'base64url');
  if (guest.length !== 6 || guest.toString('base64url') !== invite.guest.slice('guest-'.length)) throw new Error('Not a guest: ' + invite.guest);
  if (!Number.isInteger(invite.expires) || invite.expires < 0 || invite.expires > 0xffff_ffff) throw new Error('Not a time: ' + invite.expires);
  if (invite.check !== undefined && !/^[0-9a-f]{4}$/.test(invite.check)) throw new Error('Not a check: ' + invite.check);
  const name = nameBytes(invite.host), check = Buffer.from(invite.check ?? '', 'hex');
  const body = Buffer.alloc(HEAD + name.length + check.length);
  body[0] = invite.check ? CODE_FOR_EMAIL : CODE_VERSION;
  Buffer.from(invite.room.slice(3), 'hex').copy(body, 1);
  guest.copy(body, 9);
  body.writeUInt32BE(invite.expires, 15);
  body[19] = name.length;
  name.copy(body, HEAD);
  check.copy(body, HEAD + name.length);
  const mac = createHmac('sha256', inviteKey(secret)).update(body).digest().subarray(0, MAC_BYTES);
  return Buffer.concat([body, mac]).toString('base64url');
}

/** What a code says, if it is whole and signed with this secret. Expiry is the caller's to check. */
export function readCode(code: string, secret: string): InviteCode | null {
  if (typeof code !== 'string' || !/^[A-Za-z0-9_-]{20,200}$/.test(code)) return null;
  const bytes = Buffer.from(code, 'base64url');
  if (bytes.toString('base64url') !== code || bytes.length < HEAD + MAC_BYTES) return null;
  const n = bytes[19], marked = bytes[0] === CODE_FOR_EMAIL, end = HEAD + n + (marked ? 2 : 0);
  if ((!marked && bytes[0] !== CODE_VERSION) || n > NAME_MAX || bytes.length !== end + MAC_BYTES) return null;
  const body = bytes.subarray(0, end);
  const mac = createHmac('sha256', inviteKey(secret)).update(body).digest().subarray(0, MAC_BYTES);
  if (!timingSafeEqual(mac, bytes.subarray(end))) return null;
  const host = new TextDecoder('utf-8', { fatal: false }).decode(body.subarray(HEAD, HEAD + n));
  return {
    room: 'oc-' + body.subarray(1, 9).toString('hex'),
    guest: 'guest-' + body.subarray(9, 15).toString('base64url'),
    expires: body.readUInt32BE(15),
    host,
    ...(marked ? { check: body.subarray(HEAD + n).toString('hex') } : {}),
  };
}

// ---------------------------------------------------------------- One link for everybody (version 3)

/** What the one link of a room says. It names no guest: whoever opens it gets a name of their own at the door. */
export interface DoorCode {
  scheduled?: true;
  /** The call's room, `oc-` and 16 hex digits. */
  room: string;
  /** Which link of the room: 8 base64url letters. New Link makes another. */
  link: string;
  /** Seconds since 1970. */
  expires: number;
  /** The host's first name. Can be empty. */
  host: string;
}

const macOf = (body: Buffer, secret: string) => createHmac('sha256', inviteKey(secret)).update(body).digest().subarray(0, MAC_BYTES);

/** OpenCam makes these. This one is for the tests, and says what the bytes are. */
export function makeDoorCode(o: DoorCode, secret: string): string {
  if (!ROOM.test(o.room)) throw new Error('Not a room: ' + o.room);
  const link = Buffer.from(o.link, 'base64url');
  if (link.length !== 6 || link.toString('base64url') !== o.link) throw new Error('Not a link: ' + o.link);
  if (!Number.isInteger(o.expires) || o.expires < 0 || o.expires > 0xffff_ffff) throw new Error('Not a time: ' + o.expires);
  const name = nameBytes(o.host), body = Buffer.alloc(HEAD + name.length);
  body[0] = o.scheduled ? 4 : CODE_FOR_ALL;
  Buffer.from(o.room.slice(3), 'hex').copy(body, 1);
  link.copy(body, 9);
  body.writeUInt32BE(o.expires, 15);
  body[19] = name.length;
  name.copy(body, HEAD);
  return Buffer.concat([body, macOf(body, secret)]).toString('base64url');
}

/** What a version 3 code says, if it is whole and signed with this secret. Expiry is the caller's to check. */
export function readDoorCode(code: unknown, secret: string): DoorCode | null {
  if (typeof code !== 'string' || !/^[A-Za-z0-9_-]{20,200}$/.test(code)) return null;
  const bytes = Buffer.from(code, 'base64url');
  if (bytes.toString('base64url') !== code || bytes.length < HEAD + MAC_BYTES) return null;
  const n = bytes[19], end = HEAD + n;
  if ((bytes[0] !== CODE_FOR_ALL && bytes[0] !== 4) || n > NAME_MAX || bytes.length !== end + MAC_BYTES) return null;
  const body = bytes.subarray(0, end);
  if (!timingSafeEqual(macOf(body, secret), bytes.subarray(end))) return null;
  return {
    room: 'oc-' + body.subarray(1, 9).toString('hex'),
    ...(body[0] === 4 ? { scheduled: true as const } : {}),
    link: body.subarray(9, 15).toString('base64url'),
    expires: body.readUInt32BE(15),
    host: new TextDecoder('utf-8', { fatal: false }).decode(body.subarray(HEAD)),
  };
}
