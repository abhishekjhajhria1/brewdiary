// Screenshot tour of the taste passport's stamps (skipped unless TOUR is defined):
//   flutter test test/passport_tour_test.dart --dart-define=TOUR=true --update-goldens
// Output: test/tour/*.png (git-ignored).
import 'package:brewdiary/app.dart';
import 'package:brewdiary/data/entries.dart';
import 'package:brewdiary/ui/screens/taste_card.dart';
import 'package:brewdiary/ui/widgets/page.dart';
import 'package:brewdiary/ui/widgets/stamps.dart';
import 'package:brewdiary_core/game.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

const _tour = bool.fromEnvironment('TOUR');

Future<void> _shot(WidgetTester t, String name) => expectLater(find.byType(BrewdiaryApp), matchesGoldenFile('tour/$name.png'));

void _tourTest(String name, Future<void> Function(WidgetTester t) body) => testWidgets(name, body, skip: !_tour);

const sampleStamps = [
  MileEvent(MileSource.newPlace, 'Bar Termini', '2026-09-28', milesNewPlace),
  MileEvent(MileSource.firstTaste, 'Flat White', '2026-09-28', milesFirstTaste),
  MileEvent(MileSource.firstTaste, 'Cold Brew', '2026-09-26', milesFirstTaste, gilded: true),
  MileEvent(MileSource.quest, 'Somewhere new', '2026-09-25', milesQuest),
  MileEvent(MileSource.newKind, 'cocktail', '2026-09-21', milesNewKind),
  MileEvent(MileSource.dryNight, 'Dry night', '2026-09-20', milesDryNight),
  MileEvent(MileSource.collection, 'Tea house', '2026-09-18', milesCollection),
  MileEvent(MileSource.season, 'Monsoon 2026', '2026-09-12', milesSeason),
];

void main() {
  setUpAll(() async {
    configureForTests();
    await loadFonts();
  });

  for (final dark in [true, false]) {
    _tourTest('every stamp, ${dark ? 'dark' : 'light'}', (t) async {
      await bootApp(t, dpr: 2, insets: true, signedIn: true, dark: dark);
      navigatorKey.currentState!.push(MaterialPageRoute(
        builder: (_) => const SubPage(title: 'Stamps', large: false, child: StampPage(title: 'September 2026', stamps: sampleStamps, pageNo: 4)),
      ));
      await t.pumpAndSettle();
      await _shot(t, 'p1_stamps_${dark ? 'dark' : 'light'}');
    });
  }

  _tourTest('the passport, the book, one stamp, the calendar', (t) async {
    await bootApp(t, dpr: 2, insets: true, signedIn: true);
    final g = passportGame(entryStore.entries);
    navigatorKey.currentState!.push(MaterialPageRoute(builder: (_) => StampBook(ledger: g.ledger)));
    await t.pumpAndSettle();
    await _shot(t, 'p2_book');
    await t.drag(find.byType(PageView), const Offset(-160, 0));
    await t.pump(const Duration(milliseconds: 16));
    await _shot(t, 'p3_book_turning');
    await t.pumpAndSettle();
    await t.tap(find.bySemanticsLabel(RegExp(r'^New place')).first);
    await t.pumpAndSettle();
    await _shot(t, 'p4_one_stamp');
    navigatorKey.currentState!.pop();
    navigatorKey.currentState!.pop();
    await t.pumpAndSettle();
    await t.scrollUntilVisible(find.text('PASSPORT'), 300, scrollable: find.byType(Scrollable).first);
    await t.drag(find.byType(Scrollable).first, const Offset(0, 260));
    await t.pumpAndSettle();
    await _shot(t, 'p5_calendar_card');
  });

  _tourTest('the passport in light', (t) async {
    await bootApp(t, dpr: 2, insets: true, signedIn: true, dark: false);
    navigatorKey.currentState!.push(MaterialPageRoute(builder: (_) => const TasteCardScreen()));
    await t.pumpAndSettle();
    await _shot(t, 'p6_passport_light');
    await t.scrollUntilVisible(find.text('LATEST STAMPS'), 300, scrollable: find.byType(Scrollable).first);
    await t.drag(find.byType(Scrollable).first, const Offset(0, -300));
    await t.pumpAndSettle();
    await _shot(t, 'p7_stamps_light');
  });
}
