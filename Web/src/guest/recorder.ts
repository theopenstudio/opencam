// The guest's recorder: like the shared one, but it always ends.
import { PieceRecorder, type RecorderEvents, type RecorderOptions } from '../core/recorder.ts';

/** A recorder that hasn't answered this long after it was asked to stop never will. */
const LAST_WORD = 5000;

/** Safari's recorder never answers a stop when the mic gave it nothing. Whoever waits for it has to go on all the same. */
export class GuestRecorder extends PieceRecorder {
  private readonly giveUp: () => void;

  constructor(stream: MediaStream, options: RecorderOptions, on: RecorderEvents) {
    let next = 0, over = false;
    super(stream, options, {
      started: (at, mime) => void (over || on.started(at, mime)),
      piece: (piece) => {
        // What comes after it was given up belongs to nothing any more.
        if (over) return;
        next = piece.seq + 1;
        on.piece(piece);
      },
      stopped: (why) => {
        if (over) return;
        over = true;
        on.stopped(why);
      },
    });
    this.giveUp = () => {
      if (over) return;
      over = true;
      on.piece({ seq: next, data: new Blob([], { type: options.mime }), final: true });
      on.stopped("The recorder didn't answer.");
    };
  }

  override stop(): Promise<void> {
    if (!this.running) return super.stop();
    const late = new Promise<void>((resolve) => setTimeout(() => (this.giveUp(), resolve()), LAST_WORD));
    return Promise.race([super.stop(), late]);
  }
}
