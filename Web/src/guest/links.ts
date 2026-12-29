// The web addresses in a chat message. Only http and https become links, and what is read stays exactly what was sent.

export interface Part {
  text: string;
  /** Set on an address: where it goes. */
  href?: string;
}

/** An address runs to a space, an angle bracket, a double quote or the punctuation of Chinese and Japanese. */
const ADDRESS = /https?:\/\/[^\s<>"`、。！？（）「」]+/gi;
const AFTER = new Set(`.,!?;:'’”»…`);
const BRACKETS: Record<string, string> = { ')': '(', ']': '[', '}': '{' };

/** Without what belongs to the sentence: punctuation, and a closing bracket the address didn't open. */
function trimmed(address: string): string {
  const open = (bracket: string) => address.split(bracket).length - 1;
  const spare: Record<string, number> = {};
  for (const [close, start] of Object.entries(BRACKETS)) spare[close] = open(close) - open(start);
  let end = address.length;
  for (;;) {
    const last = address[end - 1]!;
    if (AFTER.has(last)) end -= 1;
    else if ((spare[last] ?? 0) > 0) {
      spare[last]! -= 1;
      end -= 1;
    } else return address.slice(0, end);
  }
}

function webAddress(text: string): string | undefined {
  if (!/^https?:\/\/[^/\\?#]/i.test(text)) return undefined;
  try {
    const url = new URL(text);
    return url.protocol === 'http:' || url.protocol === 'https:' ? url.href : undefined;
  } catch {
    return undefined;
  }
}

/** The message in pieces, in order. Put together they are the message. */
export function links(message: string): Part[] {
  const parts: Part[] = [];
  let done = 0;
  for (const match of message.matchAll(ADDRESS)) {
    const at = match.index, before = /\S*$/.exec(message.slice(0, at))![0];
    // Part of a longer word, or inside a `javascript:`, `data:` or `file:` address.
    if (/[A-Za-z0-9_]$/.test(before) || /(javascript|data|file):/i.test(before)) continue;
    const text = trimmed(match[0]), href = webAddress(text);
    if (!href) continue;
    if (at > done) parts.push({ text: message.slice(done, at) });
    parts.push({ text, href });
    done = at + text.length;
  }
  if (done < message.length) parts.push({ text: message.slice(done) });
  return parts;
}
