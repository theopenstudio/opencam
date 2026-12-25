// End to end: a host page and guest pages in real Chrome, with fake camera and mic, talking through a
// LiveKit server on this computer. Nothing plays out loud: Chrome runs muted.
//
// Needs `livekit-server` (https://github.com/livekit/livekit/releases) on the PATH, or LIVEKIT_SERVER
// set to it, and Google Chrome.
import { defineConfig } from '@playwright/test';
import { CALL_PORT, PAGE_PORT } from './test/ports.ts';

const livekit = process.env.LIVEKIT_SERVER ?? 'livekit-server';

export default defineConfig({
  testDir: 'test/e2e',
  timeout: 120_000,
  expect: { timeout: 20_000 },
  // Every test makes its own room, so they all share the two servers below and run side by side.
  fullyParallel: true,
  workers: 6,
  // A test tagged @alone depends on real time, so it waits until the others are done and has Chrome to itself.
  projects: [
    { name: 'together', grepInvert: /@alone/ },
    { name: 'alone', grep: /@alone/, workers: 1, dependencies: ['together'] },
  ],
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
    {
      command: 'node test/serve.mjs',
      url: `http://127.0.0.1:${PAGE_PORT}/guest/`,
      env: { PORT: String(PAGE_PORT), LIVEKIT_URL: `ws://127.0.0.1:${CALL_PORT}` },
      reuseExistingServer: true,
    },
    {
      command: `${livekit} --dev --bind 127.0.0.1 --node-ip 127.0.0.1 --port ${CALL_PORT} --rtc.tcp_port ${CALL_PORT + 1} --udp-port ${CALL_PORT + 2}`,
      url: `http://127.0.0.1:${CALL_PORT}/`,
      reuseExistingServer: true,
      stdout: 'ignore',
      stderr: 'ignore',
    },
  ],
});
