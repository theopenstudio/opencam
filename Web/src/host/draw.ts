// Drawing a picture into a canvas of another shape.

export type Fit = 'cover' | 'contain';

export function drawFit(
  ctx: CanvasRenderingContext2D,
  source: CanvasImageSource,
  sourceWidth: number,
  sourceHeight: number,
  width: number,
  height: number,
  fit: Fit,
): void {
  if (!sourceWidth || !sourceHeight) return;
  const scale = fit === 'cover' ? Math.max(width / sourceWidth, height / sourceHeight) : Math.min(width / sourceWidth, height / sourceHeight);
  const w = sourceWidth * scale, h = sourceHeight * scale;
  ctx.drawImage(source, (width - w) / 2, (height - h) / 2, w, h);
}

/** A landscape, portrait or square size for a picture of this shape, no bigger than 1280 on its long side. */
export function copySize(width: number, height: number): [number, number] {
  if (!width || !height) return [1280, 720];
  const aspect = width / height;
  if (aspect >= 1.2) return [1280, 720];
  if (aspect <= 0.83) return [720, 1280];
  return [960, 960];
}
