// The real backend: the same Supabase project as the website and the guest app.
//
// The phone holds only the public anon key. What each person may read or write is
// decided by row-level security and the server functions (venue_can, record_spend,
// redeem_perk, …) — this file never decides anything the database doesn't. Inserts use
// client-generated ids and no `.select()` (the RLS / RETURNING gotcha), then read back.
import 'dart:async';
import 'dart:convert';

import 'package:brewdiary_core/handles.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config.dart';
import '../logic/area.dart' show HeatRow;
import '../logic/host_brief.dart' show HostBrief;
import '../logic/roles.dart';
import '../logic/service.dart' show nightStart;
import '../logic/venue_kinds.dart';
import 'backend.dart';
import 'models.dart';
import 'prefs.dart';

class SupabaseBackend implements Backend {
  SupabaseBackend() {
    _authSub = _c.auth.onAuthStateChange.listen((s) async {
      final u = s.session?.user;
      if (u == null) {
        _user = null;
        _auth.add(null);
        return;
      }
      try {
        _user = await _ensureProfile(u);
        _auth.add(_user);
      } catch (_) {
        // A profile read failing mustn't strand the session; the next call retries.
      }
    });
  }

  SupabaseClient get _c => Supabase.instance.client;
  // ignore: unused_field
  late final StreamSubscription<AuthState> _authSub;
  final _auth = StreamController<AppUser?>.broadcast();
  AppUser? _user;

  @override
  bool get live => true;

  String get _me {
    final id = _c.auth.currentUser?.id;
    if (id == null) throw const BackendError('Sign in first.');
    return id;
  }

  /// Run a call and turn whatever went wrong into one plain sentence.
  Future<T> _run<T>(Future<T> Function() f) async {
    try {
      return await f();
    } on BackendError {
      rethrow;
    } on PostgrestException catch (e) {
      if (e.code == '23505') throw const BackendError('That already exists.');
      if (_behind(e)) throw _needsUpdate;
      if (e.code == '42501' || e.message.contains('row-level security')) {
        // Maybe a lock-out landed since the last check: look again, so it shows at once.
        accessRev.bump();
        final m = e.message.trim();
        throw BackendError(m.isEmpty || m.contains('row-level security') ? 'Your role here can\'t do that.' : _sentence(m));
      }
      throw BackendError(_sentence(e.message));
    } on AuthException catch (e) {
      throw BackendError(_sentence(e.message));
    } catch (_) {
      throw const BackendError('Couldn\'t reach brewdiary — check your connection and try again.');
    }
  }

  /// The database hasn't had a migration this app relies on: a function or a column the
  /// app asks for isn't there yet.
  static bool _behind(PostgrestException e) => const {'PGRST202', 'PGRST204', '42883', '42703', '42P01'}.contains(e.code);
  static const _needsUpdate = BackendError(
    'This needs the latest brewdiary database update — ask whoever runs your brewdiary server to apply the newest migrations (npm run db:migrate).',
    code: 'needs_update',
  );

  static String _sentence(String m) {
    final t = m.trim();
    if (t.isEmpty) return 'Something went wrong — try again.';
    final s = t[0].toUpperCase() + t.substring(1);
    return s.endsWith('.') ? s : '$s.';
  }

  // ── auth ──────────────────────────────────────────────────────────────────
  @override
  AppUser? get currentUser {
    final u = _c.auth.currentUser;
    if (u == null) return null;
    return _user?.id == u.id ? _user : AppUser(id: u.id, email: u.email, name: (u.userMetadata?['name'] as String?) ?? 'you', handle: '');
  }

  @override
  Stream<AppUser?> get authChanges => _auth.stream;

  /// Read the profile row, creating it on first sight (the same loop as the guest app:
  /// `handle` is UNIQUE, so a clash means try another word).
  Future<AppUser> _ensureProfile(User user) async {
    const cols = 'id, display_name, handle';
    final existing = await _c.from('profiles').select(cols).eq('id', user.id).maybeSingle();
    if (existing != null) {
      return AppUser(id: user.id, email: user.email, name: (existing['display_name'] as String?) ?? 'you', handle: (existing['handle'] as String?) ?? '');
    }
    final name = ((user.userMetadata?['name'] as String?) ?? user.email?.split('@').first ?? 'you').trim();
    for (var attempt = 0; attempt < handleTries; attempt++) {
      final handle = coolHandle(name, attempt: attempt);
      try {
        await _c.from('profiles').insert({'id': user.id, 'handle': handle, 'display_name': name});
        return AppUser(id: user.id, email: user.email, name: name, handle: handle);
      } catch (_) {
        final mine = await _c.from('profiles').select(cols).eq('id', user.id).maybeSingle();
        if (mine != null) {
          return AppUser(id: user.id, email: user.email, name: (mine['display_name'] as String?) ?? name, handle: (mine['handle'] as String?) ?? '');
        }
      }
    }
    throw const BackendError('Couldn\'t set up your profile — try again.');
  }

  @override
  Future<void> signInWithPassword(String email, String password) => _run(() async {
        final r = await _c.auth.signInWithPassword(email: email.trim(), password: password);
        if (r.user != null) _user = await _ensureProfile(r.user!);
      });

  @override
  Future<void> sendEmailCode(String email, {bool create = false, String? name}) => _run(() async {
        try {
          await _c.auth.signInWithOtp(
            email: email.trim(),
            shouldCreateUser: create,
            data: create && (name?.trim().isNotEmpty ?? false) ? {'name': name!.trim()} : null,
          );
        } on AuthException catch (e) {
          // No account and not creating one: Supabase says "Signups not allowed for otp".
          if (!create && RegExp(r'signups? not allowed|user not found|otp_disabled', caseSensitive: false).hasMatch('${e.message} ${e.code ?? ''}')) {
            throw const BackendError('No brewdiary account with that email yet — add your name to create one.', code: 'no_account');
          }
          rethrow;
        }
      });

  @override
  Future<void> verifyEmailCode(String email, String code) => _run(() async {
        try {
          final r = await _c.auth.verifyOTP(type: OtpType.email, email: email.trim(), token: code.trim());
          if (r.user != null) _user = await _ensureProfile(r.user!);
        } on AuthException {
          throw const BackendError('That code didn\'t work — check it and try again.');
        }
      });

  @override
  Future<void> signOut() => _run(() async {
        await _c.auth.signOut();
        _user = null;
      });

  // ── venues ────────────────────────────────────────────────────────────────
  @override
  Stream<String> serviceSignals(String venueId, {void Function(bool open)? onState}) {
    RealtimeChannel? channel;
    late final StreamController<String> out;
    out = StreamController<String>(
      onListen: () {
        // venue_signals carries a venue, a topic and a time; RLS lets only this venue's
        // active staff hear it, and Realtime checks that on every message (060).
        channel = _c
            .channel('venue-signals:$venueId')
            .onPostgresChanges(
              event: PostgresChangeEvent.all,
              schema: 'public',
              table: 'venue_signals',
              filter: PostgresChangeFilter(type: PostgresChangeFilterType.eq, column: 'venue_id', value: venueId),
              callback: (p) {
                final topic = (p.newRecord['topic'] ?? p.oldRecord['topic']) as String?;
                if (topic != null && !out.isClosed) out.add(topic);
              },
            )
            .subscribe((status, _) => onState?.call(status == RealtimeSubscribeStatus.subscribed));
      },
      onCancel: () async {
        final c = channel;
        channel = null;
        onState?.call(false);
        if (c != null) await _c.removeChannel(c);
      },
    );
    return out.stream;
  }

  @override
  Future<List<Venue>> myVenues() => _run(() async {
        final me = _me;
        List<Map<String, dynamic>> rows;
        try {
          rows = await _c.from('venue_staff').select('role, status, venue:venues(*)').eq('user_id', me);
        } on PostgrestException catch (e) {
          if (!_behind(e)) rethrow;
          rows = await _c.from('venue_staff').select('role, venue:venues(*)').eq('user_id', me); // before 053
        }
        final out = <Venue>[];
        for (final r in rows) {
          // Waiting for a yes, or paused: not a venue you can work (see myStaffStatus).
          if (StaffStatus.parse(r['status'] as String?) != StaffStatus.active) continue;
          final v = r['venue'];
          if (v is Map<String, dynamic>) {
            // The creator is the owner whatever the staff row says (venue_role(), 045).
            final role = v['created_by'] == me ? StaffRole.owner : StaffRole.parse(r['role'] as String?);
            out.add(Venue.fromRow(v, role));
          }
        }
        out.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
        return out;
      });

