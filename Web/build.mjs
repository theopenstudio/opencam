// Builds the two pages, and the site that serves short guest links.
//
//   node build.mjs          dist/site     the guest page alone, for long links (any static host)
//                           dist/vercel   the guest page at /j/, its function at /api/join for short links, and /api/invite for mail
//                           dist/host     the call inside OpenCam
//   node build.mjs --app    the same, then copies dist/host into ../Resources/Call, where the app finds it,
//                           with the guest page in Resources/Call/guest, for trying a call on one Mac
//   node build.mjs --check  the same as without, then fails if ../Resources/Call isn't what was just built

import { build } from 'esbuild';
import { cpSync, existsSync, mkdirSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const here = dirname(fileURLToPath(import.meta.url));
const dist = join(here, 'dist');
const app = process.argv.includes('--app'), check = process.argv.includes('--check');
const version = JSON.parse(readFileSync(join(here, 'package.json'), 'utf8')).version;
const note = `/* OpenCam call ${version}. Built from Web/ in https://github.com/theopenstudio/opencam with build.mjs. Do not edit. */`;

rmSync(dist, { recursive: true, force: true });
const site = join(dist, 'site'), guest = join(site, 'guest'), host = join(dist, 'host');
for (const dir of [guest, host]) mkdirSync(dir, { recursive: true });

const common = {
  bundle: true,
  format: 'esm',
  minify: true,
  legalComments: 'none',
  banner: { js: note },
  target: ['chrome100', 'edge100', 'firefox100', 'safari15'],
  logLevel: 'warning',
};

await build({ ...common, entryPoints: [join(here, 'src/guest/main.ts')], outfile: join(guest, 'app.js'), sourcemap: true });
cpSync(join(here, 'src/guest/index.html'), join(guest, 'index.html'));
cpSync(join(here, 'src/guest/style.css'), join(guest, 'style.css'));
cpSync(join(here, '../Resources/Icon/AppIcon.svg'), join(guest, 'icon.svg'));
// The site's front page only points to the app.
writeFileSync(
  join(site, 'index.html'),
  '<!doctype html><meta charset="utf-8"><title>OpenCam</title><meta http-equiv="refresh" content="0; url=https://github.com/theopenstudio/opencam"><a href="https://github.com/theopenstudio/opencam">OpenCam</a>\n',
);
writeFileSync(join(site, '.nojekyll'), '');

// A plain script, not a module: the simplest thing for OpenCam's web view to load, from the app's own files.
await build({ ...common, entryPoints: [join(here, 'src/host/main.ts')], outfile: join(host, 'host.js'), target: ['safari17'], format: 'iife' });
cpSync(join(here, 'src/host/index.html'), join(host, 'index.html'));
cpSync(join(here, 'src/host/host.css'), join(host, 'host.css'));

// dist/vercel: short links, `/j/<code>`, open the guest page, which asks `/api/join` for the call.
const vercel = join(dist, 'vercel'), vercelPage = join(vercel, 'j');
mkdirSync(vercelPage, { recursive: true });
for (const file of ['app.js', 'index.html', 'style.css', 'icon.svg']) cpSync(join(guest, file), join(vercelPage, file));
cpSync(join(site, 'index.html'), join(vercel, 'index.html'));
// The site's two functions: `/api/join` gives a guest their way in, `/api/invite` sends the host's invites.
for (const [from, to] of [['join', 'join'], ['invite-mail', 'invite']]) {
  await build({
    ...common,
    entryPoints: [join(here, `src/server/${from}.ts`)],
    outfile: join(vercel, 'api', `${to}.mjs`),
    platform: 'node',
    target: ['node20'],
    minify: false,
  });
}
const everywhere = [
  { key: 'X-Robots-Tag', value: 'noindex, nofollow' },
  { key: 'Referrer-Policy', value: 'no-referrer' },
  { key: 'X-Content-Type-Options', value: 'nosniff' },
  { key: 'X-Frame-Options', value: 'DENY' },
  { key: 'Permissions-Policy', value: 'camera=(self), microphone=(self), display-capture=(self), geolocation=()' },
];
writeFileSync(
  join(vercel, 'vercel.json'),
  JSON.stringify(
    {
      cleanUrls: false,
      trailingSlash: false,
      // Up to ten mails, one after another.
      functions: { 'api/invite.mjs': { maxDuration: 30 } },
      rewrites: [{ source: '/j/:code([A-Za-z0-9_-]{20,200})', destination: '/j/index.html' }],
      headers: [
        { source: '/(.*)', headers: everywhere },
        { source: '/j/(.*)', headers: [{ key: 'Cache-Control', value: 'no-cache' }] },
      ],
    },
    null,
    2,
  ) + '\n',
);

const into = join(here, '../Resources/Call'), guestFiles = ['app.js', 'index.html', 'style.css', 'icon.svg'];
if (app) {
  rmSync(into, { recursive: true, force: true });
  cpSync(host, into, { recursive: true });
  const intoGuest = join(into, 'guest');
  mkdirSync(intoGuest, { recursive: true });
  for (const file of guestFiles) cpSync(join(guest, file), join(intoGuest, file));
  console.log(`Copied the call page and the guest page into ${into}`);
}
console.log('Built dist/site, dist/vercel and dist/host');

if (check) {
  const built = [...['host.js', 'index.html', 'host.css'].map((f) => [join(host, f), f]), ...guestFiles.map((f) => [join(guest, f), join('guest', f)])];
  const old = built.filter(([file, f]) => !existsSync(join(into, f)) || !readFileSync(file).equals(readFileSync(join(into, f)))).map(([, f]) => f);
  if (old.length) {
    console.error(`Resources/Call is not what Web/ builds: ${old.join(', ')}. Run npm run build -- --app and commit it.`);
    process.exit(1);
  }
  console.log('Resources/Call is what Web/ builds');
}
