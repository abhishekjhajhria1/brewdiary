# brewdiary — developer & AI guide (read this first)

**What this is:** an all-inclusive **drink diary**. The home is a calendar — tap a day, log a
drink in a tiny sheet, the day's square darkens, and over a year the grid fills into a quiet
**streak mosaic**. Calm and minimal; social ("Together") is a deliberate second layer. Built for
everyone who drinks *anything* — coffee, wine, beer, a homebrew, a kombucha.

This file is the front door for any human developer or AI assistant. Read it before touching code.

---

## Before you start any task

1. **Read the docs.** [`docs/`](docs/) is the plain-English handbook (start at [`docs/README.md`](docs/README.md)).
   Every term is defined; you don't need prior context to understand the codebase.
2. **Check the internal working folder — if it exists.** [`internal/`](internal/) holds the local-only
   planning, decision history, and hand-off notes (see "Internal working folder" below). It is
   **git-ignored**, so a fresh clone won't have it — that's intentional. When it *is* present
   (the maintainer's machine), **consult it before starting** so you don't re-litigate settled decisions.
3. **Use the design skill for any UI work.** The `taste-engine` skill in `.claude/skills/` carries the
   locked product spec and anti-slop rules. Its `reference/brewdiary-north-star.md` is the design
   constitution. Do not introduce a look that fights it (see "House style" below).

## The verification gates — run all before you call anything done

```bash
npm run gates     # lint + test + build, in one word
#   npm test      — vitest: the pure logic (dates, derive, balance, drinks, venues, perk policy, money, ratelimit, aidb)
#   npm run lint  — eslint (next/core-web-vitals + TS; config: eslint.config.mjs)
#   npm run build — next build: typecheck + compile every route
```

If any is red, the task is not finished. `npm test` is fast; run it whenever you touch `src/lib`.

**The three gates above cannot see the database.** A migration can succeed, the build can be
green, every test can pass, and the app can still be *unsafe* — a policy that was supposed to be
absent, an RLS flag that never got enabled, a `SECURITY DEFINER` function silently returning the
wrong jurisdiction's rules. That has happened here. So after ANY migration:

```bash
npm run db:audit    # READ-ONLY. Asserts the SHAPE of the live schema + every security invariant.
npm run db:verify   # Plays a whole night against the real schema IN A TRANSACTION IT ROLLS BACK.
npm run db:contract # READ-ONLY. Every .from()/.rpc() call in the three apps, checked against the schema.
npm run db:local    # All three, on a THROWAWAY local Postgres built from supabase/ (no secrets needed).
npm run live:local  # The guest app's REAL data code vs a throwaway local Supabase in Docker (docs/12).
```

`db:audit` is what caught `perk_policy()` judging every venue on earth by Massachusetts law —
a bug no unit test could see, because every caller was a trigger and nothing ever threw.
Both run in CI (`.github/workflows/ci.yml`) on every push to `main`. `db:local`
(`scripts/db-local.sh`) applies schema.sql + every numbered migration to a fresh Postgres and runs
the same two checks there — on every push and PR — so a new migration is proven before the
maintainer runs it for real. It needs the Postgres server binaries (`initdb`, `pg_ctl`).

**Live service (060).** The venue app hears changes through `venue_signals` (a venue, a topic, a
time — never data) over Supabase Realtime (`mobile-bar/lib/data/live.dart`) and re-reads through its
own calls; polling stays as the fallback. A new service table that staff screens watch needs a
`<table>_signal` trigger in the same migration (db:audit lists the ones it expects).

**Going out (061).** A place's page (`venue_page()`), a table booked from the app (`request_booking()`,
staff answer with `answer_booking()`), the queue from a phone (`join_queue()`), and a private word after
a visit (`leave_feedback()`). A booking carries the guest's display name, never a phone number. Feedback is private to the
place, anonymous unless the guest says, only from someone who was there lately, and **earns nothing**;
`venue_feedback` has RLS on and NO policies — the functions are the only door. Hours and "the place's
clock" are twinned in SQL (`within_hours`, `venue_tz`) and `packages/brewdiary_core/lib/going_out.dart`.
`docs/19`.