  @override
  Future<Venue> createVenue({
    required String name,
    required String slug,
    String? city,
    required VenueKind kind,
    bool servesAlcohol = false,
    required String country,
    String? region,
  }) =>
      _run(() async {
        final id = newId();
        final me = _me;
        try {
          await _c.from('venues').insert({
            'id': id,
            'name': name.trim(),
            'slug': slug,
            'created_by': me,
            'city': (city?.trim().isEmpty ?? true) ? null : city!.trim(),
            'kind': kind.db,
            'serves_alcohol': sellsAlcohol(kind, servesAlcohol: servesAlcohol),
            'country': country.toUpperCase(),
            'region': (region?.trim().isEmpty ?? true) ? null : region!.trim().toUpperCase(),
          });
        } on PostgrestException catch (e) {
          if (e.code == '23505') throw const BackendError('That web address is taken — try another.');
          rethrow;
        }
        await _c.from('venue_staff').insert({'venue_id': id, 'user_id': me, 'role': 'owner'});
        venueRev.bump();
        final v = await _c.from('venues').select().eq('id', id).single();
        return Venue.fromRow(v, StaffRole.owner);
      });

  @override
  Future<void> updateVenue(String venueId, {String? name, String? city, List<int>? quietNights, String? geohash, bool? servesAlcohol, bool? areaShare, bool? tableService, int? capacity, bool? ordersDirect, bool? ordersAnon, String? about, int? priceBand, List<String>? highlights, Map<int, (String, String)>? hours, bool? bookingsOpen, bool? bookingsAuto, int? bookingMaxParty, bool? queueOpen}) => _run(() async {
        final patch = <String, dynamic>{};
        if (name != null) {
          if (name.trim().isEmpty) throw const BackendError('Name can\'t be empty.');
          patch['name'] = name.trim();
        }
        if (city != null) patch['city'] = city.trim().isEmpty ? null : city.trim();
        if (quietNights != null) patch['quiet_nights'] = (quietNights.toSet().where((d) => d >= 0 && d <= 6).toList()..sort());
        if (geohash != null) patch['geohash'] = geohash.isEmpty ? null : geohash.substring(0, geohash.length.clamp(0, 12));
        if (servesAlcohol != null) patch['serves_alcohol'] = servesAlcohol;
        if (areaShare != null) patch['area_share'] = areaShare;
        if (tableService != null) patch['table_service'] = tableService;
        if (ordersDirect != null) patch['orders_direct'] = ordersDirect;
        if (ordersAnon != null) patch['orders_anon'] = ordersAnon;
        if (capacity != null) {
          if (capacity > 20000) throw const BackendError('Capacity is 1 to 20,000 people.');
          patch['capacity'] = capacity > 0 ? capacity : null;
        }
        if (about != null) {
          if (about.trim().length > 280) throw const BackendError('A few lines: 280 characters at most.');
          patch['about'] = about.trim().isEmpty ? null : about.trim();
        }
        if (priceBand != null) patch['price_band'] = priceBand > 0 ? priceBand.clamp(1, 4) : null;
        if (highlights != null) {
          if (highlights.length > 6) throw const BackendError('Six highlights at most.');
          patch['highlights'] = highlights;
        }
        if (hours != null) patch['hours'] = Venue.hoursJson(hours);
        if (bookingsOpen != null) patch['bookings_open'] = bookingsOpen;
        if (bookingsAuto != null) patch['bookings_auto'] = bookingsAuto;
        if (bookingMaxParty != null) patch['booking_max_party'] = bookingMaxParty.clamp(1, 40);
        if (queueOpen != null) patch['queue_open'] = queueOpen;
        if (patch.isEmpty) return;
        await _c.from('venues').update(patch).eq('id', venueId);
        venueRev.bump();
      });

  @override
  Future<void> deleteVenue(String venueId) => _run(() async {
        await _c.from('venues').delete().eq('id', venueId);
        venueRev.bump();
      });

  @override
  Future<VerificationRequest?> verification(String venueId) => _run(() async {
        final r = await _c.from('venue_verifications').select('status, contact, note, created_at').eq('venue_id', venueId).maybeSingle();
        if (r == null) return null;
        return VerificationRequest(
          status: VerificationStatus.values.firstWhere((s) => s.name == r['status'], orElse: () => VerificationStatus.pending),
          contact: (r['contact'] as String?) ?? '',
          note: r['note'] as String?,
          createdAt: DateTime.tryParse('${r['created_at']}') ?? DateTime.now(),
        );
      });

  @override
  Future<void> requestVerification(String venueId, String contact, {String? note}) => _run(() async {
        if (contact.trim().length < 3) throw const BackendError('Add a phone or email we can reach you on.');
        await _c.from('venue_verifications').insert({
          'venue_id': venueId,
          'requested_by': _me,
          'contact': contact.trim(),
          'note': (note?.trim().isEmpty ?? true) ? null : note!.trim(),
        });
        venueRev.bump();
      });

  @override
  Future<void> withdrawVerification(String venueId) => _run(() async {
        await _c.from('venue_verifications').delete().eq('venue_id', venueId);
        venueRev.bump();
      });

  // ── team ──────────────────────────────────────────────────────────────────
  @override
  Future<List<StaffMember>> staff(String venueId) => _run(() async {
        try {
          final rows = await _c.rpc('team_roster', params: {'vid': venueId});
          return [for (final r in (rows as List? ?? const [])) StaffMember.fromRoster(Map<String, dynamic>.from(r as Map))];
        } on PostgrestException catch (e) {
          if (!_behind(e)) rethrow;
        }
        // Before 053: the plain roster read.
        final rows = await _c.from('venue_staff').select('role, thankable, member:profiles(id, handle, display_name)').eq('venue_id', venueId);
        final list = [
          for (final r in rows)
            if (r['member'] is Map)
              StaffMember(
                id: r['member']['id'] as String,
                handle: (r['member']['handle'] as String?) ?? '',
                name: (r['member']['display_name'] as String?) ?? (r['member']['handle'] as String?) ?? 'someone',
                role: StaffRole.parse(r['role'] as String?),
                thankable: r['thankable'] != false,
              ),
        ];
        list.sort((a, b) => a.role.rank != b.role.rank ? a.role.rank.compareTo(b.role.rank) : a.name.toLowerCase().compareTo(b.name.toLowerCase()));
        return list;
      });

  @override
  Future<List<ProfileHit>> searchPeople(String query) => _run(() async {
        final q = query.trim().replaceFirst(RegExp(r'^@+'), '').replaceAll(RegExp(r'[%,()]'), '');
        if (q.length < 2) return const <ProfileHit>[];
        final rows = await _c.rpc('search_users', params: {'q': q});
        return [
          for (final r in (rows as List? ?? const []))
            ProfileHit(id: r['id'] as String, handle: (r['handle'] as String?) ?? '', name: (r['display_name'] as String?) ?? (r['handle'] as String?) ?? 'someone'),
        ];
      });

  @override
  Future<void> setStaffRole(String venueId, String userId, StaffRole role) => _run(() async {
        await _c.rpc('set_staff_role', params: {'vid': venueId, 'uid': userId, 'new_role': role.db});
        staffRev.bump();
      });

  @override
  Future<void> removeStaff(String venueId, String userId) => _run(() async {
        await _c.from('venue_staff').delete().eq('venue_id', venueId).eq('user_id', userId);
        staffRev.bump();
      });

  @override
  Future<void> setThankable(String venueId, bool thankable) => _run(() async {
        await _c.rpc('set_thankable', params: {'vid': venueId, 'on_off': thankable});
        staffRev.bump();
      });

  @override
  Future<StaffInvite> createInvite(String venueId, StaffRole role) => _run(() async {
        final code = await _c.rpc('create_staff_invite', params: {'vid': venueId, 'invite_role': role.db});
        return StaffInvite(code: '$code', role: role, expiresAt: DateTime.now().add(const Duration(days: 7)));
      });

  @override
  Future<String> acceptInvite(String code) => _run(() async {
        final name = await _c.rpc('accept_staff_invite', params: {'invite_code': code.trim().toLowerCase()});
        venueRev.bump();
        return '$name';
      });

