import { test } from "node:test";
import assert from "node:assert/strict";
import { badges, weekIndex, weeklyStreak, type BadgeVisit } from "../lib/badges";

const v = (visitedAt: string, extra: Partial<BadgeVisit> = {}): BadgeVisit =>
  ({ visitedAt, spotId: "s1", category: "dinner", area: "JBR", companions: [], fromPlan: false, ...extra });

// 2026-12-14 is a Monday.
const NOW = Date.parse("2026-12-16T12:00:00+04:00"); // Wednesday

test("weeks break on Monday, Dubai time", () => {
  assert.equal(weekIndex("2026-12-13T23:30:00+04:00") + 1, weekIndex("2026-12-14T00:30:00+04:00"));
  assert.equal(weekIndex("2026-12-14T00:30:00+04:00"), weekIndex("2026-12-20T23:00:00+04:00"));
});

test("streak counts consecutive weeks ending this week", () => {
  const s = weeklyStreak([v("2026-12-15"), v("2026-12-09"), v("2026-12-01"), v("2026-11-10")], NOW);
  assert.deepEqual(s, { weeks: 3, atRisk: false, best: 3 });
});

test("streak survives until Sunday, then breaks", () => {
  assert.deepEqual(weeklyStreak([v("2026-12-09"), v("2026-12-02")], NOW), { weeks: 2, atRisk: true, best: 2 });
  const later = Date.parse("2026-12-22T12:00:00+04:00");
  assert.deepEqual(weeklyStreak([v("2026-12-09"), v("2026-12-02")], later), { weeks: 0, atRisk: false, best: 2 });
});

test("no visits: nothing earned, no streak", () => {
  assert.deepEqual(weeklyStreak([], NOW), { weeks: 0, atRisk: false, best: 0 });
  assert.ok(badges([], NOW).every((b) => !b.earned && b.progress === 0));
});

test("badges count distinct areas, kinds, people and repeat places", () => {
  const visits = [
    v("2026-12-15", { area: "JBR", category: "dinner", companions: ["a", "b"] }),
    v("2026-12-09", { area: "Marina", category: "nightlife", companions: ["b", "c"], fromPlan: true }),
    v("2026-12-01", { area: "Kite Beach", category: "beach", companions: ["d", "e"] }),
  ];
  const by = Object.fromEntries(badges(visits, NOW).map((b) => [b.key, b]));
  assert.equal(by.first.earned, true);
  assert.equal(by.explorer.progress, 3);
  assert.equal(by["all-rounder"].progress, 3);
  assert.equal(by.crew.earned, true);
  assert.equal(by.local.progress, 3);
  assert.equal(by.local.earned, true);
  assert.equal(by.decider.progress, 1);
  assert.equal(by["on-a-roll"].progress, 3);
});
