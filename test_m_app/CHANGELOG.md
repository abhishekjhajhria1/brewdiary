# Changes to the users app

What changed in `test_m_app/`, newest first, and the goal behind each change. The plan for what comes
next is [`IMPROVEMENTS.md`](IMPROVEMENTS.md).

## 30 December 2026 (later) — the taste passport, redrawn

- **Real stamps** (`lib/ui/widgets/stamps.dart`): every kind of mile has its own rubber stamp —
  a ringed entry stamp with the place round the rim, a framed first taste, an octagon for a new kind,
  a small moon for a dry night, a ticket for a quest, a scalloped seal for a finished set, a sunburst
  for the season. Each is a little worn where the ink didn't take and tilted by its own key, so it
  always lands the same way; gilded first tastes are struck in foil with a glint.
- **A visa page** of your latest stamps, scattered in the order they were struck; the newest comes
  down on the page as it opens (still with reduce motion on). Tap any stamp to see it up close.
- **The stamp book**: every stamp, a page per month, oldest first like a real passport — swipe to
  turn a page (it swings on the spine), or use the arrows; the list view is one tap away.
- **The data page** at the top: a photo slot with your initials and the rank seal on its corner,
  name, rank, miles and since, the machine-readable strip at the foot, on engraved paper; a sheen of
  light crosses it once as it opens.
- The calendar's passport card shows the month's newest stamps; the share poster is on the same
  engraved paper, with a strip that carries only your rank, miles and tastes.
- The old unused stamp widgets in `passport.dart` are gone; `stamps.dart` replaces them.

## 30 December 2026 — your year, reminders that matter, shortcuts

- **Your year, as a story** (`lib/ui/screens/year_story.dart`, rules in `brewdiary_core/year_story.dart`):
  full-screen pages — nights logged, the drink of the year, places, mood words, the year's mosaic sweeping
  in, month by month, the longest run — ending on a card to share. Tap right for next, left for back,
  hold to pause; it stays still with reduce motion on. In December (and the first half of January) the
  calendar offers it once you've logged 3 nights; any time from You → *Your year* → *Play it*.
- **Reminders for going out** (Settings → Reminders → *Going out*, on by default): 90 minutes before a
  confirmed table ("Running late? Tap to tell them"), and when credit is about to run out — two days
  before, or six hours before if it's sooner. Tapping one opens *Going out*. Booking a table asks for
  notifications once.
- **Long-press the app icon**: Log a drink · Scan a table · Your tables · Ask Ninkasi. The shortcut
  waits for sign-in to settle, then opens the right place.

## 29 December 2026 (evening) — offers, credit, running late

- **Offers** on a place's page and next to its name in Discover: "20% off · up to ₹500 · Mon–Thu, 6 pm –
  8 pm · on now", "10% back as credit · spend within 30 days".
- **Your credit** (Going out): cashback and goodwill credit at each place, what's left and when it runs
  out; the calendar nudges when a credit has a week or less. Show your guest card when you pay.
- **Running late**: tonight's booking card offers it from 3 hours before — pick the minutes and the place
  sees it at once.
- `bwdy.site/v/<slug>` links open a place's page in the app.

## 29 December 2026 (later) — going out

What people open District or Dineout for, the brewdiary way (`docs/19`, migration 061):

- **A place's page** (Discover → *On brewdiary* → a place): open now or when it opens — on the place's
  own clock — a price band, highlights, the week's hours, the menu and directions. A listing, never an
  offer.
- **Book a table**: only days and times the place keeps, up to its largest party, an occasion and a
  note if you like. The place confirms (or confirms automatically); it sees your display name, never
  your number.
- **Join the queue** from the page; the calendar shows your place and glows, buzzes and says so when
  your table is ready.
- **A word after**: "How was it?" on the calendar after a visit — four choices and a note, private to
  the place, anonymous unless you say, never rewarded. Replies show in *Going out*.
- **Going out** (from Discover, or the calendar card): your tables with *Cancel*, the queue with
  *Leave*, earlier bookings, and what you told places.
- The hours, the place's clock and bookable times are shared rules in `brewdiary_core/going_out.dart`.

## 29 December 2026 — never lose a drink, open instantly, one look with the venue app

- **The outbox** (`lib/data/outbox.dart`): signed in, every add, edit and removal is kept on the phone
  and sent in order when there's a signal. A drink logged in a basement bar no longer vanishes; the
  calendar says "N changes waiting to sync" until it's sent (track review #2).
