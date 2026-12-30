// Your year, as a story: tap through it, go back, share the card at the end; the calendar
// offers it in December and early January; You can play it any time.
import 'package:brewdiary/app.dart';
import 'package:brewdiary/data/entries.dart';
import 'package:brewdiary/ui/screens/year_story.dart';
import 'package:brewdiary_core/date.dart';
import 'package:brewdiary_core/types.dart';
import 'package:brewdiary_core/year_story.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

Entry _e(String date, String drink, {String? venue, String? mood}) =>
    Entry(id: '$date-$drink', date: date, createdAt: '${date}T20:00:00Z', drink: drink, venue: venue, mood: mood);

final _diary = [
  _e('2026-03-10', 'Negroni', venue: 'Soka', mood: 'smoky'),
  _e('2026-03-11', 'Negroni', venue: 'Soka', mood: 'smoky'),
  _e('2026-03-12', 'Filter coffee', venue: 'Third Wave', mood: 'bright'),
  _e('2026-08-02', 'IPA', venue: 'Toit'),
];

void main() {
  setUpAll(() async {
    configureForTests();
    await loadFonts();
  });

  Future<void> next(WidgetTester t) async {
    await t.tapAt(const Offset(350, 500));
    await t.pumpAndSettle();
  }

  testWidgets('tap through the year: the mosaic, nights, drink of the year, places, words, months — then the card', (t) async {
    await bootApp(t, signedIn: true, size: const Size(390, 844));
    navigatorKey.currentState!.push(MaterialPageRoute(builder: (_) => YearStoryScreen(story: yearStory(_diary, 2026), autoplay: false)));
    await t.pumpAndSettle();
    expect(find.text('2026'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp(r'Your 2026 mosaic')), findsOneWidget);

    await next(t);
    expect(find.text('NIGHTS IN YOUR DIARY'), findsOneWidget);
    expect(find.text('4'), findsOneWidget);
    expect(find.text('3 nights in a row'), findsOneWidget);

    await t.tapAt(const Offset(40, 500)); // the left third goes back
    await t.pumpAndSettle();
    expect(find.text('2026'), findsOneWidget);
    await next(t);

    await next(t);
    expect(find.text('YOUR DRINK OF THE YEAR'), findsOneWidget);
    expect(find.text('Negroni'), findsOneWidget);
    expect(find.text('poured 2 times'), findsOneWidget);

    await next(t);
    expect(find.text('YOUR PLACES'), findsOneWidget);
    expect(find.text('Soka'), findsOneWidget);

    await next(t);
    expect(find.text('HOW IT FELT'), findsOneWidget);
    expect(find.text('smoky'), findsOneWidget);

    await next(t);
    expect(find.text('March was the busiest.'), findsOneWidget);

    await next(t);
    expect(find.textContaining('It started with Negroni'), findsOneWidget);

    await next(t);
    expect(find.byType(YearCard), findsOneWidget);
    expect(find.text('Share my year'), findsOneWidget);
    await next(t);
    expect(find.byType(YearCard), findsOneWidget, reason: 'the card waits for you');
    await t.tap(find.text('Done'));
    await t.pumpAndSettle();
    expect(find.byType(YearStoryScreen), findsNothing);
  });

  testWidgets('it moves on by itself — unless the phone asks for less motion', (t) async {
    await bootApp(t, signedIn: true, size: const Size(390, 844));
    navigatorKey.currentState!.push(MaterialPageRoute(builder: (_) => YearStoryScreen(story: yearStory(_diary, 2026))));
    await t.pump();
    await t.pump(const Duration(milliseconds: 5400));
    await t.pump(const Duration(milliseconds: 600));
    expect(find.text('NIGHTS IN YOUR DIARY'), findsOneWidget);
    Navigator.of(navigatorKey.currentContext!).pop();
    await t.pumpAndSettle();

    t.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(t.platformDispatcher.clearAccessibilityFeaturesTestValue);
    navigatorKey.currentState!.push(MaterialPageRoute(builder: (_) => YearStoryScreen(story: yearStory(_diary, 2026))));
    await t.pump();
    await t.pump(const Duration(seconds: 7));
    expect(find.text('2026'), findsOneWidget, reason: 'waits for a tap');
  });

  testWidgets('a year with nothing in it says how to start, and offers no share', (t) async {
    await bootApp(t, signedIn: true, size: const Size(390, 844));
    navigatorKey.currentState!.push(MaterialPageRoute(builder: (_) => YearStoryScreen(story: yearStory(const [], 2026), autoplay: false)));
    await t.pumpAndSettle();
    expect(find.textContaining('Nothing logged this year yet'), findsOneWidget);
    await next(t);
    expect(find.byType(YearCard), findsOneWidget);
    expect(find.text('Share my year'), findsNothing);
  });

  testWidgets('the calendar doesn\'t offer it in September', (t) async {
    await bootApp(t, signedIn: true, size: const Size(390, 1400));
    expect(find.byType(YearStoryCard), findsOneWidget);
    expect(find.textContaining('as a story'), findsNothing);
  });

  testWidgets('in December the calendar offers your year, and it plays', (t) async {
    appClock = () => DateTime(2026, 12, 30, 20);
    addTearDown(() => appClock = () => testNow);
    await bootApp(t, signedIn: true, size: const Size(390, 1400));
    expect(find.text('Your 2026, as a story'), findsOneWidget);
    await t.tap(find.text('Your 2026, as a story'));
    await t.pumpAndSettle();
    expect(find.byType(YearStoryScreen), findsOneWidget);
    expect(find.text('2026'), findsWidgets);
  });

  testWidgets('You plays it from "Your year"', (t) async {
    await bootApp(t, signedIn: true, size: const Size(390, 1400));
    entryStore.debugUseLocal(_diary);
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('tab-you')));
    await t.pumpAndSettle();
    await t.scrollUntilVisible(find.text('Play it'), 200, scrollable: find.byType(Scrollable).first);
    await t.tap(find.text('Play it'));
    await t.pumpAndSettle();
    expect(find.byType(YearStoryScreen), findsOneWidget);
  });

  test('which year You plays: last year in early January, otherwise this one', () {
    expect(storyYearFor(DateTime(2027, 1, 4)), 2026);
    expect(storyYearFor(DateTime(2027, 2, 1)), 2027);
    expect(storyYearFor(DateTime(2026, 12, 30)), 2026);
  });
}
