// Entry store — a port of src/lib/store.ts. Two modes, one API:
//   • logged OUT → local mode: entries live on the device (the onboarding diary).
//   • logged IN  → remote mode: entries live in Supabase, scoped to the user.
// On sign-in, local entries are migrated up. Writes are OPTIMISTIC: the cache updates
// immediately (snappy darken). Signed in, each write goes through the OUTBOX
// (outbox.dart): kept on the phone and sent in order when there's a signal, so a
// drink logged in a basement bar is never lost. The signed-in diary is also kept on
// the phone, so the app opens on it at once and the server only fills in what
// changed. Everything visual stays DERIVED from these rows.
import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:brewdiary_core/date.dart';
import 'package:brewdiary_core/types.dart';
import 'auth.dart';
import 'base.dart';
import 'outbox.dart';

const _localKey = 'brewdiary.entries.v1';
const _archiveKey = 'brewdiary.entries.archive.v1'; // put-away entries, signed out
const _entryCols = 'id, date, drink, type, mood, note, venue, who_with, visibility, created_at, entry_photos(id, url, sort_order)';

class EntryStore extends ChangeNotifier with WidgetsBindingObserver {
  EntryStore._();
  static final instance = EntryStore._();

  List<Entry> _cache = const [];
  bool _remote = false;
  String? _user;
  bool _wired = false;

  List<Entry> get entries => _cache;

  /// Every add / edit / removal made on this phone, numbered. A reload answers with
  /// the server as it was when the read began, so anything this phone wrote after
  /// that moment wins over the answer (otherwise a drink logged while the diary was
  /// still loading would vanish, and edits to it would silently do nothing).
  int _writeSeq = 0;
  final Map<String, int> _touched = {};
  void _touch(String id) => _touched[id] = ++_writeSeq;

  void _setCache(List<Entry> next) {
    _cache = List.unmodifiable(next);
    _memo.clear();
    _keepSoon();
    notifyListeners();
  }

  // ── derived, worked out once per change ───────────────────────────────────
  final Map<String, Object?> _memo = {};
  String? _memoDay;

  /// A value derived from the diary (streaks, words, the year), worked out once per
  /// change and shared by every screen that asks — not again on every rebuild of
  /// every tab. Still derived, never stored: it's forgotten the moment the diary
  /// changes, and at midnight (streaks count from today).
  T derived<T>(String key, T Function(List<Entry> entries) compute) {
    final day = todayKey();
    if (day != _memoDay) {
      _memo.clear();
      _memoDay = day;
    }
    return _memo.putIfAbsent(key, () => compute(_cache)) as T;
  }

  // ── the signed-in diary, kept on the phone ────────────────────────────────
  static const _keptPrefix = 'brewdiary.diary.';
  String _keptKey(String uid) => '$_keptPrefix$uid.v1';
  String _outboxKey(String uid) => 'brewdiary.outbox.$uid.v1';
  Timer? _keepTimer;

  void _keepSoon() {
    final uid = _user;
    if (!_remote || uid == null) return;
    _keepTimer?.cancel();
    _keepTimer = Timer(const Duration(milliseconds: 400), () => _keepNow(uid));
  }

  void _keepNow(String uid) {
    _keepTimer?.cancel();
    if (_user != uid || !_remote) return;
    Prefs.setJson(_keptKey(uid), [for (final e in _cache) e.toJson()]);
  }

  List<Entry> _readKept(String uid) => (Prefs.getJson<List<dynamic>>(_keptKey(uid)) ?? const []).map(Entry.tryParse).whereType<Entry>().toList();

  /// Signed out on purpose: this phone forgets that diary (the next person to pick
  /// it up sees none of it). Writes still waiting stay queued for that account and
  /// go the next time it signs in.
  void _forgetKept() {
    _keepTimer?.cancel();
    for (final k in Prefs.keys().where((k) => k.startsWith(_keptPrefix)).toList()) {
      Prefs.remove(k);
    }
  }

  // ── the outbox ────────────────────────────────────────────────────────────
  Outbox? _box;
  Timer? _retryTimer;

  /// How many of this phone's writes are still waiting for the server.
  final waiting = ValueNotifier<int>(0);

