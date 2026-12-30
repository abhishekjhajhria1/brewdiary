// The nightly reminder — a REAL scheduled notification on the phone.
//
// On the website this toggle only saved a flag and asked for permission; nothing
// ever fired. Here it schedules local notifications entirely on the device (no
// push server, no data leaves the phone): one each evening for the next four
// weeks, skipping any evening you've already written in — log tonight and
// tonight's reminder quietly cancels. Using the app rolls the window forward, so
// it keeps going while you keep the diary and goes quiet after a month away.
// Tapping it opens today's log sheet. Copy stays calm: an invitation to write a
// line, never a nudge to drink.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import 'package:brewdiary_core/date.dart';
import 'package:brewdiary_core/money.dart' show formatMoney;
import 'package:brewdiary_core/offers.dart' show creditExpiryWords;
import 'base.dart';
import 'entries.dart';
import 'going_out.dart';

class ReminderStore extends ChangeNotifier {
  static final instance = ReminderStore();
  static const _key = 'brewdiary.reminder';
  static const _timeKey = 'brewdiary.reminder.time';

  /// The old single repeating reminder (cancelled on the next schedule).
  static const _legacyId = 7001;

  /// One id per evening in the window: 7100 = today, 7101 = tomorrow, …
  static const _baseId = 7100;
  static const _days = 28;

  final _plugin = FlutterLocalNotificationsPlugin();
  bool _ready = false;
  bool _wired = false;
  Timer? _debounce;
  String? _scheduled; // what's armed right now, so an edit that changes nothing doesn't re-arm

  /// Set when a reminder is tapped (or launched the app); the shell answers by
  /// opening today's log sheet, and clears it.
  final openToday = ValueNotifier<bool>(false);

  /// Set when the morning check-in is tapped; the shell opens the morning-after page.
  final openMorning = ValueNotifier<bool>(false);

  /// Set when a going-out reminder is tapped (your table tonight, credit running out);
  /// the shell opens Going out.
  final openGoingOut = ValueNotifier<bool>(false);

  bool get on => Prefs.getString(_key) == 'on';

  TimeOfDay get time {
    final raw = Prefs.getString(_timeKey) ?? '21:30';
    final p = raw.split(':');
    return TimeOfDay(hour: int.tryParse(p[0]) ?? 21, minute: int.tryParse(p.elementAtOrNull(1) ?? '') ?? 30);
  }