- **Opens instantly**: the profile and the diary are kept per account, so the app opens on them and the
  server fills in what changed; a failed read is never a sign-out (review #1). Signing out forgets both.
- **Photos**: decoded at the size they're drawn and kept on the phone after the first view (review #13);
  new ones upload at 1280 px.
- **Quicker**: tabs switch instantly, sheets open in 280 ms and no longer rebuild the log form on every
  keyboard frame, the press shows on touch-down, streaks and words are worked out once per change.
- **One shared look** (`packages/brewdiary_ui`) with the venue app, and "Lighter glass" in Settings.

## 1 October 2026 (evening) — a passport you use

- **Palate**: a page in the book with your flavour notes as ink bars ("Leans bitter and citrus"),
  worked out from what you log, each drink once a night (`palate()` + `FLAVOURS`, web parity).
- **Your taste**: how sweet, drinks you love, what you'd rather not have, diet, allergies — on the
  identity page and to tonight's bar (allergies and "rather not" first).
- **What the bar sees**: a live preview of exactly what's shared.
- **Next stamps**: families you haven't had that share your notes, always one alcohol-free; one tap
  puts it on your to-try list (`nextStamps()`, web parity).

## 1 October 2026 (later) — the passport in the calendar, chats, a diary never deleted, taste at the table

- **Taste passport**: a book you swipe — leather cover, identity page with a machine-readable strip,
  a visa page per year and month with rubber stamps (place, first taste, new kind, dry night). This
  month's page sits under the month grid, the year's under the mosaic (`lib/ui/widgets/passport.dart`,
  `stampsBetween()` in brewdiary_core with web parity).
- **Ninkasi keeps your chats** (`lib/data/chats.dart`): open, start new, rename, delete.
- **A fresh diary keeps everything** (055): remove = put away; clearing needs an emailed code; import adds.
- **Taste at the table** (056): asked once, then shared when a venue's menu opens; "your taste is with
  … tonight · Stop"; Settings › At the bar; "Show my guest card".
- **Photos kept for a year** (057), noted in the log sheet.
- **Lock brewdiary**, code-first sign-in, 8-character new passwords, iPhone link entitlements.

## 1 October 2026 — the book, the overlays, the maintainer's calls

**Goal:** give people something beautiful to keep and to share, as decided by the maintainer.

- **Your diary, as a book** — Settings → Your data: a minimal PDF (cover with the year's mosaic, the
  numbers, every entry month by month, places, Together, Split, to-try, what venues keep on you, the
  Ninkasi chats). `lib/data/export.dart` gathers it; `lib/ui/export/diary_book.dart` sets it; the
  `pdf` package. The JSON copy stays as "Everything as a data file".
- **Twelve photo overlays** (`lib/ui/screens/photo_studio.dart`): receipt, lineup, stats, menu, the
  haul, ticket, cheers, polaroid, film, postcard, stamp, mosaic. Lines come from the night's logs (and,
  on the night, accepted table orders); the person can tick lines off, add one, price a line or type
  the bill. The brand is a small mosaic mark and the wordmark.
- **Help train Ninkasi** stays on by default; its label now says the chats are kept on the phone and
  sent, without a name, to the training set.

## 30 September 2026 — the review, written down (no code changes)

**Goal:** agree what to fix before changing anything.

- Added [`IMPROVEMENTS.md`](IMPROVEMENTS.md): 17 changes, most important first — never losing a diary
  offline, private photos that stay private, consent that's off by default, iPhone parity, tests.

## 29 September 2026 — on branch `claude/modest-wozniak-j9o3nw`

These came in while the venue app (`mobile-bar/`) was being built. Each is listed so you can keep or
revert it on its own.

### The table's own link — `6349c76`
**Goal:** a guest at a table can see the menu with the table known, and — only if the venue switches
it on — send an order request or call staff. Staff never see who asked.
- New `lib/data/table_order.dart`; `TableMenuScreen` in `lib/ui/screens/menu_screen.dart`; the
  `/t/<code>` route in `lib/app.dart`; `/t/` links claimed in `AndroidManifest.xml`.
- Menus show the veg / non-veg / egg / vegan mark and allergens.
- Fixed a crash when a sheet with a focused text box closed (`showBdSheet` now waits for the sheet's
  closing animation before returning).
- *Not asked for by the owner.* To remove it, revert the Dart and manifest parts of that commit; the
  crash fix in `lib/ui/widgets/common.dart` is worth keeping.

### The area map's consent switch — `3aac805`
**Goal:** the neighbourhood heat map (for venues) counts only people who said yes, twice.
- A "count my nights out" switch in Settings (`settings_screen.dart`), off by default, stored in
  `profiles.share_nights_out`.

### Shared logic with the venue app — `5784674`
**Goal:** one copy of the rules both apps depend on, so the two can't drift.
- The pure logic (dates, streaks, drinks, money, jurisdiction, menus) moved from `lib/core/` to
  `packages/brewdiary_core/`; the app's imports changed, its behaviour didn't. The parity tests moved
  with it.

### Reporting a person works — `6d2d6fc`
**Goal:** the safety report reaches moderators.
- It failed every time: an upsert is also checked against read policies, and `reports` has none by
  design. It's now a plain insert, and a duplicate is answered like a success, so dedup stays silent
  (`lib/data/safety.dart`).
