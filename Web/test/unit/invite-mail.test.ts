// The invite mail. Resend is always a pretend one: nothing here goes out.

import assert from 'node:assert/strict';
import { createHash, createHmac } from 'node:crypto';
import { test } from 'node:test';
import { Rate } from '../../src/core/limits.ts';
import { makeDoorCode } from '../../src/server/invite.ts';
import handler, { FROM, hostAsks, inviteMail, letter, PURPOSE } from '../../src/server/invite-mail.ts';
import { doorPass, guestToken } from '../../src/server/livekit.ts';
import { readInvite } from '../../src/server/seal.ts';

const settings = {
  RESEND_API_KEY: 're_pretend',
  INVITE_SITE: 'https://site.example.com/',
  LIVEKIT_API_KEY: 'APIkey',
  LIVEKIT_API_SECRET: 'the secret',
};
const secret = settings.LIVEKIT_API_SECRET, key = settings.LIVEKIT_API_KEY;
const room = 'oc-00112233445566ff', now = 1_790_000_000_000, seconds = now / 1000;
const codeFor = (host: string, expires = seconds + 86_400) => makeDoorCode({ room, link: 'AQIDBAUG', expires, host }, secret);
const code = codeFor('Ariel');

const part = (value: object) => Buffer.from(JSON.stringify(value)).toString('base64url');
function sign(claims: object, with_ = secret): string {
  const data = `${part({ alg: 'HS256', typ: 'JWT' })}.${part(claims)}`;
  return `${data}.${createHmac('sha256', with_).update(data).digest('base64url')}`;
}
const hash = (body: string) => createHash('sha256').update(body).digest('hex');
const pass = (body: string, more: object = {}, with_ = secret) => sign({ iss: key, oc: PURPOSE, body: hash(body), exp: seconds + 120, ...more }, with_);

const asks = (body: string, token: string | null = pass(body)) =>
  new Request('https://anywhere.invalid/api/invite', { method: 'POST', body, headers: token ? { authorization: `Bearer ${token}` } : {} });

interface Call { url: string; headers: Record<string, string>; mail: any; signal: AbortSignal }
/** A pretend Resend: answers the next status in the list, and 200 when the list is over. `'gone'`: no answer. */
function resend(...answers: (number | 'gone')[]) {
  const calls: Call[] = [], slept: number[] = [];
  const deps = {
    fetch: (async (url: string, init: any) => {
      calls.push({ url, headers: init.headers, mail: JSON.parse(init.body), signal: init.signal });
      const next = answers.shift() ?? 200;
      if (next === 'gone') throw new DOMException('timed out', 'TimeoutError');
      return new Response('{}', { status: next });
    }) as typeof fetch,
    now: () => now,
    sleep: async (ms: number) => slept.push(ms),
    limit: new Rate(30, 3_600_000),
  };
  return { calls, slept, deps };
}
const body = (more: object = {}) => JSON.stringify({ c: code, to: ['sam@example.com'], ...more });
const linkIn = (text: string) => /Join:\n(\S+)\n/.exec(text)![1]!;
/** What the code in one mail's link says, opened as the site opens it when that person asks to join. */
const invitedBy = (mail: any, at = 'AQIDBAUG') => readInvite(new URL(linkIn(mail.text)).hash.slice('#i='.length), room, at, secret);
const ask = async (text: string, r = resend(), token?: string | null, set: object = settings) =>
  inviteMail(token === undefined ? asks(text) : asks(text, token), set, r.deps);

test('each person gets their own mail, with our words and a link made from the site', async () => {
  const r = resend();
  const got = await ask(body({ to: [' Sam@Example.com', 'kim@example.com', 'sam@example.com'], reply: 'me@example.com', w: 'stream', link: 'https://evil.example', subject: 'no' }), r);
  assert.deepEqual(got, { status: 200, reply: { sent: 2 } });
  assert.deepEqual(r.calls.map((c) => c.mail.to), [['sam@example.com'], ['kim@example.com']]);
  const [first] = r.calls;
  assert.equal(first.url, 'https://api.resend.com/emails');
  assert.equal(first.headers.authorization, 'Bearer re_pretend');
  assert.deepEqual(Object.keys(first.mail).sort(), ['from', 'html', 'reply_to', 'subject', 'text', 'to']);
  assert.equal(first.mail.from, FROM);
  assert.equal(first.mail.reply_to, 'me@example.com');
  // `w`, which OpenCam before 1.132 sends for a stream, changes nothing.
  assert.equal(first.mail.subject, 'Ariel invites you to a room');
  const link = linkIn(first.mail.text);
  assert.ok(link.startsWith(`https://site.example.com/j/${code}#i=`), link);
  assert.ok(first.mail.html.includes(`<a href="${link}"`) && first.mail.html.includes('>Join</a>'));
  assert.ok(!JSON.stringify(first.mail).includes('evil.example'));
  assert.ok(!/<img|<script/i.test(first.mail.html));
  assert.ok(first.signal instanceof AbortSignal);
});

