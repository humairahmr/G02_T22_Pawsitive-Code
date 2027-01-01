// Pure availability rules for the AI day finder, kept apart from Firebase so
// they can be tested without the emulator (see test/availability.test.js).

/** Malaysia is UTC+8 all year, and the app stores local session times. */
const MALAYSIA_OFFSET_HOURS = 8;

export interface Candidate {
  date: string; // "2030-01-02"
  time?: string; // "11:00" or "11:00 AM", studio (Malaysia) time
}

/** Blocked days from studioConfig docs. The app saves them as `blockedDays`. */
export function blockedDaysFrom(configs: Array<Record<string, unknown>>): Set<string> {
  const days = new Set<string>();
  for (const data of configs) {
    // `blockedDates` is read too, in case an older document still uses it.
    for (const field of ["blockedDays", "blockedDates"]) {
      const list = data[field];
      if (!Array.isArray(list)) continue;
      for (const d of list) {
        if (typeof d === "string") days.add(d.slice(0, 10));
      }
    }
  }
  return days;
}

/** "11:00", "11:00 AM" or "2:30 PM" as minutes after midnight. */
export function parseTime(time: string): number | null {
  const m = /^(\d{1,2}):(\d{2})\s*([AaPp][Mm])?$/.exec(time.trim());
  if (!m) return null;
  let hour = Number(m[1]);
  const minute = Number(m[2]);
  const meridiem = m[3]?.toUpperCase();
  if (meridiem === "PM" && hour < 12) hour += 12;
  if (meridiem === "AM" && hour === 12) hour = 0;
  if (hour > 23 || minute > 59) return null;
  return hour * 60 + minute;
}

/**
 * The UTC hour locks a session holds, in the same format as the app's
 * `slotKeys` (e.g. "2030-01-02T02" for 10 AM Malaysia time).
 */
export function slotKeysFor(date: string, startMinutes: number, durationMinutes: number): string[] {
  const [y, mo, d] = date.split("-").map(Number);
  const startUtc = Date.UTC(y, mo - 1, d, 0, startMinutes) - MALAYSIA_OFFSET_HOURS * 3_600_000;
  const endUtc = startUtc + durationMinutes * 60_000;
  const keys: string[] = [];
  let hour = Math.floor(startUtc / 3_600_000) * 3_600_000;
  while (hour < endUtc) {
    keys.push(new Date(hour).toISOString().slice(0, 13));
    hour += 3_600_000;
  }
  return keys;
}

/** True for bookings that no longer hold their slot. */
function releasesSlot(data: Record<string, any>): boolean {
  const dep = data.deposit?.status;
  const bal = data.balance?.status;
  return dep === "cancelled" || dep === "rejected" || bal === "cancelled";
}

/**
 * Every UTC hour taken by an active booking. New bookings carry `slotKeys`
 * for their whole package length. Older ones without them are counted from
 * `session.when` (local time) for `durationHours`, or one hour.
 */
export function busySlotKeys(bookings: Array<Record<string, any>>): Set<string> {
  const busy = new Set<string>();
  for (const data of bookings) {
    if (releasesSlot(data)) continue;
    if (Array.isArray(data.slotKeys) && data.slotKeys.length > 0) {
      for (const key of data.slotKeys) {
        if (typeof key === "string") busy.add(key);
      }
      continue;
    }
    const when = data.session?.when;
    if (typeof when !== "string" || when.length < 16) continue;
    const start = parseTime(when.slice(11, 16));
    if (start === null) continue;
    const hours = Number(data.durationHours) > 0 ? Number(data.durationHours) : 1;
    for (const key of slotKeysFor(when.slice(0, 10), start, hours * 60)) busy.add(key);
  }
  return busy;
}

/**
 * Drops candidates on blocked days and candidates whose whole session
 * (start time plus [durationMinutes]) would overlap a booking. A candidate
 * with no time is dropped if the day has any booking.
 */
