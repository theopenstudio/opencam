import assert from 'node:assert/strict';
import { test } from 'node:test';
import { DisplayShare } from '../../src/guest/display.ts';

function example() {
  const share = new DisplayShare();
  const events: string[] = [];
  const track = { stop: () => events.push('stop') } as unknown as MediaStreamTrack;
  const stream = { getVideoTracks: () => [track], getTracks: () => [track] } as MediaStream;
  const start = (allowed = true, consent = true, fail = false) => share.start(
    () => allowed, () => consent, async options => {
      events.push('choose');
      assert.deepEqual(options, { video: true, audio: false });
      return stream;
    },
    async t => { assert.equal(t, track); events.push('publish'); if (fail) throw new Error('refused'); },
    async t => { assert.equal(t, track); events.push('release'); },
    () => {},
  );
  return { share, start, events, track };
}

test('waiting or declining opens no picker', async () => {
  const { start, events } = example();
  await start(false);
  await start(true, false);
  assert.deepEqual(events, []);
});

test('leaving during selection discards the capture', async () => {
  const { start, share, events } = example();
  const selection = start();
  share.stop();
  await selection;
  assert.deepEqual(events, ['choose', 'stop']);
});

test('browser stop and page stop release once', async () => {
  const { start, share, events, track } = example();
  await start();
  assert.equal(share.active, true);
  track.onended?.(new Event('ended'));
  share.stop();
  assert.equal(share.active, false);
  assert.deepEqual(events, ['choose', 'publish', 'stop', 'release']);
});

test('publication failure stops capture', async () => {
  const { start, share, events } = example();
  await assert.rejects(start(true, true, true), /refused/);
  assert.equal(share.active, false);
  assert.deepEqual(events, ['choose', 'publish', 'stop', 'release']);
});