test('a reply that is not one address is left out', async () => {
  const r = resend();
  await ask(body({ reply: 'a@example.com, b@example.com' }), r);
  assert.equal('reply_to' in r.calls[0].mail, false);
});

test("each mail's link has a code of its own, for that person, that room and that link alone", async () => {
  const r = resend();
  await ask(body({ to: ['sam@example.com', ' Kim@Example.com'], n: [2, 0] }), r);
  const [sam, kim] = r.calls.map((c) => invitedBy(c.mail)!);
  assert.deepEqual([sam.email, sam.turn, kim.email, kim.turn], ['sam@example.com', 2, 'kim@example.com', 0]);
  assert.notEqual(sam.id, kim.id);
  // Nothing in the link says whom it is for to anybody without the secret.
  for (const c of r.calls) assert.ok(!linkIn(c.mail.text).includes('example.com/j/sam') && !/sam|kim/i.test(Buffer.from(new URL(linkIn(c.mail.text)).hash.slice(3), 'base64url').toString('latin1')));
  // Another link of the room, after New Link: the code is nothing there.
  assert.equal(invitedBy(r.calls[0]!.mail, 'BBBBBBBB'), null);
  // Odd numbers from OpenCam are the first time round.
  const odd = resend();
  await ask(body({ to: ['sam@example.com'], n: [-3] }), odd);
  await ask(body({ to: ['sam@example.com'], n: 'x' }), odd);
  assert.deepEqual(odd.calls.map((c) => invitedBy(c.mail)!.turn), [0, 0]);
});

test('the same mail in the same minute has the same idempotency key, without the address in it', async () => {
  const r = resend();
  await ask(body(), r);
  await ask(body(), r);
  await ask(body({ to: ['kim@example.com'] }), r);
  const keys = r.calls.map((c) => c.headers['idempotency-key']);
  assert.equal(keys[0], keys[1]);
  assert.notEqual(keys[0], keys[2]);
  assert.ok(!keys[0].includes('sam'));
});

test('only a pass of the host for exactly this body is taken', async () => {
  const text = body();
  const refused = { status: 401, reply: { problem: 'refused' } };
  const guest = guestToken({ key, secret, room, identity: 'guest-abcdEFGH', expires: seconds + 120, now: seconds });
  const door = doorPass({ key, secret, door: `${room}-AQIDBAUG`, identity: 'guest-abcdefghijkl', expires: seconds + 120, now: seconds });
  for (const [why, token] of [
    ['none', null],
    ['not a token', 'x.y.z'],
    ['wrong signature', pass(text, {}, 'another secret')],
    ['cut signature', pass(text).slice(0, -2)],
    ['expired', pass(text, { exp: seconds })],
    ['too long', pass(text, { exp: seconds + 301 })],
    ['no end', pass(text, { exp: undefined })],
    ['another key', pass(text, { iss: 'other' })],
    ['another purpose', pass(text, { oc: 'something' })],
    ['with a call in it', pass(text, { video: { room } })],
    ['a guest token', guest],
    ['a door pass', door],
    ['another body', pass(body({ to: ['kim@example.com'] }))],
  ] as const) {
    const r = resend();
    assert.deepEqual(await ask(text, r, token), refused, why);
    assert.equal(r.calls.length, 0, why);
  }
  assert.ok(hostAsks(`Bearer ${pass(text)}`, Buffer.from(text), key, secret, now));
});

test('a bad or old link sends nothing', async () => {
  const r = resend();
  assert.deepEqual(await ask(body({ c: code.slice(0, -2) }), r), { status: 404, reply: { problem: 'link' } });
  assert.deepEqual(await ask(body({ c: undefined }), r), { status: 404, reply: { problem: 'link' } });
  assert.deepEqual(await ask(body({ c: codeFor('Ariel', seconds) }), r), { status: 410, reply: { problem: 'expired' } });
  assert.equal(r.calls.length, 0);
});

