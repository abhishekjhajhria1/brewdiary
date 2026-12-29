// Auth + profile — a port of src/lib/profile.ts. An emailed code (or a password) via
// Supabase. There is no offline account: without the server nobody is signed in.
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config.dart';
import 'package:brewdiary_core/date.dart';
import 'package:brewdiary_core/handles.dart';
import 'base.dart';

class Profile {
  final String id;
  final String name;
  final String handle;
  final String createdAt;

  /// Passed the live-camera check — an anti-bot trust signal, NOT identity.
  final bool presenceChecked;

  const Profile({required this.id, required this.name, required this.handle, required this.createdAt, this.presenceChecked = false});

  Profile copyWith({String? handle, bool? presenceChecked}) => Profile(
        id: id,
        name: name,
        handle: handle ?? this.handle,
        createdAt: createdAt,
        presenceChecked: presenceChecked ?? this.presenceChecked,
      );

  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'handle': handle, 'createdAt': createdAt, 'presenceChecked': presenceChecked};
  factory Profile.fromJson(Map<String, dynamic> j) => Profile(
        id: j['id'] as String,
        name: j['name'] as String? ?? 'you',
        handle: j['handle'] as String? ?? '',
        createdAt: j['createdAt'] as String? ?? appNow().toIso8601String(),
        presenceChecked: j['presenceChecked'] == true,
      );

  static Profile fromRow(Map<String, dynamic> r) => Profile(
        id: r['id'] as String,
        name: (r['display_name'] as String?) ?? 'you',
        handle: (r['handle'] as String?) ?? '',
        createdAt: r['created_at'] as String,
        presenceChecked: r['presence_checked'] == true,
      );
}

enum AuthStatus { loading, authed, anon }

class AuthResult {
  final bool ok;
  final String? error;
  final bool needsConfirm;
  const AuthResult.success({this.needsConfirm = false})
      : ok = true,
        error = null;
  const AuthResult.failure(this.error)
      : ok = false,
        needsConfirm = false;
}

const _profileCols = 'id, display_name, handle, created_at, presence_checked';
const _notConnected = AuthResult.failure('This build isn\'t connected to the brewdiary server.');

class AuthStore extends ChangeNotifier {
  AuthStore._();
  static final instance = AuthStore._();

  AuthStatus status = AuthStatus.loading;
  Profile? profile;
  StreamSubscription<AuthState>? _sub;
  bool _initialized = false;
  ({String id, Future<Profile> future})? _profileFor;

  bool get isAuthed => status == AuthStatus.authed && profile != null;
  String? get meId => profile?.id;

  void _set(AuthStatus s, Profile? p) {
    status = s;
    profile = p;
    // The profile is kept on the phone, so the next launch opens straight into the
    // app — no blank screen while the server is asked, and no "signed out" when
    // there's no signal.
    if (s == AuthStatus.authed && p != null) Prefs.setJson(_cacheKey, p.toJson());
    notifyListeners();
  }

  static const _cacheKey = 'brewdiary.profile.v1';

  /// The profile last seen for [userId] on this phone, if any.
  Profile? _cached(String userId) {
    final raw = Prefs.getJson<Map<String, dynamic>>(_cacheKey);
    if (raw == null || raw['id'] != userId) return null;
    try {
      return Profile.fromJson(raw);
    } catch (_) {
      return null;
    }
  }

  /// Signed out on purpose: what was kept for that account leaves the phone with it.
  void _forget() {
    Prefs.remove(_cacheKey);
    onSignedOut?.call();
  }

  /// Set by the diary store: clears its copy of the diary when someone signs out.
  void Function()? onSignedOut;

  void init() {
    if (_initialized) return;
    _initialized = true;
    final c = db;
    if (c == null) {
      _set(AuthStatus.anon, null);
      return;
    }
    _applySession(c.auth.currentSession);
    _sub = c.auth.onAuthStateChange.listen((e) => _applySession(e.session));
  }

  Future<void> _applySession(Session? session) async {
    final user = session?.user;
    if (user == null) {
      final was = profile != null;
      _set(AuthStatus.anon, null);
      if (was || Prefs.getJson<Object>(_cacheKey) != null) _forget();
      return;
    }
    if (profile?.id == user.id && status == AuthStatus.authed) return;
    // Open from the phone's copy at once; the server is asked behind it.
    final kept = _cached(user.id);
    if (kept != null) _set(AuthStatus.authed, kept);
    try {
      // Sign-up answers with a session AND the auth listener fires for it: share one
      // lookup rather than racing two inserts for the same profile row.
      final pending = _profileFor?.id == user.id ? _profileFor!.future : null;
      final future = pending ?? _ensureProfile(user);
      if (pending == null) _profileFor = (id: user.id, future: future);
      final p = await future;
      if (identical(_profileFor?.future, future)) _profileFor = null;
      // The profile read takes a moment; if they signed out (or switched account)
      // meanwhile, this answer is stale — never sign the old account back in.
      if (db?.auth.currentUser?.id != user.id) return;
      _set(AuthStatus.authed, p);
    } catch (e) {
      logDebug(e);
      if (_profileFor?.id == user.id) _profileFor = null; // let the next try start fresh
      // A read that failed is not a sign-out: with the phone's copy we stay in, and
      // look again when the app comes back to the front.
      if (kept != null) return;
      if (db?.auth.currentUser?.id == user.id) _set(AuthStatus.anon, null);
    }
  }

  /// Ask the server again (the app came back to the front, or the signal returned):
  /// a profile opened from the phone's copy gets its fresh version.
  Future<void> refresh() async {
    final c = db;
    final user = c?.auth.currentUser;
    if (c == null || user == null) return;
    try {
      final row = await c.from('profiles').select(_profileCols).eq('id', user.id).maybeSingle();
      if (row != null && db?.auth.currentUser?.id == user.id) _set(AuthStatus.authed, Profile.fromRow(row));
    } catch (e) {
      logDebug(e);
    }
  }

