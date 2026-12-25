import assert from 'node:assert/strict';
import { test } from 'node:test';
import { inviteKey, makeCode, nameBytes, readCode, type InviteCode } from '../../src/server/invite.ts';

const ariel: InviteCode = { room: 'oc-0123456789abcdef', guest: 'guest-AbCd-_12', expires: 1_800_000_000, host: 'Ariel' };

test('a code is fixed for fixed input, so OpenCam can make the same one', () => {
  // OpenCam's Swift tests check these same three values.
  assert.equal(inviteKey('secret').toString('hex'), '33895d38f08c72b076af979c69d87fc2e4cee592fb678c789178bdc67a19d108');
  assert.equal(makeCode(ariel, 'secret'), 'AQEjRWeJq83vAbCd-_12a0nSAAVBcmllbMJyYh42-9ZSCU_x_A');
  assert.equal(makeCode({ ...ariel, host: '' }, 'secret'), 'AQEjRWeJq83vAbCd-_12a0nSAABb0FiCT1KV0P-jvhM');
});

test('a code reads back as what made it', () => {
  assert.deepEqual(readCode(makeCode(ariel, 'secret'), 'secret'), ariel);
  const other = { room: 'oc-ffffffffffffffff', guest: 'guest-________', expires: 0xffff_ffff, host: 'Zoë' };
  assert.deepEqual(readCode(makeCode(other, 's3'), 's3'), other);
});

test('only the right secret reads a code', () => {
  assert.equal(readCode(makeCode(ariel, 'secret'), 'another'), null);
});

test('a code changed anywhere is refused', () => {
  const code = makeCode(ariel, 'secret');
  for (let i = 0; i < code.length; i++) {
    const swapped = code.slice(0, i) + (code[i] === 'A' ? 'B' : 'A') + code.slice(i + 1);
    assert.equal(readCode(swapped, 'secret'), null, `changed at ${i}`);
  }
  assert.equal(readCode(code.slice(0, -1), 'secret'), null);
  assert.equal(readCode(code + 'A', 'secret'), null);
});

test('things that are not codes are refused', () => {
  for (const bad of ['', 'short', '!'.repeat(30), 'A'.repeat(201), 'AAAA'.repeat(10), undefined as unknown as string, 5 as unknown as string]) {
    assert.equal(readCode(bad, 'secret'), null);
  }
});

test('the host name is cut to 40 bytes, between letters', () => {
  assert.equal(nameBytes('  Ariel  ').toString(), 'Ariel');
  assert.equal(nameBytes('a'.repeat(50)).length, 40);
  const cut = nameBytes('😀'.repeat(11));
  assert.equal(cut.length, 40);
  assert.equal(cut.toString(), '😀'.repeat(10));
  assert.equal(readCode(makeCode({ ...ariel, host: 'é'.repeat(30) }, 'k'), 'k')!.host, 'é'.repeat(20));
});

test('only real rooms, guests and times go in a code', () => {
  assert.throws(() => makeCode({ ...ariel, room: 'oc-test' }, 'k'));
  assert.throws(() => makeCode({ ...ariel, room: 'oc-0123456789ABCDEF' }, 'k'));
  assert.throws(() => makeCode({ ...ariel, guest: 'guest-1' }, 'k'));
  assert.throws(() => makeCode({ ...ariel, guest: 'host' }, 'k'));
  assert.throws(() => makeCode({ ...ariel, expires: -1 }, 'k'));
  assert.throws(() => makeCode({ ...ariel, expires: 2 ** 32 }, 'k'));
  assert.throws(() => makeCode({ ...ariel, expires: 1.5 }, 'k'));
});
