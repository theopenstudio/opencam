import assert from 'node:assert/strict';
import { test } from 'node:test';
import { codeForAll } from '../../src/core/protocol.ts';
import { position, readPoint } from '../../src/core/pointer.ts';
import { makeDoorCode } from '../../src/server/invite.ts';
import { checkDoor, join, knock } from '../../src/server/join.ts';

const settings = { LIVEKIT_URL: 'wss://example.com', LIVEKIT_API_KEY: 'test', LIVEKIT_API_SECRET: 'demo' };
const link = 'AQIDBAUG', room = 'oc-00112233445566ff', expires = Date.parse('2027-12-01T00:00Z') / 1000;
const c = makeDoorCode({ room, link, expires, host: 'Sam', scheduled: true }, 'demo');
const hours = { weekday: 2, start: 540, end: 600, zone: 'America/New_York', expires };
const policy = { link, hours };
const now = Date.parse('2027-01-04T14:00Z');

test('client links require active host policy, even with a forged body and a return pass', async () => {
  assert.ok(codeForAll(c));
  assert.equal(join(c, settings, now).status, 404);
  assert.equal(knock({ c, policy }, settings, now).status, 403);
  const good = await checkDoor({ c }, settings, async (_url, _key, _secret, id) => { assert.equal(id, room); return policy; }, () => now);
  assert.ok('token' in good.reply);
  const { keep, token } = good.reply;
  assert.equal(JSON.parse(Buffer.from(token.split('.')[1], 'base64url').toString()).exp, now / 1000 + 60);
  for (const bad of [null, {}, { ...policy, link: 'replaced' }, ...[{ zone: 'Bad/Zone' }, { start: -1 }, { weekday: '2' }, { end: 540 }, { expires: 0 }].map(change => ({ link, hours: { ...hours, ...change } }))]) {
    assert.equal((await checkDoor({ c, keep, policy }, settings, async () => bad, () => now)).status, 403);
  }
  assert.equal((await checkDoor({ c }, settings, async () => { throw Error(); }, () => now)).status, 403);
  assert.equal(knock({ c: 'A' + c.slice(1) }, settings, now, policy).status, 404);
});

test('a lookup crossing closing time cannot issue a pass, even if the request claims ordinary hours', async () => {
  let at = Date.parse('2027-01-04T14:59:59Z');
  const result = await checkDoor({ c, scheduled: false }, settings, async () => {
    at += 1000;
    return policy;
  }, () => at);
  assert.equal(result.status, 403);
  assert.deepEqual(result.reply, { problem: 'closed' });
});

test('weekly hours use local time across DST and expire at the exclusive boundary', () => {
  const status = (at: string) => knock({ c }, settings, Date.parse(at), policy).status;
  assert.equal(status('2027-01-04T13:59Z'), 403);
  assert.equal(status('2027-01-04T14:00Z'), 200);
  assert.equal(status('2027-01-04T15:00Z'), 403);
  assert.equal(status('2027-01-05T14:00Z'), 403);
  assert.equal(status('2027-07-05T13:00Z'), 200);
  assert.equal(status('2027-07-05T14:00Z'), 403);
  assert.equal(status('2027-12-01T00:00Z'), 410);
});

test('screen coordinates exclude bars and reject stale, malformed and oversized points', () => {
  assert.deepEqual(position(200, 200, 200, 100, 50, 100), { x: 0.25, y: 0.5 });
  assert.equal(position(200, 200, 200, 100, 50, 49), null);
  assert.equal(position(200, 200, 100, 200, 49, 100), null);
  assert.equal(position(200, 200, 0, 0, 50, 100), null);
  const data = (x: unknown) => Buffer.from(JSON.stringify({ x, y: 0, share: 'a', click: true, guest: 'fake' }));
  assert.deepEqual(readPoint(data(1), 'a'), { x: 1, y: 0, share: 'a', click: true });
  assert.equal(readPoint(data(1), 'b'), null);
  for (const x of [-1, 2, '1', null, 'a'.repeat(256)]) assert.equal(readPoint(data(x), 'a'), null);
});

test('the API looks up only the host in the signed room and fails closed on stale or invalid responses', async t => {
  assert.equal(c, 'BAARIjNEVWb_AQIDBAUGbO9BgANTYW3iNEJCXISgndR49Ms');
  const host = { identity: 'host', state: 'ACTIVE', metadata: JSON.stringify(policy) };
  let reply: unknown = host;
  t.mock.method(globalThis, 'fetch', async (url: URL, options: RequestInit) => {
    assert.equal(url.href, 'https://example.com/twirp/livekit.RoomService/GetParticipant');
    assert.equal(options.redirect, 'error');
    assert.deepEqual(JSON.parse(String(options.body)), { room, identity: 'host' });
    return Response.json(reply);
  });
  const status = async () => (await checkDoor({ c, room: 'other' }, settings, undefined, () => now)).status;
  assert.equal(await status(), 200);
  for (reply of [{ ...host, identity: 'guest' }, { ...host, state: 'DISCONNECTED' }, { ...host, metadata: 'bad' }, null]) {
    assert.equal(await status(), 403);
  }
});
