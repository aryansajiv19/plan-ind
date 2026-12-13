-- Migration 104: plan emails through an outbox.
--
-- STAGED until the owner approves the apply. Independent of 102/103.
--
-- Two moments are worth an email: the final round opens, and the plan is
-- decided. A trigger on plans writes one outbox row per (plan, moment); the
-- unique key makes a re-fired transition a no-op. The app's drain route
-- (app/api/notifications/drain) claims rows with FOR UPDATE SKIP LOCKED
-- under a lease, sends through the provider with the row id as the
-- idempotency key, and marks the row sent or schedules a retry. Two drains
-- running at once never take the same row; a drain that dies mid-send
-- leaves a lease that expires, and the provider's idempotency key stops the
-- retry from sending twice.
--
-- One email per plan per moment, ever: a plan reopened and decided again
-- does not email a second time (the unique key; deliberate, keeps it quiet).
--
-- Recipients are read from auth.users at send time, never stored: plan
-- members (plan_access) with a permanent account and an email, who have not
-- turned plan emails off. Emails never leave the database except to the
-- drain, which proves itself with the server control secret.

create table if not exists public.email_preferences (
  user_id      uuid primary key references auth.users(id) on delete cascade,
  plan_updates boolean not null default true,
  updated_at   timestamptz not null default now()
);
alter table public.email_preferences enable row level security;
revoke all on public.email_preferences from anon, authenticated;
-- user_id in the update grant: PostgREST's upsert sets every payload column on
-- conflict. The update policy's check still pins it to auth.uid().
grant select, insert, update (user_id, plan_updates, updated_at) on public.email_preferences to authenticated;
create policy "read own email preferences" on public.email_preferences for select to authenticated
  using (user_id = (select auth.uid()));
create policy "set own email preferences" on public.email_preferences for insert to authenticated
  with check (user_id = (select auth.uid()) and public.is_permanent_user());
create policy "change own email preferences" on public.email_preferences for update to authenticated
  using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));

-- The drain proves itself with its OWN secret (row 'notify-drain' in
-- app_control_secrets, sha256 hex), never the server-control one: the
-- drain secret lives in Vault and unlocks member emails, so a leak of
-- either must not grant the other (security review, 2026-12-13).
create or replace function public.valid_drain_secret(p_secret text)
returns boolean language sql stable security definer set search_path = public, extensions, pg_temp as $$
  select coalesce(p_secret, '') <> '' and length(p_secret) <= 256
    and exists(select 1 from public.app_control_secrets
      where name = 'notify-drain' and secret_hash = encode(digest(p_secret, 'sha256'), 'hex'))
$$;
revoke all on function public.valid_drain_secret(text) from public, anon, authenticated;

create table if not exists public.notification_outbox (
  id          bigint generated always as identity primary key,
  plan_id     uuid not null references public.plans(id) on delete cascade,
  kind        text not null check (kind in ('final_open', 'decided')),
  created_at  timestamptz not null default now(),
  attempts    integer not null default 0,
  lease_until timestamptz,
  sent_at     timestamptz,
  last_error  text,
  unique (plan_id, kind)
);
create index if not exists notification_outbox_pending_idx
  on public.notification_outbox (created_at) where sent_at is null;
-- Server only: RLS on, no policies, no grants.
alter table public.notification_outbox enable row level security;
revoke all on public.notification_outbox from public, anon, authenticated;

create or replace function public.queue_plan_notifications()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.status = 'decided' and old.status is distinct from 'decided' then
    insert into public.notification_outbox (plan_id, kind) values (new.id, 'decided')
    on conflict (plan_id, kind) do nothing;
  elsif new.status = 'open' and new.stage = 'final' and old.stage is distinct from 'final' then
    insert into public.notification_outbox (plan_id, kind) values (new.id, 'final_open')
    on conflict (plan_id, kind) do nothing;
  end if;
  return null;
end; $$;
revoke all on function public.queue_plan_notifications() from public, anon, authenticated;
drop trigger if exists plans_queue_notifications on public.plans;
create trigger plans_queue_notifications after update of status, stage on public.plans
  for each row execute function public.queue_plan_notifications();

-- Lease up to p_limit due rows and return what each email needs. A row is
-- due when unsent, under five attempts, and not leased (or its lease ran
-- out). Recipients are resolved now, so a member who joined after the event
-- still hears, and one who left or opted out does not.
create or replace function public.claim_plan_notifications(p_secret text, p_limit integer default 20)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  result jsonb;
begin
  if not public.valid_drain_secret(p_secret) then
    raise exception 'not allowed' using errcode = '42501';
  end if;
  -- A 'final is open' email for a plan already decided would send people to
  -- a vote that is over: close those rows unsent (security review L2).
  update public.notification_outbox o
     set sent_at = now(), lease_until = null, last_error = 'skipped: plan no longer open'
    from public.plans p
   where o.plan_id = p.id and o.kind = 'final_open' and o.sent_at is null and p.status <> 'open';
  with due as (
    select o.id from public.notification_outbox o
    where o.sent_at is null and o.attempts < 5 and (o.lease_until is null or o.lease_until < now())
    order by o.created_at
    limit least(greatest(coalesce(p_limit, 20), 1), 50)
    for update skip locked
  ), leased as (
    update public.notification_outbox o
       set lease_until = now() + interval '5 minutes', attempts = o.attempts + 1
      from due where o.id = due.id
    returning o.id, o.plan_id, o.kind
  )
  select coalesce(jsonb_agg(jsonb_build_object(
    'id', l.id,
    'kind', l.kind,
    'plan_id', p.id,
    'title', p.title,
    'deadline', p.deadline,
    'event_time', p.event_time,
    'winner_name', w.name,
    'winner_area', w.area,
    'recipients', coalesce((
      select jsonb_agg(distinct u.email)
      from public.plan_access a
      join auth.users u on u.id = a.user_id
      left join public.email_preferences pref on pref.user_id = a.user_id
      where a.plan_id = p.id
        and u.email is not null and u.email <> '' and u.email_confirmed_at is not null
        and coalesce(u.is_anonymous, false) = false
        and coalesce(pref.plan_updates, true)
    ), '[]'::jsonb)
  )), '[]'::jsonb) into result
  from leased l
  join public.plans p on p.id = l.plan_id
  left join public.spots w on w.id = p.winner_spot_id and p.status = 'decided';
  return result;
end; $$;
revoke all on function public.claim_plan_notifications(text, integer) from public, anon, authenticated;
grant execute on function public.claim_plan_notifications(text, integer) to anon, authenticated;

-- Close a leased row: sent, or failed with a retry after attempts^2 minutes.
create or replace function public.finish_plan_notification(p_secret text, p_id bigint, p_error text default null)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if not public.valid_drain_secret(p_secret) then
    raise exception 'not allowed' using errcode = '42501';
  end if;
  if p_error is null then
    update public.notification_outbox set sent_at = now(), lease_until = null, last_error = null where id = p_id;
  else
    update public.notification_outbox
       set last_error = left(p_error, 500), lease_until = now() + make_interval(mins => attempts * attempts)
     where id = p_id and sent_at is null;
  end if;
end; $$;
revoke all on function public.finish_plan_notification(text, bigint, text) from public, anon, authenticated;
grant execute on function public.finish_plan_notification(text, bigint, text) to anon, authenticated;

-- True when anything is waiting: the scheduler calls the drain only then.
create or replace function public.plan_notifications_due()
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.notification_outbox
                 where sent_at is null and attempts < 5 and (lease_until is null or lease_until < now()))
$$;
revoke all on function public.plan_notifications_due() from public, anon, authenticated;
