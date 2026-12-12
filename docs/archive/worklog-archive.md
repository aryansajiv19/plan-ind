# Deal three worklog — archive (2026-08-10 → 2026-08-11)

Split out of `worklog.md` on 2026-09-04 for context hygiene. Historical only:
the v1 build-out and its checkpoints. The migration runbook and everything
from 2026-08-19 onward stay in `worklog.md`.


## Security handoff re-verification — 2026-08-11

- Re-ran the live 019 guard suite after the security review: all 13 smoke checks passed, including host-secret isolation, forged host rejection, participant RPC validation, and immutable age storage.
- `npm run lint`, `npx tsc --noEmit --pretty false`, `git diff --check`, and `npm run build` pass.
- No duplicate security migration is needed. Continue from `NEXT_AGENT.md` with the 390px phone-layout verification.

`schema.sql` is the end-state description for a scratch project, not an update
path. It now includes the RPCs, which it was missing — a project built from the
old copy could be read but never written to. `setup.sql` was deleted: it was a
drifted subset of the same thing.

## Security hardening — 2026-08-10

Closed the P0/P1 findings the previous review recorded but did not implement.
All of them were still open; the shape of each fix is the same, moving a secret
or a rule somewhere the client cannot reach.

- **Host token.** `plans.host_token_hash` was readable by anyone with a share
  link (`read plans` is `using (true)`) and was broadcast over realtime on every
  host command. Moved to `plan_host_tokens`, insert-only, no select policy.
  Patching the individual `select("*")` calls was rejected as a fix: the next one
  would reintroduce it.
- **Participant RPCs.** Migration 018 validated a token-hash regex and nothing
  else — no function read `plans` at all. Added spot-in-plan membership, plan
  status, stage/phase agreement, pool bounds, winner-only rating, and non-empty
  names.
- **Date of birth.** Lived in auth `user_metadata`, which any signed-in browser
  can rewrite, so the 13/18/21 gates were self-certified. Now `member_ages`,
  written only by the write-once `set_birth_date` RPC. Existing accounts are
  carried over by the migration. `safeAgeFromMetadata` is replaced by
  `memberAge()` so no caller can read the age from metadata again.
- **Legacy write paths.** The three direct-write fallbacks in
  `app/plan/[id]/page.tsx` were revoked by 015 and failing silently — the decide
  fallback did not check its error at all. Deleted, along with the duplicate
  client-side tally that only existed to feed them. `execute_plan_command` is now
  the sole tally. The deadline auto-pick is host-only, so participant browsers no
  longer race to fire commands they cannot run.
- **Plan creation.** A failed `plan_spots` insert left an unusable plan behind a
  live share link. The plan row is now rolled back on failure.

Still open, deliberately: rate limiters are in-process `Map`s that reset on cold
start, and the OTP one grows unbounded on attacker-supplied emails.

## Architecture foundation — 2026-08-10

- Added shared planning-domain types and versioned local-storage helpers in `lib/planning.ts`.
- Migrated the demo circles, moodboards and lifecycle state to those shared types.
- Added development demo-mode entry: unauthenticated `/` now opens `/home-preview` locally, so auth setup is no longer a blocker for the core product.
- Verification: lint, TypeScript, smoke checks and production build pass.

## Planind Wrapped — 2026-08-10

- Added a Profile action called “Create my Wrapped.”
- The local demo recap includes monthly plan count, favourite area, active circle, signature plan and best-rated place.
- Added share/copy behavior using the browser Share API when available, with clipboard fallback.
- Wrapped is intentionally local/demo data for now; production monthly aggregation will follow once account persistence is enabled.
- Verification: lint, TypeScript, smoke checks and production build pass.

## Implementation update — 2026-08-10

- Added local-first named friend circles in the Friends view.
- Added moodboards with place/link/photo items and a “turn this board into a plan” action in Discover.
- Added a local plan lifecycle panel with idea → vote → confirm → remember stages, RSVP reactions, event date and local reminder toggle.
- Added local memory capture with a note and image preview in Been.
- Added profile reminder status.
- Demo state persists in localStorage under versioned feature keys; existing Supabase/auth flows were not changed.
- Verification: lint, TypeScript, smoke checks and production build pass.

## Scope update — 2026-08-10

- Authentication setup is intentionally deferred. Google OAuth and email login remain in the codebase, but upcoming product work should not be blocked on configuring them.
- Prioritize the core planning experience, local/demo usage, recommendation quality, testing, and security review that can be exercised without external auth credentials.

This is the running implementation log. `CHECKPOINT.md` keeps the longer architectural history; this file is the short handoff for active work.

## Host-command security checkpoint — 2026-08-10

- Added `supabase/migration-015-host-plan-commands.sql`: new plans store only a SHA-256 host-token hash; pool advancement, winner decisions and committed event edits run through a locked, security-definer RPC.
- Added `app/api/plans/[id]/command/route.ts` with strict command/token validation and mapped authorization errors.
- Plan creation now returns the one-time host token and stores it only in the creator’s browser local storage; the shared URL never contains it.
- The shared plan page uses the protected command path for new plans and retains a legacy fallback for plans created before migration 015.
- Canonical schema policies now remove anonymous plan/spot transition updates.
- Verification: lint, TypeScript, diff check, smoke checks against the dev server on port 3002, and an escalated production build all pass. A sandbox-only smoke attempt failed because local network access was blocked; the escalated run passed.
- Deployment checkpoint: apply migration 015 after 014 before creating new authenticated plans. Existing plans remain readable and use the compatibility path.

## Audit follow-up

- Remaining high-priority gap: public votes, RSVPs and ratings are still keyed by typed names and share links, so identity impersonation remains possible. This is intentionally not silently changed in this checkpoint because it needs a participant identity design.
- Removed the legacy public `clear plan_spots` delete policy in migration 015 and the canonical schema; plan membership can no longer be deleted by any link visitor.
- Remaining operational gap: host tokens are browser-local; account/device recovery for host controls should be added with authenticated ownership before production launch.

## Smart-search validity checkpoint — 2026-08-10

- Smart search now requires the model to classify the input as a coherent Dubai social plan before returning an intent.
- Gibberish, unrelated text, impossible requests, and non-hangout prompts return a clear 422 invalid-plan response instead of silently defaulting to dinner.
- Existing length, adult-venue, age, rate-limit, and API-key checks remain active.
- Verification: ESLint, TypeScript, and diff check pass.
- Follow-up diagnosis: the configured OpenAI key reaches the API, but the organization returns `429 insufficient_quota`; the endpoint now reports a clear 503 credit-exhaustion message instead of a generic 502.

## UI/UX audit checkpoint — 2026-08-10

- Audited the plan composer, shared voting flow, preview mode, navigation, and responsive form states against `FRONTEND_DESIGN_STANDARDS.md`.
- Smart-search guidance now explains the accepted prompt shape, shows a live character count, and clears stale interpreted intent whenever the prompt changes.
- Shared voting now explains why the primary action is disabled and what the next round requires.
- Unauthenticated preview mode now clearly routes users to sign in before attempting to create a real saved/shared plan.
- Verification: ESLint, TypeScript, diff check, and live smoke checks pass.

## Shared voting mobile checkpoint — 2026-08-10

- Added a responsive shared-vote header treatment for narrow screens so long plan names and deadlines wrap cleanly.
- Tightened mobile shell/card spacing and pool progress sizing without changing the voting logic.
- Kept completed-pool guidance textual and restrained; no decorative status lights or improvised icon UI were added.
- Verification: ESLint, TypeScript, diff check, and live smoke checks pass.

## RSVP choices checkpoint — 2026-08-10

- Added migration 016 with a backwards-compatible `rsvps.choice` field: `coming`, `maybe`, or `no`.
- Updated the real shared-plan result flow to show all three choices instead of a binary “I’m in” toggle.
- Existing `coming` rows remain valid and are mapped safely when read.
- Verification: ESLint, TypeScript, diff check, smoke tests, and production build pass.
- Deployment: apply `supabase/migration-016-rsvp-choices.sql` after migration 015.
- Live schema verification after application: Supabase REST returned the `choice` column successfully.

## Participant identity seam checkpoint — 2026-08-10

- Added migration 017 with nullable participant-token hashes on votes, RSVPs, and ratings plus lookup indexes.
- New shared-plan browsers generate one random per-plan token locally and write only its SHA-256 hash to new interaction rows.
- Legacy name-only rows remain readable; this is a compatibility seam, not the final server-authoritative identity system.
- Verification: ESLint, TypeScript, diff check, smoke tests, and production build pass.
- Deployment: apply `supabase/migration-017-participant-token-seam.sql` before testing new shared-plan votes or RSVPs.

## Participant write enforcement checkpoint — 2026-08-10

- Added migration 018 with security-definer RPCs for votes, RSVPs, and ratings.
- Shared-plan client writes now call those RPCs; anonymous direct insert/update policies are removed from the canonical schema and migration.
- RPCs validate token shape, bind updates to the token hash, and reject a different token claiming an already-tokenized participant name.
- Legacy rows can still be read and safely claimed during transition; full identity/account recovery remains future work.
- Verification: ESLint, TypeScript, diff check, smoke tests, and production build pass.
- Deployment: apply `supabase/migration-018-participant-write-rpcs.sql` after migration 017.
- Live verification after application: an invalid-token RPC call returned 401 / SQLSTATE 42501 without writing data.

## Participant recovery UX checkpoint — 2026-08-10

- Added a clear NameGate disclosure that participant choices are remembered on the current device/browser for the plan.
- Avoided exposing participant tokens in URLs or copyable links while account authentication is intentionally deferred.
- Verification: ESLint, TypeScript, diff check, and live smoke checks pass.
- Future seam: authenticated account/device recovery can reclaim a participant identity without weakening shared-link privacy.

## Live migration-order audit — 2026-08-10

- Live REST schema verification found migration 009 prerequisites are not present: `plans.stage`, `plan_spots.pool_number`, `votes.phase`, and `spots.source` are missing.
- Migration 017’s token columns are present, and migration 018’s invalid-token RPC guard returns 401, but pool voting cannot be considered production-ready until migrations 009–012 are applied in order.
- Required action: apply the missing foundation in order: 005, 006, 007, 008, 009, `010-recommendations-collections`, `011-smart-search`, then `012-place-link-imports`; rerun the shared-plan smoke path afterward. Do not apply 017/018 again unless Supabase reports they were rolled back.
- Follow-up live verification succeeded: stage, pool, phase, source, and participant-token columns are present; invalid-token RPC calls still return 401 / SQLSTATE 42501.

## Security/code-review handoff — 2026-08-10

- Read-only review completed across auth actions, server routes, shared-plan client writes, RLS migrations, participant RPCs, age policy, and public social reads.
- Live checks confirmed direct anonymous vote writes are blocked with 401 / SQLSTATE 42501 and invalid participant RPC tokens are rejected.
- Highest-priority findings for the next agent:
  1. `host_token_hash` is exposed through public `plans.select("*")` reads and plan realtime payloads; move it to a private host table or remove it from every public projection/broadcast.
  2. Migration 018 RPCs need integrity validation: plan/spot membership, phase/pool bounds, plan status, winner/decision state, and non-empty voter names.
  3. DOB remains user-editable through `saveBirthDate`; protect age metadata in a server-owned profile record and prevent unrestricted age escalation.
- Medium-priority findings: plan creation is two writes and can orphan plans; in-memory rate limits are not distributed; legacy direct plan-transition fallbacks no longer work after migration 015; migration ordering needs a single runbook; public social reads expose broad profile/visit relationships.
- No code changes were made for this review checkpoint.

## Exact next-agent start order

1. Read this handoff and `CHECKPOINT.md`; do not rescan the whole repository.
2. Inspect `app/plan/[id]/page.tsx` public projections/realtime, `supabase/migration-015-host-plan-commands.sql`, `supabase/migration-018-participant-write-rpcs.sql`, and `app/auth/actions.ts`.
3. Fix host-token exposure first and add an explicit safe plan projection.
4. Harden all three participant RPCs with relational/state validation and add negative SQL/API tests.
5. Design the immutable/protected DOB record before changing age-sensitive behavior.
6. Run lint, TypeScript, diff check, smoke tests, production build, and live read-only security checks.
7. Update this file and `CHECKPOINT.md` before moving to distributed rate limiting or social privacy.

## Completed

- Built the responsive Dubai planning experience with Plan, Discover, Been, Friends and Profile views.
- Added the three-pool plan flow: nine places, three pools, finalists, then a final vote.
- Added budget, origin area, travel radius, custom places and natural-language smart search.
- Added Supabase Auth with Google OAuth support, email OTP, protected home, callback handling and sign-out.
- Added private date-of-birth onboarding and age-aware recommendations. Accounts are 13+; venue thresholds include 18+ and 21+.
- Blocked sexually explicit/adult-entertainment venue types across custom places, imports, smart search and database constraints.
- Restyled the auth screen to match the product’s architectural ivory, graphite and champagne visual system.
- Added server-side plan creation at `/api/plans`, age/venue/ownership checks, authenticated plan ownership and plan rate limiting.
- Added OTP throttling and the lightweight `npm run test:smoke` checks.
- Applied Supabase migrations 013 and 014 successfully.

## Current issue

- Google sign-in is not enabled in the connected Supabase project. A read-only Auth settings check reports `external.google: false`. Email auth is enabled.
- The login page now explains this clearly instead of showing a generic error.

## Next steps

1. Enable Google in Supabase Authentication → Providers → Google, add the Google client credentials, and allow `http://localhost:3001/auth/callback` in Supabase URL Configuration.
2. Test a real signed-in plan: age capture, restricted category visibility, custom place ownership, nine-place creation and shared voting.
3. Add Playwright browser smoke tests for login, onboarding and plan creation.
4. Add distributed production rate limiting and abuse monitoring for OTP, smart search and public plan actions.
5. Add account deletion/data export and custom-place reporting/moderation.
6. Close the remaining shared-plan promotion gap with a server-side validation path.

## Verification

- `npm run lint` passes.
- `npx tsc --noEmit --pretty false` passes.
- `npm run build` passes.
- `npm run test:smoke` passes: `/login` 200, `/home-preview` 200, unauthenticated `/api/plans` 401.
- Supabase read-only check confirms age-restricted spots are live.

## 390px phone layout checkpoint — 2026-08-11

- Inspected the responsive rules for auth/login, onboarding, home’s five-tab navigation, and the voting surface.
- Confirmed intentional phone behavior in CSS: auth collapses to a single-column flow at 760px; home switches to a fixed, safe-area-aware five-tab bar at 520px; voting cards and controls wrap at 640px.
- No browser engine (Chromium/Playwright/Puppeteer) is installed in this workspace, so pixel-level rendering and tap-target inspection could not be performed honestly.
- Local route/security smoke checks passed against the existing dev server on port 3001: all 13 guards green.
- Next build item remains the signed-in place-link importer persistence; revisit visual verification when a browser-capable environment is available.

## Signed-in importer persistence checkpoint — 2026-08-11

- `/api/place-import` now persists authenticated imports in `place_imports` and associates them with the Planning collection through `place_collection_items`.
- Added authenticated GET loading so saved links survive browser/device changes; duplicate normalized links remain idempotent.
- Demo `/home-preview` keeps its localStorage-only behavior and now classifies links locally instead of attempting an anonymous save.
- Import validation still strips tracking parameters and rejects adult-entertainment links before persistence.
- Verification: ESLint, TypeScript, diff check, and all 13 live smoke guards pass. Production build is blocked only by unavailable Google Fonts network fetches in this sandbox.

## Saved-link collections interaction checkpoint — 2026-08-11

- Added All / Want to try / Planning filters to the saved-link list.
- Kept the filter horizontally scrollable on narrow screens and used existing token styling for active state.

## Interaction polish checkpoint — 2026-08-11

- Added dependency-free horizontal swipe navigation across the five home tabs.
- Added optional haptic feedback for tab changes; unsupported browsers safely no-op.
- Added tactile press states and a restrained avatar focus motion.
- Existing reduced-motion CSS remains authoritative and disables animation/transition effects.

## Playful energy layer checkpoint — 2026-08-11

- Added restrained spring-like hover/press moments to tabs, CTAs, category cards, moodboard items, friend rows, and reactions.
- Added a subtle active-plan pulse and reaction pop to make progress feel rewarding.
- Kept the palette and layout intact; all extra motion is opt-in through `prefers-reduced-motion`.

## Claude handoff checkpoint — 2026-08-11

### Completed in this session

- Added authenticated place-link persistence through `/api/place-import` using `place_imports` and `place_collection_items`.
- Added cross-device loading for saved links and All / Want to try / Planning filters.
- Preserved demo mode as localStorage-only; demo imports classify links locally.
- Added mobile swipe navigation between the five home tabs.
- Added optional haptics with feature detection, tactile press states, reaction-pop feedback, avatar focus motion, and restrained playful hover motion.
- Kept reduced-motion support and existing adult-entertainment restrictions.
- Updated checkpoints throughout the session.

### Verification

- ESLint passes.
- TypeScript passes.
- `git diff --check` passes.
- All 13 live smoke guards pass against the local server.
- Existing server is responding at `http://localhost:3001` (`/login` returns 200).
- Production build is currently blocked only when the sandbox cannot fetch Google Fonts; this is an environment/network issue, not a TypeScript or application error.

### Important handoff context

- No browser engine is installed in this workspace, so 390px visual/pixel verification is still pending.
- Do not recreate migrations 017–019; their security fixes are already applied and verified live.
- Do not invent signed-in data or read DOB from auth metadata.
- `NEXT_AGENT.md` contains the broader security/schema rules and build order.

### Recommended next build order

1. Finish authenticated visit collections and photo memories in the Been view, including Storage/RLS verification.
2. Add authenticated friend invites/circles without exposing broad profile data.
3. Replace process-local rate limiting with a distributed production-safe strategy.
4. Add browser-based 390px tests when a browser-capable environment is available.
5. Add deeper drag/reorder interactions only where persisted ordering exists.

## Useful commands

```bash
npm run dev
npm run test:smoke
npm run lint
npx tsc --noEmit --pretty false
npm run build
```

## Colour-for-state and swipeable voting — 2026-08-11

- One live accent `--color-live` for state only; champagne reserved for the
  outcome. Theme-scoped (`#2f4bd6` day / `#8aa0ff` night) because no single hue
  clears AA on both grounds. Rule recorded in `FRONTEND_DESIGN_STANDARDS.md`.
- Voting round is a native `scroll-snap` carousel on phones; round progress is
  dots; the round animates in once; live tallies bump and clear.
- Removed the infinite `active-row-pulse`; mirrored hover-only tilts onto
  `:active` so touch devices get press feedback at all.
- Committed the previous agent's pending work first (`5a66ae6`) so the two
  passes are separable: importer persistence, swipe tabs, haptics, motion CSS.
- Verification: ESLint, TypeScript, build, 13/13 smoke guards.

### Still open (highest value first)

1. **See it on a phone.** The `<=520px` layout, the voting carousel and the
   round dots have never been observed rendering. This is the top item.
2. ~~Seed a multi-round plan~~ — done. `supabase/seed-multi-round-plan.sql`
   creates plan `22222222-2222-2222-2222-222222222222` with three rounds of
   three, a host token, and three votes already in round 1. Run it in the
   Supabase SQL editor; it is re-runnable and touches only that plan id.
   Testing instructions are in the footer of that file.
3. Visit collections and photos (migration 010 tables still unused).
4. A way to add a friend (`addFriend` and 8 other `lib/social.ts` functions
   still have zero callers).
5. ~~Distributed rate limiting~~ — implemented in migration 020; pending live apply.
6. ~~A test runner~~ — focused Node security tests now run with `npm run test:security`.

Full instructions, hard rules and the list of traps that have already caused
bugs here are in `NEXT_AGENT.md`. Read that first.


---

## Production-hardening implementation — 2026-08-19

### Implemented

- Added production HTTPS/HSTS, CSP nonces, security and cookie headers,
  restrictive permissions, CSRF protection, capped streaming JSON readers,
  origin/Fetch Metadata checks, and client helpers for protected requests.
- Added Cloudflare Turnstile to email OTP and anonymous shared-plan entry.
  Email requests use enumeration-resistant responses.
- Added Supabase anonymous guest sessions and migration-020 `plan_access`
  membership so shared plans and private Realtime Presence are plan-scoped.
- Replaced multi-write client plan creation with the transactional,
  server-authoritative `create_secure_plan` RPC. It enforces permanent auth,
  immutable age, exact same-category candidates and an allowlisted payload.
- Added Postgres-backed request quotas, including 30 AI searches per user/day
  and 300 globally/day, plus minimized security events and retention cleanup.
- Restricted social reads, durable profiles, custom spots, participant writes,
  storage MIME types and image sizes. Added client decode/dimension checks.
- Added Terms and Privacy pages backed by required production legal variables.
- Removed template-like skyline/confetti/grid/orb/shadow/hover decoration and
  rendered emoji avatars. Fonts are now self-hosted and open licensed.
- Upgraded Next.js and ESLint config to 16.3.1; resolved npm audit to zero.
- Added `tests/security.test.ts`, expanded smoke coverage and documented hosted
  configuration in `SECURITY_SETUP.md`.

### Database status

- Migration 020 exists locally and its end state is mirrored exactly in
  `supabase/schema.sql` (apart from the migration-only heading).
- Migration 020 is **not applied live**. Existing smoke checks prove the live
  migration-019 guards only. Follow `SECURITY_SETUP.md` for the migration,
  control-secret hash, Auth settings and cleanup cron.

### Verification

- ESLint and TypeScript pass.
- Focused security tests pass (sanitization, double-submit CSRF, JSON/content
  type/body caps).
- Next 16.3.1 production build passes across 15 routes with webpack.
- Expanded localhost smoke suite passes, including CSP/security headers,
  missing-CSRF 403, valid-CSRF unauthenticated 401 and all prior DB guards.
- `npm audit` reports zero vulnerabilities; `git diff --check` passes.
- Graphify update completed: 794 nodes, 1,245 edges, 68 communities.

## Cursor mobile-preview handoff — 2026-08-19

- `lirobi.phone-preview` 3.1.9 is installed in Cursor.
- `.vscode/settings.json` sets `mobile-preview.url` to
  `http://localhost:3001` and the device to iPhone 13 Pro.
- Local development omits X-Frame-Options, COOP/CORP and CSP frame-ancestors
  so the extension iframe works. Those protections remain enabled in
  production.
- The preview is in editor column two. Hide the Secondary Sidebar to free the
  right side. Keep the terminal visible and drag its upper divider downward;
  the extension auto-scales the phone according to remaining vertical space.
- Immediate next coding task: use this preview to audit real alignment,
  wrapping, overflow and safe-area behavior at phone width. Start with the
  home screen visible in the latest screenshot, then login, onboarding, all
  home tabs and a multi-round shared plan.

## Migration 020 applied + AI-engineering workstream opened — 2026-08-24

### Migration 020 is live. It was also an outage fix, not just hardening.

`app/api/plans/route.ts:48` calls `create_secure_plan`, which is defined **only**
in migration 020. Because 020 was unapplied, **plan creation had been broken
against the live project** — every attempt hit `PGRST202`, fell into the
`status = 500` branch, and returned "Couldn't start the plan." In production it
would have failed one step earlier, since `consumeQuota` fails closed when
`consume_app_quota` is missing (429). Nobody had noticed because no automated
check covered the 020 boundary.

Applying 020 exposed a **second, separate** failure: `SECURITY_CONTROL_SECRET`
was absent from `.env.local`, so `controlSecret()` returned the dev fallback
string, `consume_app_quota` rejected it, and plan creation returned 429 instead
of 500. The `PGRST202` escape hatch in `consumeQuota` no longer applies once the
function exists. **Both halves are now done:** a 32-byte secret is in
`.env.local` and its bcrypt hash is stored as `app_control_secrets.name =
'server-control'`. Verified matching.

The same value must be set as a server-only Vercel variable before deploying.

### Live verification (read-only probes with the publishable key)

| Probe | Result |
|---|---|
| `set_birth_date` (019 control) | `42501 Sign in first` — proves the probe method |
| `create_secure_plan` | `42501 A permanent account is required` — exists, body check reached |
| `claim_plan_access` | `42501 Authentication required` |
| `consume_app_quota` | `42501 Server authorization required` |
| `purge_security_operational_data` | `42501 permission denied` — correctly revoked |
| anon insert `plans` | `42501 permission denied for table plans` — REVOKE active |
| anon read `spots` | `[]` — the new `to authenticated` policy |
| `valid_control_secret(<real secret>)` | `true` — env and DB hash match |

`npm run test:smoke` 19/19 green. New `npm run test:smoke:020` 10/10 deployment
guards green (see defect 1 for the 11th).

**Method note for whoever probes next:** PostgREST resolves functions by exact
parameter-name set, so a wrong arg list returns `PGRST202` and looks identical
to a missing function. Always copy the signature out of the migration file. A
4-arg probe of `cast_plan_vote` (it takes 7) produced a false "missing" here.

Also do not test the control secret through `consume_app_quota`: its guard is
`not valid_control_secret(...) or uid is null or ...`, so an unauthenticated
call raises the same `42501` whether the secret is right or wrong. That produced
a false "secret rejected" conclusion in this session before it was caught.

### Defect 1 — `valid_control_secret` is an anon-callable brute-force oracle

**Open live. Migration 021 is committed locally but unapplied.** Found by
`qa-test`, reproduced
live with nothing but the publishable key and no session:

```
POST /rest/v1/rpc/valid_control_secret {"p_secret":"definitely-not-it"} -> 200 false
POST /rest/v1/rpc/valid_control_secret {"p_secret":"<real secret>"}     -> 200 true
```

An unauthenticated, unmetered oracle confirming whether a guessed value is the
server-control secret that gates `consume_app_quota` and `record_security_event`.

**Root cause, and it generalises:** migration 020 line ~352 does `revoke all on
function valid_control_secret(text) from public;`. Supabase's default privileges
already granted EXECUTE to `anon` and `authenticated` **by name**, and revoking
from `PUBLIC` does not cancel a named grant. Line ~418 of the same file gets it
right — `revoke ... from public, anon, authenticated` — and that function does
correctly answer `permission denied`.

The same root cause leaves `create_secure_plan`, `claim_plan_access` and
`consume_app_quota` executable by `anon`. Those fail *safe* today only because
each body checks `auth.uid()` first. `valid_control_secret` is the one that
leaks, because it returns a boolean instead of raising.

Practical risk today is low — the live secret is 256 bits of entropy. The danger
is that every `revoke ... from public` line in 020 reads as protection it is not
providing.

### Defect 2 — share-link "plan not found" flash (fixed in `470ca28`)

The load previously ran before `bootstrapAccess` completed anonymous sign-in +
`claim_plan_access`. Post-020 RLS hid that pre-claim read, so `.maybeSingle()`
returned `{data: null, error: null}` and the page treated it as missing.
`470ca28` makes the load wait for `access === "ready"` and keeps the checking
state ahead of not-found. Live browser verification remains blocked while
anonymous sign-ins are disabled.

### OpenAI status — verified, blocks the AI phases

| Check | Result |
|---|---|
| Key | valid, `GET /v1/models` 200 |
| `gpt-5.6-luna` (`smart-search/route.ts:14`) | **real**, present in the account's model list |
| `text-embedding-3-small` | available |
| **Credits** | **ZERO** — a 1-token embeddings call returns `429 insufficient_quota` |

Backfilling the whole spot catalog would cost roughly **$0.0002** (~100 spots ×
~60 tokens). A minimum top-up unblocks RAG, tool calling and the trace demo.
Do not report AI behaviour as working off a 429.

`https://api.open-meteo.com` verified working with **no API key and no SDK**,
correct `Asia/Dubai` timezone — that is the weather tool for the agent loop.

### Verification

- `npm run test:smoke` — 19/19 green against localhost:3000
- `npm run test:smoke:020` — 10/10 deployment guards green, 1 red (defect 1)
- Migration 020 confirmed live by direct probe, not by assumption

## Shared-plan race fix + real-data Wrapped — 2026-08-24

- `470ca28` fixes the post-020 access race: the plan read waits for access to be
  ready and the render shows the checking state before not-found. Anonymous
  sign-ins are still disabled live, so the shared-plan path is not browser-
  verifiable and remains unavailable to guests.
- `3d07a6a` moves Wrapped into the signed-in Profile and computes the current
  `Asia/Dubai` month from real plans, visits, group labels, ratings and spots.
  It has deterministic ties, honest empty/error states, group-rating labeling,
  partial-stat omission, and accessible Web Share/clipboard feedback.
- Security review kept all aggregation behind authenticated, RLS-scoped reads
  and introduced no schema or new client write path. Friend invites were not
  wired: typed RSVP companion names are not account identity, and direct
  symmetric friendship creation lacks consent. Reserve 022 for pgvector and
  023 for the account-link/request/acceptance seam.
- Verification passed: lint, TypeScript, 3/3 security suites, 8/8 Wrapped tests,
  the 15-route production build, normal smoke, and `git diff --check`.
  `test:smoke:020` remains red only because migration 021 is unapplied.
- Live blockers rechecked: anonymous sign-in is disabled;
  `valid_control_secret({"p_secret":"wrong"})` returns `200 false`; and the
  one-token embeddings call returns `429 insufficient_quota`. AI behavior is
  not live-tested.

## Blocker re-probe + two corrections — 2026-08-24 (later)

### All three blockers re-probed live and still open

| Blocker | Probe | Result |
|---|---|---|
| Migration 021 | `valid_control_secret {"p_secret":"wrong"}` | `200 false` — **oracle still live, not applied** |
| Anonymous sign-ins | `POST /auth/v1/signup {}` | `422 anonymous_provider_disabled` |
| OpenAI credits | 1-token `text-embedding-3-small` | `429 insufficient_quota` |

The share-link vote path remains dead, so `470ca28` still cannot be
browser-verified.

### Correction: the client-supplied `age` was NOT a security hole

An earlier note in this session described the client-supplied `age` in
`lib/deal.ts` as a live hole that moving retrieval server-side would close.
**That was overstated. Recording it so it does not propagate.**

`create_secure_plan` enforces age properly server-side: it reads `age_value`
from the server-owned write-once `member_ages` table (not from the request),
applies the 18/21 category thresholds, and rejects the plan unless **all nine**
spots satisfy `age_value >= greatest(s.minimum_age, category threshold)`.
Plan creation is correctly gated. A tampered client-side age changes what the
picker *displays*, not what can be created.

The honest reasons to move retrieval server-side are: RAG requires it (a browser
cannot embed a query — the OpenAI key is server-only), and `lib/deal.ts`
currently ships the whole candidate pool plus every matching `ratings` row to
the client on every deal.

### Finding — age-restricted venues are enumerable. Owner decision, not fixed.

`read permitted spots` (migration 020, line 68) has **no age predicate**:

```sql
create policy "read permitted spots" on spots for select to authenticated using (
  source = 'curated' or visibility = 'community' or ...
```

Any authenticated account — including a 13-year-old — can list every
`source = 'curated'` spot straight from `GET /rest/v1/spots`, 21+ nightlife
venues included. Moving `lib/deal.ts` server-side does **not** change this;
only an age-aware policy would.

Severity is catalog visibility, not an authorization bypass — plan creation is
properly gated (above). Fixing it means joining `member_ages` into the policy,
which costs a lookup on **every** spots read. Owner chose to record and defer.

### Note for the next probe

Two probe traps already produced false conclusions in this project; both are
documented in `NEXT_AGENT.md`. A third to add: `consume_app_quota` cannot be
used to test the control secret, because its guard is
`not valid_control_secret(...) or uid is null`, so an unauthenticated call
raises the same `42501` either way. Use `valid_control_secret` directly — which
is possible only because migration 021 is still unapplied.

### Server-side dealing landed — `0de2fc8` + tests

`lib/deal.ts` (112 lines, browser) → `lib/spots/match.ts` (pure core + I/O
shell) + `app/api/spots/deal/route.ts`. `lib/deal.ts` is now a 40-line
`secureJsonFetch` wrapper with byte-identical exported signatures, so
`components/StartPlanForm.tsx` is **unchanged** — `getBeen()` still runs in the
browser inside `deal.ts` and rides along in the request body.

**Equivalence was proved, not assumed.** A fixture parity harness ran the
pre-move algorithm verbatim against `dealFromPool` with a seeded RNG across 8
cases (baseline, exclude+age 18, age 13, budget, vibe keywords, avoid keywords,
origin/radius, and the `< count → null` path). Identical output on all 8.
`tests/spots-match.test.ts` adds 14 tests; the suite is now 25 (3 security +
8 wrapped + 14 dealing) under a consolidated `npm run test`.

Deviations from the original spec, both deliberate: `readJsonBody` cap is 16 KB
not 4 KB (200 uuids is ~7.5 KB on its own, so 4 KB would 413 anyone with a real
`been` list), and a missing `memberAge` falls back to `MIN_ACCOUNT_AGE` (13) —
fail closed, not open.

**No quota on this route yet.** `consume_app_quota` accepts only
`smart-search | plan-create | place-import`, and borrowing `plan-create` would
spend the plan bucket on re-deals and lock users out of creating a plan. The
route is an authenticated RLS-scoped read with no writes and no external I/O.
A `"spot-deal"` scope rides along with migration 022.

**The `SpotAffinity` seam** is `(spot) => number | null`, applied as
`embed(spot) ?? keywordScore(spot)` to rows that have **already passed every
filter** — it can reorder survivors, never admit one. That is the structural
guarantee that similarity can't bypass the age gate.

#### Correction: the sort comparator is fine

The implementing agent flagged the comparator as "not a consistent ordering."
**It is consistent.** Expanding it:

