// The taste passport's look: the data page, the stamps, the stamp book.
import 'package:brewdiary/app.dart';
import 'package:brewdiary/data/entries.dart';
import 'package:brewdiary/ui/screens/taste_card.dart';
import 'package:brewdiary/ui/widgets/passport.dart';
import 'package:brewdiary/ui/widgets/stamps.dart';
import 'package:brewdiary_core/date.dart';
import 'package:brewdiary_core/game.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

const _place = MileEvent(MileSource.newPlace, 'Bar Termini', '2026-09-28', milesNewPlace);

void main() {
  setUpAll(() async {
    configureForTests();
    await loadFonts();
  });

  group('the machine-readable strip', () {
    test('surname first, then rank, miles, tastes, places, dry nights and the month you began', () {
      final (a, b) = passportMrz(name: 'Asha Rao', rank: 'Connoisseur', miles: 505, tastes: 16, places: 2, dryNights: 0, since: '2026-08-14');
      expect(a, startsWith('P<BWDRAO<<ASHA<'));
      expect(b, startsWith('CONNOISSEUR<<00505M<16T<2P<0D<2608<'));
      expect((a.length, b.length), (40, 40));
    });

    test('a name the strip can\'t print becomes TRAVELLER; what isn\'t given is left out', () {
      final (a, b) = passportMrz(name: 'आशा', rank: 'Newcomer', miles: 0, tastes: 0);
      expect(a, startsWith('P<BWDTRAVELLER<'));
      expect(b, startsWith('NEWCOMER<<00000M<0T<'));
      expect(b, isNot(contains('P<')), reason: 'no places on the share poster');
    });
  });

  test('the stamp book: a page per month, oldest first, a busy month runs on', () {
    final ledger = [
      for (var d = 1; d <= 10; d++) MileEvent(MileSource.firstTaste, 'Drink $d', '2026-09-${d.toString().padLeft(2, '0')}', milesFirstTaste),
      const MileEvent(MileSource.dryNight, 'Dry night', '2026-08-20', milesDryNight),
    ].reversed.toList(); // the ledger is newest first
    final pages = stampBookPages(ledger);
    expect([for (final p in pages) (p.$1, p.$2, p.$3.length)], [('2026-08', 'August 2026', 1), ('2026-09', 'September 2026', 8), ('2026-09', 'September 2026', 2)]);
    expect(pages[1].$3.first.label, 'Drink 1', reason: 'oldest first on a page');
  });

  test('a stamp always lands at the same tilt, and says what it is', () {
    expect(stampTilt(_place), stampTilt(const MileEvent(MileSource.newPlace, 'Bar Termini', '2026-09-28', milesNewPlace)));
    expect(stampTilt(_place).abs(), lessThanOrEqualTo(9 * 3.15 / 180));
    expect(stampWords(_place), 'New place · Bar Termini. September 28. Plus 15 miles.', reason: 'this year: no year');
    expect(stampDate('2026-09-08'), '08 SEP 26');
  });

  testWidgets('the passport opens on its data page; a stamp opens up close; the stamp book turns', (t) async {
    await bootApp(t, prefs: const {'brewdiary.age.v2': 'ok', 'brewdiary.country.v1': 'IN'}, signedIn: true, size: const Size(390, 1400));
    navigatorKey.currentState!.push(MaterialPageRoute(builder: (_) => const TasteCardScreen()));
    await t.pumpAndSettle();
    expect(find.byType(PassportIdCard), findsOneWidget);
    expect(find.text('MILES'), findsOneWidget);

    final g = passportGame(entryStore.entries);
    final newest = g.ledger.first;
    await t.scrollUntilVisible(find.text('LATEST STAMPS'), 300, scrollable: find.byType(Scrollable).first);
    await t.scrollUntilVisible(find.bySemanticsLabel(stampWords(newest)), 200, scrollable: find.byType(Scrollable).first);
    await t.pumpAndSettle();
    await t.tap(find.bySemanticsLabel(stampWords(newest)));
    await t.pumpAndSettle();
    expect(find.text('${formatDayLongYear(newest.date)} · +${newest.miles} miles'), findsOneWidget, reason: 'the stamp, up close');
    Navigator.of(t.element(find.text('${formatDayLongYear(newest.date)} · +${newest.miles} miles'))).pop();
    await t.pumpAndSettle();

    await t.tap(find.text('Stamp book'));
    await t.pumpAndSettle();
    final pages = stampBookPages(g.ledger);
    expect(find.text('Page ${pages.length} of ${pages.length} · ${pages.last.$2}'), findsOneWidget, reason: 'it opens on the latest page');
    await t.tap(find.byTooltip('Page before'));
    await t.pumpAndSettle();
    expect(find.text('Page ${pages.length - 1} of ${pages.length} · ${pages[pages.length - 2].$2}'), findsOneWidget);
    await t.tap(find.byTooltip('Every stamp as a list'));
    await t.pumpAndSettle();
    expect(find.text('Every stamp'), findsOneWidget, reason: 'the same stamps, as a list');
  });

  testWidgets('with reduce motion on, the stamps are simply there', (t) async {
    await bootApp(t, prefs: const {'brewdiary.age.v2': 'ok', 'brewdiary.country.v1': 'IN'}, signedIn: true, size: const Size(390, 1400));
    t.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(t.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final g = passportGame(entryStore.entries);
    navigatorKey.currentState!.push(MaterialPageRoute(builder: (_) => StampBook(ledger: g.ledger)));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400)); // the page route itself
    expect(find.byType(PassportStamp), findsWidgets);
    // No stamp is mid-air: nothing on the page is scaled.
    final scaled = find.descendant(of: find.byType(PassportStamp), matching: find.byWidgetPredicate((w) => w is Transform && w.transform.getMaxScaleOnAxis() > 1.01));
    expect(scaled, findsNothing);
  });
}
