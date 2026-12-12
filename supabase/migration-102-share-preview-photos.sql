-- Migration 102: the shared plan link shows the plan's own places.
--
-- STAGED until the owner approves the apply. Independent of 099-101.
--
-- plan_share_preview (062) gains 'photos': up to three photo paths of the
-- plan's spots, so the WhatsApp card is the places themselves instead of a
-- line of text. Only photos we may show anywhere without a credit line:
-- curated spots, photo_source 'venue_site', a file under /venues/. Wikimedia
-- photos (credit required), Google photos (never stored) and custom spots
-- (a member's own entry) are never included. The winner first once decided,
-- then the first round's spots.
--
-- What a link holder learns: which catalogue venues are in the plan, as
-- pictures. Since 064/067 the link alone no longer opens a plan (a permanent
-- account of the right age does), so an 18+/21+ plan returns no photos: a
-- holder too young to join learns nothing new (security review, 2026-12-12).
--
-- create or replace keeps the ACL; the revoke/grant pair is repeated anyway
-- so the file reads complete (supabase/CLAUDE.md).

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
