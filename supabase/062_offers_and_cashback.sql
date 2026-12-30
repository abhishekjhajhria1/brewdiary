-- ============================================================================
-- brewdiary — RUNNING LATE, OFFERS, AND CASHBACK WITH A DATE TO SPEND IT BY (062).
--
-- What a guest gets from Zomato's dining side, on brewdiary:
--
--   • RUNNING LATE. A guest with a table tonight taps "Running late" and picks 5 to 90
--     minutes; the host sees "running 15 min late" on the booking at once (the bookings
--     signal, 060). Only the guest says it, only on their own booking, from 3 hours
--     before until an hour after.
--   • OFFERS. A place runs up to 10 at a time: a DISCOUNT ("20% off the bill", "₹300 off
--     over ₹1,500") or CASHBACK ("10% back as credit here"), with a cap, a minimum
--     bill, days of the week and a time window (happy hours) on the place's own clock,
--     start and end dates, and short terms. They show on the place's page (app and
--     website) and in Discover.
--   • CASHBACK AS CREDIT, WITH A DATE TO SPEND IT BY. Cashback lands as credit at that
--     place that runs out after the offer's days (30 by default). The guest sees each
--     credit, what's left and when it runs out; the place takes it off a later bill.
--     A manager can also give credit as a goodwill gesture.
--
-- How it stays honest:
--   • THE SERVER DOES THE MATHS. Staff pick the offer and the credit to use when they
--     settle the bill (settle_tab); the server checks the offer is on right now, works
--     out what it covers, the discount, the credit, what's due and the cashback, and
--     keeps them on the tab as it closed. Nothing is typed in as an amount.
--   • A GUEST NEVER WRITES THEIR OWN REWARD. Credit is added only by settle_tab (cashback)
--     or goodwill_credit, both staff functions, both finding the guest by the 6-letter
--     code on their card (valid 10 minutes). A staff member can't settle their own bill
--     with an offer or credit. The wallet tables have NO client policy at all.
--   • DERIVED, NEVER STORED. A credit's balance is what it was minus what was spent from
--     it; expired credit is simply past its date. Spending takes the credit that runs out
--     first.
--   • WHERE THE LAW SAYS SO, NOT ON ALCOHOL. An offer covers alcohol only where the
--     country's (or state's) row in jurisdiction_policy allows an alcoholic reward
--     (allow_alcohol_reward). Elsewhere it covers the food and soft drinks on the bill,
--     and the page says so. Opening a market for drink offers is one row, decided
--     before launch.
--
-- Runs on 002..061.
-- ============================================================================

-- ── 1. running late ─────────────────────────────────────────────────────────
alter table public.reservations add column if not exists late_min int check (late_min is null or late_min between 5 and 90);
alter table public.reservations add column if not exists late_at timestamptz;

-- The guard (061) now keeps "running late" the guest's too.
create or replace function public.reservations_who_guard()
returns trigger language plpgsql set search_path = public as $$
begin
  if coalesce(current_setting('brewdiary.going_out', true), '') <> 'on' then
    if tg_op = 'INSERT' and (new.booked_by is not null or new.source <> 'staff' or new.status = 'requested' or new.late_min is not null) then
      raise exception 'a booking from the app is made by the guest' using errcode = '42501';
    end if;
    -- (booked_by going to NULL is the account being deleted — always allowed.)
    if tg_op = 'UPDATE' and ((new.booked_by is distinct from old.booked_by and new.booked_by is not null)
                             or new.source is distinct from old.source or new.occasion is distinct from old.occasion
                             or new.late_min is distinct from old.late_min or new.late_at is distinct from old.late_at) then
      raise exception 'who booked, why, and whether they''re running late is the guest''s' using errcode = '42501';
    end if;
  end if;
  if tg_op = 'UPDATE' and old.booked_by is not null and new.booked_by is null then
    new.name := 'Party of ' || new.party;
    new.occasion := null;
    new.note := null;
  end if;
  return new;
end; $$;

create or replace function public.running_late(bid uuid, by_min int)
returns void language plpgsql security definer set search_path = public as $$
declare
  r public.reservations;
