// Migration 101 -- once a new pick completes a round for every member, the
// close comes in (ten minutes in the pools, three in the final); the host may push a deadline later after
// voting starts; the sweep never lets gathering plans starve real ones.
// Each test fails against a pre-101 database. NEVER point TEST_DATABASE_URL at
// the live project.
import test, { after, describe } from "node:test";
import assert from "node:assert/strict";
import { execFile } from "node:child_process";
import { promisify } from "node:util";
import { createHash, randomBytes, randomUUID } from "node:crypto";

const execFileAsync = promisify(execFile);
const DB_URL = process.env.TEST_DATABASE_URL ?? "postgresql://postgres:postgres@127.0.0.1:54322/postgres";

async function psql(sql: string): Promise<string> {
  try {
    const { stdout } = await execFileAsync(
      "psql",
      [DB_URL, "-X", "-q", "-A", "-t", "--no-psqlrc", "-v", "ON_ERROR_STOP=1", "-c", sql],
      { env: { ...process.env, PGCONNECT_TIMEOUT: "3" }, timeout: 20000 },
    );
    return stdout.trim();
  } catch (err: unknown) {
    const e = err as { stderr?: string; message?: string };
    throw new Error(String(e.stderr ?? e.message ?? err).trim());
  }
}

const SKIP = await psql("select auth.uid()").then(
  () => false as const,
  () => `no Supabase-shaped Postgres at ${DB_URL} — set TEST_DATABASE_URL to a LOCAL database (never the live project)`,
);

const made = { plans: [] as string[], spots: [] as string[], users: [] as string[] };
const HASH = createHash("sha256").update("qa101").digest("hex");

async function user(): Promise<string> {
  const uid = randomUUID();
  await psql(`insert into auth.users (id, aud, role, email, created_at, updated_at)
      values ('${uid}','authenticated','authenticated','${uid}@qa.invalid', now(), now());
    insert into member_ages (user_id, date_of_birth) values ('${uid}', '1990-01-01');`);
  made.users.push(uid);
  return uid;
}

/** Three pools of three, open, deadline in 3 hours; the creator and `members` on it. */
async function plan(members: number, opts: { stage?: string; deadline?: string } = {}) {
  const people = [] as string[];
  for (let i = 0; i < members; i++) people.push(await user());
  const id = randomUUID();
  const pools = [1, 2, 3].map(() => [randomUUID(), randomUUID(), randomUUID()]);
  const spots = pools.flat();
  await psql(`
    insert into spots (id,name,category,area,cuisine,price_band,min_spend,open_till,vibe)
      values ${spots.map((s, i) => `('${s}','QA101 spot ${i}','dinner','Dubai','Test','$$',100,'12am','test')`).join(",")};
    insert into plans (id,title,category,area,deadline,status,stage,pool_count,budget_per_person,created_by_user_id)
      values ('${id}','QA101 plan','dinner','Dubai',${opts.deadline ?? "now() + interval '3 hours'"},'open','${opts.stage ?? "pool"}',3,200,'${people[0]}');
    insert into plan_spots (plan_id,spot_id,pool_number,advanced) values
      ${pools.flatMap((p, i) => p.map((s) => `('${id}','${s}',${i + 1},false)`)).join(",")};
    insert into plan_host_tokens (plan_id,token_hash) values ('${id}','${createHash("sha256").update(randomBytes(16)).digest("hex")}');
    insert into plan_access (plan_id,user_id) values ${people.map((u) => `('${id}','${u}')`).join(",")};`);
  made.plans.push(id);
  made.spots.push(...spots);
  return { id, people, pools };
}

const as = (uid: string, sql: string) =>
  psql(`set request.jwt.claims to '{"sub":"${uid}","role":"authenticated","is_anonymous":false}'; set role authenticated; ${sql}`);
const vote = (uid: string, planId: string, spot: string, phase = "pool", pool = 1, value = true) =>
  as(uid, `select cast_plan_vote('${planId}','${spot}','QA',${value},'${phase}',${pool}::smallint,'${HASH}')->>'everyone_voted'`);
const votePools = async (uid: string, p: { id: string; pools: string[][] }, upTo = 3) => {
  for (let i = 0; i < upTo; i++) await vote(uid, p.id, p.pools[i][0], "pool", i + 1);
};
const closesWithin = (id: string, minutes: number) =>
  psql(`select deadline <= now() + interval '${minutes} minutes' and deadline > now() + interval '${minutes - 1} minutes' from plans where id='${id}'`);
const closesWithin10 = (id: string) => closesWithin(id, 10);
const toFinal = (id: string) => psql(`select plan_transition('${id}', 'advance')`);
const finalists = (id: string) => psql(`select string_agg(spot_id::text, ',' order by pool_number) from plan_spots where plan_id='${id}' and advanced`).then((s) => s.split(","));

after(async () => {
  if (SKIP) return;
  const ids = (xs: string[]) => xs.map((x) => `'${x}'`).join(",");
  if (made.plans.length) await psql(`delete from plans where id in (${ids(made.plans)})`);
  if (made.users.length) await psql(`delete from auth.users where id in (${ids(made.users)})`);
  if (made.spots.length) await psql(`delete from spots where id in (${ids(made.spots)})`);
});

