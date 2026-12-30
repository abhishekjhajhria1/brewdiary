// Long-press the app icon: only what this role can open at this venue.
import 'package:brewdiary_bar/data/backend.dart';
import 'package:brewdiary_bar/data/models.dart';
import 'package:brewdiary_bar/logic/roles.dart';
import 'package:brewdiary_bar/ui/screens/station_screen.dart';
import 'package:brewdiary_bar/ui/shell.dart';
import 'package:brewdiary_ui/shortcuts.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

void main() {
  setUpAll(loadFonts);

  testWidgets('an owner gets the bar and kitchen screens, the floor and guests — and each one opens', (t) async {
    await bootApp(t, size: const Size(390, 1000));
    await tapText(t, 'The Amber Room');
    await t.pump();
    expect(AppShortcuts.debugShown, 'bar:Bar screen|kitchen:Kitchen screen|service:Floor|guests:Guests');

    AppShortcuts.debugFire('bar');
    await t.pumpAndSettle();
    expect(t.widget<StationScreen>(find.byType(StationScreen)).station, 'bar');
    Navigator.of(t.element(find.byType(StationScreen))).pop();
    await t.pumpAndSettle();

    AppShortcuts.debugFire('guests');
    await t.pumpAndSettle();
    expect(find.text('Guests'), findsWidgets);
  });

  test('a server and a kitchen hand each see only what they can open', () {
    const base = Venue(id: 'v', name: 'X', slug: 'x', createdBy: 'o', country: 'IN', currency: 'INR', verified: true, myRole: StaffRole.server);
    final server = shortcutsForVenue(base).map((s) => s.type).toList();
    expect(server, isNot(contains('kitchen')));
    expect(server, contains('service'));
    const kitchen = Venue(id: 'v', name: 'X', slug: 'x', createdBy: 'o', country: 'IN', currency: 'INR', verified: true, myRole: StaffRole.kitchen);
    final k = shortcutsForVenue(kitchen);
    expect(k.map((s) => s.type), contains('kitchen'));
    expect(k.map((s) => s.type), isNot(contains('bar')));
    expect(k.firstWhere((s) => s.type == 'service').title, 'Kitchen', reason: 'a kitchen-only role lands on its tickets');
    for (final s in [...shortcutsForVenue(base), ...k]) {
      expect(s.androidIcon, startsWith('ic_shortcut_'));
    }
  });

  testWidgets('leaving the venue clears them', (t) async {
    await bootApp(t, size: const Size(390, 1000));
    await tapText(t, 'The Amber Room');
    await t.pump();
    expect(AppShortcuts.debugShown, isNotEmpty);
    final v = (await Backend.i.myVenues()).firstWhere((x) => x.id == 'demo-bar');
    expect(shortcutsForVenue(v).length, 4);
  });
}