  /// Send what's waiting, in order. Safe to call any time; it does nothing offline
  /// beyond trying once and scheduling another go.
  Future<void> flush() async {
    final c = db, me = _user, box = _box;
    if (c == null || me == null || box == null || !_remote || box.isEmpty) return;
    await box.drain((op) => _send(c, op, me), onRejected: _rejected, stillValid: () => _user == me && _remote);
    if (!box.isEmpty && _user == me) {
      _retryTimer?.cancel();
      _retryTimer = Timer(const Duration(seconds: 20), flush);
    }
  }

  /// The server said no for good. Rule refusals and bad data are permanent; anything
  /// else (no signal, an expired session, a timeout) is worth another try.
  static bool _permanent(PostgrestException x) {
    final code = x.code ?? '';
    if (code == '23505') return false; // "already there" — handled as delivered
    if (code.length != 5) return false; // PGRST… (an expired session), HTTP-ish: retry
    return code.startsWith('22') || code.startsWith('23') || code == '42501' || code == 'P0001';
  }

  Future<(Sent, List<OutboxOp>)> _send(SupabaseClient c, OutboxOp op, String me) async {
    try {
      switch (op.kind) {
        case OpKind.add:
          final e = op.entry!;
          var fresh = true;
          try {
            await c.from('entries').insert(_entryToRow(e, me));
          } on PostgrestException catch (x) {
            if (x.code != '23505') rethrow;
            fresh = false; // an earlier try landed before the answer got back
          }
          // A spark for VARIETY (a new drink) or a DRY DAY — fired only once the row is
          // really in the database; the server checks the diary before it pays.
          if (fresh && !op.quiet) {
            c.rpc('award_diary', params: {
              'kind': e.type == DrinkType.none ? 'dry-day' : 'new-drink',
              'key': e.type == DrinkType.none ? e.date : e.drink,
            }).catchError((_) => null);
          }
          return await _photosAfter(c, e, me, follow: true);
        case OpKind.update:
          final u = op.entry!;
          await c.from('entries').update({
            'date': u.date,
            'drink': u.drink,
            'type': u.type?.name,
            'mood': u.mood,
            'note': u.note,
            'venue': u.venue,
            'who_with': u.whoWith,
            'visibility': u.visibility.name,
          }).eq('id', u.id);
          if (op.photosChanged) {
            if (!await _reconcilePhotos(u.id, u.photos ?? const [], me)) return (Sent.offline, const <OutboxOp>[]);
            unawaited(reload());
          }
          return (Sent.ok, const <OutboxOp>[]);
        case OpKind.archive:
          await c.rpc('archive_entry', params: {'eid': op.id});
          return (Sent.ok, const <OutboxOp>[]);
        case OpKind.photos:
          return await _photosAfter(c, op.entry!, me, follow: false);
      }
    } on PostgrestException catch (x) {
      logDebug(x);
      return (_permanent(x) ? Sent.rejected : Sent.offline, const <OutboxOp>[]);
    } catch (x) {
      logDebug(x);
      return (Sent.offline, const <OutboxOp>[]);
    }
  }

  /// Upload an entry's on-phone photos. What didn't make it is queued again (right
  /// after the add, so its order holds) rather than dropped.
  Future<(Sent, List<OutboxOp>)> _photosAfter(SupabaseClient c, Entry e, String me, {required bool follow}) async {
    if (!(e.photos?.any((p) => p.isLocal) ?? false)) return (Sent.ok, const <OutboxOp>[]);
    final (synced, done) = await _syncPhotos(e.id, e.photos, me);
    if (synced != null) _setCache(_cache.map((x) => x.id == e.id ? x.copyWith(photos: () => synced) : x).toList());
    if (done) return (Sent.ok, const <OutboxOp>[]);
    final rest = OutboxOp(OpKind.photos, e.id, entry: e.copyWith(photos: () => synced));
    return follow ? (Sent.ok, [rest]) : (Sent.offline, const <OutboxOp>[]);
  }

