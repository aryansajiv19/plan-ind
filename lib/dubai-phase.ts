// Dubai clock helpers for dates and opening hours. Pure functions, no DOM.

/**
 * The hour of day in Dubai, 0-23, for a given instant.
 *
 * Uses `Intl` with an explicit time zone rather than a fixed +04:00 offset:
 * the offset happens to be constant today (the UAE does not observe DST), but
 * hardcoding it is the kind of assumption that silently rots.
 */
export function dubaiHour(now: Date = new Date()): number {
  const hour = new Intl.DateTimeFormat("en-GB", {
    timeZone: "Asia/Dubai",
    hour: "2-digit",
    hour12: false,
  }).format(now);
  // "24" is a legal en-GB rendering of midnight; normalise it to 0.
  return Number(hour) % 24;
}

/** Minutes since midnight in Dubai, 0-1439, for a given instant. */
export function dubaiMinuteOfDay(now: Date = new Date()): number {
  const parts = new Intl.DateTimeFormat("en-GB", {
    timeZone: "Asia/Dubai",
    hour: "2-digit",
    minute: "2-digit",
    hour12: false,
  }).formatToParts(now);
  const part = (type: string) => Number(parts.find((p) => p.type === type)?.value ?? 0);
  return (part("hour") % 24) * 60 + part("minute");
}

// P23: a plan's time is entered and shown as Dubai wall time wherever the
// host is. The UAE has no daylight saving, so +04:00 is exact all year.
/** An ISO instant as the "YYYY-MM-DDTHH:mm" a datetime-local input shows, in Dubai. */
export function toDubaiInput(iso: string): string {
  return new Date(Date.parse(iso) + 4 * 3_600_000).toISOString().slice(0, 16);
}

/** A datetime-local value read as Dubai wall time, as an ISO instant; null if it isn't one. */
export function fromDubaiInput(value: string): string | null {
  if (!/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}$/.test(value)) return null;
  const ms = Date.parse(`${value}:00+04:00`);
  return Number.isNaN(ms) ? null : new Date(ms).toISOString();
}
