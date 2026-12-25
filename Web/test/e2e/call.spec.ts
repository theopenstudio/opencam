// A host page and a guest page in real Chrome, on a LiveKit server on this computer.
// The host page's bridge to OpenCam is played by the test: it keeps every message and answers each
// piece of the guest's recording at once, as OpenCam does once the piece is on its disk.

import { expect, test, type Browser, type BrowserContext, type Page } from '@playwright/test';
import { execFileSync } from 'node:child_process';
import { randomBytes } from 'node:crypto';
import { mkdtempSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join as joinPath } from 'node:path';
import { makeCode } from '../../src/server/invite.ts';
import { emailCheck, emailProof } from '../../src/core/email.ts';
import { token } from '../token.ts';

const SERVER = 'ws://127.0.0.1:7880';
const BASE = 'http://127.0.0.1:4173';

type Message = Record<string, any> & { type: string };

let counter = 0;
function roomName(): string {
  return `oc-test-${Date.now().toString(16)}-${counter++}`;
}

async function openHost(browser: Browser, room: string, options: { ack?: boolean; lets?: string[] } = {}): Promise<{ page: Page; context: BrowserContext }> {
  const context = await browser.newContext();
  const page = await context.newPage();
  await page.addInitScript((ack: boolean) => {
    const w = window as any;
    w.__toApp = [];
    w.webkit = {
      messageHandlers: {
        opencam: {
          postMessage(message: any) {
            w.__toApp.push(message);
            if (ack && message.type === 'full') setTimeout(() => w.opencam.receive({ type: 'ack', guest: message.guest, key: message.key }), 5);
          },
        },
      },
    };
  }, options.ack ?? true);
  await page.goto(`${BASE}/host/`);
  await page.waitForFunction(() => (window as any).__toApp.some((m: Message) => m.type === 'ready'));
  // OpenCam's part: a click on Let in for each visit of these guests.
  await page.evaluate((names) => {
    let last = '';
    setInterval(() => {
      const state = (window as any).__toApp.filter((m: any) => m.type === 'state').at(-1);
      const guests = [...(state?.guests ?? []), ...(state?.waiting ?? [])].filter((g: any) => names.includes(g.identity)).map((g: any) => ({ guest: g.identity, visit: g.visit }));
      if (JSON.stringify(guests) === last) return;
      last = JSON.stringify(guests);
      (window as any).opencam.receive({ type: 'let', guests });
    }, 50);
  }, options.lets ?? ['guest-1', 'guest-2', 'guest-sam', 'guest-lee']);
  await toPage(page, {
    type: 'connect',
    url: SERVER,
    token: token({ identity: 'host', room, name: 'Ariel' }),
    camera: { kind: 'device', width: 1280, height: 720, fps: 30 },
    mic: {},
  });
  await expect.poll(() => lastState(page).then((s) => s?.room)).toBe('connected');
  return { page, context };
}

function guestLink(room: string, identity: string, options: { ttl?: number } = {}): string {
  const params = new URLSearchParams({ v: '1', u: SERVER, t: token({ identity, room, canUpdateOwnMetadata: true, ttl: options.ttl }), h: 'Ariel' });
  return `${BASE}/guest/#${params}`;
}

async function openGuest(browser: Browser, room: string, identity = 'guest-1'): Promise<{ page: Page; context: BrowserContext }> {
  const context = await browser.newContext();
  const page = await context.newPage();
  await page.goto(guestLink(room, identity));
  await join(page);
  return { page, context };
}

async function join(page: Page): Promise<void> {
  await expect(page.locator('#lobby')).toBeVisible();
  await page.fill('#name', 'Sam');
  await expect(page.locator('#join')).toBeEnabled();
  await page.click('#join');
  await expect(page.locator('#call')).toBeVisible();
}

function toPage(page: Page, message: Message): Promise<void> {
  return page.evaluate((m) => (window as any).opencam.receive(m), message);
}

function messages(page: Page, type: string): Promise<Message[]> {
  return page.evaluate((t) => (window as any).__toApp.filter((m: Message) => m.type === t), type);
}

async function lastState(page: Page): Promise<Message | undefined> {
  const states = await messages(page, 'state');
  return states[states.length - 1];
}

function guestState(page: Page): Promise<any> {
  return page.evaluate(() => (window as any).__guest.state);
}

/** Joins the pieces of one segment, in order, into a file. */
function joinPieces(pieces: Message[], name: string): { file: string; seqs: number[]; final: boolean } {
  const sorted = [...pieces].sort((a, b) => a.seq - b.seq);
  const seen = new Map<number, Message>();
  for (const p of sorted) seen.set(p.seq, p);
  const unique = [...seen.values()];
  const dir = mkdtempSync(joinPath(tmpdir(), 'oc-call-'));
  const file = joinPath(dir, name);
  writeFileSync(file, Buffer.concat(unique.map((p) => Buffer.from(p.data, 'base64'))));
  return { file, seqs: unique.map((p) => p.seq), final: unique.some((p) => p.final) };
}

function probe(file: string): { duration: number; video?: string; audio?: string; width?: number; height?: number } {
  const out = execFileSync('ffprobe', ['-v', 'error', '-show_entries', 'format=duration:stream=codec_type,codec_name,width,height', '-of', 'json', file], { encoding: 'utf8' });
  const json = JSON.parse(out);
  const video = json.streams.find((s: any) => s.codec_type === 'video');
  const audio = json.streams.find((s: any) => s.codec_type === 'audio');
  return { duration: Number(json.format.duration), video: video?.codec_name, audio: audio?.codec_name, width: video?.width, height: video?.height };
}

/** Every number from 0 to the last, once. */
function complete(seqs: number[]): boolean {
  return seqs.every((s, i) => s === i);
}

