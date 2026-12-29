// What the site seals for the host, and the code of an emailed invite. OpenCam's Swift tests (DoorSealTests) open the
// same fixed examples.

import assert from 'node:assert/strict';
import { test } from 'node:test';
import { doorAbout, doorMail, inviteAbout, makeInvite, readInvite, seal, sealKey, unseal } from '../../src/server/seal.ts';

const room = 'oc-0123456789abcdef', identity = 'guest-AQIDBAUGBwgJ', link = 'AQIDBAUG';
const nonce = Buffer.from('000102030405060708090a0b', 'hex');

test('the key and what is sealed are fixed for fixed input', () => {
  assert.equal(sealKey('secret').toString('hex'), 'df5e2e9989a6beda356448682726c40468160cdcd2d3d36adb7ce8956641a1a3');
  assert.equal(doorMail({ email: 'sam@example.com' }, room, identity, 'secret', nonce), 'AAECAwQFBgcICQoL7c3NSXN9C5geznoFr7zqF_NXk9laMQGcjFNcJCcUiYnnKabZOL7H');
  assert.equal(makeInvite({ room, link, email: 'sam@example.com', turn: 0 }, 'secret', 29_000_000), 'cPfY6Geb6MGlCpGxCZ0anvAyuSKOE4CxLEF39tt89heuWvEwPz0ZxIxhlOsIYV9nq_ey5yrutkwN');
});

test('it opens only for exactly what it was sealed about, whole, with the same secret', () => {
  const about = doorAbout(room, identity), sealed = seal('hello', about, 'secret');
  assert.equal(unseal(sealed, about, 'secret'), 'hello');
  assert.notEqual(sealed, seal('hello', about, 'secret'), 'a new nonce each time');
  for (const [other, secret] of [[doorAbout(room, 'guest-AQIDBAUGBwgK'), 'secret'], [inviteAbout(room, link), 'secret'], [about, 'another']] as const) assert.equal(unseal(sealed, other, secret), null);
  for (let i = 0; i < sealed.length; i++) assert.equal(unseal(sealed.slice(0, i) + (sealed[i] === 'A' ? 'B' : 'A') + sealed.slice(i + 1), about, 'secret'), null, `changed at ${i}`);
  for (const bad of [sealed.slice(0, -1), sealed + 'A', '', 'A'.repeat(701), undefined, 5, null, {}, [sealed]]) assert.equal(unseal(bad, about, 'secret'), null);
});

test('one invite is the same within a minute, and another the next, for another person or another turn', () => {
  const one = { room, link, email: 'sam@example.com', turn: 0 };
  const code = makeInvite(one, 'secret', 5);
  assert.equal(makeInvite(one, 'secret', 5), code);
  const others = [makeInvite(one, 'secret', 6), makeInvite({ ...one, email: 'kim@example.com' }, 'secret', 5), makeInvite({ ...one, turn: 1 }, 'secret', 5)];
  assert.equal(new Set([code, ...others]).size, 4);
  assert.equal(new Set([code, ...others].map((c) => readInvite(c, room, link, 'secret')!.id)).size, 4);
  assert.match(readInvite(code, room, link, 'secret')!.id, /^[A-Za-z0-9_-]{16}$/);
});

test('only a whole invite with an address and a turn is read', () => {
  const about = inviteAbout(room, link);
  for (const said of ['', '{', 'null', '{}', '{"e":"sam"}', '{"e":"sam@example.com"}', '{"e":"sam@example.com","t":-1}', '{"e":"sam@example.com","t":"0"}', '{"e":5,"t":0}']) {
    assert.equal(readInvite(seal(said, about, 'secret'), room, link, 'secret'), null, said);
  }
});
