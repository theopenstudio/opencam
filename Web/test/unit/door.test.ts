import assert from 'node:assert/strict';
import { createHmac } from 'node:crypto';
import { test } from 'node:test';
import { readDoorAnswer, readDoorReply, readFace } from '../../src/core/door.ts';
import { codeForAll, inviteFragment, parseInvite, readVisits, shortCode } from '../../src/core/protocol.ts';
import { makeCode, makeDoorCode } from '../../src/server/invite.ts';
import handler, { knock, Limit } from '../../src/server/join.ts';
import { makeKeep, readKeep } from '../../src/server/keep.ts';
import { doorAbout, makeInvite, readInvite, unseal } from '../../src/server/seal.ts';
import { doorPass, guestToken } from '../../src/server/livekit.ts';

const settings = { LIVEKIT_URL: 'wss://test.livekit.cloud', LIVEKIT_API_KEY: 'APIkey', LIVEKIT_API_SECRET: 'the secret' };
const secret = settings.LIVEKIT_API_SECRET, key = settings.LIVEKIT_API_KEY;
const room = 'oc-00112233445566ff', link = 'AQIDBAUG', door = `${room}-${link}`;
const now = 1_790_000_000_000, seconds = now / 1000;
const code = makeDoorCode({ room, link, expires: seconds + 86_400, host: 'Ariel' }, secret);

function claims(token: string): any {
  const [head, body, signature] = token.split('.');
  assert.equal(createHmac('sha256', secret).update(`${head}.${body}`).digest('base64url'), signature);
  return JSON.parse(Buffer.from(body, 'base64url').toString());
}
function good(answer: ReturnType<typeof knock>) {
  assert.equal(answer.status, 200);
  assert.ok('token' in answer.reply);
  return answer.reply;
}

test('the one link gets a pass that opens the door and nothing else', () => {
  const reply = good(knock({ c: code }, settings, now));
  assert.deepEqual([reply.url, reply.host, reply.room], [settings.LIVEKIT_URL, 'Ariel', room]);
  const pass = claims(reply.token);
  assert.match(pass.sub, /^guest-[A-Za-z0-9_-]{12}$/);
  assert.equal(readKeep(reply.keep, room, secret), pass.sub);
  assert.deepEqual(pass, {
    iss: key, sub: pass.sub, nbf: seconds - 10, exp: seconds + 3600,
    video: { room: door, roomJoin: true, hidden: true, canPublish: false, canSubscribe: false, canPublishData: false, canUpdateOwnMetadata: true },
    roomConfig: { maxParticipants: 12, emptyTimeout: 60, departureTimeout: 20 },
  });
});

test('a door pass never outlives its link', () => {
  const soon = makeDoorCode({ room, link, expires: seconds + 90, host: '' }, secret);
  assert.equal(claims(good(knock({ c: soon }, settings, now)).token).exp, seconds + 90);
});

test('a keep gives the same name again, also with a new link of the room, and not in another room', () => {
  const first = good(knock({ c: code }, settings, now)), who = claims(first.token).sub;
  assert.equal(claims(good(knock({ c: code, keep: first.keep }, settings, now)).token).sub, who);
  const next = makeDoorCode({ room, link: 'BBBBBBBB', expires: seconds + 90, host: '' }, secret);
  assert.equal(claims(good(knock({ c: next, keep: first.keep }, settings, now)).token).sub, who);
  const other = makeDoorCode({ room: 'oc-ff112233445566ff', link, expires: seconds + 90, host: '' }, secret);
  for (const [c, keep] of [[other, first.keep], [code, first.keep.slice(0, -1) + (first.keep.endsWith('A') ? 'Q' : 'A')], [code, 'guest-door.x'], [code, 7], [code, undefined]]) {
    const reply = good(knock({ c, keep }, settings, now));
    assert.notEqual(claims(reply.token).sub, who);
  }
});