**Offers, cashback and running late (062).** A place runs up to 10 offers (`save_offer()`): a discount or
cashback, percent or flat, with a cap, a minimum bill, days and a time window on its own clock, and an end
date. They show on its page and in Discover. Staff apply one at the bill (`settle_tab()`, with the guest's
6-letter card for cashback and credit); the **server** works out the discount, the credit spent (the
soonest to run out first) and the cashback, which lands as credit at that place with a date to spend it by
(`wallet_credits` / `wallet_spends`: RLS on, NO policies; balance derived). `running_late()` is the guest's
own note on tonight's booking. The bill maths and offer words are twinned in
`packages/brewdiary_core/lib/offers.dart` and `src/lib/goingOut.ts`. `docs/20`.

**Unit tests and the schema checks still can't see the app talking to a server.** `live:local`
(`scripts/live-local.sh`) can: it runs real Supabase (auth, API, storage, a mailbox for sign-in codes)
plus the website, and `test_m_app/test/live` walks every guest flow with real accounts. It is what
caught the diary loading a friend's shared drinks as your own, and a drink vanishing when logged while
the diary was still loading. Run it after touching `test_m_app/lib/data`, `src/lib/store.ts` or a
migration the guest app reads.

---

## How the code is organized

All application code lives under **`src/`** (standard Next.js `src/` layout). Imports use the `@/*`
alias → `./src/*` (e.g. `@/lib/derive`, `@/components/ui/Chip`).

| Path | What's there |
| --- | --- |
| `src/app/` | Routes (`/`, `/you`, `/together`, `/split`, `/discover`, `/bartender`, `/party/[id]`, `/p/[code]`, `/u/[handle]` public profile, `/m/[slug]` a venue's table menu (opened by an NFC tag / QR), `/v/[slug]` a place's page (hours, offers, book a table), `/kiosk/[code]` venue wall board, `/venue` the bar dashboard) + `layout.tsx` + `globals.css` + `middleware.ts` + `api/`. The middleware also rewrites any `bar.*` host (bar.bwdy.site) onto `/venue/*` — the venue dashboard is the same app, not a second deploy. |
| `src/components/` | Feature-grouped UI: `calendar/`, `log/`, `you/`, `together/`, `discover/`, `bartender/`, `share/`, `onboarding/`, `venue/`, `kiosk/`, `profile/`, `ui/`. |
| `src/lib/` | Framework-free logic — the "brains". See the table below. |
| `public/` | Static assets: PWA `manifest.webmanifest`, `sw.js`, app icons. |
| `supabase/` | App-database SQL (`schema.sql` + numbered migrations `002`–`062`). Run with `node scripts/db.mjs <file.sql>` — **the maintainer runs these, not the agent.** Each file is one implicit transaction: it lands whole or not at all. |
| `ai-db/` | The **separate** AI database schema (pseudonymous Ninkasi corpus; deny-all RLS). |
| `scripts/` | Dev/ops tooling: `db.mjs` (migration runner), `gen-icons.mjs`, `verify-venue.mjs` (the only path that approves a venue), `ninkasi/` (dataset export, trend sync, AI-DB verify). |
| `tests/` | Vitest unit tests for `src/lib` (excluded from `next build`). |
| `test_m_app/` | The **Flutter mobile user app** (Android + iOS) on the same Supabase backend. Its pure logic lives in `packages/brewdiary_core/` (shared with the venue app), a 1:1 port of `src/lib` with parity tests — change one, change both. See `test_m_app/README.md`; connecting it to the server, Ninkasi, email-code sign-in and the bar side: `docs/12-mobile-server-and-venues.md`. |
| `packages/brewdiary_core/` | The pure-Dart logic both Flutter apps share (dates, derive, drinks, money, jurisdiction, menus, opening hours and bookable times, offers and the bill maths), with the parity tests. `dart test` inside it. |
| `packages/brewdiary_ui/` | **The one look both Flutter apps share**: liquid-glass tokens, type, icons, motion, the page scaffold, the floating tab bar, the shared widgets (Glass, sheets, Loader with remembered answers, DietMark, status tones, blur settings) and the long-press app shortcuts (`shortcuts.dart`). Each app's `lib/ui/theme.dart`, `icons.dart`, `widgets/common.dart`, `motion.dart` and `page.dart` are one-line re-exports of it — change the look HERE, never in an app, so the two can't drift. `flutter test` inside it (contrast in both themes, press timing, sheet rebuilds). |
| `mobile-bar/` | The **venue staff app** (Flutter; iOS + Android, phones + tablets) for bars, clubs, restaurants, cafés, liquor stores, sweet shops, bakeries and other shops — role-based. Same backend. No demo mode: without env it opens a "not connected" page; tests use an in-memory stand-in (`mobile-bar/test/support`). The build list and what's done: `mobile-bar/PLAN.md`. |
| `docs/` | The beginner-proof handbook (committed — for every developer you hire). |
| `.claude/skills/taste-engine/` | The design/product spec + anti-slop engine. Loaded as a Claude Code skill; **keep it here** (moving it breaks the skill). |
| `internal/` | **Git-ignored** local planning/handoff. Not in a fresh clone. |

