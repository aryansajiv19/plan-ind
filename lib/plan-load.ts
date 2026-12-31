import type { Plan, Spot } from "@/lib/types";

/**
 * What the plan page's first load amounts to, once every read is back. A
 * failed read is a retry, never an empty vote: a tally at zero, or "no one's
 * committed yet", would be plausible and wrong.
 */
export function planLoadOutcome({ planError, plan, linksError, spots, votesOk, rsvpsOk, ratingsOk }: {
  planError: boolean;
  plan: Plan | null;
  linksError: boolean;
  spots: Spot[];
  votesOk: boolean;
  rsvpsOk: boolean;
  ratingsOk: boolean;
}): "error" | "notfound" | "ready" {
  if (planError) return "error";
  if (!plan) return "notfound";
  // A gathering plan has no places yet: that is its normal state.
  if (plan.stage === "gathering") return "ready";
  if (linksError || spots.length === 0) return "error";
  return votesOk && rsvpsOk && ratingsOk ? "ready" : "error";
}
