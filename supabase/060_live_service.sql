-- ============================================================================
-- brewdiary — LIVE SERVICE: THE BAR HEARS AN ORDER, IT DOESN'T WAIT FOR ONE (060).
--
-- Until now the venue app checked for new orders every 10–15 seconds, so a guest's
-- order from the table took up to ~15 s (plus three round trips) to reach the bar's
-- screen. This adds ONE small table the venue app subscribes to through Supabase
-- Realtime (plan M4.9): when anything in a venue's service changes, a trigger touches
-- that venue's row for the topic, Realtime tells the venue's own staff, and their
-- screens read again through the calls they already use. Polling stays, slowed to a
-- fallback, for when the connection drops.
--
--   • A SIGNAL, NOT DATA. venue_signals holds a venue, a topic ('lines', 'requests',
--     'calls', …) and when it last changed — no guest, no item, no amount, no staff
--     member. What changed is read through the existing calls, under their own rules.
--   • STAFF STILL NEVER SEE WHO ASKED. A phone order or a "bill please" can't be read
--     by staff row by row (051: staff see them through functions that leave the guest
--     out). Subscribing to those tables directly would either deliver nothing or mean
--     opening them up; the signal says only "requests changed at <venue>".
--   • ONLY THAT VENUE'S STAFF HEAR IT. The read policy is is_venue_staff() — which
--     since 053 means ACTIVE staff — and Realtime applies it to every message, so a
--     paused or removed person stops hearing at once.
--   • NOBODY WRITES IT FROM A CLIENT. No insert/update/delete policy; only the
--     trigger function (SECURITY DEFINER, pinned search_path) touches it.
--   • It's an operational ping, never a business number: nothing is derived from it
--     and nothing reads it but Realtime.
--
-- Runs on top of 002..059. On a plain Postgres (npm run db:local) there's no Realtime
-- publication; the table and triggers are still made and checked.
-- ============================================================================

create table if not exists public.venue_signals (
  venue_id   uuid not null references public.venues(id) on delete cascade,
  topic      text not null check (topic in ('lines', 'tabs', 'requests', 'calls', 'waitlist', 'door', 'menu', 'bookings')),
  changed_at timestamptz not null default now(),
  primary key (venue_id, topic)
);

alter table public.venue_signals enable row level security;

drop policy if exists venue_signals_read on public.venue_signals;
create policy venue_signals_read on public.venue_signals for select to authenticated
  using (public.is_venue_staff(venue_id, auth.uid()));

-- The one writer. TG_ARGV[0] is the topic; the venue comes from the changed row.
create or replace function public.touch_venue_signal() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  v uuid;
begin
  if tg_op = 'DELETE' then
    v := old.venue_id;
  else
    v := new.venue_id;
  end if;
  if v is null then
    return null;
  end if;
  insert into public.venue_signals as s (venue_id, topic, changed_at)
  values (v, tg_argv[0], now())
  on conflict (venue_id, topic) do update set changed_at = excluded.changed_at
  -- One touch per transaction is enough: an order of five lines pings once.
  where s.changed_at < excluded.changed_at;
  return null;
end $$;

revoke all on function public.touch_venue_signal() from public;
do $$ begin
  if exists (select 1 from pg_roles where rolname = 'anon') then revoke all on function public.touch_venue_signal() from anon; end if;
  if exists (select 1 from pg_roles where rolname = 'authenticated') then revoke all on function public.touch_venue_signal() from authenticated; end if;
end $$;

-- Which table means which topic. AFTER triggers: a refused write never pings.
do $$
declare
  t record;
begin
  for t in
    select * from (values
      ('order_lines', 'lines'),
      ('tabs', 'tabs'),
      ('order_requests', 'requests'),
      ('table_calls', 'calls'),
      ('waitlist', 'waitlist'),
      ('door_events', 'door'),
      ('venue_menu_items', 'menu'),
      ('reservations', 'bookings')
    ) as x(tbl, topic)
  loop
    execute format('drop trigger if exists %I on public.%I', t.tbl || '_signal', t.tbl);
    execute format(
      'create trigger %I after insert or update or delete on public.%I for each row execute function public.touch_venue_signal(%L)',
      t.tbl || '_signal', t.tbl, t.topic);
  end loop;
end $$;

-- Realtime delivers this table's changes (Supabase only; a plain Postgres has no
-- publication and doesn't need one).
do $$ begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime')
     and not exists (
       select 1 from pg_publication_tables
       where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'venue_signals'
     ) then
    alter publication supabase_realtime add table public.venue_signals;
  end if;
end $$;
