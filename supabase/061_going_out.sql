-- ============================================================================
-- brewdiary — GOING OUT: A PLACE'S PAGE, A TABLE BOOKED FROM THE APP, THE QUEUE
-- FROM YOUR PHONE, AND A QUIET WORD AFTER (061).
--
-- What people use District and Swiggy Dineout for — find a place, book a table, skip
-- standing at the door, tell the place how it went — done the brewdiary way:
--
--   • A PLACE'S PAGE (venue_page). About, a price band (₹ to ₹₹₹₹, for two — never a
--     drink's price), highlights from a fixed list, opening hours, and whether it takes
--     bookings or a queue. Like Discover it is a DIRECTORY ENTRY, NEVER AN OFFER: no
--     perk, discount or deal is on it, and only verified places in a researched country
--     are shown (the same rule as discover_venues, 047).
--   • A TABLE FROM THE APP (request_booking). The place switches it on; it confirms each
--     request (or lets them confirm themselves: bookings_auto). The guest's display name
--     goes on the booking, never a phone number; an occasion ("birthday") only if they
--     typed one. Limits: 15 minutes to 60 days ahead, the place's hours, its largest
--     party, five waiting bookings per person, one per place around the same time.
--     Staff answer (answer_booking); the guest sees and cancels (my_bookings,
--     cancel_my_booking). It stays a row in reservations (058), so the host screen, the
--     clash check and no-show numbers work as before — and its name is forgotten on
--     the same 30-day clock, or AT ONCE when the account is deleted.
--   • THE QUEUE FROM YOUR PHONE (join_queue). Where the place allows it, a guest joins
--     tonight's waitlist from the place's page and watches their place in line
--     (my_queue); staff mark them READY and the phone says "your table is ready". The
--     name still outlives the night nowhere (051's 20-hour sweep).
--   • A QUIET WORD AFTER (leave_feedback). Only someone who was actually there lately
--     (a booking, an order or a call from the table, a punched visit) — one a day per
--     place. Four feelings and a note, PRIVATE TO THE PLACE, ANONYMOUS unless the guest
--     says "let them know it's me". The place reads and replies (venue_feedback_list,
--     reply_feedback); nobody else ever does. Never public, never rewarded — no spark,
--     no perk, nothing for writing one (buying or rewarding reviews poisons them, and
--     Google's rules forbid it). The table has NO client policy: every read and write
--     goes through these functions, so staff can't see who wrote it even with SQL.
--
-- Every new table the staff screens watch pings venue_signals (060). Runs on 002..060.
-- ============================================================================

-- ── 1. a place's page ───────────────────────────────────────────────────────
-- Opening hours: {"1": ["18:00", "01:00"], …} — ISO weekday (1 = Monday … 7 = Sunday)
-- to open and close, local time. A close at or before the open runs past midnight.
create or replace function public.valid_hours(h jsonb)
returns boolean language sql immutable set search_path = public as $$
  select h is null or (
    jsonb_typeof(h) = 'object'
    and not exists (
      select 1 from jsonb_each(h) e
      where e.key !~ '^[1-7]$'
         or jsonb_typeof(e.value) <> 'array'
         or jsonb_array_length(e.value) <> 2
         or (e.value->>0) !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$'
         or (e.value->>1) !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$'
    )
  );
$$;

alter table public.venues add column if not exists about text check (about is null or char_length(about) <= 280);
alter table public.venues add column if not exists price_band smallint check (price_band is null or price_band between 1 and 4);
alter table public.venues add column if not exists highlights text[] not null default '{}'
  check (highlights <@ array['live_music', 'rooftop', 'outdoor', 'sports', 'pure_veg', 'step_free', 'parking', 'family', 'quiet', 'dance_floor', 'late']::text[]
         and cardinality(highlights) <= 6);
alter table public.venues add column if not exists hours jsonb check (public.valid_hours(hours));
alter table public.venues add column if not exists bookings_open boolean not null default false;
alter table public.venues add column if not exists bookings_auto boolean not null default false;
alter table public.venues add column if not exists booking_max_party int not null default 8 check (booking_max_party between 1 and 40);
alter table public.venues add column if not exists queue_open boolean not null default false;

-- The place's own clock. Only countries brewdiary is open in need one; anywhere else
-- reads as UTC (and isn't listed at all until its jurisdiction row exists).
create or replace function public.venue_tz(country text)
returns text language sql immutable set search_path = public as $$
  select case upper(coalesce(country, ''))
    when 'IN' then 'Asia/Kolkata'
    when 'GB' then 'Europe/London'
    when 'IE' then 'Europe/Dublin'
    when 'DE' then 'Europe/Berlin'
    when 'FR' then 'Europe/Paris'
    when 'ES' then 'Europe/Madrid'
    when 'NL' then 'Europe/Amsterdam'
    when 'AE' then 'Asia/Dubai'
    when 'SG' then 'Asia/Singapore'
    else 'UTC'
  end;
$$;

-- Is [at] inside the hours the place keeps? No hours set: any time.
create or replace function public.within_hours(h jsonb, at timestamptz, country text)
returns boolean language plpgsql stable set search_path = public as $$
declare
  loc timestamp := at at time zone public.venue_tz(country);
  t int := extract(hour from loc)::int * 60 + extract(minute from loc)::int;
  d int := extract(isodow from loc)::int;
  yd int := case when d = 1 then 7 else d - 1 end;
  o int; c int;
begin
  if h is null or h = '{}'::jsonb then return true; end if;
  -- Today's opening.
  if h ? d::text then
    o := split_part(h->d::text->>0, ':', 1)::int * 60 + split_part(h->d::text->>0, ':', 2)::int;
    c := split_part(h->d::text->>1, ':', 1)::int * 60 + split_part(h->d::text->>1, ':', 2)::int;
    if (c > o and t >= o and t < c) or (c <= o and t >= o) then return true; end if;
  end if;
  -- Last night's, if it ran past midnight.
  if h ? yd::text then
    o := split_part(h->yd::text->>0, ':', 1)::int * 60 + split_part(h->yd::text->>0, ':', 2)::int;
    c := split_part(h->yd::text->>1, ':', 1)::int * 60 + split_part(h->yd::text->>1, ':', 2)::int;
    if c <= o and t < c then return true; end if;
  end if;
  return false;
end; $$;

-- The page itself. A directory entry: no id, no perk, no offer — what a guest needs to
-- decide whether to go, and whether they can book or queue.
create or replace function public.venue_page(in_slug text)
returns jsonb language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
    'name', v.name, 'slug', v.slug, 'kind', v.kind, 'city', v.city, 'country', v.country,
    'about', v.about, 'price_band', v.price_band, 'highlights', to_jsonb(v.highlights), 'hours', v.hours,
    'serves_alcohol', v.serves_alcohol, 'currency', v.currency,
    'bookings_open', v.bookings_open, 'bookings_auto', v.bookings_auto, 'booking_max_party', v.booking_max_party,
    'queue_open', v.queue_open,
    'has_menu', exists (select 1 from public.venue_menu_items i where i.venue_id = v.id and i.available)
  )
  from public.venues v
  join public.jurisdiction_policy jp on jp.country = v.country and jp.region = ''
  where v.slug = lower(trim(in_slug))
    and v.verified
    and (jp.allow_perks or public.venue_legal_class(v.kind, v.serves_alcohol) = 'no_alcohol');
$$;

-- ── 2. a table booked from the app ──────────────────────────────────────────
alter table public.reservations add column if not exists booked_by uuid references public.profiles(id) on delete set null;
alter table public.reservations add column if not exists source text not null default 'staff' check (source in ('staff', 'app'));
alter table public.reservations add column if not exists occasion text
  check (occasion is null or occasion in ('birthday', 'anniversary', 'date', 'work', 'celebration'));
alter table public.reservations add column if not exists decline_reason text check (decline_reason is null or char_length(decline_reason) <= 120);
alter table public.reservations add column if not exists answered_at timestamptz;
alter table public.reservations drop constraint if exists reservations_status_check;
alter table public.reservations add constraint reservations_status_check
  check (status in ('requested', 'booked', 'arrived', 'seated', 'no_show', 'cancelled', 'declined'));
create index if not exists reservations_booked_by_idx on public.reservations (booked_by, starts_at) where booked_by is not null;

-- Who booked is the guest's own act: no staff member (or anyone else) can put a
-- booking in a guest's name, or move one between people, from an app.
create or replace function public.reservations_who_guard()
returns trigger language plpgsql set search_path = public as $$
begin
  if coalesce(current_setting('brewdiary.going_out', true), '') <> 'on' then
    if tg_op = 'INSERT' and (new.booked_by is not null or new.source <> 'staff' or new.status = 'requested') then
      raise exception 'a booking from the app is made by the guest' using errcode = '42501';
    end if;
    -- (booked_by going to NULL is the account being deleted — always allowed.)
    if tg_op = 'UPDATE' and ((new.booked_by is distinct from old.booked_by and new.booked_by is not null)
                             or new.source is distinct from old.source or new.occasion is distinct from old.occasion) then
      raise exception 'who booked, and why, is the guest''s' using errcode = '42501';
    end if;
  end if;
  -- The account was deleted: its name goes now, not in 30 days.
  if tg_op = 'UPDATE' and old.booked_by is not null and new.booked_by is null then
    new.name := 'Party of ' || new.party;
    new.occasion := null;
    new.note := null;
  end if;
  return new;
end; $$;
drop trigger if exists reservations_who_guard on public.reservations;
create trigger reservations_who_guard before insert or update on public.reservations for each row execute function public.reservations_who_guard();

-- The 30-day forgetting (058) now takes the occasion too.
create or replace function public.reservations_forget()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  perform set_config('brewdiary.going_out', 'on', true);
  update public.reservations set phone = null
   where venue_id = new.venue_id and phone is not null and starts_at < now() - interval '1 day';
  update public.reservations set name = 'Party of ' || party, note = null, occasion = null
   where venue_id = new.venue_id and starts_at < now() - interval '30 days' and (name not like 'Party of %' or occasion is not null);
  perform set_config('brewdiary.going_out', '', true);
  return null;
end; $$;

create or replace function public.request_booking(bid uuid, in_slug text, at_time timestamptz, people int, guest_note text default null, occ text default null)
returns text language plpgsql security definer set search_path = public as $$
declare
  me uuid := auth.uid();
  v public.venues;
  who text;
  st text;
  prior public.reservations;
begin
  if me is null then raise exception 'sign in to book a table'; end if;
  select * into prior from public.reservations where id = bid;
  if prior.id is not null then
    if prior.booked_by = me then return prior.status; end if; -- a retry of my own request
    raise exception 'that booking id is taken';
  end if;
  select * into v from public.venues where slug = lower(trim(in_slug));
  if v.id is null or not v.verified or not v.bookings_open then
    raise exception 'this place isn''t taking bookings in the app';
  end if;
  if people is null or people < 1 or people > v.booking_max_party then
    raise exception 'for more than % people, call the place', v.booking_max_party;
  end if;
  if at_time < now() + interval '15 minutes' or at_time > now() + interval '60 days' then
    raise exception 'a booking is from 15 minutes to 60 days ahead';
  end if;
  if not public.within_hours(v.hours, at_time, v.country) then
    raise exception 'that''s outside the hours this place keeps';
  end if;
  if (select count(*) from public.reservations r
       where r.booked_by = me and r.status in ('requested', 'booked') and r.starts_at > now()) >= 5 then
    raise exception 'you have 5 bookings waiting already — cancel one first';
  end if;
  if exists (select 1 from public.reservations r
              where r.booked_by = me and r.venue_id = v.id and r.status in ('requested', 'booked')
                and abs(extract(epoch from r.starts_at - at_time)) < 7200) then
    raise exception 'you already have a booking here around then';
  end if;
  if occ is not null and occ not in ('birthday', 'anniversary', 'date', 'work', 'celebration') then
    raise exception 'unknown occasion';
  end if;
  select left(coalesce(nullif(trim(p.display_name), ''), 'Guest'), 40) into who from public.profiles p where p.id = me;
  st := case when v.bookings_auto then 'booked' else 'requested' end;
  perform set_config('brewdiary.going_out', 'on', true);
  insert into public.reservations (id, venue_id, name, party, starts_at, note, status, booked_by, source, occasion)
  values (bid, v.id, coalesce(who, 'Guest'), people, at_time, nullif(left(trim(coalesce(guest_note, '')), 160), ''), st, me, 'app', occ);
  perform set_config('brewdiary.going_out', '', true);
  return st;
end; $$;

create or replace function public.my_bookings()
returns table (id uuid, venue text, slug text, country text, starts_at timestamptz, party int, status text, occasion text, note text, decline_reason text)
language sql stable security definer set search_path = public as $$
  -- The place's country, so the phone shows the time on the place's clock.
  select r.id, v.name, v.slug, v.country, r.starts_at, r.party, r.status, r.occasion, r.note, r.decline_reason
  from public.reservations r
  join public.venues v on v.id = r.venue_id
  where r.booked_by = auth.uid() and r.starts_at > now() - interval '30 days'
  order by r.starts_at desc
  limit 50;
$$;

create or replace function public.cancel_my_booking(bid uuid)
returns void language plpgsql security definer set search_path = public as $$
begin
  update public.reservations set status = 'cancelled'
   where id = bid and booked_by = auth.uid() and status in ('requested', 'booked') and starts_at > now();
  if not found then raise exception 'that booking can''t be cancelled now'; end if;
end; $$;

-- Staff answer a request: yes, or no with an optional reason the guest sees.
create or replace function public.answer_booking(bid uuid, yes boolean, reason text default null)
returns void language plpgsql security definer set search_path = public as $$
declare
  r public.reservations;
begin
  select * into r from public.reservations where id = bid;
  if r.id is null or not public.venue_can(r.venue_id, auth.uid(), 'guests.seat') then
    raise exception 'your role here can''t answer bookings' using errcode = '42501';
  end if;
  if r.status <> 'requested' then raise exception 'that booking was already answered'; end if;
  update public.reservations
     set status = case when yes then 'booked' else 'declined' end,
         decline_reason = case when yes then null else nullif(left(trim(coalesce(reason, '')), 120), '') end,
         answered_at = now()
   where id = bid;
end; $$;

-- ── 3. the queue from your phone ────────────────────────────────────────────
alter table public.waitlist add column if not exists joined_by uuid references public.profiles(id) on delete set null;
alter table public.waitlist add column if not exists ready_at timestamptz;
alter table public.waitlist drop constraint if exists waitlist_status_check;
alter table public.waitlist add constraint waitlist_status_check check (status in ('waiting', 'ready', 'seated', 'left'));

create or replace function public.waitlist_who_guard()
returns trigger language plpgsql set search_path = public as $$
begin
  if coalesce(current_setting('brewdiary.going_out', true), '') <> 'on' then
    if (tg_op = 'INSERT' and new.joined_by is not null)
       or (tg_op = 'UPDATE' and new.joined_by is distinct from old.joined_by and new.joined_by is not null) then
      raise exception 'a guest joins the queue themselves' using errcode = '42501';
    end if;
  end if;
  if tg_op = 'UPDATE' and new.status = 'ready' and old.status <> 'ready' then new.ready_at := now(); end if;
  if tg_op = 'UPDATE' and old.joined_by is not null and new.joined_by is null then
    new.name := 'Party of ' || new.party; -- the account was deleted
  end if;
  return new;
end; $$;
drop trigger if exists waitlist_who_guard on public.waitlist;
create trigger waitlist_who_guard before insert or update on public.waitlist for each row execute function public.waitlist_who_guard();

create or replace function public.join_queue(wid uuid, in_slug text, people int)
returns int language plpgsql security definer set search_path = public as $$
declare
  me uuid := auth.uid();
  v public.venues;
  mine public.waitlist;
  who text;
begin
  if me is null then raise exception 'sign in to join the queue'; end if;
  select * into v from public.venues where slug = lower(trim(in_slug));
  if v.id is null or not v.verified or not v.queue_open then
    raise exception 'this place isn''t taking a queue from phones right now';
  end if;
  if people is null or people < 1 or people > 40 then raise exception 'a party of 1 to 40'; end if;
  -- Already in line here tonight: that place, not a second one.
  select * into mine from public.waitlist w
   where w.venue_id = v.id and w.joined_by = me and w.status in ('waiting', 'ready') and w.created_at > now() - interval '20 hours';
  if mine.id is null then
    select left(coalesce(nullif(trim(p.display_name), ''), 'Guest'), 40) into who from public.profiles p where p.id = me;
    perform set_config('brewdiary.going_out', 'on', true);
    insert into public.waitlist (id, venue_id, name, party, joined_by) values (wid, v.id, coalesce(who, 'Guest'), people, me);
    perform set_config('brewdiary.going_out', '', true);
    select * into mine from public.waitlist where id = wid;
  end if;
  return (select count(*)::int + 1 from public.waitlist w
           where w.venue_id = v.id and w.status = 'waiting' and w.created_at < mine.created_at and w.created_at > now() - interval '20 hours');
end; $$;

create or replace function public.my_queue()
returns table (id uuid, venue text, slug text, party int, status text, place int, quoted_min int, joined_at timestamptz, ready_at timestamptz)
language sql stable security definer set search_path = public as $$
  select w.id, v.name, v.slug, w.party, w.status,
         case when w.status = 'waiting' then
           (select count(*)::int + 1 from public.waitlist o
             where o.venue_id = w.venue_id and o.status = 'waiting' and o.created_at < w.created_at and o.created_at > now() - interval '20 hours')
         end,
         w.quoted_min, w.created_at, w.ready_at
  from public.waitlist w
  join public.venues v on v.id = w.venue_id
  where w.joined_by = auth.uid() and w.status in ('waiting', 'ready') and w.created_at > now() - interval '20 hours'
  order by w.created_at;
$$;

create or replace function public.leave_queue(wid uuid)
returns void language plpgsql security definer set search_path = public as $$
begin
  update public.waitlist set status = 'left' where id = wid and joined_by = auth.uid() and status in ('waiting', 'ready');
end; $$;

-- ── 4. a quiet word after ───────────────────────────────────────────────────
create table if not exists public.venue_feedback (
  id         uuid primary key,                                -- client-made
  venue_id   uuid not null references public.venues(id) on delete cascade,
  author     uuid not null references public.profiles(id) on delete cascade,
  feeling    text not null check (feeling in ('loved', 'good', 'okay', 'not_great')),
  note       text check (note is null or char_length(note) <= 400),
  named      boolean not null default false,                  -- "let them know it's me"
  reply      text check (reply is null or char_length(reply) <= 400),
  replied_at timestamptz,
  created_at timestamptz not null default now()
);
create index if not exists venue_feedback_venue_idx on public.venue_feedback (venue_id, created_at desc);
create index if not exists venue_feedback_author_idx on public.venue_feedback (author, created_at desc);
alter table public.venue_feedback enable row level security;
-- Deliberately NO policy: nobody reads or writes this table directly. The functions
-- below are the only doors, and they never hand a venue an author it wasn't given.

-- Was this person actually there lately? A booking, an order or a call from a table, a
-- visit the staff punched — in the last three days.
create or replace function public.been_here_lately(vid uuid, who uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.reservations r where r.venue_id = vid and r.booked_by = who
                  and r.status in ('booked', 'arrived', 'seated') and r.starts_at between now() - interval '3 days' and now() + interval '1 hour')
      or exists (select 1 from public.order_requests o where o.venue_id = vid and o.requested_by = who and o.created_at > now() - interval '3 days')
      or exists (select 1 from public.table_calls c where c.venue_id = vid and c.requested_by = who and c.created_at > now() - interval '3 days')
      or exists (select 1 from public.venue_checkins k where k.venue_id = vid and k.user_id = who and k.created_at > now() - interval '3 days');
$$;

-- Places I could tell how it went (been there lately, haven't said yet today).
create or replace function public.feedback_due()
returns table (venue text, slug text)
language sql stable security definer set search_path = public as $$
  select v.name, v.slug
  from public.venues v
  where v.verified
    and public.been_here_lately(v.id, auth.uid())
    and not exists (select 1 from public.venue_feedback f where f.venue_id = v.id and f.author = auth.uid() and f.created_at > now() - interval '3 days')
  order by v.name
  limit 5;
$$;

create or replace function public.leave_feedback(fid uuid, in_slug text, how text, words text default null, show_name boolean default false)
returns void language plpgsql security definer set search_path = public as $$
declare
  me uuid := auth.uid();
  v public.venues;
begin
  if me is null then raise exception 'sign in first'; end if;
  if exists (select 1 from public.venue_feedback where id = fid and author = me) then return; end if; -- a retry
  select * into v from public.venues where slug = lower(trim(in_slug));
  if v.id is null or not v.verified then raise exception 'that place isn''t on brewdiary'; end if;
  if not public.been_here_lately(v.id, me) then
    raise exception 'you can tell a place how it went after you''ve been (a booking, an order or a visit in the last 3 days)';
  end if;
  if exists (select 1 from public.venue_feedback f where f.venue_id = v.id and f.author = me and f.created_at > now() - interval '1 day') then
    raise exception 'you''ve told them already today';
  end if;
  insert into public.venue_feedback (id, venue_id, author, feeling, note, named)
  values (fid, v.id, me, how, nullif(left(trim(coalesce(words, '')), 400), ''), coalesce(show_name, false));
end; $$;

create or replace function public.my_feedback()
returns table (id uuid, venue text, slug text, feeling text, note text, named boolean, reply text, replied_at timestamptz, created_at timestamptz)
language sql stable security definer set search_path = public as $$
  select f.id, v.name, v.slug, f.feeling, f.note, f.named, f.reply, f.replied_at, f.created_at
  from public.venue_feedback f
  join public.venues v on v.id = f.venue_id
  where f.author = auth.uid()
  order by f.created_at desc
  limit 50;
$$;

-- The place's inbox. The author's display name only where they chose to give it;
-- never their id, handle or anything that leads to them.
create or replace function public.venue_feedback_list(vid uuid, days int default 30)
returns table (id uuid, feeling text, note text, from_name text, reply text, replied_at timestamptz, created_at timestamptz)
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.venue_can(vid, auth.uid(), 'guests.card') then
    raise exception 'your role here doesn''t read guest feedback' using errcode = '42501';
  end if;
  return query
    select f.id, f.feeling, f.note,
           case when f.named then (select p.display_name from public.profiles p where p.id = f.author) end,
           f.reply, f.replied_at, f.created_at
    from public.venue_feedback f
    where f.venue_id = vid and f.created_at > now() - make_interval(days => greatest(least(coalesce(days, 30), 365), 1))
    order by f.created_at desc
    limit 200;
end; $$;

create or replace function public.reply_feedback(fid uuid, words text)
returns void language plpgsql security definer set search_path = public as $$
declare
  f public.venue_feedback;
begin
  select * into f from public.venue_feedback where id = fid;
  if f.id is null or not public.venue_can(f.venue_id, auth.uid(), 'guests.card') then
    raise exception 'your role here can''t reply to feedback' using errcode = '42501';
  end if;
  if nullif(trim(coalesce(words, '')), '') is null then raise exception 'a reply needs a few words'; end if;
  update public.venue_feedback set reply = left(trim(words), 400), replied_at = now() where id = fid;
end; $$;

-- ── 5. the live line hears the new rows (060) ───────────────────────────────
alter table public.venue_signals drop constraint if exists venue_signals_topic_check;
alter table public.venue_signals add constraint venue_signals_topic_check
  check (topic in ('lines', 'tabs', 'requests', 'calls', 'waitlist', 'door', 'menu', 'bookings', 'feedback'));
drop trigger if exists venue_feedback_signal on public.venue_feedback;
create trigger venue_feedback_signal after insert or update or delete on public.venue_feedback
  for each row execute function public.touch_venue_signal('feedback');

-- ── grants ──────────────────────────────────────────────────────────────────
do $$
declare f text;
begin
  -- Signed-in people (guests and staff).
  foreach f in array array[
    'public.request_booking(uuid, text, timestamptz, int, text, text)', 'public.my_bookings()', 'public.cancel_my_booking(uuid)',
    'public.answer_booking(uuid, boolean, text)', 'public.join_queue(uuid, text, int)', 'public.my_queue()', 'public.leave_queue(uuid)',
    'public.feedback_due()', 'public.leave_feedback(uuid, text, text, text, boolean)', 'public.my_feedback()',
    'public.venue_feedback_list(uuid, int)', 'public.reply_feedback(uuid, text)'
  ] loop
    execute format('revoke all on function %s from public', f);
    if exists (select 1 from pg_roles where rolname = 'anon') then execute format('revoke all on function %s from anon', f); end if;
    execute format('grant execute on function %s to authenticated', f);
  end loop;
  -- The page is for anyone, signed in or not (like Discover).
  execute 'revoke all on function public.venue_page(text) from public';
  execute 'grant execute on function public.venue_page(text) to anon, authenticated';
  -- Helpers and triggers: never called from an app.
  foreach f in array array[
    'public.been_here_lately(uuid, uuid)', 'public.reservations_who_guard()', 'public.waitlist_who_guard()', 'public.reservations_forget()'
  ] loop
    execute format('revoke all on function %s from public', f);
    if exists (select 1 from pg_roles where rolname = 'anon') then execute format('revoke all on function %s from anon', f); end if;
    if exists (select 1 from pg_roles where rolname = 'authenticated') then execute format('revoke all on function %s from authenticated', f); end if;
  end loop;
end $$;