export function filterCandidates(
  candidates: unknown[],
  blockedDays: Set<string>,
  busy: Set<string>,
  durationMinutes: number
): Candidate[] {
  const busyDays = new Set([...busy].map((key) => dayOfSlotKey(key)));
  const kept: Candidate[] = [];
  for (const c of candidates) {
    const candidate: Candidate | null =
      typeof c === "string"
        ? { date: c.slice(0, 10) }
        : c && typeof c === "object"
        ? {
            date: String((c as Record<string, unknown>).date ?? "").slice(0, 10),
            time: (c as Record<string, unknown>).time
              ? String((c as Record<string, unknown>).time)
              : undefined,
          }
        : null;
    if (!candidate || !/^\d{4}-\d{2}-\d{2}$/.test(candidate.date)) continue;
    if (blockedDays.has(candidate.date)) continue;
    if (!candidate.time) {
      if (!busyDays.has(candidate.date)) kept.push(candidate);
      continue;
    }
    const start = parseTime(candidate.time);
    if (start === null) continue;
    const needed = slotKeysFor(candidate.date, start, durationMinutes);
    if (needed.some((key) => busy.has(key))) continue;
    kept.push(candidate);
  }
  return kept;
}

/** The Malaysia date a UTC hour key falls on. */
function dayOfSlotKey(key: string): string {
  const utc = Date.parse(`${key}:00:00Z`);
  return new Date(utc + MALAYSIA_OFFSET_HOURS * 3_600_000).toISOString().slice(0, 10);
}

export interface PromptInput {
  candidates: unknown[];
  sessionType: string;
  timeOfDay: string;
  /** Length of the chosen package in hours. Missing or 0 means one hour. */
  durationHours?: number;
  bookings: Array<Record<string, any>>;
  packages: Array<Record<string, any>>;
  configs: Array<Record<string, any>>;
}

/**
 * Builds the Gemini prompt from the stored bookings, packages and studio
 * settings, listing only candidates where the whole session is free.
 */
export function buildDayFinderPrompt(input: PromptInput): { candidates: Candidate[]; prompt: string } {
  const blockedDays = blockedDaysFrom(input.configs);
  const rules = [
    "Exclude blocked dates and already-booked slots.",
    "Prioritize dates sharing a town with an existing shoot.",
    "Maternity sessions are best between weeks 28 and 34 of pregnancy.",
  ];
  for (const data of input.configs) {
    if (Array.isArray(data.days)) rules.push(`Configured working days: ${data.days.length}`);
  }
  if (blockedDays.size > 0) rules.push(`Blocked days: ${[...blockedDays].sort().join(", ")}`);

  const active = input.bookings.filter((data) => !releasesSlot(data));
  const busy = busySlotKeys(active);
  const bookingsSummary = active.map((data) => {
    const when = typeof data.session?.when === "string" ? data.session.when : "";
    const label = when ? `${when.slice(0, 10)} ${when.slice(11, 16)}` : String(data.dateLabel ?? "scheduled date");
    const location = data.session?.location ? ` (${data.session.location})` : "";
    return `${data.packageName ?? "Session"} on ${label}${location}`;
  });
  const packagesSummary = input.packages.map(
    (p) => `${p.name ?? p.id} (${p.category ?? "General"}, RM${p.price ?? 0})`
  );

  const hours = Number(input.durationHours);
  const durationMinutes = hours > 0 ? Math.round(hours * 60) : 60;
  const candidates = filterCandidates(input.candidates, blockedDays, busy, durationMinutes);

  const prompt = [
    `Rank these available photography dates for a ${input.timeOfDay} ${input.sessionType} session (${durationMinutes / 60} hours) and give a short 5-word reason for each.`,
    `Current bookings: ${JSON.stringify(bookingsSummary)}.`,
    `Available packages: ${JSON.stringify(packagesSummary)}.`,
    `Studio rules: ${JSON.stringify(rules)}.`,
    `Only choose from these available candidates: ${JSON.stringify(candidates)}.`,
    "Reply in JSON array [{date, reason}].",
  ].join("\n");
  return { candidates, prompt };
}