begin
  if auth.uid() is null then raise exception 'sign in first'; end if;
  select * into r from public.reservations where id = bid and booked_by = auth.uid();
  if r.id is null then raise exception 'that isn''t your booking'; end if;
  if r.status not in ('requested', 'booked') then raise exception 'that booking isn''t waiting for you any more'; end if;
  if r.starts_at > now() + interval '3 hours' or r.starts_at < now() - interval '1 hour' then
    raise exception 'you can say you''re running late from 3 hours before your table until an hour after';
  end if;
  if by_min is null or by_min < 5 or by_min > 90 then raise exception 'between 5 and 90 minutes'; end if;
  perform set_config('brewdiary.going_out', 'on', true);
  update public.reservations set late_min = by_min, late_at = now() where id = bid;
  perform set_config('brewdiary.going_out', '', true);
end; $$;

drop function if exists public.my_bookings();
create function public.my_bookings()
returns table (id uuid, venue text, slug text, country text, starts_at timestamptz, party int, status text, occasion text, note text, decline_reason text, late_min int)
language sql stable security definer set search_path = public as $$
  select r.id, v.name, v.slug, v.country, r.starts_at, r.party, r.status, r.occasion, r.note, r.decline_reason, r.late_min
  from public.reservations r
  join public.venues v on v.id = r.venue_id
  where r.booked_by = auth.uid() and r.starts_at > now() - interval '30 days'
  order by r.starts_at desc
  limit 50;
$$;

-- ── 2. offers ───────────────────────────────────────────────────────────────
create table if not exists public.venue_offers (
  id          uuid primary key,                               -- client-made
  venue_id    uuid not null references public.venues(id) on delete cascade,
  title       text not null check (char_length(trim(title)) between 3 and 60),
  kind        text not null check (kind in ('discount', 'cashback')),
  value_type  text not null check (value_type in ('percent', 'flat')),
  value       numeric(10, 2) not null check (value > 0),
  max_amount  numeric(10, 2) check (max_amount is null or max_amount > 0),
  min_bill    numeric(10, 2) not null default 0 check (min_bill >= 0),
  applies_to  text not null default 'all' check (applies_to in ('all', 'food_soft')),
  days        int[] not null default '{}' check (days <@ array[1, 2, 3, 4, 5, 6, 7]),
  from_time   text check (from_time is null or from_time ~ '^([01][0-9]|2[0-3]):[0-5][0-9]$'),
  to_time     text check (to_time is null or to_time ~ '^([01][0-9]|2[0-3]):[0-5][0-9]$'),
  starts_on   date,
  ends_on     date,
  credit_days int not null default 30 check (credit_days between 1 and 365),
  terms       text check (terms is null or char_length(terms) <= 200),
  active      boolean not null default true,
  created_by  uuid references public.profiles(id) on delete set null,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now(),
  check (value_type <> 'percent' or value <= 100),
  check ((from_time is null) = (to_time is null)),
  check (ends_on is null or starts_on is null or ends_on >= starts_on)
);
create index if not exists venue_offers_venue_idx on public.venue_offers (venue_id, active);
alter table public.venue_offers enable row level security;
drop policy if exists venue_offers_staff_read on public.venue_offers;
create policy venue_offers_staff_read on public.venue_offers for select to authenticated
  using (public.venue_can(venue_id, auth.uid(), 'perks.edit') or public.venue_can(venue_id, auth.uid(), 'payments.take'));
-- No write policy: save_offer() and set_offer_active() only. Guests read offers through
-- venue_page() and discover_venues().

-- Is the offer on at [at], on the place's clock? (Days and the time window are the
-- place's; a window like 22:00–02:00 runs past midnight and counts by its start day.)
create or replace function public.offer_live(o public.venue_offers, at timestamptz, country text)
returns boolean language plpgsql stable set search_path = public as $$
declare
  loc timestamp := at at time zone public.venue_tz(country);
  t int := extract(hour from loc)::int * 60 + extract(minute from loc)::int;
  d int := extract(isodow from loc)::int;
  f int; e int; day int := d;
begin
  if not o.active then return false; end if;
  if o.from_time is not null then
    f := split_part(o.from_time, ':', 1)::int * 60 + split_part(o.from_time, ':', 2)::int;
    e := split_part(o.to_time, ':', 1)::int * 60 + split_part(o.to_time, ':', 2)::int;
    if e > f then
      if not (t >= f and t < e) then return false; end if;
    else
      if not (t >= f or t < e) then return false; end if;
      if t < e then day := case when d = 1 then 7 else d - 1 end; end if; -- after midnight: last night's window
    end if;
  end if;
  if cardinality(o.days) > 0 and not (day = any(o.days)) then return false; end if;
  if o.starts_on is not null and loc::date < o.starts_on then return false; end if;
  if o.ends_on is not null and loc::date > o.ends_on then return false; end if;
  return true;
