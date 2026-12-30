// Going out (supabase/061): a place's page, a table booked from the app, the queue from
// your phone, and a quiet word after. What people open District or Swiggy Dineout for —
// done the brewdiary way:
//
//   • A place's page is a DIRECTORY ENTRY, never an offer: about, a price band, the
//     highlights, opening hours, whether it books or queues. No perk or discount is on
//     it, and only verified places in a country brewdiary is open in are shown.
//   • A booking carries your display name — never a phone number — and an occasion only
//     if you pick one. The place confirms it (or lets bookings confirm themselves).
//   • The queue: you join from the page and watch your place in line; the host marks you
//     ready and the phone says so.
//   • A word after: only where you've been lately (a booking, an order, a visit), once a
//     day per place, PRIVATE to the place and anonymous unless you say otherwise. Never
//     public, never rewarded — nothing is earned for writing one.
//
// Every write goes through the database's functions with an id made here, so a retry on
// a bad signal never books twice.
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

import 'package:brewdiary_core/going_out.dart';
import 'package:brewdiary_core/money.dart';
import 'package:brewdiary_core/offers.dart';

import 'auth.dart';
import 'base.dart';

/// Going-out state changed (a booking made or cancelled, the queue joined or left, a
/// word left): the calendar's cards and the Going out page read again.
final goingOutRev = Rev();

/// A place's page (venue_page()).
class VenuePage {
  final String name;
  final String slug;
  final String kind;
  final String? city;
  final String country;
  final String? about;
  final int? priceBand;
  final List<String> highlights;
  final Map<int, Opening> hours;
  final bool servesAlcohol;
  final String currency;
  final bool bookingsOpen;

  /// Bookings confirm themselves (no staff OK first).
  final bool bookingsAuto;
  final int bookingMaxParty;
  final bool queueOpen;
  final bool hasMenu;

  /// The place's offers running or coming up (062), best first.
  final List<Offer> offers;

  /// Whether an offer here covers drinks with alcohol (the law's row decides).
  final bool offersCoverAlcohol;
  const VenuePage({
    required this.name,
    required this.slug,
    this.kind = 'bar',
    this.city,
    this.country = 'IN',
    this.about,
    this.priceBand,
    this.highlights = const [],
    this.hours = const {},
    this.servesAlcohol = true,
    this.currency = 'INR',
    this.bookingsOpen = false,
    this.bookingsAuto = false,
    this.bookingMaxParty = 8,
    this.queueOpen = false,
    this.hasMenu = false,
    this.offers = const [],
    this.offersCoverAlcohol = true,
  });

  factory VenuePage.fromJson(Map<String, dynamic> j) {
    final country = (j['country'] as String?) ?? 'IN';
    return VenuePage(
      name: '${j['name']}',
      slug: '${j['slug']}',
      kind: (j['kind'] as String?) ?? 'bar',
      city: j['city'] as String?,
      country: country,
      about: _text(j['about']),
      priceBand: (j['price_band'] as num?)?.toInt(),
      highlights: [for (final h in (j['highlights'] as List? ?? const [])) if (highlightWord.containsKey(h)) '$h'],
      hours: parseHours(j['hours']),
      servesAlcohol: j['serves_alcohol'] != false,
      currency: (j['currency'] as String?) ?? currencyForCountry(country),
      bookingsOpen: j['bookings_open'] == true,
      bookingsAuto: j['bookings_auto'] == true,
      bookingMaxParty: ((j['booking_max_party'] as num?) ?? 8).toInt(),
      queueOpen: j['queue_open'] == true,
      hasMenu: j['has_menu'] == true,
      offers: [for (final o in (j['offers'] as List? ?? const [])) Offer.fromJson(Map<String, dynamic>.from(o as Map))],
      offersCoverAlcohol: j['offers_cover_alcohol'] != false,
    );
  }

  /// A counter (a liquor store, sweet shop, bakery, shop): no tables to book.
  bool get isCounter => const {'store', 'sweet_shop', 'bakery', 'shop'}.contains(kind);

  /// "Restaurant · Bandra" — what it is, and where.
  String get kindWord => switch (kind) {
        'club' => 'Club',
        'restaurant' => 'Restaurant',
        'cafe' => 'Café',
        'store' => 'Bottle shop',
        'sweet_shop' => 'Sweet shop',
        'bakery' => 'Bakery',
        'shop' => 'Shop',
        _ => 'Bar',
      };
}

