// The site's one function, `/api/join?c=<code>`: checks a short link's code and gives the guest what a
// long link carries, the call server and a LiveKit token. It runs on Vercel (build.mjs puts it in
// dist/vercel/api/join.mjs) and needs three settings there:
//
//   LIVEKIT_URL          wss://<project>.livekit.cloud
//   LIVEKIT_API_KEY      the project's API key
//   LIVEKIT_API_SECRET   the project's API secret, the same one OpenCam has
//
// It keeps nothing and writes nothing: the code carries the call, the guest and the end date.
//
// The one link of a room (a version 3 code) is asked for with POST and `{c, keep?, email?, invite?}`, so none of it is
// ever in an address. The answer is a pass for the door only. OpenCam gives the pass for the call, when the host lets
// them in. The email, or the code of an emailed invite, comes back sealed for the host alone (seal.ts): the page shows
// it at the door, and nobody else there can read it. It is not stored or logged here.

import { cleanEmail } from '../core/email.ts';
import { Rate } from '../core/limits.ts';
import { serverAllowed } from '../core/protocol.ts';
import { readRaw } from './body.ts';
import { readCode, readDoorCode } from './invite.ts';
import { makeKeep, newIdentity, readKeep } from './keep.ts';
import { deadline } from './hours.ts';
import { doorPass, guestToken, hostPolicy } from './livekit.ts';
import { doorMail, readInvite } from './seal.ts';

export interface JoinSettings {
  LIVEKIT_URL?: string;
  LIVEKIT_API_KEY?: string;
  LIVEKIT_API_SECRET?: string;
}

/** What the guest page gets: what a long link carries, or what is wrong. */
export type JoinReply = { url: string; token: string; host: string; check?: string } | { problem: 'setup' | 'link' | 'expired' };

/**
 * The same for the one link of a room. `token` is only for the door, `room` is the call's. `mail`: what the page puts at
 * the door for the host. `invited`: the invite's code is good, so the page asks for no email.
 */
export type DoorReply = { url: string; token: string; host: string; room: string; keep: string; mail?: string; invited?: true } | { problem: 'setup' | 'link' | 'expired' | 'busy' | 'closed' };

function read(settings: JoinSettings): { url: string; key: string; secret: string } | null {
  const url = (settings.LIVEKIT_URL ?? '').trim(), key = (settings.LIVEKIT_API_KEY ?? '').trim(), secret = (settings.LIVEKIT_API_SECRET ?? '').trim();
  return url && key && secret && serverAllowed(url) ? { url, key, secret } : null;
}

export function join(code: string, settings: JoinSettings, now = Date.now()): { status: number; reply: JoinReply } {
  const set = read(settings);
  if (!set) return { status: 503, reply: { problem: 'setup' } };
  const { url, key, secret } = set;
  const invite = readCode(code, secret);
  if (!invite) return { status: 404, reply: { problem: 'link' } };
  const seconds = Math.floor(now / 1000);
  if (invite.expires <= seconds) return { status: 410, reply: { problem: 'expired' } };
  const token = guestToken({ key, secret, room: invite.room, identity: invite.guest, expires: invite.expires, now: seconds, waits: !!invite.check });
  return { status: 200, reply: { url, token, host: invite.host, ...(invite.check ? { check: invite.check } : {}) } };
}

/** How long a door pass is good for, in seconds. The page asks for a new one each time it goes to the door. */
const DOOR_PASS = 3600;

export async function checkDoor(body: unknown, settings: JoinSettings, lookup = hostPolicy, clock = Date.now) {
  const set = read(settings);
  const code = set && readDoorCode((body as { c?: unknown } | null)?.c, set.secret);
  if (!set || !code || code.scheduled === false || code.expires <= clock() / 1000) return knock(body, settings, clock());
  const policy = await lookup(set.url, set.key, set.secret, code.room).catch(() => null);
  return knock(body, settings, clock(), policy);
}

