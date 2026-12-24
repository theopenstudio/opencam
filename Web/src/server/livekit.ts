// A guest's LiveKit token, made by the site's function from a short link's code. The same claims OpenCam
// puts in a long link's token (README.md, Tokens).

import { createHmac } from 'node:crypto';

export interface GuestTokenOptions {
  key: string;
  secret: string;
  room: string;
  identity: string;
  /** Seconds since 1970. */
  expires: number;
  /** Seconds since 1970. */
  now: number;
  /** The link is for one email: until the host lets them in, they only show their camera, and see and hear nothing. */
  waits?: boolean;
}

export function guestToken(o: GuestTokenOptions): string {
  const header = { alg: 'HS256', typ: 'JWT' };
  const payload = {
    iss: o.key,
    sub: o.identity,
    nbf: o.now - 10,
    exp: o.expires,
    video: {
      room: o.room,
      roomJoin: true,
      canPublish: true,
      canSubscribe: !o.waits,
      canPublishData: !o.waits,
      canUpdateOwnMetadata: true,
      canPublishSources: o.waits ? ['camera'] : ['camera', 'microphone'],
    },
  };
  const part = (value: object) => Buffer.from(JSON.stringify(value)).toString('base64url');
  const data = `${part(header)}.${part(payload)}`;
  return `${data}.${createHmac('sha256', o.secret).update(data).digest('base64url')}`;
}