  void _rejected(OutboxOp op) {
    if (op.kind == OpKind.add) {
      // The server refused it outright: show what's true rather than pretend.
      _setCache(_cache.where((x) => x.id != op.id).toList());
    } else {
      unawaited(reload());
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _remote) {
      unawaited(auth.refresh());
      unawaited(reload());
    } else if (state == AppLifecycleState.paused || state == AppLifecycleState.detached) {
      final uid = _user;
      if (uid != null) _keepNow(uid); // never lose the last few hundred ms to a swipe-away
    }
  }

  // ── local persistence ─────────────────────────────────────────────────────
  List<Entry> _readLocal() {
    final raw = Prefs.getJson<List<dynamic>>(_localKey);
    if (raw == null) return const [];
    return raw.map(Entry.tryParse).whereType<Entry>().toList();
  }

  Future<void> _writeLocal(List<Entry> list) => Prefs.setJson(_localKey, list.map((e) => e.toJson()).toList());

  // ── DB mapping ────────────────────────────────────────────────────────────
  String _publicUrl(String path) => db!.storage.from('photos').getPublicUrl(path);

  Entry _rowToEntry(Map<String, dynamic> r) {
    final photoRows = rows(r['entry_photos'])..sort((a, b) => asInt(a['sort_order']).compareTo(asInt(b['sort_order'])));
    final photos = photoRows.map((p) => Photo(id: p['id'] as String, url: _publicUrl(p['url'] as String))).toList();
    return Entry(
      id: r['id'] as String,
      date: r['date'] as String,
      createdAt: r['created_at'] as String,
      drink: r['drink'] as String,
      type: DrinkType.parse(r['type'] as String?),
      mood: r['mood'] as String?,
      note: r['note'] as String?,
      venue: r['venue'] as String?,
      whoWith: (r['who_with'] as List?)?.cast<String>(),
      visibility: r['visibility'] == 'friends' ? EntryVisibility.friends : EntryVisibility.private,
      photos: photos.isEmpty ? null : photos,
    );
  }

  Map<String, dynamic> _entryToRow(Entry e, String userId) => {
        'id': e.id,
        'user_id': userId,
        'date': e.date,
        'drink': e.drink,
        'type': e.type?.name,
        'mood': e.mood,
        'note': e.note,
        'venue': e.venue,
        'who_with': e.whoWith,
        'visibility': e.visibility.name,
      };

  // ── photo storage ─────────────────────────────────────────────────────────
  /// Upload any on-device photos to the bucket + insert entry_photos rows. Returns
  /// the photos (uploaded ones now by URL, the rest still on the phone) and whether
  /// every one made it.
  Future<(List<Photo>?, bool)> _syncPhotos(String entryId, List<Photo>? photos, String userId) async {
    final c = db;
    if (c == null || photos == null || photos.isEmpty) return (photos, true);
    final out = <Photo>[];
    var done = true;
    var order = 0;
    for (final p in photos) {
      if (p.isLocal) {
        try {
          final file = File(p.url);
          if (!file.existsSync()) {
            order++;
            continue; // the file is gone from the phone: nothing left to send
          }
          final bytes = await file.readAsBytes();
          final path = '$userId/$entryId/${p.id}';
          await c.storage.from('photos').uploadBinary(path, bytes, fileOptions: const FileOptions(upsert: true, contentType: 'image/jpeg'));
          try {
            await c.from('entry_photos').insert({'id': p.id, 'entry_id': entryId, 'user_id': userId, 'url': path, 'sort_order': order});
          } on PostgrestException catch (x) {
            if (x.code != '23505') rethrow; // already recorded by an earlier try
          }
          out.add(Photo(id: p.id, url: _publicUrl(path)));
        } catch (e) {
          logDebug(e);
          out.add(p); // kept on the phone; the outbox tries again
          done = false;
        }
      } else {
        out.add(p);
      }
      order++;
    }
    return (out, done);
  }

  Future<bool> _reconcilePhotos(String entryId, List<Photo> photos, String userId) async {
    final c = db;
    if (c == null) return true;
    final keep = photos.map((p) => p.id).toSet();
    final existing = rows(await c.from('entry_photos').select('id, url').eq('entry_id', entryId));
    for (final row in existing) {
      if (!keep.contains(row['id'])) {
        await c.storage.from('photos').remove([row['url'] as String]);
        await c.from('entry_photos').delete().eq('id', row['id'] as String);
      }
    }
    final (_, done) = await _syncPhotos(entryId, photos.where((p) => p.isLocal).toList(), userId);
    return done;
  }