end; $$;

-- Does an offer here cover alcohol? Only where the law allows an alcoholic reward.
create or replace function public.offers_cover_alcohol(vid uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select coalesce((select p.allow_alcohol_reward from public.venues v, public.perk_policy(v.country, v.region) p where v.id = vid), false);
$$;

-- A place adds or changes an offer.
create or replace function public.save_offer(vid uuid, o jsonb)
returns uuid language plpgsql security definer set search_path = public as $$
declare
  new_id uuid := coalesce(nullif(o->>'id', '')::uuid, gen_random_uuid());
  have public.venue_offers;
  ds int[];
begin
  if not public.venue_can(vid, auth.uid(), 'perks.edit') then
    raise exception 'your role here doesn''t run offers' using errcode = '42501';
  end if;
  select * into have from public.venue_offers where id = new_id;
  if have.id is not null and have.venue_id <> vid then raise exception 'that offer isn''t this place''s'; end if;
  if have.id is null and coalesce((o->>'active')::boolean, true)
     and (select count(*) from public.venue_offers where venue_id = vid and active) >= 10 then
    raise exception 'up to 10 offers at a time — switch one off first';
  end if;
  select coalesce(array_agg(x::int order by x::int), '{}') into ds from jsonb_array_elements_text(coalesce(o->'days', '[]'::jsonb)) x;
  insert into public.venue_offers (id, venue_id, title, kind, value_type, value, max_amount, min_bill, applies_to, days,
                                   from_time, to_time, starts_on, ends_on, credit_days, terms, active, created_by)
  values (new_id, vid, trim(o->>'title'), o->>'kind', o->>'value_type', (o->>'value')::numeric, nullif(o->>'max_amount', '')::numeric,
          coalesce(nullif(o->>'min_bill', '')::numeric, 0), coalesce(o->>'applies_to', 'all'), ds,
          nullif(o->>'from_time', ''), nullif(o->>'to_time', ''), nullif(o->>'starts_on', '')::date, nullif(o->>'ends_on', '')::date,
          coalesce(nullif(o->>'credit_days', '')::int, 30), nullif(trim(coalesce(o->>'terms', '')), ''), coalesce((o->>'active')::boolean, true), auth.uid())
  on conflict (id) do update set
    title = excluded.title, kind = excluded.kind, value_type = excluded.value_type, value = excluded.value,
    max_amount = excluded.max_amount, min_bill = excluded.min_bill, applies_to = excluded.applies_to, days = excluded.days,
    from_time = excluded.from_time, to_time = excluded.to_time, starts_on = excluded.starts_on, ends_on = excluded.ends_on,
    credit_days = excluded.credit_days, terms = excluded.terms, active = excluded.active, updated_at = now();
  return new_id;
end; $$;

create or replace function public.set_offer_active(offer uuid, on_now boolean)
returns void language plpgsql security definer set search_path = public as $$
declare
  o public.venue_offers;
begin
  select * into o from public.venue_offers where id = offer;
  if o.id is null or not public.venue_can(o.venue_id, auth.uid(), 'perks.edit') then
    raise exception 'your role here doesn''t run offers' using errcode = '42501';
  end if;
  if on_now and not o.active and (select count(*) from public.venue_offers where venue_id = o.venue_id and active) >= 10 then
    raise exception 'up to 10 offers at a time — switch one off first';
  end if;
  update public.venue_offers set active = on_now, updated_at = now() where id = offer;
end; $$;

-- What a guest sees of a place's offers: the ones running or coming up, never who used them.
create or replace function public.venue_offers_public(vid uuid)
returns jsonb language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object(
           'title', o.title, 'kind', o.kind, 'value_type', o.value_type, 'value', o.value, 'max_amount', o.max_amount,
           'min_bill', o.min_bill, 'applies_to', o.applies_to, 'days', to_jsonb(o.days), 'from_time', o.from_time, 'to_time', o.to_time,
           'starts_on', o.starts_on, 'ends_on', o.ends_on, 'credit_days', o.credit_days, 'terms', o.terms,
           'live_now', public.offer_live(o, now(), v.country)
         ) order by public.offer_live(o, now(), v.country) desc, o.kind, o.value desc), '[]'::jsonb)
  from public.venue_offers o
  join public.venues v on v.id = o.venue_id
  where o.venue_id = vid and o.active and (o.ends_on is null or o.ends_on >= (now() at time zone public.venue_tz(v.country))::date);
