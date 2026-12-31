import { test, expect } from "@playwright/test";
import { localAdmin, signInAsMember } from "./local-stack";
import { canProvision, withGatheringPlan, withPlan, SEEDED, FILLER } from "./plan-factory";

const NINE = [...Object.values(SEEDED), ...FILLER].slice(0, 9);

// Realtime's catch-up reads the same tables on every join, so both tests cut
// the socket: only the page's own first load can satisfy them.
test.beforeEach(async ({ page }) => {
  test.skip(!canProvision(), "needs the local stack to mint an account");
  await page.routeWebSocket(/realtime/, () => {});
});

// The database is a long way from Dubai, so reads that wait for each other
// are the plan page's load time. Here the plan's own answer is held back until
// the page has also asked for the places, votes, replies and ratings. A page
// that asks for them one after another never does, and never opens.
test("the plan page asks for everything at once, not one read after another", async ({ context, page, baseURL }) => {
  await signInAsMember(context, baseURL!, `Loader ${Date.now()}`);
  await withPlan({ title: "E2E parallel load", spotIds: NINE }, async (planId) => {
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
    await expect(page.locator(".vote-options-grid")).toBeVisible();
  });
});

// The plan can move on while the slowest of those reads is still out. The
// page must not settle on the stage it read first.
test("a deal made while a friend's page is still loading reaches that page", async ({ context, page, baseURL }) => {
  const member = await signInAsMember(context, baseURL!, `Early ${Date.now()}`);
  await withGatheringPlan({ title: "E2E dealt mid load", createdBy: member.userId }, async (planId) => {
    let release = () => {};
    const dealt = new Promise<void>((resolve) => { release = resolve; });
    await page.route("**/rest/v1/votes?*", async (route) => { await dealt; await route.continue(); });

    const planRead = page.waitForResponse((r) => r.request().method() === "GET" && new URL(r.url()).pathname.endsWith("/rest/v1/plans"));
    await page.goto(`/plan/${planId}`);
    await (await planRead).finished();

    const admin = localAdmin();
    const placed = await admin.from("plan_spots").insert(NINE.map((spot_id, i) => ({ plan_id: planId, spot_id, pool_number: Math.floor(i / 3) + 1 })));
    expect(placed.error).toBeNull();
    expect((await admin.from("plans").update({ stage: "pool" }).eq("id", planId)).error).toBeNull();
    release();

    await expect(page.locator(".vote-options-grid")).toBeVisible({ timeout: 15_000 });
  });
});
