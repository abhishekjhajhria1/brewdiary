// Going out (061) on the venue side: the page guests find, a booking asked for in the
// guest app, the queue from guests' phones, and what guests told the place after.
import 'package:brewdiary_bar/data/backend.dart';
import 'package:brewdiary_bar/logic/service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

void main() {
  setUpAll(loadFonts);

  // "Tonight" as the app counts it: before 6am it's still last night's service.
  DateTime tonightAt(int hour) {
    final night = nightStart(DateTime.now());
    return DateTime(night.year, night.month, night.day, hour);
  }

  testWidgets('a booking asked for in the guest app: confirm one, decline another with a reason', (t) async {
    final backend = await bootApp(t, size: const Size(390, 1600));
    final asha = backend.guestBooks('demo-bar', name: 'Asha', party: 4, at: tonightAt(21), occasion: 'birthday', note: 'window if you can');
    final ravi = backend.guestBooks('demo-bar', name: 'Ravi', party: 2, at: tonightAt(22));
    await tapText(t, 'The Amber Room');
    await t.tap(find.textContaining('Bookings').first); // "Bookings · n"
    await t.pumpAndSettle();
    expect(find.text('ASKING TO BOOK · 2'), findsOneWidget);
    expect(find.text('from the app · Birthday · window if you can'), findsOneWidget, reason: 'the occasion and note the guest gave');

    await t.tap(find.text('Confirm').first);
    await t.pumpAndSettle();
    final booked = (await Backend.i.bookings('demo-bar', tonightAt(0), tonightAt(23).add(const Duration(hours: 6)))).firstWhere((b) => b.id == asha.id);
    expect(booked.status, 'booked');

    await tapInView(t, 'Can\'t do it');
    await tapText(t, 'Private event that night');
    await tapInSheet(t, 'Tell them');
    final declined = (await Backend.i.bookings('demo-bar', tonightAt(0), tonightAt(23).add(const Duration(hours: 6)))).firstWhere((b) => b.id == ravi.id);
    expect((declined.status, declined.declineReason), ('declined', 'Private event that night'), reason: 'the guest sees why');
    expect(find.textContaining('ASKING TO BOOK'), findsNothing, reason: 'nothing left to answer');
  });

  testWidgets('the queue from guests\' phones: marked as such, and Ready tells their phone', (t) async {
    final backend = await bootApp(t, size: const Size(390, 1600));
    final p = backend.guestQueues('demo-bar', name: 'Meera', party: 3);
    await tapText(t, 'The Amber Room');
    await t.tap(find.textContaining('Waitlist').first); // "Waitlist · 1"
    await t.pumpAndSettle();
    expect(find.textContaining('joined from their phone'), findsOneWidget);
    await tapText(t, 'Ready');
    final now = (await Backend.i.waitlist('demo-bar')).firstWhere((x) => x.id == p.id);
    expect(now.status, 'ready');
    expect(find.textContaining('told they\'re ready'), findsOneWidget);
  });

  testWidgets('your page: about, a price band, highlights, and bookings from the app switched on', (t) async {
    await bootApp(t, size: const Size(390, 2400));
    await tapText(t, 'The Amber Room');
    await tapText(t, 'MORE');
    await tapInView(t, 'Your page');
    await t.enterText(find.byType(TextField).first, 'A long bar, Sunday jazz.');
    await tapText(t, '₹₹₹');
    await tapText(t, 'Live music');
    await tapInView(t, 'Take bookings in the app');
    await t.tap(find.bySemanticsLabel('Take bookings in the app').last);
    await t.pumpAndSettle();
    await tapInView(t, 'Save');
    final v = (await Backend.i.myVenues()).firstWhere((x) => x.id == 'demo-bar');
    expect(v.about, 'A long bar, Sunday jazz.');
    expect(v.priceBand, 3);
    expect(v.highlights, contains('live_music'));
    expect(v.bookingsOpen, isTrue);
    expect(v.bookingsAuto, isFalse, reason: 'confirm each one unless they choose otherwise');
  });

  testWidgets('guest feedback: anonymous unless named, counted by feeling, and a private reply', (t) async {
    final backend = await bootApp(t, size: const Size(390, 1800));
    backend.guestSays('demo-bar', 'loved', note: 'The bartender remembered my usual.');
    backend.guestSays('demo-bar', 'not_great', note: 'Waited 40 minutes for food.', name: 'Kabir');
    await tapText(t, 'The Amber Room');
    await tapText(t, 'MORE');
    await tapInView(t, 'Guest feedback');
    expect(find.text('Loved it · 1'), findsOneWidget);
    expect(find.text('Not great · 1'), findsOneWidget);
    expect(find.textContaining('A guest ·'), findsOneWidget, reason: 'no name unless they chose to give it');
    expect(find.textContaining('Kabir ·'), findsOneWidget);

    await t.tap(find.text('Reply').first);
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField).last, 'So sorry — we\'ve added a cook on Fridays.');
    await tapInSheet(t, 'Send reply');
    final list = await Backend.i.feedback('demo-bar');
    expect(list.where((f) => f.reply != null), hasLength(1));
    expect(find.textContaining('You replied:'), findsOneWidget);
  });
}
