// Monthly challenges (Strava's monthly challenges, re-cut for Dubai nights
// out): three a month, rotated from a pool so the set changes every month,
// counted from the visit log in that Dubai calendar month. Nothing stored.

import { GROUPS, type BadgeVisit } from "./badges";

export interface Challenge {
  key: string;
  name: string;
  detail: string;
  progress: number;
  goal: number;
  done: boolean;
}

export interface MonthChallenges {
  label: string; // "December 2026"
  daysLeft: number; // including today
  challenges: Challenge[];
}

const DUBAI = 4 * 3_600_000;
const local = (iso: string | number) => new Date((typeof iso === "number" ? iso : Date.parse(iso)) + DUBAI);
const monthKey = (d: Date) => d.getUTCFullYear() * 12 + d.getUTCMonth();

type Rule = (month: BadgeVisit[], before: BadgeVisit[]) => number;
const distinct = (values: (string | null | undefined)[]) => new Set(values.filter(Boolean)).size;

const POOL: { key: string; name: string; detail: string; goal: number; count: Rule }[] = [
  { key: "new-areas", name: "New ground", detail: "Two areas you haven't been out in before", goal: 2,
    count: (month, before) => { const seen = new Set(before.map((v) => v.area)); return distinct(month.map((v) => (seen.has(v.area) ? null : v.area))); } },
  { key: "new-places", name: "Somewhere new", detail: "Three places you've never been", goal: 3,
    count: (month, before) => { const seen = new Set(before.map((v) => v.spotId)); return distinct(month.map((v) => (seen.has(v.spotId) ? null : v.spotId))); } },
  { key: "big-table", name: "Big table", detail: "One night out with four or more of you", goal: 1,
    count: (month) => month.filter((v) => v.companions.length >= 3).length },
  { key: "dealt", name: "Let the group decide", detail: "Two nights that started as a Dealt plan", goal: 2,
    count: (month) => month.filter((v) => v.fromPlan).length },
  { key: "outside", name: "Get outside", detail: "The beach, the water or something active", goal: 1,
    count: (month) => month.filter((v) => ["water", "active"].includes(GROUPS[v.category ?? ""] ?? "")).length },
  { key: "mix", name: "Mix it up", detail: "Three different kinds of night", goal: 3,
    count: (month) => distinct(month.map((v) => GROUPS[v.category ?? ""])) },
];

export function monthlyChallenges(visits: BadgeVisit[], now = Date.now()): MonthChallenges {
  const today = local(now);
  const key = monthKey(today);
  const month = visits.filter((v) => monthKey(local(v.visitedAt)) === key);
  const before = visits.filter((v) => monthKey(local(v.visitedAt)) < key);
  // Steps of two through a pool of six: three different challenges, a new set each month.
  const picked = [0, 2, 4].map((step) => POOL[(key + step) % POOL.length]);
  const lastDay = new Date(Date.UTC(today.getUTCFullYear(), today.getUTCMonth() + 1, 0)).getUTCDate();
  return {
    label: today.toLocaleDateString("en-GB", { month: "long", year: "numeric", timeZone: "UTC" }),
    daysLeft: lastDay - today.getUTCDate() + 1,
    challenges: picked.map(({ key: k, name, detail, goal, count }) => {
      const progress = count(month, before);
      return { key: k, name, detail, goal, progress: Math.min(progress, goal), done: progress >= goal };
    }),
  };
}
