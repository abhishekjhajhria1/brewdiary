// A new ticket on the bar's screen chimes as well as buzzing — and the station's own
// "Sound on" chip silences it on this tablet.
import 'package:brewdiary_bar/data/prefs.dart';
import 'package:brewdiary_bar/device/chime.dart';
import 'package:brewdiary_bar/ui/screens/station_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

void main() {
  setUpAll(loadFonts);

  testWidgets('a new table on the bar screen chimes; sound off keeps it quiet', (t) async {
    final backend = await bootApp(t, size: const Size(390, 1000));
    await tapText(t, 'The Amber Room');
    await tapInView(t, 'Bar tickets');
    expect(find.byType(StationScreen), findsOneWidget);
    debugChimes = 0;

    // What was already on screen when it opened never chimes.
    floorRev.bump();
    await t.pumpAndSettle();
    expect(debugChimes, 0);

    // A new table orders a drink: one chime.
    await backend.openTab('demo-bar', 'tab-t4', tableId: 'tb-t4', covers: 2);
    await backend.addLines('tab-t4', [
      {'item': 'm1', 'qty': 1},
    ]);
    floorRev.bump();
    await t.pumpAndSettle();
    expect(debugChimes, 1);
    expect(find.text('Sound on'), findsOneWidget);

    // Sound off: the next new table buzzes, but doesn't chime.
    await t.tap(find.text('Sound on'));
    await t.pumpAndSettle();
    expect(find.text('Sound off'), findsOneWidget);
    expect(ticketChime('demo-bar', 'bar'), isFalse);
    await backend.openTab('demo-bar', 'tab-t6', tableId: 'tb-t6', covers: 2);
    await backend.addLines('tab-t6', [
      {'item': 'm1', 'qty': 1},
    ]);
    floorRev.bump();
    await t.pumpAndSettle();
    expect(debugChimes, 1);
    expect(ticketChime('demo-bar', 'kitchen'), isTrue, reason: 'one station at a time');
  });
}