  Future<void> _init() async {
    if (_ready) return;
    tzdata.initializeTimeZones();
    try {
      final info = await FlutterTimezone.getLocalTimezone();
      tz.setLocalLocation(tz.getLocation(info.identifier));
    } catch (_) {
      // Unknown zone name — fall back to UTC scheduling; the time will still repeat daily.
    }
    await _plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
        iOS: DarwinInitializationSettings(requestAlertPermission: false, requestBadgePermission: false, requestSoundPermission: false),
      ),
      // A pacing nudge just opens the app; the nightly reminder opens today's sheet.
      onDidReceiveNotificationResponse: (r) => _route(r.payload),
    );
    _ready = true;
  }

  /// Re-arm on launch so a reboot or reinstall never silently drops the reminder,
  /// and follow the diary from here on: a new entry can cancel tonight's.
  Future<void> restore() async {
    if (!_wired) {
      _wired = true;
      entryStore.addListener(_rearmSoon);
      AppLifecycleListener(onResume: _rearmSoon);
    }
    if (!on && !goingOut) return;
    try {
      await _init();
      final launch = await _plugin.getNotificationAppLaunchDetails();
      if (launch?.didNotificationLaunchApp ?? false) _route(launch?.notificationResponse?.payload);
      if (on) await _schedule();
    } catch (e) {
      logDebug(e);
    }
  }

  /// A tapped notification opens the right place.
  void _route(String? payload) {
    if (payload == _morningPayload) {
      openMorning.value = true;
    } else if (payload == _goingOutPayload) {
      openGoingOut.value = true;
    } else if (payload != _pacePayload && payload != _readyPayload) {
      openToday.value = true;
    }
  }

  void _rearmSoon() {
    if (!on) return;
    _debounce?.cancel();
    _debounce = Timer(const Duration(seconds: 2), () => _schedule().catchError((Object e) => logDebug(e)));
  }

  Future<bool> _requestPermission() async {
    final android = _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
    final ios = _plugin.resolvePlatformSpecificImplementation<IOSFlutterLocalNotificationsPlugin>();
    if (android != null) return await android.requestNotificationsPermission() ?? false;
    if (ios != null) return await ios.requestPermissions(alert: true, sound: true) ?? false;
    return true;
  }

  Future<void> _cancelAll() async {
    await _plugin.cancel(id: _legacyId);
    for (var d = 0; d < _days; d++) {
      await _plugin.cancel(id: _baseId + d);
    }
    _scheduled = null;
  }

  /// The evenings to remind, as (days from today, wall-clock time): the next
  /// [days] evenings at [t], less any already past and any you've written in.
  static List<(int, DateTime)> evenings(DateTime now, TimeOfDay t, Set<String> written, {int days = _days}) {
    final out = <(int, DateTime)>[];
    for (var d = 0; d < days; d++) {
      final at = DateTime(now.year, now.month, now.day + d, t.hour, t.minute);
      if (at.isAfter(now) && !written.contains(toKey(at))) out.add((d, at));
    }
    return out;
  }

  Future<void> _schedule({bool force = false}) async {
    await _init();
    final n = tz.TZDateTime.now(tz.local);
    final now = DateTime(n.year, n.month, n.day, n.hour, n.minute, n.second);
    final t = time;
    final due = evenings(now, t, {for (final e in entryStore.entries) e.date});
    final plan = [toKey(now), '${t.hour}:${t.minute}', for (final (d, _) in due) d].join('|');
    if (!force && plan == _scheduled) return;
    await _cancelAll();
    for (final (d, at) in due) {
      await _plugin.zonedSchedule(
        id: _baseId + d,
        scheduledDate: tz.TZDateTime(tz.local, at.year, at.month, at.day, at.hour, at.minute),
        title: 'brewdiary',
        body: 'A line for today? Tap to open your diary.',
        notificationDetails: const NotificationDetails(
          android: AndroidNotificationDetails('nightly', 'Nightly reminder', channelDescription: 'One gentle reminder to write in your diary.', importance: Importance.defaultImportance),
          iOS: DarwinNotificationDetails(),
        ),
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      );
    }
    _scheduled = plan;
  }

  /// Turn it on (asks permission first) or off. Returns false if permission was refused.
  Future<bool> setOn(bool value) async {
    if (!value) {
      await Prefs.setString(_key, 'off');
      notifyListeners();
      _debounce?.cancel();
      try {
        await _init();
        await _cancelAll();
      } catch (_) {}
      return true;
    }
    try {
      await _init();
      if (!await _requestPermission()) return false;
      await Prefs.setString(_key, 'on');
      await _schedule(force: true);
      notifyListeners();
      return true;
    } catch (e) {
      logDebug(e);
      return false;
    }
  }

  Future<void> setTime(TimeOfDay t) async {
    await Prefs.setString(_timeKey, '${t.hour}:${t.minute}');
    notifyListeners();
    if (on) await _schedule(force: true);
  }

  // ── pacing: a few water-break nudges for one night ─────────────────────────
  // Opt-in, per night, and it only ever says "slow down": a glass of water between
  // rounds. It never counts drinks and never suggests another.
  // ── "your order is ready" (059) ─────────────────────────────────────────────
  // Only while the app is open (it asks the server every few seconds while an order is
  // on its way): no push server, nothing about you leaves the phone.
  static const _readyBase = 7400;
  static const _readyPayload = 'ready';

  /// Asked once, when a phone order goes in — so "ready" reaches a phone in a pocket.
  Future<bool> askForReady() async {
    try {
      await _init();
      return await _requestPermission();
    } catch (e) {
      logDebug(e);
      return false;
    }
  }

  /// An order you placed is ready to collect (or on its way to your table).
  Future<void> orderReady(int n, String title, String body) async {
    try {
      await _init();
      await _plugin.show(
        id: _readyBase + n % 999,
        title: title,
        body: body,
        payload: _readyPayload,
        notificationDetails: const NotificationDetails(
          android: AndroidNotificationDetails('orders', 'Your orders', channelDescription: 'When an order you placed from a table or a counter is ready.', importance: Importance.high, priority: Priority.high),
          iOS: DarwinNotificationDetails(),
        ),
      );
    } catch (e) {
      logDebug(e);
    }
  }

  // ── going out (061, 062) ────────────────────────────────────────────────────
  // Your table tonight, and credit about to run out — scheduled on this phone from what
  // the app already read (my_bookings, my_wallet). No push server; nothing leaves the
  // phone. On unless you switch it off (Settings); it never asks for permission by
  // itself — booking a table or ordering from a table does.
  static const _tableBase = 7500; // up to 5 tables
  static const _creditBase = 7600; // up to 10 credits
  static const _goingOutPayload = 'going-out';
  static const _goingOutKey = 'brewdiary.reminders.goingout';
  String? _goingOutArmed;

  bool get goingOut => Prefs.getString(_goingOutKey) != 'off';

  Future<void> setGoingOut(bool value) async {
    await Prefs.setString(_goingOutKey, value ? 'on' : 'off');
    notifyListeners();
    if (!value) {
      _goingOutArmed = null;
      try {
        await _init();
        await _cancelGoingOut();
      } catch (e) {
        logDebug(e);
      }
    }
  }

  /// What to remind you of, and when: 90 minutes before a confirmed table, and two days
  /// before credit runs out (or six hours before, if it's sooner than that).
  static List<({int id, DateTime at, String title, String body})> goingOutPlan({required List<MyBooking> bookings, required List<MyCredit> credits, required DateTime now}) {
    final t = now.toUtc();
    final out = <({int id, DateTime at, String title, String body})>[];
    final tables = bookings.where((b) => b.status == 'booked' && b.startsAt.subtract(const Duration(minutes: 90)).isAfter(t)).toList()
      ..sort((a, b) => a.startsAt.compareTo(b.startsAt));
    for (final (i, b) in tables.take(5).indexed) {
      out.add((
        id: _tableBase + i,
        at: b.startsAt.subtract(const Duration(minutes: 90)),
        title: 'Your table at ${b.venue}',
        body: '${b.when(b.startsAt.subtract(const Duration(minutes: 90)))} · ${b.party} ${b.party == 1 ? 'person' : 'people'}. Running late? Tap to tell them.',
      ));
    }
    final live = credits.where((c) => c.live && c.remaining > 0 && c.expiresAt.isAfter(t)).toList()..sort((a, b) => a.expiresAt.compareTo(b.expiresAt));
    for (final (i, c) in live.take(10).indexed) {
      var at = c.expiresAt.subtract(const Duration(days: 2));
      if (!at.isAfter(t)) at = c.expiresAt.subtract(const Duration(hours: 6));
      if (!at.isAfter(t)) continue;
      out.add((
        id: _creditBase + i,
        at: at,
        title: '${formatMoney(c.remaining, c.currency, true)} credit at ${c.venue} ${creditExpiryWords(c.expiresAt, at.toLocal())}',
        body: 'Show your guest card when you pay — it comes off the bill.',
      ));
    }
    return out;
  }

  /// Arm the plan (re-armed only when it changes).
  Future<void> armGoingOut(List<MyBooking> bookings, List<MyCredit> credits) async {
    if (!goingOut) return;
    final plan = goingOutPlan(bookings: bookings, credits: credits, now: DateTime.now());
    final sig = plan.map((p) => '${p.id}@${p.at.toIso8601String()}:${p.title}').join('|');
    if (sig == _goingOutArmed) return;
    try {
      await _init();
      await _cancelGoingOut();
      for (final p in plan) {
        await _plugin.zonedSchedule(
          id: p.id,
          title: p.title,
          body: p.body,
          scheduledDate: tz.TZDateTime.from(p.at, tz.local),
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
          payload: _goingOutPayload,
          notificationDetails: const NotificationDetails(
            android: AndroidNotificationDetails('going_out', 'Going out', channelDescription: 'Your table tonight, and credit about to run out.', importance: Importance.high, priority: Priority.high),
            iOS: DarwinNotificationDetails(),
          ),
        );
      }
      _goingOutArmed = sig;
    } catch (e) {
      logDebug(e);
    }
  }

  Future<void> _cancelGoingOut() async {
    for (var i = 0; i < 5; i++) {
      await _plugin.cancel(id: _tableBase + i);
    }
    for (var i = 0; i < 10; i++) {
      await _plugin.cancel(id: _creditBase + i);
    }
  }

  static const _paceBase = 7300;
  static const _paceMax = 8;
  static const _paceKey = 'brewdiary.pace.until';
  static const _pacePayload = 'pace';
  static const paceMessages = [
    'Water break? A glass between rounds keeps the night a good one.',
    'Pace check — no rush. Water first, then decide.',
    'How are you feeling? A glass of water now is a good call.',
    'Halfway-ish. Water, a snack, and you\'re set.',
    'Last nudge from me: water before the next one, and a plan for getting home.',
  ];

  /// When tonight's nudges run out, or null if pacing is off.
  DateTime? get pacingUntil {
    final raw = Prefs.getString(_paceKey);
    final t = raw == null ? null : DateTime.tryParse(raw);
    return t != null && t.isAfter(DateTime.now()) ? t : null;
  }

  bool get pacing => pacingUntil != null;

  /// The nudge times: every [every], [count] times, starting one interval from now.
  static List<DateTime> paceTimes(DateTime now, {Duration every = const Duration(minutes: 45), int count = 5}) =>
      [for (var i = 1; i <= count.clamp(1, _paceMax); i++) now.add(every * i)];

  /// Turn tonight's nudges on (asks permission first). False if refused.
  Future<bool> startPacing({Duration every = const Duration(minutes: 45), int count = 5}) async {
    try {
      await _init();
      if (!await _requestPermission()) return false;
      await _cancelPacing();
      final times = paceTimes(DateTime.now(), every: every, count: count);
      for (var i = 0; i < times.length; i++) {
        await _plugin.zonedSchedule(
          id: _paceBase + i,
          scheduledDate: tz.TZDateTime.from(times[i], tz.local),
          title: 'brewdiary',
          body: paceMessages[i % paceMessages.length],
          payload: _pacePayload,
          notificationDetails: const NotificationDetails(
            android: AndroidNotificationDetails('pace', 'Pace the night', channelDescription: 'Water-break nudges you switch on for one night.', importance: Importance.defaultImportance),
            iOS: DarwinNotificationDetails(),
          ),
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        );
      }
      await Prefs.setString(_paceKey, times.last.toIso8601String());
      notifyListeners();
      return true;
    } catch (e) {
      logDebug(e);
      return false;
    }
  }

  Future<void> stopPacing() async {
    await Prefs.remove(_paceKey);
    notifyListeners();
    try {
      await _init();
      await _cancelPacing();
    } catch (_) {}
  }

  Future<void> _cancelPacing() async {
    for (var i = 0; i < _paceMax; i++) {
      await _plugin.cancel(id: _paceBase + i);
    }
  }

  // ── the morning check-in: one gentle note the morning after a night out ────
  static const _morningId = 7400;
  static const _morningKey = 'brewdiary.morning.at';
  static const _morningPayload = 'morning';

  /// When tomorrow's check-in is set for, or null.
  DateTime? get morningAt {
    final t = DateTime.tryParse(Prefs.getString(_morningKey) ?? '');
    return t != null && t.isAfter(DateTime.now()) ? t : null;
  }

  /// 9:30 the next morning (after midnight: this morning, if it's still ahead).
  static DateTime nextMorning(DateTime now) {
    final today = DateTime(now.year, now.month, now.day, 9, 30);
    return now.hour < 5 && today.isAfter(now) ? today : today.add(const Duration(days: 1));
  }

  Future<bool> setMorningCheck(bool on) async {
    try {
      await _init();
      await _plugin.cancel(id: _morningId);
      if (!on) {
        await Prefs.remove(_morningKey);
        notifyListeners();
        return true;
      }
      if (!await _requestPermission()) return false;
      final at = nextMorning(DateTime.now());
      await _plugin.zonedSchedule(
        id: _morningId,
        scheduledDate: tz.TZDateTime.from(at, tz.local),
        title: 'Morning.',
        body: 'Water first. A few kind things for the day after — tap to see them.',
        payload: _morningPayload,
        notificationDetails: const NotificationDetails(
          android: AndroidNotificationDetails('morning', 'Morning check-in', channelDescription: 'One note the morning after a night out, if you ask for it.', importance: Importance.defaultImportance),
          iOS: DarwinNotificationDetails(),
        ),
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      );
      await Prefs.setString(_morningKey, at.toIso8601String());
      notifyListeners();
      return true;
    } catch (e) {
      logDebug(e);
      return false;
    }
  }
}
