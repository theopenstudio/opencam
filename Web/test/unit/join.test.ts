import assert from 'node:assert/strict';
import { createHmac } from 'node:crypto';
import { test } from 'node:test';
import { readToken, shortCode } from '../../src/core/protocol.ts';
import { makeCode } from '../../src/server/invite.ts';
import handler, { join } from '../../src/server/join.ts';

const settings = { LIVEKIT_URL: 'wss://test.livekit.cloud', LIVEKIT_API_KEY: 'APIkey', LIVEKIT_API_SECRET: 'the secret' };
const now = 1_790_000_000_000;
const code = makeCode({ room: 'oc-00112233445566ff', guest: 'guest-abcdEFGH', expires: 1_790_086_400, host: 'Ariel' }, settings.LIVEKIT_API_SECRET);

function payload(token: string): any {
  return JSON.parse(Buffer.from(token.split('.')[1], 'base64url').toString());
}

test('a good code gets the call and a guest token signed with the secret', () => {
  const { status, reply } = join(code, settings, now);
  assert.equal(status, 200);
  assert.ok('token' in reply);
  assert.equal(reply.url, 'wss://test.livekit.cloud');
  assert.equal(reply.host, 'Ariel');
  const [head, body, signature] = reply.token.split('.');
  assert.equal(createHmac('sha256', settings.LIVEKIT_API_SECRET).update(`${head}.${body}`).digest('base64url'), signature);
  const claims = payload(reply.token);
  assert.equal(claims.iss, 'APIkey');
  assert.equal(claims.sub, 'guest-abcdEFGH');
  assert.equal(claims.nbf, now / 1000 - 10);
  assert.equal(claims.exp, 1_790_086_400);
  assert.equal(claims.name, undefined);
  assert.deepEqual(claims.video, {
    room: 'oc-00112233445566ff',
    roomJoin: true,
    canPublish: true,
    canSubscribe: true,
    canPublishData: true,
    canUpdateOwnMetadata: true,
    canPublishSources: ['camera', 'microphone', 'screen_share'],
  });
  // The guest page reads it as it reads a long link's token.
  assert.deepEqual(readToken(reply.token), { identity: 'guest-abcdEFGH', room: 'oc-00112233445566ff', name: undefined, expires: 1_790_086_400_000 });
});

test('a link for one email makes a pass that only waits', () => {
  const { status, reply } = join(makeCode({ room: 'oc-00112233445566ff', guest: 'guest-abcdEFGH', expires: 1_790_086_400, host: 'Ariel', check: 'a1b2' }, settings.LIVEKIT_API_SECRET), settings, now);
  assert.equal(status, 200);
  assert.ok('token' in reply);
  assert.equal(reply.check, 'a1b2');
  const { video } = payload(reply.token);
  assert.deepEqual([video.canPublish, video.canSubscribe, video.canPublishData, video.canPublishSources], [true, false, false, ['camera']]);
});

test('missing or wrong settings say the site is not set up', () => {
  for (const broken of [{}, { ...settings, LIVEKIT_API_SECRET: ' ' }, { ...settings, LIVEKIT_API_KEY: '' }, { ...settings, LIVEKIT_URL: 'ws://example.com' }, { ...settings, LIVEKIT_URL: 'https://test.livekit.cloud' }]) {
    assert.deepEqual(join(code, broken, now), { status: 503, reply: { problem: 'setup' } });
  }
});

test('a broken or foreign code is a bad link, an old one has expired', () => {
  assert.deepEqual(join('nope', settings, now), { status: 404, reply: { problem: 'link' } });
  assert.deepEqual(join(code, { ...settings, LIVEKIT_API_SECRET: 'another' }, now), { status: 404, reply: { problem: 'link' } });
  assert.deepEqual(join(code, settings, 1_790_086_400_000), { status: 410, reply: { problem: 'expired' } });
});

test('the function answers GET and POST only, and is never cached', async () => {
  const saved = { ...process.env };
  Object.assign(process.env, settings);
  try {
    const ok = await handler.fetch(new Request(`https://site.example/api/join?c=${code}`));
    assert.equal(ok.headers.get('cache-control'), 'no-store');
    const body = await ok.json();
    // Made now, so the code from far in the past has expired, which still shows it was read.
    assert.deepEqual(body, { problem: 'expired' });
    assert.equal(ok.status, 410);
    for (const method of ['PUT', 'DELETE', 'OPTIONS']) {
      const no = await handler.fetch(new Request('https://site.example/api/join?c=x', { method }));
      assert.deepEqual([no.status, no.headers.get('allow')], [405, 'GET, POST']);
    }
    assert.equal((await handler.fetch(new Request('https://site.example/api/join'))).status, 404);
  } finally {
    process.env = saved;
  }
});

test('short links are found in the address', () => {
  assert.equal(shortCode('/j/' + code), code);
  assert.equal(shortCode('/j/' + code + '/'), code);
  assert.equal(shortCode('/guest/'), null);
  assert.equal(shortCode('/j/short'), null);
  assert.equal(shortCode('/j/' + code + '/more'), null);
});
