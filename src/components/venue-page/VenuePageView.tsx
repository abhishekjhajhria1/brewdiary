"use client";

// A place's page on the website — bwdy.site/v/<slug> (061, 062). What a shared link opens
// when the app isn't installed (with the app, the phone opens the page there): open now
// or when it opens — on the place's own clock — a price band, highlights, its offers, the
// week's hours, the menu, directions, and, signed in, booking a table or joining the queue.
import Link from "next/link";
import { useEffect, useMemo, useState } from "react";
import clsx from "clsx";
import { Chip } from "@/components/ui/Chip";
import { useAuth } from "@/lib/profile";
import { currencySymbol } from "@/lib/money";
import {
  HIGHLIGHT_WORD,
  KIND_WORD,
  OCCASION_WORD,
  PRICE_BAND_WORD,
  bookableDays,
  bookingDayWords,
  bookingSlots,
  fetchVenuePage,
  goingOutError,
  hoursLine,
  isCounterKind,
  joinQueue,
  offerDetails,
  offerHeadline,
  requestBooking,
  slotWords,
  venueWall,
  weekHours,
  weekdayLong,
  type VenuePage,
} from "@/lib/goingOut";

export function VenuePageView({ slug }: { slug: string }) {
  const [page, setPage] = useState<VenuePage | null | "missing" | "error">(null);
  const [nonce, setNonce] = useState(0);

  useEffect(() => {
    let live = true;
    fetchVenuePage(slug)
      .then((p) => live && setPage(p ?? "missing"))
      .catch(() => live && setPage("error"));
    return () => {
      live = false;
    };
  }, [slug, nonce]);

  if (page === null) {
    return (
      <main className="flex-1" aria-hidden>
        <div className="glass mb-6 h-24 animate-pulse rounded-tile" />
        <div className="glass h-64 animate-pulse rounded-tile" />
      </main>
    );
  }
  if (page === "error") {
    return (
      <main className="flex-1">
        <p className="mt-16 text-center text-sm text-faint">Couldn&apos;t reach brewdiary.</p>
        <p className="mt-3 text-center">
          <button onClick={() => setNonce((n) => n + 1)} className="text-sm font-medium text-accent hover:opacity-80">Try again</button>
        </p>
      </main>
    );
  }
  if (page === "missing") {
    return (
      <main className="flex-1">
        <p className="mt-16 text-center text-sm text-faint">This place&apos;s page isn&apos;t up yet — its menu may be.</p>
        <p className="mt-3 text-center">
          <Link href={`/m/${slug}`} className="text-sm font-medium text-accent hover:opacity-80">See the menu</Link>
        </p>
      </main>
    );
  }
  return <Page page={page} />;
}

