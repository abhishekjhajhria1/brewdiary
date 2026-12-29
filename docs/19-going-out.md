# 19 — Going out: a place's page, a table, the queue, a word after

People open District (Zomato's going-out app) or Swiggy Dineout to do four things: find a place, book
a table, skip standing at the door, and tell the place how it went. brewdiary now does those four —
**without the parts that make those apps bad for a drink diary**: no discounts, no cashback, no
"flat 20% off with your card", no public star ratings, and nothing earned for writing a review.

It lives in migration **`supabase/061_going_out.sql`**, the guest app (`test_m_app`), the venue app
(`mobile-bar`), and one shared file of rules (`packages/brewdiary_core/lib/going_out.dart`).

> **Why no deals?** The house rule is that *nothing rewards drinking more*. A discount on a night out
> is exactly that. Alcohol-promotion law in many places agrees (see doc 11). So a place's page is a
> **directory entry, never an offer**, and the database makes sure it stays one: the page function
> has no perk, discount or deal in it at all.

---

## 1. A place's page

**What the guest sees** (Discover → *On brewdiary* → tap a place):

- what it is and where ("Restaurant · Bandra"),
- whether it's open right now ("Open now · until 1 am"), worked out on **the place's own clock**,
- a **price band** — ₹ to ₹₹₹₹ with a word ("a treat") — for a night or a meal for two, **never a
  drink's price**,
- a short "about" (up to 280 letters) and up to six **highlights** from a fixed list (rooftop, live
  music, step-free, pure veg, …). A place can't invent its own ("free shots" is refused by the
  database),
- the week's opening hours,
- buttons: **Book a table**, **Join the queue** (only where the place has switched them on), **See
  the menu**, **Directions**.

**What the place does** (venue app → More → *Your page*, needs the "settings" permission): writes the
about, picks the price band and highlights, sets hours per day, and switches on bookings (with
"confirm each one myself" or "confirm them automatically", and the largest party it takes) and the
phone queue. All of it is **off** until they switch it on.

**Rules, enforced in the database** (`venue_page()`):

- Only **verified** places, only in a **country brewdiary is open in** (the same jurisdiction rule as
  Discover). An unresearched country shows nothing.
- No id, no perk, no offer in what it returns. Anyone (even signed out) can read it — it's a listing.

## 2. A table from the app

