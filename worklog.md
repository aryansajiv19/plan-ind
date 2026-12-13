# Deal three worklog

Last updated: 2026-09-18 (Asia/Dubai). Entries from 2026-09-07 and earlier are in `docs/archive/worklog-archive.md`.

## Migration runbook

The single source of truth for what is applied where. Update the status column
the same day you run something — prose scattered through checkpoints stopped
being trustworthy at 014.

Apply in order. Every migration is additive and re-run safe unless noted.

| # | File | Applied to live project |
|---|------|-------------------------|
| 002 | `migration-002-lastmile-categories.sql` | yes |
| 003 | `migration-003-ratings.sql` | yes |
| 004 | `migration-004-swap.sql` | yes |
| 005 | `migration-005-social.sql` | yes |
| 006 | `migration-006-social-hardening.sql` | yes |
| 007 | `migration-007-auth.sql` | yes |
| 008 | `migration-008-expanded-dubai-categories.sql` | yes |
| 009 | `migration-009-pools-custom-spots.sql` | yes — verified live 2026-08-10 |
| 010 | `migration-010-recommendations-collections.sql` | yes |
| 011 | `migration-011-smart-search.sql` | yes |
| 012 | `migration-012-place-link-imports.sql` | yes |
| 013 | `migration-013-age-safe-venues.sql` | yes — 2026-08-09 |
| 014 | `migration-014-secure-plan-creation.sql` | yes — 2026-08-09 |
| 015 | `migration-015-host-plan-commands.sql` | yes — verified live 2026-08-10 |
| 016 | `migration-016-rsvp-choices.sql` | yes — verified live 2026-08-10 |
| 017 | `migration-017-participant-token-seam.sql` | yes — verified live 2026-08-10 |
| 018 | `migration-018-participant-write-rpcs.sql` | yes — verified live 2026-08-10 |
| 019 | `migration-019-secret-isolation-and-rpc-integrity.sql` | yes — verified live 2026-08-10 |
| 020 | `migration-020-production-security.sql` | **yes — applied and verified live 2026-08-24** |
| 021 | `migration-021-revoke-anon-execute.sql` | **yes — applied live 2026-09-01 via Supabase MCP (T0).** anon EXECUTE confirmed absent on the five gated functions; kept on `record_security_event`. |
| 022 | `migration-022-spot-deal-quota-and-guest-realtime.sql` | **yes — applied live 2026-09-01 via Supabase MCP (T0).** `spot-deal` scope (30/min, 300/day) + `plan_spots` in `supabase_realtime`, both verified. |
| 023 | `migration-023-vote-idempotency.sql` | **yes — applied live 2026-09-01 via Supabase MCP (T0)** in corrected form (`drop function` before `create` — the committed file was fixed to match in `67a0ccf`). `votes_participant_round_key` unique index live, `cast_plan_vote` returns jsonb, no vote rows deleted. |
| 024 | `migration-024-revoke-anon-execute-sec4.sql` | **yes — applied live 2026-09-01 via Supabase MCP (T0), owner-approved.** Verified: anon EXECUTE now absent on all 7; `authenticated` kept on the 3 RPCs, dropped on the 4 internal fns; `set_birth_date` body carries the `is_permanent_user()` guard. Post-apply advisor: `anon_security_definer_function_executable` down to `record_security_event` only (intentional). |
| 025 | `migration-025-rsvp-rating-upsert-race.sql` | yes — applied live (see 2026-09-02 Security entries below). |
| 026 | `migration-026-otp-rate-limit.sql` | **yes — but this row was WRONG until 2026-09-07.** It claimed applied; `consume_otp_limit` did not exist live (confirmed by catalog query, not inference). Consequence: `consumeOtpLimit` failed closed and the PGRST202 fallback only returns true when `NODE_ENV !== "production"`, so **both** `requestEmailCode` and `verifyEmailCode` refused before ever reaching GoTrue on a production deploy. That is why the project has 62 anonymous users and zero permanent accounts ever — sign-up was structurally impossible, not unpopular. Applied and verified by T0 on 2026-09-07. A ledger that is trusted and wrong is worse than no ledger: verify against the catalog, not against this table. |
| 027 | `migration-027-spots-name-index.sql` | yes — applied live. |
| 028 | `migration-028-friendships-rls-recursion.sql` | yes — applied live. |
| 029 | `migration-029-rls-auto-enable-capture.sql` | yes — applied live. |
| 030 | `migration-030-plan-command-quota.sql` | **yes — applied live 2026-09-04 via Supabase MCP (T0), owner-approved.** Verified: `plan-command` scope present, 20/min·100/day, `anon` cannot execute `consume_app_quota`, `authenticated` can. |
| 031 | `migration-031-schedule-purge-cron.sql` | **yes — applied live 2026-09-04 via Supabase MCP (T0), owner-approved.** Verified: `pg_cron` installed, `purge-security-operational-data` job scheduled at `17 2 * * *`. |
| 032 | `migration-032-fix-votes-legacy-index-drop.sql` | **yes — applied live 2026-09-04 via Supabase MCP (T0), owner-approved.** Verified: `votes_round_choice_unique` confirmed gone from `pg_indexes`; `votes_participant_round_key` confirmed present. Live correctness bug closed. |
| 033 | `migration-033-fix-create-secure-plan-category-check.sql` | **yes — applied live 2026-09-04 via Supabase MCP (T0), owner-approved. CRITICAL.** Fixes `create_secure_plan`'s exact-category-match check, which blocked every real plan creation since migration 020 (2026-08-24) — confirmed live: 0 successful creations through the app in 11 days. Verified via full function definition (not a text-match guess, see the 2026-09-04 note above about a false-positive `LIKE` check against the migration's own comment): the category-equality clause is gone, the per-spot age gate (keyed on each spot's own category) and the ownership/sourcing clause are unchanged, grants correct. |
| 034 | `migration-034-create-direct-plan.sql` | **yes — applied live 2026-09-04 via Supabase MCP (T0), owner-approved.** New `create_direct_plan(jsonb, uuid)` RPC for the "skip the vote" flow — one spot, immediately `decided`, category derived from the spot itself (not client input, same lesson as 033). Verified: function exists, returns `jsonb`, `anon` blocked, `authenticated` allowed. |
| 027 | `migration-027-spots-name-index.sql` | **NO — corrected 2026-09-16.** Earlier ledger/prose said applied; live catalog probe: `spots_name_idx` absent. Deferred (not superseded by 040's trigram index; see runbook). |
| 028 | `migration-028-friendships-rls-recursion.sql` | **Was NOT live (ledger said yes); applied live 2026-09-16 19:23:38Z via Supabase MCP (T1), owner-approved.** Before it, every friendship write failed with 42P17. Verified: both write policies in 028 form. |
| 039 | `migration-039-first-curated-photos.sql` | **YES — corrected 2026-09-16.** Recorded as held; live has all 6 `photo_url`s and all 6 files in `spot-photos` (sample served 200 image/jpeg). |
| 047 | `migration-047-delete-plan.sql` | **yes — applied live 2026-09-16 19:24:05Z via Supabase MCP (T1), owner-approved.** Verified: exists, anon cannot execute, authenticated can. |
| 048 | `migration-048-friendship-consent.sql` | **yes — applied live 2026-09-16 19:24:48Z via Supabase MCP (T1), owner-approved, after 028.** Verified: insert policy gone, authenticated table INSERT revoked, live PostgREST insert → 42501, 3 invite RPCs anon-refused, `friend_invites` RLS on with 0 policies. |
| 050 | `migration-050-owner-reads-without-uid.sql` | **yes — applied live 2026-09-16 19:25:37Z via Supabase MCP (T1), owner-approved.** Verified: both RPCs exist (anon refused), `execute_plan_command` return drops uid, old client's signed-out reads 200 with data, plans/spots/votes/rsvps/ratings read policies unchanged. |
| 046 | — (not written yet) | **NOT written.** Blocked on the owner uploading the 13 approved files to `spot-photos` (bucket writes are refused for every client role by design). Write it against the **keys that land**, not the filenames sent — live strips hyphens. Gate with `scripts/check-spot-photo-urls.sh` before applying. |
| 052 | `migration-052-been-edits-and-unrate.sql` | **yes — applied live 2026-09-18, owner-approved.** `clean_display_name()` present (one sanitiser shared by the trigger and the CHECK), `edit own visits` column-scoped UPDATE policy, `unrate_plan(uuid)` present. |
| 053 | — | **Closed without a migration, 2026-09-18.** The 45 pre-043 rows it was written to guard (25 votes, 17 RSVPs, 3 ratings, all `user_id is null`, all on the 6 fixture plans) were deleted with owner approval instead. Re-verified 2026-09-18: 0 / 0 / 0, plans 6 and spots 82 untouched. What survives of 053 is only the `for key share` race fix — correctness, queued, not a blocker. |
| 054 | `migration-054-invite-trust-and-cap-lock.sql` | **yes — applied live 2026-09-18, owner-approved.** `preview_friend_invite` present. |
| 055 | `migration-055-edit-plan.sql` | **yes — applied live 2026-09-18, owner-approved.** `edit_plan` present. |
| 056 | `migration-056-leave-plan.sql` | **yes — applied live 2026-09-18, owner-approved.** `leave_plan` present. |
| 057 | `migration-057-reopen-plan.sql` | **yes — applied live 2026-09-18, owner-approved.** `reopen_plan` present, `plans.reopened_at` present. |
| 058 | `migration-058-plan-creation-invisible-titles.sql` | **NOT applied — deliberately deferred (LOW).** It rewrites `create_secure_plan` / `create_direct_plan` wholesale for a cosmetic title check. Retyping the app's two most important functions by hand on deploy day was not worth zero behaviour change. **Apply from the file, never retyped**, by a backend session. |
| 059 | `migration-059-birth-date-correction-and-age-gates.sql` | **feature half applied live 2026-09-18, owner-approved.** `correct_birth_date` present, `member_ages.corrected_at` present. The `category_min_age` / `spot_required_age` consolidation inside the two creation functions was **skipped** — behaviour-identical today, and it carries the same retype risk as 058. |
| 060 | `migration-060-delete-my-account.sql` | **yes — applied live 2026-09-18, owner-approved.** `delete_my_account` present. Two controls it must never lose: the privilege probe runs **inside a rollback before any photo is touched** (`auth.users` has RLS with no policies, so a privilege failure deletes 0 rows *without raising*, and the original order would have destroyed the photos and reported success), and the probe raises a private `PT060` rather than `P0001`, which an ordinary trigger also raises. |
| 061 | `migration-061-vote-integrity-and-guest-limits.sql` | **yes — applied live 2026-09-26 via Supabase MCP (lead), owner-approved.** Dedupe deleted 0 rows (pre-count: votes 3, rsvps 0, ratings 0; all 0 doomed). Verified: `votes_user_round_key`, `rsvps_user_key`, `ratings_user_key` present; `cast_plan_vote` upserts on the per-user key; anon cannot execute; `visit_photos` read policy `{authenticated}`; upload policy requires `is_permanent_user()`. |
| 062 | `migration-062-plan-share-preview.sql` | **yes — applied live 2026-09-26 via Supabase MCP (lead), owner-approved.** Verified: anon can execute `plan_share_preview(uuid)`; unknown id returns null. Accepted 2026-09-26: `host_first_name` is the one field a guest claim could not already read (guests can't read `people`); the host chose to share the link, so it stays. The file's "strictly less" comment overstates this by that one field. |
| 063 | `migration-063-google-place-ids.sql` | **yes — applied live 2026-09-26 via Supabase MCP (lead), owner-approved.** Live `consume_app_quota` matched the pre-063 body exactly before replace. Verified: both columns, both CHECKs, `place-photo-global` in the quota body, anon cannot execute. No place ids loaded yet (needs the Places key). |
| 064 | `migration-064-signed-in-participants.sql` | **yes — applied live 2026-09-27 via Supabase MCP (lead, owner-approved go-live); verified by function fingerprints against the local stack.** Apply after 061. Anonymous sessions refused (42501 "Sign in to ...") by `claim_plan_access`, `cast_plan_vote`, `set_plan_rsvp`, `rate_plan`, `unrate_plan`, `leave_plan`; all plan_access-scoped read policies and both plan presence policies now require `is_permanent_user()`. Existing guest rows kept, inert. Ship with the client change that drops `signInAnonymously`, or share links break for guests. Verify: `pg_get_functiondef('claim_plan_access(uuid)'::regprocedure) like '%is_permanent_user%'`, same for `pg_policies.qual` on `read accessible votes`. Needs `security` review. |
| 065 | `migration-065-protect-spots-in-plans.sql` | **yes — applied live 2026-09-26 via Supabase MCP (lead), owner-approved.** Verified: trigger `spots_protect_in_use` enabled, `protect_spots_in_use()` not executable by client roles, 5 spot indexes present; spots 82 / plans 6 / votes 3 unchanged. |
| 066 | `migration-066-control-secret-digest.sql` | **yes — function applied live 2026-09-27 via Supabase MCP (lead; owner: "apply any migrations").** The live row is still bcrypt (`$2a`), so behaviour is unchanged; the sha256 row switch (steps in the file header) is NOT done. Verified: sample deal (control-secret quota path) 200 after apply. |
| 067 | `migration-067-host-and-ballot-identity.sql` | **yes — applied live 2026-09-27 via Supabase MCP (lead, owner-approved go-live); verified by function fingerprints against the local stack.** One host rule (`plan_host_authorized`: creator on any device; token only for creator-less legacy plans, the 6 fixtures live), `am_plan_host(uuid)`; final round gets ≥1 h and a non-uuid tie-break (R1); one name per ballot (R7); hash-ownership checks and `votes_participant_round_key` dropped (R2/R13); `booking_owner` cleaned (R8); joining refused below the plan's required age (R6). test:db 12 new (10 fail pre-067). Applied on the local stack 2026-09-26. |
| 068 | `migration-068-data-hygiene.sql` | **yes — applied live 2026-09-27 via Supabase MCP (lead, owner-approved go-live); verified by function fingerprints against the local stack.** Custom spots carry no links/photos + text caps (R4); friends visit-photo policy correlated (R9); `place_collection_items` spot/import indexes under new names (R18); 200-file visit-photo cap (C1). Live precheck 2026-09-26: 0 custom rows, 0 over caps, nothing to clear. test:db 6 new (5 fail pre-068). |
| 069 | `migration-069-plan-lifecycle.sql` | **yes — applied live 2026-09-27 via Supabase MCP (lead, owner-approved go-live); verified by function fingerprints against the local stack.** `expire_plan(uuid)`: any member fires a passed deadline (idempotent, never early), sharing internal `plan_transition` with host commands (P4); `plan_booking_owners` side table so the booker is matched by account, and the booking label is always the claimer's own profile name. Plus P11: `plans.decided_at` (trigger-stamped), `rate_plan` refuses until `coalesce(event_time, decided_at + 3h)`, `unrate_plan` removes the caller's photo-less visit. Phase 1 security fixes in place: plan visits need membership and a past outing (`visit_plan_allowed`), unrate spares visits with user content, `plan_booking_owners` backfilled. test:db 67/67. Applied on the local stack. |
| 070 | `migration-070-catalogue-truth.sql` | **yes — applied live 2026-09-27 via Supabase MCP (lead, owner-approved go-live); verified by function fingerprints against the local stack.** Generated by `scripts/gen-catalogue-truth.mjs` from `data/venue-facts.json` (deterministic). 16 new spots columns (facts, nearest station, `reopens_on`), curated-only; 82 venues / 840 values, 41 checker-flagged values withheld; SKY2.0, Terra Solis, Anantara World Islands, O Beach retired (private); Museum of the Future, Twiggy, Dubai Safari Park, Hatta Dome Park closed until a date; Cove Beach and Iris corrected. Deal, wall, counts, Discover skip closed spots (Dubai date). test:db 62/62. Applied on the local stack. |
| 071 | `migration-071-closed-places-guard.sql` | **yes — applied live 2026-09-27 via Supabase MCP (lead, owner-approved go-live); verified by function fingerprints against the local stack.** `create_secure_plan` / `create_direct_plan` (059 bodies + guard) refuse a retired curated spot or one with `reopens_on` after the Dubai date, 22023 with a readable message. Applied on the local stack. |
| 072 | `migration-072-sample-deal-limit.sql` | **yes — applied live 2026-09-27 via Supabase MCP (lead, owner-approved go-live); verified by function fingerprints against the local stack.** `consume_otp_limit` (026 body, copied) gains a 'deal-preview' scope, 30/min and 300/day per HMAC'd client IP, for the signed-out sample deal (P8). Applied on the local stack. |
| 073 | `migration-073-when-poll.sql` | **yes — applied live 2026-09-27 via Supabase MCP (lead, owner-approved go-live); verified by function fingerprints against the local stack.** P21 "When": `plan_time_options` (2–4 future times ≤ 60 days) and `plan_time_votes` keyed by seat_key only (no user_id: the table is in the Realtime publication); `set_plan_when` (host), `set_time_availability` (members, until decided); at decide the most-ticked time becomes `event_time` unless the host set one. test:db 77/77. Applied on the local stack. |
| 074 | `migration-074-plan-seen.sql` | **yes — applied live 2026-09-27 via Supabase MCP (lead, owner-approved go-live); verified by function fingerprints against the local stack.** `plans.stage_changed_at` (trigger-stamped), `plan_access.last_seen_at` (default now()), `touch_plan_seen(uuid)` (own row), `my_plan_rail(int)` (security invoker, changed-first). Own security review: no C/H/M; two Lows fixed. test:db 95/95. Applied on the local stack. |
| 075 | `migration-075-member-booking.sql` | **yes — applied live 2026-09-27 via Supabase MCP (lead; owner: "apply any migrations").** Verified: claim/release/mark_booked security definer, execute for authenticated only (anon false), booking_result no client grant, my_plan_rows returns my_booking; Scoopi Cafe and Garage Dubai private, Iris Harbour vibes/Lounge, Tresind Palm Jumeirah. |
| 076 | `migration-076-places-backfill-ids.sql` | **yes — applied live 2026-09-27 via Supabase MCP (lead; owner approved "high + likely" place ids).** 62 curated spots (32 high, 27 reviewed, 3 hand-checked: Cove Beach, QDs, AquaFun); rejected: O Beach, Sky Views Edge Walk, Cocoa Room, Scoopi Cafe, Anantara, Bla Bla, Garage Dubai, Terra Solis. Verified: 62 ids, 62 distinct, 0 on non-curated rows. Review file deleted (Google content). |
| 077 | `migration-077-visitor-photos.sql` | **yes — applied live 2026-09-28 via Supabase MCP (lead; owner: "apply any migrations").** consume_otp_limit gains 'place-photo-anon' (40/min, 120/day per hashed IP; visitors take the shared 'place-photo-global' counter to 200 of 300). Verified: body has the scope, security definer, execute anon+authenticated (as 072). Security review (B): Medium + Low fixed. |
| 078 | `migration-078-booking-fixes.sql` | **yes — applied live 2026-09-28 via Supabase MCP (lead; owner: "apply any migrations").** Stale unbooked claims cleared (delete_my_account, mark_booked(false), host patch), host can release any unbooked claim, a post-decision holder can't mark a reopenable plan booked. Pre-apply cleanup count 0. Verified: live fingerprints of the 4 functions equalled main's schema.sql before, and equal a local apply of the file after (b6d5ff9b / d7e6cb8a / 1e70e687 / 76ff0947); grants authenticated only. Security review (B): Medium + Low fixed. |
| 079 | `migration-079-venue-photos.sql` | **yes — applied live 2026-09-28 via Supabase MCP (lead; owner: "apply any migrations"), after the deploy carrying public/venues.** 17 self-hosted Wikimedia Commons photos (CC BY / BY-SA, licences read from the Commons API). Verified: all 17 URLs 200 on live; curated with own photo 6 → 23; photographable (own or Google) 64 of 76 visible. |
| 080 | `migration-080-remove-plan-member.sql` | **yes — applied live 2026-09-28 via Supabase MCP (lead; owner approved in session), after a security review (2 Lows folded in).** Host removes a member and it sticks: `plan_removed_members` (RLS, zero policies, not published), `remove_plan_member` (definer, authenticated only), `claim_plan_access` refuses removed accounts, `enforce_plan_membership`/`set_time_availability` take the plan row in key share. Verified by catalog: grants, prosrc, prosecdef, publication. |
| 081 | `migration-081-folders.sql` | **yes — applied live 2026-09-28 via Supabase MCP (lead; owner approved in session) after a clean security review. Verified by catalog: RLS on, 1 policy, anon no select, 3 composite FKs, not published (PG 17.6).** Private `folders` (owner-only RLS, not published; names refused unless clean, unique per owner case-blind) and a nullable `folder_id` on visit_collections, moodboards and place_collections with a composite (folder_id, person_id) FK, so a list can only be filed in its own owner's folder; `ON DELETE SET NULL (folder_id)` un-files. test:db 127/127 on a fresh local stack. |
| 082 | `migration-082-spot-edits-and-anon-grants.sql` | **yes — applied live 2026-09-29 via Supabase MCP (owner approved in session). Catalog-verified: trigger present, UPDATE only on name/area/visibility, anon/authenticated grants gone.** Freezes an in-plan custom spot's details (visibility still editable); narrows spots UPDATE to name/area/visibility; revokes stray anon/authenticated privileges on five zero-policy tables. |
| 083 | `migration-083-member-photo-quota.sql` | **yes — applied live 2026-09-29 (owner approved); pre-apply body hash matched 063 exactly; catalog-verified.** consume_app_quota 'place-photo' for members 20→40/min, 60→150/day; the global 300/day unchanged. schema.sql already carries it; live does not. |
| 084 | `migration-084-expire-due-plans.sql` | **yes — applied live 2026-09-29 (owner approved); pre-apply expire_plan hash matched 069; catalog-verified: job scheduled, sweep/step not client-executable, table unpublished.** A pg_cron job every 5 min moves overdue open plans on via the same step expire_plan uses (advance_due_plan), skip-locked, per-plan savepoints, failures recorded in plan_sweep_failures (no client access) with a 1 h cooldown. Heads-up: live has one plan overdue since 2026-08-02; the first tick moves it on. |
| 085 | `migration-085-place-ranking.sql` | **yes — applied live 2026-09-29 via Supabase MCP (owner approved), after B's security review (no Critical/High; Mediums fixed). Catalog-verified: RLS + 1 read policy, no client writes, anon locked out, tighter visits insert, 4 triggers, unpublished.** Beli-style ranking (buckets, positions, 0–10 scores, answers), log_visit (5/day), community scores at ≥5 raters as bands. Owner-accepted residual: a mean moves when one more person ranks. |
| 086 | `migration-086-leaderboards.sql` | **yes — applied live 2026-09-29 (owner approved, public boards; place boards friends-only by the lead's privacy call). Catalog-verified: leaderboard authenticated-only, board_points internal, hide_from_boards owner-updatable, people unpublished.** Points derived from rows (curated places, voted plans ≥2 accounts, caps per Dubai day). Recorded: L2 area/month timing (accepted), L3 month points recyclable. |
| 087 | `migration-087-plan-create-cap.sql` | **yes — applied live 2026-09-29 (owner approved "whatever migrations"). Catalog-verified: trigger plans_create_cap present, enforce_plan_create_cap definer with no client execute, plan_create_counts RLS on with no client grants.** 50 plan creates per account per Dubai day, SQLSTATE PC429 → 429 in both routes. |
| 088 | `migration-088-crew-match.sql` | **yes — applied live 2026-09-29 (owner approved). Catalog-verified: crew_match/crew_streak definer, authenticated-only; crew_friend_account + category_group not client-callable; crew_rank_snapshots RLS on, no client grants.** Friends-only aggregates (B, security re-review: no Medium+). |
| 089 | `migration-089-catalogue-growth.sql` | **yes — applied live 2026-09-29 after the honest-budget-chip deploy (owner approved). Verified: 83 c0890000- rows, 165 curated spots, price_band nullable.** Hand-reviewed OSM venues; nothing from Google. |
| 090 | `migration-090-places-backfill-ids.sql` | **yes — applied live 2026-09-29 (owner: every place needs a picture).** 130 Google place ids (place id only, per Maps terms), from places:backfill with human review (6 wrong matches rejected). |
| 091 | `migration-091-venue-own-photos.sql` | **yes — applied live 2026-09-29, after the deploy that shipped the 17 files (checked 200).** Venue-own website photos, hand-checked. |
| 092 | `migration-092-photo-cap.sql` | **yes — applied live 2026-09-29.** Site Google-photo ceiling 300 → 1,500/day (visitors 200 → 1,200); grants unchanged (checked). |
| 093 | `migration-093-place-ids-second-pass.sql` | **yes — applied live 2026-09-29.** 14 more place ids from hand-read queries; The Lime Tree Cafe hidden (Google: permanently closed). 146/158 live venues now have a photo. |
| 094 | `migration-094-photo-caller-limits.sql` | **yes — applied live 2026-09-29.** Per-caller photo limits 40/min, 120-150/day → 120/min, 400/day (a 120-tile wall hit the minute limit); site cap unchanged at 1,500. Live wall: 110/120 real photos. |
| 095 | `migration-095-catalogue-growth-2.sql` | **yes — applied live 2026-09-29 via MCP in 8 insert chunks** (the file is 255 KB; price_band was already nullable). 391 hand-reviewed OSM venues across 17 districts, `on conflict do nothing`. Verified: 391 `c0900000-` rows; 549 visible spots. |
| 096 | `migration-096-catalogue-2-place-ids.sql` | **yes — applied live 2026-09-29.** Google place ids for 307 reviewed 095 matches (fills nulls, skips ids already held). Verified: 451/549 visible spots have a place id. |
| 097 | `migration-097-catalogue-2-own-photos.sql` | **yes — applied live 2026-09-29** after deploy 301be37 served the files (200). 35 venue own photos set. Verified: 35 `/venues/c09*` rows; 452/549 visible spots have a photo source, 97 still art-only. |
| 098 | `migration-098-demo-own-photos.sql` | **yes — applied live 2026-12-11 via Supabase MCP (owner: "apply the migrations once it's live").** Files checked 200 first; 3 venue_site photos set. |
| 099 | `migration-099-guest-vote.sql` | **yes — applied live 2026-12-11 (owner approved after tests + security review).** Pre-apply: live remove_plan_member/delete_my_account/cast_plan_vote/set_plan_rsvp hashes equalled 080/078/067/067. Applied with comments inside function bodies stripped (logic identical), so live prosrc hashes differ from the file. Guests stay OFF until the owner turns on anonymous sign-ins + CAPTCHA and sets NEXT_PUBLIC_GUEST_VOTING=on. |
| 100 | `migration-100-group-prefs.sql` | **yes — applied live 2026-12-11 (verbatim, as fixed in place: guests answer, plan-then-guest lock order).** |
| 101 | `migration-101-everyone-voted.sql` | **yes — applied live 2026-12-11 (verbatim).** Pre-apply: edit_plan hash equalled 067; live expire_due_plans was 084 minus one comment. Verified: anon cannot vote, plan_everyone_voted not client-executable, closed_early_stage present, 0 direct write policies on votes/rsvps/ratings. |
| 102 | `migration-102-share-preview-photos.sql` | **yes — applied live 2026-12-12 via Supabase MCP (owner: "yes", after CI + security review).** Only 062 defined the function before. Verified: anon RPC answers; 2 of 6 plans return photos (55 spots qualify). |
| 103 | `migration-103-visit-reactions.sql` | **yes — applied live 2026-12-12 via Supabase MCP (same approval).** Verified: 6 policies, 2 triggers, anon read/insert refused (42501), drop_reactions_on_unfriend not anon-executable, still 0 write policies on votes/rsvps/ratings. |
| 104 | `migration-104-plan-email-outbox.sql` | **STAGED (2026-12-13).** Outbox + drain RPCs, own 'notify-drain' secret; security review: no Critical/High, both Mediums fixed. Needs the owner's notify-drain hash row first. |
| 105 | `migration-105-notify-cron.sql` | **STAGED (2026-12-13).** pg_net + per-minute cron; owner stores URL + drain secret in Vault first (steps in the file). After apply: check anon has no execute on net.*. |
| 087 | `migration-087-plan-create-cap.sql` (lane/platform-plan-cap) | **no — STAGED, security-reviewed (no Critical/High/Medium).** 50 plan creates per account per Dubai day, enforced in the database. |
| 049 / 051 | `migration-049-hide-voter-user-id.sql`, `migration-051-hide-creator-user-id.sql` | **yes — applied live 2026-09-19 13:20Z via Supabase MCP (T0), owner-approved.** Confirmed 2026-09-26 by `list_migrations` (`migration_049_hide_voter_user_id`, `migration_051_hide_creator_user_id`). This row said "NOT applied" for a week because the entry recording it lived only on the unpushed `ai-engineering`. |

`npm run test:smoke` asserts the 019 guards against the live project. All ten
database guards pass as of 2026-08-10: the plans projection carries no host
token, forged host-token and member_ages writes are refused, and every
participant RPC rejects foreign spots, dead rounds, empty names and premature
ratings.

## Archived history

`docs/archive/worklog-archive.md` holds everything through the 2026-09-30
polish passes. Read it only when chasing *why*.

## 2026-10-01 — Guest voting, frontend (lane/guest-ui), waits on 099

**WHEN 099 IS APPLIED the root `CLAUDE.md` identity invariant must change** ("joining or voting on a plan
requires sign-in" becomes: voters may be a guest, an anonymous session bound to one plan; hosts, Luna, ratings
and the rest stay account-only). It is deliberately NOT edited yet: until 099 is live, production still refuses guests.
- **Owner dashboard checks before applying 099** (Authentication): anonymous sign-ins ON; CAPTCHA ON with the Turnstile secret;
  `NEXT_PUBLIC_TURNSTILE_SITE_KEY` set in Vercel (without it the join card says guest joining is unavailable).
- **Shipped in code:** `proxy.ts` no longer redirects `/plan/<uuid>`; the plan page shows `JoinPlan` (name + Turnstile ->
  `POST /api/guest/join` -> reload as member). Guests: vote and RSVP only (rating, leave, When poll, booking, story, Luna,
  Plan another, Details link hidden). `GuestBar` offers "Save your votes: sign in" (stores the merge token, then /login) and
  merges after sign-in with a plain retry. Specs: `guest-join.spec.ts`, `sign-in-gate`/`login-redirect`/`auth-transient`/`auth.test.ts` updated.
- **CI step NOT pushed** (the push token has no `workflow` scope; someone with it adds this to the `test-e2e` job in `ci.yml`
  after the main e2e run). The join specs skip without the key, so until then they never run:
  `- run: npm run test:e2e -- guest-join ui-bugs -g join --project=chromium --project="Mobile Chrome"` with
  `env: NEXT_PUBLIC_TURNSTILE_SITE_KEY: 1x00000000000000000000AA` (Cloudflare's public always-pass key; a second build, so the login baseline stays keyless).
  The real join path (anonymous session + `join_plan_as_guest`) has not run anywhere yet.

## 2026-10-01 — Focus: the place that works for everyone (integration, owner-approved)

Owner thesis (docs/PRODUCT_THESIS.md): the product solves "where do we go?" for a
group in minutes, not "flashy features". Lanes, integrated on lane/focus-integration:
- **Vote screen:** one status row (rounds as pills, seats, count); /demo/vote opens
  mid-vote in round 1 ("Pick a different night" reopens the choose-a-night step).
- **Landing:** phone first screen is the line + one CTA; signed-out nav is wordmark,
  Sign in, one CTA; six hand-picked cover photos; ~half the weight.
- **Photos:** all nine demo places have self-hosted photos (four swaps: Afghan
  Khorasan, Il Pastaio, Farsi, Al Khayma); the generated demo images are deleted.
  The venue_site photos carry no stated licence (same basis as 091/097).
- **Group preferences** (docs/GROUP_PREFS.md): lib/group-prefs.ts (fair point,
  lowest budget, relaxation, fitFor), migration 100 STAGED, routes and screens
  (composer "Share and ask the group", gathering screen, "Fits the group" line).
  Code is safe to deploy before 100: the routes answer 503 group_prefs_unavailable
  and the composer falls back to the old deal.
- **Guest voting:** migration 099 STAGED (security-reviewed twice) and the join card.
  Needs the owner to confirm in the Supabase dashboard: anonymous sign-ins ON,
  CAPTCHA ON (Turnstile secret), and NEXT_PUBLIC_TURNSTILE_SITE_KEY in Vercel.
- **Apply order** (each is an owner decision): 099, 100 (additive; old code ignores),
  deploy the code, then 098 (catalogue photo urls for files the deploy ships).
- Data facts (live, 2026-10-01): only 70 of 452 places carry a price; vibe and avoid
  rules use structured columns (category, price_band, min_spend, licensed).
- Open: the guest-join CI step needs a token with `workflow` scope
  (scratchpad ci.patch); root CLAUDE.md's identity invariant changes when 099 is applied.

## 2026-11-03 — Shipped the focus integration; Next RCE patch; guest prefetch fix

- **Security:** Next 16.3.6 -> 16.4.4 (two critical unauthenticated RCE advisories,
  Image Optimization SVG and `use cache`; neither path was reachable here) plus
  sharp/zod/source-map-js. `npm audit --omit=dev --audit-level=high` clean; 19
  moderate left in dev-only tooling (eslint, autocannon), major downgrades only.
- **Merged lane/focus-integration to main** (group prefs + guest voting code, the
  landing and vote focus). It had never passed E2E: CI runs were cancelled or red.
  Code is safe before 099/100 (group routes 503, composer falls back; the join card
  says guest joining is unavailable without the Turnstile key).
- **Guest sign-out bug:** Next strips `next-router-*` headers (adapter.js) AND the
  `_rsc` param (internal-utils.js) before the proxy runs, so the 2026-10-01 prefetch
  check was always false and every background prefetch of /login ended a guest's
  session. Probed a real `next start`: the proxy keys on `Sec-Fetch-Dest: document`
  (Accept text/html fallback). Unit test sends the probed headers; mutant fails it.
- Visual baselines regenerated (landing cover photos, group-fit line, sharp re-encode).
- **Guest voting is OFF by default** (`NEXT_PUBLIC_GUEST_VOTING === "on"` shows the
  join card; the E2E build sets it). The merge had shown production a join card whose
  every submit 503'd (Turnstile key set, 099 not applied). Live UI scan after the
  deploy: 12/12 public pages and sample-vote steps clean (1440/768/390, day/night).
- **Waiting on the owner:** after 099, set `NEXT_PUBLIC_GUEST_VOTING=on` in Vercel. Unchanged: apply 099 then 100 (then 098); Supabase:
  anonymous sign-ins ON + CAPTCHA with the Turnstile secret; Vercel:
  `NEXT_PUBLIC_TURNSTILE_SITE_KEY`; `gh auth refresh -s workflow` for the guest-join
  CI step and E2E timeout.

## 2026-12-11 — Finish line: a real group can get from link to place

Owner brief: take it from "built" to "usable by real groups". Audit: 6 plans
ever, 3 voters; CI green; zero Vercel runtime errors. The gaps were in the
loop, not missing screens. Plan: `~/.claude/plans/my-plan-end-project-tender-papert-*.md`.
- **101 (everyone voted):** `cast_plan_vote` locks the plan row (votes on a
  plan serialise). When a pick completes the round for every member (2+), the
  close comes in to 10 min (pools) / 3 min (final), once per stage
  (`plans.closed_early_stage`), so no re-pick undoes a host's extension.
  `edit_plan`: the host may move the close LATER after votes, pool or final.
  `expire_due_plans` skips `gathering` (50 abandoned asked-first plans would
  have starved every real deadline). `tests/everyone-voted.dbtest.ts` (11).
- **100 fixed in place (unapplied):** guests answer group questions under
  their stored name; plan row locked before the guest row (deadlock order).
- **Security review** (subagent): safe to apply 099 → 100 → 101; Lows 1, 2, 4
  fixed; L3 (vote spam slows one plan) recorded.
- **UI:** "waiting on Sara, Omar" under the seats; waiting copy no longer
  blames the host; "Give the group more time"; background-tab title + opt-in
  browser notification when the plan moves on (`hooks/use-plan-alerts.ts`).
- **Focus (owner):** leaderboards, crew match, personality and Wrapped show
  only with data (a visit / a friend / three visits). Code and tables kept.
- Docs: README (guests, stall-proof rounds, what's next), PRIORITIES rewritten
  with the owner's ten-minute switch-on list, privacy text (self-serve delete).
- Turnstile already fails loudly after 12 s (the audit's claim was wrong).

## 2026-12-11 — Renamed to Dealt; guest voting live

- Product renamed Planind → **Dealt** (owner pick): wordmark, D icon, metadata,
  share filenames, legal pages, README. Domain and internal storage keys unchanged.
- Owner turned on anonymous sign-ins + CAPTCHA and set `NEXT_PUBLIC_GUEST_VOTING=on`.
  Verified: auth settings `anonymous_users: true`; token-less sign-up `captcha_failed`;
  production plan bundle renders the guest join card for signed-out visitors.
- CI green on lane/rename-dealt (visual baselines regenerated), fast-forwarded to main.

## 2026-12-11 — Design pass (Oryvia direction) and Next 16.5.1

- Owner: site "looks vibecoded"; reference Framer template Oryvia. Shipped:
  six-step type scale + `--type-display`, two radii, no all-caps labels,
  palette avatars; photo cover landing, floating glass nav on every page
  (solid on phones: a backdrop-filter traps the fixed tab bar), Instrument
  Serif italic accent phrase per headline (owner reversed the italic ban),
  navy how-it-works with a photo "dealt hand", framed place hero.
- Next 16.4.4 → 16.5.1: `npm audit` moderate (use-cache leaks, SVG bypass) → 0.
- CI caught: overlapping fan text, fan overflow at 851px, hidden phone
  theme toggle. All fixed; baselines regenerated; live, no runtime errors.
- Next: vote screens still get only the token pass, not the full treatment.

## 2026-12-11 — Every page in the Oryvia system, owner's five colours

- Owner: copy Oryvia's design ~95% (design only, not content), in their
  palette #7D9BBC #F2F2F2 #CE9963 #9F7652 #3F230B; "sleek and chic, not
  playful". Navy/teal retired; brown night ground with `--color-block`.
- Pill buttons/chips, brown primary (sand at night), headings 500 and
  nothing above 600, mono `.eyebrow` label on every page/section head,
  dark footer with giant wordmark, place page as detail + sticky pass.
- Standards doc colour/type sections and the design-standards skill were
  stale (champagne, five-group hues): rewritten to what ships.
- CI green, baselines regenerated, live; no runtime errors.

## 2026-12-11 — Oryvia layout, live moving parts, white only, Google Maps

- Owner: "you just recoloured it": landing rebuilt in Oryvia's own sections
  (intro with framed photos, place cards, numbered list, FAQ, footer
  columns), Geist + Geist Mono. After the Reachwise template ("capture
  interest immediately"): hero toasts, the deal funnel (all → 9 → 3 → 1),
  a Dubai radar, kinds-of-night columns. Loops only on screen; still
  under reduced motion.
- One theme: white. Dark mode, the toggle, ThemeSync and every night rule
  deleted. Root layout now `force-dynamic` outright: the theme cookie read
  had been what kept pages per-request, and a prerendered page has no CSP
  nonce (CI caught /privacy and /terms with every script blocked).
- Maps: Google's keyless embed (venue only, no referrer) on the place page
  and the route; our SVG map, basemap data and its tests deleted. Privacy
  page says so.
- Vercel ignore step diffed HEAD^: a merge whose parent held the code read
  as README-only and production skipped the build. Now diffs against
  VERCEL_GIT_PREVIOUS_SHA (missing → build runs).
- CI green after Geist metric fixes; baselines regenerated; live.

## 2026-12-12 — UI bug pass, sign-in fixed, share cards, friends' feed

- UI scan + a 20-step click-through on local and prod: hero highlight,
  phone kind index, radar labels, winner label, Turnstile false error
  (it now renders in a closed shadow root), rate-limited photos retry.
  Giant footer wordmark removed (owner). Test seed stand-in is a neutral
  gradient, not /icon.svg (the "big D" cards were test-only).
- Sign-in: Supabase Site URL was localhost and prod was not allow-listed,
  so every link fell back to localhost; owner fixed it in the dashboard.
- Share cards (Satori): brand redesign with the plan's own venue photos
  (sharp → JPEG data URIs; Satori cannot draw WebP). 102 adds `photos` to
  plan_share_preview; 18+ plans stay text-only (security review).
- Beli-style ranking already existed (RateGame, rank_place); no rebuild.
- Friends' feed: visits as posts with likes and comments (103). Reactions
  only where the visit is readable; bodies cleaned by trigger, column
  grants, unfriending removes reactions. Feed hides on PGRST200 before 103.
  /demo Friends shows a sample feed.
- Streak + badges on the profile (lib/badges.ts): week streak and eight
  badges counted from the visit log, no table. Self-logged visits can be
  faked; count only plan visits if badges ever go social.
- Monthly challenges (lib/challenges.ts): three a month from a pool of six,
  counted from that Dubai month's visits; no table.
- Front door cut to five sections (8772px -> 4691px at 1440); dead sections
  and 199 lines of CSS deleted. After a preview, 'Send these to my group'
  (sign in, draft restored on /home) leads.
- Front door: ticker, kinds columns and radar restored (owner wanted visual
  interest); intro, how-it-works list, promises and place row stay cut.
- Plan emails (104/105 staged): outbox, SKIP LOCKED drain, Resend, opt-out.
  Waits on the owner: domain, Resend key, drain secret, apply approval.
