import type { DoorCode } from './invite.ts';

/** Evaluate the current instant in the host's zone. Both occurrences of a repeated local minute count. */
export function deadline(policy: unknown, code: DoorCode, now: number): number | null {
  if (!policy || typeof policy !== 'object' || !Number.isFinite(now)) return null;
  const { link, hours } = policy as { link?: unknown; hours?: Record<string, unknown> };
  if (link !== code.link || !hours) return null;
  const { weekday, start, end, zone, expires } = hours;
  if (typeof zone !== 'string' || zone.length > 80 || !/^(UTC|[A-Za-z_]+\/[A-Za-z0-9_+/-]+)$/.test(zone) ||
      typeof start !== 'number' || typeof end !== 'number' || !Number.isInteger(start) || !Number.isInteger(end) ||
      start < 0 || end > 1440 || start >= end || typeof expires !== 'number' || !Number.isInteger(expires) ||
      expires < code.expires || expires > 0xffffffff || now >= code.expires * 1000) return null;
  try {
    const parts = new Intl.DateTimeFormat('en-US', { timeZone: zone, weekday: 'short', hourCycle: 'h23', hour: '2-digit', minute: '2-digit' }).formatToParts(now);
    const value = (type: string) => parts.find(p => p.type === type)?.value ?? '';
    const day = ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'].indexOf(value('weekday')) + 1;
    const minute = Number(value('hour')) * 60 + Number(value('minute'));
    if (!day || weekday !== day || !value('hour') || !value('minute') || !(minute >= start && minute < end)) return null;
    return Math.min(code.expires, (Math.floor(now / 60000) + 1) * 60);
  } catch { return null; }
}
