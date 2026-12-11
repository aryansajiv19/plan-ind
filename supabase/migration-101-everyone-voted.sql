-- Migration 101: a round moves on once everyone has voted.
--
-- STAGED until applied; owner approved the apply after tests and the security
-- review (2026-12-11). Applies after 099 (cast_plan_vote's guest guard) and
-- 100 (the 'gathering' stage).
--
-- Before: only the host's button or the deadline moved a plan on, so a group
-- that had all voted sat waiting on one person, often for hours.
--
-- 1. cast_plan_vote (099 body; edits marked 101). It now takes the plan row
--    FOR UPDATE (before the guest check, so every path locks plan then
--    guest row, as remove_plan_member and merge_guest_into_me do), so the
--    votes on one plan run one at a time and the last voter always sees
--    everyone else's ballot. When a pick completes the round for every
--    member (at least two), the close is pulled in: ten minutes in the
--    pools, three in the final. Friends who have not opened the link yet
--    keep a window; an open page's expire_plan or the sweep (084) moves it
--    on. It happens once per stage (plans.closed_early_stage), so no re-tap,
--    switch or take-back-and-repick can undo a host's later extension
--    (security review L1 and the commit review).
-- 2. edit_plan (067 body; edits marked 101): after voting starts the host may
--    still move the deadline LATER (pool or final round). Title edits and
--    earlier deadlines stay refused once anyone has voted.
-- 3. expire_due_plans (084 body; edit marked 101): skips 'gathering' plans.
--    advance_due_plan answers not_due for them and records no failure, so
--    without this 50 unanswered gathering plans would head every tick and no
--    real plan's deadline would ever fire. A gathering plan moves on only
--    when its host deals.
--
-- No new grant, no policy, no table. create or replace keeps each ACL; the
-- revokes are re-run anyway.

begin;

-- The stage whose close was already pulled in; internal, no client grant.
alter table plans add column if not exists closed_early_stage text;

-- Every member of the plan (at least two) has a pick in every round of p_phase.
create or replace function plan_everyone_voted(p_plan_id uuid, p_phase text, p_pool_count integer)
returns boolean language sql stable security definer set search_path = public, pg_temp as $$
  select coalesce(count(*) >= 2 and bool_and(coalesce(v.rounds, 0) >= case when p_phase = 'pool' then p_pool_count else 1 end), false)
  from plan_access a
  left join lateral (
    select count(distinct vt.pool_number) as rounds from votes vt
    where vt.plan_id = a.plan_id and vt.user_id = a.user_id and vt.phase = p_phase
  ) v on true
  where a.plan_id = p_plan_id
$$;
-- Internal: cast_plan_vote calls it; no client role may.
revoke all on function plan_everyone_voted(uuid, text, integer) from public, anon, authenticated;

create or replace function cast_plan_vote(
  p_plan_id uuid, p_spot_id uuid, p_voter_name text, p_value boolean,
  p_phase text, p_pool_number smallint, p_participant_token_hash text
) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  target plans%rowtype;
  -- 067 (F2): a label only -- the caller's own profile name; p_voter_name only without one.
  clean_name text := clean_display_name(coalesce(
    (select pe.display_name from people pe where pe.auth_user_id = auth.uid()),
    (select gs.display_name from guest_sessions gs where gs.user_id = auth.uid()), p_voter_name));
  caller uuid := auth.uid();
  everyone boolean := false;
  window_len interval;
begin
  -- 101: plan row first, then (inside guest_may_act) the guest row -- the
  -- order remove_plan_member and merge_guest_into_me take (review, L4).
  perform 1 from plans where id = p_plan_id for update;
  -- 064 + 099: a permanent account, or an active guest of this very plan.
  if not is_permanent_user() and not guest_may_act(p_plan_id) then
    raise exception 'Sign in to vote on this plan' using errcode = '42501';
  end if;
  if caller is null or p_participant_token_hash is null
     or p_participant_token_hash !~ '^[0-9a-f]{64}$' then
    raise exception 'Participant authorization required' using errcode = '42501';
  end if;
  -- 067 (R2/R13): no hash-ownership check; identity is auth.uid().
  if clean_name = '' then
    raise exception 'Enter a name before voting' using errcode = '22023';
  end if;
  if p_phase is null or p_phase not in ('pool', 'final') or p_pool_number is null then
    raise exception 'Unsupported voting phase' using errcode = '22023';
  end if;

  select * into target from plans where id = p_plan_id; -- locked above (101)
  if target.id is null or target.status <> 'open' then
    raise exception 'This plan is not open for voting' using errcode = '22023';
  end if;
  if target.deadline is not null and target.deadline <= now() then
    raise exception 'Voting on this plan has closed' using errcode = '22023';
  end if;
  if p_phase <> target.stage then
    raise exception 'This round is no longer open' using errcode = '22023';
  end if;
  if p_phase = 'pool' and (p_pool_number < 1 or p_pool_number > target.pool_count) then
    raise exception 'That round does not exist' using errcode = '22023';
  end if;
  if p_phase = 'final' and p_pool_number <> 0 then
    raise exception 'That round does not exist' using errcode = '22023';
  end if;
  if not exists (
    select 1 from plan_spots ps
    where ps.plan_id = p_plan_id and ps.spot_id = p_spot_id
      and (p_phase = 'final' or ps.pool_number = p_pool_number)
      and (p_phase = 'pool' or ps.advanced)
  ) then
    raise exception 'That place is not on this plan' using errcode = '22023';
  end if;

  if p_value then
    insert into votes (plan_id, spot_id, voter_name, value, phase, pool_number, participant_token_hash, user_id)
    values (p_plan_id, p_spot_id, clean_name, true, p_phase, p_pool_number, p_participant_token_hash, caller)
    on conflict (plan_id, user_id, phase, pool_number) where user_id is not null
      do update set spot_id = excluded.spot_id, voter_name = excluded.voter_name,
                    value = true, participant_token_hash = excluded.participant_token_hash;

    -- 101: the pick that completes the round for everyone pulls the close
    -- in, once per stage.
    if target.closed_early_stage is distinct from p_phase then
      everyone := plan_everyone_voted(p_plan_id, p_phase, target.pool_count);
      window_len := case when p_phase = 'final' then interval '3 minutes' else interval '10 minutes' end;
      if everyone then
        update plans set closed_early_stage = p_phase,
          deadline = case when deadline is null or deadline > now() + window_len then now() + window_len else deadline end
        where id = p_plan_id;
      end if;
    end if;
  else
    delete from votes
      where plan_id = p_plan_id and user_id = caller
        and phase = p_phase and pool_number = p_pool_number;
  end if;

  return jsonb_build_object(
    'plan_id',        p_plan_id,
    'phase',          p_phase,
    'pool_number',    p_pool_number,
    'spot_id',        case when p_value then p_spot_id else null end,
    'everyone_voted', everyone
  );
end; $$;
revoke all on function cast_plan_vote(uuid, uuid, text, boolean, text, smallint, text) from public, anon, authenticated;
grant execute on function cast_plan_vote(uuid, uuid, text, boolean, text, smallint, text) to authenticated;

create or replace function edit_plan(
  p_plan_id uuid,
  p_host_token text,
  p_title text default null,
  p_deadline timestamptz default null
) returns jsonb
language plpgsql
security definer
set search_path = public, extensions, pg_temp
as $$
declare
  target plans%rowtype;
  new_title text;
begin
  if auth.uid() is null or coalesce(auth.jwt()->>'is_anonymous', 'false') = 'true' then
    raise exception 'Sign in required' using errcode = '42501';
  end if;

  select * into target from plans where id = p_plan_id for update;
  if target.id is null then
    return jsonb_build_object('result', 'not_found');
  end if;

  -- 067: the one host rule (plan_host_authorized).
  if not plan_host_authorized(p_plan_id, p_host_token) then
    return jsonb_build_object('result', 'not_host');
  end if;

  -- 101: pool or final, while open. Once anyone has voted, only a later
  -- deadline goes through: no new title, no earlier close.
  if target.status <> 'open' or target.stage not in ('pool', 'final') then
    return jsonb_build_object('result', 'voting_started');
  end if;
  if (target.stage = 'final' or exists (select 1 from votes where plan_id = p_plan_id))
     and ((p_title is not null and clean_app_text(p_title, 60) <> target.title)
          or (p_deadline is not null and target.deadline is not null and p_deadline <= target.deadline)) then
    return jsonb_build_object('result', 'voting_started');
  end if;

  if p_title is not null then
    new_title := clean_app_text(p_title, 60);
    if new_title = '' or clean_display_name(new_title) = '' then
      return jsonb_build_object('result', 'invalid_title');
    end if;
  end if;

  if p_deadline is not null and (p_deadline <= now() or p_deadline > now() + interval '1 year') then
    return jsonb_build_object('result', 'invalid_deadline');
  end if;

  if (new_title is null or new_title = target.title)
     and (p_deadline is null or p_deadline = target.deadline) then
    return jsonb_build_object('result', 'nothing_to_change');
  end if;

  update plans set
    title = coalesce(new_title, title),
    deadline = coalesce(p_deadline, deadline)
  where id = p_plan_id
  returning * into target;

  return jsonb_build_object('result', 'edited', 'title', target.title, 'deadline', target.deadline);
end;
$$;
revoke all on function edit_plan(uuid, text, text, timestamptz) from public, anon, authenticated;
grant execute on function edit_plan(uuid, text, text, timestamptz) to authenticated;

create or replace function expire_due_plans(p_limit integer default 50)
returns integer language plpgsql security definer set search_path = public, extensions, pg_temp as $$
declare
  due uuid;
  moved integer := 0;
begin
  for due in
    select id from plans
    where status = 'open' and deadline <= now()
      and stage <> 'gathering' -- 101: only the host's deal moves a gathering plan
      and not exists (select 1 from plan_sweep_failures f
                      where f.plan_id = plans.id and f.failed_at > now() - interval '1 hour')
    order by deadline
    limit greatest(1, least(coalesce(p_limit, 50), 200))
    for update skip locked
  loop
    begin
      if advance_due_plan(due) in ('advanced', 'decided') then
        moved := moved + 1;
      end if;
      delete from plan_sweep_failures where plan_id = due;
    exception when others then
      -- One broken plan must not stop the sweep. No personal data: an id and a code.
      raise warning 'expire_due_plans: skipped plan % (SQLSTATE %)', due, sqlstate;
      insert into plan_sweep_failures (plan_id, sqlstate) values (due, sqlstate)
        on conflict (plan_id) do update
          set failed_at = now(), sqlstate = excluded.sqlstate, attempts = plan_sweep_failures.attempts + 1;
    end;
  end loop;
  return moved;
end; $$;
-- Run by pg_cron as the owner only.
revoke all on function expire_due_plans(integer) from public, anon, authenticated;

commit;
