// Who is signed in, which venue they're working, and what their role there lets them do.
//
// Since 053 a person's place on a team can change under them: a manager can pause their
// access at any moment. The database stops every call at once (only ACTIVE staff count);
// this keeps the app honest about it — it re-checks every minute while open, when the app
// comes back to the front, and straight after the database refuses something — and a
// person paused mid-shift sees who to report to, not a screen of errors.
import 'dart:async';

import 'package:flutter/widgets.dart';

import '../logic/roles.dart';
import 'backend.dart';
import 'models.dart';
import 'prefs.dart';

class Session extends ChangeNotifier with WidgetsBindingObserver {
  /// The app's one session. Tests swap in a fresh one per case.
  static Session instance = Session();
  static const _venueKey = 'bar.venue.v1';

  /// How often an open app re-checks the person's access (a lock-out, an approval).
  static const recheckEvery = Duration(seconds: 60);

  AppUser? user;
  List<Venue> venues = const [];
  Venue? venue;
  bool ready = false;
  String? error;

  /// Where I'm waiting for a manager's yes, or paused — with why and who to see (053).
  List<StaffAccess> access = const [];

  /// Venues that added my email and wait for the owner's code (053).
  List<MyEnrolment> enrolments = const [];

  /// Set when the venue I was working got locked: the gate shows who to report to.
  StaffAccess? lockedOut;

  /// Set when someone steps back to their venue list on purpose, so a refresh doesn't
  /// drop them straight back into their only venue.
  bool _onList = false;
  StreamSubscription<AppUser?>? _sub;
  Timer? _timer;
  bool _observing = false;
  Future<void>? _inFlight;
  DateTime _lastCheck = DateTime.fromMillisecondsSinceEpoch(0);

  bool get signedIn => user != null;
  StaffRole? get role => venue?.myRole;

  /// What the current role may do here. The database checks again on every call — this
  /// only decides what to show.
  bool can(Cap cap) => role != null && roleCan(role!, cap);

  Future<void> restore() async {
    _sub?.cancel();
    _sub = Backend.i.authChanges.listen((u) async {
      final changed = u?.id != user?.id;
      user = u;
      if (u == null) {
        _clear();
        notifyListeners();
      } else if (changed) {
        await refreshVenues();
      } else {
        notifyListeners();
      }
    });
    user = Backend.i.currentUser;
    if (user != null) {
      // Open on the venues this device last saw (no splash held while the server is
      // asked, and a bar with no signal still opens); the real list follows behind.
      // Someone who was locked out last time waits for the server instead, so a
      // pause never drops off the screen for a moment.
      final kept = _readKept(user!.id);
      if (kept != null) {
        venues = kept;
        final want = Prefs.getString(_venueKey);
        venue = venues.where((v) => v.id == want).firstOrNull ?? (venues.length == 1 ? venues.first : null);
        unawaited(refreshVenues());
      } else {
        await refreshVenues(notify: false);
      }
    }
    ready = true;
    notifyListeners();
    venueRev.addListener(_onVenueChange);
    accessRev.addListener(_onRefused);
    if (!_observing) {
      WidgetsBinding.instance.addObserver(this);
      _observing = true;
    }
    // Re-check on a clock only when someone else can change things (no timer is left
    // running under the widget tests' in-memory stand-in).
    if (Backend.i.live) {
      _timer?.cancel();
      _timer = Timer.periodic(recheckEvery, (_) {
        if (signedIn) unawaited(refreshVenues());
      });
    }
  }

  void _onVenueChange() => unawaited(refreshVenues());