test('chat goes to everyone, or to one', async ({ browser }) => {
  const room = roomName();
  const host = await openHost(browser, room);
  const sam = await openGuest(browser, room, 'guest-sam');
  const lee = await openGuest(browser, room, 'guest-lee');
  await expect.poll(async () => (await lastState(host.page))?.guests?.length).toBe(2);
  const said = async (page: Page) => (await page.locator('#chat-list li').allInnerTexts()).map((t) => t.replace(/\n+/g, '\n'));

  await sam.page.click('#chat-toggle');
  await sam.page.fill('#chat-text', '<b>Two</b> minutes left');
  await sam.page.keyboard.press('Enter');
  await sam.page.click('#chat-host');
  await sam.page.fill('#chat-text', 'Just for you');
  await sam.page.click('#chat-form button');
  await expect.poll(() => messages(host.page, 'chat')).toEqual([
    { type: 'chat', guest: 'guest-sam', to: 'all', text: '<b>Two</b> minutes left' },
    { type: 'chat', guest: 'guest-sam', to: 'host', text: 'Just for you' },
  ]);
  expect(await said(sam.page)).toEqual(['You\n<b>Two</b> minutes left', 'You, only to Ariel\nJust for you']);
  // OpenCam passes it on, not to whoever wrote it.
  await toPage(host.page, { type: 'chat', to: null, but: 'guest-sam', name: 'Sam', text: '<b>Two</b> minutes left' });
  await toPage(host.page, { type: 'chat', to: 'guest-lee', name: 'Ariel', text: 'Your turn' });
  await expect(lee.page.locator('#chat-count')).toHaveText('2');
  expect(await said(sam.page)).toHaveLength(2);
  await lee.page.click('#chat-toggle');
  await expect(lee.page.locator('#chat-count')).toBeHidden();
  expect(await said(lee.page)).toEqual(['Sam\n<b>Two</b> minutes left', 'Ariel, only to you\nYour turn']);
  if (process.env.SHOTS) await lee.page.screenshot({ path: `${process.env.SHOTS}/guest-chat.png` });
  await Promise.all([host, sam, lee].map((p) => p.context.close()));
});

test('a reaction shows to everyone, and only known ones do', async ({ browser }) => {
  const room = roomName();
  const host = await openHost(browser, room);
  const sam = await openGuest(browser, room, 'guest-sam');
  const lee = await openGuest(browser, room, 'guest-lee');
  await expect.poll(async () => (await lastState(host.page))?.guests?.length).toBe(2);
  await sam.page.click('#react-toggle');
  await expect(sam.page.locator('#reactions button')).toHaveCount(6);
  await sam.page.click('#reactions button >> nth=1');
  await expect(sam.page.locator('#air span')).toHaveText('👏');
  if (process.env.SHOTS) await sam.page.screenshot({ path: `${process.env.SHOTS}/guest-react.png` });
  await expect.poll(() => messages(host.page, 'react')).toEqual([{ type: 'react', guest: 'guest-sam', emoji: '👏' }]);
  await toPage(host.page, { type: 'react', emoji: '<b>', but: 'guest-sam' });
  await toPage(host.page, { type: 'react', emoji: '🎉', but: 'guest-sam' });
  await expect(lee.page.locator('#air span')).toHaveText('🎉');
  await expect(lee.page.locator('#air span')).toHaveCount(0, { timeout: 5000 });
  await Promise.all([host, sam, lee].map((p) => p.context.close()));
});

test("the host turns one guest down, and everyone's mic off", async ({ browser }) => {
  const room = roomName();
  const host = await openHost(browser, room);
  const sam = await openGuest(browser, room, 'guest-sam');
  const lee = await openGuest(browser, room, 'guest-lee');
  // The pretend mics beep, each at its own moment.
  for (const id of ['guest-sam', 'guest-lee']) {
    await expect.poll(async () => Math.max(0, ...(await messages(host.page, 'levels')).map((m: any) => m.levels[id] ?? 0)), { timeout: 15_000 }).toBeGreaterThan(0.01);
  }
  await expect.poll(() => host.page.locator('audio').count()).toBe(2);
  const volumes = () => host.page.evaluate(() => [...document.querySelectorAll('audio')].map((a) => a.volume).sort());
  await toPage(host.page, { type: 'volume', value: 0.25, guest: 'guest-sam' });
  await expect.poll(volumes).toEqual([0.25, 1]);
  await toPage(host.page, { type: 'volume', value: 0.5 });
  await expect.poll(volumes).toEqual([0.125, 0.5]);
  await toPage(host.page, { type: 'hush', guest: null });
  for (const one of [sam, lee]) await expect(one.page.locator('#mic-toggle')).toHaveAttribute('aria-pressed', 'true');
  await expect.poll(async () => (await lastState(host.page))?.guests?.map((g: any) => g.mic)).toEqual([false, false]);
  await expect(sam.page.locator('#banner-text')).toContainText('turned your mic off');
  await sam.page.click('#banner-action');
  await expect.poll(async () => (await lastState(host.page))?.guests?.find((g: any) => g.identity === 'guest-sam')?.mic).toBe(true);
  // Off already stays off.
  await toPage(host.page, { type: 'hush', guest: 'guest-lee' });
  await lee.page.waitForTimeout(500);
  await expect(lee.page.locator('#mic-toggle')).toHaveAttribute('aria-pressed', 'true');
  await Promise.all([host, sam, lee].map((p) => p.context.close()));
});

