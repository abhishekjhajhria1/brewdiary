// Going out (supabase/061): a place's opening hours, its own clock, and the times a
// guest can book. The twin of public.within_hours() / public.venue_tz() — the database
// is the authority (request_booking() checks again); this copy only lets the phone OFFER
// times the place will take, instead of letting someone pick one and be refused.
//
// Hours are kept as {"1": ["18:00", "01:00"], …}: ISO weekday (1 = Monday … 7 = Sunday)
// to open and close, in the place's local time. A close at or before the open runs past
// midnight (Friday 18:00–01:00 is open at 00:30 on Saturday). No hours set: any time.
//
// Also the words both apps use for the page's fixed lists (highlights, occasions, how it
// went) — one copy, so the guest's phone and the staff's tablet never disagree.

/// When a place opens and closes on one day, in minutes from its midnight.
typedef Opening = ({int open, int close});

/// The page's highlights (061's fixed list), in the words both apps show.
const highlightWord = {
  'live_music': 'Live music',
  'rooftop': 'Rooftop',
  'outdoor': 'Outdoor seating',
  'sports': 'Sports on screen',
  'pure_veg': 'Pure veg',
  'step_free': 'Step-free',
  'parking': 'Parking',
  'family': 'Family friendly',
  'quiet': 'Quiet',
  'dance_floor': 'Dance floor',
  'late': 'Open late',
};

/// Why someone's booking — only if they said.
const occasionWord = {'birthday': 'Birthday', 'anniversary': 'Anniversary', 'date': 'Date night', 'work': 'Work', 'celebration': 'Celebrating'};

/// How it went (venue_feedback.feeling), best first.
const feelingWord = {'loved': 'Loved it', 'good': 'Good', 'okay': 'Okay', 'not_great': 'Not great'};

/// The price band: what a meal or a night for two runs to, never a drink's price.
const priceBandWord = {1: 'easy on the pocket', 2: 'mid-range', 3: 'a treat', 4: 'special occasion'};

/// "₹₹" for a band of 2, in the place's currency.
String priceBandMark(int band, String symbol) => List.filled(band.clamp(1, 4), symbol).join();

const _days = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];

/// "Mon" for 1 … "Sun" for 7.
String weekdayShort(int isoDay) => _days[(isoDay - 1) % 7].substring(0, 3);
String weekdayLong(int isoDay) => _days[(isoDay - 1) % 7];

int? _minutes(Object? hhmm) {
  final m = RegExp(r'^([01]\d|2[0-3]):([0-5]\d)$').firstMatch('$hhmm');
  return m == null ? null : int.parse(m.group(1)!) * 60 + int.parse(m.group(2)!);
}

/// Reads hours from the page's JSON; anything malformed is left out (the database
/// refuses malformed hours, so this only guards against an old or odd row).
Map<int, Opening> parseHours(Object? json) {
  if (json is! Map) return const {};
  final out = <int, Opening>{};
  for (final e in json.entries) {
    final day = int.tryParse('${e.key}');
    final v = e.value;
    if (day == null || day < 1 || day > 7 || v is! List || v.length != 2) continue;
    final o = _minutes(v[0]), c = _minutes(v[1]);
    if (o == null || c == null) continue;
    out[day] = (open: o, close: c);
  }
  return out;
}

String _hhmm(int m) => '${(m ~/ 60 % 24).toString().padLeft(2, '0')}:${(m % 60).toString().padLeft(2, '0')}';

/// Back to the stored shape.
Map<String, List<String>> hoursToJson(Map<int, Opening> h) => {
      for (final d in (h.keys.toList()..sort())) '$d': [_hhmm(h[d]!.open), _hhmm(h[d]!.close)],
    };

// ── the place's own clock ────────────────────────────────────────────────────
// Only the countries brewdiary is open in (venue_tz()); anywhere else reads as UTC.
const _baseOffset = <String, int>{'IN': 330, 'AE': 240, 'SG': 480, 'GB': 0, 'IE': 0, 'DE': 60, 'FR': 60, 'ES': 60, 'NL': 60};
const _euSummer = {'GB', 'IE', 'DE', 'FR', 'ES', 'NL'};

