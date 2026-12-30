// Going out on the website (supabase/061, 062): a place's page at bwdy.site/v/<slug> —
// its hours on the place's own clock, a price band, highlights, its offers — and booking
// a table or joining the queue when signed in. The twin of
// packages/brewdiary_core/lib/going_out.dart and offers.dart (same test cases in
// tests/goingOut.test.ts). The DATABASE is the authority: request_booking() checks the
// hours again, and staff apply an offer at the bill where the server works it out.
import { supabase } from "./supabase";
import { formatMoney } from "./money";

export type Opening = { open: number; close: number }; // minutes from the place's midnight

export type Offer = {
  title: string;
  kind: "discount" | "cashback";
  valueType: "percent" | "flat";
  value: number;
  maxAmount: number | null;
  minBill: number;
  appliesTo: "all" | "food_soft";
  days: number[];
  fromTime: string | null;
  toTime: string | null;
  endsOn: string | null;
  creditDays: number;
  terms: string | null;
  liveNow: boolean;
};

export type VenuePage = {
  name: string;
  slug: string;
  kind: string;
  city: string | null;
  country: string;
  about: string | null;
  priceBand: number | null;
  highlights: string[];
  hours: Record<number, Opening>;
  currency: string;
  bookingsOpen: boolean;
  bookingsAuto: boolean;
  bookingMaxParty: number;
  queueOpen: boolean;
  hasMenu: boolean;
  offers: Offer[];
  offersCoverAlcohol: boolean;
};

export const HIGHLIGHT_WORD: Record<string, string> = {
  live_music: "Live music",
  rooftop: "Rooftop",
  outdoor: "Outdoor seating",
  sports: "Sports on screen",
  pure_veg: "Pure veg",
  step_free: "Step-free",
  parking: "Parking",
  family: "Family friendly",
  quiet: "Quiet",
  dance_floor: "Dance floor",
  late: "Open late",
};

export const OCCASION_WORD: Record<string, string> = {
  birthday: "Birthday",
  anniversary: "Anniversary",
  date: "Date night",
  work: "Work",
  celebration: "Celebrating",
};

export const PRICE_BAND_WORD: Record<number, string> = { 1: "easy on the pocket", 2: "mid-range", 3: "a treat", 4: "special occasion" };

const DAYS = ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"];
export const weekdayLong = (d: number) => DAYS[(d - 1) % 7];
export const weekdayShort = (d: number) => DAYS[(d - 1) % 7].slice(0, 3);

function minutes(hhmm: unknown): number | null {
  const m = /^([01]\d|2[0-3]):([0-5]\d)$/.exec(String(hhmm));
  return m ? Number(m[1]) * 60 + Number(m[2]) : null;
}

/** Hours from the page's JSON; anything malformed is left out. */
export function parseHours(json: unknown): Record<number, Opening> {
  const out: Record<number, Opening> = {};
  if (!json || typeof json !== "object") return out;
  for (const [k, v] of Object.entries(json as Record<string, unknown>)) {
    const day = Number(k);
    if (!Number.isInteger(day) || day < 1 || day > 7 || !Array.isArray(v) || v.length !== 2) continue;
    const o = minutes(v[0]);
    const c = minutes(v[1]);
    if (o === null || c === null) continue;
    out[day] = { open: o, close: c };
  }
  return out;
}

// ── the place's own clock (venue_tz(), with EU summer time) ─────────────────
const BASE: Record<string, number> = { IN: 330, AE: 240, SG: 480, GB: 0, IE: 0, DE: 60, FR: 60, ES: 60, NL: 60 };
const EU_SUMMER = new Set(["GB", "IE", "DE", "FR", "ES", "NL"]);

function lastSunday(year: number, month1: number): number {
  const last = new Date(Date.UTC(year, month1, 0)); // day 0 of next month
  return Date.UTC(year, month1 - 1, last.getUTCDate() - (last.getUTCDay() % 7));
}

export function venueOffsetMinutes(country: string | null | undefined, at: Date): number {
  const c = (country ?? "").toUpperCase();
  const base = BASE[c] ?? 0;
  if (!EU_SUMMER.has(c)) return base;
  const y = at.getUTCFullYear();
  const start = lastSunday(y, 3) + 3600_000;
  const end = lastSunday(y, 10) + 3600_000;
  const t = at.getTime();
  return base + (t >= start && t < end ? 60 : 0);
}