test('the guest and the host see each other', async ({ browser }) => {
  const room = roomName();
  const host = await openHost(browser, room);
  const guest = await openGuest(browser, room);

  await expect.poll(async () => (await lastState(host.page))?.guests?.[0]?.name).toBe('Sam');
  await expect.poll(async () => (await lastState(host.page))?.guests?.[0]?.camera).toBe(true);
  await expect.poll(async () => (await lastState(host.page))?.guests?.[0]?.canRecord).toBe(true);
  await expect.poll(() => host.page.evaluate(() => document.querySelector<HTMLVideoElement>('.tile video')?.videoWidth ?? 0)).toBeGreaterThan(0);
  await expect.poll(() => guest.page.evaluate(() => document.querySelector<HTMLVideoElement>('#host-video')!.videoWidth)).toBeGreaterThan(0);
  await expect(guest.page.locator('#host-placeholder')).toBeHidden();

  // The guest's clock is measured, and on one computer it agrees with the host's.
  await expect.poll(async () => (await messages(host.page, 'clock')).length).toBeGreaterThan(0);
  const clock = (await messages(host.page, 'clock')).pop()!;
  expect(Math.abs(clock.offset)).toBeLessThan(50);

  await guest.context.close();
  await host.context.close();
});

test('a camera chosen after the call began reaches the guest, and Mute is heard as nothing', async ({ browser }) => {
  const room = roomName();
  const host = await openHost(browser, room);
  const guest = await openGuest(browser, room);
  const width = () => guest.page.evaluate(() => (document.getElementById('host-video') as HTMLVideoElement).videoWidth);
  const sound = () => lastState(host.page);
  await expect.poll(width).toBeGreaterThan(0);
  // Off, and the guest sees the name instead.
  await toPage(host.page, { type: 'devices', camera: { kind: 'none' }, mic: {} });
  await expect(guest.page.locator('#host-placeholder')).toBeVisible();
  // On again, as another size.
  await toPage(host.page, { type: 'devices', camera: { kind: 'device', width: 640, height: 480, fps: 30 }, mic: {} });
  await expect(guest.page.locator('#host-placeholder')).toBeHidden();
  await expect.poll(() => guest.page.evaluate(() => { const v = document.getElementById('host-video') as HTMLVideoElement; return v.videoWidth / v.videoHeight; })).toBeCloseTo(4 / 3, 1);
  await toPage(host.page, { type: 'mute', mic: true });
  await expect.poll(async () => (await sound())?.mic).toBe(false);
  // Another mic while muted stays muted.
  await toPage(host.page, { type: 'devices', camera: { kind: 'device', width: 640, height: 480, fps: 30 }, mic: { label: 'Fake Audio Input 2' } });
  await guest.page.waitForTimeout(1500);
  expect((await sound())?.mic).toBe(false);
  await toPage(host.page, { type: 'mute', mic: false });
  await expect.poll(async () => (await sound())?.mic).toBe(true);
  await host.context.close();
  await guest.context.close();
});

test('a recorded part arrives at full quality and as a spare copy', async ({ browser }) => {
  const room = roomName();
  const host = await openHost(browser, room);
  const guest = await openGuest(browser, room);
  await expect.poll(async () => (await lastState(host.page))?.guests?.[0]?.canRecord).toBe(true);

  const asked = await host.page.evaluate(() => performance.timeOrigin + performance.now());
  await toPage(host.page, { type: 'record', take: 'REC_1', part: 0 });
  await expect(guest.page.locator('#rec')).toHaveClass(/on/);
  await host.page.waitForTimeout(6000);
  await toPage(host.page, { type: 'stop', take: 'REC_1', part: 0 });
  await expect(guest.page.locator('#rec')).not.toHaveClass(/on/);

  await expect.poll(async () => (await messages(host.page, 'full')).some((m) => m.final), { timeout: 30_000 }).toBe(true);
  await expect.poll(async () => (await messages(host.page, 'backup')).some((m) => m.final), { timeout: 30_000 }).toBe(true);
  await expect.poll(async () => (await guestState(guest.page)).progress.chunks).toBe(0);
  await expect(guest.page.locator('#send-text')).toHaveText('All sent');

  const [started] = await messages(host.page, 'guestRecording');
  expect(started).toMatchObject({ guest: 'guest-1', take: 'REC_1', part: 0, segment: 0 });
  expect(started.at - asked).toBeGreaterThan(-50);
  expect(started.at - asked).toBeLessThan(2000);
  expect(started.error).toBeLessThan(50);

  const full = joinPieces(await messages(host.page, 'full'), 'guest.mp4');
  expect(complete(full.seqs)).toBe(true);
  expect(full.final).toBe(true);
  const fullInfo = probe(full.file);
  expect(fullInfo.video).toBe('h264');
  expect(fullInfo.audio).toBeTruthy();
  expect(fullInfo.duration).toBeGreaterThan(4.5);
  expect(fullInfo.duration).toBeLessThan(7.5);

  const spare = joinPieces(await messages(host.page, 'backup'), 'spare.mp4');
  expect(complete(spare.seqs)).toBe(true);
  const spareInfo = probe(spare.file);
  expect(spareInfo.video).toBe('h264');
  expect(spareInfo.audio).toBeTruthy();
  expect(spareInfo.duration).toBeGreaterThan(4.5);

  const stopped = await messages(host.page, 'guestStopped');
  expect(stopped[0]).toMatchObject({ take: 'REC_1', part: 0, segment: 0, chunks: full.seqs.length });

  await guest.context.close();
  await host.context.close();
});

