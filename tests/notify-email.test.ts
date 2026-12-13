import { test } from "node:test";
import assert from "node:assert/strict";
import { dubaiTime, planEmail, type OutboxRow } from "../lib/notify/email";

const row = (extra: Partial<OutboxRow> = {}): OutboxRow => ({
  id: 1, kind: "final_open", plan_id: "11111111-1111-4111-8111-111111111111", title: "Thursday dinner",
  deadline: "2026-12-18T16:00:00Z", event_time: null, winner_name: null, winner_area: null, recipients: ["a@example.com"], ...extra,
});

test("final open: subject names the plan, body has the close time in Dubai and the plan link", () => {
  const email = planEmail(row(), "https://dealt.test");
  assert.equal(email.subject, "The final is open: Thursday dinner");
  assert.match(email.text, /Voting closes Fri 18 Dec, 8:00 pm\./);
  assert.match(email.text, /https:\/\/dealt\.test\/plan\/11111111-1111-4111-8111-111111111111/);
  assert.match(email.text, /\/home\?view=profile/); // the way to turn them off
});

test("decided: names the winner and area", () => {
  const email = planEmail(row({ kind: "decided", winner_name: "Ninive", winner_area: "Emirates Towers", event_time: "2026-12-18T16:00:00Z" }), "https://dealt.test");
  assert.equal(email.subject, "You're going to Ninive");
  assert.match(email.text, /the group picked Ninive in Emirates Towers\./);
});

test("user text is escaped in HTML", () => {
  const email = planEmail(row({ title: `<img src=x onerror="alert(1)">` }), "https://dealt.test");
  assert.doesNotMatch(email.html, /<img/);
  assert.match(email.html, /&lt;img/);
});

test("Dubai time is UTC+4", () => {
  assert.equal(dubaiTime("2026-12-18T20:30:00Z"), "Sat 19 Dec, 12:30 am");
});
