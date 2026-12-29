// A stream's link is marked at its end, and its guest reads "stream". Any other link says "call".

import { expect, test } from '@playwright/test';
import { askIn, BASE, join, lastState, OneLink, openHost, roomName, SERVER, toPage, visitor } from './pages.ts';
import { token } from '../token.ts';

/** One person's link, as in call.spec.ts. `mark`: what a stream's long link has on top. */
const own = (room: string, mark = '') =>
  `${BASE}/guest/#${new URLSearchParams({ v: '1', u: SERVER, t: token({ identity: 'guest-1', room, canUpdateOwnMetadata: true, canPublishSources: ['camera', 'microphone'] }), h: 'Ariel' })}${mark}`;

for (const [word, title, mark] of [['call', 'Call', ''], ['stream', 'Stream', '#stream']] as const) {
  test(`a short link says ${word}, also after a reload and Join again`, async ({ browser }) => {
    const link = new OneLink();
    const host = await openHost(browser, link.room, { lets: [] });
    const context = await visitor(browser), page = await context.newPage();
    await askIn(page, link.url + mark, 'Sam');
    await expect(page).toHaveTitle(`${title} with Ariel`);
    await expect(page.locator('#lobby-title')).toHaveText('Waiting for Ariel to let you in');
    await link.letIn(host.page, await link.one((p) => p.name === 'Sam'));
    await expect(page.locator('#call')).toBeVisible();
    await page.click('#leave');
    await expect(page.locator('#message-title')).toHaveText(`You left the ${word}`);
    await page.click('#message-action');
    await expect(page.locator('#lobby-title')).toHaveText(`Join Ariel's ${word}`);
    await expect(page.locator('#lobby-lead')).toContainText(`Ariel records this ${word} with OpenCam.`);
    await expect(page.locator('#lobby-note')).toContainText(`until the ${word} is over.`);
    await expect(page).toHaveTitle(`${title} with Ariel`);
    await Promise.all([host.context, context].map((c) => c.close()));
  });

  test(`the host leaves a ${word}, and the link stays`, async ({ browser }) => {
    const place = mark ? 'stream' : 'room', link = new OneLink();
    const host = await openHost(browser, link.room, { lets: [] });
    const context = await visitor(browser), page = await context.newPage();
    await askIn(page, link.url + mark, 'Sam');
    await expect(page.locator('#lobby-lead')).toContainText(`You can't see or hear the ${place} yet`);
    await link.letIn(host.page, await link.one((p) => p.name === 'Sam'));
    await expect(page.locator('#call')).toBeVisible();
    await toPage(host.page, { type: 'end', open: true });
    await expect(page.locator('#message-title')).toHaveText(`Ariel left the ${place}`);
    await expect(page.locator('#message-action')).toHaveText(mark ? 'Wait here' : 'Wait in the room');
    await Promise.all([host.context, context].map((c) => c.close()));
  });

  test(`a long link says ${word} while in it`, async ({ browser }) => {
    const room = roomName();
    const host = await openHost(browser, room);
    const context = await browser.newContext(), page = await context.newPage();
    await page.goto(own(room, mark && '&w=stream'));
    await expect(page.locator('#join')).toHaveText(`Join ${word}`);
    await join(page);
    await expect.poll(async () => (await lastState(host.page))?.guests?.[0]?.canRecord).toBe(true);
    await toPage(host.page, { type: 'end' });
    await expect(page.locator('#message-title')).toHaveText(`The ${word} has ended`);
    await Promise.all([host.context, context].map((c) => c.close()));
  });

  test(`somebody taken out of a ${word} reads so`, async ({ browser }) => {
    const room = roomName();
    const host = await openHost(browser, room);
    const context = await browser.newContext(), page = await context.newPage();
    await page.goto(own(room, mark && '&w=stream'));
    await join(page);
    await expect.poll(async () => (await lastState(host.page))?.guests?.[0]?.canRecord).toBe(true);
    await toPage(host.page, { type: 'remove', guest: 'guest-1' });
    await expect(page.locator('#message-title')).toHaveText(`You were removed from the ${word}`);
    await Promise.all([host.context, context].map((c) => c.close()));
  });
}

test('a link that does not open has the word too, and nothing flashes the other one', async ({ browser }) => {
  const context = await browser.newContext(), page = await context.newPage();
  await page.goto(`${BASE}/guest/#w=stream`);
  await expect(page.locator('#message-title')).toHaveText('This link is not complete');
  await expect(page).toHaveTitle('Join the stream');
  // The page before its script runs says neither.
  const html = await (await page.request.get(`${BASE}/guest/`)).text();
  expect(html).not.toMatch(/Join (the )?(call|stream)/);
  await context.close();
});