String? _text(Object? v) {
  final t = (v as String?)?.trim() ?? '';
  return t.isEmpty ? null : t;
}

/// One of your bookings (my_bookings()).
class MyBooking {
  final String id;
  final String venue;
  final String slug;

  /// The place's country: its time is shown on the place's clock.
  final String? country;
  final DateTime startsAt;
  final int party;

  /// requested | booked | arrived | seated | no_show | cancelled | declined
  final String status;
  final String? occasion;
  final String? note;
  final String? declineReason;

  /// You told them you're running this many minutes late (062).
  final int? lateMin;
  const MyBooking({required this.id, required this.venue, required this.slug, this.country, required this.startsAt, required this.party, required this.status, this.occasion, this.note, this.declineReason, this.lateMin});

  factory MyBooking.fromRow(Map<String, dynamic> r) => MyBooking(
        id: '${r['id']}',
        venue: '${r['venue']}',
        slug: '${r['slug']}',
        country: r['country'] as String?,
        startsAt: DateTime.parse('${r['starts_at']}').toUtc(),
        party: asInt(r['party'], 2),
        status: (r['status'] as String?) ?? 'requested',
        occasion: r['occasion'] as String?,
        note: r['note'] as String?,
        declineReason: r['decline_reason'] as String?,
        lateMin: r['late_min'] == null ? null : asInt(r['late_min']),
      );

  /// You can say you're running late from 3 hours before until an hour after (062).
  bool canRunLate(DateTime now) {
    if (!const {'requested', 'booked'}.contains(status)) return false;
    final t = now.toUtc();
    return !startsAt.isAfter(t.add(const Duration(hours: 3))) && !startsAt.isBefore(t.subtract(const Duration(hours: 1)));
  }

  /// "Fri 14 Mar, 8:30 pm" on the place's clock.
  String when(DateTime now) => bookingWhenWords(startsAt, country: country, now: now);

  /// Still ahead of you and not called off.
  bool upcoming(DateTime now) => const {'requested', 'booked'}.contains(status) && startsAt.isAfter(now.toUtc().subtract(const Duration(hours: 2)));

  String get statusWords => switch (status) {
        'requested' => 'waiting for the place to confirm',
        'booked' => 'confirmed',
        'arrived' || 'seated' => 'you were there',
        'no_show' => 'marked as a no-show',
        'cancelled' => 'cancelled',
        'declined' => 'they couldn\'t do it${declineReason == null ? '' : ' — $declineReason'}',
        _ => status,
      };
}

/// Your place in a queue tonight (my_queue()).
class MyQueue {
  final String id;
  final String venue;
  final String slug;
  final int party;

  /// waiting | ready
  final String status;

  /// Your place in line while waiting (1 = next).
  final int? place;

  /// The wait the host quoted, in minutes, if they gave one.
  final int? quotedMin;
  final DateTime joinedAt;
  final DateTime? readyAt;
  const MyQueue({required this.id, required this.venue, required this.slug, required this.party, required this.status, this.place, this.quotedMin, required this.joinedAt, this.readyAt});

  factory MyQueue.fromRow(Map<String, dynamic> r) => MyQueue(
        id: '${r['id']}',
        venue: '${r['venue']}',
        slug: '${r['slug']}',
        party: asInt(r['party'], 2),
        status: (r['status'] as String?) ?? 'waiting',
        place: r['place'] == null ? null : asInt(r['place']),
        quotedMin: r['quoted_min'] == null ? null : asInt(r['quoted_min']),
        joinedAt: DateTime.tryParse('${r['joined_at']}')?.toUtc() ?? DateTime.now().toUtc(),
        readyAt: DateTime.tryParse('${r['ready_at']}')?.toUtc(),
      );

  bool get ready => status == 'ready';

  String get words {
    if (ready) return 'Your table is ready — head to the host';
    final p = place;
    final line = p == null ? 'In the queue' : (p == 1 ? 'You\'re next' : '${ordinal(p)} in line');
    return quotedMin == null ? line : '$line · about $quotedMin min';
  }
}

/// "2nd", "11th", "23rd".
String ordinal(int n) {
  final s = (n % 100 >= 11 && n % 100 <= 13) ? 'th' : switch (n % 10) { 1 => 'st', 2 => 'nd', 3 => 'rd', _ => 'th' };
  return '$n$s';
}

