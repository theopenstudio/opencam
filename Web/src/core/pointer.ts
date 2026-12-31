export const POINT = 'opencam.point.1';

export function position(width: number, height: number, videoWidth: number, videoHeight: number, left: number, top: number) {
  if (![width, height, videoWidth, videoHeight].every(n => Number.isFinite(n) && n > 0)) return null;
  const scale = Math.min(width / videoWidth, height / videoHeight);
  const x = (left - width / 2) / (scale * videoWidth) + 0.5;
  const y = (top - height / 2) / (scale * videoHeight) + 0.5;
  return x >= 0 && x <= 1 && y >= 0 && y <= 1 ? { x, y } : null;
}

export function readPoint(data: Uint8Array, share?: string) {
  if (!share || data.length > 200) return null;
  try {
    const p = JSON.parse(new TextDecoder().decode(data));
    if (p.share !== share || !Number.isFinite(p.x) || !Number.isFinite(p.y) ||
        p.x < 0 || p.x > 1 || p.y < 0 || p.y > 1 || typeof p.click !== 'boolean') return null;
    return { x: p.x as number, y: p.y as number, click: p.click as boolean, share };
  } catch { return null; }
}