  // ── staff access (053) ────────────────────────────────────────────────────
  static Map<String, dynamic> _firstRow(Object? rows) {
    final list = rows is List ? rows : [rows];
    if (list.isEmpty || list.first is! Map) throw const BackendError('Something went wrong — try again.');
    return Map<String, dynamic>.from(list.first as Map);
  }

  static DateTime _when(Object? v) => DateTime.tryParse('$v')?.toLocal() ?? DateTime.now();

  static String? _blank(String? s) => (s == null || s.trim().isEmpty) ? null : s.trim();

  @override
  Future<StaffCode> enrolStaff(String venueId, {required String name, required String email, String? phone, required StaffRole role}) => _run(() async {
        final r = _firstRow(await _c.rpc('enrol_staff', params: {
          'vid': venueId,
          'full_name': name.trim(),
          'email_addr': email.trim().toLowerCase(),
          'phone_no': _blank(phone),
          'staff_role': role.db,
        }));
        staffRev.bump();
        return StaffCode(enrolmentId: r['enrolment_id'] as String?, code: '${r['code']}', expiresAt: _when(r['expires_at']));
      });

  @override
  Future<StaffCode> reissueCode(String enrolmentId) => _run(() async {
        final r = _firstRow(await _c.rpc('reissue_staff_code', params: {'eid': enrolmentId}));
        staffRev.bump();
        return StaffCode(enrolmentId: enrolmentId, code: '${r['code']}', expiresAt: _when(r['expires_at']));
      });

  @override
  Future<void> revokeEnrolment(String enrolmentId) => _run(() async {
        await _c.rpc('revoke_staff_enrolment', params: {'eid': enrolmentId});
        staffRev.bump();
      });

  @override
  Future<List<Enrolment>> openEnrolments(String venueId) => _run(() async {
        final rows = await _c.rpc('staff_enrolments_open', params: {'vid': venueId});
        return [for (final r in (rows as List? ?? const [])) Enrolment.fromRow(Map<String, dynamic>.from(r as Map))];
      });

  @override
  Future<List<MyEnrolment>> myEnrolments() => _run(() async {
        final rows = await _c.rpc('my_staff_enrolments');
        return [for (final r in (rows as List? ?? const [])) MyEnrolment.fromRow(Map<String, dynamic>.from(r as Map))];
      });

  @override
  Future<ClaimResult> claimEnrolment(String enrolmentId, String code) => _run(() async {
        final j = await _c.rpc('claim_staff_enrolment', params: {'eid': enrolmentId, 'code': code.trim()});
        final r = ClaimResult.fromJson(Map<String, dynamic>.from(j as Map));
        if (r.ok) venueRev.bump();
        return r;
      });

  @override
  Future<List<StaffAccess>> myStaffStatus() => _run(() async {
        final rows = await _c.rpc('my_staff_status');
        return [for (final r in (rows as List? ?? const [])) StaffAccess.fromRow(Map<String, dynamic>.from(r as Map))];
      });

  @override
  Future<void> approveStaff(String venueId, String userId) => _run(() async {
        await _c.rpc('approve_staff', params: {'vid': venueId, 'uid': userId});
        staffRev.bump();
      });

  @override
  Future<void> declineStaff(String venueId, String userId) => _run(() async {
        await _c.rpc('decline_staff', params: {'vid': venueId, 'uid': userId});
        staffRev.bump();
      });

  @override
  Future<void> lockStaff(String venueId, String userId, {String? reason, String? reportTo}) => _run(() async {
        await _c.rpc('lock_staff', params: {'vid': venueId, 'uid': userId, 'reason': _blank(reason), 'report_to_id': reportTo});
        staffRev.bump();
        shiftRev.bump();
      });

  @override
  Future<void> unlockStaff(String venueId, String userId) => _run(() async {
        await _c.rpc('unlock_staff', params: {'vid': venueId, 'uid': userId});
        staffRev.bump();
      });

  @override
  Future<void> setStaffDetails(String venueId, String userId, {String? name, String? phone}) => _run(() async {
        await _c.rpc('set_staff_details', params: {'vid': venueId, 'uid': userId, 'full_name': _blank(name), 'phone_no': _blank(phone)});
        staffRev.bump();
      });

  @override
  Future<List<StaffEvent>> staffHistory(String venueId, {String? userId, int limit = 100}) => _run(() async {
        final rows = await _c.rpc('staff_history', params: {'vid': venueId, 'uid': userId, 'lim': limit});
        return [for (final r in (rows as List? ?? const [])) StaffEvent.fromRow(Map<String, dynamic>.from(r as Map))];
      });

  // ── the time clock (053) ──────────────────────────────────────────────────
  @override
  Future<DateTime?> myShift(String venueId) => _run(() async {
        final t = await _c.rpc('my_shift', params: {'vid': venueId});
        return t == null ? null : DateTime.tryParse('$t')?.toLocal();
      });

  @override
  Future<DateTime> clockIn(String venueId) => _run(() async {
        final t = await _c.rpc('clock_in', params: {'vid': venueId});
        shiftRev.bump();
        staffRev.bump();
        return _when(t);
      });

  @override
  Future<void> clockOut(String venueId) => _run(() async {
        await _c.rpc('clock_out', params: {'vid': venueId});
        shiftRev.bump();
        staffRev.bump();
      });

  @override
  Future<void> endShift(String venueId, String userId) => _run(() async {
        await _c.rpc('end_staff_shift', params: {'vid': venueId, 'uid': userId});
        shiftRev.bump();
        staffRev.bump();
      });

  @override
  Future<List<ShiftRow>> shiftHours(String venueId, DateTime since) => _run(() async {
        final rows = await _c.rpc('shift_hours', params: {'vid': venueId, 'since': since.toUtc().toIso8601String()});
        return [for (final r in (rows as List? ?? const [])) ShiftRow.fromRow(Map<String, dynamic>.from(r as Map))];
      });

  // ── the rota (054) ────────────────────────────────────────────────────────
  static String _ts(DateTime t) => t.toUtc().toIso8601String();

  static String _date(DateTime d) => '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  @override
  Future<RotaWeek> rotaWeek(String venueId, DateTime from, DateTime to) => _run(() async {
        final j = await _c.rpc('rota_week', params: {'vid': venueId, 'from_ts': _ts(from), 'to_ts': _ts(to)});
        return RotaWeek.fromJson(Map<String, dynamic>.from(j as Map));
      });

  @override
  Future<String> saveRotaShift(String venueId, {String? id, String? userId, required StaffRole role, String? areaId, required DateTime starts, required DateTime ends, int breakMinutes = 0, String? note}) => _run(() async {
        final sid = await _c.rpc('rota_save_shift', params: {
          'vid': venueId,
          'sid': id ?? newId(),
          'uid': userId,
          'shift_role': role.db,
          'area': areaId,
          'starts': _ts(starts),
          'ends': _ts(ends),
          'break_min': breakMinutes,
          'shift_note': _blank(note),
        });
        rotaRev.bump();
        return '$sid';
      });

  @override
  Future<void> deleteRotaShift(String shiftId) => _run(() async {
        await _c.rpc('rota_delete_shift', params: {'sid': shiftId});
        rotaRev.bump();
      });

  @override
  Future<int> publishRota(String venueId, DateTime from, DateTime to) => _run(() async {
        final n = await _c.rpc('rota_publish', params: {'vid': venueId, 'from_ts': _ts(from), 'to_ts': _ts(to)});
        rotaRev.bump();
        staffRev.bump();
        return (n as num?)?.toInt() ?? 0;
      });

  @override
  Future<int> copyRota(String venueId, DateTime from, DateTime to, int byDays, {required String tz}) => _run(() async {
        final n = await _c.rpc('rota_copy', params: {'vid': venueId, 'from_ts': _ts(from), 'to_ts': _ts(to), 'by_days': byDays, 'tz': tz});
        rotaRev.bump();
        return (n as num?)?.toInt() ?? 0;
      });

  @override
  Future<void> offerShift(String shiftId) => _run(() async {
        await _c.rpc('rota_offer_shift', params: {'sid': shiftId});
        rotaRev.bump();
      });

  @override
  Future<void> takeShift(String shiftId) => _run(() async {
        await _c.rpc('rota_take_shift', params: {'sid': shiftId});
        rotaRev.bump();
      });

