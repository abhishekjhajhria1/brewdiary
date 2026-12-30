// Your year, as a story — a full-screen look-back you tap through: the year's mosaic
// filling in, the nights, the drink of the year, your places, how it felt, the months,
// and a card to share at the end. Everything is worked out from your diary on the phone
// (brewdiary_core/year_story.dart); nothing is sent anywhere unless you share the card.
//
// Tap the right of the screen for the next page, the left to go back; hold to pause.
// It moves on by itself every few seconds — unless the phone asks for less motion or a
// screen reader is on, when it waits for you.
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:brewdiary_core/date.dart';
import 'package:brewdiary_core/derive.dart' show intensityLevel;
import 'package:brewdiary_core/year_story.dart';

import '../../data/entries.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/share_card.dart' show shareRepaintBoundary;

/// The year to show from You: last year in early January, otherwise this one.
int storyYearFor(DateTime now) => yearStorySeason(now) ? yearStoryYear(now) : now.year;

YearStory storyFromDiary([int? year]) {
  final y = year ?? storyYearFor(appNow());
  return entryStore.derived('story:$y', (es) => yearStory(es, y));
}

Future<void> showYearStory(BuildContext context, {YearStory? story}) {
  final s = story ?? storyFromDiary();
  return Navigator.of(context).push(PageRouteBuilder<void>(
    opaque: true,
    transitionDuration: const Duration(milliseconds: 380),
    reverseTransitionDuration: const Duration(milliseconds: 240),
    pageBuilder: (_, _, _) => YearStoryScreen(story: s),
    transitionsBuilder: (_, a, _, child) => FadeTransition(opacity: CurvedAnimation(parent: a, curve: Curves.easeOutCubic), child: child),
  ));
}

class YearStoryScreen extends StatefulWidget {
  final YearStory story;

  /// Tests and screen readers: wait for a tap instead of moving on by itself.
  final bool? autoplay;
  const YearStoryScreen({super.key, required this.story, this.autoplay});
  @override
  State<YearStoryScreen> createState() => _YearStoryScreenState();
}

enum _Page { intro, nights, drink, places, words, months, extras, card }

class _YearStoryScreenState extends State<YearStoryScreen> with SingleTickerProviderStateMixin {
  static const _each = Duration(milliseconds: 5200);
  late final AnimationController _clock = AnimationController(vsync: this, duration: _each)..addStatusListener(_onTick);
  late final List<_Page> _pages = _pagesFor(widget.story);
  final _cardKey = GlobalKey();
  int _i = 0;
  bool _auto = true;

