// Two things that only the site and OpenCam can make or read, with a key both get from the LiveKit API secret:
//
// - the code of one emailed invite. The site makes it (invite-mail.ts), the mail carries it after `#i=`, and the guest
//   page hands it back when it asks to join;
// - what the site tells the host about somebody at the door: their email, and the invite they opened. The page puts it
//   on its own participant, where everybody else at the door can see it and nobody can read it.
//
// Both are AES-256-GCM, written as base64url of 12 bytes of nonce, what is sealed, and 16 bytes of tag. What each is for,
// which room and whom is sealed with it, so neither opens anywhere else. OpenCam opens the second with CryptoKit
// (Sources/Call/DoorSeal.swift); test/unit/seal.test.ts has the fixed example both must match. Nothing here is logged.

import { createCipheriv, createDecipheriv, createHash, createHmac, randomBytes } from 'node:crypto';
import { cleanEmail } from '../core/email.ts';

const NONCE = 12, TAG = 16;
/** Longer than anything sealed here comes to. */
const SEALED_MOST = 700;

export function sealKey(secret: string): Buffer {
  return createHmac('sha256', secret).update('opencam seal 1').digest();
}

export function seal(text: string, about: string, secret: string, nonce: Buffer = randomBytes(NONCE)): string {
  const cipher = createCipheriv('aes-256-gcm', sealKey(secret), nonce);
  cipher.setAAD(Buffer.from(about, 'utf8'));
  return Buffer.concat([nonce, cipher.update(text, 'utf8'), cipher.final(), cipher.getAuthTag()]).toString('base64url');
}

/** What was sealed for exactly this, with this secret. null: it wasn't, or it was changed. */
export function unseal(sealed: unknown, about: string, secret: string): string | null {
  if (typeof sealed !== 'string' || sealed.length > SEALED_MOST || !/^[A-Za-z0-9_-]+$/.test(sealed)) return null;
  const bytes = Buffer.from(sealed, 'base64url');
  // As text, so there is one way to write each.
  if (bytes.toString('base64url') !== sealed || bytes.length <= NONCE + TAG) return null;
  try {
    const decipher = createDecipheriv('aes-256-gcm', sealKey(secret), bytes.subarray(0, NONCE));
    decipher.setAAD(Buffer.from(about, 'utf8'));
    decipher.setAuthTag(bytes.subarray(bytes.length - TAG));
    return Buffer.concat([decipher.update(bytes.subarray(NONCE, bytes.length - TAG)), decipher.final()]).toString('utf8');
  } catch {
    return null;
  }
}

const object = (text: string | null): Record<string, unknown> => {
  try {
    const value = JSON.parse(text ?? 'null');
    return value && typeof value === 'object' ? value : {};
  } catch {
    return {};
  }
};

// ---------------------------------------------------------------- The code of one invite

/** For this room and this link: a new link ends every invite sent with the old one. */
export const inviteAbout = (room: string, link: string) => `opencam invite for 1|${room}|${link}`;

export interface Invited {
  email: string;
  /** Which time round this person is on the room's list. Taking them off ends the invites of the time before. */
  turn: number;
  /** What OpenCam keeps of it, to tell one invite from another. */
  id: string;
}

/**
 * The code in one person's mail. The same within one `minute`, so a second click sends the same mail and Resend sends it
 * once; the next time it is a code of its own.
 */
export function makeInvite(o: { room: string; link: string; email: string; turn: number }, secret: string, minute: number): string {
  const about = inviteAbout(o.room, o.link), text = JSON.stringify({ e: o.email, t: o.turn });
  // A nonce that is only ever used again for exactly the same words about exactly the same thing.
  const nonce = createHmac('sha256', sealKey(secret)).update(`nonce|${about}|${text}|${minute}`).digest().subarray(0, NONCE);
  return seal(text, about, secret, nonce);
}

/** What the code of an invite says, if it is whole and for this room and link. */
export function readInvite(code: unknown, room: string, link: string, secret: string): Invited | null {
  const said = object(unseal(code, inviteAbout(room, link), secret));
  const email = typeof said.e === 'string' ? cleanEmail(said.e) : null;
  if (!email || !Number.isInteger(said.t) || (said.t as number) < 0) return null;
  return { email, turn: said.t as number, id: createHash('sha256').update(code as string).digest('base64url').slice(0, 16) };
}

// ---------------------------------------------------------------- What the host is told

/** For one person in one room: it opens on nobody else's participant. */
export const doorAbout = (room: string, identity: string) => `opencam door 1|${room}|${identity}`;

export function doorMail(said: { email: string; invite?: Invited }, room: string, identity: string, secret: string, nonce?: Buffer): string {
  const { email, invite } = said;
  return seal(JSON.stringify(invite ? { e: email, i: invite.id, t: invite.turn } : { e: email }), doorAbout(room, identity), secret, nonce);
}