/** The place's wall clock at an instant: read it with getUTC*(). */
export function venueWall(at: Date, country: string | null | undefined): Date {
  return new Date(at.getTime() + venueOffsetMinutes(country, at) * 60_000);
}

/** The instant a wall-clock time at the place happens (wall read with getUTC*()). */
export function fromVenueWall(wall: Date, country: string | null | undefined): Date {
  const guess = new Date(wall.getTime() - (BASE[(country ?? "").toUpperCase()] ?? 0) * 60_000);
  const off = venueOffsetMinutes(country, guess);
  const u = new Date(wall.getTime() - off * 60_000);
  const off2 = venueOffsetMinutes(country, u);
  return off2 === off ? u : new Date(wall.getTime() - off2 * 60_000);
}

const isoDay = (d: Date) => ((d.getUTCDay() + 6) % 7) + 1; // 1 = Monday
const inDay = (o: Opening, t: number) => (o.close > o.open && t >= o.open && t < o.close) || (o.close <= o.open && t >= o.open);
const inOverflow = (o: Opening, t: number) => o.close <= o.open && t < o.close;

/** Open at that instant? The twin of within_hours(). No hours: yes. */
export function withinHours(h: Record<number, Opening>, at: Date, country: string | null | undefined): boolean {
  if (Object.keys(h).length === 0) return true;
  const w = venueWall(at, country);
  const t = w.getUTCHours() * 60 + w.getUTCMinutes();
  const d = isoDay(w);
  const yd = d === 1 ? 7 : d - 1;
  return Boolean((h[d] && inDay(h[d], t)) || (h[yd] && inOverflow(h[yd], t)));
}

/** "6 pm", "6:30 pm", "midnight", "noon". */
export function clockWords(mins: number): string {
  const m = ((mins % 1440) + 1440) % 1440;
  if (m === 0) return "midnight";
  if (m === 720) return "noon";
  const h = Math.floor(m / 60);
  const mm = m % 60;
  const h12 = h % 12 === 0 ? 12 : h % 12;
  return `${h12}${mm === 0 ? "" : `:${String(mm).padStart(2, "0")}`} ${h < 12 ? "am" : "pm"}`;
}

export const openingWords = (o: Opening) => `${clockWords(o.open)} – ${clockWords(o.close)}`;

/** "Open now · until 1 am", "Opens at 6 pm", "Closed now · opens Friday at 6 pm", or "". */
export function hoursLine(h: Record<number, Opening>, at: Date, country: string | null | undefined): string {
  if (Object.keys(h).length === 0) return "";
  const w = venueWall(at, country);
  const t = w.getUTCHours() * 60 + w.getUTCMinutes();
  const d = isoDay(w);
  const yd = d === 1 ? 7 : d - 1;
  if (h[yd] && inOverflow(h[yd], t)) return `Open now · until ${clockWords(h[yd].close)}`;
  if (h[d] && inDay(h[d], t)) return `Open now · until ${clockWords(h[d].close)}`;
  if (h[d] && t < h[d].open) return `Opens at ${clockWords(h[d].open)}`;
  for (let i = 1; i <= 7; i++) {
    const nd = ((d - 1 + i) % 7) + 1;
    if (h[nd]) return i === 1 ? `Closed now · opens tomorrow at ${clockWords(h[nd].open)}` : `Closed now · opens ${weekdayLong(nd)} at ${clockWords(h[nd].open)}`;
  }
  return "Closed";
}

export function weekHours(h: Record<number, Opening>): { day: number; words: string }[] {
  return [1, 2, 3, 4, 5, 6, 7].map((d) => ({ day: d, words: h[d] ? openingWords(h[d]) : "closed" }));
}

// ── times you can book (request_booking(): 15 minutes to 60 days ahead) ──────
const LEAD = 15 * 60_000;
const HORIZON = 60 * 86_400_000;

