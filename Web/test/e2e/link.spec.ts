// The one link of a room: everybody opens the same one, waits at the door, and the host lets each of them in.
// The test plays OpenCam's part (`OneLink` in pages.ts).

import { expect, test, type Page } from '@playwright/test';
import { doorAbout, unseal } from '../../src/server/seal.ts';
import { askIn, complete, guestState, inCall, joinPieces, lastState, messages, OneLink, openHost, probe, SERVER, serverAsks, toPage, visitor } from './pages.ts';

const seesHost = (page: Page) => page.evaluate(() => document.querySelector<HTMLVideoElement>('#host-video')!.videoWidth > 0);
const keepOf = (page: Page, room: string) => page.evaluate((r) => localStorage.getItem(`oc.keep|${r}`), room);
const shot = (page: Page, name: string) => (process.env.SHOTS ? page.screenshot({ path: `${process.env.SHOTS}/${name}.png` }) : null);

test('two guests on one link at once are both let in, each with a name and a recording of their own', async ({ browser }) => {
  const link = new OneLink(), take = 'REC_20261225_100000';
  const host = await openHost(browser, link.room, { lets: [] });
  const one = await visitor(browser), two = await visitor(browser);
  const sam = await one.newPage(), lee = await two.newPage();
  await Promise.all([askIn(sam, link.url, 'Sam'), askIn(lee, link.url, 'Lee')]);
  await expect.poll(async () => (await link.waiting()).map((p) => p.name).sort()).toEqual(['Lee', 'Sam']);
  const [a, b] = [await link.one((p) => p.name === 'Sam'), await link.one((p) => p.name === 'Lee')];
  for (const who of [a, b]) expect(who.identity).toMatch(/^guest-[A-Za-z0-9_-]{12}$/);
  expect(a.identity).not.toBe(b.identity);
  await link.letIn(host.page, a);
  await link.letIn(host.page, b);
  for (const page of [sam, lee]) {
    await expect(page.locator('#call')).toBeVisible();
    await expect.poll(() => seesHost(page)).toBe(true);
  }
  await expect.poll(async () => (await lastState(host.page))?.guests?.map((g: any) => [g.name, g.camera, g.mic, g.canRecord]).sort()).toEqual([['Lee', true, true, true], ['Sam', true, true, true]]);
  await toPage(host.page, { type: 'record', take, part: 0 });
  await host.page.waitForTimeout(5000);
  await toPage(host.page, { type: 'stop', take, part: 0 });
  for (const who of [a, b]) {
    const pieces = async () => (await messages(host.page, 'full')).filter((m) => m.guest === who.identity);
    await expect.poll(async () => (await pieces()).some((m) => m.final), { timeout: 30_000 }).toBe(true);
    await expect.poll(async () => complete(joinPieces(await pieces(), 'one.mp4').seqs), { timeout: 30_000 }).toBe(true);
    const movie = probe(joinPieces(await pieces(), 'one.mp4').file);
    expect([!!movie.video, !!movie.audio]).toEqual([true, true]);
  }
  await Promise.all([host.context, one, two].map((c) => c.close()));
});

