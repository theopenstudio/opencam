// The site's second function, `/api/invite`: OpenCam asks it to mail the host's invite, through Resend
// (https://api.resend.com/emails). It runs on Vercel (build.mjs puts it in dist/vercel/api/invite.mjs) and needs:
//
//   RESEND_API_KEY       a Resend key that may send
//   INVITE_FROM          who the mail is from. Left out: OpenCam <invite@opencam.studio>
//   INVITE_SITE          the site's own address, for the link in the mail. Left out: the address Vercel says the project has
//   LIVEKIT_API_KEY      the same two that join.ts has
//   LIVEKIT_API_SECRET
//
// `GET` answers `{ready}`. `POST` takes `{"c": code, "to": [..], "n"?: [..], "reply"?: address}` with
// `Authorization: Bearer <pass>`, and only OpenCam can make the pass: it is signed with the API secret, is for this
// and nothing else, holds the body's SHA-256, and is good for a few minutes. A guest's token is never taken.
//
// The mail is our own words, the host's name from the code, and the link, which is made here from the site's own
// address. Nothing of the body goes in it. Each mail's link has a code of its own after `#i=` (seal.ts), which says to
// whom it was sent, sealed, so the first browser that opens it comes in without asking. `n` goes with `to`, one number
// each: which time round that person is on the room's list. `w`, from OpenCam before 1.132, is not read.
// No address is stored or logged.

import { createHash, createHmac, timingSafeEqual } from 'node:crypto';
import { cleanEmail } from '../core/email.ts';
import { Rate } from '../core/limits.ts';
import { readRaw } from './body.ts';
import { readDoorCode } from './invite.ts';
import { makeInvite } from './seal.ts';

export interface InviteSettings {
  RESEND_API_KEY?: string;
  INVITE_FROM?: string;
  INVITE_SITE?: string;
  VERCEL_PROJECT_PRODUCTION_URL?: string;
  LIVEKIT_API_KEY?: string;
  LIVEKIT_API_SECRET?: string;
}

export type Problem = 'setup' | 'link' | 'expired' | 'busy' | 'refused' | 'failed';
/** `failed`: it did not go. `unsure`: Resend gave no clear answer, so it may have gone. */
export type InviteReply = ({ sent: number } | { problem: Problem }) & { failed?: string[]; unsure?: string[] };

export const FROM = 'OpenCam <invite@opencam.studio>';
/** What the pass is for. */
export const PURPOSE = 'opencam invite mail';
export const TO_MOST = 10;
export const HOUR_MOST = 30;
const BODY_MOST = 4096;
/** A pass that lasts longer than this is not taken. */
const PASS_MOST = 300;
/** For one mail, and for all of them, in milliseconds. */
const ONE_MOST = 10_000, ALL_MOST = 15_000;

/**
 * At most 30 mails an hour. Best effort: it is counted in this copy's memory, so each running copy counts alone and a
 * new one starts at nothing. Resend's own limit of 100 a day is the hard stop.
 */
const hourly = new Rate(HOUR_MOST, 3_600_000);

export interface Deps {
  fetch: typeof fetch;
  now: () => number;
  sleep: (ms: number) => Promise<unknown>;
  limit: Rate;
}

const real: Deps = { fetch: (...a) => fetch(...a), now: Date.now, sleep: (ms) => new Promise((done) => setTimeout(done, ms)), limit: hourly };

function read(settings: InviteSettings): { resend: string; key: string; secret: string; from: string; site: string } | null {
  const value = (s?: string) => (s ?? '').trim();
  const resend = value(settings.RESEND_API_KEY), key = value(settings.LIVEKIT_API_KEY), secret = value(settings.LIVEKIT_API_SECRET);
  const named = value(settings.INVITE_SITE), vercel = value(settings.VERCEL_PROJECT_PRODUCTION_URL);
  let site = '';
  try {
    const url = new URL(named || (vercel ? `https://${vercel}` : ''));
    if (url.protocol === 'https:') site = url.origin;
  } catch {
    // No address, so no link can be made.
  }
  return resend && key && secret && site ? { resend, key, secret, from: value(settings.INVITE_FROM) || FROM, site } : null;
}

