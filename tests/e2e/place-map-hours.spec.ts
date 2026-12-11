import { randomUUID } from "node:crypto";
import { test, expect } from "@playwright/test";
import { canProvision, SEEDED } from "./plan-factory";
import { localAdmin } from "./local-stack";

// /place/[id]: the venue map is Google's own embed (components/map/
// GoogleMapEmbed.tsx, owner 2026-12-11), with "Open in Google Maps" for
// turn-by-turn. Only the venue goes in the frame's URL. The hours line reads
// the listing against the Dubai clock (OpenStatus.tsx).
//
// The clock is FIXED per test (page.clock.setFixedTime), so "Closes in 20
// min" is deterministic. Only Date is frozen; timers still run.

test.skip(!canProvision(), "skipped: reads and provisions spots on a local stack.");

const PLACE = `/place/${SEEDED.threeFils}`; // 3Fils, Jumeirah, open till 11pm
const dubai = (hhmm: string) => new Date(`2026-09-25T${hhmm}:00+04:00`);

// A curated spot a short walk from Business Bay metro, provisioned per test:
// the seed has no coordinates, and the map needs them.
const AT = { latitude: 25.1925, longitude: 55.2625 };

test("the map is Google's, pinned on the venue's coordinates, with a way out to Google Maps", async ({ page }) => {
  const admin = localAdmin();
  const id = randomUUID();
  const { error } = await admin.from("spots").insert({
    id, name: "E2E Map Spot", category: "dinner", area: "Business Bay", cuisine: "Test", price_band: "$$",
    min_spend: 100, open_till: "11pm", vibe: "Fixture for the map", source: "curated", ...AT,
  });
  if (error) throw new Error(`provisioning the map spot failed: ${error.message}`);
  try {
    await page.goto(`/place/${id}`);
    const frame = page.locator("figure.gmap iframe");
    await expect(frame).toHaveAttribute("title", "Map: E2E Map Spot on Google Maps");
    const src = new URL((await frame.getAttribute("src"))!);
    expect(`${src.origin}${src.pathname}`).toBe("https://www.google.com/maps");
    expect(src.searchParams.get("q")).toBe(`${AT.latitude},${AT.longitude} (E2E Map Spot)`);
    expect(src.searchParams.get("output")).toBe("embed");
    const out = page.locator("figure.gmap").getByRole("link", { name: "Open in Google Maps" });
    const href = new URL((await out.getAttribute("href"))!);
    expect(href.searchParams.get("query")).toBe(`${AT.latitude},${AT.longitude}`);
  } finally {
    await admin.from("spots").delete().eq("id", id);
  }
});

test("a place without coordinates is found on Google by name and area, never a blank", async ({ page }) => {
  const admin = localAdmin();
  const id = randomUUID();
  const { error } = await admin.from("spots").insert({
    id, name: "E2E Unmapped Spot", category: "dinner", area: "Jumeirah", cuisine: "Test", price_band: "$$",
    min_spend: 100, open_till: "11pm", vibe: "Fixture without coordinates", source: "curated",
  });
  if (error) throw new Error(`provisioning the unmapped spot failed: ${error.message}`);
  try {
    await page.goto(`/place/${id}`);
    const src = new URL((await page.locator("figure.gmap iframe").getAttribute("src"))!);
    expect(src.searchParams.get("q")).toBe("E2E Unmapped Spot, Jumeirah, Dubai");
  } finally {
    await admin.from("spots").delete().eq("id", id);
  }
});

test("the hours line follows the Dubai clock: listed, closing soon, closed", async ({ page }) => {
  const meta = page.locator(".place-meta");

  await page.clock.setFixedTime(dubai("18:00"));
  await page.goto(PLACE);
  await expect(page.getByRole("heading", { level: 1, name: "3Fils" })).toBeVisible({ timeout: 20_000 });
  await expect(meta).toContainText("Open till 11pm");

  await page.clock.setFixedTime(dubai("22:40"));
  await page.reload();
  await expect(meta.getByText("Closes in 20 min", { exact: true })).toBeVisible({ timeout: 20_000 });
  await expect(meta).not.toContainText("Open till 11pm");

  await page.clock.setFixedTime(dubai("23:30"));
  await page.reload();
  await expect(meta.getByText("Closed now. Usually open till 11pm", { exact: true })).toBeVisible({ timeout: 20_000 });
});