  @override
  Future<void> decideSwap(String swapId, bool approve) => _run(() async {
        await _c.rpc('rota_decide_swap', params: {'wid': swapId, 'approve': approve});
        rotaRev.bump();
        staffRev.bump();
      });

  @override
  Future<void> withdrawSwap(String swapId) => _run(() async {
        await _c.rpc('rota_withdraw_swap', params: {'wid': swapId});
        rotaRev.bump();
      });

  @override
  Future<List<TimeOff>> timeOffList(String venueId) => _run(() async {
        final rows = await _c.rpc('time_off_list', params: {'vid': venueId});
        return [for (final r in (rows as List? ?? const [])) TimeOff.fromJson(Map<String, dynamic>.from(r as Map))];
      });

  @override
  Future<void> requestTimeOff(String venueId, DateTime from, DateTime to, {String? note}) => _run(() async {
        await _c.rpc('request_time_off', params: {'vid': venueId, 'from_ts': _ts(from), 'to_ts': _ts(to), 'why': _blank(note)});
        rotaRev.bump();
      });

  @override
  Future<void> decideTimeOff(String id, bool approve) => _run(() async {
        await _c.rpc('decide_time_off', params: {'tid': id, 'approve': approve});
        rotaRev.bump();
        staffRev.bump();
      });

  @override
  Future<void> cancelTimeOff(String id) => _run(() async {
        await _c.rpc('cancel_time_off', params: {'tid': id});
        rotaRev.bump();
      });

  @override
  Future<void> setCannotWork(String venueId, List<int> days) => _run(() async {
        await _c.rpc('set_cannot_work', params: {'vid': venueId, 'days': (days.toSet().where((d) => d >= 0 && d <= 6).toList()..sort())});
        rotaRev.bump();
      });

  // ── breaks, timesheets, corrections (054) ─────────────────────────────────
  @override
  Future<ShiftState?> shiftState(String venueId) => _run(() async {
        final rows = await _c.rpc('my_shift_state', params: {'vid': venueId});
        final list = rows as List? ?? const [];
        return list.isEmpty ? null : ShiftState.fromRow(Map<String, dynamic>.from(list.first as Map));
      });

  @override
  Future<void> startBreak(String venueId) => _run(() async {
        await _c.rpc('start_break', params: {'vid': venueId});
        shiftRev.bump();
      });

  @override
  Future<void> endBreak(String venueId) => _run(() async {
        await _c.rpc('end_break', params: {'vid': venueId});
        shiftRev.bump();
      });

  @override
  Future<void> setBreakPaid(String breakId, bool paid) => _run(() async {
        await _c.rpc('set_break_paid', params: {'bid': breakId, 'pay': paid});
        shiftRev.bump();
        staffRev.bump();
      });

  @override
  Future<List<TimesheetShift>> timesheet(String venueId, String userId, DateTime from, DateTime to) => _run(() async {
        final rows = await _c.rpc('staff_timesheet', params: {'vid': venueId, 'uid': userId, 'from_ts': _ts(from), 'to_ts': _ts(to)});
        return [for (final r in (rows as List? ?? const [])) TimesheetShift.fromRow(Map<String, dynamic>.from(r as Map))];
      });

  @override
  Future<void> correctShift(String shiftId, DateTime start, DateTime end, String reason) => _run(() async {
        await _c.rpc('correct_shift', params: {'sid': shiftId, 'new_start': _ts(start), 'new_end': _ts(end), 'reason': reason.trim()});
        shiftRev.bump();
        staffRev.bump();
      });

  @override
  Future<void> addMissedShift(String venueId, String userId, DateTime start, DateTime end, {int breakMinutes = 0, required String reason}) => _run(() async {
        await _c.rpc('add_missed_shift', params: {'vid': venueId, 'uid': userId, 'starts': _ts(start), 'ends': _ts(end), 'break_min': breakMinutes, 'reason': reason.trim()});
        shiftRev.bump();
        staffRev.bump();
      });

  // ── pay and payroll (054) ─────────────────────────────────────────────────
  @override
  Future<Map<String, double?>> payRates(String venueId) => _run(() async {
        final rows = await _c.rpc('pay_rates', params: {'vid': venueId});
        return {
          for (final r in (rows as List? ?? const []))
            (r as Map)['user_id'] as String: (r['hourly_rate'] as num?)?.toDouble() ?? double.tryParse('${r['hourly_rate']}'),
        };
      });

  @override
  Future<void> setPayRate(String venueId, String userId, double? rate) => _run(() async {
        await _c.rpc('set_staff_pay', params: {'vid': venueId, 'uid': userId, 'rate': rate});
        staffRev.bump();
      });

  @override
  Future<List<PayrollDay>> payroll(String venueId, DateTime from, DateTime to, {required String tz}) => _run(() async {
        final rows = await _c.rpc('payroll_days', params: {'vid': venueId, 'from_day': _date(from), 'to_day': _date(to), 'tz': tz});
        return [for (final r in (rows as List? ?? const [])) PayrollDay.fromJson(Map<String, dynamic>.from(r as Map))];
      });

  // ── tonight ───────────────────────────────────────────────────────────────
  @override
  Future<List<Room>> rooms(String venueId) => _run(() async {
        final rows = await _c.from('parties').select('id, name, date, invite_code, board_until').eq('venue_id', venueId).order('date', ascending: false).limit(20);
        return [
          for (final r in rows)
            Room(
              id: r['id'] as String,
              name: r['name'] as String,
              date: '${r['date']}',
              inviteCode: r['invite_code'] as String,
              boardUntil: r['board_until'] == null ? null : DateTime.tryParse('${r['board_until']}'),
            ),
        ];
      });

  @override
  Future<Room> openRoom(Venue venue, {int boardHours = 6}) => _run(() async {
        if (venue.kind.isCounter) throw const BackendError('A counter doesn\'t run rooms — it punches cards at the till.');
        final id = newId();
        final now = DateTime.now();
        final day = '${now.year.toString().padLeft(4, '0')}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
        final until = now.add(Duration(hours: boardHours)).toUtc().toIso8601String();
        await _c.from('parties').insert({'id': id, 'name': '${venue.name} · tonight', 'host_id': _me, 'date': day, 'venue_id': venue.id, 'board_until': until});
        // The host joins their own room, exactly as parties.ts createParty() does.
        await _c.from('party_members').insert({'party_id': id, 'user_id': _me});
        roomsRev.bump();
        final r = await _c.from('parties').select('id, name, date, invite_code, board_until').eq('id', id).single();
        return Room(id: id, name: r['name'] as String, date: '${r['date']}', inviteCode: r['invite_code'] as String, boardUntil: DateTime.tryParse('${r['board_until']}'));
      });

  @override
  Future<List<RoomGuest>> roomGuests(String roomId) => _run(() async {
        final rows = await _c.rpc('room_guests', params: {'pid': roomId});
        return [for (final r in (rows as List? ?? const [])) RoomGuest(id: r['id'] as String, name: (r['name'] as String?) ?? 'guest')];
      });

  @override
  Future<void> giveVibe(String roomId, String guestId, String reason) => _run(() async {
        final ok = await _c.rpc('staff_award', params: {'pid': roomId, 'uid': guestId, 'reason': reason});
        if (ok == false) throw const BackendError('You\'ve already said that tonight.');
      });

  @override
  Future<void> recordSpend(String roomId, String guestId, double amount) => _run(() async {
        await _c.rpc('record_spend', params: {'pid': roomId, 'uid': guestId, 'amt': amount});
        guestsRev.bump();
      });

  @override
  Future<List<PerkStanding>> perkStatus(String venueId, String guestId) => _run(() async {
        final rows = await _c.rpc('perk_status', params: {'vid': venueId, 'uid': guestId});
        return [for (final r in (rows as List? ?? const [])) PerkStanding.fromRow(Map<String, dynamic>.from(r as Map))];
      });

  @override
  Future<void> redeemPerk(String perkId, String guestId) => _run(() async {
        await _c.rpc('redeem_perk', params: {'pk': perkId, 'uid': guestId});
        guestsRev.bump();
      });

  @override
  Future<void> recordVisit(String venueId, String guestId) => _run(() async {
        await _c.rpc('record_visit', params: {'vid': venueId, 'uid': guestId});
        guestsRev.bump();
      });

