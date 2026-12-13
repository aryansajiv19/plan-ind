// Migration 104: the plan-email outbox. Each case is one psql call inside a
// transaction that rolls back, so nothing it creates survives. NEVER point
// TEST_DATABASE_URL at the live project.
import test, { describe } from "node:test";
import assert from "node:assert/strict";
import { execFile } from "node:child_process";
import { promisify } from "node:util";
import { createHash, randomUUID } from "node:crypto";

const execFileAsync = promisify(execFile);
const DB_URL = process.env.TEST_DATABASE_URL ?? "postgresql://postgres:postgres@127.0.0.1:54322/postgres";

async function psql(sql: string): Promise<string> {
  const { stdout } = await execFileAsync(
    "psql",
    [DB_URL, "-X", "-q", "-A", "-t", "--no-psqlrc", "-v", "ON_ERROR_STOP=1", "-c", sql],
    { env: { ...process.env, PGCONNECT_TIMEOUT: "3" }, timeout: 20000 },
  );
  return stdout.trim();
}

async function detectSkip(): Promise<string | false> {
  try {
    await psql("select 1");
  } catch {
    return `no reachable Postgres at ${DB_URL} (set TEST_DATABASE_URL to a LOCAL Supabase, never the live project)`;
  }
  const has = await psql("select to_regclass('public.notification_outbox') is not null").catch(() => "f");
  return has === "t" ? false : "notification_outbox missing: migration 104 not applied";
}
const SKIP = await detectSkip();

const SECRET = "104-drain-secret-0123456789abcdef";
const HASH = createHash("sha256").update(SECRET).digest("hex");

/** Users (confirmed / unconfirmed / anonymous), one open plan in its pools, everyone on it. */
function world() {
  const [host, unconfirmed, guest, optedOut] = [randomUUID(), randomUUID(), randomUUID(), randomUUID()];
  const plan = randomUUID();
  const sql = `
    delete from app_control_secrets where name = 'notify-drain';
    insert into app_control_secrets(name, secret_hash) values ('notify-drain', '${HASH}');
    insert into auth.users (id, aud, role, email, email_confirmed_at, is_anonymous, created_at, updated_at) values
      ('${host}','authenticated','authenticated','host-${host}@qa.invalid', now(), false, now(), now()),
      ('${unconfirmed}','authenticated','authenticated','unconfirmed-${unconfirmed}@qa.invalid', null, false, now(), now()),
      ('${guest}','authenticated','authenticated', null, null, true, now(), now()),
      ('${optedOut}','authenticated','authenticated','out-${optedOut}@qa.invalid', now(), false, now(), now());
    insert into email_preferences (user_id, plan_updates) values ('${optedOut}', false);
    insert into plans (id,title,category,area,deadline,status,stage,pool_count,budget_per_person,created_by_user_id)
      values ('${plan}','QA104 plan','dinner','Dubai',now() + interval '3 hours','open','pool',3,200,'${host}');
    insert into plan_access (plan_id,user_id) values
      ('${plan}','${host}'),('${plan}','${unconfirmed}'),('${plan}','${guest}'),('${plan}','${optedOut}');`;
  return { sql, host, unconfirmed, guest, optedOut, plan };
}

const asUser = (uid: string) =>
  `set local request.jwt.claims to '{"sub":"${uid}","role":"authenticated","is_anonymous":false}'; set local role authenticated;`;

