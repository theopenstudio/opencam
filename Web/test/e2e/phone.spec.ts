// The guest page on a phone's display, in real Chrome that says it is a phone. It is not a phone: what
// iPhone Safari does with the camera, and when the phone locks, has to be tried on one.
// SHOTS=<folder> keeps pictures.

import { devices, expect, test, type Browser, type BrowserContext, type CDPSession, type Page } from '@playwright/test';
import { complete, guestLink, guestState, join, joinPieces, lastState, messages, openHost, probe, roomName, shareScreen, toPage, serverAsks, admit, openInvited, ask, waiting, letIn } from './pages.ts';

const PHONES = ['iPhone 15 Pro', 'Pixel 7'];

/** Every camera and mic the page opens, in `__taken`. */
const keepTaken = (page: Page) => page.addInitScript(() => {
    const real = navigator.mediaDevices.getUserMedia.bind(navigator.mediaDevices), taken: MediaStreamTrack[] = [];
    (window as any).__taken = taken;
    navigator.mediaDevices.getUserMedia = async (want) => {
      const stream = await real(want);
      taken.push(...stream.getTracks());
      return stream;
    };
  });

async function openPhone(browser: Browser, name: string, room: string, before?: (page: Page) => Promise<unknown>): Promise<{ page: Page; context: BrowserContext; touch: CDPSession; turn(sideways: boolean): Promise<void> }> {
  const { defaultBrowserType: _, ...phone } = devices[name]!;
  const context = await browser.newContext(phone), page = await context.newPage();
  await before?.(page);
  await keepTaken(page);
  await page.goto(guestLink(room, 'guest-1'));
  await expect(page.locator('#join')).toBeEnabled();
  const turn = (sideways: boolean) => page.setViewportSize(devices[sideways ? `${name} landscape` : name]!.viewport);
  return { page, context, touch: await context.newCDPSession(page), turn };
}

type Spot = { x: number; y: number };
const middle = async (page: Page, id: string): Promise<Spot> => {
  const b = (await page.locator(id).boundingBox())!;
  return { x: b.x + b.width / 2, y: b.y + b.height / 2 };
};

/** Fingers from one set of spots to another, in steps. */
async function drag(touch: CDPSession, from: Spot[], to: Spot[]): Promise<void> {
  const at = (t: number) => from.map((f, id) => ({ id, x: f.x + (to[id]!.x - f.x) * t, y: f.y + (to[id]!.y - f.y) * t }));
  await touch.send('Input.dispatchTouchEvent', { type: 'touchStart', touchPoints: at(0) });
  for (let i = 1; i <= 8; i++) await touch.send('Input.dispatchTouchEvent', { type: 'touchMove', touchPoints: at(i / 8) });
  await touch.send('Input.dispatchTouchEvent', { type: 'touchEnd', touchPoints: [] });
}

const scale = (page: Page) => page.evaluate(() => new DOMMatrix(getComputedStyle(document.querySelector('#screen-video')!).transform).a);

/** Everything is on the display: nothing sticks out at a side. */
async function fits(page: Page, ids: string[]): Promise<void> {
  const { width, height } = page.viewportSize()!;
  for (const id of ids) {
    const b = (await page.locator(id).boundingBox())!;
    expect(b, id).toBeTruthy();
    expect(b.x, id).toBeGreaterThanOrEqual(0);
    expect(b.y, id).toBeGreaterThanOrEqual(0);
    expect(b.x + b.width, id).toBeLessThanOrEqual(width + 0.5);
    expect(b.y + b.height, id).toBeLessThanOrEqual(height + 0.5);
  }
}

for (const name of PHONES) {
  const shot = async (page: Page, what: string) => {
    if (process.env.SHOTS) await page.screenshot({ path: `${process.env.SHOTS}/${name.split(' ')[0]!.toLowerCase()}-${what}.png` });
  };

  test(`${name}: the device check and the call fit, both ways round`, async ({ browser }) => {
    const room = roomName(), host = await openHost(browser, room);
    const { page, context, turn } = await openPhone(browser, name, room);
    // Camera, name and Join without scrolling. The lists of devices are one tap away.
    await fits(page, ['.preview', '#name', '#join']);
    await expect(page.locator('#camera')).toBeHidden();
    await shot(page, 'check');
    await page.tap('#picks-toggle');
    await expect(page.locator('#camera')).toBeVisible();
    await page.tap('#picks-toggle');
    await join(page);
    await expect.poll(async () => (await lastState(host.page))?.guests?.length).toBe(1);
    await expect(page.locator('#host-placeholder')).toBeHidden();
    await fits(page, ['.bar', '#self', '#rec']);
    await shot(page, 'call');

    await shareScreen(host.page);
    await expect(page.locator('#shared')).toBeVisible();
    await expect(page.locator('#grip')).toBeHidden();
    await fits(page, ['.bar', '#self', '.tile.host', '#shared']);
    // Upright: the people above, the screen under them, the buttons on none of them.
    const box = async (id: string) => (await page.locator(id).boundingBox())!;
    expect((await box('.tile.host')).y).toBeLessThan((await box('#shared')).y);
    expect((await box('#shared')).y + (await box('#shared')).height).toBeLessThanOrEqual((await box('.bar')).y);
    await expect.poll(() => page.evaluate(() => document.querySelector<HTMLVideoElement>('#screen-video')!.videoWidth), { timeout: 30_000 }).toBe(1600);
    await shot(page, 'screen-upright');

    // Sideways: the screen has the whole display.
    await turn(true);
    const { width, height } = page.viewportSize()!;
    await expect.poll(async () => { const b = await box('#shared'); return [b.width, b.height]; }).toEqual([width, height]);
    await fits(page, ['.bar', '#self', '.tile.host']);
    await shot(page, 'screen-sideways');
    await context.close();
    await host.context.close();
  });
}

