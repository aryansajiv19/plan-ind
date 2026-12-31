import { test, expect } from "@playwright/test";
import { signInAsMember } from "./local-stack";
import { canProvision, withPlan, SEEDED, FILLER } from "./plan-factory";

// The database is a long way from Dubai, so reads that wait for each other
// are the plan page's load time. Here the plan's own answer is held back until
// the page has also asked for the places, votes, replies and ratings. A page
// that asks for them one after another never does, and never opens.
test("the plan page asks for everything at once, not one read after another", async ({ context, page, baseURL }) => {
  test.skip(!canProvision(), "needs the local stack to mint an account");
  await signInAsMember(context, baseURL!, `Loader ${Date.now()}`);
  await withPlan({ title: "E2E parallel load", spotIds: [...Object.values(SEEDED), ...FILLER].slice(0, 9) }, async (planId) => {
    const waiting = new Set(["plan_spots", "votes", "rsvps", "ratings"]);
    let release = () => {};
    const allAsked = new Promise<void>((resolve) => { release = resolve; });
    page.on("request", (request) => {
      if (request.method() !== "GET") return;
      waiting.delete(new URL(request.url()).pathname.split("/").pop()!);
      if (waiting.size === 0) release();
    });
    await page.route("**/rest/v1/plans?*", async (route) => { await allAsked; await route.continue(); });

    await page.goto(`/plan/${planId}`);
    await expect.poll(() => [...waiting], { timeout: 15_000, message: "these reads waited for the plan to answer first" }).toEqual([]);
    await expect(page.locator(".vote-shell")).toBeVisible();
    await expect(page.locator(".vote-options-grid")).toBeVisible();
    release();
  });
});
