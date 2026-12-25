// Sends a guest's recording to the host, piece by piece, while they talk. Pieces wait in the store
// until the host says it wrote them, so nothing is lost when the call drops: they go again when the
// host is back. The host may get a piece twice and keeps one.
//
// Sending shares the guest's connection with the call itself, so it is paced. It starts at a few
// megabits, goes up slowly while LiveKit says the connection is excellent and halves when it says
// poor. Once the call is over it goes as fast as it can.

import type { Store, Stored } from './store.ts';

export interface Sender {
  /** Sends one piece to the host. Resolves once it is handed to the network. */
  send(item: Stored, data: Blob): Promise<void>;
}

export interface Progress {
  /** Pieces the host doesn't have yet. */
  chunks: number;
  bytes: number;
  /** Bytes the host has, since this page opened. */
  sent: number;
}

/** kbit/s is bits per millisecond. */
export class RateControl {
  private nextFree = 0;
  /** When the connection last turned excellent, or null while it isn't. */
  private excellentSince: number | null = null;
  unlimited = false;
  kbps: number;
  private readonly min: number;
  private readonly max: number;
  private readonly clock: () => number;

  constructor(kbps = 3000, min = 500, max = 25_000, clock: () => number = () => performance.now()) {
    this.kbps = kbps;
    this.min = min;
    this.max = max;
    this.clock = clock;
  }

  /** LiveKit's word for the connection: excellent, good, poor or lost. Call it every few seconds. */
  quality(word: string): void {
    const t = this.clock();
    if (word === 'poor' || word === 'lost') {
      this.kbps = Math.max(this.min, this.kbps / 2);
      this.excellentSince = null;
    } else if (word === 'excellent') {
      if (this.excellentSince === null) this.excellentSince = t;
      else if (t - this.excellentSince >= 20_000) {
        this.kbps = Math.min(this.max, this.kbps * 1.25);
        this.excellentSince = t;
      }
    } else {
      this.excellentSince = null;
    }
  }

  /** How long to wait before sending this many bytes, in milliseconds. */
  delay(bytes: number): number {
    if (this.unlimited) return 0;
    const t = this.clock();
    const start = Math.max(t, this.nextFree);
    this.nextFree = start + (bytes * 8) / this.kbps;
    return start - t;
  }
}

export interface UploaderOptions {
  /** Pieces out at once without an answer. */
  window?: number;
  /** Send a piece again when no answer came in this long. */
  resendAfter?: number;
  clock?: () => number;
  sleep?: (ms: number) => Promise<void>;
}

export class Uploader {
  readonly rate = new RateControl();
  private waiting: Stored[] = [];
  private flying = new Map<string, { item: Stored; at: number }>();
  /** Pieces the store couldn't keep, held here instead. */
  private memory = new Map<string, Blob>();
  /** Keys the host answered for, so a piece that went twice counts once. */
  private acked = new Set<string>();
  private open = false;
  private pumping = false;
  /** Pieces being put in the store: already counted as waiting. */
  private adding = new Map<string, number>();
  /** The piece on its way out of `waiting`, while its data is read and its turn comes. */
  private holding: Stored | null = null;
  private sent = 0;
  private timer: ReturnType<typeof setInterval> | null = null;
  private readonly window: number;
  private readonly resendAfter: number;
  private readonly clock: () => number;
  private readonly sleep: (ms: number) => Promise<void>;
  private readonly store: Store;
  private readonly room: string;
  private readonly sender: Sender;
  private readonly onProgress: (progress: Progress) => void;
  private readonly onProblem: (problem: 'storage') => void;

  constructor(
    store: Store,
    room: string,
    sender: Sender,
    onProgress: (progress: Progress) => void,
    onProblem: (problem: 'storage') => void = () => undefined,
    options: UploaderOptions = {},
  ) {
    this.store = store;
    this.room = room;
    this.sender = sender;
    this.onProgress = onProgress;
    this.onProblem = onProblem;
    this.window = options.window ?? 6;
    this.resendAfter = options.resendAfter ?? 45_000;
    this.clock = options.clock ?? (() => performance.now());
    this.sleep = options.sleep ?? ((ms) => new Promise((resolve) => setTimeout(resolve, ms)));
  }

