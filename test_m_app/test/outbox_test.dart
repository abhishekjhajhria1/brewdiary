// The outbox's rules, without a server: writes go in order, nothing is dropped for
// want of a signal, a refusal is dropped and reported, photos that didn't upload
// are queued again, and the queue survives the app being closed.
import 'package:brewdiary/data/base.dart';
import 'package:brewdiary/data/outbox.dart';
import 'package:brewdiary_core/types.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Entry _e(String id, String drink, {List<Photo>? photos}) => Entry(id: id, date: '2026-12-28', createdAt: '2026-12-28T20:00:00Z', drink: drink, photos: photos);

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    Prefs.useInstance(await SharedPreferences.getInstance());
  });

  test('writes go in the order they were made, and wait behind one the network could not carry', () async {
    final box = Outbox('t.outbox')
      ..add(OutboxOp(OpKind.add, 'a', entry: _e('a', 'Negroni')))
      ..add(OutboxOp(OpKind.update, 'a', entry: _e('a', 'Negroni Sbagliato')))
      ..add(const OutboxOp(OpKind.archive, 'a'));
    final sent = <String>[];
    var online = false;
    Future<(Sent, List<OutboxOp>)> send(OutboxOp op) async {
      if (!online) return (Sent.offline, const <OutboxOp>[]);
      sent.add('${op.kind.name}:${op.id}');
      return (Sent.ok, const <OutboxOp>[]);
    }

    await box.drain(send);
    expect(box.length, 3, reason: 'no signal: nothing is lost, nothing skipped ahead');
    online = true;
    await box.drain(send);
    expect(sent, ['add:a', 'update:a', 'archive:a']);
    expect(box.isEmpty, isTrue);
  });

  test('the queue is kept on the phone and comes back after the app is closed', () async {
    Outbox('t.outbox').add(OutboxOp(OpKind.add, 'a', entry: _e('a', 'Pale ale'), quiet: true));
    final again = Outbox('t.outbox')..load();
    expect(again.length, 1);
    expect(again.ops.single.entry!.drink, 'Pale ale');
    expect(again.ops.single.quiet, isTrue);
  });

  test('a refusal is dropped and reported, and the next write still goes', () async {
    final rejected = <String>[];
    final box = Outbox('t.outbox')
      ..add(OutboxOp(OpKind.add, 'bad', entry: _e('bad', 'x')))
      ..add(OutboxOp(OpKind.add, 'good', entry: _e('good', 'Lassi')));
    await box.drain((op) async => (op.id == 'bad' ? Sent.rejected : Sent.ok, const <OutboxOp>[]), onRejected: (op) => rejected.add(op.id));
    expect(rejected, ['bad']);
    expect(box.isEmpty, isTrue);
  });

  test('photos that did not upload are queued right after their entry, ahead of later writes', () async {
    final photo = Photo(id: 'p1', url: '/data/photos/p1.jpg');
    final box = Outbox('t.outbox')
      ..add(OutboxOp(OpKind.add, 'a', entry: _e('a', 'Mojito', photos: [photo])))
      ..add(OutboxOp(OpKind.add, 'b', entry: _e('b', 'Chai')));
    final seen = <String>[];
    var uploads = 0;
    await box.drain((op) async {
      seen.add('${op.kind.name}:${op.id}');
      if (op.kind == OpKind.add && op.id == 'a') return (Sent.ok, [OutboxOp(OpKind.photos, 'a', entry: op.entry)]);
      if (op.kind == OpKind.photos && uploads++ == 0) return (Sent.offline, const <OutboxOp>[]);
      return (Sent.ok, const <OutboxOp>[]);
    });
    expect(seen, ['add:a', 'photos:a']);
    expect(box.ops.map((o) => '${o.kind.name}:${o.id}'), ['photos:a', 'add:b'], reason: 'the photo waits first in line; order holds');
    await box.drain((op) async {
      seen.add('${op.kind.name}:${op.id}');
      return (Sent.ok, const <OutboxOp>[]);
    });
    expect(seen.skip(2), ['photos:a', 'add:b']);
  });

  test('a change of account mid-send stops the drain without losing the write', () async {
    var valid = true;
    final box = Outbox('t.outbox')..add(OutboxOp(OpKind.add, 'a', entry: _e('a', 'Rum')));
    await box.drain((op) async {
      valid = false; // someone else signed in while this was in flight
      return (Sent.ok, const <OutboxOp>[]);
    }, stillValid: () => valid);
    expect(box.length, 1);
  });

  test('what is still waiting is laid over the diary the phone last saw', () {
    final box = Outbox('t.outbox')
      ..add(OutboxOp(OpKind.add, 'new', entry: _e('new', 'Kombucha')))
      ..add(OutboxOp(OpKind.update, 'old', entry: _e('old', 'Flat white')))
      ..add(const OutboxOp(OpKind.archive, 'gone'));
    final diary = box.applyTo([_e('old', 'Latte'), _e('gone', 'Gin'), _e('kept', 'Water')]);
    expect(diary.map((e) => '${e.id}:${e.drink}'), ['old:Flat white', 'kept:Water', 'new:Kombucha']);
  });

  test('a damaged saved queue is skipped row by row, never a crash', () async {
    await Prefs.setJson('t.outbox', [
      {'kind': 'add', 'id': 'a', 'entry': _e('a', 'Cider').toJson()},
      {'kind': 'teleport', 'id': 'b'},
      {'kind': 'update', 'id': 'c'}, // an update without its entry
      'garbage',
      {'kind': 'archive', 'id': 'd'},
    ]);
    final box = Outbox('t.outbox')..load();
    expect(box.ops.map((o) => '${o.kind.name}:${o.id}'), ['add:a', 'archive:d']);
  });
}
