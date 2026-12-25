import assert from 'node:assert/strict';
import { test } from 'node:test';
import {
  chunkAttributes,
  chunkKey,
  guestAllowed,
  inviteFragment,
  parseInvite,
  readChunkAttributes,
  readVisits,
  whoSees,
  readToken,
  serverAllowed,
  takeAllowed,
} from '../../src/core/protocol.ts';
import { token } from '../token.ts';

const guestToken = token({ identity: 'guest-1a2b3c4d', room: 'oc-0123456789abcdef', name: 'Sam', ttl: 3600 });

test('a guest link reads back what was put in it', () => {
  const fragment = inviteFragment({ url: 'wss://example.livekit.cloud', token: guestToken, host: 'Ariel' });
  assert.deepEqual(parseInvite(`#${fragment}`), { url: 'wss://example.livekit.cloud', token: guestToken, host: 'Ariel' });
});

test('a guest link that is cut short, too new, odd or old says why', () => {
  assert.deepEqual(parseInvite('#v=1&u=wss%3A%2F%2Fa.b'), { problem: 'missing' });
  assert.deepEqual(parseInvite(''), { problem: 'missing' });
  assert.deepEqual(parseInvite(`#v=3&u=wss%3A%2F%2Fa.b&t=${guestToken}`), { problem: 'version' });
  assert.deepEqual(parseInvite(`#v=1&u=http%3A%2F%2Fa.b&t=${guestToken}`), { problem: 'server' });
  assert.deepEqual(parseInvite('#v=1&u=wss%3A%2F%2Fa.b&t=abc'), { problem: 'token' });
  const old = token({ identity: 'guest-1', room: 'oc-1', ttl: -60 });
  assert.deepEqual(parseInvite(`#v=1&u=wss%3A%2F%2Fa.b&t=${old}`), { problem: 'expired' });
});

test("the host's name is kept short", () => {
  const invite = parseInvite(`#v=1&u=wss%3A%2F%2Fa.b&t=${guestToken}&h=${'x'.repeat(80)}`);
  if ('problem' in invite) assert.fail(invite.problem);
  assert.equal(invite.host.length, 40);
});

test('only secure call servers, or this computer for tests', () => {
  assert.equal(serverAllowed('wss://x.livekit.cloud'), true);
  assert.equal(serverAllowed('ws://localhost:7880'), true);
  assert.equal(serverAllowed('ws://127.0.0.1:7880'), true);
  assert.equal(serverAllowed('ws://example.com'), false);
  assert.equal(serverAllowed('https://x.livekit.cloud'), false);
  assert.equal(serverAllowed('javascript:alert(1)'), false);
  assert.equal(serverAllowed('not a url'), false);
});

test('a token tells who and which call', () => {
  const claims = readToken(guestToken)!;
  assert.equal(claims.identity, 'guest-1a2b3c4d');
  assert.equal(claims.room, 'oc-0123456789abcdef');
  assert.equal(claims.name, 'Sam');
  assert.ok(claims.expires! > Date.now() + 3500_000);
  assert.equal(readToken('a.b.c'), null);
  assert.equal(readToken('only-one-part'), null);
});

test('piece attributes go there and back', () => {
  const info = { take: 'REC_20261217_101500', part: 2, segment: 1, seq: 41, final: true, mime: 'video/mp4;codecs=avc1,mp4a.40.2', at: 1797468884088.25 };
  assert.deepEqual(readChunkAttributes(chunkAttributes(info)), info);
  assert.equal(chunkKey(info), 'REC_20261217_101500/2/1/41');
});

test('pieces with odd names or numbers are dropped, since they become file names', () => {
  const good = chunkAttributes({ take: 'REC_1', part: 0, segment: 0, seq: 0, final: false, mime: 'video/mp4', at: 1 });
  assert.ok(readChunkAttributes(good));
  for (const take of ['../etc', 'a/b', '..', '.', '', 'x'.repeat(200), 'REC 1', 'REC\\1']) {
    assert.equal(readChunkAttributes({ ...good, take }), null, take);
  }
  for (const [key, value] of [
    ['part', '-1'],
    ['part', '1.5'],
    ['part', '1e3'],
    ['segment', 'x'],
    ['seq', '99999999999'],
    ['final', 'yes'],
    ['mime', 'text/html'],
    ['at', 'soon'],
  ]) {
    assert.equal(readChunkAttributes({ ...good, [key]: value }), null, `${key}=${value}`);
  }
  assert.equal(readChunkAttributes(undefined), null);
});

test('the host goes to whoever was let in and to nobody else', () => {
  const sam = { guest: 'guest-sam', visit: 'PA_1' }, lee = { guest: 'guest-lee', visit: 'PA_2' };
  const ids = (list: unknown, here: { guest: string; visit: string }[], removed: string[] = []) => whoSees(readVisits(list), new Set(removed), here).map((g) => g.participantIdentity);
  assert.deepEqual(ids([], [sam, lee]), [], 'nobody before the first one is let in');
  assert.deepEqual(whoSees(readVisits([sam]), new Set(), [sam, lee]), [{ participantIdentity: 'guest-sam', allowAll: true }]);
  assert.deepEqual(ids([sam, lee], [sam, lee], ['guest-sam']), ['guest-lee']);
  assert.deepEqual(ids([sam, lee], [lee]), ['guest-lee'], 'gone: the name is off the list before anybody else can come under it');
  assert.deepEqual(ids([sam, lee], [{ guest: 'guest-sam', visit: 'PA_3' }, lee]), ['guest-lee'], 'the same name, another visit');
  assert.deepEqual(ids([{ guest: 'guest-sam', visit: 'PA_3' }, lee], [{ guest: 'guest-sam', visit: 'PA_3' }, lee]), ['guest-sam', 'guest-lee'], 'let in again');
  for (const odd of [null, 'guest-sam', [null], ['guest-sam'], [{ guest: 'guest-sam' }], [{ guest: 'host', visit: 'PA_1' }], [{ guest: '', visit: '' }]]) {
    assert.deepEqual(ids(odd, [sam, { guest: 'host', visit: 'PA_1' }, { guest: '', visit: '' }]), [], JSON.stringify(odd));
  }
});

test('take names', () => {
  assert.equal(takeAllowed('REC_20261217_101500'), true);
  assert.equal(takeAllowed('Course.ftc'), true);
  assert.equal(takeAllowed('..'), false);
  assert.equal(takeAllowed(42), false);
});

test('only guest names the app makes count as guests, since they become folder names', () => {
  assert.equal(guestAllowed('guest-1a2b3c4d'), true);
  assert.equal(guestAllowed('guest-Ab_9-x'), true);
  for (const identity of ['host', 'guest-', 'guest-../x', 'guest-a/b', 'guest-a b', `guest-${'x'.repeat(41)}`, 'Guest-1', 7]) {
    assert.equal(guestAllowed(identity), false, String(identity));
  }
});
