import assert from 'node:assert/strict';
import { test } from 'node:test';
import { MemoryStore, type Stored } from '../../src/core/store.ts';
import { RateControl, Uploader, type Progress, type Sender } from '../../src/core/uploader.ts';

const ROOM = 'oc-1';

function piece(seq: number, size = 1000, room = ROOM): Stored {
  return { key: `T/0/0/${seq}`, room, size, order: seq, take: 'T', part: 0, segment: 0, seq, final: false, mime: 'video/mp4', at: 0 };
}

const bytes = (size = 1000) => new Blob([new Uint8Array(size)]);

/** Lets every promise in flight finish. The fakes here never wait on a real timer. */
const settle = () => new Promise((resolve) => setImmediate(resolve));

class FakeSender implements Sender {
  sent: string[] = [];
  /** How many sends fail before they work again. */
  failures = 0;
  async send(item: Stored): Promise<void> {
    if (this.failures > 0) {
      this.failures--;
      throw new Error('The call dropped.');
    }
    this.sent.push(item.key);
  }
}

function deferred() {
  let resolve!: () => void;
  const promise = new Promise<void>((r) => (resolve = r));
  return { promise, resolve };
}

function setUp(t: { after(fn: () => void): void }, options: { window?: number; clock?: () => number; store?: MemoryStore } = {}) {
  const store = options.store ?? new MemoryStore();
  const sender = new FakeSender();
  const progress: Progress[] = [];
  const problems: string[] = [];
  const uploader = new Uploader(store, ROOM, sender, (p) => progress.push(p), (p) => problems.push(p), {
    window: options.window,
    clock: options.clock,
    sleep: async () => undefined,
  });
  uploader.rate.unlimited = true;
  t.after(() => uploader.stop());
  return { store, sender, progress, problems, uploader };
}

test('pieces wait for the host, go out oldest first, and are deleted once the host has them', async (t) => {
  const { store, sender, uploader } = setUp(t);
  await uploader.add(piece(1), bytes());
  await uploader.add(piece(0), bytes());
  await settle();
  assert.deepEqual(sender.sent, []);
  assert.deepEqual(uploader.pending, { chunks: 2, bytes: 2000, sent: 0 });

  uploader.hostHere(true);
  await settle();
  assert.deepEqual(sender.sent, ['T/0/0/0', 'T/0/0/1']);
  assert.equal(uploader.pending.chunks, 2, 'sent is not the same as written');

  await uploader.ack(['T/0/0/0', 'T/0/0/1']);
  assert.deepEqual(uploader.pending, { chunks: 0, bytes: 0, sent: 2000 });
  assert.deepEqual(await store.list(ROOM), []);
});

test('a piece the host answers for twice counts once', async (t) => {
  const { uploader } = setUp(t);
  uploader.hostHere(true);
  await uploader.add(piece(0), bytes());
  await settle();
  await uploader.ack(['T/0/0/0']);
  await uploader.ack(['T/0/0/0', 'T/0/0/0']);
  assert.equal(uploader.pending.sent, 1000);
});

test('when the host drops, what had no answer goes again once they are back', async (t) => {
  const { sender, uploader } = setUp(t);
  uploader.hostHere(true);
  for (const seq of [0, 1, 2]) await uploader.add(piece(seq), bytes());
  await settle();
  await uploader.ack(['T/0/0/0']);
  uploader.hostHere(false);
  assert.equal(uploader.pending.chunks, 2);

  sender.sent = [];
  uploader.hostHere(true);
  await settle();
  assert.deepEqual(sender.sent, ['T/0/0/1', 'T/0/0/2']);
});

test('only a few pieces are out at once', async (t) => {
  const { sender, uploader } = setUp(t, { window: 2 });
  uploader.hostHere(true);
  for (const seq of [0, 1, 2, 3, 4]) await uploader.add(piece(seq), bytes());
  await settle();
  assert.deepEqual(sender.sent, ['T/0/0/0', 'T/0/0/1']);
  await uploader.ack(['T/0/0/0']);
  await settle();
  assert.deepEqual(sender.sent, ['T/0/0/0', 'T/0/0/1', 'T/0/0/2']);
});

test('a piece with no answer for a long time goes again', async (t) => {
  t.mock.timers.enable({ apis: ['setInterval'] });
  let clock = 1000;
  const { sender, uploader } = setUp(t, { clock: () => clock });
  uploader.hostHere(true);
  await uploader.add(piece(0), bytes());
  await settle();
  assert.deepEqual(sender.sent, ['T/0/0/0']);

  clock += 10_000;
  t.mock.timers.tick(2000);
  await settle();
  assert.deepEqual(sender.sent, ['T/0/0/0'], 'not yet');

  clock += 40_000;
  t.mock.timers.tick(2000);
  await settle();
  assert.deepEqual(sender.sent, ['T/0/0/0', 'T/0/0/0']);
});