  /** Picks up what an earlier visit to this link left. */
  async load(): Promise<void> {
    const known = new Set([...this.waiting.map((i) => i.key), ...this.flying.keys()]);
    for (const item of await this.store.list(this.room)) if (!known.has(item.key)) this.waiting.push(item);
    this.waiting.sort((a, b) => a.order - b.order);
    this.report();
    void this.pump();
  }

  async add(item: Stored, data: Blob): Promise<void> {
    // Counted at once, so whoever waits for everything to be sent never misses a piece on its way in.
    this.adding.set(item.key, item.size);
    this.report();
    try {
      await this.store.put(item, data);
    } catch {
      this.memory.set(item.key, data);
      this.onProblem('storage');
    }
    this.adding.delete(item.key);
    this.waiting.push(item);
    this.waiting.sort((a, b) => a.order - b.order);
    this.report();
    void this.pump();
  }

  /** The host wrote these. */
  async ack(keys: string[]): Promise<void> {
    for (const key of keys) {
      if (this.acked.has(key)) continue;
      this.acked.add(key);
      const flying = this.flying.get(key);
      const index = this.waiting.findIndex((i) => i.key === key);
      const item = flying?.item ?? (index >= 0 ? this.waiting[index] : undefined);
      this.flying.delete(key);
      if (index >= 0) this.waiting.splice(index, 1);
      this.memory.delete(key);
      if (item) this.sent += item.size;
      await this.store.remove(key).catch(() => undefined);
    }
    this.report();
    void this.pump();
  }

  /** Whether the host is in the call to take pieces. */
  hostHere(here: boolean): void {
    this.open = here;
    if (!here) {
      // Answers for these may never come. They go again when the host is back.
      for (const { item } of this.flying.values()) this.waiting.push(item);
      this.flying.clear();
      this.waiting.sort((a, b) => a.order - b.order);
    }
    if (here && !this.timer) this.timer = setInterval(() => this.tick(), 2000);
    if (!here && this.timer) {
      clearInterval(this.timer);
      this.timer = null;
    }
    this.report();
    void this.pump();
  }

  get pending(): Progress {
    let bytes = 0;
    for (const i of this.waiting) bytes += i.size;
    for (const { item } of this.flying.values()) bytes += item.size;
    for (const size of this.adding.values()) bytes += size;
    if (this.holding) bytes += this.holding.size;
    return { chunks: this.waiting.length + this.flying.size + this.adding.size + (this.holding ? 1 : 0), bytes, sent: this.sent };
  }

  stop(): void {
    this.hostHere(false);
  }

  private tick(): void {
    const t = this.clock();
    let late = false;
    for (const [key, { item, at }] of this.flying) {
      if (t - at < this.resendAfter) continue;
      this.flying.delete(key);
      this.waiting.push(item);
      late = true;
    }
    if (late) this.waiting.sort((a, b) => a.order - b.order);
    void this.pump();
  }

  private report(): void {
    this.onProgress(this.pending);
  }

  private async pump(): Promise<void> {
    if (this.pumping) return;
    this.pumping = true;
    try {
      while (this.open && this.waiting.length && this.flying.size < this.window) {
        const item = this.waiting.shift()!;
        if (this.acked.has(item.key)) continue;
        // Still counted while it is read and waits its turn, so nobody thinks everything is sent.
        this.holding = item;
        const data = this.memory.get(item.key) ?? (await this.store.data(item.key).catch(() => null));
        if (!data) {
          this.holding = null;
          continue; // Answered while it waited.
        }
        const wait = this.rate.delay(item.size);
        if (wait > 0) await this.sleep(wait);
        this.holding = null;
        if (!this.open) {
          this.waiting.unshift(item);
          break;
        }
        if (this.acked.has(item.key)) continue;
        this.flying.set(item.key, { item, at: this.clock() });
        try {
          await this.sender.send(item, data);
        } catch {
          // The call dropped mid-piece. Try again in a moment.
          if (this.flying.delete(item.key)) {
            this.waiting.unshift(item);
            this.waiting.sort((a, b) => a.order - b.order);
          }
          await this.sleep(2000);
        }
      }
    } finally {
      this.pumping = false;
    }
  }
}