  // ── menu ──────────────────────────────────────────────────────────────────
  @override
  Future<List<MenuItem>> menu(String venueId) => _run(() async {
        final rows = await _c.from('venue_menu_items').select().eq('venue_id', venueId).order('position');
        return [for (final r in rows) MenuItem.fromRow(r)];
      });

  @override
  Future<void> saveMenuItem(String venueId, MenuItem item, {bool isNew = false}) => _run(() async {
        final row = {
          'section': item.section.trim().isEmpty ? 'Menu' : item.section.trim(),
          'name': item.name.trim(),
          'description': (item.description?.trim().isEmpty ?? true) ? null : item.description!.trim(),
          'price': item.price,
          'kind': item.kind,
          'no_alcohol': item.noAlcohol,
          'available': item.available,
          'position': item.position,
          'updated_at': DateTime.now().toUtc().toIso8601String(),
          // 051's columns, sent only when set, so a menu still saves on a database
          // that hasn't run 051 yet.
          if (item.station != (item.kind == 'food' ? 'kitchen' : 'bar')) 'station': item.station,
          if (item.diet != null) 'diet': item.diet,
          if (item.allergens.isNotEmpty) 'allergens': item.allergens,
          // 058's spec card: '' clears it.
          if (item.spec != null) 'spec': item.spec!.trim().isEmpty ? null : item.spec!.trim(),
        };
        if (isNew) {
          await _c.from('venue_menu_items').insert({'id': item.id, 'venue_id': venueId, ...row});
        } else {
          await _c.from('venue_menu_items').update(row).eq('id', item.id);
        }
        menuRev.bump();
      });

  @override
  Future<void> removeMenuItem(String itemId) => _run(() async {
        await _c.from('venue_menu_items').delete().eq('id', itemId);
        menuRev.bump();
      });

  // ── perks ─────────────────────────────────────────────────────────────────
  @override
  Future<List<PerkTier>> perks(String venueId) => _run(() async {
        final rows = await _c.from('venue_perks').select('id, kind, threshold, reward, currency, reward_alcoholic').eq('venue_id', venueId).order('threshold');
        return [for (final r in rows) PerkTier.fromRow(r)];
      });

  @override
  Future<void> addPerk(String venueId, {required PerkKind kind, required double threshold, required String reward, bool rewardAlcoholic = false}) => _run(() async {
        await _c.from('venue_perks').insert({
          'id': newId(),
          'venue_id': venueId,
          'kind': kind.name,
          'threshold': threshold,
          'reward': reward.trim(),
          'reward_alcoholic': rewardAlcoholic,
        });
        perksRev.bump();
      });

  @override
  Future<void> removePerk(String perkId) => _run(() async {
        await _c.from('venue_perks').delete().eq('id', perkId);
        perksRev.bump();
      });

  // ── insights & the area ───────────────────────────────────────────────────
  @override
  Future<VenueInsights?> insights(String venueId, {int days = 30}) => _run(() async {
        final r = await _c.rpc('venue_insights', params: {'vid': venueId, 'days': days});
        final row = r is List ? (r.isEmpty ? null : r.first) : r;
        return row == null ? null : VenueInsights.fromRow(Map<String, dynamic>.from(row as Map));
      });

  @override
  Future<List<AreaTrend>> areaTrends(String geohash, {int days = 30}) => _run(() async {
        final rows = await _c.rpc('area_taste_trends', params: {'in_geo': geohash, 'days_back': days});
        return [
          for (final r in (rows as List? ?? const []))
            AreaTrend(kind: (r['kind'] as String?) ?? 'drink', name: (r['name'] as String?) ?? '', users: (r['users'] as num?)?.toInt() ?? 0),
        ];
      });

  @override
  Future<List<HeatRow>> areaMap(String venueId, {int days = 30, String tz = 'UTC'}) => _run(() async {
        final rows = await _c.rpc('area_heat_map', params: {'vid': venueId, 'days_back': days, 'tz': tz});
        return [
          for (final r in (rows as List? ?? const []))
            HeatRow(r['cell'] as String, r['layer'] as String, (r['label'] as String?) ?? '', (r['people'] as num).toInt()),
        ];
      });

  @override
  Future<List<AreaSignal>> areaSignals(String venueId, {int daysAhead = 14}) => _run(() async {
        final rows = await _c.rpc('venue_area_signals', params: {'vid': venueId, 'days_ahead': daysAhead});
        return [for (final r in (rows as List? ?? const [])) AreaSignal.fromRow(Map<String, dynamic>.from(r as Map))];
      });

  @override
  Future<int> teamKudos(String venueId, {int days = 30}) => _run(() async {
        final n = await _c.rpc('venue_kudos_total', params: {'vid': venueId, 'since_days': days});
        return (n as num?)?.toInt() ?? 0;
      });

  @override
  Future<List<KudosLine>> myKudos(String venueId) => _run(() async {
        final rows = await _c.rpc('my_kudos', params: {'vid': venueId});
        return [for (final r in (rows as List? ?? const [])) KudosLine((r['reason'] as String?) ?? '', (r['n'] as num?)?.toInt() ?? 0)];
      });

  // ── guest book ────────────────────────────────────────────────────────────
  @override
  Future<List<GuestTonight>> guestsTonight(String venueId) => _run(() async {
        final rows = await _c.rpc('venue_guests_tonight', params: {'vid': venueId});
        return [
          for (final r in (rows as List? ?? const []))
            GuestTonight(
              userId: r['user_id'] as String,
              name: (r['name'] as String?) ?? (r['handle'] as String?) ?? 'A guest',
              handle: (r['handle'] as String?) ?? '',
              tableLabel: r['table_label'] as String?,
              taste: GuestTaste.fromJson(r['taste']),
              sharedAt: DateTime.parse(r['shared_at'] as String),
            ),
        ];
      });

  @override
  Future<ProfileHit?> findGuestByCode(String venueId, String code) => _run(() async {
        final c = code.trim().toUpperCase();
        if (!RegExp(r'^[A-HJ-NP-Z2-9]{6}$').hasMatch(c)) return null;
        final rows = await _c.rpc('venue_find_guest', params: {'vid': venueId, 'in_code': c}) as List? ?? const [];
        if (rows.isEmpty) return null;
        final r = rows.first;
        return ProfileHit(id: r['user_id'] as String, handle: (r['handle'] as String?) ?? '', name: (r['name'] as String?) ?? 'A guest');
      });

  @override
  Future<GuestCard?> guestCard(String venueId, String guestId) => _run(() async {
        final r = await _c.rpc('venue_guest_card', params: {'vid': venueId, 'uid': guestId});
        final row = r is List ? (r.isEmpty ? null : r.first) : r;
        return row == null ? null : GuestCard.fromRow(Map<String, dynamic>.from(row as Map));
      });

  @override
  Future<void> setGuestNote(String venueId, String guestId, String body, List<String> tags) => _run(() async {
        final clean = tags.map((t) => t.trim()).where((t) => t.isNotEmpty).map((t) => t.length > 24 ? t.substring(0, 24) : t).take(12).toList();
        await _c.rpc('set_guest_note', params: {'vid': venueId, 'uid': guestId, 'in_body': body.length > 2000 ? body.substring(0, 2000) : body, 'in_tags': clean});
        guestsRev.bump();
      });

  // ── service (051) ─────────────────────────────────────────────────────────
  @override
  Future<List<VenueArea>> areas(String venueId) => _run(() async {
        final rows = await _c.from('venue_areas').select().eq('venue_id', venueId).order('position').order('name');
        return [for (final r in rows) VenueArea(id: r['id'] as String, name: r['name'] as String, position: (r['position'] as num?)?.toInt() ?? 0)];
      });

  @override
  Future<void> saveArea(String venueId, VenueArea area, {bool isNew = false}) => _run(() async {
        if (area.name.trim().isEmpty) throw const BackendError('Give the area a name.');
        if (isNew) {
          await _c.from('venue_areas').insert({'id': area.id, 'venue_id': venueId, 'name': area.name.trim(), 'position': area.position});
        } else {
          await _c.from('venue_areas').update({'name': area.name.trim(), 'position': area.position}).eq('id', area.id);
        }
        floorRev.bump();
      });