test('a guest who reloads in the middle loses only a moment, and sends the rest', async ({ browser }) => {
  const room = roomName();
  const host = await openHost(browser, room);
  const guest = await openGuest(browser, room);
  await expect.poll(async () => (await lastState(host.page))?.guests?.[0]?.canRecord).toBe(true);

  await toPage(host.page, { type: 'record', take: 'REC_2', part: 3 });
  await expect(guest.page.locator('#rec')).toHaveClass(/on/);
  // Reload once a few pieces are made, however slow this computer is.
  const before = async () => (await messages(host.page, 'full')).filter((m) => m.segment === 0).length;
  await expect.poll(before, { timeout: 20_000 }).toBeGreaterThanOrEqual(2);
  await guest.page.waitForTimeout(1000);
  const sentBefore = await before();
  await guest.page.reload();
  await join(guest.page);
  // Back in, it starts recording again at once, in a new segment.
  await expect(guest.page.locator('#rec')).toHaveClass(/on/);
  await guest.page.waitForTimeout(4000);
  await toPage(host.page, { type: 'stop', take: 'REC_2', part: 3 });

  await expect
    .poll(async () => (await messages(host.page, 'full')).some((m) => m.segment === 1 && m.final), { timeout: 30_000 })
    .toBe(true);
  await expect.poll(async () => (await guestState(guest.page)).progress.chunks).toBe(0);

  const all = await messages(host.page, 'full');
  const first = joinPieces(all.filter((m) => m.segment === 0), 'first.mp4');
  const second = joinPieces(all.filter((m) => m.segment === 1), 'second.mp4');
  expect(first.seqs.length).toBeGreaterThanOrEqual(sentBefore);
  expect(complete(first.seqs)).toBe(true);
  expect(complete(second.seqs)).toBe(true);
  expect(second.final).toBe(true);
  // The first segment ends where the page went away, but what came is a file that plays.
  expect(probe(first.file).duration).toBeGreaterThan(2.5);
  expect(probe(second.file).duration).toBeGreaterThan(2.5);

  const starts = await messages(host.page, 'guestRecording');
  expect(starts.map((s) => s.segment)).toEqual([0, 1]);

  await guest.context.close();
  await host.context.close();
});

test('pieces wait while the host is away, and arrive once it is back', async ({ browser }) => {
  const room = roomName();
  const first = await openHost(browser, room);
  const guest = await openGuest(browser, room);
  await expect.poll(async () => (await lastState(first.page))?.guests?.[0]?.canRecord).toBe(true);

  await toPage(first.page, { type: 'record', take: 'REC_3', part: 0 });
  await expect(guest.page.locator('#rec')).toHaveClass(/on/);
  await first.page.waitForTimeout(3000);
  const before = await messages(first.page, 'full');
  await first.context.close();

  // The guest goes on recording, and keeps what it makes.
  await guest.page.waitForTimeout(5000);
  await expect.poll(async () => (await guestState(guest.page)).progress.chunks).toBeGreaterThan(0);

  // OpenCam's page comes back and says the part is still going, then stops it.
  const second = await openHost(browser, room);
  await toPage(second.page, { type: 'record', take: 'REC_3', part: 0 });
  await second.page.waitForTimeout(2000);
  await toPage(second.page, { type: 'stop', take: 'REC_3', part: 0 });
  await expect.poll(async () => (await messages(second.page, 'full')).some((m) => m.final), { timeout: 30_000 }).toBe(true);
  await expect.poll(async () => (await guestState(guest.page)).progress.chunks).toBe(0);

  const after = await messages(second.page, 'full');
  const all = joinPieces([...before, ...after], 'whole.mp4');
  expect(complete(all.seqs)).toBe(true);
  expect(all.final).toBe(true);
  // Still one segment: the guest never stopped.
  expect(new Set([...before, ...after].map((m) => m.segment))).toEqual(new Set([0]));
  expect(probe(all.file).duration).toBeGreaterThan(8);

  await guest.context.close();
  await second.context.close();
});

test('ending the call tells the guest, who finishes sending and is done', async ({ browser }) => {
  const room = roomName();
  const host = await openHost(browser, room);
  const guest = await openGuest(browser, room);
  await expect.poll(async () => (await lastState(host.page))?.guests?.[0]?.canRecord).toBe(true);
  await toPage(host.page, { type: 'record', take: 'REC_4', part: 1 });
  await expect(guest.page.locator('#rec')).toHaveClass(/on/);
  await host.page.waitForTimeout(3000);
  await toPage(host.page, { type: 'end' });

  await expect(guest.page.locator('#message-title')).toHaveText('The call has ended');
  await expect(guest.page.locator('#message-send')).toHaveText('Your recording is sent. You can close this page.', { timeout: 30_000 });
  await expect.poll(async () => (await messages(host.page, 'full')).some((m) => m.final)).toBe(true);
  // The guest's camera and mic are off.
  expect(await guest.page.evaluate(() => (window as any).__guest.state.connected)).toBe(false);

  await guest.context.close();
  await host.context.close();
});

test('a link that is broken or expired says so', async ({ browser }) => {
  const context = await browser.newContext();
  const page = await context.newPage();
  await page.goto(`${BASE}/guest/#v=1&u=${encodeURIComponent(SERVER)}`);
  await expect(page.locator('#message-title')).toHaveText('This link is not complete');
  await page.goto(guestLink(roomName(), 'guest-x', { ttl: -60 }));
  await page.reload();
  await expect(page.locator('#message-title')).toHaveText('This link has expired');
  await page.goto(`${BASE}/guest/#v=1&u=${encodeURIComponent('http://example.com')}&t=a.b.c`);
  await page.reload();
  await expect(page.locator('#message-title')).toHaveText('This link does not look right');
  await context.close();
});

