import assert from 'node:assert/strict';
import { test } from 'node:test';
import { makeCode, makeDoorCode, readCode, readDoorCode, type DoorCode } from '../../src/server/invite.ts';
import { makeKeep, newIdentity, readKeep } from '../../src/server/keep.ts';

const room = 'oc-0123456789abcdef', identity = 'guest-AQIDBAUGBwgJ';
const link: DoorCode = { scheduled: false, room, link: 'AQIDBAUG', expires: 1_893_456_000, host: 'Ariel' };
// OpenCam's Swift tests check these same two.
const code = 'AwEjRWeJq83vAQIDBAUGcNvYgAVBcmllbLdluriHaIVNRUUXug', keep = 'guest-AQIDBAUGBwgJ.4tJ_NoTu1DPqwfL4t9hDSg';

test('the one link of a room is fixed for fixed input, and reads back', () => {
  assert.equal(makeDoorCode(link, 'secret'), code);
  assert.deepEqual(readDoorCode(code, 'secret'), link);
  const other = { scheduled: false, room: 'oc-ffffffffffffffff', link: '________', expires: 0xffff_ffff, host: 'Zoë' };
  assert.deepEqual(readDoorCode(makeDoorCode(other, 's3'), 's3'), other);
  assert.deepEqual(readDoorCode(makeDoorCode({ ...link, host: '' }, 's3'), 's3'), { ...link, host: '' });
});

test('a changed or foreign one is refused', () => {
  assert.equal(readDoorCode(code, 'another'), null);
  for (let i = 0; i < code.length; i++) {
    assert.equal(readDoorCode(code.slice(0, i) + (code[i] === 'A' ? 'B' : 'A') + code.slice(i + 1), 'secret'), null, `changed at ${i}`);
  }
  for (const bad of [code.slice(0, -1), code + 'A', '', 'A'.repeat(201), undefined, 5, null, {}, [code]]) assert.equal(readDoorCode(bad, 'secret'), null);
});

test('each kind of link is read only as what it is', () => {
  const mine = { room, guest: 'guest-AQIDBAUG', expires: link.expires, host: 'Ariel' };
  assert.equal(readCode(code, 'secret'), null);
  assert.equal(readDoorCode(makeCode(mine, 'secret'), 'secret'), null);
  assert.equal(readDoorCode(makeCode({ ...mine, check: 'a1b2' }, 'secret'), 'secret'), null);
});

test('only real rooms, links and times go in one', () => {
  for (const odd of [{ room: 'oc-1' }, { link: 'short' }, { link: 'AQIDBAUGBwgJ' }, { expires: -1 }, { expires: 2 ** 32 }]) assert.throws(() => makeDoorCode({ ...link, ...odd }, 'k'));
});

test('a keep is fixed for fixed input, and gives the same name again', () => {
  assert.equal(makeKeep(room, identity, 'secret'), keep);
  assert.equal(readKeep(keep, room, 'secret'), identity);
});

test('a keep from another room, with another secret or changed anywhere gives nothing', () => {
  assert.equal(readKeep(keep, 'oc-0123456789abcdee', 'secret'), null);
  assert.equal(readKeep(keep, room, 'another'), null);
  for (let i = 0; i < keep.length; i++) {
    assert.equal(readKeep(keep.slice(0, i) + (keep[i] === 'A' ? 'B' : 'A') + keep.slice(i + 1), room, 'secret'), null, `changed at ${i}`);
  }
});

test('a keep is only ever for a name the server makes', () => {
  // Signed as it should be, and still not taken.
  for (const name of ['host', 'guest-door', 'guest-AQIDBAUG', 'guest-AQIDBAUGBwgJA', 'guest-AQIDBAUG/../']) {
    assert.equal(readKeep(makeKeep(room, name, 'secret'), room, 'secret'), null, name);
  }
  for (const odd of [undefined, null, 5, '', '.', keep + '.', keep + '\n', [keep], { keep }]) assert.equal(readKeep(odd, room, 'secret'), null);
});

test('new names are all different, and of the one shape', () => {
  const all = Array.from({ length: 200 }, newIdentity);
  assert.equal(new Set(all).size, 200);
  for (const one of all) assert.match(one, /^guest-[A-Za-z0-9_-]{12}$/);
});
