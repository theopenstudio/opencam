import assert from 'node:assert/strict';
import { test } from 'node:test';
import { Intake, PIECES_BYTES_MOST, PIECES_MOST, Rate, readUpTo } from '../../src/core/limits.ts';

test('one guest holds only so many pieces in memory', () => {
  const small = new Intake();
  for (let i = 0; i < PIECES_MOST; i++) assert.ok(small.take(3_000_000), `piece ${i}: twice what a real page has on its way`);
  assert.equal(small.take(1), false);
  small.done(3_000_000);
  assert.ok(small.take(3_000_000), 'one went to OpenCam, so there is room');
  const big = new Intake();
  assert.ok(big.take(PIECES_BYTES_MOST - 10));
  assert.equal(big.take(11), false);
  assert.ok(big.take(10));
});

test('notes have a rate, and it comes back', () => {
  const rate = new Rate(3, 1000);
  assert.deepEqual([0, 1, 2, 3, 999].map((t) => rate.ok(t)), [true, true, true, false, false]);
  assert.ok(rate.ok(1001));
  assert.ok(rate.ok(1002));
});

test('a piece that is more than it said is read to its end and not kept', async () => {
  let read = 0;
  async function* parts(n: number) { for (let i = 0; i < n; i++) { read += 1; yield new Uint8Array(10); } }
  assert.equal((await readUpTo(parts(3), 30))?.length, 3);
  read = 0;
  assert.equal(await readUpTo(parts(500), 30), null);
  assert.equal(read, 500, 'to the end, or the next one waits behind it');
  assert.deepEqual(await readUpTo(parts(0), 0), [], 'the last piece of a recording has nothing in it, and is one');
  assert.equal(await readUpTo(parts(1), 0), null);
});
