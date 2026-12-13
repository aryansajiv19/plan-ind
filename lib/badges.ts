// Weekly streak and badges, counted from the visit log (never stored: a
// stat that can disagree with the thing it counts is worse than no stat).
// Weeks are Dubai weeks starting Monday.

export interface BadgeVisit {
  visitedAt: string; // ISO date or timestamp
  spotId: string;
  category: string | null;
  area: string | null;
  companions: string[]; // names or person ids, one per companion
  fromPlan: boolean;
}

export interface Streak {
  /** Weeks in a row with a visit, ending this week or last week. */
  weeks: number;
  /** True when the run is alive but this week has no visit yet. */
  atRisk: boolean;
  best: number;
}

export interface Badge {
  key: string;
  name: string;
  detail: string;
  progress: number;
  goal: number;
  earned: boolean;
}

export const GROUPS: Record<string, string> = {
  dinner: "food", cafe: "food", brunch: "food", dessert: "food", shisha: "food",
  vibes: "night", nightlife: "night", live_music: "night", karaoke: "night",
  beach: "water", beach_club: "water", water: "water",
  sports: "active", padel: "active", adventure: "active", outdoors: "active", games: "active",
  movie: "leisure", culture: "leisure", wellness: "leisure", shopping: "leisure", family: "leisure", escape: "leisure",
}; // mirrors category_group() in supabase/schema.sql

const DAY = 86_400_000;
const DUBAI = 4 * 3_600_000;

/** Index of the Dubai week (Monday start) a moment falls in. */
export function weekIndex(iso: string | number): number {
  const local = (typeof iso === "number" ? iso : Date.parse(iso)) + DUBAI;
  // 1970-01-01 was a Thursday; shift so weeks break on Monday.
  return Math.floor((local / DAY + 3) / 7);
}

export function weeklyStreak(visits: BadgeVisit[], now = Date.now()): Streak {
  const weeks = new Set(visits.map((v) => weekIndex(v.visitedAt)));
  const thisWeek = weekIndex(now);
  let best = 0;
  for (const w of weeks) {
    if (weeks.has(w - 1)) continue; // count each run once, from its start
    let length = 1;
    while (weeks.has(w + length)) length++;
    best = Math.max(best, length);
  }
  const end = weeks.has(thisWeek) ? thisWeek : weeks.has(thisWeek - 1) ? thisWeek - 1 : null;
  if (end === null) return { weeks: 0, atRisk: false, best };
  let length = 0;
  while (weeks.has(end - length)) length++;
  return { weeks: length, atRisk: end !== thisWeek, best };
}

export function badges(visits: BadgeVisit[], now = Date.now()): Badge[] {
  const count = (values: (string | null)[]) => new Set(values.filter(Boolean)).size;
  const perSpot = new Map<string, number>();
  for (const v of visits) perSpot.set(v.spotId, (perSpot.get(v.spotId) ?? 0) + 1);
  const make = (key: string, name: string, detail: string, progress: number, goal: number): Badge =>
    ({ key, name, detail, progress: Math.min(progress, goal), goal, earned: progress >= goal });
  return [
    make("first", "First night out", "Log your first visit", visits.length, 1),
    make("regular", "Regular", "Ten visits logged", visits.length, 10),
    make("explorer", "Explorer", "Five different areas of Dubai", count(visits.map((v) => v.area)), 5),
    make("all-rounder", "All-rounder", "Food, a night out, the water, sport and downtime", count(visits.map((v) => GROUPS[v.category ?? ""] ?? null)), 5),
    make("crew", "Crew", "Out with five different people", count(visits.flatMap((v) => v.companions)), 5),
    make("decider", "Decider", "Three nights that started as a Dealt plan", visits.filter((v) => v.fromPlan).length, 3),
    make("local", "Local", "The same place three times", Math.max(0, ...perSpot.values()), 3),
    make("on-a-roll", "On a roll", "Four weeks in a row", weeklyStreak(visits, now).best, 4),
  ];
}
