// The call quality copy of a guest: what this page sees and hears of them, recorded here as it comes in.
// It is kept in case the guest's own full quality copy doesn't arrive, and it is the only copy of a
// guest whose browser can't make one. The picture is drawn into a canvas of one size first, so the
// call changing the guest's size as the connection changes never breaks the file.

import { PieceRecorder, pickMime, type Piece } from '../core/recorder.ts';
import { copySize, drawFit } from './draw.ts';

export interface CopyEvents {
  started(segment: number, at: number, mime: string, width: number, height: number): void;
  piece(segment: number, piece: Piece): void;
  stopped(segment: number, why: string): void;
}

export class CallCopy {
  readonly mime = pickMime();
  private readonly canvas = document.createElement('canvas');
  private readonly ctx = this.canvas.getContext('2d')!;
  private recorder: PieceRecorder | null = null;
  private canvasTrack: MediaStreamTrack | null = null;
  private timer: ReturnType<typeof setInterval> | null = null;
  private readonly video: HTMLVideoElement;
  private readonly name: () => string;
  private readonly showsPicture: () => boolean;
  private readonly nextSegment: () => number;
  private readonly events: CopyEvents;

  /** `nextSegment` counts on when the guest comes back: a number used before is a file OpenCam has already. */
  constructor(video: HTMLVideoElement, name: () => string, showsPicture: () => boolean, nextSegment: () => number, events: CopyEvents) {
    this.video = video;
    this.name = name;
    this.showsPicture = showsPicture;
    this.nextSegment = nextSegment;
    this.events = events;
  }

  get running(): boolean {
    return !!this.recorder;
  }

  /** Starts a new segment with this sound. */
  start(audio: MediaStreamTrack | null): void {
    if (!this.mime || this.recorder) return;
    const [width, height] = copySize(this.video.videoWidth, this.video.videoHeight);
    this.canvas.width = width;
    this.canvas.height = height;
    this.draw();
    this.timer = setInterval(() => this.draw(), 1000 / 30);
    const stream = this.canvas.captureStream(30);
    this.canvasTrack = stream.getVideoTracks()[0];
    if (audio && audio.readyState === 'live') stream.addTrack(audio);
    const segment = this.nextSegment();
    this.recorder = new PieceRecorder(
      stream,
      { mime: this.mime, videoBitsPerSecond: 2_500_000, audioBitsPerSecond: 128_000 },
      {
        started: (at, mime) => this.events.started(segment, at, mime, width, height),
        piece: (piece) => this.events.piece(segment, piece),
        stopped: (why) => this.events.stopped(segment, why),
      },
    );
    this.recorder.start();
  }

  async stop(): Promise<void> {
    const recorder = this.recorder;
    this.recorder = null;
    if (this.timer) clearInterval(this.timer);
    this.timer = null;
    await recorder?.stop();
    // Only the canvas's track: the guest's sound belongs to the call.
    this.canvasTrack?.stop();
    this.canvasTrack = null;
  }

  /** The guest's sound changed, so the copy goes on in a new segment. */
  async restart(audio: MediaStreamTrack | null): Promise<void> {
    if (!this.recorder) return;
    await this.stop();
    this.start(audio);
  }

  private draw(): void {
    const { width, height } = this.canvas, ctx = this.ctx, video = this.video;
    ctx.fillStyle = '#0b0d12';
    ctx.fillRect(0, 0, width, height);
    if (this.showsPicture() && video.readyState >= 2 && video.videoWidth) {
      drawFit(ctx, video, video.videoWidth, video.videoHeight, width, height, 'contain');
      return;
    }
    ctx.fillStyle = 'rgba(255, 255, 255, 0.8)';
    ctx.font = `300 ${Math.round(height / 12)}px -apple-system, "Helvetica Neue", sans-serif`;
    ctx.textAlign = 'center';
    ctx.textBaseline = 'middle';
    ctx.fillText(this.name(), width / 2, height / 2);
  }
}