  @override
  Future<List<VenueTable>> tables(String venueId) => _run(() async {
        final rows = await _c.from('venue_tables').select().eq('venue_id', venueId).order('position').order('label');
        return [for (final r in rows) VenueTable.fromRow(r)];
      });

  @override
  Future<void> saveTable(String venueId, VenueTable table, {bool isNew = false}) => _run(() async {
        if (table.label.trim().isEmpty) throw const BackendError('Give the table a label.');
        final row = {'area_id': table.areaId, 'label': table.label.trim(), 'seats': table.seats, 'active': table.active, 'position': table.position};
        if (isNew) {
          // The code is made by the database; a pickup point stays one (059).
          await _c.from('venue_tables').insert({'id': table.id, 'venue_id': venueId, if (table.isPickup) 'kind': 'pickup', ...row});
        } else {
          await _c.from('venue_tables').update(row).eq('id', table.id);
        }
        floorRev.bump();
      });

  @override
  Future<String> rotateTableCode(String tableId) => _run(() async {
        final c = await _c.rpc('rotate_table_code', params: {'tid': tableId});
        floorRev.bump();
        return c as String;
      });

  @override
  Future<List<ServiceTab>> openTabs(String venueId) => _run(() async {
        final rows = await _c.from('tabs').select().eq('venue_id', venueId).eq('status', 'open').order('opened_at');
        return [for (final r in rows) ServiceTab.fromRow(r)];
      });

  @override
  Future<void> openTab(String venueId, String tabId, {String? tableId, String? name, int? covers}) => _run(() async {
        await _c.rpc('open_tab', params: {'vid': venueId, 'tab': tabId, 'tbl': tableId, 'tab_name': name, 'cov': covers});
        floorRev.bump();
      });

  @override
  Future<List<OrderLine>> tabLines(String tabId) => _run(() async {
        final rows = await _c.from('order_lines').select().eq('tab_id', tabId).order('created_at');
        return [for (final r in rows) OrderLine.fromRow(r)];
      });

  @override
  Future<void> addLines(String tabId, List<Map<String, Object?>> lines) => _run(() async {
        await _c.rpc('add_order_lines', params: {'tab': tabId, 'lines': lines});
        floorRev.bump();
      });

  @override
  Future<void> setLineStatus(String lineId, String status) => _run(() async {
        await _c.rpc('set_line_status', params: {'line': lineId, 'to_status': status});
        floorRev.bump();
      });

  @override
  Future<void> voidLine(String lineId, String reason) => _run(() async {
        await _c.rpc('void_line', params: {'line': lineId, 'reason': reason});
        floorRev.bump();
      });

  @override
  Future<double> closeTab(String tabId, List<Map<String, Object>> payments, {double? tip}) => _run(() async {
        final s = await _c.rpc('close_tab', params: {'tab': tabId, 'payments': payments, 'tip_amount': tip});
        floorRev.bump();
        return (s as num).toDouble();
      });

  @override
  Future<void> voidTab(String tabId, String reason) => _run(() async {
        await _c.rpc('void_tab', params: {'tab': tabId, 'reason': reason});
        floorRev.bump();
      });

  @override
  Future<List<OrderLine>> stationLines(String venueId, String station) => _run(() async {
        const live = ['sent', 'preparing', 'ready'];
        List<Map<String, dynamic>> rows;
        try {
          var q = _c.from('order_lines').select('*, tab:tabs(name, pickup_no, table:venue_tables!tabs_table_id_fkey(label))').eq('venue_id', venueId);
          if (station != 'counter') q = q.eq('station', station);
          rows = await q.inFilter('status', live).order('created_at');
        } on PostgrestException catch (e) {
          if (!_behind(e)) rethrow;
          // Before 059: no pickup numbers yet — the table's label from the floor.
          var q = _c.from('order_lines').select('*, tab:tabs(name, table_id)').eq('venue_id', venueId);
          if (station != 'counter') q = q.eq('station', station);
          final old = await q.inFilter('status', live).order('created_at');
          final labels = {for (final t in await tables(venueId)) t.id: t.label};
          rows = [
            for (final r in old)
              {...r, 'tab': {'name': (r['tab'] as Map?)?['name'], 'table': {'label': labels[(r['tab'] as Map?)?['table_id']]}}},
          ];
        }
        return [for (final r in rows) OrderLine.fromRow(r)];
      });

  // ── phone orders (059) ────────────────────────────────────────────────────
  @override
  Future<void> collectPickup(String tabId) => _run(() async {
        await _c.rpc('collect_pickup', params: {'tab': tabId});
        floorRev.bump();
      });

  @override
  Future<void> pausePhoneOrders(String venueId, bool paused) => _run(() async {
        await _c.rpc('pause_phone_orders', params: {'vid': venueId, 'paused': paused});
        venueRev.bump();
      });

  @override
  Future<List<PickupNumber>> pickupBoard(String code) => _run(() async {
        final rows = await _c.rpc('pickup_board', params: {'in_code': code});
        return [for (final r in (rows as List? ?? const [])) PickupNumber.fromRow(Map<String, dynamic>.from(r as Map))];
      });

  @override
  Future<List<InboxItem>> inbox(String venueId) => _run(() async {
        final rows = await _c.rpc('service_inbox', params: {'vid': venueId});
        return [for (final r in (rows as List? ?? const [])) InboxItem.fromRow(Map<String, dynamic>.from(r as Map))];
      });

  @override
  Future<void> acceptRequest(String requestId, String tabId) => _run(() async {
        await _c.rpc('accept_request', params: {'req': requestId, 'tab': tabId});
        floorRev.bump();
      });

  @override
  Future<void> declineRequest(String requestId, {String? reason}) => _run(() async {
        await _c.rpc('decline_request', params: {'req': requestId, 'reason': reason});
        floorRev.bump();
      });

  @override
  Future<void> resolveCall(String callId) => _run(() async {
        await _c.rpc('resolve_call', params: {'call': callId});
        floorRev.bump();
      });

  @override
  Future<List<WaitParty>> waitlist(String venueId) => _run(() async {
        final since = DateTime.now().subtract(const Duration(hours: 20)).toUtc().toIso8601String();
        final rows = await _c.from('waitlist').select().eq('venue_id', venueId).gte('created_at', since).order('created_at');
        return [
          for (final r in rows)
            WaitParty(
              id: r['id'] as String,
              name: r['name'] as String,
              party: (r['party'] as num).toInt(),
              quotedMin: (r['quoted_min'] as num?)?.toInt(),
              note: r['note'] as String?,
              status: r['status'] as String,
              createdAt: DateTime.parse(r['created_at'] as String).toLocal(),
              fromPhone: r['joined_by'] != null,
              readyAt: r['ready_at'] == null ? null : DateTime.parse(r['ready_at'] as String).toLocal(),
            ),
        ];
      });

  @override
  Future<void> addToWaitlist(String venueId, WaitParty p) => _run(() async {
        if (p.name.trim().isEmpty) throw const BackendError('A first name, or "party of 4".');
        await _c.from('waitlist').insert({'id': p.id, 'venue_id': venueId, 'name': p.name.trim(), 'party': p.party, 'quoted_min': p.quotedMin, 'note': p.note});
        floorRev.bump();
      });

  @override
  Future<void> setWaitStatus(String partyId, String status) => _run(() async {
        await _c.from('waitlist').update({'status': status, if (status == 'seated') 'seated_at': DateTime.now().toUtc().toIso8601String()}).eq('id', partyId);
        floorRev.bump();
      });

  @override
  Future<ServiceBoard> serviceBoard(String venueId) => _run(() async {
        final now = DateTime.now();
        final dayStart = DateTime(now.year, now.month, now.day).toUtc().toIso8601String();
        final j = await _c.rpc('service_board', params: {'vid': venueId, 'day_start': dayStart});
        return ServiceBoard.fromJson(Map<String, dynamic>.from(j as Map));
      });

  // ── the floor in motion (058) ─────────────────────────────────────────────
  @override
  Future<void> moveTab(String tabId, {String? toTableId, String? barName}) => _run(() async {
        await _c.rpc('move_tab', params: {'tab': tabId, 'to_table': toTableId, 'new_name': barName});
        floorRev.bump();
      });

  @override
  Future<void> mergeTabs(String fromTabId, String intoTabId) => _run(() async {
        await _c.rpc('merge_tabs', params: {'from_tab': fromTabId, 'into_tab': intoTabId});
        floorRev.bump();
      });

