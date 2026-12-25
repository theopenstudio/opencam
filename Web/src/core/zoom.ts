// Zooming into the shared screen with two fingers. Only the numbers: phone.ts moves the picture.

export interface Zoom {
  scale: number;
  /** How far the picture is moved, in points, before anything is clamped to its edges. */
  x: number;
  y: number;
}

export interface Size {
  width: number;
  height: number;
}

export const WHOLE: Zoom = { scale: 1, x: 0, y: 0 };
export const MOST = 6;
/** What a double tap zooms to. */
export const TWICE = 2.5;

/** The picture as it lies in its box: all of it shows, so there can be bars at two sides. */
export function fitted(box: Size, picture: Size): Size {
  if (!(picture.width > 0 && picture.height > 0)) return box;
  const by = Math.min(box.width / picture.width, box.height / picture.height);
  return { width: picture.width * by, height: picture.height * by };
}

/** Never smaller than whole, and never pulled away from the edge of the box it covers. */
export function held(zoom: Zoom, box: Size, picture: Size): Zoom {
  const scale = Math.min(MOST, Math.max(1, zoom.scale));
  if (scale === 1) return WHOLE;
  const fit = fitted(box, picture);
  const keep = (at: number, size: number, room: number) => {
    const most = Math.max(0, (size * scale - room) / 2);
    return Math.min(most, Math.max(-most, at)) + 0;
  };
  return { scale, x: keep(zoom.x, fit.width, box.width), y: keep(zoom.y, fit.height, box.height) };
}

/** Zooms by `by`, with the spot at `at` staying where it is. `at` is measured from the middle of the box. */
export function around(zoom: Zoom, by: number, at: { x: number; y: number }): Zoom {
  const scale = Math.min(MOST, Math.max(1, zoom.scale * by)), real = scale / zoom.scale;
  return { scale, x: at.x - (at.x - zoom.x) * real, y: at.y - (at.y - zoom.y) * real };
}

export type Corner = 'top-left' | 'top-right' | 'bottom-left' | 'bottom-right';

/** The corner nearest to where a small picture was let go. */
export function corner(at: { x: number; y: number }, box: Size): Corner {
  return `${at.y < box.height / 2 ? 'top' : 'bottom'}-${at.x < box.width / 2 ? 'left' : 'right'}`;
}
