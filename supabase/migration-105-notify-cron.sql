-- Migration 105: run the email drain every minute (needs 104).
--
-- STAGED. Live project only; schema.sql leaves scheduling out, as it does
-- for every pg_cron job (a scratch database may have no pg_cron).
--
-- BEFORE applying, the owner makes a NEW random secret for the drain (not
-- SECURITY_CONTROL_SECRET; see 104) and:
--   1. Vercel env (server only, never NEXT_PUBLIC_):  NOTIFY_DRAIN_SECRET=<it>
--   2. Supabase SQL editor, never in this file:
--        insert into app_control_secrets(name, secret_hash)
--        values ('notify-drain', encode(extensions.digest('<it>', 'sha256'), 'hex'));
--        select vault.create_secret('https://plan-ind.vercel.app/api/notifications/drain', 'notify_drain_url');
--        select vault.create_secret('<it>', 'notify_drain_secret');
--
-- Each minute the job asks plan_notifications_due() first, so an idle
-- minute costs one indexed lookup and no HTTP call. pg_net is asynchronous:
-- the job queues the request and returns; the drain does the work.

create extension if not exists pg_net;

-- Enabling pg_net can grant its functions to the client roles: the
-- anon-execute gap this repo has closed twice (021, 024). No client role
-- may make the database send HTTP requests or read their results.
revoke all on all functions in schema net from public, anon, authenticated;
revoke all on all tables in schema net from public, anon, authenticated;
revoke usage on schema net from public, anon, authenticated;

select cron.schedule(
  'drain-plan-emails',
  '* * * * *',
  $job$
    select net.http_post(
      url := (select decrypted_secret from vault.decrypted_secrets where name = 'notify_drain_url'),
      headers := jsonb_build_object(
        'content-type', 'application/json',
        'x-drain-secret', (select decrypted_secret from vault.decrypted_secrets where name = 'notify_drain_secret')
      ),
      body := '{}'::jsonb,
      timeout_milliseconds := 10000
    )
    where public.plan_notifications_due()
  $job$
);