test('on a phone the buttons leave the shared screen, and come back with a tap', async ({ browser }) => {
  const room = roomName(), host = await openHost(browser, room);
  const { page, context, turn } = await openPhone(browser, PHONES[0]!, room);
  await join(page);
  await shareScreen(host.page);
  await expect(page.locator('#shared')).toBeVisible();
  await turn(true);
  await expect(page.locator('.bar')).toBeVisible();
  await expect(page.locator('.bar')).toBeHidden({ timeout: 8000 });
  // That they are recorded, or not, always shows.
  await expect(page.locator('#rec')).toBeVisible();
  const at = await middle(page, '#shared');
  await page.touchscreen.tap(at.x, at.y);
  await expect(page.locator('.bar')).toBeVisible();
  // An open sheet keeps them.
  await page.tap('#view-toggle');
  await page.waitForTimeout(5000);
  await expect(page.locator('.bar')).toBeVisible();
  // Upright they cover nothing, and stay.
  await page.tap('#view-toggle');
  await turn(false);
  await page.waitForTimeout(5000);
  await expect(page.locator('.bar')).toBeVisible();
  await context.close();
  await host.context.close();
});

test('two fingers zoom into the shared screen on a phone, and nothing of it reaches the host', async ({ browser }) => {
  const room = roomName(), host = await openHost(browser, room);
  const { page, context, touch, turn } = await openPhone(browser, PHONES[0]!, room);
  await join(page);
  await shareScreen(host.page);
  await turn(true);
  await expect.poll(() => page.evaluate(() => document.querySelector<HTMLVideoElement>('#screen-video')!.videoWidth), { timeout: 30_000 }).toBe(1600);
  const m = await middle(page, '#shared'), told = await page.evaluate(() => 0).then(() => messages(host.page, 'note')).then((n) => n.length);
  await drag(touch, [{ x: m.x - 40, y: m.y }, { x: m.x + 40, y: m.y }], [{ x: m.x - 120, y: m.y }, { x: m.x + 120, y: m.y }]);
  expect(await scale(page)).toBeCloseTo(3, 1);
  // The page itself is not zoomed.
  expect(await page.evaluate(() => visualViewport!.scale)).toBe(1);
  // One finger moves it, up to its edge.
  await drag(touch, [m], [{ x: m.x + 900, y: m.y }]);
  const left = await page.evaluate(() => {
    const v = document.querySelector<HTMLVideoElement>('#screen-video')!, b = v.getBoundingClientRect(), k = b.height / v.videoHeight;
    return b.left + (b.width - v.videoWidth * k) / 2;
  });
  expect(Math.abs(left)).toBeLessThan(2);
  if (process.env.SHOTS) await page.screenshot({ path: `${process.env.SHOTS}/iphone-zoomed.png` });
  await page.tap('#whole');
  expect(await scale(page)).toBe(1);
  await expect(page.locator('#whole')).toBeHidden();
  // Two taps zoom in, and two more back.
  const twice = async () => { await page.touchscreen.tap(m.x, m.y); await page.touchscreen.tap(m.x, m.y); };
  await twice();
  expect(await scale(page)).toBeCloseTo(2.5, 1);
  await twice();
  expect(await scale(page)).toBe(1);
  // Turning the phone shows all of it again.
  await twice();
  await turn(false);
  await expect.poll(() => scale(page)).toBe(1);
  expect((await messages(host.page, 'note')).length).toBe(told);
  await context.close();
  await host.context.close();
});

