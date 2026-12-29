// The shared look's own checks: the tokens stay readable in both themes, and the
// pieces both apps lean on (press, sheet, tab bar, blur) behave the way the apps
// assume. Run with `flutter test` in packages/brewdiary_ui.
import 'dart:math' as math;

import 'package:brewdiary_ui/common.dart';
import 'package:brewdiary_ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _host(Widget child, {BD bd = BD.darkTokens, double keyboard = 0}) => MaterialApp(
      theme: buildTheme(bd),
      home: KeyboardScope(inset: keyboard, child: Scaffold(body: child)),
    );

double _luminance(Color c) {
  double ch(double v) => v <= .03928 ? v / 12.92 : math.pow((v + .055) / 1.055, 2.4).toDouble();
  return .2126 * ch(c.r) + .7152 * ch(c.g) + .0722 * ch(c.b);
}

double _contrast(Color a, Color b) {
  final (x, y) = (_luminance(a), _luminance(b));
  return (math.max(x, y) + .05) / (math.min(x, y) + .05);
}

void main() {
  group('tokens', () {
    for (final bd in [BD.darkTokens, BD.light]) {
      final name = bd.dark ? 'dark' : 'light';
      test('$name: every text token reads at WCAG AA on the base', () {
        for (final (label, c) in [('ink', bd.ink), ('muted', bd.muted), ('faint', bd.faint), ('accentText', bd.accentText)]) {
          expect(_contrast(c, bd.base), greaterThanOrEqualTo(4.5), reason: '$label on base ($name)');
        }
        expect(_contrast(bd.accentContrast, bd.accent), greaterThanOrEqualTo(4.5), reason: 'text on amber ($name)');
      });

      test('$name: the veg, egg and non-veg marks hold 3:1 on the base', () {
        for (final d in ['veg', 'egg', 'non_veg']) {
          expect(_contrast(DietMark.colorFor(d, bd), bd.base), greaterThanOrEqualTo(3), reason: '$d ($name)');
        }
      });

      test('$name: status tones read on the base and are never the amber accent', () {
        for (final t in Tone.values) {
          expect(_contrast(bd.tone(t), bd.base), greaterThanOrEqualTo(4.5), reason: '$t ($name)');
          expect(bd.tone(t), isNot(bd.accent));
        }
      });
    }
  });

  group('press', () {
    testWidgets('a press inside a list shows on touch-down, not after the gesture wait', (t) async {
      await t.pumpWidget(_host(ListView(children: [
        Pressable(onTap: () {}, child: const SizedBox(height: 60, child: Text('row'))),
        const SizedBox(height: 2000),
      ])));
      await t.startGesture(t.getCenter(find.text('row')));
      // 30 ms in: well inside the 100 ms a tap recognizer waits in a scroll view.
      await t.pump();
      await t.pump(const Duration(milliseconds: 30));
      final scale = t.widget<Transform>(find.descendant(of: find.byType(Pressable), matching: find.byType(Transform)).first).transform.entry(0, 0);
      expect(scale, lessThan(1), reason: 'the surface is already sinking under the finger');
    });

    testWidgets('a scroll that starts on a row neither taps it nor presses it on lift', (t) async {
      var taps = 0;
      await t.pumpWidget(_host(ListView(children: [
        Pressable(onTap: () => taps++, child: const SizedBox(height: 60, child: Text('row'))),
        const SizedBox(height: 2000),
      ])));
      final g = await t.startGesture(t.getCenter(find.text('row')));
      await t.pump();
      await g.moveBy(const Offset(0, -80));
      await t.pump();
      await g.up();
      await t.pump(const Duration(milliseconds: 40));
      final scale = t.widget<Transform>(find.descendant(of: find.byType(Pressable), matching: find.byType(Transform)).first).transform.entry(0, 0);
      expect(scale, greaterThan(.985), reason: 'lifting after a scroll settles; it does not dip again');
      await t.pumpAndSettle();
      expect(taps, 0);
    });
  });

  group('sheet', () {
    testWidgets('the body is built once while the keyboard slides up', (t) async {
      var builds = 0;
      await t.pumpWidget(_host(Builder(
        builder: (context) => TextButton(
          onPressed: () => showBdSheet<void>(context, title: 'Log', builder: (_) {
            builds++;
            return const SizedBox(height: 200, child: Text('the form'));
          }),
          child: const Text('open'),
        ),
      )));
      await t.tap(find.text('open'));
      await t.pumpAndSettle();
      expect(find.text('the form'), findsOneWidget);
      final first = builds;
      addTearDown(t.view.reset);
      for (final h in [80.0, 160.0, 240.0, 300.0]) {
        t.view.viewInsets = FakeViewPadding(bottom: h);
        await t.pump();
      }
      expect(builds, first, reason: 'only the frame follows the keyboard');
    });

    testWidgets('it opens in under 300 ms', (t) async {
      await t.pumpWidget(_host(Builder(
        builder: (context) => TextButton(onPressed: () => showBdSheet<void>(context, builder: (_) => const Text('quick')), child: const Text('open')),
      )));
      await t.tap(find.text('open'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      expect(t.binding.hasScheduledFrame, isFalse, reason: 'the sheet has landed');
    });
  });

  group('tab bar', () {
    const tabs = [ShellTab('calendar', 'Calendar'), ShellTab('you', 'You')];

    testWidgets('a tap selects by index and the labels are spaced capitals', (t) async {
      int? picked;
      await t.pumpWidget(_host(Align(alignment: Alignment.bottomCenter, child: FloatingTabBar(tabs: tabs, current: 0, onSelect: (i) => picked = i))));
      expect(find.text('CALENDAR'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('tab-you')));
      expect(picked, 1);
    });

    testWidgets('it stops taking taps while the keyboard is up', (t) async {
      int? picked;
      await t.pumpWidget(_host(Align(alignment: Alignment.bottomCenter, child: FloatingTabBar(tabs: tabs, current: 0, onSelect: (i) => picked = i)), keyboard: 300));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('tab-you')), warnIfMissed: false);
      expect(picked, isNull);
    });
  });

  testWidgets('a screen opened again shows its last answer at once, then the fresh one', (t) async {
    addTearDown(Loader.forgetAll);
    var answer = 'first';
    Widget screen() => _host(Loader<String>(
          cacheKey: 'floor:v1',
          load: () async {
            await Future<void>.delayed(const Duration(milliseconds: 200));
            return answer;
          },
          builder: (_, d, _) => Text(d ?? 'skeleton'),
        ));
    await t.pumpWidget(screen());
    expect(find.text('skeleton'), findsOneWidget, reason: 'nothing remembered the first time');
    await t.pump(const Duration(milliseconds: 250));
    await t.pumpAndSettle();
    expect(find.text('first'), findsOneWidget);

    await t.pumpWidget(_host(const SizedBox())); // left the screen
    answer = 'second';
    await t.pumpWidget(screen());
    expect(find.text('first'), findsOneWidget, reason: 'back on the screen: last time\'s answer, no skeleton');
    await t.pump(const Duration(milliseconds: 250));
    await t.pumpAndSettle();
    expect(find.text('second'), findsOneWidget);
  });

  testWidgets('blur can be switched off, and surfaces turn firm instead', (t) async {
    addTearDown(() => Blur.setting.value = true);
    await t.pumpWidget(_host(const Glass(blur: true, child: SizedBox(width: 100, height: 40))));
    expect(t.widget<BackdropFilter>(find.byType(BackdropFilter)).enabled, isTrue);
    Blur.setting.value = false;
    await t.pump();
    expect(t.widget<BackdropFilter>(find.byType(BackdropFilter)).enabled, isFalse);
  });
}
