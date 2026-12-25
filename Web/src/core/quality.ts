// When a guest's connection is weak enough to say so.
//
// LiveKit's own word turns to "poor" for much less than that: a smaller copy of the picture was asked for, a tab
// is in the background, or the computer is busy, all with a perfect line. So it counts only together with what is
// really missing here, and only when it lasts.

export interface Heard {
  /** LiveKit's word: excellent, good, poor, lost or unknown. */
  word: string;
  /** Packets that came and packets that never did, since the start. */
  received: number;
  lost: number;
  /** Pictures a second now. null: no camera on, or not known. */
  fps: number | null;
}

/** The share of packets missing that can be heard and seen. */
export const LOSS = 0.05;
export const FEW_PICTURES = 10;
/** How long it has to be bad before it's said, and good before it's taken back, in milliseconds. */
export const BAD_FOR = 8_000;
export const GOOD_FOR = 4_000;

export class Quality {
  private before: Heard | null = null;
  private turned: number | null = null;
  weak = false;

  /** Call it every couple of seconds. True when `weak` changed. */
  add(now: number, heard: Heard): boolean {
    const was = this.before;
    this.before = heard;
    // A new track counts from 0 again.
    const got = was ? Math.max(0, heard.received - was.received) : 0;
    const lost = was ? Math.max(0, heard.lost - was.lost) : 0;
    const missing = got + lost > 0 && lost / (got + lost) >= LOSS;
    const slow = heard.fps !== null && heard.fps < FEW_PICTURES;
    const bad = heard.word === 'lost' || (heard.word === 'poor' && (missing || slow));
    if (bad === this.weak) {
      this.turned = null;
      return false;
    }
    this.turned ??= now;
    if (now - this.turned < (bad ? BAD_FOR : GOOD_FOR)) return false;
    this.weak = bad;
    this.turned = null;
    return true;
  }
}