### `src/lib/` — the brains (all pure/derived where possible)

| File | Responsibility |
| --- | --- |
| `types.ts` | Core `Entry` shape + `DrinkType`. Only `Entry` rows are ever written. |
| `date.ts` | Day-key (`YYYY-MM-DD`) helpers, month grid, time-of-day labels. |
| `derive.ts` | **Everything visual is derived here** — counts, streaks (with grace), milestones, lexicon, recent drinks, friend picks, year review. Never stored. |
| `store.ts` | Entry store. Two modes, one API: localStorage when logged-out, Supabase when authed; optimistic writes; local→remote migration on sign-in. |
| `drinks.ts` | Drink **canonicalization** — dictionary + fuzzy match folds variants/typos into one family; powers log autocomplete + the "≈ tidy name" nudge. Grouping is derived, never stored. |
| `features.ts` | **Extras** — opt-in trackers (cigarettes, water…), off by default. Add one entry to `EXTRAS` → it appears as a profile toggle + a log-window counter. |
| `tallies.ts` | Per-day counts behind the Extras (local-only for now). |
| `profile.ts` | Auth (Supabase) + `useAuth`/`useProfile`. The seam real auth plugs into. |
| `friends.ts` / `circles.ts` / `parties.ts` | Together social: friends+feed, private circles, parties/events (+ host-approval). A party doubles as a venue "room" (`venue_id`). |
| `points.ts` | Sparks/vibe boards over the append-only `point_events` ledger (positive-only, counts-only) + the kiosk board poller + the `kiosk_visible` opt-in. |
| `venues.ts` / `perks.ts` | The bar side: venues, staff roles, verification; up to 3 perk **tiers**, each an independent punch-card with its own claim clock. |
| `venueKinds.ts` | The eight kinds of venue (047) and their **legal class**: on-trade (bar, club, a licensed restaurant/café), off-trade (**store** = liquor store), no-alcohol (sweet shop, bakery, shop, an unlicensed café). A no-alcohol place is outside alcohol-promotion law but still deny-by-default on the country. **Counters** (store, sweet shop, bakery, shop) run a till, not rooms. |
| `roles.ts` | Staff roles (owner, manager, supervisor, bartender, server, host, kitchen) and what each may do — a mirror of `role_capabilities` (045); the DB's `venue_can()` decides. A test parses the SQL so the copies can't drift. |
| `geohash.ts` | On-device geohash. People are kept at 4 letters (~40 km) at most, venues at 6 (~1 km). `subcells()` / `directionFrom()` are the area heat map's grid (048), twinned in `packages/brewdiary_core/lib/geo.dart` with the same tests. The map itself shows only groups of 5+ people who said yes, across 3+ venues, rounded to 5s (`docs/13`). |
| `signals.ts` | **Outside signals** (049): public facts about places (events, openings, dry days, prices) from scrapers and feeds. `cleanSignal()` is the only way in (the `/api/signals/import` route and `npm run signals:import`): places and happenings, never people — contact details redacted, person-records refused, coordinates turned into a geohash. The table has no client policy; staff read via `venue_area_signals()`. |
| `jurisdiction.ts` | **Where you are decides what the app may lawfully do.** Deny-by-default: an unresearched country gets the STRICTEST setting, never the most permissive. Mirrors `public.jurisdiction_policy` — **the DATABASE is the authority**; this copy only lets the UI *explain* the rule instead of just failing. |
| `staffAccess.ts` | The team (053): the words and checks around **adding an employee with the owner's code** (a 6-digit code, hashed, email-bound, 48 h, 5 tries) and a **paused** person — twinned with `mobile-bar/lib/logic/staff.dart` (same test cases). The hooks and calls live in `venues.ts`. Nobody is inserted onto a roster from a client any more: the owner's code or an invite a manager approves. Only ACTIVE staff pass `is_venue_staff`/`venue_role`, so a pause stops everything at once. `docs/17`. |
| `kudos.ts` | Thanking staff. A manager sees ONE total for the team — a per-person league table is impossible, and not just hidden: the RLS policy makes it unreadable even via direct SQL. |
| `guestbook.ts` | The venue **guest book** — a **first-party** CRM (migration 040). A venue keeps notes/tags on guests it has actually served, and sees history IT generated (visits, tabs, perks). Hard rule enforced in the DB: **no join to `entries`** (a guest's diary never reaches a venue) and **no cross-venue read**. Notes are staff-written only; the guest can see every note kept on them and delete it (`my_venue_books`, You → Settings). This is the deliberate first-party revision of the older "never a per-guest list" line — we still refuse a churn list of strangers or anyone's activity elsewhere. |
| `menus.ts` | Table **menus** (migration 042), opened by an NFC tag / QR holding `bwdy.site/m/<slug>`. A menu is NOT an offer (no discount column), is reached from the table and **never from Discover**, only verified venues are served, and "you'd probably like" (`menuPicks`) is computed on the guest's device — the venue never learns who looked. |
| `money.ts` | Currency is a property of the PLACE, not the app (Intl-based; ₹1,23,456 vs €1.234,56). Also `spendBand()` — a flexed tab is shown as a **band** ("₹2,500+"), never the figure. |
| `host.ts` | Which app is this? On `bar.*` the middleware rewrites to `/venue` but `usePathname()` still returns `/` — so anything hiding "on the venue app" must ask the HOST, not the path. |
| `dataRights.ts` | Export everything / delete the account (GDPR Arts. 15 & 17, India's DPDP Act). |
| `publicProfile.ts` | Opt-in public profile read (`/u/<handle>`, counts only) + the owner's visibility/social-link settings. |
| `goals.ts` | Gentle limits — optional weekly-limit/dry-days goals, per-device localStorage, off by default (standing derived via `derive.weekBalance`). |
| `expenses.ts` | Split (Splitwise-style) balance math. |
| `wishlist.ts` / `trends.ts` / `training.ts` | To-try list, opt-in taste trends, local Ninkasi training export. |
| `bartender.ts` | Ninkasi persona + system prompt + context block. No scripted fallback: without a key the routes answer 503 and every client says she's switched off. |
| `aiProviders.ts` | Which AI providers Ninkasi's routes try, in order (`AI_*`, then `AI_FALLBACK_1_…3_*`): a 429 or an outage on a free tier moves to the next; a malformed request doesn't. Used by `/api/bartender`, `/api/venue-ai`, `/api/host-ai`. |
| `hostAdvisor.ts` | **Ninkasi for hosts** (`/api/host-ai`): the shift companion for every staff role. The brief is built on the phone from what that role can already see — counts and titles, never a guest — and the briefing rules are twinned in `mobile-bar/lib/logic/host_brief.dart` (same test cases). Signed-in only; never writes the training corpus. |
| `appLinks.ts` | The `/.well-known` app-link files (rewritten in `next.config.mjs` to `/api/app-links/*`): bwdy.site → the guest app, bar.bwdy.site → the venue app, from server env (fingerprints, Apple team id); 404 until set. How all four windows connect (Supabase, Cloudflare, hosting): `docs/14`. |
| *(counter, 050)* | Counters' till lives in the venue app (`mobile-bar/lib/logic/counter.dart`) over `supabase/050_shop_counter.sql`: products (never above MRP), a stock ledger (on hand is derived), suppliers, `ring_sale()` (the SERVER prices it), and alcohol that is **deny-by-default** — no `retail_alcohol_rules` row with a source, no bottle sale; a listed dry day stops it; hours, per-sale ml limit and an ID check (a yes, never the ID) apply. A sale has no customer column. `docs/15`. |
| `tableOrder.ts` | The table's own link `bwdy.site/t/<code>` (051, 059): the menu with the table known, and — when the venue switches `table_service` on — a guest's order, either a REQUEST staff accept or decline, or (059 `orders_direct`) straight onto the bar's and kitchen's tickets; at a PICKUP POINT it gets a number, followed here until ready (`/ready/<code>` is the wall board). Signed in, or — where the venue allows — with only a browser secret's hash. "Call staff / bill please / water". A counter's shelf makes a list for the till (a liquor store's bottles are never phone-ordered). Staff never see who asked. The venue side (floor, tabs, tickets, printers, NFC tags, bills where STAFF decide how it was paid) is in `mobile-bar/`; `docs/16` §9. |
| `goingOut.ts` | A place's page on the website (`/v/<slug>`, 061/062): hours on the place's own clock, bookable times, offers in words, booking and the queue — twinned with `packages/brewdiary_core/lib/going_out.dart` and `offers.dart` (same test cases). |
| `scanCodes.ts` | What a QR or an NFC tag can carry: table / menu / ready-board links, a guest card (`bwdy:g:CODE`) and a shopping list (`bwdy:l:slug:items`) — not links on purpose. Twinned in `packages/brewdiary_core/lib/links.dart` (with the NFC record encoding) — same test cases. |
| `ratelimit.ts` / `aidb.ts` / `supabase-server.ts` | AI-route rate limiting; server-only pseudonymized AI-DB writer; SSR session reader. |

---

## Non-negotiable conventions

- **Derived, never stored.** The mosaic, streaks, milestones, lexicon, recommendations, leaderboards
  are all *computed from `Entry` rows* (see `derive.ts`). Don't add a column that caches a derivable value.
- **Store hooks keep a stable public API.** `store.ts` / `wishlist.ts` / etc. expose the same hook names
  in local and remote mode; swapping backends must not change the component-facing API.
- **Supabase writes:** the app uses the anon key + **RLS** for safety; a `SECURITY DEFINER` read policy
  makes PostgREST `INSERT … RETURNING` fail — insert with a **client-generated id and no `.select()`**,
  then read back separately (see `parties.ts` / `expenses.ts`).
- **Secrets are server-only.** `AI_API_KEY`, service-role keys, DB URLs are never `NEXT_PUBLIC_*` and never
  reach the client. The AI model is a stateless text function — it never touches a database.
- **Product rules are open until launch (maintainer, Dec 2026).** The old "nothing rewards drinking more"
  line is retired: build the best version first, then decide each market's rules before launching there.
  Offers and cashback are built (062) — discounts, cashback as credit with a date to spend it by, happy
  hours. What already exists stays as it is until someone changes it: sparks for variety, the quiet-night
  boost, a flexed tab shown as a band. Two things are engineering, not taste, and stay: the server works
  out every reward (a guest never writes their own), and whether an offer covers alcohol is a row in
  `jurisdiction_policy` (`allow_alcohol_reward`), so opening a market is one deliberate change.
- **A diary is never deleted, only put away (055).** Removing an entry or clearing the diary sets
  `archived_at`; every read sees only the live diary. Clearing it all takes a fresh emailed code,
  checked in the database from the session's `amr` claim. Account deletion is still real erasure
  (the law). Photos are kept a year at most (057, a daily cron).
- **Taste at the table (056) is the taste card, never the diary.** When a guest who has said yes
  once opens a venue's table or menu link, that venue's drink-makers (`guests.taste`) see what they're
  into, what they usually have, mood words, alcohol-free, allergies — for 8 hours. No entries, no
  dates, no counts, no other venues; no visit or perk is recorded. Staff find a guest by the 6-letter
  code on their guest card, never by searching everyone.
- **A guest can never write their own reward.** Spend, visits and perk claims are **staff-recorded only**,
  enforced server-side (no client write policy on `spend_events` / `venue_checkins` / `perk_redemptions`).
  If a guest could punch their own card, the whole thing is a free-drinks machine.
- **Legality is enforced in the DATABASE, deny-by-default.** Alcohol-promotion law is national and often
  sub-national. A trigger — not a form, not a component — decides whether a perk may exist. An unresearched
  jurisdiction returns **no row**, and no row means NO. Opening a market is a deliberate act: research it,
  add a row, cite the source (`internal/legal-and-compliance.md`). **An off-licence is NOT a quieter bar** —
  at a shop a visit *is* a purchase, so it needs its own permission (`allow_offtrade_perks`), counts visits
  only, and its reward is never alcohol, anywhere.
- **House style = liquid glass, two themes, dark-default.** Layered frosted surfaces (`.glass`/`.glass-strong`),
  one amber accent, mosaic glows amber-by-count, high-contrast text, **no** AI-slop purple/neon, no emoji as
  UI chrome. This supersedes any older "flat monochrome / no-glass" note in the north-star file.
- **Currency is `₹`** (the maintainer is in India).

## Internal working folder (`internal/`, git-ignored)

Local-only, never pushed. Holds the dense dev/AI hand-off:
- `internal/done/README.md` — session prime directives & orientation.
- `internal/done/PROGRESS.md` — the full decision trajectory + status + roadmap.
- `internal/done/ARCHITECTURE.md` — structure, conventions, data seams, recipes.

`docs/` (committed) is for *humans learning the codebase*; `internal/done/` is the *denser working memory*.
If `internal/` is missing (a fresh clone), rely on `docs/` + this file — nothing here blocks you.

## What's built vs. blocked

**Built & working (no keys):** calendar/logging/mosaic, auth + cloud sync (entries, photos, wishlist),
Together (friends/feed/cheers/comments/share), circles, parties + host-approval, split, age-gate, PWA,
Ninkasi (live when `AI_API_KEY` set, honestly "switched off" otherwise) + the two-database AI data plane,
drink canonicalization + log autocomplete + Extras, and the **Rooms/Points/Venues layer** (Phase 7):
sparks + positive-only vibe inside parties, the venue dashboard on the `bar.` subdomain (staff, rooms,
verification requests, house perks for verified venues), the public kiosk board, opt-in public profiles
(`/u/<handle>`), and gentle limits (weekly limit / dry days, derived, off by default).

**Blocked on keys/resources (not code):** live Discover venues (Google Places), payments (Stripe), the
actual model fine-tune (GPU/managed + ~500 corpus). See `docs/08-founder-playbook.md`.

**Next milestone:** follow [`docs/18-the-track.md`](docs/18-the-track.md) — the ordered plan for both apps and the
website, phase by phase, each with a gate. Phase 0 is switching the real server on (`docs/10`, `docs/14`).
