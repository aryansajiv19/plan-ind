-- Migration 105: run the email drain every minute (needs 104).
--
-- STAGED. Live project only; schema.sql leaves scheduling out, as it does
-- for every pg_cron job (a scratch database may have no pg_cron).
--
-- BEFORE applying, the owner stores two values in Vault (Dashboard ->
-- Project Settings -> Vault, or SQL), never in this file:
--   select vault.create_secret('https://plan-ind.vercel.app/api/notifications/drain', 'notify_drain_url');
--   select vault.create_secret('<the SECURITY_CONTROL_SECRET value from Vercel>', 'server_control_secret');
--
-- Each minute the job asks plan_notifications_due() first, so an idle
-- minute costs one indexed lookup and no HTTP call. pg_net is asynchronous:
-- the job queues the request and returns; the drain does the work.

create extension if not exists pg_net;

select cron.schedule(
  'drain-plan-emails',
  '* * * * *',
  $job$
    select net.http_post(
      url := (select decrypted_secret from vault.decrypted_secrets where name = 'notify_drain_url'),
      headers := jsonb_build_object(
        'content-type', 'application/json',
        'x-control-secret', (select decrypted_secret from vault.decrypted_secrets where name = 'server_control_secret')
      ),
      body := '{}'::jsonb,
      timeout_milliseconds := 10000
    )
    where public.plan_notifications_due()
  $job$
);
