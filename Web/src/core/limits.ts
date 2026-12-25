// What one guest can have the host page do at a time. Their page never comes near these: it sends six pieces at once, of two
// seconds each. A changed one could send without end.

/** Pieces on their way in, or on their way to OpenCam. */
export const PIECES_MOST = 12;
export const PIECES_BYTES_MOST = 256 * 1024 * 1024;
/** Started, stopped and failed, together, in ten seconds. */
export const NOTES_MOST = 40;
/** Hellos in ten seconds. A page says one each time it connects, and asks again a few times without an answer. */
export const HELLOS_MOST = 20;
/** Chat kept for somebody whose page hasn't said hello yet. */
export const LATER_MOST = 100;

/** How much of one guest is held in memory. */
export class Intake {
  private count = 0;
  private bytes = 0;

  /** false: too much is here already. It isn't taken and isn't answered, so their page sends it again later. */
  take(size: number): boolean {
    if (this.count >= PIECES_MOST || this.bytes + size > PIECES_BYTES_MOST) return false;
    this.count += 1;
    this.bytes += size;
    return true;
  }

  done(size: number): void {
    this.count -= 1;
    this.bytes -= size;
  }
}

/** At most `most` in `span` milliseconds. */
export class Rate {
  private times: number[] = [];
  private readonly most: number;
  private readonly span: number;

  constructor(most: number, span: number) {
    this.most = most;
    this.span = span;
  }

  ok(at: number): boolean {
    this.times = this.times.filter((t) => at - t < this.span);
    if (this.times.length >= this.most) return false;
    this.times.push(at);
    return true;
  }
}

/** Reads to the end, and keeps nothing once it is more than was said. null: it was. */
export async function readUpTo(parts: AsyncIterable<Uint8Array>, most: number): Promise<Uint8Array[] | null> {
  let all: Uint8Array[] | null = [], total = 0;
  for await (const part of parts) {
    total += part.byteLength;
    if (total > most) all = null;
    all?.push(part);
  }
  return all;
}