$$;

-- The page (061) now carries the offers, and whether they cover drinks here.
create or replace function public.venue_page(in_slug text)
returns jsonb language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
    'name', v.name, 'slug', v.slug, 'kind', v.kind, 'city', v.city, 'country', v.country,
    'about', v.about, 'price_band', v.price_band, 'highlights', to_jsonb(v.highlights), 'hours', v.hours,
    'serves_alcohol', v.serves_alcohol, 'currency', v.currency,
    'bookings_open', v.bookings_open, 'bookings_auto', v.bookings_auto, 'booking_max_party', v.booking_max_party,
    'queue_open', v.queue_open,
    'has_menu', exists (select 1 from public.venue_menu_items i where i.venue_id = v.id and i.available),
    'offers', public.venue_offers_public(v.id),
    'offers_cover_alcohol', public.offers_cover_alcohol(v.id)
  )
  from public.venues v
  join public.jurisdiction_policy jp on jp.country = v.country and jp.region = ''
  where v.slug = lower(trim(in_slug))
    and v.verified
    and (jp.allow_perks or public.venue_legal_class(v.kind, v.serves_alcohol) = 'no_alcohol');
$$;

-- Discover shows a place's best offer running today, like any going-out app.
drop function if exists public.discover_venues(text, int) cascade;
create function public.discover_venues(in_country text default null, lim int default 30)
returns table (name text, slug text, city text, country text, kind text, open_tonight boolean, offer text)
language sql stable security definer set search_path = public as $$
  select v.name,
         v.slug,
         v.city,
         v.country,
         v.kind,
         exists (
           select 1 from public.parties r
           where r.venue_id = v.id
             and r.date >= current_date - 1
             and public.board_live(r)
         ) as open_tonight,
         (select o.title from public.venue_offers o
           where o.venue_id = v.id and o.active
             and (o.ends_on is null or o.ends_on >= (now() at time zone public.venue_tz(v.country))::date)
             and (o.starts_on is null or o.starts_on <= (now() at time zone public.venue_tz(v.country))::date)
           order by public.offer_live(o, now(), v.country) desc, o.value desc
           limit 1) as offer
  from public.venues v
  join public.jurisdiction_policy jp
    on jp.country = v.country
   and jp.region  = ''
  where v.verified
    and (jp.allow_perks or public.venue_legal_class(v.kind, v.serves_alcohol) = 'no_alcohol')
    and (in_country is null or v.country = upper(in_country))
  order by open_tonight desc, (select count(*) from public.venue_offers o where o.venue_id = v.id and o.active) > 0 desc, v.name
  limit greatest(least(coalesce(lim, 30), 100), 1);
$$;

-- ── 3. credit: cashback with a date to spend it by ──────────────────────────
create table if not exists public.wallet_credits (
  id          uuid primary key default gen_random_uuid(),
  user_id     uuid not null references public.profiles(id) on delete cascade,
  venue_id    uuid not null references public.venues(id) on delete cascade,
  amount      numeric(10, 2) not null check (amount > 0),
  reason      text not null check (reason in ('cashback', 'goodwill')),
  offer_id    uuid references public.venue_offers(id) on delete set null,
  tab_id      uuid references public.tabs(id) on delete set null,
  note        text check (note is null or char_length(note) <= 120),
  created_by  uuid references public.profiles(id) on delete set null,
  created_at  timestamptz not null default now(),
  expires_at  timestamptz not null
);
create index if not exists wallet_credits_user_idx on public.wallet_credits (user_id, venue_id, expires_at);
create table if not exists public.wallet_spends (
  id          uuid primary key default gen_random_uuid(),
  credit_id   uuid not null references public.wallet_credits(id) on delete cascade,
  user_id     uuid not null references public.profiles(id) on delete cascade,
  venue_id    uuid not null references public.venues(id) on delete cascade,
  tab_id      uuid references public.tabs(id) on delete set null,
  amount      numeric(10, 2) not null check (amount > 0),
  created_by  uuid references public.profiles(id) on delete set null,
  created_at  timestamptz not null default now()
);
create index if not exists wallet_spends_credit_idx on public.wallet_spends (credit_id);
alter table public.wallet_credits enable row level security;
alter table public.wallet_spends enable row level security;
-- Deliberately NO policy on either: nobody reads or writes them directly. The functions
-- below are the only doors — a guest can never write their own credit.