  /// Read the profile row, creating it on first sight. `handle` is UNIQUE, so
  /// allocation is a short retry loop: our row already existing means a race (adopt
  /// it); otherwise the handle clashed, so try another word.
  Future<Profile> _ensureProfile(User user) async {
    final c = db!;
    final existing = await c.from('profiles').select(_profileCols).eq('id', user.id).maybeSingle();
    if (existing != null) return Profile.fromRow(existing);

    final name = ((user.userMetadata?['name'] as String?) ?? user.email?.split('@').first ?? 'you').trim();
    for (var attempt = 0; attempt < handleTries; attempt++) {
      try {
        final inserted = await c
            .from('profiles')
            .insert({'id': user.id, 'handle': coolHandle(name, attempt: attempt), 'display_name': name})
            .select(_profileCols)
            .single();
        return Profile.fromRow(inserted);
      } catch (_) {
        final mine = await c.from('profiles').select(_profileCols).eq('id', user.id).maybeSingle();
        if (mine != null) return Profile.fromRow(mine);
      }
    }
    throw Exception('could not allocate a unique handle');
  }

  Future<AuthResult> signUp(String email, String password, String name) async {
    final c = db;
    if (c == null) return _notConnected;
    try {
      final res = await c.auth.signUp(email: email.trim(), password: password, data: {'name': name.trim()});
      if (res.session?.user != null) {
        await _applySession(res.session);
        return const AuthResult.success();
      }
      return const AuthResult.success(needsConfirm: true);
    } on AuthException catch (e) {
      return AuthResult.failure(e.message);
    } catch (e) {
      return AuthResult.failure('$e');
    }
  }

  Future<AuthResult> signIn(String email, String password) async {
    final c = db;
    if (c == null) return _notConnected;
    try {
      await c.auth.signInWithPassword(email: email.trim(), password: password);
      return const AuthResult.success();
    } on AuthException catch (e) {
      return AuthResult.failure(e.message);
    } catch (e) {
      return AuthResult.failure('$e');
    }
  }

  Future<void> signOut() async {
    final c = db;
    if (c == null) {
      _set(AuthStatus.anon, null);
      return;
    }
    await c.auth.signOut();
  }

  /// Email a one-time code (no password). `create` lets a new email start a diary;
  /// signing in never creates one. Needs the Supabase "Magic Link" email template to
  /// include {{ .Token }} — see docs/12-mobile-server-and-venues.md.
  Future<AuthResult> sendEmailCode(String email, {bool create = false, String? name}) async {
    final c = db;
    if (c == null) return _notConnected;
    try {
      await c.auth.signInWithOtp(email: email.trim(), shouldCreateUser: create, data: create && (name?.trim().isNotEmpty ?? false) ? {'name': name!.trim()} : null);
      return const AuthResult.success();
    } on AuthException catch (e) {
      return AuthResult.failure(e.message);
    } catch (e) {
      return AuthResult.failure('$e');
    }
  }

  /// Check the code from the email. On success the session arrives through the
  /// auth listener, exactly like a password sign-in.
  Future<AuthResult> verifyEmailCode(String email, String code) async {
    final c = db;
    if (c == null) return _notConnected;
    try {
      final res = await c.auth.verifyOTP(type: OtpType.email, email: email.trim(), token: code.trim());
      if (res.session != null) await _applySession(res.session);
      return const AuthResult.success();
    } on AuthException catch (e) {
      return AuthResult.failure(e.message.toLowerCase().contains('expired') ? 'That code has expired — send a new one.' : "That code didn't work — check it and try again.");
    } catch (e) {
      return AuthResult.failure('$e');
    }
  }

  /// Email a reset link. It opens the website's /reset page, which finishes the job.
  Future<AuthResult> sendPasswordReset(String email) async {
    final c = db;
    if (c == null) return _notConnected;
    try {
      await c.auth.resetPasswordForEmail(email.trim(), redirectTo: '${Config.siteUrl}/reset');
      return const AuthResult.success();
    } on AuthException catch (e) {
      return AuthResult.failure(e.message);
    }
  }

  /// Claim a new (generated) handle. The only failure that matters is the race where
  /// two people grab the same word — reported as "taken" so the UI can re-roll.
  Future<AuthResult> updateHandle(String handle) async {
    final p = profile;
    if (p == null) return const AuthResult.failure('Not signed in.');
    final c = db;
    if (c == null) return _notConnected;
    try {
      await c.from('profiles').update({'handle': handle}).eq('id', p.id);
      _set(AuthStatus.authed, p.copyWith(handle: handle));
      return const AuthResult.success();
    } on PostgrestException catch (e) {
      if (RegExp('duplicate|unique', caseSensitive: false).hasMatch(e.message)) return const AuthResult.failure('taken');
      return AuthResult.failure(e.message);
    }
  }

  /// Persist that the person passed the live-camera check (soft anti-bot signal).
  Future<bool> markPresenceChecked() async {
    final p = profile;
    if (p == null) return false;
    final c = db;
    if (c == null) return false;
    try {
      await c.from('profiles').update({'presence_checked': true, 'presence_checked_at': DateTime.now().toUtc().toIso8601String()}).eq('id', p.id);
      _set(AuthStatus.authed, p.copyWith(presenceChecked: true));
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Tests only: be signed in as [p] without a server (the widget tests have none).
  @visibleForTesting
  void debugSignIn(Profile p) => _set(AuthStatus.authed, p);

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }
}

AuthStore get auth => AuthStore.instance;
