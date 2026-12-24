// The site's one function, `/api/join?c=<code>`: checks a short link's code and gives the guest what a
// long link carries, the call server and a LiveKit token. It runs on Vercel (build.mjs puts it in
// dist/vercel/api/join.mjs) and needs three settings there:
//
//   LIVEKIT_URL          wss://<project>.livekit.cloud
//   LIVEKIT_API_KEY      the project's API key
//   LIVEKIT_API_SECRET   the project's API secret, the same one OpenCam has
//
// It keeps nothing and writes nothing: the code carries the call, the guest and the end date.

import { serverAllowed } from '../core/protocol.ts';
import { readCode } from './invite.ts';
import { guestToken } from './livekit.ts';

export interface JoinSettings {
  LIVEKIT_URL?: string;
  LIVEKIT_API_KEY?: string;
  LIVEKIT_API_SECRET?: string;
}

/** What the guest page gets: what a long link carries, or what is wrong. */
export type JoinReply = { url: string; token: string; host: string; check?: string } | { problem: 'setup' | 'link' | 'expired' };

export function join(code: string, settings: JoinSettings, now = Date.now()): { status: number; reply: JoinReply } {
  const url = (settings.LIVEKIT_URL ?? '').trim(), key = (settings.LIVEKIT_API_KEY ?? '').trim(), secret = (settings.LIVEKIT_API_SECRET ?? '').trim();
  if (!url || !key || !secret || !serverAllowed(url)) return { status: 503, reply: { problem: 'setup' } };
  const invite = readCode(code, secret);
  if (!invite) return { status: 404, reply: { problem: 'link' } };
  const seconds = Math.floor(now / 1000);
  if (invite.expires <= seconds) return { status: 410, reply: { problem: 'expired' } };
  const token = guestToken({ key, secret, room: invite.room, identity: invite.guest, expires: invite.expires, now: seconds, waits: !!invite.check });
  return { status: 200, reply: { url, token, host: invite.host, ...(invite.check ? { check: invite.check } : {}) } };
}

export default {
  fetch(request: Request): Response {
    if (request.method !== 'GET') return new Response(null, { status: 405, headers: { allow: 'GET' } });
    const code = new URL(request.url).searchParams.get('c') ?? '';
    const { status, reply } = join(code, process.env as JoinSettings);
    return Response.json(reply, { status, headers: { 'cache-control': 'no-store', 'x-robots-tag': 'noindex' } });
  },
};