-- What's left of each live credit (derived: what it was, minus what was spent from it).
create or replace function public.credit_left(cid uuid)
returns numeric language sql stable security definer set search_path = public as $$
  select c.amount - coalesce((select sum(s.amount) from public.wallet_spends s where s.credit_id = c.id), 0)
  from public.wallet_credits c where c.id = cid;
$$;

create or replace function public.wallet_balance(who uuid, vid uuid)
returns numeric language sql stable security definer set search_path = public as $$
  select coalesce(sum(public.credit_left(c.id)), 0)
  from public.wallet_credits c
  where c.user_id = who and c.venue_id = vid and c.expires_at > now();
$$;

-- The guest's credit: every credit from the last 90 days, what's left, when it runs out.
create or replace function public.my_wallet()
returns table (id uuid, venue text, slug text, currency text, amount numeric, remaining numeric, reason text, note text, created_at timestamptz, expires_at timestamptz, state text)
language sql stable security definer set search_path = public as $$
  select c.id, v.name, v.slug, v.currency, c.amount, greatest(public.credit_left(c.id), 0), c.reason, c.note, c.created_at, c.expires_at,
         case when public.credit_left(c.id) <= 0 then 'used' when c.expires_at <= now() then 'expired' else 'live' end
  from public.wallet_credits c
  join public.venues v on v.id = c.venue_id
  where c.user_id = auth.uid() and c.created_at > now() - interval '90 days'
  order by (c.expires_at > now() and public.credit_left(c.id) > 0) desc, c.expires_at
  limit 100;
$$;

-- The guest a code belongs to (the card is valid for 10 minutes).
create or replace function public.guest_from_code(in_code text)
returns uuid language sql stable security definer set search_path = public as $$
  select g.user_id from public.guest_codes g where g.code = upper(trim(coalesce(in_code, ''))) and g.expires_at > now();
$$;

-- ── 4. the bill: offers and credit, worked out by the server ────────────────
alter table public.tabs add column if not exists offer_id uuid references public.venue_offers(id) on delete set null;
alter table public.tabs add column if not exists discount numeric(12, 2) check (discount is null or discount >= 0);
alter table public.tabs add column if not exists credit_used numeric(12, 2) check (credit_used is null or credit_used >= 0);
alter table public.tabs add column if not exists cashback numeric(12, 2) check (cashback is null or cashback >= 0);

-- Who used which offer, kept apart from the tab: floor staff read tabs, and a tab still
-- holds no guest (051). Only settle_tab writes here; nobody reads it from an app.
create table if not exists public.offer_uses (
  id         uuid primary key default gen_random_uuid(),
  offer_id   uuid not null references public.venue_offers(id) on delete cascade,
  venue_id   uuid not null references public.venues(id) on delete cascade,
  user_id    uuid not null references public.profiles(id) on delete cascade,
  tab_id     uuid references public.tabs(id) on delete set null,
  created_at timestamptz not null default now()
);
create index if not exists offer_uses_guest_idx on public.offer_uses (offer_id, user_id, created_at);
alter table public.offer_uses enable row level security;
-- NO policy: settle_tab() only.

-- Which offers a bill can take right now.
create or replace function public.bill_offers(tab uuid)
returns table (id uuid, title text, kind text, value_type text, value numeric, max_amount numeric, min_bill numeric, applies_to text, credit_days int, terms text)
language plpgsql stable security definer set search_path = public as $$
#variable_conflict use_column
declare
  t public.tabs;
  v public.venues;
begin
  select * into t from public.tabs where tabs.id = tab;
  if t.id is null or not public.venue_can(t.venue_id, auth.uid(), 'payments.take') then
    raise exception 'your role can''t settle a bill here' using errcode = '42501';
  end if;
  select * into v from public.venues where venues.id = t.venue_id;
  return query
    select o.id, o.title, o.kind, o.value_type, o.value, o.max_amount, o.min_bill, o.applies_to, o.credit_days, o.terms
    from public.venue_offers o
    where o.venue_id = t.venue_id and public.offer_live(o, now(), v.country)
    order by o.kind, o.value desc;
end; $$;

-- The bill's numbers for a guest, an offer and the credit they'd like to use.
create or replace function public.bill_math(tab uuid, offer uuid, guest uuid, want_credit numeric)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare
  t public.tabs;
  v public.venues;
  o public.venue_offers;
  alc boolean;
  sub numeric(12, 2);
  elig numeric(12, 2) := 0;
  amt numeric(12, 2) := 0;
  disc numeric(12, 2) := 0;
  cb numeric(12, 2) := 0;
  avail numeric(12, 2) := 0;
  used numeric(12, 2) := 0;
  soonest timestamptz;
  why text;