test('on a phone the people can be moved and put away', async ({ browser }) => {
  const room = roomName(), host = await openHost(browser, room);
  const { page, context, touch, turn } = await openPhone(browser, PHONES[1]!, room);
  await join(page);
  const self = page.locator('#self'), them = page.locator('.tile.host');
  // In the call, like FaceTime: your own picture goes to the corner you leave it at.
  const { width, height } = page.viewportSize()!;
  await drag(touch, [await middle(page, '#self')], [{ x: 60, y: 160 }]);
  await expect(self).toHaveAttribute('data-corner', 'top-left');
  await fits(page, ['#self']);

  await shareScreen(host.page);
  await expect(page.locator('#shared')).toBeVisible();
  await turn(true);
  await expect(them).toHaveAttribute('data-corner', 'top-right');
  // Onto the other one: they change places, and never lie on each other.
  await drag(touch, [await middle(page, '#self')], [await middle(page, '.tile.host')]);
  await expect(self).toHaveAttribute('data-corner', 'top-right');
  await expect(them).toHaveAttribute('data-corner', 'top-left');

  await page.tap('#view-toggle');
  await expect(page.locator('#see-host')).toHaveText('Ariel');
  await page.tap('#see-host');
  await expect(them).toBeHidden();
  await page.tap('#see-self');
  await expect(self).toBeHidden();
  if (process.env.SHOTS) await page.screenshot({ path: `${process.env.SHOTS}/pixel-put-away.png` });
  // Putting your picture away turns nothing off: the host still sees you.
  expect((await lastState(host.page))?.guests?.[0]?.camera).not.toBe(false);
  expect(await page.evaluate(() => document.querySelector<HTMLVideoElement>('#self-video')!.srcObject !== null)).toBe(true);
  await turn(false);
  await expect(them).toBeHidden();
  expect((await page.locator('#shared').boundingBox())!.height).toBeGreaterThan(height * 0.7);
  expect(width).toBeLessThan(height);
  await page.tap('#see-host');
  await expect(them).toBeVisible();
  await context.close();
  await host.context.close();
});

/** A camera whose picture turns with the phone, as a real one does. Chrome's made-up camera never turns. */
async function turningCamera(page: Page): Promise<void> {
  await page.addInitScript(() => {
    const real = navigator.mediaDevices.getUserMedia.bind(navigator.mediaDevices);
    const upright = matchMedia('(orientation: portrait)');
    navigator.mediaDevices.getUserMedia = async (want) => {
      const stream = want?.audio ? await real({ audio: want.audio }) : new MediaStream();
      if (!want?.video) return stream;
      const canvas = document.createElement('canvas'), pen = canvas.getContext('2d')!;
      setInterval(() => {
        const [w, h] = upright.matches ? [720, 1280] : [1280, 720];
        if (canvas.width !== w) Object.assign(canvas, { width: w, height: h });
        pen.fillStyle = `hsl(${(Date.now() / 20) % 360} 60% 50%)`;
        pen.fillRect(0, 0, w, h);
      }, 33);
      stream.addTrack(canvas.captureStream(30).getVideoTracks()[0]!);
      return stream;
    };
  });
}

/** What the phone does to the page when it is locked, or another app is in front. */
const away = (page: Page, on: boolean) => page.evaluate((hidden) => {
  Object.defineProperty(document, 'hidden', { configurable: true, get: () => hidden });
  document.dispatchEvent(new Event('visibilitychange'));
}, on);

const pieces = async (host: Page, segment: number) => (await messages(host, 'full')).filter((m) => m.segment === segment);
const whole = (host: Page, segment: number) => expect.poll(async () => (await pieces(host, segment)).some((m) => m.final), { timeout: 30_000 }).toBe(true);

test('turning the phone while it records starts a new piece of the right shape', async ({ browser }) => {
  const room = roomName(), host = await openHost(browser, room);
  const { page, context, turn } = await openPhone(browser, PHONES[0]!, room, turningCamera);
  await join(page);
  await expect.poll(async () => (await lastState(host.page))?.guests?.length).toBe(1);
  // Their own picture put away: turning is still noticed.
  await page.tap('#view-toggle');
  await page.tap('#see-self');
  await toPage(host.page, { type: 'record', take: 'TURN', part: 0 });
  await expect.poll(async () => (await guestState(page)).recording?.segment).toBe(0);
  await page.waitForTimeout(3000);
  await turn(true);
  await expect.poll(async () => (await guestState(page)).recording?.segment).toBe(1);
  await page.waitForTimeout(3000);
  await toPage(host.page, { type: 'stop', take: 'TURN', part: 0 });
  await whole(host.page, 0);
  await whole(host.page, 1);
  const first = joinPieces(await pieces(host.page, 0), 'up.mp4'), second = joinPieces(await pieces(host.page, 1), 'side.mp4');
  expect(complete(first.seqs) && complete(second.seqs)).toBe(true);
  expect(probe(first.file)).toMatchObject({ video: 'h264', width: 720, height: 1280 });
  expect(probe(second.file)).toMatchObject({ video: 'h264', width: 1280, height: 720 });
  expect(probe(first.file).duration).toBeGreaterThan(2);
  expect(probe(second.file).duration).toBeGreaterThan(2);
  await context.close();
  await host.context.close();
});

