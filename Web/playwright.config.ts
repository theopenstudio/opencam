// End to end: a host page and guest pages in real Chrome, with fake camera and mic, talking through a
// LiveKit server on this computer. Nothing plays out loud: Chrome runs muted.
//
// Needs `livekit-server` (https://github.com/livekit/livekit/releases) on the PATH, or LIVEKIT_SERVER
// set to it, and Google Chrome.
import { defineConfig } from '@playwright/test';

const livekit = process.env.LIVEKIT_SERVER ?? 'livekit-server';

export default defineConfig({
  testDir: 'test/e2e',
  timeout: 120_000,
  expect: { timeout: 20_000 },
  workers: 1,
  reporter: [['list']],
  use: {
    channel: 'chrome',
    headless: true,
    permissions: ['camera', 'microphone'],
    launchOptions: {
      args: [
        '--use-fake-ui-for-media-stream',
        '--use-fake-device-for-media-stream',
        '--mute-audio',
        '--autoplay-policy=no-user-gesture-required',
      ],
    },
  },
  webServer: [
    { command: 'node test/serve.mjs', url: 'http://127.0.0.1:4173/guest/', reuseExistingServer: true },
    {
      command: `${livekit} --dev --bind 127.0.0.1 --node-ip 127.0.0.1`,
      url: 'http://127.0.0.1:7880/',
      reuseExistingServer: true,
      stdout: 'ignore',
      stderr: 'ignore',
    },
  ],
});