begin
  select * into t from public.tabs where id = tab;
  select * into v from public.venues where id = t.venue_id;
  alc := public.offers_cover_alcohol(v.id);
  select coalesce(sum(l.unit_price * l.qty), 0) into sub from public.order_lines l where l.tab_id = tab and l.status <> 'void';
  if offer is not null then
    select * into o from public.venue_offers where id = offer and venue_id = t.venue_id;
    if o.id is null then
      why := 'that offer isn''t this place''s';
    elsif not public.offer_live(o, now(), v.country) then
      why := 'that offer isn''t on right now';
    else
      -- What the offer covers: everything, or (by choice, or by law) the food and soft drinks.
      select coalesce(sum(l.unit_price * l.qty), 0) into elig
      from public.order_lines l
      left join public.venue_menu_items m on m.id = l.menu_item_id
      where l.tab_id = tab and l.status <> 'void'
        and ((o.applies_to = 'all' and alc)
             or not ((m.id is null and v.serves_alcohol) or (m.kind in ('beer', 'wine', 'cocktail', 'spirit') and not m.no_alcohol)));
      if elig < o.min_bill then
        why := format('the offer starts at %s on what it covers (this bill has %s)', o.min_bill, elig);
      else
        amt := case when o.value_type = 'percent' then round(elig * o.value / 100, 2) else least(o.value, elig) end;
        if o.max_amount is not null then amt := least(amt, o.max_amount); end if;
        if o.kind = 'discount' then disc := amt; else cb := amt; end if;
      end if;
    end if;
  end if;
  if guest is not null then
    avail := public.wallet_balance(guest, v.id);
    select min(c.expires_at) into soonest from public.wallet_credits c
     where c.user_id = guest and c.venue_id = v.id and c.expires_at > now() and public.credit_left(c.id) > 0;
  end if;
  used := greatest(least(coalesce(want_credit, 0), avail, sub - disc), 0);
  -- Cashback is on what's paid, not on credit spent.
  cb := least(cb, greatest(sub - disc - used, 0));
  return jsonb_build_object(
    'subtotal', sub, 'covered', elig, 'discount', disc, 'credit_available', avail, 'credit_expires', soonest,
    'credit_used', used, 'due', sub - disc - used, 'cashback', cb,
    'offer_ok', offer is null or why is null, 'why', why, 'alcohol_covered', alc,
    'credit_days', case when o.id is not null then o.credit_days end
  );
end; $$;

-- Before settling: the numbers, and the guest's name from their card.
create or replace function public.bill_preview(tab uuid, guest_code text default null, offer uuid default null, use_credit numeric default 0)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare
  t public.tabs;
  guest uuid;
  who text;
begin
  select * into t from public.tabs where id = tab;
  if t.id is null or not public.venue_can(t.venue_id, auth.uid(), 'payments.take') then
    raise exception 'your role can''t settle a bill here' using errcode = '42501';
  end if;
  if nullif(trim(coalesce(guest_code, '')), '') is not null then
    guest := public.guest_from_code(guest_code);
    if guest is null then raise exception 'that card has run out — ask them to show it again'; end if;
    select p.display_name into who from public.profiles p where p.id = guest;
  end if;
  return public.bill_math(tab, offer, guest, use_credit) || jsonb_build_object('guest_name', who);
end; $$;

-- Settle with an offer and/or credit. Everything close_tab does (051), plus: the guest
-- by their card, the offer checked and worked out here, credit spent (the soonest to
-- run out first), and cashback added as credit with its date.
create or replace function public.settle_tab(tab uuid, payments jsonb default '[]'::jsonb, tip_amount numeric default null,
                                             guest_code text default null, offer uuid default null, use_credit numeric default 0)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  t public.tabs;
  o public.venue_offers;
  guest uuid;
  m jsonb;
  p jsonb;
  c record;
  left_now numeric(12, 2);
  take numeric(12, 2);
  need numeric(12, 2);
  until_at timestamptz;