test('what is wrong with a link is said in one word', () => {
  assert.deepEqual(knock({ c: code }, {}, now), { status: 503, reply: { problem: 'setup' } });
  assert.deepEqual(knock({ c: code }, settings, now + 86_400_000), { status: 410, reply: { problem: 'expired' } });
  const own = { room, guest: 'guest-abcdEFGH', expires: seconds + 90, host: 'Ariel' };
  for (const body of [undefined, null, 5, 'x', [], {}, { c: 5 }, { c: 'nope' }, { c: makeCode(own, secret) }, { c: makeCode({ ...own, check: 'a1b2' }, secret) }, { c: makeDoorCode({ room, link, expires: seconds + 90, host: '' }, 'another') }]) {
    assert.deepEqual(knock(body, settings, now), { status: 404, reply: { problem: 'link' } }, JSON.stringify(body));
  }
});

test('the function takes a body of at most 2 KB, says busy when asked too often, and answers GET for this link as for a bad one', async () => {
  const saved = { ...process.env };
  Object.assign(process.env, settings);
  const c = makeDoorCode({ room, link, expires: 4_000_000_000, host: 'Ariel' }, secret);
  const post = (body: BodyInit, from: string) => handler.fetch(new Request('https://site.example/api/join', { method: 'POST', body, headers: { 'x-real-ip': from }, duplex: 'half' } as RequestInit));
  try {
    const ok = await post(JSON.stringify({ c }), 'a');
    assert.equal(ok.status, 200);
    assert.equal(ok.headers.get('cache-control'), 'no-store');
    const full = JSON.stringify({ c }), exact = full + ' '.repeat(2048 - full.length);
    assert.equal((await post(exact, 'a')).status, 200);
    assert.equal((await post(exact + ' ', 'a')).status, 404);
    // One that never says its size, and never ends.
    let sent = 0;
    const endless = new ReadableStream({ pull: (to) => { sent++; to.enqueue(new Uint8Array(512)); } });
    assert.equal((await post(endless, 'a')).status, 404);
    assert.ok(sent < 10);
    assert.equal((await post('{', 'a')).status, 404);
    for (let i = 0; i < 20; i++) assert.equal((await post(JSON.stringify({ c }), 'b')).status, 200);
    const busy = await post(JSON.stringify({ c }), 'b');
    assert.deepEqual([busy.status, await busy.json()], [429, { problem: 'busy' }]);
    assert.equal((await post(JSON.stringify({ c }), 'c')).status, 200);
    const get = await handler.fetch(new Request(`https://site.example/api/join?c=${c}`));
    assert.deepEqual([get.status, await get.json()], [404, { problem: 'link' }]);
  } finally {
    process.env = saved;
  }
});

test('20 a minute for one address, 300 in all, and it never grows without end', () => {
  const limit = new Limit(50);
  let ok = 0;
  for (let i = 0; i < 100; i++) if (limit.ok('one', i)) ok++;
  assert.equal(ok, 20);
  assert.equal(limit.ok('one', 60_000), true);
  // What was refused to one took nothing from the others.
  let all = 0;
  const other = new Limit(50);
  for (let i = 0; i < 100; i++) other.ok('one', 0);
  for (let i = 0; i < 1000; i++) if (other.ok(`n${i}`, 1)) all++;
  assert.equal(all, 280);
  assert.equal(other.size, 50);
});

// ---------------------------------------------------------------- The page's side

const doorToken = (identity: string, at = door, k = key) => doorPass({ key: k, secret, door: at, identity, expires: seconds + 90, now: seconds });
const callToken = (identity: string, at = room, k = key) => guestToken({ key: k, secret, room: at, identity, expires: seconds + 90, now: seconds });
const sam = 'guest-AQIDBAUGBwgJ', lee = 'guest-BBBBBBBBBBBB';

test('a long link for everybody reads back, and only with a door pass of its own room', () => {
  const at = now, pass = doorToken('guest-door');
  const invite = { url: 'wss://a.b', token: pass, host: 'Ariel', room };
  assert.deepEqual(parseInvite('#' + inviteFragment(invite), at), invite);
  for (const odd of [{ room: 'oc-1' }, { room: 'oc-ff112233445566ff' }, { token: doorToken(sam) }, { token: callToken('guest-door') }, { token: doorToken('guest-door', `${room}-short`) }]) {
    assert.deepEqual(parseInvite('#' + inviteFragment({ ...invite, ...odd }), at), { problem: 'token' }, JSON.stringify(odd));
  }
});

