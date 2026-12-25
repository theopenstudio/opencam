import assert from 'node:assert/strict';
import { test } from 'node:test';
import { pickMime, videoBitrate } from '../../src/core/recorder.ts';

const says = (...yes: string[]) => (type: string) => yes.includes(type);

test('H.264 with AAC when the browser has it', () => {
  assert.equal(pickMime(says('video/mp4;codecs=avc1,mp4a.40.2', 'video/mp4', 'video/mp4;codecs=avc1,opus')), 'video/mp4;codecs=avc1,mp4a.40.2');
});

test('Chrome on Linux: H.264 with Opus, never plain MP4, which is VP9 there', () => {
  assert.equal(pickMime(says('video/mp4', 'video/mp4;codecs=avc1,opus')), 'video/mp4;codecs=avc1,opus');
});

test('Safari: plain MP4, which is H.264 with AAC there', () => {
  assert.equal(pickMime(says('video/mp4')), 'video/mp4');
});

test('Firefox: no MP4, so no full quality copy', () => {
  assert.equal(pickMime(says('video/webm', 'video/webm;codecs=vp9,opus')), '');
});

test('bitrate follows the size, and a chosen one is kept in bounds', () => {
  assert.equal(videoBitrate(3840, 2160), 12_000_000);
  assert.equal(videoBitrate(1920, 1080), 6_000_000);
  assert.equal(videoBitrate(1280, 720), 3_500_000);
  assert.equal(videoBitrate(640, 480), 2_000_000);
  assert.equal(videoBitrate(0, 0), 2_000_000);
  assert.equal(videoBitrate(1920, 1080, 8000), 8_000_000);
  assert.equal(videoBitrate(1920, 1080, 10), 500_000);
  assert.equal(videoBitrate(1920, 1080, 999_999), 50_000_000);
});
