import assert from 'node:assert/strict';
import { test } from 'node:test';
import { around, corner, fitted, held, MOST, WHOLE } from '../../src/core/zoom.ts';

const box = { width: 800, height: 400 }, wide = { width: 1600, height: 900 };

test('the whole picture shows, with bars where it is not as wide as the phone', () => {
  assert.deepEqual(fitted(box, { width: 1600, height: 800 }), box);
  assert.equal(Math.round(fitted(box, wide).width), 711);
  assert.deepEqual(fitted(box, { width: 0, height: 0 }), box);
});

test('zooming keeps the spot between the fingers where it is', () => {
  const at = { x: 100, y: -50 }, zoom = around(WHOLE, 2, at);
  // A spot of the picture is at spot * scale + move. Before, it was at `at`.
  assert.equal(at.x * zoom.scale + zoom.x, at.x);
  assert.equal(at.y * zoom.scale + zoom.y, at.y);
  const more = around(zoom, 1.5, at);
  assert.equal(at.x * more.scale + more.x, at.x);
});

test('the picture never leaves its box, and never gets smaller than whole', () => {
  assert.deepEqual(held({ scale: 0.4, x: 300, y: 20 }, box, wide), WHOLE);
  const far = held({ scale: 2, x: 9999, y: -9999 }, box, wide);
  assert.equal(Math.round(far.x), Math.round((711.11 * 2 - 800) / 2));
  assert.equal(far.y, -200);
  assert.equal(held({ scale: 50, x: 0, y: 0 }, box, wide).scale, MOST);
  // Still narrower than the box: it stays in the middle.
  assert.equal(held({ scale: 1.1, x: 40, y: 0 }, box, wide).x, 0);
});

test('a small picture goes to the nearest corner', () => {
  assert.equal(corner({ x: 10, y: 10 }, box), 'top-left');
  assert.equal(corner({ x: 700, y: 390 }, box), 'bottom-right');
});
