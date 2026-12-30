// Long-press the app icon: Log a drink, Scan a table, Your tables, Ask Ninkasi.
import 'package:brewdiary/ui/screens/bartender_screen.dart';
import 'package:brewdiary/ui/screens/going_out_screen.dart';
import 'package:brewdiary/ui/widgets/log_sheet.dart';
import 'package:brewdiary_ui/shortcuts.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

void main() {
  setUpAll(() async {
    configureForTests();
    await loadFonts();
  });

  testWidgets('the icon\'s shortcuts, and where each one goes', (t) async {
    await bootApp(t, signedIn: true, size: const Size(390, 900));
    expect(AppShortcuts.debugShown, 'log:Log a drink|scan:Scan a table|going_out:Your tables|ninkasi:Ask Ninkasi');

    AppShortcuts.debugFire('log');
    await t.pumpAndSettle();
    expect(find.byType(LogSheet), findsOneWidget, reason: 'today\'s sheet, ready to write in');
    await t.tapAt(const Offset(195, 60)); // close it
    await t.pumpAndSettle();
    Navigator.of(t.element(find.byType(Scaffold).first)).popUntil((r) => r.isFirst);
    await t.pumpAndSettle();

    AppShortcuts.debugFire('going_out');
    await t.pumpAndSettle();
    expect(find.byType(GoingOutScreen), findsOneWidget);
    Navigator.of(t.element(find.byType(GoingOutScreen))).pop();
    await t.pumpAndSettle();

    AppShortcuts.debugFire('ninkasi');
    await t.pumpAndSettle();
    expect(find.byType(BartenderScreen), findsOneWidget);
  });
}