export function knock(body: unknown, settings: JoinSettings, now = Date.now(), policy?: unknown): { status: number; reply: DoorReply } {
  const set = read(settings);
  if (!set) return { status: 503, reply: { problem: 'setup' } };
  const { url, key, secret } = set, { c, keep, email, invite } = (body && typeof body === 'object' ? body : {}) as { c?: unknown; keep?: unknown; email?: unknown; invite?: unknown };
  const code = readDoorCode(c, secret);
  if (!code) return { status: 404, reply: { problem: 'link' } };
  const seconds = Math.floor(now / 1000);
  if (code.expires <= seconds) return { status: 410, reply: { problem: 'expired' } };
  const until = code.scheduled === false ? Math.min(code.expires, seconds + DOOR_PASS) : deadline(policy, code, now);
  if (!until) return { status: 403, reply: { problem: 'closed' } };
  const identity = readKeep(keep, code.room, secret) ?? newIdentity();
  const token = doorPass({ key, secret, door: `${code.room}-${code.link}`, identity, expires: until, now: seconds });
  // An invite says whose email it was sent to, whatever else was typed.
  const invited = readInvite(invite, code.room, code.link, secret);
  const typed = typeof email === 'string' && email.length <= 320 ? cleanEmail(email) : null, address = invited?.email ?? typed;
  const mail = address ? doorMail({ email: address, ...(invited ? { invite: invited } : {}) }, code.room, identity, secret) : undefined;
  return { status: 200, reply: { url, token, host: code.host, room: code.room, keep: makeKeep(code.room, identity, secret), ...(mail ? { mail } : {}), ...(invited ? { invited: true as const } : {}) } };
}

// ---------------------------------------------------------------- Not too often

/** Best effort, and only in this copy's memory: 20 a minute for one address, 300 in all. Nothing is stored or logged. */
export class Limit {
  private readonly all = new Rate(300, 60_000);
  private readonly each = new Map<string, Rate>();
  private readonly addresses: number;

  constructor(addresses = 1000) {
    this.addresses = addresses;
  }

  get size(): number {
    return this.each.size;
  }

  ok(address: string, at: number): boolean {
    const rate = this.each.get(address) ?? new Rate(20, 60_000);
    // Last used goes last, so the first one is the one to forget.
    this.each.delete(address);
    this.each.set(address, rate);
    if (this.each.size > this.addresses) this.each.delete(this.each.keys().next().value!);
    // Whoever asks too often uses up nothing of the others.
    return rate.ok(at) && this.all.ok(at);
  }
}

const limit = new Limit();
const BODY_MOST = 2048;

/** The body as JSON. undefined: too big, or not JSON. */
async function readBody(request: Request): Promise<unknown> {
  const bytes = await readRaw(request, BODY_MOST);
  try {
    return bytes ? JSON.parse(bytes.toString('utf8')) : undefined;
  } catch {
    return undefined;
  }
}

/** Vercel sets these itself, whatever the visitor sends. */
function address(request: Request): string {
  const from = request.headers.get('x-real-ip') ?? request.headers.get('x-forwarded-for')?.split(',')[0] ?? '';
  return from.trim().slice(0, 64);
}

const answer = (status: number, reply: object) => Response.json(reply, { status, headers: { 'cache-control': 'no-store', 'x-robots-tag': 'noindex' } });

export default {
  async fetch(request: Request): Promise<Response> {
    if (request.method === 'POST') {
      if (!limit.ok(address(request), Date.now())) return answer(429, { problem: 'busy' });
      const { status, reply } = await checkDoor(await readBody(request), process.env as JoinSettings);
      return answer(status, reply);
    }
    if (request.method !== 'GET') return new Response(null, { status: 405, headers: { allow: 'GET, POST' } });
    const code = new URL(request.url).searchParams.get('c') ?? '';
    const { status, reply } = join(code, process.env as JoinSettings);
    return answer(status, reply);
  },
};