test('a guest joins from a short link and is recorded the same way', async ({ browser }) => {
  const room = 'oc-' + randomBytes(8).toString('hex');
  const guestId = 'guest-' + randomBytes(6).toString('base64url');
  const host = await openHost(browser, room, { lets: [guestId] });
  // Made the way OpenCam makes them, with the test server's secret.
  const code = makeCode({ room, guest: guestId, expires: Math.floor(Date.now() / 1000) + 3600, host: 'Ariel' }, 'secret');
  const context = await browser.newContext();
  const page = await context.newPage();
  await page.goto(`${BASE}/j/${code}`);
  await expect(page.locator('#lobby-title')).toHaveText("Join Ariel's call");
  await join(page);
  await expect.poll(async () => (await lastState(host.page))?.guests?.[0]?.identity).toBe(guestId);
  await expect.poll(async () => (await lastState(host.page))?.guests?.[0]?.canRecord).toBe(true);

  await toPage(host.page, { type: 'record', take: 'REC_5', part: 0 });
  await expect(page.locator('#rec')).toHaveClass(/on/);
  await host.page.waitForTimeout(4000);
  await toPage(host.page, { type: 'stop', take: 'REC_5', part: 0 });
  await expect.poll(async () => (await messages(host.page, 'full')).some((m) => m.final), { timeout: 30_000 }).toBe(true);
  const full = joinPieces(await messages(host.page, 'full'), 'short.mp4');
  expect(complete(full.seqs)).toBe(true);
  expect(probe(full.file).video).toBe('h264');
  expect((await messages(host.page, 'full')).every((m) => m.guest === guestId)).toBe(true);

  // A code that was changed, or has expired, says so.
  const changed = await context.newPage();
  await changed.goto(`${BASE}/j/${code.slice(0, 10)}${code[10] === 'A' ? 'B' : 'A'}${code.slice(11)}`);
  await expect(changed.locator('#message-title')).toHaveText('This link does not look right');
  const old = makeCode({ room, guest: guestId, expires: Math.floor(Date.now() / 1000) - 60, host: 'Ariel' }, 'secret');
  await changed.goto(`${BASE}/j/${old}`);
  await expect(changed.locator('#message-title')).toHaveText('This link has expired');

  await context.close();
  await host.context.close();
});

/** A 1600 x 900 screen: white, with a red corner at the top left. OpenCam's own pictures are played by the test. */
async function shareScreen(host: Page): Promise<void> {
  const data = await host.evaluate(() => {
    const canvas = document.createElement('canvas');
    canvas.width = 1600;
    canvas.height = 900;
    const pen = canvas.getContext('2d')!;
    pen.fillStyle = '#fff';
    pen.fillRect(0, 0, 1600, 900);
    pen.fillStyle = '#f00';
    pen.fillRect(0, 0, 400, 300);
    return canvas.toDataURL('image/jpeg', 0.95).split(',')[1]!;
  });
  await host.route('**/screen.jpg', (route) => route.fulfill({ status: 200, contentType: 'image/jpeg', body: Buffer.from(data, 'base64') }));
  await toPage(host, { type: 'screen', screen: { url: '/screen.jpg', width: 1600, height: 900, fps: 24 } });
  await host.evaluate(() => {
    (window as any).__pictures = setInterval(() => (window as any).opencam.receive({ type: 'picture' }), 60);
  });
}

test('the guest sees the shared screen, big and sharp, and places it their own way', async ({ browser }) => {
  const room = roomName();
  const host = await openHost(browser, room);
  const guest = await openGuest(browser, room);
  await expect.poll(async () => (await lastState(host.page))?.guests?.[0]?.name).toBe('Sam');
  await expect(guest.page.locator('#shared')).toBeHidden();
  await expect(guest.page.locator('#view-toggle')).toBeHidden();

  await shareScreen(host.page);
  await expect(guest.page.locator('#shared')).toBeVisible();
  // At its own size, not a smaller copy.
  await expect.poll(() => guest.page.evaluate(() => document.querySelector<HTMLVideoElement>('#screen-video')!.videoWidth), { timeout: 30_000 }).toBe(1600);
  const colors = await guest.page.evaluate(() => {
    const canvas = document.createElement('canvas');
    canvas.width = 1600;
    canvas.height = 900;
    const pen = canvas.getContext('2d')!;
    pen.drawImage(document.querySelector<HTMLVideoElement>('#screen-video')!, 0, 0);
    return [pen.getImageData(100, 100, 1, 1).data, pen.getImageData(1500, 800, 1, 1).data].map((d) => [...d.slice(0, 3)]);
  });
  expect(colors[0]![0]).toBeGreaterThan(200);
  expect(colors[0]![1]).toBeLessThan(80);
  expect(Math.min(...colors[1]!)).toBeGreaterThan(220);

  // Screen big, side by side, the other side, and only people.
  const width = async () => (await guest.page.locator('#shared').boundingBox())!;
  const big = await width();
  await guest.page.click('#view-toggle');
  await guest.page.click('[data-view="side"]');
  const half = await width();
  expect(half.width).toBeLessThan(big.width);
  await guest.page.click('#flip');
  expect((await width()).x).not.toBe(half.x);
  await guest.page.click('[data-view="people"]');
  await expect(guest.page.locator('#shared')).toBeHidden();
  await guest.page.click('[data-view="stage"]');
  await expect(guest.page.locator('#shared')).toBeVisible();
  // They still see the host next to it.
  await expect(guest.page.locator('#host-video')).toBeVisible();

  await toPage(host.page, { type: 'screen', screen: null });
  await expect(guest.page.locator('#shared')).toBeHidden();
  await guest.context.close();
  await host.context.close();
});

test('somebody who joins later sees the screen that is already shared', async ({ browser }) => {
  const room = roomName();
  const host = await openHost(browser, room);
  await shareScreen(host.page);
  const guest = await openGuest(browser, room);
  await expect.poll(() => guest.page.evaluate(() => document.querySelector<HTMLVideoElement>('#screen-video')!.videoWidth), { timeout: 30_000 }).toBe(1600);
  await guest.context.close();
  await host.context.close();
});

test('a removed guest is told, and the other one stays', async ({ browser }) => {
  const room = roomName();
  const host = await openHost(browser, room);
  const one = await openGuest(browser, room, 'guest-1');
  const two = await openGuest(browser, room, 'guest-2');
  await expect.poll(async () => (await lastState(host.page))?.guests?.length).toBe(2);
  await expect.poll(async () => (await lastState(host.page))?.guests?.every((g: any) => g.canRecord)).toBe(true);
  await toPage(host.page, { type: 'record', take: 'REC_6', part: 0 });
  await expect(one.page.locator('#rec')).toHaveClass(/on/);
  await host.page.waitForTimeout(3000);
  await toPage(host.page, { type: 'remove', guest: 'guest-1' });
  await expect(one.page.locator('#message')).toBeVisible();
  await expect(one.page.locator('#call')).toBeHidden();
  // What they recorded still comes, whole.
  await expect.poll(async () => (await messages(host.page, 'full')).some((m) => m.guest === 'guest-1' && m.final), { timeout: 30_000 }).toBe(true);
  await expect(two.page.locator('#call')).toBeVisible();
  await expect(two.page.locator('#rec')).toHaveClass(/on/);
  await one.context.close();
  await two.context.close();
  await host.context.close();
});

