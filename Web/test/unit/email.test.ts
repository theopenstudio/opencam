import assert from 'node:assert/strict';
import { test } from 'node:test';
import { inviteFragment, parseInvite, roomClosed } from '../../src/core/protocol.ts';
import { cleanEmail, emailCheck, emailProof } from '../../src/core/email.ts';
import { makeCode, readCode } from '../../src/server/invite.ts';
import { token } from '../token.ts';

test('an email is compared without its spaces and capitals', () => {
  assert.equal(cleanEmail('  Sam@Example.COM '), 'sam@example.com');
  for (const odd of ['', 'sam', 'sam@', 'sam@example', 'a b@example.com', 'sam@example.com, lee@example.com', '<sam@example.com>', `${'a'.repeat(250)}@example.com`]) assert.equal(cleanEmail(odd), null, odd);
});

test('OpenCam makes the same check and proof (CallRoomTests)', async () => {
  assert.equal(await emailCheck('Sam@example.com', 'guest-abcdEFGH'), 'e383');
  assert.equal(await emailProof('sam@example.com ', 'guest-abcdEFGH'), 'DfyszwT9oXRCeqkbnF1EmZLcF3FLVqcGHvnyMjt2YPc');
  assert.notEqual(await emailProof('sam@example.com', 'guest-other000'), await emailProof('sam@example.com', 'guest-abcdEFGH'), 'every link has its own');
});

test('a link for one email says so, and one that lost it is refused', () => {
  const t = token({ identity: 'guest-1', room: 'r' });
  const invite = { url: 'wss://x.livekit.cloud', token: t, host: 'Ariel', check: 'a1b2' };
  assert.deepEqual(parseInvite('#' + inviteFragment(invite)), invite);
  assert.deepEqual(parseInvite('#' + inviteFragment(invite).replace('&c=a1b2', '')), { problem: 'token' });
  const secret = 'the secret', made = { room: 'oc-00112233445566ff', guest: 'guest-abcdEFGH', expires: 1_790_086_400, host: 'Ariel', check: 'a1b2' };
  assert.deepEqual(readCode(makeCode(made, secret), secret), made);
  // Turned into a link for anyone.
  const bytes = Buffer.from(makeCode(made, secret), 'base64url');
  bytes[0] = 1;
  assert.equal(readCode(bytes.toString('base64url'), secret), null);
});

test('only a closed room is closed', () => {
  assert.equal(roomClosed('{"closed":true}'), true);
  for (const other of [undefined, '', '{}', 'null', 'x', '{"closed":"true"}']) assert.equal(roomClosed(other), false);
});