test('a phone that was locked opens its camera and mic again and goes on recording', async ({ browser }) => {
  const room = roomName(), host = await openHost(browser, room);
  const { page, context } = await openPhone(browser, PHONES[1]!, room);
  // The tracks the page has, so the test can take them away as a phone does.
  await join(page);
  await expect.poll(async () => (await lastState(host.page))?.guests?.length).toBe(1);
  await page.tap('#mic-toggle');
  await toPage(host.page, { type: 'record', take: 'LOCK', part: 0 });
  await expect.poll(async () => (await guestState(page)).recording?.segment).toBe(0);
  await page.waitForTimeout(2500);
  await away(page, true);
  await page.evaluate(() => (window as any).__taken.forEach((t: MediaStreamTrack) => t.stop()));
  await expect.poll(async () => (await guestState(page)).recording).toBe(null);
  await away(page, false);
  await expect(page.locator('#banner-text')).toContainText('while you were away');
  await expect.poll(async () => (await guestState(page)).recording?.segment).toBeGreaterThan(0);
  // Whoever had the mic off still has it off.
  await expect(page.locator('#mic-toggle')).toHaveAttribute('aria-pressed', 'true');
  expect(await page.evaluate(() => (window as any).__taken.filter((t: MediaStreamTrack) => t.kind === 'audio' && t.readyState === 'live').every((t: MediaStreamTrack) => !t.enabled))).toBe(true);
  expect(await page.evaluate(() => (document.querySelector<HTMLVideoElement>('#self-video')!.srcObject as MediaStream).getVideoTracks()[0]!.readyState)).toBe('live');
  await page.waitForTimeout(2500);
  const last = (await guestState(page)).recording.segment as number;
  await toPage(host.page, { type: 'stop', take: 'LOCK', part: 0 });
  await whole(host.page, 0);
  await whole(host.page, last);
  expect(probe(joinPieces(await pieces(host.page, last), 'after.mp4').file).duration).toBeGreaterThan(1.5);

  // Stopped while the phone was away: coming back records nothing.
  await toPage(host.page, { type: 'record', take: 'LOCK', part: 1 });
  await expect.poll(async () => (await guestState(page)).recording?.part).toBe(1);
  await away(page, true);
  await page.evaluate(() => (window as any).__taken.forEach((t: MediaStreamTrack) => t.stop()));
  await expect.poll(async () => (await guestState(page)).recording).toBe(null);
  await toPage(host.page, { type: 'stop', take: 'LOCK', part: 1 });
  await page.waitForTimeout(500);
  await away(page, false);
  await page.waitForTimeout(3500);
  expect((await guestState(page)).recording).toBe(null);
  await context.close();
  await host.context.close();
});

/** All the phone's tracks are taken away, and the page is told, as a real phone does. */
const take = (page: Page) => page.evaluate(() => {
  for (const t of (window as any).__taken as MediaStreamTrack[]) {
    if (t.readyState === 'ended') continue;
    t.stop();
    t.dispatchEvent(new Event('ended'));
  }
});
const live = (page: Page) => page.evaluate(() => ((window as any).__taken as MediaStreamTrack[]).filter((t) => t.readyState === 'live').map((t) => [t.kind, t.enabled]).sort());

async function recordedPhone(browser: Browser, before?: (page: Page) => Promise<unknown>) {
  const room = roomName(), host = await openHost(browser, room);
  const { page, context } = await openPhone(browser, PHONES[0]!, room, before);
  await join(page);
  await expect.poll(async () => (await lastState(host.page))?.guests?.length).toBe(1);
  await toPage(host.page, { type: 'record', take: 'BACK', part: 0 });
  await expect.poll(async () => (await guestState(page)).recording?.segment).toBe(0);
  await page.waitForTimeout(1500);
  return { room, host, page, close: async () => { await context.close(); await host.context.close(); } };
}

test('after a lock the camera and mic are seen and heard again, in one new piece', async ({ browser }) => {
  const { host, page, close } = await recordedPhone(browser);
  await away(page, true);
  await take(page);
  await page.waitForTimeout(500);
  await away(page, false);
  await expect.poll(async () => (await guestState(page)).recording?.segment, { timeout: 10_000 }).toBeGreaterThan(0);
  await page.waitForTimeout(2500);
  expect(await live(page)).toEqual([['audio', true], ['video', true]]);
  expect((await guestState(page)).recording.segment).toBe(1);
  await expect.poll(async () => { const g = (await lastState(host.page))?.guests?.[0]; return [g?.camera, g?.mic]; }).toEqual([true, true]);
  await close();
});

test('a phone that was replaced by another device never records or films again', async ({ browser }) => {
  const { room, page, close } = await recordedPhone(browser);
  const other = await browser.newContext(), laptop = await other.newPage();
  await laptop.goto(guestLink(room, 'guest-1'));
  await join(laptop);
  await expect(page.locator('#message-title')).toHaveText('This call is open somewhere else');
  await expect.poll(() => live(page)).toEqual([]);
  await away(page, true);
  await take(page);
  await away(page, false);
  await page.waitForTimeout(4000);
  expect((await guestState(page)).recording).toBe(null);
  expect(await live(page)).toEqual([]);
  await other.close();
  await close();
});

/** While it is deaf, nothing the host says arrives. */
const deaf = (page: Page) => page.addInitScript(() => {
  const real = Object.getOwnPropertyDescriptor(RTCDataChannel.prototype, 'onmessage')!;
  Object.defineProperty(RTCDataChannel.prototype, 'onmessage', {
    configurable: true, get() { return real.get!.call(this); },
    set(heard) { real.set!.call(this, heard && ((e: MessageEvent) => { if (!(window as any).__deaf) heard.call(this, e); })); },
  });
});

