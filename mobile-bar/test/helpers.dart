// Test plumbing: real fonts, and a one-call boot of the app against the in-memory
// stand-in server (test/support/fake_backend.dart).
import 'dart:io';

import 'package:brewdiary_bar/app.dart';
import 'package:brewdiary_bar/data/backend.dart';
import 'support/fake_backend.dart';
import 'package:brewdiary_bar/data/prefs.dart';
import 'package:brewdiary_bar/data/session.dart';
import 'package:brewdiary_bar/ui/widgets/common.dart' show Loader;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show Scrollable;
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:brewdiary_ui/shortcuts.dart';

Future<void> loadFonts() async {
  Future<void> load(String family, List<String> paths) async {
    final loader = FontLoader(family);
    for (final p in paths) {
      loader.addFont(Future.value(ByteData.view(File(p).readAsBytesSync().buffer)));
    }
    await loader.load();
  }

  await load('Hanken Grotesk', ['assets/fonts/HankenGrotesk.ttf', 'assets/fonts/HankenGrotesk-Italic.ttf']);
  await load('Newsreader', ['assets/fonts/Newsreader.ttf', 'assets/fonts/Newsreader-Italic.ttf']);
  await load('Phosphor', ['assets/fonts/Phosphor.ttf']);
  await load('PhosphorFill', ['assets/fonts/Phosphor-Fill.ttf']);
  await load('PhosphorBold', ['assets/fonts/Phosphor-Bold.ttf']);
}

/// Boot the app on a fresh stand-in venue. Returns the backend so a test can poke at it.
Future<FakeBackend> bootApp(WidgetTester t, {bool signedIn = true, Size size = const Size(390, 844), Map<String, Object> prefs = const {}}) async {
  Loader.forgetAll(); // each walk-through starts with nothing remembered
  AppShortcuts.enabled = false; // no native side in tests
  AppShortcuts.debugReset();
  t.view.physicalSize = size * 2;
  t.view.devicePixelRatio = 2;
  addTearDown(t.view.reset);
  SharedPreferences.setMockInitialValues({...prefs});
  Prefs.useInstance(await SharedPreferences.getInstance());
  final backend = FakeBackend.seeded(signedIn: signedIn);
  Backend.use(backend);
  Session.instance = Session();
  await Session.instance.restore();
  await t.pumpWidget(const BarApp());
  await t.pumpAndSettle();
  return backend;
}

/// Tap the first widget showing [text] and settle.
Future<void> tapText(WidgetTester t, String text) async {
  await t.tap(find.text(text).first);
  await t.pumpAndSettle();
}

/// Scroll [text] to the middle of the page — clear of the top bar and the floating tab
/// bar — then tap it and settle.
Future<void> tapInView(WidgetTester t, String text) async {
  // Scroll until it's BUILT (a long page builds lazily), then centre the first match.
  await t.scrollUntilVisible(find.text(text), 120, scrollable: find.byType(Scrollable).first);
  final f = find.text(text).first;
  await Scrollable.ensureVisible(t.element(f), alignment: .5);
  await t.pumpAndSettle();
  await t.tap(f);
  await t.pumpAndSettle();
}

/// Tap [text] in the sheet on top (the last match), scrolling the sheet to it first.
Future<void> tapInSheet(WidgetTester t, String text) async {
  final f = find.text(text).last;
  await t.ensureVisible(f);
  await t.pumpAndSettle();
  await t.tap(f);
  await t.pumpAndSettle();
}