  static List<_Page> _pagesFor(YearStory s) => [
        _Page.intro,
        if (!s.isEmpty) _Page.nights,
        if (s.topDrink != null) _Page.drink,
        if (s.places > 0) _Page.places,
        if (s.words.isNotEmpty) _Page.words,
        if (s.drinks > 0) _Page.months,
        if (s.dryDays > 0 || s.withFriends > 0 || s.firstDrink != null) _Page.extras,
        _Page.card,
      ];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final mq = MediaQuery.maybeOf(context);
    _auto = widget.autoplay ?? !((mq?.disableAnimations ?? false) || (mq?.accessibleNavigation ?? false));
    if (_auto && !_clock.isAnimating && _clock.value == 0) _clock.forward();
  }

  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }

  void _onTick(AnimationStatus s) {
    if (s == AnimationStatus.completed && _i < _pages.length - 1) _go(1);
  }

  void _go(int d) {
    final next = (_i + d).clamp(0, _pages.length - 1);
    if (next == _i) {
      if (d > 0 && _i == _pages.length - 1) return; // the card waits for you
      if (d < 0) _clock.forward(from: 0);
      return;
    }
    HapticFeedback.selectionClick();
    setState(() => _i = next);
    _clock.value = 0;
    if (_auto && _pages[_i] != _Page.card) _clock.forward();
  }

  Future<void> _share() async {
    await shareRepaintBoundary(_cardKey, 'brewdiary-${widget.story.year}.png', 'My ${widget.story.year} in brewdiary');
  }

  @override
  Widget build(BuildContext context) {
    final bd = context.bd;
    final s = widget.story;
    final page = _pages[_i];
    final pad = MediaQuery.paddingOf(context);
    return Scaffold(
      backgroundColor: bd.base,
      body: Ambient(
        child: Stack(children: [
          // Tap left to go back, right for the next page; hold to pause.
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapUp: (d) => _go(d.localPosition.dx < MediaQuery.sizeOf(context).width / 3 ? -1 : 1),
              onLongPressStart: (_) => _clock.stop(),
              onLongPressEnd: (_) {
                if (_auto && page != _Page.card) _clock.forward();
              },
              child: Semantics(
                container: true,
                label: 'Page ${_i + 1} of ${_pages.length}',
                onIncrease: () => _go(1),
                onDecrease: () => _go(-1),
                child: Padding(
                  padding: EdgeInsets.fromLTRB(S.gutter, pad.top + 64, S.gutter, pad.bottom + S.xl),
                  child: AnimatedSwitcher(
                    duration: context.reduceMotion ? Duration.zero : const Duration(milliseconds: 420),
                    switchInCurve: Curves.easeOutCubic,
                    switchOutCurve: Curves.easeInCubic,
                    transitionBuilder: (c, a) => FadeTransition(
                      opacity: a,
                      child: SlideTransition(position: a.drive(Tween(begin: const Offset(0, .04), end: Offset.zero)), child: c),
                    ),
                    child: KeyedSubtree(key: ValueKey(page), child: _pageBody(context, page, s)),
                  ),
                ),
              ),
            ),
          ),
          // The progress row and the close button.
          Positioned(
            left: S.gutter,
            right: S.s,
            top: pad.top + S.m,
            child: Row(children: [
              Expanded(
                child: AnimatedBuilder(
                  animation: _clock,
                  builder: (context, _) => Row(children: [
                    for (var j = 0; j < _pages.length; j++) ...[
                      Expanded(
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(2),
                          child: LinearProgressIndicator(
                            minHeight: 3,
                            value: j < _i ? 1 : (j == _i ? (_pages[j] == _Page.card || !_auto ? 1 : _clock.value) : 0),
                            backgroundColor: bd.line,
                            color: bd.ink.withValues(alpha: .85),
                          ),
                        ),
                      ),
                      if (j < _pages.length - 1) const SizedBox(width: 4),
                    ],
                  ]),
                ),
              ),
              const SizedBox(width: S.s),
              IconBtn(Ph.x, tooltip: 'Close', onTap: () => Navigator.of(context).maybePop()),
            ]),
          ),
        ]),
      ),
    );
  }

  Widget _pageBody(BuildContext context, _Page p, YearStory s) {
    final bd = context.bd;
    final big = T.serif(bd, size: 88, height: .95);
    final mid = T.serif(bd, size: 44, height: 1.05);
    Widget label(String t) => Text(t.toUpperCase(), style: T.label(bd, color: bd.accentText));
    Widget line(String t) => Text(t, style: T.sans(bd, size: 17, color: bd.muted, height: 1.4));
    switch (p) {
      case _Page.intro:
        return _Column(children: [
          label('Your year in the diary'),
          const SizedBox(height: S.s),
          Text('${s.year}', style: T.serif(bd, size: 112, height: .9).copyWith(fontFeatures: T.tnum)),
          const SizedBox(height: S.xl),
          YearGrid(year: s.year, counts: s.counts, sweep: !context.reduceMotion),
          const SizedBox(height: S.l),
          line(s.isEmpty ? 'Nothing logged this year yet — tap a day on the calendar and it starts here.' : 'Every square a day. The brighter, the more you wrote down. Tap to see it.'),
        ]);
      case _Page.nights:
        return _Column(children: [
          label('Nights in your diary'),
          const SizedBox(height: S.s),
          _CountUp(s.nights, style: big),
          const SizedBox(height: S.m),
          line(s.nights == 1 ? 'one night written down.' : '${s.nights} nights written down.'),
          if (s.longestRun > 1) ...[
            const SizedBox(height: S.xl),
            Text('YOUR LONGEST RUN', style: T.label(bd)),
            const SizedBox(height: 2),
            Text('${s.longestRun} nights in a row', style: T.serif(bd, size: 28)),
          ],
        ]);
      case _Page.drink:
        final top = s.topDrink!;
        return _Column(children: [
          label('Your drink of the year'),
          const SizedBox(height: S.m),
          Text(top.name, style: mid.copyWith(fontStyle: FontStyle.italic), maxLines: 3),
          const SizedBox(height: S.s),
          line(top.count == 1 ? 'poured once' : 'poured ${top.count} times'),
          if (s.topDrinks.length > 1) ...[
            const SizedBox(height: S.xl),
            Text('THEN', style: T.label(bd)),
            const SizedBox(height: 4),
            for (final d in s.topDrinks.skip(1)) Text('${d.name} · ${d.count}', style: T.sans(bd, size: 18)),
          ],
          const SizedBox(height: S.l),
          line('${s.kinds} different ${s.kinds == 1 ? 'drink' : 'drinks'} in all.'),
        ]);
      case _Page.places:
        final top = s.topPlace;
        return _Column(children: [
          label('Your places'),
          const SizedBox(height: S.s),
          _CountUp(s.places, style: big),
          const SizedBox(height: S.m),
          line(s.places == 1 ? 'place in your diary.' : 'places in your diary.'),
          if (top != null) ...[
            const SizedBox(height: S.xl),
            Text('MOST OF ALL', style: T.label(bd)),
            const SizedBox(height: 2),
            Text(top.name, style: T.serif(bd, size: 30)),
            Text(top.count == 1 ? 'one night' : '${top.count} nights', style: T.sans(bd, size: 15, color: bd.muted)),
          ],
        ]);
      case _Page.words:
        return _Column(children: [
          label('How it felt'),
          const SizedBox(height: S.l),
          for (final (i, w) in s.words.indexed)
            _Rise(
              delay: Duration(milliseconds: 160 * i),
              child: Text(w, style: T.serif(bd, size: i == 0 ? 56 : 40, italic: true, color: i == 0 ? bd.ink : bd.muted)),
            ),
          const SizedBox(height: S.l),
          line('The words you reached for most.'),
        ]);
      case _Page.months:
        return _Column(children: [
          label('Month by month'),
          const SizedBox(height: S.l),
          MonthBars(months: s.months, highlight: s.busiestMonth),
          const SizedBox(height: S.l),
          if (s.busiestMonth != null) Text('${monthNamesLong[s.busiestMonth! - 1]} was the busiest.', style: T.serif(bd, size: 28)),
        ]);
      case _Page.extras:
        return _Column(children: [
          label('And'),
          const SizedBox(height: S.m),
          if (s.dryDays > 0) ...[
            Text(s.dryDays == 1 ? 'One dry day, kept.' : '${s.dryDays} dry days, kept.', style: T.serif(bd, size: 34)),
            const SizedBox(height: S.l),
          ],
          if (s.withFriends > 0) ...[
            Text(s.withFriends == 1 ? 'One night with friends.' : '${s.withFriends} nights with friends.', style: T.serif(bd, size: 34)),
            const SizedBox(height: S.l),
          ],
          if (s.firstDrink != null && s.firstDate != null)
            line('It started with ${s.firstDrink} on ${formatDayLong(s.firstDate!)}.'),
        ]);
      case _Page.card:
        return _Column(children: [
          Center(child: RepaintBoundary(key: _cardKey, child: YearCard(story: s))),
          const SizedBox(height: S.l),
          if (!s.isEmpty) BdButton('Share my year', kind: BtnKind.accent, icon: Ph.shareNetwork, onTap: _share),
          const SizedBox(height: S.s),
          BdButton('Done', kind: BtnKind.quiet, onTap: () => Navigator.of(context).maybePop()),
        ]);
    }
  }
}