  /// The database refused something: maybe a lock-out landed. Look again (at most every
  /// few seconds, so a screen full of refusals doesn't become a storm of checks).
  void _onRefused() {
    if (!signedIn || DateTime.now().difference(_lastCheck) < const Duration(seconds: 3)) return;
    unawaited(refreshVenues());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && signedIn) unawaited(refreshVenues());
  }

  /// Load where this person stands. One check runs at a time: a call made while one is
  /// running gets a fresh pass straight after it (what changed may have landed mid-check),
  /// and every caller waits for that.
  Future<void> refreshVenues({bool notify = true}) {
    _asked++;
    return _inFlight ??= _checkUntilFresh(notify).whenComplete(() => _inFlight = null);
  }

  int _asked = 0;
  Future<void> _checkUntilFresh(bool notify) async {
    var done = 0;
    while (done < _asked) {
      done = _asked;
      await _refresh(notify);
    }
  }

  /// What the screens show from here, in one string: a re-check that changes none of it
  /// doesn't repaint the app (it runs every minute).
  String get _shape => [
        user?.id,
        error,
        venue?.id,
        lockedOut?.venueId,
        lockedOut?.lockReason,
        lockedOut?.reportTo,
        // Every setting a screen reads off the venue: a switch flipped (phone orders, the
        // pause, capacity…) repaints, here and on the other phones at the next check.
        for (final v in venues)
          '${v.id}:${v.myRole.db}:${v.name}:${v.verified}:${v.city}:${v.servesAlcohol}:${v.geohash}:${v.quietNights.join(',')}:${v.areaShare}:'
              '${v.tableService}:${v.capacity}:${v.ordersDirect}:${v.ordersPaused}:${v.ordersAnon}:'
              '${v.bookingsOpen}:${v.bookingsAuto}:${v.bookingMaxParty}:${v.queueOpen}:${v.priceBand}:${v.highlights.join(',')}:${v.about}:${Venue.hoursJson(v.hours)}',
        for (final a in access) '${a.venueId}:${a.status.db}:${a.lockReason}:${a.reportTo}',
        for (final e in enrolments) '${e.id}:${e.triesLeft}',
      ].join('|');

  Future<void> _refresh(bool notify) async {
    final before = _shape;
    _lastCheck = DateTime.now();
    try {
      venues = await Backend.i.myVenues();
      error = null;
    } catch (e) {
      error = '$e';
    }
    // Waiting, paused and codes to type. A database without 053 simply has none; a failed
    // read (no signal) keeps what we last knew — a blip must never lift a pause off screen.
    try {
      access = await Backend.i.myStaffStatus();
    } on BackendError catch (e) {
      if (e.code == 'needs_update') access = const [];
    } catch (_) {}
    try {
      enrolments = await Backend.i.myEnrolments();
    } on BackendError catch (e) {
      if (e.code == 'needs_update') enrolments = const [];
    } catch (_) {}
    final want = venue?.id ?? lockedOut?.venueId ?? Prefs.getString(_venueKey);
    final lock = access.where((a) => a.locked && a.venueId == want).firstOrNull;
    if (lock != null) {
      // Paused while working here (or since the last time the app was open).
      lockedOut = lock;
      venue = null;
    } else {
      if (lockedOut != null && venues.any((v) => v.id == lockedOut!.venueId)) {
        // Given access again: straight back in.
        Prefs.setString(_venueKey, lockedOut!.venueId);
        _onList = false;
      }
      lockedOut = null;
      final keep = venue?.id ?? Prefs.getString(_venueKey);
      venue = venues.where((v) => v.id == keep).firstOrNull ?? (venues.length == 1 && !_onList ? venues.first : null);
    }
    _keep();
    if (notify && _shape != before) notifyListeners();
  }

  static const _keptKey = 'bar.venues.kept.v1';

  /// What the last good check found, kept for the next launch — only while nobody is
  /// locked out and the check reached the server.
  void _keep() {
    final me = user?.id;
    if (me == null || error != null) return;
    if (lockedOut != null) {
      Prefs.remove(_keptKey);
      return;
    }
    Prefs.setJson(_keptKey, {
      'user': me,
      'venues': [for (final v in venues) {...v.toRow(), 'my_role': v.myRole.db}],
    });
  }

  List<Venue>? _readKept(String userId) {
    final raw = Prefs.getJson<Map<String, dynamic>>(_keptKey);
    if (raw == null || raw['user'] != userId || raw['venues'] is! List) return null;
    try {
      return [
        for (final r in raw['venues'] as List) Venue.fromRow(Map<String, dynamic>.from(r as Map), StaffRole.parse(r['my_role'] as String?)),
      ];
    } catch (_) {
      return null;
    }
  }

  /// After a sign-in completes: take the backend's user and load their venues.
  Future<void> adoptCurrentUser() async {
    user = Backend.i.currentUser;
    if (user != null) await refreshVenues(notify: false);
    notifyListeners();
  }

  void select(Venue v) {
    _onList = false;
    lockedOut = null;
    // The freshest copy we hold: the list on screen may be a check behind.
    venue = venues.where((x) => x.id == v.id).firstOrNull ?? v;
    Prefs.setString(_venueKey, v.id);
    notifyListeners();
  }

  /// Back to the venue list (someone who works at two places).
  void leaveVenue() {
    _onList = true;
    venue = null;
    lockedOut = null;
    Prefs.remove(_venueKey);
    notifyListeners();
  }

  /// Open the paused screen for a venue from the list.
  void showLock(StaffAccess a) {
    lockedOut = a;
    venue = null;
    notifyListeners();
  }

  Future<void> signOut() async {
    await Backend.i.signOut();
    user = null;
    _clear();
    Prefs.remove(_venueKey);
    Prefs.remove(_keptKey);
    notifyListeners();
  }

  void _clear() {
    venues = const [];
    venue = null;
    access = const [];
    enrolments = const [];
    lockedOut = null;
  }

  @override
  void dispose() {
    _sub?.cancel();
    _timer?.cancel();
    venueRev.removeListener(_onVenueChange);
    accessRev.removeListener(_onRefused);
    if (_observing) WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }
}