  // ── remote ops ────────────────────────────────────────────────────────────
  Future<void> reload() async {
    final c = db;
    final me = _user;
    if (c == null || !_remote || me == null) return;
    try {
      // Only MY rows. The read policy also lets me see friends' shared entries (for
      // the feed) and anything shared into my circles and parties — none of that is
      // my diary, and it must never count toward my calendar, streak or passport.
      final since = _writeSeq;
      final data = await c.from('entries').select(_entryCols).eq('user_id', me).order('date', ascending: true);
      if (_user != me || !_remote) return; // they switched account meanwhile
      final fresh = rows(data).map(_rowToEntry).toList();
      // What this phone wrote since the read began, and what's still in the outbox,
      // wins over the server's older answer.
      final mine = {for (final e in _touched.entries) if (e.value > since) e.key, ...?_box?.ids};
      _setCache([
        for (final e in fresh)
          if (!mine.contains(e.id)) e,
        for (final e in _cache)
          if (mine.contains(e.id)) e,
      ]);
      unawaited(flush()); // the server answered: anything waiting can go now
    } catch (e) {
      logDebug(e);
    }
  }

  /// The signed-out diary comes up into the account through the outbox, so it's
  /// never cleared before it's safely queued — and it still arrives if sign-in
  /// happened with a weak signal.
  void _queueLocalUp(List<Entry> local) {
    final box = _box;
    if (box == null || local.isEmpty) return;
    for (final e in local) {
      box.add(OutboxOp(OpKind.add, e.id, entry: e, quiet: true));
    }
    _writeLocal(const []);
  }

  Future<void> _applyAuth() async {
    final a = auth;
    if (a.status == AuthStatus.loading) return;
    if (a.isAuthed && db != null) {
      if (_remote && _user == a.meId) return;
      final uid = a.meId!;
      _user = uid;
      _remote = true;
      _retryTimer?.cancel();
      _box = Outbox(_outboxKey(uid), onChange: (n) => waiting.value = n)..load();
      // The diary at once, from this phone: last seen + anything still waiting to go.
      _setCache(_box!.applyTo(_readKept(uid)));
      final local = _readLocal();
      if (local.isNotEmpty) {
        _queueLocalUp(local);
        _setCache(_box!.applyTo(_cache));
      }
      await reload();
      await flush();
    } else {
      _remote = false;
      _user = null;
      _box = null;
      _retryTimer?.cancel();
      waiting.value = 0;
      _touched.clear();
      _setCache(_readLocal());
    }
  }

  void wire() {
    if (_wired) return;
    _wired = true;
    _setCache(_readLocal());
    auth.onSignedOut = _forgetKept;
    WidgetsBinding.instance.addObserver(this);
    _applyAuth();
    auth.addListener(_applyAuth);
  }

  // ── public API (mirrors the web store) ────────────────────────────────────
  Entry addEntry({
    required String date,
    required String drink,
    String? mood,
    String? note,
    DrinkType? type,
    String? venue,
    List<String>? whoWith,
    List<Photo>? photos,
  }) {
    final m = mood?.trim();
    final entry = Entry(
      id: newId(),
      createdAt: appNow().toUtc().toIso8601String(),
      date: date,
      drink: drink.trim(),
      mood: (m == null || m.isEmpty) ? null : m,
      note: note,
      type: type,
      venue: venue,
      whoWith: whoWith,
      photos: photos,
    );
    _touch(entry.id);
    _setCache([..._cache, entry]);

    final box = _box;
    if (_remote && box != null) {
      box.add(OutboxOp(OpKind.add, entry.id, entry: entry));
      unawaited(flush());
    } else {
      _writeLocal(_cache);
    }
    return entry;
  }