function Page({ page: p }: { page: VenuePage }) {
  const now = useMemo(() => new Date(), []);
  const line = hoursLine(p.hours, now, p.country);
  const open = line.startsWith("Open now");
  const today = ((venueWall(now, p.country).getUTCDay() + 6) % 7) + 1;
  const counter = isCounterKind(p.kind);
  const canBook = p.bookingsOpen && !counter;
  const canQueue = p.queueOpen && !counter;
  const maps = `https://www.google.com/maps/search/?api=1&query=${encodeURIComponent(`${p.name} ${p.city ?? ""}`.trim())}`;

  return (
    <main className="flex-1">
      <header className="mb-5 border-b border-line pb-5">
        <p className="label mb-1 text-faint">{[KIND_WORD[p.kind] ?? "Bar", p.city].filter(Boolean).join(" · ")}</p>
        <h1 className="font-display text-4xl leading-tight tracking-tight text-ink">{p.name}</h1>
        {(line || p.priceBand) && (
          <p className="mt-2 text-sm">
            {line && <span className={clsx("font-medium", open ? "text-good" : "text-muted")}>{line}</span>}
            {line && p.priceBand ? <span className="text-faint"> · </span> : null}
            {p.priceBand ? (
              <>
                <span className="font-semibold text-ink">{currencySymbol(p.currency).repeat(Math.min(Math.max(p.priceBand, 1), 4))}</span>
                <span className="text-muted"> {PRICE_BAND_WORD[p.priceBand]}</span>
              </>
            ) : null}
          </p>
        )}
        {p.about && <p className="mt-3 text-[15px] leading-relaxed text-muted">{p.about}</p>}
        {p.highlights.length > 0 && (
          <ul className="mt-3 flex flex-wrap gap-1.5" aria-label="Highlights">
            {p.highlights.map((h) => (
              <li key={h} className="glass rounded-ctl px-2.5 py-1 text-[13px] text-muted">{HIGHLIGHT_WORD[h]}</li>
            ))}
          </ul>
        )}
      </header>

      {p.offers.length > 0 && (
        <section className="mb-6" aria-labelledby="offers">
          <h2 id="offers" className="label mb-2 text-faint">Offers</h2>
          <ul className="glass divide-y divide-line rounded-tile">
            {p.offers.map((o, i) => (
              <li key={i} className="px-5 py-3.5">
                <p className="text-[15px] text-ink">
                  <span className="font-medium">{offerHeadline(o, p.currency)}</span> · {o.title}
                  {o.liveNow && <span className="ml-2 text-xs font-medium text-good">on now</span>}
                </p>
                <p className="mt-0.5 text-xs text-faint">{[offerDetails(o, p.currency, p.offersCoverAlcohol), o.terms].filter(Boolean).join(" · ")}</p>
              </li>
            ))}
          </ul>
          <p className="mt-2 text-xs leading-relaxed text-faint">
            Staff take an offer off when you pay — show your guest card in the brewdiary app for cashback or credit.
            {p.offersCoverAlcohol ? "" : " Here, offers cover food and soft drinks."}
          </p>
        </section>
      )}

      {(canBook || canQueue) && <GoingOut page={p} canBook={canBook} canQueue={canQueue} />}
      {!canBook && !canQueue && !counter && <p className="mb-6 text-sm text-faint">Walk in — this place doesn&apos;t take bookings online.</p>}

      <div className="mb-8 flex gap-5 text-sm">
        {p.hasMenu && <Link href={`/m/${p.slug}`} className="font-medium text-accent hover:opacity-80">See the menu</Link>}
        <a href={maps} target="_blank" rel="noopener noreferrer" className="font-medium text-accent hover:opacity-80">Directions</a>
      </div>

      {Object.keys(p.hours).length > 0 && (
        <section aria-labelledby="hours">
          <h2 id="hours" className="label mb-2 text-faint">Hours</h2>
          <ul className="glass divide-y divide-line rounded-tile">
            {weekHours(p.hours).map((d) => (
              <li key={d.day} className="flex justify-between px-5 py-3 text-[15px]">
                <span className="text-ink">{weekdayLong(d.day)}</span>
                <span className={clsx(d.words === "closed" ? "text-faint" : "text-ink", d.day === today && "font-semibold")}>{d.words}</span>
              </li>
            ))}
          </ul>
        </section>
      )}

      <p className="mt-8 border-t border-line pt-5 text-xs leading-relaxed text-faint">
        A booking carries your display name — never your number or your diary. Offers are the place&apos;s own.
      </p>
    </main>
  );
}

