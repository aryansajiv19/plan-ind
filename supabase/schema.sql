-- ─────────────────────────────────────────────────────────────────
-- Dubai dinner decider — canonical schema.
-- This file is the description of the END STATE. It is NOT the way to
-- update a live database.
--
-- ⚠ DESTRUCTIVE. It drops and recreates every table. Safe to re-run for
-- *structure*; it destroys all data. There are real plans and now real
-- people/visits in the production database — running this against it wipes
-- them. Use the numbered migrations (migration-00N-*.sql) for anything
-- live; they are additive and re-run safe. Only run this file against an
-- empty/scratch project.
-- ─────────────────────────────────────────────────────────────────

-- digest() for the host-token hash comparison in execute_plan_command.
create extension if not exists pgcrypto;

-- 029: safety net captured from the live project (pre-dates this repo's
-- migration numbering) — force-enables RLS on any `public` table created
-- after this point, in case a future table forgets its own explicit
-- `enable row level security` below. Every table this file creates still
-- gets one explicitly; this only matters for a table added later by hand.
create or replace function public.rls_auto_enable()
 returns event_trigger
 language plpgsql
 security definer
 set search_path to 'pg_catalog'
as $function$
declare
  cmd record;
begin
  for cmd in
    select *
    from pg_event_trigger_ddl_commands()
    where command_tag in ('CREATE TABLE', 'CREATE TABLE AS', 'SELECT INTO')
      and object_type in ('table','partitioned table')
  loop
     if cmd.schema_name is not null and cmd.schema_name in ('public') and cmd.schema_name not in ('pg_catalog','information_schema') and cmd.schema_name not like 'pg_toast%' and cmd.schema_name not like 'pg_temp%' then
      begin
        execute format('alter table if exists %s enable row level security', cmd.object_identity);
        raise log 'rls_auto_enable: enabled RLS on %', cmd.object_identity;
      exception
        when others then
          raise log 'rls_auto_enable: failed to enable RLS on %', cmd.object_identity;
      end;
     else
        raise log 'rls_auto_enable: skip % (either system schema or not in enforced list: %.)', cmd.object_identity, cmd.schema_name;
     end if;
  end loop;
end;
$function$;
revoke all on function public.rls_auto_enable() from public, anon, authenticated;
do $$
begin
  if not exists (select 1 from pg_event_trigger where evtname = 'ensure_rls') then
    create event trigger ensure_rls on ddl_command_end
      when tag in ('CREATE TABLE', 'CREATE TABLE AS', 'SELECT INTO')
      execute function public.rls_auto_enable();
  end if;
end $$;

-- Social layer first: it references spots and plans.
drop table if exists plan_removed_members cascade;
drop table if exists folders cascade;
drop table if exists plan_sweep_failures cascade;
drop table if exists plan_time_votes cascade;
drop table if exists plan_time_options cascade;
drop table if exists plan_booking_owners cascade;
drop table if exists plan_host_tokens cascade;
drop table if exists member_ages cascade;
drop table if exists place_collection_items cascade;
drop table if exists place_imports cascade;
drop table if exists place_collections cascade;
drop table if exists moodboard_items cascade;
drop table if exists moodboards cascade;
drop table if exists notification_outbox cascade;
drop table if exists email_preferences cascade;
drop table if exists visit_comments cascade;
drop table if exists visit_likes cascade;
drop table if exists visit_photos cascade;
drop table if exists visit_collection_items cascade;
drop table if exists visit_collections cascade;
drop table if exists visit_companions cascade;
drop table if exists visits cascade;
drop table if exists friend_invites cascade;
drop table if exists friendships cascade;
drop table if exists people cascade;

drop table if exists ratings cascade;
drop table if exists rsvps cascade;
drop table if exists votes cascade;
drop table if exists plan_spots cascade;
drop table if exists plans cascade;
drop table if exists spots cascade;

-- Curated hangout places of any category. Pre-loaded so nobody researches.
-- ⚠ Column-level SELECT grants (051). RULE: a uid column on a client-readable
-- table is withheld from client SELECT by default and granted only deliberately.
-- Adding a column here requires a matching grant in a new migration, or clients
-- SILENTLY won't see it.
create table spots (
  id          uuid primary key default gen_random_uuid(),
  name        text not null,
  category    text not null default 'dinner', -- dinner | cafe | shisha | movie | ...
  minimum_age smallint not null default 0 check (minimum_age between 0 and 99),
  area        text not null,
  cuisine     text not null,            -- or a type label for non-food categories
  price_band  text check (price_band in ('$', '$$', '$$$')), -- 089: null = unknown
  min_spend   int  not null,            -- AED per person
  open_till   text not null,            -- e.g. '12am', '3am'
  vibe        text not null,
  photo_url   text,                     -- curated now; places-API-ready later
  -- 038: where the photo came from, because the claims are not
  -- interchangeable. A venue's own image IS that venue; a Wikimedia landmark
  -- shot usually is; a stock category image is NOT -- it only looks like one.
  -- photo_attribution is a licence obligation, not metadata: whatever renders
  -- photo_url MUST render this beside it when non-null. See migration-038.
  photo_source text check (photo_source is null or photo_source in ('venue_site', 'wikimedia', 'stock')),
  photo_attribution text check (photo_attribution is null or char_length(photo_attribution) <= 300),
  description text,                     -- a review blurb to help people decide
  booking_url text,
  source      text not null default 'curated' check (source in ('curated', 'custom')),
  visibility  text not null default 'community' check (visibility in ('private', 'friends', 'community')),
  created_by_user_id uuid references auth.users(id) on delete set null, -- 060
  address     text,
  latitude    double precision,
  longitude   double precision,
  -- 063: the only Places field Google lets us store indefinitely. Nothing
  -- else from Places is a column (terms: no caching beyond lat/lng 30 days).
  -- Curated-only, so a user cannot squat a place id on a custom spot.
  google_place_id text
    constraint spots_google_place_id_format check (google_place_id is null or google_place_id ~ '^[A-Za-z0-9_-]{10,255}$')
    constraint spots_google_place_id_curated_only check (google_place_id is null or source = 'curated'),
  places_synced_at timestamptz          -- 063: when the id was last confirmed; refresh after 12 months
  -- 060: a custom spot needs an owner on INSERT (trigger below), not
  -- forever: created_by_user_id goes null when the owner deletes their account
  -- and someone else's plan or visit still points at the spot.
  -- 038: a source that requires crediting must carry its credit, enforced
  -- here so an un-credited CC image cannot be inserted at all rather than
  -- relying on the backfill script to remember. Venue sites are exempt: it
  -- is their own image, used to represent them.
  ,constraint spots_photo_attribution_required check (
    photo_source is null or photo_source = 'venue_site' or photo_attribution is not null)
  ,constraint spots_photo_source_needs_photo check (
    photo_source is null or photo_url is not null)
  ,constraint spots_mainstream_content_check check (lower(concat_ws(' ', name, cuisine, vibe, description)) !~ '(strip[[:space:]-]*club|gentlemen''s[[:space:]]+club|adult[[:space:]-]+entertainment|erotic[[:space:]]+massage|escort[[:space:]]+service|brothel|sex[[:space:]]+club|swinger[[:space:]]+club|topless[[:space:]]+bar|nude[[:space:]]+show)')
);

create index spots_owner_idx on spots (created_by_user_id) where source = 'custom';
-- 027: app/home/page.tsx's `order by name limit 120` is the one unbounded-
-- growth hot query on this table (no source/category filter, just RLS) —
-- benchmarked ~49x faster with this index at 20k rows. See migration-027.
create index spots_name_idx on spots (name);

-- 040. Search is `name ilike '%q%'`, which no btree can serve. The btree
-- above is still used for a COMMON term (walk in name order, stop at
-- LIMIT 8); the pathological case is a rare or absent term, where it must
-- walk everything. Measured at 5082 rows: a miss went 2.256 ms -> 0.074 ms.
-- The planner ignores this index below ~1,200 rows -- a seq scan of 1082 is
-- genuinely cheaper -- so it is dormant at today's catalogue size and starts
-- paying just past 1000. See migration-040.
create extension if not exists pg_trgm with schema extensions;
create index spots_name_trgm_idx on spots using gin (name extensions.gin_trgm_ops);

-- 040. dealSpotIds filters source='curated' plus a category family; partial
-- on source since every deal query carries it. 0.656 ms -> 0.340 ms at 5082.
-- Deliberately NOT indexing `area`: it is never a SQL filter in this
-- codebase, only read in JS for coordinate lookup.
create index spots_curated_category_idx on spots (category) where source = 'curated';

-- A plan == one share link. The uuid IS the slug in the URL.
-- ⚠ Column-level SELECT grants (051). RULE: a uid column on a client-readable
-- table is withheld from client SELECT by default and granted only deliberately.
-- Adding a column here requires a matching grant in a new migration, or clients
-- SILENTLY won't see it.
create table plans (
  id             uuid primary key default gen_random_uuid(),
  created_by_user_id uuid references auth.users(id) on delete set null,
  title          text not null,
  category       text not null default 'dinner',
  area           text,
  deadline       timestamptz,
  status         text not null default 'open' check (status in ('open', 'decided')),
  stage          text not null default 'final' check (stage in ('gathering', 'pool', 'final', 'decided')),
  pool_count     smallint not null default 1 check (pool_count between 1 and 6),
  budget_per_person int check (budget_per_person is null or budget_per_person between 0 and 10000),
  origin_label   text,
  origin_latitude double precision,
  origin_longitude double precision,
  radius_km      int check (radius_km is null or radius_km between 1 and 500),
  smart_brief    text check (smart_brief is null or char_length(smart_brief) between 8 and 600),
  vibe_preferences text[] not null default '{}' check (cardinality(vibe_preferences) <= 6),
  avoid_preferences text[] not null default '{}' check (cardinality(avoid_preferences) <= 5),
  intelligence_model text,
  winner_spot_id uuid references spots(id),
  -- the last mile: a decision becomes a real, committed event
  event_time     timestamptz,           -- when the outing actually is
  booking_owner  text,                  -- voter_name of whoever's booking
  booked         boolean not null default false,
  created_at     timestamptz not null default now(),
  reopened_at    timestamptz,           -- 057: set by reopen_plan
  decided_at     timestamptz,           -- 069: set when status becomes decided
  group_summary  jsonb                  -- 100: what the group deal used (cap, centroid, answered, relaxed)
);

-- 014: schema.sql previously mirrored only plans' columns, not this index --
-- a project rebuilt from this file alone would silently lack it.
create index plans_creator_idx on plans (created_by_user_id);

-- Candidate places for a plan. New plans use three pools of three while
-- legacy plans remain a single final round.
create table plan_spots (
  plan_id     uuid not null references plans(id) on delete cascade,
  spot_id     uuid not null references spots(id) on delete cascade,
  pool_number smallint not null default 1 check (pool_number between 1 and 6),
  advanced    boolean not null default false,
  primary key (plan_id, spot_id)
);

create index plan_spots_pool_idx on plan_spots (plan_id, pool_number);

-- One row per voter choice in a pool or final. One vote per ACCOUNT per round
-- is enforced by the partial unique index votes_user_round_key (061, at the
-- end of this file) — keyed on auth user_id, not the caller-chosen token hash
-- or the typed name.
-- ⚠ Column-level SELECT grants (049): adding a column here requires a matching
-- grant in a new migration, or clients SILENTLY won't see it.
create table votes (
  id         uuid primary key default gen_random_uuid(),
  plan_id    uuid not null references plans(id) on delete cascade,
  spot_id    uuid not null references spots(id) on delete cascade,
  voter_name text not null,
  value      boolean not null,
  phase      text not null default 'final' check (phase in ('pool', 'final')),
  pool_number smallint not null default 0 check (pool_number between 0 and 6),
  participant_token_hash text,
  -- 043: who actually cast this. The hash beside it is an identity
  -- marker, NOT a credential -- see the 043 section below.
  user_id    uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now()
);

create index votes_plan_idx on votes (plan_id);
create index votes_round_idx on votes (plan_id, phase, pool_number);

-- One row per (voter, plan). coming = true means "I'm actually coming".
-- Headcount (not vote count) is what the booking uses.
-- ⚠ Column-level SELECT grants (049): adding a column here requires a matching
-- grant in a new migration, or clients SILENTLY won't see it.
create table rsvps (
  id         uuid primary key default gen_random_uuid(),
  plan_id    uuid not null references plans(id) on delete cascade,
  voter_name text not null,
  coming     boolean not null default true,
  choice     text not null default 'coming' check (choice in ('coming', 'maybe', 'no')),
  participant_token_hash text,
  -- 035: carpool coordination -- a list, not a matcher (design-system/
  -- SPECS.md §10.2). seats_available only means something when driving.
  transport  text check (transport in ('driving', 'need_ride', 'own_way')),
  seats_available smallint check (seats_available is null or seats_available between 0 and 8),
  created_at timestamptz not null default now(),
  unique (plan_id, voter_name),
  -- 043: who actually replied. See the 043 section below.
  user_id    uuid references auth.users(id) on delete set null,
  constraint rsvps_seats_only_when_driving check (seats_available is null or transport = 'driving')
);

create index rsvps_plan_idx on rsvps (plan_id);

-- One rating per (plan, voter) after the visit: stars + "would go again?".
-- ⚠ Column-level SELECT grants (049): adding a column here requires a matching
-- grant in a new migration, or clients SILENTLY won't see it.
create table ratings (
  id         uuid primary key default gen_random_uuid(),
  plan_id    uuid not null references plans(id) on delete cascade,
  spot_id    uuid not null references spots(id) on delete cascade,
  voter_name text not null,
  stars      int  not null check (stars between 1 and 5),
  again      boolean not null,
  participant_token_hash text,
  -- 043: who actually rated. See the 043 section below.
  user_id    uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  unique (plan_id, voter_name)
);

create index ratings_plan_idx on ratings (plan_id);
create index ratings_spot_idx on ratings (spot_id);

-- ── The social layer (migration 005) ───────────────────────────────
-- A device profile, still no auth. The browser generates a uuid + display
-- name once (lib/device.ts) and upserts a row into `people`; `people.id` is
-- therefore supplied BY THE CLIENT and the default below is a safety net.
-- `auth_user_id` is the upgrade seam: adopting Supabase Auth later is a
-- backfill, not a rewrite.
--
-- This does NOT replace voter_name. votes / rsvps / ratings stay keyed by a
-- free-typed name and are untouched. The only bridge is visits.plan_id.
--
-- All three display columns are anon-writable under `update people
-- using (true)`, so every one of them is bounded and normalised in the
-- database rather than only in the client (migration 006).
create table people (
  id           uuid primary key default gen_random_uuid(), -- client-generated in practice
  display_name text not null check (char_length(trim(display_name)) between 1 and 40),
  emoji        text not null default '🙂',       -- lightweight avatar, no uploads
  color        text not null default '#6b34e0'   -- hex, matches the app palette
                 check (color ~ '^#[0-9a-fA-F]{6}$'),
  auth_user_id uuid unique references auth.users(id) on delete cascade,
  created_at   timestamptz not null default now(),
  updated_at   timestamptz not null default now(),

  -- The stored value is trimmed by people_before_write() below, so this
  -- raw-length bound is the belt to that braces: "Bob" plus a thousand
  -- spaces no longer slips past the trim()-based check above.
  constraint people_display_name_len check (char_length(display_name) between 1 and 40),

  -- `emoji` was bare text. It renders in the avatar slot on every card this
  -- person appears on, so it is bounded to 1-8 characters — measured against
  -- real sequences: 🙂 = 1, 🇦🇪 = 2, 👍🏽 = 2, 1️⃣ = 3, 👨‍👩‍👧‍👦 = 7.
  constraint people_emoji_len check (char_length(emoji) between 1 and 8),

  -- ...and stripped of C0/C1 controls and the bidi overrides/isolates,
  -- which can reorder or hide the text around wherever it renders. The
  -- class is built with chr() so this file stays pure ASCII:
  --   8206 U+200E LRM, 8207 U+200F RLM,
  --   8234 U+202A..8238 U+202E (embed/override/pop),
  --   8294 U+2066..8297 U+2069 (isolates).
  -- NOT excluded, because compound emoji are built from them:
  --   8205 U+200D ZWJ, 65039 U+FE0F VS16, 8419 U+20E3 combining keycap.
  constraint people_emoji_safe check (
    emoji !~ '[[:cntrl:]]'
    and emoji !~ ('[' || chr(8206) || chr(8207)
                      || chr(8234) || '-' || chr(8238)
                      || chr(8294) || '-' || chr(8297) || ']')
  )
);

-- Normalises the writable columns, and makes the identity columns
-- (`id`, `auth_user_id`) unwritable by PostgREST clients.
--
-- RLS is row-level, not column-level, so `update people using (true)` left
-- the `unique` auth-upgrade seam writable today: anyone could squat uuids in
-- it or set it on somebody else's row, which at v2 either blocks the real
-- user's backfill with a unique violation or binds a profile to the wrong
-- identity.
--
-- This is a trigger and not `revoke update (auth_user_id) ... from anon`
-- because, measured on PostgreSQL 16: (a) revoking a column privilege
-- against a table-level grant is a silent no-op, which is exactly what
-- Supabase grants anon; (b) the correct revoke-then-column-grant form breaks
-- `on conflict (id) do update set id = excluded.id, ...`, a shape PostgREST
-- may emit for upsertMe(); (c) neither revoke form covers INSERT, so a
-- chosen auth_user_id could still burn the unique index on POST /people.
--
-- Scoped to anon/authenticated, so a v2 backfill run as the table owner is
-- unaffected. NOT security definer; it only copies OLD values forward.
create or replace function people_before_write() returns trigger
language plpgsql as $$
begin
  new.display_name := trim(new.display_name);
  new.emoji        := trim(new.emoji);
  new.color        := lower(trim(new.color));

  if current_user = 'anon' then
    if tg_op = 'INSERT' then
      new.auth_user_id := null;
    else
      new.id           := old.id;
      new.auth_user_id := old.auth_user_id;
    end if;
  elsif current_user = 'authenticated' then
    if tg_op = 'INSERT' then
      new.id           := auth.uid();
      new.auth_user_id := auth.uid();
    else
      new.id           := old.id;
      new.auth_user_id := old.auth_user_id;
    end if;
  end if;

  return new;
end $$;

create trigger people_before_write
  before insert or update on people
  for each row execute function people_before_write();

create or replace function ensure_authenticated_profile(
  p_display_name text,
  p_emoji text default '🙂',
  p_color text default '#6b34e0'
) returns uuid
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  user_id uuid := auth.uid();
  profile_id uuid;
  safe_name text := left(coalesce(nullif(trim(p_display_name), ''), 'Friend'), 40);
  safe_emoji text := left(coalesce(nullif(trim(p_emoji), ''), '🙂'), 8);
  safe_color text := lower(coalesce(nullif(trim(p_color), ''), '#6b34e0'));
begin
  if user_id is null then
    raise exception 'Authentication required' using errcode = '42501';
  end if;
  select id into profile_id from people where auth_user_id = user_id;
  if profile_id is not null then return profile_id; end if;
  insert into people (id, display_name, emoji, color, auth_user_id)
  values (user_id, safe_name, safe_emoji, safe_color, user_id)
  on conflict (auth_user_id) do update set auth_user_id = excluded.auth_user_id
  returning id into profile_id;
  return profile_id;
end $$;

revoke all on function ensure_authenticated_profile(text, text, text) from public;
grant execute on function ensure_authenticated_profile(text, text, text) to authenticated;

-- SYMMETRIC friendship, materialised as two directed rows (a→b and b→a),
-- kept in sync by the trigger below.
--
-- Why symmetric, not a one-directional follow: friendship is established by
-- swapping personal invite links: one person creates the link, the other
-- redeems it (048's redeem_friend_invite, the only write path). The link is
-- the handshake; both edges are written at once.
--
-- Why two rows, not one canonical (least, greatest) pair: "my friends" is
-- then a single index scan on the primary key, not an OR/UNION across two
-- columns. Read path: select ... from friendships where person_id = $me.
create table friendships (
  person_id  uuid not null,
  friend_id  uuid not null,
  created_at timestamptz not null default now(),
  primary key (person_id, friend_id),
  constraint friendships_person_id_fkey foreign key (person_id)
    references people(id) on delete cascade,
  constraint friendships_friend_id_fkey foreign key (friend_id)
    references people(id) on delete cascade,
  constraint friendships_no_self check (person_id <> friend_id)
);

create index friendships_friend_idx on friendships (friend_id);

-- Mirror every insert/delete so the pair can never be half-written.
-- Terminates: the mirrored write is a no-op the second time round
-- (on conflict do nothing / 0 rows deleted), so no trigger fires again.
create or replace function mirror_friendship() returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  if tg_op = 'INSERT' then
    insert into friendships (person_id, friend_id)
    values (new.friend_id, new.person_id)
    on conflict do nothing;
    return new;
  else
    delete from friendships
    where person_id = old.friend_id and friend_id = old.person_id;
    return old;
  end if;
end $$;

create trigger friendships_mirror_ins
  after insert on friendships
  for each row execute function mirror_friendship();

create trigger friendships_mirror_del
  after delete on friendships
  for each row execute function mirror_friendship();

-- "I went to this place." Stands alone OR originates from a decided plan.
--   plan_id is null     → logged by hand, no plan involved
--   plan_id is not null → came from a decided plan's winner_spot_id
--
-- plan_id is `on delete set null` (NOT cascade, unlike votes/rsvps/ratings)
-- on purpose: a visit is personal history that outlives the plan that
-- produced it. Deleting the plan must not erase your log.
--
-- unique (person_id, plan_id) with the default NULLS DISTINCT is load
-- bearing: it makes "log the visit for this plan" idempotently upsertable,
-- while leaving standalone visits (plan_id null) unlimited.
--
-- group_label is the "a group as well" case: name the outing/crew ("Friday
-- crew") alongside, or instead of, individual companion tags.
create table visits (
  id          uuid primary key default gen_random_uuid(),
  person_id   uuid not null references people(id) on delete cascade, -- whose log this is
  spot_id     uuid not null references spots(id) on delete cascade,
  plan_id     uuid references plans(id) on delete set null,
  visited_at  timestamptz not null default now(),
  group_label text check (group_label is null or char_length(trim(group_label)) between 1 and 40),
  note        text check (note is null or char_length(note) <= 280),
  created_at  timestamptz not null default now(),
  unique (person_id, plan_id)
);

create index visits_person_idx on visits (person_id, visited_at desc); -- profile feed
create index visits_spot_idx   on visits (spot_id, visited_at desc);   -- "who's been here"
create index visits_plan_idx   on visits (plan_id) where plan_id is not null;

-- The stored values of group_label / note were never trimmed (the CHECKs
-- above trim only to measure). Whitespace-only input now becomes NULL
-- instead of violating the CHECK and failing the whole write.
create or replace function trim_visit_text() returns trigger
language plpgsql as $$
begin
  new.group_label := nullif(trim(new.group_label), '');
  new.note        := nullif(trim(new.note), '');
  return new;
end $$;

create trigger visits_before_write
  before insert or update on visits
  for each row execute function trim_visit_text();

-- Who you went with. EXACTLY ONE of the two identity paths per row:
--   person_id set, companion_name null → a tagged profile. Renders live
--     from people.display_name, so renames propagate, and it's clickable.
--   person_id null, companion_name set → a free-typed name. The common
--     case: most companions have no profile yet. It's also how the app
--     pre-fills companions from a plan's rsvps, which only carry
--     voter_name strings.
--
-- The two unique constraints rely on NULLS DISTINCT: you can't tag the same
-- profile twice or type the same name twice, but a tagged profile (name
-- null) never collides with a typed name (person_id null).
--
-- person_id is `on delete cascade`, NOT set null: SET NULL would blank the
-- column and immediately violate the CHECK below, making it impossible to
-- delete a tagged person at all. Deleting a profile therefore removes its
-- tags from other people's visits too.
create table visit_companions (
  id             uuid primary key default gen_random_uuid(),
  visit_id       uuid not null references visits(id) on delete cascade,
  person_id      uuid references people(id) on delete cascade,
  companion_name text check (companion_name is null or char_length(trim(companion_name)) between 1 and 40),
  created_at     timestamptz not null default now(),
  constraint visit_companions_identity check (
    (person_id is not null and companion_name is null) or
    (person_id is null     and companion_name is not null)
  ),
  unique (visit_id, person_id),
  unique (visit_id, companion_name)
);

create index visit_companions_visit_idx  on visit_companions (visit_id);
create index visit_companions_person_idx on visit_companions (person_id)
  where person_id is not null; -- "visits I was tagged in"

-- `unique (visit_id, companion_name)` above is exact-string, and
-- normaliseCompanions() in lib/social.ts folds case only on the client — so
-- a direct PostgREST call could store "Sara", "sara" and "Sara " as three
-- companions on one visit. Trim on write, plus a case-insensitive unique
-- index. Display casing is preserved; only the uniqueness key is folded.
create or replace function trim_companion_name() returns trigger
language plpgsql as $$
begin
  new.companion_name := nullif(trim(new.companion_name), '');
  return new;
end $$;

create trigger visit_companions_before_write
  before insert or update on visit_companions
  for each row execute function trim_companion_name();

-- NULLS DISTINCT (the index default) is load bearing here exactly as it is
-- on the constraint this shadows: rows with companion_name null are tagged
-- profiles and must never collide with each other.
create unique index visit_companions_name_ci_idx
  on visit_companions (visit_id, lower(companion_name));

-- Personal, user-named folders for organizing visit history. The item table
-- is many-to-many so one visit can appear in several useful collections.
create table visit_collections (
  id         uuid primary key default gen_random_uuid(),
  person_id  uuid not null references people(id) on delete cascade,
  name       text not null check (char_length(trim(name)) between 1 and 40),
  created_at timestamptz not null default now()
);
create unique index visit_collections_name_ci_idx
  on visit_collections (person_id, lower(trim(name)));

create table visit_collection_items (
  collection_id uuid not null references visit_collections(id) on delete cascade,
  visit_id      uuid not null references visits(id) on delete cascade,
  created_at    timestamptz not null default now(),
  primary key (collection_id, visit_id)
);
create index visit_collection_items_visit_idx on visit_collection_items (visit_id);

-- Photo bytes live in the private `visit-photos` Storage bucket; this table
-- owns their visit relationship, caption and audience.
create table visit_photos (
  id           uuid primary key default gen_random_uuid(),
  visit_id     uuid not null references visits(id) on delete cascade,
  person_id    uuid not null references people(id) on delete cascade,
  storage_path text not null unique,
  caption      text check (caption is null or char_length(caption) <= 160),
  visibility   text not null default 'friends' check (visibility in ('private', 'friends', 'community')),
  created_at   timestamptz not null default now()
);
create index visit_photos_visit_idx on visit_photos (visit_id, created_at);
create index visit_photos_person_idx on visit_photos (person_id, created_at desc);

-- 036: Discover moodboards (design-system/SPECS.md §15.3). Same free-form,
-- user-named-collection shape as visit_collections above, not
-- place_collections' fixed-default-pair model. storage_path (not an inline
-- base64 image) matches visit_photos' real-image-bytes pattern -- see
-- migration 036's header for why that's a deliberate deviation from
-- lib/planning.ts's demo-only imageDataUrl shape.
create table moodboards (
  id         uuid primary key default gen_random_uuid(),
  person_id  uuid not null references people(id) on delete cascade,
  name       text not null check (char_length(trim(name)) between 1 and 40),
  theme      text check (theme is null or char_length(theme) <= 40),
  visibility text not null default 'private' check (visibility in ('private', 'friends', 'shared')),
  created_at timestamptz not null default now()
);
create unique index moodboards_name_ci_idx
  on moodboards (person_id, lower(trim(name)));

create table moodboard_items (
  id           uuid primary key default gen_random_uuid(),
  moodboard_id uuid not null references moodboards(id) on delete cascade,
  kind         text not null check (kind in ('place', 'link', 'photo')),
  label        text not null check (char_length(trim(label)) between 1 and 80),
  note         text check (note is null or char_length(note) <= 280),
  storage_path text,
  source_url   text check (source_url is null or char_length(source_url) <= 2048),
  created_at   timestamptz not null default now()
);
create index moodboard_items_moodboard_idx on moodboard_items (moodboard_id);

-- Links discovered on social platforms enter as imports, then resolve to a
-- real spot. Lists can hold either a resolved spot or an import still waiting
-- for identification, so the user never loses the original post.
create table place_collections (
  id         uuid primary key default gen_random_uuid(),
  person_id  uuid not null references people(id) on delete cascade,
  name       text not null check (char_length(trim(name)) between 1 and 40),
  kind       text not null default 'custom' check (kind in ('want_to_try', 'planning', 'custom')),
  created_at timestamptz not null default now()
);
create unique index place_collections_name_ci_idx on place_collections (person_id, lower(trim(name)));
create unique index place_collections_system_kind_idx on place_collections (person_id, kind) where kind <> 'custom';

create table place_imports (
  id               uuid primary key default gen_random_uuid(),
  person_id        uuid not null references people(id) on delete cascade,
  source_url       text not null check (char_length(source_url) between 8 and 2048),
  normalized_url   text not null check (char_length(normalized_url) between 8 and 2048),
  provider         text not null check (provider in ('instagram', 'tiktok', 'facebook', 'reddit', 'youtube', 'web')),
  status           text not null default 'pending' check (status in ('pending', 'resolving', 'resolved', 'needs_input', 'failed')),
  resolved_spot_id uuid references spots(id) on delete set null,
  extracted_data   jsonb not null default '{}'::jsonb,
  error_code       text,
  created_at       timestamptz not null default now(),
  updated_at       timestamptz not null default now(),
  unique (person_id, normalized_url)
);
create index place_imports_person_idx on place_imports (person_id, created_at desc);
create index place_imports_status_idx on place_imports (status, created_at) where status <> 'resolved';

create table place_collection_items (
  id            uuid primary key default gen_random_uuid(),
  collection_id uuid not null references place_collections(id) on delete cascade,
  spot_id       uuid references spots(id) on delete cascade,
  import_id     uuid references place_imports(id) on delete cascade,
  note          text check (note is null or char_length(note) <= 280),
  created_at    timestamptz not null default now(),
  constraint place_collection_items_one_source check (
    (spot_id is not null and import_id is null) or (spot_id is null and import_id is not null)
  )
);
create unique index place_collection_items_spot_idx on place_collection_items (collection_id, spot_id) where spot_id is not null;
create unique index place_collection_items_import_idx on place_collection_items (collection_id, import_id) where import_id is not null;

create or replace function ensure_default_place_collections(profile_id uuid) returns void
language plpgsql security definer set search_path = public, pg_temp as $$
begin
  insert into place_collections (person_id, name, kind)
  values (profile_id, 'Want to try', 'want_to_try'), (profile_id, 'Planning', 'planning')
  on conflict do nothing;
end $$;
revoke all on function ensure_default_place_collections(uuid) from public;

create or replace function people_default_place_collections() returns trigger
language plpgsql security definer set search_path = public, pg_temp as $$
begin
  perform ensure_default_place_collections(new.id);
  return new;
end $$;
create trigger people_default_place_collections_after_insert
  after insert on people for each row execute function people_default_place_collections();

-- ── Row Level Security ─────────────────────────────────────────────
-- No auth in v1. Access is "you have the link." We turn RLS on so the
-- database isn't wide open by default, then grant exactly what the loop
-- needs to the anon role. Tradeoff: anyone with the anon key can write
-- votes and flip a plan's status. Acceptable for an MVP link-shared app;
-- v2 tightens this by moving writes behind an edge function.

alter table spots      enable row level security;
alter table plans      enable row level security;
alter table plan_spots enable row level security;
alter table votes      enable row level security;
alter table rsvps      enable row level security;
alter table ratings    enable row level security;

alter table people           enable row level security;
alter table friendships      enable row level security;
alter table visits           enable row level security;
alter table visit_companions enable row level security;
alter table visit_collections enable row level security;
alter table visit_collection_items enable row level security;
alter table visit_photos enable row level security;
alter table moodboards enable row level security;
alter table moodboard_items enable row level security;
alter table place_collections enable row level security;
alter table place_imports enable row level security;
alter table place_collection_items enable row level security;

-- Curated/community places are discoverable. A private custom place is only
-- visible to its owner or to someone holding a plan link that includes it.
create policy "read spots" on spots for select using (
  source = 'curated'
  or visibility = 'community'
  or created_by_user_id = auth.uid()
  or exists (select 1 from plan_spots ps where ps.spot_id = spots.id)
);
create policy "read plans"      on plans      for select using (true);
create policy "read plan_spots" on plan_spots for select using (true);
create policy "read votes"      on votes      for select using (true);
create policy "read rsvps"      on rsvps      for select using (true);
create policy "read ratings"    on ratings    for select using (true);

-- Tallies stay public — everyone holding the link watches the same board.
-- WRITES DO NOT. There is deliberately no insert/update/delete policy on
-- votes, rsvps or ratings: migration 018 replaced them with the
-- security-definer RPCs defined at the bottom of this file, which bind each
-- row to a participant token and validate it against the plan. Adding a
-- direct write policy here would reopen that hole.

-- Starting a plan (used by the create flow) + "decide for us" updates.
create policy "create own plans" on plans for insert to authenticated with check (created_by_user_id = (select auth.uid()));
create policy "update own plans" on plans for update to authenticated
  using (created_by_user_id = (select auth.uid()))
  with check (created_by_user_id = (select auth.uid()));
create policy "attach own plan_spots" on plan_spots for insert to authenticated with check (exists (select 1 from plans p where p.id = plan_id and p.created_by_user_id = (select auth.uid())));

-- Signed-in members can maintain their own saved custom-place library.
create policy "create custom spots" on spots for insert with check (
  source = 'custom' and created_by_user_id = auth.uid()
);
create policy "update own custom spots" on spots for update
  using (source = 'custom' and created_by_user_id = auth.uid())
  with check (source = 'custom' and created_by_user_id = auth.uid());
create policy "delete own custom spots" on spots for delete
  using (source = 'custom' and created_by_user_id = auth.uid());


-- ── Social layer policies (migration 005) ──────────────────────────
-- Same posture as above: using (true) / with check (true). Not tightened,
-- not loosened. Each grant states who can now do what.
--
-- ⚠ WHERE THIS REACHES FURTHER THAN "YOU HAVE THE LINK" — for `security`:
--  1. `people` insert/update are unrestricted. Anyone holding the anon key
--     (public by design) can create unlimited profiles, and can RENAME /
--     RE-EMOJI / RECOLOUR any existing person, including yours. No secret
--     is tied to a person id, so this cannot be fixed without inventing
--     auth. The user accepted "impersonable by design"; defacement of an
--     existing profile by a stranger is the sharper edge of that.
--  2. `friendships` insert lets anyone friend any two people together —
--     and because friendship is symmetric, that forces a stranger into
--     YOUR friends list, not just theirs.
--  3. The deletes below are row-unrestricted: anyone with the anon key can
--     delete ANY friendship, visit, or companion tag, not only their own.
--     Same posture as the existing "clear votes" policy, but visits are
--     durable personal history rather than in-flight plan state, so the
--     blast radius is larger.
--  4. Reads are fully public: `visits` is enumerable in bulk, not just per
--     profile link. The agreed model is "anyone with your profile link can
--     see your visits"; unfiltered select is strictly broader, because the
--     link stops being the thing you need.
--
-- NOT granted (never part of the loop, so this is not a tightening):
-- delete on `people`; update on visits / friendships / visit_companions.
-- Editing a visit = delete + re-log.
--
-- ⚠ 052 ADDED an owner-only UPDATE on visits, column-scoped to visited_at,
-- group_label and note (security-reviewed). logVisit must STILL not use
-- `.upsert`: person_id/spot_id/plan_id are not updatable, so an upsert fails.
-- History below: why UPDATE was withheld before that.
-- PostgreSQL applies UPDATE policies to the ON CONFLICT DO UPDATE path, so
-- with no UPDATE policy an upsert on visits fails with
--   ERROR: new row violates row-level security policy (USING expression)
--          for table "visits"
-- (reproduced on PostgreSQL 16). That is why logVisit() in lib/social.ts
-- does delete-then-insert instead of `.upsert({ onConflict: ... })`.
-- Granting `update on visits using (true)` would fix the upsert AND let any
-- holder of the public anon key silently rewrite the contents of anyone's
-- visit log in place. Deletion is already possible and is at least visible;
-- silent content forgery on durable personal history is not.
--
-- Note also that `people`'s identity columns are NOT protected by policy —
-- RLS is row-level. `people_before_write()` above is what makes `id` and
-- `auth_user_id` unwritable by anon.

create policy "read people" on people for select to anon, authenticated using (true);
create policy "create own profile" on people for insert to authenticated
  with check (id = (select auth.uid()) and auth_user_id = (select auth.uid()));
create policy "update own profile" on people for update to authenticated
  using (auth_user_id = (select auth.uid())) with check (auth_user_id = (select auth.uid()));

create policy "read friendships" on friendships for select to anon, authenticated using (true);
create policy "add own friendships" on friendships for insert to authenticated
  with check (exists (select 1 from people p where p.id = person_id and p.auth_user_id = (select auth.uid())));
create policy "remove own friendships" on friendships for delete to authenticated
  using (exists (select 1 from people p where p.id = person_id and p.auth_user_id = (select auth.uid())));

create policy "read visits" on visits for select to anon, authenticated using (true);
create policy "log own visits" on visits for insert to authenticated
  with check (exists (select 1 from people p where p.id = person_id and p.auth_user_id = (select auth.uid())));
create policy "delete own visits" on visits for delete to authenticated
  using (exists (select 1 from people p where p.id = person_id and p.auth_user_id = (select auth.uid())));

create policy "read companions" on visit_companions for select to anon, authenticated using (true);
create policy "tag own visit companions" on visit_companions for insert to authenticated
  with check (exists (select 1 from visits v join people p on p.id = v.person_id where v.id = visit_id and p.auth_user_id = (select auth.uid())));
create policy "untag own visit companions" on visit_companions for delete to authenticated
  using (exists (select 1 from visits v join people p on p.id = v.person_id where v.id = visit_id and p.auth_user_id = (select auth.uid())));

create policy "manage own visit collections" on visit_collections for all to authenticated
  using (exists (select 1 from people p where p.id = person_id and p.auth_user_id = (select auth.uid())))
  with check (exists (select 1 from people p where p.id = person_id and p.auth_user_id = (select auth.uid())));

create policy "manage own visit collection items" on visit_collection_items for all to authenticated
  using (exists (
    select 1 from visit_collections c join people p on p.id = c.person_id
    where c.id = collection_id and p.auth_user_id = (select auth.uid())
  ))
  with check (exists (
    select 1 from visit_collections c
    join visits v on v.id = visit_id and v.person_id = c.person_id
    join people p on p.id = c.person_id
    where c.id = collection_id and p.auth_user_id = (select auth.uid())
  ));

-- 036: moodboards. Owner-scoped, matches "manage own visit collections"
-- exactly.
create policy "manage own moodboards" on moodboards for all to authenticated
  using (exists (select 1 from people p where p.id = person_id and p.auth_user_id = (select auth.uid())))
  with check (exists (select 1 from people p where p.id = person_id and p.auth_user_id = (select auth.uid())));

create policy "manage own moodboard items" on moodboard_items for all to authenticated
  using (exists (
    select 1 from moodboards b join people p on p.id = b.person_id
    where b.id = moodboard_id and p.auth_user_id = (select auth.uid())
  ))
  with check (exists (
    select 1 from moodboards b join people p on p.id = b.person_id
    where b.id = moodboard_id and p.auth_user_id = (select auth.uid())
  ));

create policy "read permitted visit photos" on visit_photos for select to anon, authenticated using (
  visibility = 'community'
  or exists (select 1 from people owner where owner.id = person_id and owner.auth_user_id = (select auth.uid()))
  or (
    visibility = 'friends' and exists (
      select 1 from people owner
      join friendships f on f.person_id = owner.id
      join people viewer on viewer.id = f.friend_id
      where owner.id = person_id and viewer.auth_user_id = (select auth.uid())
    )
  )
);
create policy "manage own visit photos" on visit_photos for all to authenticated
  using (exists (select 1 from people p where p.id = person_id and p.auth_user_id = (select auth.uid())))
  with check (
    exists (select 1 from people p where p.id = person_id and p.auth_user_id = (select auth.uid()))
    and exists (select 1 from visits v where v.id = visit_id and v.person_id = visit_photos.person_id)
  );

insert into storage.buckets (id, name, public)
values ('visit-photos', 'visit-photos', false)
on conflict (id) do nothing;
-- storage.objects outlives the table drops above, so its policies must be
-- dropped by name for this file to re-run.
drop policy if exists "read permitted visit photo files" on storage.objects;
drop policy if exists "upload own visit photos" on storage.objects;
drop policy if exists "manage own visit photo files" on storage.objects;
drop policy if exists "delete own visit photo files" on storage.objects;
drop policy if exists "read spot photo files" on storage.objects;
drop policy if exists "no client writes to spot photos" on storage.objects;
drop policy if exists "no client updates to spot photos" on storage.objects;
drop policy if exists "no client deletes of spot photos" on storage.objects;
create policy "read permitted visit photo files" on storage.objects for select to anon, authenticated
  using (bucket_id = 'visit-photos' and exists (
    select 1 from public.visit_photos photo where photo.storage_path = name
  ));
create policy "upload own visit photos" on storage.objects for insert to authenticated
  with check (bucket_id = 'visit-photos' and (storage.foldername(name))[1] = (select auth.uid())::text);
create policy "manage own visit photo files" on storage.objects for update to authenticated
  using (bucket_id = 'visit-photos' and owner_id = (select auth.uid())::text)
  with check (bucket_id = 'visit-photos' and owner_id = (select auth.uid())::text);
create policy "delete own visit photo files" on storage.objects for delete to authenticated
  using (bucket_id = 'visit-photos' and owner_id = (select auth.uid())::text);

-- 038: catalogue photos. PUBLIC, unlike visit-photos, and deliberately so:
-- there is no owning user to sign a URL, and every visitor loads these on
-- every card, so an expiring signed URL is the wrong shape entirely.
insert into storage.buckets (id, name, public)
values ('spot-photos', 'spot-photos', true)
on conflict (id) do update set public = true;

create policy "read spot photo files" on storage.objects for select to anon, authenticated
  using (bucket_id = 'spot-photos');
-- Public-read is not public-write, and nothing in this project can write here
-- through the API: there is deliberately NO service-role key (see the
-- invariants in CLAUDE.md), so the six catalogue images are uploaded by the
-- owner through the Supabase dashboard. Stated precisely because an earlier
-- draft of this comment said "the backfill writes via the service role",
-- which was wrong and is the kind of prose that authorises someone to mint
-- one later.
--
-- ⚠ `as restrictive` is load-bearing. As ordinary permissive policies these
-- would be OR'd with the visit-photos grants above and would GRANT insert
-- into every other bucket unconditionally, defeating visit-photos' own
-- folder-ownership check. Restrictive policies are AND'd, so they subtract
-- permission without granting any. A permissive policy cannot express
-- "deny". (Caught by verify-journey.mjs step 25 on 038's first draft.)
create policy "no client writes to spot photos" on storage.objects
  as restrictive for insert to anon, authenticated
  with check (bucket_id <> 'spot-photos');
create policy "no client updates to spot photos" on storage.objects
  as restrictive for update to anon, authenticated
  using (bucket_id <> 'spot-photos');
create policy "no client deletes of spot photos" on storage.objects
  as restrictive for delete to anon, authenticated
  using (bucket_id <> 'spot-photos');

create policy "manage own place collections" on place_collections for all to authenticated
  using (exists (select 1 from people p where p.id = person_id and p.auth_user_id = (select auth.uid())))
  with check (exists (select 1 from people p where p.id = person_id and p.auth_user_id = (select auth.uid())));
create policy "manage own place imports" on place_imports for all to authenticated
  using (exists (select 1 from people p where p.id = person_id and p.auth_user_id = (select auth.uid())))
  with check (exists (select 1 from people p where p.id = person_id and p.auth_user_id = (select auth.uid())));
create policy "manage own place collection items" on place_collection_items for all to authenticated
  using (exists (
    select 1 from place_collections c join people p on p.id = c.person_id
    where c.id = collection_id and p.auth_user_id = (select auth.uid())
  ))
  with check (exists (
    select 1 from place_collections c join people p on p.id = c.person_id
    where c.id = collection_id and p.auth_user_id = (select auth.uid())
  ) and (
    import_id is null or exists (
      select 1 from place_imports i join people owner on owner.id = i.person_id
      where i.id = import_id and owner.auth_user_id = (select auth.uid())
    )
  ));

-- ── Realtime ───────────────────────────────────────────────────────
-- Broadcast row changes so the vote screen updates live.
alter publication supabase_realtime add table votes;
alter publication supabase_realtime add table plans;
alter publication supabase_realtime add table rsvps;
alter publication supabase_realtime add table ratings;
-- 022: plan_spots. `advanced` flips when the host advances a round, and the
-- share-link screen subscribes to that UPDATE. postgres_changes applies
-- plan_spots' own RLS per subscriber ("read accessible plan spots" =
-- membership in plan_access), so this reaches exactly the set that can
-- already SELECT the row, and plan_spots holds no secret.
alter publication supabase_realtime add table plan_spots;

-- The social tables (people, friendships, visits, visit_companions) are
-- deliberately NOT in the publication. Adding a table broadcasts its rows
-- to every anon subscriber — an access-control decision, not a perf one.
-- The vote screen needs live updates because several people act on one
-- shared screen at once; a profile feed, a friends list and a visit log are
-- read-on-open and refetch fine. Revisit only if a genuinely live shared
-- surface ships, and treat it as a security decision then.

-- ── Secrets and server-owned facts (migration 019) ─────────────────
-- Two things the client must never be able to read or forge. Both live in
-- their own table rather than as a column on a publicly readable row,
-- because `read plans` is `using (true)` and realtime broadcasts whole rows
-- — a secret column there is a secret in name only.

-- The host token proves who started a plan. Insert-only: no select, update
-- or delete policy exists, so once written it is invisible to every client
-- and only the security-definer function below can compare against it.
create table plan_host_tokens (
  plan_id    uuid primary key references plans (id) on delete cascade,
  token_hash text not null,
  created_at timestamptz not null default now()
);
alter table plan_host_tokens enable row level security;
create policy "attach host token" on plan_host_tokens for insert to authenticated
  with check (exists (
    select 1 from plans p
    where p.id = plan_id and p.created_by_user_id = (select auth.uid())
  ));

-- Date of birth drives the 13/18/21 gates, so it cannot live in auth
-- user_metadata: the browser can rewrite that with auth.updateUser({ data }),
-- which would let an account certify its own age. Readable by its owner,
-- writable only through set_birth_date, which refuses to overwrite.
create table member_ages (
  user_id       uuid primary key references auth.users (id) on delete cascade,
  date_of_birth date not null,
  created_at    timestamptz not null default now()
);
alter table member_ages enable row level security;
create policy "read own age" on member_ages for select to authenticated
  using (user_id = (select auth.uid()));

-- Participant-token lookups: every RPC below resolves a caller by
-- (plan_id, participant_token_hash) before it writes.
-- 023: votes gets the round columns and UNIQUE — one choice per participant per
-- round is a database invariant, and cast_plan_vote upserts against it. The
-- prefix still serves the plain (plan_id, participant_token_hash) lookup.
create unique index votes_participant_round_key
  on votes (plan_id, participant_token_hash, phase, pool_number)
  where participant_token_hash is not null;
create index rsvps_participant_token_idx on rsvps (plan_id, participant_token_hash)
  where participant_token_hash is not null;
create index ratings_participant_token_idx on ratings (plan_id, participant_token_hash)
  where participant_token_hash is not null;

-- ── Write paths (migrations 015, 018, 019) ─────────────────────────
-- These functions ARE the write layer for plans, votes, rsvps and ratings.
-- The tables above grant no direct write access, so a project built from
-- this file without them can be read but never written to.
--
-- Kept verbatim in sync with
-- supabase/migration-019-secret-isolation-and-rpc-integrity.sql, plus 050's
-- return that drops created_by_user_id.
create or replace function execute_plan_command(
  p_plan_id uuid,
  p_host_token text,
  p_command text,
  p_patch jsonb default '{}'::jsonb
) returns jsonb
language plpgsql
security definer
set search_path = public, extensions, pg_temp
as $$
declare
  target plans%rowtype;
  stored_hash text;
  finalists uuid[] := '{}';
  winner uuid;
begin
  if p_host_token is null or length(p_host_token) < 32 then
    raise exception 'Invalid host token' using errcode = '42501';
  end if;

  select * into target from plans where id = p_plan_id for update;
  select token_hash into stored_hash from plan_host_tokens where plan_id = p_plan_id;
  if target.id is null or stored_hash is null
     or stored_hash <> encode(digest(p_host_token, 'sha256'), 'hex') then
    raise exception 'Host authorization required' using errcode = '42501';
  end if;

  if p_command = 'advance' then
    if target.status <> 'open' or target.stage <> 'pool' then
      raise exception 'This plan is not ready to advance';
    end if;

    with ranked as (
      select ps.pool_number, ps.spot_id,
        count(v.id) filter (where v.value) as yes_count
      from plan_spots ps
      left join votes v on v.plan_id = ps.plan_id
        and v.spot_id = ps.spot_id
        and v.phase = 'pool'
        and v.pool_number = ps.pool_number
      where ps.plan_id = p_plan_id
      group by ps.pool_number, ps.spot_id
    ), picked as (
      select distinct on (pool_number) pool_number, spot_id
      from ranked
      order by pool_number, yes_count desc, spot_id
    )
    select coalesce(array_agg(spot_id order by pool_number), '{}') into finalists from picked;

    if cardinality(finalists) <> target.pool_count then
      raise exception 'Every pool needs a candidate';
    end if;
    update plan_spots set advanced = spot_id = any(finalists) where plan_id = p_plan_id;
    update plans set stage = 'final' where id = p_plan_id;

  elsif p_command = 'decide' then
    if target.status <> 'open' or target.stage <> 'final' then
      raise exception 'This plan is not ready to decide';
    end if;

    with ranked as (
      select ps.spot_id, count(v.id) filter (where v.value) as yes_count
      from plan_spots ps
      left join votes v on v.plan_id = ps.plan_id
        and v.spot_id = ps.spot_id
        and v.phase = 'final'
        and v.pool_number = 0
      where ps.plan_id = p_plan_id and ps.advanced
      group by ps.spot_id
    )
    select spot_id into winner from ranked order by yes_count desc, spot_id limit 1;
    if winner is null then raise exception 'The final shortlist needs a vote'; end if;
    update plans set status = 'decided', stage = 'decided', winner_spot_id = winner where id = p_plan_id;

  elsif p_command = 'patch' then
    update plans set
      event_time = case when p_patch ? 'event_time' then nullif(p_patch->>'event_time', '')::timestamptz else event_time end,
      booking_owner = case when p_patch ? 'booking_owner' then nullif(left(p_patch->>'booking_owner', 80), '') else booking_owner end,
      booked = case when p_patch ? 'booked' then (p_patch->>'booked')::boolean else booked end
    where id = p_plan_id;
  else
    raise exception 'Unsupported plan command';
  end if;

  select * into target from plans where id = p_plan_id;
  return jsonb_build_object('plan', to_jsonb(target) - 'created_by_user_id', 'winner_spot_id', target.winner_spot_id, 'finalists', finalists);
end;
$$;

-- 021: a host command now needs a session AND the 256-bit host token. Its only
-- caller (POST /api/plans/[id]/command) already 401s without a user; dropping
-- the anon grant stops a leaked token from bypassing that route entirely.
revoke all on function execute_plan_command(uuid, text, text, jsonb) from public, anon;
grant execute on function execute_plan_command(uuid, text, text, jsonb) to authenticated;

-- ── 2. Participant RPCs get relational and state validation ───────────────
--
-- Migration 018 checked the token-hash shape and nothing else: none of the
-- three functions read plans at all. A caller could vote on a spot belonging
-- to a different plan, vote after the plan was decided, rate a losing venue,
-- or register under an empty name. The token hash is a client-supplied
-- identity claim, so it was the only thing standing in the way.

-- returns jsonb (migration 023). A re-run over a database that still has the
-- pre-023 `returns void` version can't `create or replace` a new return type
-- (42P13), so drop first.
drop function if exists cast_plan_vote(uuid, uuid, text, boolean, text, smallint, text);
create function cast_plan_vote(
  p_plan_id uuid, p_spot_id uuid, p_voter_name text, p_value boolean,
  p_phase text, p_pool_number smallint, p_participant_token_hash text
) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  target plans%rowtype;
  clean_name text := left(trim(p_voter_name), 40);
begin
  if p_participant_token_hash !~ '^[0-9a-f]{64}$' then
    raise exception 'Participant authorization required' using errcode = '42501';
  end if;
  if clean_name = '' then
    raise exception 'Enter a name before voting' using errcode = '22023';
  end if;
  if p_phase not in ('pool', 'final') then
    raise exception 'Unsupported voting phase' using errcode = '22023';
  end if;

  select * into target from plans where id = p_plan_id;
  if target.id is null or target.status <> 'open' then
    raise exception 'This plan is not open for voting' using errcode = '22023';
  end if;
  -- The stage gates the phase: pool votes close once the finalists are set.
  if p_phase <> target.stage then
    raise exception 'This round is no longer open' using errcode = '22023';
  end if;
  if p_phase = 'pool' and (p_pool_number < 1 or p_pool_number > target.pool_count) then
    raise exception 'That round does not exist' using errcode = '22023';
  end if;
  if p_phase = 'final' and p_pool_number <> 0 then
    raise exception 'That round does not exist' using errcode = '22023';
  end if;
  -- The spot must be a candidate on this plan, in this pool. In the final
  -- round it must additionally be one of the advanced finalists.
  if not exists (
    select 1 from plan_spots ps
    where ps.plan_id = p_plan_id and ps.spot_id = p_spot_id
      and (p_phase = 'final' or ps.pool_number = p_pool_number)
      and (p_phase = 'pool' or ps.advanced)
  ) then
    raise exception 'That place is not on this plan' using errcode = '22023';
  end if;

  -- 023: one row per (plan, participant, round), enforced by
  -- votes_participant_round_key. A concurrent call by the same participant
  -- serialises on that key and lands as DO UPDATE — never a second row that
  -- execute_plan_command would tally twice. Returns the resulting selection,
  -- byte-identical on a replayed call.
  if p_value then
    insert into votes (plan_id, spot_id, voter_name, value, phase, pool_number, participant_token_hash)
    values (p_plan_id, p_spot_id, clean_name, true, p_phase, p_pool_number, p_participant_token_hash)
    on conflict (plan_id, participant_token_hash, phase, pool_number)
      where participant_token_hash is not null
      do update set spot_id = excluded.spot_id, voter_name = excluded.voter_name, value = true;
  else
    delete from votes
      where plan_id = p_plan_id and participant_token_hash = p_participant_token_hash
        and phase = p_phase and pool_number = p_pool_number;
  end if;

  return jsonb_build_object(
    'plan_id',     p_plan_id,
    'phase',       p_phase,
    'pool_number', p_pool_number,
    'spot_id',     case when p_value then p_spot_id else null end
  );
end; $$;

create or replace function set_plan_rsvp(
  p_plan_id uuid, p_voter_name text, p_coming boolean, p_choice text, p_participant_token_hash text,
  p_transport text default null, p_seats_available smallint default null
) returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare
  existing rsvps%rowtype;
  target plans%rowtype;
  clean_name text := left(trim(p_voter_name), 40);
begin
  -- 040: the `p_choice is null` test is load-bearing. Without it,
  -- `NULL not in (...)` is NULL rather than TRUE, the `or` never fires, and a
  -- null choice reaches the insert to die on NOT NULL as a raw 23502.
  if p_participant_token_hash !~ '^[0-9a-f]{64}$'
     or p_choice is null or p_choice not in ('coming', 'maybe', 'no') then
    raise exception 'Participant authorization required' using errcode = '42501';
  end if;
  if clean_name = '' then
    raise exception 'Enter a name before replying' using errcode = '22023';
  end if;
  -- 035: carpool coordination fields, validated the same way every other
  -- optional field in this function's family is -- explicit allow-list /
  -- range check, not left to the column constraint alone.
  if p_transport is not null and p_transport not in ('driving', 'need_ride', 'own_way') then
    raise exception 'Unsupported transport choice' using errcode = '22023';
  end if;
  if p_seats_available is not null and (p_transport is distinct from 'driving' or p_seats_available not between 0 and 8) then
    raise exception 'Seats only apply when driving, 0 to 8' using errcode = '22023';
  end if;

  -- RSVPs stay open after the plan is decided: that is when most people
  -- answer. Only a plan that exists is required.
  select * into target from plans where id = p_plan_id;
  if target.id is null then
    raise exception 'That plan does not exist' using errcode = '22023';
  end if;

  -- 025: loop + retry-on-unique_violation. `for update` locks nothing when
  -- the row doesn't exist yet, so two concurrent first-time RSVPs for the
  -- same name can both reach the insert; the losing one now retries into the
  -- update branch instead of surfacing a raw 23505.
  loop
    select * into existing from rsvps where plan_id = p_plan_id and voter_name = clean_name for update;
    if existing.id is not null and existing.participant_token_hash is not null
       and existing.participant_token_hash <> p_participant_token_hash then
      raise exception 'That participant name is already in use' using errcode = '42501';
    end if;
    if existing.id is null then
      begin
        insert into rsvps (plan_id, voter_name, coming, choice, participant_token_hash, transport, seats_available)
        values (p_plan_id, clean_name, p_coming, p_choice, p_participant_token_hash, p_transport, p_seats_available);
        return;
      exception when unique_violation then
      end;
    else
      update rsvps set coming = p_coming, choice = p_choice, participant_token_hash = p_participant_token_hash,
        transport = p_transport, seats_available = p_seats_available
        where id = existing.id;
      return;
    end if;
  end loop;
end; $$;

create or replace function rate_plan(
  p_plan_id uuid, p_spot_id uuid, p_voter_name text, p_stars integer, p_again boolean, p_participant_token_hash text
) returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare
  existing ratings%rowtype;
  target plans%rowtype;
  clean_name text := left(trim(p_voter_name), 40);
begin
  if p_participant_token_hash !~ '^[0-9a-f]{64}$' or p_stars not between 1 and 5 then
    raise exception 'Participant authorization required' using errcode = '42501';
  end if;
  if clean_name = '' then
    raise exception 'Enter a name before rating' using errcode = '22023';
  end if;

  -- You can only rate the place the group actually went to, and only once
  -- the plan has settled on it.
  select * into target from plans where id = p_plan_id;
  if target.id is null or target.status <> 'decided' then
    raise exception 'This plan has not been decided yet' using errcode = '22023';
  end if;
  if target.winner_spot_id is null or target.winner_spot_id <> p_spot_id then
    raise exception 'You can only rate the place the group chose' using errcode = '22023';
  end if;

  -- 025: same loop + retry-on-unique_violation as set_plan_rsvp.
  loop
    select * into existing from ratings where plan_id = p_plan_id and voter_name = clean_name for update;
    if existing.id is not null and existing.participant_token_hash is not null
       and existing.participant_token_hash <> p_participant_token_hash then
      raise exception 'That participant name is already in use' using errcode = '42501';
    end if;
    if existing.id is null then
      begin
        insert into ratings (plan_id, spot_id, voter_name, stars, again, participant_token_hash)
        values (p_plan_id, p_spot_id, clean_name, p_stars, p_again, p_participant_token_hash);
        return;
      exception when unique_violation then
      end;
    else
      update ratings set spot_id = p_spot_id, stars = p_stars, again = p_again,
        participant_token_hash = p_participant_token_hash where id = existing.id;
      return;
    end if;
  end loop;
end; $$;

revoke all on function cast_plan_vote(uuid, uuid, text, boolean, text, smallint, text) from public;
revoke all on function set_plan_rsvp(uuid, text, boolean, text, text, text, smallint) from public;
revoke all on function rate_plan(uuid, uuid, text, integer, boolean, text) from public;
-- These three are granted to `authenticated` ONLY. They previously read
-- `to anon, authenticated` here and were revoked from anon 180-odd lines
-- below (migration 020's section), which meant the file that is supposed to
-- MIRROR live spent most of its length claiming anon could execute the write
-- RPCs. Live was always correct; the file was not, and a reader checking
-- "can anon write?" by grepping would have got the wrong answer.
grant execute on function cast_plan_vote(uuid, uuid, text, boolean, text, smallint, text) to authenticated;
grant execute on function set_plan_rsvp(uuid, text, boolean, text, text, text, smallint) to authenticated;
grant execute on function rate_plan(uuid, uuid, text, integer, boolean, text) to authenticated;

-- ── 3. Date of birth becomes server-owned and write-once ──────────────────
--
-- DOB lived in auth user_metadata, which any signed-in browser can rewrite
-- with supabase.auth.updateUser({ data }). The 13/18/21 gates read from it,
-- so the entire age policy was self-certified by the client. Guarding the
-- server action would not have helped: that is not the writable path.

create table if not exists member_ages (
  user_id       uuid primary key references auth.users (id) on delete cascade,
  date_of_birth date not null,
  created_at    timestamptz not null default now()
);

alter table member_ages enable row level security;

-- Readable by its owner so the app can check its own eligibility. No insert
-- or update policy at all: the only write path is set_birth_date below.
drop policy if exists "read own age" on member_ages;
create policy "read own age" on member_ages for select to authenticated
  using (user_id = (select auth.uid()));

-- Carry over anyone who already completed onboarding, so this migration does
-- not send existing accounts back through the age form.
insert into member_ages (user_id, date_of_birth)
  select id, (raw_user_meta_data->>'date_of_birth')::date
  from auth.users
  where raw_user_meta_data->>'date_of_birth' ~ '^\d{4}-\d{2}-\d{2}$'
  on conflict (user_id) do nothing;

create or replace function set_birth_date(p_date_of_birth date)
returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare
  uid uuid := auth.uid();
  years integer;
begin
  -- 024: is_permanent_user() too, like current_member_age. An anon→permanent
  -- upgrade keeps the uid, so an anonymous session writing this write-once row
  -- would inherit a fabricated age past the 18/21 gates.
  if uid is null or not is_permanent_user() then
    raise exception 'Sign in first' using errcode = '42501';
  end if;
  -- Write-once. A second call is an age-escalation attempt, not an edit.
  if exists (select 1 from member_ages where user_id = uid) then
    raise exception 'Your date of birth is already on file' using errcode = '42501';
  end if;
  if p_date_of_birth is null or p_date_of_birth > current_date then
    raise exception 'Enter a real date of birth' using errcode = '22023';
  end if;
  years := extract(year from age(current_date, p_date_of_birth));
  if years < 13 then
    raise exception 'Deal three is for people 13 and older' using errcode = '22023';
  end if;
  if years > 120 then
    raise exception 'Enter a real date of birth' using errcode = '22023';
  end if;
  insert into member_ages (user_id, date_of_birth) values (uid, p_date_of_birth);
end; $$;

revoke all on function set_birth_date(date) from public;
grant execute on function set_birth_date(date) to authenticated;

-- Production boundary introduced by migration 020. Kept here as the
-- canonical end state for new scratch databases.
-- Production security boundary. Apply after migration 019.
-- Existing share URLs remain valid: the UUID in /plan/:id is the capability,
-- but a browser must redeem it into an authenticated guest membership before
-- tables or Realtime will expose the plan.

create extension if not exists pgcrypto with schema extensions;

-- ── Plan capabilities ─────────────────────────────────────────────

create table if not exists plan_access (
  plan_id uuid not null references plans(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (plan_id, user_id)
);
create index if not exists plan_access_user_idx on plan_access(user_id, plan_id);
alter table plan_access enable row level security;

drop policy if exists "read own plan access" on plan_access;
create policy "read own plan access" on plan_access for select to authenticated
  using (user_id = (select auth.uid()));

insert into plan_access(plan_id, user_id)
select id, created_by_user_id from plans where created_by_user_id is not null
on conflict do nothing;

create or replace function claim_plan_access(p_plan_id uuid)
returns boolean language plpgsql security definer
set search_path = public, pg_temp as $$
declare uid uuid := auth.uid();
begin
  if uid is null then
    raise exception 'Authentication required' using errcode = '42501';
  end if;
  if not exists (select 1 from plans where id = p_plan_id) then return false; end if;
  insert into plan_access(plan_id, user_id) values (p_plan_id, uid)
  on conflict do nothing;
  return true;
end; $$;
-- 021: `from public` alone left Supabase's named anon grant in place. Share-
-- link redemption requires a session (anonymous sign-ins included, they carry
-- role `authenticated`); a keyless caller is now refused by the grant itself.
revoke all on function claim_plan_access(uuid) from public, anon;
grant execute on function claim_plan_access(uuid) to authenticated;

drop policy if exists "read plans" on plans;
drop policy if exists "read plan_spots" on plan_spots;
drop policy if exists "read votes" on votes;
drop policy if exists "read rsvps" on rsvps;
drop policy if exists "read ratings" on ratings;

create policy "read accessible plans" on plans for select to authenticated using (
  created_by_user_id = (select auth.uid()) or exists (
    select 1 from plan_access a where a.plan_id = plans.id and a.user_id = (select auth.uid())
  )
);
create policy "read accessible plan spots" on plan_spots for select to authenticated using (
  exists (select 1 from plan_access a where a.plan_id = plan_spots.plan_id and a.user_id = (select auth.uid()))
);
create policy "read accessible votes" on votes for select to authenticated using (
  exists (select 1 from plan_access a where a.plan_id = votes.plan_id and a.user_id = (select auth.uid()))
);
create policy "read accessible rsvps" on rsvps for select to authenticated using (
  exists (select 1 from plan_access a where a.plan_id = rsvps.plan_id and a.user_id = (select auth.uid()))
);
create policy "read accessible ratings" on ratings for select to authenticated using (
  exists (select 1 from plan_access a where a.plan_id = ratings.plan_id and a.user_id = (select auth.uid()))
);

drop policy if exists "read spots" on spots;
create policy "read permitted spots" on spots for select to authenticated using (
  source = 'curated'
  or visibility = 'community'
  or created_by_user_id = (select auth.uid())
  or exists (
    select 1 from plan_spots ps
    join plan_access a on a.plan_id = ps.plan_id
    where ps.spot_id = spots.id and a.user_id = (select auth.uid())
  )
);

-- 041: a signed-out visitor may read the CURATED catalogue, and nothing else.
-- Without this, every policy on `spots` was `to authenticated`, so the front
-- door's venue wall returned zero rows and no error to every prospect --
-- silently, which is why it read as "no spots passed" rather than "no read
-- permission". Scoped to source='curated' on purpose: those rows are
-- editorial venue data with no owner and no personal fields. `custom` spots
-- stay governed solely by the authenticated policy above.
create policy "read curated spots anonymously" on spots
  for select to anon using (source = 'curated');

-- Every participant write must follow a claimed plan membership. This trigger
-- also covers direct future functions, so a forgotten RPC check cannot reopen
-- the boundary.
create or replace function enforce_plan_membership()
returns trigger language plpgsql set search_path = public, pg_temp as $$
begin
  if auth.uid() is null or not exists (
    select 1 from plan_access a where a.plan_id = new.plan_id and a.user_id = auth.uid()
  ) then
    raise exception 'Plan access required' using errcode = '42501';
  end if;
  return new;
end; $$;

drop trigger if exists votes_require_plan_access on votes;
create trigger votes_require_plan_access before insert or update on votes
for each row execute function enforce_plan_membership();
drop trigger if exists rsvps_require_plan_access on rsvps;
create trigger rsvps_require_plan_access before insert or update on rsvps
for each row execute function enforce_plan_membership();
drop trigger if exists ratings_require_plan_access on ratings;
create trigger ratings_require_plan_access before insert or update on ratings
for each row execute function enforce_plan_membership();

revoke execute on function cast_plan_vote(uuid, uuid, text, boolean, text, smallint, text) from anon;
revoke execute on function set_plan_rsvp(uuid, text, boolean, text, text, text, smallint) from anon;
revoke execute on function rate_plan(uuid, uuid, text, integer, boolean, text) from anon;
grant execute on function cast_plan_vote(uuid, uuid, text, boolean, text, smallint, text) to authenticated;
grant execute on function set_plan_rsvp(uuid, text, boolean, text, text, text, smallint) to authenticated;
grant execute on function rate_plan(uuid, uuid, text, integer, boolean, text) to authenticated;

-- ── Transactional, server-authoritative plan creation ─────────────

create or replace function clean_app_text(value text, maximum integer)
returns text language sql immutable set search_path = pg_catalog as $$
  select left(trim(regexp_replace(translate(coalesce(value, ''),
    chr(8206)||chr(8207)||chr(8234)||chr(8235)||chr(8236)||chr(8237)||chr(8238)||chr(8294)||chr(8295)||chr(8296)||chr(8297),
    ''), '[[:cntrl:]]', '', 'g')), maximum)
$$;

create or replace function sanitize_participant_text()
returns trigger language plpgsql set search_path = public, pg_temp as $$
begin
  new.voter_name := clean_app_text(new.voter_name, 40);
  if new.voter_name = '' then raise exception 'A participant name is required' using errcode='22023'; end if;
  return new;
end; $$;
drop trigger if exists votes_sanitize_text on votes;
create trigger votes_sanitize_text before insert or update on votes
for each row execute function sanitize_participant_text();
drop trigger if exists rsvps_sanitize_text on rsvps;
create trigger rsvps_sanitize_text before insert or update on rsvps
for each row execute function sanitize_participant_text();
drop trigger if exists ratings_sanitize_text on ratings;
create trigger ratings_sanitize_text before insert or update on ratings
for each row execute function sanitize_participant_text();

create or replace function create_secure_plan(p_plan jsonb, p_spot_ids uuid[])
returns jsonb language plpgsql security definer
set search_path = public, extensions, pg_temp set timezone = 'Asia/Dubai' as $$
declare
  uid uuid := auth.uid();
  title_value text := clean_app_text(p_plan->>'title', 60);
  category_value text := clean_app_text(p_plan->>'category', 40);
  deadline_value timestamptz;
  age_value integer;
  required_age integer;
  plan_id_value uuid;
  host_token_value text;
  budget_value integer;
  radius_value integer;
  latitude_value double precision;
  longitude_value double precision;
  vibe_values text[] := '{}';
  avoid_values text[] := '{}';
begin
  if uid is null or coalesce(auth.jwt()->>'is_anonymous', 'false') = 'true' then
    raise exception 'A permanent account is required' using errcode = '42501';
  end if;
  if p_plan is null or jsonb_typeof(p_plan) <> 'object'
     or (p_plan - array['title','category','area','deadline','budgetPerPerson','originLabel','originLatitude','originLongitude','radiusKm','smartBrief','vibePreferences','avoidPreferences']) <> '{}'::jsonb then
    raise exception 'Unsupported plan fields' using errcode = '22023';
  end if;
  if title_value = '' or clean_display_name(title_value) = '' or category_value = '' then
    raise exception 'A title and category are required' using errcode = '22023';
  end if;
  if cardinality(p_spot_ids) <> 9 or (select count(distinct item) from unnest(p_spot_ids) item) <> 9 then
    raise exception 'Nine unique places are required' using errcode = '22023';
  end if;

  select extract(year from age(current_date, date_of_birth))::integer into age_value
  from member_ages where user_id = uid;
  if age_value is null then raise exception 'Complete age details first' using errcode = '42501'; end if;
  required_age := category_min_age(category_value);
  if age_value < required_age then raise exception 'Category is not age appropriate' using errcode = '42501'; end if;

  -- 033: no clause requiring s.category = category_value -- no curated
  -- category has 9 spots on its own (dinner, the largest, has 5), so
  -- /api/spots/deal deals from the whole category family by design
  -- (categoryFamily() in lib/spots/match.ts) and a plan's 9 spots routinely
  -- span several categories. The strict match blocked every plan creation.
  if (select count(*) from spots s where s.id = any(p_spot_ids)
      and (s.source = 'curated' or s.created_by_user_id = uid)
      and age_value >= spot_required_age(s.category, s.minimum_age)) <> 9 then
    raise exception 'One or more places are unavailable' using errcode = '42501';
  end if;

  begin deadline_value := (p_plan->>'deadline')::timestamptz;
  exception when others then raise exception 'Invalid deadline' using errcode = '22023'; end;
  if deadline_value is null or deadline_value <= now() or deadline_value > now() + interval '1 year' then
    raise exception 'Deadline must be in the future' using errcode = '22023';
  end if;

  if jsonb_typeof(p_plan->'budgetPerPerson') = 'number' then budget_value := (p_plan->>'budgetPerPerson')::integer; end if;
  if budget_value is not null and budget_value not between 0 and 10000 then raise exception 'Invalid budget' using errcode = '22023'; end if;
  if jsonb_typeof(p_plan->'radiusKm') = 'number' then radius_value := (p_plan->>'radiusKm')::integer; end if;
  if radius_value is not null and radius_value not between 1 and 500 then raise exception 'Invalid radius' using errcode = '22023'; end if;
  if jsonb_typeof(p_plan->'originLatitude') = 'number' then latitude_value := (p_plan->>'originLatitude')::double precision; end if;
  if jsonb_typeof(p_plan->'originLongitude') = 'number' then longitude_value := (p_plan->>'originLongitude')::double precision; end if;
  if latitude_value is not null and latitude_value not between -90 and 90 then raise exception 'Invalid latitude' using errcode = '22023'; end if;
  if longitude_value is not null and longitude_value not between -180 and 180 then raise exception 'Invalid longitude' using errcode = '22023'; end if;
  if (latitude_value is null) <> (longitude_value is null) then raise exception 'Coordinates must be provided together' using errcode = '22023'; end if;

  if jsonb_typeof(p_plan->'vibePreferences') = 'array' then
    select coalesce(array_agg(clean_app_text(value, 30) order by ord), '{}') into vibe_values
    from jsonb_array_elements_text(p_plan->'vibePreferences') with ordinality item(value, ord) where ord <= 6;
  end if;
  if jsonb_typeof(p_plan->'avoidPreferences') = 'array' then
    select coalesce(array_agg(clean_app_text(value, 30) order by ord), '{}') into avoid_values
    from jsonb_array_elements_text(p_plan->'avoidPreferences') with ordinality item(value, ord) where ord <= 5;
  end if;

  insert into plans(title, category, area, deadline, status, stage, pool_count,
    budget_per_person, origin_label, origin_latitude, origin_longitude, radius_km,
    smart_brief, vibe_preferences, avoid_preferences, intelligence_model, created_by_user_id)
  values(title_value, category_value, nullif(clean_app_text(p_plan->>'area',80),''), deadline_value,
    'open','pool',3,budget_value,nullif(clean_app_text(p_plan->>'originLabel',80),''),
    latitude_value,longitude_value,radius_value,nullif(clean_app_text(p_plan->>'smartBrief',600),''),
    vibe_values,avoid_values,null,uid)
  returning id into plan_id_value;

  host_token_value := encode(gen_random_bytes(32), 'hex');
  insert into plan_host_tokens(plan_id, token_hash)
  values(plan_id_value, encode(digest(host_token_value, 'sha256'), 'hex'));
  insert into plan_spots(plan_id, spot_id, pool_number, advanced)
  select plan_id_value, spot_id, ((ord - 1) % 3 + 1)::smallint, false
  from unnest(p_spot_ids) with ordinality selected(spot_id, ord);
  insert into plan_access(plan_id, user_id) values(plan_id_value, uid);

  return jsonb_build_object('id', plan_id_value, 'hostToken', host_token_value);
end; $$;
-- 021: signed-in, non-anonymous sessions only (the body re-checks). The app
-- calls this with the publishable key plus a user session, so `authenticated`
-- is the role it actually needs -- do not narrow this further.
revoke all on function create_secure_plan(jsonb, uuid[]) from public, anon;
grant execute on function create_secure_plan(jsonb, uuid[]) to authenticated;

-- 034: a direct-decide plan (one known spot, no vote) -- a parallel
-- function to create_secure_plan, not a branch inside it. See migration
-- 034's header for why the invariants don't share a body cleanly.
create or replace function create_direct_plan(p_plan jsonb, p_spot_id uuid)
returns jsonb language plpgsql security definer
set search_path = public, extensions, pg_temp set timezone = 'Asia/Dubai' as $$
declare
  uid uuid := auth.uid();
  title_value text := clean_app_text(p_plan->>'title', 60);
  category_value text;
  deadline_value timestamptz;
  age_value integer;
  spot_min_age integer;
  spot_category_required_age integer;
  plan_id_value uuid;
  host_token_value text;
  budget_value integer;
  radius_value integer;
  latitude_value double precision;
  longitude_value double precision;
  vibe_values text[] := '{}';
  avoid_values text[] := '{}';
begin
  if uid is null or coalesce(auth.jwt()->>'is_anonymous', 'false') = 'true' then
    raise exception 'A permanent account is required' using errcode = '42501';
  end if;
  if p_plan is null or jsonb_typeof(p_plan) <> 'object'
     or (p_plan - array['title','area','deadline','budgetPerPerson','originLabel','originLatitude','originLongitude','radiusKm','smartBrief','vibePreferences','avoidPreferences']) <> '{}'::jsonb then
    raise exception 'Unsupported plan fields' using errcode = '22023';
  end if;
  if title_value = '' or clean_display_name(title_value) = '' or p_spot_id is null then
    raise exception 'A title and a place are required' using errcode = '22023';
  end if;

  select extract(year from age(current_date, date_of_birth))::integer into age_value
  from member_ages where user_id = uid;
  if age_value is null then raise exception 'Complete age details first' using errcode = '42501'; end if;

  select s.category, s.minimum_age, category_min_age(s.category)
  into category_value, spot_min_age, spot_category_required_age
  from spots s
  where s.id = p_spot_id and (s.source = 'curated' or s.created_by_user_id = uid);
  if category_value is null then
    raise exception 'That place is unavailable' using errcode = '42501';
  end if;
  if age_value < greatest(spot_min_age, spot_category_required_age) then
    raise exception 'That place is not age appropriate' using errcode = '42501';
  end if;

  begin deadline_value := nullif(p_plan->>'deadline', '')::timestamptz;
  exception when others then deadline_value := null; end;

  if jsonb_typeof(p_plan->'budgetPerPerson') = 'number' then budget_value := (p_plan->>'budgetPerPerson')::integer; end if;
  if budget_value is not null and budget_value not between 0 and 10000 then raise exception 'Invalid budget' using errcode = '22023'; end if;
  if jsonb_typeof(p_plan->'radiusKm') = 'number' then radius_value := (p_plan->>'radiusKm')::integer; end if;
  if radius_value is not null and radius_value not between 1 and 500 then raise exception 'Invalid radius' using errcode = '22023'; end if;
  if jsonb_typeof(p_plan->'originLatitude') = 'number' then latitude_value := (p_plan->>'originLatitude')::double precision; end if;
  if jsonb_typeof(p_plan->'originLongitude') = 'number' then longitude_value := (p_plan->>'originLongitude')::double precision; end if;
  if latitude_value is not null and latitude_value not between -90 and 90 then raise exception 'Invalid latitude' using errcode = '22023'; end if;
  if longitude_value is not null and longitude_value not between -180 and 180 then raise exception 'Invalid longitude' using errcode = '22023'; end if;
  if (latitude_value is null) <> (longitude_value is null) then raise exception 'Coordinates must be provided together' using errcode = '22023'; end if;

  if jsonb_typeof(p_plan->'vibePreferences') = 'array' then
    select coalesce(array_agg(clean_app_text(value, 30) order by ord), '{}') into vibe_values
    from jsonb_array_elements_text(p_plan->'vibePreferences') with ordinality item(value, ord) where ord <= 6;
  end if;
  if jsonb_typeof(p_plan->'avoidPreferences') = 'array' then
    select coalesce(array_agg(clean_app_text(value, 30) order by ord), '{}') into avoid_values
    from jsonb_array_elements_text(p_plan->'avoidPreferences') with ordinality item(value, ord) where ord <= 5;
  end if;

  insert into plans(title, category, area, deadline, status, stage, pool_count,
    budget_per_person, origin_label, origin_latitude, origin_longitude, radius_km,
    smart_brief, vibe_preferences, avoid_preferences, intelligence_model, created_by_user_id,
    winner_spot_id)
  values(title_value, category_value, nullif(clean_app_text(p_plan->>'area',80),''), deadline_value,
    'decided','decided',1,budget_value,nullif(clean_app_text(p_plan->>'originLabel',80),''),
    latitude_value,longitude_value,radius_value,nullif(clean_app_text(p_plan->>'smartBrief',600),''),
    vibe_values,avoid_values,null,uid,
    p_spot_id)
  returning id into plan_id_value;

  host_token_value := encode(gen_random_bytes(32), 'hex');
  insert into plan_host_tokens(plan_id, token_hash)
  values(plan_id_value, encode(digest(host_token_value, 'sha256'), 'hex'));
  insert into plan_spots(plan_id, spot_id, pool_number, advanced)
  values(plan_id_value, p_spot_id, 1, true);
  insert into plan_access(plan_id, user_id) values(plan_id_value, uid);

  return jsonb_build_object('id', plan_id_value, 'hostToken', host_token_value);
end; $$;
revoke all on function create_direct_plan(jsonb, uuid) from public, anon;
grant execute on function create_direct_plan(jsonb, uuid) to authenticated;

drop policy if exists "create own plans" on plans;
drop policy if exists "update own plans" on plans;
drop policy if exists "attach own plan_spots" on plan_spots;
drop policy if exists "attach host token" on plan_host_tokens;
revoke insert, update, delete on plans, plan_spots, plan_host_tokens from anon, authenticated;
revoke insert, update, delete on votes, rsvps, ratings from anon, authenticated;

-- ── Permanent-account and social privacy boundaries ───────────────

create or replace function is_permanent_user()
returns boolean language sql stable set search_path = pg_catalog as $$
  select auth.uid() is not null and coalesce(auth.jwt()->>'is_anonymous','false') <> 'true'
$$;

drop policy if exists "read own age" on member_ages;
create or replace function current_member_age()
returns integer language sql stable security definer set search_path = public, pg_temp as $$
  select extract(year from age(current_date, date_of_birth))::integer
  from member_ages where user_id = auth.uid() and is_permanent_user()
$$;
revoke all on function current_member_age() from public;
grant execute on function current_member_age() to authenticated;

-- Anonymous guests cannot turn a throwaway identity into a durable profile.
create or replace function ensure_authenticated_profile(
  p_display_name text, p_emoji text default '?', p_color text default '#34363b'
) returns uuid language plpgsql security definer set search_path = public, pg_temp as $$
declare uid uuid := auth.uid(); profile_id uuid;
begin
  if uid is null or not is_permanent_user() then raise exception 'Permanent account required' using errcode='42501'; end if;
  select id into profile_id from people where auth_user_id = uid;
  if profile_id is not null then return profile_id; end if;
  insert into people(id, display_name, emoji, color, auth_user_id)
  values(uid, coalesce(nullif(clean_app_text(p_display_name,40),''),'Friend'), '?', '#34363b', uid)
  on conflict(auth_user_id) do update set auth_user_id=excluded.auth_user_id returning id into profile_id;
  return profile_id;
end; $$;
revoke all on function ensure_authenticated_profile(text,text,text) from public;
grant execute on function ensure_authenticated_profile(text,text,text) to authenticated;

drop policy if exists "read people" on people;
drop policy if exists "read friendships" on friendships;
drop policy if exists "read visits" on visits;
drop policy if exists "read companions" on visit_companions;
create policy "read permitted people" on people for select to authenticated using (
  is_permanent_user() and (auth_user_id = (select auth.uid()) or exists (
    select 1 from friendships f where f.person_id = (select auth.uid()) and f.friend_id = people.id
  ))
);
create policy "read own friendships" on friendships for select to authenticated using (
  is_permanent_user() and person_id = (select auth.uid())
);
create policy "read permitted visits" on visits for select to authenticated using (
  is_permanent_user() and (person_id = (select auth.uid()) or exists (
    select 1 from friendships f where f.person_id = (select auth.uid()) and f.friend_id = visits.person_id
  ))
);
create policy "read permitted companions" on visit_companions for select to authenticated using (
  is_permanent_user() and exists (select 1 from visits v where v.id = visit_companions.visit_id)
);

drop policy if exists "create own profile" on people;
drop policy if exists "update own profile" on people;
create policy "create own permanent profile" on people for insert to authenticated
  with check (is_permanent_user() and id = (select auth.uid()) and auth_user_id = (select auth.uid()));
create policy "update own permanent profile" on people for update to authenticated
  using (is_permanent_user() and auth_user_id = (select auth.uid()))
  with check (is_permanent_user() and auth_user_id = (select auth.uid()));

drop policy if exists "create custom spots" on spots;
drop policy if exists "update own custom spots" on spots;
drop policy if exists "delete own custom spots" on spots;
create policy "create own custom spots" on spots for insert to authenticated
  with check (is_permanent_user() and source='custom' and created_by_user_id=(select auth.uid()));
create policy "update own custom spots" on spots for update to authenticated
  using (is_permanent_user() and source='custom' and created_by_user_id=(select auth.uid()))
  with check (is_permanent_user() and source='custom' and created_by_user_id=(select auth.uid()));
create policy "delete own custom spots" on spots for delete to authenticated
  using (is_permanent_user() and source='custom' and created_by_user_id=(select auth.uid()));

-- Enforce image restrictions at Storage even before the production uploader
-- is connected.
update storage.buckets set file_size_limit = 8388608,
  allowed_mime_types = array['image/jpeg','image/png','image/webp']
where id = 'visit-photos';

-- ── Durable quotas and minimized security events ──────────────────

create table if not exists app_control_secrets (
  name text primary key,
  secret_hash text not null,
  created_at timestamptz not null default now()
);
alter table app_control_secrets enable row level security;
-- 066: no table privileges for client roles either (zero policies already hide it).
revoke all on app_control_secrets from anon, authenticated;

create table if not exists app_rate_limits (
  scope text not null,
  subject text not null,
  window_start timestamptz not null,
  request_count integer not null default 0 check(request_count >= 0),
  primary key(scope, subject, window_start)
);
alter table app_rate_limits enable row level security;

create table if not exists security_events (
  id bigint generated always as identity primary key,
  event_type text not null,
  outcome text not null,
  actor_user_id uuid references auth.users(id) on delete set null,
  subject_hash text,
  request_id text,
  metadata jsonb not null default '{}',
  created_at timestamptz not null default now()
);
create index if not exists security_events_created_idx on security_events(created_at desc);
alter table security_events enable row level security;

-- 066: a stored hash starting '$2' is bcrypt (crypt()); anything else is the
-- lowercase hex sha256 of the secret, microseconds instead of ~3ms per call.
-- Any other format never matches, and an empty, null or over-256-character
-- secret never verifies (sha256('') must not make '' valid). The secret is
-- 32+ random bytes, so bcrypt's slowness bought nothing (see migration-066).
create or replace function valid_control_secret(p_secret text)
returns boolean language sql stable security definer set search_path = public, extensions, pg_temp as $$
  select coalesce(p_secret, '') <> '' and length(p_secret) <= 256
    and exists(select 1 from app_control_secrets
      where name = 'server-control' and case
        when secret_hash like '$2%' then secret_hash = crypt(p_secret, secret_hash)
        else secret_hash = encode(digest(p_secret, 'sha256'), 'hex')
      end)
$$;
-- 021: `from public` alone is a no-op against Supabase's named grants to
-- anon/authenticated. This function returns a boolean instead of raising, so
-- an anon grant is an unauthenticated oracle for the server-control secret.
-- Only the owner (and the SECURITY DEFINER functions below, which run as the
-- owner) may execute it. No client role can.
revoke all on function valid_control_secret(text) from public, anon, authenticated;

create or replace function consume_app_quota(p_secret text, p_scope text)
returns boolean language plpgsql security definer set search_path = public, extensions, pg_temp as $$
declare uid uuid := auth.uid(); minute_start timestamptz := date_trunc('minute',now()); day_start timestamptz := date_trunc('day',now()); current_count integer; minute_limit integer; day_limit integer;
begin
  if not valid_control_secret(p_secret) or uid is null
     or p_scope not in ('smart-search','plan-create','place-import','spot-deal','plan-command','place-photo') then
    raise exception 'Server authorization required' using errcode='42501';
  end if;
  -- 022: 'spot-deal' gets its own bucket. Dealing happens before a plan
  -- exists and is re-rolled repeatedly, so sharing plan-create's bucket
  -- would lock a user out of creating the plan they were dealing for.
  -- 030: 'plan-command' gets its own bucket too -- was the only app/api/**
  -- route with zero rate limiting.
  minute_limit := case p_scope
    when 'smart-search' then 10 when 'plan-create' then 12 when 'spot-deal' then 30
    when 'plan-command' then 20 when 'place-photo' then 20 else 20 end;
  day_limit := case p_scope
    when 'smart-search' then 30 when 'plan-create' then 50 when 'spot-deal' then 300
    when 'plan-command' then 100 when 'place-photo' then 60 else 200 end;
  insert into app_rate_limits values(p_scope||'-minute',uid::text,minute_start,1)
    on conflict(scope,subject,window_start) do update set request_count=app_rate_limits.request_count+1
    returning request_count into current_count;
  if current_count > minute_limit then return false; end if;
  insert into app_rate_limits values(p_scope||'-day',uid::text,day_start,1)
    on conflict(scope,subject,window_start) do update set request_count=app_rate_limits.request_count+1
    returning request_count into current_count;
  if current_count > day_limit then return false; end if;
  if p_scope = 'smart-search' then
    insert into app_rate_limits values('smart-search-global','global',day_start,1)
      on conflict(scope,subject,window_start) do update set request_count=app_rate_limits.request_count+1
      returning request_count into current_count;
    return current_count <= 300;
  end if;
  -- 063: every place-photo call is billable; guests can mint identities, so
  -- a global daily ceiling bounds the bill, not just the per-user cap.
  if p_scope = 'place-photo' then
    insert into app_rate_limits values('place-photo-global','global',day_start,1)
      on conflict(scope,subject,window_start) do update set request_count=app_rate_limits.request_count+1
      returning request_count into current_count;
    return current_count <= 300;
  end if;
  return true;
end; $$;
-- 021: signed-in sessions only. Quota is keyed on uid::text and the body
-- raises when auth.uid() is null, so anon could never spend quota anyway.
revoke all on function consume_app_quota(text,text) from public, anon, authenticated;
grant execute on function consume_app_quota(text,text) to authenticated;

create or replace function record_security_event(p_secret text, p_event_type text, p_outcome text,
  p_subject_hash text default null, p_request_id text default null, p_metadata jsonb default '{}')
returns void language plpgsql security definer set search_path = public, extensions, pg_temp as $$
begin
  if not valid_control_secret(p_secret) then raise exception 'Server authorization required' using errcode='42501'; end if;
  if p_event_type not in ('otp_request','otp_verify','captcha','authorization','rate_limit','plan_command','ai_quota')
     or p_outcome not in ('success','failure','blocked') then raise exception 'Unsupported event' using errcode='22023'; end if;
  if pg_column_size(coalesce(p_metadata,'{}')) > 2048 then raise exception 'Metadata too large' using errcode='22023'; end if;
  insert into security_events(event_type,outcome,actor_user_id,subject_hash,request_id,metadata)
  values(p_event_type,p_outcome,auth.uid(),left(p_subject_hash,128),left(p_request_id,128),coalesce(p_metadata,'{}'));
end; $$;
-- 021: `anon` is DELIBERATE here. The OTP request/verify server actions log
-- otp_request / otp_verify before any session exists, so their role really is
-- anon. Safe to leave open: returns void and raises 42501 without the control
-- secret, so it tells an uninformed caller nothing.
revoke all on function record_security_event(text,text,text,text,text,jsonb) from public;
grant execute on function record_security_event(text,text,text,text,text,jsonb) to anon, authenticated;

-- 026: neither OTP step has a session yet (pre-auth), so neither can use
-- consume_app_quota (requires auth.uid()). Same anon-callable,
-- control-secret-gated shape as record_security_event above; subject is a
-- HMAC'd email computed in lib/security/controls.ts, never a raw address.
-- otp-verify exists because GoTrue's own rate limit on token verification is
-- per-IP (360/hr, bursts to 30), not per-code-attempt — trivially bypassed by
-- spreading guesses across a few IPs. Keying this on the target email instead
-- closes that: the cap holds no matter how many IPs a guesser uses.
create or replace function consume_otp_limit(p_secret text, p_scope text, p_subject text)
returns boolean language plpgsql security definer set search_path = public, extensions, pg_temp as $$
declare
  minute_start timestamptz := date_trunc('minute', now());
  day_start timestamptz := date_trunc('day', now());
  current_count integer;
  minute_limit integer;
  day_limit integer;
  subject_key text := left(p_subject, 128);
begin
  if not valid_control_secret(p_secret) or p_scope not in ('otp-request', 'otp-verify')
     or subject_key is null or subject_key = '' then
    raise exception 'Server authorization required' using errcode = '42501';
  end if;
  minute_limit := case p_scope when 'otp-request' then 3 else 8 end;
  day_limit := case p_scope when 'otp-request' then 10 else 20 end;
  insert into app_rate_limits values(p_scope||'-minute', subject_key, minute_start, 1)
    on conflict(scope,subject,window_start) do update set request_count = app_rate_limits.request_count+1
    returning request_count into current_count;
  if current_count > minute_limit then return false; end if;
  insert into app_rate_limits values(p_scope||'-day', subject_key, day_start, 1)
    on conflict(scope,subject,window_start) do update set request_count = app_rate_limits.request_count+1
    returning request_count into current_count;
  if current_count > day_limit then return false; end if;
  return true;
end; $$;
revoke all on function consume_otp_limit(text,text,text) from public, authenticated;
grant execute on function consume_otp_limit(text,text,text) to anon, authenticated;

-- Private Presence channel: topic is plan:<uuid>:presence.
drop policy if exists "plan members receive presence" on realtime.messages;
drop policy if exists "plan members send presence" on realtime.messages;
create policy "plan members receive presence" on realtime.messages for select to authenticated using (
  realtime.messages.extension = 'presence'
  and (select realtime.topic()) ~ '^plan:[0-9a-f-]{36}:presence$'
  and exists(select 1 from plan_access a where a.user_id=(select auth.uid())
    and a.plan_id=split_part((select realtime.topic()),':',2)::uuid)
);
create policy "plan members send presence" on realtime.messages for insert to authenticated with check (
  realtime.messages.extension = 'presence'
  and (select realtime.topic()) ~ '^plan:[0-9a-f-]{36}:presence$'
  and exists(select 1 from plan_access a where a.user_id=(select auth.uid())
    and a.plan_id=split_part((select realtime.topic()),':',2)::uuid)
);

-- Keep only recent operational data. Scheduled daily by migration 031
-- (cron.schedule against pg_cron) -- not repeated here, a fresh scratch
-- project from this file won't have the job registered until that migration
-- also runs against it.
create or replace function purge_security_operational_data()
returns void language sql security definer set search_path = public, pg_temp as $$
  delete from security_events where created_at < now() - interval '90 days';
  delete from app_rate_limits where window_start < now() - interval '2 days';
$$;
revoke all on function purge_security_operational_data() from public, anon, authenticated;

-- 024 (SEC.4): the `revoke ... from public` lines above these functions miss
-- Supabase's named `anon` grant (same root cause as 021). Restate the intent.
-- Client-facing RPCs keep `authenticated`:
revoke all on function set_birth_date(date) from public, anon;
grant execute on function set_birth_date(date) to authenticated;
revoke all on function current_member_age() from public, anon;
grant execute on function current_member_age() to authenticated;
revoke all on function ensure_authenticated_profile(text, text, text) from public, anon;
grant execute on function ensure_authenticated_profile(text, text, text) to authenticated;
-- Internal helpers and trigger functions — no client role executes these
-- directly; they run as the function owner from a trigger or another definer:
revoke all on function ensure_default_place_collections(uuid) from public, anon, authenticated;
revoke all on function mirror_friendship() from public, anon, authenticated;
revoke all on function people_default_place_collections() from public, anon, authenticated;
-- (rls_auto_enable is live-only drift — not defined here; 024 handles it if present.)

-- 028: "add own friendships" / "remove own friendships" (originally created
-- above, never touched by 020's people/friendships rewrite) queried `people`
-- to check ownership, and `people`'s own read policy queries `friendships` —
-- that mutual cross-reference is a real 42P17 (infinite recursion detected in
-- policy) on every write to friendships. `friendships.person_id` is always
-- exactly auth.uid() for a permanent account (people.id = auth_user_id =
-- auth.uid() by construction), so the people lookup was redundant; dropping
-- it breaks the cycle with no loss of permissiveness (the FK to people still
-- requires a real row to exist).
drop policy if exists "add own friendships" on friendships;
create policy "add own friendships" on friendships for insert to authenticated
  with check (is_permanent_user() and person_id = (select auth.uid()));
drop policy if exists "remove own friendships" on friendships;
create policy "remove own friendships" on friendships for delete to authenticated
  using (is_permanent_user() and person_id = (select auth.uid()));


-- ── 043: participant identity is bound to auth.uid() ─────────────────────
--
-- `participant_token_hash` was a BEARER TOKEN every co-member could read:
-- the RPCs checked only that it was 64 hex characters, and `read accessible
-- votes` returns the whole row to every member. Anyone a share link was
-- forwarded to could read another member's hash and rewrite or delete their
-- vote -- the app's core promise inverted. auth.uid() is the one value in
-- the exchange the caller cannot choose, so the RPCs now write and check it.
--
-- The unique key deliberately still hangs off the hash rather than user_id;
-- see migration-043's header for why that half is a separate reviewed step.


create index votes_user_idx   on votes (plan_id, user_id);
create index rsvps_user_idx   on rsvps (plan_id, user_id);
create index ratings_user_idx on ratings (plan_id, user_id);

-- ── cast_plan_vote ───────────────────────────────────────────────────────
create or replace function cast_plan_vote(
  p_plan_id uuid, p_spot_id uuid, p_voter_name text, p_value boolean,
  p_phase text, p_pool_number smallint, p_participant_token_hash text
) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  target plans%rowtype;
  clean_name text := left(trim(p_voter_name), 40);
  caller uuid := auth.uid();
begin
  if p_participant_token_hash !~ '^[0-9a-f]{64}$' then
    raise exception 'Participant authorization required' using errcode = '42501';
  end if;
  if caller is null then
    raise exception 'Participant authorization required' using errcode = '42501';
  end if;
  -- 043: the hash is not a credential. Refuse to touch a row that already
  -- belongs to somebody else, whatever hash was presented.
  if exists (
    select 1 from votes v
    where v.plan_id = p_plan_id and v.participant_token_hash = p_participant_token_hash
      and v.user_id is not null and v.user_id <> caller
  ) then
    raise exception 'That participant identity belongs to someone else' using errcode = '42501';
  end if;
  if clean_name = '' then
    raise exception 'Enter a name before voting' using errcode = '22023';
  end if;
  if p_phase not in ('pool', 'final') then
    raise exception 'Unsupported voting phase' using errcode = '22023';
  end if;

  select * into target from plans where id = p_plan_id;
  if target.id is null or target.status <> 'open' then
    raise exception 'This plan is not open for voting' using errcode = '22023';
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
    on conflict (plan_id, participant_token_hash, phase, pool_number)
      where participant_token_hash is not null
      do update set spot_id = excluded.spot_id, voter_name = excluded.voter_name,
                    value = true, user_id = caller;
  else
    -- Ownership is re-checked here too: the guard above only sees rows that
    -- already carry a user_id, and delete must not become the soft spot.
    delete from votes
      where plan_id = p_plan_id and participant_token_hash = p_participant_token_hash
        and phase = p_phase and pool_number = p_pool_number
        and (user_id is null or user_id = caller);
  end if;

  return jsonb_build_object(
    'plan_id',     p_plan_id,
    'phase',       p_phase,
    'pool_number', p_pool_number,
    'spot_id',     case when p_value then p_spot_id else null end
  );
end; $$;

-- ── set_plan_rsvp ────────────────────────────────────────────────────────
create or replace function set_plan_rsvp(
  p_plan_id uuid, p_voter_name text, p_coming boolean, p_choice text, p_participant_token_hash text,
  p_transport text default null, p_seats_available smallint default null
) returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare
  existing rsvps%rowtype;
  target plans%rowtype;
  clean_name text := left(trim(p_voter_name), 40);
  caller uuid := auth.uid();
begin
  if p_participant_token_hash !~ '^[0-9a-f]{64}$'
     or p_choice is null or p_choice not in ('coming', 'maybe', 'no') then
    raise exception 'Participant authorization required' using errcode = '42501';
  end if;
  if caller is null then
    raise exception 'Participant authorization required' using errcode = '42501';
  end if;
  if exists (
    select 1 from rsvps r
    where r.plan_id = p_plan_id and r.participant_token_hash = p_participant_token_hash
      and r.user_id is not null and r.user_id <> caller
  ) then
    raise exception 'That participant identity belongs to someone else' using errcode = '42501';
  end if;
  if clean_name = '' then
    raise exception 'Enter a name before replying' using errcode = '22023';
  end if;
  if p_transport is not null and p_transport not in ('driving', 'need_ride', 'own_way') then
    raise exception 'Unsupported transport choice' using errcode = '22023';
  end if;
  if p_seats_available is not null and (p_transport is distinct from 'driving' or p_seats_available not between 0 and 8) then
    raise exception 'Seats only apply when driving, 0 to 8' using errcode = '22023';
  end if;

  select * into target from plans where id = p_plan_id;
  if target.id is null then
    raise exception 'That plan does not exist' using errcode = '22023';
  end if;

  loop
    select * into existing from rsvps where plan_id = p_plan_id and voter_name = clean_name for update;
    if existing.id is not null and existing.user_id is not null and existing.user_id <> caller then
      raise exception 'That participant name is already in use' using errcode = '42501';
    end if;
    if existing.id is not null and existing.participant_token_hash is not null
       and existing.participant_token_hash <> p_participant_token_hash then
      raise exception 'That participant name is already in use' using errcode = '42501';
    end if;
    if existing.id is null then
      begin
        insert into rsvps (plan_id, voter_name, coming, choice, participant_token_hash, transport, seats_available, user_id)
        values (p_plan_id, clean_name, p_coming, p_choice, p_participant_token_hash, p_transport, p_seats_available, caller);
        return;
      exception when unique_violation then
      end;
    else
      update rsvps set coming = p_coming, choice = p_choice, participant_token_hash = p_participant_token_hash,
        transport = p_transport, seats_available = p_seats_available, user_id = caller
        where id = existing.id;
      return;
    end if;
  end loop;
end; $$;

-- ── rate_plan ────────────────────────────────────────────────────────────
create or replace function rate_plan(
  p_plan_id uuid, p_spot_id uuid, p_voter_name text, p_stars integer, p_again boolean, p_participant_token_hash text
) returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare
  existing ratings%rowtype;
  target plans%rowtype;
  clean_name text := left(trim(p_voter_name), 40);
  caller uuid := auth.uid();
begin
  if p_participant_token_hash !~ '^[0-9a-f]{64}$' or p_stars not between 1 and 5 then
    raise exception 'Participant authorization required' using errcode = '42501';
  end if;
  if caller is null then
    raise exception 'Participant authorization required' using errcode = '42501';
  end if;
  if exists (
    select 1 from ratings r
    where r.plan_id = p_plan_id and r.participant_token_hash = p_participant_token_hash
      and r.user_id is not null and r.user_id <> caller
  ) then
    raise exception 'That participant identity belongs to someone else' using errcode = '42501';
  end if;
  if clean_name = '' then
    raise exception 'Enter a name before rating' using errcode = '22023';
  end if;

  select * into target from plans where id = p_plan_id;
  if target.id is null or target.status <> 'decided' then
    raise exception 'This plan has not been decided yet' using errcode = '22023';
  end if;
  if target.winner_spot_id is null or target.winner_spot_id <> p_spot_id then
    raise exception 'You can only rate the place the group chose' using errcode = '22023';
  end if;

  loop
    select * into existing from ratings where plan_id = p_plan_id and voter_name = clean_name for update;
    if existing.id is not null and existing.user_id is not null and existing.user_id <> caller then
      raise exception 'That participant name is already in use' using errcode = '42501';
    end if;
    if existing.id is not null and existing.participant_token_hash is not null
       and existing.participant_token_hash <> p_participant_token_hash then
      raise exception 'That participant name is already in use' using errcode = '42501';
    end if;
    if existing.id is null then
      begin
        insert into ratings (plan_id, spot_id, voter_name, stars, again, participant_token_hash, user_id)
        values (p_plan_id, p_spot_id, clean_name, p_stars, p_again, p_participant_token_hash, caller);
        return;
      exception when unique_violation then
      end;
    else
      update ratings set spot_id = p_spot_id, stars = p_stars, again = p_again,
        participant_token_hash = p_participant_token_hash, user_id = caller where id = existing.id;
      return;
    end if;
  end loop;
end; $$;

-- create or replace preserves the ACL, so 020/021's grants still stand.


-- ── 044: curated_categories ──────────────────────────────────────────────
--
-- The Discover filter tabs were derived from a truncated 120-row catalogue
-- read, so a category whose venues all sort late got no tab and became
-- unreachable. DISTINCT over the whole table is not expressible in PostgREST,
-- hence a view.
--
-- `security_invoker = true` is load-bearing: without it a view runs as its
-- OWNER and bypasses RLS, which would leak the categories of every private
-- custom spot. With it, the view inherits 041's scoping exactly, so there is
-- no second copy of the rule to drift.

drop view if exists public.curated_categories;
create view public.curated_categories
  with (security_invoker = true) as
  select distinct category
  from public.spots
  where source = 'curated';

-- Read-only by construction: a view over a select-only policy, granted
-- select only. No insert/update/delete grant, and nothing to write to.
grant select on public.curated_categories to anon, authenticated;

-- PostgREST caches the schema, so a newly created view is invisible to the
-- API until it reloads -- the first attempt to read it returns "Could not
-- find the table in the schema cache", which reads like the migration failed
-- when it did not. Ask for the reload here so applying this is one step.
notify pgrst, 'reload schema';


-- ── 045: REPLICA IDENTITY FULL for the Realtime publication ──────────────
--
-- INSERTs propagate under the default identity; DELETEs do not. A DELETE's
-- WAL record carries only the old row's replica identity, so under `default`
-- that is the primary key alone -- not enough for Realtime to evaluate the
-- subscription filter or the row's RLS, so it drops the event silently.
--
-- That is not an edge case here: `cast_plan_vote` with `p_value := false`
-- DELETEs the row, which is how someone clears a pick. Without this,
-- everyone else's screen keeps showing a vote that was withdrawn.
-- Measured with two browser contexts; see migration-045.
alter table votes      replica identity full;
alter table plans      replica identity full;
alter table rsvps      replica identity full;
alter table ratings    replica identity full;
alter table plan_spots replica identity full;

-- 047: delete_plan -- the plan's creator, holding the host token, deletes an
-- OPEN plan; children cascade; one audit row in security_events. Kept verbatim
-- in sync with supabase/migration-047-delete-plan.sql, which carries the reasoning.
create or replace function delete_plan(p_plan_id uuid, p_host_token text)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions, pg_temp
as $$
declare
  target plans%rowtype;
  stored_hash text;
  participants int;
begin
  -- Same permanent-account gate as create_secure_plan: the route refuses
  -- anonymous sessions, and this holds for a direct PostgREST call too.
  if auth.uid() is null or coalesce(auth.jwt()->>'is_anonymous', 'false') = 'true' then
    raise exception 'Sign in required' using errcode = '42501';
  end if;

  select * into target from plans where id = p_plan_id for update;
  if target.id is null then
    return jsonb_build_object('result', 'not_found');
  end if;

  select token_hash into stored_hash from plan_host_tokens where plan_id = p_plan_id;
  if target.created_by_user_id is distinct from auth.uid()
     or p_host_token is null or length(p_host_token) < 32 or stored_hash is null
     or stored_hash <> encode(digest(p_host_token, 'sha256'), 'hex') then
    return jsonb_build_object('result', 'not_host');
  end if;

  if target.status <> 'open' then
    return jsonb_build_object('result', 'already_decided');
  end if;

  select count(distinct who) into participants from (
    select coalesce(user_id::text, participant_token_hash, voter_name) as who from votes where plan_id = p_plan_id
    union
    select coalesce(user_id::text, participant_token_hash, voter_name) from rsvps where plan_id = p_plan_id
  ) p;

  delete from plans where id = p_plan_id;

  insert into security_events (event_type, outcome, actor_user_id, metadata)
  values ('plan_command', 'success', auth.uid(),
    jsonb_build_object('command', 'delete', 'plan_id', p_plan_id, 'participants', participants));

  return jsonb_build_object('result', 'deleted', 'participants', participants);
end;
$$;

-- Named grants, not just public (the 021/024 trap). Signed-in sessions only.
revoke all on function delete_plan(uuid, text) from public, anon, authenticated;
grant execute on function delete_plan(uuid, text) to authenticated;

-- 048: friendships need consent from both people -- the only way to create an
-- edge is an invite the inviter created and the redeemer presents. Supersedes
-- the "add own friendships" policies created above. Kept verbatim in sync with
-- supabase/migration-048-friendship-consent.sql, which carries the reasoning.
drop policy if exists "add own friendships" on friendships;
-- Belt and braces: with no insert policy RLS already refuses, but the table
-- grant should not claim a write path that does not exist.
revoke insert on friendships from anon, authenticated;

-- Secret table: RLS on, no policies, only the definer functions below touch it.
create table if not exists friend_invites (
  token_hash text primary key,
  inviter_id uuid not null references people(id) on delete cascade,
  expires_at timestamptz not null default now() + interval '7 days',
  used_at    timestamptz,
  created_at timestamptz not null default now()
);
create index if not exists friend_invites_inviter_idx on friend_invites (inviter_id, expires_at);
alter table friend_invites enable row level security;

-- Returns the raw token exactly once; only its sha256 is stored.
create or replace function create_friend_invite()
returns jsonb
language plpgsql
security definer
set search_path = public, extensions, pg_temp
as $$
declare
  uid uuid := auth.uid();
  token text;
  expires timestamptz;
begin
  if not is_permanent_user() then
    raise exception 'Sign in required' using errcode = '42501';
  end if;
  if not exists (select 1 from people where id = uid and auth_user_id = uid) then
    raise exception 'Create a profile first' using errcode = '42501';
  end if;
  -- ponytail: count-based cap per inviter; a time-windowed quota if invites get abused.
  if (select count(*) from friend_invites
      where inviter_id = uid and used_at is null and expires_at > now()) >= 20 then
    raise exception 'Too many open invites' using errcode = '54000';
  end if;

  token := encode(gen_random_bytes(32), 'hex');
  insert into friend_invites (token_hash, inviter_id)
  values (encode(digest(token, 'sha256'), 'hex'), uid)
  returning expires_at into expires;
  return jsonb_build_object('token', token, 'expires_at', expires);
end;
$$;

-- Result codes, never a silent no-op:
--   friends          edge created
--   already_friends  edge existed; token consumed, nothing duplicated
--   self             your own invite; token left unused
--   invalid          unknown, used or expired (not distinguished, on purpose)
create or replace function redeem_friend_invite(p_token text)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions, pg_temp
as $$
declare
  uid uuid := auth.uid();
  invite friend_invites%rowtype;
  created int;
begin
  if not is_permanent_user() then
    raise exception 'Sign in required' using errcode = '42501';
  end if;
  if not exists (select 1 from people where id = uid and auth_user_id = uid) then
    raise exception 'Create a profile first' using errcode = '42501';
  end if;
  if p_token is null or p_token !~ '^[0-9a-f]{64}$' then
    return jsonb_build_object('result', 'invalid');
  end if;

  select * into invite from friend_invites
  where token_hash = encode(digest(p_token, 'sha256'), 'hex')
  for update;
  if invite.token_hash is null or invite.used_at is not null or invite.expires_at <= now() then
    return jsonb_build_object('result', 'invalid');
  end if;
  if invite.inviter_id = uid then
    return jsonb_build_object('result', 'self');
  end if;

  update friend_invites set used_at = now() where token_hash = invite.token_hash;
  -- mirror_friendship writes the reverse edge.
  insert into friendships (person_id, friend_id) values (invite.inviter_id, uid)
  on conflict do nothing;
  get diagnostics created = row_count;

  return jsonb_build_object(
    'result', case when created = 1 then 'friends' else 'already_friends' end,
    'friend_id', invite.inviter_id);
end;
$$;

-- Shows the redeemer WHO they would befriend before they accept (security
-- review of 048): without it a confirm screen can only say "Add friend?" or
-- trust a name carried in the link. Reveals the inviter's display name and
-- emoji to whoever holds their token, which the inviter chose to share.
create or replace function preview_friend_invite(p_token text)
returns jsonb
language plpgsql
stable
security definer
set search_path = public, extensions, pg_temp
as $$
declare
  inviter people%rowtype;
begin
  if not is_permanent_user() then
    raise exception 'Sign in required' using errcode = '42501';
  end if;
  if p_token is null or p_token !~ '^[0-9a-f]{64}$' then
    return jsonb_build_object('result', 'invalid');
  end if;
  select p.* into inviter from friend_invites i join people p on p.id = i.inviter_id
  where i.token_hash = encode(digest(p_token, 'sha256'), 'hex')
    and i.used_at is null and i.expires_at > now();
  if inviter.id is null then
    return jsonb_build_object('result', 'invalid');
  end if;
  return jsonb_build_object('result', case when inviter.id = auth.uid() then 'self' else 'valid' end,
    'display_name', inviter.display_name, 'emoji', inviter.emoji);
end;
$$;

revoke all on function create_friend_invite() from public, anon, authenticated;
grant execute on function create_friend_invite() to authenticated;
revoke all on function redeem_friend_invite(text) from public, anon, authenticated;
grant execute on function redeem_friend_invite(text) to authenticated;
revoke all on function preview_friend_invite(text) from public, anon, authenticated;
grant execute on function preview_friend_invite(text) to authenticated;

-- 049: co-members cannot read each other's user_id. Do not apply the
-- migration before the plan page's explicit column lists are deployed; see
-- supabase/migration-049-hide-voter-user-id.sql.
revoke select on votes, rsvps, ratings from anon, authenticated;

grant select (id, plan_id, spot_id, voter_name, value, phase, pool_number,
  participant_token_hash, created_at) on votes to authenticated;
grant select (id, plan_id, voter_name, coming, choice, participant_token_hash,
  transport, seats_available, created_at) on rsvps to authenticated;
grant select (id, plan_id, spot_id, voter_name, stars, again,
  participant_token_hash, created_at) on ratings to authenticated;

-- 050: owner-only reads that don't need the uid column. See
-- supabase/migration-050-owner-reads-without-uid.sql.
create or replace function public.my_custom_spots()
returns table (id uuid, name text, area text, category text, visibility text, minimum_age smallint)
language sql
stable
security definer
set search_path = ''
as $$
  select s.id, s.name, s.area, s.category, s.visibility, s.minimum_age
  from public.spots s
  where s.source = 'custom' and s.created_by_user_id = auth.uid()
  order by s.name;
$$;

create or replace function public.count_my_hosted_plans(p_from timestamptz, p_to timestamptz)
returns bigint
language sql
stable
security definer
set search_path = ''
as $$
  select count(*) from public.plans p
  where p.created_by_user_id = auth.uid() and p.created_at >= p_from and p.created_at < p_to;
$$;

revoke all on function public.my_custom_spots() from public, anon, authenticated;
grant execute on function public.my_custom_spots() to authenticated;
revoke all on function public.count_my_hosted_plans(timestamptz, timestamptz) from public, anon, authenticated;
grant execute on function public.count_my_hosted_plans(timestamptz, timestamptz) to authenticated;

-- 051: clients cannot read created_by_user_id on spots or plans. Do not apply
-- the migration before 050 and T2's client changes; see
-- supabase/migration-051-hide-creator-user-id.sql.
revoke select on spots, plans from anon, authenticated;

grant select (id, name, category, minimum_age, area, cuisine, price_band,
  min_spend, open_till, vibe, photo_url, photo_source, photo_attribution,
  description, booking_url, source, visibility, address, latitude, longitude)
  on spots to anon, authenticated;

grant select (id, title, category, area, deadline, status, stage, pool_count,
  budget_per_person, origin_label, origin_latitude, origin_longitude, radius_km,
  smart_brief, vibe_preferences, avoid_preferences, intelligence_model,
  winner_spot_id, event_time, booking_owner, booked, created_at, reopened_at)
  on plans to authenticated;

-- 052: display names sanitised by clean_display_name (trigger + CHECK), emoji
-- unset = NULL, edit own visits (column-scoped), unrate_plan. See
-- supabase/migration-052-been-edits-and-unrate.sql.
-- ── 1. Display names: one sanitiser, used by the trigger AND the CHECK ─────
-- Names reach strangers through preview_friend_invite, so a name that LOOKS
-- like a friend's but differs is an impersonation tool. clean_display_name is
-- the single definition: people_before_write applies it, and the CHECK
-- requires display_name = clean_display_name(display_name), so the two can
-- never disagree (security reviews of 052).
--   - every Unicode space (NBSP, hair/thin/ideographic spaces, line and
--     paragraph separators…) becomes a plain space; runs collapse to one
--   - control and bidi characters are removed (as clean_app_text does)
--   - invisible format characters are removed: soft hyphen, CGJ, Arabic letter
--     mark, Hangul/Khmer/Mongolian fillers, ZWSP, word joiner and invisible
--     operators, deprecated format chars, BOM, variation selectors except VS16
--     (emoji need it), tag characters
--   - ZWJ/ZWNJ are KEPT where scripts and emoji need them (Persian ZWNJ,
--     Indic, family emoji) and removed only where they impersonate: at either
--     end, next to an ASCII character, or repeated
--   - trimmed, cut to 40 characters, and cleaned again at the new end
-- Known limits: homoglyphs (Cyrillic а vs Latin a) and a ZWJ between two
-- letters that already join in Arabic script. Stripping cannot solve those;
-- the invite preview's shared-plans signal (054) is the answer to them.
-- Changing this function later does NOT re-check existing rows; normalise
-- them in the same migration.
-- ⚠ MUST STAY EXECUTABLE BY authenticated (default PUBLIC execute): the CHECK
-- below calls it on every people write, so a future revoke sweep like 021/024
-- that includes it would make sign-up and rename fail with 42501. It reads no
-- tables and discloses nothing.
-- Control characters are explicit code-point ranges, not [[:cntrl:]], which
-- depends on the collation's ctype and would make IMMUTABLE untrue.
create or replace function clean_display_name(value text)
returns text
language plpgsql
immutable
set search_path = pg_catalog
as $$
declare
  zw constant text := '[' || chr(8204) || chr(8205) || ']';
  s text := coalesce(value, '');
begin
  s := regexp_replace(s, '[' || chr(160) || chr(5760) || chr(8192) || '-' || chr(8202)
         || chr(8232) || chr(8233) || chr(8239) || chr(8287) || chr(12288) || ']', ' ', 'g');
  s := translate(s,
         chr(8206) || chr(8207) || chr(8234) || chr(8235) || chr(8236) || chr(8237) || chr(8238)
         || chr(8294) || chr(8295) || chr(8296) || chr(8297)
         || chr(173) || chr(847) || chr(1564) || chr(4447) || chr(4448) || chr(6068) || chr(6069)
         || chr(6158) || chr(8203) || chr(8288) || chr(8289) || chr(8290) || chr(8291) || chr(8292)
         || chr(8298) || chr(8299) || chr(8300) || chr(8301) || chr(8302) || chr(8303)
         || chr(12644) || chr(65279) || chr(65440), '');
  s := regexp_replace(s, '[' || chr(1) || '-' || chr(31) || chr(127) || '-' || chr(159)
         || chr(1536) || '-' || chr(1541) || chr(1757) || chr(1807) || chr(2274)
         || chr(6155) || '-' || chr(6157) || chr(6159) || chr(10240)
         || chr(65529) || '-' || chr(65531)
         || chr(65024) || '-' || chr(65038)
         || chr(69821) || chr(69837) || chr(78896) || '-' || chr(78911)
         || chr(113824) || '-' || chr(113827) || chr(119155) || '-' || chr(119162)
         || chr(917504) || '-' || chr(917631)
         || chr(917760) || '-' || chr(917999) || ']', '', 'g');
  s := regexp_replace(s, zw || '{2,}', '', 'g');
  s := regexp_replace(s, '(?<=[' || chr(1) || '-' || chr(127) || '])' || zw || '+', '', 'g');
  s := regexp_replace(s, zw || '+(?=[' || chr(1) || '-' || chr(127) || '])', '', 'g');
  s := regexp_replace(s, ' {2,}', ' ', 'g');
  s := btrim(regexp_replace(s, '^' || zw || '+|' || zw || '+$', '', 'g'));
  s := left(s, 40);
  return btrim(regexp_replace(s, '^' || zw || '+|' || zw || '+$', '', 'g'));
end;
$$;

-- Normalise any existing names first so adding the CHECK cannot fail on old
-- rows (live had 0 people when written). A name that cleans to nothing
-- becomes 'Friend'.
update people set display_name = coalesce(nullif(clean_display_name(display_name), ''), 'Friend')
where display_name is distinct from coalesce(nullif(clean_display_name(display_name), ''), 'Friend');

alter table people drop constraint if exists people_display_name_safe;
alter table people add constraint people_display_name_safe
  check (display_name = clean_display_name(display_name));

create or replace function people_before_write() returns trigger
language plpgsql set search_path = public, pg_temp as $$
begin
  -- Names: the one sanitiser (see clean_display_name). An all-invisible name
  -- ends up empty: a new profile falls back to 'Friend' (as
  -- ensure_authenticated_profile always has), a rename to nothing fails the
  -- length check.
  new.display_name := clean_display_name(new.display_name);
  if tg_op = 'INSERT' and new.display_name = '' then
    new.display_name := 'Friend';
  end if;
  -- Emoji: sanitised, then '' and '?' mean "not chosen" (NULL). Handled here,
  -- the one path every write takes (review L3). Trim again after the cut so a
  -- truncated value can't end in spaces (review L1).
  new.emoji        := nullif(nullif(trim(public.clean_app_text(new.emoji, 8)), ''), '?');
  new.color        := lower(trim(new.color));

  if current_user = 'anon' then
    if tg_op = 'INSERT' then
      new.auth_user_id := null;
    else
      new.id           := old.id;
      new.auth_user_id := old.auth_user_id;
    end if;
  elsif current_user = 'authenticated' then
    if tg_op = 'INSERT' then
      new.id           := auth.uid();
      new.auth_user_id := auth.uid();
    else
      new.id           := old.id;
      new.auth_user_id := old.auth_user_id;
    end if;
  end if;

  return new;
end $$;

-- ── 1b. "No emoji chosen" is NULL, one representation ─────────────────────
-- ensure_authenticated_profile (020) ignored its p_emoji/p_color arguments and
-- hardcoded '?', while the column defaulted to '🙂': two "unset" values in one
-- column, and '?' rendered literally ("? walk2-host") and collided with a user
-- who really types "?". Now: NULL means not chosen; the existing length and
-- safety CHECKs pass on NULL. Colour keeps '#34363b', what real accounts have.
alter table people alter column emoji drop not null;
alter table people alter column emoji set default null;
alter table people alter column color set default '#34363b';
update people set emoji = null where emoji = '?';

-- Same auth and conflict behaviour as 020's version. New: a passed emoji or
-- colour is honoured. The emoji is sanitised by people_before_write (control/
-- bidi stripped, ZWJ/VS16 kept, max 8; '' and '?' become NULL, so a
-- not-yet-updated client sending '?' writes NULL). Colour must be #rrggbb or it
-- falls back to the default. Hostile input never reaches a CHECK violation.
create or replace function ensure_authenticated_profile(
  p_display_name text, p_emoji text default null, p_color text default '#34363b'
) returns uuid language plpgsql security definer set search_path = public, pg_temp as $$
declare
  uid uuid := auth.uid();
  profile_id uuid;
begin
  if uid is null or not is_permanent_user() then raise exception 'Permanent account required' using errcode='42501'; end if;
  select id into profile_id from people where auth_user_id = uid;
  if profile_id is not null then return profile_id; end if;
  insert into people(id, display_name, emoji, color, auth_user_id)
  values(uid, coalesce(nullif(clean_app_text(p_display_name,40),''),'Friend'), p_emoji,
         case when p_color ~ '^#[0-9a-fA-F]{6}$' then lower(p_color) else '#34363b' end, uid)
  on conflict(auth_user_id) do update set auth_user_id=excluded.auth_user_id returning id into profile_id;
  return profile_id;
end; $$;
revoke all on function ensure_authenticated_profile(text,text,text) from public, anon;
grant execute on function ensure_authenticated_profile(text,text,text) to authenticated;

-- ── 2. Edit your own visit ───────────────────────────────────────────────
-- visits had no UPDATE policy, so an edit updated 0 rows with no error: a
-- save that silently did nothing. Owner-only, same person_id = auth.uid()
-- shape as 028 (people.id is always auth.uid()). Only the descriptive
-- columns are editable: changing the place or plan is delete + relog.
drop policy if exists "edit own visits" on visits;
create policy "edit own visits" on visits for update to authenticated
  using (is_permanent_user() and person_id = (select auth.uid()))
  with check (is_permanent_user() and person_id = (select auth.uid()));

revoke update on visits from anon, authenticated;
grant update (visited_at, group_label, note) on visits to authenticated;

-- ── 3. Remove your own rating ────────────────────────────────────────────
-- rate_plan only accepts 1–5 stars, so there was no way back. Matches on
-- the caller's uid ONLY: participant_token_hash is readable by co-members, so
-- a hash-based match would let one member remove another's rating. Pre-043
-- ratings (user_id null) therefore cannot be removed this way.
-- Accepted (review L3): unrating frees your voter_name on that plan, so a
-- co-member could later rate under that name; the name was equally free
-- before you first rated.
create or replace function unrate_plan(p_plan_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  removed int;
begin
  if auth.uid() is null then
    raise exception 'Participant authorization required' using errcode = '42501';
  end if;
  delete from ratings where plan_id = p_plan_id and user_id = auth.uid();
  get diagnostics removed = row_count;
  return jsonb_build_object('result', case when removed > 0 then 'removed' else 'not_rated' end);
end;
$$;

revoke all on function unrate_plan(uuid) from public, anon, authenticated;
grant execute on function unrate_plan(uuid) to authenticated;

-- 054: friend invite trust signal (shared_plans) and race-free open-invite cap.
-- create_friend_invite must stay VOLATILE (see the migration header).
-- See supabase/migration-054-invite-trust-and-cap-lock.sql.
create or replace function create_friend_invite()
returns jsonb
language plpgsql
security definer
set search_path = public, extensions, pg_temp
as $$
declare
  uid uuid := auth.uid();
  token text;
  expires timestamptz;
begin
  if not is_permanent_user() then
    raise exception 'Sign in required' using errcode = '42501';
  end if;
  if not exists (select 1 from people where id = uid and auth_user_id = uid) then
    raise exception 'Create a profile first' using errcode = '42501';
  end if;

  perform pg_advisory_xact_lock(hashtextextended('friend_invite:' || uid::text, 0));

  delete from friend_invites
  where inviter_id = uid
    and (expires_at < now() or used_at is not null)
    and created_at < now() - interval '7 days';

  if (select count(*) from friend_invites
      where inviter_id = uid and used_at is null and expires_at > now()) >= 20 then
    raise exception 'Too many open invites' using errcode = '54000';
  end if;

  token := encode(gen_random_bytes(32), 'hex');
  insert into friend_invites (token_hash, inviter_id)
  values (encode(digest(token, 'sha256'), 'hex'), uid)
  returning expires_at into expires;
  return jsonb_build_object('token', token, 'expires_at', expires);
end;
$$;

create or replace function preview_friend_invite(p_token text)
returns jsonb
language plpgsql
stable
security definer
set search_path = public, extensions, pg_temp
as $$
declare
  inviter people%rowtype;
begin
  if not is_permanent_user() then
    raise exception 'Sign in required' using errcode = '42501';
  end if;
  if p_token is null or p_token !~ '^[0-9a-f]{64}$' then
    return jsonb_build_object('result', 'invalid');
  end if;
  select p.* into inviter from friend_invites i join people p on p.id = i.inviter_id
  where i.token_hash = encode(digest(p_token, 'sha256'), 'hex')
    and i.used_at is null and i.expires_at > now();
  if inviter.id is null then
    return jsonb_build_object('result', 'invalid');
  end if;
  if inviter.id = auth.uid() then
    return jsonb_build_object('result', 'self', 'display_name', inviter.display_name, 'emoji', inviter.emoji);
  end if;
  return jsonb_build_object(
    'result', 'valid',
    'display_name', inviter.display_name,
    'emoji', inviter.emoji,
    'shared_plans', (
      select count(*) from plan_access a
      join plan_access b on b.plan_id = a.plan_id
      where a.user_id = inviter.id and b.user_id = auth.uid()
    ));
end;
$$;

-- 055: edit_plan -- host renames a plan or moves its deadline before voting.
-- See supabase/migration-055-edit-plan.sql (accepted race documented there).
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
  stored_hash text;
  new_title text;
begin
  if auth.uid() is null or coalesce(auth.jwt()->>'is_anonymous', 'false') = 'true' then
    raise exception 'Sign in required' using errcode = '42501';
  end if;

  select * into target from plans where id = p_plan_id for update;
  if target.id is null then
    return jsonb_build_object('result', 'not_found');
  end if;

  select token_hash into stored_hash from plan_host_tokens where plan_id = p_plan_id;
  if target.created_by_user_id is distinct from auth.uid()
     or p_host_token is null or length(p_host_token) < 32 or stored_hash is null
     or stored_hash <> encode(digest(p_host_token, 'sha256'), 'hex') then
    return jsonb_build_object('result', 'not_host');
  end if;

  if target.status <> 'open' or target.stage <> 'pool'
     or exists (select 1 from votes where plan_id = p_plan_id) then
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

-- 056: leave_plan -- a member (not the host) leaves; open vs decided rules and
-- the accepted vote/leave race are in supabase/migration-056-leave-plan.sql.
create or replace function leave_plan(p_plan_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  uid uuid := auth.uid();
  target plans%rowtype;
  leaver_name text;
begin
  if uid is null then
    raise exception 'Sign in required' using errcode = '42501';
  end if;

  select * into target from plans where id = p_plan_id for update;
  if target.id is null then
    return jsonb_build_object('result', 'not_found');
  end if;
  if target.created_by_user_id = uid then
    return jsonb_build_object('result', 'host_cannot_leave');
  end if;
  if not exists (select 1 from plan_access where plan_id = p_plan_id and user_id = uid) then
    return jsonb_build_object('result', 'not_member');
  end if;

  select voter_name into leaver_name from rsvps where plan_id = p_plan_id and user_id = uid;
  if leaver_name is not null and target.booking_owner = leaver_name and target.booked is not true then
    update plans set booking_owner = null where id = p_plan_id;
  end if;

  if target.status = 'open' then
    delete from votes where plan_id = p_plan_id and user_id = uid;
  end if;
  delete from rsvps where plan_id = p_plan_id and user_id = uid;
  if target.status <> 'open' then
    delete from ratings where plan_id = p_plan_id and user_id = uid;
  end if;
  delete from plan_access where plan_id = p_plan_id and user_id = uid;

  return jsonb_build_object('result', 'left');
end;
$$;

revoke all on function leave_plan(uuid) from public, anon, authenticated;
grant execute on function leave_plan(uuid) to authenticated;

-- 058: create_secure_plan and create_direct_plan (above) refuse invisible-only
-- titles; see supabase/migration-058-plan-creation-invisible-titles.sql.

-- 057: reopen_plan -- the host reopens a decided plan into its final round.
-- Refusals, kept state, deadline rule and accepted race: see
-- supabase/migration-057-reopen-plan.sql.
create or replace function reopen_plan(
  p_plan_id uuid,
  p_host_token text,
  p_deadline timestamptz default null
) returns jsonb
language plpgsql
security definer
set search_path = public, extensions, pg_temp
as $$
declare
  target plans%rowtype;
  stored_hash text;
begin
  if auth.uid() is null or coalesce(auth.jwt()->>'is_anonymous', 'false') = 'true' then
    raise exception 'Sign in required' using errcode = '42501';
  end if;

  select * into target from plans where id = p_plan_id for update;
  if target.id is null then
    return jsonb_build_object('result', 'not_found');
  end if;

  select token_hash into stored_hash from plan_host_tokens where plan_id = p_plan_id;
  if target.created_by_user_id is distinct from auth.uid()
     or p_host_token is null or length(p_host_token) < 32 or stored_hash is null
     or stored_hash <> encode(digest(p_host_token, 'sha256'), 'hex') then
    return jsonb_build_object('result', 'not_host');
  end if;

  if target.status <> 'decided' then
    return jsonb_build_object('result', 'not_decided');
  end if;
  -- Direct plans insert their single spot with advanced = true: fewer than two
  -- advanced finalists means there is nothing to re-vote on.
  if (select count(*) from plan_spots where plan_id = p_plan_id and advanced) < 2 then
    return jsonb_build_object('result', 'no_rounds');
  end if;
  if target.booked is true then
    return jsonb_build_object('result', 'booked');
  end if;
  if exists (select 1 from ratings where plan_id = p_plan_id)
     or exists (select 1 from visits where plan_id = p_plan_id) then
    return jsonb_build_object('result', 'already_happened');
  end if;
  if p_deadline is not null and (p_deadline <= now() or p_deadline > now() + interval '1 year') then
    return jsonb_build_object('result', 'invalid_deadline');
  end if;

  delete from votes v
  where v.plan_id = p_plan_id and v.user_id is not null
    and not exists (select 1 from plan_access a where a.plan_id = p_plan_id and a.user_id = v.user_id);

  update plans set
    status = 'open',
    stage = 'final',
    winner_spot_id = null,
    deadline = p_deadline,
    reopened_at = now()
  where id = p_plan_id;

  insert into security_events (event_type, outcome, actor_user_id, metadata)
  values ('plan_command', 'success', auth.uid(),
    jsonb_build_object('command', 'reopen', 'plan_id', p_plan_id));

  return jsonb_build_object('result', 'reopened', 'deadline', p_deadline);
end;
$$;

revoke all on function reopen_plan(uuid, text, timestamptz) from public, anon, authenticated;
grant execute on function reopen_plan(uuid, text, timestamptz) to authenticated;

-- 059: age gates from one list (category_age_gates) used by plan creation, and
-- correct_birth_date. See supabase/migration-059-birth-date-correction-and-age-gates.sql.
create or replace function category_age_gates()
returns table (category text, minimum_age smallint)
language sql immutable set search_path = pg_catalog as $$
  values ('shisha'::text, 18::smallint), ('nightlife', 21), ('vibes', 21), ('beach_club', 21)
$$;

create or replace function category_min_age(p_category text)
returns smallint
language sql immutable set search_path = public, pg_temp as $$
  select coalesce((select g.minimum_age from category_age_gates() g where g.category = p_category), 0::smallint)
$$;

create or replace function spot_required_age(p_category text, p_spot_minimum_age smallint)
returns integer
language sql immutable set search_path = public, pg_temp as $$
  select greatest(coalesce(p_spot_minimum_age, 0), category_min_age(p_category))::integer
$$;

-- Only the definer functions below call these.
revoke all on function category_age_gates() from public, anon, authenticated;
revoke all on function category_min_age(text) from public, anon, authenticated;
revoke all on function spot_required_age(text, smallint) from public, anon, authenticated;

alter table member_ages add column if not exists corrected_at timestamptz;

create or replace function correct_birth_date(p_date_of_birth date)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
set timezone = 'Asia/Dubai'
as $$
declare
  uid uuid := auth.uid();
  current_dob date;
  already timestamptz;
  current_age integer;
  new_age integer;
  highest_gate integer;
  gates_from integer;
  gates_to integer;
begin
  if uid is null or not is_permanent_user() then
    raise exception 'Sign in first' using errcode = '42501';
  end if;

  select date_of_birth, corrected_at into current_dob, already
  from member_ages where user_id = uid for update;
  if current_dob is null then
    return jsonb_build_object('result', 'not_on_file');
  end if;
  if already is not null then
    return jsonb_build_object('result', 'already_corrected');
  end if;
  if p_date_of_birth is null or p_date_of_birth > current_date then
    return jsonb_build_object('result', 'invalid_date');
  end if;
  new_age := extract(year from age(current_date, p_date_of_birth));
  if new_age < 13 or new_age > 120 then
    return jsonb_build_object('result', 'invalid_date');
  end if;
  if p_date_of_birth = current_dob then
    return jsonb_build_object('result', 'no_change');
  end if;

  current_age := extract(year from age(current_date, current_dob));
  if p_date_of_birth < current_dob then
    highest_gate := greatest(
      (select max(g.minimum_age) from category_age_gates() g),
      coalesce((select max(s.minimum_age) from spots s where s.source = 'curated'), 0));
    if current_age < highest_gate then
      -- The refused attempt is the one this function defends against: log it.
      insert into security_events (event_type, outcome, actor_user_id, metadata)
      values ('authorization', 'blocked', uid,
        jsonb_build_object('command', 'correct_birth_date', 'direction', 'older', 'result', 'crosses_age_gate'));
      return jsonb_build_object('result', 'crosses_age_gate');
    end if;
  end if;

  update member_ages set date_of_birth = p_date_of_birth, corrected_at = now() where user_id = uid;

  select count(distinct g.minimum_age) filter (where g.minimum_age <= current_age),
         count(distinct g.minimum_age) filter (where g.minimum_age <= new_age)
  into gates_from, gates_to from category_age_gates() g;
  insert into security_events (event_type, outcome, actor_user_id, metadata)
  values ('authorization', 'success', uid, jsonb_build_object(
    'command', 'correct_birth_date',
    'direction', case when p_date_of_birth < current_dob then 'older' else 'younger' end,
    'gates_passed_from', gates_from, 'gates_passed_to', gates_to));

  return jsonb_build_object('result', 'corrected');
end;
$$;

revoke all on function correct_birth_date(date) from public, anon, authenticated;
grant execute on function correct_birth_date(date) to authenticated;

-- 060: delete my account (C3) -- ownerless custom spots, own-files storage
-- policy, and delete_my_account(). See migration-060 for the full rules.

create or replace function spots_require_owner_on_insert()
returns trigger
language plpgsql
set search_path = pg_catalog
as $$
begin
  if new.source <> 'curated' and new.created_by_user_id is null then
    raise exception 'A custom spot needs an owner' using errcode = '23514';
  end if;
  return new;
end;
$$;

drop trigger if exists spots_require_owner on spots;
create trigger spots_require_owner before insert on spots
  for each row execute function spots_require_owner_on_insert();

-- 2. storage: a user can already delete their own files (policy from 010), but
-- could only SELECT the ones with a visit_photos row. An upload that failed
-- half way is invisible to its owner and so undeletable by them, and the
-- Storage API's delete returns 200 [] for it. Own files are now listable.
drop policy if exists "read own visit photo files" on storage.objects;
create policy "read own visit photo files" on storage.objects for select to authenticated
  using (bucket_id = 'visit-photos' and owner_id = (select auth.uid())::text);

-- 3. the RPC.
create or replace function delete_my_account(p_probe boolean default false)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions, pg_temp
as $$
declare
  uid uuid := auth.uid();
  left_over integer;
  deleted_logins integer;
  plans_deleted integer := 0;
  plans_kept integer := 0;
  votes_kept integer := 0;
  spots_deleted integer := 0;
  spots_orphaned integer := 0;
begin
  if uid is null then
    raise exception 'Sign in required' using errcode = '42501';
  end if;

  -- p_probe: can this function actually remove the login? The route asks
  -- BEFORE it deletes any photo, because photo deletion cannot be undone and
  -- the rest of this function rolls back. auth.users is owned by
  -- supabase_auth_admin and has RLS with no policies, so a definer that lacks
  -- the privilege would either raise (caught here) or -- the dangerous one --
  -- delete 0 rows and look like success. The probe deletes for real inside a
  -- block, checks the row count, then raises to roll that delete back.
  if p_probe then
    begin
      delete from auth.users where id = uid;
      get diagnostics deleted_logins = row_count;
      if deleted_logins <> 1 then
        return jsonb_build_object('result', 'cannot_delete_login', 'rows', deleted_logins);
      end if;
      -- A private SQLSTATE, not the default P0001: a trigger or a constraint on
      -- auth.users raising P0001 of its own would otherwise be caught here and
      -- read as success. Anything but this code propagates and fails the call.
      raise exception 'probe' using errcode = 'PT060';
    exception
      when sqlstate 'PT060' then return jsonb_build_object('result', 'ready');
      when insufficient_privilege then return jsonb_build_object('result', 'cannot_delete_login');
    end;
  end if;

  -- The route has already emptied the bucket folder and confirmed by listing.
  -- This is the server-side proof of that, before anything is deleted. Both
  -- halves matter: owner_id is what the delete policy keys on, and the path
  -- prefix is what the UPLOAD policy keys on, so an object with a null or
  -- mismatched owner_id under this user's folder is still counted here rather
  -- than left behind for ever.
  select count(*) into left_over from storage.objects
  where bucket_id = 'visit-photos'
    and (owner_id = uid::text or name like uid::text || '/%');
  if left_over > 0 then
    return jsonb_build_object('result', 'storage_remaining', 'files', left_over);
  end if;

  -- Every plans row this function touches, locked in id order, before any
  -- write: the plans it hosts AND the plans it only belongs to, whose votes and
  -- booking_owner are edited below. Locking only the hosted ones left a
  -- votes-then-plans order on the others, which is the opposite of
  -- delete_plan/leave_plan/advance/decide (plans, then child rows) and could
  -- deadlock against them.
  perform 1 from plans p
  where p.created_by_user_id = uid
     or exists (select 1 from plan_access a where a.plan_id = p.id and a.user_id = uid)
     or exists (select 1 from votes v where v.plan_id = p.id and v.user_id = uid)
     or exists (select 1 from rsvps r where r.plan_id = p.id and r.user_id = uid)
  order by p.id for update;

  with doomed as (
    select p.id from plans p
    where p.created_by_user_id = uid
      and (p.status = 'open'
           or not exists (select 1 from plan_access a
                          where a.plan_id = p.id and a.user_id <> uid))
  ), gone as (
    delete from plans where id in (select id from doomed) returning 1
  )
  select count(*) into plans_deleted from gone;

  -- What is left is a decided plan someone else joined: keep it, but make sure
  -- no host command can ever run on it again.
  delete from plan_host_tokens t
  using plans p where p.id = t.plan_id and p.created_by_user_id = uid;
  select count(*) into plans_kept from plans where created_by_user_id = uid;

  delete from votes v using plans p
  where p.id = v.plan_id and v.user_id = uid and p.status = 'open';

  with anon_votes as (
    update votes set voter_name = 'Former member', participant_token_hash = null, user_id = null
    where user_id = uid returning 1
  )
  select count(*) into votes_kept from anon_votes;

  -- Only where the name on THIS plan is this user's RSVP name on THIS plan.
  -- Matching on every name the user ever used, anywhere, would rename a
  -- different member who happens to share it (two people called Sara), and
  -- would let someone RSVP under another plan's booking_owner name in a
  -- throwaway plan and wipe it by deleting their account.
  -- booked is true means the reservation exists in the real world: leave the
  -- name alone, exactly as leave_plan does.
  update plans p set booking_owner = 'Former member'
  where p.booked is not true
    and exists (select 1 from rsvps r
                where r.plan_id = p.id and r.user_id = uid
                  and r.voter_name = p.booking_owner);

  delete from rsvps where user_id = uid;
  delete from ratings where user_id = uid;


  -- app_rate_limits.subject is the raw uid as text with no FK, so these rows
  -- would outlive the account.
  delete from app_rate_limits where subject = uid::text;

  -- The profile carries the personal layer: visits and their photos rows,
  -- collections, moodboards, place lists and imports, friendships both ways,
  -- invites sent, and this profile's companion tags on other people's visits.
  delete from people where auth_user_id = uid;

  -- Custom spots nothing else points at go with the account; the rest are kept
  -- as ownerless community data by the FK above.
  with mine as (
    select s.id from spots s
    where s.created_by_user_id = uid and s.source <> 'curated'
      and not exists (select 1 from plan_spots x where x.spot_id = s.id)
      and not exists (select 1 from votes x where x.spot_id = s.id)
      and not exists (select 1 from ratings x where x.spot_id = s.id)
      and not exists (select 1 from visits x where x.spot_id = s.id)
      and not exists (select 1 from plans x where x.winner_spot_id = s.id)
      and not exists (select 1 from place_collection_items x where x.spot_id = s.id)
      and not exists (select 1 from place_imports x where x.resolved_spot_id = s.id)
  ), gone as (
    delete from spots where id in (select id from mine) returning 1
  )
  select count(*) into spots_deleted from gone;
  select count(*) into spots_orphaned from spots where created_by_user_id = uid;

  -- Counts only: no name, no email, no dates. actor_user_id is set null by its
  -- own FK a moment later, so the row survives the account without pointing at
  -- a person.
  insert into security_events (event_type, outcome, actor_user_id, metadata)
  values ('account_deleted', 'success', uid, jsonb_build_object(
    'plans_deleted', plans_deleted, 'plans_kept', plans_kept,
    'votes_anonymised', votes_kept, 'spots_deleted', spots_deleted,
    'spots_orphaned', spots_orphaned));

  -- Last: the login, and with it member_ages, plan_access, the auth sessions
  -- and identities. Nothing below this line.
  -- RLS on auth.users with no policies removes 0 rows instead of raising, so a
  -- missing privilege would read as success and leave a login with no data --
  -- this repo's own commonest bug shape. Assert the row count and let the
  -- whole transaction roll back if it is not exactly one.
  delete from auth.users where id = uid;
  get diagnostics deleted_logins = row_count;
  if deleted_logins <> 1 then
    raise exception 'delete_my_account removed % auth.users rows', deleted_logins
      using errcode = '42501';
  end if;

  return jsonb_build_object(
    'result', 'deleted',
    'plans_deleted', plans_deleted, 'plans_kept', plans_kept,
    'votes_anonymised', votes_kept, 'spots_deleted', spots_deleted,
    'spots_orphaned', spots_orphaned);
end;
$$;

revoke all on function delete_my_account(boolean) from public, anon, authenticated;
grant execute on function delete_my_account(boolean) to authenticated;


-- ── 061: one ballot per account, deadline enforced, guest limits ─────────
--
-- Identity for votes/rsvps/ratings is the auth user, not the caller-chosen
-- participant_token_hash (one session could mint unlimited hashes = unlimited
-- votes) nor the typed name. cast_plan_vote refuses after plans.deadline;
-- host commands are unaffected. Guests cannot upload visit photos; visit_photos
-- rows and files need a session. user_id stays nullable: 060 anonymises votes
-- to null and the FKs are ON DELETE SET NULL. The live migration also dedupes
-- (keeps the latest row per key) before building these; see migration-061.

create unique index votes_user_round_key
  on votes (plan_id, user_id, phase, pool_number) where user_id is not null;
create unique index rsvps_user_key
  on rsvps (plan_id, user_id) where user_id is not null;
create unique index ratings_user_key
  on ratings (plan_id, user_id) where user_id is not null;

create or replace function cast_plan_vote(
  p_plan_id uuid, p_spot_id uuid, p_voter_name text, p_value boolean,
  p_phase text, p_pool_number smallint, p_participant_token_hash text
) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  target plans%rowtype;
  clean_name text := clean_display_name(p_voter_name);
  caller uuid := auth.uid();
begin
  if caller is null or p_participant_token_hash is null
     or p_participant_token_hash !~ '^[0-9a-f]{64}$' then
    raise exception 'Participant authorization required' using errcode = '42501';
  end if;
  if exists (
    select 1 from votes v
    where v.plan_id = p_plan_id and v.participant_token_hash = p_participant_token_hash
      and v.user_id is distinct from caller
  ) then
    raise exception 'That participant identity belongs to someone else' using errcode = '42501';
  end if;
  if clean_name = '' then
    raise exception 'Enter a name before voting' using errcode = '22023';
  end if;
  if p_phase is null or p_phase not in ('pool', 'final') or p_pool_number is null then
    raise exception 'Unsupported voting phase' using errcode = '22023';
  end if;

  select * into target from plans where id = p_plan_id;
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
  else
    delete from votes
      where plan_id = p_plan_id and user_id = caller
        and phase = p_phase and pool_number = p_pool_number;
  end if;

  return jsonb_build_object(
    'plan_id',     p_plan_id,
    'phase',       p_phase,
    'pool_number', p_pool_number,
    'spot_id',     case when p_value then p_spot_id else null end
  );
end; $$;

create or replace function set_plan_rsvp(
  p_plan_id uuid, p_voter_name text, p_coming boolean, p_choice text, p_participant_token_hash text,
  p_transport text default null, p_seats_available smallint default null
) returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare
  existing rsvps%rowtype;
  target plans%rowtype;
  clean_name text := clean_display_name(p_voter_name);
  caller uuid := auth.uid();
begin
  if caller is null or p_participant_token_hash is null
     or p_participant_token_hash !~ '^[0-9a-f]{64}$'
     or p_choice is null or p_choice not in ('coming', 'maybe', 'no') then
    raise exception 'Participant authorization required' using errcode = '42501';
  end if;
  if exists (
    select 1 from rsvps r
    where r.plan_id = p_plan_id and r.participant_token_hash = p_participant_token_hash
      and r.user_id is distinct from caller
  ) then
    raise exception 'That participant identity belongs to someone else' using errcode = '42501';
  end if;
  if clean_name = '' then
    raise exception 'Enter a name before replying' using errcode = '22023';
  end if;
  if p_transport is not null and p_transport not in ('driving', 'need_ride', 'own_way') then
    raise exception 'Unsupported transport choice' using errcode = '22023';
  end if;
  if p_seats_available is not null and (p_transport is distinct from 'driving' or p_seats_available not between 0 and 8) then
    raise exception 'Seats only apply when driving, 0 to 8' using errcode = '22023';
  end if;

  select * into target from plans where id = p_plan_id;
  if target.id is null then
    raise exception 'That plan does not exist' using errcode = '22023';
  end if;

  -- The caller's one row, found by uid. A unique_violation on insert means a
  -- concurrent call won either key; the next pass re-reads and re-checks.
  -- Bounded, so a key collision the re-check cannot see fails instead of spinning.
  for attempt in 1..3 loop
    select * into existing from rsvps where plan_id = p_plan_id and user_id = caller for update;
    if exists (select 1 from rsvps r where r.plan_id = p_plan_id and r.voter_name = clean_name
               and r.user_id is distinct from caller) then
      raise exception 'That participant name is already in use' using errcode = '42501';
    end if;
    if existing.id is null then
      begin
        insert into rsvps (plan_id, voter_name, coming, choice, participant_token_hash, transport, seats_available, user_id)
        values (p_plan_id, clean_name, p_coming, p_choice, p_participant_token_hash, p_transport, p_seats_available, caller);
        return;
      exception when unique_violation then
      end;
    else
      update rsvps set voter_name = clean_name, coming = p_coming, choice = p_choice,
        participant_token_hash = p_participant_token_hash,
        transport = p_transport, seats_available = p_seats_available
        where id = existing.id;
      return;
    end if;
  end loop;
  raise exception 'Busy, try again' using errcode = '40001';
end; $$;

create or replace function rate_plan(
  p_plan_id uuid, p_spot_id uuid, p_voter_name text, p_stars integer, p_again boolean, p_participant_token_hash text
) returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare
  existing ratings%rowtype;
  target plans%rowtype;
  clean_name text := clean_display_name(p_voter_name);
  caller uuid := auth.uid();
begin
  if caller is null or p_participant_token_hash is null
     or p_participant_token_hash !~ '^[0-9a-f]{64}$'
     or p_stars is null or p_stars not between 1 and 5 then
    raise exception 'Participant authorization required' using errcode = '42501';
  end if;
  if exists (
    select 1 from ratings r
    where r.plan_id = p_plan_id and r.participant_token_hash = p_participant_token_hash
      and r.user_id is distinct from caller
  ) then
    raise exception 'That participant identity belongs to someone else' using errcode = '42501';
  end if;
  if clean_name = '' then
    raise exception 'Enter a name before rating' using errcode = '22023';
  end if;

  select * into target from plans where id = p_plan_id;
  if target.id is null or target.status <> 'decided' then
    raise exception 'This plan has not been decided yet' using errcode = '22023';
  end if;
  if target.winner_spot_id is null or target.winner_spot_id <> p_spot_id then
    raise exception 'You can only rate the place the group chose' using errcode = '22023';
  end if;

  for attempt in 1..3 loop
    select * into existing from ratings where plan_id = p_plan_id and user_id = caller for update;
    if exists (select 1 from ratings r where r.plan_id = p_plan_id and r.voter_name = clean_name
               and r.user_id is distinct from caller) then
      raise exception 'That participant name is already in use' using errcode = '42501';
    end if;
    if existing.id is null then
      begin
        insert into ratings (plan_id, spot_id, voter_name, stars, again, participant_token_hash, user_id)
        values (p_plan_id, p_spot_id, clean_name, p_stars, p_again, p_participant_token_hash, caller);
        return;
      exception when unique_violation then
      end;
    else
      update ratings set voter_name = clean_name, spot_id = p_spot_id, stars = p_stars, again = p_again,
        participant_token_hash = p_participant_token_hash
        where id = existing.id;
      return;
    end if;
  end loop;
  raise exception 'Busy, try again' using errcode = '40001';
end; $$;

-- Who can call these: signed-in sessions. (064, below, refuses anonymous ones.)
revoke all on function cast_plan_vote(uuid, uuid, text, boolean, text, smallint, text) from public, anon, authenticated;
revoke all on function set_plan_rsvp(uuid, text, boolean, text, text, text, smallint) from public, anon, authenticated;
revoke all on function rate_plan(uuid, uuid, text, integer, boolean, text) from public, anon, authenticated;
grant execute on function cast_plan_vote(uuid, uuid, text, boolean, text, smallint, text) to authenticated;
grant execute on function set_plan_rsvp(uuid, text, boolean, text, text, text, smallint) to authenticated;
grant execute on function rate_plan(uuid, uuid, text, integer, boolean, text) to authenticated;

-- ── 4. visit-photos uploads: permanent accounts only ──────────────────────
-- Who: a permanent (non-anonymous) session, into its own uid folder. A guest
-- session costs nothing to mint, and each could store unlimited 8MB files; no
-- guest flow uploads (visit_photos rows already need a people profile).
drop policy if exists "upload own visit photos" on storage.objects;
create policy "upload own visit photos" on storage.objects for insert to authenticated
  with check (bucket_id = 'visit-photos' and public.is_permanent_user()
              and (storage.foldername(name))[1] = (select auth.uid())::text);

-- ── 5. visit_photos: no read without a session ────────────────────────────
-- Who: any signed-in session, same visibility rule as before (community, own,
-- or a friend's 'friends' photo). anon no longer reads rows (person_id,
-- storage_path) or files. The app only reads these signed in (lib/social.ts).
drop policy if exists "read permitted visit photos" on visit_photos;
create policy "read permitted visit photos" on visit_photos for select to authenticated using (
  visibility = 'community'
  or exists (select 1 from people owner where owner.id = person_id and owner.auth_user_id = (select auth.uid()))
  or (
    visibility = 'friends' and exists (
      select 1 from people owner
      join friendships f on f.person_id = owner.id
      join people viewer on viewer.id = f.friend_id
      where owner.id = person_id and viewer.auth_user_id = (select auth.uid())
    )
  )
);
drop policy if exists "read permitted visit photo files" on storage.objects;
create policy "read permitted visit photo files" on storage.objects for select to authenticated
  using (bucket_id = 'visit-photos' and exists (
    select 1 from public.visit_photos photo where photo.storage_path = name
  ));


-- 063: Google place ids. One spot per place (partial, nulls never collide),
-- and readable like every other public spot column (051's column grants).
-- See supabase/migration-063-google-place-ids.sql for the terms reasoning.
create unique index if not exists spots_google_place_id_key
  on public.spots (google_place_id) where google_place_id is not null;
grant select (google_place_id, places_synced_at) on public.spots to anon, authenticated;

-- 064: plan participants must hold a permanent account (owner decision
-- 2026-09-25). Anonymous sessions can no longer claim, vote, reply, rate,
-- unrate, leave, or read anything plan-scoped. Existing guest rows are kept
-- and inert. See supabase/migration-064-signed-in-participants.sql.
-- ── 1. Participant RPCs refuse anonymous sessions ─────────────────────────
-- Bodies are the current (056/061) versions verbatim plus one guard each.
-- create or replace keeps the signatures and ACLs; grants re-applied below.

create or replace function claim_plan_access(p_plan_id uuid)
returns boolean language plpgsql security definer
set search_path = public, pg_temp as $$
declare uid uuid := auth.uid();
begin
  -- 064: a permanent account is the price of taking part.
  if not is_permanent_user() then
    raise exception 'Sign in to join this plan' using errcode = '42501';
  end if;
  if uid is null then
    raise exception 'Authentication required' using errcode = '42501';
  end if;
  if not exists (select 1 from plans where id = p_plan_id) then return false; end if;
  insert into plan_access(plan_id, user_id) values (p_plan_id, uid)
  on conflict do nothing;
  return true;
end; $$;

create or replace function cast_plan_vote(
  p_plan_id uuid, p_spot_id uuid, p_voter_name text, p_value boolean,
  p_phase text, p_pool_number smallint, p_participant_token_hash text
) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  target plans%rowtype;
  clean_name text := clean_display_name(p_voter_name);
  caller uuid := auth.uid();
begin
  -- 064: a permanent account is the price of taking part.
  if not is_permanent_user() then
    raise exception 'Sign in to vote on this plan' using errcode = '42501';
  end if;
  if caller is null or p_participant_token_hash is null
     or p_participant_token_hash !~ '^[0-9a-f]{64}$' then
    raise exception 'Participant authorization required' using errcode = '42501';
  end if;
  if exists (
    select 1 from votes v
    where v.plan_id = p_plan_id and v.participant_token_hash = p_participant_token_hash
      and v.user_id is distinct from caller
  ) then
    raise exception 'That participant identity belongs to someone else' using errcode = '42501';
  end if;
  if clean_name = '' then
    raise exception 'Enter a name before voting' using errcode = '22023';
  end if;
  if p_phase is null or p_phase not in ('pool', 'final') or p_pool_number is null then
    raise exception 'Unsupported voting phase' using errcode = '22023';
  end if;

  select * into target from plans where id = p_plan_id;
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
  else
    delete from votes
      where plan_id = p_plan_id and user_id = caller
        and phase = p_phase and pool_number = p_pool_number;
  end if;

  return jsonb_build_object(
    'plan_id',     p_plan_id,
    'phase',       p_phase,
    'pool_number', p_pool_number,
    'spot_id',     case when p_value then p_spot_id else null end
  );
end; $$;

create or replace function set_plan_rsvp(
  p_plan_id uuid, p_voter_name text, p_coming boolean, p_choice text, p_participant_token_hash text,
  p_transport text default null, p_seats_available smallint default null
) returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare
  existing rsvps%rowtype;
  target plans%rowtype;
  clean_name text := clean_display_name(p_voter_name);
  caller uuid := auth.uid();
begin
  -- 064: a permanent account is the price of taking part.
  if not is_permanent_user() then
    raise exception 'Sign in to reply to this plan' using errcode = '42501';
  end if;
  if caller is null or p_participant_token_hash is null
     or p_participant_token_hash !~ '^[0-9a-f]{64}$'
     or p_choice is null or p_choice not in ('coming', 'maybe', 'no') then
    raise exception 'Participant authorization required' using errcode = '42501';
  end if;
  if exists (
    select 1 from rsvps r
    where r.plan_id = p_plan_id and r.participant_token_hash = p_participant_token_hash
      and r.user_id is distinct from caller
  ) then
    raise exception 'That participant identity belongs to someone else' using errcode = '42501';
  end if;
  if clean_name = '' then
    raise exception 'Enter a name before replying' using errcode = '22023';
  end if;
  if p_transport is not null and p_transport not in ('driving', 'need_ride', 'own_way') then
    raise exception 'Unsupported transport choice' using errcode = '22023';
  end if;
  if p_seats_available is not null and (p_transport is distinct from 'driving' or p_seats_available not between 0 and 8) then
    raise exception 'Seats only apply when driving, 0 to 8' using errcode = '22023';
  end if;

  select * into target from plans where id = p_plan_id;
  if target.id is null then
    raise exception 'That plan does not exist' using errcode = '22023';
  end if;

  -- The caller's one row, found by uid. A unique_violation on insert means a
  -- concurrent call won either key; the next pass re-reads and re-checks.
  -- Bounded, so a key collision the re-check cannot see fails instead of spinning.
  for attempt in 1..3 loop
    select * into existing from rsvps where plan_id = p_plan_id and user_id = caller for update;
    if exists (select 1 from rsvps r where r.plan_id = p_plan_id and r.voter_name = clean_name
               and r.user_id is distinct from caller) then
      raise exception 'That participant name is already in use' using errcode = '42501';
    end if;
    if existing.id is null then
      begin
        insert into rsvps (plan_id, voter_name, coming, choice, participant_token_hash, transport, seats_available, user_id)
        values (p_plan_id, clean_name, p_coming, p_choice, p_participant_token_hash, p_transport, p_seats_available, caller);
        return;
      exception when unique_violation then
      end;
    else
      update rsvps set voter_name = clean_name, coming = p_coming, choice = p_choice,
        participant_token_hash = p_participant_token_hash,
        transport = p_transport, seats_available = p_seats_available
        where id = existing.id;
      return;
    end if;
  end loop;
  raise exception 'Busy, try again' using errcode = '40001';
end; $$;

create or replace function rate_plan(
  p_plan_id uuid, p_spot_id uuid, p_voter_name text, p_stars integer, p_again boolean, p_participant_token_hash text
) returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare
  existing ratings%rowtype;
  target plans%rowtype;
  clean_name text := clean_display_name(p_voter_name);
  caller uuid := auth.uid();
begin
  -- 064: a permanent account is the price of taking part.
  if not is_permanent_user() then
    raise exception 'Sign in to rate this plan' using errcode = '42501';
  end if;
  if caller is null or p_participant_token_hash is null
     or p_participant_token_hash !~ '^[0-9a-f]{64}$'
     or p_stars is null or p_stars not between 1 and 5 then
    raise exception 'Participant authorization required' using errcode = '42501';
  end if;
  if exists (
    select 1 from ratings r
    where r.plan_id = p_plan_id and r.participant_token_hash = p_participant_token_hash
      and r.user_id is distinct from caller
  ) then
    raise exception 'That participant identity belongs to someone else' using errcode = '42501';
  end if;
  if clean_name = '' then
    raise exception 'Enter a name before rating' using errcode = '22023';
  end if;

  select * into target from plans where id = p_plan_id;
  if target.id is null or target.status <> 'decided' then
    raise exception 'This plan has not been decided yet' using errcode = '22023';
  end if;
  if target.winner_spot_id is null or target.winner_spot_id <> p_spot_id then
    raise exception 'You can only rate the place the group chose' using errcode = '22023';
  end if;

  for attempt in 1..3 loop
    select * into existing from ratings where plan_id = p_plan_id and user_id = caller for update;
    if exists (select 1 from ratings r where r.plan_id = p_plan_id and r.voter_name = clean_name
               and r.user_id is distinct from caller) then
      raise exception 'That participant name is already in use' using errcode = '42501';
    end if;
    if existing.id is null then
      begin
        insert into ratings (plan_id, spot_id, voter_name, stars, again, participant_token_hash, user_id)
        values (p_plan_id, p_spot_id, clean_name, p_stars, p_again, p_participant_token_hash, caller);
        return;
      exception when unique_violation then
      end;
    else
      update ratings set voter_name = clean_name, spot_id = p_spot_id, stars = p_stars, again = p_again,
        participant_token_hash = p_participant_token_hash
        where id = existing.id;
      return;
    end if;
  end loop;
  raise exception 'Busy, try again' using errcode = '40001';
end; $$;

create or replace function unrate_plan(p_plan_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  removed int;
begin
  -- 064: a permanent account is the price of taking part.
  if not is_permanent_user() then
    raise exception 'Sign in to change your rating' using errcode = '42501';
  end if;
  if auth.uid() is null then
    raise exception 'Participant authorization required' using errcode = '42501';
  end if;
  delete from ratings where plan_id = p_plan_id and user_id = auth.uid();
  get diagnostics removed = row_count;
  return jsonb_build_object('result', case when removed > 0 then 'removed' else 'not_rated' end);
end;
$$;

create or replace function leave_plan(p_plan_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  uid uuid := auth.uid();
  target plans%rowtype;
  leaver_name text;
begin
  -- 064: a permanent account is the price of taking part.
  if not is_permanent_user() then
    raise exception 'Sign in to leave this plan' using errcode = '42501';
  end if;
  if uid is null then
    raise exception 'Sign in required' using errcode = '42501';
  end if;

  select * into target from plans where id = p_plan_id for update;
  if target.id is null then
    return jsonb_build_object('result', 'not_found');
  end if;
  if target.created_by_user_id = uid then
    return jsonb_build_object('result', 'host_cannot_leave');
  end if;
  if not exists (select 1 from plan_access where plan_id = p_plan_id and user_id = uid) then
    return jsonb_build_object('result', 'not_member');
  end if;

  select voter_name into leaver_name from rsvps where plan_id = p_plan_id and user_id = uid;
  if leaver_name is not null and target.booking_owner = leaver_name and target.booked is not true then
    update plans set booking_owner = null where id = p_plan_id;
  end if;

  if target.status = 'open' then
    delete from votes where plan_id = p_plan_id and user_id = uid;
  end if;
  delete from rsvps where plan_id = p_plan_id and user_id = uid;
  if target.status <> 'open' then
    delete from ratings where plan_id = p_plan_id and user_id = uid;
  end if;
  delete from plan_access where plan_id = p_plan_id and user_id = uid;

  return jsonb_build_object('result', 'left');
end;
$$;

-- Who can call these: permanent signed-in accounts. The grant stays
-- `authenticated` (anonymous sessions carry that role too); the guard above
-- is what refuses them, with a readable 42501.
revoke all on function claim_plan_access(uuid) from public, anon, authenticated;
revoke all on function cast_plan_vote(uuid, uuid, text, boolean, text, smallint, text) from public, anon, authenticated;
revoke all on function set_plan_rsvp(uuid, text, boolean, text, text, text, smallint) from public, anon, authenticated;
revoke all on function rate_plan(uuid, uuid, text, integer, boolean, text) from public, anon, authenticated;
revoke all on function unrate_plan(uuid) from public, anon, authenticated;
revoke all on function leave_plan(uuid) from public, anon, authenticated;
grant execute on function claim_plan_access(uuid) to authenticated;
grant execute on function cast_plan_vote(uuid, uuid, text, boolean, text, smallint, text) to authenticated;
grant execute on function set_plan_rsvp(uuid, text, boolean, text, text, text, smallint) to authenticated;
grant execute on function rate_plan(uuid, uuid, text, integer, boolean, text) to authenticated;
grant execute on function unrate_plan(uuid) to authenticated;
grant execute on function leave_plan(uuid) to authenticated;

-- ── 2. Plan reads need a permanent account ────────────────────────────────
-- Who can now read: a permanent session with a plan_access row for that plan
-- (or, for plans, its creator). Anonymous sessions read nothing plan-scoped.
alter policy "read own plan access" on plan_access
  using ((select is_permanent_user()) and user_id = (select auth.uid()));

alter policy "read accessible plans" on plans using (
  (select is_permanent_user()) and (
    created_by_user_id = (select auth.uid()) or exists (
      select 1 from plan_access a where a.plan_id = plans.id and a.user_id = (select auth.uid())
    )
  )
);
alter policy "read accessible plan spots" on plan_spots using (
  (select is_permanent_user()) and exists (
    select 1 from plan_access a where a.plan_id = plan_spots.plan_id and a.user_id = (select auth.uid()))
);
alter policy "read accessible votes" on votes using (
  (select is_permanent_user()) and exists (
    select 1 from plan_access a where a.plan_id = votes.plan_id and a.user_id = (select auth.uid()))
);
alter policy "read accessible rsvps" on rsvps using (
  (select is_permanent_user()) and exists (
    select 1 from plan_access a where a.plan_id = rsvps.plan_id and a.user_id = (select auth.uid()))
);
alter policy "read accessible ratings" on ratings using (
  (select is_permanent_user()) and exists (
    select 1 from plan_access a where a.plan_id = ratings.plan_id and a.user_id = (select auth.uid()))
);

-- Who: any session still reads curated, community and its own spots; only a
-- permanent plan member additionally reads a custom spot through a plan.
alter policy "read permitted spots" on spots using (
  source = 'curated'
  or visibility = 'community'
  or created_by_user_id = (select auth.uid())
  or ((select is_permanent_user()) and exists (
    select 1 from plan_spots ps
    join plan_access a on a.plan_id = ps.plan_id
    where ps.spot_id = spots.id and a.user_id = (select auth.uid())
  ))
);

-- Who: permanent plan members receive/send presence on plan:<uuid>:presence.
alter policy "plan members receive presence" on realtime.messages using (
  realtime.messages.extension = 'presence'
  and (select realtime.topic()) ~ '^plan:[0-9a-f-]{36}:presence$'
  and (select public.is_permanent_user())
  and exists(select 1 from public.plan_access a where a.user_id=(select auth.uid())
    and a.plan_id=split_part((select realtime.topic()),':',2)::uuid)
);
alter policy "plan members send presence" on realtime.messages with check (
  realtime.messages.extension = 'presence'
  and (select realtime.topic()) ~ '^plan:[0-9a-f-]{36}:presence$'
  and (select public.is_permanent_user())
  and exists(select 1 from public.plan_access a where a.user_id=(select auth.uid())
    and a.plan_id=split_part((select realtime.topic()),':',2)::uuid)
);

-- Fail closed (security review of 064): only an explicit `"is_anonymous": false`
-- counts as permanent. The 020 version treated a missing or non-boolean claim
-- as permanent; Supabase Auth always sets the boolean, but a future access-token
-- hook or third-party auth that dropped it would have silently re-admitted guests.
create or replace function is_permanent_user()
returns boolean language sql stable set search_path = pg_catalog as $$
  select auth.uid() is not null and coalesce(auth.jwt()->'is_anonymous' = 'false'::jsonb, false)
$$;

-- 065: a spot other people depend on cannot be deleted (C5). Refused if it is
-- in any plan (open or decided) or in someone else's visits/lists/imports; the
-- deleter's own visits and list items still cascade. 23503 + readable hint;
-- the way out is visibility = 'private'. Kept verbatim in sync with
-- supabase/migration-065-protect-spots-in-plans.sql, which carries the reasoning.
create or replace function public.protect_spots_in_use()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  uid uuid := auth.uid();
begin
  if exists (select 1 from plan_spots x where x.spot_id = old.id)
     or exists (select 1 from votes x where x.spot_id = old.id)
     or exists (select 1 from ratings x where x.spot_id = old.id)
     or exists (select 1 from plans x where x.winner_spot_id = old.id) then
    raise exception 'This place is part of a plan, so it can''t be deleted.'
      using errcode = '23503',
            hint = 'Make it private instead: it leaves Discover, and plans that already use it keep working.';
  end if;

  if exists (select 1 from visits x where x.spot_id = old.id
               and not exists (select 1 from people p
                               where p.id = x.person_id and p.auth_user_id = uid))
     or exists (select 1 from place_collection_items x
                join place_collections c on c.id = x.collection_id
                where x.spot_id = old.id
                  and not exists (select 1 from people p
                                  where p.id = c.person_id and p.auth_user_id = uid))
     or exists (select 1 from place_imports x where x.resolved_spot_id = old.id
                  and not exists (select 1 from people p
                                  where p.id = x.person_id and p.auth_user_id = uid)) then
    raise exception 'Someone else has saved or visited this place, so it can''t be deleted.'
      using errcode = '23503',
            hint = 'Make it private instead: it leaves Discover, and their saved places keep working.';
  end if;

  return old;
end;
$$;

-- A trigger function cannot be called directly, but no client role needs
-- EXECUTE on it either (the 021/024 trap: revoke the named grants too).
revoke all on function public.protect_spots_in_use() from public, anon, authenticated;

drop trigger if exists spots_protect_in_use on spots;
create trigger spots_protect_in_use before delete on spots
  for each row execute function public.protect_spots_in_use();

-- Reverse-lookup indexes for the trigger above (security review of 065): each
-- reference check is by spot id, and these columns were only indexed as the
-- second key of a composite (or not at all), so every check was a seq scan.
create index if not exists plan_spots_spot_idx on plan_spots (spot_id);
create index if not exists votes_spot_idx on votes (spot_id);
create index if not exists plans_winner_spot_idx on plans (winner_spot_id) where winner_spot_id is not null;
create index if not exists place_imports_resolved_spot_idx on place_imports (resolved_spot_id) where resolved_spot_id is not null;
-- 068 (R18): 065's line here reused 012's unique-index name, so IF NOT EXISTS
-- skipped it; these are the reverse lookups it meant.
create index if not exists place_collection_items_spot_id_idx
  on place_collection_items (spot_id) where spot_id is not null;
create index if not exists place_collection_items_import_id_idx
  on place_collection_items (import_id) where import_id is not null;

-- 067: host and ballot identity -- one host rule (creator on any device; the
-- token only for creator-less legacy plans), R1 final round + tie-break, R7
-- names, no hash-ownership checks (R2/R13), booking_owner cleaned (R8), age-
-- gated joining (R6). Verbatim from migration-067-host-and-ballot-identity.sql.

-- The one host rule. A permanent account is required. It is the host when it
-- created the plan, on any device, with or without a token (B7). The host
-- token counts ONLY for a legacy plan with no recorded creator, so a token
-- left in a shared browser gives another account nothing (R14).
create or replace function plan_host_authorized(p_plan_id uuid, p_host_token text)
returns boolean language sql stable set search_path = public, extensions, pg_temp as $$
  select is_permanent_user() and exists (
    select 1 from plans p
    where p.id = p_plan_id and (
      p.created_by_user_id = auth.uid()
      or (p.created_by_user_id is null
          and p_host_token is not null and length(p_host_token) >= 32
          and exists (select 1 from plan_host_tokens t
                      where t.plan_id = p.id
                        and t.token_hash = encode(digest(p_host_token, 'sha256'), 'hex')))))
$$;
-- Internal: only the definer functions below call it.
revoke all on function plan_host_authorized(uuid, text) from public, anon, authenticated;

-- For the page: show host controls on any device the creator signs in on.
-- NULL for a legacy (creator-less) or unknown plan, so the client falls back
-- to its token (F6); false only when the plan has a creator and it isn't you.
create or replace function am_plan_host(p_plan_id uuid)
returns boolean language sql stable security definer set search_path = public, pg_temp as $$
  select case when p.created_by_user_id is null then null
              else is_permanent_user() and p.created_by_user_id = auth.uid() end
  from plans p where p.id = p_plan_id
$$;
revoke all on function am_plan_host(uuid) from public, anon, authenticated;
grant execute on function am_plan_host(uuid) to authenticated;

-- The age a member must be to take part in a plan: its category's gate and
-- every dealt spot's (R6). One definition for claim_plan_access and the F3
-- cleanup below.
create or replace function plan_required_age(p_plan_id uuid)
returns integer language sql stable set search_path = public, pg_temp as $$
  select greatest(category_min_age(p.category), coalesce(max(spot_required_age(s.category, s.minimum_age)), 0))
  from plans p
  left join plan_spots ps on ps.plan_id = p.id
  left join spots s on s.id = ps.spot_id
  where p.id = p_plan_id
  group by p.category
$$;
-- Internal: only definer functions and this migration call it.
revoke all on function plan_required_age(uuid) from public, anon, authenticated;

-- 062: plan share preview for link crawlers (WhatsApp unfurls). A keyless
-- Defined after plan_required_age, which its photo filter calls (102).
-- caller holding a plan id gets title, status, stage, deadline, the host's
-- first name, the spot count, the event time and -- only once decided -- the
-- winning spot's name and area, and (102) up to three credit-free venue photos. Nothing else. The v4 id is the capability;
-- see supabase/migration-062-plan-share-preview.sql for the full reasoning.
create or replace function public.plan_share_preview(p_plan_id uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select jsonb_build_object(
    'title', p.title,
    'status', p.status,
    'stage', p.stage,
    'deadline', p.deadline,
    'host_first_name', (
      select nullif(left(split_part(btrim(h.display_name), ' ', 1), 24), '')
      from public.people h
      where p.created_by_user_id is not null
        and h.auth_user_id = p.created_by_user_id
      limit 1
    ),
    'spot_count', (select count(*) from public.plan_spots s where s.plan_id = p.id),
    'event_time', p.event_time,
    'winner_name', w.name,
    'winner_area', w.area,
    -- 102
    'photos', coalesce((
      select jsonb_agg(ph.photo_url order by ph.rank)
      from (
        select s.photo_url,
               row_number() over (order by (p.status = 'decided' and s.id = p.winner_spot_id) desc, ps.pool_number, s.id) as rank
        from public.plan_spots ps
        join public.spots s on s.id = ps.spot_id
        where ps.plan_id = p.id
          and s.source = 'curated'
          and s.photo_source = 'venue_site'
          and s.photo_url like '/venues/%'
          -- An 18+/21+ plan shows no shortlist photos: a link holder too
          -- young to join (claim_plan_access refuses them) sees text only.
          and public.plan_required_age(p.id) < 18
      ) ph
      where ph.rank <= 3
    ), '[]'::jsonb)
  )
  from public.plans p
  left join lateral (
    select nullif(left(btrim(s.name), 80), '') as name,
           nullif(left(btrim(s.area), 40), '') as area
    from public.spots s
    where p.status = 'decided' and s.id = p.winner_spot_id
  ) w on true
  where p_plan_id is not null and p.id = p_plan_id
$$;
revoke all on function public.plan_share_preview(uuid) from public, anon, authenticated;
grant execute on function public.plan_share_preview(uuid) to anon, authenticated;

create or replace function execute_plan_command(
  p_plan_id uuid,
  p_host_token text,
  p_command text,
  p_patch jsonb default '{}'::jsonb
) returns jsonb
language plpgsql
security definer
set search_path = public, extensions, pg_temp
as $$
declare
  target plans%rowtype;
  finalists uuid[] := '{}';
  winner uuid;
begin
  select * into target from plans where id = p_plan_id for update;
  -- 067 (B7/R14): the one host rule (plan_host_authorized). It had no
  -- creator binding before, so a leftover token worked for any account.
  if target.id is null or not plan_host_authorized(p_plan_id, p_host_token) then
    raise exception 'Host authorization required' using errcode = '42501';
  end if;

  if p_command = 'advance' then
    -- 067 (F5): already advanced or decided -- e.g. the host's other device
    -- got there first. Same answer as the first call, not an error.
    if target.status <> 'open' or target.stage in ('final', 'decided') then
      select coalesce(array_agg(spot_id order by pool_number), '{}') into finalists
        from plan_spots where plan_id = p_plan_id and advanced;
      return jsonb_build_object('plan', to_jsonb(target) - 'created_by_user_id',
        'winner_spot_id', target.winner_spot_id, 'finalists', finalists);
    end if;
    if target.stage <> 'pool' then
      raise exception 'This plan is not ready to advance';
    end if;

    with ranked as (
      select ps.pool_number, ps.spot_id,
        count(v.id) filter (where v.value) as yes_count
      from plan_spots ps
      left join votes v on v.plan_id = ps.plan_id
        and v.spot_id = ps.spot_id
        and v.phase = 'pool'
        and v.pool_number = ps.pool_number
      where ps.plan_id = p_plan_id
      group by ps.pool_number, ps.spot_id
    ), picked as (
      select distinct on (pool_number) pool_number, spot_id
      from ranked
      -- 067 (F4): a tie, or a pool nobody voted in, goes to a per-plan hash --
      -- stable within the plan, but not the same catalogue venues every time.
      order by pool_number, yes_count desc, md5(p_plan_id::text || spot_id::text)
    )
    select coalesce(array_agg(spot_id order by pool_number), '{}') into finalists from picked;

    if cardinality(finalists) <> target.pool_count then
      raise exception 'Every pool needs a candidate';
    end if;
    update plan_spots set advanced = spot_id = any(finalists) where plan_id = p_plan_id;
    -- 067 (R1): the final round gets real time to vote; advancing at the
    -- deadline used to leave it none. A plan with no deadline keeps none.
    update plans set stage = 'final',
      deadline = case when deadline is null then null else greatest(deadline, now() + interval '1 hour') end
    where id = p_plan_id;

  elsif p_command = 'decide' then
    -- 067 (F5): already decided: return it, as for advance above.
    if target.status = 'decided' then
      select coalesce(array_agg(spot_id order by pool_number), '{}') into finalists
        from plan_spots where plan_id = p_plan_id and advanced;
      return jsonb_build_object('plan', to_jsonb(target) - 'created_by_user_id',
        'winner_spot_id', target.winner_spot_id, 'finalists', finalists);
    end if;
    if target.status <> 'open' or target.stage <> 'final' then
      raise exception 'This plan is not ready to decide';
    end if;

    -- 067 (R1): a final-round tie, including no final votes at all, goes to
    -- the finalist its own pool round liked most, then to the earlier round.
    -- Finalists come one per pool, so the lowest uuid never decides.
    with ranked as (
      select ps.spot_id, ps.pool_number,
        count(v.id) filter (where v.value and v.phase = 'final' and v.pool_number = 0) as yes_count,
        count(v.id) filter (where v.value and v.phase = 'pool' and v.pool_number = ps.pool_number) as pool_yes
      from plan_spots ps
      left join votes v on v.plan_id = ps.plan_id and v.spot_id = ps.spot_id
      where ps.plan_id = p_plan_id and ps.advanced
      group by ps.spot_id, ps.pool_number
    )
    select spot_id into winner from ranked
      order by yes_count desc, pool_yes desc, pool_number, spot_id limit 1;
    if winner is null then raise exception 'The final shortlist needs a vote'; end if;
    update plans set status = 'decided', stage = 'decided', winner_spot_id = winner where id = p_plan_id;

  elsif p_command = 'patch' then
    update plans set
      event_time = case when p_patch ? 'event_time' then nullif(p_patch->>'event_time', '')::timestamptz else event_time end,
      booking_owner = case when p_patch ? 'booking_owner' then nullif(clean_app_text(p_patch->>'booking_owner', 80), '') else booking_owner end,
      booked = case when p_patch ? 'booked' then (p_patch->>'booked')::boolean else booked end
    where id = p_plan_id;
  else
    raise exception 'Unsupported plan command';
  end if;

  select * into target from plans where id = p_plan_id;
  return jsonb_build_object('plan', to_jsonb(target) - 'created_by_user_id', 'winner_spot_id', target.winner_spot_id, 'finalists', finalists);
end;
$$;
revoke all on function execute_plan_command(uuid, text, text, jsonb) from public, anon, authenticated;
grant execute on function execute_plan_command(uuid, text, text, jsonb) to authenticated;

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

  if target.status <> 'open' or target.stage <> 'pool'
     or exists (select 1 from votes where plan_id = p_plan_id) then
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

create or replace function reopen_plan(
  p_plan_id uuid,
  p_host_token text,
  p_deadline timestamptz default null
) returns jsonb
language plpgsql
security definer
set search_path = public, extensions, pg_temp
as $$
declare
  target plans%rowtype;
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

  if target.status <> 'decided' then
    return jsonb_build_object('result', 'not_decided');
  end if;
  -- Direct plans insert their single spot with advanced = true: fewer than two
  -- advanced finalists means there is nothing to re-vote on.
  if (select count(*) from plan_spots where plan_id = p_plan_id and advanced) < 2 then
    return jsonb_build_object('result', 'no_rounds');
  end if;
  if target.booked is true then
    return jsonb_build_object('result', 'booked');
  end if;
  if exists (select 1 from ratings where plan_id = p_plan_id)
     or exists (select 1 from visits where plan_id = p_plan_id) then
    return jsonb_build_object('result', 'already_happened');
  end if;
  if p_deadline is not null and (p_deadline <= now() or p_deadline > now() + interval '1 year') then
    return jsonb_build_object('result', 'invalid_deadline');
  end if;

  delete from votes v
  where v.plan_id = p_plan_id and v.user_id is not null
    and not exists (select 1 from plan_access a where a.plan_id = p_plan_id and a.user_id = v.user_id);

  update plans set
    status = 'open',
    stage = 'final',
    winner_spot_id = null,
    deadline = p_deadline,
    reopened_at = now()
  where id = p_plan_id;

  insert into security_events (event_type, outcome, actor_user_id, metadata)
  values ('plan_command', 'success', auth.uid(),
    jsonb_build_object('command', 'reopen', 'plan_id', p_plan_id));

  return jsonb_build_object('result', 'reopened', 'deadline', p_deadline);
end;
$$;
revoke all on function reopen_plan(uuid, text, timestamptz) from public, anon, authenticated;
grant execute on function reopen_plan(uuid, text, timestamptz) to authenticated;

create or replace function delete_plan(p_plan_id uuid, p_host_token text)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions, pg_temp
as $$
declare
  target plans%rowtype;
  participants int;
begin
  -- Same permanent-account gate as create_secure_plan: the route refuses
  -- anonymous sessions, and this holds for a direct PostgREST call too.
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

  if target.status <> 'open' then
    return jsonb_build_object('result', 'already_decided');
  end if;

  select count(distinct who) into participants from (
    select coalesce(user_id::text, participant_token_hash, voter_name) as who from votes where plan_id = p_plan_id
    union
    select coalesce(user_id::text, participant_token_hash, voter_name) from rsvps where plan_id = p_plan_id
  ) p;

  delete from plans where id = p_plan_id;

  insert into security_events (event_type, outcome, actor_user_id, metadata)
  values ('plan_command', 'success', auth.uid(),
    jsonb_build_object('command', 'delete', 'plan_id', p_plan_id, 'participants', participants));

  return jsonb_build_object('result', 'deleted', 'participants', participants);
end;
$$;
revoke all on function delete_plan(uuid, text) from public, anon, authenticated;
grant execute on function delete_plan(uuid, text) to authenticated;

-- 067 (R2/R13): the hash was the only thing this unique index keyed on; a
-- squatted row here still blocked the victim's own vote. One vote per account
-- per round stays enforced by votes_user_round_key (061).
drop index if exists votes_participant_round_key;
-- 067 (F2): a name is a label, not a key. One row per account stays enforced
-- by rsvps_user_key / ratings_user_key (061).
alter table rsvps drop constraint if exists rsvps_plan_id_voter_name_key;
alter table ratings drop constraint if exists ratings_plan_id_voter_name_key;

create or replace function cast_plan_vote(
  p_plan_id uuid, p_spot_id uuid, p_voter_name text, p_value boolean,
  p_phase text, p_pool_number smallint, p_participant_token_hash text
) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  target plans%rowtype;
  -- 067 (F2): a label only -- the caller's own profile name; p_voter_name only without one.
  clean_name text := clean_display_name(coalesce(
    (select pe.display_name from people pe where pe.auth_user_id = auth.uid()), p_voter_name));
  caller uuid := auth.uid();
begin
  -- 064: a permanent account is the price of taking part.
  if not is_permanent_user() then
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

  select * into target from plans where id = p_plan_id;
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
  else
    delete from votes
      where plan_id = p_plan_id and user_id = caller
        and phase = p_phase and pool_number = p_pool_number;
  end if;

  return jsonb_build_object(
    'plan_id',     p_plan_id,
    'phase',       p_phase,
    'pool_number', p_pool_number,
    'spot_id',     case when p_value then p_spot_id else null end
  );
end; $$;
revoke all on function cast_plan_vote(uuid, uuid, text, boolean, text, smallint, text) from public, anon, authenticated;
grant execute on function cast_plan_vote(uuid, uuid, text, boolean, text, smallint, text) to authenticated;

create or replace function set_plan_rsvp(
  p_plan_id uuid, p_voter_name text, p_coming boolean, p_choice text, p_participant_token_hash text,
  p_transport text default null, p_seats_available smallint default null
) returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare
  existing rsvps%rowtype;
  target plans%rowtype;
  -- 067 (F2): a label only -- the caller's own profile name; p_voter_name only without one.
  clean_name text := clean_display_name(coalesce(
    (select pe.display_name from people pe where pe.auth_user_id = auth.uid()), p_voter_name));
  caller uuid := auth.uid();
begin
  -- 064: a permanent account is the price of taking part.
  if not is_permanent_user() then
    raise exception 'Sign in to reply to this plan' using errcode = '42501';
  end if;
  if caller is null or p_participant_token_hash is null
     or p_participant_token_hash !~ '^[0-9a-f]{64}$'
     or p_choice is null or p_choice not in ('coming', 'maybe', 'no') then
    raise exception 'Participant authorization required' using errcode = '42501';
  end if;
  -- 067 (R2/R13): no hash-ownership check; identity is auth.uid().
  if clean_name = '' then
    raise exception 'Enter a name before replying' using errcode = '22023';
  end if;
  if p_transport is not null and p_transport not in ('driving', 'need_ride', 'own_way') then
    raise exception 'Unsupported transport choice' using errcode = '22023';
  end if;
  if p_seats_available is not null and (p_transport is distinct from 'driving' or p_seats_available not between 0 and 8) then
    raise exception 'Seats only apply when driving, 0 to 8' using errcode = '22023';
  end if;

  select * into target from plans where id = p_plan_id;
  if target.id is null then
    raise exception 'That plan does not exist' using errcode = '22023';
  end if;

  -- The caller's one row, found by uid. A unique_violation on insert means a
  -- concurrent call won either key; the next pass re-reads and re-checks.
  -- Bounded, so a key collision the re-check cannot see fails instead of spinning.
  for attempt in 1..3 loop
    select * into existing from rsvps where plan_id = p_plan_id and user_id = caller for update;
    -- 067 (F2): no name-in-use refusal; the name is a label.
    if existing.id is null then
      begin
        insert into rsvps (plan_id, voter_name, coming, choice, participant_token_hash, transport, seats_available, user_id)
        values (p_plan_id, clean_name, p_coming, p_choice, p_participant_token_hash, p_transport, p_seats_available, caller);
        return;
      exception when unique_violation then
      end;
    else
      update rsvps set voter_name = clean_name, coming = p_coming, choice = p_choice,
        participant_token_hash = p_participant_token_hash,
        transport = p_transport, seats_available = p_seats_available
        where id = existing.id;
      return;
    end if;
  end loop;
  raise exception 'Busy, try again' using errcode = '40001';
end; $$;
revoke all on function set_plan_rsvp(uuid, text, boolean, text, text, text, smallint) from public, anon, authenticated;
grant execute on function set_plan_rsvp(uuid, text, boolean, text, text, text, smallint) to authenticated;

create or replace function rate_plan(
  p_plan_id uuid, p_spot_id uuid, p_voter_name text, p_stars integer, p_again boolean, p_participant_token_hash text
) returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare
  existing ratings%rowtype;
  target plans%rowtype;
  -- 067 (F2): a label only -- the caller's own profile name; p_voter_name only without one.
  clean_name text := clean_display_name(coalesce(
    (select pe.display_name from people pe where pe.auth_user_id = auth.uid()), p_voter_name));
  caller uuid := auth.uid();
begin
  -- 064: a permanent account is the price of taking part.
  if not is_permanent_user() then
    raise exception 'Sign in to rate this plan' using errcode = '42501';
  end if;
  if caller is null or p_participant_token_hash is null
     or p_participant_token_hash !~ '^[0-9a-f]{64}$'
     or p_stars is null or p_stars not between 1 and 5 then
    raise exception 'Participant authorization required' using errcode = '42501';
  end if;
  -- 067 (R2/R13): no hash-ownership check; identity is auth.uid().
  if clean_name = '' then
    raise exception 'Enter a name before rating' using errcode = '22023';
  end if;

  select * into target from plans where id = p_plan_id;
  if target.id is null or target.status <> 'decided' then
    raise exception 'This plan has not been decided yet' using errcode = '22023';
  end if;
  if target.winner_spot_id is null or target.winner_spot_id <> p_spot_id then
    raise exception 'You can only rate the place the group chose' using errcode = '22023';
  end if;

  for attempt in 1..3 loop
    select * into existing from ratings where plan_id = p_plan_id and user_id = caller for update;
    -- 067 (F2): no name-in-use refusal; the name is a label.
    if existing.id is null then
      begin
        insert into ratings (plan_id, spot_id, voter_name, stars, again, participant_token_hash, user_id)
        values (p_plan_id, p_spot_id, clean_name, p_stars, p_again, p_participant_token_hash, caller);
        return;
      exception when unique_violation then
      end;
    else
      update ratings set voter_name = clean_name, spot_id = p_spot_id, stars = p_stars, again = p_again,
        participant_token_hash = p_participant_token_hash
        where id = existing.id;
      return;
    end if;
  end loop;
  raise exception 'Busy, try again' using errcode = '40001';
end; $$;
revoke all on function rate_plan(uuid, uuid, text, integer, boolean, text) from public, anon, authenticated;
grant execute on function rate_plan(uuid, uuid, text, integer, boolean, text) to authenticated;

create or replace function claim_plan_access(p_plan_id uuid)
returns boolean language plpgsql security definer
set search_path = public, pg_temp as $$
declare
  uid uuid := auth.uid();
  required_age integer;
  age_value integer;
begin
  -- 064: a permanent account is the price of taking part.
  if not is_permanent_user() then
    raise exception 'Sign in to join this plan' using errcode = '42501';
  end if;
  if uid is null then
    raise exception 'Authentication required' using errcode = '42501';
  end if;
  if not exists (select 1 from plans where id = p_plan_id) then return false; end if;
  -- 067 (R6): a joiner meets the same age gate the host met at creation: the
  -- plan's category and every dealt spot. Raised, not false (false means no
  -- such plan); the messages are shown verbatim.
  required_age := plan_required_age(p_plan_id);
  age_value := current_member_age();
  if age_value is null then
    raise exception 'Add your date of birth to join this plan.' using errcode = '42501';
  end if;
  if age_value < required_age then
    raise exception 'This plan is for ages % and up.', required_age using errcode = '42501';
  end if;
  insert into plan_access(plan_id, user_id) values (p_plan_id, uid)
  on conflict do nothing;
  return true;
end; $$;
revoke all on function claim_plan_access(uuid) from public, anon, authenticated;
grant execute on function claim_plan_access(uuid) to authenticated;

-- 067 (F2): the caller's own rows on a plan, by id, so the client finds
-- "mine" by account instead of by name. Members only.
create or replace function my_plan_rows(p_plan_id uuid)
returns jsonb language plpgsql stable security definer set search_path = public, pg_temp as $$
declare uid uuid := auth.uid();
begin
  if uid is null or not exists (select 1 from plan_access where plan_id = p_plan_id and user_id = uid) then
    raise exception 'Plan access required' using errcode = '42501';
  end if;
  return jsonb_build_object(
    'votes', coalesce((select jsonb_agg(jsonb_build_object('id', v.id, 'phase', v.phase,
                         'pool_number', v.pool_number, 'spot_id', v.spot_id) order by v.phase, v.pool_number)
                       from votes v where v.plan_id = p_plan_id and v.user_id = uid), '[]'::jsonb),
    'rsvp_id', (select r.id from rsvps r where r.plan_id = p_plan_id and r.user_id = uid),
    'rating_id', (select r.id from ratings r where r.plan_id = p_plan_id and r.user_id = uid));
end; $$;
revoke all on function my_plan_rows(uuid) from public, anon, authenticated;
grant execute on function my_plan_rows(uuid) to authenticated;

-- 067 (F3): one-off. Access granted before the gate existed is held to it
-- too: a non-creator member without a date of birth, or younger than the
-- plan requires, loses plan_access (and with it every participant RPC).
-- Their past votes/RSVPs/ratings stay, inert. Re-running removes nothing new
-- unless someone joined around the gate.
delete from plan_access pa
using plans p
where p.id = pa.plan_id
  and pa.user_id is distinct from p.created_by_user_id
  and coalesce((select extract(year from age(current_date, m.date_of_birth))::integer
                from member_ages m where m.user_id = pa.user_id), -1)
      < plan_required_age(p.id);

-- 068: data hygiene -- custom spots carry no links/photos and bounded text
-- (R4), 'friends' visit photos correlated to the owner (R9), a per-account
-- visit-photo cap enforced by a trigger (C1/F1). From migration-068-data-hygiene.sql.

alter table spots drop constraint if exists spots_custom_no_links;
alter table spots add constraint spots_custom_no_links check (
  source = 'curated'
  or (booking_url is null and photo_url is null and photo_source is null and photo_attribution is null)
);

alter table spots drop constraint if exists spots_custom_text_caps;
alter table spots add constraint spots_custom_text_caps check (
  source = 'curated' or (
    char_length(name) <= 80 and char_length(area) <= 80 and char_length(cuisine) <= 40
    and char_length(open_till) <= 20 and char_length(vibe) <= 280
    and coalesce(char_length(description), 0) <= 280 and coalesce(char_length(address), 0) <= 300
  )
);

-- Owners type these fields, and a direct insert skips the form: a CR or a
-- bidi override (U+202E) in a name reached every screen that shows it. Cleaned
-- as participant names are (clean_app_text: control characters and bidi marks
-- out, trimmed), but capped at the value's own length on purpose: over-long
-- text is still refused by spots_custom_text_caps, never silently cut. An
-- optional field that cleans to nothing becomes null; a name can't.
-- clean_app_text (020) also drops the invisible characters it missed: U+061C
-- (the one bidi mark not listed; it reorders like U+200F), U+200B, U+2060 and
-- U+FEFF. ZWNJ/ZWJ stay: Persian text and emoji need them. No index or CHECK
-- uses it, so every caller simply gets stricter.
create or replace function clean_app_text(value text, maximum integer)
returns text language sql immutable set search_path = pg_catalog as $$
  select left(trim(regexp_replace(translate(coalesce(value, ''),
    chr(8206)||chr(8207)||chr(8234)||chr(8235)||chr(8236)||chr(8237)||chr(8238)||chr(8294)||chr(8295)||chr(8296)||chr(8297)
    ||chr(1564)||chr(8203)||chr(8288)||chr(65279),
    ''), '[[:cntrl:]]', '', 'g')), maximum)
$$;

create or replace function sanitize_custom_spot_text()
returns trigger language plpgsql set search_path = public, pg_temp as $$
begin
  if new.source <> 'curated' then
    new.name := clean_app_text(new.name, char_length(new.name));
    -- clean_display_name's wider invisible set decides "empty" (it caps at 40,
    -- so it only judges): a name of zero-width or no-break spaces is none.
    if coalesce(clean_display_name(new.name), '') = '' then
      raise exception 'A place name is required' using errcode = '22023';
    end if;
    new.area := clean_app_text(new.area, char_length(new.area));
    new.cuisine := clean_app_text(new.cuisine, char_length(new.cuisine));
    new.open_till := clean_app_text(new.open_till, char_length(new.open_till));
    new.vibe := clean_app_text(new.vibe, char_length(new.vibe));
    new.description := nullif(clean_app_text(new.description, char_length(new.description)), '');
    new.address := nullif(clean_app_text(new.address, char_length(new.address)), '');
  end if;
  return new;
end; $$;
revoke all on function sanitize_custom_spot_text() from public, anon, authenticated;
drop trigger if exists spots_sanitize_custom_text on spots;
create trigger spots_sanitize_custom_text before insert or update on spots
  for each row execute function sanitize_custom_spot_text();
-- Rows written before the trigger: an update runs each through it once. A
-- name that cleans to nothing would make that update raise and stop the
-- whole migration, so it gets a visible placeholder first.
update spots set name = 'Unnamed place'
where source <> 'curated' and coalesce(clean_display_name(name), '') = '';
update spots set name = name where source <> 'curated';

-- ── R9: a 'friends' photo is visible to the owner's friends ────────────────
-- The old branch's unqualified person_id bound to friendships.person_id, so
-- it asked whether the viewer was anyone's friend of themselves: always
-- false today, and one widened friendships policy from leaking every
-- 'friends' photo. Now the same shape as "read permitted visits". Friendships
-- are stored both ways (friendships_mirror_ins), so the viewer's own row
-- proves it. The community and own-photo branches are unchanged.
drop policy if exists "read permitted visit photos" on visit_photos;
create policy "read permitted visit photos" on visit_photos for select to authenticated using (
  visibility = 'community'
  or exists (select 1 from people owner where owner.id = person_id and owner.auth_user_id = (select auth.uid()))
  or (
    visibility = 'friends' and exists (
      select 1 from friendships f
      where f.person_id = (select auth.uid()) and f.friend_id = visit_photos.person_id
    )
  )
);

-- ── C1 + F1: a per-account cap on visit-photo files ───────────────────────
-- Every visit-photos file must sit in its owner's folder (<uid>/...), on
-- insert and on move (confirmation pass follow-up).
--
-- Nothing bounded how much one account could put in visit-photos. Per
-- account: 200 files AND 500 MB, far above real use, counted over every file
-- the account owns -- orphans with no visit_photos row included, so they
-- stay bounded too.
--
-- Enforced by a trigger on the row write that actually lands, not by an RLS
-- policy: Storage checks RLS in a probe transaction it rolls back, then
-- writes the real row as a superuser (no RLS), so a parallel burst of
-- uploads all passed a policy check (confirmation pass on F1). A BEFORE
-- trigger fires on both writes; when the real one raises, Storage deletes the
-- uploaded file. The advisory lock per owner serialises concurrent uploads,
-- so a burst cannot overshoot. A file's own size is counted when its row
-- carries it (the real write does).
--
-- Permission, checked before choosing this: CREATE TRIGGER needs the TRIGGER
-- privilege, not ownership, and Storage's own schema migration grants ALL on
-- storage tables to postgres (supabase/storage
-- migrations/tenant/0002-storage-schema.sql: "alter default privileges in
-- schema storage grant all on tables to postgres, ..."). CREATE POLICY needs
-- ownership, which hosted projects no longer give postgres (supabase#41126),
-- hence no policy here. Before applying live, confirm:
--   select has_table_privilege('postgres', 'storage.objects', 'TRIGGER');  -- t
--
-- No SQL purge of orphan files: deleting a storage.objects row does not
-- delete the file (Supabase storage schema docs: it stays in S3 and billed),
-- and it would free the owner's quota for more. Files are removed through the
-- Storage API, as delete_my_account (060) does.
create or replace function enforce_visit_photo_quota()
returns trigger language plpgsql security definer set search_path = public, pg_temp as $$
declare
  files bigint;
  bytes bigint;
begin
  if new.bucket_id is distinct from 'visit-photos' then
    return new;
  end if;
  -- A visit photo lives in its owner's own folder, on insert and on every
  -- move: "manage own visit photo files" (UPDATE) has no folder check, and a
  -- policy can't be changed without owning the table on hosted projects.
  if new.owner_id is null or (storage.foldername(new.name))[1] is distinct from new.owner_id then
    raise exception 'Visit photos belong in your own folder' using errcode = '42501';
  end if;
  perform pg_advisory_xact_lock(hashtext('visit-photos/' || new.owner_id));
  select count(*), coalesce(sum((o.metadata->>'size')::bigint), 0) into files, bytes
    from storage.objects o
    where o.bucket_id = 'visit-photos' and o.owner_id = new.owner_id and o.id <> new.id;
  if files + 1 > 200 or bytes + coalesce((new.metadata->>'size')::bigint, 0) > 500 * 1024 * 1024 then
    raise exception 'Photo storage limit reached for this account' using errcode = '42501';
  end if;
  return new;
end; $$;
-- A trigger function is never called directly; it fires without EXECUTE.
revoke all on function enforce_visit_photo_quota() from public, anon, authenticated;

-- create or replace (not drop + create): dropping a trigger needs ownership.
create or replace trigger visit_photo_quota
  before insert or update on storage.objects
  for each row execute function public.enforce_visit_photo_quota();

-- 069: plan lifecycle -- see migration-069-plan-lifecycle.sql (P4 expire_plan,
-- booking_owner by identity, P11 rating after the outing, seat_key, P15 cancel).

-- ── booking_owner by identity ─────────────────────────────────────────────────
-- plans.booking_owner stays the label everyone reads; this records which
-- account claimed it. A side table, not a plans column: plans rows are sent
-- whole over Realtime, and user ids are not client-readable (049). RLS on,
-- no policies, no client grants -- only definer functions touch it. One row
-- per plan, so member claim/release RPCs later are an upsert/delete.
create table if not exists plan_booking_owners (
  plan_id uuid primary key references plans(id) on delete cascade,
  user_id uuid references auth.users(id) on delete set null
);
alter table plan_booking_owners enable row level security;
revoke all on plan_booking_owners from anon, authenticated;
-- Claims made before 069: only the host could set booking_owner (a host
-- command), so the host is the account behind every existing one.
insert into plan_booking_owners (plan_id, user_id)
select id, created_by_user_id from plans
where booking_owner is not null and created_by_user_id is not null
on conflict (plan_id) do nothing;

-- ── P4: deadlines fire without the host ────────────────────────────────────

create or replace function plan_transition(p_plan_id uuid, p_command text)
returns jsonb language plpgsql security definer set search_path = public, extensions, pg_temp as $$
declare
  target plans%rowtype;
  finalists uuid[] := '{}';
  winner uuid;
begin
  select * into target from plans where id = p_plan_id for update;
  if target.id is null then
    raise exception 'That plan does not exist' using errcode = '22023';
  end if;

  if p_command = 'advance' then
    -- 067 (F5): already advanced or decided -- e.g. the host's other device
    -- got there first. Same answer as the first call, not an error.
    if target.status <> 'open' or target.stage in ('final', 'decided') then
      select coalesce(array_agg(spot_id order by pool_number), '{}') into finalists
        from plan_spots where plan_id = p_plan_id and advanced;
      return jsonb_build_object('plan', to_jsonb(target) - 'created_by_user_id',
        'winner_spot_id', target.winner_spot_id, 'finalists', finalists);
    end if;
    if target.stage <> 'pool' then
      raise exception 'This plan is not ready to advance';
    end if;

    with ranked as (
      select ps.pool_number, ps.spot_id,
        count(v.id) filter (where v.value) as yes_count
      from plan_spots ps
      left join votes v on v.plan_id = ps.plan_id
        and v.spot_id = ps.spot_id
        and v.phase = 'pool'
        and v.pool_number = ps.pool_number
      where ps.plan_id = p_plan_id
      group by ps.pool_number, ps.spot_id
    ), picked as (
      select distinct on (pool_number) pool_number, spot_id
      from ranked
      -- 067 (F4): a tie, or a pool nobody voted in, goes to a per-plan hash --
      -- stable within the plan, but not the same catalogue venues every time.
      order by pool_number, yes_count desc, md5(p_plan_id::text || spot_id::text)
    )
    select coalesce(array_agg(spot_id order by pool_number), '{}') into finalists from picked;

    if cardinality(finalists) <> target.pool_count then
      raise exception 'Every pool needs a candidate';
    end if;
    update plan_spots set advanced = spot_id = any(finalists) where plan_id = p_plan_id;
    -- 067 (R1): the final round gets real time to vote; advancing at the
    -- deadline used to leave it none. A plan with no deadline keeps none.
    update plans set stage = 'final',
      deadline = case when deadline is null then null else greatest(deadline, now() + interval '1 hour') end
    where id = p_plan_id;

  elsif p_command = 'decide' then
    -- 067 (F5): already decided: return it, as for advance above.
    if target.status = 'decided' then
      select coalesce(array_agg(spot_id order by pool_number), '{}') into finalists
        from plan_spots where plan_id = p_plan_id and advanced;
      return jsonb_build_object('plan', to_jsonb(target) - 'created_by_user_id',
        'winner_spot_id', target.winner_spot_id, 'finalists', finalists);
    end if;
    if target.status <> 'open' or target.stage <> 'final' then
      raise exception 'This plan is not ready to decide';
    end if;

    -- 067 (R1): a final-round tie, including no final votes at all, goes to
    -- the finalist its own pool round liked most, then to the earlier round.
    -- Finalists come one per pool, so the lowest uuid never decides.
    with ranked as (
      select ps.spot_id, ps.pool_number,
        count(v.id) filter (where v.value and v.phase = 'final' and v.pool_number = 0) as yes_count,
        count(v.id) filter (where v.value and v.phase = 'pool' and v.pool_number = ps.pool_number) as pool_yes
      from plan_spots ps
      left join votes v on v.plan_id = ps.plan_id and v.spot_id = ps.spot_id
      where ps.plan_id = p_plan_id and ps.advanced
      group by ps.spot_id, ps.pool_number
    )
    select spot_id into winner from ranked
      order by yes_count desc, pool_yes desc, pool_number, spot_id limit 1;
    if winner is null then raise exception 'The final shortlist needs a vote'; end if;
    update plans set status = 'decided', stage = 'decided', winner_spot_id = winner where id = p_plan_id;
  else
    raise exception 'Unsupported plan command';
  end if;

  select * into target from plans where id = p_plan_id;
  return jsonb_build_object('plan', to_jsonb(target) - 'created_by_user_id', 'winner_spot_id', target.winner_spot_id, 'finalists', finalists);
end;
$$;
-- Internal: execute_plan_command (host) and expire_plan (any member, only once
-- the deadline has passed) are its only callers.
revoke all on function plan_transition(uuid, text) from public, anon, authenticated;

create or replace function execute_plan_command(
  p_plan_id uuid,
  p_host_token text,
  p_command text,
  p_patch jsonb default '{}'::jsonb
) returns jsonb
language plpgsql
security definer
set search_path = public, extensions, pg_temp
as $$
declare
  target plans%rowtype;
  finalists uuid[] := '{}';
begin
  select * into target from plans where id = p_plan_id for update;
  -- 067 (B7/R14): the one host rule (plan_host_authorized). It had no
  -- creator binding before, so a leftover token worked for any account.
  if target.id is null or not plan_host_authorized(p_plan_id, p_host_token) then
    raise exception 'Host authorization required' using errcode = '42501';
  end if;

  -- 069 (P4): advance/decide live in plan_transition, shared with expire_plan.
  if p_command in ('advance', 'decide') then
    return plan_transition(p_plan_id, p_command);
  elsif p_command = 'patch' then
    update plans set
      event_time = case when p_patch ? 'event_time' then nullif(p_patch->>'event_time', '')::timestamptz else event_time end,
      -- 069: the label is the claimer's own name (profile, else the text sent),
      -- so it always names the account recorded in plan_booking_owners.
      booking_owner = case when p_patch ? 'booking_owner' then
        case when nullif(clean_app_text(p_patch->>'booking_owner', 80), '') is null then null
             else nullif(clean_display_name(coalesce(
               (select pe.display_name from people pe where pe.auth_user_id = auth.uid()),
               p_patch->>'booking_owner')), '') end
        else booking_owner end,
      booked = case when p_patch ? 'booked' then (p_patch->>'booked')::boolean else booked end
    where id = p_plan_id;
    -- 069: record which account holds the booking claim (the label stays in plans).
    if p_patch ? 'booking_owner' then
      if nullif(clean_app_text(p_patch->>'booking_owner', 80), '') is null then
        delete from plan_booking_owners where plan_id = p_plan_id;
      else
        insert into plan_booking_owners (plan_id, user_id) values (p_plan_id, auth.uid())
        on conflict (plan_id) do update set user_id = excluded.user_id;
      end if;
    end if;
  else
    raise exception 'Unsupported plan command';
  end if;

  select * into target from plans where id = p_plan_id;
  return jsonb_build_object('plan', to_jsonb(target) - 'created_by_user_id', 'winner_spot_id', target.winner_spot_id, 'finalists', finalists);
end;
$$;
revoke all on function execute_plan_command(uuid, text, text, jsonb) from public, anon, authenticated;
grant execute on function execute_plan_command(uuid, text, text, jsonb) to authenticated;

-- 069 (P4): the deadline fires without the host. Any member's client calls
-- this on load and when the deadline passes; it moves the plan on only when
-- the deadline really has passed, so it can never close a round early.
-- Idempotent: the plan row lock serialises callers, and the rest find the new
-- state ('not_due' once advance has given the final round its hour).
create or replace function expire_plan(p_plan_id uuid)
returns jsonb language plpgsql security definer set search_path = public, extensions, pg_temp as $$
declare
  target plans%rowtype;
  outcome text;
  finalists uuid[];
begin
  if not is_permanent_user() or not exists (
    select 1 from plan_access where plan_id = p_plan_id and user_id = auth.uid()
  ) then
    raise exception 'Plan access required' using errcode = '42501';
  end if;

  select * into target from plans where id = p_plan_id for update;
  if target.status = 'decided' then
    outcome := 'already_decided';
  elsif target.deadline is null or target.deadline > now() then
    outcome := 'not_due';
  elsif target.stage = 'pool' then
    perform plan_transition(p_plan_id, 'advance');
    outcome := 'advanced';
  elsif target.stage = 'final' then
    perform plan_transition(p_plan_id, 'decide');
    outcome := 'decided';
  else
    outcome := 'not_due';
  end if;

  select * into target from plans where id = p_plan_id;
  select coalesce(array_agg(spot_id order by pool_number), '{}') into finalists
    from plan_spots where plan_id = p_plan_id and advanced;
  return jsonb_build_object('result', outcome, 'plan', to_jsonb(target) - 'created_by_user_id',
    'winner_spot_id', target.winner_spot_id, 'finalists', finalists);
end; $$;
revoke all on function expire_plan(uuid) from public, anon, authenticated;
grant execute on function expire_plan(uuid) to authenticated;

create or replace function leave_plan(p_plan_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  uid uuid := auth.uid();
  target plans%rowtype;
begin
  -- 064: a permanent account is the price of taking part.
  if not is_permanent_user() then
    raise exception 'Sign in to leave this plan' using errcode = '42501';
  end if;
  if uid is null then
    raise exception 'Sign in required' using errcode = '42501';
  end if;

  select * into target from plans where id = p_plan_id for update;
  if target.id is null then
    return jsonb_build_object('result', 'not_found');
  end if;
  if target.created_by_user_id = uid then
    return jsonb_build_object('result', 'host_cannot_leave');
  end if;
  if not exists (select 1 from plan_access where plan_id = p_plan_id and user_id = uid) then
    return jsonb_build_object('result', 'not_member');
  end if;

  -- 069: the booking claim goes with the account that made it, not with
  -- whoever shares its name (names repeat since 067 F2).
  if target.booked is not true
     and exists (select 1 from plan_booking_owners b where b.plan_id = p_plan_id and b.user_id = uid) then
    update plans set booking_owner = null where id = p_plan_id;
    delete from plan_booking_owners where plan_id = p_plan_id;
  end if;

  if target.status = 'open' then
    delete from votes where plan_id = p_plan_id and user_id = uid;
  end if;
  delete from rsvps where plan_id = p_plan_id and user_id = uid;
  if target.status <> 'open' then
    delete from ratings where plan_id = p_plan_id and user_id = uid;
  end if;
  delete from plan_access where plan_id = p_plan_id and user_id = uid;

  return jsonb_build_object('result', 'left');
end;
$$;
revoke all on function leave_plan(uuid) from public, anon, authenticated;
grant execute on function leave_plan(uuid) to authenticated;

create or replace function delete_my_account(p_probe boolean default false)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions, pg_temp
as $$
declare
  uid uuid := auth.uid();
  left_over integer;
  deleted_logins integer;
  plans_deleted integer := 0;
  plans_kept integer := 0;
  votes_kept integer := 0;
  spots_deleted integer := 0;
  spots_orphaned integer := 0;
begin
  if uid is null then
    raise exception 'Sign in required' using errcode = '42501';
  end if;

  -- p_probe: can this function actually remove the login? The route asks
  -- BEFORE it deletes any photo, because photo deletion cannot be undone and
  -- the rest of this function rolls back. auth.users is owned by
  -- supabase_auth_admin and has RLS with no policies, so a definer that lacks
  -- the privilege would either raise (caught here) or -- the dangerous one --
  -- delete 0 rows and look like success. The probe deletes for real inside a
  -- block, checks the row count, then raises to roll that delete back.
  if p_probe then
    begin
      delete from auth.users where id = uid;
      get diagnostics deleted_logins = row_count;
      if deleted_logins <> 1 then
        return jsonb_build_object('result', 'cannot_delete_login', 'rows', deleted_logins);
      end if;
      -- A private SQLSTATE, not the default P0001: a trigger or a constraint on
      -- auth.users raising P0001 of its own would otherwise be caught here and
      -- read as success. Anything but this code propagates and fails the call.
      raise exception 'probe' using errcode = 'PT060';
    exception
      when sqlstate 'PT060' then return jsonb_build_object('result', 'ready');
      when insufficient_privilege then return jsonb_build_object('result', 'cannot_delete_login');
    end;
  end if;

  -- The route has already emptied the bucket folder and confirmed by listing.
  -- This is the server-side proof of that, before anything is deleted. Both
  -- halves matter: owner_id is what the delete policy keys on, and the path
  -- prefix is what the UPLOAD policy keys on, so an object with a null or
  -- mismatched owner_id under this user's folder is still counted here rather
  -- than left behind for ever.
  select count(*) into left_over from storage.objects
  where bucket_id = 'visit-photos'
    and (owner_id = uid::text or name like uid::text || '/%');
  if left_over > 0 then
    return jsonb_build_object('result', 'storage_remaining', 'files', left_over);
  end if;

  -- Every plans row this function touches, locked in id order, before any
  -- write: the plans it hosts AND the plans it only belongs to, whose votes and
  -- booking_owner are edited below. Locking only the hosted ones left a
  -- votes-then-plans order on the others, which is the opposite of
  -- delete_plan/leave_plan/advance/decide (plans, then child rows) and could
  -- deadlock against them.
  perform 1 from plans p
  where p.created_by_user_id = uid
     or exists (select 1 from plan_access a where a.plan_id = p.id and a.user_id = uid)
     or exists (select 1 from votes v where v.plan_id = p.id and v.user_id = uid)
     or exists (select 1 from rsvps r where r.plan_id = p.id and r.user_id = uid)
  order by p.id for update;

  with doomed as (
    select p.id from plans p
    where p.created_by_user_id = uid
      and (p.status = 'open'
           or not exists (select 1 from plan_access a
                          where a.plan_id = p.id and a.user_id <> uid))
  ), gone as (
    delete from plans where id in (select id from doomed) returning 1
  )
  select count(*) into plans_deleted from gone;

  -- What is left is a decided plan someone else joined: keep it, but make sure
  -- no host command can ever run on it again.
  delete from plan_host_tokens t
  using plans p where p.id = t.plan_id and p.created_by_user_id = uid;
  select count(*) into plans_kept from plans where created_by_user_id = uid;

  delete from votes v using plans p
  where p.id = v.plan_id and v.user_id = uid and p.status = 'open';

  with anon_votes as (
    update votes set voter_name = 'Former member', participant_token_hash = null, user_id = null
    where user_id = uid returning 1
  )
  select count(*) into votes_kept from anon_votes;

  -- Only where the name on THIS plan is this user's RSVP name on THIS plan.
  -- Matching on every name the user ever used, anywhere, would rename a
  -- different member who happens to share it (two people called Sara), and
  -- would let someone RSVP under another plan's booking_owner name in a
  -- throwaway plan and wipe it by deleting their account.
  -- booked is true means the reservation exists in the real world: leave the
  -- name alone, exactly as leave_plan does.
  -- 069: matched by the account that claimed the booking, not by name.
  update plans p set booking_owner = 'Former member'
  where p.booked is not true
    and exists (select 1 from plan_booking_owners b where b.plan_id = p.id and b.user_id = uid);

  delete from rsvps where user_id = uid;
  delete from ratings where user_id = uid;


  -- app_rate_limits.subject is the raw uid as text with no FK, so these rows
  -- would outlive the account.
  delete from app_rate_limits where subject = uid::text;

  -- The profile carries the personal layer: visits and their photos rows,
  -- collections, moodboards, place lists and imports, friendships both ways,
  -- invites sent, and this profile's companion tags on other people's visits.
  delete from people where auth_user_id = uid;

  -- Custom spots nothing else points at go with the account; the rest are kept
  -- as ownerless community data by the FK above.
  with mine as (
    select s.id from spots s
    where s.created_by_user_id = uid and s.source <> 'curated'
      and not exists (select 1 from plan_spots x where x.spot_id = s.id)
      and not exists (select 1 from votes x where x.spot_id = s.id)
      and not exists (select 1 from ratings x where x.spot_id = s.id)
      and not exists (select 1 from visits x where x.spot_id = s.id)
      and not exists (select 1 from plans x where x.winner_spot_id = s.id)
      and not exists (select 1 from place_collection_items x where x.spot_id = s.id)
      and not exists (select 1 from place_imports x where x.resolved_spot_id = s.id)
  ), gone as (
    delete from spots where id in (select id from mine) returning 1
  )
  select count(*) into spots_deleted from gone;
  select count(*) into spots_orphaned from spots where created_by_user_id = uid;

  -- Counts only: no name, no email, no dates. actor_user_id is set null by its
  -- own FK a moment later, so the row survives the account without pointing at
  -- a person.
  insert into security_events (event_type, outcome, actor_user_id, metadata)
  values ('account_deleted', 'success', uid, jsonb_build_object(
    'plans_deleted', plans_deleted, 'plans_kept', plans_kept,
    'votes_anonymised', votes_kept, 'spots_deleted', spots_deleted,
    'spots_orphaned', spots_orphaned));

  -- Last: the login, and with it member_ages, plan_access, the auth sessions
  -- and identities. Nothing below this line.
  -- RLS on auth.users with no policies removes 0 rows instead of raising, so a
  -- missing privilege would read as success and leave a login with no data --
  -- this repo's own commonest bug shape. Assert the row count and let the
  -- whole transaction roll back if it is not exactly one.
  delete from auth.users where id = uid;
  get diagnostics deleted_logins = row_count;
  if deleted_logins <> 1 then
    raise exception 'delete_my_account removed % auth.users rows', deleted_logins
      using errcode = '42501';
  end if;

  return jsonb_build_object(
    'result', 'deleted',
    'plans_deleted', plans_deleted, 'plans_kept', plans_kept,
    'votes_anonymised', votes_kept, 'spots_deleted', spots_deleted,
    'spots_orphaned', spots_orphaned);
end;
$$;
revoke all on function delete_my_account(boolean) from public, anon, authenticated;
grant execute on function delete_my_account(boolean) to authenticated;

-- ── P11: rating only after the outing ─────────────────────────────────────────
-- When a plan was decided, kept by one trigger so decide, direct plans (born
-- decided) and reopen all stay right without touching those functions.
alter table plans add column if not exists decided_at timestamptz;
grant select (decided_at) on plans to authenticated;

create or replace function stamp_plan_decided_at()
returns trigger language plpgsql set search_path = public, pg_temp as $$
begin
  if new.status = 'decided' then
    if tg_op = 'INSERT' or old.status is distinct from 'decided' then
      new.decided_at := now();
    end if;
  else
    new.decided_at := null;
  end if;
  return new;
end; $$;
revoke all on function stamp_plan_decided_at() from public, anon, authenticated;
drop trigger if exists plans_stamp_decided_at on plans;
create trigger plans_stamp_decided_at before insert or update of status on plans
  for each row execute function stamp_plan_decided_at();

-- Plans decided before this migration: the earliest honest bound.
-- The plan's last vote is the best bound the data has (a decide follows the
-- votes), and every member who voted had joined by then -- which is what
-- plan_has_happened() compares against. created_at only when nobody voted.
update plans p set decided_at = coalesce((select max(v.created_at) from votes v where v.plan_id = p.id), p.created_at)
where p.status = 'decided' and p.decided_at is null;

create or replace function rate_plan(
  p_plan_id uuid, p_spot_id uuid, p_voter_name text, p_stars integer, p_again boolean, p_participant_token_hash text
) returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare
  existing ratings%rowtype;
  target plans%rowtype;
  -- 067 (F2): a label only -- the caller's own profile name; p_voter_name only without one.
  clean_name text := clean_display_name(coalesce(
    (select pe.display_name from people pe where pe.auth_user_id = auth.uid()), p_voter_name));
  caller uuid := auth.uid();
begin
  -- 064: a permanent account is the price of taking part.
  if not is_permanent_user() then
    raise exception 'Sign in to rate this plan' using errcode = '42501';
  end if;
  if caller is null or p_participant_token_hash is null
     or p_participant_token_hash !~ '^[0-9a-f]{64}$'
     or p_stars is null or p_stars not between 1 and 5 then
    raise exception 'Participant authorization required' using errcode = '42501';
  end if;
  -- 067 (R2/R13): no hash-ownership check; identity is auth.uid().
  if clean_name = '' then
    raise exception 'Enter a name before rating' using errcode = '22023';
  end if;

  select * into target from plans where id = p_plan_id;
  if target.id is null or target.status <> 'decided' then
    raise exception 'This plan has not been decided yet' using errcode = '22023';
  end if;
  if target.winner_spot_id is null or target.winner_spot_id <> p_spot_id then
    raise exception 'You can only rate the place the group chose' using errcode = '22023';
  end if;
  -- 069 (P11): only after the outing -- its time, or 3 hours after the plan
  -- was decided when no time was set. A rating straight after deciding logged
  -- a visit that never happened and blocked reopen for good.
  if coalesce(target.event_time, target.decided_at + interval '3 hours') > now() then
    raise exception 'Rating opens after the outing' using errcode = '22023';
  end if;

  for attempt in 1..3 loop
    select * into existing from ratings where plan_id = p_plan_id and user_id = caller for update;
    -- 067 (F2): no name-in-use refusal; the name is a label.
    if existing.id is null then
      begin
        insert into ratings (plan_id, spot_id, voter_name, stars, again, participant_token_hash, user_id)
        values (p_plan_id, p_spot_id, clean_name, p_stars, p_again, p_participant_token_hash, caller);
        return;
      exception when unique_violation then
      end;
    else
      update ratings set voter_name = clean_name, spot_id = p_spot_id, stars = p_stars, again = p_again,
        participant_token_hash = p_participant_token_hash
        where id = existing.id;
      return;
    end if;
  end loop;
  raise exception 'Busy, try again' using errcode = '40001';
end; $$;
revoke all on function rate_plan(uuid, uuid, text, integer, boolean, text) from public, anon, authenticated;
grant execute on function rate_plan(uuid, uuid, text, integer, boolean, text) to authenticated;

create or replace function unrate_plan(p_plan_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  removed int;
  removed_visits int := 0;
begin
  -- 064: a permanent account is the price of taking part.
  if not is_permanent_user() then
    raise exception 'Sign in to change your rating' using errcode = '42501';
  end if;
  if auth.uid() is null then
    raise exception 'Participant authorization required' using errcode = '42501';
  end if;
  delete from ratings where plan_id = p_plan_id and user_id = auth.uid();
  get diagnostics removed = row_count;
  -- 069 (P11): the rating is what logged the caller's visit for this plan, so
  -- take that back too -- but only if a rating really was removed, and never a
  -- visit the person has added to (a note, companions, a collection, photos:
  -- deleting would lose their content, and orphan photo files). A leftover
  -- rating-only visit would also block reopen.
  if removed > 0 then
    delete from visits v
    using people pe
    where v.plan_id = p_plan_id and v.person_id = pe.id and pe.auth_user_id = auth.uid()
      and v.note is null
      and not exists (select 1 from visit_photos ph where ph.visit_id = v.id)
      and not exists (select 1 from visit_companions vc where vc.visit_id = v.id)
      and not exists (select 1 from visit_collection_items ci where ci.visit_id = v.id);
    get diagnostics removed_visits = row_count;
  end if;
  return jsonb_build_object('result', case when removed > 0 then 'removed' else 'not_rated' end,
    'visit_removed', removed_visits > 0);
end;
$$;
revoke all on function unrate_plan(uuid) from public, anon, authenticated;
grant execute on function unrate_plan(uuid) to authenticated;

-- ── seat_key: one seat per account per plan ─────────────────────────────────
-- participant_token_hash is per device, so one account on two devices showed
-- as two seats. seat_key is derived from the account and the plan, readable by
-- members while user_id itself stays hidden (049). Salting with plan_id keeps
-- it from linking one person across plans; null on anonymised rows (no
-- user_id). Generated, so every write path and every old row carries it.
alter table votes   add column if not exists seat_key text generated always as (md5(plan_id::text || ':' || user_id::text)) stored;
alter table rsvps   add column if not exists seat_key text generated always as (md5(plan_id::text || ':' || user_id::text)) stored;
alter table ratings add column if not exists seat_key text generated always as (md5(plan_id::text || ':' || user_id::text)) stored;
grant select (seat_key) on votes to authenticated;
grant select (seat_key) on rsvps to authenticated;
grant select (seat_key) on ratings to authenticated;

create or replace function my_plan_rows(p_plan_id uuid)
returns jsonb language plpgsql stable security definer set search_path = public, pg_temp as $$
declare uid uuid := auth.uid();
begin
  if uid is null or not exists (select 1 from plan_access where plan_id = p_plan_id and user_id = uid) then
    raise exception 'Plan access required' using errcode = '42501';
  end if;
  return jsonb_build_object(
    'votes', coalesce((select jsonb_agg(jsonb_build_object('id', v.id, 'phase', v.phase,
                         'pool_number', v.pool_number, 'spot_id', v.spot_id) order by v.phase, v.pool_number)
                       from votes v where v.plan_id = p_plan_id and v.user_id = uid), '[]'::jsonb),
    'rsvp_id', (select r.id from rsvps r where r.plan_id = p_plan_id and r.user_id = uid),
    'rating_id', (select r.id from ratings r where r.plan_id = p_plan_id and r.user_id = uid),
    -- 069: the caller's own seat, as it appears on every row they write.
    'seat_key', md5(p_plan_id::text || ':' || uid::text));
end; $$;
revoke all on function my_plan_rows(uuid) from public, anon, authenticated;
grant execute on function my_plan_rows(uuid) to authenticated;

-- ── P15: cancel a decided plan ─────────────────────────────────────────────────
-- Whether a decided plan's outing happened, for delete_plan and reopen_plan:
-- a rating or a visit from the host or from a member who joined BEFORE the
-- plan was decided. Anyone can join from the link afterwards and, once the
-- outing time passes, log a visit; counting those would let a late
-- link-holder lock the host out of cancelling or reopening. They still see
-- the result and can still rate.
create or replace function plan_has_happened(p_plan_id uuid)
returns boolean language sql stable security definer set search_path = public, pg_temp as $$
  with t as (select id, created_by_user_id, decided_at from plans where id = p_plan_id),
  counted as (
    select a.user_id from plan_access a, t where a.plan_id = t.id and a.created_at < t.decided_at
    union select created_by_user_id from t
  )
  select exists (select 1 from ratings r where r.plan_id = p_plan_id and r.user_id in (select user_id from counted))
      or exists (select 1 from visits v join people pe on pe.id = v.person_id
                 where v.plan_id = p_plan_id and pe.auth_user_id in (select user_id from counted))
$$;
-- Internal: only delete_plan and reopen_plan call it.
revoke all on function plan_has_happened(uuid) from public, anon, authenticated;

-- status stays 'open' | 'decided'; cancelling is deleting, as for an open plan.
create or replace function delete_plan(p_plan_id uuid, p_host_token text)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions, pg_temp
as $$
declare
  target plans%rowtype;
  participants int;
begin
  -- Same permanent-account gate as create_secure_plan: the route refuses
  -- anonymous sessions, and this holds for a direct PostgREST call too.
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

  -- 069 (P15): a decided plan can be cancelled (deleted) while the outing
  -- hasn't happened -- no rating and no visit. After that it is history.
  -- Booked is allowed: the reservation lives outside the app.
  if target.status = 'decided' and plan_has_happened(p_plan_id) then
    return jsonb_build_object('result', 'already_happened');
  end if;

  select count(distinct who) into participants from (
    select coalesce(user_id::text, participant_token_hash, voter_name) as who from votes where plan_id = p_plan_id
    union
    select coalesce(user_id::text, participant_token_hash, voter_name) from rsvps where plan_id = p_plan_id
  ) p;

  delete from plans where id = p_plan_id;

  insert into security_events (event_type, outcome, actor_user_id, metadata)
  values ('plan_command', 'success', auth.uid(),
    jsonb_build_object('command', 'delete', 'plan_id', p_plan_id, 'participants', participants,
                       'status', target.status));

  return jsonb_build_object('result', 'deleted', 'participants', participants);
end;
$$;
revoke all on function delete_plan(uuid, text) from public, anon, authenticated;
grant execute on function delete_plan(uuid, text) to authenticated;

-- ── Security review: a visit can't be pinned to someone else's plan ──────────
-- "log own visits" let any account attach a visit to ANY plan_id, and a visit
-- makes delete_plan and reopen_plan answer already_happened -- so anyone with
-- the link could stop the host cancelling or reopening. A plan visit now needs
-- the logger's own plan access, and the plan decided with its outing past
-- (the same moment rating opens, P11). Refused inserts are RLS 42501. Updates
-- can't change plan_id (column grants), and no definer function inserts
-- visits, so the insert policy is the one door.
create or replace function visit_plan_allowed(p_plan_id uuid)
returns boolean language sql stable security definer set search_path = public, pg_temp as $$
  select p_plan_id is null or exists (
    select 1 from plans p
    join plan_access a on a.plan_id = p.id and a.user_id = auth.uid()
    where p.id = p_plan_id and p.status = 'decided'
      and coalesce(p.event_time, p.decided_at + interval '3 hours') <= now())
$$;
revoke all on function visit_plan_allowed(uuid) from public, anon, authenticated;
grant execute on function visit_plan_allowed(uuid) to authenticated;

drop policy if exists "log own visits" on visits;
create policy "log own visits" on visits for insert to authenticated
  with check (
    exists (select 1 from people p where p.id = person_id and p.auth_user_id = (select auth.uid()))
    and visit_plan_allowed(plan_id)
  );

-- ── Late joiners can't lock the host out of reopening either ─────────────────
create or replace function reopen_plan(
  p_plan_id uuid,
  p_host_token text,
  p_deadline timestamptz default null
) returns jsonb
language plpgsql
security definer
set search_path = public, extensions, pg_temp
as $$
declare
  target plans%rowtype;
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

  if target.status <> 'decided' then
    return jsonb_build_object('result', 'not_decided');
  end if;
  -- Direct plans insert their single spot with advanced = true: fewer than two
  -- advanced finalists means there is nothing to re-vote on.
  if (select count(*) from plan_spots where plan_id = p_plan_id and advanced) < 2 then
    return jsonb_build_object('result', 'no_rounds');
  end if;
  if target.booked is true then
    return jsonb_build_object('result', 'booked');
  end if;
  -- 069: counted only from the host and members who joined before the plan
  -- was decided (plan_has_happened), so a late link-holder can't lock it.
  if plan_has_happened(p_plan_id) then
    return jsonb_build_object('result', 'already_happened');
  end if;
  if p_deadline is not null and (p_deadline <= now() or p_deadline > now() + interval '1 year') then
    return jsonb_build_object('result', 'invalid_deadline');
  end if;

  delete from votes v
  where v.plan_id = p_plan_id and v.user_id is not null
    and not exists (select 1 from plan_access a where a.plan_id = p_plan_id and a.user_id = v.user_id);

  update plans set
    status = 'open',
    stage = 'final',
    winner_spot_id = null,
    deadline = p_deadline,
    reopened_at = now()
  where id = p_plan_id;

  insert into security_events (event_type, outcome, actor_user_id, metadata)
  values ('plan_command', 'success', auth.uid(),
    jsonb_build_object('command', 'reopen', 'plan_id', p_plan_id));

  return jsonb_build_object('result', 'reopened', 'deadline', p_deadline);
end;
$$;
revoke all on function reopen_plan(uuid, text, timestamptz) from public, anon, authenticated;
grant execute on function reopen_plan(uuid, text, timestamptz) to authenticated;

-- 070: catalogue truth -- sourced venue facts, closures (reopens_on; retired =
-- visibility 'private'). DDL only here: the data half of
-- migration-070-catalogue-truth.sql (generated by scripts/gen-catalogue-truth.mjs)
-- updates the 82 curated rows, which a scratch build doesn't have.

-- ── Columns ──────────────────────────────────────────────────────────────────
alter table spots add column if not exists reopens_on date;
alter table spots add column if not exists phone text;
alter table spots add column if not exists website text;
alter table spots add column if not exists licensed boolean;
alter table spots add column if not exists dress_code text;
alter table spots add column if not exists parking text;
alter table spots add column if not exists reservations text;
alter table spots add column if not exists halal_friendly boolean;
alter table spots add column if not exists vegetarian_options boolean;
alter table spots add column if not exists spend_pp_aed text;
alter table spots add column if not exists good_to_know text;
alter table spots add column if not exists nearest_station text;
alter table spots add column if not exists station_line text;
alter table spots add column if not exists station_walk_min smallint;
alter table spots add column if not exists facts_checked_on date;
alter table spots add column if not exists facts_sources jsonb;

alter table spots drop constraint if exists spots_custom_no_facts;
alter table spots add constraint spots_custom_no_facts check (
  source = 'curated' or (
    reopens_on is null and phone is null and website is null and licensed is null
    and dress_code is null and parking is null and reservations is null
    and halal_friendly is null and vegetarian_options is null and spend_pp_aed is null
    and good_to_know is null and nearest_station is null and station_line is null
    and station_walk_min is null and facts_checked_on is null and facts_sources is null
  )
);
alter table spots drop constraint if exists spots_website_http;
alter table spots add constraint spots_website_http check (website is null or website ~ '^https?://');

grant select (reopens_on, phone, website, licensed, dress_code, parking, reservations,
  halal_friendly, vegetarian_options, spend_pp_aed, good_to_know, nearest_station,
  station_line, station_walk_min, facts_checked_on, facts_sources)
  on spots to anon, authenticated;

-- 071: new plans refuse closed places -- see migration-071-closed-places-guard.sql.

create or replace function create_secure_plan(p_plan jsonb, p_spot_ids uuid[])
returns jsonb language plpgsql security definer
set search_path = public, extensions, pg_temp set timezone = 'Asia/Dubai' as $$
declare
  uid uuid := auth.uid();
  title_value text := clean_app_text(p_plan->>'title', 60);
  category_value text := clean_app_text(p_plan->>'category', 40);
  deadline_value timestamptz;
  age_value integer;
  required_age integer;
  plan_id_value uuid;
  host_token_value text;
  budget_value integer;
  radius_value integer;
  latitude_value double precision;
  longitude_value double precision;
  vibe_values text[] := '{}';
  avoid_values text[] := '{}';
begin
  if uid is null or coalesce(auth.jwt()->>'is_anonymous', 'false') = 'true' then
    raise exception 'A permanent account is required' using errcode = '42501';
  end if;
  if p_plan is null or jsonb_typeof(p_plan) <> 'object'
     or (p_plan - array['title','category','area','deadline','budgetPerPerson','originLabel','originLatitude','originLongitude','radiusKm','smartBrief','vibePreferences','avoidPreferences']) <> '{}'::jsonb then
    raise exception 'Unsupported plan fields' using errcode = '22023';
  end if;
  if title_value = '' or clean_display_name(title_value) = '' or category_value = '' then
    raise exception 'A title and category are required' using errcode = '22023';
  end if;
  if cardinality(p_spot_ids) <> 9 or (select count(distinct item) from unnest(p_spot_ids) item) <> 9 then
    raise exception 'Nine unique places are required' using errcode = '22023';
  end if;

  select extract(year from age(current_date, date_of_birth))::integer into age_value
  from member_ages where user_id = uid;
  if age_value is null then raise exception 'Complete age details first' using errcode = '42501'; end if;
  required_age := category_min_age(category_value);
  if age_value < required_age then raise exception 'Category is not age appropriate' using errcode = '42501'; end if;

  -- 033: no clause requiring s.category = category_value -- no curated
  -- category has 9 spots on its own (dinner, the largest, has 5), so
  -- /api/spots/deal deals from the whole category family by design
  -- (categoryFamily() in lib/spots/match.ts) and a plan's 9 spots routinely
  -- span several categories. The strict match blocked every plan creation.
  -- 071: a retired place, or one closed until a later Dubai date, can't be
  -- dealt into a new plan (plans that already hold it keep it).
  if exists (select 1 from spots s where s.id = any(p_spot_ids)
             and s.source = 'curated' and (s.visibility = 'private' or s.reopens_on > (now() at time zone 'Asia/Dubai')::date)) then
    raise exception 'One of these places is closed right now. Deal again to replace it.' using errcode = '22023';
  end if;
  if (select count(*) from spots s where s.id = any(p_spot_ids)
      and (s.source = 'curated' or s.created_by_user_id = uid)
      and age_value >= spot_required_age(s.category, s.minimum_age)) <> 9 then
    raise exception 'One or more places are unavailable' using errcode = '42501';
  end if;

  begin deadline_value := (p_plan->>'deadline')::timestamptz;
  exception when others then raise exception 'Invalid deadline' using errcode = '22023'; end;
  if deadline_value is null or deadline_value <= now() or deadline_value > now() + interval '1 year' then
    raise exception 'Deadline must be in the future' using errcode = '22023';
  end if;

  if jsonb_typeof(p_plan->'budgetPerPerson') = 'number' then budget_value := (p_plan->>'budgetPerPerson')::integer; end if;
  if budget_value is not null and budget_value not between 0 and 10000 then raise exception 'Invalid budget' using errcode = '22023'; end if;
  if jsonb_typeof(p_plan->'radiusKm') = 'number' then radius_value := (p_plan->>'radiusKm')::integer; end if;
  if radius_value is not null and radius_value not between 1 and 500 then raise exception 'Invalid radius' using errcode = '22023'; end if;
  if jsonb_typeof(p_plan->'originLatitude') = 'number' then latitude_value := (p_plan->>'originLatitude')::double precision; end if;
  if jsonb_typeof(p_plan->'originLongitude') = 'number' then longitude_value := (p_plan->>'originLongitude')::double precision; end if;
  if latitude_value is not null and latitude_value not between -90 and 90 then raise exception 'Invalid latitude' using errcode = '22023'; end if;
  if longitude_value is not null and longitude_value not between -180 and 180 then raise exception 'Invalid longitude' using errcode = '22023'; end if;
  if (latitude_value is null) <> (longitude_value is null) then raise exception 'Coordinates must be provided together' using errcode = '22023'; end if;

  if jsonb_typeof(p_plan->'vibePreferences') = 'array' then
    select coalesce(array_agg(clean_app_text(value, 30) order by ord), '{}') into vibe_values
    from jsonb_array_elements_text(p_plan->'vibePreferences') with ordinality item(value, ord) where ord <= 6;
  end if;
  if jsonb_typeof(p_plan->'avoidPreferences') = 'array' then
    select coalesce(array_agg(clean_app_text(value, 30) order by ord), '{}') into avoid_values
    from jsonb_array_elements_text(p_plan->'avoidPreferences') with ordinality item(value, ord) where ord <= 5;
  end if;

  insert into plans(title, category, area, deadline, status, stage, pool_count,
    budget_per_person, origin_label, origin_latitude, origin_longitude, radius_km,
    smart_brief, vibe_preferences, avoid_preferences, intelligence_model, created_by_user_id)
  values(title_value, category_value, nullif(clean_app_text(p_plan->>'area',80),''), deadline_value,
    'open','pool',3,budget_value,nullif(clean_app_text(p_plan->>'originLabel',80),''),
    latitude_value,longitude_value,radius_value,nullif(clean_app_text(p_plan->>'smartBrief',600),''),
    vibe_values,avoid_values,null,uid)
  returning id into plan_id_value;

  host_token_value := encode(gen_random_bytes(32), 'hex');
  insert into plan_host_tokens(plan_id, token_hash)
  values(plan_id_value, encode(digest(host_token_value, 'sha256'), 'hex'));
  insert into plan_spots(plan_id, spot_id, pool_number, advanced)
  select plan_id_value, spot_id, ((ord - 1) % 3 + 1)::smallint, false
  from unnest(p_spot_ids) with ordinality selected(spot_id, ord);
  insert into plan_access(plan_id, user_id) values(plan_id_value, uid);

  return jsonb_build_object('id', plan_id_value, 'hostToken', host_token_value);
end; $$;
revoke all on function create_secure_plan(jsonb, uuid[]) from public, anon, authenticated;
grant execute on function create_secure_plan(jsonb, uuid[]) to authenticated;

create or replace function create_direct_plan(p_plan jsonb, p_spot_id uuid)
returns jsonb language plpgsql security definer
set search_path = public, extensions, pg_temp set timezone = 'Asia/Dubai' as $$
declare
  uid uuid := auth.uid();
  title_value text := clean_app_text(p_plan->>'title', 60);
  category_value text;
  deadline_value timestamptz;
  age_value integer;
  spot_min_age integer;
  spot_category_required_age integer;
  plan_id_value uuid;
  host_token_value text;
  budget_value integer;
  radius_value integer;
  latitude_value double precision;
  longitude_value double precision;
  vibe_values text[] := '{}';
  avoid_values text[] := '{}';
begin
  if uid is null or coalesce(auth.jwt()->>'is_anonymous', 'false') = 'true' then
    raise exception 'A permanent account is required' using errcode = '42501';
  end if;
  if p_plan is null or jsonb_typeof(p_plan) <> 'object'
     or (p_plan - array['title','area','deadline','budgetPerPerson','originLabel','originLatitude','originLongitude','radiusKm','smartBrief','vibePreferences','avoidPreferences']) <> '{}'::jsonb then
    raise exception 'Unsupported plan fields' using errcode = '22023';
  end if;
  if title_value = '' or clean_display_name(title_value) = '' or p_spot_id is null then
    raise exception 'A title and a place are required' using errcode = '22023';
  end if;

  select extract(year from age(current_date, date_of_birth))::integer into age_value
  from member_ages where user_id = uid;
  if age_value is null then raise exception 'Complete age details first' using errcode = '42501'; end if;

  select s.category, s.minimum_age, category_min_age(s.category)
  into category_value, spot_min_age, spot_category_required_age
  from spots s
  where s.id = p_spot_id and (s.source = 'curated' or s.created_by_user_id = uid);
  if category_value is null then
    raise exception 'That place is unavailable' using errcode = '42501';
  end if;
  -- 071: as create_secure_plan.
  if exists (select 1 from spots s where s.id = p_spot_id
             and s.source = 'curated' and (s.visibility = 'private' or s.reopens_on > (now() at time zone 'Asia/Dubai')::date)) then
    raise exception 'That place is closed right now. Pick another one.' using errcode = '22023';
  end if;
  if age_value < greatest(spot_min_age, spot_category_required_age) then
    raise exception 'That place is not age appropriate' using errcode = '42501';
  end if;

  begin deadline_value := nullif(p_plan->>'deadline', '')::timestamptz;
  exception when others then deadline_value := null; end;

  if jsonb_typeof(p_plan->'budgetPerPerson') = 'number' then budget_value := (p_plan->>'budgetPerPerson')::integer; end if;
  if budget_value is not null and budget_value not between 0 and 10000 then raise exception 'Invalid budget' using errcode = '22023'; end if;
  if jsonb_typeof(p_plan->'radiusKm') = 'number' then radius_value := (p_plan->>'radiusKm')::integer; end if;
  if radius_value is not null and radius_value not between 1 and 500 then raise exception 'Invalid radius' using errcode = '22023'; end if;
  if jsonb_typeof(p_plan->'originLatitude') = 'number' then latitude_value := (p_plan->>'originLatitude')::double precision; end if;
  if jsonb_typeof(p_plan->'originLongitude') = 'number' then longitude_value := (p_plan->>'originLongitude')::double precision; end if;
  if latitude_value is not null and latitude_value not between -90 and 90 then raise exception 'Invalid latitude' using errcode = '22023'; end if;
  if longitude_value is not null and longitude_value not between -180 and 180 then raise exception 'Invalid longitude' using errcode = '22023'; end if;
  if (latitude_value is null) <> (longitude_value is null) then raise exception 'Coordinates must be provided together' using errcode = '22023'; end if;

  if jsonb_typeof(p_plan->'vibePreferences') = 'array' then
    select coalesce(array_agg(clean_app_text(value, 30) order by ord), '{}') into vibe_values
    from jsonb_array_elements_text(p_plan->'vibePreferences') with ordinality item(value, ord) where ord <= 6;
  end if;
  if jsonb_typeof(p_plan->'avoidPreferences') = 'array' then
    select coalesce(array_agg(clean_app_text(value, 30) order by ord), '{}') into avoid_values
    from jsonb_array_elements_text(p_plan->'avoidPreferences') with ordinality item(value, ord) where ord <= 5;
  end if;

  insert into plans(title, category, area, deadline, status, stage, pool_count,
    budget_per_person, origin_label, origin_latitude, origin_longitude, radius_km,
    smart_brief, vibe_preferences, avoid_preferences, intelligence_model, created_by_user_id,
    winner_spot_id)
  values(title_value, category_value, nullif(clean_app_text(p_plan->>'area',80),''), deadline_value,
    'decided','decided',1,budget_value,nullif(clean_app_text(p_plan->>'originLabel',80),''),
    latitude_value,longitude_value,radius_value,nullif(clean_app_text(p_plan->>'smartBrief',600),''),
    vibe_values,avoid_values,null,uid,
    p_spot_id)
  returning id into plan_id_value;

  host_token_value := encode(gen_random_bytes(32), 'hex');
  insert into plan_host_tokens(plan_id, token_hash)
  values(plan_id_value, encode(digest(host_token_value, 'sha256'), 'hex'));
  insert into plan_spots(plan_id, spot_id, pool_number, advanced)
  values(plan_id_value, p_spot_id, 1, true);
  insert into plan_access(plan_id, user_id) values(plan_id_value, uid);

  return jsonb_build_object('id', plan_id_value, 'hostToken', host_token_value);
end; $$;
revoke all on function create_direct_plan(jsonb, uuid) from public, anon, authenticated;
grant execute on function create_direct_plan(jsonb, uuid) to authenticated;

-- 072: signed-out sample deal limit -- see migration-072-sample-deal-limit.sql.

create or replace function consume_otp_limit(p_secret text, p_scope text, p_subject text)
returns boolean language plpgsql security definer set search_path = public, extensions, pg_temp as $$
declare
  minute_start timestamptz := date_trunc('minute', now());
  day_start timestamptz := date_trunc('day', now());
  current_count integer;
  minute_limit integer;
  day_limit integer;
  subject_key text := left(p_subject, 128);
begin
  if not valid_control_secret(p_secret) or p_scope not in ('otp-request', 'otp-verify', 'deal-preview')
     or subject_key is null or subject_key = '' then
    raise exception 'Server authorization required' using errcode = '42501';
  end if;
  -- otp-request: 3/minute, 10/day. A genuine user requests a code once or
  -- twice per sign-in (typo, resend); generous enough that a real resend
  -- never 429s.
  -- otp-verify: 8/minute, 20/day. Generous enough to absorb a few mistyped
  -- digits in one sitting, tight enough that 20 total guesses/day against
  -- one email is a ~0.002% chance of hitting a specific 6-digit code — the
  -- limit does the real work here, not the burst allowance.
  -- 072: deal-preview, 30/minute, 300/day per hashed client IP: the
  -- signed-out sample deal (the visitor has no account yet). It reads the
  -- cached catalogue and writes nothing, so the cap only stops a scripted flood.
  minute_limit := case p_scope when 'otp-request' then 3 when 'deal-preview' then 30 else 8 end;
  day_limit := case p_scope when 'otp-request' then 10 when 'deal-preview' then 300 else 20 end;
  insert into app_rate_limits values(p_scope||'-minute', subject_key, minute_start, 1)
    on conflict(scope,subject,window_start) do update set request_count = app_rate_limits.request_count+1
    returning request_count into current_count;
  if current_count > minute_limit then return false; end if;
  insert into app_rate_limits values(p_scope||'-day', subject_key, day_start, 1)
    on conflict(scope,subject,window_start) do update set request_count = app_rate_limits.request_count+1
    returning request_count into current_count;
  if current_count > day_limit then return false; end if;
  return true;
end; $$;
revoke all on function consume_otp_limit(text,text,text) from public, anon, authenticated;
grant execute on function consume_otp_limit(text,text,text) to anon, authenticated;

-- 073: "When" time poll -- see migration-073-when-poll.sql.

create table if not exists plan_time_options (
  id         uuid primary key default gen_random_uuid(),
  plan_id    uuid not null references plans(id) on delete cascade,
  starts_at  timestamptz not null,
  created_at timestamptz not null default now(),
  unique (plan_id, starts_at)
);
create table if not exists plan_time_votes (
  option_id  uuid not null references plan_time_options(id) on delete cascade,
  plan_id    uuid not null references plans(id) on delete cascade,
  seat_key   text not null check (seat_key ~ '^[0-9a-f]{32}$'),
  created_at timestamptz not null default now(),
  primary key (option_id, seat_key)
);
create index if not exists plan_time_options_plan_idx on plan_time_options (plan_id);
create index if not exists plan_time_votes_plan_idx on plan_time_votes (plan_id);
-- As 045 did for votes/rsvps/ratings: a DELETE (an un-tick) must carry
-- plan_id, or a Realtime subscription filtered on it never hears about it.
-- The columns are option_id, plan_id, seat_key, created_at -- nothing hidden.
alter table plan_time_votes replica identity full;

alter table plan_time_options enable row level security;
alter table plan_time_votes enable row level security;
revoke all on plan_time_options from anon, authenticated;
revoke all on plan_time_votes from anon, authenticated;
grant select on plan_time_options to authenticated;
grant select on plan_time_votes to authenticated;
drop policy if exists "read accessible time options" on plan_time_options;
create policy "read accessible time options" on plan_time_options for select to authenticated using (
  is_permanent_user() and exists (select 1 from plan_access a where a.plan_id = plan_time_options.plan_id and a.user_id = (select auth.uid()))
);
drop policy if exists "read accessible time votes" on plan_time_votes;
create policy "read accessible time votes" on plan_time_votes for select to authenticated using (
  is_permanent_user() and exists (select 1 from plan_access a where a.plan_id = plan_time_votes.plan_id and a.user_id = (select auth.uid()))
);

do $$ begin
  if not exists (select 1 from pg_publication_tables
                 where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'plan_time_votes') then
    alter publication supabase_realtime add table plan_time_votes;
  end if;
end $$;

-- The host sets or replaces the options: 0 (no "When") or 2-4 distinct times,
-- each in the future and within 60 days. Refused once anyone has ticked.
create or replace function set_plan_when(p_plan_id uuid, p_host_token text, p_options timestamptz[])
returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  target plans%rowtype;
  n int := coalesce(cardinality(p_options), 0);
begin
  select * into target from plans where id = p_plan_id for update;
  if target.id is null or not plan_host_authorized(p_plan_id, p_host_token) then
    return jsonb_build_object('result', 'not_host');
  end if;
  if target.status <> 'open' then
    return jsonb_build_object('result', 'already_decided');
  end if;
  if exists (select 1 from plan_time_votes where plan_id = p_plan_id) then
    return jsonb_build_object('result', 'already_voting');
  end if;
  if n = 1 or n > 4
     or n <> (select count(distinct x) from unnest(p_options) x)
     or exists (select 1 from unnest(p_options) x where x is null or x <= now() or x > now() + interval '60 days') then
    return jsonb_build_object('result', 'invalid_options');
  end if;
  delete from plan_time_options where plan_id = p_plan_id;
  insert into plan_time_options (plan_id, starts_at) select p_plan_id, x from unnest(p_options) x;
  return jsonb_build_object('result', 'set', 'options', coalesce((
    select jsonb_agg(jsonb_build_object('id', id, 'starts_at', starts_at) order by starts_at)
    from plan_time_options where plan_id = p_plan_id), '[]'::jsonb));
end; $$;
revoke all on function set_plan_when(uuid, text, timestamptz[]) from public, anon, authenticated;
grant execute on function set_plan_when(uuid, text, timestamptz[]) to authenticated;

-- A member ticks (or unticks) an option they can make. Idempotent.
create or replace function set_time_availability(p_plan_id uuid, p_option_id uuid, p_available boolean)
returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  target plans%rowtype;
  seat text := md5(p_plan_id::text || ':' || auth.uid()::text);
begin
  if not is_permanent_user() or not exists (
    select 1 from plan_access where plan_id = p_plan_id and user_id = auth.uid()
  ) then
    raise exception 'Plan access required' using errcode = '42501';
  end if;
  select * into target from plans where id = p_plan_id;
  if target.status <> 'open' then
    raise exception 'This plan is decided; its time is set' using errcode = '22023';
  end if;
  if not exists (select 1 from plan_time_options where id = p_option_id and plan_id = p_plan_id) then
    raise exception 'That time is not on this plan' using errcode = '22023';
  end if;
  -- Un-ticking a past time is harmless; ticking one would vote for it.
  if p_available and exists (select 1 from plan_time_options where id = p_option_id and starts_at <= now()) then
    raise exception 'That time has passed' using errcode = '22023';
  end if;
  if p_available then
    insert into plan_time_votes (option_id, plan_id, seat_key) values (p_option_id, p_plan_id, seat)
    on conflict do nothing;
  else
    delete from plan_time_votes where option_id = p_option_id and seat_key = seat;
  end if;
  return jsonb_build_object('option_id', p_option_id, 'available', p_available, 'seat_key', seat);
end; $$;
revoke all on function set_time_availability(uuid, uuid, boolean) from public, anon, authenticated;
grant execute on function set_time_availability(uuid, uuid, boolean) to authenticated;

-- plan_transition (069 body, copied verbatim, edited where marked 073).
create or replace function plan_transition(p_plan_id uuid, p_command text)
returns jsonb language plpgsql security definer set search_path = public, extensions, pg_temp as $$
declare
  target plans%rowtype;
  finalists uuid[] := '{}';
  winner uuid;
begin
  select * into target from plans where id = p_plan_id for update;
  if target.id is null then
    raise exception 'That plan does not exist' using errcode = '22023';
  end if;

  if p_command = 'advance' then
    -- 067 (F5): already advanced or decided -- e.g. the host's other device
    -- got there first. Same answer as the first call, not an error.
    if target.status <> 'open' or target.stage in ('final', 'decided') then
      select coalesce(array_agg(spot_id order by pool_number), '{}') into finalists
        from plan_spots where plan_id = p_plan_id and advanced;
      return jsonb_build_object('plan', to_jsonb(target) - 'created_by_user_id',
        'winner_spot_id', target.winner_spot_id, 'finalists', finalists);
    end if;
    if target.stage <> 'pool' then
      raise exception 'This plan is not ready to advance';
    end if;

    with ranked as (
      select ps.pool_number, ps.spot_id,
        count(v.id) filter (where v.value) as yes_count
      from plan_spots ps
      left join votes v on v.plan_id = ps.plan_id
        and v.spot_id = ps.spot_id
        and v.phase = 'pool'
        and v.pool_number = ps.pool_number
      where ps.plan_id = p_plan_id
      group by ps.pool_number, ps.spot_id
    ), picked as (
      select distinct on (pool_number) pool_number, spot_id
      from ranked
      -- 067 (F4): a tie, or a pool nobody voted in, goes to a per-plan hash --
      -- stable within the plan, but not the same catalogue venues every time.
      order by pool_number, yes_count desc, md5(p_plan_id::text || spot_id::text)
    )
    select coalesce(array_agg(spot_id order by pool_number), '{}') into finalists from picked;

    if cardinality(finalists) <> target.pool_count then
      raise exception 'Every pool needs a candidate';
    end if;
    update plan_spots set advanced = spot_id = any(finalists) where plan_id = p_plan_id;
    -- 067 (R1): the final round gets real time to vote; advancing at the
    -- deadline used to leave it none. A plan with no deadline keeps none.
    update plans set stage = 'final',
      deadline = case when deadline is null then null else greatest(deadline, now() + interval '1 hour') end
    where id = p_plan_id;

  elsif p_command = 'decide' then
    -- 067 (F5): already decided: return it, as for advance above.
    if target.status = 'decided' then
      select coalesce(array_agg(spot_id order by pool_number), '{}') into finalists
        from plan_spots where plan_id = p_plan_id and advanced;
      return jsonb_build_object('plan', to_jsonb(target) - 'created_by_user_id',
        'winner_spot_id', target.winner_spot_id, 'finalists', finalists);
    end if;
    if target.status <> 'open' or target.stage <> 'final' then
      raise exception 'This plan is not ready to decide';
    end if;

    -- 067 (R1): a final-round tie, including no final votes at all, goes to
    -- the finalist its own pool round liked most, then to the earlier round.
    -- Finalists come one per pool, so the lowest uuid never decides.
    with ranked as (
      select ps.spot_id, ps.pool_number,
        count(v.id) filter (where v.value and v.phase = 'final' and v.pool_number = 0) as yes_count,
        count(v.id) filter (where v.value and v.phase = 'pool' and v.pool_number = ps.pool_number) as pool_yes
      from plan_spots ps
      left join votes v on v.plan_id = ps.plan_id and v.spot_id = ps.spot_id
      where ps.plan_id = p_plan_id and ps.advanced
      group by ps.spot_id, ps.pool_number
    )
    select spot_id into winner from ranked
      order by yes_count desc, pool_yes desc, pool_number, spot_id limit 1;
    if winner is null then raise exception 'The final shortlist needs a vote'; end if;
    update plans set status = 'decided', stage = 'decided', winner_spot_id = winner where id = p_plan_id;
    -- 073 (P21): with no time set yet, the "When" option most members can make
    -- becomes the time (a tie goes to the earliest). No ticks: no time. A time
    -- the host set by hand is never overwritten while it is still ahead. Only
    -- a time still ahead counts: a past one would open rating and
    -- plan_has_happened at once, so with none ahead there is no time and
    -- decided_at + 3h stands. That includes a reopened plan re-decided after
    -- its first decision's time.
    update plans set event_time = (
      select o.starts_at from plan_time_options o
      join plan_time_votes t on t.option_id = o.id
      where o.plan_id = p_plan_id and o.starts_at > now()
      group by o.id, o.starts_at
      order by count(*) desc, o.starts_at
      limit 1)
    where id = p_plan_id and (event_time is null or event_time <= now());
  else
    raise exception 'Unsupported plan command';
  end if;

  select * into target from plans where id = p_plan_id;
  return jsonb_build_object('plan', to_jsonb(target) - 'created_by_user_id', 'winner_spot_id', target.winner_spot_id, 'finalists', finalists);
end;
$$;
revoke all on function plan_transition(uuid, text) from public, anon, authenticated;

-- leave_plan and delete_my_account (069 bodies, copied verbatim, edited where
-- marked 073). Ticks hold no account id and no FK to one, so nothing else
-- takes them with the member (security review).
create or replace function leave_plan(p_plan_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  uid uuid := auth.uid();
  target plans%rowtype;
begin
  -- 064: a permanent account is the price of taking part.
  if not is_permanent_user() then
    raise exception 'Sign in to leave this plan' using errcode = '42501';
  end if;
  if uid is null then
    raise exception 'Sign in required' using errcode = '42501';
  end if;

  select * into target from plans where id = p_plan_id for update;
  if target.id is null then
    return jsonb_build_object('result', 'not_found');
  end if;
  if target.created_by_user_id = uid then
    return jsonb_build_object('result', 'host_cannot_leave');
  end if;
  if not exists (select 1 from plan_access where plan_id = p_plan_id and user_id = uid) then
    return jsonb_build_object('result', 'not_member');
  end if;

  -- 069: the booking claim goes with the account that made it, not with
  -- whoever shares its name (names repeat since 067 F2).
  if target.booked is not true
     and exists (select 1 from plan_booking_owners b where b.plan_id = p_plan_id and b.user_id = uid) then
    update plans set booking_owner = null where id = p_plan_id;
    delete from plan_booking_owners where plan_id = p_plan_id;
  end if;

  if target.status = 'open' then
    delete from votes where plan_id = p_plan_id and user_id = uid;
    -- 073: and this member's "When" ticks, while they still count.
    delete from plan_time_votes where plan_id = p_plan_id and seat_key = md5(p_plan_id::text || ':' || uid::text);
  end if;
  delete from rsvps where plan_id = p_plan_id and user_id = uid;
  if target.status <> 'open' then
    delete from ratings where plan_id = p_plan_id and user_id = uid;
  end if;
  delete from plan_access where plan_id = p_plan_id and user_id = uid;

  return jsonb_build_object('result', 'left');
end;
$$;
revoke all on function leave_plan(uuid) from public, anon, authenticated;
grant execute on function leave_plan(uuid) to authenticated;

create or replace function delete_my_account(p_probe boolean default false)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions, pg_temp
as $$
declare
  uid uuid := auth.uid();
  left_over integer;
  deleted_logins integer;
  plans_deleted integer := 0;
  plans_kept integer := 0;
  votes_kept integer := 0;
  spots_deleted integer := 0;
  spots_orphaned integer := 0;
begin
  if uid is null then
    raise exception 'Sign in required' using errcode = '42501';
  end if;

  -- p_probe: can this function actually remove the login? The route asks
  -- BEFORE it deletes any photo, because photo deletion cannot be undone and
  -- the rest of this function rolls back. auth.users is owned by
  -- supabase_auth_admin and has RLS with no policies, so a definer that lacks
  -- the privilege would either raise (caught here) or -- the dangerous one --
  -- delete 0 rows and look like success. The probe deletes for real inside a
  -- block, checks the row count, then raises to roll that delete back.
  if p_probe then
    begin
      delete from auth.users where id = uid;
      get diagnostics deleted_logins = row_count;
      if deleted_logins <> 1 then
        return jsonb_build_object('result', 'cannot_delete_login', 'rows', deleted_logins);
      end if;
      -- A private SQLSTATE, not the default P0001: a trigger or a constraint on
      -- auth.users raising P0001 of its own would otherwise be caught here and
      -- read as success. Anything but this code propagates and fails the call.
      raise exception 'probe' using errcode = 'PT060';
    exception
      when sqlstate 'PT060' then return jsonb_build_object('result', 'ready');
      when insufficient_privilege then return jsonb_build_object('result', 'cannot_delete_login');
    end;
  end if;

  -- The route has already emptied the bucket folder and confirmed by listing.
  -- This is the server-side proof of that, before anything is deleted. Both
  -- halves matter: owner_id is what the delete policy keys on, and the path
  -- prefix is what the UPLOAD policy keys on, so an object with a null or
  -- mismatched owner_id under this user's folder is still counted here rather
  -- than left behind for ever.
  select count(*) into left_over from storage.objects
  where bucket_id = 'visit-photos'
    and (owner_id = uid::text or name like uid::text || '/%');
  if left_over > 0 then
    return jsonb_build_object('result', 'storage_remaining', 'files', left_over);
  end if;

  -- Every plans row this function touches, locked in id order, before any
  -- write: the plans it hosts AND the plans it only belongs to, whose votes and
  -- booking_owner are edited below. Locking only the hosted ones left a
  -- votes-then-plans order on the others, which is the opposite of
  -- delete_plan/leave_plan/advance/decide (plans, then child rows) and could
  -- deadlock against them.
  perform 1 from plans p
  where p.created_by_user_id = uid
     or exists (select 1 from plan_access a where a.plan_id = p.id and a.user_id = uid)
     or exists (select 1 from votes v where v.plan_id = p.id and v.user_id = uid)
     or exists (select 1 from rsvps r where r.plan_id = p.id and r.user_id = uid)
  order by p.id for update;

  with doomed as (
    select p.id from plans p
    where p.created_by_user_id = uid
      and (p.status = 'open'
           or not exists (select 1 from plan_access a
                          where a.plan_id = p.id and a.user_id <> uid))
  ), gone as (
    delete from plans where id in (select id from doomed) returning 1
  )
  select count(*) into plans_deleted from gone;

  -- What is left is a decided plan someone else joined: keep it, but make sure
  -- no host command can ever run on it again.
  delete from plan_host_tokens t
  using plans p where p.id = t.plan_id and p.created_by_user_id = uid;
  select count(*) into plans_kept from plans where created_by_user_id = uid;

  delete from votes v using plans p
  where p.id = v.plan_id and v.user_id = uid and p.status = 'open';

  with anon_votes as (
    update votes set voter_name = 'Former member', participant_token_hash = null, user_id = null
    where user_id = uid returning 1
  )
  select count(*) into votes_kept from anon_votes;

  -- Only where the name on THIS plan is this user's RSVP name on THIS plan.
  -- Matching on every name the user ever used, anywhere, would rename a
  -- different member who happens to share it (two people called Sara), and
  -- would let someone RSVP under another plan's booking_owner name in a
  -- throwaway plan and wipe it by deleting their account.
  -- booked is true means the reservation exists in the real world: leave the
  -- name alone, exactly as leave_plan does.
  -- 069: matched by the account that claimed the booking, not by name.
  update plans p set booking_owner = 'Former member'
  where p.booked is not true
    and exists (select 1 from plan_booking_owners b where b.plan_id = p.id and b.user_id = uid);

  -- 073: "When" ticks carry only the per-plan seat_key, so it is matched plan
  -- by plan. ponytail: scans plan_time_votes; index seat_key if it ever grows.
  delete from plan_time_votes t where t.seat_key = md5(t.plan_id::text || ':' || uid::text);
  delete from rsvps where user_id = uid;
  delete from ratings where user_id = uid;


  -- app_rate_limits.subject is the raw uid as text with no FK, so these rows
  -- would outlive the account.
  delete from app_rate_limits where subject = uid::text;

  -- The profile carries the personal layer: visits and their photos rows,
  -- collections, moodboards, place lists and imports, friendships both ways,
  -- invites sent, and this profile's companion tags on other people's visits.
  delete from people where auth_user_id = uid;

  -- Custom spots nothing else points at go with the account; the rest are kept
  -- as ownerless community data by the FK above.
  with mine as (
    select s.id from spots s
    where s.created_by_user_id = uid and s.source <> 'curated'
      and not exists (select 1 from plan_spots x where x.spot_id = s.id)
      and not exists (select 1 from votes x where x.spot_id = s.id)
      and not exists (select 1 from ratings x where x.spot_id = s.id)
      and not exists (select 1 from visits x where x.spot_id = s.id)
      and not exists (select 1 from plans x where x.winner_spot_id = s.id)
      and not exists (select 1 from place_collection_items x where x.spot_id = s.id)
      and not exists (select 1 from place_imports x where x.resolved_spot_id = s.id)
  ), gone as (
    delete from spots where id in (select id from mine) returning 1
  )
  select count(*) into spots_deleted from gone;
  select count(*) into spots_orphaned from spots where created_by_user_id = uid;

  -- Counts only: no name, no email, no dates. actor_user_id is set null by its
  -- own FK a moment later, so the row survives the account without pointing at
  -- a person.
  insert into security_events (event_type, outcome, actor_user_id, metadata)
  values ('account_deleted', 'success', uid, jsonb_build_object(
    'plans_deleted', plans_deleted, 'plans_kept', plans_kept,
    'votes_anonymised', votes_kept, 'spots_deleted', spots_deleted,
    'spots_orphaned', spots_orphaned));

  -- Last: the login, and with it member_ages, plan_access, the auth sessions
  -- and identities. Nothing below this line.
  -- RLS on auth.users with no policies removes 0 rows instead of raising, so a
  -- missing privilege would read as success and leave a login with no data --
  -- this repo's own commonest bug shape. Assert the row count and let the
  -- whole transaction roll back if it is not exactly one.
  delete from auth.users where id = uid;
  get diagnostics deleted_logins = row_count;
  if deleted_logins <> 1 then
    raise exception 'delete_my_account removed % auth.users rows', deleted_logins
      using errcode = '42501';
  end if;

  return jsonb_build_object(
    'result', 'deleted',
    'plans_deleted', plans_deleted, 'plans_kept', plans_kept,
    'votes_anonymised', votes_kept, 'spots_deleted', spots_deleted,
    'spots_orphaned', spots_orphaned);
end;
$$;
revoke all on function delete_my_account(boolean) from public, anon, authenticated;
grant execute on function delete_my_account(boolean) to authenticated;

-- 074: "what changed since you last looked" -- see migration-074-plan-seen.sql.
-- ── plans.stage_changed_at ───────────────────────────────────────────────────
alter table plans add column if not exists stage_changed_at timestamptz;
-- Existing plans: the latest moment on record. An advance before 074 was
-- never recorded, so a final-round plan falls back to its creation or
-- reopening: it can only sort lower, never light up.
update plans set stage_changed_at = greatest(created_at, reopened_at, decided_at)
  where stage_changed_at is null;
alter table plans alter column stage_changed_at set default now(),
  alter column stage_changed_at set not null;
grant select (stage_changed_at) on plans to authenticated;

create or replace function stamp_plan_stage_changed_at()
returns trigger language plpgsql set search_path = public, pg_temp as $$
begin
  if tg_op = 'INSERT' or new.stage is distinct from old.stage then
    new.stage_changed_at := now();
  end if;
  return new;
end; $$;
revoke all on function stamp_plan_stage_changed_at() from public, anon, authenticated;
drop trigger if exists plans_stamp_stage_changed_at on plans;
create trigger plans_stamp_stage_changed_at before insert or update of stage on plans
  for each row execute function stamp_plan_stage_changed_at();

-- ── plan_access.last_seen_at ─────────────────────────────────────────────────
-- A constant default for the rows already there (no table rewrite): the day
-- 074 lands, nothing is "new", and a member who joins has seen the plan as
-- it stands.
alter table plan_access add column if not exists last_seen_at timestamptz not null default now();

-- The plan page calls this on load and whenever it shows a new stage. No
-- debounce on purpose: a skipped touch right after a stage change would leave
-- a badge on a plan the member is looking at.
create or replace function touch_plan_seen(p_plan_id uuid)
returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if not is_permanent_user() then
    raise exception 'Sign in required' using errcode = '42501';
  end if;
  update plan_access set last_seen_at = now()
  where plan_id = p_plan_id and user_id = auth.uid();
  return jsonb_build_object('result', case when found then 'seen' else 'not_member' end);
end; $$;
revoke all on function touch_plan_seen(uuid) from public, anon, authenticated;
grant execute on function touch_plan_seen(uuid) to authenticated;

-- ── the rail ─────────────────────────────────────────────────────────────────
-- Changed-since-seen first, then most recently changed. A creator with no
-- plan_access row (plans older than 020) is never "changed": there is no
-- last_seen_at to compare with.
create or replace function my_plan_rail(p_limit integer default 8)
returns table (
  id uuid, title text, status text, stage text, deadline timestamptz, event_time timestamptz,
  winner_spot_id uuid, decided_at timestamptz, stage_changed_at timestamptz, changed boolean)
language sql stable security invoker set search_path = public, pg_temp as $$
  select p.id, p.title, p.status, p.stage, p.deadline, p.event_time, p.winner_spot_id, p.decided_at,
    p.stage_changed_at, coalesce(p.stage_changed_at > a.last_seen_at, false)
  from plans p
  left join plan_access a on a.plan_id = p.id and a.user_id = (select auth.uid())
  order by 10 desc, p.stage_changed_at desc, p.id
  limit least(greatest(coalesce(p_limit, 8), 1), 20)
$$;
revoke all on function my_plan_rail(integer) from public, anon, authenticated;
grant execute on function my_plan_rail(integer) to authenticated;

-- 075: any member can claim the booking -- see migration-075-member-booking.sql.
-- The RPCs only here: its generated catalogue half updates curated rows a
-- scratch build doesn't have.
-- Every member-facing answer carries the plan's booking state after the call,
-- so one client mapper covers claim, release and mark. Outsiders (not_found,
-- not_member) get the result code only. Internal: no client grant.
create or replace function booking_result(p_result text, p_plan plans)
returns jsonb language sql immutable set search_path = public, pg_temp as $$
  select jsonb_build_object('result', p_result, 'booking_owner', p_plan.booking_owner, 'booked', p_plan.booked)
$$;
revoke all on function booking_result(text, plans) from public, anon, authenticated;

create or replace function claim_booking(p_plan_id uuid)
returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  target plans%rowtype;
  holder uuid;
  label text;
begin
  if not is_permanent_user() then
    raise exception 'Sign in required' using errcode = '42501';
  end if;
  -- Plans first, then child rows: the order every other plan write takes.
  select * into target from plans where id = p_plan_id for update;
  if target.id is null then
    return jsonb_build_object('result', 'not_found');
  end if;
  if not exists (select 1 from plan_access where plan_id = p_plan_id and user_id = auth.uid()) then
    return jsonb_build_object('result', 'not_member');
  end if;
  -- Nothing to book before a winner (owner decision 2026-09-27). Releasing
  -- stays open to the holder at any time, e.g. after a reopen.
  if target.status <> 'decided' then
    return booking_result('not_decided', target);
  end if;
  if target.booked is true then
    return booking_result('booked', target);
  end if;
  -- Free to take: no claim, a deleted account's (user_id null), or one whose
  -- holder has left the plan -- else a leaver would hold it for good once a
  -- booking fell through, with nobody able to release it but the host.
  select user_id into holder from plan_booking_owners where plan_id = p_plan_id;
  if holder is not null and holder <> auth.uid()
     and exists (select 1 from plan_access where plan_id = p_plan_id and user_id = holder) then
    return booking_result('taken', target);
  end if;
  -- The label is the caller's own profile name, never text they send.
  select nullif(clean_display_name(display_name), '') into label from people where auth_user_id = auth.uid();
  if label is null then
    return booking_result('no_profile', target);
  end if;
  update plans set booking_owner = label where id = p_plan_id returning * into target;
  insert into plan_booking_owners (plan_id, user_id) values (p_plan_id, auth.uid())
  on conflict (plan_id) do update set user_id = excluded.user_id;
  return booking_result('claimed', target);
end; $$;
revoke all on function claim_booking(uuid) from public, anon, authenticated;
grant execute on function claim_booking(uuid) to authenticated;

create or replace function release_booking(p_plan_id uuid)
returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  target plans%rowtype;
begin
  if not is_permanent_user() then
    raise exception 'Sign in required' using errcode = '42501';
  end if;
  select * into target from plans where id = p_plan_id for update;
  if target.id is null then
    return jsonb_build_object('result', 'not_found');
  end if;
  if not exists (select 1 from plan_access where plan_id = p_plan_id and user_id = auth.uid()) then
    return jsonb_build_object('result', 'not_member');
  end if;
  -- Booked means the reservation exists: the name stays, as leave_plan keeps it.
  if target.booked is true then
    return booking_result('booked', target);
  end if;
  if not exists (select 1 from plan_booking_owners where plan_id = p_plan_id and user_id = auth.uid()) then
    return booking_result('not_yours', target);
  end if;
  update plans set booking_owner = null where id = p_plan_id returning * into target;
  delete from plan_booking_owners where plan_id = p_plan_id;
  return booking_result('released', target);
end; $$;
revoke all on function release_booking(uuid) from public, anon, authenticated;
grant execute on function release_booking(uuid) to authenticated;

-- The claim holder or the host records that it is booked, or undoes it when a
-- booking falls through. While booked, claim and release refuse ("booked").
-- The host is the plan's creator on any device (plan_host_authorized, no
-- token); a creator-less legacy plan keeps execute_plan_command 'patch'.
-- Success is marked/unmarked: "booked" already means a refusal above.
create or replace function mark_booked(p_plan_id uuid, p_booked boolean)
returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  target plans%rowtype;
begin
  if not is_permanent_user() then
    raise exception 'Sign in required' using errcode = '42501';
  end if;
  select * into target from plans where id = p_plan_id for update;
  if target.id is null then
    return jsonb_build_object('result', 'not_found');
  end if;
  if not exists (select 1 from plan_access where plan_id = p_plan_id and user_id = auth.uid()) then
    return jsonb_build_object('result', 'not_member');
  end if;
  if target.status <> 'decided' then
    return booking_result('not_decided', target);
  end if;
  if p_booked is null then
    return booking_result('invalid', target);
  end if;
  if not plan_host_authorized(p_plan_id, null)
     and not exists (select 1 from plan_booking_owners where plan_id = p_plan_id and user_id = auth.uid()) then
    return booking_result('not_holder', target);
  end if;
  update plans set booked = p_booked where id = p_plan_id returning * into target;
  return booking_result(case when p_booked then 'marked' else 'unmarked' end, target);
end; $$;
revoke all on function mark_booked(uuid, boolean) from public, anon, authenticated;
grant execute on function mark_booked(uuid, boolean) to authenticated;

-- my_plan_rows (069 body, copied verbatim, edited where marked 075).
create or replace function my_plan_rows(p_plan_id uuid)
returns jsonb language plpgsql stable security definer set search_path = public, pg_temp as $$
declare uid uuid := auth.uid();
begin
  if uid is null or not exists (select 1 from plan_access where plan_id = p_plan_id and user_id = uid) then
    raise exception 'Plan access required' using errcode = '42501';
  end if;
  return jsonb_build_object(
    'votes', coalesce((select jsonb_agg(jsonb_build_object('id', v.id, 'phase', v.phase,
                         'pool_number', v.pool_number, 'spot_id', v.spot_id) order by v.phase, v.pool_number)
                       from votes v where v.plan_id = p_plan_id and v.user_id = uid), '[]'::jsonb),
    'rsvp_id', (select r.id from rsvps r where r.plan_id = p_plan_id and r.user_id = uid),
    'rating_id', (select r.id from ratings r where r.plan_id = p_plan_id and r.user_id = uid),
    -- 069: the caller's own seat, as it appears on every row they write.
    'seat_key', md5(p_plan_id::text || ':' || uid::text),
    -- 075: whether the booking claim is this account's. Names repeat on a
    -- plan (067 F2), so the booking_owner label can't tell.
    'my_booking', exists (select 1 from plan_booking_owners b where b.plan_id = p_plan_id and b.user_id = uid));
end; $$;
revoke all on function my_plan_rows(uuid) from public, anon, authenticated;
grant execute on function my_plan_rows(uuid) to authenticated;

-- 077: Google venue photos for signed-out visitors -- see migration-077-visitor-photos.sql.
create or replace function consume_otp_limit(p_secret text, p_scope text, p_subject text)
returns boolean language plpgsql security definer set search_path = public, extensions, pg_temp as $$
declare
  minute_start timestamptz := date_trunc('minute', now());
  day_start timestamptz := date_trunc('day', now());
  current_count integer;
  minute_limit integer;
  day_limit integer;
  subject_key text := left(p_subject, 128);
begin
  if not valid_control_secret(p_secret) or p_scope not in ('otp-request', 'otp-verify', 'deal-preview', 'place-photo-anon')
     or subject_key is null or subject_key = '' then
    raise exception 'Server authorization required' using errcode = '42501';
  end if;
  -- otp-request: 3/minute, 10/day. A genuine user requests a code once or
  -- twice per sign-in (typo, resend); generous enough that a real resend
  -- never 429s.
  -- otp-verify: 8/minute, 20/day. Generous enough to absorb a few mistyped
  -- digits in one sitting, tight enough that 20 total guesses/day against
  -- one email is a ~0.002% chance of hitting a specific 6-digit code — the
  -- limit does the real work here, not the burst allowance.
  -- 072: deal-preview, 30/minute, 300/day per hashed client IP: the
  -- signed-out sample deal (the visitor has no account yet). It reads the
  -- cached catalogue and writes nothing, so the cap only stops a scripted flood.
  -- 077: place-photo-anon, 40/minute, 120/day per hashed client IP: a
  -- signed-out visitor's page asks for up to ~20 venue photos at once, and
  -- the browser keeps each answer an hour.
  minute_limit := case p_scope when 'otp-request' then 3 when 'deal-preview' then 30
    when 'place-photo-anon' then 120 else 8 end;
  day_limit := case p_scope when 'otp-request' then 10 when 'deal-preview' then 300
    when 'place-photo-anon' then 400 else 20 end;
  insert into app_rate_limits values(p_scope||'-minute', subject_key, minute_start, 1)
    on conflict(scope,subject,window_start) do update set request_count = app_rate_limits.request_count+1
    returning request_count into current_count;
  if current_count > minute_limit then return false; end if;
  insert into app_rate_limits values(p_scope||'-day', subject_key, day_start, 1)
    on conflict(scope,subject,window_start) do update set request_count = app_rate_limits.request_count+1
    returning request_count into current_count;
  if current_count > day_limit then return false; end if;
  -- 077: every photo draws on the one global daily counter 063 keeps for
  -- signed-in callers (cap 1500 since 092, the cost ceiling). Visitors may take it to
  -- 1200 only, so the last 300 stay for members however busy the front door.
  -- A refused visitor must not count (the update's WHERE), or refusals alone
  -- would push the counter past 1500 and shut members out.
  if p_scope = 'place-photo-anon' then
    current_count := null;
    insert into app_rate_limits values('place-photo-global', 'global', day_start, 1)
      on conflict(scope,subject,window_start) do update set request_count = app_rate_limits.request_count+1
        where app_rate_limits.request_count < 1200
      returning request_count into current_count;
    return current_count is not null;
  end if;
  return true;
end; $$;
revoke all on function consume_otp_limit(text,text,text) from public, anon, authenticated;
grant execute on function consume_otp_limit(text,text,text) to anon, authenticated;

-- 078: booking fixes (security review of 075) -- see migration-078-booking-fixes.sql.

-- delete_my_account (073 body, copied verbatim, edited where marked 078).
create or replace function delete_my_account(p_probe boolean default false)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions, pg_temp
as $$
declare
  uid uuid := auth.uid();
  left_over integer;
  deleted_logins integer;
  plans_deleted integer := 0;
  plans_kept integer := 0;
  votes_kept integer := 0;
  spots_deleted integer := 0;
  spots_orphaned integer := 0;
begin
  if uid is null then
    raise exception 'Sign in required' using errcode = '42501';
  end if;

  -- p_probe: can this function actually remove the login? The route asks
  -- BEFORE it deletes any photo, because photo deletion cannot be undone and
  -- the rest of this function rolls back. auth.users is owned by
  -- supabase_auth_admin and has RLS with no policies, so a definer that lacks
  -- the privilege would either raise (caught here) or -- the dangerous one --
  -- delete 0 rows and look like success. The probe deletes for real inside a
  -- block, checks the row count, then raises to roll that delete back.
  if p_probe then
    begin
      delete from auth.users where id = uid;
      get diagnostics deleted_logins = row_count;
      if deleted_logins <> 1 then
        return jsonb_build_object('result', 'cannot_delete_login', 'rows', deleted_logins);
      end if;
      -- A private SQLSTATE, not the default P0001: a trigger or a constraint on
      -- auth.users raising P0001 of its own would otherwise be caught here and
      -- read as success. Anything but this code propagates and fails the call.
      raise exception 'probe' using errcode = 'PT060';
    exception
      when sqlstate 'PT060' then return jsonb_build_object('result', 'ready');
      when insufficient_privilege then return jsonb_build_object('result', 'cannot_delete_login');
    end;
  end if;

  -- The route has already emptied the bucket folder and confirmed by listing.
  -- This is the server-side proof of that, before anything is deleted. Both
  -- halves matter: owner_id is what the delete policy keys on, and the path
  -- prefix is what the UPLOAD policy keys on, so an object with a null or
  -- mismatched owner_id under this user's folder is still counted here rather
  -- than left behind for ever.
  select count(*) into left_over from storage.objects
  where bucket_id = 'visit-photos'
    and (owner_id = uid::text or name like uid::text || '/%');
  if left_over > 0 then
    return jsonb_build_object('result', 'storage_remaining', 'files', left_over);
  end if;

  -- Every plans row this function touches, locked in id order, before any
  -- write: the plans it hosts AND the plans it only belongs to, whose votes and
  -- booking_owner are edited below. Locking only the hosted ones left a
  -- votes-then-plans order on the others, which is the opposite of
  -- delete_plan/leave_plan/advance/decide (plans, then child rows) and could
  -- deadlock against them.
  perform 1 from plans p
  where p.created_by_user_id = uid
     or exists (select 1 from plan_access a where a.plan_id = p.id and a.user_id = uid)
     or exists (select 1 from votes v where v.plan_id = p.id and v.user_id = uid)
     or exists (select 1 from rsvps r where r.plan_id = p.id and r.user_id = uid)
  order by p.id for update;

  with doomed as (
    select p.id from plans p
    where p.created_by_user_id = uid
      and (p.status = 'open'
           or not exists (select 1 from plan_access a
                          where a.plan_id = p.id and a.user_id <> uid))
  ), gone as (
    delete from plans where id in (select id from doomed) returning 1
  )
  select count(*) into plans_deleted from gone;

  -- What is left is a decided plan someone else joined: keep it, but make sure
  -- no host command can ever run on it again.
  delete from plan_host_tokens t
  using plans p where p.id = t.plan_id and p.created_by_user_id = uid;
  select count(*) into plans_kept from plans where created_by_user_id = uid;

  delete from votes v using plans p
  where p.id = v.plan_id and v.user_id = uid and p.status = 'open';

  with anon_votes as (
    update votes set voter_name = 'Former member', participant_token_hash = null, user_id = null
    where user_id = uid returning 1
  )
  select count(*) into votes_kept from anon_votes;

  -- Only where the name on THIS plan is this user's RSVP name on THIS plan.
  -- Matching on every name the user ever used, anywhere, would rename a
  -- different member who happens to share it (two people called Sara), and
  -- would let someone RSVP under another plan's booking_owner name in a
  -- throwaway plan and wipe it by deleting their account.
  -- booked is true means the reservation exists in the real world: leave the
  -- name alone, exactly as leave_plan does.
  -- 069: matched by the account that claimed the booking, not by name.
  -- 078: an unbooked claim goes with the account -- name cleared, row
  -- removed -- so any member is offered "I'll book it" again. A 'Former
  -- member' label kept it held by nobody (security review F1).
  update plans p set booking_owner = null
  where p.booked is not true
    and exists (select 1 from plan_booking_owners b where b.plan_id = p.id and b.user_id = uid);
  delete from plan_booking_owners b using plans p
  where b.plan_id = p.id and b.user_id = uid and p.booked is not true;

  -- 073: "When" ticks carry only the per-plan seat_key, so it is matched plan
  -- by plan. ponytail: scans plan_time_votes; index seat_key if it ever grows.
  delete from plan_time_votes t where t.seat_key = md5(t.plan_id::text || ':' || uid::text);
  delete from rsvps where user_id = uid;
  delete from ratings where user_id = uid;


  -- app_rate_limits.subject is the raw uid as text with no FK, so these rows
  -- would outlive the account.
  delete from app_rate_limits where subject = uid::text;

  -- The profile carries the personal layer: visits and their photos rows,
  -- collections, moodboards, place lists and imports, friendships both ways,
  -- invites sent, and this profile's companion tags on other people's visits.
  delete from people where auth_user_id = uid;

  -- Custom spots nothing else points at go with the account; the rest are kept
  -- as ownerless community data by the FK above.
  with mine as (
    select s.id from spots s
    where s.created_by_user_id = uid and s.source <> 'curated'
      and not exists (select 1 from plan_spots x where x.spot_id = s.id)
      and not exists (select 1 from votes x where x.spot_id = s.id)
      and not exists (select 1 from ratings x where x.spot_id = s.id)
      and not exists (select 1 from visits x where x.spot_id = s.id)
      and not exists (select 1 from plans x where x.winner_spot_id = s.id)
      and not exists (select 1 from place_collection_items x where x.spot_id = s.id)
      and not exists (select 1 from place_imports x where x.resolved_spot_id = s.id)
  ), gone as (
    delete from spots where id in (select id from mine) returning 1
  )
  select count(*) into spots_deleted from gone;
  select count(*) into spots_orphaned from spots where created_by_user_id = uid;

  -- Counts only: no name, no email, no dates. actor_user_id is set null by its
  -- own FK a moment later, so the row survives the account without pointing at
  -- a person.
  insert into security_events (event_type, outcome, actor_user_id, metadata)
  values ('account_deleted', 'success', uid, jsonb_build_object(
    'plans_deleted', plans_deleted, 'plans_kept', plans_kept,
    'votes_anonymised', votes_kept, 'spots_deleted', spots_deleted,
    'spots_orphaned', spots_orphaned));

  -- Last: the login, and with it member_ages, plan_access, the auth sessions
  -- and identities. Nothing below this line.
  -- RLS on auth.users with no policies removes 0 rows instead of raising, so a
  -- missing privilege would read as success and leave a login with no data --
  -- this repo's own commonest bug shape. Assert the row count and let the
  -- whole transaction roll back if it is not exactly one.
  delete from auth.users where id = uid;
  get diagnostics deleted_logins = row_count;
  if deleted_logins <> 1 then
    raise exception 'delete_my_account removed % auth.users rows', deleted_logins
      using errcode = '42501';
  end if;

  return jsonb_build_object(
    'result', 'deleted',
    'plans_deleted', plans_deleted, 'plans_kept', plans_kept,
    'votes_anonymised', votes_kept, 'spots_deleted', spots_deleted,
    'spots_orphaned', spots_orphaned);
end;
$$;
revoke all on function delete_my_account(boolean) from public, anon, authenticated;
grant execute on function delete_my_account(boolean) to authenticated;

-- release_booking and mark_booked (075 bodies, copied verbatim, edited where marked 078).
create or replace function release_booking(p_plan_id uuid)
returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  target plans%rowtype;
begin
  if not is_permanent_user() then
    raise exception 'Sign in required' using errcode = '42501';
  end if;
  select * into target from plans where id = p_plan_id for update;
  if target.id is null then
    return jsonb_build_object('result', 'not_found');
  end if;
  if not exists (select 1 from plan_access where plan_id = p_plan_id and user_id = auth.uid()) then
    return jsonb_build_object('result', 'not_member');
  end if;
  -- Booked means the reservation exists: the name stays, as leave_plan keeps it.
  if target.booked is true then
    return booking_result('booked', target);
  end if;
  -- 078: the host may clear any unbooked claim too, so a claim can never
  -- hold a plan the host wants to reopen (security review F2a).
  if not exists (select 1 from plan_booking_owners where plan_id = p_plan_id and user_id = auth.uid())
     and not plan_host_authorized(p_plan_id, null) then
    return booking_result('not_yours', target);
  end if;
  update plans set booking_owner = null where id = p_plan_id returning * into target;
  delete from plan_booking_owners where plan_id = p_plan_id;
  return booking_result('released', target);
end; $$;
revoke all on function release_booking(uuid) from public, anon, authenticated;
grant execute on function release_booking(uuid) to authenticated;

create or replace function mark_booked(p_plan_id uuid, p_booked boolean)
returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  target plans%rowtype;
begin
  if not is_permanent_user() then
    raise exception 'Sign in required' using errcode = '42501';
  end if;
  select * into target from plans where id = p_plan_id for update;
  if target.id is null then
    return jsonb_build_object('result', 'not_found');
  end if;
  if not exists (select 1 from plan_access where plan_id = p_plan_id and user_id = auth.uid()) then
    return jsonb_build_object('result', 'not_member');
  end if;
  if target.status <> 'decided' then
    return booking_result('not_decided', target);
  end if;
  if p_booked is null then
    return booking_result('invalid', target);
  end if;
  if not plan_host_authorized(p_plan_id, null)
     and not exists (select 1 from plan_booking_owners where plan_id = p_plan_id and user_id = auth.uid()) then
    return booking_result('not_holder', target);
  end if;
  -- 078: a holder who joined after the decision may not mark it booked (the
  -- host still can): a booked plan can't be reopened, and a link-holder who
  -- arrives late must not be able to lock it -- 069's plan_has_happened rule
  -- (security review F2b). Only where there is a reopen to lock: a plan with
  -- one finalist (a direct plan, born decided) can't be reopened. Unmarking
  -- stays open to them.
  if p_booked and not plan_host_authorized(p_plan_id, null)
     and (select count(*) from plan_spots where plan_id = p_plan_id and advanced) >= 2
     and not exists (
      select 1 from plan_access a
      where a.plan_id = p_plan_id and a.user_id = auth.uid() and a.created_at < target.decided_at) then
    return booking_result('joined_after_decision', target);
  end if;
  update plans set booked = p_booked where id = p_plan_id returning * into target;
  -- 078: unbooked again, a claim whose holder is gone (account deleted, or
  -- left while it was booked) is cleared, so any member can take it (F1).
  if not p_booked and not exists (
      select 1 from plan_booking_owners b
      join plan_access a on a.plan_id = b.plan_id and a.user_id = b.user_id
      where b.plan_id = p_plan_id) then
    update plans set booking_owner = null where id = p_plan_id returning * into target;
    delete from plan_booking_owners where plan_id = p_plan_id;
  end if;
  return booking_result(case when p_booked then 'marked' else 'unmarked' end, target);
end; $$;
revoke all on function mark_booked(uuid, boolean) from public, anon, authenticated;
grant execute on function mark_booked(uuid, boolean) to authenticated;


-- execute_plan_command (069 body, copied verbatim, edited where marked 078).
create or replace function execute_plan_command(
  p_plan_id uuid,
  p_host_token text,
  p_command text,
  p_patch jsonb default '{}'::jsonb
) returns jsonb
language plpgsql
security definer
set search_path = public, extensions, pg_temp
as $$
declare
  target plans%rowtype;
  finalists uuid[] := '{}';
begin
  select * into target from plans where id = p_plan_id for update;
  -- 067 (B7/R14): the one host rule (plan_host_authorized). It had no
  -- creator binding before, so a leftover token worked for any account.
  if target.id is null or not plan_host_authorized(p_plan_id, p_host_token) then
    raise exception 'Host authorization required' using errcode = '42501';
  end if;

  -- 069 (P4): advance/decide live in plan_transition, shared with expire_plan.
  if p_command in ('advance', 'decide') then
    return plan_transition(p_plan_id, p_command);
  elsif p_command = 'patch' then
    update plans set
      event_time = case when p_patch ? 'event_time' then nullif(p_patch->>'event_time', '')::timestamptz else event_time end,
      -- 069: the label is the claimer's own name (profile, else the text sent),
      -- so it always names the account recorded in plan_booking_owners.
      booking_owner = case when p_patch ? 'booking_owner' then
        case when nullif(clean_app_text(p_patch->>'booking_owner', 80), '') is null then null
             else nullif(clean_display_name(coalesce(
               (select pe.display_name from people pe where pe.auth_user_id = auth.uid()),
               p_patch->>'booking_owner')), '') end
        else booking_owner end,
      booked = case when p_patch ? 'booked' then (p_patch->>'booked')::boolean else booked end
    where id = p_plan_id;
    -- 069: record which account holds the booking claim (the label stays in plans).
    if p_patch ? 'booking_owner' then
      if nullif(clean_app_text(p_patch->>'booking_owner', 80), '') is null then
        delete from plan_booking_owners where plan_id = p_plan_id;
      else
        insert into plan_booking_owners (plan_id, user_id) values (p_plan_id, auth.uid())
        on conflict (plan_id) do update set user_id = excluded.user_id;
      end if;
    end if;
    -- 078: unbooking here clears a claim whose holder is gone, as mark_booked
    -- does, so this older host path can't recreate a claim held by nobody.
    if p_patch ? 'booked' and (p_patch->>'booked')::boolean is false and not exists (
        select 1 from plan_booking_owners b
        join plan_access a on a.plan_id = b.plan_id and a.user_id = b.user_id
        where b.plan_id = p_plan_id) then
      update plans set booking_owner = null where id = p_plan_id;
      delete from plan_booking_owners where plan_id = p_plan_id;
    end if;
  else
    raise exception 'Unsupported plan command';
  end if;

  select * into target from plans where id = p_plan_id;
  return jsonb_build_object('plan', to_jsonb(target) - 'created_by_user_id', 'winner_spot_id', target.winner_spot_id, 'finalists', finalists);
end;
$$;
revoke all on function execute_plan_command(uuid, text, text, jsonb) from public, anon, authenticated;
grant execute on function execute_plan_command(uuid, text, text, jsonb) to authenticated;

-- Plans already in that state: an unbooked claim whose holder is not a
-- member (deleted account, 'Former member'; or no recorded holder at all).
-- While unbooked, a named claim always belongs to a current member.
update plans p set booking_owner = null
where p.booked is not true and p.booking_owner is not null
  and not exists (select 1 from plan_booking_owners b
                  join plan_access a on a.plan_id = b.plan_id and a.user_id = b.user_id
                  where b.plan_id = p.id);
delete from plan_booking_owners b using plans p
where b.plan_id = p.id and p.booked is not true
  and not exists (select 1 from plan_access a where a.plan_id = b.plan_id and a.user_id = b.user_id);

-- 080: the host removes a member, and it sticks -- see migration-080-remove-plan-member.sql.

create table if not exists plan_removed_members (
  plan_id    uuid not null references plans(id) on delete cascade,
  user_id    uuid not null references auth.users(id) on delete cascade,
  removed_at timestamptz not null default now(),
  primary key (plan_id, user_id)
);
alter table plan_removed_members enable row level security;
revoke all on table plan_removed_members from public, anon, authenticated;

create or replace function remove_plan_member(p_plan_id uuid, p_seat_key text)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  uid uuid := auth.uid();
  target plans%rowtype;
  member uuid;
begin
  if not is_permanent_user() or uid is null then
    raise exception 'Sign in to manage this plan' using errcode = '42501';
  end if;

  -- Same lock order as leave_plan (plans, then child rows).
  select * into target from plans where id = p_plan_id for update;
  if target.id is null then
    return jsonb_build_object('result', 'not_found');
  end if;
  if target.created_by_user_id is distinct from uid then
    return jsonb_build_object('result', 'not_host');
  end if;

  select a.user_id into member from plan_access a
  where a.plan_id = p_plan_id and md5(p_plan_id::text || ':' || a.user_id::text) = p_seat_key;
  if member is null then
    return jsonb_build_object('result', 'not_member');
  end if;
  if member = uid then
    return jsonb_build_object('result', 'cannot_remove_host');
  end if;

  if target.booked is not true
     and exists (select 1 from plan_booking_owners b where b.plan_id = p_plan_id and b.user_id = member) then
    update plans set booking_owner = null where id = p_plan_id;
    delete from plan_booking_owners where plan_id = p_plan_id;
  end if;

  if target.status = 'open' then
    delete from votes where plan_id = p_plan_id and user_id = member;
    delete from plan_time_votes where plan_id = p_plan_id and seat_key = p_seat_key;
  end if;
  delete from rsvps where plan_id = p_plan_id and user_id = member;
  if target.status <> 'open' then
    delete from ratings where plan_id = p_plan_id and user_id = member;
  end if;
  delete from plan_access where plan_id = p_plan_id and user_id = member;
  insert into plan_removed_members (plan_id, user_id) values (p_plan_id, member)
  on conflict do nothing;

  return jsonb_build_object('result', 'removed');
end;
$$;
revoke all on function remove_plan_member(uuid, text) from public, anon, authenticated;
grant execute on function remove_plan_member(uuid, text) to authenticated;

-- claim_plan_access: the 067 body verbatim, plus the removed check (080).
create or replace function claim_plan_access(p_plan_id uuid)
returns boolean language plpgsql security definer
set search_path = public, pg_temp as $$
declare
  uid uuid := auth.uid();
  required_age integer;
  age_value integer;
begin
  -- 064: a permanent account is the price of taking part.
  if not is_permanent_user() then
    raise exception 'Sign in to join this plan' using errcode = '42501';
  end if;
  if uid is null then
    raise exception 'Authentication required' using errcode = '42501';
  end if;
  -- 080: key share waits out a remove_plan_member holding this row for
  -- update, so a join can't slip in between its delete and its record.
  perform 1 from plans where id = p_plan_id for key share;
  if not found then return false; end if;
  -- 080: raised, not false (false means no such plan); the message is shown verbatim.
  if exists (select 1 from plan_removed_members where plan_id = p_plan_id and user_id = uid) then
    raise exception 'The host removed you from this plan.' using errcode = '42501';
  end if;
  -- 067 (R6): a joiner meets the same age gate the host met at creation: the
  -- plan's category and every dealt spot. Raised, not false (false means no
  -- such plan); the messages are shown verbatim.
  required_age := plan_required_age(p_plan_id);
  age_value := current_member_age();
  if age_value is null then
    raise exception 'Add your date of birth to join this plan.' using errcode = '42501';
  end if;
  if age_value < required_age then
    raise exception 'This plan is for ages % and up.', required_age using errcode = '42501';
  end if;
  insert into plan_access(plan_id, user_id) values (p_plan_id, uid)
  on conflict do nothing;
  return true;
end; $$;
revoke all on function claim_plan_access(uuid) from public, anon, authenticated;
grant execute on function claim_plan_access(uuid) to authenticated;

-- Security review of 080 (Low): a removed member's write already in flight
-- read plan_access before the removal committed and landed after it. Both
-- membership checks now take the plan row in key share first, so they wait
-- out a remove_plan_member (or leave_plan) holding it for update. The FK's
-- own key share comes only at the end of the statement, after the check.
-- enforce_plan_membership: the 020 body plus that line (votes, rsvps, ratings).
create or replace function enforce_plan_membership()
returns trigger language plpgsql set search_path = public, pg_temp as $$
begin
  perform 1 from plans where id = new.plan_id for key share;
  if auth.uid() is null or not exists (
    select 1 from plan_access a where a.plan_id = new.plan_id and a.user_id = auth.uid()
  ) then
    raise exception 'Plan access required' using errcode = '42501';
  end if;
  return new;
end; $$;

-- set_time_availability: the 073 body plus the same line.
create or replace function set_time_availability(p_plan_id uuid, p_option_id uuid, p_available boolean)
returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  target plans%rowtype;
  seat text := md5(p_plan_id::text || ':' || auth.uid()::text);
begin
  perform 1 from plans where id = p_plan_id for key share;
  if not is_permanent_user() or not exists (
    select 1 from plan_access where plan_id = p_plan_id and user_id = auth.uid()
  ) then
    raise exception 'Plan access required' using errcode = '42501';
  end if;
  select * into target from plans where id = p_plan_id;
  if target.status <> 'open' then
    raise exception 'This plan is decided; its time is set' using errcode = '22023';
  end if;
  if not exists (select 1 from plan_time_options where id = p_option_id and plan_id = p_plan_id) then
    raise exception 'That time is not on this plan' using errcode = '22023';
  end if;
  -- Un-ticking a past time is harmless; ticking one would vote for it.
  if p_available and exists (select 1 from plan_time_options where id = p_option_id and starts_at <= now()) then
    raise exception 'That time has passed' using errcode = '22023';
  end if;
  if p_available then
    insert into plan_time_votes (option_id, plan_id, seat_key) values (p_option_id, p_plan_id, seat)
    on conflict do nothing;
  else
    delete from plan_time_votes where option_id = p_option_id and seat_key = seat;
  end if;
  return jsonb_build_object('option_id', p_option_id, 'available', p_available, 'seat_key', seat);
end; $$;
revoke all on function set_time_availability(uuid, uuid, boolean) from public, anon, authenticated;
grant execute on function set_time_availability(uuid, uuid, boolean) to authenticated;

-- 081: folders that group an account's lists -- see migration-081-folders.sql.

create table if not exists folders (
  id         uuid primary key default gen_random_uuid(),
  person_id  uuid not null references people(id) on delete cascade,
  -- Refused rather than rewritten: clean_app_text (020/068) drops control
  -- and bidi characters and trims, so a name must already be clean.
  name       text not null check (char_length(name) between 1 and 40 and name = clean_app_text(name, 40)),
  -- people.emoji's bounds (1-8 characters, no controls or bidi marks).
  emoji      text not null default '📁' check (
    char_length(emoji) between 1 and 8
    and emoji !~ '[[:cntrl:]]'
    and emoji !~ ('[' || chr(8206) || chr(8207) || chr(8234) || '-' || chr(8238) || chr(8294) || '-' || chr(8297) || ']')
  ),
  created_at timestamptz not null default now(),
  unique (id, person_id)
);
create unique index if not exists folders_name_ci_idx on folders (person_id, lower(name));
alter table folders enable row level security;

drop policy if exists "manage own folders" on folders;
create policy "manage own folders" on folders for all to authenticated
  using (exists (select 1 from people p where p.id = person_id and p.auth_user_id = (select auth.uid())))
  with check (exists (select 1 from people p where p.id = person_id and p.auth_user_id = (select auth.uid())));
revoke all on table folders from anon;

alter table visit_collections add column if not exists folder_id uuid;
alter table moodboards        add column if not exists folder_id uuid;
alter table place_collections add column if not exists folder_id uuid;

alter table visit_collections drop constraint if exists visit_collections_folder_fk;
alter table visit_collections add constraint visit_collections_folder_fk
  foreign key (folder_id, person_id) references folders (id, person_id) on delete set null (folder_id);
alter table moodboards drop constraint if exists moodboards_folder_fk;
alter table moodboards add constraint moodboards_folder_fk
  foreign key (folder_id, person_id) references folders (id, person_id) on delete set null (folder_id);
alter table place_collections drop constraint if exists place_collections_folder_fk;
alter table place_collections add constraint place_collections_folder_fk
  foreign key (folder_id, person_id) references folders (id, person_id) on delete set null (folder_id);

create index if not exists visit_collections_folder_idx on visit_collections (folder_id) where folder_id is not null;
create index if not exists moodboards_folder_idx        on moodboards (folder_id) where folder_id is not null;
create index if not exists place_collections_folder_idx on place_collections (folder_id) where folder_id is not null;

-- 083: members get 40 photos a minute, 150 a day -- see migration-083-member-photo-quota.sql.
create or replace function consume_app_quota(p_secret text, p_scope text)
returns boolean language plpgsql security definer set search_path = public, extensions, pg_temp as $$
declare uid uuid := auth.uid(); minute_start timestamptz := date_trunc('minute',now()); day_start timestamptz := date_trunc('day',now()); current_count integer; minute_limit integer; day_limit integer;
begin
  if not valid_control_secret(p_secret) or uid is null
     or p_scope not in ('smart-search','plan-create','place-import','spot-deal','plan-command','place-photo') then
    raise exception 'Server authorization required' using errcode='42501';
  end if;
  -- 022: 'spot-deal' gets its own bucket. Dealing happens before a plan
  -- exists and is re-rolled repeatedly, so sharing plan-create's bucket
  -- would lock a user out of creating the plan they were dealing for.
  -- 030: 'plan-command' gets its own bucket too -- was the only app/api/**
  -- route with zero rate limiting.
  minute_limit := case p_scope
    when 'smart-search' then 10 when 'plan-create' then 12 when 'spot-deal' then 30
    when 'plan-command' then 20 when 'place-photo' then 120 else 20 end;
  day_limit := case p_scope
    when 'smart-search' then 30 when 'plan-create' then 50 when 'spot-deal' then 300
    when 'plan-command' then 100 when 'place-photo' then 400 else 200 end;
  insert into app_rate_limits values(p_scope||'-minute',uid::text,minute_start,1)
    on conflict(scope,subject,window_start) do update set request_count=app_rate_limits.request_count+1
    returning request_count into current_count;
  if current_count > minute_limit then return false; end if;
  insert into app_rate_limits values(p_scope||'-day',uid::text,day_start,1)
    on conflict(scope,subject,window_start) do update set request_count=app_rate_limits.request_count+1
    returning request_count into current_count;
  if current_count > day_limit then return false; end if;
  if p_scope = 'smart-search' then
    insert into app_rate_limits values('smart-search-global','global',day_start,1)
      on conflict(scope,subject,window_start) do update set request_count=app_rate_limits.request_count+1
      returning request_count into current_count;
    return current_count <= 300;
  end if;
  -- 063: every place-photo call is billable; guests can mint identities, so
  -- a global daily ceiling bounds the bill, not just the per-user cap.
  if p_scope = 'place-photo' then
    insert into app_rate_limits values('place-photo-global','global',day_start,1)
      on conflict(scope,subject,window_start) do update set request_count=app_rate_limits.request_count+1
      returning request_count into current_count;
    return current_count <= 1500;
  end if;
  return true;
end; $$;
-- 021: signed-in sessions only. Quota is keyed on uid::text and the body
-- raises when auth.uid() is null, so anon could never spend quota anyway.
revoke all on function consume_app_quota(text,text) from public, anon, authenticated;
grant execute on function consume_app_quota(text,text) to authenticated;

-- 082: in-plan custom spots keep their details; narrower spot UPDATE; no anon grants on zero-policy tables -- see migration-082-spot-edits-and-anon-grants.sql.

create or replace function public.protect_spots_in_plans_on_update()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  if old.source = 'custom'
     and (new.name, new.area, new.category, new.minimum_age, new.latitude, new.longitude)
         is distinct from (old.name, old.area, old.category, old.minimum_age, old.latitude, old.longitude)
     and (exists (select 1 from plan_spots x where x.spot_id = old.id)
          or exists (select 1 from votes x where x.spot_id = old.id)
          or exists (select 1 from ratings x where x.spot_id = old.id)
          or exists (select 1 from plans x where x.winner_spot_id = old.id)) then
    raise exception 'This place is part of a plan, so its details can''t change.'
      using errcode = '42501',
            hint = 'It''s in a plan; make it private instead.';
  end if;
  return new;
end;
$$;
-- A trigger function; no client role needs EXECUTE (the 021/024 trap).
revoke all on function public.protect_spots_in_plans_on_update() from public, anon, authenticated;

drop trigger if exists spots_protect_in_plans_on_update on spots;
create trigger spots_protect_in_plans_on_update
  before update of name, area, category, minimum_age, latitude, longitude on spots
  for each row execute function public.protect_spots_in_plans_on_update();

revoke update on spots from anon, authenticated;
grant update (name, area, visibility) on spots to authenticated;

revoke all on table member_ages, app_rate_limits, security_events, friend_invites, plan_host_tokens from anon;
-- Security review of 082 (Low): the same for authenticated where no client
-- path needs any. These have zero policies (020 dropped "attach host token"
-- and "read own age"), so only definer functions, running as owner, touch
-- them. member_ages and friend_invites keep authenticated's grants for now:
-- RLS still refuses every row, and readMemberAge's legacy fallback reads it.
revoke all on table app_rate_limits, security_events, plan_host_tokens from authenticated;
-- Supabase's default grants also give both client roles TRUNCATE (which
-- RLS does not govern), REFERENCES and TRIGGER on every public table. None
-- is reachable through PostgREST; none is needed. Gone on these five.
revoke truncate, references, trigger on table member_ages, app_rate_limits, security_events, friend_invites, plan_host_tokens from anon, authenticated;

-- 084: deadlines fire on their own -- see migration-084-expire-due-plans.sql.
-- The pg_cron job (every 5 min, expire_due_plans(50)) is scheduled by that
-- migration only, like 031's purge job: a scratch project may lack pg_cron.

create or replace function advance_due_plan(p_plan_id uuid)
returns text language plpgsql security definer set search_path = public, extensions, pg_temp as $$
declare
  target plans%rowtype;
begin
  select * into target from plans where id = p_plan_id for update;
  if target.status = 'decided' then
    return 'already_decided';
  elsif target.deadline is null or target.deadline > now() then
    return 'not_due';
  elsif target.stage = 'pool' then
    perform plan_transition(p_plan_id, 'advance');
    return 'advanced';
  elsif target.stage = 'final' then
    perform plan_transition(p_plan_id, 'decide');
    return 'decided';
  end if;
  return 'not_due';
end; $$;
-- Internal: expire_plan and expire_due_plans call it; no client role may.
revoke all on function advance_due_plan(uuid) from public, anon, authenticated;

-- expire_plan: the 069 body with its stage branch replaced by the shared call.
create or replace function expire_plan(p_plan_id uuid)
returns jsonb language plpgsql security definer set search_path = public, extensions, pg_temp as $$
declare
  target plans%rowtype;
  outcome text;
  finalists uuid[];
begin
  if not is_permanent_user() or not exists (
    select 1 from plan_access where plan_id = p_plan_id and user_id = auth.uid()
  ) then
    raise exception 'Plan access required' using errcode = '42501';
  end if;

  outcome := advance_due_plan(p_plan_id);

  select * into target from plans where id = p_plan_id;
  select coalesce(array_agg(spot_id order by pool_number), '{}') into finalists
    from plan_spots where plan_id = p_plan_id and advanced;
  return jsonb_build_object('result', outcome, 'plan', to_jsonb(target) - 'created_by_user_id',
    'winner_spot_id', target.winner_spot_id, 'finalists', finalists);
end; $$;
revoke all on function expire_plan(uuid) from public, anon, authenticated;
grant execute on function expire_plan(uuid) to authenticated;

-- Sweep failures, for the owner to query. RLS on, no policies, no client grants, not published.
create table if not exists plan_sweep_failures (
  plan_id   uuid primary key references plans(id) on delete cascade,
  failed_at timestamptz not null default now(),
  sqlstate  text not null,
  attempts  integer not null default 1
);
alter table plan_sweep_failures enable row level security;
revoke all on table plan_sweep_failures from public, anon, authenticated;

create or replace function expire_due_plans(p_limit integer default 50)
returns integer language plpgsql security definer set search_path = public, extensions, pg_temp as $$
declare
  due uuid;
  moved integer := 0;
begin
  for due in
    select id from plans
    where status = 'open' and deadline <= now()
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

-- The sweep's read: open plans by deadline.
create index if not exists plans_open_deadline_idx on plans (deadline) where status = 'open';

-- ── 085 (staged): place ranking, community scores, "I went here" ──────────
-- See supabase/migration-085-place-ranking.sql for the reasoning.
create table if not exists place_rankings (
  person_id  uuid not null references people(id) on delete cascade,
  spot_id    uuid not null references spots(id) on delete cascade,
  bucket     text not null check (bucket in ('loved', 'fine', 'meh')),
  -- A sort key, renumbered 1..n inside the bucket on every write.
  position   numeric not null,
  score      numeric(3,1) not null check (score between 0 and 10),
  answers    jsonb not null default '{}'::jsonb check (pg_column_size(answers) <= 300),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  primary key (person_id, spot_id)
);
create index if not exists place_rankings_order_idx on place_rankings (person_id, bucket, position);
create index if not exists place_rankings_spot_idx  on place_rankings (spot_id);
alter table place_rankings enable row level security;
revoke all on table place_rankings from public, anon, authenticated;
grant select on table place_rankings to authenticated;

drop policy if exists "read own rankings" on place_rankings;
create policy "read own rankings" on place_rankings for select to authenticated
  using ((select is_permanent_user()) and exists (
    select 1 from people p where p.id = person_id and p.auth_user_id = (select auth.uid())));

-- The caller's profile id, or null (no account, a guest, or no profile yet).
create or replace function my_person_id()
returns uuid language sql stable security definer set search_path = public, pg_temp as $$
  select p.id from people p
  where p.auth_user_id = auth.uid() and (select is_permanent_user())
$$;
revoke all on function my_person_id() from public, anon, authenticated;
grant execute on function my_person_id() to authenticated;

-- The places the spots read policy lets this account see, minus retired
-- curated ones: what may be logged or ranked.
create or replace function spot_visible_to_me(p_spot uuid)
returns boolean language sql stable security definer set search_path = public, pg_temp as $$
  select exists (
    select 1 from spots s where s.id = p_spot and (
      (s.source = 'curated' and s.visibility <> 'private')
      or s.visibility = 'community'
      or s.created_by_user_id = auth.uid()
      or exists (select 1 from plan_spots ps join plan_access a on a.plan_id = ps.plan_id
                 where ps.spot_id = s.id and a.user_id = auth.uid())))
$$;
revoke all on function spot_visible_to_me(uuid) from public, anon, authenticated;

-- The three chips after a ranking. Refused, never rewritten: an object whose
-- keys are only these, each with its small set of values.
create or replace function valid_ranking_answers(p jsonb)
returns boolean language sql immutable set search_path = public, pg_temp as $$
  select jsonb_typeof(p) = 'object'
    and not exists (select 1 from jsonb_object_keys(p) k where k not in ('vibe', 'value', 'again'))
    and (not p ? 'vibe'  or (jsonb_typeof(p->'vibe') = 'string' and (p->>'vibe') ~ '^[a-z][a-z-]{0,23}$'))
    and (not p ? 'value' or (p->>'value') in ('great', 'fair', 'pricey'))
    and (not p ? 'again' or jsonb_typeof(p->'again') = 'boolean')
$$;
revoke all on function valid_ranking_answers(jsonb) from public, anon, authenticated;

-- Renumber one bucket 1..n (keeping its order) and rescore it.
create or replace function rescore_ranking_bucket(p_person uuid, p_bucket text)
returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare
  lo numeric := case p_bucket when 'loved' then 7 when 'fine' then 4 else 0 end;
  hi numeric := case p_bucket when 'loved' then 10 when 'fine' then 7 else 4 end;
begin
  with ordered as (
    select spot_id, row_number() over (order by position, spot_id) as rn, count(*) over () as n
    from place_rankings where person_id = p_person and bucket = p_bucket
  )
  update place_rankings r
  set position = o.rn,
      score = round(lo + (hi - lo) * (o.n - (o.rn - 1)) / o.n, 1)
  from ordered o
  where r.person_id = p_person and r.spot_id = o.spot_id
    and (r.position is distinct from o.rn or r.score is distinct from round(lo + (hi - lo) * (o.n - (o.rn - 1)) / o.n, 1));
end $$;
revoke all on function rescore_ranking_bucket(uuid, text) from public, anon, authenticated;

-- Rank (or re-rank) a place: in p_bucket, just below p_after_spot (the place
-- judged better) and just above p_before_spot (judged worse). Either may be
-- null: no p_after_spot = the top of the bucket, no p_before_spot = the
-- bottom. A neighbour that isn't in that bucket of your own list is refused.
create or replace function rank_place(
  p_spot uuid,
  p_bucket text,
  p_after_spot uuid default null,
  p_before_spot uuid default null,
  p_answers jsonb default '{}'::jsonb
) returns jsonb
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  me uuid := my_person_id();
  old_bucket text;
  above numeric;
  below numeric;
begin
  if me is null then
    raise exception 'Sign in to rank places' using errcode = '42501';
  end if;
  if p_bucket is null or p_bucket not in ('loved', 'fine', 'meh') then
    raise exception 'Pick loved, fine or meh' using errcode = '22023';
  end if;
  if p_answers is not null and not valid_ranking_answers(p_answers) then
    raise exception 'Those answers are not ones this asks' using errcode = '22023';
  end if;
  if p_spot is null or p_spot = p_after_spot or p_spot = p_before_spot then
    return jsonb_build_object('result', 'bad_neighbours');
  end if;
  if not spot_visible_to_me(p_spot)
     or not exists (select 1 from visits v where v.person_id = me and v.spot_id = p_spot) then
    return jsonb_build_object('result', 'not_visited');
  end if;

  -- One writer per person at a time: every write renumbers that person's bucket.
  perform pg_advisory_xact_lock(hashtextextended('place_rankings:' || me::text, 0));

  select bucket into old_bucket from place_rankings where person_id = me and spot_id = p_spot;

  if p_after_spot is not null then
    select position into above from place_rankings
    where person_id = me and spot_id = p_after_spot and bucket = p_bucket;
    if above is null then return jsonb_build_object('result', 'bad_neighbours'); end if;
  end if;
  if p_before_spot is not null then
    select position into below from place_rankings
    where person_id = me and spot_id = p_before_spot and bucket = p_bucket;
    if below is null then return jsonb_build_object('result', 'bad_neighbours'); end if;
  end if;

  -- A fractional slot between the neighbours; the rescore renumbers 1..n.
  -- Neither given: the top of the bucket.
  insert into place_rankings as r (person_id, spot_id, bucket, position, score, answers)
  values (me, p_spot, p_bucket,
    case
      when above is not null and below is not null then (above + below) / 2
      when above is not null then above + 0.5
      when below is not null then below - 0.5
      else coalesce((select min(position) from place_rankings
                     where person_id = me and bucket = p_bucket and spot_id <> p_spot), 1) - 0.5
    end,
    0, coalesce(p_answers, '{}'::jsonb))
  on conflict (person_id, spot_id) do update
    set bucket = excluded.bucket,
        position = excluded.position,
        answers = case when p_answers is null then r.answers else excluded.answers end,
        updated_at = now();

  perform rescore_ranking_bucket(me, p_bucket);
  if old_bucket is not null and old_bucket <> p_bucket then
    perform rescore_ranking_bucket(me, old_bucket);
  end if;

  return jsonb_build_object('result', 'ranked', 'score',
    (select score from place_rankings where person_id = me and spot_id = p_spot));
end $$;
revoke all on function rank_place(uuid, text, uuid, uuid, jsonb) from public, anon, authenticated;
grant execute on function rank_place(uuid, text, uuid, uuid, jsonb) to authenticated;

create or replace function unrank_place(p_spot uuid)
returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  me uuid := my_person_id();
  gone text;
begin
  if me is null then
    raise exception 'Sign in to rank places' using errcode = '42501';
  end if;
  perform pg_advisory_xact_lock(hashtextextended('place_rankings:' || me::text, 0));
  -- place_rankings_after_delete rescores what's left.
  delete from place_rankings where person_id = me and spot_id = p_spot returning bucket into gone;
  if gone is null then
    return jsonb_build_object('result', 'not_ranked');
  end if;
  return jsonb_build_object('result', 'unranked');
end $$;
revoke all on function unrank_place(uuid) from public, anon, authenticated;
grant execute on function unrank_place(uuid) to authenticated;

-- Your list, best first: loved, then fine, then meh, each by position.
create or replace function my_ranking()
returns table (
  spot_id uuid, bucket text, "position" numeric, score numeric, answers jsonb, updated_at timestamptz,
  name text, area text, category text, photo_url text, photo_attribution text, google_place_id text
)
language sql stable security definer set search_path = public, pg_temp as $$
  select r.spot_id, r.bucket, r.position, r.score, r.answers, r.updated_at,
         s.name, s.area, s.category, s.photo_url, s.photo_attribution, s.google_place_id
  from place_rankings r
  join spots s on s.id = r.spot_id
  where r.person_id = my_person_id()
  order by case r.bucket when 'loved' then 0 when 'fine' then 1 else 2 end, r.position
$$;
revoke all on function my_ranking() from public, anon, authenticated;
grant execute on function my_ranking() to authenticated;

-- How many people ranked a place, as a band: an exact count would let a
-- watcher back one person's score out of the mean.
create or replace function raters_band(n bigint)
returns text language sql immutable set search_path = public, pg_temp as $$
  select case when n >= 50 then '50+' when n >= 20 then '20+' when n >= 10 then '10+' else '5+' end
$$;
revoke all on function raters_band(bigint) from public, anon, authenticated;

-- Community scores: the mean of members' scores, only for places at least
-- five people have ranked, with the count as a band. Never who.
create or replace function place_scores(p_spot_ids uuid[])
returns table (spot_id uuid, score numeric, raters text)
language sql stable security definer set search_path = public, pg_temp as $$
  select r.spot_id, round(avg(r.score), 1), raters_band(count(*))
  from place_rankings r
  where r.spot_id = any (p_spot_ids[1:200]) and (select is_permanent_user())
  group by r.spot_id
  having count(*) >= 5
$$;
revoke all on function place_scores(uuid[]) from public, anon, authenticated;
grant execute on function place_scores(uuid[]) to authenticated;

-- Discover's "Top places": the best community scores (5+ raters) among
-- visible curated places, Dubai-wide or in one area.
create or replace function top_places(p_area text default null, p_limit integer default 20)
returns table (
  spot_id uuid, name text, area text, category text, photo_url text, photo_attribution text,
  google_place_id text, score numeric, raters text
)
language sql stable security definer set search_path = public, pg_temp as $$
  select s.id, s.name, s.area, s.category, s.photo_url, s.photo_attribution, s.google_place_id,
         round(avg(r.score), 1) as score, raters_band(count(*)) as raters
  from place_rankings r
  join spots s on s.id = r.spot_id
  where (select is_permanent_user())
    and s.source = 'curated' and s.visibility <> 'private'
    and (p_area is null or lower(s.area) = lower(p_area))
  group by s.id
  having count(*) >= 5
  order by avg(r.score) desc, count(*) desc, s.name
  limit least(greatest(coalesce(p_limit, 20), 1), 50)
$$;
revoke all on function top_places(text, integer) from public, anon, authenticated;
grant execute on function top_places(text, integer) to authenticated;

-- Manual visits per person per Dubai day. A counter, not a count of rows:
-- deleting a visit must not hand the slot back.
create table if not exists manual_visit_counts (
  person_id uuid not null references people(id) on delete cascade,
  day       date not null,
  n         integer not null default 0,
  primary key (person_id, day)
);
alter table manual_visit_counts enable row level security;
revoke all on table manual_visit_counts from public, anon, authenticated;

-- "I went here": a visit with no plan, on a place you can see, not in the
-- future, at most five a Dubai day. The only way a plan-less visit is written.
create or replace function log_visit(p_spot uuid, p_visited_at timestamptz default null)
returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  me uuid := my_person_id();
  v_at timestamptz := coalesce(p_visited_at, now());
  today date := (now() at time zone 'Asia/Dubai')::date;
  used integer;
  new_id uuid;
begin
  if me is null then
    raise exception 'Sign in to log a visit' using errcode = '42501';
  end if;
  if v_at > now() + interval '5 minutes' or v_at < now() - interval '5 years' then
    return jsonb_build_object('result', 'bad_date');
  end if;
  if not spot_visible_to_me(p_spot) then
    return jsonb_build_object('result', 'not_found');
  end if;

  insert into manual_visit_counts as c (person_id, day, n) values (me, today, 1)
  on conflict (person_id, day) do update set n = c.n + 1
  returning n into used;
  if used > 5 then
    raise exception using errcode = 'P0001', message = 'manual visit limit';
  end if;

  insert into visits (person_id, spot_id, plan_id, visited_at)
  values (me, p_spot, null, v_at)
  returning id into new_id;
  return jsonb_build_object('result', 'logged', 'visit_id', new_id);
exception when sqlstate 'P0001' then
  -- The counter's increment rolls back with the block: the limit stays at five.
  return jsonb_build_object('result', 'limited');
end $$;
revoke all on function log_visit(uuid, timestamptz) from public, anon, authenticated;
grant execute on function log_visit(uuid, timestamptz) to authenticated;

-- A plan visit is the plan's winner, once the outing is past, by a member.
create or replace function visit_plan_spot_allowed(p_plan_id uuid, p_spot_id uuid)
returns boolean language sql stable security definer set search_path = public, pg_temp as $$
  select exists (
    select 1 from plans p
    join plan_access a on a.plan_id = p.id and a.user_id = auth.uid()
    where p.id = p_plan_id and p.status = 'decided' and p.winner_spot_id = p_spot_id
      and coalesce(p.event_time, p.decided_at + interval '3 hours') <= now())
$$;
revoke all on function visit_plan_spot_allowed(uuid, uuid) from public, anon, authenticated;
grant execute on function visit_plan_spot_allowed(uuid, uuid) to authenticated;

-- Plan-less visits only through log_visit (its cap keeps 086's points honest).
drop policy if exists "log own visits" on visits;
create policy "log own visits" on visits for insert to authenticated
  with check (
    plan_id is not null
    and exists (select 1 from people p where p.id = person_id and p.auth_user_id = (select auth.uid()))
    and visit_plan_spot_allowed(plan_id, spot_id)
  );

-- Server time only, and a visit date that stays plausible after it's edited.
create or replace function visits_server_time() returns trigger
language plpgsql set search_path = public, pg_temp as $$
begin
  if tg_op = 'INSERT' then
    new.created_at := now();
  end if;
  if new.visited_at > now() + interval '1 day' or new.visited_at < timestamptz '2000-01-01' then
    raise exception 'That date is not one a visit can have' using errcode = '22008';
  end if;
  return new;
end $$;
drop trigger if exists visits_server_time on visits;
create trigger visits_server_time before insert or update of visited_at on visits
  for each row execute function visits_server_time();

create or replace function visit_photos_server_time() returns trigger
language plpgsql set search_path = public, pg_temp as $$
begin
  new.created_at := now();
  return new;
end $$;
drop trigger if exists visit_photos_server_time on visit_photos;
create trigger visit_photos_server_time before insert on visit_photos
  for each row execute function visit_photos_server_time();

-- A ranking goes with the last visit to that place.
create or replace function unrank_unvisited() returns trigger
language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if not exists (select 1 from visits v where v.person_id = old.person_id and v.spot_id = old.spot_id) then
    delete from place_rankings where person_id = old.person_id and spot_id = old.spot_id;
  end if;
  return null;
end $$;
revoke all on function unrank_unvisited() from public, anon, authenticated;
drop trigger if exists visits_unrank_unvisited on visits;
create trigger visits_unrank_unvisited after delete on visits
  for each row execute function unrank_unvisited();

-- Whatever removes a ranking (unrank, a deleted visit or spot, a deleted
-- account's cascade), what's left of that bucket is renumbered and rescored.
create or replace function rescore_after_unrank() returns trigger
language plpgsql security definer set search_path = public, pg_temp as $$
begin
  perform rescore_ranking_bucket(old.person_id, old.bucket);
  return null;
end $$;
revoke all on function rescore_after_unrank() from public, anon, authenticated;
drop trigger if exists place_rankings_after_delete on place_rankings;
create trigger place_rankings_after_delete after delete on place_rankings
  for each row execute function rescore_after_unrank();

-- ── 086 (staged): leaderboards ──────────────────────────────────────────────
-- See supabase/migration-086-leaderboards.sql for the reasoning.
alter table people add column if not exists hide_from_boards boolean not null default false;

-- "Sara Ahmed" -> "Sara A.", "Sara" -> "Sara"; never more than a first name
-- and an initial.
create or replace function board_label(p_name text)
returns text language sql immutable set search_path = public, pg_temp as $$
  select case
    when parts is null or array_length(parts, 1) is null then 'Member'
    when array_length(parts, 1) = 1 then left(parts[1], 20)
    else left(parts[1], 20) || ' ' || upper(left(parts[array_length(parts, 1)], 1)) || '.'
  end
  from (select regexp_split_to_array(nullif(trim(coalesce(p_name, '')), ''), '\s+') as parts) x
$$;
revoke all on function board_label(text) from public, anon, authenticated;

-- Everyone's points since p_since (null = all time), optionally only for
-- activity at places in one area. Internal: callable only by leaderboard.
create or replace function board_points(p_since timestamptz, p_area text)
returns table (person_id uuid, points integer)
language sql stable security definer set search_path = public, pg_temp as $$
  with counted as (
    select s.id, lower(s.area) as area from spots s
    where s.source = 'curated' and s.visibility <> 'private'
      and (p_area is null or lower(s.area) = lower(p_area))
  ),
  -- Plans the group actually decided: two or more accounts voted, and the
  -- winner is a curated place.
  group_plans as (
    select p.id, p.created_by_user_id, p.decided_at, lower(w.area) as area
    from plans p
    join spots w on w.id = p.winner_spot_id and w.source = 'curated' and w.visibility <> 'private'
    where p.status = 'decided'
      and (select count(distinct v.user_id) from votes v where v.plan_id = p.id and v.user_id is not null) >= 2
  ),
  first_visits as (
    select v.person_id, v.spot_id, c.area, min(v.created_at) as at
    from visits v join counted c on c.id = v.spot_id
    where v.plan_id is null or v.plan_id in (select g.id from group_plans g)
    group by v.person_id, v.spot_id, c.area
  ),
  -- At most five new places earn a Dubai day, however they were logged.
  earned as (
    select fv.*, row_number() over (
      partition by fv.person_id, (fv.at at time zone 'Asia/Dubai')::date order by fv.at, fv.spot_id) as nth
    from first_visits fv
  ),
  places as (
    select e.person_id, count(*) * 10 as pts from earned e
    where e.nth <= 5 and (p_since is null or e.at >= p_since) group by e.person_id
  ),
  areas as (
    select fa.person_id, count(*) * 20 as pts from (
      select e.person_id, e.area, min(e.at) as at from earned e where e.nth <= 5 group by e.person_id, e.area
    ) fa
    where p_area is null and (p_since is null or fa.at >= p_since) group by fa.person_id
  ),
  ranked as (
    select r.person_id, count(*) * 5 as pts from place_rankings r join counted c on c.id = r.spot_id
    where p_since is null or r.created_at >= p_since group by r.person_id
  ),
  hosted as (
    select h.person_id, sum(least(h.n, 2)) * 15 as pts from (
      select pe.id as person_id, (g.decided_at at time zone 'Asia/Dubai')::date as day, count(*) as n
      from group_plans g
      join people pe on pe.auth_user_id = g.created_by_user_id
      where (p_since is null or g.decided_at >= p_since)
        and (p_area is null or g.area = lower(p_area))
      group by pe.id, day
    ) h group by h.person_id
  ),
  photos as (
    select d.person_id, sum(least(d.n, 5)) * 3 as pts from (
      select ph.person_id, (ph.created_at at time zone 'Asia/Dubai')::date as day, count(*) as n
      from visit_photos ph
      join visits v on v.id = ph.visit_id and v.person_id = ph.person_id
      join counted c on c.id = v.spot_id
      where p_since is null or ph.created_at >= p_since
      group by ph.person_id, day
    ) d group by d.person_id
  )
  select u.person_id, sum(u.pts)::integer
  from (
    select * from places union all select * from areas union all select * from ranked
    union all select * from hosted union all select * from photos
  ) u
  group by u.person_id
$$;
revoke all on function board_points(timestamptz, text) from public, anon, authenticated;

-- One board. p_scope: 'dubai' | 'area' (p_key = the area) | 'place' (p_key =
-- the spot id; you and your friends only) | 'friends'. p_period: 'month' | 'all'. The top p_limit rows,
-- plus your own row wherever you stand (rank null when you have no points yet).
create or replace function leaderboard(
  p_scope text,
  p_key text default null,
  p_period text default 'all',
  p_limit integer default 20
) returns table (rank integer, player_key text, label text, emoji text, points integer, band text, is_me boolean)
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare
  me uuid := my_person_id();
  since timestamptz;
  lim integer := least(greatest(coalesce(p_limit, 20), 1), 100);
  spot uuid;
  -- Differs per board, so one person's rows can't be joined across boards.
  salt text := p_scope || ':' || coalesce(lower(trim(p_key)), '') || ':' || p_period || ':';
begin
  if me is null then
    raise exception 'Sign in to see the leaderboards' using errcode = '42501';
  end if;
  if p_scope is null or p_scope not in ('dubai', 'area', 'place', 'friends') then
    raise exception 'Unknown board' using errcode = '22023';
  end if;
  if p_period is null or p_period not in ('month', 'all') then
    raise exception 'Unknown period' using errcode = '22023';
  end if;
  if p_scope in ('area', 'place') and nullif(trim(coalesce(p_key, '')), '') is null then
    raise exception 'This board needs a place or an area' using errcode = '22023';
  end if;
  since := case when p_period = 'month'
    then date_trunc('month', now() at time zone 'Asia/Dubai') at time zone 'Asia/Dubai' end;

  if p_scope = 'place' then
    if p_key !~ '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$' then
      raise exception 'Unknown place' using errcode = '22023';
    end if;
    spot := p_key::uuid;
    return query
      with rows as (
        select r.person_id, r.score, r.bucket
        from place_rankings r
        join people pe on pe.id = r.person_id
        join spots s on s.id = r.spot_id and s.source = 'curated' and s.visibility <> 'private'
        where r.spot_id = spot
          and (pe.id = me or exists (select 1 from friendships f where f.person_id = me and f.friend_id = pe.id))
          and (since is null or r.updated_at >= since)
      ),
      ranked as (
        select rw.*, rank() over (order by rw.score desc)::integer as rk from rows rw
      )
      select rk.rk, md5(salt || rk.person_id::text), board_label(pe.display_name), pe.emoji,
             null::integer, rk.bucket, rk.person_id = me
      from ranked rk join people pe on pe.id = rk.person_id
      where rk.rk <= lim or rk.person_id = me
      order by rk.rk, board_label(pe.display_name);
    return;
  end if;

  return query
    with pts as (
      select bp.person_id, bp.points from board_points(since, case when p_scope = 'area' then trim(p_key) end) bp
    ),
    eligible as (
      select pe.id as person_id, coalesce(pts.points, 0) as points
      from people pe
      left join pts on pts.person_id = pe.id
      where case p_scope
        when 'friends' then pe.id = me or exists (
          select 1 from friendships f where f.person_id = me and f.friend_id = pe.id)
        else pe.id = me or (not pe.hide_from_boards and coalesce(pts.points, 0) > 0)
      end
    ),
    ranked as (
      select e.*, case when e.points > 0 then (rank() over (order by e.points desc))::integer end as rk
      from eligible e
    )
    select rk.rk, md5(salt || rk.person_id::text), board_label(pe.display_name), pe.emoji,
           rk.points, null::text, rk.person_id = me
    from ranked rk join people pe on pe.id = rk.person_id
    where (rk.rk is not null and rk.rk <= lim) or rk.person_id = me
    order by rk.rk nulls last, board_label(pe.display_name);
end $$;
revoke all on function leaderboard(text, text, text, integer) from public, anon, authenticated;
grant execute on function leaderboard(text, text, text, integer) to authenticated;

-- ── 087 (staged): per-account daily plan-create cap ────────────────────────
-- See supabase/migration-087-plan-create-cap.sql for the reasoning.
create table if not exists plan_create_counts (
  user_id uuid not null references auth.users(id) on delete cascade,
  day     date not null,
  n       integer not null default 0,
  primary key (user_id, day)
);
alter table plan_create_counts enable row level security;
revoke all on table plan_create_counts from public, anon, authenticated;

create or replace function enforce_plan_create_cap() returns trigger
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  uid uuid := auth.uid();
  used integer;
begin
  if uid is null then
    return new;
  end if;
  insert into plan_create_counts as c (user_id, day, n)
  values (uid, (now() at time zone 'Asia/Dubai')::date, 1)
  on conflict (user_id, day) do update set n = c.n + 1
  returning n into used;
  if used > 50 then
    -- The whole insert rolls back, the counter's increment with it.
    raise exception 'Too many plans started today. Try again tomorrow.' using errcode = 'PC429';
  end if;
  return new;
end $$;
revoke all on function enforce_plan_create_cap() from public, anon, authenticated;

drop trigger if exists plans_create_cap on plans;
create trigger plans_create_cap before insert on plans
  for each row execute function enforce_plan_create_cap();

-- ── 088 (staged): crew match and crew streak ──────────────────────────────
-- See supabase/migration-088-crew-match.sql for the reasoning.
-- The composer's five groups of kinds (components/categoryGroups.ts).
create or replace function category_group(p_category text)
returns text language sql immutable set search_path = public, pg_temp as $$
  select case
    when p_category in ('dinner', 'cafe', 'brunch', 'dessert', 'shisha') then 'food'
    when p_category in ('vibes', 'nightlife', 'live_music', 'karaoke') then 'night'
    when p_category in ('beach', 'beach_club', 'water') then 'water'
    when p_category in ('sports', 'padel', 'adventure', 'outdoors', 'games') then 'active'
    when p_category in ('movie', 'culture', 'wellness', 'shopping', 'family', 'escape') then 'leisure'
  end
$$;
revoke all on function category_group(text) from public, anon, authenticated;

-- The friend's account, or a refusal: only someone in my friendships.
create or replace function crew_friend_account(p_friend uuid)
returns uuid language plpgsql stable security definer set search_path = public, pg_temp as $$
declare
  me uuid := my_person_id();
  account uuid;
begin
  if me is null then
    raise exception 'Sign in to see this' using errcode = '42501';
  end if;
  select pe.auth_user_id into account
  from friendships f join people pe on pe.id = f.friend_id
  where f.person_id = me and f.friend_id = p_friend and f.friend_id <> me;
  if account is null then
    raise exception 'Only for your friends' using errcode = '42501';
  end if;
  return account;
end $$;
revoke all on function crew_friend_account(uuid) from public, anon, authenticated;

-- The rankings part, once a Dubai day per pair (either order).
create table if not exists crew_rank_snapshots (
  person_a  uuid not null references people(id) on delete cascade,
  person_b  uuid not null references people(id) on delete cascade,
  day       date not null,
  places    integer not null,
  agreement numeric,
  primary key (person_a, person_b),
  check (person_a < person_b)
);
alter table crew_rank_snapshots enable row level security;
revoke all on table crew_rank_snapshots from public, anon, authenticated;

create or replace function crew_match(p_friend uuid)
returns jsonb language plpgsql volatile security definer set search_path = public, pg_temp as $$
declare
  me uuid := my_person_id();
  them uuid := crew_friend_account(p_friend);
  my_account uuid := auth.uid();
  rounds integer; rounds_agreed integer;
  ranked integer; ranked_agreement numeric;
  today date := (now() at time zone 'Asia/Dubai')::date;
  snap crew_rank_snapshots%rowtype;
  kinds_union integer; kinds_shared integer;
  signals integer;
  plans_part numeric; rankings_part numeric; categories_part numeric;
  total numeric; weight numeric;
  split text;
begin
  -- (a) Rounds of shared plans where both voted: the same place, or not.
  with mine as (
    select v.plan_id, v.phase, v.pool_number, array_agg(v.spot_id) as spots, max(p.category) as category
    from votes v join plans p on p.id = v.plan_id
    where v.user_id = my_account and v.value
      and exists (select 1 from plan_access a where a.plan_id = v.plan_id and a.user_id = them)
    group by v.plan_id, v.phase, v.pool_number
  ),
  theirs as (
    select v.plan_id, v.phase, v.pool_number, array_agg(v.spot_id) as spots
    from votes v
    where v.user_id = them and v.value
      and exists (select 1 from plan_access a where a.plan_id = v.plan_id and a.user_id = my_account)
    group by v.plan_id, v.phase, v.pool_number
  ),
  both_rounds as (
    select m.category, (m.spots && t.spots) as agreed
    from mine m join theirs t using (plan_id, phase, pool_number)
  ),
  -- The group where our votes agree least, from groups with 3+ shared rounds.
  by_group as (
    select category_group(category) as grp, count(*) as n,
           avg(case when agreed then 1.0 else 0.0 end) as agreement
    from both_rounds
    where category_group(category) is not null
    group by category_group(category)
  )
  select
    (select count(*) from both_rounds),
    (select count(*) filter (where agreed) from both_rounds),
    (select g.grp from by_group g where g.n >= 3 and g.agreement < 0.6 order by g.agreement, g.grp limit 1)
  into rounds, rounds_agreed, split;

  -- (b) Places both ranked, same bucket or not: today's snapshot, or take it now.
  select * into snap from crew_rank_snapshots
  where person_a = least(me, p_friend) and person_b = greatest(me, p_friend);
  if snap.day is distinct from today then
    select count(*), avg(case when a.bucket = b.bucket then 1.0 else 0.0 end)
    into ranked, ranked_agreement
    from place_rankings a
    join place_rankings b on b.spot_id = a.spot_id and b.person_id = p_friend
    -- The same scope as 086's place board, so nothing here is new to a friend.
    join spots s on s.id = a.spot_id and s.source = 'curated' and s.visibility <> 'private'
    where a.person_id = me;
    insert into crew_rank_snapshots (person_a, person_b, day, places, agreement)
    values (least(me, p_friend), greatest(me, p_friend), today, ranked, ranked_agreement)
    on conflict (person_a, person_b) do update
      set day = excluded.day, places = excluded.places, agreement = excluded.agreement;
  else
    ranked := snap.places;
    ranked_agreement := snap.agreement;
  end if;

  -- (c) Kinds of place each has been to.
  with my_kinds as (
    select distinct s.category from visits v join spots s on s.id = v.spot_id where v.person_id = me
  ),
  their_kinds as (
    select distinct s.category from visits v join spots s on s.id = v.spot_id where v.person_id = p_friend
  )
  select
    (select count(*) from (select category from my_kinds union select category from their_kinds) u),
    (select count(*) from my_kinds m join their_kinds t using (category))
  into kinds_union, kinds_shared;

  -- Never counts places both ranked: that number would say what the friend ranked.
  signals := rounds + kinds_shared;
  plans_part := case when rounds >= 2 then rounds_agreed::numeric / rounds end;
  rankings_part := case when ranked >= 5 then ranked_agreement end;
  categories_part := case when kinds_union >= 3 then kinds_shared::numeric / kinds_union end;

  weight := coalesce(case when plans_part is not null then 0.4 end, 0)
          + coalesce(case when rankings_part is not null then 0.4 end, 0)
          + coalesce(case when categories_part is not null then 0.2 end, 0);
  if signals < 3 or weight = 0 then
    return jsonb_build_object('status', 'not_enough', 'signals', signals, 'needed', 3);
  end if;
  total := (coalesce(plans_part * 0.4, 0) + coalesce(rankings_part * 0.4, 0) + coalesce(categories_part * 0.2, 0)) / weight;

  return jsonb_build_object(
    'status', 'ready',
    'score', round(total * 100)::integer,
    'parts', jsonb_build_object(
      'plans', case when plans_part is null then null
        else jsonb_build_object('agreement', round(plans_part * 100)::integer, 'rounds', rounds) end,
      'rankings', case when rankings_part is null then null
        else jsonb_build_object('agreement', round(rankings_part * 100)::integer) end,
      'categories', case when categories_part is null then null
        else jsonb_build_object('overlap', round(categories_part * 100)::integer, 'shared', kinds_shared) end
    ),
    'biggest_split', split,
    'signals', signals
  );
end $$;
revoke all on function crew_match(uuid) from public, anon, authenticated;
grant execute on function crew_match(uuid) to authenticated;

create or replace function crew_streak(p_friend uuid)
returns jsonb language plpgsql stable security definer set search_path = public, pg_temp as $$
declare
  me uuid := my_person_id();
  them uuid := crew_friend_account(p_friend);
  this_month date := date_trunc('month', now() at time zone 'Asia/Dubai')::date;
  last_month date := (date_trunc('month', now() at time zone 'Asia/Dubai') - interval '1 month')::date;
  months date[];
  cursor_month date;
  streak integer := 0;
begin
  -- Months (Dubai) of decided plans both of us have a visit from.
  select array_agg(distinct m order by m desc) into months
  from (
    -- Capped at this month: an outing time edited into the future can't count ahead.
    select least(date_trunc('month', coalesce(p.event_time, p.decided_at) at time zone 'Asia/Dubai')::date, this_month) as m
    from visits a
    join visits b on b.plan_id = a.plan_id and b.person_id = p_friend
    join plans p on p.id = a.plan_id and p.status = 'decided'
    where a.person_id = me and a.plan_id is not null
  ) x;

  if months is null or months[1] < last_month then
    return jsonb_build_object('months', 0, 'since', null, 'this_month_open', true);
  end if;
  -- Count back from the latest month while the months run on unbroken.
  cursor_month := months[1];
  for i in 1 .. array_length(months, 1) loop
    exit when months[i] <> cursor_month;
    streak := streak + 1;
    cursor_month := (cursor_month - interval '1 month')::date;
  end loop;

  return jsonb_build_object(
    'months', streak,
    'since', to_char((cursor_month + interval '1 month')::date, 'YYYY-MM'),
    -- This month hasn't counted yet: one plan together keeps the streak going.
    'this_month_open', months[1] < this_month
  );
end $$;
revoke all on function crew_streak(uuid) from public, anon, authenticated;
grant execute on function crew_streak(uuid) to authenticated;

-- 099: guest voting -- see migration-099-guest-vote.sql and docs/GUEST_VOTE.md.
-- Migration 099: guest voting. Apply after 097. STAGED -- written and tested on
-- a local database only, NOT applied to the live project. Applying it is an
-- owner decision. Design note: docs/GUEST_VOTE.md.
--
-- What: an invitee opens a plan link, types a first name and votes. A guest is
-- a Supabase *anonymous* session (is_anonymous claim) bound to exactly ONE plan
-- by a guest_sessions row. 064's rule ("participation needs a permanent
-- account") becomes "needs a permanent account OR an active guest of THIS plan".
--
-- Additive; no destructive statement. Re-run safe (create if not exists /
-- create or replace / alter policy). The two re-created participant RPCs
-- (cast_plan_vote, set_plan_rsvp) keep their signatures and ACLs.
--
-- Who can now do what:
--   * A guest session (anonymous, with an active guest_sessions row) can READ
--     its one plan's plans/plan_spots/votes/rsvps/ratings rows, the custom
--     spots on it, and its presence topic -- through the same plan_access rule
--     as a member (and so Realtime postgres_changes, which applies table RLS).
--   * It can WRITE only through cast_plan_vote and set_plan_rsvp, on its own
--     plan. rate_plan, unrate_plan, leave_plan, set_time_availability, claim_*,
--     booking, plan creation, friends, folders, visits, uploads, Luna and place
--     import stay account-only (they all key on is_permanent_user() or the JWT
--     claim, and this migration does not touch them).
--   * Nobody gets a new direct write policy. votes/rsvps/ratings keep none.
--   * guest_sessions has RLS on and NO policy and no client grant: it is read
--     and written only by the security-definer functions below.
--   * A guest has no age. It is treated as the youngest account (13, the same
--     rule /api/spots/deal/sample applies to an unknown age): it may join and
--     act only on a plan whose required age (category and every dealt spot,
--     plan_required_age) is 13 or under. A plan that later gains an age-gated
--     place stops being readable/writable by its guests.

-- ── 1. guest_sessions ─────────────────────────────────────────────────────
create table if not exists guest_sessions (
  user_id    uuid primary key references auth.users(id) on delete cascade,
  plan_id    uuid not null references plans(id) on delete cascade,
  display_name text not null,
  created_at timestamptz not null default now(),
  expires_at timestamptz not null default now() + interval '14 days',
  -- sha256 of the one-time secret the browser keeps across the sign-in
  -- redirect (issue_guest_merge_token); never the secret itself.
  merge_token_hash text,
  merge_token_at timestamptz,
  merged_into uuid references auth.users(id) on delete set null,
  merged_at timestamptz
);
create index if not exists guest_sessions_plan_idx on guest_sessions (plan_id) where merged_into is null;
create unique index if not exists guest_sessions_merge_key on guest_sessions (merge_token_hash)
  where merge_token_hash is not null;
alter table guest_sessions enable row level security;
revoke all on table guest_sessions from public, anon, authenticated;

-- ── 2. Limits ─────────────────────────────────────────────────────────────
-- Called by the server route BEFORE it creates the anonymous session (there is
-- no session yet, so like consume_otp_limit it is keyed on an HMAC'd client IP
-- and needs the control secret). Per IP: 10/minute, 60/day -- a table of
-- friends on one carrier IP still fits. The GLOBAL daily ceiling (800) is not
-- here: it is counted in join_plan_as_guest, only when a new guest row is
-- really created, so garbage Turnstile tokens cannot burn it.
create or replace function consume_guest_limit(p_secret text, p_subject text)
returns boolean language plpgsql security definer set search_path = public, extensions, pg_temp as $$
declare
  subject_key text := left(p_subject, 128);
  minute_start timestamptz := date_trunc('minute', now());
  day_start timestamptz := date_trunc('day', now());
  current_count integer;
begin
  if not valid_control_secret(p_secret) or subject_key is null or subject_key = '' then
    raise exception 'Server authorization required' using errcode = '42501';
  end if;
  insert into app_rate_limits values ('guest-join-minute', subject_key, minute_start, 1)
    on conflict (scope, subject, window_start) do update set request_count = app_rate_limits.request_count + 1
    returning request_count into current_count;
  if current_count > 10 then return false; end if;
  insert into app_rate_limits values ('guest-join-day', subject_key, day_start, 1)
    on conflict (scope, subject, window_start) do update set request_count = app_rate_limits.request_count + 1
    returning request_count into current_count;
  if current_count > 60 then return false; end if;
  return true;
end; $$;
revoke all on function consume_guest_limit(text, text) from public, anon, authenticated;
grant execute on function consume_guest_limit(text, text) to anon, authenticated;

-- ── 3. Predicates ─────────────────────────────────────────────────────────
-- Stable, lock-free: used inside RLS policies. p_plan_id null = "any plan"
-- (the policies also require a plan_access row for the row's own plan, and a
-- guest can only ever hold one: claim_plan_access still refuses anonymous
-- sessions and join_plan_as_guest is the only other writer of plan_access).
create or replace function is_active_guest(p_plan_id uuid default null)
returns boolean language sql stable security definer set search_path = public, pg_temp as $$
  select exists (
    select 1 from guest_sessions g
    where g.user_id = auth.uid()
      and (p_plan_id is null or g.plan_id = p_plan_id)
      and g.merged_into is null
      and g.expires_at > now()
      and not is_permanent_user()
      -- A guest has no age: the youngest account's (lib/age-policy MIN_ACCOUNT_AGE).
      and coalesce(plan_required_age(g.plan_id), 99) <= 13)
$$;
revoke all on function is_active_guest(uuid) from public, anon;
grant execute on function is_active_guest(uuid) to authenticated;

-- The write-path version: the same test, but it takes a share lock on the
-- guest row, so a vote cannot slip in after merge_guest_into_me (which holds
-- the row for update) has moved the ballots. Internal.
create or replace function guest_may_act(p_plan_id uuid)
returns boolean language plpgsql security definer set search_path = public, pg_temp as $$
begin
  perform 1 from guest_sessions g
  where g.user_id = auth.uid() and g.plan_id = p_plan_id
    and g.merged_into is null and g.expires_at > now()
    and not is_permanent_user()
    and coalesce(plan_required_age(g.plan_id), 99) <= 13
  for share of g;
  return found;
end; $$;
revoke all on function guest_may_act(uuid) from public, anon, authenticated;

-- ── 4. Join as a guest ────────────────────────────────────────────────────
-- Called by the route with the guest's own (anonymous) session, after the
-- Turnstile check (done by Supabase Auth when it created the session) and
-- consume_guest_limit. Needs the control secret, so a browser cannot call it
-- directly. Expected refusals come back as a status, not an error:
--   joined | already | full | age_gated | other_plan | expired | merged | removed | limited
create or replace function join_plan_as_guest(p_secret text, p_plan_id uuid, p_name text)
returns jsonb language plpgsql security definer set search_path = public, extensions, pg_temp as $$
declare
  uid uuid := auth.uid();
  clean_name text := clean_display_name(p_name);
  existing guest_sessions%rowtype;
  global_count integer;
begin
  if uid is null or not valid_control_secret(p_secret) then
    raise exception 'Server authorization required' using errcode = '42501';
  end if;
  if is_permanent_user() then
    raise exception 'Signed-in accounts join with claim_plan_access' using errcode = '42501';
  end if;
  if clean_name = '' then
    raise exception 'Enter a name before voting' using errcode = '22023';
  end if;
  -- Serialises joins per plan, so the cap below cannot be raced past.
  perform 1 from plans where id = p_plan_id for update;
  if not found then
    raise exception 'That plan does not exist' using errcode = '22023';
  end if;
  if exists (select 1 from plan_removed_members where plan_id = p_plan_id and user_id = uid) then
    return jsonb_build_object('status', 'removed');
  end if;

  select * into existing from guest_sessions where user_id = uid;
  if found then
    if existing.plan_id <> p_plan_id then return jsonb_build_object('status', 'other_plan'); end if;
    if existing.merged_into is not null then return jsonb_build_object('status', 'merged'); end if;
    if existing.expires_at <= now() then return jsonb_build_object('status', 'expired'); end if;
    if coalesce(plan_required_age(p_plan_id), 99) > 13 then return jsonb_build_object('status', 'age_gated'); end if;
    insert into plan_access (plan_id, user_id) values (p_plan_id, uid) on conflict do nothing;
    return jsonb_build_object('status', 'already', 'name', existing.display_name);
  end if;

  if coalesce(plan_required_age(p_plan_id), 99) > 13 then
    return jsonb_build_object('status', 'age_gated');
  end if;
  -- The cap counts guests that still hold access: a removed guest frees its slot.
  if (select count(*) from guest_sessions g
      join plan_access a on a.plan_id = g.plan_id and a.user_id = g.user_id
      where g.plan_id = p_plan_id and g.merged_into is null and g.expires_at > now()) >= 20 then
    return jsonb_build_object('status', 'full');
  end if;
  -- Global ceiling: 800 new guest sessions a day. Counted only here, on the
  -- branch that mints a row, so a refused or invalid attempt never spends it.
  insert into app_rate_limits values ('guest-join-global', 'global', date_trunc('day', now()), 1)
    on conflict (scope, subject, window_start) do update set request_count = app_rate_limits.request_count + 1
      where app_rate_limits.request_count < 800
    returning request_count into global_count;
  if global_count is null then
    return jsonb_build_object('status', 'limited');
  end if;

  insert into guest_sessions (user_id, plan_id, display_name) values (uid, p_plan_id, clean_name);
  insert into plan_access (plan_id, user_id) values (p_plan_id, uid) on conflict do nothing;
  return jsonb_build_object('status', 'joined', 'name', clean_name);
end; $$;
revoke all on function join_plan_as_guest(text, uuid, text) from public, anon, authenticated;
grant execute on function join_plan_as_guest(text, uuid, text) to authenticated;

-- ── 5. Upgrade: carry a guest's ballots to a permanent account ────────────
-- Step 1 (guest session, before sign-in): a one-time secret the browser keeps.
-- Calling it again rotates the secret.
create or replace function issue_guest_merge_token()
returns text language plpgsql security definer set search_path = public, extensions, pg_temp as $$
declare token text := encode(gen_random_bytes(32), 'hex');
begin
  if auth.uid() is null or is_permanent_user() then
    raise exception 'Guest session required' using errcode = '42501';
  end if;
  update guest_sessions
    set merge_token_hash = encode(digest(token, 'sha256'), 'hex'), merge_token_at = now()
    where user_id = auth.uid() and merged_into is null and expires_at > now();
  if not found then
    raise exception 'Guest session required' using errcode = '42501';
  end if;
  return token;
end; $$;
revoke all on function issue_guest_merge_token() from public, anon, authenticated;
grant execute on function issue_guest_merge_token() to authenticated;

-- Step 2 (the new permanent session): move the guest's plan_access, ballots and
-- reply to the caller. One ballot per account per round: where the caller
-- already voted a round (or replied) the caller's own row wins and the guest's
-- duplicate is dropped. Idempotent: the same token by the same caller again
-- answers 'already'; by anyone else is refused. The secret is single-owner:
-- the first permanent caller claims it.
create or replace function merge_guest_into_me(p_token text)
returns jsonb language plpgsql security definer set search_path = public, extensions, pg_temp as $$
declare
  uid uuid := auth.uid();
  g guest_sessions%rowtype;
  required_age integer;
  age_value integer;
  votes_moved integer;
  rsvps_moved integer;
  token_hash text := encode(digest(coalesce(p_token, ''), 'sha256'), 'hex');
  plan_of_token uuid;
begin
  if not is_permanent_user() then
    raise exception 'Sign in to keep your votes' using errcode = '42501';
  end if;
  -- Lock order: plan first, then the guest row -- the order remove_plan_member
  -- uses (plans for update, then guest_sessions), so the two cannot deadlock.
  -- The plan id comes from a plain read; the row is locked and re-read after.
  select plan_id into plan_of_token from guest_sessions
    where merge_token_hash = token_hash and merge_token_at > now() - interval '1 day';
  if plan_of_token is not null then
    perform 1 from plans where id = plan_of_token for key share;
  end if;
  select * into g from guest_sessions
    where merge_token_hash = token_hash and merge_token_at > now() - interval '1 day'
    for update;
  if not found then
    raise exception 'That guest link is not valid' using errcode = '42501';
  end if;
  if g.merged_into is not null then
    if g.merged_into = uid then
      return jsonb_build_object('status', 'already', 'plan_id', g.plan_id);
    end if;
    raise exception 'That guest link is not valid' using errcode = '42501';
  end if;
  -- The guest upgraded in place (linked identity): same uid, nothing to move.
  if g.user_id = uid then
    update guest_sessions set merged_into = uid, merged_at = now() where user_id = g.user_id;
    return jsonb_build_object('status', 'linked', 'plan_id', g.plan_id);
  end if;

  if exists (select 1 from plan_removed_members where plan_id = g.plan_id and user_id in (uid, g.user_id)) then
    raise exception 'The host removed you from this plan.' using errcode = '42501';
  end if;
  -- A new member meets the plan's age gate exactly as in claim_plan_access
  -- (a plan can have gained an age-gated place since the guest joined).
  if not exists (select 1 from plan_access where plan_id = g.plan_id and user_id = uid) then
    required_age := coalesce(plan_required_age(g.plan_id), 0);
    age_value := current_member_age();
    if required_age > 0 and age_value is null then
      raise exception 'Add your date of birth to join this plan.' using errcode = '42501';
    end if;
    if age_value < required_age then
      raise exception 'This plan is for ages % and up.', required_age using errcode = '42501';
    end if;
    insert into plan_access (plan_id, user_id) values (g.plan_id, uid) on conflict do nothing;
  end if;

  delete from votes gv where gv.plan_id = g.plan_id and gv.user_id = g.user_id
    and exists (select 1 from votes cv where cv.plan_id = gv.plan_id and cv.user_id = uid
                and cv.phase = gv.phase and cv.pool_number = gv.pool_number);
  update votes set user_id = uid where plan_id = g.plan_id and user_id = g.user_id;
  get diagnostics votes_moved = row_count;
  delete from rsvps gr where gr.plan_id = g.plan_id and gr.user_id = g.user_id
    and exists (select 1 from rsvps cr where cr.plan_id = gr.plan_id and cr.user_id = uid);
  update rsvps set user_id = uid where plan_id = g.plan_id and user_id = g.user_id;
  get diagnostics rsvps_moved = row_count;
  delete from plan_access where plan_id = g.plan_id and user_id = g.user_id;
  update guest_sessions set merged_into = uid, merged_at = now() where user_id = g.user_id;
  return jsonb_build_object('status', 'merged', 'plan_id', g.plan_id,
    'votes_moved', votes_moved, 'rsvps_moved', rsvps_moved);
end; $$;
revoke all on function merge_guest_into_me(text) from public, anon, authenticated;
grant execute on function merge_guest_into_me(text) to authenticated;

-- ── 6. Reads: a permanent account OR an active guest ──────────────────────
-- Same bodies as 064 with the guest alternative. Still gated by plan_access.
alter policy "read own plan access" on plan_access
  using (((select is_permanent_user()) or (select is_active_guest())) and user_id = (select auth.uid()));

alter policy "read accessible plans" on plans using (
  ((select is_permanent_user()) or (select is_active_guest())) and (
    created_by_user_id = (select auth.uid()) or exists (
      select 1 from plan_access a where a.plan_id = plans.id and a.user_id = (select auth.uid())
    )
  )
);
alter policy "read accessible plan spots" on plan_spots using (
  ((select is_permanent_user()) or (select is_active_guest())) and exists (
    select 1 from plan_access a where a.plan_id = plan_spots.plan_id and a.user_id = (select auth.uid()))
);
alter policy "read accessible votes" on votes using (
  ((select is_permanent_user()) or (select is_active_guest())) and exists (
    select 1 from plan_access a where a.plan_id = votes.plan_id and a.user_id = (select auth.uid()))
);
alter policy "read accessible rsvps" on rsvps using (
  ((select is_permanent_user()) or (select is_active_guest())) and exists (
    select 1 from plan_access a where a.plan_id = rsvps.plan_id and a.user_id = (select auth.uid()))
);
alter policy "read accessible ratings" on ratings using (
  ((select is_permanent_user()) or (select is_active_guest())) and exists (
    select 1 from plan_access a where a.plan_id = ratings.plan_id and a.user_id = (select auth.uid()))
);
alter policy "read permitted spots" on spots using (
  source = 'curated'
  or visibility = 'community'
  or created_by_user_id = (select auth.uid())
  or (((select is_permanent_user()) or (select is_active_guest())) and exists (
    select 1 from plan_spots ps
    join plan_access a on a.plan_id = ps.plan_id
    where ps.spot_id = spots.id and a.user_id = (select auth.uid())
  ))
);
alter policy "plan members receive presence" on realtime.messages using (
  realtime.messages.extension = 'presence'
  and (select realtime.topic()) ~ '^plan:[0-9a-f-]{36}:presence$'
  and ((select public.is_permanent_user()) or (select public.is_active_guest()))
  and exists(select 1 from public.plan_access a where a.user_id=(select auth.uid())
    and a.plan_id=split_part((select realtime.topic()),':',2)::uuid)
);
alter policy "plan members send presence" on realtime.messages with check (
  realtime.messages.extension = 'presence'
  and (select realtime.topic()) ~ '^plan:[0-9a-f-]{36}:presence$'
  and ((select public.is_permanent_user()) or (select public.is_active_guest()))
  and exists(select 1 from public.plan_access a where a.user_id=(select auth.uid())
    and a.plan_id=split_part((select realtime.topic()),':',2)::uuid)
);

-- ── 7. Writes: cast_plan_vote and set_plan_rsvp admit a guest of THIS plan ─
-- The 067 bodies verbatim; only the 064 guard changes, plus a guest's stored
-- name (never the request body's) labels its ballot.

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
begin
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

  select * into target from plans where id = p_plan_id;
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
  else
    delete from votes
      where plan_id = p_plan_id and user_id = caller
        and phase = p_phase and pool_number = p_pool_number;
  end if;

  return jsonb_build_object(
    'plan_id',     p_plan_id,
    'phase',       p_phase,
    'pool_number', p_pool_number,
    'spot_id',     case when p_value then p_spot_id else null end
  );
end; $$;
revoke all on function cast_plan_vote(uuid, uuid, text, boolean, text, smallint, text) from public, anon, authenticated;
grant execute on function cast_plan_vote(uuid, uuid, text, boolean, text, smallint, text) to authenticated;

create or replace function set_plan_rsvp(
  p_plan_id uuid, p_voter_name text, p_coming boolean, p_choice text, p_participant_token_hash text,
  p_transport text default null, p_seats_available smallint default null
) returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare
  existing rsvps%rowtype;
  target plans%rowtype;
  -- 067 (F2): a label only -- the caller's own profile name; p_voter_name only without one.
  clean_name text := clean_display_name(coalesce(
    (select pe.display_name from people pe where pe.auth_user_id = auth.uid()),
    (select gs.display_name from guest_sessions gs where gs.user_id = auth.uid()), p_voter_name));
  caller uuid := auth.uid();
begin
  -- 064 + 099: a permanent account, or an active guest of this very plan.
  if not is_permanent_user() and not guest_may_act(p_plan_id) then
    raise exception 'Sign in to reply to this plan' using errcode = '42501';
  end if;
  if caller is null or p_participant_token_hash is null
     or p_participant_token_hash !~ '^[0-9a-f]{64}$'
     or p_choice is null or p_choice not in ('coming', 'maybe', 'no') then
    raise exception 'Participant authorization required' using errcode = '42501';
  end if;
  -- 067 (R2/R13): no hash-ownership check; identity is auth.uid().
  if clean_name = '' then
    raise exception 'Enter a name before replying' using errcode = '22023';
  end if;
  if p_transport is not null and p_transport not in ('driving', 'need_ride', 'own_way') then
    raise exception 'Unsupported transport choice' using errcode = '22023';
  end if;
  if p_seats_available is not null and (p_transport is distinct from 'driving' or p_seats_available not between 0 and 8) then
    raise exception 'Seats only apply when driving, 0 to 8' using errcode = '22023';
  end if;

  select * into target from plans where id = p_plan_id;
  if target.id is null then
    raise exception 'That plan does not exist' using errcode = '22023';
  end if;

  -- The caller's one row, found by uid. A unique_violation on insert means a
  -- concurrent call won either key; the next pass re-reads and re-checks.
  -- Bounded, so a key collision the re-check cannot see fails instead of spinning.
  for attempt in 1..3 loop
    select * into existing from rsvps where plan_id = p_plan_id and user_id = caller for update;
    -- 067 (F2): no name-in-use refusal; the name is a label.
    if existing.id is null then
      begin
        insert into rsvps (plan_id, voter_name, coming, choice, participant_token_hash, transport, seats_available, user_id)
        values (p_plan_id, clean_name, p_coming, p_choice, p_participant_token_hash, p_transport, p_seats_available, caller);
        return;
      exception when unique_violation then
      end;
    else
      update rsvps set voter_name = clean_name, coming = p_coming, choice = p_choice,
        participant_token_hash = p_participant_token_hash,
        transport = p_transport, seats_available = p_seats_available
        where id = existing.id;
      return;
    end if;
  end loop;
  raise exception 'Busy, try again' using errcode = '40001';
end; $$;
revoke all on function set_plan_rsvp(uuid, text, boolean, text, text, text, smallint) from public, anon, authenticated;
grant execute on function set_plan_rsvp(uuid, text, boolean, text, text, text, smallint) to authenticated;

-- ── 8. Host removal ends a guest's pass; guests cannot delete accounts ────
-- remove_plan_member and delete_my_account: current bodies verbatim, one change each.
create or replace function remove_plan_member(p_plan_id uuid, p_seat_key text)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  uid uuid := auth.uid();
  target plans%rowtype;
  member uuid;
begin
  if not is_permanent_user() or uid is null then
    raise exception 'Sign in to manage this plan' using errcode = '42501';
  end if;

  -- Same lock order as leave_plan (plans, then child rows).
  select * into target from plans where id = p_plan_id for update;
  if target.id is null then
    return jsonb_build_object('result', 'not_found');
  end if;
  if target.created_by_user_id is distinct from uid then
    return jsonb_build_object('result', 'not_host');
  end if;

  select a.user_id into member from plan_access a
  where a.plan_id = p_plan_id and md5(p_plan_id::text || ':' || a.user_id::text) = p_seat_key;
  if member is null then
    return jsonb_build_object('result', 'not_member');
  end if;
  if member = uid then
    return jsonb_build_object('result', 'cannot_remove_host');
  end if;

  if target.booked is not true
     and exists (select 1 from plan_booking_owners b where b.plan_id = p_plan_id and b.user_id = member) then
    update plans set booking_owner = null where id = p_plan_id;
    delete from plan_booking_owners where plan_id = p_plan_id;
  end if;

  if target.status = 'open' then
    delete from votes where plan_id = p_plan_id and user_id = member;
    delete from plan_time_votes where plan_id = p_plan_id and seat_key = p_seat_key;
  end if;
  delete from rsvps where plan_id = p_plan_id and user_id = member;
  if target.status <> 'open' then
    delete from ratings where plan_id = p_plan_id and user_id = member;
  end if;
  -- 099: a removed guest's pass ends with its access (the guest cap also counts access).
  update guest_sessions set expires_at = now() where user_id = member and plan_id = p_plan_id;
  delete from plan_access where plan_id = p_plan_id and user_id = member;
  insert into plan_removed_members (plan_id, user_id) values (p_plan_id, member)
  on conflict do nothing;

  return jsonb_build_object('result', 'removed');
end;
$$;
revoke all on function remove_plan_member(uuid, text) from public, anon, authenticated;
grant execute on function remove_plan_member(uuid, text) to authenticated;

create or replace function delete_my_account(p_probe boolean default false)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions, pg_temp
as $$
declare
  uid uuid := auth.uid();
  left_over integer;
  deleted_logins integer;
  plans_deleted integer := 0;
  plans_kept integer := 0;
  votes_kept integer := 0;
  spots_deleted integer := 0;
  spots_orphaned integer := 0;
begin
  -- 099: guests (anonymous sessions) do not delete accounts: it would free a
  -- guest slot and anonymise a ballot, then let the same person vote again.
  if uid is null or not is_permanent_user() then
    raise exception 'Sign in required' using errcode = '42501';
  end if;

  -- p_probe: can this function actually remove the login? The route asks
  -- BEFORE it deletes any photo, because photo deletion cannot be undone and
  -- the rest of this function rolls back. auth.users is owned by
  -- supabase_auth_admin and has RLS with no policies, so a definer that lacks
  -- the privilege would either raise (caught here) or -- the dangerous one --
  -- delete 0 rows and look like success. The probe deletes for real inside a
  -- block, checks the row count, then raises to roll that delete back.
  if p_probe then
    begin
      delete from auth.users where id = uid;
      get diagnostics deleted_logins = row_count;
      if deleted_logins <> 1 then
        return jsonb_build_object('result', 'cannot_delete_login', 'rows', deleted_logins);
      end if;
      -- A private SQLSTATE, not the default P0001: a trigger or a constraint on
      -- auth.users raising P0001 of its own would otherwise be caught here and
      -- read as success. Anything but this code propagates and fails the call.
      raise exception 'probe' using errcode = 'PT060';
    exception
      when sqlstate 'PT060' then return jsonb_build_object('result', 'ready');
      when insufficient_privilege then return jsonb_build_object('result', 'cannot_delete_login');
    end;
  end if;

  -- The route has already emptied the bucket folder and confirmed by listing.
  -- This is the server-side proof of that, before anything is deleted. Both
  -- halves matter: owner_id is what the delete policy keys on, and the path
  -- prefix is what the UPLOAD policy keys on, so an object with a null or
  -- mismatched owner_id under this user's folder is still counted here rather
  -- than left behind for ever.
  select count(*) into left_over from storage.objects
  where bucket_id = 'visit-photos'
    and (owner_id = uid::text or name like uid::text || '/%');
  if left_over > 0 then
    return jsonb_build_object('result', 'storage_remaining', 'files', left_over);
  end if;

  -- Every plans row this function touches, locked in id order, before any
  -- write: the plans it hosts AND the plans it only belongs to, whose votes and
  -- booking_owner are edited below. Locking only the hosted ones left a
  -- votes-then-plans order on the others, which is the opposite of
  -- delete_plan/leave_plan/advance/decide (plans, then child rows) and could
  -- deadlock against them.
  perform 1 from plans p
  where p.created_by_user_id = uid
     or exists (select 1 from plan_access a where a.plan_id = p.id and a.user_id = uid)
     or exists (select 1 from votes v where v.plan_id = p.id and v.user_id = uid)
     or exists (select 1 from rsvps r where r.plan_id = p.id and r.user_id = uid)
  order by p.id for update;

  with doomed as (
    select p.id from plans p
    where p.created_by_user_id = uid
      and (p.status = 'open'
           or not exists (select 1 from plan_access a
                          where a.plan_id = p.id and a.user_id <> uid))
  ), gone as (
    delete from plans where id in (select id from doomed) returning 1
  )
  select count(*) into plans_deleted from gone;

  -- What is left is a decided plan someone else joined: keep it, but make sure
  -- no host command can ever run on it again.
  delete from plan_host_tokens t
  using plans p where p.id = t.plan_id and p.created_by_user_id = uid;
  select count(*) into plans_kept from plans where created_by_user_id = uid;

  delete from votes v using plans p
  where p.id = v.plan_id and v.user_id = uid and p.status = 'open';

  with anon_votes as (
    update votes set voter_name = 'Former member', participant_token_hash = null, user_id = null
    where user_id = uid returning 1
  )
  select count(*) into votes_kept from anon_votes;

  -- Only where the name on THIS plan is this user's RSVP name on THIS plan.
  -- Matching on every name the user ever used, anywhere, would rename a
  -- different member who happens to share it (two people called Sara), and
  -- would let someone RSVP under another plan's booking_owner name in a
  -- throwaway plan and wipe it by deleting their account.
  -- booked is true means the reservation exists in the real world: leave the
  -- name alone, exactly as leave_plan does.
  -- 069: matched by the account that claimed the booking, not by name.
  -- 078: an unbooked claim goes with the account -- name cleared, row
  -- removed -- so any member is offered "I'll book it" again. A 'Former
  -- member' label kept it held by nobody (security review F1).
  update plans p set booking_owner = null
  where p.booked is not true
    and exists (select 1 from plan_booking_owners b where b.plan_id = p.id and b.user_id = uid);
  delete from plan_booking_owners b using plans p
  where b.plan_id = p.id and b.user_id = uid and p.booked is not true;

  -- 073: "When" ticks carry only the per-plan seat_key, so it is matched plan
  -- by plan. ponytail: scans plan_time_votes; index seat_key if it ever grows.
  delete from plan_time_votes t where t.seat_key = md5(t.plan_id::text || ':' || uid::text);
  delete from rsvps where user_id = uid;
  delete from ratings where user_id = uid;


  -- app_rate_limits.subject is the raw uid as text with no FK, so these rows
  -- would outlive the account.
  delete from app_rate_limits where subject = uid::text;

  -- The profile carries the personal layer: visits and their photos rows,
  -- collections, moodboards, place lists and imports, friendships both ways,
  -- invites sent, and this profile's companion tags on other people's visits.
  delete from people where auth_user_id = uid;

  -- Custom spots nothing else points at go with the account; the rest are kept
  -- as ownerless community data by the FK above.
  with mine as (
    select s.id from spots s
    where s.created_by_user_id = uid and s.source <> 'curated'
      and not exists (select 1 from plan_spots x where x.spot_id = s.id)
      and not exists (select 1 from votes x where x.spot_id = s.id)
      and not exists (select 1 from ratings x where x.spot_id = s.id)
      and not exists (select 1 from visits x where x.spot_id = s.id)
      and not exists (select 1 from plans x where x.winner_spot_id = s.id)
      and not exists (select 1 from place_collection_items x where x.spot_id = s.id)
      and not exists (select 1 from place_imports x where x.resolved_spot_id = s.id)
  ), gone as (
    delete from spots where id in (select id from mine) returning 1
  )
  select count(*) into spots_deleted from gone;
  select count(*) into spots_orphaned from spots where created_by_user_id = uid;

  -- Counts only: no name, no email, no dates. actor_user_id is set null by its
  -- own FK a moment later, so the row survives the account without pointing at
  -- a person.
  insert into security_events (event_type, outcome, actor_user_id, metadata)
  values ('account_deleted', 'success', uid, jsonb_build_object(
    'plans_deleted', plans_deleted, 'plans_kept', plans_kept,
    'votes_anonymised', votes_kept, 'spots_deleted', spots_deleted,
    'spots_orphaned', spots_orphaned));

  -- Last: the login, and with it member_ages, plan_access, the auth sessions
  -- and identities. Nothing below this line.
  -- RLS on auth.users with no policies removes 0 rows instead of raising, so a
  -- missing privilege would read as success and leave a login with no data --
  -- this repo's own commonest bug shape. Assert the row count and let the
  -- whole transaction roll back if it is not exactly one.
  delete from auth.users where id = uid;
  get diagnostics deleted_logins = row_count;
  if deleted_logins <> 1 then
    raise exception 'delete_my_account removed % auth.users rows', deleted_logins
      using errcode = '42501';
  end if;

  return jsonb_build_object(
    'result', 'deleted',
    'plans_deleted', plans_deleted, 'plans_kept', plans_kept,
    'votes_anonymised', votes_kept, 'spots_deleted', spots_deleted,
    'spots_orphaned', spots_orphaned);
end;
$$;
revoke all on function delete_my_account(boolean) from public, anon, authenticated;
grant execute on function delete_my_account(boolean) to authenticated;
-- ── 098 (staged): group preferences ─────────────────────────────────────────
-- See supabase/migration-100-group-prefs.sql for the reasoning.
-- ── plans: stage + group_summary ───────────────────────────────────────────
grant select (group_summary) on plans to authenticated;

-- ── plan_preferences ───────────────────────────────────────────────────────
create table if not exists plan_preferences (
  plan_id          uuid not null references plans(id) on delete cascade,
  user_id          uuid not null references auth.users(id) on delete cascade,
  voter_name       text not null,
  budget_cap       int check (budget_cap is null or budget_cap between 0 and 10000),
  origin_value     text,
  origin_latitude  double precision,
  origin_longitude double precision,
  vibes            text[] not null default '{}' check (cardinality(vibes) <= 2),
  avoid            text[] not null default '{}' check (cardinality(avoid) <= 2),
  updated_at       timestamptz not null default now(),
  primary key (plan_id, user_id)
);

alter table plan_preferences enable row level security;
revoke all on table plan_preferences from public, anon, authenticated;
grant select on plan_preferences to authenticated;
-- Who can do what: a member of the plan can READ every row of that plan.
-- Nobody can write directly; only set_plan_preferences does.
drop policy if exists "read accessible plan preferences" on plan_preferences;
create policy "read accessible plan preferences" on plan_preferences for select to authenticated using (
  exists (select 1 from plan_access a
          where a.plan_id = plan_preferences.plan_id and a.user_id = (select auth.uid()))
);

do $$ begin
  if not exists (select 1 from pg_publication_tables
                 where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'plan_preferences') then
    alter publication supabase_realtime add table plan_preferences;
  end if;
end $$;

-- A member who leaves or is removed takes their answers with them.
create or replace function drop_plan_preferences_of_leaver() returns trigger
language plpgsql security definer set search_path = public, pg_temp as $$
begin
  delete from plan_preferences where plan_id = old.plan_id and user_id = old.user_id;
  return old;
end $$;
revoke all on function drop_plan_preferences_of_leaver() from public, anon, authenticated;
drop trigger if exists plan_access_drop_preferences on plan_access;
create trigger plan_access_drop_preferences after delete on plan_access
  for each row execute function drop_plan_preferences_of_leaver();

-- The allowed "coming from" list, server-side so coordinates never come from
-- a request. MUST match DUBAI_ORIGINS in lib/dubai-areas.ts (a dbtest checks).
create or replace function gathering_origins()
returns table (value text, latitude double precision, longitude double precision)
language sql immutable set search_path = public, pg_temp as $$
  select * from (values
    ('anywhere'::text, null::double precision, null::double precision),
    ('downtown', 25.2048, 55.2708), ('marina', 25.0805, 55.1403),
    ('jumeirah', 25.204, 55.238), ('al-quoz', 25.1345, 55.2346),
    ('creek', 25.244, 55.331), ('business-bay', 25.185, 55.265),
    ('deira', 25.27, 55.315), ('jvc', 25.06, 55.21), ('mirdif', 25.22, 55.42),
    ('dso', 25.12, 55.38), ('sharjah', 25.346, 55.42)
  ) o(value, latitude, longitude)
$$;
revoke all on function gathering_origins() from public, anon, authenticated;

-- ── create_gathering_plan ──────────────────────────────────────────────────
-- Body keys: title, category, optional deadline (default 24h out). No places.
-- The 087 cap trigger on plans counts this insert like any other plan.
create or replace function create_gathering_plan(p_plan jsonb)
returns jsonb language plpgsql security definer
set search_path = public, extensions, pg_temp set timezone = 'Asia/Dubai' as $$
declare
  uid uuid := auth.uid();
  title_value text := clean_app_text(p_plan->>'title', 60);
  category_value text := clean_app_text(p_plan->>'category', 40);
  deadline_value timestamptz := now() + interval '24 hours';
  age_value integer;
  plan_id_value uuid;
  host_token_value text;
begin
  if uid is null or coalesce(auth.jwt()->>'is_anonymous', 'false') = 'true' then
    raise exception 'A permanent account is required' using errcode = '42501';
  end if;
  if p_plan is null or jsonb_typeof(p_plan) <> 'object'
     or (p_plan - array['title','category','deadline']) <> '{}'::jsonb then
    raise exception 'Unsupported plan fields' using errcode = '22023';
  end if;
  if title_value = '' or clean_display_name(title_value) = '' or category_value = '' then
    raise exception 'A title and category are required' using errcode = '22023';
  end if;
  select extract(year from age(current_date, date_of_birth))::integer into age_value
  from member_ages where user_id = uid;
  if age_value is null then raise exception 'Complete age details first' using errcode = '42501'; end if;
  if age_value < category_min_age(category_value) then
    raise exception 'Category is not age appropriate' using errcode = '42501';
  end if;
  if p_plan ? 'deadline' then
    begin deadline_value := (p_plan->>'deadline')::timestamptz;
    exception when others then raise exception 'Invalid deadline' using errcode = '22023'; end;
    if deadline_value is null or deadline_value <= now() or deadline_value > now() + interval '1 year' then
      raise exception 'Deadline must be in the future' using errcode = '22023';
    end if;
  end if;

  insert into plans(title, category, deadline, status, stage, pool_count, created_by_user_id)
  values(title_value, category_value, deadline_value, 'open', 'gathering', 3, uid)
  returning id into plan_id_value;

  host_token_value := encode(gen_random_bytes(32), 'hex');
  insert into plan_host_tokens(plan_id, token_hash)
  values(plan_id_value, encode(digest(host_token_value, 'sha256'), 'hex'));
  insert into plan_access(plan_id, user_id) values(plan_id_value, uid);

  return jsonb_build_object('id', plan_id_value, 'hostToken', host_token_value);
end; $$;
revoke all on function create_gathering_plan(jsonb) from public, anon, authenticated;
grant execute on function create_gathering_plan(jsonb) to authenticated;

-- ── set_plan_preferences ───────────────────────────────────────────────────
-- Any member of a 'gathering' plan upserts THEIR OWN row. Returns
-- {result:'saved'} or {result:'not_gathering'} (the plan moved on or is gone
-- from under you: a clean no-op, nothing written). Raises 42501 for a
-- non-member, 22023 for bad input (budget outside 0..10000, an origin not in
-- gathering_origins(), more than 2 vibes/avoids, vibes outside the 8 allowed, avoids outside the 3 allowed).
-- Idempotent: the same call twice leaves the same row.
create or replace function set_plan_preferences(
  p_plan_id uuid, p_budget_cap int, p_origin_value text, p_vibes text[], p_avoid text[]
) returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  uid uuid := auth.uid();
  target plans%rowtype;
  name_value text;
  org_lat double precision;
  org_lng double precision;
  vibe_values text[] := '{}';
  avoid_values text[] := '{}';
begin
  -- Take the plan row first (as 080 does) so a deal or a removal in flight
  -- finishes before we look at stage and membership -- and before
  -- guest_may_act locks the guest row: plan, then guest, as everywhere.
  select * into target from plans where id = p_plan_id for key share;
  -- A permanent account, or an active guest of this very plan (099).
  if uid is null or (not is_permanent_user() and not guest_may_act(p_plan_id)) then
    raise exception 'Sign in required' using errcode = '42501';
  end if;
  if target.id is null or not exists (
    select 1 from plan_access where plan_id = p_plan_id and user_id = uid
  ) then
    raise exception 'Plan access required' using errcode = '42501';
  end if;

  if p_budget_cap is not null and p_budget_cap not between 0 and 10000 then
    raise exception 'Invalid budget' using errcode = '22023';
  end if;
  if p_origin_value is not null then
    select o.latitude, o.longitude into org_lat, org_lng from gathering_origins() o where o.value = p_origin_value;
    if not found then raise exception 'Unknown starting point' using errcode = '22023'; end if;
  end if;
  if coalesce(cardinality(p_vibes), 0) > 2 or coalesce(cardinality(p_avoid), 0) > 2 then
    raise exception 'At most two of each' using errcode = '22023';
  end if;
  -- Closed vocabularies (owner decision 2026-10-01); duplicates refused.
  if p_vibes is not null then
    if not (p_vibes <@ array['chill','lively','romantic','rooftop','waterfront','quiet','outdoor','upscale'])
       or (select count(distinct v) from unnest(p_vibes) v) <> cardinality(p_vibes) then
      raise exception 'Invalid vibe' using errcode = '22023';
    end if;
    vibe_values := p_vibes;
  end if;
  if p_avoid is not null then
    if not (p_avoid <@ array['loud','shisha','alcohol'])
       or (select count(distinct v) from unnest(p_avoid) v) <> cardinality(p_avoid) then
      raise exception 'Invalid avoid item' using errcode = '22023';
    end if;
    avoid_values := p_avoid;
  end if;

  if target.stage <> 'gathering' or target.status <> 'open' then
    return jsonb_build_object('result', 'not_gathering');
  end if;

  -- The name is the account's own profile name, never the request.
  name_value := coalesce(
    nullif(clean_display_name((select pe.display_name from people pe where pe.auth_user_id = uid)), ''),
    nullif(clean_display_name((select gs.display_name from guest_sessions gs where gs.user_id = uid)), ''),
    'Guest');

  insert into plan_preferences as pp (plan_id, user_id, voter_name, budget_cap, origin_value,
    origin_latitude, origin_longitude, vibes, avoid, updated_at)
  values (p_plan_id, uid, name_value, p_budget_cap, p_origin_value,
    org_lat, org_lng, vibe_values, avoid_values, now())
  on conflict (plan_id, user_id) do update set
    voter_name = excluded.voter_name, budget_cap = excluded.budget_cap,
    origin_value = excluded.origin_value, origin_latitude = excluded.origin_latitude,
    origin_longitude = excluded.origin_longitude, vibes = excluded.vibes,
    avoid = excluded.avoid, updated_at = now();
  return jsonb_build_object('result', 'saved');
end; $$;
revoke all on function set_plan_preferences(uuid, int, text, text[], text[]) from public, anon, authenticated;
grant execute on function set_plan_preferences(uuid, int, text, text[], text[]) to authenticated;

-- ── start_group_plan ───────────────────────────────────────────────────────
-- Host only (plan creator, permanent account). p_group keys, all optional:
--   budgetCap (int 0..10000)     -> plans.budget_per_person
--   centroid {latitude,longitude} -> plans.origin_* (label 'Fair point for the group')
--   radiusKm (int 1..500)        -> plans.radius_km
--   relaxed  (array of 'budget'/'distance')
-- group_summary is rebuilt from those plus `answered`, which the SERVER counts
-- from plan_preferences (a caller cannot claim more answers than exist).
-- Returns {result:'dealt'} or {result:'not_gathering'} (second call: clean
-- no-op, no second set of plan_spots). Raises 42501 for non-host, 22023 for
-- bad input. The nine places face the same checks as create_secure_plan
-- (closed, age, curated-or-yours). If the deadline is under an hour away it is
-- moved to 24h out, so a long-lived gathering link doesn't deal into an
-- already-expired round.
create or replace function start_group_plan(p_plan_id uuid, p_spot_ids uuid[], p_group jsonb)
returns jsonb language plpgsql security definer
set search_path = public, extensions, pg_temp set timezone = 'Asia/Dubai' as $$
declare
  uid uuid := auth.uid();
  target plans%rowtype;
  age_value integer;
  budget_value integer;
  radius_value integer;
  lat_value double precision;
  lng_value double precision;
  relaxed_values jsonb := '[]'::jsonb;
  answered_value integer;
  summary jsonb;
begin
  if uid is null or not is_permanent_user() then
    raise exception 'A permanent account is required' using errcode = '42501';
  end if;
  select * into target from plans where id = p_plan_id for update;
  if target.id is null or target.created_by_user_id is distinct from uid then
    raise exception 'Only the host can deal' using errcode = '42501';
  end if;

  p_group := coalesce(p_group, '{}'::jsonb);
  if jsonb_typeof(p_group) <> 'object'
     or (p_group - array['budgetCap','centroid','radiusKm','relaxed']) <> '{}'::jsonb then
    raise exception 'Unsupported group fields' using errcode = '22023';
  end if;
  if jsonb_typeof(p_group->'budgetCap') = 'number' then budget_value := (p_group->>'budgetCap')::integer; end if;
  if budget_value is not null and budget_value not between 0 and 10000 then
    raise exception 'Invalid budget' using errcode = '22023';
  end if;
  if jsonb_typeof(p_group->'radiusKm') = 'number' then radius_value := (p_group->>'radiusKm')::integer; end if;
  if radius_value is not null and radius_value not between 1 and 500 then
    raise exception 'Invalid radius' using errcode = '22023';
  end if;
  if jsonb_typeof(p_group->'centroid') = 'object' then
    if jsonb_typeof(p_group->'centroid'->'latitude') = 'number' then lat_value := (p_group->'centroid'->>'latitude')::double precision; end if;
    if jsonb_typeof(p_group->'centroid'->'longitude') = 'number' then lng_value := (p_group->'centroid'->>'longitude')::double precision; end if;
    if lat_value is null or lng_value is null or lat_value not between -90 and 90 or lng_value not between -180 and 180 then
      raise exception 'Invalid centroid' using errcode = '22023';
    end if;
  end if;
  if jsonb_typeof(p_group->'relaxed') = 'array' then
    if exists (select 1 from jsonb_array_elements(p_group->'relaxed') r
               where jsonb_typeof(r) <> 'string' or r #>> '{}' not in ('budget','distance'))
       or jsonb_array_length(p_group->'relaxed') > 2 then
      raise exception 'Invalid relaxation' using errcode = '22023';
    end if;
    relaxed_values := p_group->'relaxed';
  end if;

  if p_spot_ids is null or cardinality(p_spot_ids) <> 9
     or (select count(distinct item) from unnest(p_spot_ids) item) <> 9 then
    raise exception 'Nine unique places are required' using errcode = '22023';
  end if;

  -- Stage guard AFTER input validation, under the row lock: a second call
  -- finds 'pool' and does nothing.
  if target.stage <> 'gathering' or target.status <> 'open' then
    return jsonb_build_object('result', 'not_gathering');
  end if;

  select extract(year from age(current_date, date_of_birth))::integer into age_value
  from member_ages where user_id = uid;
  if age_value is null then raise exception 'Complete age details first' using errcode = '42501'; end if;
  if age_value < category_min_age(target.category) then
    raise exception 'Category is not age appropriate' using errcode = '42501';
  end if;
  if exists (select 1 from spots s where s.id = any(p_spot_ids)
             and s.source = 'curated' and (s.visibility = 'private' or s.reopens_on > (now() at time zone 'Asia/Dubai')::date)) then
    raise exception 'One of these places is closed right now. Deal again to replace it.' using errcode = '22023';
  end if;
  if (select count(*) from spots s where s.id = any(p_spot_ids)
      and (s.source = 'curated' or s.created_by_user_id = uid)
      and age_value >= spot_required_age(s.category, s.minimum_age)) <> 9 then
    raise exception 'One or more places are unavailable' using errcode = '42501';
  end if;

  select count(*) into answered_value from plan_preferences where plan_id = p_plan_id;
  summary := jsonb_build_object('answered', answered_value, 'budgetCap', budget_value,
    'centroid', case when lat_value is null then null
                     else jsonb_build_object('latitude', lat_value, 'longitude', lng_value) end,
    'radiusKm', radius_value, 'relaxed', relaxed_values);

  insert into plan_spots(plan_id, spot_id, pool_number, advanced)
  select p_plan_id, spot_id, ((ord - 1) % 3 + 1)::smallint, false
  from unnest(p_spot_ids) with ordinality selected(spot_id, ord);

  update plans set
    stage = 'pool',
    budget_per_person = budget_value,
    origin_label = case when lat_value is null then origin_label else 'Fair point for the group' end,
    origin_latitude = coalesce(lat_value, origin_latitude),
    origin_longitude = coalesce(lng_value, origin_longitude),
    radius_km = coalesce(radius_value, radius_km),
    group_summary = summary,
    deadline = case when deadline is null or deadline < now() + interval '1 hour'
                    then now() + interval '24 hours' else deadline end
  where id = p_plan_id;

  return jsonb_build_object('result', 'dealt');
end; $$;
revoke all on function start_group_plan(uuid, uuid[], jsonb) from public, anon, authenticated;
grant execute on function start_group_plan(uuid, uuid[], jsonb) to authenticated;

-- ── Migration 101: a round moves on once everyone has voted ──────────────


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

-- 103: likes and comments on visits. See supabase/migration-103-visit-reactions.sql.
create table if not exists public.visit_likes (
  visit_id   uuid not null references public.visits(id) on delete cascade,
  person_id  uuid not null references public.people(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (visit_id, person_id)
);
create index if not exists visit_likes_person_idx on public.visit_likes (person_id);

create table if not exists public.visit_comments (
  id         uuid primary key default gen_random_uuid(),
  visit_id   uuid not null references public.visits(id) on delete cascade,
  person_id  uuid not null references public.people(id) on delete cascade,
  body       text not null check (char_length(body) between 1 and 280),
  created_at timestamptz not null default now()
);
create index if not exists visit_comments_visit_idx on public.visit_comments (visit_id, created_at);
create index if not exists visit_comments_person_idx on public.visit_comments (person_id);

alter table public.visit_likes enable row level security;
alter table public.visit_comments enable row level security;

revoke all on public.visit_likes, public.visit_comments from anon, authenticated;
-- Column grants: the client never sets id or created_at (a future-dated
-- comment would pin itself to the top of the preview; security review).
grant select, delete on public.visit_likes, public.visit_comments to authenticated;
grant insert (visit_id, person_id) on public.visit_likes to authenticated;
grant insert (visit_id, person_id, body) on public.visit_comments to authenticated;

-- Bodies are cleaned like every other user text (bidi/control characters,
-- trim, 280 cap) before the CHECK sees them, so padding cannot bypass it.
create or replace function public.clean_visit_comment()
returns trigger language plpgsql set search_path = '' as $$
begin
  new.body := public.clean_app_text(new.body, 280);
  new.created_at := now();
  return new;
end; $$;
revoke all on function public.clean_visit_comment() from public, anon, authenticated;
create trigger visit_comments_clean before insert on public.visit_comments
  for each row execute function public.clean_visit_comment();

-- Unfriending takes each side's likes and comments off the other's visits:
-- afterwards neither can see those visits, so neither could delete them.
-- The friendship mirror deletes both directions, so this fires for each.
create or replace function public.drop_reactions_on_unfriend()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  delete from public.visit_comments c using public.visits v
   where c.visit_id = v.id and v.person_id = old.person_id and c.person_id = old.friend_id;
  delete from public.visit_likes l using public.visits v
   where l.visit_id = v.id and v.person_id = old.person_id and l.person_id = old.friend_id;
  return old;
end; $$;
revoke all on function public.drop_reactions_on_unfriend() from public, anon, authenticated;
create trigger friendships_drop_reactions after delete on public.friendships
  for each row execute function public.drop_reactions_on_unfriend();

create policy "read likes on visible visits" on public.visit_likes for select to authenticated using (
  public.is_permanent_user() and exists (select 1 from public.visits v where v.id = visit_likes.visit_id)
);
create policy "like visible visits" on public.visit_likes for insert to authenticated with check (
  public.is_permanent_user() and person_id = (select auth.uid())
  and exists (select 1 from public.visits v where v.id = visit_likes.visit_id)
);
create policy "unlike own" on public.visit_likes for delete to authenticated using (
  person_id = (select auth.uid())
);

create policy "read comments on visible visits" on public.visit_comments for select to authenticated using (
  public.is_permanent_user() and exists (select 1 from public.visits v where v.id = visit_comments.visit_id)
);
create policy "comment on visible visits" on public.visit_comments for insert to authenticated with check (
  public.is_permanent_user() and person_id = (select auth.uid())
  and exists (select 1 from public.visits v where v.id = visit_comments.visit_id)
);
create policy "delete own or on own visit" on public.visit_comments for delete to authenticated using (
  person_id = (select auth.uid())
  or exists (select 1 from public.visits v where v.id = visit_comments.visit_id and v.person_id = (select auth.uid()))
);

-- 104: plan emails through an outbox. See supabase/migration-104-plan-email-outbox.sql.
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
