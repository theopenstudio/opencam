// Which word a guest reads. OpenCam marks a stream's link at its end: `#stream` on a short link, `&w=stream` among what
// a long link carries. It is only a word: who gets in, what is asked and what is recorded don't look at it.

export function linkWord(hash: string): 'stream' | 'call' {
  const after = hash.replace(/^#/, '');
  return after === 'stream' || new URLSearchParams(after).get('w') === 'stream' ? 'stream' : 'call';
}