test('when OpenCam quits or is gone, the guest is told the call has ended', async ({ browser }) => {
  const quits = roomName(), gone = roomName();
  const first = await openHost(browser, quits), second = await openHost(browser, gone);
  const a = await openGuest(browser, quits), b = await openGuest(browser, gone);
  await expect.poll(async () => (await lastState(first.page))?.guests?.length).toBe(1);
  await expect.poll(async () => (await lastState(second.page))?.guests?.length).toBe(1);
  await toPage(first.page, { type: 'leave' });
  await expect(a.page.locator('#message-title')).toHaveText('The call has ended', { timeout: 5_000 });
  await expect(a.page.locator('#message')).toContainText('You can close this page.');
  // Gone without a word, as in a crash: they get a while to come back.
  await second.context.close();
  await b.page.waitForTimeout(3000);
  await expect(b.page.locator('#call')).toBeVisible();
  await expect(b.page.locator('#message-title')).toHaveText('The call has ended', { timeout: 40_000 });
  await a.context.close();
  await b.context.close();
  await first.context.close();
});

test('a guest changes their mic between takes, and not while they are recorded', async ({ browser }) => {
  const room = roomName();
  const host = await openHost(browser, room);
  const guest = await openGuest(browser, room);
  await expect.poll(async () => (await lastState(host.page))?.guests?.[0]?.canRecord).toBe(true);
  await guest.page.click('#settings-toggle');
  await expect(guest.page.locator('#mic')).toBeEnabled();
  await guest.page.selectOption('#mic', { index: 1 });
  await expect(guest.page.locator('#mic')).toBeEnabled();
  const label = await guest.page.locator('#mic option:checked').textContent();
  await expect.poll(async () => (await lastState(host.page))?.guests?.[0]?.mic).toBe(true);

  await toPage(host.page, { type: 'record', take: 'REC_7', part: 0 });
  await expect(guest.page.locator('#rec')).toHaveClass(/on/);
  await expect(guest.page.locator('#mic')).toBeDisabled();
  await expect(guest.page.locator('#held')).toBeVisible();
  await host.page.waitForTimeout(3000);
  await toPage(host.page, { type: 'stop', take: 'REC_7', part: 0 });
  await expect(guest.page.locator('#mic')).toBeEnabled();
  await expect(guest.page.locator('#held')).toBeHidden();
  expect(await guest.page.locator('#mic option:checked').textContent()).toBe(label);
  await expect.poll(async () => (await messages(host.page, 'full')).some((m) => m.final), { timeout: 30_000 }).toBe(true);
  expect(probe(joinPieces(await messages(host.page, 'full'), 'mic.mp4').file).audio).toBeTruthy();
  await guest.context.close();
  await host.context.close();
});

test('a guest can come in with camera and mic off, and turn them on in the call', async ({ browser }) => {
  const room = roomName();
  const host = await openHost(browser, room);
  const context = await browser.newContext();
  const page = await context.newPage();
  await page.goto(guestLink(room, 'guest-1'));
  await expect(page.locator('#join')).toBeEnabled();
  await page.click('.on-preview [data-switch="camera"]');
  await page.click('.on-preview [data-switch="mic"]');
  await expect(page.locator('#preview-off')).toHaveText('Your camera is off');
  await join(page);
  await expect(page.locator('#cam-toggle')).toHaveAttribute('aria-pressed', 'true');
  const seen = async () => { const g = (await lastState(host.page))?.guests?.[0]; return g && [g.camera, g.mic]; };
  await expect.poll(seen).toEqual([false, false]);
  await page.click('#cam-toggle');
  await page.click('#mic-toggle');
  await expect.poll(seen).toEqual([true, true]);
  await context.close();
  await host.context.close();
});

// ---------------------------------------------------------------- Rooms: a link for one email

/** What OpenCam asks the call server from the Mac. */
async function serverAsks(what: string, room: string, body: object): Promise<any> {
  const answer = await fetch(`http://127.0.0.1:7880/twirp/livekit.RoomService/${what}`, {
    method: 'POST',
    headers: { 'content-type': 'application/json', authorization: `Bearer ${token({ identity: 'opencam', room, admin: true })}` },
    body: JSON.stringify({ room, ...body }),
  });
  return answer.json();
}

function admit(room: string, identity: string): Promise<any> {
  return serverAsks('UpdateParticipant', room, {
    identity,
    permission: { canSubscribe: true, canPublish: true, canPublishData: true, canUpdateMetadata: true, canPublishSources: ['CAMERA', 'MICROPHONE'] },
  });
}

async function openInvited(browser: Browser, room: string, identity: string, email: string): Promise<{ page: Page; context: BrowserContext }> {
  const context = await browser.newContext();
  const page = await context.newPage();
  const params = new URLSearchParams({ v: '2', u: SERVER, t: token({ identity, room, canUpdateOwnMetadata: true, waits: true }), h: 'Ariel', c: await emailCheck(email, identity) });
  await page.goto(`${BASE}/guest/#${params}`);
  await expect(page.locator('#lobby')).toBeVisible();
  await page.fill('#name', 'Sam');
  return { page, context };
}

async function ask(page: Page, email: string): Promise<void> {
  await page.fill('#email', email);
  await expect(page.locator('#join')).toBeEnabled();
  await page.click('#join');
}

const waiting = async (host: Page) => (await lastState(host))?.waiting ?? [];