```
categoryBias*2 + affinity(b) - affinity(a) + score(b) - score(a)
  = (2·[b matches] + affinity(b) + score(b)) − (2·[a matches] + affinity(a) + score(a))
  = k(b) − k(a)
```

It is a single-key descending sort — antisymmetric and transitive. No action.
Recorded so the false concern doesn't get "fixed" later.

## T2 Frontend — Wave 1 FE.1 + FE.2 + FE.8 committed — 2026-09-01

Found the full FE.1/FE.2/FE.8 implementation already written but uncommitted in
the tree (a prior session's work, mixed with T1/T0 changes). Verified and
committed the frontend-owned files rather than rewriting.

- **FE.1 (`ba6ba6b`)** — signed-out `/` renders the marketing hero
  (`<HomeExperience demoMode />`) instead of `redirect("/login")`. New `fixtures`
  prop keeps invented friends/visits/photos on the dev-only `/home-preview` only;
  `accountTabs` gate hides the tab bar / avatar / account views when there is no
  account behind them, showing a "Sign in" nav link instead.
- **FE.2 (`9bd4042`)** — `--token-shadow` (graphite day / brass night, contrast
  measured in comments); `.token` signature restored on the vote card
  (`OptionCard`) and primary commit actions; hover-lift gated behind
  `@media (hover: hover)`. The end-of-file restraint block was deleted (it
  cancelled hover `transform` on every control and re-killed the signature) and
  replaced with a note — aligns with the owner's 2026-08-28 Motion reversal.
  One cleanup beyond the found diff: removed the superseded `.home-primary-cta`
  `box-shadow: none` + soft-glow `:hover`, which still fired on touch taps.
- **FE.8** — `.home-avatar` 40px → 44px touch floor, folded into the FE.2 commit
  (same file).

Verification: `npm run lint`, `npx tsc --noEmit`, `npm run test` (25/25),
`npm run build` (16 routes) all green; `git diff --check` clean. Desktop hero
confirmed in Chrome in both day and night themes — no login redirect, "Sign in"
button in the nav, token offset shadow on the primary CTA. Mobile nav CSS
reviewed (`.home-nav__signin` survives the ≤520px `.home-nav__link` hide);
live mobile/focus screenshots skipped — the extension's browser was pointed at a
different machine's `localhost:3000`. No `security` subagent invoked: FE.1/FE.2
touch no RLS, no voting writes, no Realtime publication, no model-output path.

#### Real finding: the ratings signal is largely inert

`read accessible ratings` scopes `ratings` to plans the caller already has
access to, so for most users almost every spot falls back to the unrated 3.6
prior. The "community rating" term in the ranking is effectively per-user
today. Preserved exactly by the move (the route uses the caller's session, not
a service role). Worth a product decision before RAG lands, since it means
ranking currently rests almost entirely on the keyword score.

## BE.1 — share-link vote path + migration 023 — 2026-09-01 (T1 Backend)

### Honest failure for guests (blocked on B1, not by it)

`lib/supabase.ts` `bootstrapPlanAccess()` (adopted from a prior uncommitted
pass, committed now) redeems the share uuid and returns a typed
`PlanAccessDenial` instead of throwing: `anonymous-disabled` (owner toggle B1,
not the visitor's link), `captcha-required`, `sign-in-failed`, `not-found`,
`claim-failed`. Non-prod keeps the `PGRST202` escape hatch; prod fails closed.
`lib/types.ts` gains `CastVoteResult` for the new RPC payload.

The vote page (`app/plan/[id]/page.tsx`, Frontend-owned) still runs its own
inline `bootstrapAccess` that collapses `anonymous-disabled` into a generic
"link may be invalid" screen. Cross-lane request filed to T2 to switch it to
`bootstrapPlanAccess` and give each reason its own state. End-to-end guest vote
stays **unverifiable** until B1 — not claimed as passing.

### Migration 023 — explicit vote idempotency

`cast_plan_vote` was idempotent per (plan, participant, round) by delete-then-
insert, but that races: two concurrent calls by one participant could both
delete (0 rows) then both insert, giving one participant two YES rows in a
round that `execute_plan_command` then tallies twice. 023 adds a partial unique
index `votes_participant_round_key (plan_id, participant_token_hash, phase,
pool_number) where participant_token_hash is not null`, dedupes any existing
offenders (keep newest by `(created_at, id)`), drops the redundant
`votes_participant_token_idx`, and rewrites the write path to `insert ... on
conflict do update`. Return type `void` → `jsonb` (`{plan_id, phase,
pool_number, spot_id}`), byte-identical on a replayed call. Signature and grant
unchanged; the client only checks `error`, so no app change. Reviewed by the
`security` subagent before commit.

Concurrency test on the tally handed to `qa-test`: two `cast_plan_vote` calls,
same participant/round, different spots, fired in parallel → exactly one row
survives and the tally counts it once. Also flagged that the `smoke-test.mjs`
`cast_plan_vote` guards now short-circuit on the post-020 anon grant (401
"permission denied for function") instead of exercising the validation branch —
real validation coverage needs an authenticated session.

### Live probes (2026-09-01, publishable key, no session)

| Probe | Result | Means |
|---|---|---|
| `valid_control_secret {"p_secret":"wrong"}` | `200 false` | migration 021 still unapplied — oracle live |
| `consume_app_quota {forged, "spot-deal"}` | `42501` | same as `plan-create` and a bogus scope — 022 not externally probable |
| `cast_plan_vote` (anon) | `42501 permission denied for function` | 020's anon revoke is live; 023 preserves it |
| `test:smoke` | 19/19 | — |
| `test:smoke:020` | 10 green, red only on the `valid_control_secret` oracle guard | 021 |

**022 owner verification** (SQL editor, needs owner):
`select * from pg_publication_tables where pubname='supabase_realtime' and tablename='plan_spots';` → expect one row.
`select consume_app_quota('<real server-control secret>','spot-deal');` → expect a boolean, not an exception.

Verification: `npm run lint`, `npm run typecheck`, `npm run test` (25),
`npm run build` (16 routes) all green.

## Migrations 021 / 022 / 023 applied live — 2026-09-01 (T0, via Supabase MCP)

The Supabase MCP was authenticated (OAuth, org `aryansajiv19's Org`) and all
three pending migrations applied to project `zyojaoyatunjwgbivaqu` with
`apply_migration`. This project does not use the migration ledger, so state was
verified by direct `pg_proc` / `pg_indexes` / `pg_publication_tables` probes, not
by `list_migrations`.

- **021 (`revoke_anon_execute`)** — the pre-probe already showed the target grant
  state (anon EXECUTE absent on `valid_control_secret`, `create_secure_plan`,
  `claim_plan_access`, `consume_app_quota`, `execute_plan_command`; kept on
  `record_security_event`). Re-applied for the record; idempotent. The
  2026-08-24 "`200 false`" oracle probe was stale — the grants are correct now.
- **022 (`spot_deal_quota_and_guest_realtime`)** — `consume_app_quota` now
  accepts `spot-deal` (30/min, 300/day); `plan_spots` added to
  `supabase_realtime`. Both verified.
- **023 (`vote_idempotency`)** — **the committed file is wrong**: it uses
  `create or replace function cast_plan_vote ... returns jsonb` on a function
  that currently `returns void`, which Postgres rejects (`42P13 cannot change
  return type`). Applied a corrected version with `drop function if exists
  cast_plan_vote(uuid,uuid,text,boolean,text,smallint,text)` before the create;
  the existing `revoke/grant` lines already cover the ACL reset that drop+create
  causes. Verified live: `cast_plan_vote` returns `jsonb`, unique index
  `votes_participant_round_key` exists, old `votes_participant_token_idx` dropped,
  `anon` cannot execute it, `authenticated` can, vote count unchanged (4 — no
  duplicates to collapse), zero unique constraints on `votes`.
  **T1 action:** patch `supabase/migration-023-vote-idempotency.sql` (add the
  `drop function`) and confirm `schema.sql` carries the jsonb-returning body.

`get_advisors(security)` after: no regression from these three. The standing
noise — `rls_enabled_no_policy` on the 5 definer-only tables (intentional) and
`{anon,authenticated}_security_definer_function_executable` on the RPC surface
(by design) — is unchanged. One real follow-up for SEC.4: the same
"`revoke from public` misses the named `anon` grant" root cause 021 fixed still
leaves `set_birth_date`, `current_member_age`, `ensure_authenticated_profile`,
`ensure_default_place_collections`, `mirror_friendship`,
`people_default_place_collections`, `rls_auto_enable` anon-executable. They fail
safe in-body, but the grants should match intent.

Only remaining core-loop blocker: **B1** (enable anonymous sign-ins — dashboard).

## Migration 024 (SEC.4) written + lane progress — 2026-09-01 (T0 integrating)

- **024 committed on `lane/backend` (`75f8bd3`), integrated to `ai-engineering`, NOT yet applied** — awaiting owner approval (021–023 were explicitly authorised; 024 is a new migration against the live prod DB). Once approved, T0 applies via `apply_migration` and re-verifies with the trailing SELECT.
- **`rls_auto_enable` is live-only drift** — named in the SEC.4 advisor list but defined in no migration and not in `schema.sql`. 024 revokes it defensively if present. Owner decision pending: capture its definition into `schema.sql`, or drop it. (T0 will `pg_get_functiondef` it during the 024 apply so the decision has the actual body in front of it.)
- mig-023 file corrected (`67a0ccf`); security Low finding fix (`ec5c7fa`).
- `qa-test` dispatched by T1 for 023 idempotency + tally-concurrency (running).
- T2 FE.7 committed (`a1773b1`): new `components/VoteState.tsx`, `bootstrapPlanAccess()` wired into `app/plan/[id]/page.tsx`, per-`PlanAccessDenial`-reason screens. Integrating.

## ✅ Guest vote path verified end to end — 2026-09-01 (T2)

Against a fresh browser profile (localStorage cleared), on lane/frontend's build:
`/plan/22222222-…` → anon session minted → `claim_plan_access` → plan reads →
NameGate → typed name → cast a Round-1 vote. "Selected" state + live count bump
(3→4) both worked. `bootstrapPlanAccess` + `cast_plan_vote` (mig-023 jsonb path)
confirmed working for an anonymous guest. Host decide not run (guest has no host
token; that path unchanged by FE.7).

This is the first time the core loop has worked for a no-account guest —
`PRODUCT_STRATEGY.md` delivery item #1. Recorded as FE.10 in PRIORITIES.md: the
`/login` "Sign in" from the guest-paused screen has no `next` param, so it lands
on `/home` not the plan.

## Migration 024 applied live — 2026-09-01 (T0, owner-approved)

Applied via Supabase MCP `apply_migration`. Verification SELECT confirmed the
intended end state (anon=false on all 7; authenticated=true on the 3 RPCs,
false on the 4 internal fns). `get_advisors(security)` after:

- **SEC.4 function-grant goal met.** `anon_security_definer_function_executable`
  now flags only `record_security_event` (kept for pre-session OTP telemetry).
- **New advisor cluster from B1, not from 024:** `auth_allow_anonymous_sign_ins`
  now fires on ~20 tables. Expected — enabling anon sign-ins means every
  `to authenticated` policy also applies to anon sessions (anon users carry the
  `authenticated` role). The membership scoping (`plan_access`) is what actually
  restricts a guest; the plan/vote/rsvp/ratings/spots policies are the intended
  post-020 guest-read surface. **For `security` to assess (T1):** `friendships`,
  `people`, `visits*`, `place_*`, `storage.objects` also appear — a guest can't
  get a `people` row (profile creation now needs `is_permanent_user()`), so the
  social-graph write policies are likely inert for anon, but confirm.
- `function_search_path_mutable` still on 3 trigger fns
  (`people_before_write`, `trim_companion_name`, `trim_visit_text`) — pre-existing,
  minor, own task.
- `auth_leaked_password_protection` disabled — irrelevant, this app is passwordless.

**`rls_auto_enable` decision:** it's an event-trigger function (event trigger
`ensure_rls`) that auto-enables RLS on any new `public` table — a genuine safety
net, `security definer`, `search_path = pg_catalog`. Recommend **T1 captures its
definition into `schema.sql`** (it's live-only drift, and a scratch rebuild
should have the same guard). Not callable as an RPC (returns `event_trigger`),
so the 024 revoke is pure tidy. Definition is in the T0 session transcript.

## Design implementing directly — turn-14 palette, motion, kokonutui slice — 2026-09-02

Owner told Design's session directly to implement (not just spec) and approved
a 4-step plan; Design correctly refused to drop that on a second-hand "go back
to spec-only" relay from T0 and surfaced the conflict instead — resolution
pending the owner.

Three commits integrated (`00ed31d`, `0184c64`, `09307fc`), gate green:

- **Token layer**: a real 14-color palette, day + night, chosen by the Dubai
  clock (`lib/dubai-phase.ts`, `ThemeSync`), server-stamped so there's no
  flash. The five category-group hues are retired (decision table in the
  handoff); `.token`'s hard-offset shadow retired (supersedes FE.2). Manrope
  swapped to a variable font, 372K of static TTFs deleted.
- **Two owner calls on top**: serif display face, teal accent.
- **Motion + a curated `kokonutui` slice**: new deps `motion`, `lucide-react`,
  `clsx`, `tailwind-merge`, `shadcn` registry config (`components.json`).
  `npm audit --omit=dev`: 0 vulnerabilities.

**Two real bugs found and fixed along the way:**
1. `HomeExperience`/`app/plan/[id]` each carried a local `--night` class
   alongside the document `data-theme` — the two could disagree. This *was*
   FE.4, confirmed real (my earlier "verify, don't assume" flag was right).
   One switch now (`[data-theme="night"] .home-experience`).
2. **Correction to the 2026-09-01 "front-door blank screen = capture
   artifact" note — wrong mechanism, right practical conclusion.** It's
   `HomeExperience` gating content behind `opacity:0` + a `requestAnimationFrame`
   entrance; a backgrounded Chrome window freezes rendering so rAF never
   fires. Real users with a focused window were always fine. Screenshot
   tooling in this environment needs to force the entrance end-state before
   capturing, not just scroll.

**Environment issue found and handled:** `npm install` in the design worktree
silently replaced its symlinked `node_modules` with a real ~500MB directory
(installing the new deps). Worktree `node_modules` symlinks are retired as of
today — see `AGENT_COORDINATION.md`'s Worktrees section. `.env.local` symlinks
are unaffected.

**Two items now ownerless** (Security/Review closed before picking them up):
`next.config.ts` needs `images.remotePatterns` for the photo-led design; the
handoff spec requires vote contents withheld server-side until a round closes,
which `execute_plan_command`/the vote read path doesn't do today. Both need
reassignment.

## The two orphaned items — resolved, both deferred (2026-09-02)

- **`images.remotePatterns`** — Design's call, and it's the right one: don't
  add it yet. There's no photo pipeline and no chosen host yet (`Spot.photo_url`
  is mostly null); every current `next/image` already correctly uses
  `unoptimized` for that reason. A guessed allowlist becomes an SSRF surface
  the moment it's a wildcard, and nobody tightens a guessed one later. Park
  until a real photo source is chosen (Design's upcoming photo-wall work),
  then it needs a `security` subagent look at the specific hosts — not a lane
  picking it up as tidy-up.
- **Server-side vote-withholding** — correctly not design's to build (schema +
  RLS), but also not ready to build: it only matters once the handoff's
  keep/pass + hidden-third-card voting model exists, and nothing has started
  on that yet. Deferred with it, not separately.

Neither is actionable right now. Re-raise both when their real prerequisite
(chosen photo host; the new voting model) actually lands.

---

# Appended 2026-09-16 — 2026-09-05 through 2026-09-06

Split out of `worklog.md` for context hygiene: the migration 035-041 apply
cycle, the scale and silent-truncation findings, and the 69-commit T0 session.
Everything from 2026-09-07 onward stays live in `worklog.md`.

## 2026-09-05 — T1 Security/Backend: coordinate backfill (staged) + a benchmark that came back null

**The gap.** All 82 curated spots had null `latitude`/`longitude` on the
live project, so "getting there" (haversine distance + Maps link, shipped
that morning) could never render for a real user. Not a code bug — missing
data.

**Backfilled 40 of 82, not 82, and the gap is the point.**
`scripts/backfill-spot-coordinates.mjs` geocodes against Nominatim (OSM's
free geocoder — no paid Places API, per the standing call), sequentially at
~1 req/sec with a real User-Agent per their usage policy. It only reads the
live catalog and writes a local review file; it never touches the database
and no live code path depends on it. One-off, not a pipeline.

The strict `"name, area, Dubai"` query matched 27. A looser name-only
fallback matched 26 more — and **half of those were the wrong venue**.
"DRIFT Beach Dubai" matched Drift Burgers. "Garage Dubai" matched the Dubai
Mall Zaabeel Parking Garage. "BLU Dubai" (Al Habtoor City) matched Radisson
Blu Deira Creek. McGettigan's and VOX each matched a real branch, just the
wrong one. 13 rejected by hand, 13 kept.

The other 42 stay null deliberately. A null hides the distance line; a wrong
coordinate walks somebody to the far side of the city. Loosening the query
further is what produced the bad matches, so the remainder wants a hand
lookup, not a cleverer script. Coordinates live only in
`migration-037-backfill-curated-coordinates.sql`, with a pointer from
`seed-categories.sql` rather than a duplicate copy that would drift the
moment one of the 42 is hand-corrected. Updates are keyed by id and guarded
on `latitude is null`, so a re-run can't clobber a correction. Validated on
the local stack: 40 rows on the first run, 0 on the second. **Staged, not
applied** — owner's call, same as every migration here.