test('somebody at the door sees nobody and sends only a small picture and a name, and nobody sees them', async ({ browser }) => {
  const link = new OneLink();
  const host = await openHost(browser, link.room, { lets: [] });
  const one = await visitor(browser), two = await visitor(browser);
  // Everything the page sends the call server as media, and every address it opens.
  const addresses: string[] = [];
  for (const context of [one, two]) {
    await context.addInitScript(() => {
      const add = RTCPeerConnection.prototype.addTransceiver, track = RTCPeerConnection.prototype.addTrack;
      (window as any).__sent = 0;
      RTCPeerConnection.prototype.addTransceiver = function (what: any, init?: any) { if (typeof what !== 'string') (window as any).__sent++; return add.call(this, what, init); };
      RTCPeerConnection.prototype.addTrack = function (...args: any[]) { (window as any).__sent++; return (track as any).apply(this, args); };
    });
    context.on('request', (r) => addresses.push(r.url()));
    context.on('page', (p) => p.on('websocket', (w) => addresses.push(w.url())));
  }
  const sam = await one.newPage(), lee = await two.newPage();
  await sam.goto(link.url);
  // With a site behind the link, the host is told an email too.
  await expect(sam.locator('#email-field')).toBeVisible();
  await expect(sam.locator('#email')).toHaveAttribute('placeholder', 'So Ariel knows who is asking');
  await sam.fill('#name', 'Sam');
  await expect(sam.locator('#join')).toBeEnabled();
  await sam.click('#join');
  await expect(sam.locator('#lobby-problem-text')).toHaveText('Type your email address.');
  await sam.fill('#email', 'not an address');
  await sam.click('#join');
  await expect(sam.locator('#waiting')).toBeHidden();
  await expect(sam.locator('#name')).toHaveAttribute('placeholder', 'You can leave this empty');
  await expect(sam.locator('#join')).toHaveText('Ask to join');
  await shot(sam, 'link-lobby');
  await askIn(sam, link.url, '  Sam  ');
  await askIn(lee, link.url, 'Lee');
  await expect(sam.locator('#waiting')).toBeVisible();
  await expect(sam.locator('#lobby-title')).toHaveText('Waiting for Ariel to let you in');
  await expect(sam.locator('#lobby-lead')).toHaveText("You can't see or hear the room yet, and they can't see or hear you. Only Ariel sees a small picture of you and your name. Keep this page open.");
  await shot(sam, 'link-waiting');
  await expect.poll(async () => (await link.waiting()).filter((p) => p.attributes.face).map((p) => p.name).sort()).toEqual(['Lee', 'Sam']);
  const who = await link.one((p) => p.name === 'Sam');
  // LiveKit's own library adds one of its own, `lk.…`.
  expect(Object.keys(who.attributes).filter((k) => !k.startsWith('lk.')).sort()).toEqual(['face', 'mail']);
  // Everybody at the door can see it, and nobody there can read it. The host opens it with the secret.
  expect(who.attributes.mail).not.toContain('sam');
  expect(JSON.parse(unseal(who.attributes.mail, doorAbout(link.room, who.identity), 'secret')!)).toEqual({ e: 'sam@example.com' });
  const face = Buffer.from(who.attributes.face!, 'base64');
  expect(face.subarray(0, 2).toString('hex')).toBe('ffd8');
  expect(face.length).toBeLessThanOrEqual(12 * 1024);
  expect(who.tracks).toEqual([]);

  // The page itself has nobody and nothing, and the host's page doesn't know them.
  for (const page of [sam, lee]) {
    expect(await page.evaluate(() => (window as any).__sent)).toBe(0);
    expect(await page.evaluate(() => [...document.querySelectorAll('#host-video, #screen-video, audio')].filter((v) => (v as HTMLMediaElement).srcObject).length)).toBe(0);
    expect((await guestState(page)).connected).toBe(false);
  }
  const state = await lastState(host.page);
  expect([state?.guests, state?.waiting]).toEqual([[], []]);
  // A page somebody changed gets no more: it is the call server that holds them back.
  const context = await browser.newContext({ bypassCSP: true }), other = await context.newPage();
  await other.goto(link.url);
  await other.addScriptTag({ path: 'node_modules/livekit-client/dist/livekit-client.umd.js' });
  const got = await other.evaluate(async ([url, pass]) => {
    const { Room, createLocalVideoTrack } = (window as any).LivekitClient, room = new Room(), heard: string[] = [];
    for (const what of ['participantConnected', 'trackPublished', 'trackSubscribed', 'dataReceived']) room.on(what, () => heard.push(what));
    await room.connect(url, pass);
    const refused = (work: Promise<unknown>) => Promise.race([work.then(() => 'sent', () => 'refused'), new Promise((r) => setTimeout(() => r('refused'), 4000))]);
    const track = await refused(createLocalVideoTrack().then((t: any) => room.localParticipant.publishTrack(t)));
    void room.localParticipant.publishData(new Uint8Array([1]), { reliable: true }).catch(() => undefined);
    await new Promise((r) => setTimeout(r, 1500));
    return { others: room.remoteParticipants.size, heard, track };
  }, [SERVER, link.pass('guest-CCCCCCCCCCCC')]);
  expect(got).toEqual({ others: 0, heard: [], track: 'refused' });
  expect((await link.waiting()).every((p) => p.tracks.length === 0)).toBe(true);

  // What gives them the same name again is never in an address.
  const mac = (await keepOf(sam, link.room))!.split('.')[1]!;
  expect(addresses.some((a) => a.includes('/api/join'))).toBe(true);
  expect(addresses.filter((a) => a.includes(mac) || /[?&#]keep=/.test(a))).toEqual([]);

  // The camera off: the picture goes too.
  await sam.click('.on-preview [data-switch="camera"]');
  await expect.poll(async () => (await link.one((p) => p.name === 'Sam')).attributes.face ?? '').toBe('');
  await Promise.all([host.context, one, two, context].map((c) => c.close()));
});

test('a reload keeps their name at the door and still waits, and another browser is somebody else', async ({ browser }) => {
  const link = new OneLink();
  const one = await visitor(browser), two = await visitor(browser);
  const sam = await one.newPage();
  await askIn(sam, link.url, 'Sam');
  const first = await link.one();
  await sam.reload();
  await expect(sam.locator('#name')).toHaveValue('Sam');
  await sam.click('#join');
  await expect.poll(async () => (await link.waiting()).filter((p) => p.sid !== first.sid).map((p) => p.identity)).toEqual([first.identity]);
  await expect(sam.locator('#waiting')).toBeVisible();
  await expect(sam.locator('#call')).toBeHidden();
  const other = await two.newPage();
  await askIn(other, link.url, 'Sam');
  await expect.poll(async () => (await link.waiting()).map((p) => p.name)).toEqual(['Sam', 'Sam']);
  expect(new Set((await link.waiting()).map((p) => p.identity)).size).toBe(2);
  // The same browser in a second tab takes the first one's place.
  const tab = await one.newPage();
  await askIn(tab, link.url, 'Sam');
  await expect(sam.locator('#message-title')).toHaveText('This call is open somewhere else');
  await expect.poll(async () => (await link.waiting()).length).toBe(2);
  await Promise.all([one, two].map((c) => c.close()));
});

test('no name typed: they wait without one, and have the name OpenCam gave them in the call', async ({ browser }) => {
  const link = new OneLink();
  const host = await openHost(browser, link.room, { lets: [] });
  const one = await visitor(browser), page = await one.newPage();
  await askIn(page, link.url);
  const who = await link.one((p) => !!p.attributes.face);
  expect(who.name).toBe('');
  await link.letIn(host.page, who, 'Guest 2');
  await expect.poll(async () => (await lastState(host.page))?.guests?.map((g: any) => g.name)).toEqual(['Guest 2']);
  await expect.poll(() => seesHost(page)).toBe(true);
  expect((await lastState(host.page))?.guests?.[0]?.name).toBe('Guest 2');
  await Promise.all([host.context, one].map((c) => c.close()));
});

test('sent away at the door they are told and can ask again, and with the door gone the link is over', async ({ browser }) => {
  const link = new OneLink();
  const one = await visitor(browser), page = await one.newPage();
  await askIn(page, link.url, 'Sam');
  // The call server has them on its list a moment before their page is there.
  await expect(page.locator('#waiting')).toBeVisible();
  const first = await link.one();
  await serverAsks('RemoveParticipant', link.door, { identity: first.identity });
  await expect(page.locator('#message-title')).toHaveText("Ariel didn't let you in");
  await page.waitForTimeout(3000);
  expect(await link.waiting()).toEqual([]);
  await page.click('#message-action');
  await expect(page.locator('#join')).toBeEnabled();
  await page.click('#join');
  expect((await link.one()).identity).toBe(first.identity);
  await expect(page.locator('#waiting')).toBeVisible();

  await serverAsks('DeleteRoom', link.door, {});
  await expect(page.locator('#message-title')).toHaveText("This link doesn't work any more");
  await expect(page.locator('#message-text')).toHaveText('Ask Ariel for a new one.');
  await expect(page.locator('#message-action')).toBeHidden();
  await shot(page, 'link-over');
  await page.waitForTimeout(3000);
  expect(await link.waiting()).toEqual([]);
  await one.close();
});

test('a full door says so and tries again, and never stops somebody who was let in', async ({ browser }) => {
  const link = new OneLink();
  const host = await openHost(browser, link.room, { lets: [] });
  const one = await visitor(browser), two = await visitor(browser, { bypassCSP: true });
  // LiveKit asks the server over http(s) why it was refused. The page allows https only, and the test server has none.
  const sam = await one.newPage(), lee = await two.newPage();
  await askIn(sam, link.url, 'Sam');
  const who = await link.one();
  // Eleven more, so that is twelve.
  const crowd = await browser.newContext({ bypassCSP: true }), many = await crowd.newPage();
  await many.goto(link.url);
  await many.addScriptTag({ path: 'node_modules/livekit-client/dist/livekit-client.umd.js' });
  await many.evaluate(async ([url, passes]) => {
    (window as any).__rooms = [];
    for (const pass of passes as string[]) {
      const room = new (window as any).LivekitClient.Room();
      await room.connect(url, pass);
      (window as any).__rooms.push(room);
    }
  }, [SERVER, Array.from({ length: 11 }, (_, i) => link.pass(`guest-crowd${String(i).padStart(7, '0')}`))] as const);
  await expect.poll(async () => (await link.waiting()).length).toBe(12);
  await askIn(lee, link.url, 'Lee');
  await expect(lee.locator('#wait-text')).toHaveText('A lot of people are waiting. Trying again.');
  await shot(lee, 'link-full');
  expect((await link.waiting()).some((p) => p.name === 'Lee')).toBe(false);
  // The full door is nothing to somebody with a pass for the call.
  await link.letIn(host.page, who);
  await expect.poll(() => seesHost(sam)).toBe(true);
  // There is room now.
  await expect.poll(async () => (await link.waiting()).some((p) => p.name === 'Lee'), { timeout: 40_000 }).toBe(true);
  await expect(lee.locator('#wait-text')).toHaveText('Asked to join');
  await link.letIn(host.page, await link.one((p) => p.name === 'Lee'));
  await expect.poll(() => seesHost(lee)).toBe(true);
  await Promise.all([host.context, one, two, crowd].map((c) => c.close()));
});

test("a pass for another visit, another guest or another room is not used", async ({ browser }) => {
  const link = new OneLink(), elsewhere = new OneLink();
  const host = await openHost(browser, link.room, { lets: [] });
  const one = await visitor(browser), page = await one.newPage();
  await askIn(page, link.url, 'Sam');
  const before = await link.one();
  await page.reload();
  await expect(page.locator('#join')).toBeEnabled();
  await page.click('#join');
  const who = await link.one((p) => p.sid !== before.sid);
  for (const said of [
    { visit: before.sid, pass: link.callPass(who.identity) },
    { pass: link.callPass(who.identity) },
    { visit: who.sid, pass: link.callPass('guest-CCCCCCCCCCCC') },
    { visit: who.sid, pass: elsewhere.callPass(who.identity) },
    { visit: who.sid, pass: 'a.b.c' },
    { visit: who.sid, door: link.pass('guest-CCCCCCCCCCCC'), keep: 'x' },
  ]) {
    await link.say(who, said);
    await page.waitForTimeout(400);
  }
  await expect(page.locator('#waiting')).toBeVisible();
  expect((await link.one()).sid).toBe(who.sid);
  expect((await lastState(host.page))?.guests).toEqual([]);
  await link.letIn(host.page, who);
  await expect(page.locator('#call')).toBeVisible();
  await Promise.all([host.context, one].map((c) => c.close()));
});

test('whoever drops out goes on recording at the door, and all of it comes after Let in', async ({ browser }) => {
  const link = new OneLink(), take = 'REC_20261225_110000';
  const host = await openHost(browser, link.room, { lets: [] });
  const one = await visitor(browser), page = await one.newPage();
  await askIn(page, link.url, 'Sam');
  const first = await link.one();
  await link.letIn(host.page, first);
  await expect.poll(async () => (await lastState(host.page))?.guests?.[0]?.canRecord).toBe(true);
  await toPage(host.page, { type: 'record', take, part: 0 });
  await expect.poll(async () => (await messages(host.page, 'full')).length, { timeout: 20_000 }).toBeGreaterThan(1);

  // What OpenCam has the call server do with a visit nobody let in.
  await serverAsks('RemoveParticipant', link.room, { identity: first.identity });
  const again = await link.one((p) => !!p.attributes.face);
  expect(again.identity).toBe(first.identity);
  await expect(page.locator('#call')).toBeVisible();
  await expect(page.locator('#banner-text')).toHaveText('Waiting for Ariel to let you in again. You are still being recorded.');
  await shot(page, 'link-again');
  expect(await inCall(host.page, first.identity)).toBeUndefined();
  const had = (await messages(host.page, 'full')).length;
  await page.waitForTimeout(5000);
  expect((await messages(host.page, 'full')).length).toBe(had);
  expect((await guestState(page)).recording).toBeTruthy();
  await link.letIn(host.page, again);
  await expect.poll(async () => (await messages(host.page, 'full')).length, { timeout: 60_000 }).toBeGreaterThan(had + 2);
  await toPage(host.page, { type: 'stop', take, part: 0 });
  await expect.poll(async () => (await messages(host.page, 'full')).some((m) => m.final), { timeout: 60_000 }).toBe(true);
  await expect.poll(async () => complete(joinPieces(await messages(host.page, 'full'), 'door.mp4').seqs), { timeout: 60_000 }).toBe(true);
  expect(new Set((await messages(host.page, 'full')).map((m) => m.segment)).size).toBe(1);
  await expect.poll(() => seesHost(page)).toBe(true);
  await Promise.all([host.context, one].map((c) => c.close()));
});

test('too long at the door the recording stops and is kept, and it goes on in a new file once they are let in', async ({ browser }) => {
  const link = new OneLink(), take = 'REC_20261225_113000';
  const host = await openHost(browser, link.room, { lets: [] });
  const one = await visitor(browser);
  // The two minutes, in five seconds.
  await one.addInitScript(() => {
    const real = window.setTimeout;
    (window as any).setTimeout = (run: any, ms?: number, ...rest: any[]) => real(run, ms === 120_000 ? 5000 : ms, ...rest);
  });
  const page = await one.newPage();
  await askIn(page, link.url, 'Sam');
  const first = await link.one();
  await link.letIn(host.page, first);
  await expect.poll(async () => (await lastState(host.page))?.guests?.[0]?.canRecord).toBe(true);
  await toPage(host.page, { type: 'record', take, part: 0 });
  await expect.poll(async () => (await messages(host.page, 'full')).length, { timeout: 20_000 }).toBeGreaterThan(1);
  await serverAsks('RemoveParticipant', link.room, { identity: first.identity });
  await expect(page.locator('#banner-text')).toHaveText('Waiting for Ariel to let you in again. You are still being recorded.');
  await expect(page.locator('#banner-text')).toHaveText('Waiting for Ariel to let you in again.', { timeout: 15_000 });
  await expect.poll(async () => (await guestState(page)).recording).toBeFalsy();
  await page.waitForTimeout(2000);
  expect((await guestState(page)).recording).toBeFalsy();

  await link.letIn(host.page, await link.one());
  await expect.poll(async () => !!(await guestState(page)).recording, { timeout: 20_000 }).toBe(true);
  await page.waitForTimeout(4000);
  await toPage(host.page, { type: 'stop', take, part: 0 });
  const ends = async () => (await messages(host.page, 'full')).filter((m) => m.final).map((m) => m.segment).sort();
  await expect.poll(ends, { timeout: 60_000 }).toEqual([0, 1]);
  await Promise.all([host.context, one].map((c) => c.close()));
});

test('what somebody recorded before they left at the door is sent the next time they are let in, also with a new link', async ({ browser }) => {
  const link = new OneLink(), take = 'REC_20261225_120000';
  const host = await openHost(browser, link.room, { ack: false, lets: [] });
  const one = await visitor(browser), page = await one.newPage();
  await askIn(page, link.url, 'Sam');
  const first = await link.one();
  await link.letIn(host.page, first);
  await expect.poll(async () => (await lastState(host.page))?.guests?.[0]?.canRecord).toBe(true);
  await toPage(host.page, { type: 'record', take, part: 0 });
  await expect.poll(async () => (await messages(host.page, 'full')).length, { timeout: 20_000 }).toBeGreaterThan(1);
  await serverAsks('RemoveParticipant', link.room, { identity: first.identity });
  await link.one();
  // New Link: the old door goes.
  await serverAsks('DeleteRoom', link.door, {});
  await expect(page.locator('#message-title')).toHaveText("This link doesn't work any more");
  await expect(page.locator('#message-send')).toContainText("Open Ariel's new link in this same browser");
  await shot(page, 'link-over-kept');
  await host.context.close();

  const next = new OneLink();
  Object.assign(next, { room: link.room, door: `${link.room}-${next.link}` });
  const { makeDoorCode } = await import('../../src/server/invite.ts');
  const url = link.url.replace(/[^/]+$/, makeDoorCode({ room: link.room, link: next.link, expires: Math.floor(Date.now() / 1000) + 600, host: 'Ariel' }, 'secret'));
  const back = await openHost(browser, link.room, { lets: [] });
  const later = await one.newPage();
  await later.goto(url);
  await expect(later.locator('#lobby-note')).toContainText('It is sent once Ariel lets you in.');
  await later.click('#join');
  const who = await next.one();
  expect(who.identity).toBe(first.identity);
  await next.letIn(back.page, who);
  await expect.poll(async () => (await messages(back.page, 'full')).some((m) => m.final), { timeout: 40_000 }).toBe(true);
  await expect.poll(async () => complete(joinPieces(await messages(back.page, 'full'), 'later.mp4').seqs), { timeout: 40_000 }).toBe(true);
  await Promise.all([back.context, one].map((c) => c.close()));
});

test('with a long link everybody comes as the same name, gets one of their own, and only then can be let in', async ({ browser }) => {
  const link = new OneLink({ long: true });
  const { makeKeep } = await import('../../src/server/keep.ts');
  const host = await openHost(browser, link.room, { lets: [] });
  const one = await visitor(browser), page = await one.newPage();
  await askIn(page, link.url, 'Sam');
  const shared = await link.one((p) => !!p.attributes.face);
  expect([shared.identity, shared.name, shared.attributes.keep]).toEqual(['guest-door', 'Sam', undefined]);
  // Nobody comes in under the name everybody has.
  await link.say(shared, { visit: shared.sid, pass: link.callPass('guest-door') });
  await page.waitForTimeout(1000);
  expect(await inCall(host.page, 'guest-door')).toBeUndefined();
  const own = 'guest-AQIDBAUGBwgJ', keep = makeKeep(link.room, own, 'secret');
  await link.say(shared, { visit: shared.sid, door: link.pass(own), keep });
  const who = await link.one((p) => p.identity === own && !!p.attributes.face);
  expect([who.name, who.attributes.keep]).toEqual(['Sam', undefined]);
  expect(await keepOf(page, link.room)).toBe(keep);
  await link.letIn(host.page, who);
  await expect.poll(() => seesHost(page)).toBe(true);

  // After a drop it starts over, and shows what it has for its own name.
  await serverAsks('RemoveParticipant', link.room, { identity: own });
  await expect.poll(async () => (await link.waiting()).map((p) => [p.identity, p.attributes.keep])).toEqual([['guest-door', keep]]);
  // Somebody else with the same link takes the place. This page waits a little and asks again.
  const two = await visitor(browser), other = await two.newPage();
  await askIn(other, link.url, 'Lee');
  await expect.poll(async () => (await link.waiting()).map((p) => p.name)).toEqual(['Lee']);
  await expect(page.locator('#call')).toBeVisible();
  await expect.poll(async () => (await link.waiting()).map((p) => p.name), { timeout: 20_000 }).toEqual(['Sam']);
  expect(page.url()).toBe(link.url);
  await Promise.all([host.context, one, two].map((c) => c.close()));
});

test('a face from the door becomes a picture the host page made, and nothing odd breaks it', async ({ browser }) => {
  const link = new OneLink();
  const host = await openHost(browser, link.room, { lets: [] });
  const faces = await host.page.evaluate(() => {
    const canvas = document.createElement('canvas');
    canvas.width = 160;
    canvas.height = 120;
    canvas.getContext('2d')!.fillRect(0, 0, 160, 120);
    const good = canvas.toDataURL('image/jpeg', 0.7).split(',')[1]!, bytes = Uint8Array.from(atob(good), (c) => c.charCodeAt(0));
    const at = bytes.findIndex((b, i) => b === 0xff && bytes[i + 1] === 0xc0);
    const huge = bytes.slice();
    huge.set([0xff, 0xff, 0xff, 0xff], at + 5);
    return { good, huge: btoa(String.fromCharCode(...huge)), cut: btoa(String.fromCharCode(...bytes.slice(0, at + 24))), png: canvas.toDataURL('image/png').split(',')[1]! };
  });
  const guest = 'guest-AQIDBAUGBwgJ';
  for (const data of [faces.huge, faces.cut, faces.png, 'A'.repeat(5_000_000), '', '<svg onload=1>', null, 5, {}, [faces.good]]) await toPage(host.page, { type: 'face', guest, data });
  for (const who of ['host', '../x', null, 5, {}]) await toPage(host.page, { type: 'face', guest: who, data: faces.good });
  await toPage(host.page, { type: 'face' });
  await host.page.waitForTimeout(500);
  expect(await messages(host.page, 'knock')).toEqual([]);
  expect(await messages(host.page, 'error')).toEqual([]);
  await toPage(host.page, { type: 'face', guest, data: faces.good });
  await expect.poll(async () => (await messages(host.page, 'knock')).map((m) => m.guest)).toEqual([guest]);
  const picture = Buffer.from((await messages(host.page, 'knock'))[0]!.picture, 'base64');
  expect(picture.subarray(0, 2).toString('hex')).toBe('ffd8');
  expect((await lastState(host.page))?.room).toBe('connected');
  await host.context.close();
});
