// Where a guest's recording waits until the host has it. Every piece goes here first, so a reload, a
// crash or a dropped call loses nothing: the next visit to the link sends what is left. A piece is
// deleted only once the host says it is written on its disk.

import type { ChunkInfo } from './protocol.ts';

export interface Stored extends ChunkInfo {
  key: string;
  /** The call this piece belongs to: the LiveKit room name. */
  room: string;
  size: number;
  /** Order of making, so pieces go out oldest first. */
  order: number;
}

export interface Store {
  put(item: Stored, data: Blob): Promise<void>;
  data(key: string): Promise<Blob | null>;
  remove(key: string): Promise<void>;
  /** Everything waiting for this call, oldest first. */
  list(room: string): Promise<Stored[]>;
  /** Whether pieces survive a reload. */
  readonly lasting: boolean;
}

const DB = 'opencam-guest', VERSION = 1, META = 'meta', DATA = 'data';

export async function openStore(): Promise<Store> {
  try {
    if (typeof indexedDB === 'undefined') throw new Error('no IndexedDB');
    const db = await new Promise<IDBDatabase>((resolve, reject) => {
      const request = indexedDB.open(DB, VERSION);
      request.onupgradeneeded = () => {
        const meta = request.result.createObjectStore(META, { keyPath: 'key' });
        meta.createIndex('room', 'room');
        request.result.createObjectStore(DATA);
      };
      request.onsuccess = () => resolve(request.result);
      request.onerror = () => reject(request.error);
      request.onblocked = () => reject(new Error('blocked'));
    });
    // Ask the browser not to clear this when the disk gets full. It may say no; that's fine.
    navigator.storage?.persist?.().catch(() => undefined);
    // Safari's private windows open one, and then refuse every movie.
    const tx = db.transaction(DATA, 'readwrite');
    tx.objectStore(DATA).put(new Blob(['x']), 'try');
    tx.objectStore(DATA).delete('try');
    const works = await done(tx).then(() => true, () => false);
    // Full, with pieces of an earlier visit in it: those still have to be sent.
    if (!works && !(await result(db.transaction(META, 'readonly').objectStore(META).count()))) return new MemoryStore();
    return new IdbStore(db);
  } catch {
    return new MemoryStore();
  }
}

function done(tx: IDBTransaction): Promise<void> {
  return new Promise((resolve, reject) => {
    tx.oncomplete = () => resolve();
    tx.onerror = () => reject(tx.error);
    tx.onabort = () => reject(tx.error ?? new Error('aborted'));
  });
}

function result<T>(request: IDBRequest<T>): Promise<T> {
  return new Promise((resolve, reject) => {
    request.onsuccess = () => resolve(request.result);
    request.onerror = () => reject(request.error);
  });
}

class IdbStore implements Store {
  readonly lasting = true;
  private readonly db: IDBDatabase;
  constructor(db: IDBDatabase) {
    this.db = db;
  }

  async put(item: Stored, data: Blob): Promise<void> {
    const tx = this.db.transaction([META, DATA], 'readwrite');
    tx.objectStore(DATA).put(data, item.key);
    tx.objectStore(META).put(item);
    await done(tx);
  }

  async data(key: string): Promise<Blob | null> {
    const tx = this.db.transaction(DATA, 'readonly');
    const blob = await result(tx.objectStore(DATA).get(key));
    return blob instanceof Blob ? blob : null;
  }

  async remove(key: string): Promise<void> {
    const tx = this.db.transaction([META, DATA], 'readwrite');
    tx.objectStore(DATA).delete(key);
    tx.objectStore(META).delete(key);
    await done(tx);
  }

  async list(room: string): Promise<Stored[]> {
    const tx = this.db.transaction(META, 'readonly');
    const items = (await result(tx.objectStore(META).index('room').getAll(room))) as Stored[];
    return items.sort((a, b) => a.order - b.order);
  }
}

/** When the browser keeps no data (some private windows): pieces live until the page closes. */
export class MemoryStore implements Store {
  readonly lasting = false;
  private items = new Map<string, { item: Stored; data: Blob }>();

  async put(item: Stored, data: Blob): Promise<void> {
    this.items.set(item.key, { item, data });
  }
  async data(key: string): Promise<Blob | null> {
    return this.items.get(key)?.data ?? null;
  }
  async remove(key: string): Promise<void> {
    this.items.delete(key);
  }
  async list(room: string): Promise<Stored[]> {
    return [...this.items.values()].map((v) => v.item).filter((i) => i.room === room).sort((a, b) => a.order - b.order);
  }
}