/// A page's content, centred in the space under the progress row.
class _Column extends StatelessWidget {
  final List<Widget> children;
  const _Column({required this.children});
  @override
  Widget build(BuildContext context) => Center(
        child: SingleChildScrollView(
          physics: const ClampingScrollPhysics(),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: SizedBox(
              width: double.infinity,
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: children),
            ),
          ),
        ),
      );
}

/// A number counting up to [value] as the page arrives.
class _CountUp extends StatelessWidget {
  final int value;
  final TextStyle style;
  const _CountUp(this.value, {required this.style});
  @override
  Widget build(BuildContext context) {
    if (context.reduceMotion) return Text('$value', style: style.copyWith(fontFeatures: T.tnum));
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: value.toDouble()),
      duration: Duration(milliseconds: math.min(1400, 500 + value * 6)),
      curve: Curves.easeOutCubic,
      builder: (_, v, _) => Text('${v.round()}', style: style.copyWith(fontFeatures: T.tnum), semanticsLabel: '$value'),
    );
  }
}

/// Fades and lifts a line in, a moment after the page arrives.
class _Rise extends StatelessWidget {
  final Duration delay;
  final Widget child;
  const _Rise({required this.delay, required this.child});
  @override
  Widget build(BuildContext context) {
    if (context.reduceMotion) return child;
    final total = delay + const Duration(milliseconds: 520);
    final start = delay.inMilliseconds / total.inMilliseconds;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: total,
      builder: (_, v, c) {
        final t = Curves.easeOutCubic.transform(((v - start) / (1 - start)).clamp(0, 1));
        return Opacity(opacity: t, child: Transform.translate(offset: Offset(0, 12 * (1 - t)), child: c));
      },
      child: child,
    );
  }
}

