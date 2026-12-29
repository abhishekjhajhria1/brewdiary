// Going out (supabase/061): a place's page — a listing, never an offer — booking a table,
// the queue from your phone, and a quiet word after. The server is played by stand-ins
// handed to the sheets; the real calls are walked in test/live.
import 'package:brewdiary/app.dart';
import 'package:brewdiary/data/going_out.dart';
import 'package:brewdiary/ui/screens/going_out_screen.dart';
import 'package:brewdiary/ui/widgets/common.dart';
import 'package:brewdiary_core/date.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

const _prefs = {'brewdiary.age.v2': 'ok', 'brewdiary.country.v1': 'IN'};

// Friday 13 March 2026, 10 am in Mumbai.
final _fridayMorning = DateTime.utc(2026, 3, 13, 4, 30);
DateTime _ist(int d, int h, [int m = 0]) => DateTime.utc(2026, 3, d, h, m).subtract(const Duration(minutes: 330));

VenuePage _terrace({bool bookings = true, bool queue = true, bool auto = false}) => VenuePage.fromJson({
      'name': 'Terrace 9',
      'slug': 'terrace-9',
      'kind': 'restaurant',
      'city': 'Bandra',
      'country': 'IN',
      'about': 'Rooftop dinners and a long bar.',
      'price_band': 3,
      'highlights': ['rooftop', 'live_music', 'free_shots'],
      'hours': {
        '5': ['18:00', '01:00'],
        '6': ['18:00', '01:00'],
      },
      'serves_alcohol': true,
      'currency': 'INR',
      'bookings_open': bookings,
      'bookings_auto': auto,
      'booking_max_party': 6,
      'queue_open': queue,
      'has_menu': true,
    });