begin
  select * into t from public.tabs where id = tab for update;
  if t.id is null or not public.venue_can(t.venue_id, auth.uid(), 'payments.take') then
    raise exception 'your role can''t settle a bill here' using errcode = '42501';
  end if;
  if t.status <> 'open' then raise exception 'that tab is already %', t.status; end if;
  if jsonb_typeof(payments) <> 'array' or jsonb_array_length(payments) > 12 then raise exception 'up to 12 payments'; end if;
  if tip_amount is not null and tip_amount < 0 then raise exception 'a tip can''t be negative'; end if;
  if nullif(trim(coalesce(guest_code, '')), '') is not null then
    guest := public.guest_from_code(guest_code);
    if guest is null then raise exception 'that card has run out — ask them to show it again'; end if;
    if guest = auth.uid() then raise exception 'someone else settles your own bill' using errcode = '42501'; end if;
  end if;
  if offer is not null then select * into o from public.venue_offers where id = offer and venue_id = t.venue_id; end if;
  if o.kind = 'cashback' and guest is null then raise exception 'cashback goes to the guest''s card — ask them to show it'; end if;
  if coalesce(use_credit, 0) > 0 and guest is null then raise exception 'credit is on the guest''s card — ask them to show it'; end if;
  if guest is not null and offer is not null and exists (
       select 1 from public.offer_uses u where u.offer_id = offer and u.user_id = guest and u.created_at > now() - interval '20 hours') then
    raise exception 'they''ve had this offer today already';
  end if;
  m := public.bill_math(tab, offer, guest, use_credit);
  if not (m->>'offer_ok')::boolean then raise exception '%', m->>'why'; end if;
  if coalesce(use_credit, 0) > (m->>'credit_used')::numeric + 0.005 then
    raise exception 'they have % in credit here', m->>'credit_available';
  end if;

  for p in select * from jsonb_array_elements(payments) loop
    if char_length(trim(coalesce(p->>'method', ''))) < 2 or (p->>'amount')::numeric < 0 then
      raise exception 'each payment needs a method and an amount';
    end if;
    insert into public.tab_payments (tab_id, venue_id, method, amount, recorded_by)
    values (tab, t.venue_id, left(trim(p->>'method'), 20), (p->>'amount')::numeric, auth.uid());
  end loop;

  -- Spend credit: the one that runs out first, first.
  need := (m->>'credit_used')::numeric;
  if need > 0 then
    for c in select w.id, w.expires_at from public.wallet_credits w
              where w.user_id = guest and w.venue_id = t.venue_id and w.expires_at > now()
              order by w.expires_at, w.created_at loop
      exit when need <= 0;
      left_now := public.credit_left(c.id);
      continue when left_now <= 0;
      take := least(left_now, need);
      insert into public.wallet_spends (credit_id, user_id, venue_id, tab_id, amount, created_by)
      values (c.id, guest, t.venue_id, tab, take, auth.uid());
      need := need - take;
    end loop;
  end if;

  -- Cashback lands as credit here, with a date to spend it by.
  if (m->>'cashback')::numeric > 0 then
    until_at := now() + make_interval(days => o.credit_days);
    insert into public.wallet_credits (user_id, venue_id, amount, reason, offer_id, tab_id, created_by, expires_at)
    values (guest, t.venue_id, (m->>'cashback')::numeric, 'cashback', offer, tab, auth.uid(), until_at);
  end if;

  if guest is not null and offer is not null then
    insert into public.offer_uses (offer_id, venue_id, user_id, tab_id) values (offer, t.venue_id, guest, tab);
  end if;
  update public.tabs set status = 'closed', closed_by = auth.uid(), closed_at = now(), subtotal = (m->>'subtotal')::numeric,
         tip = tip_amount, offer_id = offer, discount = (m->>'discount')::numeric,
         credit_used = (m->>'credit_used')::numeric, cashback = (m->>'cashback')::numeric
   where id = tab;
  return m || jsonb_build_object('cashback_until', until_at);
end; $$;

-- A manager gives credit as a goodwill gesture ("sorry about the wait").
create or replace function public.goodwill_credit(vid uuid, guest_code text, amt numeric, words text default null, days int default 30)
returns timestamptz language plpgsql security definer set search_path = public as $$
declare
  guest uuid;
  until_at timestamptz;
begin
  if not public.venue_can(vid, auth.uid(), 'perks.edit') then
    raise exception 'your role here can''t give credit' using errcode = '42501';
  end if;
  guest := public.guest_from_code(guest_code);
  if guest is null then raise exception 'that card has run out — ask them to show it again'; end if;
  if guest = auth.uid() then raise exception 'you can''t give yourself credit' using errcode = '42501'; end if;
  if amt is null or amt <= 0 or amt > 10000 then raise exception 'credit from 1 to 10,000'; end if;
  if days is null or days < 1 or days > 365 then raise exception 'from 1 to 365 days'; end if;
  until_at := now() + make_interval(days => days);
  insert into public.wallet_credits (user_id, venue_id, amount, reason, note, created_by, expires_at)
  values (guest, vid, round(amt, 2), 'goodwill', nullif(left(trim(coalesce(words, '')), 120), ''), auth.uid(), until_at);
  return until_at;