  /// Patch an entry. Only the fields you pass change (nullable setters use closures
  /// so "clear this field" and "leave it alone" are distinguishable).
  void updateEntry(Entry updated, {bool photosChanged = false}) {
    _touch(updated.id);
    _setCache(_cache.map((e) => e.id == updated.id ? updated : e).toList());
    final box = _box;
    if (_remote && box != null) {
      box.add(OutboxOp(OpKind.update, updated.id, entry: updated, photosChanged: photosChanged));
      unawaited(flush());
    } else {
      _writeLocal(_cache);
    }
  }

  void setVisibility(String id, EntryVisibility v) {
    final e = _cache.where((x) => x.id == id).firstOrNull;
    if (e != null) updateEntry(e.copyWith(visibility: v));
  }

  /// Take an entry out of the diary. It's put away, never destroyed (055): in the
  /// cloud by archive_entry(); signed out, into this phone's own archive.
  void deleteEntry(String id) {
    final gone = _cache.where((e) => e.id == id).toList();
    _touch(id);
    _setCache(_cache.where((e) => e.id != id).toList());
    final box = _box;
    if (_remote && box != null) {
      // Put away through the outbox too: after its add and edits, never before them.
      box.add(OutboxOp(OpKind.archive, id));
      unawaited(flush());
    } else {
      _archiveLocal(gone);
      _writeLocal(_cache);
    }
  }

  /// Start a fresh diary. Everything logged is kept; the diary just starts empty.
  /// In the cloud the database insists on a fresh emailed code first — confirm one
  /// with auth.verifyEmailCode() right before calling this. Returns an error to
  /// show, or null.
  Future<String?> clearDiary() async {
    final c = db;
    if (_remote && _user != null && c != null) {
      try {
        await c.rpc('archive_my_diary');
      } on PostgrestException catch (e) {
        return e.message.contains('code') ? 'Confirm with the code we email you first.' : "Couldn't start a fresh diary — try again.";
      } catch (_) {
        return "Couldn't reach brewdiary — check your connection and try again.";
      }
      _setCache(const []);
      return null;
    }
    _archiveLocal(_cache);
    _setCache(const []);
    await _writeLocal(const []);
    return null;
  }

  /// How much of the past is kept: the cloud's archive, or this phone's.
  Future<int> archivedCount() async {
    final c = db;
    if (_remote && _user != null && c != null) {
      try {
        final r = rows(await c.rpc('my_archive'));
        return r.isEmpty ? 0 : (r.first['entries'] as num?)?.toInt() ?? 0;
      } catch (_) {
        return 0;
      }
    }
    return (Prefs.getJson<List<dynamic>>(_archiveKey) ?? const []).length;
  }

  void _archiveLocal(List<Entry> entries) {
    if (entries.isEmpty) return;
    final kept = Prefs.getJson<List<dynamic>>(_archiveKey) ?? const [];
    Prefs.setJson(_archiveKey, [...kept, ...entries.map((e) => e.toJson())]);
  }

  /// An empty diary (put away, as always).
  void resetAll() => clearDiary();

  /// Tests only: the device diary becomes [entries] (the widget tests have no server).
  @visibleForTesting
  void debugUseLocal(List<Entry> entries) {
    if (_remote) return;
    _setCache(entries);
    _writeLocal(_cache);
  }

  /// Add a diary file's entries. Nothing is removed or overwritten: an entry
  /// that's already here is skipped, everything else comes in under a fresh id
  /// (so an old backup never collides with entries put away). Returns how many
  /// were added.
  Future<int> importEntries(List<Entry> incoming) async {
    final have = {for (final e in _cache) e.id};
    final fresh = [for (final e in incoming) if (!have.contains(e.id)) Entry(id: newId(), date: e.date, createdAt: e.createdAt, drink: e.drink, type: e.type, mood: e.mood, note: e.note, photos: e.photos, venue: e.venue, whoWith: e.whoWith, visibility: e.visibility)];
    if (fresh.isEmpty) return 0;
    final c = db;
    final userId = _user;
    if (_remote && userId != null && c != null) {
      await c.from('entries').insert(fresh.map((e) => _entryToRow(e, userId)).toList());
      await reload();
    } else {
      _setCache([..._cache, ...fresh]);
      await _writeLocal(_cache);
    }
    return fresh.length;
  }
}

EntryStore get entryStore => EntryStore.instance;