void main() {
  group('the shapes', () {
    test('a page keeps only the fixed highlights, and reads its hours', () {
      final p = _terrace();
      expect(p.highlights, ['rooftop', 'live_music'], reason: '"free_shots" is not on the list — and never could be');
      expect(p.hours[5], (open: 18 * 60, close: 60));
      expect((p.kindWord, p.isCounter, p.bookingMaxParty), ('Restaurant', false, 6));
      expect(VenuePage.fromJson({'name': 'Cellar Door', 'slug': 'cd', 'kind': 'store', 'about': '  '}).about, isNull);
      expect(VenuePage.fromJson({'name': 'Cellar Door', 'slug': 'cd', 'kind': 'store'}).isCounter, isTrue);
    });

    test('your place in the queue, in words', () {
      MyQueue q(String status, int? place, [int? quoted]) => MyQueue(id: 'w', venue: 'Soka', slug: 'soka', party: 2, status: status, place: place, quotedMin: quoted, joinedAt: DateTime.utc(2026));
      expect(q('waiting', 1).words, 'You\'re next');
      expect(q('waiting', 3, 15).words, '3rd in line · about 15 min');
      expect(q('waiting', 12).words, '12th in line');
      expect(q('ready', null).words, 'Your table is ready — head to the host');
      expect([1, 2, 3, 4, 11, 12, 13, 21, 22, 101].map(ordinal), ['1st', '2nd', '3rd', '4th', '11th', '12th', '13th', '21st', '22nd', '101st']);
    });

    test('a booking: on the place\'s clock, and what its status means', () {
      final b = MyBooking.fromRow({
        'id': 'b1',
        'venue': 'Terrace 9',
        'slug': 'terrace-9',
        'country': 'IN',
        'starts_at': _ist(13, 20, 30).toIso8601String(),
        'party': 4,
        'status': 'requested',
        'occasion': 'birthday',
      });
      expect(b.when(_fridayMorning), 'Today, 8:30 pm');
      expect(b.upcoming(_fridayMorning), isTrue);
      expect(b.statusWords, 'waiting for the place to confirm');
      final no = MyBooking.fromRow({'id': 'b2', 'venue': 'X', 'slug': 'x', 'starts_at': '2026-03-14T14:00:00Z', 'party': 2, 'status': 'declined', 'decline_reason': 'Private event'});
      expect(no.upcoming(_fridayMorning), isFalse);
      expect(no.statusWords, 'they couldn\'t do it — Private event');
    });
  });

  group('on screen', () {
    setUpAll(loadFonts);

    testWidgets('a place\'s page: open or not, a price band, highlights, book or queue — and never a deal', (t) async {
      await bootApp(t, prefs: _prefs, signedIn: true, size: const Size(390, 1600));
      appClock = () => _ist(13, 19).toLocal(); // Friday 7 pm in Mumbai
      addTearDown(() => appClock = () => testNow);
      navigatorKey.currentState!.push(MaterialPageRoute(builder: (_) => VenuePageScreen(slug: 'terrace-9', preview: _terrace())));
      await t.pumpAndSettle();
      expect(find.text('Terrace 9'), findsWidgets);
      expect(find.textContaining('Open now · until 1 am'), findsOneWidget);
      expect(find.textContaining('₹₹₹'), findsOneWidget);
      expect(find.textContaining('a treat'), findsOneWidget);
      expect(find.text('Rooftop'), findsOneWidget);
      expect(find.text('Live music'), findsOneWidget);
      expect(find.text('Book a table'), findsOneWidget);
      expect(find.text('Join the queue'), findsOneWidget);
      expect(find.text('See the menu'), findsOneWidget);
      expect(find.text('Friday'), findsOneWidget);
      expect(find.text('6 pm – 1 am'), findsNWidgets(2));
      expect(find.text('closed'), findsNWidgets(5));
      for (final w in ['% off', 'Deal', 'Free', 'Cashback', 'perk']) {
        expect(find.textContaining(w), findsNothing, reason: 'a page is a listing, never an offer');
      }
      expect(find.textContaining('never an offer'), findsOneWidget);
    });

    testWidgets('signed out, the page says to sign in, and booking waits', (t) async {
      await bootApp(t, prefs: _prefs, size: const Size(390, 1400));
      navigatorKey.currentState!.push(MaterialPageRoute(builder: (_) => VenuePageScreen(slug: 'terrace-9', preview: _terrace())));
      await t.pumpAndSettle();
      expect(find.textContaining('Sign in to brewdiary to book a table'), findsOneWidget);
      await t.tap(find.text('Book a table'));
      await t.pumpAndSettle();
      expect(find.byType(BookingSheet), findsNothing);
    });

    testWidgets('a place that doesn\'t book in the app says walk in', (t) async {
      await bootApp(t, prefs: _prefs, signedIn: true, size: const Size(390, 1400));
      navigatorKey.currentState!.push(MaterialPageRoute(builder: (_) => VenuePageScreen(slug: 'terrace-9', preview: _terrace(bookings: false, queue: false))));
      await t.pumpAndSettle();
      expect(find.text('Book a table'), findsNothing);
      expect(find.text('Join the queue'), findsNothing);
      expect(find.textContaining('Walk in'), findsOneWidget);
    });

    testWidgets('booking: only the times the place keeps, the party up to its limit, an occasion if you like', (t) async {
      await bootApp(t, prefs: _prefs, signedIn: true, size: const Size(390, 1600));
      ({DateTime at, int people, String? occasion, String? note})? asked;
      final done = navigatorKey.currentState!.push<String>(MaterialPageRoute(
        builder: (_) => Scaffold(
          body: SingleChildScrollView(
            child: BookingSheet(
              page: _terrace(),
              now: _fridayMorning,
              send: (at, people, occasion, note) async {
                asked = (at: at, people: people, occasion: occasion, note: note);
                return 'requested';
              },
            ),
          ),
        ),
      ));
      await t.pumpAndSettle();
      expect(find.text('Today'), findsOneWidget);
      expect(find.text('Sat 14 Mar'), findsNothing, reason: 'Saturday is "Tomorrow"');
      expect(find.text('Tomorrow'), findsOneWidget);
      expect(find.text('6 pm'), findsOneWidget);
      expect(find.text('12:30 am'), findsOneWidget, reason: 'Friday night runs past midnight');
      expect(find.text('1 am'), findsNothing, reason: 'nothing at closing time');
      expect(find.text('Pick a time'), findsOneWidget);

      await t.tap(find.text('8:30 pm'));
      await t.pump();
      for (var i = 0; i < 6; i++) {
        await t.tap(find.byTooltip('More people'));
        await t.pump();
      }
      expect(find.bySemanticsLabel('6 people'), findsOneWidget, reason: 'the place\'s largest party is 6');
      await t.tap(find.text('Birthday'));
      await t.pump();
      await t.enterText(find.byType(EditableText), 'a window if there\'s one');
      expect(find.text('Ask for a table'), findsOneWidget);
      expect(find.textContaining('never your number or your diary'), findsOneWidget);
      await t.tap(find.text('Ask for a table'));
      await t.pumpAndSettle();
      expect(await done, 'requested');
      expect(asked!.at, _ist(13, 20, 30));
      expect((asked!.people, asked!.occasion, asked!.note), (6, 'birthday', 'a window if there\'s one'));
    });

    testWidgets('booking: a place that confirms itself says "Book it"; a refusal is said in words', (t) async {
      await bootApp(t, prefs: _prefs, signedIn: true, size: const Size(390, 1600));
      navigatorKey.currentState!.push(MaterialPageRoute(
        builder: (_) => Scaffold(
          body: SingleChildScrollView(
            child: BookingSheet(page: _terrace(auto: true), now: _fridayMorning, send: (_, _, _, _) async => throw StateError('no')),
          ),
        ),
      ));
      await t.pumpAndSettle();
      await t.tap(find.text('7 pm'));
      await t.pump();
      expect(find.text('Book it'), findsOneWidget);
      await t.tap(find.text('Book it'));
      await t.pumpAndSettle();
      expect(find.textContaining('Couldn\'t reach brewdiary'), findsOneWidget);
    });

    testWidgets('the queue: your party, then your place in line', (t) async {
      await bootApp(t, prefs: _prefs, signedIn: true, size: const Size(390, 1000));
      int? people;
      final done = navigatorKey.currentState!.push<int>(MaterialPageRoute(
        builder: (_) => Scaffold(body: QueueSheet(page: _terrace(), send: (n) async => people = n)),
      ));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('More people'));
      await t.pump();
      await t.tap(find.text('Join the queue'));
      await t.pumpAndSettle();
      expect(people, 3);
      expect(await done, 3);
    });

    testWidgets('a word after: pick how it went, anonymous unless you say, then send', (t) async {
      await bootApp(t, prefs: _prefs, signedIn: true, size: const Size(390, 1200));
      (String, String?, bool)? sent;
      final done = navigatorKey.currentState!.push<bool>(MaterialPageRoute(
        builder: (_) => Scaffold(
          body: SingleChildScrollView(child: FeedbackSheet(venue: 'Soka', slug: 'soka', send: (f, n, named) async => sent = (f, n, named))),
        ),
      ));
      await t.pumpAndSettle();
      expect(find.text('Pick how it went'), findsOneWidget);
      expect(find.textContaining('Anonymous'), findsOneWidget);
      expect(find.textContaining('nobody earns anything'), findsOneWidget);
      await t.tap(find.text('Loved it'));
      await t.pump();
      await t.enterText(find.byType(EditableText), 'The window table was perfect');
      await t.tap(find.byType(BdToggle));
      await t.pump();
      expect(find.textContaining('see your display name'), findsOneWidget);
      await t.tap(find.text('Send to Soka'));
      await t.pumpAndSettle();
      expect(sent, ('loved', 'The window table was perfect', true));
      expect(await done, isTrue);
    });

    testWidgets('the calendar\'s card: the table ready glows, the next table, how was it', (t) async {
      await bootApp(t, prefs: _prefs, signedIn: true, size: const Size(390, 900));
      final g = GoingOutGlance(
        queue: MyQueue(id: 'w', venue: 'Soka', slug: 'soka', party: 2, status: 'ready', joinedAt: DateTime.utc(2026)),
        next: MyBooking(id: 'b', venue: 'Terrace 9', slug: 'terrace-9', country: 'IN', startsAt: DateTime.utc(2026, 9, 29, 15), party: 4, status: 'booked'),
        ask: (venue: 'Cellar Door', slug: 'cellar-door'),
      );
      navigatorKey.currentState!.push(MaterialPageRoute(builder: (_) => Scaffold(body: ListView(children: [GoingOutCard(preview: g)]))));
      await t.pumpAndSettle();
      expect(find.text('Your table at Soka is ready'), findsOneWidget);
      expect(find.textContaining('Terrace 9 ·'), findsOneWidget);
      expect(find.textContaining('confirmed'), findsOneWidget);
      expect(find.text('How was Cellar Door?'), findsOneWidget);
      await t.tap(find.text('How was Cellar Door?'));
      await t.pumpAndSettle();
      expect(find.byType(FeedbackSheet), findsOneWidget);
    });

    testWidgets('nothing coming up: the calendar shows no card at all', (t) async {
      await bootApp(t, prefs: _prefs, signedIn: true, size: const Size(390, 900));
      navigatorKey.currentState!.push(MaterialPageRoute(builder: (_) => const Scaffold(body: GoingOutCard())));
      await t.pumpAndSettle();
      expect(find.byType(Glass), findsNothing, reason: 'not connected here — and it never nags');
    });

    testWidgets('going out: the queue, your tables, earlier, and a place\'s reply', (t) async {
      await bootApp(t, prefs: _prefs, signedIn: true, size: const Size(390, 1800));
      final now = _fridayMorning;
      navigatorKey.currentState!.push(MaterialPageRoute(
        builder: (_) => GoingOutScreen(
          now: now,
          preview: (
            queue: [MyQueue(id: 'w', venue: 'Soka', slug: 'soka', party: 2, status: 'waiting', place: 2, joinedAt: now)],
            bookings: [
              MyBooking(id: 'b1', venue: 'Terrace 9', slug: 'terrace-9', country: 'IN', startsAt: _ist(13, 20, 30), party: 4, status: 'booked'),
              MyBooking(id: 'b0', venue: 'Third Wave', slug: 'third-wave', country: 'IN', startsAt: _ist(10, 13), party: 2, status: 'seated'),
            ],
            words: [
              MyFeedback(id: 'f', venue: 'Third Wave', slug: 'third-wave', feeling: 'good', note: 'Lovely flat white', reply: 'Thank you — see you soon!', createdAt: now),
            ],
          ),
        ),
      ));
      await t.pumpAndSettle();
      expect(find.text('IN THE QUEUE'), findsOneWidget);
      expect(find.text('2nd in line at Soka'), findsOneWidget);
      expect(find.text('Leave'), findsOneWidget);
      expect(find.text('Terrace 9 · Today, 8:30 pm'), findsOneWidget);
      expect(find.text('Cancel'), findsOneWidget);
      expect(find.text('EARLIER'), findsOneWidget);
      expect(find.textContaining('you were there'), findsOneWidget);
      expect(find.text('Lovely flat white'), findsOneWidget);
      expect(find.text('Anonymous'), findsOneWidget);
      expect(find.text('THIRD WAVE REPLIED'), findsOneWidget);
      expect(find.text('Thank you — see you soon!'), findsOneWidget);
    });

    testWidgets('going out with nothing booked points to Discover', (t) async {
      await bootApp(t, prefs: _prefs, signedIn: true, size: const Size(390, 900));
      navigatorKey.currentState!.push(MaterialPageRoute(builder: (_) => const GoingOutScreen(preview: (queue: [], bookings: [], words: []))));
      await t.pumpAndSettle();
      expect(find.textContaining('No tables booked'), findsOneWidget);
      expect(find.text('Discover'), findsWidgets);
    });
  });
}