test('a phone still recording after the host stopped finds out when it is back', async ({ browser }) => {
  const { host, page, close } = await recordedPhone(browser, deaf);
  await away(page, true);
  await page.evaluate(() => ((window as any).__deaf = true));
  await toPage(host.page, { type: 'stop', take: 'BACK', part: 0 });
  await page.waitForTimeout(500);
  await page.evaluate(() => ((window as any).__deaf = false));
  expect((await guestState(page)).recording).not.toBe(null);
  await away(page, false);
  await expect.poll(async () => (await guestState(page)).recording, { timeout: 12_000 }).toBe(null);
  await close();
});

test('a phone that missed the host stopping asks before it records again', async ({ browser }) => {
  const { host, page, close } = await recordedPhone(browser, deaf);
  await away(page, true);
  await page.evaluate(() => ((window as any).__deaf = true));
  await take(page);
  await toPage(host.page, { type: 'stop', take: 'BACK', part: 0 });
  await page.waitForTimeout(500);
  await page.evaluate(() => ((window as any).__deaf = false));
  await away(page, false);
  let ever = false;
  for (let i = 0; i < 30; i++) {
    ever ||= !!(await guestState(page)).recording;
    await page.waitForTimeout(150);
  }
  expect(ever).toBe(false);
  // The next part is recorded as always.
  await toPage(host.page, { type: 'record', take: 'BACK', part: 1 });
  await expect.poll(async () => (await guestState(page)).recording?.part).toBe(1);
  await close();
});

const slowCamera = (page: Page) => page.addInitScript(() => {
  const real = navigator.mediaDevices.getUserMedia.bind(navigator.mediaDevices);
  (window as any).__asked = 0;
  navigator.mediaDevices.getUserMedia = async (want) => {
    (window as any).__asked++;
    if ((window as any).__slow) await new Promise((resolve) => setTimeout(resolve, 2500));
    if ((window as any).__refuse && want?.audio) throw new DOMException('In use', 'NotReadableError');
    return real(want);
  };
});

test('leaving while the camera is being opened again leaves it off', async ({ browser }) => {
  const { page, close } = await recordedPhone(browser, slowCamera);
  await away(page, true);
  await take(page);
  const asked = await page.evaluate(() => { (window as any).__slow = true; return (window as any).__asked as number; });
  await away(page, false);
  await expect.poll(() => page.evaluate(() => (window as any).__asked)).toBeGreaterThan(asked);
  await page.tap('#leave');
  await expect(page.locator('#message-title')).toHaveText('You left the call');
  await page.waitForTimeout(6500);
  expect(await live(page)).toEqual([]);
  await close();
});

test('a mic that will not open again is said so, and a tap opens it', async ({ browser }) => {
  const { page, close } = await recordedPhone(browser, slowCamera);
  await away(page, true);
  await take(page);
  await page.evaluate(() => ((window as any).__refuse = true));
  await away(page, false);
  await expect(page.locator('#banner-text')).toHaveText('Your mic is still off. Tap to turn it on again.', { timeout: 10_000 });
  // The camera is recorded meanwhile.
  await expect.poll(async () => (await guestState(page)).recording?.segment).toBeGreaterThan(0);
  await page.evaluate(() => ((window as any).__refuse = false));
  await page.tap('#banner-action');
  await expect.poll(() => live(page)).toEqual([['audio', true], ['video', true]]);
  await expect.poll(async () => (await guestState(page)).recording?.segment).toBeGreaterThan(1);
  await close();
});

test('a camera and mic turned off before joining are never on in the call, not for a moment', async ({ browser }) => {
  const room = roomName(), host = await openHost(browser, room);
  const { page, context } = await openPhone(browser, PHONES[1]!, room);
  for (const kind of ['mic', 'camera']) await page.locator(`#lobby [data-switch="${kind}"]`).click();
  await page.evaluate(() => {
    const real = Object.getOwnPropertyDescriptor(MediaStreamTrack.prototype, 'enabled')!;
    (window as any).__on = [];
    Object.defineProperty(MediaStreamTrack.prototype, 'enabled', {
      configurable: true, get() { return real.get!.call(this); },
      set(on) {
        real.set!.call(this, on);
        // LiveKit turns it on and off again within one step, before it sends anything. Longer than that counts.
        if (on && ((window as any).__taken as MediaStreamTrack[]).includes(this)) setTimeout(() => real.get!.call(this) && (window as any).__on.push(this.kind), 0);
      },
    });
  });
  await join(page);
  await expect.poll(async () => { const g = (await lastState(host.page))?.guests?.[0]; return [g?.camera, g?.mic]; }).toEqual([false, false]);
  await page.waitForTimeout(1500);
  expect(await page.evaluate(() => (window as any).__on)).toEqual([]);
  expect(await live(page)).toEqual([['audio', false], ['video', false]]);
  await context.close();
  await host.context.close();
});