DateTime _lastSunday(int year, int month) {
  final last = DateTime.utc(year, month + 1, 0);
  return last.subtract(Duration(days: last.weekday % 7));
}

/// EU summer time: from 01:00 UTC on the last Sunday of March to 01:00 UTC on the last
/// Sunday of October (the UK and Ireland keep the same dates).
bool _summer(DateTime utc) {
  final start = _lastSunday(utc.year, 3).add(const Duration(hours: 1));
  final end = _lastSunday(utc.year, 10).add(const Duration(hours: 1));
  return !utc.isBefore(start) && utc.isBefore(end);
}

/// Minutes the place's clock runs ahead of UTC at [utc].
int venueOffsetMinutes(String? country, DateTime utc) {
  final c = (country ?? '').toUpperCase();
  final base = _baseOffset[c] ?? 0;
  return base + (_euSummer.contains(c) && _summer(utc.toUtc()) ? 60 : 0);
}

/// The place's wall clock at [instant], as a UTC-flagged DateTime whose fields read as
/// the local time there (so .hour, .weekday are the place's).
DateTime venueWall(DateTime instant, String? country) {
  final u = instant.toUtc();
  return u.add(Duration(minutes: venueOffsetMinutes(country, u)));
}

/// The instant a wall-clock time at the place happens ([wall]'s fields read as the
/// place's local time).
DateTime fromVenueWall(DateTime wall, String? country) {
  final w = DateTime.utc(wall.year, wall.month, wall.day, wall.hour, wall.minute);
  final guess = w.subtract(Duration(minutes: _baseOffset[(country ?? '').toUpperCase()] ?? 0));
  final off = venueOffsetMinutes(country, guess);
  final u = w.subtract(Duration(minutes: off));
  final off2 = venueOffsetMinutes(country, u);
  return off2 == off ? u : w.subtract(Duration(minutes: off2));
}

// ── open or not ──────────────────────────────────────────────────────────────
bool _inDay(Opening o, int t) => (o.close > o.open && t >= o.open && t < o.close) || (o.close <= o.open && t >= o.open);
bool _inOverflow(Opening o, int t) => o.close <= o.open && t < o.close;

/// Is the place open at [instant]? The twin of public.within_hours(). No hours: yes.
bool withinHours(Map<int, Opening> h, DateTime instant, String? country) {
  if (h.isEmpty) return true;
  final w = venueWall(instant, country);
  final t = w.hour * 60 + w.minute;
  final d = w.weekday;
  final yd = d == 1 ? 7 : d - 1;
  final today = h[d], last = h[yd];
  return (today != null && _inDay(today, t)) || (last != null && _inOverflow(last, t));
}

/// "6 pm", "6:30 pm", "midnight", "noon".
String clockWords(int minutes) {
  final m = minutes % (24 * 60);
  if (m == 0) return 'midnight';
  if (m == 12 * 60) return 'noon';
  final h = m ~/ 60, mm = m % 60;
  final h12 = h % 12 == 0 ? 12 : h % 12;
  return '$h12${mm == 0 ? '' : ':${mm.toString().padLeft(2, '0')}'} ${h < 12 ? 'am' : 'pm'}';
}

/// "6 pm – 1 am" for one day.
String openingWords(Opening o) => '${clockWords(o.open)} – ${clockWords(o.close)}';

