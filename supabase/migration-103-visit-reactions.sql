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