/** One evening's bookable times, as instants. `day` is the place's local date (UTC fields). */
export function bookingSlots(h: Record<number, Opening>, day: Date, country: string | null | undefined, now: Date, stepMin = 30, lastCallMin = 30): Date[] {
  const date = Date.UTC(day.getUTCFullYear(), day.getUTCMonth(), day.getUTCDate());
  const empty = Object.keys(h).length === 0;
  const o = empty ? { open: 720, close: 1380 + stepMin } : h[isoDay(new Date(date))];
  if (!o) return [];
  const end = (o.close <= o.open ? o.close + 1440 : o.close) - lastCallMin;
  const out: Date[] = [];
  for (let m = o.open; m <= end; m += stepMin) {
    const at = fromVenueWall(new Date(date + m * 60_000), country);
    if (at.getTime() < now.getTime() + LEAD || at.getTime() > now.getTime() + HORIZON) continue;
    if (!withinHours(h, at, country)) continue;
    out.push(at);
  }
  return out;
}

export function bookableDays(h: Record<number, Opening>, country: string | null | undefined, now: Date, count = 14): Date[] {
  const w = venueWall(now, country);
  const out: Date[] = [];
  for (let i = 0; i < 60 && out.length < count; i++) {
    const d = new Date(Date.UTC(w.getUTCFullYear(), w.getUTCMonth(), w.getUTCDate() + i));
    if (bookingSlots(h, d, country, now).length) out.push(d);
  }
  return out;
}

const MONTHS = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"];

export function bookingDayWords(day: Date, country: string | null | undefined, now: Date): string {
  const w = venueWall(now, country);
  const today = Date.UTC(w.getUTCFullYear(), w.getUTCMonth(), w.getUTCDate());
  const d = Date.UTC(day.getUTCFullYear(), day.getUTCMonth(), day.getUTCDate());
  const diff = Math.round((d - today) / 86_400_000);
  if (diff === 0) return "Today";
  if (diff === 1) return "Tomorrow";
  const dd = new Date(d);
  return `${weekdayShort(isoDay(dd))} ${dd.getUTCDate()} ${MONTHS[dd.getUTCMonth()]}`;
}

export function slotWords(at: Date, country: string | null | undefined): string {
  const w = venueWall(at, country);
  return clockWords(w.getUTCHours() * 60 + w.getUTCMinutes());
}

// ── offers in words (062) ───────────────────────────────────────────────────
const trim = (v: number) => (Number.isInteger(v) ? String(v) : v.toFixed(1));

export function daysWords(days: number[]): string {
  const ds = [...new Set(days)].filter((d) => d >= 1 && d <= 7).sort((a, b) => a - b);
  if (ds.length === 0 || ds.length === 7) return "every day";
  if (ds.join("") === "12345") return "weekdays";
  if (ds.join("") === "67") return "weekends";
  if (ds.length >= 3 && ds[ds.length - 1] - ds[0] === ds.length - 1) return `${weekdayShort(ds[0])}–${weekdayShort(ds[ds.length - 1])}`;
  return ds.map(weekdayShort).join(", ");
}

export function offerHeadline(o: Offer, currency: string): string {
  const v = o.valueType === "percent" ? `${trim(o.value)}%` : formatMoney(o.value, currency, { round: true });
  return o.kind === "cashback" ? `${v} back as credit` : `${v} off`;
}

export function offerDetails(o: Offer, currency: string, alcoholCovered = true): string {
  const when = o.fromTime && o.toTime ? `${daysWords(o.days)}, ${clockWords(minutes(o.fromTime) ?? 0)} – ${clockWords(minutes(o.toTime) ?? 0)}` : daysWords(o.days);
  const end = o.endsOn ? new Date(`${o.endsOn}T00:00:00Z`) : null;
  return [
    o.maxAmount !== null ? `up to ${formatMoney(o.maxAmount, currency, { round: true })}` : "",
    o.minBill > 0 ? `on bills over ${formatMoney(o.minBill, currency, { round: true })}` : "",
    o.appliesTo === "food_soft" || !alcoholCovered ? "food and soft drinks" : "",
    when,
    end ? `until ${end.getUTCDate()} ${MONTHS[end.getUTCMonth()]}` : "",
    o.kind === "cashback" ? `spend within ${o.creditDays} ${o.creditDays === 1 ? "day" : "days"}` : "",
  ]
    .filter(Boolean)
    .join(" · ");
}