test('a link is for one email, and its guest waits until the host lets them in', async ({ browser }) => {
  const room = roomName();
  const host = await openHost(browser, room);
  const sam = await openInvited(browser, room, 'guest-sam', 'sam@example.com');
  await ask(sam.page, 'someone@example.com');
  await expect(sam.page.locator('#lobby-problem-text')).toContainText('This link is for someone else');
  if (process.env.SHOTS) await sam.page.screenshot({ path: `${process.env.SHOTS}/guest-email.png` });
  expect(await waiting(host.page)).toEqual([]);

  await ask(sam.page, ' Sam@Example.com ');
  await expect(sam.page.locator('#waiting')).toBeVisible();
  if (process.env.SHOTS) await sam.page.screenshot({ path: `${process.env.SHOTS}/guest-waiting.png` });
  const proof = await emailProof('sam@example.com', 'guest-sam');
  await expect.poll(() => waiting(host.page)).toEqual([{ identity: 'guest-sam', name: 'Sam', proof, visit: expect.stringMatching(/^PA_/) }]);
  // OpenCam sees them, and they get nothing of the room.
  await expect.poll(async () => (await messages(host.page, 'knock')).length).toBeGreaterThan(0);
  expect((await lastState(host.page))?.guests).toEqual([]);
  expect(await sam.page.evaluate(() => [...document.querySelectorAll('#host-video, #screen-video, audio')].filter((v) => (v as HTMLMediaElement).srcObject).length)).toBe(0);
  await expect(sam.page.locator('#call')).toBeHidden();
  const seenByServer = (await serverAsks('ListParticipants', room, {})).participants.find((p: any) => p.identity === 'guest-sam');
  expect([!!seenByServer.permission.can_subscribe, !!seenByServer.permission.can_publish_data, seenByServer.attributes.proof]).toEqual([false, false, proof]);

  await admit(room, 'guest-sam');
  await expect(sam.page.locator('#call')).toBeVisible();
  await expect.poll(() => waiting(host.page)).toEqual([]);
  await expect.poll(async () => (await lastState(host.page))?.guests?.map((g: any) => [g.identity, g.camera, g.mic])).toEqual([['guest-sam', true, true]]);
  await expect.poll(() => sam.page.evaluate(() => document.querySelector<HTMLVideoElement>('#host-video')!.videoWidth)).toBeGreaterThan(0);
  await expect.poll(async () => Math.max(0, ...(await messages(host.page, 'levels')).map((m: any) => m.levels['guest-sam'] ?? 0)), { timeout: 15_000 }).toBeGreaterThan(0.01);
  await Promise.all([host, sam].map((p) => p.context.close()));
});

test('somebody with a pass who was not let in gets nothing of the host, and OpenCam is told', async ({ browser }) => {
  const room = roomName();
  const host = await openHost(browser, room, { lets: ['guest-lee'] });
  const lee = await openGuest(browser, room, 'guest-lee');
  await expect.poll(() => lee.page.evaluate(() => document.querySelector<HTMLVideoElement>('#host-video')!.videoWidth)).toBeGreaterThan(0);
  // An old kind of link, so their pass has everything.
  const sam = await openGuest(browser, room, 'guest-sam');
  await expect.poll(async () => (await lastState(host.page))?.guests?.map((g: any) => g.identity).sort()).toEqual(['guest-lee', 'guest-sam']);
  await toPage(host.page, { type: 'record', take: 'REC_8', part: 0 });
  await new Promise((resolve) => setTimeout(resolve, 6000));
  expect(await sam.page.evaluate(() => document.querySelector<HTMLVideoElement>('#host-video')!.videoWidth)).toBe(0);
  expect((await messages(host.page, 'full')).filter((m) => m.guest === 'guest-sam')).toEqual([]);
  await Promise.all([host, lee, sam].map((p) => p.context.close()));
});

/** OpenCam's list, by hand: `openHost` with `lets: []` clicks for nobody. */
const letIn = (host: Page, guests: { guest: string; visit: string }[]) => toPage(host, { type: 'let', guests });
const inCall = async (host: Page, identity: string): Promise<string | undefined> => (await lastState(host))?.guests?.find((g: any) => g.identity === identity)?.visit;
const seesHost = (page: Page) => page.evaluate(() => document.querySelector<HTMLVideoElement>('#host-video')!.videoWidth > 0);

test('the same guest in a second tab is another visit, and gets nothing before a new click', async ({ browser }) => {
  const room = roomName();
  const host = await openHost(browser, room, { lets: [] });
  const lee = await openGuest(browser, room, 'guest-lee');
  await expect.poll(() => inCall(host.page, 'guest-lee')).toBeTruthy();
  const leeVisit = (await inCall(host.page, 'guest-lee'))!;
  const first = await openGuest(browser, room, 'guest-sam');
  await expect.poll(() => inCall(host.page, 'guest-sam')).toBeTruthy();
  const before = (await inCall(host.page, 'guest-sam'))!;
  await letIn(host.page, [{ guest: 'guest-lee', visit: leeVisit }, { guest: 'guest-sam', visit: before }]);
  await expect.poll(() => seesHost(first.page)).toBe(true);
  await expect.poll(() => seesHost(lee.page)).toBe(true);

  const second = await openGuest(browser, room, 'guest-sam');
  await expect.poll(async () => { const now = await inCall(host.page, 'guest-sam'); return !!now && now !== before; }).toBe(true);
  const after = (await inCall(host.page, 'guest-sam'))!;
  await toPage(host.page, { type: 'record', take: 'REC_9', part: 0 });
  // The list still has the last visit on it.
  await new Promise((resolve) => setTimeout(resolve, 6000));
  expect(await second.page.evaluate(() => { const v = document.querySelector<HTMLVideoElement>('#host-video')!; return v.srcObject && (v.srcObject as MediaStream).getVideoTracks().some((t) => !t.muted && t.readyState === 'live') ? v.videoWidth : 0; })).toBe(0);
  const pieces = await messages(host.page, 'full');
  expect(pieces.filter((m) => m.guest === 'guest-sam')).toEqual([]);
  expect(pieces.filter((m) => m.guest === 'guest-lee').length).toBeGreaterThan(0);
  expect(await inCall(host.page, 'guest-lee')).toBe(leeVisit);

  await letIn(host.page, [{ guest: 'guest-lee', visit: leeVisit }, { guest: 'guest-sam', visit: after }]);
  await expect.poll(() => seesHost(second.page)).toBe(true);
  await Promise.all([host, lee, first, second].map((p) => p.context.close()));
});

