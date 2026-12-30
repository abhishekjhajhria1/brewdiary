// Long-press the app icon: a few shortcuts straight into what you came for — "Log a
// drink", "Scan a table" in the guest app; "Bar screen", "Kitchen screen" for staff.
// One copy for both apps (quick_actions works on Android and iOS alike).
//
// Each app's shell says which shortcuts to show (`show`, only what this person can
// open) and what to do when one is tapped (`listen`). Tests can't reach the native side,
// so `enabled` is off there and `debugFire` plays a tap.
import 'package:flutter/foundation.dart';
import 'package:quick_actions/quick_actions.dart';

typedef AppShortcut = ({String type, String title, String? androidIcon});

abstract final class AppShortcuts {
  /// Off in widget tests, where the native side doesn't exist.
  static bool enabled = true;
  static const _qa = QuickActions();
  static void Function(String type)? _handler;
  static String? _shown;

  /// What to do when a shortcut is tapped (also the one that opened the app).
  static void listen(void Function(String type) onAction) {
    _handler = onAction;
    if (!enabled) return;
    _qa.initialize((type) => _handler?.call(type)).catchError((Object e) => debugPrint('[brewdiary] shortcuts: $e'));
  }

  /// The shortcuts on the icon, in order (the phone shows up to four). Only re-set when
  /// they change.
  static void show(List<AppShortcut> items) {
    final sig = items.map((i) => '${i.type}:${i.title}').join('|');
    if (sig == _shown) return;
    _shown = sig;
    if (!enabled) return;
    _qa
        .setShortcutItems([for (final i in items) ShortcutItem(type: i.type, localizedTitle: i.title, icon: i.androidIcon)])
        .catchError((Object e) => debugPrint('[brewdiary] shortcuts: $e'));
  }

  /// What's on the icon now (tests).
  static String? get debugShown => _shown;

  /// Tests: play a tap on a shortcut.
  static void debugFire(String type) => _handler?.call(type);

  /// Tests: start clean.
  static void debugReset() {
    _handler = null;
    _shown = null;
  }
}
