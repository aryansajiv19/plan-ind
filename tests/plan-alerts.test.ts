import test from "node:test";
import assert from "node:assert/strict";
import { alertText } from "@/hooks/use-plan-alerts";

test("alerts only on a real move, never on the first load or a repeat", () => {
  assert.equal(alertText(null, "decided", "Friday", "Il Pastaio"), null, "opening a decided plan is not news");
  assert.equal(alertText("final", "final", "Friday", null), null);
  assert.equal(alertText("pool", "final", "Friday", null), "The final round is open: Friday");
  assert.equal(alertText("final", "decided", "Friday", "Il Pastaio"), "Decided: Il Pastaio");
  assert.equal(alertText("final", "decided", "Friday", null), "Decided: Friday");
  assert.equal(alertText("decided", "final", "Friday", null), "The final round is open: Friday", "a reopen is news too");
});
