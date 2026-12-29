import { test } from 'node:test';
import assert from 'node:assert/strict';
import { inviteFragment, parseInvite, shortCode } from '../../src/core/protocol.ts';
import { linkWord } from '../../src/guest/words.ts';
import { token } from '../token.ts';

test("a stream's short link ends in #stream, and the code is read as before", () => {
  const link = new URL(`https://a.example/j/${'A'.repeat(40)}#stream`);
  assert.equal(linkWord(link.hash), 'stream');
  assert.equal(shortCode(link.pathname), 'A'.repeat(40));
});

test("a stream's long link says so among the rest, and is read as before", () => {
  const invite = { url: 'wss://example.livekit.cloud', token: token({ identity: 'guest-x', room: 'oc-test' }), host: 'Ariel' };
  const hash = `#${inviteFragment(invite)}&w=stream`;
  assert.equal(linkWord(hash), 'stream');
  assert.deepEqual(parseInvite(hash), invite);
  assert.equal(linkWord(`#${inviteFragment(invite)}`), 'call');
});

test('anything but exactly stream is a call', () => {
  for (const hash of ['', '#', '#Stream', '#streams', '#stream&x=1', '#w=Stream', '#w=streaming', '#w=', '#v=1&h=stream']) {
    assert.equal(linkWord(hash), 'call', hash);
  }
});