**The guest:** picks a day (only days the place is open), a time (only times inside its hours, at
least 15 minutes ahead and at most 60 days), the number of people (up to the place's limit), an
occasion *if they want* (birthday, anniversary, date night, work, celebrating) and a note. Then *Ask
for a table* (or *Book it*, if the place confirms automatically). The calendar shows the table on the
day, and **Going out** lists every booking with a *Cancel*.

**The place:** an **"Asking to book"** list on the venue app's Bookings screen. *Confirm*, or *Can't
do it* with a short reason the guest sees ("Private event that night"). A confirmed booking is an
ordinary booking from then on: the host screen, the clash check and the no-show numbers all work as
before.

**Rules, enforced in the database** (`request_booking()`, `answer_booking()`):

- The booking carries the guest's **display name — never a phone number** — and the occasion only if
  they picked one. Staff can't put a booking in a guest's name, and can't change why they booked.
- Inside the place's hours, 15 minutes to 60 days ahead, no more than its largest party, at most **five
  waiting bookings per person**, and one per place around the same time (no hogging tables).
- Only staff with the "seat guests" permission answer (a host, a manager — not the kitchen).
- The name is forgotten on the same 30-day clock as every booking — and **at once** if the account is
  deleted ("Party of 4").
- Asking twice with the same id (a bad signal, a double tap) never books twice.

**The place's clock.** "8:30 pm" always means 8:30 pm *at the place*, even if your phone is set to
another time zone. The phone and the database share the rule (`venue_tz()` and `within_hours()` in
SQL, `venueWall()` and `withinHours()` in Dart, with the same test cases), including European summer
time.

## 3. The queue from your phone

**The guest:** on a busy night, *Join the queue* on the place's page, with the party size. The
calendar shows "3rd in line at Soka", updating every 15 seconds while the app is open (it stops when
the tab is hidden or the phone is locked). When the host is ready the card glows, the phone buzzes,
and it says **"Your table at Soka is ready — head to the host."**

**The place:** phone joiners appear in the host's waitlist with a phone mark ("joined from their
phone") next to the walk-ins they type in. One tap on **Ready** tells the guest.

**Rules:** joining twice keeps your first place, not a second one. The name is for tonight only (the
same 20-hour sweep as every waitlist name). Staff can't add someone to the queue in a guest's name.

## 4. A quiet word after

**The guest:** after a visit, the calendar asks **"How was Terrace 9?"** Four choices (*Loved
it, Good, Okay, Not great*), a note if they like, and a switch **"Let them know it's me"** (off by
default — anonymous). *Going out* shows what they told each place and any reply.

**The place:** venue app → More → *Guest feedback* (needs the "guest card" permission — a manager,
not the kitchen): a count per feeling for the last 30 days, each word, the guest's name only where they
chose to give it, and *Reply*.

**Rules, enforced in the database:**

- Only someone who **was actually there lately**: a booking, an order or a call from the table, or a
  visit staff recorded, in the last three days. A stranger can't leave one.
- Once a day per place.
- **Private to the place.** Never public, never shown to other guests, never a star average on a page.
- **Earns nothing.** No spark, no perk, no discount for writing one. Rewarded reviews are dishonest,
  and Google's rules forbid them.
- The table has **no client access at all** (row-level security on, no policies). Every read and
  write goes through the functions, so even the owner can't see who wrote an anonymous word — not even
  with direct SQL.
- A new word pings the place's live line (060), so the inbox updates without a refresh.

---

## What we deliberately did NOT copy

| District / Dineout has | brewdiary | Why |
| --- | --- | --- |
| Flat % off, bank-card offers, cashback | Never | Nothing rewards drinking more; promotion law |
| Public star ratings and reviews | A private word to the place | Ratings become a race; reviews get bought |
| "Top picks" that are paid placements | A plain listing | A diary app recommends from *your* taste, on your phone |
| Your phone number on every booking | Your display name only | The place doesn't need it to seat you |
| Points for reviews and check-ins | Nothing | Rewarded reviews poison the signal |

## Where it lives

| What | Where |
| --- | --- |
| Tables, functions, rules | `supabase/061_going_out.sql` |
| Hours, the place's clock, bookable times, the words | `packages/brewdiary_core/lib/going_out.dart` (tests: `packages/brewdiary_core/test/going_out_test.dart`) |
| Guest: data calls | `test_m_app/lib/data/going_out.dart` |
| Guest: the page, the sheets, Going out, the calendar card | `test_m_app/lib/ui/screens/going_out_screen.dart` |
| Venue: Your page, Guest feedback | `mobile-bar/lib/ui/screens/page_setup_screen.dart`, `feedback_screen.dart` |
| Venue: asking to book, ready in the queue | `mobile-bar/lib/ui/screens/bookings_screen.dart`, `waitlist_screen.dart` |
| Checks | `npm run db:audit` (the 061 section), `npm run db:verify` (scene 30), `test_m_app/test/going_out_test.dart`, `mobile-bar/test/going_out_test.dart`, the live walk in `test_m_app/test/live/live_test.dart` |

## Switching it on

1. **The maintainer** runs the migration on the live database: `node scripts/db.mjs supabase/061_going_out.sql`
   (after 060). Then `npm run db:audit` should be all green.
2. **Each place** opens the venue app → More → *Your page*, fills it in, and switches on bookings and/or
   the queue. Nothing shows to guests until it's verified and switched on.

## What could come next

- **A reminder** the afternoon of a booking, and the "your table is ready" buzz when the app is closed —
  both need push notifications (Firebase Cloud Messaging), which aren't set up yet.
- **"Running 10 minutes late"** — one tap from the booking card, shown on the host screen.
- **The page on the website** (`bwdy.site/v/<slug>`), so a link shared in a chat opens it without the app.
- **Deposits for big parties** — needs a payment provider (Razorpay / Stripe), which is blocked on keys.