function num(v: unknown, or = 0): number {
  const n = typeof v === "number" ? v : Number(v);
  return Number.isFinite(n) ? n : or;
}

export function offerFromJson(j: Record<string, unknown>): Offer {
  return {
    title: String(j.title ?? ""),
    kind: j.kind === "cashback" ? "cashback" : "discount",
    valueType: j.value_type === "flat" ? "flat" : "percent",
    value: num(j.value),
    maxAmount: j.max_amount == null ? null : num(j.max_amount),
    minBill: num(j.min_bill),
    appliesTo: j.applies_to === "food_soft" ? "food_soft" : "all",
    days: Array.isArray(j.days) ? (j.days as unknown[]).map((d) => num(d)) : [],
    fromTime: (j.from_time as string | null) ?? null,
    toTime: (j.to_time as string | null) ?? null,
    endsOn: (j.ends_on as string | null) ?? null,
    creditDays: num(j.credit_days, 30),
    terms: (j.terms as string | null) ?? null,
    liveNow: j.live_now === true,
  };
}

export function venuePageFromJson(j: Record<string, unknown>): VenuePage {
  const country = String(j.country ?? "IN");
  const about = typeof j.about === "string" && j.about.trim() ? j.about.trim() : null;
  return {
    name: String(j.name ?? ""),
    slug: String(j.slug ?? ""),
    kind: String(j.kind ?? "bar"),
    city: (j.city as string | null) ?? null,
    country,
    about,
    priceBand: j.price_band == null ? null : num(j.price_band),
    highlights: Array.isArray(j.highlights) ? (j.highlights as string[]).filter((h) => h in HIGHLIGHT_WORD) : [],
    hours: parseHours(j.hours),
    currency: String(j.currency ?? "INR"),
    bookingsOpen: j.bookings_open === true,
    bookingsAuto: j.bookings_auto === true,
    bookingMaxParty: num(j.booking_max_party, 8),
    queueOpen: j.queue_open === true,
    hasMenu: j.has_menu === true,
    offers: Array.isArray(j.offers) ? (j.offers as Record<string, unknown>[]).map(offerFromJson) : [],
    offersCoverAlcohol: j.offers_cover_alcohol !== false,
  };
}

export const KIND_WORD: Record<string, string> = {
  club: "Club",
  restaurant: "Restaurant",
  cafe: "Café",
  store: "Bottle shop",
  sweet_shop: "Sweet shop",
  bakery: "Bakery",
  shop: "Shop",
  bar: "Bar",
};
export const isCounterKind = (k: string) => ["store", "sweet_shop", "bakery", "shop"].includes(k);

// ── calls ───────────────────────────────────────────────────────────────────
/** null = not a verified place in a country brewdiary is open in. */
export async function fetchVenuePage(slug: string): Promise<VenuePage | null> {
  if (!supabase) return null;
  const { data, error } = await supabase.rpc("venue_page", { in_slug: slug });
  if (error) throw error;
  return data && typeof data === "object" ? venuePageFromJson(data as Record<string, unknown>) : null;
}

export async function requestBooking(args: { slug: string; at: Date; people: number; note?: string; occasion?: string | null }): Promise<"requested" | "booked"> {
  if (!supabase) throw new Error("not connected");
  const { data, error } = await supabase.rpc("request_booking", {
    bid: crypto.randomUUID(),
    in_slug: args.slug,
    at_time: args.at.toISOString(),
    people: args.people,
    guest_note: args.note?.trim() ? args.note.trim() : null,
    occ: args.occasion ?? null,
  });
  if (error) throw error;
  return data === "booked" ? "booked" : "requested";
}

export async function joinQueue(slug: string, people: number): Promise<number> {
  if (!supabase) throw new Error("not connected");
  const { data, error } = await supabase.rpc("join_queue", { wid: crypto.randomUUID(), in_slug: slug, people });
  if (error) throw error;
  return num(data, 1);
}

/** The database says why in a sentence; anything else is the connection. */
export function goingOutError(e: unknown): string {
  const m = (e as { message?: string })?.message?.trim();
  return m ? m[0].toUpperCase() + m.slice(1) : "Couldn't reach brewdiary — try again.";
}
