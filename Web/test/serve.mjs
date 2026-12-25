// Serves the built pages for the tests: dist/site at /, dist/host at /host/, and like Vercel would,
// dist/vercel's short links at /j/<code> and its function at /api/join, with the test server's keys.
import { createServer } from 'node:http';
import { readFile } from 'node:fs/promises';
import { Readable } from 'node:stream';
import { extname, join, normalize } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

const root = fileURLToPath(new URL('../dist/', import.meta.url));
const port = Number(process.env.PORT ?? 4173);
const types = { '.html': 'text/html', '.js': 'text/javascript', '.css': 'text/css', '.svg': 'image/svg+xml', '.map': 'application/json', '.jpg': 'image/jpeg', '.png': 'image/png' };

process.env.LIVEKIT_URL ??= 'ws://127.0.0.1:7880';
process.env.LIVEKIT_API_KEY ??= 'devkey';
process.env.LIVEKIT_API_SECRET ??= 'secret';
const { default: joinFunction } = await import(pathToFileURL(join(root, 'vercel/api/join.mjs')).href);

function where(path) {
  if (path.startsWith('/host/')) return [join(root, 'host'), path.slice('/host'.length)];
  if (/^\/j\/[A-Za-z0-9_-]{20,200}$/.test(path)) return [join(root, 'vercel'), '/j/index.html'];
  if (path.startsWith('/j/')) return [join(root, 'vercel'), path];
  return [join(root, 'site'), path];
}

createServer(async (request, response) => {
  const url = new URL(request.url ?? '/', `http://127.0.0.1:${port}`);
  if (url.pathname === '/api/join') {
    const answer = await joinFunction.fetch(new Request(url, {
      method: request.method,
      headers: Object.entries(request.headers).filter(([, value]) => typeof value === 'string'),
      ...(request.method === 'POST' ? { body: Readable.toWeb(request), duplex: 'half' } : {}),
    }));
    response.writeHead(answer.status, Object.fromEntries(answer.headers)).end(Buffer.from(await answer.arrayBuffer()));
    return;
  }
  const path = decodeURIComponent(url.pathname);
  const [base, rest] = where(path);
  let file = normalize(join(base, rest));
  if (!file.startsWith(base)) return response.writeHead(403).end();
  if (file.endsWith('/')) file += 'index.html';
  try {
    const body = await readFile(file);
    response.writeHead(200, { 'content-type': types[extname(file)] ?? 'application/octet-stream', 'cache-control': 'no-store' }).end(body);
  } catch {
    response.writeHead(404).end('not found');
  }
}).listen(port, '127.0.0.1', () => console.log(`serving dist on http://127.0.0.1:${port}`));
