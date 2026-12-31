import test from "node:test";
import assert from "node:assert/strict";
import { planLoadOutcome } from "../lib/plan-load.ts";
import type { Plan, Spot } from "../lib/types.ts";

// The plan page's first load reads everything at once, so one decision has to
// say what the screen is. Each failure must stay a retry, never a plausible
// empty vote (lib/CLAUDE.md: empty, refused and truncated are different).
const plan = (stage: string) => ({ id: "p", stage }) as unknown as Plan;
const spot = { id: "s" } as unknown as Spot;
const good = { planError: false, plan: plan("pool"), linksError: false, spots: [spot], votesOk: true, rsvpsOk: true, ratingsOk: true };

test("everything read: ready", () => {
  assert.equal(planLoadOutcome(good), "ready");
});

test("a failed plan read is an error, not a missing plan", () => {
  assert.equal(planLoadOutcome({ ...good, planError: true, plan: null }), "error");
});

test("no row and no error is a missing plan, whatever the other reads did", () => {
  assert.equal(planLoadOutcome({ ...good, plan: null, spots: [], votesOk: false }), "notfound");
});

test("a gathering plan has no places yet, and that is its normal state", () => {
  assert.equal(planLoadOutcome({ ...good, plan: plan("gathering"), spots: [] }), "ready");
});

test("any later stage without places is an error, never a cardless vote", () => {
  for (const stage of ["pool", "final", "decided"]) {
    assert.equal(planLoadOutcome({ ...good, plan: plan(stage), spots: [] }), "error", stage);
  }
  assert.equal(planLoadOutcome({ ...good, linksError: true }), "error");
});

test("a tally, replies or ratings that could not be read are never shown as none", () => {
  assert.equal(planLoadOutcome({ ...good, votesOk: false }), "error");
  assert.equal(planLoadOutcome({ ...good, rsvpsOk: false }), "error");
  assert.equal(planLoadOutcome({ ...good, ratingsOk: false }), "error");
});
