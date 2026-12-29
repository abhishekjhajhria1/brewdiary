// The live line (060) on its own: a burst of signals is one refresh, the clocks step
// back while it's open, and leaving the venue stops it.
import 'package:brewdiary_bar/data/backend.dart';
import 'package:brewdiary_bar/data/live.dart';
import 'package:brewdiary_bar/data/prefs.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_backend.dart';

void main() {
  testWidgets('a burst of signals is one refresh, and polling steps back while the line is open', (t) async {
    final backend = FakeBackend.seeded(signedIn: true)..liveOpen = true;
    Backend.use(backend);
    final live = Live();
    var floor = 0, door = 0;
    void f() => floor++;
    void d() => door++;
    floorRev.addListener(f);
    doorRev.addListener(d);
    addTearDown(() {
      floorRev.removeListener(f);
      doorRev.removeListener(d);
      live.follow(null);
    });

    live.follow('demo-bar');
    expect(live.open.value, isTrue);
    // An order of two lines, a phone order and a "bill please", all at once.
    for (final topic in ['lines', 'lines', 'requests', 'calls']) {
      backend.signal('demo-bar', topic);
    }
    await t.pump(const Duration(milliseconds: 300));
    expect(floor, 1, reason: 'one refresh for the whole burst');
    expect(door, 0, reason: 'the door wasn\'t part of it');

    backend.signal('demo-bar', 'door');
    backend.signal('other-venue', 'lines'); // not ours: never heard
    await t.pump(const Duration(milliseconds: 300));
    expect((floor, door), (1, 1));

    expect(live.pollDue(DateTime.now()), isFalse, reason: 'live: no need to poll every tick');
    expect(live.pollDue(DateTime.now().subtract(const Duration(seconds: 61))), isTrue, reason: 'a minute\'s safety net');

    live.follow(null);
    expect(live.open.value, isFalse);
    expect(live.pollDue(DateTime.now()), isTrue, reason: 'line down: the clocks take over');
    backend.signal('demo-bar', 'lines');
    await t.pump(const Duration(milliseconds: 300));
    expect(floor, 1, reason: 'left the venue: nothing more is heard');
  });
}
