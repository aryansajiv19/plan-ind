import { test } from "node:test";
import assert from "node:assert/strict";
import { monthlyChallenges } from "../lib/challenges";
import type { BadgeVisit } from "../lib/badges";

const v = (visitedAt: string, extra: Partial<BadgeVisit> = {}): BadgeVisit =>
  ({ visitedAt, spotId: "s1", category: "dinner", area: "JBR", companions: [], fromPlan: false, ...extra });

const DEC = Date.parse("2026-12-13T12:00:00+04:00");

test("three different challenges, and a different set next month", () => {
  const dec = monthlyChallenges([], DEC).challenges.map((c) => c.key);
  const jan = monthlyChallenges([], Date.parse("2027-01-10T12:00:00+04:00")).challenges.map((c) => c.key);
  assert.equal(new Set(dec).size, 3);
  assert.notDeepEqual(dec, jan);
});

test("label and days left follow the Dubai calendar", () => {
  const m = monthlyChallenges([], DEC);
  assert.equal(m.label, "December 2026");
  assert.equal(m.daysLeft, 19);
  // 22:00 UTC on 30 Nov is already 1 December in Dubai.
  assert.equal(monthlyChallenges([], Date.parse("2026-11-30T22:00:00Z")).label, "December 2026");
});

// Every rule comes round within six months: shift the timeline a month at a
// time and read each challenge from the month that shows it.
function progressByKey(visits: BadgeVisit[]): Map<string, number> {
  const seen = new Map<string, number>();
  for (let m = 0; m < 6; m++) {
    const shift = (t: string | number) => { const d = new Date(t); d.setUTCMonth(d.getUTCMonth() + m); return d; };
    const shifted = visits.map((x) => ({ ...x, visitedAt: shift(x.visitedAt).toISOString() }));
    for (const c of monthlyChallenges(shifted, shift(DEC).getTime()).challenges) seen.set(c.key, c.progress);
  }
  return seen;
}

test("only this month counts; 'new' means not seen before this month", () => {
  const seen = progressByKey([
    v("2026-11-20T12:00:00Z", { spotId: "old", area: "JBR" }),
    v("2026-12-02T12:00:00Z", { spotId: "old", area: "JBR", companions: ["a", "b"], fromPlan: true, category: "beach" }),
    v("2026-12-05T12:00:00Z", { spotId: "n1", area: "Marina", category: "nightlife" }),
    v("2026-12-09T12:00:00Z", { spotId: "n2", area: "JBR", category: "padel" }),
  ]);
  assert.equal(seen.size, 6);
  assert.equal(seen.get("new-areas"), 1); // Marina; JBR was the month before
  assert.equal(seen.get("new-places"), 2); // n1, n2; "old" was the month before
  assert.equal(seen.get("big-table"), 0); // three of you is not four
  assert.equal(seen.get("dealt"), 1);
  assert.equal(seen.get("outside"), 1); // two qualify, capped at the goal
  assert.equal(seen.get("mix"), 3);
});

test("four of you makes a big table", () => {
  assert.equal(progressByKey([v("2026-12-02T12:00:00Z", { companions: ["a", "b", "c"] })]).get("big-table"), 1);
});