  @override
  Future<int> moveLines(List<String> lineIds, String toTabId) => _run(() async {
        final n = await _c.rpc('move_lines', params: {'line_ids': lineIds, 'to_tab': toTabId});
        floorRev.bump();
        return (n as num?)?.toInt() ?? 0;
      });

  @override
  Future<void> assignTab(String tabId, String toUserId) => _run(() async {
        await _c.rpc('assign_tab', params: {'tab': tabId, 'to_user': toUserId});
        floorRev.bump();
      });

  @override
  Future<void> recallLine(String lineId) => _run(() async {
        await _c.rpc('recall_line', params: {'line': lineId});
        floorRev.bump();
      });

  @override
  Future<void> setItemOff(String itemId, bool off) => _run(() async {
        await _c.rpc('set_item_off', params: {'item': itemId, 'is_off': off});
        menuRev.bump();
        floorRev.bump();
      });

  // ── the shift's notes (058) ───────────────────────────────────────────────
  @override
  Future<ShiftNotes> shiftNotes(String venueId) => _run(() async {
        final j = Map<String, dynamic>.from(await _c.rpc('shift_notes', params: {'vid': venueId}) as Map);
        List<ShiftNote> list(Object? v) => [for (final n in (v as List?) ?? const []) ShiftNote.fromJson(Map<String, dynamic>.from(n as Map))];
        return ShiftNotes(preshift: list(j['preshift']), log: list(j['log']));
      });

  @override
  Future<void> postNote(String venueId, String id, String kind, String body) => _run(() async {
        if (body.trim().isEmpty) throw const BackendError('Write something first.');
        await _c.rpc('post_note', params: {'vid': venueId, 'note': id, 'note_kind': kind, 'note_body': body.trim()});
        notesRev.bump();
      });

  @override
  Future<void> endNote(String noteId) => _run(() async {
        await _c.rpc('end_note', params: {'note': noteId});
        notesRev.bump();
      });

  @override
  Future<void> markNoteSeen(String noteId) => _run(() async {
        await _c.rpc('mark_note_seen', params: {'note': noteId});
        notesRev.bump();
      });

  // ── the cash drawer (058) ─────────────────────────────────────────────────
  @override
  Future<DrawerState> drawerState(String venueId) => _run(() async {
        final j = Map<String, dynamic>.from(await _c.rpc('drawer_state', params: {'vid': venueId}) as Map);
        return DrawerState(
          open: j['open'] == null ? null : OpenDrawer.fromJson(Map<String, dynamic>.from(j['open'] as Map)),
          closed: [for (final c in (j['closed'] as List?) ?? const []) ClosedDrawer.fromJson(Map<String, dynamic>.from(c as Map))],
        );
      });

  @override
  Future<void> openDrawer(String venueId, String id, double float, {String label = 'Drawer'}) => _run(() async {
        await _c.rpc('open_drawer', params: {'vid': venueId, 'sid': id, 'float_amount': float, 'drawer_label': label});
        cashRev.bump();
      });

  @override
  Future<void> cashMove(String drawerId, String kind, double amount, String reason) => _run(() async {
        await _c.rpc('cash_move', params: {'sid': drawerId, 'move_kind': kind, 'amt': amount, 'why': reason});
        cashRev.bump();
      });

  @override
  Future<CashReport> closeDrawer(String drawerId, double counted, {String? note}) => _run(() async {
        final j = await _c.rpc('close_drawer', params: {'sid': drawerId, 'counted_amount': counted, 'close_note': note});
        cashRev.bump();
        return CashReport.fromJson(Map<String, dynamic>.from(j as Map));
      });

  // ── bookings (058) ────────────────────────────────────────────────────────
  @override
  Future<List<Booking>> bookings(String venueId, DateTime from, DateTime to) => _run(() async {
        final rows = await _c
            .from('reservations')
            .select()
            .eq('venue_id', venueId)
            .gte('starts_at', from.toUtc().toIso8601String())
            .lt('starts_at', to.toUtc().toIso8601String())
            .order('starts_at');
        return [for (final r in rows) Booking.fromRow(r)];
      });

  @override
  Future<void> saveBooking(String venueId, Booking b, {bool isNew = false}) => _run(() async {
        if (b.name.trim().isEmpty) throw const BackendError('Whose booking is it? A name, or "party of 4".');
        final row = {
          'name': b.name.trim(),
          'party': b.party,
          'starts_at': b.startsAt.toUtc().toIso8601String(),
          'minutes': b.minutes,
          'table_id': b.tableId,
          'phone': (b.phone?.trim().isEmpty ?? true) ? null : b.phone!.trim(),
          'note': (b.note?.trim().isEmpty ?? true) ? null : b.note!.trim(),
        };
        if (isNew) {
          await _c.from('reservations').insert({'id': b.id, 'venue_id': venueId, 'created_by': _c.auth.currentUser?.id, ...row});
        } else {
          await _c.from('reservations').update(row).eq('id', b.id);
        }
        bookingsRev.bump();
      });

  @override
  Future<void> setBookingStatus(String bookingId, String status, {String? tabId}) => _run(() async {
        await _c.from('reservations').update({'status': status, 'tab_id': ?tabId}).eq('id', bookingId);
        bookingsRev.bump();
        floorRev.bump();
      });

  // ── going out (061) ───────────────────────────────────────────────────────
  @override
  Future<void> answerBooking(String bookingId, bool yes, {String? reason}) => _run(() async {
        await _c.rpc('answer_booking', params: {'bid': bookingId, 'yes': yes, 'reason': (reason?.trim().isEmpty ?? true) ? null : reason!.trim()});
        bookingsRev.bump();
      });

  @override
  Future<List<GuestFeedback>> feedback(String venueId, {int days = 30}) => _run(() async {
        final rows = await _c.rpc('venue_feedback_list', params: {'vid': venueId, 'days': days});
        return [for (final r in rows as List) GuestFeedback.fromRow(Map<String, dynamic>.from(r as Map))];
      });

  @override
  Future<void> replyFeedback(String feedbackId, String text) => _run(() async {
        if (text.trim().isEmpty) throw const BackendError('A reply needs a few words.');
        await _c.rpc('reply_feedback', params: {'fid': feedbackId, 'words': text.trim()});
        feedbackRev.bump();
      });

  // ── offers and cashback (062) ─────────────────────────────────────────────
  @override
  Future<List<Offer>> offers(String venueId) => _run(() async {
        final rows = await _c.from('venue_offers').select().eq('venue_id', venueId).order('created_at');
        return [for (final r in rows) Offer.fromJson(r)];
      });

  @override
  Future<String> saveOffer(String venueId, Offer offer) => _run(() async {
        final j = offer.toJson();
        if ('${j['id'] ?? ''}'.isEmpty) j['id'] = newId();
        final id = await _c.rpc('save_offer', params: {'vid': venueId, 'o': j});
        offersRev.bump();
        return '$id';
      });

  @override
  Future<void> setOfferActive(String offerId, bool on) => _run(() async {
        await _c.rpc('set_offer_active', params: {'offer': offerId, 'on_now': on});
        offersRev.bump();
      });

  @override
  Future<List<OfferStat>> offerStats(String venueId, {int days = 30}) => _run(() async {
        final rows = await _c.rpc('venue_offer_stats', params: {'vid': venueId, 'span': days});
        return [for (final r in (rows as List)) OfferStat.fromRow(Map<String, dynamic>.from(r as Map))];
      });

  @override
  Future<CreditTotals> creditTotals(String venueId) => _run(() async {
        final j = await _c.rpc('venue_credit_totals', params: {'vid': venueId});
        return CreditTotals.fromJson(Map<String, dynamic>.from(j as Map));
      });

  @override
  Future<List<Offer>> billOffers(String tabId) => _run(() async {
        final rows = await _c.rpc('bill_offers', params: {'tab': tabId});
        return [for (final r in (rows as List)) Offer.fromJson(Map<String, dynamic>.from(r as Map))];
      });

  @override
  Future<BillPreview> billPreview(String tabId, {String? guestCode, String? offerId, double useCredit = 0}) => _run(() async {
        final j = await _c.rpc('bill_preview', params: {'tab': tabId, 'guest_code': guestCode, 'offer': offerId, 'use_credit': useCredit});
        return BillPreview.fromJson(Map<String, dynamic>.from(j as Map));
      });

