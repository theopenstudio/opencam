import assert from 'node:assert/strict';
import { test } from 'node:test';
import { ClockEstimate } from '../../src/core/clock.ts';

test("the guest's clock is found from a round trip", () => {
  const clock = new ClockEstimate();
  assert.equal(clock.toHost(100), null);
  // The guest's clock is 490 ms behind. The answer took 10 ms each way.
  clock.add(1000, 1010 - 490, 1020);
  assert.deepEqual(clock.best, { offset: 490, error: 10, at: 1020 });
  assert.deepEqual(clock.toHost(600), { at: 1090, error: 10 });
});

test('the quickest round trip wins', () => {
  const clock = new ClockEstimate();
  clock.add(1000, 520, 1100); // slow: 50 ms either way
  clock.add(2000, 1510, 2020); // quick
  clock.add(3000, 2540, 3150);
  assert.equal(clock.best!.error, 10);
  assert.equal(clock.best!.offset, 500);
});

test('old answers are forgotten, as clocks drift', () => {
  const clock = new ClockEstimate(60_000, 30);
  clock.add(0, 0, 2); // quick, but old
  clock.add(70_000, 69_000, 70_040);
  assert.equal(clock.count, 1);
  assert.equal(clock.best!.error, 20);
});

test('an answer that came before the question is ignored', () => {
  const clock = new ClockEstimate();
  assert.equal(clock.add(1000, 5, 999), null);
  assert.equal(clock.add(1000, Number.NaN, 1010), null);
  assert.equal(clock.count, 0);
});