/** Whether this is a pass of the host's for exactly this body, and still good. */
export function hostAsks(authorization: string | null, body: Uint8Array, key: string, secret: string, now: number): boolean {
  const parts = /^Bearer ([A-Za-z0-9_-]+)\.([A-Za-z0-9_-]+)\.([A-Za-z0-9_-]+)$/.exec(authorization ?? '');
  if (!parts) return false;
  const [, head, claims, mac] = parts;
  const right = Buffer.from(createHmac('sha256', secret).update(`${head}.${claims}`).digest('base64url')), given = Buffer.from(mac);
  if (given.length !== right.length || !timingSafeEqual(given, right)) return false;
  let said: { iss?: unknown; exp?: unknown; oc?: unknown; body?: unknown; video?: unknown };
  try {
    said = JSON.parse(Buffer.from(claims, 'base64url').toString('utf8'));
  } catch {
    return false;
  }
  const seconds = Math.floor(now / 1000);
  return (
    !!said && said.iss === key && said.oc === PURPOSE && said.video === undefined &&
    typeof said.exp === 'number' && said.exp > seconds && said.exp <= seconds + PASS_MOST &&
    said.body === createHash('sha256').update(body).digest('hex')
  );
}

const escaped = (text: string) => text.replace(/[&<>"']/g, (c) => `&#${c.charCodeAt(0)};`);

/** The host's name on one line, without anything that is not a letter or a sign. */
const oneLine = (name: string) => name.replace(/[\p{Cc}\p{Cf}\p{Zl}\p{Zp}\s]+/gu, ' ').trim();

/** The words of the mail. */
export function letter(host: string, link: string): { subject: string; text: string; html: string } {
  const name = oneLine(host);
  const subject = name ? `${name} invites you to a room` : "You're invited to a room";
  const first = name ? `${name} invites you to a room.` : "You're invited to a room.";
  const how = `It opens in your browser, with nothing to install. Chrome on a computer works best, and wear headphones. You come in once ${name || 'the host'} is there. This invite is for you: anybody else who opens it waits to be let in.`;
  const ignore = name ? `Don't know ${name}? You can ignore this mail.` : "Don't know who sent this? You can ignore this mail.";
  return {
    subject,
    text: `${first}\n\nJoin:\n${link}\n\n${how}\n\n${ignore}\n`,
    html:
      '<!doctype html><html><body style="margin:0;padding:24px;font-family:-apple-system,\'Segoe UI\',Helvetica,Arial,sans-serif;font-size:16px;line-height:1.5;color:#111111;background:#ffffff">' +
      `<p>${escaped(first)}</p>` +
      `<p><a href="${escaped(link)}" style="display:inline-block;padding:12px 32px;border-radius:999px;background:#111111;color:#ffffff;text-decoration:none;font-weight:600">Join</a></p>` +
      `<p style="font-size:14px;color:#555555;word-break:break-all">${escaped(link)}</p>` +
      `<p>${escaped(how)}</p>` +
      `<p style="font-size:14px;color:#555555">${escaped(ignore)}</p>` +
      '</body></html>\n',
  };
}

type Went = 'sent' | 'setup' | 'busy' | 'failed' | 'unsure';

async function send(mail: object, idempotency: string, resend: string, deps: Deps, until: number): Promise<Went> {
  for (let again = 0; ; again += 1) {
    const left = until - deps.now();
    // Not asked, so it did not go.
    if (left <= 0) return 'failed';
    let status: number;
    try {
      const answer = await deps.fetch('https://api.resend.com/emails', {
        method: 'POST',
        headers: { authorization: `Bearer ${resend}`, 'content-type': 'application/json', 'idempotency-key': idempotency },
        body: JSON.stringify(mail),
        signal: AbortSignal.timeout(Math.min(ONE_MOST, left)),
      });
      status = answer.status;
      void answer.body?.cancel().catch(() => undefined);
    } catch {
      return 'unsure';
    }
    if (status >= 200 && status < 300) return 'sent';
    // Resend takes a few a second. Asked once more, a moment later.
    if (status === 429 && again === 0) {
      await deps.sleep(1000);
      continue;
    }
    if (status === 429) return 'busy';
    if (status === 401 || status === 403) return 'setup';
    // 409: the same one is on its way. 500 and up: it may have been taken before it broke.
    return status === 409 || status >= 500 ? 'unsure' : 'failed';
  }
}

export async function inviteMail(request: Request, settings: InviteSettings, deps: Deps = real): Promise<{ status: number; reply: InviteReply }> {
  const no = (status: number, problem: Problem) => ({ status, reply: { problem } });
  const set = read(settings);
  if (!set) return no(503, 'setup');
  const bytes = await readRaw(request, BODY_MOST);
  if (!bytes) return no(413, 'refused');
  const now = deps.now();
  if (!hostAsks(request.headers.get('authorization'), bytes, set.key, set.secret, now)) return no(401, 'refused');
  let body: { c?: unknown; to?: unknown; n?: unknown; reply?: unknown };
  try {
    body = JSON.parse(bytes.toString('utf8')) ?? {};
  } catch {
    return no(400, 'refused');
  }
  const code = readDoorCode(body.c, set.secret);
  if (!code) return no(404, 'link');
  if (code.expires <= Math.floor(now / 1000)) return no(410, 'expired');
  const { to } = body;
  if (!Array.isArray(to) || !to.length || to.length > TO_MOST) return no(400, 'refused');
  const people = to.map((one) => (typeof one === 'string' ? cleanEmail(one) : null));
  if (people.includes(null)) return no(400, 'refused');
  const reply = typeof body.reply === 'string' ? cleanEmail(body.reply) : null;
  const turns = Array.isArray(body.n) ? body.n : [];
  const turnOf = new Map(people.map((address, i) => [address as string, Number.isInteger(turns[i]) && (turns[i] as number) >= 0 ? (turns[i] as number) : 0]));

  // One mail each, one after another, so nobody sees another's address.
  let sent = 0;
  const failed: string[] = [], unsure: string[] = [], why = new Set<Problem>();
  const until = now + ALL_MOST;
  for (const [address, turn] of turnOf) {
    if (!deps.limit.ok(deps.now())) {
      failed.push(address);
      why.add('busy');
      continue;
    }
    const invite = makeInvite({ room: code.room, link: code.link, email: address, turn }, set.secret, Math.floor(now / 60_000));
    const words = letter(code.host, `${set.site}/j/${body.c as string}#i=${invite}`);
    const mail = { from: set.from, to: [address], ...words, ...(reply ? { reply_to: reply } : {}) };
    // The same mail to the same person in the same minute is one mail, so a second click sends nothing twice.
    const once = createHash('sha256').update(JSON.stringify([mail, Math.floor(now / 60_000)])).digest('hex');
    const went = await send(mail, `opencam-invite-${once}`, set.resend, deps, until);
    if (went === 'sent') sent += 1;
    else if (went === 'unsure') unsure.push(address);
    else {
      failed.push(address);
      why.add(went);
    }
  }
  const rest = { ...(failed.length ? { failed } : {}), ...(unsure.length ? { unsure } : {}) };
  if (sent) return { status: 200, reply: { sent, ...rest } };
  const problem: Problem = why.has('setup') ? 'setup' : why.has('busy') ? 'busy' : 'failed';
  return { status: problem === 'setup' ? 503 : problem === 'busy' ? 429 : 502, reply: { problem, ...rest } };
}

const answer = (status: number, reply: object) => Response.json(reply, { status, headers: { 'cache-control': 'no-store', 'x-robots-tag': 'noindex' } });

export default {
  async fetch(request: Request): Promise<Response> {
    if (request.method === 'GET') return answer(200, { ready: !!read(process.env as InviteSettings) });
    if (request.method !== 'POST') return new Response(null, { status: 405, headers: { allow: 'GET, POST' } });
    const { status, reply } = await inviteMail(request, process.env as InviteSettings);
    return answer(status, reply);
  },
};
