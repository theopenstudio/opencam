// The call on a phone. Sideways, the shared screen fills the display and the people are small pictures
// on top of it. Upright, the people are above the screen. Two fingers zoom into the screen, a tap shows
// or hides the buttons, and a small picture can be dragged to any corner.
//
// All of it changes only what this guest sees.

import { around, corner, held, TWICE, WHOLE, type Corner, type Size, type Zoom } from '../core/zoom.ts';

const phone = matchMedia('(pointer: coarse) and (max-width: 599px), (pointer: coarse) and (max-height: 599px)');
const upright = matchMedia('(orientation: portrait)');

export const isPhone = (): boolean => phone.matches;

/** How long the buttons stay over the shared screen. */
const REST = 4000;
const TAP = 10;

const el = (id: string) => document.getElementById(id) as HTMLElement;

let zoom: Zoom = WHOLE;
let resting: ReturnType<typeof setTimeout> | null = null;
let busy = () => false;

const corners: { host: Corner; self: Corner } = { host: 'top-right', self: 'bottom-right' };

/** `changed`: turned, or no longer a phone. `open`: a sheet is open, so the buttons stay. */
export function wirePhone(on: { changed(): void; open(): boolean }): void {
  busy = on.open;
  const all = () => {
    document.body.classList.toggle('phone', phone.matches);
    zoomTo(WHOLE);
    on.changed();
    awake();
  };
  phone.addEventListener('change', all);
  upright.addEventListener('change', all);
  window.addEventListener('resize', () => zoomTo(zoom));
  wireZoom(el('shared'));
  for (const who of ['host', 'self'] as const) wireTile(who);
  el('whole').onclick = () => zoomTo(WHOLE);
  document.querySelector('.bar')!.addEventListener('click', awake);
  // Without this, iPhone Safari zooms the whole page.
  document.addEventListener('gesturestart', (event) => phone.matches && event.preventDefault());
  all();
}

// ---------------------------------------------------------------- The buttons

/** Sideways with a shared screen the buttons would cover it, so they leave by themselves. */
const covers = () => phone.matches && !upright.matches && el('stage').classList.contains('sharing');

export function awake(): void {
  if (resting) clearTimeout(resting);
  document.body.classList.remove('quiet');
  resting = covers() ? setTimeout(rest, REST) : null;
}

function rest(): void {
  if (!covers()) return;
  if (busy()) return awake();
  document.body.classList.add('quiet');
}

function tapped(): void {
  if (document.body.classList.contains('quiet')) awake();
  else rest();
}

// ---------------------------------------------------------------- Zoom

const sizeOf = (video: HTMLVideoElement): Size => ({ width: video.videoWidth, height: video.videoHeight });

function zoomTo(next: Zoom): void {
  const box = el('shared').getBoundingClientRect(), video = el('screen-video') as HTMLVideoElement;
  zoom = held(next, box, sizeOf(video));
  video.style.transform = zoom.scale === 1 ? '' : `translate(${zoom.x}px, ${zoom.y}px) scale(${zoom.scale})`;
  el('whole').hidden = zoom.scale === 1;
}

export function wholeScreen(): void {
  zoomTo(WHOLE);
}

function wireZoom(shared: HTMLElement): void {
  const fingers = new Map<number, { x: number; y: number }>();
  let moved = 0, most = 0, tap: ReturnType<typeof setTimeout> | null = null;
  const spot = (at: { x: number; y: number }) => {
    const box = shared.getBoundingClientRect();
    return { x: at.x - box.left - box.width / 2, y: at.y - box.top - box.height / 2 };
  };
  const shape = () => {
    const [a, b] = [...fingers.values()];
    return b ? { x: (a!.x + b.x) / 2, y: (a!.y + b.y) / 2, apart: Math.hypot(a!.x - b.x, a!.y - b.y) } : { ...a!, apart: 0 };
  };
  shared.addEventListener('pointerdown', (e) => {
    if (!phone.matches || fingers.size > 1 || (e.target as Element).closest('button')) return;
    if (!fingers.size) moved = most = 0;
    fingers.set(e.pointerId, { x: e.clientX, y: e.clientY });
    most = Math.max(most, fingers.size);
    shared.setPointerCapture(e.pointerId);
  });
  shared.addEventListener('pointermove', (e) => {
    const old = fingers.get(e.pointerId);
    if (!old) return;
    const before = shape();
    fingers.set(e.pointerId, { x: e.clientX, y: e.clientY });
    const now = shape();
    moved += Math.hypot(e.clientX - old.x, e.clientY - old.y);
    let next = { ...zoom, x: zoom.x + now.x - before.x, y: zoom.y + now.y - before.y };
    if (before.apart > 0 && now.apart > 0) next = around(next, now.apart / before.apart, spot(now));
    zoomTo(next);
  });
  const up = (e: PointerEvent) => {
    if (!fingers.delete(e.pointerId) || fingers.size || most > 1 || moved > TAP || e.type === 'pointercancel') return;
    // One tap is the buttons, two are the zoom, so the first one waits for the second.
    if (tap) {
      clearTimeout(tap);
      tap = null;
      zoomTo(zoom.scale > 1 ? WHOLE : around(zoom, TWICE, spot({ x: e.clientX, y: e.clientY })));
    } else {
      tap = setTimeout(() => {
        tap = null;
        tapped();
      }, 260);
    }
  };
  shared.addEventListener('pointerup', up);
  shared.addEventListener('pointercancel', up);
}

// ---------------------------------------------------------------- The small pictures

function tile(who: 'host' | 'self'): HTMLElement {
  return who === 'self' ? el('self') : document.querySelector<HTMLElement>('.tile.host')!;
}

function place(): void {
  for (const who of ['host', 'self'] as const) tile(who).dataset.corner = corners[who];
}

function wireTile(who: 'host' | 'self'): void {
  const box = tile(who), other = who === 'host' ? 'self' : 'host';
  let from: { x: number; y: number } | null = null;
  const small = () => phone.matches && getComputedStyle(box).getPropertyValue('--small').trim() === '1';
  place();
  box.addEventListener('pointerdown', (e) => {
    if (from || !small()) return;
    from = { x: e.clientX, y: e.clientY };
    box.setPointerCapture(e.pointerId);
    box.classList.add('held');
  });
  box.addEventListener('pointermove', (e) => {
    if (from) box.style.transform = `translate(${e.clientX - from.x}px, ${e.clientY - from.y}px)`;
  });
  const drop = (e: PointerEvent) => {
    if (!from) return;
    const moved = Math.hypot(e.clientX - from.x, e.clientY - from.y);
    from = null;
    const at = box.getBoundingClientRect(), stage = el('stage').getBoundingClientRect();
    box.classList.remove('held');
    box.style.transform = '';
    if (e.type === 'pointercancel') return;
    if (moved <= TAP) return tapped();
    const to = corner({ x: at.left + at.width / 2 - stage.left, y: at.top + at.height / 2 - stage.top }, stage);
    // Two never lie on each other: the other one takes the corner this one left.
    if (corners[other] === to) corners[other] = corners[who];
    corners[who] = to;
    place();
  };
  box.addEventListener('pointerup', drop);
  box.addEventListener('pointercancel', drop);
}