test('a recorder that gives nothing is noticed, tried again, and never keeps the page waiting', async ({ browser }) => {
  const { host, page, close } = await recordedPhone(browser, (page) => page.addInitScript(() => {
    // As in iPhone Safari with a mic that says nothing: it starts, hands over nothing, and doesn't answer a stop.
    const Real = MediaRecorder;
    (window as any).MediaRecorder = class extends EventTarget {
      static isTypeSupported = (type: string) => Real.isTypeSupported(type);
      onstart: any; ondataavailable: any; onstop: any; onerror: any; state = 'inactive'; mimeType = '';
      real: MediaRecorder | null = null;
      constructor(stream: MediaStream, options: MediaRecorderOptions) {
        super();
        if (!(window as any).__silent) return new Real(stream, options) as any;
      }
      start() { this.state = 'recording'; setTimeout(() => this.onstart?.(), 0); }
      stop() { this.state = 'inactive'; }
    };
    (window as any).__silent = true;
  }));
  await expect(page.locator('#banner-text')).toContainText("Your phone isn't recording you", { timeout: 40_000 });
  expect((await guestState(page)).recording.segment).toBe(1);
  await expect(page.locator('#rec-text')).toHaveText('Recording the call');
  await page.evaluate(() => ((window as any).__silent = false));
  await page.tap('#banner-action');
  await expect.poll(async () => (await guestState(page)).progress.sent, { timeout: 20_000 }).toBeGreaterThan(10_000);
  await expect(page.locator('#rec')).toHaveClass(/on/);
  const last = (await guestState(page)).recording.segment as number;
  await toPage(host.page, { type: 'stop', take: 'BACK', part: 0 });
  await whole(host.page, last);
  await expect(page.locator('#rec')).not.toHaveClass(/on/);
  await close();
});

test('a camera turned on while the call takes it in is on in the call', async ({ browser }) => {
  const room = roomName(), host = await openHost(browser, room);
  const { page, context } = await openPhone(browser, PHONES[1]!, room, (page) => page.addInitScript(() => {
    // Turned on as it goes out, which takes a while here.
    const add = RTCPeerConnection.prototype.addTransceiver, set = RTCPeerConnection.prototype.setLocalDescription;
    RTCPeerConnection.prototype.addTransceiver = function (what: any, ...rest: any[]) {
      if (what?.kind === 'video' && !(window as any).__switched) {
        (window as any).__switched = true;
        setTimeout(() => document.querySelector<HTMLButtonElement>('#lobby [data-switch="camera"]')!.click(), 200);
      }
      return (add as any).call(this, what, ...rest);
    };
    RTCPeerConnection.prototype.setLocalDescription = async function (...args: any[]) {
      await new Promise((resolve) => setTimeout(resolve, 700));
      return (set as any).apply(this, args);
    };
  }));
  await page.locator('#lobby [data-switch="camera"]').click();
  await join(page);
  await expect(page.locator('#cam-toggle')).toHaveAttribute('aria-pressed', 'false');
  await expect.poll(async () => (await lastState(host.page))?.guests?.[0]?.camera).toBe(true);
  await context.close();
  await host.context.close();
});

test('a phone back without a connection records in a new piece once it is in the call again', async ({ browser }) => {
  const { host, page, close } = await recordedPhone(browser, (page) => page.addInitScript(() => {
    const later = window.setTimeout.bind(window);
    const Real = WebSocket, open: WebSocket[] = [], calls: RTCPeerConnection[] = [], Call = RTCPeerConnection;
    (window as any).WebSocket = class extends Real { constructor(url: string, protocols?: string[]) { super((window as any).__cut ? 'ws://127.0.0.1:9' : url, protocols); open.push(this); } };
    (window as any).RTCPeerConnection = class extends Call { constructor(...args: any[]) { super(...args); calls.push(this); } };
    (window as any).__drop = () => { (window as any).__cut = (window as any).__fast = true; later(() => ((window as any).__fast = false), 4000); open.forEach((s) => s.close()); calls.forEach((c) => c.close()); };
    // Giving up on a connection takes the better part of a minute. Not here.
    (window as any).setTimeout = (run: any, ms = 0, ...rest: any[]) => later(run, (window as any).__fast ? Math.min(ms, 100) : ms, ...rest);
  }));
  await away(page, true);
  // Only the camera is taken, and the call drops.
  await page.evaluate(() => {
    const t = ((window as any).__taken as MediaStreamTrack[]).find((t) => t.kind === 'video' && t.readyState === 'live')!;
    t.stop();
    t.dispatchEvent(new Event('ended'));
  });
  await page.evaluate(() => (window as any).__drop());
  await page.waitForTimeout(4500);
  await away(page, false);
  await page.waitForTimeout(2500);
  await page.evaluate(() => ((window as any).__cut = false));
  await expect.poll(async () => (await guestState(page)).recording?.segment, { timeout: 40_000 }).toBeGreaterThan(0);
  await page.waitForTimeout(2500);
  const last = (await guestState(page)).recording.segment as number;
  await toPage(host.page, { type: 'stop', take: 'BACK', part: 0 });
  await whole(host.page, last);
  expect(probe(joinPieces(await pieces(host.page, last), 'after-drop.mp4').file)).toMatchObject({ video: 'h264', audio: 'aac' });
  await close();
});

