// LiveKit tokens, the way OpenCam makes them: a JWT signed with HS256 by the API secret.
// The test server runs with --dev, whose key is `devkey` and secret `secret`.
import { createHmac } from 'node:crypto';

export interface TokenOptions {
  identity: string;
  room: string;
  name?: string;
  /** Seconds it lasts. */
  ttl?: number;
  key?: string;
  secret?: string;
  /** Guests set their own name. */
  canUpdateOwnMetadata?: boolean;
  canPublishSources?: string[];
  /** Has to be let in, as with a link for one email. */
  waits?: boolean;
  /** Runs the room, as OpenCam does from the Mac. */
  admin?: boolean;
}

export function token(o: TokenOptions): string {
  const at = Math.floor(Date.now() / 1000);
  const header = { alg: 'HS256', typ: 'JWT' };
  const payload = {
    iss: o.key ?? 'devkey',
    sub: o.identity,
    nbf: at - 10,
    exp: at + (o.ttl ?? 3600),
    ...(o.name ? { name: o.name } : {}),
    video: {
      room: o.room,
      roomJoin: true,
      canPublish: true,
      canSubscribe: !o.waits,
      canPublishData: !o.waits,
      ...(o.canUpdateOwnMetadata ? { canUpdateOwnMetadata: true } : {}),
      ...(o.waits ? { canPublishSources: ['camera'] } : {}),
      ...(o.admin ? { roomAdmin: true, roomCreate: true, roomList: true } : {}),
      ...(o.canPublishSources ? { canPublishSources: o.canPublishSources } : {}),
    },
  };
  const b64 = (value: object) => Buffer.from(JSON.stringify(value)).toString('base64url');
  const data = `${b64(header)}.${b64(payload)}`;
  return `${data}.${createHmac('sha256', o.secret ?? 'secret').update(data).digest('base64url')}`;
}