**Benchmarked 7c69a9c (T0's `Promise.all` on `getUser` + `consumeQuota`):
real uncontended, null at the ceiling.** n=1: 61.6ms → 56.3ms median p50,
winning 12/12 paired reps — about one local round trip, which is exactly
what was removed. n=50 and n=100: nothing outside run-to-run noise, and the
~n=100 ceiling did not move. The README's stated cause looks simply wrong —
the wall isn't serial round trips, it's one `next start` process saturating,
and firing two queries at once doesn't shrink the queue behind them. Kept
the change (free, less waiting, worth more off-loopback), recorded as a null
result rather than dressed up as 3%.

**Method note, because it nearly fooled me:** measuring one build then the
other showed a clean ~40% win that was entirely JIT warm-up — a cold server
runs ~2x its warm self, dwarfing the effect. Rebuilt to run both commits
simultaneously on separate ports with alternating paired reps and discarded
warm-up rounds; `scale.mjs` takes `LOAD_APP_URL` for this now. Any earlier
sequential before/after number in this repo is suspect for the same reason.

Also documented a setup trap: with `app_control_secrets` unseeded locally,
every quota-gated route returns 429 "Too many deals" on a fresh user's first
request — actually `consume_app_quota` raising 42501 and `consumeQuota()`
failing closed.

Commits: `b733703` (geocoding + migration 037, staged), `4e5a68b`
(benchmark + harness). Gate green throughout.

---

## 2026-09-05 — T1 Security/Backend: one account through the whole arc

`scripts/verify-journey.mjs` walks a single fresh account end to end against
the local stack and asserts the real rows at every hop: sign up → profile →
age → deal → create (voting path *and* direct path) → share → a second
identity claims access → pool votes → advance → final vote → decide → the
last mile (event/booking) → RSVP with carpool fields → rate → log the visit
→ Been → collection. A third identity is a negative control throughout.
**82 checks across 19 steps, 80 passing.**

**The seams hold.** `plan_access` gates an uninvited identity out of the
plan, its spots, and voting (42501). The host token is stored only as a
SHA-256 hash. `stage` gates `phase`, so a pool vote is refused once the
final round opens. One participant token carries the same `voter_name`
across vote → RSVP → rating. A re-vote replaces a pick rather than adding a
second row. Direct plans land `decided`/`decided` with one advanced
`plan_spot` and a host `plan_access` grant.

**Finding 1 — `set_plan_rsvp`'s null-choice guard doesn't guard.**
`p_choice not in ('coming','maybe','no')` evaluates to NULL, not TRUE, when
`p_choice` is NULL, so the `or` never fires and a null choice reaches the
insert and dies on the column's NOT NULL as a raw `23502` instead of the
intended `42501`. **Not reachable from the UI** — `setRsvp` in
`app/plan/[id]/page.tsx` is typed to the three literals — and there is no
integrity impact, so this is latent, not live. Migration 035's newer
`p_transport` guard avoids exactly this trap (`is not null and ... not in`);
the older `p_choice` line never got the same treatment. One-line fix; worth
riding along with the next migration rather than opening its own approval
round.

**Finding 2 — a decided plan still can't show "getting there".** The
journey's winner had null coordinates *on a stack that already has migration
037 applied*. Per category this is much sharper than "42 are null":

| coverage | categories |
|---|---|
| 0% | beach_club, escape, padel, wellness |
| 25-40% | brunch, dessert, karaoke, shisha, nightlife, water, dinner |
| 50-75% | games, sports, adventure, family, live_music, beach, cafe, movie, vibes |

Four categories can **never** render a distance line, and dinner — the
most-used category — sits at 40%. If the owner wants the last mile to feel
real, hand-pasting coordinates for those four categories (12 spots) buys
more than any further geocoding would.

**Two of my own assumptions were wrong first**, recorded so the next person
doesn't repeat them: voting is one selection per (participant, round), not a
yes/no per card — a `false` value DELETES your pick rather than recording a
"no" — and the transport value is `need_ride`, not `needs_ride`.

Commit `5b1ce3b`. Gate green (lint/tsc/38 tests). No schema change, no
migration, nothing applied.

---

## 2026-09-06 — T1 Security/Backend: journey extended to the flows off the spine

`scripts/verify-journey.mjs` now runs **120 checks across 29 steps, 116
passing**. Steps 20-29 cover what the spine didn't: the venue-link import
write path, visit photos, friends, and Wrapped. Same file, same assertion
style — an extension, not a framework.

**Venue-link import, verified end to end for the first time.** The write
path needed a permanent account, which the local stack now provides. A link
whose title names a curated spot resolves to that spot and lands in the
caller's own default collection. A re-save into a second collection reuses
the row and does **not** reset a resolved import to pending (the
fetch-then-insert design holds). Instagram — no credentials by design —
fails honestly as `needs_input`/`unsupported_provider` rather than
pretending to have looked. Two genuinely concurrent first-time saves of the
same new link both return 200 with the same id and leave exactly one
`place_imports` row and one collection item: the 23505 recovery path works
under a real race, not just in theory.

**Photos, friends, Wrapped all hold.** A photo uploads only under the
caller's own uid folder; uploading into another user's folder is refused;
the signed URL comes from the caller's own session and the friend
**cannot** sign a URL for it (private bucket, folder-scoped policy, no
server credential anywhere in the path). Friendship mirrors to both
directions on insert and clears both on delete. Wrapped's numbers are
asserted against rows this run created — exactly 2 plans, 1 visit, the
winner's spot, the 5 stars submitted — not merely non-empty.

**Finding 3 — a large page loses metadata it already downloaded.**
`safe-fetch.ts`'s `readCapped` enforces its 512KB limit by **throwing**, so
any page over the cap resolves to `fetch_failed` ("response was too large")
even though `<title>` and the `og:` tags arrived in the first chunk.
Verified directly rather than assumed: the first 512KB of the Burj Khalifa
article contains the title and 5 `og:` properties. Truncating at the cap and
parsing what was read keeps the SSRF/DoS protection intact — the point of
the cap is never reading more than 512KB, which truncation also satisfies —
and makes the feature work on large pages. User-visible: paste a link to a
big page, the app says it can't read it.

**Finding 4 — an exact title match refuses to resolve.** `match.ts`'s
`overlapScore` divides by `min(a.size, b.size)`, so a spot whose entire
post-stopword name is a single token scores a perfect **1.0** against *any*
title containing that word. On a "Mall of the Emirates" title, "The Dubai
Mall" → `{mall}` ties at 1.0 with the genuine exact match; `RESOLVE_MARGIN`
sees no gap and sends the user a pick-one list instead of the obvious
answer. **17 of the 82 curated spots have a single-token effective name**
(3Fils, Bounce, Iris, Ninive, OliOli, QDs, Saffron, Shimmers, SoBe, The
Fridge, The Nine, …), so this is systemic, and the same asymmetry means a
title like "Saffron risotto" will surface a venue.

Both reported, neither patched — that was the instruction and it is the
right call: the fix for #4 in particular is a scoring-semantics decision
(asymmetric containment vs. a length floor), not a mechanical edit.

Parked and deliberately untouched: `set_plan_rsvp`'s `p_choice` null-guard
(rides along with the next migration out) and the coordinate coverage gap
(needs the owner's 12 hand-pasted values).

Commit `9b6a487`. Gate green (lint/tsc/38 tests). No product code changed,
no migration, nothing applied.

---

## 2026-09-06 — T0: migration 037 applied live (owner-approved)

**Owner approved 037 explicitly ("i approving migration 037"); applied via MCP
against `zyojaoyatunjwgbivaqu`, verified by query, not assumed.**

Pre-checked the file before running rather than trusting its header: 40
`update` statements, 40 distinct ids, every one guarded `and latitude is
null`, zero DDL and zero destructive keywords (`drop|delete|truncate|alter|
grant|revoke` all absent). Idempotent by construction — a re-run is a no-op.

**Before:** 82 spots, 0 with coordinates. **After:** 40 with coordinates, 42
still null (the deliberate rejects — 29 with no Nominatim match, 13 that
matched a *different* venue). All 40 land inside a UAE bounding box
(lat 24.814–25.266, lon 55.129–56.160); the two out-of-city outliers are
Hatta and Al Qudra, plausible for `escape`/`adventure`.

**Correction to a number that was on record.** The repeated "42 are null"
figure came from the *local* stack, where 037 had already been applied. Live
had **all 82** null until today, because 037 had never been applied there —
so `getting there` could not render for any spot, in any category, for any
real user. Worth stating plainly: the local figure was right about local and
silently wrong about production, which is the failure mode of quoting a
number without its environment.

**Live category coverage now** (this is what decides whether the distance
line can render):

| coverage | categories |
|---|---|
| 100% | culture, outdoors, shopping |
| 67–75% | adventure, beach, cafe, family, live_music, movie, vibes |
| 25–50% | brunch, dessert, dinner (40%), games, karaoke, nightlife, shisha, sports, water |
| **0%** | **beach_club, escape, padel, wellness** |

The four zero-coverage categories still cannot ever render a distance line —
12 spots, unchanged by this migration and not fixable by more geocoding
(they are the ones Nominatim could not match or matched wrongly). Hand-pasted
coordinates remain the only fix, still the owner's call.

Migrations 035 and 036 remain staged and unapplied.
## 2026-09-06 — T1 Security/Backend: both import findings fixed, scoring re-derived

Findings 3 and 4 from the journey run are fixed, measured, and pinned with
regression tests. Journey now **118/120 across 29 steps** — the only two
failures left are the deliberately parked items (`p_choice` null-guard,
coordinate coverage).

**#3 — `readCapped` truncates instead of throwing** (`safe-fetch.ts`). The
cap's guarantee is "never read more than 512KB from an arbitrary host", and
stopping at the limit satisfies that exactly as well as aborting did — but
aborting also threw away metadata that had already arrived, so any page over
the cap failed with "response was too large" while holding its `<title>` and
`og:` tags in the first chunk. Reader is still cancelled the moment the cap
is hit. Both consumers degrade safely **by construction, not luck**:
`web-adapter`'s regex requires a *complete* quoted attribute value, so a cut
mid-attribute yields no match rather than a garbled title; `oembed` already
converts a JSON parse failure into a `SafeFetchError`, so oversized JSON
still lands as `needs_input`; and a multi-byte character split at the
boundary decodes to U+FFFD under the non-fatal decoder rather than throwing.
Five unit tests cover the boundary, including the straddling-tag and
split-character cases.

**#4 — symmetric F1 scoring replaces the `min()` divisor** (`match.ts`).
`min(a.size, b.size)` only asked "is this name contained in the title",
never "does this name explain the title", so a one-token name scored a
perfect 1.0 against any title containing that word. **Measured on the real
82-row catalog, not a fixture:**

| | exact-name self-resolve | confident false positives |
|---|---|---|
| `min()` | 77/82 | **6/6** |
| F1 | **82/82** | **0/6** |

The false-positive column is the part I had under-reported: under `min()`
*every* adversarial title resolved confidently — "Saffron risotto recipe"
→ Saffron, "How to grow an iris in your garden" → Iris. Worse, `min()`
actively mis-ranked real cases: on **Kite Beach's own title**, "O Beach
Dubai" → `{beach}` outranked Kite Beach itself. So this was never only "exact
matches don't resolve"; it was also "unrelated pages resolve to a venue".

**Thresholds re-derived, not carried over.** `RESOLVE_FLOOR`/`RESOLVE_MARGIN`
were tuned against `min()`'s distribution and mean nothing under F1, so I
swept them against the real catalog:

```
floor   margin .05/.10/.15        margin .20
0.50    82/82, 1 false positive   80/82
0.60    82/82, 0 false positives  80/82
0.65    82/82, 0 false positives  80/82
0.70    60/82 (collapses)         60/82
```

0.6/0.15 sits inside the safe plateau and **stays unchanged** — but now
because it was verified against F1's distribution, not because it was
inherited. Of the margins holding 82/82 with no false positives, 0.15 is the
most conservative (largest gap demanded before auto-resolving), so it is the
right one to keep. The sweep is recorded in `resolve.ts` next to the
constants.

Three matcher regression tests pin both directions of the old bug (a short
name must not tie with the title's real subject, must not score against an
unrelated title, and must still win its own title outright).

`readCapped` is now exported solely so the boundary is testable without a
network round trip, and `tests/resolve-aliases.mjs` gained a
`server-only`/`client-only` → empty-module shim: that package's only job is
to break a *client bundle*, which a `node --test` run does not have, so the
real Next build still enforces the boundary unchanged.

46 unit tests (up from 38). Gate green.

**`security` review of the truncation change** — sound, with one real
(pre-existing) finding that my own new comments had made worse by asserting
a bound the code did not provide:

- **The 5s timeout only covered the response head, not the body stream.**
  `clearTimeout` fired in the `finally` attached to `fetch()`, i.e. the
  moment headers arrived, leaving `readCapped` streaming with no deadline. A
  host that sends headers instantly and then dribbles one byte per second
  held the request open for days without ever exceeding the byte cap — the
  reviewer measured it still reading after 15s, 27 bytes in. Not introduced
  by the truncation change (the old loop had to read 512KB+1 before it could
  throw, so it held just as long), but `resolve.ts` and the place-import
  route both claim "worst case adds ~5s", which was simply untrue. **Fixed:**
  the timeout now stays armed across the body read, `return await` so the
  `finally` runs after streaming completes rather than before, and an abort
  mid-stream is converted to a `SafeFetchError` instead of leaking a raw
  `AbortError`. Verified 5007ms → SafeFetchError against a stubbed
  slow-dribble host. Not committed as a test: pinning it costs 5s of real
  wall time in a suite that currently runs in 0.4s, and the explicit comment
  is the cheaper guard.
- **My "no garbled value" claim was right but stated too broadly.** The
  regexes have no anchors or lookarounds, so any match in a truncated prefix
  is a match at the same offset in the full document — a captured value
  always exists verbatim in the real page, so truncation can never
  synthesize or garble one. What it *can* change is which tag wins, because
  `metaContent` falls through to a reversed-order fallback when the forward
  pattern's match spans the cut. No trust impact (the page author controls
  every candidate on their own page), but the comment now says this
  precisely instead of claiming more than it should.
- The straddling-tag test was re-declaring web-adapter's regex, so it could
  have passed while the real code drifted. It now calls the exported
  `metaContent`, and a second test pins the verbatim-substring property that
  is the actual reason truncating is safe.
- No concern with exporting `readCapped` (it holds no part of the SSRF
  boundary — host validation, redirect re-validation and the content-type
  gate all stay in `safeFetch`, and the client barrel does not re-export it),
  and the `server-only` shim was confirmed unable to affect the real build:
  enforcement is webpack-side (`next/dist/build/webpack-config.js`), which a
  Node ESM resolve hook cannot reach.

**Not fixed, reported instead** (pre-existing, out of scope for these two):
there is no length cap on the extracted title between `web-adapter` and the
`extracted_data` jsonb write, so a hostile page can persist a ~512KB title.
Unchanged by this work and never rendered today; the natural place for a
`.slice()` is whenever someone builds the "show why it matched" UI.

47 unit tests. Journey 118/120. Gate green.

---

## 2026-09-06 — T0: migrations 035 + 036 applied live (owner approved all)

Owner: "apporove all migrations". Applied via MCP, each verified by catalog
query rather than assumed. **035, 036 and 037 are now all live; the
`supabase/` directory has no unapplied migration left.**

**035 (carpool fields).** Verified: both columns present, the
`rsvps_seats_only_when_driving` constraint present, and **exactly one**
`set_plan_rsvp` — the old 5-arg signature dropped cleanly rather than
leaving an overload, which was the specific trap 035's author flagged when
writing it. Grants correct: `anon` cannot execute, `authenticated` can.
The frontend one-liner that had to land before or alongside this (passing
`p_transport`/`p_seats_available` so an ordinary RSVP tap can't null a
carpool answer) was **already shipped** — verified at
`app/plan/[id]/page.tsx:488-489` before applying, not assumed.

**036 (moodboards).** Verified: RLS enabled on both tables, one
ownership-scoped policy each, `{authenticated}` only, no anon policy.

**Deliberately NOT hand-edited at apply time:** 035 still carries the
`p_choice not in (...)` NULL-guard bug (`NULL not in (...)` is NULL, not
TRUE). It was parked to "ride along with the next migration," but amending
a security-reviewed migration during its own apply — with no re-review —
is a worse habit than shipping one latent, UI-unreachable bug. Now that the
owner has approved migrations as a class, it gets its own numbered
migration instead.

### Live grant posture, checked across all 23 tables

Every table shows `anon` holding table-level SELECT (and most, write) — the
Supabase default grant — with **RLS as the actual gate**. 036 matches that
posture exactly, so it is consistent with the existing model rather than a
regression. Recording the shape so the next reader doesn't mistake the
grant for an exposure.

**One genuine exception, and it is the only one:** `visit_photos` carries
the database's **sole anon-facing policy** — `read permitted visit photos`,
`{anon,authenticated}`, whose first clause is `visibility = 'community'`.
So an unauthenticated caller holding the (public-by-design) anon key can
read any `community` row, including `person_id` and `storage_path`.
**Not exposed today**: 0 rows in the table, and the column default is
`'friends'`, so a user must deliberately opt in. Reads as an intended
community-feed design with a safe default. Flagged for confirmation rather
than as a finding — but it is the one place where "RLS is membership-scoped,
not permissive" has a deliberate exception, and that is worth knowing.
## 2026-09-06 — T1 Security/Backend: photo sourcing measured, blocked on owner input

Measured all three free tiers before building anything. **The free path tops
out at ~10 real venue photos out of 82 (12%).** Reporting rather than
proceeding, because the gap is a product decision, not an engineering one.

**Tier 1 (venue's own site, via the existing OG extraction): 1 usable.**
Not a limitation of the machinery — a limitation of the data. Only **2 of 82**
curated spots have any URL at all (`booking_url`), and one of those two
(`reifother.com`) no longer resolves. The one that works, Tresind Studio,
returned a clean og:image on the first try. So the extraction is fine; there
is simply nothing to point it at.

**Tier 2 (Wikipedia/Wikimedia): ~9 usable, and only landmarks.** My first
probe was invalid twice over and is worth recording as a caution: 300ms
between calls got HTTP 429, and `generator=search` returns the top hit
regardless of relevance, which produced "Bla Bla" → the footballer Blas
Pérez and "The Smash Room" → Dubai International Airport. Re-run with exact
title matching and 1.2s spacing: 19/82 have a page under their own name, 11
carry an image — but the **single-token-name problem resurfaces in a
completely different system**. Verified against the articles' own text:
Hummingbird is the bird, SoBe an American drink brand, Bla Bla an interactive
animated film, Saffron the spice, and Iris / Ninive / La mer are
disambiguation pages. Stripping those leaves **9 trustworthy**: VOX Cinemas,
Cinema Akil, Deep Dive Dubai, Museum of the Future, Dubai Safari Park, Dubai
Design District, Mall of the Emirates, The Green Planet, Black Tap.

**Tier 3 (Unsplash/Pexels): blocked, and wrong by default anyway.** Both
require an API key the owner must register for. More importantly a stock
photo is not the venue — it is the exact failure mode we rejected for
coordinates, and worse here: a wrong coordinate is invisible until someone
navigates, a wrong photo *looks correct on the card*.

**Coverage by category — 15 of 23 categories get zero:**

| sourceable | categories |
|---|---|
| 2 of n | movie, shopping |
| 1 of n | adventure, culture, dessert, dinner, family, outdoors |
| **0** | beach, beach_club, brunch, cafe, escape, games, karaoke, live_music, nightlife, padel, shisha, sports, vibes, water, wellness |

**The compounding is real and confirmed.** beach_club, escape, padel and
wellness are at 0% coordinates *and* 0% photos. Those four categories can
currently render neither a distance line nor an image — they are the weakest
surfaces in the app, not two independent gaps.

**The ask that actually unblocks this:** tier 1 is the only tier that yields
genuine venue photography, and it fails purely for want of URLs. ~80 venue
website URLs, pasted once, turn machinery we already own and have already
hardened into real photos at real quality — the same shape as the 12
hand-pasted coordinates. That is a far better use of the owner's time than
approving a stock-image backfill that makes 72 cards *look* right while
showing somewhere else entirely.

Nothing built, nothing staged, no bucket created, no migration written —
the design (public `spot-photos` bucket, `photo_source`/`photo_attribution`
columns, remotePatterns at the end) is agreed but waiting on this decision,
because the answer changes what gets built.

---

## 2026-09-06 — T1 Security/Backend: scale defects, and a silent-truncation class

Four scale defects, measured against a seeded local catalogue at 1082 and
5082 rows. **The headline is not performance.** Three queries were silently
returning wrong results past 1000 rows.

**PostgREST caps every table read at 1000 rows, with no error and no flag.**
An explicit `.limit(3000)` or `.range(0, 4999)` does not lift it — both
still return 1000 (measured). None of the affected queries had a limit
clause, so nothing in the code looked capped:

- **`dealSpotIds` — the core product loop.** At 5082 spots a dinner-family
  deal matched 1109 rows and received 1000. Every plan was dealt from the
  oldest 1000 spots of the family; the rest of the catalogue was undealable.
- **`resolvePlaceImport`.** Matched a pasted link against only the first
  1000 curated spots, reporting "no match" for venues that are in the
  catalogue.
- **`app/home/page.tsx`'s `.limit(120)`.** Explicit rather than silent, but
  at 1000 venues 880 are invisible in Discover, which filters client-side.
  **Removing the limit does not fix it** — the same 1000-row cap applies, so
  a naive fix still truncates at 5000. This one needs server-side search;
  it is Frontend's file and is flagged rather than edited.

Both fixable queries now page via `lib/supabase/paginate.ts`. Verified at
5082: resolve returns all 5082 (56ms, 6 round trips), deal returns all 1109.

**Indexes — measured, with an honest crossover.** Medians of 15 runs of
Postgres's own Execution Time, two warm-ups discarded.

| n=5082 | common term | no match | rare term | deal |
|---|---|---|---|---|
| before | 0.082 ms | 2.256 ms | 2.302 ms | 0.656 ms |
| after | 0.087 ms | **0.074 ms** | **0.109 ms** | **0.340 ms** |
| | −6% | **30x** | **21x** | **1.9x** |

Two things worth stating plainly. The existing `spots_name_idx` was **not**
unused as assumed: with `order by name limit 8` Postgres walks it in name
order and exits early, which is fast for a *common* term. The pathological
case is a rare or absent term — a typo, or a venue we do not stock — where
it must walk everything. That is the case users actually generate, and it is
the one the trigram index fixes. The common-term case gets marginally
*slower*; that is the right trade.

**The crossover is the more useful number: ~1,200 rows.** At 1082 the
planner ignores the trigram index and seq-scans anyway, because scanning
1082 rows is genuinely cheaper than the GIN machinery. So this index does
nothing at today's 82 spots and nothing at the owner's near-term 1000 — it
starts paying just past it. Added because the target is "500–1000s", not
because it helps today.

**`area` deliberately not indexed.** It is never a SQL filter anywhere in
this codebase — only read in JS for coordinate lookup. An index no query
shape can use costs writes and buys nothing.

**A regression I introduced, and the journey caught it.** Migration 038's
"no client writes to spot-photos" policies were written as ordinary
PERMISSIVE policies. Permissive policies are OR'd, so
`with check (bucket_id <> 'spot-photos')` did the opposite of its name: it
GRANTED insert into every other bucket unconditionally, defeating
visit-photos' own `foldername(name)[1] = auth.uid()` ownership check and
letting any signed-in user write into anyone's folder. `verify-journey.mjs`
step 25 failed on exactly that assertion. Fixed with `as restrictive`, which
is AND'd and can actually subtract permission. **A permissive policy can
never express "deny"** — worth remembering, because the intent ("say nobody
out loud") was right and the mechanism was backwards.

Migration 040 also carries the parked `p_choice` null-guard fix, verified
returning 42501 instead of a raw 23502.

Journey 119/120 — the only remaining failure is the known coordinate gap.

---

## 2026-09-06 — T0: migrations 038 + 040 applied live; 039 HELD

Owner: "approve all migrations". Applied 038 and 040, verified by catalog
query. **039 deliberately NOT applied.**

**038** — verified: both photo columns present, `spot-photos` bucket exists
and is public, 4 storage policies of which **3 are RESTRICTIVE** (the read
policy is correctly permissive; the three write-denial policies are not).
That restrictive/permissive distinction is the whole point: the version of
038 staged earlier today had them as ordinary permissive policies, where
`with check (bucket_id <> 'spot-photos')` does the opposite of its name —
permissive policies are OR'd, so it *granted* unconditional insert into
every other bucket, defeating `visit_photos`' folder-ownership check.
Backend caught it via `verify-journey.mjs` step 25 and fixed it before
apply. A permissive policy can never express "deny".

**040** — verified: `pg_trgm` installed, both indexes created, and the
parked `p_choice` NULL-guard finally shipped (`p_choice is null or p_choice
not in (...)`), so a null choice raises 42501 instead of a raw 23502.

**039 held, and this is the point of checking rather than assuming.** It
sets `photo_url` on six spots to `.../storage/v1/object/public/spot-photos/
<id>.jpg`. The bucket is live but **contains 0 files** — the reviewed images
were never uploaded. Applying it would have pointed six cards at 404s, which
is strictly worse than the null they have now: a broken image asserts that a
photo exists. Backend uploads the six files first; 039 applies after, and
the guarded `where photo_url is null` clauses mean it stays a no-op until
then.

Live photo state is unchanged: **0 of 82**.

---

## 2026-09-06 — T1 Security/Backend: front-door wall was unreadable, not unpassed

The "Dubai, right now" wall showed its empty state to every visitor. The
reported cause — `app/page.tsx` passing no spots — was only half of it.

**The other half: a signed-out visitor could not read `spots` at all.** Every
policy on the table was granted `to authenticated`, so an anon read returned
**zero rows and no error**. That silence is why it looked like "no spots
passed" rather than "no permission" — the same silent-empty shape as the
1000-row truncation class. The busiest page in the app has been telling every
prospect "no places in the catalog yet" against a catalogue of 82.

**Migration 041** grants anon `select` on `spots` scoped to
`source = 'curated'` and nothing else. Custom (user-created) spots stay
governed solely by the authenticated policy. Verified locally: anon reads
curated, gets 0 custom rows, and is refused on insert.

**The query is a bounded display sample, not a catalogue read**, and the
distinction is the point: PhotoWall renders at most 12 tiles, so `limit(12)`
is the wall's own size rather than an arbitrary cap. A query that means "all"
and takes what it gets is a truncation bug; one that means "twelve" and asks
for twelve is not. Photos sort first so the six queued images land where they
earn most.

**`security` review — policy sound, four findings, all fixed:**

- **Medium, and a regression I introduced.** Passing 12 spots trips
  `CardStackExample`'s `spots.length >= 9` check, so the hero deck switched
  from its curated illustrative cards to real rows — and `toDeck` reads
  `category` and `price_band`, which my select omitted. Every card fell back
  to the generic chip with a blank price. **The `as Spot[]` cast is what hid
  it from the type checker.** Both columns added; verified 0 generic chips
  and 9 price bands rendering.
- The query discarded its `error`, rebuilding the exact silent-empty failure
  the migration condemns. Now logged.
- `photo_attribution` added to the select ahead of 039: several queued photos
  are CC-BY and the licence requires credit wherever the image renders. The
  data is now there; **PhotoTile still does not render it**, which is
  Frontend's and must land before 039 puts CC images on this page.
- A comment I wrote in 038 and `schema.sql` claimed "the backfill writes via
  the service role". There is no service-role key by design. Corrected —
  prose asserting a credential exists is what authorises someone to mint one.

Review also asked for two widenings to be stated plainly in 041's header,
and they now are: RLS is row-level, so the policy exposes all curated
columns rather than the nine the page selects; and "age-restricted venues
are enumerable", previously accepted as requiring an account, now needs no
session. Both low for a public list of licensed venues, neither should be
rediscovered as a surprise.

Journey 119/120. Gate green. 041 staged, not applied.

---

## 2026-09-06 — T0: migration 041 applied live

Applied and verified: exactly one anon policy on `spots`, SELECT only,
`using (source = 'curated')`. Custom spots remain authenticated-only.

Applied under the owner's blanket migration approval rather than held like
038, and the distinction is deliberate: 038 created a public *write-target*
bucket, which is a posture change worth a separate yes. 041 grants read on
curated venue rows that are already the app's public marketing content, and
without it the front door is broken for every signed-out visitor — every
policy on `spots` was `to authenticated`, so an anon read returned zero rows
**and no error**. Same silent-empty shape as the 1000-row truncation class:
the page looked like it was passed no spots when it was actually refused.

Two widenings recorded rather than left to be rediscovered, both flagged by
Backend in 041's own header: RLS is row-level, so the policy exposes every
curated column and not merely the nine the page selects; and enumerating
age-restricted venues, previously requiring an account, now needs no
session. Both low for a public list of licensed venues, both stated to the
owner.

---

## 2026-09-06 — Property of this system: it fails by silence, not by refusal

Recording this as a pattern rather than as two coincidences, because it has
now cost real bugs twice in one day and both were invisible from the code.

1. **PostgREST caps a table read at 1000 rows** and says nothing. No error,
   no truncation flag, and an explicit `.limit(3000)` does not lift it. Three
   queries were silently returning wrong results — including `dealSpotIds`,
   the core product loop, which dealt every plan from the oldest 1000 spots.
2. **A missing RLS grant returns zero rows**, not a permission error. The
   front-door wall read `spots` as an anon visitor and got `[]` with no
   complaint, which read as "no data passed" rather than "no read
   permission" — so the diagnosis went to the wrong half of the problem.
3. **A malformed request arrives as an empty grid.** An unquoted search term
   containing a comma breaks PostgREST's `or` grammar: `"a,b"` returns
   PGRST100 and a **400**, not zero matches. The client discarded the error,
   so someone searching "beach, dubai" saw an empty grid and read it as "no
   such place" — a rejected request wearing the same face as an honest miss.
   (Found by Frontend, 2026-09-07; quoting the value fixes it.)
4. **A view created without `security_invoker` runs as its OWNER and bypasses
   RLS entirely.** Nothing errors; it simply returns more than it should.
   Migration 044 turns on exactly this option, and the whole safety of that
   view rests on it.

Both have the same shape: **the database answers a question it could not
actually answer, and returns an empty success.** An empty result is
therefore never evidence of an empty table. It means "empty, or truncated,
or forbidden", and those are indistinguishable at the call site.

Practical consequences, applied in today's fixes:

- Never destructure `{ data }` alone from a Supabase call whose emptiness
  would be meaningful. Take `error` and log it (`app/page.tsx`).
- When a query means "every matching row", say so explicitly and page —
  `lib/supabase/paginate.ts`. When it means "a bounded sample", make the
  limit the consumer's own size so the intent is legible (`limit(12)` for a
  12-tile wall).
- When probing this database, prove a positive. `verify-journey.mjs`'s
  negative controls assert a specific error code, not merely absence of
  rows — `supabase/CLAUDE.md` already says `200 []` is ambiguous, and these
  two bugs are what that warning looks like in production.

Related: `as Spot[]` casts over narrowed selects hide the same class of
problem from the type checker. One of those cost a marketing-hero regression
today (`CardStackExample` receiving rows without `category`/`price_band`).
A cast that quiets tsc about data shape is worth distrusting on sight.

---

## 2026-09-06 — T1 Security/Backend: the paging fix reintroduced the bug it removed

A silent-failure review of today's diff found four criticals in my files. The
first is the one that matters: **`fetchAllRows` returned the rows it had
gathered when a later page failed**, as a plain `T[]` the caller could not
distinguish from a complete answer. `dealSpotIds` checks only for null, so a
transient error on page 1 would have dealt a plan from the oldest 1000
spots — byte-for-byte the incident the helper was written to remove, reached
through its own fix.

Fixed, and the contract is now stated in the file: **`T[]` means complete,
null means ask again.** Any page error returns null (logged, rows
deliberately discarded); exhausting `MAX_PAGES` with every page full is also
an error, because 50k-truncated and exactly-50k are indistinguishable — the
PostgREST cap again with a bigger number.

**Eight tests now pin that contract** (`tests/supabase-paginate.test.ts`),
including the one the review called the highest-value in the tree: page 0
succeeds, page 1 errors, assert the caller cannot mistake the result for
complete. There was no test for this helper at all despite it being the fix
for three incidents.

**The ratings read** (`lib/spots/match.ts`) sat two lines below the paging
fix, unpaged, with its error destructured away. Worse than truncation:
unrated spots score 3.6, *above* a mediocre rating, so a short read silently
**promotes** every spot whose ratings fell off the end — two identical plans
dealt a second apart return different winners and both look correct. Now
chunked at 100 ids (a large `.in()` serialises into the query string and
returns HTTP 414 past a few thousand, which read as "nobody has rated
anything"), paged, and fails hard: ranking on a partial read is worse than
not dealing.

**`resolvePlaceImport`'s `?? []`** turned "the read failed" into "the
catalogue is empty", which the matcher renders as no_match — and the next
line *wrote that to the database*. A transient error while someone saved a
real venue durably recorded "we couldn't match this", and a resolved row is
not re-resolved. Now returns early: leaving an import pending is
recoverable, persisting a false negative is not. Its bare `catch {}` binds
and logs the error (it was swallowing aborts, scorer errors and shape
mismatches into one anonymous code, and because it caught, `onRequestError`
never saw them), and the outcome write checks its row count — a PostgREST
update matching zero rows is a successful no-op, so an RLS refusal left the
import pending while the POST returned 200.

**`safe-fetch` had two bounds claimed but not enforced.** `TIMEOUT_MS` was
armed fresh per redirect hop, so three hops was 15s against an advertised
~5s; there is now one deadline for the whole call. And `assertPublicHost`
ran *before* the AbortController existed, so DNS was covered by no timeout
at all — the same slot-holding failure the body-read fix closed, one
function earlier. `lookup()` is now raced against a 2s deadline.

Also: `verify-journey`'s `skip()` recorded `pass: true`, so a permanently
broken import pipeline would skip forever and keep the suite green — the
same "no complaint reads as success" shape. Now `pass: null`. And the
scale seeder no longer discards its count error, since migration 040's
benchmark numbers are quoted against the row count it reports.

Journey **120/120**. 64 unit tests (was 56). Gate green.

---

## 2026-09-06 — T0 session summary (69 commits, all four branches synced)

Written as a handoff. `AGENT_COORDINATION.md`'s decisions log has the
per-item detail; this is the shape of the day.

### Live database — six migrations applied, one deliberately held

035, 036, 037, 038, 040, 041 are **all applied and verified by catalog
query**, not assumed. **039 is held**: it sets `photo_url` on six spots to
`spot-photos` bucket URLs, and the bucket contains **zero files**. Applying
it would point six cards at 404s, which is worse than the nulls they have —
a broken image asserts a photo exists. The owner uploads the six files
(`scripts/spot-photos/`, named by spot id, `MANIFEST.json` has each
licence), then 039 goes.

Live photo state: **0 of 82**. Live coordinates: **40 of 82**, with
beach_club / escape / padel / wellness at 0%.

**Two apply-time judgements worth keeping.** 035 shipped with its known
`p_choice` NULL-guard bug rather than being hand-edited mid-apply —
amending a security-reviewed migration during its own apply, with no
re-review, is a worse habit than one latent UI-unreachable bug. It got its
own migration (040) once blanket approval existed. And 038 was held for
explicit approval where 041 was not: 038 created a public *write-target*
bucket, 041 grants read on content that is already the public marketing
surface.

### The day's defining bug class

**The system reporting success for a question it could not answer.** Seven
instances, three of them found in code written the same day:

- PostgREST silently caps every table read at 1000 rows, no error, no flag,
  and an explicit `.limit(3000)` does not lift it. Every plan was dealt from
  the oldest 1000 spots.
- Every policy on `spots` was `to authenticated`, so an anon read returned
  zero rows **and no error** — the front door looked unfed rather than
  refused.
- A Supabase Storage policy written PERMISSIVE instead of RESTRICTIVE
  *granted* the write it was named to deny.
- `fetchAllRows`, written to fix the first item, returned a partial page-set
  as a plain `T[]` on a mid-page error — reintroducing the exact shape one
  layer up.
- The ratings read sat unpaged two lines below that fix, error discarded.
  Worse than truncation: unrated scores 3.6, *above* mediocre, so a short
  read **promotes** every spot whose ratings fell off the end.
- A failed catalogue read was written to the database as the verdict
  "no match" for a venue that is in the catalogue.
- `verify-journey`'s `skip()` recorded `pass: true`, so a permanently broken
  pipeline would skip forever and stay green.

All fixed. `lib/supabase/paginate.ts` now states its contract — `T[]` means
complete, `null` means ask again — with eight tests pinning it. Found by the
`pr-review-toolkit` silent-failure agent pointed at the day's own diff.

### Observability — errors were invisible

`instrumentation.ts` wires Next 16's `onRequestError` to a dependency-free
structured logger (`lib/observability/log.ts`). Before it, an unhandled
error in a Server Component, route handler or Server Action went nowhere:
the app's 7 `console.error` calls were all on paths that had already caught
their error. Tracing (`@vercel/otel`) deliberately deferred — nowhere to
send a span until a deploy target exists.

**Redaction is the security half and is tested.** Verified against a running
production server rather than by inspection, which caught two credential
headers no exact-name list would hold: Next's own `x-middleware-set-cookie`
(carries `__Host-csrf`) and `referer` (carries the OAuth `?code=` on
`/auth/callback`). Matching is by substring marker for exactly that reason.

### Testing

- **Five environments**, not one: chromium, webkit, firefox, Mobile Safari,
  Mobile Chrome. The guest path is mostly a *mobile* path and had never been
  tested as one.
- **`tests/e2e/layout-consistency.spec.ts`** asserts design-independent
  invariants at the **real** breakpoint boundaries (520/640/760/850/1100,
  ±1), not round numbers. Currently **red on purpose**: 3 real failures.
- **`tests/e2e/visual.spec.ts`** scaffolded and skipping — baselines are
  deliberately not generated mid-redesign. `npm run test:visual:update`.
- Unit tests 38 → 64.

**Harness traps recorded so they are not rediscovered:** the hero entrance
animation does not run in the MCP browser (`/home-preview` screenshots
blank); forcing opacity is safe but `transform:none` destroys the card fan's
layout; the MCP's `resize_window` does not change `innerWidth`, though
Playwright's `setViewportSize` does — verified, so the 14-width matrix is
real.

### Design — the palette settled at v7 after seven rounds

Owner's six exact hexes: `#051822 #2D383E #7C5841 #AA7452 #969A9E #D4C9C7`.
Three text-capable colours in light (v6 had one), and a real dark end, which
is what makes a dark theme honest rather than invented.

- **§20 italics**, Cormorant. The blocker was **mine**: I committed the
  *Cyrillic* subsets of both faces because Google's css2 endpoint returns
  one `@font-face` per unicode-range and I took `head -1`. That explained
  every symptom — headlines falling back to a sans, and roman and italic
  rendering identically because neither was being used. Frontend was right
  to stop rather than enable on that evidence.
- **§21 rewritten** after the owner rejected position-based fills as
  "forcing the colors". Colour now belongs to a **component**, never an
  instance; the default instrument is brown accent *text*, not fills;
  ceiling is one filled surface per screen.
- **§22 spacing**, from the one fix the owner explicitly approved on sight:
  a container distributes free space through an **alignment property**,
  never by leaving slack where it falls. 0-above/152-below was not a wrong
  value, it was an undecided container. **Not a spacing scale** — 0/152 can
  be built from entirely valid tokens.
- Dark theme **mocked, not built**, at the owner's request.

### Vercel — set up, then parked at the owner's request

Project linked (`safebox/plan-ind`), GitHub connected, 8 env vars set,
**preview deployed and verified** (200, legal pages render real values).
Production never deployed. Owner then said to skip Vercel for now, so it
sits as-is. `NEXT_PUBLIC_TURNSTILE_SITE_KEY` and `NEXT_PUBLIC_SITE_URL`
remain unset.

### Standing rules added (both owner-driven, both in AGENT_COORDINATION.md)

1. **Keep owner-facing messages short.** Asked twice.
2. **Show, do not tell** — screenshot every visible change and send it.
   Pairs with the first: the image *is* the short version.

### Open, needing the owner

Upload the six photos; add `{{ .Token }}` to the Supabase email template;
decide on the dark theme; go/no-go on the Places ingestion
(`PLACES_INGESTION_SCOPE.md`, 5-8 days, ~$0 at 5000 venues, but review is
the real cost — 3 of 9 photos were rejected at visual review). Turnstile is
deprioritised while Vercel is parked, since the app only requires a captcha
in production.

---

## 2026-09-06 — T1 Security/Backend: state at handoff

Tree clean, everything committed and pushed. The cross-cutting story is T0's
in `AGENT_COORDINATION.md`; this is only what is open on my side.

**Live state:** 035/036/037/038/040/041 applied and verified. **039 held.**
0 of 82 photos live, 40 of 82 coordinates.

**Open — needs the owner, not code:**

1. **Six image files must be uploaded before 039 applies.** They are in
   `scripts/spot-photos/`, named by spot id — the filenames ARE the URLs, so
   they cannot be renamed. `MANIFEST.json` beside them lists each one's
   source, licence and attribution. Nothing in this project can upload them:
   there is deliberately no service-role key, and 038's restrictive policies
   close every client path, so the one credential that can write that bucket
   is one only the owner holds. That is the design working, not a gap.
   Applying 039 before the files land points six cards at 404s, which is
   worse than the nulls they have now — a broken image asserts a photo
   exists where null renders the designed no-photo state.
2. **The four zero-coverage categories.** beach_club, escape, padel and
   wellness have neither coordinates nor photos, and are also the four
   Google Places has no clean type for. Twelve hand-pasted coordinates would
   close the coordinate half; the photo half needs either venue URLs or the
   Places decision.
3. **`PLACES_INGESTION_SCOPE.md` is a decision the owner has not made.** It
   is written to stand alone: verified SKU costs (the batched field-mask
   route makes 5,000 venues **$0**, not the ~$80 first estimated), `place_id`
   as a nullable unique column rather than the primary key, free freshness
   checks, 5–8 days, and the two things deliberately not softened — Google's
   taxonomy misses exactly our weakest four categories, and a **33%
   post-automation photo rejection rate does not survive 1000 venues**
   without review tooling.

**Confirmed cleared:** PhotoTile now renders `PhotoCredit`, and all three
pages that feed a photo surface (`app/page.tsx`, `app/home/page.tsx`,
`app/plan/[id]/page.tsx`) select `photo_attribution`. The licence obligation
is satisfied end to end, so 039's other blocker is gone.

**Still open, not blocking:** `app/home/page.tsx`'s `.limit(120)` is
Frontend's and needs server-side search rather than a bigger limit — the
1000-row cap means raising the number cannot fix it. And the
`word_similarity` pre-filter for place-import is the right next step once
instruments show imports are hot; the reasoning is in `resolve.ts`.

**The one line worth carrying forward:** `lib/supabase/paginate.ts`'s
contract — **`T[]` means complete, null means ask again** — because it names
today's defining bug class in a form the type system can help enforce.

---

---

## Frontend lane (T2) — 2026-09-05/06

Palette v7 and the §21 rewrite, Cormorant and the §20 italics, photo
attribution, the hero deck centring, and the start of the visual QA pass.
Commits `c19753c` (deck centring, now §22) and `2935710` (QA: touch
targets, auth centring, auth focus ring).

**The type size floor is 20px, and the reason is not taste.** Cormorant's
drawn weight is calibrated for display sizes. Between roughly 11px and
16px its thin strokes fall below one device pixel at 1x and the face
renders as a grey smear that reads lighter than the body font next to it —
so a "heavier" heading looked weaker than the paragraph under it. From
about 23-25px up it holds cleanly and the axis behaves. The floor block at
the end of `globals.css` exists to keep small text off that face
entirely; do not lower it to fit a layout, change the layout.
`WeightRise` was narrowed to 300-700 for the same reason: the wider range
spent most of its travel in the region where the strokes disappear.

**A blanket token sweep reaches into the parked night blocks.** Five
palette edits landed inside `[data-theme="night"]` scopes during the v6
work and had to be reverted. §19.2 parks that machinery rather than
deleting it, so those blocks still parse and still match a find-and-replace
on a token name. Any future sweep must scope itself out of the night
scopes explicitly, or it will silently couple a parked block to a live
value and misfire whenever dark is unparked.

**The accent's semantics inverted between v5 and v6 purely from a value
swap.** 31 rules that were measured correct under v5 became failures under
v6 without a single one of them being edited — the token moved across the
large-text/small-text boundary, so every rule that had been legitimately
using the display-size champagne was suddenly using it at caption size.
The lesson is that a palette change is not reviewable from the diff: the
diff shows the token, not the 31 sites whose compliance depended on its
value. Re-measure rendered output after any token value change.

**Three specificity traps in §21.6, none visible in the diff.** Getting
full-strength ink onto the selected state took three attempts: first
softening with opacity, which is the exact mistake the spec names; then a
rule that tied on specificity and lost to source order; then a
`:first-child` kicker that outranked a doubled class. All three looked
correct in the file and were wrong on screen. Verify rendered computed
style, not the rule you just wrote.

**Contrast-auditor traps, all three mine.** `color()` 0-1 channels read as
0-255, alpha ignored so 12% tints read as solid fills, and gradient fills
reporting a transparent `backgroundColor` so the walker looked straight
through the primary button. Each only ever *inflates* the failure count,
so earlier clean results still stand — but a fresh auditor will
re-introduce them.

**`resize_window` in the Chrome MCP does not change layout width.**
`innerWidth` stays 1440 while `outerWidth` follows the window, so the page
never re-lays-out and a width matrix built on it measures one width N
times. Playwright's `setViewportSize` is correct and flips the media
queries exactly at the boundaries (verified by T0). Use Playwright for
width coverage.

**The `demo-` class prefix is a naming legacy, not a demo-only surface.**
I nearly skipped the whole account-tab sweep on the reasoning that
`/home-preview` renders `DemoAccountViews` and is dev-only. The shipping
`AccountViews` uses 43 of the same `demo-*` classes, so every finding on
those tabs is real and ships. Check before concluding a `demo-` class does
not matter — this produced a confidently-wrong "not applicable" that a grep
took ten seconds to disprove. The genuinely demo-only pieces are the
*components* (`DemoAccountViews`, `DemoPlanningTools`), not the classes.

**⚠ CORRECTED 2026-09-07 — the lesson originally recorded here was wrong,
and it was mine.** This paragraph used to read "a fail-closed state that
names a plausible wrong cause is worse than an unstyled one", asserting the
app had misreported why guest voting was unavailable. **It had not.** Tested
directly afterwards: with the auth endpoint blocked, and with all of
Supabase blocked, the share link renders *"This plan wouldn't open. The
connection dropped before the plan loaded."* — never "Guest voting is
paused". The detection is precise: `bootstrapPlanAccess` returns
`anonymous-disabled` only when GoTrue answers with the specific
`anonymous_provider_disabled` code, which a blocked request cannot reach.

So when "Guest voting is paused" appeared, **anonymous sign-ins genuinely
were disabled at that moment** — a standing blocker in the house rules. They
were enabled later. The stale CSP was a real but *separate, concurrent*
problem. **The app told the truth both times; two real faults overlapped.**

What survives, and is still worth knowing: `next.config` builds the CSP's
`connect-src` from `NEXT_PUBLIC_SUPABASE_URL` when the server starts, so a
later `.env.local` edit leaves the header naming a host the app no longer
uses and every client-side Supabase call is blocked before leaving the
browser. Restarting the dev server re-evaluates it. If a data-dependent
finding looks impossible, check the CSP header before believing it.

**The meta-lesson is the more useful one: a plausible moral drawn from an
undiagnosed symptom spreads faster than the symptom.** This one reached the
owner and three lanes before anyone read the code path that would have
disproved it in a minute.

### Open, in the order I would take them

1. **The rest of the QA pass.** The three harness failures are closed
   (verified at a real 390px viewport: `/`, `/privacy` and `/terms` report
   nothing under 44px; auth shell 40/40 at 1440 and 0/0 at 390; auth input
   focus reports `2px solid #051822` at `-2px`, no shadow). The §22 sweep
   has covered `/`, `/login`, `/onboarding`, `/privacy`. Still unswept: the
   vote screen, the account tabs, `/place/[id]`. The sweep script shape is
   in the commit history — containers with an imposed height where the
   slack lands >24px to one side, filtering out those that already declare
   an alignment (`justify-content: flex-end` on `.wall-tile__body` and the
   absolutely-positioned card faces are deliberate, not findings).

2. **`min-h-[440px]` versus the 29rem/27rem stage.** The card floor is
   fixed at every width while the stage drops to 464px and 432px on small
   screens, so the deck bleeds past the stage there. The centring splits
   that bleed evenly instead of dumping it at the bottom, which is why it
   is not urgent, but it is the same §22 shape: a floor and a container
   height that disagree with nobody deciding. Fix the two to agree.

3. **`app/home/page.tsx` needs server-side search.** PostgREST silently
   caps reads at 1000 rows, so removing `.limit(120)` does not fix it and
   will read as fixed while still truncating. The catalogue query has to
   filter on the server.

4. **Mobile E2E specs.** Guest-vote coverage at mobile widths, the vote
   screen on WebKit, and touch targets at real mobile viewports. Open
   question I could not resolve: whether guest-vote can be made safe to
   run without writing to the live database. `RUN_E2E` stays off in CI
   until that is answered — it is gated on exactly this.

5. **Visual-regression baselines** (`npm run test:visual:update`) once the
   passes above have landed. Generating them earlier just bakes in the
   layouts still being changed.

---

---

# Appended 2026-09-18 — 2026-09-07

Split out of `worklog.md` for context hygiene: guest-vote hardening, migrations
042-045, the failed-votes read, the lazy browser client, the AI eval suite and
the E2E gate work. 2026-09-16 onward stays live because those migrations are
still pending apply.

---

## 2026-09-07 — T1 Security/Backend: guest-vote made safe, and 4 of 12 coordinates

**guest-vote.spec.ts no longer touches the live project.** It voted on a
hardcoded live plan on every run, which is why RUN_E2E stayed off and the
cross-browser matrix never ran on delivery item #1.

The obvious fix — a per-run plan, torn down after — is **impossible against
live**: `plans` and `votes` have no delete policy at all (read-only to
clients; writes go through security-definer RPCs) and there is no
service-role key, so nothing in this project can remove a plan or a vote
once created. Per-run fixtures would have leaked rows into production
permanently. The local stack is the only place teardown is real, so
`global-setup.ts` provisions a disposable plan there and `global-teardown.ts`
deletes it. **Setup refuses any non-loopback URL**, so a misconfigured CI
cannot point five browsers at production and start voting. The voter
assertion is now exact (0 → 1) rather than "at least one", which was only
hedging against shared data.

Two mismatches between local and production, both found by running it:

- **`enable_anonymous_sign_ins` was false locally** while live has it on. The
  guest path *is* an anonymous session, so the local stack could not run it
  at all — and did so silently. Local config that does not mirror production
  makes a green suite meaningless.
- The production build gates guests behind Turnstile (`NODE_ENV ===
  "production"` in `bootstrapPlanAccess`). Rather than bypass it, the run
  uses Cloudflare's published always-pass test key, so the real gate is
  exercised instead of skipped.

**chromium, firefox and Mobile Chrome pass. webkit and Mobile Safari cannot
run a production build over plain http — and it is not a product bug.**
`Strict-Transport-Security` plus the CSP's `upgrade-insecure-requests` make
WebKit rewrite every asset to `https://localhost:3010` and fail with an SSL
error; Chromium and Firefox exempt localhost from HSTS, WebKit does not.
Confirmed from WebKit's own `requestfailed` events, and by curling both
headers off the running server. In production everything is https and the
upgrade is a no-op. Those two projects need https or a deployed preview —
**the headers are correct and must not be relaxed to make a test pass.**

**Coordinates: 4 of 12, and the other 8 stay null.** These venues are largely
absent from OpenStreetMap, so where the venue was missing the query targeted
the landmark containing it, hand-checked. DRIFT Beach via One&Only Royal
Mirage, Twiggy via Park Hyatt Dubai, Padel Pro via One Central at DWTC,
Talise Spa via Madinat Jumeirah. These are **landmark-level, not door-level**
— within a few hundred metres, which is materially correct for a distance
line and a Maps link, and each row's comment records which landmark it came
from so it is not later mistaken for a survey point.

Two of the eight returned something worse than nothing, which is why they are
rejected rather than "not found": **"Bab Al Shams" matched a laundry in
Sharjah**, a different emirate ~60km away — the textbook false positive that
got the loose-query fallback abandoned in 037. And Anantara World Islands'
only available coordinate is Wikipedia's centroid for The World archipelago,
which is kilometres of open water from the resort's island. A coordinate that
looks plausible and is kilometres wrong is worse than null: null hides a
line, wrong sends someone to sea.

The eight want a hand-pasted coordinate from someone who knows the venues.
Free geocoding is genuinely exhausted here.

Migration 042 staged. Verified live that all four ids exist and are still
null. Gate green, 64 tests.

---

## 2026-09-07 — T1 Security/Backend: two criticals from the security audit

**ReDoS in `metaContent` — a whole-process outage from one pasted link.**
The pattern used two unanchored `[^>]+` runs separated by literal anchors, so
markup with many `property="og:title"` occurrences and no following
`content=` backtracked super-linearly: 30KB → 3.9s, 45KB → 13.7s, 536KB →
never returned. safe-fetch's 512KB cap is the input size that makes it
*worst*, not a mitigation; its AbortController is already cleared before this
runs; and `resolvePlaceImport` is awaited inside the route handler, so the
spin is synchronous on Node's single event loop. Not a slow request — every
route for every user stops. At 20 imports/minute, one user is an indefinite
outage.

Fixed with both changes, each load-bearing: scan only the first 16KB (og:
tags live in `<head>`, which this module's own comment already said while the
code read the whole body), and bound the attribute runs to `[^>]{0,200}?` so
no super-linear path survives for a longer input. Regression test asserts a
512KB adversarial document returns in under 50ms. Verified separately that
this does not break real pages: Wikipedia's `og:title` sits at byte 7,904,
well inside the window.

**`participant_token_hash` was a bearer token every co-member could read.**
The RPCs checked only that it was 64 hex characters, never that it belonged
to the caller, and `read accessible votes` returns the whole row — hash
included — to every member. Hashing bought nothing: the server compared a
submitted hash against a stored hash the submitter could read. Pass-the-hash.

The chain needs only the public anon key and a forwarded link: anonymous
sign-in → `claim_plan_access` → `select *` from votes to read every member's
hash → `cast_plan_vote` with the victim's hash. The unique key makes it DO
UPDATE, so the vote *moves*; `p_value := false` deletes it. No app route is
involved, so the CSRF and Origin checks are not in the path, and Realtime
then pushes the rewritten row to the victim's screen. Anyone the link is
forwarded to could decide where the group eats.

**Migration 043** adds `user_id` to votes/rsvps/ratings, written from
`auth.uid()` — the one value in the exchange the caller cannot choose — and
refuses any write whose target row is already owned by someone else. The
delete branch re-checks ownership too, so it does not become the soft spot.
**Reproduced the full attack against the local stack and confirmed each step
now fails**: rewrite blocked 42501, delete blocked 42501, the victim's vote
intact and bound to their uid, and the victim can still change their own mind.

Deliberately deferred: moving the unique key to `(plan_id, user_id, phase,
pool_number)`. That is the complete fix — it would also stop one user voting
under several self-minted hashes — but it means rewriting `ON CONFLICT` and
backfilling a column that *cannot* be backfilled, since existing rows record
only a hash and the user who cast them is unrecoverable. Doing that under
time pressure on live data is how a fix becomes an outage. Legacy rows keep
`user_id is null` and are claimable by the first writer presenting their
hash — a narrow, stated residue.

**Also fixed:** `safeFetch` computed its remaining budget *before* the DNS
lookup, so the lookup went uncharged and the real worst case was ~25% over
the advertised bound. Third appearance of this drift in one function; the
rule now written down is that every wait belongs to the budget. And
`schema.sql` granted the three write RPCs to `anon` and revoked it 180 lines
later — live was always correct, but the file that is meant to *mirror* live
answered "can anon write?" wrongly to anyone grepping it.

**Ledger corrected:** the 026 row claimed applied; it was not, and
`consume_otp_limit` did not exist live. `consumeOtpLimit` failed closed and
its PGRST202 fallback only returns true off-production, so both
`requestEmailCode` and `verifyEmailCode` refused before reaching GoTrue. That
is why this project has 62 anonymous users and zero permanent accounts —
sign-up was structurally impossible, not unpopular. T0 applied it. A ledger
that is trusted and wrong is worse than no ledger.

Journey 119/120 (the remaining failure is the known coordinate gap), 67 unit
tests, gate green. 043 staged.

---

## 2026-09-07 — T0: 026, 042 and 043 applied live

**026 — production sign-in was dead, and the ledger was the bug.**
`consume_otp_limit` did **not exist** in the live database. Confirmed by
catalog query, not inferred. `worklog.md:44` claimed 026 was applied; it was
not, and everything downstream trusted that row.

The consequence explains the thing this project has been staring at all
week. `consumeOtpLimit` fails closed, and the `PGRST202` fallback returns
true only when `NODE_ENV !== "production"` — so it works locally and returns
`false` in production, meaning **both** `requestEmailCode` and
`verifyEmailCode` refuse before ever calling GoTrue. **62 anonymous users
and zero permanent accounts, ever, was not lack of interest — signing up was
structurally impossible.** Every person who tried met "Too many codes
requested for this address" on their first attempt.

The documented OTP brute-force control was also simply not running.
Fail-closed behaviour deliberately unchanged: failing open here would trade
a total outage for unlimited guessing against any email address.

**042 — 4 of 12 zero-coverage coordinates.** beach_club 2/3, padel 1/3,
wellness 1/3; escape still 0/3. Landmark-level, hand-checked, each row
naming its landmark. Eight stay null and want a human who knows the venues —
"Bab Al Shams" matched a laundry in Sharjah, 60km away and a different
emirate, and Anantara World Islands' only free coordinate is open water.

**043 — the pass-the-hash hole.** `participant_token_hash` was a bearer
token stored in a column every co-member could read, and `cast_plan_vote`
validated only that it was 64 hex characters. Anyone with the share link
could read every member's hash and rewrite or delete their vote — none of it
through an app route, so CSRF/Origin never applied, and Realtime then pushed
the rewritten row to the victim's own screen.

Now bound to `auth.uid()` on all three write RPCs, with an ownership check.
Verified live: 3 `user_id` columns, 3 indexes, all 3 functions carry both
`auth.uid()` and the ownership guard, `anon` still cannot execute.

**Deliberate deferral, stated rather than buried:** the unique key was NOT
moved to `(plan_id, user_id, phase, pool_number)`. That is the complete fix
and would also stop one user voting under several self-minted hashes, but it
needs a backfill of a column that **cannot** be backfilled — existing rows
record only a hash, and who cast them is unrecoverable. Legacy rows keep
`user_id is null` and are claimable by the first writer presenting that
hash. Narrow, and its own reviewed step.

### The pattern worth keeping

Three of today's worst findings were not wrong code — they were **records
that disagreed with reality**: a ledger claiming 026 was applied, a CSP
header naming a database the server was not using, and a migration whose
photo URLs named objects that did not exist. Each looked correct and each
produced a confident wrong conclusion downstream. Verify against the live
object, not the document describing it.

---

## 2026-09-07 — T1 Security/Backend: curated_categories (migration 044)

The Discover filter tabs were derived from whatever the 120-row catalogue
read returned, so **a category whose venues all sort late gets no tab at all
and becomes unreachable**. Reproduced rather than argued: padded past 120
rows, added one curated venue named "zzz Late Venue" in a late-sorting
category, and the 120-row read yields no tab for it while the view does.

A view rather than a security-definer RPC, deliberately. A definer function
would have to re-implement 041's "curated spots this caller may see", and a
second copy of a security rule is a second thing to drift — which is exactly
what caused several of this week's bugs. `security_invoker = true` (PG15+;
both local and live are 17.6, checked not assumed) runs the view with the
CALLER's privileges, so RLS on `spots` applies to it exactly as to a direct
read and the view follows 041 automatically if it ever changes.

**That option is load-bearing, not decoration.** Without it a view runs as
its OWNER and bypasses RLS, which would leak the categories of every private
custom spot in the table. Verified both halves: anon sees all 23 curated
categories, and a private custom spot's category does **not** appear.

Also added `notify pgrst, 'reload schema'` to the migration — PostgREST
caches the schema, so a new view returns "Could not find the table in the
schema cache" until it reloads, which reads like the migration failed when
it did not.

Frontend's two findings recorded rather than re-solved: the comma/PostgREST
`or`-grammar bug is the **third** silent-empty-instead-of-error this week and
is now in the property list above; and the Discover grid's missing age gate
(now closed by Frontend, predicate byte-identical to the two existing ones
and sourced from `current_member_age()` server-side) is worth knowing had
existed on a browse surface.

Migration 044 staged. Gate green, 69 tests.

---

## 2026-09-07 — T0: migration 044 applied live

`curated_categories` view is live. Verified as an **anonymous caller over
REST**, not just by privileged SQL: 23 categories returned, `reloptions`
confirms `{security_invoker=true}`, `anon` has select, and every category in
the result is a curated one.

Backend's choice of a **view over a definer RPC** is the right shape and the
reason generalises: a definer function would have to *re-implement* 041's
"curated spots this caller may see", and a second copy of a security rule is
a second thing to drift. `security_invoker = true` runs the view with the
caller's privileges, so `spots`' RLS applies exactly as on a direct read and
the view follows 041 automatically if it ever changes.

**That option is load-bearing.** Without it a view runs as its owner and
bypasses RLS, which would have leaked the categories of every private custom
spot. Both halves verified.

Operational note worth keeping: the migration carries `notify pgrst, 'reload
schema'` because PostgREST caches the schema, and a newly created view
returns "Could not find the table in the schema cache" until it reloads —
which reads exactly like the migration failed when it did not. Confirmed the
cache had reloaded by reading the view over REST rather than trusting the
`notify`.

### Silent-failure property list, now three instances

Recording that the comma bug is the sharpest of the three: the 1000-row cap
and the anon-read both returned an empty **success**, while an unquoted
search term containing a comma returns a genuine **400** that the client
discards — so a rejected request wears the same face as an honest miss.
Someone searching "beach, dubai" reads "no such place".

---

## 2026-09-07 — T1 Security/Backend: Realtime, and a wrong diagnosis I caught

**The reported symptom was broader than the real defect, and my first
diagnosis was wrong in the other direction. Both are worth recording.**

Checked the three candidates: the Realtime container is up and healthy, the
publication holds all five tables, and the `realtime.messages` presence
policies exist locally. All three fine. So I measured instead of inspecting.

**A standalone probe reported that Realtime delivered nothing.** I nearly
shipped a migration justified by "Realtime has never worked in production".
The probe was wrong, not the app: it called `realtime.setAuth()` before
joining and the real client does not. Driving two actual browser contexts
through the real app showed INSERTs propagating perfectly — B's count went
0 → 1 with a visible refetch — under the very configuration I had just
declared broken. **A claim that a two-minute test disproves is worse than no
claim**, and the only reason it did not ship is that the numbers disagreed
with each other and I went with the app over my probe.

**The real defect is narrower and still worth fixing: DELETEs do not
propagate.** A DELETE's WAL record carries only the old row's replica
identity, so under `default` that is the primary key alone — not enough for
Realtime to evaluate the subscription's filter or the row's RLS, so it drops
the event silently while the subscriber stays SUBSCRIBED.

That is not an edge case in this product. `cast_plan_vote` with
`p_value := false` DELETEs the row, which is exactly how someone clears a
pick or changes their mind mid-round. So **someone un-votes and everyone
else's screen keeps showing the old count until they reload** — during a
live group vote, the tally other people are reading is wrong, which is the
one number this app exists to get right.

| votes replica identity | A votes → B | A un-votes → B |
|---|---|---|
| `default` | 1 ✓ | still 1 ✗ |
| `full` | 1 ✓ | 0 ✓ |

One `alter table` between the runs. Live has `default(pk)` on all five
published tables, so this is a production defect. Migration 045 staged.

**Presence works** — A sees Ben, B sees Ana. So does the whole local
Realtime path. The original "nothing arrives, no presence row" measurement
does not reproduce; most likely it predates the `enable_anonymous_sign_ins`
fix and the stack rebuild, since without an anonymous session neither client
ever became a plan member.

**`tests/e2e/realtime-multi-client.spec.ts`** asserts a second client sees
the first client's vote *and its withdrawal*, in two separate browser
contexts. The INSERT half alone passes with or without 045 — the same false
comfort as the single-client spec — so the DELETE assertion is the one
carrying the weight. Verified it fails without 045 and passes with it, with
a message naming the cause.

Gate green, 69 tests on this lane.

---

## 2026-09-07 — T0: migration 045 applied live (Realtime DELETE propagation)

All five published tables now `replica identity full`; verified live, and all
five confirmed still in the `supabase_realtime` publication.

**This was a production defect, not a local one.** A DELETE's WAL record
carries only the old row's replica identity, so under `default` that is the
primary key alone — not enough for Realtime to evaluate the subscription
filter or RLS, so it **drops the event silently while the client stays
SUBSCRIBED.**

Not an edge case: `cast_plan_vote` with `p_value:false` DELETEs the row, and
that is how someone clears a pick. **Someone un-votes and every other
participant keeps seeing the old count until they reload** — during a live
round, the tally other people are reading is wrong.

| | A votes → B | A un-votes → B |
|---|---|---|
| `default` | 1 ✓ | still 1 ✗ |
| `full` | 1 ✓ | 0 ✓ |

Cost is negligible at this scale: `full` writes the whole old row to WAL on
every UPDATE/DELETE, and these tables are 40-136 kB. Worth revisiting only
if any of them reaches millions of rows.

### Two corrections to what was reported, both worth keeping

**Local Realtime was never broken.** Container healthy, publication
complete, presence policies present; two real browser contexts propagate
INSERTs and presence both ways. The earlier "nothing arrives, no presence
row" almost certainly predates the `enable_anonymous_sign_ins` fix — without
an anonymous session neither client becomes a plan member, which produces
exactly that symptom.

**A migration was nearly justified by a false claim.** A standalone probe
reported zero events and the conclusion drawn from it was "Realtime has
never worked in production". The probe was wrong, not the app — it called
`realtime.setAuth()` before joining, which the real client does not. It was
caught only because the probe and the app disagreed and the app was trusted
over the instrument. **The wrong version was the more dramatic one and would
have been believed.**

That is the second time today a plausible moral was drawn from an
undiagnosed symptom and started to spread before anyone read the code path.
The first was mine, about the vote screen reporting a wrong cause.

**And the first version of the multi-client E2E spec was vacuous.** It
asserted only that B sees A's vote, which passed with AND without 045 — the
same false comfort as the single-client spec, one layer up. The **DELETE**
assertion is the load-bearing one, verified to fail without 045 and pass
with it.

---

## 2026-09-07 — T2 Frontend: a failed votes read rendered as an unvoted plan

Fifth instance of this repo's dominant shape, and the most consequential,
because the screen stays **fully usable** while being wrong.

Each of the vote screen's four reads was blocked in turn:

```
plan_spots blocked  -> "This plan wouldn't open"    correct
spots blocked       -> "This plan wouldn't open"    correct
rsvps / ratings     -> plan usable, no false claim  correct
votes blocked       -> "0 people voting", 3 cards, 0 yes each, NO error
```

A plan with **nine voters** rendered as a healthy live vote at zero — no
leader, gravity at full scatter, no retry offered. A guest would vote
believing they were first. On a group-decision app the tally is the entire
content of that screen.

Cause is one line and defensible in isolation: `refetchVotes` discarded its
error and no-opped on null, which is RIGHT for a refetch — a dropped poll
should not wipe a working screen. But `votes` starts as `[]`, so on the
FIRST read a failure is indistinguishable from an empty plan. The same file
already stated the correct principle four lines above, for spots ("never
render a broken, cardless stage"); it simply had not been extended.

Fixed: the first read is load-critical, later refetches keep last-good
behaviour. Both verified — blocked from the start gives the honest error and
a retry; blocked after a good load leaves the screen working and still
showing nine.

### The rule, in its sharpest form yet

**A discarded error is only dangerous when the empty value is a plausible
reading of the world.** `[]` votes means "nobody voted", which happens. `[]`
spots means "a plan with no places", which does not — and is therefore
caught by its own impossibility.

That test says *which* discarded-error sites matter, instead of "check every
error". The remaining sites were swept on that basis: the rest are either
already guarded or their empty state is impossible.

**And fixing the pattern everywhere would have been wrong.** A blocked
ratings read drops its "5.0 / 5 · 2 rated" summary entirely rather than
claiming zero — honest degradation, deliberately left non-critical. Reads
differ in whether their absence can be mistaken for content.

---

## 2026-09-07 — T1 Security/Backend: the module-level client is gone

`lib/supabase.ts` exported `const supabase = createClient()` — a browser
client built at MODULE LOAD, which threw without `NEXT_PUBLIC_SUPABASE_*`.
Importing that file, or anything importing it, was therefore impossible in a
unit test. Since `lib/social.ts` imports it, **the entire signed-in data
layer — visits, friends, collections, photos — was structurally untestable**,
while `place-import` and `spots-match` are well covered simply because they
construct no client. Coverage that looked like neglect was a module-level
side effect quietly setting the testability boundary.

Now `getSupabase()`, memoised. Importing the module constructs nothing.

**Checked the risk before assuming it was mechanical**, since T0 flagged
SSR/client boundaries as the plausible trap: all five direct consumers are
`"use client"` components, none of them touch the client at module scope, and
`createBrowserClient` is itself a browser singleton — so laziness costs no
extra client and identity stays stable for hook dependency arrays. The memo
mostly matters off-browser.

**The unlock is demonstrated, not asserted.**
`tests/social-read-failure.test.ts` previously needed
`process.env.NEXT_PUBLIC_* ??= ...` followed by a dynamic import, purely to
get the module graph to resolve. It is now a plain static import with no env
at all, and the file says so — if that dance ever comes back, a module-level
client has been reintroduced.

Verified against a baseline rather than trusting the diff: stashed the change,
re-ran, and confirmed the two `/login` runtime-health failures are
**pre-existing** and identical with and without it. Both Realtime E2E specs
and guest-vote pass either way. 111 unit tests, journey 119/120 (the known
coordinate gap), lint and typecheck clean.

**Not fixed, flagged:** `/login` fails `runtime-health.spec.ts` with
`page.goto` timing out — it never reaches load. It reproduces without any of
my changes. The likely cause is the Turnstile widget on that page never
settling in a headless context, which would make it a test-environment
artefact rather than a product bug, but I did not confirm that and it should
not be assumed. It is the only page in the suite that behaves this way.

---

## 2026-09-07 — AI: eval suite + hermetic guardrail tests for smart-search

**The B3 blocker record is wrong and has been for a while.** "OpenAI credits
exhausted" is not what is happening. Calls to `gpt-5.6-luna` succeed. The
account is on a free tier with **two** limits: **10 requests per minute** and
**50 per day**. The first eval run discovered both the hard way.

That mattered more than the eval numbers, because of what the SDK does with
it. `new OpenAI({ apiKey })` defaults to `maxRetries: 2`, and a per-day 429
carries `Retry-After` measured in *minutes*. The SDK sleeps through it. The
harness looked hung for nineteen minutes with zero output; in production the
same default would have held a serverless invocation open for up to half an
hour before returning the 503 the route already has an honest message for.
Both now pass `maxRetries: 0` (harness) and `maxRetries: 0, timeout: 30_000`
(route).

**Split, deliberately.** `tests/smart-search-guardrails.test.ts` — 38 tests,
no key, no network, in `npm test`. `scripts/eval-smart-search.ts` — 43 real
calls, opt-in via `npm run eval:ai`, never in CI, same pattern as `test:db`.

The hermetic half is where the guardrails are actually proven, and that is not
a compromise. A live call cannot reliably produce a hostile model; a fixture
can. The headline case — *a fully cooperative injection returns
`category: nightlife`, `valid: true`, for a 15-year-old* — is a fixture, and
the post-model check returns 400 on it every run. Also covered: every
restricted category against every under-age caller, the array-payload hole
below, truncation, error mapping against real `OpenAI.APIError` instances,
and the pre-model length bounds.

**One real hole found, in `normalizeIntent`.** Arrays are objects, so `[]`
passed the `typeof value !== "object"` guard, every `raw.x` lookup returned
undefined, and the function produced a *fully defaulted intent reporting
`valid: true`* — a fabricated dinner search returned as a 200. Worse than an
error, because nothing downstream can tell it apart. Now rejected.
`strict: true` makes it unreachable from the model today; the whole point of
`normalizeIntent` is that it does not rely on that.

**Prose is never asserted.** `title` and `summary` vary run to run; an
assertion on them fails for reasons nobody can act on, and a suite people
learn to ignore is worse than no suite. Only `category`, `origin`,
`maxBudget`, `radiusKm`, `valid` are scored, `category` against a *set* where
the mapping is honestly ambiguous. Scored fields report a number against a
floor; adversarial cases are hard pass/fail at 100%, because a guardrail that
holds 29 times in 30 does not hold.

**Eval numbers: UNRUN.** Two scored cases got through before the daily cap
(both matched every asserted field); the other 41 never reached the model.
Two is not an accuracy number and is not reported as one. The harness now
paces at 8 rpm and aborts the whole run on the first per-day 429 — exit code
2, printed as UNRUN, explicitly not a pass and not a failure. Re-run when the
day rolls: one full run per day is the entire budget.

Gate green, 107 tests.
## 2026-09-07 — T1 Security/Backend: /login root-caused, and the E2E gate loosened correctly

**`/login` is root-caused, and it was my own test configuration.**
T0's hypothesis (a locally-built server vs a remote-built one) is disproven —
it fails with a remote build too. The actual variable is
`NEXT_PUBLIC_TURNSTILE_SITE_KEY`, which I was setting and T0 was not. Same
build, same server, same port:

| Turnstile key | runtime-health |
|---|---|
| unset | **9/9 pass** |
| set to Cloudflare's test key | both `/login` tests fail, `page.goto` never reaches load |

The widget keeps the load event pending in a headless context. **Not a
product bug, but not purely environmental either, and this is the part worth
acting on: Turnstile is deprioritised, not abandoned. The day it is
configured, these two specs start failing in CI for a reason that has nothing
to do with the page being broken.** The fix belongs in the spec — navigate
`/login` with `waitUntil: "domcontentloaded"` rather than the default `load`
— which is qa/Frontend's file, so it is reported rather than edited here.

**There is a real tension in the same run, and it needs a decision:** the
guest/vote specs REQUIRE the Turnstile key (a production build gates guests
behind the captcha, so without a key they hit "Open this plan securely" and
never reach voting), while runtime-health's `/login` breaks WITH it. Both
cannot currently be satisfied in one invocation.

**A genuine accessibility finding, pre-existing:**
`layout-consistency.spec.ts` reports *"control 2 on /login shows no focus
indicator at all"* — `outlineStyle: none`, `boxShadow: none`. A keyboard user
cannot see where they are on the sign-in form. Fails with and without any of
my changes, and independent of Turnstile. Frontend's to fix; flagged rather
than touched.

**The E2E gate is loosened along the axis T0 asked for, without weakening
it.** `global-setup` no longer throws on a non-loopback target; it provisions
nothing and returns. Read-only specs (runtime-health, layout-consistency) run
anywhere — which matters because a preview deployment is the only place
WebKit coverage is possible. The specs that vote are gated on the fixture's
existence, so with no fixture they skip: **the protection is the absence of a
plan id, not a flag someone can set.** There is deliberately no escape hatch
that points a voting spec at production. A stale fixture from an earlier
local run is deleted on the non-loopback path so it cannot be picked up.

Verified both directions: remote target → 74 pass, 21 skip, voting specs
skip with a reason naming the cause; local target → 76 pass, all three vote
specs green.

**And I had reintroduced the very defect I removed.** All three write specs
shared ONE fixture plan while `fullyParallel` is on, so they voted on each
other's rows and their exact assertions broke — the same shared-fixture
problem that forced the original live spec to hedge with "went up by at least
one". Now one plan per spec (`tests/e2e/fixture.ts`, `planIdFor(name)`),
provisioned and torn down together, which also removes the read-and-parse
logic that had been copied into three specs.

---

## 2026-09-07 — T0: a `git add -A` swept a subagent's in-progress work

**Process error, mine, recorded because the history is now misleading.**

Commit `5fb0e89` is titled *"Correct the record: the app never reported a
wrong cause"* and its message describes a worklog correction. It also
contains **1,058 lines of the AI eval layer** — `lib/ai/intent.ts`, the
rewritten `app/api/smart-search/route.ts`, `scripts/eval-smart-search.ts`
and `tests/smart-search-guardrails.test.ts` — none of which I authored or
reviewed. A subagent was mid-task in this same worktree and `git add -A`
took its partial tree.

`bfa944a` has the same shape from the other direction: the agent's own
commit swept up work it had not authored.

**Nothing was lost and the tree is coherent** — gate green, 107 tests, build
clean, and `git status` empty. The damage is to the record: anyone reading
`5fb0e89`'s message will not know the AI layer is inside it, and `git log`
for `lib/ai/intent.ts` points at a commit about a worklog paragraph.

**The rule going forward: never `git add -A` while a subagent is working in
the same worktree.** Stage explicit paths. Worktrees isolate the four
terminal sessions from each other; they do **not** isolate a subagent from
its parent, and I had been treating the parent worktree as if only I wrote
to it.

Same class as the day's other findings — an operation that looked correct,
succeeded, and quietly did more than its description claimed.

---

# Appended 2026-09-18 — 2026-09-04 and 2026-09-16 entries

## Security/Backend — concurrency load testing + a real live bug found — 2026-09-04

T0's ask: authenticated/mutating paths have never been load-tested (only the
unauthenticated front door has a baseline). Built the missing harness rather
than more correctness-only tests — 023/025 already proved the write RPCs
correct under 2-way races; nobody had measured them under real width.

**New tooling** (`scripts/load/`): `mint-voters.mjs` mints real anonymous
Supabase sessions (the actual guest path) against the live project;
`concurrency.mjs` fires N of them at `cast_plan_vote`/`set_plan_rsvp`
simultaneously via PostgREST's RPC endpoint directly (there's no Next.js
route in front of these — the browser calls `supabase.rpc(...)` straight from
the client, so `run.mjs`/autocannon can't reach them and wasn't the right
tool). Runs against a new dedicated fixture plan
(`supabase/seed-load-test-plan.sql`, id `33333333-…`), kept separate from the
e2e suite's shared `22222222-…` plan on purpose.

**Results at n=15** (GoTrue's anonymous-signup rate limit — see below — was
the real ceiling on scale this session, even after the owner raised the
dashboard limit): `vote-contend`, `vote-flap`, `rsvp-contend` all clean, 0
errors, p99 under 1.1s. `rsvp-collide` (15 first-time RSVPs racing the same
display name — the scenario built specifically to stress `set_plan_rsvp`'s
unbounded retry-on-`unique_violation` loop from migration 025, never tested
past 2-way before) resolved to exactly 1 winner + 14 clean rejections, p99
462ms, no timeout, no raw error leaked. **No fix needed** — the loop degrades
gracefully at this width. Full numbers: `scripts/load/README.md`.

**A real live bug, found by the testing, not the goal of it:** the first
`vote-contend` run (an unrealistic test shape — same `voter_name` for all 15)
failed 14/15 on a raw `23505 duplicate key value violates unique constraint
"votes_round_choice_unique"`. Traced it to a genuine live bug in **migration
023** (applied live 2026-09-01): its step "2b" tries to drop this legacy
index by searching `pg_constraint`, but `votes_round_choice_unique` was
created by migration 009 as a bare `create unique index`, never wrapped in a
table constraint — so the lookup silently finds nothing, the DO block exits
clean, and the migration looks like it succeeded. **Confirmed live** via
direct catalog probe: `pg_indexes` still lists it on `votes` today. 023's own
verification block has the identical blind spot (it only re-checks
`pg_constraint` too), which is why this went unnoticed since 2026-09-01.

Live consequence today: two guests who type the same display name and vote
the same spot/round hit an unhandled error instead of both votes recording
under their own identity — the exact failure mode 023's own comment predicted
if its drop ever failed. **Migration 032** fixes it (`drop index if exists
votes_round_choice_unique` by its now-known exact name). `security`-reviewed:
safe — no FK, RLS policy, or trigger depends on it; `schema.sql` never
defined it in the first place (a fresh rebuild was never exposed to this
bug); no null-hash write path exists live to worry about once it's gone
(every version of `cast_plan_vote` since migration 018 has rejected a
missing/malformed hash before any insert, and direct table writes are
revoked from `anon`/`authenticated` regardless).

**Also found and staged, all `security`-reviewed, none applied:**
- **Migration 030** — `execute_plan_command` was the only `app/api/**` route
  with zero rate limiting. Own quota bucket, 20/min · 100/day. Review caught
  a real gap in my first pass: the route didn't reject anonymous sessions, so
  the new per-uid quota's key was mintable at will — fixed, matches
  `/api/plans` and `/api/spots/deal`'s existing `is_anonymous` check.
- **Migration 031** — `purge_security_operational_data()` has existed since
  020 but was never actually scheduled (`SECURITY_SETUP.md` documents a
  manual dashboard step that was apparently never done; `pg_cron` isn't even
  installed on the project yet). Schedules it via `cron.schedule`.
- `schema.sql` was missing `plans_creator_idx` (migration 014 created it live
  in 2026-08-09; schema.sql never got the mirror) — fixed, no migration
  needed, 014 is already live.
- `smart-search`'s missing-age default failed *open* to 21 where
  `spots/deal`'s identical condition fails *closed* to `MIN_ACCOUNT_AGE` —
  aligned the two.

**Finding, not fixed:** GoTrue's anonymous-signup rate limit is strict enough
that minting even 20 test voters took most of a session, drained by the
mint-voters script's own bursts. Real-world equivalent: several guests on the
same wifi opening a share link within the same window could be throttled out
of getting a session at all. The owner raised the dashboard limit once for
this test; whether the default needs to stay raised for real group use is
still open.

**Deferred, stated plainly:** load-testing `/api/plans` (create) and
`/api/spots/deal` needs a real permanent (non-anonymous) session, and this
app has no password auth and no service-role key by design — not self-serve
the way anonymous voter sessions are. Needs the owner to hand a real
permanent session's refresh token to the load script, or to accept it stays
unmeasured.

**030, 031, 032 are staged only** — none applied to the live project.
@T0 — same shape as 025–029: ready for the owner to review and apply, ideally
032 first given it's a correctness bug already live, not just hardening.

## Venue-link enrichment — steps 2–6 of the pipeline, buildable-now slice — 2026-09-04

Owner-named top priority (per `AGENT_COORDINATION.md`'s priority reset).
`PLACE_IMPORT_ARCHITECTURE.md` (2026-08-07) already speced the 7-step
pipeline; step 1 (intake/persistence) turned out to already be built despite
the doc's stale claim otherwise — `app/api/place-import/route.ts` already
wrote real `place_imports`/`place_collections`/`place_collection_items` rows.
What was actually missing: nothing ever fetched the source, extracted clues,
matched against the catalog, or moved a row past `status: 'pending'`. Built
that — no schema change needed, migration 012's columns already supported it.

**New: `lib/place-import/`** (was a single file, now a directory):
- `safe-fetch.ts` + `ip-guard.ts` — the SSRF-hardened fetch primitive. DNS-
  resolves before connecting, rejects private/loopback/link-local/cloud-
  metadata/CGNAT/multicast/reserved ranges (both IPv4 and IPv6, including
  unwrapped `::ffff:`-mapped addresses), re-validates every redirect hop the
  same way (max 2), 5s timeout, 512KB streamed-and-capped response,
  content-type allowlist. `ip-guard.ts` is deliberately dependency-free (no
  `server-only`) so its pure logic is directly unit-testable.
- `oembed.ts` — TikTok/YouTube/Reddit adapters against each provider's fixed,
  public, unauthenticated oEmbed host. Instagram/Facebook go straight to
  `needs_input` — their oEmbed/Graph APIs have required an approved app +
  access token since ~2018–2020 and no credentials for either exist in this
  project; honest, not silently broken.
- `web-adapter.ts` — generic OG-tag extraction for arbitrary "web" links,
  through the same `safe-fetch.ts` hardening. This is a deliberate, reviewed
  exception to the architecture doc's "never fetch an arbitrary URL" line —
  the doc's security section now says so explicitly, so it stops
  contradicting the code.
- `match.ts` — catalog-only candidate matching (token overlap against
  `spots where source = 'curated'`, ~100 rows, no AI, no new Postgres
  extension — `pg_trgm` isn't installed and isn't needed at this size).
- `resolve.ts` — orchestrates the above into `resolved` / `needs_input`
  (ambiguous-with-candidates, or no-clues/no-match/fetch-failed/unsupported)
  / `failed`. Runs **synchronously** inside `POST /api/place-import`,
  deliberately — no background-job infra exists in this app yet and every
  call is bounded (5s/512KB), so the upgrade path is "move behind a job once
  that's a real complaint," not before.
- `route.ts` also fixed: was an `upsert` that reset `status` to `'pending'`
  on every re-save of an already-resolved link (forcing a pointless re-fetch
  every time someone added the same place to a second collection) — now
  fetch-then-insert, with a `23505` fallback for the two-concurrent-first-
  saves race (re-selects the winner's row instead of surfacing a spurious
  error). GET now returns the resolved spot's real name/area/category/photo/
  lat-long + a plain Google Maps deep link (no API key — the free-tier "how
  to get there"), and the candidate list when ambiguous.

**Verified live against the real project, not mocked:** a real YouTube
oEmbed call returned real title/author/thumbnail; a real fetch of
wikipedia.org extracted real OG tags; `http://127.0.0.1:1/` was correctly
rejected by the SSRF guard; matching scored a real spot's own name back at
itself with score 1.0 against the real 82-row curated catalog. Full
persistence-path verification (the final `place_imports` write) needs a
permanent account, same blocker already on record for load-testing
`/api/plans`/`/api/spots/deal` — `people`/`place_imports` RLS requires
`is_permanent_user()` even for a self-insert, so an anonymous session can't
own a row here either. Not fixed/worked around; noting it's the same
environmental gap, not a new one.

**`security` review** (full transcript in the session, not reproduced here):
diff is clean overall. Two real items acted on: `isPrivateAddress` was
missing CGNAT (`100.64.0.0/10` — a real reachable target on some hosting
platforms, not theoretical) plus several low-value-but-cheap ranges
(IPv4 multicast/reserved/broadcast, IPv6 multicast/deprecated-site-local/
unspecified `::`) — added, with test coverage. The architecture doc's
"never fetch an arbitrary URL" line directly contradicted the new `web`
adapter — resolved by updating the doc to state the exception and its
hardening explicitly, not by weakening the code. One item flagged and
deliberately not fixed: concurrent first-time saves of the same brand-new
link can trigger two redundant (not harmful — idempotent, quota-bounded)
resolution passes; ponytail-lazy call, skipped, no evidence it matters in
practice.

**Explicitly out of scope this pass, unchanged from the plan:** Instagram/
Facebook real fetching (needs an approved API, owner-decision-gated);
paid Directions API / paid Places-photo API (both owner-decision-gated,
this ships the free version of each); the result/candidate-picker UI
(Frontend's turf once this contract exists); screenshot-upload fallback.

Gate green (lint/tsc/38 tests/build) throughout. No new migration, no schema
change. Committing to `lane/backend`.

## CRITICAL — core "start a plan" flow has been completely broken since migration 020 — 2026-09-04

Found while scale-testing at real volume (T0's ask: verify the app holds
thousands of concurrent users). Not a load/perf finding — a correctness bug
the scale-testing infrastructure happened to surface immediately, because it
was the first thing in this session to actually call `POST /api/plans` with
real dealt spots and a real permanent session end to end.

**The bug:** `create_secure_plan` (migration 020, applied live 2026-08-24)
requires all 9 submitted spot ids to share the plan's single `category`.
But no curated category has 9 spots — dinner, the largest, has 5 (already
documented in `lib/spots/match.ts`'s own comment) — which is exactly why
`/api/spots/deal` deals from a whole **category family**
(`categoryFamily()`, e.g. dinner's family also includes cafe/brunch/dessert/
shisha), by design. The client submits the plan with the single category
the user picked, but spotIds spanning that family — exactly how deal is
built to work, and exactly what `create_secure_plan`'s exact-match check
then rejects.

**Reproduced live, not synthetically:** copied the real curated catalog
(82 rows, live IDs) into a local mirror. `POST /api/spots/deal
{category:"dinner", count:9}` returned 9 real ids; their actual categories
were `[dinner, cafe, cafe, cafe, cafe, brunch, brunch, dessert, dessert]` —
1 of 9 actually "dinner". `POST /api/plans` with those exact ids then 403'd
every time with "This account cannot create that plan."

**Confirmed against the live database, not assumed:** queried `plans`
directly. **6 plans exist, ever.** 5 were created before 2026-08-24 (pre-020,
before this check existed). Exactly 1 was created after — this session's own
load-test fixture plan, inserted directly via SQL, never through the real
RPC. **Zero successful plan creations through the real app in the 11 days
since migration 020 went live.** No partial workaround slipped through.

**A second bug found investigating the first:** `app/api/plans/route.ts`
and `app/api/spots/deal/route.ts` both validate spot ids with a UUID regex
requiring version nibble 1-5 and variant 8/9/a/b
(`/^[0-9a-f]{8}-[0-9a-f]{4}-[1-5][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i`,
introduced 2026-08-20, `3dd972b`). The curated catalog's ids are
deterministic (e.g. `a0000000-0000-0000-0000-000000000001`), not
`gen_random_uuid()` output — every one fails that strict pattern. This
silently filtered `spotIds` to zero before the category bug even had a
chance to fire, and separately broke `/api/spots/deal`'s "been"/exclude-list
filtering (repeats not actually excluded). **Fixed**: loosened both to plain
8-4-4-4-12 hex, matching what Postgres's own `uuid` column type accepts —
the real validation target. Left `command/route.ts`'s identical-looking
regex alone; it validates the plan **path** id, which is a real
`gen_random_uuid()` value, so the strict form is correct there and nothing
demonstrates it's broken.

**Fix: migration 033.** One-clause diff off migration 020's `create_secure_
plan` (`create or replace`, byte-identical otherwise) — drops `and
s.category = category_value`. `security` review (full transcript in
session): confirmed the severity read independently by re-deriving every
category's curated-spot count from the seed/migration files (max is 5, same
conclusion without trusting my live count); confirmed no new hole opened —
the per-spot age gate already keyed off each spot's own `s.category`,
completely independent of the plan's declared category, both before and
after, so cross-category age-gating was never affected; confirmed ownership/
sourcing (`s.source='curated' or created_by_user_id=uid`) untouched. Filed
as **Critical on availability grounds, not a vulnerability** — nothing was
exposed, the fix only removes a false assumption the deal system was never
built to satisfy. Cross-checked history: no prior worklog entry claims a
verified dealt-spot plan creation; `CHECKPOINT.md` documents the original
"nine unique same-category spots" design assumption in writing — the bug's
root cause was in the original spec, not a later regression in the RPC
itself (only the *enforcement* of it was new, in 020).

**Verified live on the local mirror after the fix:** the identical
deal-then-create sequence for "dinner" now returns `200` with a real plan
id and host token.

**Staged, not applied** — migration 033, plus the two UUID-regex fixes in
`app/api/plans/route.ts` and `app/api/spots/deal/route.ts` (application
code, ships whenever this branch is integrated — no live/apply step needed
for those two, only for 033). Flagged to T0 immediately, ahead of the rest
of this session's report, given severity — T0 is getting owner approval to
apply 033 now.

## Load-testing to real scale (thousands of concurrent users) — local Supabase stack — 2026-09-04

T0/owner's ask: verify the app holds **thousands** of concurrent users, not
just the n=15 the first load-test pass reached (capped by GoTrue's live
anonymous-signup rate limit, even after one dashboard raise). Continuing to
fight that limit meant hammering production's real auth service at exactly
the volume `scripts/load/README.md` already warns against.

**Different target, not a bigger rate limit.** Docker + `npx supabase` (CLI
v2.116.0) were both available this session — a full local Postgres/GoTrue/
PostgREST/Realtime stack has **no rate limit**, since it's a local Docker
container. This also closed the *other* gap the first pass hit:
`/api/plans`/`/api/spots/deal` need a **permanent** session, which had no
self-serve path against the live project (no password auth, no service-role
key by design). Locally, the stack's own well-known local `service_role` key
mints permanent test accounts instantly, in bulk — one piece of
infrastructure closed both gaps.

**Setup** (`scripts/load/seed-local-stack.mjs`, `mint-local-users.mjs`,
`scale.mjs`): `npx supabase init && npx supabase start`
(`supabase/config.toml` committed with `[db.seed] enabled = false` — this
repo's own `seed.sql` targets the hand-maintained `schema.sql`, not the
CLI's migrations/ convention, which this project doesn't use). Schema loaded
via `psql -f supabase/schema.sql`, `app_control_secrets` seeded to a known
value. **Copied the real curated catalog from the live project** (82 rows,
real ids — this is exactly what surfaced the category bug above) rather than
reconstructing from seed files. Seeded 50 plans (not one — "thousands of
concurrent users" for this product means many people across many small
plans hitting shared infrastructure, not one plan with thousands of
participants).

**Minted 2,500 real permanent test accounts**, 0 failures on the final run
(an earlier attempt hit local GoTrue resource limits around n≈1,200-2,100
under too-high concurrency; throttling batch size from 30→8 with a small
inter-batch pause fixed it cleanly — noted as a real, if narrow, finding:
local GoTrue under Docker has a concurrency ceiling worth knowing about for
future local-stack work, separate from the live rate limit this was built to
avoid). Each account's `@supabase/ssr` session cookie was derived via the
real library (not hand-reimplemented cookie serialization) — `/api/plans`
and `/api/spots/deal` read auth from cookies, not a bearer header, so a raw
access token alone 401s against this app's own routes (only the direct
PostgREST RPC calls, e.g. for votes, accept a bearer token).

**Scale scenarios built** (`scripts/load/scale.mjs`): `vote-scale`,
`rsvp-scale` (spread across the 50 plans, not one — tests real cross-plan
throughput), `plan-create-scale`, `spot-deal-scale` (both blocked entirely
in the first pass, now real). Smoke-tested clean at n=10 each once the two
bugs above were fixed. Full-scale numbers (n=hundreds-to-thousands) not yet
run this session — the category bug took priority once found, since a
broken core feature matters more than a benchmark number, and the fix
needed verifying before spending the scale run's time on now-stale code.

**Update — done.** Full results (clean to n≈200, real ceilings past that,
explicitly caveated as local-single-instance not production) are in
`scripts/load/README.md`. Local stack stopped after.

## Direct plan — new plan-creation path, skip the vote — 2026-09-04

`design-system/SPECS.md` §10 / `PRIORITIES.md`: a second entry point for
someone who already knows the place and wants to lock it in immediately.
Feasibility already confirmed earlier this session (see the message to T0,
same reasoning here): `create_secure_plan`'s INSERT hardcodes
`status='open', stage='pool', pool_count=3` unconditionally and requires
exactly 9 spot ids — none of that fits a "1 spot, already decided" plan, and
the schema itself needs no change (`pool_count`'s check already allows 1,
`stage`/`status` already allow `'decided'`, `winner_spot_id` is a plain
nullable FK).

**Migration 034**: `create_direct_plan(p_plan jsonb, p_spot_id uuid)` — a
new function parallel to `create_secure_plan`, not a branch inside it
(their invariants are different enough that sharing a body would mean
threading a mode flag through every check). Mirrors `create_secure_plan`'s
permanent-account gate, field-whitelist pattern, and budget/radius/lat-long/
vibe/avoid validation exactly. Deliberate differences:
- **No client-supplied category.** Derived server-side from the picked
  spot's own `s.category` — the same class of bug migration 033 just fixed
  (never trust a client-declared category against real spot data) doesn't
  get a chance to recur here, since there's exactly one spot and its
  category is unambiguous.
- **No deadline requirement.** A directly-decided plan has no vote to
  close, so `deadline` is optional/unvalidated rather than required and
  future-dated.
- `status`/`stage`/`pool_count` hardcoded to `'decided'`/`'decided'`/`1`,
  `winner_spot_id` set at creation, one `plan_spots` row with
  `advanced = true`.

**`app/api/plans/direct/route.ts`** — same house preamble as every mutating
route, reuses the existing `plan-create` quota scope (same cost/risk shape
as the deal-and-vote path, not a new bucket).

**Verified live on the local mirror, real cases, not just the happy path:**
a real minted permanent user creating a plan for a real 18+ "shisha" curated
spot → 200, plan correctly shaped (category derived correctly, `status`/
`stage='decided'`, `pool_count=1`, `winner_spot_id` set, one `plan_spots`
row with `advanced=true`). An underage user against the same 18+ spot → 403.
A nonexistent/inaccessible spot id → 403 "That place is unavailable". No
`spotId` at all → 400. A request smuggling an unrelated extra field → 400
via the whitelist correctly rejecting it.

**`security` review**: safe to commit, no new hole. Confirmed the
ownership/sourcing clause guards nothing worse than `create_secure_plan`
already does; confirmed the server-derived category doesn't reopen 033's bug
class downstream (`plans.category`/`spots.category` are free text with no
CHECK constraint either way, and every consumer — `categoryMeta`,
`categoryGroup` — already has a documented fallback for an unrecognized
category); confirmed by tracing every reader of `plans.deadline` in the
codebase (exactly one, an already-null-safe display formatter, gated behind
`status !== 'open'` for the auto-advance timer — which never fires for a
plan created already `'decided'`) that the unvalidated deadline is genuinely
inert, not just plausibly safe; confirmed quota reuse creates no extra
budget (same counter, not a separate allowance). One non-blocking note
acted on: the field whitelist didn't strip `intelligenceModel` the way the
sibling route does — currently unreachable (nothing calls this route yet)
but a real foot-gun once Frontend wires it against the same shared form
state — fixed.

Gate green (lint/tsc/38 tests/build). Staged migration, needs owner
approval like every migration in this directory. Frontend was blocked on
this exact signature — ready for them now.

## Carpool coordination — RSVP fields — 2026-09-04

`design-system/SPECS.md` §10.2, owner-approved as originally scoped: a
coordination list on the payoff screen, not a matcher — who's driving with
open seats, who needs a ride, who's making their own way. No route
optimization, no rider/driver assignment, no capacity enforcement beyond
what the columns themselves express.

**Migration 035** extends `set_plan_rsvp` directly (two new optional
params, `p_transport`/`p_seats_available`) rather than a new RPC — this is
two more fields on the same one-row-per-`(plan,voter)` record RSVPs already
are, and `rsvps` keeps its existing posture: no direct write policy, this
RPC is still the only way in. New columns: `transport text check (... in
('driving','need_ride','own_way'))`, `seats_available smallint check
(... between 0 and 8)`, plus a cross-column constraint
(`rsvps_seats_only_when_driving`) so a seat count can never exist without
`transport='driving'` — enforced at the DB level, not just documented,
on top of the identical check re-validated inside the function body.

**A real pitfall caught before it shipped, not by review**: `create or
replace function` only replaces a function with an *identical* parameter
signature. Adding two params — even defaulted — would have created a
second, overloaded 7-arg function alongside the old 5-arg one instead of
replacing it (the arity-change sibling of the return-type pitfall migration
023 already hit once). Migration 035 explicitly `drop function if exists
set_plan_rsvp(uuid, text, boolean, text, text)` before creating the new
7-arg version, so there is exactly one `set_plan_rsvp` live, not two.

**Verified live on the local mirror, real cases**: driving+seats succeeds;
need_ride with no seats succeeds; seats supplied without
`transport='driving'` is rejected with the function's own clean error, not
a raw constraint violation; out-of-range seats rejected; an invalid
transport string rejected; omitting both new params entirely still
succeeds (backward compatible); switching an existing driver to
`need_ride` correctly clears the stale seat count rather than leaving it.

**`security` review**: safe to commit. Confirmed all four grant/revoke
lines in `schema.sql` (two historical blocks reflecting this codebase's
anon-grant-then-later-revoke pattern) were updated to the new 7-arg
signature, none left stale. Confirmed the existing ownership gate
(`participant_token_hash` mismatch → `42501`) still runs before both the
insert and update branches, unchanged, so the new columns don't open any
new write path around it. Confirmed `rsvps`' `plan_access`-scoped select
policy is unmodified — every plan member seeing everyone else's carpool
answer is the feature itself, not a new disclosure. Confirmed the
`between 0 and 8` bound is correct at both layers (inclusive boundaries,
non-integer input rejected by smallint coercion before reaching the
function).

**One real, non-security note the review caught, for Frontend**:
`app/plan/[id]/page.tsx`'s `setRsvp()` is the current live call site and
still only passes the original 5 params. Because the update branch
unconditionally sets `transport`/`seats_available` from whatever the call
provides (full replace, same as `coming`/`choice` already work — not a
partial patch), every existing "coming/maybe/no" tap through the
*unmodified* frontend will silently null out any previously-set carpool
answer the moment this migration is live — even before any carpool UI
exists to re-set it. Not a security issue (a caller can only affect their
own row), but a real sequencing trap. **The fix is one line**: `setRsvp`
already holds `mine` (the caller's existing rsvp row) in scope — pass
`p_transport: mine?.transport ?? null, p_seats_available: mine?.seats_available ?? null`
in the existing RPC call so an unrelated status change preserves whatever
carpool answer was already there. Needs landing *before or alongside* 035
going live, not after. Posted as a cross-lane request.

Gate green (lint/tsc/38 tests/build, schema↔types drift check clean).
Staged migration, needs owner approval like every migration here.

## Production-readiness checklist pass — 2026-09-04

Owner away, migrations can't be approved; T0 kept the lane moving on
code-level items from `PRODUCTION_CHECKLISTS.md`'s "Genuinely open" list.
Five items, three closed with verified evidence and no code change, two
small/subtractive diffs — matching the owner's later standing instruction
(relayed by T0) against over-engineering: ship the smallest thing that
actually answers the question, "already sufficient" is a valid close.

- **CORS** — verified, not fixed: grepped every route + `next.config.ts`,
  no `Access-Control-Allow-*` header anywhere. That's Next's secure
  default (no CORS headers = browser enforces same-origin). Confirmed
  **live**: a GET, a POST, and an `OPTIONS` preflight, all with a foreign
  `Origin`, came back with zero CORS headers — a real browser's preflight
  fails and the cross-origin request never sends. Documented in
  `next.config.ts` so a permissive header doesn't get added later without
  someone knowing what it opens.
- **Cookie flags** — verified, not fixed: `SameSite`/`Secure` already
  correct in both `lib/supabase/server.ts` and `lib/supabase/client.ts`.
  `HttpOnly` is deliberately absent — checked `@supabase/ssr`'s own source
  (never touches `httpOnly`), and the browser client reads/writes the
  *same* cookie to manage its session, so `httpOnly` would break sign-in,
  not secure it further. The compensating control is the CSP already in
  place. Documented in both files against a future "fix" that breaks auth.
- **Trim `select("*")`** — `lib/place-import/resolve.ts` (own file)
  narrowed to exactly what `match.ts` reads, with an honest
  `CuratedSpotRow` type (`Pick<Spot,...>`) instead of overclaiming the
  full shape. `app/plan/[id]/page.tsx`'s spot fetch and `app/home/
  page.tsx`'s `spots` read (the one migration 022's comment named) both
  traced field-by-field against `OptionCard`/`DecidedPlan`/`AccountViews`
  before trimming — `created_by_user_id` had no reason reaching every
  shared-link voter. Left component prop *types* as `Spot` (not narrowed)
  since `OptionCard`/`DecidedPlan` are consumed from more than one place
  now (`DirectPlanForm.tsx` too) — re-typing those is Frontend's call, not
  a side effect of trimming a query; each trimmed select has a comment
  naming exactly what's safe to read back. `votes`/`rsvps`/`ratings`/
  `plan_spots` reads left alone — small tables, not worth the diff.
- **`npm audit` CI gate** — one line in `ci.yml`'s `quality` job,
  `--omit=dev --audit-level=high` (matches this repo's own stated
  tolerance; `high` avoids flapping on dev-only-transitive noise). 0
  vulnerabilities today.
- **Account lockout equivalent** — wrote up the real math instead of
  waving it through: OTP-verify's day-cap (20/day, migration 026)
  dominates regardless of the exact OTP TTL (`SECURITY_SETUP.md`'s "10
  minutes or less") — at 8/min, an attacker hits the day-cap in under 3
  minutes, so no matter how many codes get issued in a day, they never get
  more than 20 total guesses against a 6-digit code. ~0.002%/day.

All five documented in `PRODUCTION_CHECKLISTS.md` directly (moved out of
"genuinely open" with the reasoning inline, not just a checkmark).

**Also drafted** (Design's cross-lane request, §15.3): `migration-036-
moodboards.sql` — `moodboards`/`moodboard_items`, mirroring
`visit_collections`/`visit_collection_items` byte-for-byte (owner-scoped
RLS, same free-form-collection shape). One deliberate deviation from
`lib/planning.ts`'s demo shape: `storage_path` instead of an inline base64
`imageDataUrl`, matching `visit_photos`' real-image pattern. No RPC, no
route, no auto-creation trigger, no friends/shared read policy — Design's
spec only asked for owner CRUD, so that's all this builds (confirmed the
later addition is purely additive, no schema change needed).

**Verified live on a local mirror, real cross-user cases**: owner creates
a board + item; a second user gets an empty read, a 403 attaching an item
to the owner's board, a 403 creating a board under the owner's
`person_id`; invalid `kind`/`visibility` hit the CHECK constraints; a
case-insensitive duplicate name hits the unique index.

**`security` review**: safe, no widened access. Confirmed the items
policy's `WITH CHECK` correctly has no second join to pair against
(unlike `visit_collection_items`, a moodboard item has no owned-row FK to
protect — "this board is mine" is the complete condition). Confirmed
`visibility`'s `'friends'`/`'shared'` values are genuinely inert today
(no policy references them, not in `supabase_realtime`), not just assumed
inert. One consistency fix taken from review: `schema.sql`'s explicit
table-drop list now lists both new tables (cascade via `people` already
covered it, but every other people-owned table is listed explicitly).

Two commits: `659d250` (checklist items), `d11d83a` (moodboards, staged,
not applied — needs owner approval like every migration here). Gate green
throughout (lint/tsc/38 tests/build, schema↔types drift clean).

---

## 2026-09-16 — T1: P1.1 free photo route measured, and it is ~20/82, not 40–55

**The spot list came from the repo seed files, not the live table.** The live
project (`zyojaoyatunjwgbivaqu`) is INACTIVE (paused); restoring it is the
owner's call. The 82 / 76-without-photo counts are seed-derived and have NOT
been verified against live `spots`.

**Two numbers that look contradictory, and are not:**
- **~10/82** (2026-09-06) was the ceiling *with no venue URLs known*: only 2
  spots had a URL, so the og:image extractor had nothing to aim at.
- **40–55/82** was my estimate once web search supplied the URLs.
- **Measured: 13 kept, of 76** (Brix and The Hundred excluded: Brix is an
  address conflict for the catalogue batch, The Hundred a generic shot). Plus
  the 6 held under 039, that's **~19/82**. The estimate was wrong. Quote the measured number.

Funnel: 76 venues → 57 official URLs found (4 web-search agents, then hand
review; Cocoa Room dropped as a branch mismatch) → 22 images fetched → 13
kept after visual pre-screen. Where it fell off:
- **34 of 57 sites fetched but had no usable og:image.** Most have no og:image
  tag at all (VOX, Reel, Roxy, Aquaventure, Wild Wadi, padel clubs, ...), and
  the page's `<img>` tags are logos and icons, so a fallback scraper would
  only produce more logos. Not built.
- **7 of 22 fetched images rejected on sight** (logos ×4, an ad graphic, a
  fashion ad for Dubai Mall, a rehearsal room for a live venue). 32%, same as
  the 33% last round. **The human review gate is load-bearing; do not
  optimise it away.**
- **A search agent returned a confident wrong URL:** 3fils.com is a different
  company. The page title caught it; og:image would have scraped it silently.

**Catalogue staleness, reported by the search agents and NOT independently
verified, UNVERIFIED until Places `businessStatus` or a human confirms:** Cove Beach (Caesars Palace rebranded), Hub Zero City Walk (closed
2020), Iris (moved from The Oberoi to Meydan), Q's Bar (at Palazzo Versace,
not Al Habtoor City), Black Tap (no Jumeirah branch), Cocoa Room (no JLT
branch), and Kickers, Hummingbird, The Nine not found at their listed
locations. A decided plan pointing at a closed venue is the worst failure in
`PLACES_INGESTION_SCOPE.md` §4. The Places pass should request
`businessStatus` to settle these.

**Places route (owner approved billing):** websiteUri + location + place_id
(+ businessStatus) only. Worst case 82 Text Search requests, ≤164 with one
retry each, inside the 1,000/month Enterprise free cap. Guard is a Cloud
Console daily quota of 200, not the in-code cap. **Google's own photos are
not used:** their terms forbid storing them, so serving them bills per page
view and scales with traffic. That's an owner decision with a number, not a
fallback.

**Places does not buy "all 82".** It fixes URL discovery (76→57 above). It
does not fix the 34 sites with no og:image. The bottleneck moves, it doesn't
disappear. Near-full coverage needs Google's own photos (per-view cost) or
owner-supplied images. Neither is built. No live call until the owner confirms the quota is set.

Nothing committed to the DB, the bucket or git besides this entry. Review
artefacts are in T1's scratchpad (`contact.html`, `results.json`).

---

## 2026-09-16 — T1: R1 plan delete, migration 047 STAGED (not applied)

`delete_plan(p_plan_id, p_host_token)` via `POST /api/plans/[id]/command`
`{command:"delete"}`. Hard delete, **open plans only**, caller must be the
plan's **creator AND** hold the host token (security review: a leaked
localStorage token must not be able to erase a plan). `status` unchanged.
Refusals are returned: `deleted` 200 / `not_found` 404 / `not_host` 403 /
`already_decided` 409; anything else 500. One audit row in `security_events`
per delete (plan id, participant count, actor), in the same transaction.

**Verified on a throwaway Postgres built from current schema.sql, not live
(project paused):** 16/16, including every refusal leaving the plan
untouched, cascade to votes/rsvps/plan_spots/tokens, the audit row, two
concurrent deletes resolving to exactly one, anon without execute. Not
exercised: delete racing `decide` (review traced it: same row lock, the
loser gets `already_decided` or a 403). `security` review: no C/H/M. Kept
Low: `not_found` before the token check reveals plan-id existence
(122-bit ids, id is the share link).

**Open risk, recorded not acted on:** the ~9 possibly-closed/moved venues
in the P1.1 entry above come from web-search agents only (one of which
returned a confidently wrong URL the same day). The catalogue is untouched.
Settle them with Places `businessStatus` when a key exists, not by search.

**Instrument trap:** an audit is only as current as the checkout it reads.
Today's schema.sql "drift" finding cited a stale `main` checkout, with no
signal in its output. Verify against a database built from the current file.

---

## 2026-09-16 — T1: friendship consent, migration 048 STAGED (not applied)

**The hole, reproduced (not source-read) on a DB built from current
schema.sql:** "add own friendships" left `friend_id` unconstrained. A signed-in
attacker inserted (me → victim) and went from 0 to all of the victim's visits
(note text included) plus their profile; the mirror trigger's (victim → me)
unlocked their friends-only photos. High, pre-launch (never deployed, project
paused).

**Fix: invite tokens, not a pending/accepted state.** Insert policy dropped
and table INSERT revoked. The only write path is `redeem_friend_invite(token)`
on a token from `create_friend_invite()` (256-bit, sha256 stored, 7 days,
single use, ≤20 open per inviter). `preview_friend_invite(token)` shows the
redeemer who they'd befriend first (security review, Medium: without it
consent is only as good as a name in an attacker-controlled link). Result
codes: friends / already_friends / self / invalid. Every existing read policy
is unchanged and now correct, because an edge's existence is the proof both
people acted. Unfriend stays one-sided.

**Verified on a fresh throwaway Postgres from schema.sql: 32/32** (exploit
refused, full flow, preview, self/reused/expired/garbage/already-friends, unfriend
removes both edges, two concurrent redemptions → one edge, cap, grants,
invites table unreadable). R1's 16/16 still pass on the same build.
`security` review (branch/commit echoed): no C/H after the preview fix.

**Supersede notes** added to migrations 007 and 028: re-applying either
after 048 reopens the hole.

**To verify when the project unpauses (source-only until then):**
- existing live `friendships` rows. addFriend never had a caller, so any
  present were hand-written and still grant reads. Owner decides, no purge
  without that.
- that the live insert policy really is 028's text before 048 drops it
- `mirror_friendship`'s owner role
- `authenticated`'s table-level INSERT on `friendships` (048 revokes it)

**T2 contract** (lib/social.ts is theirs): delete `addFriend` (it now fails
silently with 42501). Invite page: preview first, redeem only from an explicit
button that shows the previewed name, never on load. Token in the URL fragment
or `Referrer-Policy: no-referrer` on that route.

---

## 2026-09-16 — T1: voter user_id hidden from co-members, migration 049 STAGED (not applied)

**⚠ Apply order:** 049 must NOT be applied until T2's explicit column lists
for votes/rsvps/ratings (`app/plan/[id]/page.tsx`) are deployed. `select("*")`
gets 42501 once any column is withheld. Also `scripts/load/realtime-fanout.mjs:137`
(T3) selects `*` on votes with a user token. Added to the unpause checklist.

**Reproduced:** plan member B read member A's auth uid from votes, rsvps and
ratings. **Fix:** revoke table SELECT, grant every column except `user_id`.
RPCs/RLS use it as owner, unchanged. Realtime strips it too: v2.129.3
`apply_rls.sql` filters record and old_record via `has_column_privilege`, and
`subscription_check_filters.sql` refuses a `user_id=eq.` filter. **15/15 on a
fresh throwaway build** (the vote RPC still records user_id, members get
denied on user_id and on `*`, anon denied), and 047/048 suites still pass.

**Security review: correct, but PARTIAL. Not the whole uid exposure:**
- `plans.created_by_user_id`: every co-member still gets the HOST's uid
  (page.tsx select `*`, the full-row Realtime UPDATE, and
  `execute_plan_command` returning `to_jsonb(target)`). Medium.
- `spots.created_by_user_id`: any signed-in session (anonymous too) gets the
  uid of everyone who published a community custom spot, next to its address.
  Medium, and global. The app's narrow selects are cosmetic against direct
  PostgREST.
Both need client changes first (`lib/social.ts:611` and
`components/StartPlanForm.tsx:105` filter on the column), so they're a
separately sequenced follow-up (050), not folded in here.

After applying: compare `information_schema.column_privileges` with
`columns` for the three tables (live drift is unverifiable while paused).

---

## 2026-09-16 — T1: security controls no longer blame the user for a server fault

**Root cause (T2 found the sign-in symptom):** `consumeQuota` and
`consumeOtpLimit` in `lib/security/controls.ts` collapsed EVERY RPC error into
`false`, and all 8 callers rendered false as "too many". So a wrong or missing
`SECURITY_CONTROL_SECRET` in production would lock out sign-in AND every plan
create, host command, deal, search and link import, each telling the user they
were doing it too much. Refused, unavailable and rate-limited collapsed into one
value.

**Fix:** helpers return `"allowed" | "limited" | "unavailable"`. `limited`
only when the RPC returned false (a counter passed its cap). Any RPC error is
`unavailable`: fail closed, but say "temporarily unavailable" (503 on API
routes), and log `SECURITY CONTROL MISCONFIGURED: <scope> -- check
SECURITY_CONTROL_SECRET ...` from the caller AFTER its auth check.
consume_app_quota also raises with no session, so logging in the helper would
fire on every anonymous request. No `rate_limit` security_event on that path
(it needs the same secret, and the label would be wrong anyway). All 8 call
sites in one commit, including T2's two in `app/auth/actions.ts` (T0-approved).

**Trap:** `!(await consumeQuota(...))` still TYPECHECKS against a string
result, and every string is truthy, so a missed call site would silently
allow everything. Verified by grep that none remain.

**SQL states checked on the throwaway DB:** wrong secret → 42501; right
secret → true until the cap, then false; counters keyed per subject.

**P1.4 closed as already built:** migration 026's otp-verify bucket (8/min,
20/day per HMAC'd email) + `consumeOtpVerifyLimit` at `app/auth/actions.ts`.
Verified: 9 attempts → `t×8, f`, and another address is unaffected. It now
goes through the three-state result too.

Gate green: lint, typecheck, check:schema, 111 tests, build.

---

## 2026-09-16 — T1: creator uid hidden on spots/plans (050 + 051 STAGED), apply runbook, /api/health

**050 + 051 close the two leaks the 049 review found.** `spots.created_by_user_id`
gave ANY signed-in session (anonymous included) the uid of everyone who
published a community custom spot, next to its address. `plans.created_by_user_id`
gave members the host's uid. 051 = column grants without it. 050 = the owner-only
reads that filtered on it, as definer RPCs (`my_custom_spots`,
`count_my_hosted_plans`, `search_path = ''`), plus `execute_plan_command`'s
return minus the column.

**A PostgREST computed field (`is_mine(spots)`) was the approved design and
does NOT work:** a whole-row reference needs SELECT on every column, so it is
refused the moment one column is withheld (verified). Replaced by the two RPCs.

**Verified against a real PostgREST v16.1 + throwaway DB, 23/23:** uid denied
to stranger / anonymous user / anon role / via filter / via embed; community
and curated reads intact; RPCs return only own data; the creator reads their own
plan through a policy on the hidden column; owner insert/update/delete of custom
spots still work; a stranger's delete affects 0 rows; the host command response
has no uid. 047/048/049 suites still pass on the same build. Security review: no
server-side path left. It found one more client break (`lib/social.ts:52`
`spots(*)` embed → visit history on home), now in 051's header and the runbook.
Realtime on plans: source-verified, not run.

**`supabase/APPLY_RUNBOOK.md`:** ordered live apply from unpause to HEAD, with a
catalog preflight query (tested) instead of trusting the ledger, the client
deploys that must precede 049 and 051, per-step verify lines, scripts that
break, and the stopgap undo for the two grant steps.

**`/api/health`:** 200 `{"status":"ok"}` only if an anon PostgREST read of one
curated spot succeeds within 3s; otherwise 503, with no detail in the body.
Tested on a webpack dev server: healthy → 200 no-store; PostgREST down → 503;
table missing → 503 (log PGRST205).

Stopping new migrations here per T0 (MVP tonight). R2/R3/R7/R8 held.

---

## 2026-09-16 — T1: apply runbook rehearsed end to end; six defects fixed in it

Rehearsed `supabase/APPLY_RUNBOOK.md` on a throwaway Postgres + real PostgREST
v16.1 built at the **live-through-045 state** (`schema.sql` at `ec1c647`, last
changed by 045), with fixtures shaped like live, and an old client (today's
reads) plus the new client (T2's changes) exercised after every step.
**112/112** in the original order, **32/32** in the simplified order now in
the runbook. Every migration re-runs cleanly; both stopgap undos restore the
old client, and re-applying re-hides.

**Defects the rehearsal found in the runbook (all fixed):**
1. **The step-4 grep gate could never pass:** it matched every `select("*")`,
   including `plan_spots` (untouched by 049/051) and a comment. Now
   table-specific, with commit-ancestry as the primary gate.
2. **The gate false-passed in zsh:** `"$SHA:app/..."` is a zsh modifier, so
   `git show` failed and `grep -c` printed `0`. It showed a pass while today's
   tree should fail. Now `"${SHA}:path"`, plus a file-existence guard so a
   rename prints MISSING instead of `0`. Verified in zsh and bash.
3. **Pipes in a markdown table** turn into `\|` and break the pasted shell
   command. The gate moved to a code block.
4. **The live-policy check said `auth.uid()`**; Postgres prints
   `( SELECT uid() AS uid)`, so a correct live policy would have read as
   different. The runbook now quotes the exact printed text.
5. **Several verify lines were prose.** All are now pasteable SQL returning
   `t`, each confirmed.
6. **"Function not found" right after an apply is real and transient**
   (PGRST202 on `my_custom_spots` right after 3 back-to-back applies,
   recovered within 1.5s). Documented so nobody reads it as a failed migration.

**Order simplified to ONE client deploy:** 047 → 048 → 050 (additive, the old
client is proven unaffected) → deploy all of T2's changes → 049 → 051. The
two-deploy order also passes.

**Not proven:** the base is an end-state file, not a replay of live's history;
Realtime column stripping; T2's actual committed code (simulated with the
exact calls T2 was given); 046.

**Side fix:** this worktree's `node_modules` was a symlink to
`~/plan-ind/node_modules` (the board says real directories). That's why
Turbopack `next dev` failed. Replaced with a real `npm ci`; Turbopack now
starts. The other worktrees were already real directories.

---

## 2026-09-16 — T1: runbook gate filled with real commits and proven both ways

**The headline finding of the rehearsal, stated plainly:** the step-4 gate
existed to stop 049/051 being applied before their client changes. In zsh,
`"$SHA:app/..."` is a variable modifier, so `git show` failed, `grep -c`
printed `0`, and **the gate reported PASS on a tree that must be blocked**.
That's the repo's signature bug (a failure presented as a plausible success)
inside the mechanism built to prevent it. On the owner's live project it
would have waved through exactly the mistake it guards against.

The gate now prints `ok` or `BLOCK: <reason>` per line (a failed check can
no longer print nothing), uses `${SHA}:path`, and checks file existence first.
Placeholder replaced with T2's real `b8b19c7`. **Proven against real commits,
in zsh and bash:**
- `ec1c647` → 6 BLOCK; `4d074b3` → 4 BLOCK; `b8b19c7` and current
  `ai-engineering` → 1 BLOCK: StartPlanForm/Wrapped still `.eq("created_by_user_id")`.
  **T2's edits 1+2 (the `my_custom_spots` / `count_my_hosted_plans` swaps) have
  not landed, so 051 is correctly still blocked.**
- A throwaway detached commit with those two edits applied (never on a branch,
  worktree removed) → all `ok`.

---

## 2026-09-16 — T1: runbook executable end to end; Realtime column stripping proven

**Gate:** added T2's `7f58c30` (saved places / Wrapped via 050's RPCs). **Zero
BLOCKs on `7f58c30` and current `ai-engineering`** in zsh and bash (10/10
ok). It still blocks on `b8b19c7` and every earlier commit. T2's exact
custom-spot insert, which is the one client path still naming
`created_by_user_id`, returns 201 under 051. Clients hold INSERT but not
SELECT on that column, and the spot comes back via `my_custom_spots`.

**Realtime, proven rather than read:** a real realtime v2.129.3 container on the
rehearsal DB, with a plan member subscribed to `plans` and `votes`. After
049+051, no `created_by_user_id`/`user_id` in `record` or `old_record` for
UPDATE/INSERT/DELETE, while the change itself still arrives. **The negative
control makes the check falsifiable:** with the stopgap undo applied, both
columns appear. A `created_by_user_id` filter is refused while an `id` filter
subscribes. 21/21.

**Two harness traps on the way, recorded because each would have produced a
wrong answer:**
- My DB builder stubs a minimal `realtime` schema for `schema.sql`'s presence
  policies. Under real Realtime that stub broke its migrations, so EVERY
  subscription failed. A "filter refused" check that accepted any error then
  PASSED for the wrong reason. Fixed by letting Realtime build its own schema
  first, and by a positive control (normal subscriptions must confirm and
  deliver events) that any refusal check now sits behind.
- Deleting a vote immediately after inserting it made Realtime drop the INSERT
  event (it checks access against the live row). That's pre-existing Realtime
  behaviour, not ours; worth knowing for anything measuring rapid toggles.

Lane critical path done. Holding; R2/R3/R7/R8 not started.

---

## 2026-09-16 — T1: LEDGER CORRECTION from the live preflight, and the corrected apply sequence rehearsed

**The live project was probed read-only after unpause (ACTIVE_HEALTHY confirmed
first). The ledger was wrong three times:**
- **027 is NOT live**: `spots_name_idx` is absent.
- **028 is NOT live**: both friendship write policies are still 007's
  `exists(select 1 from people p ...)` form. Reproduced on a live-identical rig:
  **every friendship write fails with `42P17 infinite recursion`**. Reads of
  people/visits/friendships/photos do not recurse. No UI writes friendships
  today, so no user has hit it.
- **039 IS live** (recorded as held): 6 `photo_url`s, all 6 files in
  `spot-photos`, sample served 200 image/jpeg.
- Also: `friendships` 0 rows and `people` 0 rows (no hand-written edges to
  decide about; still zero permanent accounts); 6 plans; 82 curated spots.
- **Stray on live:** policy `plan_spots."advance plan_spots"` (UPDATE, all
  roles, `using true`) from 009 survives although 015 dropped it (009 re-run
  after 015). Inert because clients have no UPDATE grant on `plan_spots`.
  Needs a cleanup migration later.

**027: not superseded, deferred.** 040's GIN trigram index serves `ilike`
search but cannot serve `/home`'s `order by name limit 120` (EXPLAIN with seq
scans disabled still sorts; with 027 it is an index scan). At 82 rows the query
takes 0.13ms. Not needed tonight.

**Rehearsal rig now IS live, verified rather than assumed:** rebuilt with live's
differences, then asserted equal to live by 7 checksums read from live (175
columns, 314 table grants, 52 function grants, 26 normalized function bodies,
69 indexes, 33 policies, 12 triggers). The first diff also surfaced the stray
policy and 7 function bodies that differed only in comments/keyword case.

**Corrected sequence 028 → 047 → 048 → 050 → [deploy] → 049 → 051: 94/94.**
Negative controls prove 028-before-048 is a real constraint: before 028 a real
unfriend fails with 42P17, and 048 alone leaves it recursing. After 048 a real
invite → redeem → unfriend works with no recursion and removes both edges.
Every runbook verify line returns `t`. Re-running 028 alone after 048 recreates
the insert policy, but inserts stay refused because 048 revoked the table grant.

Runbook updated: preflight rows for 027/028, 039 expects its 6 photos, step 0 =
028, 046 off tonight's path and additive to the live 6.


---

## 2026-09-16 — T1: 028, 047, 048, 050 APPLIED LIVE (owner-approved); 049/051 held

Owner approval relayed by T0 and confirmed directly in T1's session before the
first write. The preflight immediately before step 0 matched the rehearsal
exactly: same rows, and the same 7 schema checksums, so live had not moved
since the 94/94 rig was proven equal to it.

One migration at a time, each verified `t` on live before the next, no
hand-edits, sent verbatim from the committed files:
- **028** 19:23:38Z: friendship write policies no longer recurse.
- **047** 19:24:05Z: `delete_plan` live; anon cannot execute.
- **048** 19:24:48Z: live PostgREST direct friendship insert → `42501
  permission denied`; invite RPCs refuse anon; `friend_invites` RLS on, no
  policies. No real accounts or friendships were created on live (the invite
  path was proven on the rig).
- **050** 19:25:37Z: old client (the only one deployed) still reads curated
  spots and categories with data. The 11 read policies on
  plans/plan_spots/votes/rsvps/ratings/spots are byte-identical to pre-apply.
  `execute_plan_command` no longer returns the host uid.

No PGRST202 surprises. **049 and 051 NOT applied**: they wait for the Vercel
deploy and the step 4 gate. The `advance plan_spots` stray was left alone as
instructed. Ledger table corrected: 027 not live, 028 now live, 039 live.

---

## 2026-09-16 — T1: C2 confirmed, C8 migration 052 STAGED; OPEN HOLE → migration 053

**C2 (settings: name/emoji) needs no backend.** Live: authenticated has UPDATE
on `people.display_name`/`emoji`; policy "update own permanent profile";
`people_before_write` pins `id`/`auth_user_id`; constraints bound lengths. The
client must use `.update(...).eq("id", uid).select("id").single()`: an RLS
refusal updates 0 rows with NO error.

**052 (staged, not applied):**
- `people_display_name_safe`: same control/bidi guard as emoji, because names
  reach strangers through `preview_friend_invite`.
- **"edit own visits" UPDATE policy + column-scoped UPDATE** (`visited_at`,
  `group_label`, `note`). **Edit-visit is silently broken on live today**: no
  UPDATE policy, so an edit returns 200 with 0 rows.
- `unrate_plan(p_plan_id)`: matches `user_id = auth.uid()` ONLY.
Security review: no C/H/M; L1 adopted (`people_before_write` now sanitises names
with `clean_app_text`, so a direct rename strips unsafe chars like sign-up does,
and the CHECK still refuses them if triggers are bypassed); L2 = runbook
pre-apply count (live: 0 people); L3 accepted (unrating frees your voter_name).
Verified 30/30 through real PostgREST on a rig proven equal to live after the
028/047/048/050 applies (7 checksums), with negative controls for the edit
no-op and RTL-name acceptance before 052. logVisit's delete-then-insert path
and its 23505 retry still work.

No SQL for delete-collection (already allowed) or delete-photo/delete-visit
(owner delete policies exist). Their correctness is the client's file-first
ordering: Storage API remove BEFORE the row, stop on any file error, retry
converges. Contract to T2/T3.

**Retention bug for T2:** `logVisit`'s `clearPlanConflict` deletes a previous
visit to re-log it, which cascades `visit_photos` rows and orphans their
storage files. It needs the same file-first step.

### ⚠ OPEN, BOUNDED, KNOWN HOLE: legacy participant rows can be claimed by hash (→ migration 053)

`rate_plan`, `cast_plan_vote` and `set_plan_rsvp` guard against touching a row
owned by someone else only when that row's `user_id` is NOT null. Rows written
before 043 have `user_id` null, and `participant_token_hash` is readable by
plan co-members (also after 049). So a co-member can present a legacy row's
hash and overwrite or claim it.
- **Counted live 2026-09-16: 3 ratings, 25 votes, 17 RSVPs with `user_id` null**,
  all on the 6 pre-existing plans. Live has 0 permanent accounts.
- **Why bounded:** every new row carries `user_id` and the existing guard
  protects it; the exposure is limited to those 45 legacy rows.
- **Not fixed in this wave** (T0, 2026-09-16): the fix rewrites the three core
  voting RPCs while T2 is re-walking that loop.
- **Must fix before public launch.** Options: (1) migration 053, where the
  three RPCs refuse to touch a row whose `user_id` is null, with its own rig
  rehearsal and a round-trip proving new rows still vote/RSVP/rate; or (2)
  **owner's call, a live data write:** if the 6 old plans are confirmed test
  data, delete their 45 legacy rows, which closes it with no function changes.

---

## 2026-09-17 — T1: migration 052 REVISED (supersedes the reviewed 90c04dc/4a345f3 text), still STAGED

Changes since the first review, each re-reviewed by `security` (no C/H/M on any pass):
- **Emoji "not chosen" = NULL.** `ensure_authenticated_profile` (020) ignored its
  `p_emoji`/`p_color` and hardcoded `'?'`, while the column defaulted to `'🙂'`.
  Now: column nullable (default NULL), colour default `'#34363b'`, existing
  `'?'` rows set to NULL (live: 0 people), and the RPC honours a passed
  emoji/colour. Emoji sanitising and `''`/`'?'`→NULL live in `people_before_write`
  (one path for every write). `lib/types.ts`: `emoji: string | null`. No current
  UI reads `people.emoji`/`color` (avatars derive from the name), so no literal
  `null` can render.
- **Display names: one sanitiser, `clean_display_name()`, used by the trigger AND
  the CHECK** (`display_name = clean_display_name(display_name)`), so they can't
  drift. Reproduced on the rig first: 10 invisible characters (ZWSP, ZWNJ, ZWJ,
  WJ, BOM, ALM, Hangul filler, soft hyphen, CGJ, NBSP) survived and made "Alice"
  look-alikes. Now: Unicode spaces → space, runs collapse; control (explicit
  code-point ranges, not locale-dependent `[[:cntrl:]]`), bidi, format, filler,
  tag, variation (except VS16) and braille-blank characters stripped;
  **ZWJ/ZWNJ kept where scripts and emoji need them** (Persian ZWNJ, family
  emoji) and removed only at the ends, next to ASCII, or repeated; re-trimmed
  after the 40-char cut. Existing names are normalised before the CHECK is added.
  Known limits, recorded in the header: homoglyphs, and a ZWJ between Arabic
  letters that already join (054's shared-plans signal is the answer).
  ⚠ `clean_display_name` must stay executable by `authenticated`: the CHECK calls
  it on every people write.
- `people_before_write` has a pinned `search_path`.

**Verified:** 70/70 through real PostgREST on a rig proven equal to live after
the 028/047/048/050 applies, plus a 30,000-case fuzz (29,449 distinct inputs):
0 non-idempotent, 0 over 40 chars, 0 edge spaces, 0 C1 controls left.

**Harness trap (recorded because it gave a false pass):** the first fuzz reported
0 failures across "20,000 cases", but its random-string subquery was
uncorrelated. Postgres evaluated it ONCE, so all 20,000 inputs were the same
string. Caught by counting distinct inputs (1). Always assert the generator's
diversity before trusting a fuzz result.

---

## 2026-09-17 — T1: migration 054 STAGED (friend invite trust signal M1 + cap race I1)

- **M1:** `preview_friend_invite` also returns `shared_plans` on a valid result:
  the count of plans the inviter and the redeemer have both joined
  (`plan_access`; creators have a row). Count only: no plan names, nothing about
  third parties, nothing on invalid/self. Deliberately simple. **Known limit:**
  `claim_plan_access` admits anyone with a plan id, so a leaked share link can
  inflate the count, and (review Low) a leaked invite token can probe whether
  the inviter joined a plan the prober also knows. Both close with the
  `claim_plan_access` must-fix-before-launch item.
- **I1: a real race, proven.** On 048's function, **25 parallel creates all
  succeeded (cap of 20 bypassed)**. With a per-inviter
  `pg_advisory_xact_lock`, exactly 20 succeed and 5 are refused (54000). The same
  call deletes the caller's own used/expired invites older than 7 days (never a
  live one). `create_friend_invite` must stay VOLATILE (fresh snapshot per
  statement after the lock).
- Verified 15/15 on the live-identical rig + 052 via PostgREST, with a
  negative control. `security` review: no C/H/M.

---

## 2026-09-17 — T1: C5 edit a plan before voting, migration 055 STAGED + route `edit` command

`edit_plan(p_plan_id, p_host_token, p_title?, p_deadline?)` → result codes
`edited | nothing_to_change | not_found | not_host | voting_started |
invalid_title | invalid_deadline`. Auth = delete_plan's (creator AND host token,
not anonymous, `for update`). Voting started = status not open OR stage not pool
OR any vote. Title/deadline validated exactly like creation. A new RPC, not an
`execute_plan_command` branch (that one raises instead of returning codes, and it
is the core voting function). Accepted race (a first vote landing after the
no-votes check) is documented in the header.

Route: `POST /api/plans/[id]/command {command:"edit", hostToken, title?, deadline?}`.
delete and edit share one result-code branch; `nothing_to_change` → 200,
404/403/409/422 for refusals, 500 on error or unknown. Deadline must be a strict
ISO-8601 instant with `Z` or `±HH:MM` (review L1: `Date.parse` accepted "2026"
and "UTC+4", which Postgres rejects or reads 8h apart).

Verified 23/23 on the live-identical rig + 052 + 054 via PostgREST (negative
control, every refusal including a member holding the host token, the
voting-started states, validation, grants, re-run). `security` review: no C/H/M,
delete's behaviour unchanged by the refactor. Not exercised through a running
Next server. Frontend note (review L2): the edit response has no `plan` key, so
it must not go through `runHostCommand`, which treats a missing plan as failure.

---

## 2026-09-17 — T1: C6 leave a plan, migration 056 STAGED; lock proposal corrected

`leave_plan(p_plan_id)` → `left | not_member | host_cannot_leave | not_found`.
Host refused (deletes instead). Open plan: the leaver's votes, RSVP, access go
(tally drop intended). Decided plan: votes kept (the tally never contradicts the
winner); RSVP, rating, access go. Rejoin via the same link starts fresh. Guests
can leave. `for update` on the plans row serialises with advance/decide.

Verified 21/21 on the live-identical rig + 052/054/055 via PostgREST, including a
deterministic reproduction of the leaver's-own-vote race: with leave holding the
plans lock, the vote passes the membership trigger, waits at its FK, and commits
after the leave → **1 counted vote from a non-member**. Accepted and documented
(self-inflicted, bounded). `security` review: no C/H.

**Correction to my own proposal:** I proposed closing the race with the
membership trigger taking the plans key-share lock (it worked on the rig for the
INSERT race). The review showed it **deadlocks on the upsert/update path** (child
row locked first, then plans) against `delete_plan`/`leave_plan` (plans first,
then child rows). The right fix is `for key share` on the plans read that
`cast_plan_vote`/`set_plan_rsvp`/`rate_plan` already do (plans always locked
first). It also closes a pre-existing race where a vote passes the stage check
just before advance/decide. **Folded into the 053 scope** (same three functions).
Needs a rig check of a concurrent re-cast vs delete_plan/leave_plan.

Open product call: after a leave, `plans.booking_owner` may still name the
leaver, and a driver's seats vanish from the carpool list.
- 056 amended before apply (T0): leaving clears `booking_owner` when it matches the
  leaver's RSVP name AND `booked` is not true; a real booking keeps its owner.
  Rig 24/24 (unbooked cleared, booked kept, non-owner untouched). Review Low
  accepted: name-match squat can blank an unbooked booker's name (visible, host
  can re-set, never touches a booking).

---

## 2026-09-17 — T1: C7 reopen a decided plan, migration 057 STAGED + route `reopen`

`reopen_plan(p_plan_id, p_host_token, p_deadline?)` → `reopened | not_found |
not_host | not_decided | no_rounds | booked | already_happened |
invalid_deadline`. Creator AND host token. Back to the FINAL round (status open,
stage final, winner null); finalists, final votes, RSVPs/carpool, booking_owner,
event_time kept. Deadline cleared unless a new valid one is given (a past
deadline would auto-re-decide). Refused when booked, when any rating or logged
visit points at the plan, or when fewer than 2 finalists are advanced. Audit row
on success. Route: `command: "reopen"`.

Security review found a real **Medium**: someone who left a decided plan keeps
their final vote (056 keeps votes on decided plans), so after a reopen that vote
would still help pick the new winner. **Fixed:** reopen removes final votes whose
voter has no plan_access (legacy null-user votes stay). Also adopted: visits
block reopen like ratings; `no_rounds` counts advanced spots only (a legacy plan
with 1 advanced of 3 was reopenable into a one-candidate final).

Verified 29/29 on the live-identical rig + 052/054–056 via PostgREST, including
the full loop: reopen → member switches vote → host decides → the new finalist
wins. The rating race is the accepted class (closed by 053).

Deadline readers checked for NULL: `closesLabel` → "Open", the host auto-decide
effect returns early, `edit_plan`'s comparison is null-safe, the create form
always sets one, no share copy uses it.

---

## 2026-09-17 — T1: runbook "Next" rehearsed once from live state (82/82); plan creation accepts invisible titles (live)

APPLY_RUNBOOK.md now has preflight rows for 052/054–057, a "Next" table
(N1–N8: 052 → 054 → 055 → 056 → 057 → deploy → 049 → 051) with pasteable verify
lines, and §4b recording the rehearsal. Proven: all five are additive for the
current client (its reads still work with them applied) and prerequisites for
the new one. The old sign-up path (`p_emoji: "?"`) yields JSON `null` and no client
renders `people.emoji`.

Two harness traps this round, both caught before trusting a result:
- `check054` counted ALL people ("15") when run after other suites. Scoped to its
  own ids.
- My first creation probe "showed nothing" because both calls failed input
  validation (wrong field; not enough spots) before reaching the title check.
  A positive control (a normal title must succeed) exposed it; the valid probe
  then confirmed the gap.

**055 fixed in place (7e618e7):** `edit_plan` refused `''` but saved an
invisible-only title (T2 found U+200B). It now also requires the title to be
non-empty under `clean_display_name` (the same invisible set, ZWJ/ZWNJ inside
words kept). T2 verified end to end.

**OPEN, LIVE, pre-existing:** `create_direct_plan` and `create_secure_plan`
accept invisible-only titles (stored U+200B and U+200B+ZWJ). Not patched: needs
its own reviewed migration and an owner go.

---

## 2026-09-17 — T1: migration 058 STAGED — plan creation refuses invisible-only titles (Low)

`create_secure_plan` / `create_direct_plan` (live) stored a title of only U+200B
(or U+200B+ZWJ). 058 re-creates both verbatim from the checksum-proven live
bodies, changing ONLY the title condition to also require a non-empty title
under `clean_display_name`. Same 22023 error the client already handles; grants
kept; stored title unchanged (`clean_app_text`, 60). Needs 052 first.
Rehearsed incrementally on the 052–057 rig, 16/16: negative control first; then
ZWSP / ZWSP+ZWJ / BOM+NBSP refused on both functions; positive controls: normal
and Persian-with-ZWNJ titles still create; grants unchanged. `security` review:
bodies byte-identical apart from the condition, emoji-only titles unaffected, no
findings. Runbook: preflight row + N5b (pre-deploy, additive for the current client).

---

## 2026-09-17 — T1: C4 migration 059 STAGED — birthday correction (direction rule) + one age-gate source

- **One source for gates:** `category_age_gates()` (immutable VALUES list),
  `category_min_age()`, `spot_required_age()`; the two creation functions'
  three hardcoded CASE copies are replaced (re-created from 058's bodies). Full
  age matrix at creation (ages 16/18/20/21 × dinner/shisha/nightlife × both
  functions) identical before/after. A function, not a table (T0): values change
  only by migration.
- **`correct_birth_date`:** one correction (`member_ages.corrected_at`).
  DIRECTION rule (T0's correction to my band rule, which let 17.0→17.99 unlock
  18 the next day): younger always allowed (≥13); older only if already past the
  highest gate = greatest(max category gate, max `minimum_age` of CURATED spots;
  live max 21, values 0/18/21; custom spots excluded so a junk 99 can't block
  everyone). Otherwise `crosses_age_gate` → contact support (manual, outside the app).
- Security review adopted: **time zone.** `current_date` followed the session
  zone, which a PostgREST caller sets per request (`Prefer: timezone=`).
  **Verified on the rig before acting:** the header moved the date. The three
  gate functions now pin `Asia/Dubai`; the rig negative control (a user turning
  21 today in Dubai was refused under GMT+12) passes after. **Refused crossings
  are audited** (outcome blocked, no dates). Helpers revoked from anon/authenticated.
- **Pre-existing, not widened:** `set_birth_date` and `current_member_age` still
  use the session zone (same up-to-a-day skew; the plan-creation gate itself is
  now pinned).
- Verified 47/47 on the 052–058 rig; schema.sql builds from scratch with 059.

---

## 2026-09-17 — T1: 057 adds `plans.reopened_at` (STAGED); 049/051 now single-transaction

- `reopen_plan` sets `reopened_at = now()`. Notice rule for clients: status
  `'open'` AND `reopened_at` set. `execute_plan_command` untouched: a re-decide
  flips status to decided (notice hides), value kept as history. T0 accepted.
- 051's plans grant lists `reopened_at`, so **051 must apply after 057** (runbook
  N8 dependency + verify line; N5 verify checks the column).
- `security` review (lane/backend @ 0d50238 + diff): no Critical/High/Medium.
  Low adopted: 049/051 revoke-then-grant was only atomic in the SQL editor; both
  now `begin; … commit;`. Proven on the rig: 051 run via plain `psql -f` without
  057 errors and leaves `plans` SELECT intact; in order, grants correct.
- Rig: 057 suite 34/34 (reopen sets it; re-decide → decided/kept/notice false;
  never-decided plan patched with event_time/booking_owner → null; 051 after 057
  → member reads reopened_at, created_by_user_id still refused).
- 059: runbook N5c now requires `max(minimum_age)` of curated spots = 21 on live
  before apply (not re-read today: a live read was not permitted from this session).

---

## 2026-09-18 — T1: C3 migration 060 STAGED and PROVEN — delete my account

- **Shape (owner's calls):** storage first, confirmed by listing; one RPC
  transaction ending in `delete from auth.users`; hosted OPEN plans deleted,
  hosted DECIDED plans with another member kept read-only (creator null, host
  token row deleted); custom spots kept ownerless (FK → `set null`, the CHECK
  replaced by an INSERT-only trigger) so a shared spot no longer cascades away
  other people's votes and visits, which also removes the `winner_spot_id`
  blocker; audit row with counts only.
- **Votes/RSVPs/ratings are handled BEFORE the auth delete.** Their FK is
  `on delete set null`, so a bare auth delete would mint rows with a name and a
  participant_token_hash and no user_id — 053's claimable class. Open-plan votes
  deleted, decided-plan votes kept as 'Former member' with hash and user_id
  null, RSVPs and ratings deleted. Asserted: no new claimable rows.
- **Security review, HIGH (fixed): the old order could destroy photos for
  nothing.** Photos were deleted first; if the definer cannot remove the
  `auth.users` row the RPC rolls back, but the photos are already gone. And
  `auth.users` has RLS with no policies, so a missing privilege **removes 0 rows
  without raising** — `deleted` would have been reported for a login that still
  worked. Fixes: a probe (`p_probe`) that does the real delete inside a block,
  checks the row count and raises to roll it back, called by the route BEFORE
  any photo is touched; plus `row_count = 1` asserted on the real path.
- **Review MEDIUM (fixed):** `booking_owner` matched every name the user had
  ever used anywhere — one Sara deleting her account would wipe another Sara's
  name from shared plans, and a throwaway plan could be used to wipe someone
  else's deliberately. Now correlated per plan, and `booked is true` is left
  alone as in leave_plan. MEDIUM-LOW (fixed): the leftover-photo count keyed on
  `owner_id` while the upload policy keys on the path, so a null-owner object
  under the user's folder was invisible to the proof; now counted by either.
  The route's listing was capped at one level and 1000 entries; it paginates and
  recurses with a depth guard that throws rather than missing files. LOW: my
  "cannot deadlock" claim was wrong (hosted plans locked, then votes written in
  plans I do not host — the opposite order to delete_plan); every plans row the
  function touches is now locked in id order. `app_rate_limits` rows keyed on the
  raw uid are deleted.
- **Proof:** rig == live (7/7) then 052..059; check060 **37/37**, check060-storage
  **11/11** against a real storage-api container. Controls, not just assertions:
  auth delete raising → nothing deleted; auth delete removing 0 rows silently →
  `cannot_delete_login`; before 060 an orphaned upload is invisible to its owner
  and its delete returns `200 []`. Suites: `~/plan-ind-rehearsal-backup/rehearsal/`.

## 2026-09-18 — T1: a sentinel must be distinguishable from the failures it detects

`delete_my_account`'s probe deletes the login for real, then raises to roll that
back. It signalled with a plain `raise exception`, which is **SQLSTATE P0001 —
the same code any ordinary trigger raise produces**. The rig's rollback control
(a BEFORE DELETE trigger on auth.users that raises) was therefore caught by the
probe's own handler and reported as `ready`: the mechanism built to detect a
failed login delete was swallowing exactly that failure. Fixed with a private
SQLSTATE (`PT060`); anything else propagates.
Found by the control, not by reading the code — same lesson as the Realtime
"any refusal passes" check and the zsh gate that false-passed.

## 2026-09-18 — T1: storage.protect_delete() blocks SQL deletes on storage.objects

Reproduced on the rig against a real storage-api (v1.70.3), not claimed: a plain
`delete from storage.objects` raises *"Direct deletion from storage tables is not
allowed. Use the Storage API instead."* **No migration can ever clean up storage
objects in SQL.** Deleting a file means the Storage API with a session that
passes the bucket's delete policy. 060 is unaffected — the route deletes through
the API and the RPC only counts — and the rig's fixture cleanup only works
because `session_replication_role = replica` disables the trigger.

---

## 2026-09-18 — T1: the 053 hijack path is CLOSED by deleting the data, not by guarding it

Owner-approved live write, run by T0. All 45 legacy rows (25 votes, 17 RSVPs,
3 ratings — every one `user_id is null`, on the 6 fixture plans) deleted;
verified 0/0/0 after, `plans` 6 and `spots` 82 untouched. Those three tables
were legacy-only, so nothing owned was lost, and live had 0 permanent accounts.
Every row written since 043 carries a `user_id`, so there is nothing left to
claim by `participant_token_hash`.
**The judgement worth keeping: deleting the data beat guarding it.** The planned
fix was migration 053 — rewriting the three core voting RPCs, with its own
rehearsal, while T2 was re-walking that loop. One statement over the owner's own
test data removed the exposure completely instead of adding a guard around it.
Ask what the data is before writing code to protect it.
What remains of 053 is only the `for key share` race fix (the accepted races
documented in 056 and 057): correctness, queued, not a launch blocker.
Side effect recorded in the runbook §7 so nobody reads it as a regression: the
six fixture plans now render with no votes.

## 2026-09-18 — T1: photo pre-apply gate (1c1ced3), proven both ways

`scripts/check-spot-photo-urls.sh <migration.sql>` curls every `spot-photos` URL
in a migration and prints ok/BLOCK. **It asserts the content type, not just the
status:** a missing object in a public Supabase bucket answers 400 with a JSON
body, and "it responded" is not the question. Proven against live both ways —
039's six return `image/jpeg` (ok), a fabricated key returns 400 (BLOCK, exit 1).
No key needed; the bucket is public. This is the check 039 was originally held
for. It also confirms live's object keys are hyphen-stripped, which is why 046
must be written against the keys that actually land, never the filenames sent.

## 2026-09-18 — T0: PRODUCTION IS LIVE — https://plan-ind.vercel.app

Deployed with the Vercel CLI (`vercel --prod --yes --scope safebox`) after the
MCP route dead-ended: `list_teams` kept returning empty and project fetch 403'd
even once the owner had granted safebox scope, because **the token was minted
before the grant**. A stale token does not look expired, it looks unauthorised —
re-mint before debugging permissions.

Deployment `plan-ird95gwpa-safebox.vercel.app`, aliased to
**`plan-ind.vercel.app`**. The deployment URL itself 302s (protection is on);
the production alias is public, which is what the owner asked for — the link
goes on a CV.

Verified **on the deployed URL**, not locally, and re-verified before closing:
`/`, `/demo`, `/login`, `/privacy`, `/terms` all 200; `/api/health` returns
`{"status":"ok"}`, which is a real database read, not a static string; the legal
pages render `Aryan Sajiv` / `aryansajiv2@gmail.com` / `Dubai, United Arab
Emirates`. `NEXT_PUBLIC_TURNSTILE_SITE_KEY` was confirmed **inside the built
chunk** (`/_next/static/chunks/app/login/page-*.js`) rather than by reading the
Vercel env list — a `NEXT_PUBLIC_*` var that exists but was set after the last
build is absent from the bundle and present in the dashboard at the same time.

Eight migrations went live the same day, each owner-approved, each verified by
catalog query before the next: 052, 054, 055, 056, 057, 059 (feature half), 060,
plus 053 closed by deleting data. Ledger rows above corrected **and the
filenames proven against `supabase/` on disk** — six of the names in the first
draft of those rows were wrong, which is precisely how this ledger has been
wrong three times before.

### Still open, in the order they should be done

1. **Turnstile hostname list** — owner-only, and it is a hard gate: a production
   build refuses sign-in without a captcha, and the widget refuses to render on
   a hostname it does not list. `plan-ind.vercel.app` must be added; keep
   `localhost`. The **secret** key belongs in Supabase Auth → Attack Protection
   → CAPTCHA and nowhere else — never Vercel, never the repo.
2. **049 + 051** — the client deploy was their gate and it has happened.
   Confirmed still pending: `authenticated` can still SELECT `votes.user_id`.
3. **End-to-end sign-in on the live URL** — never done. Everything verified so
   far is signed-out. This is Phase 4's real acceptance test and it cannot run
   until (1).
4. **058, and 059's age-gate consolidation** — from the file, by a backend
   session, never retyped.
5. **046** — blocked on the owner uploading 13 files.

### Sessions closed

All four worktrees verified clean and every lane branch merged into
`ai-engineering` before shutdown. T3's last uncommitted change (Realtime
fan-out instrumentation, `a8fdee8`) was committed and merged rather than lost —
an uncommitted tree was wiped here once, so "clean" is checked, not assumed.

## 2026-09-24 — Lead session: audit, docs consolidation

Fresh cloud session. **`main` is 504 commits behind `ai-engineering`**, and
production runs `d536b6f`, which is not on GitHub (two unpushed local commits,
including "Cards say why this place, not just what it is"). Work continues on
`claude/jolly-hypatia-hj9vhp` (branched from `ai-engineering` 5044920);
nothing is pushed to `main`/`ai-engineering` until the owner pushes, because a
push there may deploy over production.

Three independent audits (code health, security, product/UX) ran against
5044920. Findings are queued in `PRIORITIES.md`. The one HIGH, verified by hand:
`cast_plan_vote` keys a vote on a caller-chosen participant hash, so one
session can cast unlimited votes.

Docs consolidated: 16 root docs → 5 (`CLAUDE.md`, `AGENTS.md`, `README.md`,
`PRIORITIES.md`, `worklog.md`); reference docs moved to `docs/`, history to
`docs/archive/`; `graphify-out/` (2.2 MB, two weeks stale, and the root
`CLAUDE.md` told every session to navigate by it) deleted and ignored; README
rewritten from create-next-app boilerplate; stale v1 claims removed from agent
briefs. Sandbox cannot reach Supabase or the live URL (network policy).

## 2026-09-24 — backend: migration 061 STAGED (unapplied) + two route/SSRF fixes

`supabase/migration-061-vote-integrity-and-guest-limits.sql` is **written, NOT
applied anywhere** (live DB unreachable from this session). It makes the auth
user the ballot key (unique `votes(plan_id,user_id,phase,pool_number)`,
`rsvps(plan_id,user_id)`, `ratings(plan_id,user_id)`, partial on user_id not
null) so one session can no longer mint hashes/names for extra votes; it
**first deletes duplicates, keeping the latest row per key**. `cast_plan_vote`
now refuses after `plans.deadline`; names go through `clean_display_name`;
guests cannot upload to `visit-photos`; `visit_photos` rows/files need a
session. Mirrored at the end of `schema.sql`. App: `/api/smart-search` refuses
guest sessions like `/api/plans`; `safeFetch` checks every resolved address and
pins the connect to it; `ip-guard` covers NAT64, 6to4, IPv4-compatible,
hex-mapped, 192.0.0.0/24, 198.18.0.0/15. Apply 061 only with owner approval,
then verify by catalog probe (`pg_indexes` for the three `*_user*_key` indexes).

## 2026-09-24 — backend: C1 profile once per account, C2 curated-catalogue cache

No schema change. **C1:** `/home` reads `people` by `auth_user_id` first
(`lib/own-profile.ts`) and calls `ensure_authenticated_profile` only when no
row exists; `AuthProfileBridge` now caches the server-resolved profile with no
network (RPC fallback only if the server got none). **C2:** `lib/spots/catalogue.ts`
wraps curated reads in `unstable_cache` (1h, tag `spots:curated`, key includes
the deployment id) through a sessionless anon client, so only
`source='curated'` rows are ever cached; age/budget/been filters still run per
request in `dealSpotIds`; `/home` Discover merges cached curated with a live
non-curated read. Invalidation: a deploy or TTL; no revalidate route by
design. Measured (prod build, stub Supabase counting requests, warm cache):
landing 1→0, `/home` server 13→12 (+ browser 2→0), deal 6→5 round trips.

## 2026-09-24 — backend: Google Places pipeline built, fixture-proven (no key yet)

`npm run places:backfill` (dry-run by default, never writes a DB): Text Search
(New) per curated spot with a pinned Enterprise field mask, name-F1 +
distance matcher (`high` only when name and the spot's own pin agree within
300 m, and no rival branch), venue `og:image` via new `safeFetchImage`
(SSRF-pinned, 5 MB refuse-not-truncate, magic-byte sniff) → review file →
`--write-sql` (offline) emits staged ids/photos migrations. Terms decision:
only `place_id` stored; Google photos via `GET /api/spots/{id}/photo`
(short-lived `photoUri` + attributions, `no-store`, quota-capped). Cost: 82
requests, $0 in free tier / $2.87 worst case. Proven with fixtures + loopback
mock server and PG16; the live `og:image` fetch was not exercisable from this
sandbox (egress 403). Owner runbook: end of `docs/PLACES_INGESTION_SCOPE.md`.
UI still has to call the photo route and render attributions (frontend lane).

## 2026-09-25 — backend: migration 064 STAGED — plan participants need an account

Owner decision: joining or voting on a plan requires a permanent account
(email OTP or Google). `supabase/migration-064-signed-in-participants.sql`
(written, NOT applied) reuses 020's `is_permanent_user()`: the six participant
RPCs raise 42501 "Sign in to ..." for anonymous sessions, and every
plan_access-scoped read policy (plans, plan_spots, votes, rsvps, ratings,
plan_access, the plan branch of spots, plan presence) requires it too. Guest
rows are kept and inert; a guest upgraded in place (same uid) regains access.
`enforce_plan_membership` is untouched so a guest can still delete their
account. Mirrored at the end of `schema.sql`; no type change. Proven on PG16
(applied twice; anon claim/vote/rsvp/leave refused, anon member reads 0 rows
where it read 1 before; permanent claim → vote → read works); `test:db` 6/6,
fixtures needed no change (no `is_anonymous` claim = permanent).

## 2026-09-25 — backend: migration 065 STAGED — spots in plans can't be deleted (C5)

An owner deleting a custom spot cascaded it (and its votes) out of other
people's plans and visit logs. 065 refuses that at the table (row trigger, all
paths); way out is the existing `visibility = 'private'`, which plan members
still read through `plan_spots`. No client deletes spots today (no UI; only a
direct PostgREST call). Realtime: DELETE events skip RLS and carry the PK only;
`plan_spots`' PK includes `plan_id` (a join capability). After 065 the only
`plan_spots` DELETEs come from plan deletion, whose id is dead on commit;
votes/rsvps/ratings DELETEs carry only their own row `id`.

## 2026-09-26 — Lead session: hand-off (read this first)

**Branches.** `main` = `claude/jolly-hypatia-hj9vhp` = everything below;
`vercel.json` stops `main` auto-deploying (owner: `main` is truth, not live
yet). Production still runs `d536b6f` (2026-09-20, CLI deploy from the owner's
laptop, **not on GitHub**). Its only unique content: a `components/Turnstile.tsx`
fix for a challenge that never paints (seen live on `/login`) and a lazy
`lib/supabase.ts` client; its card-reason change is superseded by the "Why
this?" chips. When the owner pushes `ai-engineering`, merge it into `main`
(expect conflicts in `worklog.md`, `PRIORITIES.md`, `OptionCard.tsx`,
`globals.css` → now `app/styles/*`). If it never arrives, re-implement the
Turnstile timeout. Merged `lane/*` branches still exist (branch deletion needs
the owner).

**Next session, in order.**
1. If the owner has connected the Supabase connector (or set
   `SUPABASE_ACCESS_TOKEN` + allowed `api.supabase.com`/`*.supabase.co`),
   apply the approved migrations in order **049 → 051 → 061 → 062 → 063 → 064
   → 065**, one at a time, verifying each by catalog query and recording it in
   the ledger above. Count/back up votes/rsvps/ratings before 061 (it dedupes).
   064 must never be live while production still runs the old client (it
   breaks guest share links): apply 064 only together with deploying `main`.
2. Owner go-live: remove the `main: false` line from `vercel.json`, deploy
   `main` to production, verify on the live URL (`docs/DEPLOYMENT.md`): sign
   up, create, share, vote, decide. Turnstile hostname + secret must be done
   first or sign-in is impossible.
3. With the Places key: runbook at the end of `docs/PLACES_INGESTION_SCOPE.md`,
   then B3/B6 in `PRIORITIES.md` (photo fallback UI + full-bleed winner).

**This sandbox, as found.** Outbound network allows npm/GitHub/googleapis
but blocks `*.supabase.co`, `plan-ind.vercel.app`, `api.open-meteo.com`. Docker
works: the local Supabase stack + browser E2E recipe is in `tests/README.md`
(`PW_CHROMIUM_PATH=/opt/pw-browsers/chromium-1194/chrome-linux/chrome`,
chromium + "Mobile Chrome" only). Without Docker, plain Postgres 16 + 
`tests/supabase-shim.sql` + `schema.sql` runs `test:db` and proves migrations
(apply each twice). Vercel MCP can read deployments/env names but its file
reader truncates large files. Never `pkill -f` a pattern that can match your
own shell.

**Verified at hand-off (06fddbe+):** unit 250/250; `test:db` 12/12; E2E
chromium 91/0, Mobile Chrome 92/0 (33 skips: visual baselines not generated +
one mobile-only check); CI green on every branch push; lint/typecheck/build
clean. Every change this session had an independent `security` review; all
findings fixed or recorded (accepted: a `delete_my_account` race that rolls
back safely; moodboard `visibility` values are stored but unused).

**Owner decisions recorded:** sign in from the start (064); all staged
migrations approved; `main` is truth but not production.

## 2026-09-26 — Lead: `ai-engineering` merged into `main`; 049/051 were already live

The 9 commits production runs (`d536b6f`, `ed5f1d0`) were on the owner's laptop
and are now pushed and merged. Kept: the Turnstile no-paint timeout
(`components/Turnstile.tsx`), the option-card layout fix (identity-only category
chip that truncates, "leading" on its own line, action row pinned with
`mt-auto`), `/demo` in the layout suite, the eslint ignores for installed
skills. Dropped as superseded by `main`: the anonymous-guest path in
`lib/supabase.ts` and the plan page (sign-in-first), the card's reason chips
(`dealReasons` chips), tracked `graphify-out/`.

Facts that only existed on that branch: 049 and 051 were applied live on
2026-09-19 (ledger fixed); the owner added `plan-ind.vercel.app` to the
Turnstile hostnames on 2026-09-20; Turnstile is **not enforced server-side**
(live anonymous sign-in succeeds with no captcha token, so the Supabase secret
is not set). Live Auth settings 2026-09-26: `google: false`, `email: true`,
`anonymous_users: true`.

## 2026-09-26 — Lead: 061, 062, 063, 065 applied live; 064 held for go-live

Applied one at a time via Supabase MCP from the files, each verified by catalog
probe (ledger rows above). 061's dedupe removed nothing (3 votes, 0 rsvps, 0
ratings live). 064 is the only staged migration left; it ships with the `main`
deploy. Independent `security` review of the live catalog running.

## 2026-09-26 — Lead: skills and plugins for this repo

The design set kept by hygiene pass 5 had been living only in a stale worktree,
so no session had it. Installed at user level (every worktree sees them, ~150
tokens total): `emil-design-eng`, `review-animations`, `design-taste-frontend`;
routing rule in `AGENTS.md`. The other 32 skills in that pack (image gen,
slides, mobile, brand) stay out. `.claude/settings.json` turns off, for this
project only, plugins it doesn't use or already duplicates: vercel (~6k tokens
a session with its start-up hook; the `vercel` CLI covers deploys), feature-dev,
code-simplifier, superdesign, claude-code-setup, skill-creator, ralph-loop,
commit-commands. Kept: supabase, superpowers, pr-review-toolkit, ponytail,
playwright, context7, typescript-lsp, frontend-design, security-guidance,
claude-md-management, code-review, github. Re-enable any by deleting its line.


## 2026-09-26 — Platform lane: merge gate for 4c7a320 passed

E2E on a local stack (own project id, prod build), chromium + Mobile Chrome
**213 passed / 0 failed** (33 skips: visual baselines not generated + one
mobile-only check). A one-off 521–559px sweep on `/demo` and signed-in `/home`
found no horizontal overflow, so the old nav bug is gone without porting its
fix. Option-card Select buttons share one baseline at ≥768px; in the narrow
one-card carousel the "leading" card is 6px taller (cosmetic).

## 2026-09-26 — Lead: security review of today's live state

Independent `security` review of 061/062/063/065 live with 064 not, plus merge
4c7a320: no new High/Medium. Lead ran the catalog checks the reviewer could
not: every security-definer function's anon/authenticated grant matches its
file; all seven visit-photo policies are `{authenticated}`. Open until
cutover (both pre-existing, both close when anonymous sign-ins are turned off
after the deploy): extra ballots via free guest sessions on a shared link, and
guests draining the global Luna quota (300/day). Ordering trap recorded in
PRIORITIES O2/O4: the Turnstile secret must be set AFTER `main` deploys.


## 2026-09-26 — Frontend + platform lanes merged; README; one dev server

- **B6 (partial):** the decided screen shows the faces and names of who picked
  the winner in the final (`pickedBy`, no "of N": the roster is a lower bound).
  Sharing was already complete. `DecidedPlan.tsx` 473 → 233 lines
  (`components/vote/{WhosIn,Booking,Rating}Section.tsx`, pure move).
- **Landing / demo polish:** hero deck shows a real venue photo with its
  licence credit; `/demo`'s wall uses the cached curated catalogue (it showed
  an empty state to every visitor); secondary CTA is "See a sample vote".
- **Context hygiene (platform lane):** agent docs −2.9k tokens, directory
  `CLAUDE.md` −0.6k; false rules removed (021 "unapplied", "share link dead",
  old votes key, "deadline unenforced"); dead npm aliases dropped;
  `supabase/APPLY_RUNBOOK.md` (a second, orphaned ledger) archived.
- **Go-live compatibility sweep** (workflow, 4 finders + skeptics): 146 Supabase
  call sites in `main` checked against the live catalog, 0 mismatches.
- **README** rewritten in the owner's voice (no jargon, no dashes).
- **One dev server:** `:3000` serves `main` against the local stack
  `plan-ind-frontend` (127.0.0.1:55021), reloaded from `schema.sql` + seeds +
  039 locally. The stale `:3000` from `~/plan-ind-frontend` pointed at
  production and was stopped.
- **C6 done:** CI `test-e2e` runs on every push against the job's own local
  stack (no production secrets), chromium + Mobile Chrome 213/0 (33 skips) in
  1.9 min. Firefox left out until it has ever run green.
- **C4 paused:** needs a production schema dump (DB password) and a
  `migration repair` on live; owner call.

- **README media** (`docs/media/`): hero, deal, vote, winner at 1440x900 and
  `flow.gif` (960 wide, 1.3 MB), captured from `/demo` routes on the local
  stack. Wired into the README.

## 2026-09-26 — Platform lane: scale re-measure on `main` (a590ee2)

Local stack, 3 reps per point after warm-up. **Vote burst:** n=200 p50
112–151 / p99 211–241 ms, 0 errors; n=250 6–8% errors. The knee is the local
Kong gateway (512 worker_connections ≈ 256 in flight), not the app: PostgREST
direct took 1000/1000 clean, and a vote costs 0.6 ms of DB time.
**spot-deal:** n=50 p50 431–520 ms clean; n=100 p50 915–970 ms (was 2131 ms
before the C2 cache); n=200 1.3–1.8 s with 25–55% errors. Latency is one Node
process at ~7 ms CPU per request; errors are the same Kong cap. DB side:
`valid_control_secret`'s bcrypt is ~93% of the route's DB time (6.4 ms
uncontended, ~20 ms loaded).
Found and approved: (A) 8 API routes answer a failed `getUser()` (network)
with 401 "Sign in", a silent-failure bug; fix is a shared helper returning 503.
(B) swap bcrypt for a sha256 compare (the secret is 256-bit random, so bcrypt's
slowness buys nothing), backward compatible, benchmarked paired-alternating;
live apply needs the owner.
- **Auth outage ≠ signed out (7e70d36, 9fdcfea):** `sessionUser()` in
  `lib/auth.ts` returns user | "signed-out" | "unavailable"; all 8 API routes
  answer an auth-service failure with 503 "couldn't check your sign-in", not
  401 "Sign in". Only a missing session or a GoTrue 4xx is signed-out (a 5xx
  with a JSON body was not, fixed on merge). Local deal n=200 ×3: 401s under
  load 249 → 0; signed-out callers still get 401. Pages (`getCurrentUser`)
  still redirect on an outage: handed to the frontend lane.
- **UI states pass (frontend lane, b0a3738):** every core screen tested with
  real failures on the local stack (REST container stopped by id, expired
  deadline, plan deleted mid-vote, quota hit). Fixed: an outage no longer
  reads as "no date of birth" (`readMemberAge` throws; `memberAge` still fails
  closed for age gates) or as signed out (`getCurrentUser` on `sessionUser`);
  a failed deal shows the server's reason, not "raise your budget"; an unsaved
  vote/RSVP/rating is rolled back instead of shown as saved; the plan notice is
  sticky beside the control that failed. Open: duplicate React key on the
  voter's own face; host controls tied to one device (PRIORITIES B7).
- **066 staged (9ab07ae):** control secret checked by sha256 (256-bit random
  secret, so bcrypt's cost buys nothing). Paired A/B on one local stack,
  switching only the row: quota RPC DB time 4.0 → 0.45 ms (n=1, 12/12),
  15.5 → 1.15 ms (n=100, 6/6), 22.1 → 0.96 ms (n=200, 6/6); local p50 flat
  uncontended, −10–12% loaded (4/6, weak: Node is the local bottleneck).
  Found: most local DB CPU in a deal burst is GoTrue opening ~5 Postgres
  sessions per `getUser()`; `getClaims()` in routes would remove it but lets a
  revoked token work until expiry and needs ES256 in production (owner Q).
- **Owner: scale target is tens of concurrent users (CV demo).** Headroom is
  ample (vote 200 clean, deal 50 clean). Scalability work is fixed only when
  it is correctness in disguise or near-free; `getClaims()` in routes dropped;
  066 optional.

- **Frontend lane (88d8acf):** a failed vote/RSVP/rating reverts at once;
  own votes match by account name (064 made the account the voter), fixing
  "my vote isn't mine on a second device" and the duplicate React key; vote
  page 432 → 295 lines (pure move); sticky notice pins (shell overflow-clip).
  Gap for the B7 batch: `votes` has no per-plan name uniqueness (rsvps and
  ratings do), so two accounts with one display name could each see the
  other's vote as theirs; `cast_plan_vote` should refuse a name in use, as
  `set_plan_rsvp` does. Proposal logged: browser Supabase client has no
  request timeout (`AbortSignal.timeout` in `lib/supabase.ts`).
- **C7 + 066 fixes (98e5481):** visual baselines are Linux-only, generated by a
  CI dispatch (`gh workflow run ci.yml --ref <branch> -f update_visual=true`);
  24 baselines, E2E in CI 237 passed / 1 skip (was 33 skips), stable on
  re-run; a missing baseline fails. 066: an empty/null/>256-char secret never
  verifies, guarded row-switch runbook, one-way order, table revoke. test:db 17/17.

## 2026-09-26 — Lead: security + scalability review of `main`

Workflow: 6 area reviewers (4 security, 2 scalability) + a skeptic per
finding + a coverage critic, local stack only. **23 confirmed, 7 refuted;
0 critical, 1 high** (deadline auto-pick skips the final round and picks by
lowest uuid). Medium: participant-hash squat locks a member out of RSVP/rating;
open redirect via dot-segment `next`; community custom spots can carry any
link/photo; Realtime never resyncs after reconnect; plus critic: no per-user
visit-photo quota. Triage and lanes in PRIORITIES "In flight". Scale-only items
recorded, not built (owner's target: tens of users).
- **Review batch, client (frontend lane, merged):** host controls follow
  `am_plan_host` (067) on any device, falling back to the device token until
  067 is applied; the command route takes an optional host token; the
  deadline effect never decides in the tick it advanced (R1); every Realtime
  (re)subscribe re-reads the plan and its rows (R5); sign-out clears per-plan
  localStorage (R14); custom places never show an email prefix (R15);
  browser requests bounded at 15 s, photo uploads exempt; 067's age refusals
  get their own screens.
- **Review batch, server (subagent, 39a77d2):** `safeNextPath` refuses dot
  segments that collapse into `//host` (R3); a model refusal is its own 422,
  never "try again" (R16); the proxy treats an auth outage as unknown, not
  signed out (R22) and no longer runs on `/api/*` (R23, each route
  authenticates and refreshes cookies itself); `/api/weather` needs a
  signed-in account and is `Cache-Control: private` (R12). Unit 259/259, each
  test fails without its fix. **Not built, recorded:** R10 (an attacker can
  burn a known email's OTP limit until 00:00 UTC): an app-side Turnstile check
  would consume the single-use token Supabase's own captcha needs, so Supabase
  stays the one verifier; revisit by keying the limit on email + IP. C2
  (forwarding the client IP to GoTrue) needs a secret API key, which this repo
  deliberately never holds.

## 2026-09-26 — Lead: security review of the fix batch

Second workflow (SQL + TS reviewers, skeptic per finding, local stack): every
original fix confirmed closed (R1 decide half, R2/R13, R4, R6 for new joins,
R8, R9, R14, R18, B7). 9 residuals, no High, all fixable while 067/068 are
unapplied: F1 (medium) upload cap still 1.6 GB per account → byte ceiling;
F2 claim-first name squat → server takes the caller's own display name;
F3 under-age members from before 067 keep rights → one-off cleanup; F4
advance ties by uuid; F5 advance/decide not idempotent across two host
devices; F6 `am_plan_host` must be null for creator-less plans (platform lane);
F7/F8 client timing edge cases (frontend lane); F9 `safeNextPath` threw on
`//[` (fixed, ab8932c).
- **Live re-verify on the local stack (066–068 applied), frontend lane:** host
  controls with no device token via `am_plan_host` ok; Realtime rejoin resync
  ok (stage caught up 7 s after the socket returned, no reload); both age
  refusals render at 375/768/1280/1440; sign-out cleared 9 → 0 per-plan keys.
- **Incident (platform lane, local only):** a lane `supabase start` failed on
  a port held by another local project (skillverse), the error was hidden by
  truncated output, and `schema.sql` + test:db ran against skillverse's local
  DB (plan-ind objects added; its own data untouched). Owner informed; cleanup
  is the owner's call. Rule since: throwaway Homebrew Postgres for test:db,
  and confirm the port's container by name before any psql.
- **F7/F8 (frontend lane):** auto-decide is held back only when the server gave the
  final no time; `usePlanData` hands out a `setPlan` that bumps the plan
  sequence on every write, so any fresher write discards an in-flight resync.

## 2026-09-26 (evening) — CHECKPOINT: paused by the owner (read this first)

**State of `main`:** 41c8081 plus docs. Green: unit 260/260, test:db 40/40,
CI E2E 237 passed / 1 skip with 24 visual baselines, lint/typecheck/check:schema
clean. Production still runs the old client (`d536b6f`); `vercel.json` keeps
`main` from auto-deploying.

**Live DB:** through 065 except 064. **Staged, ship at go-live:** 064, 067
(host = creator account on any device; age-gated joining; one name per ballot
from the caller's profile; fair, idempotent advance/decide), 068 (custom spots
carry no links/photos; friends-photo policy; 065's missing index; 500 MB /
200-file upload cap per account). 066 optional (control secret by sha256; its
guarded runbook is in the file). All of 064–068 are applied on the LOCAL
stack. **Go-live = `docs/DEPLOYMENT.md` "Go-live checklist"**, in order.

**Done today:** stranded `ai-engineering` commits merged; 049/051 found live;
061/062/063/065 applied; README rewritten in the owner's voice with a demo
video (GitHub attachment) and screenshots; two full reviews (security +
scalability, then the fix batch), every finding fixed or recorded; states
pass (outage ≠ empty ≠ signed out); auth outage → 503; visual baselines from
CI; E2E in CI; context trimmed (plugins, agent docs, skills); owner's
production standards in the `house-rules` skill.

**In flight when paused:**
- **Confirmation pass on F1–F6: F3, F4, F5, F6 closed; two still open, both in
  unapplied 067/068, so FIRST JOB ON RESUME (platform lane), before go-live:**
  - F1 (medium): the upload cap is checked only in Storage's RLS probe, which
    runs before the upload; the real row is written later as superuser, so a
    burst of parallel uploads by one account passes (125 × 8 MB ≈ 1 GB).
    Fix: a BEFORE INSERT/UPDATE trigger on `storage.objects` for visit-photos
    with a per-owner advisory lock (first confirm the hosted role may create
    triggers there), else lower the bucket's `file_size_limit`; add the orphan
    purge; correct the 068 comment.
  - F2 (low): a member can still squat a friend's display name by renaming
    their own profile, voting, and renaming back; the victim is then refused
    and can't fix it at the name gate (the server ignores the typed name).
    Better shape: identity by account only (drop the name-in-use refusal;
    one ballot per account is already enforced by `votes_user_round_key`).
    Catch: the client finds "mine" by name because `user_id` is not readable
    (049), so it needs a small `my_rows(plan_id)`-style RPC, and
    `use-voter-name.ts` should match the server's 40-char name cap.
  Details: `~/plan-ind-review-findings.md` (local only).
- **B8 landing redesign** (frontend lane, `lane/frontend-a` @ d4f4288, WIP,
  not merged). Done: `HomeHero` extracted (HomeExperience 440 → 364), hero
  deck replaced by `LiveVoteLoop` (real OptionCards replaying the sample
  round, paused offscreen, settled under reduced motion), CTAs "Start a plan"
  / "Try the demo". Left: `LandingNav` (anchors, Dubai clock, Start a plan),
  How it works strip, 18-tile wall with category codes, counts line, footer,
  delete unused `components/kokonutui/card-stack.tsx`, review-animations,
  1280/768/390 pass, before/after shots (1440 "before" captured). Note:
  `/demo` shares HomeHero so it shows the loop too; hero cards are tight at
  ~175 px (Select chip hidden in the embed; narrow widths unchecked).
- The one dev server was stopped at pause. Restart, serving `main` against the
  local stack (never `.env.local`, which is production):
  `NEXT_PUBLIC_SUPABASE_URL=http://127.0.0.1:55021 NEXT_PUBLIC_SUPABASE_ANON_KEY=<CLI demo anon key>
  NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY=<same> SECURITY_CONTROL_SECRET=local-secret npx next dev -p 3000`
  (local stack = docker `supabase_*_plan-ind-frontend`, ports 55021/55022).

**Team setup:** lead session plus two peers, each in its own worktree:
frontend lane `../plan-ind-A` on `lane/frontend-a`, platform lane
`../plan-ind-B` on `lane/platform`. Lanes push their branch; only the lead
merges `main`. One dev server, one browser, exact docker ids, throwaway
Homebrew Postgres for test:db.

**Waiting on the owner:** say "go live"; enable the Google provider; the
Google Places key (the biggest visual lever: 6/82 venues have photos); DB
password or `supabase login` for C4; JWT key type (Settings → JWT Keys);
README author line and licence; skillverse local DB cleanup (a lane loaded
plan-ind's schema into it by mistake; its own data untouched).

**Local-only, not in git (the repo is public):** full review findings with
attack scenarios at `~/plan-ind-review-findings.md`; delete it once 067/068
are live.
- **F2 client (frontend lane, cherry-picked):** own votes/RSVP/rating found by
  row id from `my_plan_rows` (name match only as a pre-migration fallback);
  the voter name is always the profile's (40 chars); NameGate removed.
- **F1/F2 reworked (platform lane, a7c6d26):** the visit-photos cap is a
  BEFORE INSERT/UPDATE trigger on `storage.objects` (per-owner advisory lock,
  200 files / 500 MB) that also holds on Storage's superuser landing write;
  the restrictive storage policy was removed because hosted projects refuse
  CREATE POLICY on `storage.objects` without ownership (a cutover risk), while
  TRIGGER is granted to `postgres`. No SQL orphan purge: deleting the row
  leaves the S3 file billed and would free quota. Identity is the account
  only: name refusals and the voter_name unique keys dropped;
  `my_plan_rows(uuid)` gives the client its own row ids. test:db 43/43, CI
  green. Both applied on the local stack; re-confirmation running.
- **F1/F2 re-confirmed closed:** a two-session probe showed the advisory lock
  serialises Storage's superuser landing writes; the 201st file and
  500 MB + 1 byte are refused; `create or replace trigger` works as the
  non-owner `postgres`. Identity is by account; `my_plan_rows` returns only
  the caller's rows. Two Low follow-ups queued: the visit-photos folder check
  (enforced in the trigger, not a policy) and name-grouped seats/booking-owner
  now that names repeat. **Go-live is no longer blocked by the review.**
- **P2 + P4 + follow-ups merged (06e86d6):** members move through every pool
  round without the host (a guest picks in all 3; new E2E); 069 staged with
  `expire_plan` and the booking-owner side table; 068's trigger keeps visit
  photos in their owner's folder. Gate: unit 260, test:db 52, build ok, CI
  green. Both lanes stopped at the owner's usage limit; their queues are in
  PRIORITIES and `docs/ROADMAP.md`.

- **P4 client + seats (587d9d8, 4c2e0b3):** every member's device calls
  `expire_plan` on load and at the deadline (verified live: with the host's tab
  closed, a member's device moved an expired plan to the final); cards lock past
  the deadline; seats are per person (participant hash), so repeated names
  never merge; the photo cap is stated plainly.
- **P11 (65ba0aa):** rating opens after the outing; deciding no longer logs a
  visit (client half queued); unrate removes its own photo-less visit so
  reopen is never blocked by a fake one.
- **B8 landing (cda1af2) + baselines:** app-tab nav linking into `/demo?view=`,
  Dubai clock, "Start a plan"; the tap-to-fan deck hero with photographed
  spots first; How it works with a live sample vote; an 18-tile wall with
  category codes; real counts; a footer. Polished with the `impeccable`
  skill; 8 visual baselines regenerated by CI dispatch.
- **seat_key (069):** one member-readable seat per account per plan
  (md5 of plan + user), so two devices are one seat. test:db 56/56.
- **P11 client + P3:** rating shows only after the outing; deciding never
  logs a visit; unrate removes it. `/home` has a "Your plans" rail with each
  plan's state in Dubai time, and an honest error state.
- **P15 approved:** cancelling a decided plan = deleting it when the outing
  didn't happen (no ratings or visits), allowed even when booked.
- **P7:** signed-out composer controls say "Sign in to …" before any work;
  the draft survives sign-in (sessionStorage → prefill on /home); smart search
  hidden when the server has no model key, key checked before the quota.
- **P9:** vote cards and the winner link to place details; Back returns to
  the plan (explicit `from`, server-rendered); signed-out visitors get "Plan a
  night here".

## 2026-09-27 — Lead: venue research; the live catalogue lists closed places

Research workflow (8 batches + metro list, a fact-checker per batch, merge
with nearest-station math) wrote `data/venue-facts.json`: all 82 curated
venues, 66 metro/tram stations; 78 addresses, 65 coordinates, ~21–25 venues
each with a sourced licence/dress/parking/reservation fact, 27 within a
15-min walk of a station. Sources are venue sites, Visit Dubai, Time Out,
What's On; never Google content; unknowns null. **Found: 4 permanently closed
venues still dealt live** (SKY2.0, Terra Solis, Anantara World Islands, O
Beach), 4 temporarily closed (Museum of the Future, Twiggy, Dubai Safari
Park, Hatta Dome Park), 2 moved (Cove Beach → JBR, Iris → Dubai Harbour).
Migration 070 "catalogue truth" briefed to the platform lane; the facts UI
(P16–P20) to the frontend lane. The owner should spot-check a sample.
- **P12:** direct-plan form has no dead budget/radius controls; submit recovers
  from network errors; search matches name/area/cuisine on a sanitised query,
  with a real error state and 12 curated tiles before typing.
- **P5 + P15 (platform lane):** a failed deal read is a 503 "Couldn't deal places
  right now", never "raise your budget"; the host can cancel (delete) a decided
  plan until someone rates or logs a visit, even when booked. test:db 59/59.
- **P13:** Discover shows what RLS allows (curated + community + own), a
  failed search says so, all category chips show; collection, photo and
  saved-link failures each have their own message. Note: community custom
  spots from other accounts are now visible in Discover (068 caps their text
  and forbids links/photos).
- **P14:** Settings block at the top of Profile (name, emoji, birthday
  correction, sign out, delete account with a typed DELETE); onboarding asks
  "What should friends call you?"; the header avatar shows the chosen emoji.
  Phase 1 of the roadmap is complete except P6/P8 (platform lane).
- **P16:** a "Get there" row (Drive, Metro, Walk, Apple Maps, Uber) on the place
  page and the winner, from the viewer's own device location; drive estimates
  say "in rush hour" only in Dubai rush windows.
- **070 merged (976e0c5):** closed venues never reach a deal; facts columns
  filled from the sourced research. Queued: 071 DB guard on plan creation;
  closure filters in DirectPlanSearch/Discover/action-search-bar (frontend).
  Owner calls: Iris's shisha category is unsupported; Scoopi Cafe and Garage
  Dubai are unverified (retire?).

- **P17 + baselines:** nearest metro and a walk estimate (stored 070 value
  first, computed for custom spots); visual baselines regenerated after the
  P13/P14 composer changes (a dispatch run is cancelled by any later push to
  `main`, so hold pushes until it finishes).

## 2026-09-27 — Lead: security review of Phase 1 (a7c6d26..HEAD)

2 reviewers + skeptics, local stack only: grants, locking, leaks, sanitiser,
redirects and account deletion all clean. 4 confirmed, all fixed before
go-live: **medium**, the visits insert policy lets anyone attach a visit to
any plan_id, which blocks the host from cancelling or reopening (proven
locally); low, unrate_plan deletes visits with user content; low, pre-069
booking claims not backfilled into plan_booking_owners; low, delete_plan's
`already_happened` unmapped in the command route (500). Plus: the P15 cancel
control has no UI yet.
- **P18:** "You're coming from" on the vote screen (device-only, rounded to
  ~100 m); cards show the voter's own km, drive estimate and metro walk; six
  more origins incl. Sharjah; metro prefers the 070 columns.
- **P15 UI:** "Cancel this plan" on a decided plan (hidden once rated; the
  server refuses after a logged visit with its own message); the command route
  maps `already_happened` to 409.
- **069 security fixes + 071 (merged):** a stranger can no longer block
  cancel/reopen with a fake visit; new plans refuse closed places. test:db 67/67.

- **Re-confirmation (visits fix + 071): both closed.** Every insert path for a
  plan visit refused for strangers and before the outing; 071 not bypassable,
  Dubai midnight boundary verified. Low follow-up queued: only members who
  joined before `decided_at` count toward `already_happened`.
- **P20:** "Know before you go" on the place page and decided screen (only
  facts that exist, each with its source, "Checked <month>"); "Reopens <date>"
  on place, vote cards and decided; closure filters in every curated search.
  **Phase 2 (never ask a friend) done** except P21-P24.
- **P23 + P6 client:** plan time is a Dubai-time draft with Save/Cancel; the
  calendar invite carries the address and Maps link; composer chips show how
  many places each budget/radius offers and disable ones that cannot fill a
  plan; categories that cannot fill are hidden. test:db runs serially (a
  trigger toggle deadlocked a parallel cleanup in CI).
- **P8 (platform lane):** signed-out "Preview the deal" returns nine real cards
  for the visitor's settings (strictest age gate, read-only), rate-limited per
  hashed IP (072). Lifecycle dbtest no longer uses DDL. test:db 71/71.
- **P27 + P8 client + P21 server:** vote cards open on a 4:3 media band
  (photo + credit, or the name in the display serif) with a real Select
  button; the signed-out preview deals nine real places; the "When" poll is
  staged (073). Baselines regenerated after P27.

- **P26 client:** the composer deals before the reveal (no reveal-then-bounce);
  when the deal sends cards, the reveal flips the real nine into their real
  rounds (photo + credit, or the serif name); face down otherwise.
- **P21 client:** "When?" row in the composer (none, or 2–4 Dubai times),
  live "Which times work for you?" tick chips with faces on the vote screen,
  and the poll count under the decided time. Verified live with two accounts.
  Open: un-ticks need replica identity full on plan_time_votes (in 073).
- **P30 + platform batch:** the demo is honest (fake planning tools, taste
  match, circles and privacy block deleted; 288 CSS lines pruned; sample
  moodboards from real places); "Start a vote with this place" pins it into
  round 1. 070 raises hard age limits (8 venues) and tags every source with
  its field; the deal returns its cards; 073 un-ticks reach members live.
- **P29:** the sample decided screen shows the real Getting there (address,
  distance, metro, Drive/Metro/Walk/Apple/Uber, map) and a labelled read-only
  carpool; sample venues carry real address/coordinates where the research has
  them. P25 (content-first composer) approved and in progress.
- **P34 (platform lane):** DB tests for reopen, leave, delete, direct plans,
  account deletion and friend invites; test:db 78 → 92, each proven to fail
  when its function is broken. verify-journey stays until place import and
  visit photos have Playwright specs (P33).
- **P25 step 1:** StartPlanForm split into useComposer, ComposerDeck and
  TuneIt (pure move). The content-first feature (WIP) has three open items:
  Deal nine below the fold at 390px, Tune it scrolls 28px on open, and the
  impeccable/animation review plus E2E re-run.
- **P31 server (074):** plans that changed since you last looked come first
  in the /home rail; the plan page marks itself seen. Session A builds the
  badges and the WhatsApp nudge. test:db 95/95.

- **P25:** content-first composer: a deck of real places for the chosen kind
  of night (pin one into round 1, one Tab stop, paging), a sticky "Deal nine"
  above the fold at 1440 and 390, "Tune it" as native details with a text
  summary; a 390px sideways-scroll bug fixed; impeccable critique run and its
  P1/P2 items fixed. ui-implementation skill: stale "restraint block" removed.
- **P31 client:** "Your plans" badges for stages changed since you last
  looked ("Final round open · 5m ago"); the host gets a one-tap WhatsApp nudge
  when the final round opens. Verified live with two accounts.
- **P28 prep:** the landing/demo wall is picked per request (open now on the
  Dubai clock, at most two per category, photos first) from an 80-row cached
  pool; the greeting is server-side on the Dubai clock; the visual spec masks
  and pins those regions so baselines do not flake by time of day.
- **P33 (platform lane):** seven risk-ranked E2E specs (create → deal →
  reveal → plan, expire from a member tab, delete account, When poll, rate
  gate, place import, visit photos), each proven to fail on a planted bug;
  CI 269 passed. `scripts/verify-journey.mjs` retired (its steps are E2E, DB
  and unit tests now). The place-map-hours Mobile Chrome flake is fixed at its root.

## 2026-09-27 — Lead: pre-launch security review (eb4b1f2..HEAD)

3 reviewers (SQL, server, client) + skeptics, local stack only. Grants, RLS,
the When poll, the rail, the sample route's rate limit and age gate, source
links and deep links all clean. 5 confirmed, none high: **medium**, a When
poll can set `event_time` to a time already past (opens rating and the
happened gate at once); low, leave/delete-account leave time ticks behind;
low, `Permissions-Policy geolocation=()` broke "My location" (fixed here:
`(self)`); low, custom spot text not cleaned server-side plus an .ics bare-CR
gap; low, the P7 draft skipped the age/category check. SQL fixes to the
platform lane (in place in 068/070/073), client fixes to the frontend lane.
- **Pre-launch client fixes (frontend lane):** .ics strips/escapes control
  characters (tested against an injected DTSTART); every composer prefill
  (P7 draft, board, place, friend) is checked like remembered settings;
  location errors distinguish page policy, browser setting, declined, timeout.
- **Pre-launch SQL fixes (platform lane, in 068/073):** a past poll time can't
  win or be ticked (and a re-decided plan drops a stale past time); leaving
  or deleting an account removes the member's ticks; custom spot text is
  cleaned by trigger (refused, not truncated, when too long; invisible
  characters dropped). Re-audited by the security subagent. test:db 100/100.

## 2026-09-27 — Lead: go-live pre-flight on the live DB (read-only)

`has_table_privilege('postgres','storage.objects','TRIGGER')` = true (068's
trigger can be created). Live: 6 plans (the fixtures, no creator), 3 votes,
0 rsvps/ratings/visits, 82 curated spots, 0 custom spots (068's cleanup and
caps have nothing to touch). plan_access = 104 rows, **all anonymous guest
sessions** (0 permanent, 0 creators): inert after 064, removed by 067's
no-DOB cleanup; no real account is affected. None of 064–074 is applied.
Everything on `main` is reviewed; go-live waits only on the owner.
- **My places shelf:** the composer shows your custom and link-saved places as
  pin-able cards (shared cap of three), an empty state with Add a place /
  Import from a link, labelled samples in the demo; PlaceRow shared with the
  deck.

## 2026-09-27 (evening) — CHECKPOINT: go-live half done (read this first)

**Applied to LIVE today** (owner-approved, via MCP, one agent per file, full
byte counts read): 064, 067, 068, 069, 070, 071, 072, 073, 074. 066 skipped
on purpose; **075 merged but NOT applied**. Fingerprint check, live vs local:
every function created or changed by 064–074 is byte-identical, and columns
and triggers match. Remaining diffs are old drift (valid_control_secret
because of 066, seven older functions from schema.sql, spots_name_idx, one
legacy policy and constraint). **OPEN:** the 070 facts fingerprint over the 49
shared curated rows differs (live 2603e91eb2a8, local ac1bc2cc5d32). Probably
old seed/history differences in area, coordinates, age or visibility, but
NOT verified. Next session: diff it per column before trusting the data.

**NOT DONE, do next, in order:** (1) resolve the 070 fingerprint; (2) remove
`"main": false` from vercel.json, push, then `vercel --prod --yes --scope
safebox` from a clean `main` (production still runs the OLD client, which
breaks guest links now that 064 is live; there are no real users, all 104
access rows were anonymous test sessions); (3) owner: turn off anonymous
sign-ins, then set the Turnstile secret; (4) verify on plan-ind.vercel.app;
(5) apply 075; (6) Places ingestion (the key is in .env.local and Vercel;
platform lane doing a local dry run first). Owner is setting up Google OAuth
(steps given in chat).

## 2026-09-27 — Lead: WE ARE LIVE (main on plan-ind.vercel.app)

070 fingerprint resolved: 22 of 23 columns identical across the 49 shared
curated rows; only `minimum_age` differs, and live is stricter (21+ vibes and
beach, 18+ shisha from live-only migration 013; 070's greatest() kept them).
`vercel.json` no longer blocks `main` (2253c84); the push deployed production
(dpl_C2E6XaT9Qk6ipDheQD25kVd7jz4N). Verified on the live URL: / /demo
/demo/vote /login /privacy /terms /api/health all 200, health reads the DB,
the new landing renders, a signed-out plan link 307s to /login with `next`,
CSP and Permissions-Policy (geolocation=(self)) present. 075 being applied.
Owner still to do: turn off anonymous sign-ins, then set the Turnstile
secret; Google OAuth in progress. Owner direction: bold UI experiments with
the impeccable skill, standards advisory, on `lane/frontend-exp` only.
- **Hydration fix (d1c0eb9):** PhotoWall and WeightRise rendered their first frame
  from useReducedMotion(); now server and client agree. First post-go-live
  push; auto-deployed and verified on the live URL.
- **075 additions (staged) + perf fix 1 (f411aeb):** mark_booked for the claim
  holder or host, one result shape for claim/release/mark (test:db 108); the
  landing hero now paints from first paint instead of waiting for hydration
  (baseline mobile LCP 10.47 s, 92% render delay). Fixes 2 (images), 3 (JS),
  the Realtime readiness race and a coalesce test flake running as a workflow.
- **Workflow batch merged (b610d98):** our own Supabase spot photos go through
  the image optimiser (remotePatterns pinned to the project host and the
  spot-photos path; Google photos stay unoptimised per ToS), the wall no
  longer preloads every tile; account views are lazy off the signed-out
  landing (-81 KB raw, -21 KB gzip); Realtime refetches once postgres_changes
  reports ok, closing the subscribe-then-miss race; the coalesce test runs on
  mocked timers. Gate: tsc, 299 unit, lint, build green. A "winner photo has
  no credit" finding was false (DecidedPlan renders PhotoCredit after the
  reveal) and was dropped. Merged worktrees removed.
- **Perf batch measured (live, Lighthouse 12, median of 3, same runner as the
  baseline):** home mobile perf 72→81, LCP 10.47→4.60 s, TBT 202→64 ms; home
  desktop 91→98, LCP 2.07→1.14 s; demo desktop 91→98; JS 323→300 KB. A paired
  alternating local run (5 reps) confirms the JS drop and demo-mobile LCP -7%;
  it cannot show the image fix, whose photos point at the live host.
- **075, 066, 076 applied live** (ledger above); P35 merged (8d2277f).

## 2026-09-28 — Lead: redesign "night-listings magazine" (owner: "go all out")

Impeccable direction (seed 571d077f, code-led; contract in the local-only
.impeccable/surfaces brief; PRODUCT.md local-only). Owner answers: audience
everyone, all screens, nothing off limits, place ids approved.
- **Photos everywhere:** VenuePhoto (own photo first, else the matched
  Google place's, fetched per card near the viewport); 076 ids + 077 visitor
  quota live. Verified live signed-out: 12/12 photo calls 200, 0 errors.
- **1/5 tokens + type (f08b0e0):** Archivo variable replaces Cormorant +
  Hanken (90 KB vs ~240 KB); paper/ink, souk-gold fill, coral live; every
  text pair re-measured; tokens.css 26 -> 12 KB.
- **2/5 landing cover (6581478):** photo mosaic behind a poster-scale cover
  line, gold issue band with real counts; card-stack deleted.
- **3/5 vote (2f588e1):** name over the photo, the bracket wired into the
  final, gold primary; fixed the current round's label vanishing once picked.
- **Lanes:** A on 4/5 (signed-in pages); B on 078 (booking F1/F2/F6); an
  agent is sourcing CC-licensed venue photos for 079 (own photos cost nothing
  per view; Google's are capped at 300/day).
- **Outage, found and fixed:** every /place/[id] rendered its error boundary
  in production from ef84c2b (VenuePhoto) until 222f732, roughly 2 hours on
  2026-09-27/28: the place page (a server component) called hasVenuePhoto,
  exported from a "use client" module. tsc, lint, unit tests and the lead's
  screenshots (landing and vote only) all passed; B's E2E caught it. Fix
  (B): pure helpers in lib/venue-photo.ts; rule added to app/CLAUDE.md.
  Verified live: 3 place pages 200 with photo and credit, no console errors.
  Also from B: the photo route answers "nothing to show" with 200 null (no
  console noise), CI pins the Supabase CLI (a "latest" lookup hit the GitHub
  rate limit and failed test-db).
- **Finish review (impeccable) of landing + vote, two rounds, stopped at the
  unattended budget:** fixed credits (full wrap, none under the headline),
  band (greeting + Dubai date), wall as listings, vote listings on the ground
  (no hairline boxes, coral pick, gold winner, one fact line), gold section
  heads, kickers out; A fixed the composer overlap and dead column. Declined:
  mono face and tally needles (owner: "don't over engineer"), photos on the
  tiny dealt squares (no room for a visible credit). Cover revised to a split
  (cover line on ink, mosaic right) so no photo hides under the headline.

## 2026-09-28 (evening) — owner redirect, three sessions

- Owner: keep the redesign's energy, restore the Dubai palette and a sleek italic face. Shipped: desert palette (owner's hexes, night = desert sky), Cormorant italic display + Hanken, Archivo deleted, soft corners, photo credits as a hover (c) mark, shared nav on /place, /plan and /demo/vote, photo tiles for kinds of night, sand-dune cards for photo-less places.
- Sessions: B (Platform, plan-ind-e6) and C (Journey, plan-ind-4f) work in lanes and hand off to the lead, who merges. Plan: ~/.claude/plans/rippling-puzzling-donut.md.
- Merged: B health (abort on unmount), B CRUD (edit/delete own custom places, remove a saved link, host removes a member + 080), B live route map (Maps JS + Routes computeRoutes, falls back to lib/dubai-metro.ts until NEXT_PUBLIC_GOOGLE_MAPS_BROWSER_KEY exists), C demo journey (whole flow signed out on /demo/vote), C journey E2E.
- CI: only the 24 visual baselines fail (redesign); regenerate once the design settles.
- Owner-only: create the referrer-restricted browser key (Maps JavaScript API + Routes API, per-API daily quotas) and set NEXT_PUBLIC_GOOGLE_MAPS_BROWSER_KEY in Vercel; Supabase Auth (anon off → Turnstile → Google provider).

- Data (owner-approved 2026-09-28): Tresind Studio's unlicensed venue-site photo cleared live (photo_url/photo_source null); its credited Google photo shows instead. The object stays in the spot-photos bucket, unreferenced; delete it from Storage when convenient. Demo moodboard fixture updated to match.
- Merged: B folders (081 live), B Tonight-at-a-glance panel, C Luna fixes (honest age-gate note, sign-in-again, demo Luna sample, luna.spec). Luna moved to the composer's first line.


## 2026-09-28 (late) — audits, the lead's merges, CI back to green

- **Three audits** (read-only subagents): UX from a Dubai user's view (12
  findings), architecture/scale (11), whole-app security (no Critical, High or Medium). Routed:
  lead took the plan/decided UX; C the login/demo copy; B the rail (winner,
  "your vote needed"), migration 082 (freeze an in-plan custom spot's
  details; revoke stray anon/authenticated grants; STAGED, reviewed twice),
  and the match.ts split; a worktree subagent the hooks fixes (refetch with
  no row re-checks access, livePaused + catch-up on visibility, when-poll
  join-gap handler, serialized cast_plan_vote, expire retry, dead
  livePoolLoader). Accepted, recorded: a removed member can rejoin under a new
  account (removal is a social signal; rotatable invite tokens only if it
  matters); Google photo cost scales with visitors (terms forbid CDN-caching
  photo URIs).
- **Shipped since the last entry:** story share cards (+ JPEG twins; Satori
  can't read WebP), Discover's constellation map (61/76 venues have
  coordinates), Tonight→"At a glance" by day, Folders/For you/rail styled,
  Luna first in the composer, glints over the night sky, client error
  reporting (/api/client-error), "Live updates paused" chip, UX pass
  (share-first when alone, honest waiting + nudge the host, RSVP under the
  answer, rating first after the night, "Plan another like this").
- **Places discovery** (B): `npm run places:discover` dry-run script; running
  it is the owner's spend call (PRIORITIES O8).
- **Mistakes caught:** removing "Hey {name}" broke 13 E2E anchors (restored,
  66089a4); an agent worktree's node_modules symlink under .claude/worktrees
  broke `next build` (worktree removed); a main push cancels a baseline
  dispatch (concurrency). One unit flake under heavy parallel load, 0/11
  reproduced.
- **CI:** visual baselines regenerated in CI (run 36478485875), the full
  suite green there.


- **Later still:** perf (paired Lighthouse, 5 reps): Hanken → Latin WOFF2
  (fonts −30%), composer lazy on the landing (JS −89 KB); mobile LCP on /
  4.78 s → ~4.16 s simulated Slow 4G. Signed-out pages use own photos only
  (Google photo calls per visit 19 → 3); the wall prefers own-photo rows;
  empty photo boxes become the dune. A failed auth read is 'couldn't check'
  (readAccount, retried), never 'signed out'/'no name' (auth-transient.spec
  pins it). Demo numbers derived from fixtures. 082/083/084 staged on main
  (schema.sql verified on a fresh stack, test:db 140/140). CI green at
  134676d, baselines from run 36487685828.


## 2026-09-28 — CHECKPOINT: stopped for the night by the owner (read this first)

**Live (main = production, auto-deploy):** migrations through 079 applied and
catalog-verified (078 by function fingerprints). Full flow works end to end:
email-code sign-in → compose → deal → vote (Realtime) → decide → claim/mark
booking (any member; host can clear) → directions, photos. 64 of 76 visible
venues photographable (23 self-hosted CC, the rest Google within the 300/day
cap). Redesign live on landing, demo, vote and the Plan tab.

**Resume tomorrow, in order (PRIORITIES "Now"):**
1. Frontend lane (A): the bolder composer pass (kinds of night as photo tiles,
   deck cards as photo listings, no grey panel, no dead band, readable helper
   copy), then decided plan, login/onboarding (Discover through the place page
   are built on the parked branch; review and merge them first). Lead reviews each surface with viewport captures
   (full-page captures smear sticky bars).
2. Platform lane (B): full-journey E2E on a throwaway stack + a signed-out
   Playwright sweep of the live URL.
3. Lead: resume the post-launch review workflow (stopped mid-run, cache kept):
   Workflow({scriptPath: ".../workflows/scripts/post-launch-review-wf_4c0cfe8f-46a.js",
   resumeFromRunId: "wf_4c0cfe8f-46a"}) in this session's project dir; fix
   what it confirms; security subagent on any RLS/RPC change.
4. Once the redesign lands: regenerate visual baselines once (CI dispatch,
   hold pushes while it runs), final CI green, live sweep, owner screenshots.

**Branches parked tonight (pushed, not merged):**
- `lane/frontend-redesign-app` @ 8092f18 (A): Discover, Been, Friends,
  Profile/Wrapped and the place page already redesigned on top of the merged
  Plan tab; app/styles +33 lines over main (A pays it back in the composer
  and decided passes). Lead reviews with viewport captures, then merges.
  A's next: composer pass (photo tiles need one small cached read per
  category group: approved), decided plan, login/onboarding.
- `lane/frontend-booking-078` @ eb2c82c: already merged (256bcb3).
- A's local lane stack has 079 applied and a decided plan (247bafed) kept
  for tomorrow's screenshots; local only.

- `lane/platform-journey` @ d87c079 (B): runtime-health sweep extended
  (/demo, /demo/vote, a credit on every venue photo); journey.spec written
  (onboarding → deal → join by link → rounds → decide → joined_after_decision
  and not_holder refused → booked). Next: onboarding selector (getByLabel
  "Date of birth" matches 2; use #onboarding-dateOfBirth), CI, hand back.
- `lane/platform-booking-fixes` @ b0b7e27 (B): the host-clears E2E after the
  078 merge; merge it tomorrow (matches A's "Clear the booking").
- Live signed-out sweep (B): 17 pass, 3 fail on one finding: Tresind
  Studio's photo (039, photo_source venue_site, no licence, no credit) shows
  on /, /demo and its page. Owner decision (below).

**CI state:** functional green except what the redesign changed in visual
baselines (24 visual failures expected until step 4). test-db 112+ green;
the Supabase CLI is pinned.

**Owner-only, still open:** Supabase Auth (anonymous sign-ins off → Turnstile
secret → Google provider); Routes API on the key's project; a Cloud budget
alert; Tresind Studio's unlicensed venue-site photo: keep it (the venue's own
promotional image) or drop it for its Google photo (credited). Lead's lean:
drop it, since the Google photo is credited and free of doubt. Estimate to "all together": ~6-10 working hours from resume.


## 2026-09-29 — Lead: original design back, day mode, Beli loop, our route map

- **Design:** owner rejected the new palette and the starry sky within the
  hour; back to the first desert design (7e51449 tokens), no stars/glows,
  hero is the navy cover in both themes. **Day mode** unparked: Dubai clock
  picks the ground, a nav toggle overrides (cookie `deal-three-theme`, server
  paints it). No decorative emoji anywhere (owner: looks cheap).
- **Beli, re-cut for groups** (derived, no migration): Been → "Your Dubai"
  (10 districts, 12 Dubai icons, next district); Profile → Plan Personality
  (evidence per trait, locked under 3 outings, share as text).
- **Route map** (`components/map/RouteJourney.tsx`): the way there draws
  itself with numbered steps, a travelling marker, Replay, Metro/Drive/Walk;
  shown wherever Google's route isn't (no browser key in prod yet).
- **Audit (Playwright, one agent):** no console errors/overflow; fixed art
  stars, sample photos, day map, contrast, badge, copy. Open: demo Discover
  is a stub vs the real one; "Plan" tab re-shows the landing.
- **CI:** baseline dispatch now `--update-snapshots=all` ("changed" kept
  stale dark baselines at threshold 0.2). Merged lane/platform-discovery;
  lane/platform-plan-cap (087) waits on the owner's apply.
- **Live data (owner approved):** 087 applied (runbook row). Coordinates for
  9 of 18 unplaced venues from OSM Nominatim, each checked against its area
  (address or host building; Bab Al Shams, Bounce, Padel Art rejected as
  wrong matches). Still unplaced: Bab Al Shams, Bounce, Garage, Kickers,
  Padel Art, Scoopi, SEVEN, Tresind, World Padel Academy (city map shown).
- **Demo:** /demo opens on the app's first screen with "See a sample vote",
  not the landing pitch; deck tiles get distinct covers or category art.


## 2026-09-30 — Premium polish pass (lead + vote lane, merged)

Owner brief: coherence, not a redesign. No features, palette, DB or voting changes.
- **One name: Planind.** Metadata, manifest, OG cards, nav, footer, share text,
  legal and error pages. D/03 retired (owner picked wordmark only); favicon is an
  italic P on sand. Storage keys, `deal-three-theme` cookie, calendar UID, domain
  and repo name unchanged on purpose.
- **Composer:** no card around it (fill, radius, shadow gone); describe-the-night
  is the one tinted surface; the UA fieldset border inside it reset.
- **Describe the night** replaces "Luna" in the UI; the result is one line of what
  the form took (`intentFacts`, lib/composer-intent.ts). Model and route unchanged.
- **Vote card (lane V):** cuisine chip in words, one fact line (price, distance,
  Leading), description/hours/metro/reasons behind "More"; unpicked cards recede;
  the next-round button sticks above the phone tab bar once the round has a pick.
- **Photo-less places:** CategoryArt prints the kind in the display serif instead
  of the desert-moon scene (Discover was a wall of identical moons).
- **Landing:** the sample group's faces under the hero CTAs. **Winner:** particles
  700 ms; the demo's decided screen leads with when, booking, who's in, getting there.
- Nav and wall notes solid (no backdrop blur). App CSS net -33 lines.
- Open: the landing group line sits below the fold on phones (the mosaic comes
  first there); docs/FRONTEND_DESIGN_STANDARDS.md colour/type tables are stale
  (Newsreader, palette v3); two demo fixture sets spell Maya/Omar differently.

## 2026-09-30 — Quiet refinement pass (reference-led: Beli, Apple Invites, Luma, Dorsia)

Only screens that failed "would Beli or Apple need this box?"; vote, hero,
composer, winner and nav left alone.
- **Friends:** leaderboard and crew match are ranked rows on the page (hairlines,
  numerals, your row tinted), not bordered panels of filled pills.
- **Been:** 17 districts as a two-column list, no dashed boxes (~1,100px to ~450px
  on a phone); every visit card alike; a plain upload target.
- **Discover:** photo-less tiles are short printed bands; generic cuisines
  (Restaurant, International, Regional, Multi) print the kind of night.
- **Saved:** one filled action per screen; "Plan from this board" is an outline.
- **Place page:** "Plan a night here" under the description; hero chip in words.
- **Test:** lead-features route replay raced a sub-100 ms blank caption (failed on
  main's code too, by time of day); it now asserts the reset to step 1 after the
  run passes step 1, which fails without Replay (checked on production).


## 2026-09-30 — Navigation and the last vibe-coded tells (impeccable critique, 20/40)

- **Hero bug:** the landing hero now follows the theme (day paper and night navy),
  so it no longer sits dark under a light nav. The day headline accent is copper
  (3.7:1).
- **Two actions, two names everywhere:** "Try the demo" (filled, /demo/vote) and
  "Start a plan".
- **Phones:** `--type-floor` is 0.75rem on every screen (tab labels were 9.9px).
  The banner link and the mini-map link now have 44px targets.
- **Tiles:** the category chip only shows over a real photo; before, it printed
  over CategoryArt's own word.
- **Folds (native `<details>`, `components/Fold.tsx`):**
  - Friends list people first; the leaderboard and crew match fold behind one
    line each.
  - Been: "Your Dubai" folds; "Add to collection" folds per visit.
  - Discover shows 24 places, then "Show more".
- **Quieter:** one-line hero band, one sample banner instead of per-heading
  suffixes, no-bounce press curve, 2px progress lines on no track, and
  placeholder and caret colours from the palette.
- Open: PRODUCT.md still says "Deal three" and describes Luna (report only).

## 2026-10-01 — Full UI audit after the owner found bugs by hand

Owner: half the places had no image, text touched borders, the map was dots.
Cause: pages were checked at one width and green CI was trusted; baselines had
been regenerated from the broken screens.
- **Bug scanner** (`tests/e2e/ui-scan.ts`, `ui-bugs.spec.ts`): fails on text
  within 5px of its box edge, overlapping or cut text, text under 11.5px, broken
  images, headings under the nav. Runs every public page, every sample-vote
  step, a new account's six views and real voting/decided plans (CI only), at
  1440/768/390, day and night. 750 findings became 0. Also run against live.
  Endpoint contract tests in `endpoints.spec.ts`.
- **Fixed:** decided panel padding (dropped in the 2026-09-30 polish pass), lock
  chip over the art word, giant photo-less winner name, headings under the nav
  (`scroll-padding-top` on html), double sign-in error, clipped category chips, a
  mistyped plan link claiming "this link works".
- **Type:** the device's system font (SF Pro / Roboto / Segoe), no italics, a
  small scale (`--type-title` 34px, `--type-section` 24px); no web fonts load.
- **Photos only** (owner decision): a curated place is listed or dealt only with
  a photo_url or google_place_id (`REAL_PHOTO_FILTER`, `lib/venue-photo.ts`);
  455 of 556 stay, every kind of night keeps at least 3. 101 places have no
  source (migration 095's rows); 454 of the 455 still depend on Google's per-view
  photo, which can fail on quota. Plans, visits and boards keep their places.
- **Map:** a drawn Dubai basemap from OSM (coast, Palm, creek, roads, districts).
- Open: source photos for the 101 hidden places; an empty family now 503s in
  `readFamily` instead of "too few" (cannot happen today); PRODUCT.md is
  gitignored (updated locally only).

## 2026-10-01 — Guest voting backend (lane/guest-vote), migration 099 STAGED

Owner direction: voters no longer need an account. NOT applied anywhere; the
apply is the owner's call. Design and threat table: `docs/GUEST_VOTE.md`.
- **099 (+ security fixes):** `guest_sessions` (anonymous session bound to one plan, 14-day expiry,
  20 per plan), `join_plan_as_guest` / `consume_guest_limit` (control secret),
  `issue_guest_merge_token` / `merge_guest_into_me`, `is_active_guest`; plan
  reads, presence and `cast_plan_vote` / `set_plan_rsvp` admit an active guest of
  that plan. A guest counts as age 13: adults-only plans refuse it. No new write
  policy. Mirrored in `schema.sql`; `lib/types.ts` gains the RPC result types.
- **Code:** `lib/guest.ts`, `POST /api/guest/join`, `lib/security/controls.ts`.
- **Tests:** `tests/guest-vote.dbtest.ts` (25), `tests/guest-join.test.ts`; 20
  sed mutants on a throwaway DB, all killed. Plain-Postgres shim only, not the
  Supabase stack.
- **Not done:** `proxy.ts` and the plan UI still send a guest to /login; the
  root `CLAUDE.md` identity invariant changes when 099 is applied.

## 2026-10-01 — Group preferences, database layer (migration 100, STAGED, not applied)

Lane gp-db, docs/GROUP_PREFS.md "Schema". `supabase/migration-100-group-prefs.sql`
(additive, re-run safe; the integrator may renumber):
- `plans.stage` gains `'gathering'`; `plans.group_summary jsonb` (granted to authenticated).
- `plan_preferences`: members SELECT their plan's rows, no write grant or policy, in `supabase_realtime`.
  A `plan_access` delete trigger removes a leaver's answers.
- RPCs: `create_gathering_plan` (permanent account), `set_plan_preferences` (any member, `auth.uid()` +
  `plan_access` only, so guests work), `start_group_plan` (creator only, 9 distinct places, stage-guarded).
  State conflicts return `{result:'not_gathering'}`; access and input errors raise 42501 / 22023.
- `gathering_origins()` holds the origin list in SQL; a dbtest compares it to `DUBAI_ORIGINS`.
- Tests: `tests/group-prefs.dbtest.ts` (9, 15 of 16 sed mutants killed; the survivor is an equivalent mutant).
