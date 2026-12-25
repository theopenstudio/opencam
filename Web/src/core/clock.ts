// How a guest's clock relates to the host page's. The host asks the guest the time and notes when it
// asked and when the answer came. The guest's answer was given about halfway between, give or take
// half the round trip. The quickest round trips are the truest, so the best recent one wins.
// Clocks on two computers also drift apart a little, so only recent samples count.

export interface ClockSample {
  /** Host time = guest time + offset. */
  offset: number;
  /** Half the round trip: the offset is right to within this many milliseconds. */
  error: number;
  /** When it was measured, host time. */
  at: number;
}

export class ClockEstimate {
  private samples: ClockSample[] = [];
  private readonly keepFor: number;
  private readonly keepAtMost: number;

  constructor(keepFor = 60_000, keepAtMost = 30) {
    this.keepFor = keepFor;
    this.keepAtMost = keepAtMost;
  }

  /** `sent` and `received` are host times around the question, `guest` the guest's answer. */
  add(sent: number, guest: number, received: number): ClockSample | null {
    if (!(received >= sent) || !Number.isFinite(guest)) return null;
    const sample = { offset: (sent + received) / 2 - guest, error: (received - sent) / 2, at: received };
    this.samples.push(sample);
    this.samples = this.samples.filter((s) => received - s.at <= this.keepFor).slice(-this.keepAtMost);
    return sample;
  }

  /** The best recent sample, or nothing yet. */
  get best(): ClockSample | null {
    let best: ClockSample | null = null;
    for (const s of this.samples) if (!best || s.error < best.error) best = s;
    return best;
  }

  /** A guest time on the host's clock, or nothing before the first answer. */
  toHost(guestTime: number): { at: number; error: number } | null {
    const best = this.best;
    return best ? { at: guestTime + best.offset, error: best.error } : null;
  }

  get count(): number {
    return this.samples.length;
  }
}
