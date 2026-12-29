// The outbox: diary writes made on this phone, kept until the server has them.
//
// A drink logged with no signal used to vanish (the insert failed, the cache rolled
// back). Now every signed-in write goes into this queue first, is kept on the phone,
// and is sent IN ORDER — an add before its edit, an edit before its removal — when
// there's a connection. Entry ids are made on the phone, so sending one twice is
// safe: the server answers "already there" and that counts as delivered.
//
// The queue knows nothing about Supabase: EntryStore hands drain() the function that
// sends one write, which keeps the rules here testable without a server.
import 'package:brewdiary_core/types.dart';

import 'base.dart';

enum OpKind { add, update, archive, photos }

/// One write waiting for the server.
class OutboxOp {
  final OpKind kind;

  /// The entry's id (made on the phone).
  final String id;

  /// The entry as it was written (add, update, photos).
  final Entry? entry;
  final bool photosChanged;

  /// Brought up from the signed-out diary at sign-in: no spark for these, as before.
  final bool quiet;

  const OutboxOp(this.kind, this.id, {this.entry, this.photosChanged = false, this.quiet = false});

  Map<String, dynamic> toJson() => {
        'kind': kind.name,
        'id': id,
        if (entry != null) 'entry': entry!.toJson(),
        if (photosChanged) 'photosChanged': true,
        if (quiet) 'quiet': true,
      };

  static OutboxOp? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final kind = OpKind.values.where((k) => k.name == raw['kind']).firstOrNull;
    final id = raw['id'];
    if (kind == null || id is! String) return null;
    final entry = raw['entry'] == null ? null : Entry.tryParse(raw['entry']);
    if (kind != OpKind.archive && entry == null) return null;
    return OutboxOp(kind, id, entry: entry, photosChanged: raw['photosChanged'] == true, quiet: raw['quiet'] == true);
  }
}

/// How one send went. `offline`: the network couldn't carry it — keep it, try later.
/// `rejected`: the server said no for good (a rule, bad data) — drop it and say so.
enum Sent { ok, rejected, offline }

class Outbox {
  /// Where the queue is kept on the phone (one per account).
  final String key;

  /// Told how many writes are waiting, whenever that changes.
  final void Function(int waiting)? onChange;

  Outbox(this.key, {this.onChange});

  final List<OutboxOp> _ops = [];
  bool _draining = false;

  List<OutboxOp> get ops => List.unmodifiable(_ops);
  bool get isEmpty => _ops.isEmpty;
  int get length => _ops.length;

  /// Ids with a write still on its way: a reload must not overwrite them with what
  /// the server had before.
  Set<String> get ids => {for (final o in _ops) o.id};

  void load() {
    _ops
      ..clear()
      ..addAll((Prefs.getJson<List<dynamic>>(key) ?? const []).map(OutboxOp.tryParse).whereType<OutboxOp>());
    onChange?.call(_ops.length);
  }

  void add(OutboxOp op) {
    _ops.add(op);
    _changed();
  }

  void _changed() {
    Prefs.setJson(key, [for (final o in _ops) o.toJson()]);
    onChange?.call(_ops.length);
  }

  /// Send the queue in order, stopping at the first write the network can't carry
  /// (the rest wait behind it, so order is never broken). [send] may hand back
  /// follow-up writes (photos still to upload), which go next. [stillValid] stops the
  /// drain if the account changed underneath it.
  Future<void> drain(
    Future<(Sent, List<OutboxOp>)> Function(OutboxOp op) send, {
    void Function(OutboxOp op)? onRejected,
    bool Function()? stillValid,
  }) async {
    if (_draining) return;
    _draining = true;
    try {
      while (_ops.isNotEmpty && (stillValid?.call() ?? true)) {
        final op = _ops.first;
        final (result, follow) = await send(op);
        if (result == Sent.offline) return;
        if (!(stillValid?.call() ?? true)) return;
        _ops
          ..removeAt(0)
          ..insertAll(0, follow);
        _changed();
        if (result == Sent.rejected) onRejected?.call(op);
      }
    } finally {
      _draining = false;
    }
  }

  /// The diary with the waiting writes laid over [base] (what this phone last saw),
  /// in the order they were made.
  List<Entry> applyTo(List<Entry> base) {
    final byId = {for (final e in base) e.id: e};
    final order = [for (final e in base) e.id];
    for (final op in _ops) {
      if (op.kind == OpKind.archive) {
        byId.remove(op.id);
      } else if (op.entry != null) {
        if (!order.contains(op.id)) order.add(op.id);
        byId[op.id] = op.entry!;
      }
    }
    return [for (final id in order) ?byId[id]];
  }
}