/// One quiet line for the page: "Open now · until 1 am", "Opens at 6 pm",
/// "Closed today", or empty when the place hasn't set hours.
String hoursLine(Map<int, Opening> h, DateTime instant, String? country) {
  if (h.isEmpty) return '';
  final w = venueWall(instant, country);
  final t = w.hour * 60 + w.minute;
  final d = w.weekday;
  final yd = d == 1 ? 7 : d - 1;
  final today = h[d], last = h[yd];
  if (last != null && _inOverflow(last, t)) return 'Open now · until ${clockWords(last.close)}';
  if (today != null && _inDay(today, t)) return 'Open now · until ${clockWords(today.close)}';
  if (today != null && t < today.open) return 'Opens at ${clockWords(today.open)}';
  for (var i = 1; i <= 7; i++) {
    final nd = (d - 1 + i) % 7 + 1;
    final o = h[nd];
    if (o != null) return i == 1 ? 'Closed now · opens tomorrow at ${clockWords(o.open)}' : 'Closed now · opens ${weekdayLong(nd)} at ${clockWords(o.open)}';
  }
  return 'Closed';
}

/// The week as the page lists it: Monday first, "closed" where there's no opening.
List<({int day, String words})> weekHours(Map<int, Opening> h) => [
      for (var d = 1; d <= 7; d++) (day: d, words: h[d] == null ? 'closed' : openingWords(h[d]!)),
    ];

// ── times you can book ───────────────────────────────────────────────────────
/// A booking is from 15 minutes to 60 days ahead (request_booking()).
const bookingLead = Duration(minutes: 15);
const bookingHorizon = Duration(days: 60);

/// The times to offer on one evening at the place: every [stepMin] minutes from the
/// day's opening to [lastCallMin] before it closes (running past midnight where the
/// hours do), at least [bookingLead] from [now]. [day] is the place's local date (its
/// year, month, day). No hours: noon to 11 pm. A day it's closed: none.
///
/// Returned as instants (UTC); show them with [venueWall].
List<DateTime> bookingSlots(Map<int, Opening> h, {required DateTime day, required String? country, required DateTime now, int stepMin = 30, int lastCallMin = 30}) {
  final date = DateTime.utc(day.year, day.month, day.day);
  final Opening? o = h.isEmpty ? (open: 12 * 60, close: 23 * 60 + stepMin) : h[date.weekday];
  if (o == null) return const [];
  final end = (o.close <= o.open ? o.close + 24 * 60 : o.close) - lastCallMin;
  final earliest = now.toUtc().add(bookingLead);
  final latest = now.toUtc().add(bookingHorizon);
  final out = <DateTime>[];
  for (var m = o.open; m <= end; m += stepMin) {
    final at = fromVenueWall(date.add(Duration(minutes: m)), country);
    if (at.isBefore(earliest) || at.isAfter(latest)) continue;
    if (!withinHours(h, at, country)) continue; // a summer-time gap, or an odd overlap
    out.add(at);
  }
  return out;
}

/// The next [count] evenings that have a time to book, starting today at the place.
List<DateTime> bookableDays(Map<int, Opening> h, {required String? country, required DateTime now, int count = 14}) {
  final w = venueWall(now, country);
  final out = <DateTime>[];
  for (var i = 0; i < 60 && out.length < count; i++) {
    final d = DateTime.utc(w.year, w.month, w.day + i);
    if (bookingSlots(h, day: d, country: country, now: now).isNotEmpty) out.add(d);
  }
  return out;
}

/// "Today", "Tomorrow", "Fri 14 Mar" — for a place-local date relative to its today.
String bookingDayWords(DateTime day, {required String? country, required DateTime now}) {
  final w = venueWall(now, country);
  final today = DateTime.utc(w.year, w.month, w.day);
  final d = DateTime.utc(day.year, day.month, day.day);
  final diff = d.difference(today).inDays;
  if (diff == 0) return 'Today';
  if (diff == 1) return 'Tomorrow';
  const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  return '${weekdayShort(d.weekday)} ${d.day} ${months[d.month - 1]}';
}

/// "Fri 14 Mar, 8:30 pm" for a booking's instant, on the place's clock.
String bookingWhenWords(DateTime at, {required String? country, required DateTime now}) {
  final w = venueWall(at, country);
  return '${bookingDayWords(w, country: country, now: now)}, ${clockWords(w.hour * 60 + w.minute)}';
}