test('a send that fails is tried again', async (t) => {
  const { sender, uploader } = setUp(t);
  sender.failures = 2;
  uploader.hostHere(true);
  await uploader.add(piece(0), bytes());
  await uploader.add(piece(1), bytes());
  await settle();
  assert.deepEqual(sender.sent, ['T/0/0/0', 'T/0/0/1']);
});

test('a piece counts as waiting from the moment it comes, so the page never ends too early', async (t) => {
  const store = new MemoryStore();
  const putting = deferred(), reading = deferred();
  const put = store.put.bind(store), data = store.data.bind(store);
  store.put = async (item, blob) => {
    await putting.promise;
    return put(item, blob);
  };
  store.data = async (key) => {
    await reading.promise;
    return data(key);
  };
  const { sender, uploader } = setUp(t, { store });
  uploader.hostHere(true);

  const adding = uploader.add(piece(0), bytes());
  assert.equal(uploader.pending.chunks, 1, 'while it is stored');
  putting.resolve();
  await adding;
  await settle();
  assert.equal(uploader.pending.chunks, 1, 'while it is read back to send');
  assert.deepEqual(sender.sent, []);

  reading.resolve();
  await settle();
  assert.deepEqual(sender.sent, ['T/0/0/0']);
  assert.equal(uploader.pending.chunks, 1, 'until the host answers');
  await uploader.ack(['T/0/0/0']);
  assert.equal(uploader.pending.chunks, 0);
});

test('what an earlier visit to the link left is sent, and only for this call', async (t) => {
  const store = new MemoryStore();
  await store.put(piece(3), bytes());
  await store.put(piece(1), bytes());
  await store.put(piece(2, 1000, 'oc-other'), bytes());
  const { sender, uploader } = setUp(t, { store });
  await uploader.load();
  assert.equal(uploader.pending.chunks, 2);
  uploader.hostHere(true);
  await settle();
  assert.deepEqual(sender.sent, ['T/0/0/1', 'T/0/0/3']);
});

test("when the browser can't store a piece, it is kept in memory and still sent", async (t) => {
  const store = new MemoryStore();
  store.put = async () => {
    throw new DOMException('Full', 'QuotaExceededError');
  };
  const { sender, problems, uploader } = setUp(t, { store });
  uploader.hostHere(true);
  await uploader.add(piece(0), bytes());
  await settle();
  assert.deepEqual(problems, ['storage']);
  assert.deepEqual(sender.sent, ['T/0/0/0']);
});

test('sending is paced to the rate', () => {
  let clock = 1000;
  const rate = new RateControl(1000, 500, 25_000, () => clock);
  // 1000 kbit/s is 125,000 bytes a second.
  assert.equal(rate.delay(125_000), 0);
  assert.equal(rate.delay(125_000), 1000, 'after the first second');
  assert.equal(rate.delay(62_500), 2000, 'after the first two');
  clock += 10_000;
  assert.equal(rate.delay(125_000), 0, 'a quiet spell is not saved up');
  rate.unlimited = true;
  assert.equal(rate.delay(125_000_000), 0);
});

test('the rate halves on a poor connection, and never goes below the floor', () => {
  const rate = new RateControl(3000, 500, 25_000, () => 1000);
  rate.quality('poor');
  assert.equal(rate.kbps, 1500);
  rate.quality('lost');
  assert.equal(rate.kbps, 750);
  rate.quality('poor');
  assert.equal(rate.kbps, 500);
});

test('the rate goes up only after 20 seconds of an excellent connection', () => {
  let clock = 0;
  const rate = new RateControl(3000, 500, 4000, () => clock);
  rate.quality('excellent');
  clock = 10_000;
  rate.quality('excellent');
  assert.equal(rate.kbps, 3000);
  clock = 20_000;
  rate.quality('excellent');
  assert.equal(rate.kbps, 3750);

  clock = 30_000;
  rate.quality('good');
  clock = 45_000;
  rate.quality('excellent');
  assert.equal(rate.kbps, 3750, 'a good spell starts the count again');
  clock = 65_000;
  rate.quality('excellent');
  assert.equal(rate.kbps, 4000, 'never above the ceiling');
});
