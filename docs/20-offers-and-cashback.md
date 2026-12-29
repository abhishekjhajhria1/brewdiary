# 20 — Offers, cashback with a date to spend it by, and running late

What Zomato's dining side gives a guest — "20% off the bill", "10% back as credit, use it within 30 days",
happy hours — built into brewdiary, plus a **Running late** button and a place's page on the website.
It lives in migration **`supabase/062_offers_and_cashback.sql`**, both apps, and the website.

> **A rule changed to make this.** Until December 2026 the house rule was "nothing rewards drinking
> more", so there were no deals at all. The maintainer retired it: build the best version first, then
> decide each market's rules before launching there. Two things stay, because they're engineering, not
> taste: **the server works out every reward** (a guest can never write their own), and **whether an
> offer covers alcohol is one row per country or state** (`jurisdiction_policy.allow_alcohol_reward`).

---

## 1. Offers

**The place** (venue app → More → *Offers & cashback*, needs the "perks" permission — an owner or
manager) runs up to **10 offers** at a time. Each one is:

| Part | Choices |
| --- | --- |
| Kind | **Discount** (comes off the bill) or **Cashback** (comes back as credit at this place) |
| Amount | a **percent** (1–100) or a **flat** amount |
| Up to | an optional cap ("up to ₹500") |
| Bills over | an optional minimum ("on bills over ₹1,500") |
| Covers | **the whole bill**, or **food and soft drinks** only |
| Days | any days of the week (none picked = every day) |
| Hours | optional: a time window on the place's own clock (happy hours; 22:00–02:00 runs past midnight) |
| Runs | until stopped, or for a week / a month / three months |
| Cashback credit | spend within 7, 14, 30, 60 or 90 days |
| Terms | a short line ("Not with other offers") |

While you make it, the editor shows exactly what guests will see ("20% off · up to ₹500 · Mon–Thu,
6 pm – 8 pm"). The same screen shows **how each offer did** over 30 days (bills, sales, given off, given
back) and **the credit book** (out with guests now, given, spent here, ran out unspent).

**The guest** sees offers on the place's page (app and website), with "on now" when one is running, and
the place's best offer next to its name in Discover.

## 2. At the bill — the server does the maths

When staff settle a bill (venue app → a tab → *Settle and close*):

1. **The guest's card** (optional): the guest shows the 6-letter code from their guest card in the app;
   staff type it and tap *Check*. The sheet shows "Meera's card · ₹130 credit here, runs out in 5 days".
2. **An offer**: the offers running right now appear as chips; staff tap one.
3. **Their credit**: a switch, "Use their credit".
4. The sheet shows **Total, Offer −, Their credit −, Due**, and "₹78 goes back to Meera as credit, to
   spend within 30 days". Staff take the payment for what's due, the same way as any bill.

None of those numbers are typed. `bill_preview()` and `settle_tab()` work them out on the server:

- The offer must be **on right now** (days, hours, dates — on the place's clock).
- What it **covers**: the whole bill, or (by the place's choice, or where the law says so) only the
  food and soft drinks. A drink counts as alcohol when its menu item is a beer, wine, cocktail or spirit
  that isn't marked alcohol-free.
- The **minimum bill** and the **cap** apply to what it covers.
- **Credit spent** is never more than they have or more than the bill, and it takes the credit that runs
  out first.
- **Cashback** is on what's actually paid, not on credit spent, and lands as credit **at this place** with
  its date.
- One guest, one offer, **once a day**.
- **Nobody settles their own bill** with an offer or credit (a staff member who's also a guest).
- Cashback and credit need the **guest's card** — no card, no credit.

The tab keeps what happened (the offer, the discount, the credit used, the cashback) as it closed. The
tab still holds **no guest**: who used which offer is kept apart (`offer_uses`), where floor staff can't
read it.

## 3. Credit — cashback with a date to spend it by

Credit is **for one place**, and it **runs out on its date**. It comes from:

- **cashback** on a bill (the offer's days to spend it), or
- **goodwill** from a manager ("Sorry about the wait" — venue app → Offers & cashback → *Give a guest
  credit*: the code on their card, an amount up to 10,000, why, and how long).

**The guest** sees it in the app: *Going out* → **Your credit** — "₹30 at Soka · cashback · runs out in 3
days · of ₹130", goodwill with the place's note, and spent or expired credit greyed. When credit has a
week or less left, the **calendar** says so: "₹30 credit at Soka — runs out in 3 days — show your guest
card when you pay."

**How it's kept:** two tables, `wallet_credits` (each credit: how much, where, until when) and
`wallet_spends` (what was taken from which credit, on which bill). A credit's balance is **worked out**
(what it was, minus what was spent from it); expired credit is simply past its date. Both tables have
row-level security on and **no policies at all** — no app can read or write them directly, only the
functions (`my_wallet()` for the guest, `settle_tab()` and `goodwill_credit()` for staff).

> **Platform-wide credit** (usable at any place, like Zomato Money) needs brewdiary to settle money with
> each venue — that waits on a payment provider (Razorpay / Stripe). Today's credit is per place, funded
> by that place.

## 4. Running late

A guest with a table tonight taps **Running late** on the booking card (the calendar's card, *Going
out*, or the place's page) and picks 5, 10, 15, 20, 30, 45 or 60 minutes. The host's Bookings list shows
"Running 15 min late — told you from the app" at once (it pings the bookings signal, 060). Only the guest
can say it, only on their own booking, from **3 hours before until an hour after** the time.

## 5. A place's page on the website

`bwdy.site/v/<slug>` shows the same page as the app: what it is and where, open now or when it opens (on
the place's clock), the price band, about, highlights, **offers**, the week's hours, the menu and
directions. Signed in, a guest can **book a table** (days and times the place keeps, party size, occasion,
a note) or **join tonight's queue**. With the app installed, the link opens the app instead (the app-link
files and the Android manifest list `/v/*`).

The hours, the place's clock and the offer words on the website are a twin of the apps' shared code
(`src/lib/goingOut.ts` ↔ `packages/brewdiary_core/lib/going_out.dart` and `offers.dart`), with the same
test cases on both sides.

## 6. Alcohol, by market

`offers_cover_alcohol(venue)` reads the country's (or state's) row in `jurisdiction_policy`:

- **India** (`allow_alcohol_reward = true`): an offer covers the whole bill, drinks included.
- **UK, Ireland, Australia, Canada, much of Europe, US-MA, US-UT** (`false`): an offer covers the food and
  soft drinks only, and the page says "Here, offers cover food and soft drinks".

Decide per market before launch. Things worth checking for each one:

- **India, state by state.** Several excise departments restrict liquor discounts — Delhi's 2022 order
  on retail vends, for example. Bars' happy hours are common; bottle-shop discounts may not be allowed.
  Alcohol **advertising** is restricted nationally, so an offer's title shown in Discover should say
  "20% off the bill", not "50% off beer".
- **UK**: the mandatory licensing conditions ban "irresponsible promotions" (drinks free or discounted
  for buying more drinks).
- **Ireland**: minimum unit pricing, and loyalty rewards on alcohol are banned.

Changing a market is one row: `update jurisdiction_policy set allow_alcohol_reward = … where country = …`.

## Where it lives

| What | Where |
| --- | --- |
| Tables, functions, rules | `supabase/062_offers_and_cashback.sql` |
| Offer words, bill maths, credit words (apps) | `packages/brewdiary_core/lib/offers.dart` (tests: `test/offers_test.dart`) |
| The same for the website, plus the page | `src/lib/goingOut.ts` (tests: `tests/goingOut.test.ts`), `src/app/v/[slug]`, `src/components/venue-page/` |
| Venue app | `mobile-bar/lib/ui/screens/offers_screen.dart`, the settle sheet in `tab_screen.dart`, `bookings_screen.dart` |
| Guest app | `test_m_app/lib/data/going_out.dart` (`WalletApi`, `runningLate`), `going_out_screen.dart` |
| Checks | `npm run db:audit` (the 062 section), `npm run db:verify` (scene 31), both apps' `offers` / `going_out` tests, the live walk in `test_m_app/test/live/live_test.dart` |

## Switching it on

1. The maintainer runs `node scripts/db.mjs supabase/062_offers_and_cashback.sql` (after 060 and 061), then
   `npm run db:audit`.
2. A place opens More → *Offers & cashback* and starts an offer.
