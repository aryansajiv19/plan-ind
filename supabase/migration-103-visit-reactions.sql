-- Migration 103: likes and comments on visits (the friends' feed).
--
-- STAGED until the owner approves the apply. Independent of 099-102.
--
-- A visit is already readable by its owner and the owner's friends ("read
-- permitted visits", permanent accounts only). Likes and comments inherit
-- exactly that: each policy asks whether the caller can read the visit, by
-- an EXISTS on visits that runs under the caller's own RLS. Nobody can see
-- or react to a visit they cannot already see. Guests (anonymous sessions)
-- get nothing, like every other social table.
--
-- Writes: your own row only (person_id = auth.uid()). A comment is deleted
-- by its author or by the visit's owner (it is their post). No updates:
-- a like is there or not, and a comment is deleted and rewritten.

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
  body       text not null check (char_length(btrim(body)) between 1 and 280),
  created_at timestamptz not null default now()
);
create index if not exists visit_comments_visit_idx on public.visit_comments (visit_id, created_at);
create index if not exists visit_comments_person_idx on public.visit_comments (person_id);

alter table public.visit_likes enable row level security;
alter table public.visit_comments enable row level security;

revoke all on public.visit_likes, public.visit_comments from anon, authenticated;
grant select, insert, delete on public.visit_likes to authenticated;
grant select, insert, delete on public.visit_comments to authenticated;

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