describe("plan-email outbox (migration 104)", { skip: SKIP }, () => {
  test("the final opening and the decision each queue one row; a repeat queues nothing", async () => {
    const w = world();
    const out = await psql(`begin; ${w.sql}
      update plans set stage = 'final' where id = '${w.plan}';
      update plans set stage = 'pool' where id = '${w.plan}';
      update plans set stage = 'final' where id = '${w.plan}';
      update plans set status = 'decided', stage = 'decided' where id = '${w.plan}';
      select string_agg(kind, ',' order by kind) from notification_outbox where plan_id = '${w.plan}';
      rollback;`);
    assert.equal(out, "decided,final_open");
  });

  test("claim needs the drain secret: wrong, null and the server-control secret are refused", async () => {
    const w = world();
    const out = await psql(`begin; ${w.sql}
      delete from app_control_secrets where name = 'server-control';
      insert into app_control_secrets(name, secret_hash) values ('server-control', encode(extensions.digest('server-control-is-not-it-0123456789', 'sha256'), 'hex'));
      create temp table r(v text) on commit drop; grant all on r to anon;
      set local role anon;
      do $$ begin perform claim_plan_notifications('wrong', 20); insert into r values ('wrong:ok');
        exception when others then insert into r values ('wrong:' || sqlstate); end $$;
      do $$ begin perform claim_plan_notifications(null, 20); insert into r values ('null:ok');
        exception when others then insert into r values ('null:' || sqlstate); end $$;
      do $$ begin perform claim_plan_notifications('server-control-is-not-it-0123456789', 20); insert into r values ('other:ok');
        exception when others then insert into r values ('other:' || sqlstate); end $$;
      do $$ begin perform claim_plan_notifications('${SECRET}', 20); insert into r values ('right:ok');
        exception when others then insert into r values ('right:' || sqlstate); end $$;
      reset role;
      select string_agg(v, ',' order by v) from r;
      rollback;`);
    assert.equal(out, "null:42501,other:42501,right:ok,wrong:42501");
  });

  test("recipients: confirmed permanent members who haven't opted out, nobody else; a leased row is not claimed twice", async () => {
    const w = world();
    const out = await psql(`begin; ${w.sql}
      update plans set stage = 'final' where id = '${w.plan}';
      select (claim_plan_notifications('${SECRET}', 20)->0->'recipients')::text
        || '|' || jsonb_array_length(claim_plan_notifications('${SECRET}', 20))::text;
      rollback;`);
    assert.equal(out, `["host-${w.host}@qa.invalid"]|0`);
  });

  test("a 'final is open' row for a plan already decided is closed unsent", async () => {
    const w = world();
    const out = await psql(`begin; ${w.sql}
      update plans set stage = 'final' where id = '${w.plan}';
      update plans set status = 'decided', stage = 'decided' where id = '${w.plan}';
      -- Two statements: a statement's own subqueries see the rows as they were before it ran.
      create temp table claimed on commit drop as select claim_plan_notifications('${SECRET}', 20) as rows;
      select (select string_agg(r->>'kind', ',') from claimed, jsonb_array_elements(claimed.rows) r)
        || '|' || (select last_error from notification_outbox where plan_id = '${w.plan}' and kind = 'final_open');
      rollback;`);
    assert.equal(out, "decided|skipped: plan no longer open");
  });

  test("finish: sent closes the row; a failure schedules a retry and keeps it unsent", async () => {
    const w = world();
    const out = await psql(`begin; ${w.sql}
      update plans set stage = 'final' where id = '${w.plan}';
      select finish_plan_notification('${SECRET}', ((claim_plan_notifications('${SECRET}', 20)->0->>'id')::bigint), 'resend 500');
      select (sent_at is null)::text || ',' || (lease_until > now())::text || ',' || last_error
        from notification_outbox where plan_id = '${w.plan}';
      rollback;`);
    assert.equal(out, "true,true,resend 500");
  });

  test("email preferences: a member can switch twice (upsert), and cannot write someone else's row", async () => {
    const w = world();
    const upsert = (uid: string, on: boolean) =>
      `insert into email_preferences (user_id, plan_updates, updated_at) values ('${uid}', ${on}, now())
         on conflict (user_id) do update set user_id = excluded.user_id, plan_updates = excluded.plan_updates, updated_at = excluded.updated_at`;
    const out = await psql(`begin; ${w.sql}
      create temp table r(v text) on commit drop; grant all on r to authenticated;
      ${asUser(w.host)}
      do $$ begin ${upsert(w.host, false)}; ${upsert(w.host, true)}; ${upsert(w.host, false)}; insert into r values ('own:ok');
        exception when others then insert into r values ('own:' || sqlstate); end $$;
      do $$ begin ${upsert(w.unconfirmed, false)}; insert into r values ('other:ok');
        exception when others then insert into r values ('other:' || sqlstate); end $$;
      reset role;
      select string_agg(v, ',' order by v) || '|' || (select plan_updates::text from email_preferences where user_id = '${w.host}') from r;
      rollback;`);
    assert.equal(out, "other:42501,own:ok|false");
  });
});