/// A word you left a place (my_feedback()), and its reply if it gave one.
class MyFeedback {
  final String id;
  final String venue;
  final String slug;
  final String feeling;
  final String? note;
  final bool named;
  final String? reply;
  final DateTime createdAt;
  const MyFeedback({required this.id, required this.venue, required this.slug, required this.feeling, this.note, this.named = false, this.reply, required this.createdAt});

  factory MyFeedback.fromRow(Map<String, dynamic> r) => MyFeedback(
        id: '${r['id']}',
        venue: '${r['venue']}',
        slug: '${r['slug']}',
        feeling: (r['feeling'] as String?) ?? 'good',
        note: r['note'] as String?,
        named: r['named'] == true,
        reply: r['reply'] as String?,
        createdAt: DateTime.tryParse('${r['created_at']}')?.toUtc() ?? DateTime.now().toUtc(),
      );
}

/// A place you could tell how it went (feedback_due()).
typedef FeedbackDue = ({String venue, String slug});

/// The database hasn't had 061 yet: going out isn't there, quietly.
bool _behind(Object e) => e is PostgrestException && const {'PGRST202', '42883', '42P01'}.contains(e.code);

class GoingOutApi {
  /// null = not a verified place in a country brewdiary is open in (or 061 isn't in).
  static Future<VenuePage?> page(String slug) async {
    final c = db;
    if (c == null || slug.isEmpty) return null;
    try {
      final j = await c.rpc('venue_page', params: {'in_slug': slug});
      return j is Map ? VenuePage.fromJson(Map<String, dynamic>.from(j)) : null;
    } catch (e) {
      if (_behind(e)) return null;
      rethrow;
    }
  }

  /// Ask for a table. [at] is the instant (UTC). Returns 'requested' (the place will
  /// confirm) or 'booked' (it confirms itself). [id] makes a retry safe.
  static Future<String> book({required String id, required String slug, required DateTime at, required int people, String? note, String? occasion}) async {
    final r = await db!.rpc('request_booking', params: {
      'bid': id,
      'in_slug': slug,
      'at_time': at.toUtc().toIso8601String(),
      'people': people,
      'guest_note': (note ?? '').trim().isEmpty ? null : note!.trim(),
      'occ': occasion,
    });
    goingOutRev.bump();
    return '$r';
  }

  static Future<List<MyBooking>> bookings() => _list('my_bookings', MyBooking.fromRow);

  static Future<void> cancel(String id) async {
    await db!.rpc('cancel_my_booking', params: {'bid': id});
    goingOutRev.bump();
  }

  /// Tell the place you're running [minutes] late (5 to 90) — tonight's table only.
  static Future<void> runningLate(String id, int minutes) async {
    await db!.rpc('running_late', params: {'bid': id, 'by_min': minutes});
    goingOutRev.bump();
  }

  /// Join tonight's queue; returns your place in line (1 = next). Joining again keeps
  /// the place you had.
  static Future<int> joinQueue({required String id, required String slug, required int people}) async {
    final r = await db!.rpc('join_queue', params: {'wid': id, 'in_slug': slug, 'people': people});
    goingOutRev.bump();
    return asInt(r, 1);
  }

  static Future<List<MyQueue>> queue() => _list('my_queue', MyQueue.fromRow);

  static Future<void> leaveQueue(String id) async {
    await db!.rpc('leave_queue', params: {'wid': id});
    goingOutRev.bump();
  }

  static Future<List<FeedbackDue>> feedbackDue() => _list('feedback_due', (r) => (venue: '${r['venue']}', slug: '${r['slug']}'));

  static Future<void> leaveFeedback({required String id, required String slug, required String feeling, String? note, bool named = false}) async {
    await db!.rpc('leave_feedback', params: {
      'fid': id,
      'in_slug': slug,
      'how': feeling,
      'words': (note ?? '').trim().isEmpty ? null : note!.trim(),
      'show_name': named,
    });
    goingOutRev.bump();
  }

  static Future<List<MyFeedback>> feedback() => _list('my_feedback', MyFeedback.fromRow);

  /// Signed in and connected, or nothing at all (going out is a cloud thing). A database
  /// without 061 reads as empty rather than an error.
  static Future<List<T>> _list<T>(String fn, T Function(Map<String, dynamic>) make) async {
    final c = db;
    if (c == null || !auth.isAuthed) return const [];
    try {
      return rows(await c.rpc(fn)).map(make).toList();
    } catch (e) {
      if (_behind(e)) return const [];
      rethrow;
    }
  }
}

