// A link from before 1.132 can end in the mark of a stream. It reads and works like any other link.

import { expect, test } from '@playwright/test';
import { askIn, BASE, join, lastState, OneLink, openHost, roomName, SERVER, toPage, visitor } from './pages.ts';
import { token } from '../token.ts';

/** One person's link, as in call.spec.ts. `mark`: what an old stream's long link has on top. */
const own = (room: string, mark = '') =>
  `${BASE}/guest/#${new URLSearchParams({ v: '1', u: SERVER, t: token({ identity: 'guest-1', room, canUpdateOwnMetadata: true, canPublishSources: ['camera', 'microphone'] }), h: 'Ariel' })}${mark}`;

for (const [what, mark] of [['a link', ''], ['an old marked link', '#stream']] as const) {
  test(`${what} to a room reads the same, also after a reload and Join again, and after the host leaves`, async ({ browser }) => {
    const link = new OneLink();
    const host = await openHost(browser, link.room, { lets: [] });
    const context = await visitor(browser), page = await context.newPage();
    await askIn(page, link.url + mark, 'Sam');
    await expect(page).toHaveTitle('Call with Ariel');
    await expect(page.locator('#lobby-title')).toHaveText('Waiting for Ariel to let you in');
    await expect(page.locator('#lobby-lead')).toContainText("You can't see or hear the room yet");
    await link.letIn(host.page, await link.one((p) => p.name === 'Sam'));
    await expect(page.locator('#call')).toBeVisible();
    await page.click('#leave');
    await expect(page.locator('#message-title')).toHaveText('You left the call');
    await page.click('#message-action');
    await expect(page.locator('#lobby-title')).toHaveText("Join Ariel's call");
    await expect(page.locator('#lobby-lead')).toContainText('Ariel records this call with OpenCam.');
    await expect(page.locator('#lobby-note')).toContainText('until the call is over.');
    await page.click('#join');
    await link.letIn(host.page, await link.one((p) => p.name === 'Sam'));
    await expect(page.locator('#call')).toBeVisible();
    await toPage(host.page, { type: 'end', open: true });
    await expect(page.locator('#message-title')).toHaveText('Ariel left the room');
    await expect(page.locator('#message-action')).toHaveText('Wait in the room');
    await Promise.all([host.context, context].map((c) => c.close()));
  });

  test(`${what} of one person's says call, in it and when they are taken out`, async ({ browser }) => {
    const room = roomName();
    const host = await openHost(browser, room);
    const context = await browser.newContext(), page = await context.newPage();
    await page.goto(own(room, mark && '&w=stream'));
    await expect(page.locator('#join')).toHaveText('Join call');
    await join(page);
    await expect.poll(async () => (await lastState(host.page))?.guests?.[0]?.canRecord).toBe(true);
    await toPage(host.page, { type: 'remove', guest: 'guest-1' });
    await expect(page.locator('#message-title')).toHaveText('You were removed from the call');
    await Promise.all([host.context, context].map((c) => c.close()));
  });
}

test('a link that does not open says so', async ({ browser }) => {
  const context = await browser.newContext(), page = await context.newPage();
  await page.goto(`${BASE}/guest/#w=stream`);
  await expect(page.locator('#message-title')).toHaveText('This link is not complete');
  await expect(page).toHaveTitle('Join the call');
  await context.close();
});