describe("101 a round moves on once everyone has voted", { skip: SKIP }, () => {
  test("pools: the close comes in to ten minutes only when the last member finishes every round", async () => {
    const p = await plan(2);
    const [a, b] = p.people;
    await votePools(a, p);
    await votePools(b, p, 2);
    assert.equal(await closesWithin10(p.id), "f", "one member still has a round to pick");
    assert.equal(await vote(b, p.id, p.pools[2][1], "pool", 3), "true");
    assert.equal(await closesWithin10(p.id), "t");
    assert.equal(await psql(`select stage from plans where id='${p.id}'`), "pool", "late joiners keep their window");
  });

  test("a plan of one never shortcuts: the host alone can't close it before friends arrive", async () => {
    const p = await plan(1);
    await votePools(p.people[0], p);
    assert.equal(await closesWithin10(p.id), "f");
  });

  test("a plan with no deadline gets one once everyone is in", async () => {
    const p = await plan(2, { deadline: "null" });
    for (const u of p.people) await votePools(u, p);
    assert.equal(await closesWithin10(p.id), "t");
  });

  test("a deadline already under ten minutes is never pushed later", async () => {
    const p = await plan(2, { deadline: "now() + interval '2 minutes'" });
    for (const u of p.people) await votePools(u, p);
    assert.equal(await psql(`select deadline < now() + interval '3 minutes' from plans where id='${p.id}'`), "t");
  });

  test("final: the last member's pick closes it in three minutes, and the close decides it", async () => {
    const p = await plan(3);
    const [a, b, c] = p.people;
    await toFinal(p.id);
    const [f1, f2] = await finalists(p.id);
    await vote(a, p.id, f1, "final", 0);
    await vote(b, p.id, f2, "final", 0);
    assert.equal(await closesWithin(p.id, 3), "f");
    assert.equal(await vote(c, p.id, f1, "final", 0), "true");
    assert.equal(await closesWithin(p.id, 3), "t");
    assert.equal(await psql(`select status from plans where id='${p.id}'`), "open", "a late friend still has a window");
    await psql(`update plans set deadline = now() - interval '1 second' where id='${p.id}'`);
    await psql("select expire_due_plans(200)");
    assert.equal(await psql(`select status || '/' || winner_spot_id from plans where id='${p.id}'`), `decided/${f1}`);
  });

  test("once per stage: no re-tap, switch or re-pick undoes the host's extension", async () => {
    const p = await plan(2);
    const [host, b] = p.people;
    for (const u of p.people) await votePools(u, p);
    assert.equal(await closesWithin10(p.id), "t");
    assert.equal(await as(host, `select edit_plan('${p.id}', null, null, now() + interval '5 hours')->>'result'`), "edited");
    assert.equal(await vote(b, p.id, p.pools[0][0], "pool", 1), "false", "same pick again");
    assert.equal(await vote(b, p.id, p.pools[0][1], "pool", 1), "false", "a switch");
    await vote(b, p.id, p.pools[0][1], "pool", 1, false); // take it back...
    assert.equal(await vote(b, p.id, p.pools[0][2], "pool", 1), "false", "...and pick again");
    assert.equal(await psql(`select deadline > now() + interval '4 hours' from plans where id='${p.id}'`), "t");
  });

  test("taking a pick back never counts as voting", async () => {
    const p = await plan(2);
    await toFinal(p.id);
    const [f1] = await finalists(p.id);
    await vote(p.people[0], p.id, f1, "final", 0);
    assert.equal(await vote(p.people[1], p.id, f1, "final", 0, false), "false");
    assert.equal(await psql(`select status from plans where id='${p.id}'`), "open");
  });

  test("the last two final picks landing together: exactly one sees everyone in, and the close comes in", async () => {
    const p = await plan(3);
    await toFinal(p.id);
    const [f1, f2] = await finalists(p.id);
    await vote(p.people[0], p.id, f1, "final", 0);
    const seen = await Promise.all([vote(p.people[1], p.id, f2, "final", 0), vote(p.people[2], p.id, f2, "final", 0)]);
    assert.deepEqual(seen.sort(), ["false", "true"], "the plan lock serialises them");
    assert.equal(await closesWithin(p.id, 3), "t");
  });

  test("after votes, the host may move the close later but not earlier, and not retitle", async () => {
    const p = await plan(2);
    const host = p.people[0];
    await vote(p.people[1], p.id, p.pools[0][0]);
    const edit = (patch: string) => as(host, `select edit_plan('${p.id}', null, ${patch})->>'result'`);
    assert.equal(await edit(`null, now() + interval '5 hours'`), "edited");
    assert.equal(await edit(`null, now() + interval '1 hour'`), "voting_started");
    assert.equal(await edit(`'New title', null`), "voting_started");
    // Same in the final round.
    await toFinal(p.id);
    assert.equal(await edit(`null, now() + interval '9 hours'`), "edited");
    // A member who isn't the host still can't.
    assert.equal(await as(p.people[1], `select edit_plan('${p.id}', null, null, now() + interval '10 hours')->>'result'`), "not_host");
  });

  test("overdue gathering plans never take the sweep's slot from a real one", async () => {
    const gathering = await plan(1, { stage: "gathering", deadline: "now() - interval '200 years'" });
    const real = await plan(1, { deadline: "now() - interval '199 years'" });
    await psql("select expire_due_plans(1)");
    assert.equal(await psql(`select stage from plans where id='${real.id}'`), "final");
    assert.equal(await psql(`select stage from plans where id='${gathering.id}'`), "gathering");
  });

  test("the helper is internal: no client role may call it", async () => {
    for (const role of ["anon", "authenticated"]) {
      assert.equal(await psql(`select has_function_privilege('${role}', 'plan_everyone_voted(uuid,text,integer)', 'execute')`), "f");
    }
  });
});
