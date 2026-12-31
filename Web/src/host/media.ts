// The host's own camera and mic for the call.
//
// OpenCam records the camera at its own size, so this page must never change it. It asks for the camera
// at exactly the size and frame rate OpenCam set; macOS then has no reason to switch the camera's
// format. The call gets a smaller copy, drawn into a canvas, when the camera is bigger than 1080p.
// Or OpenCam can hand pictures over itself (`frames`), and the page never opens the camera at all.

import type { CameraSource, MicSource, ScreenSource } from '../core/protocol.ts';
import { drawFit } from './draw.ts';

export interface Feed {
  track: MediaStreamTrack;
  close(): void;
}

function single(track: MediaStreamTrack, also: () => void = () => undefined): Feed {
  return {
    track,
    close() {
      track.stop();
      also();
    },
  };
}

async function find(kind: MediaDeviceKind, label: string): Promise<string | null> {
  const devices = await navigator.mediaDevices.enumerateDevices().catch(() => [] as MediaDeviceInfo[]);
  return devices.find((d) => d.kind === kind && d.label === label)?.deviceId ?? null;
}

export async function openCamera(source: CameraSource): Promise<Feed | null> {
  if (source.kind === 'none') return null;
  if (source.kind === 'frames') return frames(source);
  const rate: MediaTrackConstraints = source.fps ? { frameRate: { ideal: source.fps } } : {};
  const exact: MediaTrackConstraints = source.width && source.height
    ? { width: { exact: source.width }, height: { exact: source.height }, ...rate }
    : { width: { ideal: 1280 }, height: { ideal: 720 }, ...rate };
  const near: MediaTrackConstraints = source.width && source.height
    ? { width: { ideal: source.width }, height: { ideal: source.height }, ...rate }
    : exact;
  const open = async (device?: string): Promise<MediaStreamTrack> => {
    const id: MediaTrackConstraints = device ? { deviceId: { exact: device } } : {};
    const stream = await navigator.mediaDevices
      .getUserMedia({ video: { ...id, ...exact } })
      .catch((error) => {
        if ((error as DOMException)?.name !== 'OverconstrainedError') throw error;
        return navigator.mediaDevices.getUserMedia({ video: { ...id, ...near } });
      });
    return stream.getVideoTracks()[0];
  };
  // Names of cameras show only once one is open, so open the first, then switch if it's another.
  let track = await open();
  if (source.label && track.label !== source.label) {
    const device = await find('videoinput', source.label);
    if (device) {
      track.stop();
      track = await open(device);
    }
  }
  const { width = 0, height = 0 } = track.getSettings();
  return width * height > 1920 * 1080 ? smaller(track) : single(track);
}

export async function openMic(source: MicSource | null): Promise<MediaStreamTrack | null> {
  if (!source) return null;
  // Echo removal on: the guest is heard from this Mac's speakers when there are no headphones.
  const processing: MediaTrackConstraints = { echoCancellation: true, noiseSuppression: true, autoGainControl: true };
  const open = async (device?: string) => {
    const stream = await navigator.mediaDevices.getUserMedia({ audio: { ...processing, ...(device ? { deviceId: { exact: device } } : {}) } });
    return stream.getAudioTracks()[0];
  };
  let track = await open();
  if (source.label && track.label !== source.label) {
    const device = await find('audioinput', source.label);
    if (device) {
      track.stop();
      track = await open(device);
    }
  }
  return track;
}

/** A smaller copy of a big camera, for the call. */
function smaller(track: MediaStreamTrack): Feed {
  const { width = 1920, height = 1080 } = track.getSettings();
  const [w, h] = width >= height ? [1920, Math.round((1920 * height) / width / 2) * 2] : [Math.round((1920 * width) / height / 2) * 2, 1920];
  const video = document.createElement('video');
  video.muted = true;
  video.playsInline = true;
  video.srcObject = new MediaStream([track]);
  void video.play().catch(() => undefined);
  const canvas = document.createElement('canvas');
  canvas.width = w;
  canvas.height = h;
  const ctx = canvas.getContext('2d')!;
  const timer = setInterval(() => {
    if (video.readyState >= 2) drawFit(ctx, video, video.videoWidth, video.videoHeight, w, h, 'cover');
  }, 1000 / 30);
  const out = canvas.captureStream(30).getVideoTracks()[0];
  return {
    track: out,
    close() {
      clearInterval(timer);
      out.stop();
      track.stop();
      video.srcObject = null;
    },
  };
}

export interface ScreenFeed extends Feed {
  /** OpenCam has a new picture. */
  next(): void;
  /** It already is this one. */
  is(source: ScreenSource | null): boolean;
}

/**
 * The shared screen, drawn into a canvas the call sends. OpenCam says when there is a new picture. A still
 * screen has none, so the last one is drawn again now and then: a guest who joins then sees it too.
 */
export function openScreen(source: ScreenSource): ScreenFeed {
  const canvas = document.createElement('canvas');
  canvas.width = source.width;
  canvas.height = source.height;
  const ctx = canvas.getContext('2d', { alpha: false })!;
  ctx.fillStyle = '#000';
  ctx.fillRect(0, 0, canvas.width, canvas.height);
  let busy = false, again = false, closed = false;
  const next = async (): Promise<void> => {
    if (closed) return;
    if (busy) {
      again = true;
      return;
    }
    busy = true;
    try {
      const response = await fetch(source.url, { cache: 'no-store' });
      if (response.status === 200) {
        const bitmap = await createImageBitmap(await response.blob());
        if (!closed) {
          ctx.fillRect(0, 0, canvas.width, canvas.height);
          drawFit(ctx, bitmap, bitmap.width, bitmap.height, canvas.width, canvas.height, 'contain');
        }
        bitmap.close();
      } else if (!closed) ctx.drawImage(canvas, 0, 0);
    } catch {
      // The next picture will do.
    } finally {
      busy = false;
      if (again) {
        again = false;
        void next();
      }
    }
  };
  void next();
  const track = canvas.captureStream(source.fps).getVideoTracks()[0];
  // Sharp text matters more than smooth movement.
  track.contentHint = 'detail';
  return {
    track,
    next: () => void next(),
    is: (other) => !!other && other.share === source.share && other.url === source.url && other.width === source.width && other.height === source.height && other.fps === source.fps,
    close() {
      closed = true;
      track.stop();
    },
  };
}

/** Pictures OpenCam serves, one per request, drawn into a canvas the call sends. */
function frames(source: { url: string; fps?: number; width?: number; height?: number }): Feed {
  const fps = Math.min(Math.max(source.fps ?? 15, 1), 30);
  const canvas = document.createElement('canvas');
  canvas.width = source.width ?? 1280;
  canvas.height = source.height ?? 720;
  const ctx = canvas.getContext('2d')!;
  ctx.fillStyle = '#000';
  ctx.fillRect(0, 0, canvas.width, canvas.height);
  let busy = false;
  const timer = setInterval(async () => {
    if (busy) return;
    busy = true;
    try {
      const response = await fetch(source.url, { cache: 'no-store' });
      if (response.ok) {
        const bitmap = await createImageBitmap(await response.blob());
        ctx.fillRect(0, 0, canvas.width, canvas.height);
        drawFit(ctx, bitmap, bitmap.width, bitmap.height, canvas.width, canvas.height, 'contain');
        bitmap.close();
      }
    } catch {
      // The next picture will do.
    } finally {
      busy = false;
    }
  }, 1000 / fps);
  const track = canvas.captureStream(fps).getVideoTracks()[0];
  return single(track, () => clearInterval(timer));
}