/** Book a table or join the queue — signed in, through the same database calls as the app. */
function GoingOut({ page: p, canBook, canQueue }: { page: VenuePage; canBook: boolean; canQueue: boolean }) {
  const auth = useAuth();
  const signedIn = auth.status === "authed";
  const now = useMemo(() => new Date(), []);
  const days = useMemo(() => bookableDays(p.hours, p.country, now), [p, now]);
  const [day, setDay] = useState<Date | null>(days[0] ?? null);
  const [slot, setSlot] = useState<Date | null>(null);
  const [people, setPeople] = useState(Math.min(2, p.bookingMaxParty));
  const [occasion, setOccasion] = useState<string | null>(null);
  const [note, setNote] = useState("");
  const [busy, setBusy] = useState(false);
  const [msg, setMsg] = useState<{ ok: boolean; text: string } | null>(null);
  const slots = day ? bookingSlots(p.hours, day, p.country, now) : [];

  if (!signedIn) {
    return (
      <section className="glass mb-6 rounded-tile p-5">
        <p className="text-[15px] text-ink">{canBook ? "Book a table" : "Join the queue"} with your brewdiary account.</p>
        <Link href={`/?next=/v/${p.slug}`} className="mt-3 inline-block text-sm font-medium text-accent hover:opacity-80">Sign in</Link>
      </section>
    );
  }

  async function book() {
    if (!slot || busy) return;
    setBusy(true);
    setMsg(null);
    try {
      const r = await requestBooking({ slug: p.slug, at: slot, people, note, occasion });
      setMsg({ ok: true, text: r === "booked" ? "Booked — see you then." : `Asked — ${p.name} will confirm. It shows in Going out in the app.` });
      setSlot(null);
    } catch (e) {
      setMsg({ ok: false, text: goingOutError(e) });
    } finally {
      setBusy(false);
    }
  }

  async function queue() {
    if (busy) return;
    setBusy(true);
    setMsg(null);
    try {
      const place = await joinQueue(p.slug, people);
      setMsg({ ok: true, text: place === 1 ? "You're next in line." : `You're number ${place} in line.` });
    } catch (e) {
      setMsg({ ok: false, text: goingOutError(e) });
    } finally {
      setBusy(false);
    }
  }

  return (
    <section className="glass mb-6 rounded-tile p-5" aria-label="Book or queue">
      <div className="mb-4 flex items-center justify-between">
        <p className="label text-faint">People</p>
        <div className="flex items-center gap-2">
          <button onClick={() => setPeople((n) => Math.max(1, n - 1))} aria-label="Fewer people" className="glass glass-press h-9 w-9 rounded-ctl text-ink">−</button>
          <span className="tnum w-6 text-center text-[15px] text-ink" aria-live="polite">{people}</span>
          <button onClick={() => setPeople((n) => Math.min(canBook ? p.bookingMaxParty : 20, n + 1))} aria-label="More people" className="glass glass-press h-9 w-9 rounded-ctl text-ink">+</button>
        </div>
      </div>

      {canBook && (
        <>
          <p className="label mb-2 text-faint">Day</p>
          <div className="mb-4 flex gap-1.5 overflow-x-auto pb-1">
            {days.map((d) => (
              <Chip key={d.getTime()} active={day?.getTime() === d.getTime()} onClick={() => { setDay(d); setSlot(null); }}>
                {bookingDayWords(d, p.country, now)}
              </Chip>
            ))}
          </div>
          <p className="label mb-2 text-faint">Time</p>
          <div className="mb-4 flex flex-wrap gap-1.5">
            {slots.map((s) => (
              <Chip key={s.getTime()} active={slot?.getTime() === s.getTime()} onClick={() => setSlot(s)}>{slotWords(s, p.country)}</Chip>
            ))}
            {slots.length === 0 && <p className="text-sm text-faint">No times left that day.</p>}
          </div>
          <p className="label mb-2 text-faint">Occasion · if you like</p>
          <div className="mb-4 flex flex-wrap gap-1.5">
            {Object.entries(OCCASION_WORD).map(([k, w]) => (
              <Chip key={k} active={occasion === k} onClick={() => setOccasion(occasion === k ? null : k)}>{w}</Chip>
            ))}
          </div>
          <label className="mb-4 block">
            <span className="label mb-2 block text-faint">A note · if you like</span>
            <input value={note} maxLength={160} onChange={(e) => setNote(e.target.value)} placeholder="A high chair, a quiet corner…" className="w-full rounded-ctl border border-line bg-transparent px-3 py-2 text-sm text-ink placeholder:text-faint" />
          </label>
          <button onClick={book} disabled={!slot || busy} className="h-11 w-full rounded-ctl bg-accent px-4 text-sm font-semibold text-paper disabled:opacity-40">
            {busy ? "Sending…" : !slot ? "Pick a time" : p.bookingsAuto ? "Book it" : "Ask for a table"}
          </button>
        </>
      )}
      {canQueue && (
        <button onClick={queue} disabled={busy} className={clsx("h-11 w-full rounded-ctl px-4 text-sm font-semibold", canBook ? "glass glass-press mt-2 text-ink" : "bg-accent text-paper")}>
          Join tonight&apos;s queue
        </button>
      )}
      {msg && <p role="status" className={clsx("mt-3 text-sm", msg.ok ? "text-good" : "text-accent")}>{msg.text}</p>}
    </section>
  );
}