test('a guest who has to ask again goes on recording, and the rest comes after they are let in', async ({ browser }) => {
  const room = roomName(), take = 'REC_20261224_130000';
  const host = await openHost(browser, room, { lets: [] });
  const sam = await openInvited(browser, room, 'guest-sam', 'sam@example.com');
  await ask(sam.page, 'sam@example.com');
  await expect.poll(async () => (await waiting(host.page)).length).toBe(1);
  const before = (await waiting(host.page))[0].visit;
  await letIn(host.page, [{ guest: 'guest-sam', visit: before }]);
  await admit(room, 'guest-sam');
  await expect.poll(async () => (await lastState(host.page))?.guests?.[0]?.canRecord).toBe(true);
  await toPage(host.page, { type: 'record', take, part: 0 });
  await expect.poll(async () => (await messages(host.page, 'full')).length, { timeout: 20_000 }).toBeGreaterThan(1);

  // What OpenCam has the call server do with a visit nobody let in.
  await serverAsks('RemoveParticipant', room, { identity: 'guest-sam' });
  await expect.poll(async () => (await waiting(host.page))[0]?.visit ?? before).not.toBe(before);
  await expect(sam.page.locator('#call')).toBeVisible();
  const had = (await messages(host.page, 'full')).length;
  await new Promise((resolve) => setTimeout(resolve, 5000));
  expect((await messages(host.page, 'full')).length).toBe(had);
  const after = (await waiting(host.page))[0].visit;
  await letIn(host.page, [{ guest: 'guest-sam', visit: after }]);
  await admit(room, 'guest-sam');
  await expect.poll(async () => (await messages(host.page, 'full')).length, { timeout: 60_000 }).toBeGreaterThan(had + 2);
  await toPage(host.page, { type: 'stop', take, part: 0 });
  await expect.poll(async () => (await messages(host.page, 'full')).some((m) => m.final), { timeout: 60_000 }).toBe(true);
  const pieces = await messages(host.page, 'full');
  expect(new Set(pieces.map((m) => m.segment)).size).toBe(1); // One file, from before to after.
  await expect.poll(async () => complete(joinPieces(await messages(host.page, 'full'), 'again.mp4').seqs), { timeout: 60_000 }).toBe(true);
  await Promise.all([host, sam].map((p) => p.context.close()));
});

test('somebody who was let in is recorded like any guest', async ({ browser }) => {
  const room = roomName();
  const host = await openHost(browser, room);
  const sam = await openInvited(browser, room, 'guest-sam', 'sam@example.com');
  await ask(sam.page, 'sam@example.com');
  await expect.poll(async () => (await waiting(host.page)).length).toBe(1);
  await admit(room, 'guest-sam');
  await expect.poll(async () => (await lastState(host.page))?.guests?.[0]?.canRecord).toBe(true);
  await toPage(host.page, { type: 'record', take: 'REC_20261224_120000', part: 0 });
  await expect.poll(async () => (await messages(host.page, 'full')).length, { timeout: 20_000 }).toBeGreaterThan(1);
  await toPage(host.page, { type: 'stop', take: 'REC_20261224_120000', part: 0 });
  await expect.poll(async () => (await messages(host.page, 'full')).some((m) => m.final), { timeout: 20_000 }).toBe(true);
  await Promise.all([host, sam].map((p) => p.context.close()));
});

test('a guest who is not let in is told, and can ask again', async ({ browser }) => {
  const room = roomName();
  const host = await openHost(browser, room);
  const sam = await openInvited(browser, room, 'guest-sam', 'sam@example.com');
  await ask(sam.page, 'sam@example.com');
  await expect.poll(async () => (await waiting(host.page)).length).toBe(1);
  await serverAsks('RemoveParticipant', room, { identity: 'guest-sam' });
  await expect(sam.page.locator('#message-title')).toContainText("didn't let you in");
  await expect.poll(() => waiting(host.page)).toEqual([]);
  await sam.page.click('#message-action');
  await expect(sam.page.locator('#lobby')).toBeVisible();
  await ask(sam.page, 'sam@example.com');
  await expect.poll(async () => (await waiting(host.page)).length).toBe(1);
  await Promise.all([host, sam].map((p) => p.context.close()));
});

test('leaving keeps the link, closing the room ends it', async ({ browser }) => {
  const room = roomName();
  const host = await openHost(browser, room);
  const sam = await openInvited(browser, room, 'guest-sam', 'sam@example.com');
  await ask(sam.page, 'sam@example.com');
  await expect.poll(async () => (await waiting(host.page)).length).toBe(1);
  await admit(room, 'guest-sam');
  await expect(sam.page.locator('#call')).toBeVisible();
  await toPage(host.page, { type: 'end', open: true });
  await expect(sam.page.locator('#message-title')).toContainText('left the room');
  if (process.env.SHOTS) await sam.page.screenshot({ path: `${process.env.SHOTS}/guest-left.png` });
  await host.context.close();
  await sam.page.click('#message-action');
  await ask(sam.page, 'sam@example.com');
  await expect(sam.page.locator('#waiting')).toBeVisible();
  // Closed from the lobby, while they wait.
  await serverAsks('UpdateRoomMetadata', room, { metadata: '{"closed":true}' });
  await expect(sam.page.locator('#message-title')).toHaveText('This room is closed');
  await sam.context.close();
});
