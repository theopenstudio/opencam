// The small picture somebody at the door shows the host.

import { FACE_BYTES, FACE_WIDTH } from '../core/door.ts';

/** What the video shows now, as a JPEG in base64 without its `data:` head. Empty: there is no picture. */
export function smallFace(video: HTMLVideoElement): string {
  const { videoWidth, videoHeight } = video;
  if (!videoWidth || !videoHeight || video.readyState < 2) return '';
  const canvas = document.createElement('canvas');
  for (const width of [FACE_WIDTH, 112, 80]) {
    canvas.width = width;
    canvas.height = Math.min(width * 2, Math.round((width * videoHeight) / videoWidth));
    canvas.getContext('2d')!.drawImage(video, 0, 0, canvas.width, canvas.height);
    for (const quality of [0.75, 0.55, 0.35]) {
      const url = canvas.toDataURL('image/jpeg', quality), data = url.slice(url.indexOf(',') + 1);
      if (url.startsWith('data:image/jpeg') && data.length * 0.75 <= FACE_BYTES) return data;
    }
  }
  return '';
}