test('the page knows the one link of a room from its code', () => {
  assert.equal(codeForAll(code), true);
  assert.equal(shortCode(`/j/${code}`), code);
  const own = { room, guest: 'guest-abcdEFGH', expires: 1, host: '' };
  for (const c of [makeCode(own, secret), makeCode({ ...own, check: 'a1b2' }, secret), 'BAAAAAAAAAAAAAAAAAAAAAAAA', 'AgAAAAAAAAAAAAAAAAAAAAAAA']) assert.equal(codeForAll(c), false, c);
});

test("the site's answer is used only when all of it fits together, and this computer's clock has no say", () => {
  const reply = good(knock({ c: code }, settings, now));
  const read = readDoorReply(reply)!;
  assert.deepEqual(read, { invite: { url: reply.url, token: reply.token, host: 'Ariel', room }, keep: reply.keep });
  for (const odd of [{ url: 'http://a.b' }, { token: callToken(sam) }, { token: 5 }, { room: 'oc-1' }, { keep: 'x' }, { keep: makeKeep(room, lee, secret) }, { room: 'oc-ff112233445566ff' }]) {
    assert.equal(readDoorReply({ ...reply, ...odd }), null, JSON.stringify(odd));
  }
  for (const odd of [null, undefined, 5, 'x', [], { problem: 'link' }]) assert.equal(readDoorReply(odd), null);
  // What is sealed for the host comes along, if it looks like it. Anything else is left behind.
  assert.equal(readDoorReply({ ...reply, mail: 'A'.repeat(80) })!.mail, 'A'.repeat(80));
  for (const mail of [5, '', 'short', 'A'.repeat(701), `${'A'.repeat(80)} `, {}]) assert.equal('mail' in readDoorReply({ ...reply, mail })!, false, String(mail));
  assert.equal(readDoorReply({ ...reply, invited: true })!.invited, true);
  assert.equal('invited' in readDoorReply({ ...reply, invited: 'yes' })!, false);
});

test("an email comes back sealed for the host, and an invite's code says whose it is, whatever was typed", () => {
  const told = (more: object) => {
    const reply = good(knock({ c: code, ...more }, settings, now));
    const identity = claims(reply.token).sub;
    return { reply, identity, said: reply.mail ? JSON.parse(unseal(reply.mail, doorAbout(room, identity), secret)!) : null };
  };
  assert.deepEqual(told({}).said, null);
  assert.deepEqual(told({ email: ' Sam@Example.COM ' }).said, { e: 'sam@example.com' });
  for (const email of ['', 'sam', 'sam@', 5, ['sam@example.com'], `${'a'.repeat(400)}@example.com`]) assert.equal(told({ email }).said, null, String(email));
  // Sealed for one name at the door, and nobody else's.
  const one = told({ email: 'sam@example.com' });
  assert.equal(unseal(one.reply.mail, doorAbout(room, 'guest-AAAAAAAAAAAA'), secret), null);
  assert.equal(unseal(one.reply.mail, doorAbout('oc-ff112233445566ff', one.identity), secret), null);
  assert.equal(unseal(one.reply.mail, doorAbout(room, one.identity), 'another'), null);
  assert.equal(JSON.stringify(one.reply).includes('sam@example.com'), false);

  const invite = makeInvite({ room, link, email: 'kim@example.com', turn: 1 }, secret, 1);
  const invited = told({ invite, email: 'sam@example.com' });
  assert.equal(invited.reply.invited, true);
  assert.deepEqual(invited.said, { e: 'kim@example.com', i: readInvite(invite, room, link, secret)!.id, t: 1 });
  // A changed code, one of another room or link, or with another secret, is no invite: only what was typed is passed on.
  const others = [invite.slice(0, -1) + (invite.endsWith('A') ? 'B' : 'A'), makeInvite({ room: 'oc-ff112233445566ff', link, email: 'kim@example.com', turn: 1 }, secret, 1),
    makeInvite({ room, link: 'BBBBBBBB', email: 'kim@example.com', turn: 1 }, secret, 1), makeInvite({ room, link, email: 'kim@example.com', turn: 1 }, 'another', 1), one.reply.mail!, '', 'x', 5];
  for (const bad of others) {
    const got = told({ invite: bad, email: 'sam@example.com' });
    assert.equal(got.reply.invited, undefined, String(bad));
    assert.deepEqual(got.said, { e: 'sam@example.com' }, String(bad));
  }
});