/// The whole year as a small mosaic — week columns, Monday at the top — that fills in
/// from January to December as the page arrives.
class YearGrid extends StatelessWidget {
  final int year;
  final Map<String, int> counts;
  final bool sweep;
  final double height;
  const YearGrid({super.key, required this.year, required this.counts, this.sweep = true, this.height = 104});
  @override
  Widget build(BuildContext context) {
    final bd = context.bd;
    Widget grid(double t) => CustomPaint(
          size: Size.fromHeight(height),
          painter: _YearGridPainter(year: year, counts: counts, reveal: t, line: bd.line, fill: bd.ycell),
        );
    final label = Semantics(label: 'Your $year mosaic, ${counts.length} days logged', image: true);
    if (!sweep) return Stack(children: [SizedBox(height: height, width: double.infinity, child: grid(1)), label]);
    return Stack(children: [
      SizedBox(
        height: height,
        width: double.infinity,
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: 1),
          duration: const Duration(milliseconds: 1600),
          curve: Curves.easeInOutCubic,
          builder: (_, t, _) => grid(t),
        ),
      ),
      label,
    ]);
  }
}

class _YearGridPainter extends CustomPainter {
  final int year;
  final Map<String, int> counts;
  final double reveal;
  final Color line;
  final Color Function(int level) fill;
  _YearGridPainter({required this.year, required this.counts, required this.reveal, required this.line, required this.fill});

  @override
  void paint(Canvas canvas, Size size) {
    final first = DateTime(year, 1, 1);
    final offset = first.weekday - 1; // Monday at the top
    final daysInYear = DateTime(year + 1, 1, 1).difference(first).inDays;
    final weeks = ((offset + daysInYear) / 7).ceil();
    final step = math.min(size.width / weeks, size.height / 7);
    final cell = step * .78;
    final r = Radius.circular(cell * .22);
    final shown = (weeks * reveal).ceil();
    final empty = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = .6
      ..color = line;
    for (var i = 0; i < daysInYear; i++) {
      final w = (offset + i) ~/ 7;
      if (w >= shown) break;
      final d = (offset + i) % 7;
      final rect = RRect.fromRectAndRadius(Rect.fromLTWH(w * step, d * step, cell, cell), r);
      final level = intensityLevel(counts[toKey(DateTime(year, 1, 1 + i))] ?? 0);
      if (level == 0) {
        canvas.drawRRect(rect, empty);
      } else {
        canvas.drawRRect(rect, Paint()..color = fill(level));
      }
    }
  }

  @override
  bool shouldRepaint(_YearGridPainter old) => old.reveal != reveal || old.counts != counts || old.line != line;
}