  @override
  Future<BillPreview> settleTab(String tabId, List<Map<String, Object>> payments, {double? tip, String? guestCode, String? offerId, double useCredit = 0}) => _run(() async {
        final j = await _c.rpc('settle_tab', params: {
          'tab': tabId,
          'payments': payments,
          'tip_amount': tip,
          'guest_code': guestCode,
          'offer': offerId,
          'use_credit': useCredit,
        });
        floorRev.bump();
        offersRev.bump();
        return BillPreview.fromJson(Map<String, dynamic>.from(j as Map));
      });

  @override
  Future<DateTime> goodwillCredit(String venueId, String guestCode, double amount, {String? note, int days = 30}) => _run(() async {
        final until = await _c.rpc('goodwill_credit', params: {'vid': venueId, 'guest_code': guestCode, 'amt': amount, 'words': note, 'days': days});
        offersRev.bump();
        return DateTime.parse('$until').toLocal();
      });

  // ── the door (052) ────────────────────────────────────────────────────────
  @override
  Future<DoorCount> doorCount(String venueId) => _run(() async {
        final rows = await _c.rpc('door_count', params: {'vid': venueId, 'day_start': nightStart(DateTime.now()).toUtc().toIso8601String()});
        final list = rows as List;
        if (list.isEmpty) return const DoorCount();
        final r = Map<String, dynamic>.from(list.first as Map);
        return DoorCount(inside: (r['inside'] as num?)?.toInt() ?? 0, cameIn: (r['came_in'] as num?)?.toInt() ?? 0, capacity: (r['capacity'] as num?)?.toInt());
      });

  @override
  Future<void> doorTick(String venueId, int n) => _run(() async {
        await _c.rpc('door_tick', params: {'vid': venueId, 'n': n});
        doorRev.bump();
      });

  // ── the counter (050) ─────────────────────────────────────────────────────
  @override
  Future<List<ShopProduct>> products(String venueId) => _run(() async {
        final rows = await _c.from('shop_products').select().eq('venue_id', venueId).order('category').order('name');
        return [for (final r in rows) ShopProduct.fromRow(r)];
      });

  @override
  Future<void> saveProduct(String venueId, ShopProduct p, {bool isNew = false}) => _run(() async {
        final row = p.toRow(venueId);
        if (isNew) {
          await _c.from('shop_products').insert(row); // client id, no .select() (RLS/RETURNING)
        } else {
          row.remove('id');
          row.remove('venue_id');
          await _c.from('shop_products').update(row).eq('id', p.id);
        }
        stockRev.bump();
      });

  @override
  Future<Map<String, int>> stock(String venueId) => _run(() async {
        final rows = await _c.rpc('shop_stock', params: {'vid': venueId});
        return {for (final r in (rows as List? ?? const [])) r['product_id'] as String: (r['on_hand'] as num).toInt()};
      });

  @override
  Future<void> receiveStock(String productId, int qty, {String? supplierId, String? invoice}) => _run(() async {
        await _c.rpc('receive_stock', params: {'pid': productId, 'qty': qty, 'supplier': supplierId, 'invoice_no': invoice});
        stockRev.bump();
      });

  @override
  Future<void> adjustStock(String productId, int qty, String why, {String? note}) => _run(() async {
        await _c.rpc('adjust_stock', params: {'pid': productId, 'qty': qty, 'why': why, 'note': note});
        stockRev.bump();
      });

  @override
  Future<List<ShopSupplier>> suppliers(String venueId) => _run(() async {
        final rows = await _c.from('shop_suppliers').select().eq('venue_id', venueId).order('name');
        return [for (final r in rows) ShopSupplier(id: r['id'] as String, name: r['name'] as String, licence: r['licence_no'] as String?)];
      });

  @override
  Future<void> addSupplier(String venueId, String name, {String? licence}) => _run(() async {
        if (name.trim().isEmpty) throw const BackendError('Give the supplier a name.');
        await _c.from('shop_suppliers').insert({'id': newId(), 'venue_id': venueId, 'name': name.trim(), 'licence_no': (licence ?? '').trim().isEmpty ? null : licence!.trim()});
        stockRev.bump();
      });

  @override
  Future<SaleStatus> saleStatus(String venueId) => _run(() async {
        final rows = await _c.rpc('store_sale_status', params: {'vid': venueId});
        final r = (rows as List).first as Map;
        String? hm(Object? t) => t == null ? null : (t as String).substring(0, 5);
        return SaleStatus(
          researched: r['researched'] == true,
          allowedNow: r['allowed_now'] == true,
          reason: r['reason'] as String?,
          minAge: (r['min_age'] as num?)?.toInt(),
          maxMl: (r['max_ml'] as num?)?.toInt(),
          saleStart: hm(r['sale_start']),
          saleEnd: hm(r['sale_end']),
        );
      });

  @override
  Future<double> ringSale(String venueId, String saleId, List<Map<String, Object>> lines, String paidBy, {bool idChecked = false}) => _run(() async {
        final t = await _c.rpc('ring_sale', params: {'vid': venueId, 'sale': saleId, 'lines': lines, 'paid': paidBy, 'id_checked': idChecked});
        stockRev.bump();
        return (t as num).toDouble();
      });

  @override
  Future<List<RegisterRow>> exciseRegister(String venueId, DateTime from, DateTime to) => _run(() async {
        String d(DateTime x) => '${x.year}-${x.month.toString().padLeft(2, '0')}-${x.day.toString().padLeft(2, '0')}';
        final rows = await _c.rpc('excise_register', params: {'vid': venueId, 'from_day': d(from), 'to_day': d(to)});
        int n(Object? x) => (x as num?)?.toInt() ?? 0;
        return [
          for (final r in (rows as List? ?? const []))
            RegisterRow(
              day: DateTime.parse(r['day'] as String),
              productId: r['product_id'] as String,
              name: r['name'] as String,
              brand: r['brand'] as String?,
              size: (r['size'] as num?)?.toDouble(),
              opening: n(r['opening']),
              received: n(r['received']),
              sold: n(r['sold']),
              other: n(r['other']),
              closing: n(r['closing']),
            ),
        ];
      });

  // ── Ninkasi for hosts ─────────────────────────────────────────────────────
  @override
  Stream<String> advise(Map<String, dynamic> brief, List<Map<String, String>> messages) async* {
    final req = http.Request('POST', Config.api('/api/venue-ai'))
      ..headers['Content-Type'] = 'application/json'
      ..body = jsonEncode({'brief': brief, 'messages': messages});
    final token = _c.auth.currentSession?.accessToken;
    if (token != null) req.headers['Authorization'] = 'Bearer $token';
    http.StreamedResponse res;
    try {
      res = await http.Client().send(req).timeout(const Duration(seconds: 25));
    } catch (_) {
      throw const BackendError('Ninkasi is out of reach — check your connection.');
    }
    if (res.statusCode == 503) throw const BackendError('Ninkasi isn\'t switched on yet.');
    if (res.statusCode == 429) throw const BackendError('Give her a moment with the last set of books, then ask again.');
    if (res.statusCode >= 400) throw const BackendError('Ninkasi couldn\'t read that — try again.');
    yield* res.stream.transform(utf8.decoder);
  }

  @override
  Stream<String> askHost(HostBrief brief, List<Map<String, String>> messages) async* {
    final req = http.Request('POST', Config.api('/api/host-ai'))
      ..headers['Content-Type'] = 'application/json'
      ..body = jsonEncode({'brief': brief.toJson(), 'messages': messages});
    final token = _c.auth.currentSession?.accessToken;
    if (token == null) throw const BackendError('Sign in again to ask Ninkasi.');
    req.headers['Authorization'] = 'Bearer $token';
    http.StreamedResponse res;
    try {
      res = await http.Client().send(req).timeout(const Duration(seconds: 25));
    } catch (_) {
      throw const BackendError('Ninkasi is out of reach.');
    }
    if (res.statusCode == 503) throw const BackendError('Ninkasi isn\'t switched on yet.');
    if (res.statusCode == 429) throw const BackendError('Too many questions at once — ask again in a minute.');
    if (res.statusCode >= 400) throw const BackendError('Ninkasi couldn\'t answer just now — try again.');
    yield* res.stream.transform(utf8.decoder);
  }
}
