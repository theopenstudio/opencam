import assert from 'node:assert/strict';
import { test } from 'node:test';
import { Quality, type Heard } from '../../src/core/quality.ts';

/** One reading every two seconds. Returns when `weak` changed, in seconds. */
function run(q: Quality, from: number, seconds: number, each: (n: number) => Partial<Heard>): number[] {
  const out: number[] = [];
  for (let t = from; t <= from + seconds; t += 2) {
    const n = t / 2;
    if (q.add(t * 1000, { word: 'good', received: 100 * n, lost: 0, fps: 30, ...each(n) })) out.push(t);
  }
  return out;
}

test('poor alone, with everything arriving, is not a weak connection', () => {
  const q = new Quality();
  assert.deepEqual(run(q, 0, 120, () => ({ word: 'poor' })), []);
  assert.equal(q.weak, false);
});

test('packets missing are said after a while, and taken back after a while', () => {
  const q = new Quality();
  const bad = run(q, 0, 30, (n) => ({ word: 'poor', lost: 10 * n }));
  assert.equal(bad.length, 1);
  assert.ok(bad[0] >= 8 && bad[0] <= 12, String(bad));
  assert.equal(q.weak, true);
  const good = run(q, 32, 30, () => ({ word: 'good', lost: 150 }));
  assert.equal(good.length, 1);
  assert.ok(good[0] <= 38, String(good));
  assert.equal(q.weak, false);
});

test('a short stumble is not said', () => {
  const q = new Quality();
  assert.deepEqual(run(q, 0, 40, (n) => (n % 5 < 2 ? { word: 'poor', fps: 3 } : {})), []);
});

test('hardly any pictures, or a line that is lost, is weak', () => {
  for (const one of [{ word: 'poor', fps: 4 }, { word: 'lost' }]) {
    const q = new Quality();
    assert.equal(run(q, 0, 20, () => one).length, 1);
    assert.equal(q.weak, true);
  }
  const off = new Quality();
  assert.deepEqual(run(off, 0, 20, () => ({ word: 'poor', fps: null })), [], 'no camera on');
});
