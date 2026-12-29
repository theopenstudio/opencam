/** The body's bytes. null: there is none, or it is more than `most`. It stops reading as soon as it is too big. */
export async function readRaw(request: Request, most: number): Promise<Buffer | null> {
  if (Number(request.headers.get('content-length') ?? 0) > most || !request.body) return null;
  const reader = request.body.getReader(), parts: Uint8Array[] = [];
  let total = 0;
  try {
    for (;;) {
      const { done, value } = await reader.read();
      if (done) break;
      total += value.byteLength;
      if (total > most) {
        void reader.cancel().catch(() => undefined);
        return null;
      }
      parts.push(value);
    }
    return Buffer.concat(parts);
  } catch {
    return null;
  }
}