/// A credit you have at a place (my_wallet(), 062): cashback or a goodwill gesture, with
/// a date to spend it by. Only staff add it, when they settle a bill with your card.
class MyCredit {
  final String id;
  final String venue;
  final String slug;
  final String currency;
  final double amount;
  final double remaining;

  /// cashback | goodwill
  final String reason;
  final String? note;
  final DateTime createdAt;
  final DateTime expiresAt;

  /// live | used | expired
  final String state;
  const MyCredit({required this.id, required this.venue, required this.slug, this.currency = 'INR', required this.amount, required this.remaining, this.reason = 'cashback', this.note, required this.createdAt, required this.expiresAt, this.state = 'live'});

  static double _d(Object? v) => v is num ? v.toDouble() : (double.tryParse('${v ?? 0}') ?? 0);

  factory MyCredit.fromRow(Map<String, dynamic> r) => MyCredit(
        id: '${r['id']}',
        venue: '${r['venue']}',
        slug: '${r['slug']}',
        currency: (r['currency'] as String?) ?? 'INR',
        amount: _d(r['amount']),
        remaining: _d(r['remaining']),
        reason: (r['reason'] as String?) ?? 'cashback',
        note: r['note'] as String?,
        createdAt: DateTime.tryParse('${r['created_at']}')?.toUtc() ?? DateTime.now().toUtc(),
        expiresAt: DateTime.tryParse('${r['expires_at']}')?.toUtc() ?? DateTime.now().toUtc(),
        state: (r['state'] as String?) ?? 'live',
      );

  bool get live => state == 'live';

  /// Runs out within a week: worth a nudge.
  bool soon(DateTime now) => live && expiresAt.isBefore(now.toUtc().add(const Duration(days: 7)));
}

class WalletApi {
  /// Your credit from the last 90 days: live first (soonest to run out first), then used and expired.
  static Future<List<MyCredit>> mine() => GoingOutApi._list('my_wallet', MyCredit.fromRow);

  /// Live credit at each place, summed.
  static Map<String, double> totals(List<MyCredit> credits) {
    final out = <String, double>{};
    for (final c in credits.where((c) => c.live)) {
      out[c.venue] = (out[c.venue] ?? 0) + c.remaining;
    }
    return out;
  }
}

/// Everything on the calendar's "going out" line in one read: the next booking, the
/// queue you're in, a place that would like to know how it went.
class GoingOutGlance {
  final MyBooking? next;
  final MyQueue? queue;
  final FeedbackDue? ask;

  /// Credit that runs out within a week — spend it before it goes.
  final MyCredit? credit;

  /// Everything read, for the phone's reminders.
  final List<MyBooking> bookings;
  final List<MyCredit> credits;
  const GoingOutGlance({this.next, this.queue, this.ask, this.credit, this.bookings = const [], this.credits = const []});
  bool get isEmpty => next == null && queue == null && ask == null && credit == null;

  static Future<GoingOutGlance> load({DateTime? now}) async {
    final t = (now ?? DateTime.now()).toUtc();
    final r = await Future.wait([GoingOutApi.bookings(), GoingOutApi.queue(), GoingOutApi.feedbackDue(), WalletApi.mine()]);
    final books = (r[0] as List<MyBooking>).where((b) => b.upcoming(t) && b.startsAt.isBefore(t.add(const Duration(days: 2)))).toList()
      ..sort((a, b) => a.startsAt.compareTo(b.startsAt));
    final queues = r[1] as List<MyQueue>;
    final asks = r[2] as List<FeedbackDue>;
    final soon = (r[3] as List<MyCredit>).where((c) => c.soon(t)).toList()..sort((a, b) => a.expiresAt.compareTo(b.expiresAt));
    return GoingOutGlance(
      next: books.firstOrNull,
      queue: queues.where((q) => q.ready).firstOrNull ?? queues.firstOrNull,
      ask: asks.firstOrNull,
      credit: soon.firstOrNull,
      bookings: r[0] as List<MyBooking>,
      credits: r[3] as List<MyCredit>,
    );
  }
}

/// The database says why in plain words (061 raises sentences); anything else is the
/// connection.
String goingOutError(Object e) {
  if (e is PostgrestException && e.message.trim().isNotEmpty) {
    final m = e.message.trim();
    return m[0].toUpperCase() + m.substring(1);
  }
  return 'Couldn\'t reach brewdiary — try again.';
}
