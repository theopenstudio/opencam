// What the end to end tests share: a host page and guest pages in real Chrome, on a LiveKit server on
// this computer. The host page's bridge to OpenCam is played by the test: it keeps every message and answers
// each piece of the guest's recording at once, as OpenCam does once the piece is on its disk.

import { expect, type Browser, type BrowserContext, type BrowserContextOptions, type Page } from '@playwright/test';
import { execFileSync } from 'node:child_process';
import { randomBytes } from 'node:crypto';
import { mkdtempSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join as joinPath } from 'node:path';
import { emailCheck } from '../../src/core/email.ts';
import { makeDoorCode } from '../../src/server/invite.ts';
import { doorPass } from '../../src/server/livekit.ts';
import { CALL_PORT, PAGE_PORT } from '../ports.ts';
import { token } from '../token.ts';

export const SERVER = `ws://127.0.0.1:${CALL_PORT}`;
export const BASE = `http://127.0.0.1:${PAGE_PORT}`;

export type Message = Record<string, any> & { type: string };

let counter = 0;
export function roomName(): string {
  return `oc-test-${Date.now().toString(16)}-${process.pid}-${counter++}`;
}

export async function openHost(browser: Browser, room: string, options: { ack?: boolean; lets?: string[] } = {}): Promise<{ page: Page; context: BrowserContext }> {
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

export function guestLink(room: string, identity: string, options: { ttl?: number } = {}): string {
  const params = new URLSearchParams({ v: '1', u: SERVER, t: token({ identity, room, canUpdateOwnMetadata: true, ttl: options.ttl }), h: 'Ariel' });
  return `${BASE}/guest/#${params}`;
}

export async function openGuest(browser: Browser, room: string, identity = 'guest-1'): Promise<{ page: Page; context: BrowserContext }> {
  const context = await browser.newContext();
  const page = await context.newPage();
  await page.goto(guestLink(room, identity));
  await join(page);
  return { page, context };
}

export async function join(page: Page): Promise<void> {
  await expect(page.locator('#lobby')).toBeVisible();
  await page.fill('#name', 'Sam');
  await expect(page.locator('#join')).toBeEnabled();
  await page.click('#join');
  await expect(page.locator('#call')).toBeVisible();
}

export function toPage(page: Page, message: Message): Promise<void> {
  return page.evaluate((m) => (window as any).opencam.receive(m), message);
}

export function messages(page: Page, type: string): Promise<Message[]> {
  return page.evaluate((t) => (window as any).__toApp.filter((m: Message) => m.type === t), type);
}

export async function lastState(page: Page): Promise<Message | undefined> {
  const states = await messages(page, 'state');
  return states[states.length - 1];
}

export function guestState(page: Page): Promise<any> {
  return page.evaluate(() => (window as any).__guest.state);
}

/** Joins the pieces of one segment, in order, into a file. */
export function joinPieces(pieces: Message[], name: string): { file: string; seqs: number[]; final: boolean } {
  const sorted = [...pieces].sort((a, b) => a.seq - b.seq);
  const seen = new Map<number, Message>();
  for (const p of sorted) seen.set(p.seq, p);
  const unique = [...seen.values()];
  const dir = mkdtempSync(joinPath(tmpdir(), 'oc-call-'));
  const file = joinPath(dir, name);
  writeFileSync(file, Buffer.concat(unique.map((p) => Buffer.from(p.data, 'base64'))));
  return { file, seqs: unique.map((p) => p.seq), final: unique.some((p) => p.final) };
}

export function probe(file: string): { duration: number; video?: string; audio?: string; width?: number; height?: number } {
  const out = execFileSync('ffprobe', ['-v', 'error', '-show_entries', 'format=duration:stream=codec_type,codec_name,width,height', '-of', 'json', file], { encoding: 'utf8' });
  const json = JSON.parse(out);
  const video = json.streams.find((s: any) => s.codec_type === 'video');
  const audio = json.streams.find((s: any) => s.codec_type === 'audio');
  return { duration: Number(json.format.duration), video: video?.codec_name, audio: audio?.codec_name, width: video?.width, height: video?.height };
}

/** Every number from 0 to the last, once. */
export function complete(seqs: number[]): boolean {
  return seqs.every((s, i) => s === i);
}

/** A 1600 x 900 screen: white, with a red corner at the top left. OpenCam's own pictures are played by the test. */
export async function shareScreen(host: Page): Promise<void> {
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

/** What OpenCam asks the call server from the Mac. */
export async function serverAsks(what: string, room: string, body: object): Promise<any> {
  const answer = await fetch(`http://127.0.0.1:${CALL_PORT}/twirp/livekit.RoomService/${what}`, {
    method: 'POST',
    headers: { 'content-type': 'application/json', authorization: `Bearer ${token({ identity: 'opencam', room, admin: true })}` },
    body: JSON.stringify({ room, ...body }),
  });
  return answer.json();
}

export function admit(room: string, identity: string): Promise<any> {
  return serverAsks('UpdateParticipant', room, {
    identity,
    permission: { canSubscribe: true, canPublish: true, canPublishData: true, canUpdateMetadata: true, canPublishSources: ['CAMERA', 'MICROPHONE'] },
  });
}

export async function openInvited(browser: Browser, room: string, identity: string, email: string, like: BrowserContextOptions = {}, before?: (page: Page) => Promise<unknown>): Promise<{ page: Page; context: BrowserContext }> {
  const context = await browser.newContext(like);
  const page = await context.newPage();
  await before?.(page);
  const params = new URLSearchParams({ v: '2', u: SERVER, t: token({ identity, room, canUpdateOwnMetadata: true, waits: true }), h: 'Ariel', c: await emailCheck(email, identity) });
  await page.goto(`${BASE}/guest/#${params}`);
  await expect(page.locator('#lobby')).toBeVisible();
  await page.fill('#name', 'Sam');
  return { page, context };
}

export async function ask(page: Page, email: string): Promise<void> {
  await page.fill('#email', email);
  await expect(page.locator('#join')).toBeEnabled();
  await page.click('#join');
}

export const waiting = async (host: Page) => (await lastState(host))?.waiting ?? [];

/** The list OpenCam gives its page: who was let in, and which visit of theirs. */
export const letIn = (host: Page, guests: { guest: string; visit: string }[]) => toPage(host, { type: 'let', guests });
export const inCall = async (host: Page, identity: string): Promise<string | undefined> => (await lastState(host))?.guests?.find((g: any) => g.identity === identity)?.visit;

// ---------------------------------------------------------------- The one link of a room

/** Somebody at the door, as the call server lists them for OpenCam. */
export type AtDoor = { identity: string; name: string; sid: string; attributes: Record<string, string>; metadata: string; tracks: unknown[] };

let visitors = 0;

/** A room with one link, and OpenCam's part in it: it asks the call server who waits, and answers in their metadata. */
export class OneLink {
  readonly room = 'oc-' + randomBytes(8).toString('hex');
  readonly link = randomBytes(6).toString('base64url');
  readonly door = `${this.room}-${this.link}`;
  readonly url: string;
  /** Who was let in, and which visit. */
  private readonly allowed = new Map<string, string>();

  constructor(options: { long?: boolean } = {}) {
    const expires = Math.floor(Date.now() / 1000) + 7200;
    this.url = options.long
      ? `${BASE}/guest/#${new URLSearchParams({ v: '3', u: SERVER, t: this.pass('guest-door', expires), h: 'Ariel', r: this.room })}`
      : `${BASE}/j/${makeDoorCode({ room: this.room, link: this.link, expires, host: 'Ariel' }, 'secret')}`;
  }

  pass(identity: string, expires = Math.floor(Date.now() / 1000) + 3600): string {
    return doorPass({ key: 'devkey', secret: 'secret', door: this.door, identity, expires, now: Math.floor(Date.now() / 1000) });
  }

  callPass(identity: string, name = 'Guest'): string {
    return token({ identity, room: this.room, name, ttl: 120, canUpdateOwnMetadata: true, canPublishSources: ['camera', 'microphone'] });
  }

  async waiting(): Promise<AtDoor[]> {
    return ((await serverAsks('ListParticipants', this.door, {})).participants ?? []).map((p: any) => ({ name: '', attributes: {}, metadata: '', tracks: [], ...p }));
  }

  /** The one who waits, once there is one and no more. */
  async one(like: (p: AtDoor) => boolean = () => true): Promise<AtDoor> {
    let found: AtDoor[] = [];
    await expect.poll(async () => (found = (await this.waiting()).filter(like)).length).toBe(1);
    return found[0]!;
  }

  say(to: { identity: string }, what: object): Promise<any> {
    return serverAsks('UpdateParticipant', this.door, { identity: to.identity, metadata: JSON.stringify(what) });
  }

  /** Let in: a pass at the door, and then their first visit in the call goes on the host page's list. */
  async letIn(host: Page, who: AtDoor, name = who.name || 'Guest 2'): Promise<void> {
    const before = await inCall(host, who.identity);
    await this.say(who, { visit: who.sid, pass: this.callPass(who.identity, name) });
    let visit: string | undefined;
    await expect.poll(async () => (visit = await inCall(host, who.identity)) && visit !== before).toBeTruthy();
    this.allowed.set(who.identity, visit!);
    await letIn(host, [...this.allowed].map(([guest, visit]) => ({ guest, visit })));
  }
}

/** Another browser, with an address of its own as the site sees it. */
export async function visitor(browser: Browser, like: BrowserContextOptions = {}): Promise<BrowserContext> {
  const context = await browser.newContext(like), from = `visitor-${process.pid}-${visitors++}`;
  await context.route('**/api/join*', (route) => route.continue({ headers: { ...route.request().headers(), 'x-real-ip': from } }));
  return context;
}

/** A room's short link also asks for an email: `email` is typed there. */
export async function askIn(page: Page, url: string, name = '', email = 'sam@example.com'): Promise<void> {
  await page.goto(url);
  await expect(page.locator('#lobby')).toBeVisible();
  await page.fill('#name', name);
  if (await page.locator('#email').isVisible()) await page.fill('#email', email);
  await expect(page.locator('#join')).toBeEnabled();
  await page.click('#join');
}