test('too many addresses, a wrong one, or too big a body are refused', async () => {
  const r = resend();
  const many = Array.from({ length: 11 }, (_, i) => `p${i}@example.com`);
  for (const to of [many, [], 'sam@example.com', ['sam@'], ['sam@example.com', 7]]) {
    assert.deepEqual(await ask(body({ to }), r), { status: 400, reply: { problem: 'refused' } }, JSON.stringify(to));
  }
  assert.deepEqual(await ask(body({ more: 'x'.repeat(5000) }), r), { status: 413, reply: { problem: 'refused' } });
  assert.equal(r.calls.length, 0);
  assert.deepEqual((await ask(body({ to: many.slice(1) }), r)).reply, { sent: 10 });
});

test("a host's name can't make tags or new header lines", async () => {
  const r = resend();
  await ask(body({ c: codeFor('<script>x</script>') }), r);
  assert.ok(!r.calls[0].mail.html.includes('<script>'));
  assert.ok(r.calls[0].mail.html.includes('&#60;script&#62;'));
  await ask(body({ c: codeFor('Sam\r\nBcc: a@example.com') }), r);
  assert.equal(r.calls[1].mail.subject, 'Sam Bcc: a@example.com invites you to a room');
  assert.equal(letter('', 'https://a.example/j/x').subject, "You're invited to a room");
});

test('Resend down, silent or refusing is said', async () => {
  const two = body({ to: ['sam@example.com', 'kim@example.com'] });
  const both = ['sam@example.com', 'kim@example.com'];
  assert.deepEqual(await ask(two, resend(500, 'gone')), { status: 502, reply: { problem: 'failed', unsure: both } });
  assert.deepEqual(await ask(two, resend(422, 400)), { status: 502, reply: { problem: 'failed', failed: both } });
  assert.deepEqual(await ask(two, resend(401, 403)), { status: 503, reply: { problem: 'setup', failed: both } });
  const busy = resend(429, 429, 429, 429);
  assert.deepEqual(await ask(two, busy), { status: 429, reply: { problem: 'busy', failed: both } });
  assert.deepEqual(busy.slept, [1000, 1000]);
  assert.deepEqual((await ask(body(), resend(429))).reply, { sent: 1 });
});

test('when only some go, the others are named', async () => {
  const got = await ask(body({ to: ['a@example.com', 'b@example.com', 'c@example.com'] }), resend(200, 422, 'gone'));
  assert.deepEqual(got, { status: 200, reply: { sent: 1, failed: ['b@example.com'], unsure: ['c@example.com'] } });
});

test('at most 30 mails an hour in one copy', async () => {
  const r = resend(), to = Array.from({ length: 10 }, (_, i) => `p${i}@example.com`);
  for (let i = 0; i < 3; i += 1) assert.deepEqual((await ask(body({ to }), r)).reply, { sent: 10 });
  assert.deepEqual(await ask(body(), r), { status: 429, reply: { problem: 'busy', failed: ['sam@example.com'] } });
  assert.equal(r.calls.length, 30);
});

test('without its settings it says setup, and GET only says whether it is ready', async () => {
  for (const missing of ['RESEND_API_KEY', 'INVITE_SITE', 'LIVEKIT_API_KEY', 'LIVEKIT_API_SECRET']) {
    assert.deepEqual(await ask(body(), resend(), undefined, { ...settings, [missing]: '' }), { status: 503, reply: { problem: 'setup' } }, missing);
  }
  const r = resend();
  await ask(body(), r, undefined, { ...settings, INVITE_SITE: '', VERCEL_PROJECT_PRODUCTION_URL: 'own.example.com', INVITE_FROM: 'Me <me@example.com>' });
  assert.ok(r.calls[0].mail.text.includes('https://own.example.com/j/'));
  assert.equal(r.calls[0].mail.from, 'Me <me@example.com>');
  const before = { ...process.env };
  try {
    for (const name of Object.keys(settings)) delete process.env[name];
    const off = await handler.fetch(new Request('https://a.example/api/invite'));
    assert.deepEqual(await off.json(), { ready: false });
    Object.assign(process.env, settings);
    assert.deepEqual(await (await handler.fetch(new Request('https://a.example/api/invite'))).json(), { ready: true });
    assert.equal((await handler.fetch(new Request('https://a.example/api/invite', { method: 'PUT' }))).status, 405);
  } finally {
    process.env = before;
  }
});
