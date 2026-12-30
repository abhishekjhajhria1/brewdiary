// The venue's live line (060): the bar's screen hears an order instead of waiting for
// the next check.
//
// While a venue is open on this phone, it listens to that venue's signals — "lines
// changed", "requests changed", "door changed" — and turns each into the refresh the
// screens already listen to (floorRev, doorRev, menuRev, bookingsRev). A burst (an order
// of five lines, three tables at once) becomes one refresh. The line is dropped when the
// app goes to the background (the free plan allows 200 open at once across every
// phone) and picked up again, with one catch-up refresh, when it comes back.
//
// Polling stays as the fallback: the screens check every 10–20 s while the line is
// down, and only once a minute while it's open (see [Live.pollDue]).
import 'dart:async';

import 'package:flutter/widgets.dart';

import 'backend.dart';
import 'prefs.dart';

class Live with WidgetsBindingObserver {
  /// The app's one live line. Tests swap in a fresh one.
  static Live instance = Live();

  /// Whether the line is open right now.
  final open = ValueNotifier<bool>(false);

  String? _venue;
  StreamSubscription<String>? _sub;
  Timer? _gather;
  final Set<String> _heard = {};
  bool _observing = false;

  /// Follow [venueId]'s signals (null: none). Calling it again with the same venue
  /// does nothing, so a screen can call it from build.
  void follow(String? venueId) {
    if (venueId == _venue) return;
    _stop();
    _venue = venueId;
    if (venueId == null) return;
    if (!_observing) {
      WidgetsBinding.instance.addObserver(this);
      _observing = true;
    }
    _start();
  }

  void _start() {
    final v = _venue;
    if (v == null || _sub != null) return;
    _sub = Backend.i.serviceSignals(v, onState: (o) => open.value = o).listen(_hear, onError: (Object _) => open.value = false);
  }

  void _stop() {
    _sub?.cancel();
    _sub = null;
    _gather?.cancel();
    _gather = null;
    _heard.clear();
    open.value = false;
  }

  void _hear(String topic) {
    _heard.add(topic);
    _gather ??= Timer(const Duration(milliseconds: 250), _refresh);
  }

  void _refresh() {
    _gather = null;
    final t = {..._heard};
    _heard.clear();
    if (t.any(const {'lines', 'tabs', 'requests', 'calls', 'waitlist'}.contains)) floorRev.bump();
    if (t.contains('door')) doorRev.bump();
    if (t.contains('menu')) menuRev.bump();
    if (t.contains('bookings')) bookingsRev.bump();
    if (t.contains('feedback')) feedbackRev.bump();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      final v = _venue;
      _stop();
      _venue = v; // remembered, so coming back picks the same line up
    } else if (state == AppLifecycleState.resumed && _venue != null && _sub == null) {
      _start();
      floorRev.bump(); // whatever happened while the phone was in a pocket
    }
  }

  /// For a screen's polling clock: is a check due? Every tick while the line is down;
  /// once a minute while it's open (a safety net for a message lost on the way).
  bool pollDue(DateTime last) => !open.value || DateTime.now().difference(last) >= const Duration(seconds: 60);
}
