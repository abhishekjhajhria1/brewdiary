// Offers and cashback (062) on the venue side: making an offer, settling a bill with the
// guest's card, an offer and their credit (the numbers worked out like the server does),
// goodwill credit, and a guest who's running late.
import 'package:brewdiary_bar/data/backend.dart';
import 'package:brewdiary_bar/data/models.dart';
import 'package:brewdiary_bar/logic/service.dart';
import 'package:brewdiary_bar/ui/screens/tab_screen.dart';
import 'package:brewdiary_bar/ui/widgets/common.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';
import 'support/fake_backend.dart';

void main() {
  setUpAll(loadFonts);

  // A LineField by the label above it.
  Finder field(String label) => find.descendant(of: find.ancestor(of: find.text(label.toUpperCase()), matching: find.byType(LineField)).last, matching: find.byType(EditableText));

  Future<Venue> amber() async => (await Backend.i.myVenues()).firstWhere((v) => v.id == 'demo-bar');

  testWidgets('a new offer: 20% off, what guests will see, then on the list', (t) async {
    await bootApp(t, size: const Size(390, 2400));
    await tapText(t, 'The Amber Room');
    await tapText(t, 'MORE');
    await tapInView(t, 'Offers & cashback');
    expect(find.textContaining('No offers yet'), findsOneWidget);
    await tapInView(t, 'New offer');
    await t.enterText(field('Percent'), '20');
    await t.enterText(field('Up to (optional)'), '500');
    await t.pumpAndSettle();
    expect(find.text('GUESTS SEE'), findsOneWidget);
    expect(find.text('20% off'), findsWidgets);
    expect(find.text('up to ₹500 · every day'), findsOneWidget);
    await tapInSheet(t, 'Start the offer');
    final offers = await Backend.i.offers('demo-bar');
    expect(offers.single.headline('INR'), '20% off');
    expect(offers.single.maxAmount, 500);
    expect(find.textContaining('20% off · 20% off'), findsOneWidget, reason: 'the list shows it');
    expect(find.textContaining('on now'), findsOneWidget);
  });

  testWidgets('settling a bill with the guest\'s card: cashback offer and their credit, worked out like the server', (t) async {
    final backend = await bootApp(t, size: const Size(390, 2400));
    await Backend.i.saveOffer('demo-bar', const Offer(title: 'Come back soon', kind: 'cashback', value: 10, creditDays: 30));
    backend.guestHasCredit('demo-bar', 100);
    await tapText(t, 'The Amber Room');
    final v = await amber();
    t.state<NavigatorState>(find.byType(Navigator).first).push(MaterialPageRoute(builder: (_) => TabScreen(venue: v, tabId: 'tab-t5', where: 'T5')));
    await t.pumpAndSettle();
    await tapInView(t, 'Settle and close');
    expect(find.text('Due ₹780'), findsOneWidget, reason: 'an espresso martini and fries');

    await t.enterText(find.widgetWithText(TextField, 'K7P2QX'), FakeBackend.demoGuestCode);
    await tapInSheet(t, 'Check');
    expect(find.textContaining('Meera\'s card · ₹100 credit here'), findsOneWidget);
    await t.tap(find.bySemanticsLabel('Use their credit').last);
    await t.pumpAndSettle();
    await tapInSheet(t, '10% back as credit · Come back soon');
    expect(find.text('− ₹100'), findsOneWidget);
    expect(find.text('Due ₹680'), findsOneWidget);
    expect(find.textContaining('₹78 goes back to Meera as credit, to spend within 30 days'), findsOneWidget);

    await t.ensureVisible(find.text('Close the tab').last);
    await t.pumpAndSettle();
    await t.tap(find.text('Close the tab').last);
    await t.pump();
    await t.pump(const Duration(milliseconds: 300)); // the toast, mid-way (settling would wait it out)
    expect(find.textContaining('₹78 back to Meera as credit'), findsOneWidget);
    await t.pumpAndSettle();
    expect(backend.creditOf('demo-bar'), 78, reason: 'the ₹100 was spent; ₹78 came back');
    final stats = await Backend.i.offerStats('demo-bar');
    expect((stats.single.bills, stats.single.cashback), (1, 78.0));
  });

  testWidgets('an old card is refused, and the bill goes back to plain', (t) async {
    await bootApp(t, size: const Size(390, 2000));
    await tapText(t, 'The Amber Room');
    final v = await amber();
    t.state<NavigatorState>(find.byType(Navigator).first).push(MaterialPageRoute(builder: (_) => TabScreen(venue: v, tabId: 'tab-t5', where: 'T5')));
    await t.pumpAndSettle();
    await tapInView(t, 'Settle and close');
    await t.enterText(find.widgetWithText(TextField, 'K7P2QX'), 'ZZZZZZ');
    await tapInSheet(t, 'Check');
    expect(find.textContaining('That card has run out'), findsOneWidget);
    expect(find.text('Due ₹780'), findsOneWidget);
  });

  testWidgets('goodwill credit: a manager gives a guest ₹250 for a week', (t) async {
    final backend = await bootApp(t, size: const Size(390, 2400));
    await tapText(t, 'The Amber Room');
    await tapText(t, 'MORE');
    await tapInView(t, 'Offers & cashback');
    await tapInView(t, 'Give a guest credit');
    await t.enterText(find.widgetWithText(TextField, 'K7P2QX'), FakeBackend.demoGuestCode);
    await t.enterText(field('Credit'), '250');
    await t.enterText(field('Why (they see it)'), 'Sorry about the wait');
    await tapInSheet(t, '7 days');
    await t.ensureVisible(find.text('Give the credit').last);
    await t.pumpAndSettle();
    await t.tap(find.text('Give the credit').last);
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('Given — ₹250, runs out in 7 days'), findsOneWidget);
    await t.pumpAndSettle();
    expect(backend.creditOf('demo-bar'), 250);
    expect(find.text('₹250'), findsWidgets, reason: 'the credit book shows it out with guests');
  });

  testWidgets('a guest running late: the host sees it on the booking', (t) async {
    final backend = await bootApp(t, size: const Size(390, 1600));
    final night = nightStart(DateTime.now()); // before 6am it's still last night's service
    final b = backend.guestBooks('demo-bar', name: 'Asha', party: 2, at: DateTime(night.year, night.month, night.day, 21));
    await Backend.i.answerBooking(b.id, true);
    backend.guestRunsLate(b.id, 15);
    await tapText(t, 'The Amber Room');
    await t.tap(find.textContaining('Bookings').first);
    await t.pumpAndSettle();
    expect(find.text('Running 15 min late — told you from the app'), findsOneWidget);
  });
}