end; $$;

-- How the offers are doing (counts and money, never a guest).
create or replace function public.venue_offer_stats(vid uuid, span int default 30)
returns table (offer_id uuid, title text, kind text, active boolean, bills int, discount numeric, cashback numeric, sales numeric)
language plpgsql stable security definer set search_path = public as $$
#variable_conflict use_column
begin
  if not public.venue_can(vid, auth.uid(), 'perks.edit') then
    raise exception 'your role here doesn''t run offers' using errcode = '42501';
  end if;
  return query
    select o.id, o.title, o.kind, o.active,
           count(t.id)::int, coalesce(sum(t.discount), 0), coalesce(sum(t.cashback), 0), coalesce(sum(t.subtotal), 0)
    from public.venue_offers o
    left join public.tabs t on t.offer_id = o.id and t.status = 'closed' and t.closed_at > now() - make_interval(days => greatest(least(span, 365), 1))
    where o.venue_id = vid
    group by o.id
    order by o.active desc, count(t.id) desc;
end; $$;

-- The place's credit book: what's out, what came back, what ran out (totals only).
create or replace function public.venue_credit_totals(vid uuid)
returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  if not public.venue_can(vid, auth.uid(), 'perks.edit') then
    raise exception 'your role here doesn''t run offers' using errcode = '42501';
  end if;
  return jsonb_build_object(
    'outstanding', (select coalesce(sum(greatest(public.credit_left(c.id), 0)), 0) from public.wallet_credits c where c.venue_id = vid and c.expires_at > now()),
    'given_30d', (select coalesce(sum(c.amount), 0) from public.wallet_credits c where c.venue_id = vid and c.created_at > now() - interval '30 days'),
    'spent_30d', (select coalesce(sum(s.amount), 0) from public.wallet_spends s where s.venue_id = vid and s.created_at > now() - interval '30 days'),
    'expired_30d', (select coalesce(sum(greatest(public.credit_left(c.id), 0)), 0) from public.wallet_credits c
                     where c.venue_id = vid and c.expires_at <= now() and c.expires_at > now() - interval '30 days')
  );
end; $$;

-- ── grants ──────────────────────────────────────────────────────────────────
do $$
declare
  f text;
begin
  foreach f in array array[
    'public.running_late(uuid, int)', 'public.my_bookings()', 'public.save_offer(uuid, jsonb)', 'public.set_offer_active(uuid, boolean)',
    'public.my_wallet()', 'public.bill_offers(uuid)', 'public.bill_preview(uuid, text, uuid, numeric)',
    'public.settle_tab(uuid, jsonb, numeric, text, uuid, numeric)', 'public.goodwill_credit(uuid, text, numeric, text, int)',
    'public.venue_offer_stats(uuid, int)', 'public.venue_credit_totals(uuid)'
  ] loop
    execute format('revoke all on function %s from public', f);
    if exists (select 1 from pg_roles where rolname = 'anon') then execute format('revoke all on function %s from anon', f); end if;
    execute format('grant execute on function %s to authenticated', f);
  end loop;
  -- For anyone, signed in or not: the page and Discover.
  foreach f in array array['public.venue_page(text)', 'public.discover_venues(text, int)'] loop
    execute format('revoke all on function %s from public', f);
    execute format('grant execute on function %s to anon, authenticated', f);
  end loop;
  -- Helpers: never called from an app (they'd tell anyone anyone's balance).
  foreach f in array array[
    'public.offer_live(public.venue_offers, timestamptz, text)', 'public.offers_cover_alcohol(uuid)', 'public.venue_offers_public(uuid)',
    'public.credit_left(uuid)', 'public.wallet_balance(uuid, uuid)', 'public.guest_from_code(text)', 'public.bill_math(uuid, uuid, uuid, numeric)'
  ] loop
    execute format('revoke all on function %s from public', f);
    if exists (select 1 from pg_roles where rolname = 'anon') then execute format('revoke all on function %s from anon', f); end if;
    if exists (select 1 from pg_roles where rolname = 'authenticated') then execute format('revoke all on function %s from authenticated', f); end if;
  end loop;
end $$;