test('a call that never takes the new camera does not hold up the recording', async ({ browser }) => {
  const { host, page, close } = await recordedPhone(browser, (page) => page.addInitScript(() => {
    // What a browser does when the connection closes in the middle of it.
    const real = RTCRtpSender.prototype.replaceTrack;
    RTCRtpSender.prototype.replaceTrack = function (track) { return (window as any).__hangs && track ? new Promise(() => undefined) : real.call(this, track); };
  }));
  await away(page, true);
  await take(page);
  await page.evaluate(() => ((window as any).__hangs = true));
  await away(page, false);
  await expect.poll(async () => (await guestState(page)).recording?.segment, { timeout: 15_000 }).toBeGreaterThan(0);
  expect(await live(page)).toEqual([['audio', true], ['video', true]]);
  // The host sees the new camera, too.
  await expect.poll(() => host.page.evaluate(async () => {
    const video = [...document.querySelectorAll('video')].find((v) => v.srcObject && v.videoWidth > 0 && !v.closest('[hidden]'));
    const at = video?.currentTime ?? 0;
    await new Promise((resolve) => setTimeout(resolve, 700));
    return !!video && video.currentTime > at;
  }), { timeout: 15_000 }).toBe(true);
  await expect.poll(async () => { const g = (await lastState(host.page))?.guests?.[0]; return [g?.camera, g?.mic]; }).toEqual([true, true]);
  await close();
});

/** `full`: only what is new is refused. Otherwise a private window of Safari, which keeps no movie at all. */
const noRoom = (page: Page, full: boolean) => page.addInitScript((full: boolean) => {
  const real = IDBObjectStore.prototype.put;
  IDBObjectStore.prototype.put = function (value: any, key?: IDBValidKey) {
    const request = real.call(this, value, key);
    if (value instanceof Blob && (!full || localStorage.getItem('full'))) request.addEventListener('success', () => this.transaction.abort());
    return request;
  };
}, full);

test('a private window that keeps nothing still records, and does not blame the space', async ({ browser }) => {
  const { host, page, close } = await recordedPhone(browser, (page) => noRoom(page, false));
  await expect.poll(async () => (await guestState(page)).progress.sent).toBeGreaterThan(10_000);
  await expect(page.locator('#banner')).toBeHidden();
  await toPage(host.page, { type: 'stop', take: 'BACK', part: 0 });
  await whole(host.page, 0);
  await close();
});

test('a full browser still sends what an earlier visit left in it', async ({ browser }) => {
  const { room, host, page, close } = await recordedPhone(browser, (page) => noRoom(page, true));
  await host.context.close();
  await expect.poll(async () => (await guestState(page)).progress.chunks, { timeout: 30_000 }).toBeGreaterThan(1);
  await page.evaluate(() => localStorage.setItem('full', '1'));
  page.on('dialog', (dialog) => void dialog.accept());
  await page.reload();
  const back = await openHost(browser, room);
  await join(page);
  await expect.poll(async () => (await messages(back.page, 'full')).length, { timeout: 30_000 }).toBeGreaterThan(1);
  await back.context.close();
  await close().catch(() => undefined);
});

/** Invited, let in and recorded, on a phone or at a computer. */
async function invitedPhone(browser: Browser, like = devices[PHONES[0]!]!) {
  const room = roomName(), host = await openHost(browser, room, { lets: [] });
  const { defaultBrowserType: _, ...phone } = like;
  const { page, context } = await openInvited(browser, room, 'guest-sam', 'sam@example.com', phone, keepTaken);
  await ask(page, 'sam@example.com');
  const letThemIn = async () => {
    await letIn(host.page, [{ guest: 'guest-sam', visit: (await waiting(host.page))[0].visit }]);
    await admit(room, 'guest-sam');
  };
  await expect.poll(async () => (await waiting(host.page)).length).toBe(1);
  await letThemIn();
  await expect.poll(async () => (await lastState(host.page))?.guests?.[0]?.canRecord).toBe(true);
  await toPage(host.page, { type: 'record', take: 'DOOR', part: 0 });
  await expect.poll(async () => (await messages(host.page, 'full')).length).toBeGreaterThan(1);
  return { room, host, page, letThemIn, close: async () => { await context.close(); await host.context.close(); } };
}

test('after a long lock a phone records on while it waits at the door, and all of it comes after Let in', async ({ browser }) => {
  const { room, host, page, letThemIn, close } = await invitedPhone(browser);
  await away(page, true);
  await take(page);
  await serverAsks('RemoveParticipant', room, { identity: 'guest-sam' });
  await away(page, false);
  await expect.poll(async () => (await waiting(host.page)).length).toBe(1);
  await expect.poll(async () => (await guestState(page)).recording?.segment).toBeGreaterThan(0);
  expect(await live(page)).toEqual([['audio', true], ['video', true]]);
  const segment = (await guestState(page)).recording.segment, had = (await messages(host.page, 'full')).length;
  // Longer than any other message stays.
  await page.waitForTimeout(9000);
  await expect(page.locator('#banner-text')).toHaveText('Waiting for Ariel to let you in again. You are still being recorded.');
  await expect(page.locator('#banner')).toBeVisible();
  await expect(page.locator('#rec')).toBeVisible();
  await expect(page.locator('#rec-text')).toHaveText('Recording');
  expect((await messages(host.page, 'full')).length).toBe(had);
  await letThemIn();
  await expect(page.locator('#banner')).toBeHidden();
  await toPage(host.page, { type: 'stop', take: 'DOOR', part: 0 });
  const mine = async () => (await messages(host.page, 'full')).filter((m) => m.segment === segment);
  await expect.poll(async () => (await mine()).some((m) => m.final), { timeout: 30_000 }).toBe(true);
  await expect.poll(async () => (await guestState(page)).progress.chunks, { timeout: 30_000 }).toBe(0);
  const all = joinPieces(await mine(), 'door.mp4');
  expect(complete(all.seqs)).toBe(true);
  expect(probe(all.file).duration).toBeGreaterThan(8);
  await close();
});

