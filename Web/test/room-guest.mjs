// A pretend guest for Tests/RecorderTests/RoomLiveTests.swift, in real Chrome with a made-up camera and no sound.
// One command a line on stdin, one answer a line on stdout. Leaves by itself after two minutes.
import { createInterface } from 'node:readline';
import { chromium } from '@playwright/test';

const browser = await chromium.launch({ channel: 'chrome', headless: true, args: ['--use-fake-ui-for-media-stream', '--use-fake-device-for-media-stream', '--mute-audio', '--autoplay-policy=no-user-gesture-required'] });
setTimeout(() => void browser.close().finally(() => process.exit(1)), 120_000);
const page = await (await browser.newContext({ permissions: ['camera', 'microphone'] })).newPage();
page.setDefaultTimeout(20_000);
const text = async (id) => (await page.waitForSelector(id, { state: 'visible' })).innerText();
const does = {
  open: async (link) => { await page.goto('about:blank'); await page.goto(link); await page.waitForSelector('#lobby', { state: 'visible' }); },
  ask: async (email) => { await page.fill('#name', 'Sam'); await page.fill('#email', email); await page.click('#join:enabled'); },
  // With a room's own link: only a name, or none.
  knock: async (name) => { await page.fill('#name', name ?? ''); await page.click('#join:enabled'); },
  reload: async () => { page.once('dialog', (d) => void d.accept()); await page.reload(); await page.waitForSelector('#lobby', { state: 'visible' }); },
  state: () => page.evaluate(() => JSON.stringify(window.__guest?.state ?? null)),
  problem: () => text('#lobby-problem-text'),
  waits: () => text('#waiting'),
  inside: async () => { await page.waitForSelector('#call', { state: 'visible' }); return 'yes'; },
  told: () => text('#message-title'),
  again: async () => { await page.click('#message-action'); await page.waitForSelector('#lobby', { state: 'visible' }); },
  chat: () => page.waitForSelector('#chat-list li', { state: 'attached' }).then((li) => li.textContent()),
  write: async (words) => { await page.click('#chat-toggle'); await page.fill('#chat-text', words); await page.keyboard.press('Enter'); },
};
console.log('ready');
for await (const line of createInterface({ input: process.stdin })) {
  const [what, ...rest] = line.split(' ');
  if (what === 'quit') break;
  try { console.log(`ok ${String((await does[what](rest.join(' '))) ?? '').replace(/\s+/g, ' ').trim()}`); } catch (error) { console.log(`failed ${what}: ${String(error).split('\n')[0]}`); }
}
await browser.close();
process.exit(0);