test('Let in counts only for this visit, this guest, this room and this server', () => {
  const read = (said: unknown, mine = doorToken(sam)) => readDoorAnswer(typeof said === 'string' ? said : JSON.stringify(said), 'PA_1', mine, room);
  const pass = callToken(sam);
  assert.deepEqual(read({ visit: 'PA_1', pass }), { pass });
  assert.equal(read({ visit: 'PA_0', pass }), null, 'another visit');
  assert.equal(read({ pass }), null);
  assert.equal(readDoorAnswer(JSON.stringify({ visit: '', pass }), '', doorToken(sam), room), null);
  assert.equal(read({ visit: 'PA_1', pass: callToken(lee) }), null, 'for somebody else');
  assert.equal(read({ visit: 'PA_1', pass: callToken(sam, 'oc-ff112233445566ff') }), null, 'another room');
  assert.equal(read({ visit: 'PA_1', pass: callToken(sam, room, 'other') }), null, 'another server');
  assert.equal(read({ visit: 'PA_1', pass: callToken('guest-door') }, doorToken('guest-door')), null, 'nobody comes in as everybody');
  for (const odd of ['', '{', 'null', '5', '[]', '"x"', { visit: 'PA_1' }, { visit: 'PA_1', pass: 'a.b.c' }, { visit: 'PA_1', pass: null }, { visit: 'PA_1', pass: 'x'.repeat(5000) }]) assert.equal(read(odd), null, JSON.stringify(odd));
});

test('a name of their own counts only for whoever has the shared one, at the same door', () => {
  const own = doorToken(sam), keep = makeKeep(room, sam, secret);
  const read = (said: object, mine = doorToken('guest-door')) => readDoorAnswer(JSON.stringify({ visit: 'PA_1', ...said }), 'PA_1', mine, room);
  assert.deepEqual(read({ door: own, keep }), { door: own, keep });
  assert.equal(read({ door: own, keep }, doorToken(lee)), null);
  assert.equal(read({ door: own }), null);
  assert.equal(read({ door: own, keep: makeKeep(room, lee, secret) }), null);
  assert.equal(read({ door: doorToken(sam, `${room}-BBBBBBBB`), keep }), null);
  assert.equal(read({ door: doorToken(sam, door, 'other'), keep }), null);
});

test('the name everybody shares is never on the list of who is let in', () => {
  assert.deepEqual([...readVisits([{ guest: 'guest-door', visit: 'PA_1' }, { guest: sam, visit: 'PA_2' }])], [[sam, 'PA_2']]);
});

/** The start of a JPEG that says it is this big. */
const jpeg = (width: number, height: number, more = 0) => Buffer.from([0xff, 0xd8, 0xff, 0xe0, 0, 4, 1, 2, 0xff, 0xc0, 0, 17, 8, height >> 8, height & 255, width >> 8, width & 255, 3, ...new Array(more).fill(0)]).toString('base64');

test('a face is opened only when it is a small JPEG that says a small size', () => {
  assert.ok(readFace(jpeg(160, 120)));
  assert.ok(readFace(jpeg(160, 284, 12 * 1024)));
  for (const [width, height] of [[65535, 65535], [0, 10], [10, 0], [641, 10], [10, 1281]]) assert.equal(readFace(jpeg(width!, height!)), null, `${width}x${height}`);
  assert.equal(readFace(jpeg(160, 120, 30_000)), null, 'too many bytes');
  for (const odd of [undefined, null, 5, {}, '', 'x', '!!!!', 'data:image/jpeg;base64,' + jpeg(1, 1), Buffer.from('<svg/>').toString('base64'), Buffer.from([0xff, 0xd8]).toString('base64'), Buffer.from([0xff, 0xd8, 0xff, 0xe0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]).toString('base64')]) assert.equal(readFace(odd), null, String(odd));
});
