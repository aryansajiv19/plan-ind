# Priorities

**Read when:** starting a session, or deciding what to do next. The queue only —
detail lives in the code, `worklog.md`, and `docs/`. Older long-form versions:
`docs/archive/`.

Legend: `S` under a day · `M` a day or two · `L` more.

## Live

`main` auto-deploys to https://plan-ind.vercel.app (docs-only commits skip the
build). The migration runbook in `worklog.md` is the truth for what is applied.
The landing's "Try it, no sign-up" runs the whole journey on /demo/vote.

## Finish line (2026-12-11 audit)

The product is built end to end. What kept a real group from using it:

| Gap | State |
|---|---|
| A friend needs an account to vote | Guest voting (099) built; switched on by the owner checklist below |
| Rounds waited on the host | 101: a new pick that completes a round for everyone pulls the close in (10 min pools, 3 min final) |
| Nobody is told the plan moved | Background-tab title + opt-in browser notification; email/push needs a provider (below) |
| Host couldn't give more time after votes | 101: the close can move later at any point while open |
| Four empty social games on a new account | Shown once there is data (a visit, a friend, three visits) |

## Owner: ten minutes to switch everything on

| # | Where | Do |
|---|---|---|
| O1 | Supabase → Authentication | Anonymous sign-ins **ON** (guests need it; the old "turn it off" note is void) and CAPTCHA ON with the Turnstile secret |
| O2 | Vercel → Environment | `NEXT_PUBLIC_GUEST_VOTING=on`, confirm `NEXT_PUBLIC_TURNSTILE_SITE_KEY`, redeploy |
| O3 | Supabase → Authentication → Providers | Google (one-tap sign-in beats an emailed code) |
| O4 | Google Cloud | Browser key (Maps JS + Routes, referrer-locked) and a Map ID → the styled route map |
| O5 | Email provider (e.g. Resend) | An API key, if plan-moved emails are wanted; not built until then |
| O6 | Terminal | `gh auth refresh -s workflow`, then add the guest-join CI step (worklog 2026-10-01) |

## Next, in order

| Item | Size |
|---|---|
| Plan-moved email (needs O5): final open, decided, rate it | M |
| Discover category tabs from a DISTINCT RPC, not the first 120 rows | S |
| Photos for the 101 hidden catalogue places (OSM/own sources, never Google results) | M |
| C4: adopt `supabase/migrations/` from a production baseline dump (needs the DB password) | M |

## Recorded, not built (fine at tens of users)

Votes on one plan serialise on the plan row (101); a member spamming votes
slows only that plan. 1000-row PostgREST cap on vote reads; unbounded per-user
lists; global Luna/photo caps drainable by ~10 real accounts; R10 OTP-limit
lockout until 00:00 UTC. Ramadan hours, Arabic/RTL, booking handoffs: later.