test('what somebody who leaves at the door recorded is kept in their browser, and sent when they are let in another time', async ({ browser }) => {
  const { room, host, page, letThemIn, close } = await invitedPhone(browser);
  await serverAsks('RemoveParticipant', room, { identity: 'guest-sam' });
  await expect.poll(async () => (await waiting(host.page)).length).toBe(1);
  await page.waitForTimeout(3000);
  await page.tap('#leave');
  await expect(page.locator('#leave')).toHaveText('Sure?');
  await page.tap('#leave');
  await expect(page.locator('#message-title')).toHaveText('You left the call');
  await expect.poll(async () => (await guestState(page)).progress.chunks).toBeGreaterThan(0);
  // Nothing goes out at the door, and the page says so. It is on the disk of this browser, for another day.
  await expect(page.locator('#message-send')).toContainText("isn't with Ariel yet. It is kept in this browser, and is sent once Ariel lets you in again.");
  const had = (await messages(host.page, 'full')).length;
  expect(await live(page)).toEqual([]);
  await page.waitForTimeout(3000);
  expect((await messages(host.page, 'full')).length).toBe(had);
  page.on('dialog', (dialog) => void dialog.accept());
  await page.reload();
  await ask(page, 'sam@example.com');
  await expect.poll(async () => (await waiting(host.page)).length).toBe(1);
  await expect.poll(async () => (await guestState(page)).progress.chunks).toBeGreaterThan(0);
  expect((await messages(host.page, 'full')).length).toBe(had);
  await toPage(host.page, { type: 'stop', take: 'DOOR', part: 0 });
  await letThemIn();
  await expect.poll(async () => (await guestState(page)).progress.chunks, { timeout: 30_000 }).toBe(0);
  expect((await messages(host.page, 'full')).some((m) => m.final)).toBe(true);
  await close();
});

test('somebody who left at the door and kept the page open sends the rest after Let in, with the camera off', async ({ browser }) => {
  const { room, host, page, letThemIn, close } = await invitedPhone(browser);
  await serverAsks('RemoveParticipant', room, { identity: 'guest-sam' });
  await expect.poll(async () => (await waiting(host.page)).length).toBe(1);
  await page.waitForTimeout(3000);
  await page.tap('#leave');
  await page.tap('#leave');
  await expect(page.locator('#message-title')).toHaveText('You left the call');
  await letThemIn();
  await expect.poll(async () => (await guestState(page)).progress.chunks, { timeout: 30_000 }).toBe(0);
  await expect(page.locator('#message-send')).toHaveText('Your recording is sent. You can close this page.');
  expect(await live(page)).toEqual([]);
  expect((await guestState(page)).recording).toBe(null);
  await close();
});

test('a part the host stopped while the last one was still closing is not recorded', async ({ browser }) => {
  const { host, page, close } = await recordedPhone(browser, async (page) => {
    await deaf(page);
    await page.addInitScript(() => {
      const real = MediaRecorder.prototype.stop;
      MediaRecorder.prototype.stop = function () { (window as any).__closing = true; setTimeout(() => real.call(this), 2000); };
    });
  });
  // The end of the first part never arrives. The next part does, so the first one is closed only then.
  await page.evaluate(() => ((window as any).__deaf = true));
  await toPage(host.page, { type: 'record', take: 'BACK', part: 1 });
  await page.waitForTimeout(1000);
  await page.evaluate(() => ((window as any).__deaf = false));
  await expect.poll(() => page.evaluate(() => (window as any).__closing), { timeout: 30_000 }).toBe(true);
  await toPage(host.page, { type: 'stop', take: 'BACK', part: 1 });
  await page.waitForTimeout(4000);
  expect((await guestState(page)).recording).toBe(null);
  await close();
});

test('staying after "Leave site?" keeps the call, and really going is seen at once', async ({ browser }) => {
  const { host, page, close } = await invitedPhone(browser, devices['Desktop Chrome']);
  await page.evaluate(() => window.dispatchEvent(new Event('beforeunload', { cancelable: true })));
  await page.waitForTimeout(1500);
  expect((await guestState(page)).connected).toBe(true);
  await expect.poll(async () => (await guestState(page)).recording?.segment).toBe(1);
  expect(await live(page)).toEqual([['audio', true], ['video', true]]);
  page.on('dialog', (d) => void d.accept());
  await page.goto('about:blank');
  await expect.poll(async () => (await lastState(host.page))?.guests?.length, { timeout: 5000 }).toBe(0);
  await close();
});