/// Twelve bars that grow in, the busiest one in amber.
class MonthBars extends StatelessWidget {
  final List<int> months;
  final int? highlight;
  const MonthBars({super.key, required this.months, this.highlight});
  @override
  Widget build(BuildContext context) {
    final bd = context.bd;
    final most = months.fold<int>(0, math.max);
    Widget bars(double t) => Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          for (var m = 0; m < 12; m++)
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 3),
                child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
                  Container(
                    height: most == 0 ? 2 : math.max(2, 150 * t * months[m] / most),
                    decoration: BoxDecoration(
                      color: m + 1 == highlight ? bd.accent : bd.ink.withValues(alpha: months[m] == 0 ? .12 : .32),
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(monthNamesLong[m].substring(0, 1), style: T.caption(bd, color: m + 1 == highlight ? bd.accentText : null)),
                ]),
              ),
            ),
        ]);
    return Semantics(
      label: [for (var m = 0; m < 12; m++) if (months[m] > 0) '${monthNamesLong[m]} ${months[m]}'].join(', '),
      excludeSemantics: true,
      child: SizedBox(
        height: 180,
        child: context.reduceMotion
            ? bars(1)
            : TweenAnimationBuilder<double>(tween: Tween(begin: 0, end: 1), duration: const Duration(milliseconds: 900), curve: Curves.easeOutCubic, builder: (_, t, _) => bars(t)),
      ),
    );
  }
}

/// The card at the end — what "Share my year" sends: the mosaic and three numbers.
class YearCard extends StatelessWidget {
  final YearStory story;
  const YearCard({super.key, required this.story});
  @override
  Widget build(BuildContext context) {
    final bd = context.bd;
    final s = story;
    Widget stat(String v, String l) => Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(v, style: T.serif(bd, size: 30).copyWith(fontFeatures: T.tnum), maxLines: 1, overflow: TextOverflow.ellipsis),
            Text(l.toUpperCase(), style: T.label(bd)),
          ]),
        );
    return Container(
      width: 340,
      padding: const EdgeInsets.all(S.l),
      decoration: BoxDecoration(
        color: bd.sheet,
        borderRadius: BorderRadius.circular(rTile),
        border: Border.all(color: bd.glassBorder, width: .8),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        Row(children: [
          Text('${s.year}', style: T.serif(bd, size: 40, height: 1)),
          const Spacer(),
          Text('brewdiary', style: T.serif(bd, size: 18, italic: true, color: bd.muted)),
        ]),
        const SizedBox(height: S.m),
        YearGrid(year: s.year, counts: s.counts, sweep: false, height: 64),
        const SizedBox(height: S.l),
        Row(children: [
          stat('${s.nights}', 'nights'),
          stat('${s.kinds}', 'drinks'),
          stat('${s.places}', 'places'),
        ]),
        if (s.topDrink != null) ...[
          const SizedBox(height: S.m),
          Text('DRINK OF THE YEAR', style: T.label(bd)),
          Text(s.topDrink!.name, style: T.serif(bd, size: 22, italic: true), maxLines: 1, overflow: TextOverflow.ellipsis),
        ],
      ]),
    );
  }
}

/// The calendar's card in December and early January: your year, ready to play.
class YearStoryCard extends StatelessWidget {
  const YearStoryCard({super.key});
  @override
  Widget build(BuildContext context) => ListenableBuilder(listenable: entryStore, builder: (context, _) => _card(context));

  Widget _card(BuildContext context) {
    final now = appNow();
    if (!yearStorySeason(now)) return const SizedBox.shrink();
    final s = storyFromDiary(yearStoryYear(now));
    if (s.nights < 3) return const SizedBox.shrink();
    final bd = context.bd;
    return Padding(
      padding: const EdgeInsets.only(bottom: S.m),
      child: Glass(
        onTap: () => showYearStory(context, story: s),
        semanticLabel: 'Your ${s.year}, as a story',
        padding: const EdgeInsets.fromLTRB(S.l, S.l, S.m, S.l),
        child: Row(children: [
          Container(
            width: 40,
            height: 40,
            alignment: Alignment.center,
            decoration: BoxDecoration(shape: BoxShape.circle, color: bd.accent.withValues(alpha: .16)),
            child: Icon(PhFill.sparkle, size: 20, color: bd.accentText),
          ),
          const SizedBox(width: S.m),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Your ${s.year}, as a story', style: T.row(bd)),
              const SizedBox(height: 2),
              Text('${s.nights} nights, your drink of the year, your places — a minute to watch.', style: T.caption(bd)),
            ]),
          ),
          Icon(Ph.play, size: 16, color: bd.faint),
        ]),
      ),
    );
  }
}
