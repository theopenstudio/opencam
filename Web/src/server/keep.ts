// `keep`: what lets a browser have the same name at the door again, after a reload or on another day.
// `<identity>.<the first 16 bytes of an HMAC over the call's room and the identity, base64url>`. It is for the room and
// not for one link, so it goes on after New Link. It lets nobody in: it only gives the same name at the door.
//
// OpenCam's Swift code makes and reads the same. test/unit/keep.test.ts has the fixed example both must match.

import { createHmac, randomBytes, timingSafeEqual } from 'node:crypto';
import { inviteKey } from './invite.ts';

/** `guest-` and 9 random bytes. Only the server and OpenCam make these. */
export function newIdentity(): string {
  return 'guest-' + randomBytes(9).toString('base64url');
}

export function makeKeep(room: string, identity: string, secret: string): string {
  const mac = createHmac('sha256', inviteKey(secret)).update(`opencam return 1|${room}|${identity}`).digest().subarray(0, 16);
  return `${identity}.${mac.toString('base64url')}`;
}

/** The identity a keep gives in this room. null: it is missing, changed, or from another room. */
export function readKeep(keep: unknown, room: string, secret: string): string | null {
  const identity = typeof keep === 'string' ? /^(guest-[A-Za-z0-9_-]{12})\.[A-Za-z0-9_-]{22}$/.exec(keep)?.[1] : undefined;
  if (!identity) return null;
  // As text, so there is one way to write each.
  return timingSafeEqual(Buffer.from(keep as string), Buffer.from(makeKeep(room, identity, secret))) ? identity : null;
}
