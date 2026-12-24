// The email a guest link is for. The address itself is never in the link and never goes through the call: the
// page and OpenCam compare what is made from it. The same as `GuestEmail` in OpenCam's Swift code.

/** Lowercase, without spaces around it. null: it isn't an address. */
export function cleanEmail(text: string): string | null {
  const email = text.trim().normalize('NFC').toLowerCase();
  return new TextEncoder().encode(email).length <= 254 && /^[^\s@<>,;:"]+@[^\s@<>,;:"]+\.[^\s@<>,;:".]+$/.test(email) ? email : null;
}

/** In the link, so the page can say right away that it is for someone else. Two bytes: it says almost nothing about the address. */
export async function emailCheck(email: string, guest: string): Promise<string> {
  return [...(await digest('opencam check 1', email, guest)).slice(0, 2)].map((b) => b.toString(16).padStart(2, '0')).join('');
}

/** What the guest shows OpenCam. It can't be made from the link, only from the address. */
export async function emailProof(email: string, guest: string): Promise<string> {
  return btoa(String.fromCharCode(...(await digest('opencam email 1', email, guest)))).replace(/\+/g, '-').replace(/\//g, '_').replace(/=/g, '');
}

async function digest(what: string, email: string, guest: string): Promise<Uint8Array> {
  return new Uint8Array(await crypto.subtle.digest('SHA-256', new TextEncoder().encode(`${what}|${guest}|${cleanEmail(email) ?? email}`)));
}
