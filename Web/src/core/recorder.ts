// Records a stream into MP4 pieces with the browser's own MediaRecorder. Each piece is what the
// recorder hands over every `timeslice`; pieces in order, joined, are one MP4 file.
//
// OpenCam reads MP4 with AVFoundation, which can't open WebM, so only MP4 is used. Chrome on a Mac or
// Windows and Safari make H.264 with AAC. Chrome on Linux has no AAC and makes H.264 with Opus.
// Firefox makes no MP4 at all: those guests are in the call but only the call quality copy is kept.

/**
 * Best first. A browser that says yes to none can't make the full quality copy. H.264 is named
 * before plain `video/mp4`, because Chrome picks VP9 for that, which AVFoundation can't be trusted to read.
 */
export const MIME_CHOICES = [
  'video/mp4;codecs=avc1,mp4a.40.2',
  'video/mp4;codecs=avc1.640028,mp4a.40.2',
  'video/mp4;codecs=avc1.4d0028,mp4a.40.2',
  'video/mp4;codecs=avc1.42E01E,mp4a.40.2',
  'video/mp4;codecs=avc1,opus',
  'video/mp4',
];

export function pickMime(supported: (type: string) => boolean = canRecord): string {
  for (const type of MIME_CHOICES) if (supported(type)) return type;
  return '';
}

function canRecord(type: string): boolean {
  return typeof MediaRecorder !== 'undefined' && MediaRecorder.isTypeSupported(type);
}

/** A bitrate that keeps a talking head clean at this size, in bits per second. */
export function videoBitrate(width: number, height: number, kbps?: number): number {
  if (kbps && kbps > 0) return Math.round(Math.min(Math.max(kbps, 500), 50_000) * 1000);
  const pixels = width * height;
  if (pixels > 1920 * 1080) return 12_000_000;
  if (pixels > 1280 * 720) return 6_000_000;
  if (pixels > 640 * 480) return 3_500_000;
  return 2_000_000;
}

export const AUDIO_BITRATE = 160_000;
export const TIMESLICE = 2000;
/** A recorder that hasn't answered this long after it was asked to stop never will. */
export const LAST_WORD = 5000;

export interface Piece {
  seq: number;
  data: Blob;
  /**
   * The last piece: the recorder has stopped. It is always empty, a mark that nothing more is coming,
   * because browsers can hand over more than one piece after they are asked to stop.
   */
  final: boolean;
}

export interface RecorderEvents {
  /** The recorder is running. `at` is `now()` then, `mime` what it really records. */
  started(at: number, mime: string): void;
  piece(piece: Piece): void;
  /** After the final piece. `why` is empty when it was asked to stop. */
  stopped(why: string): void;
}

export interface RecorderOptions {
  mime: string;
  videoBitsPerSecond: number;
  audioBitsPerSecond?: number;
  timeslice?: number;
  /** For tests: the clock to stamp the start with. */
  clock?: () => number;
}

/** One run of the recorder over a stream. Start it once; stop it once. */
export class PieceRecorder {
  private recorder: MediaRecorder | null = null;
  private seq = 0;
  private why = '';
  private done: Promise<void>;
  private finish!: () => void;
  private stopping = false;
  private over = false;
  private readonly stream: MediaStream;
  private readonly options: RecorderOptions;
  private readonly on: RecorderEvents;

  constructor(stream: MediaStream, options: RecorderOptions, on: RecorderEvents) {
    this.stream = stream;
    this.options = options;
    this.on = on;
    this.done = new Promise((resolve) => (this.finish = resolve));
  }

  get running(): boolean {
    return this.recorder?.state === 'recording' || this.recorder?.state === 'paused';
  }

  start(): void {
    const clock = this.options.clock ?? (() => performance.timeOrigin + performance.now());
    const slice = this.options.timeslice ?? TIMESLICE;
    const recorder = new MediaRecorder(this.stream, {
      mimeType: this.options.mime,
      videoBitsPerSecond: this.options.videoBitsPerSecond,
      audioBitsPerSecond: this.options.audioBitsPerSecond ?? AUDIO_BITRATE,
      // Chrome writes an MP4 piece only at a key frame, and without this it makes one key frame for
      // the whole recording: nothing would be sent until the end. Browsers that don't know it ignore it.
      videoKeyFrameIntervalDuration: slice,
    } as MediaRecorderOptions);
    this.recorder = recorder;
    let startedAt = clock();
    let told = false;
    const tellStarted = () => {
      if (told) return;
      told = true;
      this.on.started(startedAt, recorder.mimeType || this.options.mime);
    };
    recorder.onstart = () => {
      startedAt = clock();
      tellStarted();
    };
    recorder.ondataavailable = (event) => {
      tellStarted();
      if (event.data.size > 0 && !this.over) this.on.piece({ seq: this.seq++, data: event.data, final: false });
    };
    recorder.onerror = (event) => {
      const error = (event as unknown as { error?: DOMException }).error;
      this.why = error?.name ? `${error.name}: ${error.message}` : 'The recorder failed.';
    };
    recorder.onstop = () => {
      if (this.over) return;
      tellStarted();
      this.close();
    };
    recorder.start(slice);
  }

  private close(): void {
    this.over = true;
    this.on.piece({ seq: this.seq++, data: new Blob([], { type: this.options.mime }), final: true });
    this.on.stopped(this.why);
    this.finish();
  }

  /** Resolves once the last piece is out. */
  stop(): Promise<void> {
    if (!this.recorder || this.recorder.state === 'inactive') {
      if (!this.stopping) this.finish();
      return this.done;
    }
    this.stopping = true;
    this.recorder.stop();
    // Safari's never answers when the mic gave it nothing. Whoever waits for this has to go on all the same.
    setTimeout(() => {
      if (this.over) return;
      this.why ||= "The recorder didn't answer.";
      this.close();
    }, LAST_WORD);
    return this.done;
  }
}
