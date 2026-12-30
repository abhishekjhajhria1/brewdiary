// Passport stamps, drawn like rubber on paper. Every kind of mile has its own
// shape — a ringed entry stamp for a new place, a framed one for a first taste,
// an octagon for a new kind, a small moon for a dry night, a ticket for a quest,
// a scalloped seal for a finished set and a sunburst for the season — with the
// name round the rim or across the middle and the date in small type. Each is a
// little worn where the ink didn't take, and tilted by its own key, so the same
// stamp always lands the same way. Gilded first tastes are struck in foil.
//
// The stamp page lays a few of them out like a visa page; the stamp book pages
// through every one, a month at a time. All of it is drawn from the ledger
// (brewdiary_core/game.dart) — nothing here is stored.
import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:brewdiary_core/date.dart';
import 'package:brewdiary_core/game.dart';
import '../theme.dart';
import 'common.dart';
import 'page.dart';
import 'game.dart' show kindTitle, mileLine, foilHi, foil, foilLo, MilesLedger;

// ── words ───────────────────────────────────────────────────────────────────
const _months = ['JAN', 'FEB', 'MAR', 'APR', 'MAY', 'JUN', 'JUL', 'AUG', 'SEP', 'OCT', 'NOV', 'DEC'];

/// "28 SEP 26", the way a stamp dates itself.
String stampDate(String key) {
  final d = parseKey(key);
  return '${d.day.toString().padLeft(2, '0')} ${_months[d.month - 1]} ${(d.year % 100).toString().padLeft(2, '0')}';
}

/// What a screen reader says for a stamp.
String stampWords(MileEvent e) => '${mileLine(e)}${e.gilded ? ', gilded' : ''}. ${formatDayLongYear(e.date)}. Plus ${e.miles} miles.';

int _hash(String s) => s.codeUnits.fold(17, (a, c) => (a * 31 + c) & 0x7fffffff);

/// The stamp's own tilt, within ±9°: the same stamp always lands the same way.
double stampTilt(MileEvent e) => ((_hash(e.key) % 19) - 9) * math.pi / 180;

class _Rng {
  int _s;
  _Rng(int seed) : _s = seed == 0 ? 1 : seed;
  double next() {
    _s = (_s * 1103515245 + 12345) & 0x7fffffff;
    return _s / 0x7fffffff;
  }
}

// ── one stamp ───────────────────────────────────────────────────────────────
/// A passport stamp for one mile event. [size] is the diameter of a round stamp;
/// the others are drawn to the same scale. [landAfter] plays the stamp coming down
/// on the page after that delay (never with reduce motion on).
class PassportStamp extends StatelessWidget {
  final MileEvent event;
  final double size;
  final bool tilt;
  final Duration? landAfter;
  final VoidCallback? onTap;
  const PassportStamp(this.event, {super.key, this.size = 108, this.tilt = true, this.landAfter, this.onTap});

  /// How much room a stamp of this kind takes at [size].
  static Size extent(MileSource s, double size) => switch (s) {
        MileSource.newPlace => Size(size, size),
        MileSource.dryNight => Size(size * .8, size * .8),
        MileSource.firstTaste => Size(size * 1.4, size * .8),
        MileSource.newKind => Size(size * .96, size * .96),
        MileSource.quest => Size(size * 1.4, size * .74),
        MileSource.collection => Size(size * 1.04, size * 1.04),
        MileSource.season => Size(size * 1.04, size * 1.04),
      };

  @override
  Widget build(BuildContext context) {
    final bd = context.bd;
    final ink = event.source == MileSource.dryNight ? bd.ink.withValues(alpha: bd.dark ? .66 : .62) : bd.accentText;
    final box = extent(event.source, size);
    Widget w = CustomPaint(
      size: box,
      painter: _StampPainter(event, ink: ink, u: size / 108, foil: event.gilded ? (bd.dark ? _foilDark : _foilLight) : null, glow: event.gilded && bd.dark ? bd.accent : null),
    );
    if (tilt) w = Transform.rotate(angle: stampTilt(event), child: w);
    if (landAfter != null && !context.reduceMotion) w = _Land(delay: landAfter!, child: w);
    w = Semantics(label: stampWords(event), button: onTap != null, excludeSemantics: true, child: w);
    if (onTap != null) w = GestureDetector(behavior: HitTestBehavior.opaque, onTap: onTap, child: w);
    return RepaintBoundary(child: w);
  }
}

const _foilDark = LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [foilHi, foil, foilLo, foil], stops: [0, .4, .75, 1]);
const _foilLight = LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFFC9892E), Color(0xFF9C6119), Color(0xFF6E4410), Color(0xFF9C6119)], stops: [0, .4, .75, 1]);

class _StampPainter extends CustomPainter {
  final MileEvent e;
  final Color ink;
  final double u;
  final Gradient? foil;
  final Color? glow;
  _StampPainter(this.e, {required this.ink, required this.u, this.foil, this.glow});

  TextStyle _sans(double s, {double spacing = 0, FontWeight w = FontWeight.w700}) => T.rawSans(s * u, ink, weight: w, spacing: spacing * u).copyWith(height: 1.05);
  TextStyle _serif(double s, {bool italic = true}) => T.rawSerif(s * u, ink, italic: italic, height: 1.05);
  TextStyle _mono(double s) => T.rawMono(s * u, ink, weight: FontWeight.w500, spacing: .6 * u, height: 1).copyWith(fontFeatures: T.tnum);

  TextPainter _tp(String s, TextStyle st, {double? maxW, int lines = 1}) => TextPainter(
        text: TextSpan(text: s, style: st),
        textDirection: TextDirection.ltr,
        textAlign: TextAlign.center,
        maxLines: lines,
        ellipsis: '…',
      )..layout(maxWidth: maxW ?? double.infinity);

  /// The largest size (down to [min]) at which [s] fits [maxW] on [lines] lines.
  TextPainter _fit(String s, TextStyle Function(double) style, double from, double min, double maxW, {int lines = 1}) =>
      _fits(s, style, from, min, maxW, lines: lines) ?? _tp(s, style(min), maxW: maxW, lines: lines);

  /// As [_fit], or null when even [min] doesn't fit.
  TextPainter? _fits(String s, TextStyle Function(double) style, double from, double min, double maxW, {int lines = 1}) {
    for (var size = from; size >= min; size -= .5) {
      final tp = _tp(s, style(size), maxW: maxW, lines: lines);
      if (!tp.didExceedMaxLines && tp.width <= maxW + .5) return tp;
    }
    return null;
  }

  void _at(Canvas c, TextPainter tp, Offset centre) => tp.paint(c, centre - Offset(tp.width / 2, tp.height / 2));

  void _glyph(Canvas c, IconData icon, double s, Offset centre) {
    final tp = TextPainter(
      text: TextSpan(text: String.fromCharCode(icon.codePoint), style: TextStyle(fontFamily: icon.fontFamily, fontSize: s * u, color: ink, height: 1)),
      textDirection: TextDirection.ltr,
    )..layout();
    _at(c, tp, centre);
  }

  /// Text round a circle: across the top reading left to right, or along the
  /// bottom, upright. Shrinks, then trims, to stay inside [maxSweep].
  void _arc(Canvas c, Offset centre, double radius, String text, double size, {required bool top, double spacing = 1.4, double maxSweep = math.pi * 1.1}) {
    var s = size;
    var t = text;
    List<TextPainter> glyphs() => [for (final ch in t.split('')) _tp(ch, _sans(s, spacing: 0))];
    double sweepOf(List<TextPainter> g) => (g.fold<double>(0, (a, p) => a + p.width) + spacing * u * (g.length - 1)) / radius;
    var g = glyphs();
    while (sweepOf(g) > maxSweep && s > size * .78) {
      s -= .25;
      g = glyphs();
    }
    while (sweepOf(g) > maxSweep && t.length > 4) {
      t = '${t.substring(0, t.length - 2).trimRight()}…';
      g = glyphs();
    }
    final sweep = sweepOf(g);
    var a = top ? -math.pi / 2 - sweep / 2 : math.pi / 2 + sweep / 2;
    for (final p in g) {
      final half = p.width / 2 / radius;
      a += top ? half : -half;
      c.save();
      c.translate(centre.dx + radius * math.cos(a), centre.dy + radius * math.sin(a));
      c.rotate(top ? a + math.pi / 2 : a - math.pi / 2);
      p.paint(c, Offset(-p.width / 2, -p.height / 2));
      c.restore();
      a += top ? half + spacing * u / radius : -(half + spacing * u / radius);
    }
  }

  Paint _line(double w) => Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = w * u
    ..strokeJoin = StrokeJoin.round
    ..color = ink;

  void _dashedCircle(Canvas c, Offset centre, double r, double w, int dashes) {
    final p = _line(w)..strokeCap = StrokeCap.round;
    final step = 2 * math.pi / dashes;
    for (var i = 0; i < dashes; i++) {
      c.drawArc(Rect.fromCircle(center: centre, radius: r), i * step, step * .55, false, p);
    }
  }

  void _dateRule(Canvas c, Offset centre, double halfWidth, String date, double size) {
    final tp = _tp(date, _mono(size));
    _at(c, tp, centre);
    final gap = tp.width / 2 + 4 * u;
    if (halfWidth > gap + 3 * u) {
      final p = _line(.8);
      c.drawLine(centre + Offset(-halfWidth, 0), centre + Offset(-gap, 0), p);
      c.drawLine(centre + Offset(gap, 0), centre + Offset(halfWidth, 0), p);
    }
  }

  Path _polygon(List<Offset> pts) {
    final p = Path()..moveTo(pts.first.dx, pts.first.dy);
    for (final o in pts.skip(1)) {
      p.lineTo(o.dx, o.dy);
    }
    return p..close();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final r = Offset.zero & size;
    final c = r.center;
    final date = stampDate(e.date);

    if (glow != null) {
      canvas.drawOval(r.deflate(8 * u), Paint()
        ..color = glow!.withValues(alpha: .11)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, 14 * u));
    }

    // The ink, a little short of solid, on its own layer so the wear can lift it.
    canvas.saveLayer(r.inflate(6 * u), Paint()..color = const Color(0xEBFFFFFF));
    switch (e.source) {
      case MileSource.newPlace:
        final rad = size.width / 2 - 1.6 * u;
        canvas.drawCircle(c, rad, _line(2.6));
        canvas.drawCircle(c, rad - 4 * u, _line(.8));
        canvas.drawCircle(c, rad - 19 * u, _line(1));
        _arc(canvas, c, rad - 11.5 * u, e.label.toUpperCase(), 8.4, top: true, maxSweep: math.pi * 1.05);
        _arc(canvas, c, rad - 11.5 * u, 'NEW PLACE', 7.4, top: false, spacing: 2, maxSweep: math.pi * .8);
        for (final side in [-1.0, 1.0]) {
          canvas.drawCircle(c + Offset(side * (rad - 11.5 * u), 0), 1.5 * u, Paint()..color = ink);
        }
        _glyph(canvas, Ph.mapPin, 17, c + Offset(0, -7 * u));
        _at(canvas, _tp(date, _mono(7.6)), c + Offset(0, 10 * u));
      case MileSource.dryNight:
        final rad = size.width / 2 - 1.6 * u;
        canvas.drawCircle(c, rad, _line(1.9));
        _dashedCircle(canvas, c, rad - 4.5 * u, 1, 36);
        // A crescent: a disc with a second one taken out of it.
        final m = c + Offset(0, -9 * u);
        canvas.saveLayer(Rect.fromCircle(center: m, radius: 14 * u), Paint());
        canvas.drawCircle(m, 9.5 * u, Paint()..color = ink);
        canvas.drawCircle(m + Offset(4.8 * u, -3.4 * u), 8.2 * u, Paint()..blendMode = BlendMode.dstOut);
        canvas.restore();
        _at(canvas, _tp('DRY NIGHT', _sans(7, spacing: 1.6)), c + Offset(0, 7 * u));
        _at(canvas, _tp(date, _mono(6.6)), c + Offset(0, 17 * u));
      case MileSource.firstTaste:
        final outer = RRect.fromRectAndRadius(r.deflate(1.6 * u), Radius.circular(5 * u));
        canvas.drawRRect(outer, _line(2.3));
        canvas.drawRRect(RRect.fromRectAndRadius(r.deflate(5.6 * u), Radius.circular(2.5 * u)), _line(.8));
        // Little diamonds in the corners, like an old customs frame.
        for (final o in [Offset(9 * u, 9 * u), Offset(size.width - 9 * u, 9 * u), Offset(9 * u, size.height - 9 * u), Offset(size.width - 9 * u, size.height - 9 * u)]) {
          canvas.drawPath(_polygon([o + Offset(0, -2.2 * u), o + Offset(2.2 * u, 0), o + Offset(0, 2.2 * u), o + Offset(-2.2 * u, 0)]), Paint()..color = ink);
        }
        _at(canvas, _tp(e.gilded ? 'FIRST TASTE · GILDED' : 'FIRST TASTE', _sans(6.6, spacing: 1.9)), Offset(c.dx, 17 * u));
        if (e.gilded) {
          // A glint in the corner, struck in the same foil.
          final g = Offset(size.width - 17 * u, 19 * u);
          final star = Path()
            ..moveTo(g.dx, g.dy - 6 * u)
            ..quadraticBezierTo(g.dx, g.dy, g.dx + 6 * u, g.dy)
            ..quadraticBezierTo(g.dx, g.dy, g.dx, g.dy + 6 * u)
            ..quadraticBezierTo(g.dx, g.dy, g.dx - 6 * u, g.dy)
            ..quadraticBezierTo(g.dx, g.dy, g.dx, g.dy - 6 * u)
            ..close();
          canvas.drawPath(star, Paint()..color = ink);
        }
        _at(canvas, _fit(e.label, (s) => _serif(s), 19, 11, size.width - 30 * u), c + Offset(0, 1 * u));
        _dateRule(canvas, Offset(c.dx, size.height - 17 * u), size.width / 2 - 18 * u, date, 7);
      case MileSource.newKind:
        Path oct(double inset) {
          final w = size.width - inset * 2, h = size.height - inset * 2, k = w * .29;
          return _polygon([
            Offset(inset + k, inset),
            Offset(inset + w - k, inset),
            Offset(inset + w, inset + k),
            Offset(inset + w, inset + h - k),
            Offset(inset + w - k, inset + h),
            Offset(inset + k, inset + h),
            Offset(inset, inset + h - k),
            Offset(inset, inset + k),
          ]);
        }
        canvas.drawPath(oct(1.6 * u), _line(2.3));
        canvas.drawPath(oct(6 * u), _line(.8));
        _at(canvas, _tp('NEW KIND', _sans(6.4, spacing: 1.7)), c + Offset(0, -19 * u));
        _at(canvas, _fit(kindTitle(e.label).toUpperCase(), (s) => _sans(s, spacing: .4, w: FontWeight.w800), 12, 8, size.width - 30 * u, lines: 2), c + Offset(0, -1 * u));
        _at(canvas, _tp(date, _mono(6.8)), c + Offset(0, 18 * u));
      case MileSource.quest:
        final h = size.height, w = size.width, k = h * .3;
        Path ticket(double i) => _polygon([Offset(k + i * .4, i), Offset(w - k - i * .4, i), Offset(w - i, h / 2), Offset(w - k - i * .4, h - i), Offset(k + i * .4, h - i), Offset(i, h / 2)]);
        canvas.drawPath(ticket(1.6 * u), _line(2.3));
        canvas.drawPath(ticket(6 * u), _line(.8));
        _glyph(canvas, Ph.target, 11, Offset(c.dx - 24 * u, 15 * u));
        _at(canvas, _tp('QUEST', _sans(6.6, spacing: 2.2)), Offset(c.dx + 6 * u, 15.5 * u));
        _at(canvas, _fit(e.label, (s) => _serif(s, italic: false), 15, 9.5, w - 2 * k - 6 * u), c + Offset(0, 2 * u));
        _at(canvas, _tp(date, _mono(6.6)), Offset(c.dx, h - 15 * u));
      case MileSource.collection:
        final rad = size.width / 2 - 1.6 * u;
        // A scalloped edge, like a wax seal's.
        final edge = Path();
        const bumps = 30;
        for (var i = 0; i <= 360; i++) {
          final a = i * math.pi / 180;
          final rr = rad - 1.6 * u - 1.6 * u * math.cos(bumps * a);
          final o = c + Offset(math.cos(a) * rr, math.sin(a) * rr);
          i == 0 ? edge.moveTo(o.dx, o.dy) : edge.lineTo(o.dx, o.dy);
        }
        canvas.drawPath(edge..close(), _line(1.7));
        canvas.drawCircle(c, rad - 7 * u, _line(1));
        canvas.drawCircle(c, rad - 22 * u, _line(.8));
        _arc(canvas, c, rad - 14.5 * u, 'SET COMPLETE', 7.6, top: true, spacing: 1.8, maxSweep: math.pi * .95);
        _arc(canvas, c, rad - 14.5 * u, date, 7, top: false, spacing: 1.2, maxSweep: math.pi * .7);
        _glyph(canvas, Ph.sealCheck, 12, c + Offset(0, -12 * u));
        _at(canvas, _fit(e.label, (s) => _serif(s), 13, 8.5, 2 * (rad - 26 * u), lines: 2), c + Offset(0, 5 * u));
      case MileSource.season:
        final rad = size.width / 2 - 1.6 * u;
        final ray = _line(1.2)..strokeCap = StrokeCap.round;
        for (var i = 0; i < 36; i++) {
          final a = i * math.pi / 18;
          final long = i.isEven;
          canvas.drawLine(c + Offset(math.cos(a), math.sin(a)) * (rad * .8), c + Offset(math.cos(a), math.sin(a)) * (rad * (long ? .99 : .9)), ray);
        }
        canvas.drawCircle(c, rad * .74, _line(2));
        canvas.drawCircle(c, rad * .66, _line(.8));
        final inner = 2 * rad * .56;
        // One line if it fits at a fair size, else two smaller ones.
        final title = _fits(e.label, (s) => _serif(s), 13, 9.5, inner) ?? _fit(e.label, (s) => _serif(s), 11, 8, inner, lines: 2);
        _at(canvas, _tp('SEASON', _sans(6, spacing: 2)), c + Offset(0, -20 * u));
        _at(canvas, title, c);
        _at(canvas, _tp(date, _mono(6.2)), c + Offset(0, 20 * u));
    }

    // Foil: the whole strike re-inked in a metal gradient.
    if (foil != null) canvas.drawRect(r.inflate(6 * u), Paint()..shader = foil!.createShader(r)..blendMode = BlendMode.srcIn);

    // Wear: one edge pressed lighter, and specks where the ink didn't take.
    final rng = _Rng(_hash(e.key));
    final t = rng.next() * 2 * math.pi;
    canvas.drawRect(
      r.inflate(6 * u),
      Paint()
        ..blendMode = BlendMode.dstOut
        ..shader = LinearGradient(
          begin: Alignment(math.cos(t), math.sin(t)),
          end: Alignment(-math.cos(t), -math.sin(t)),
          colors: [Colors.black.withValues(alpha: .42), Colors.black.withValues(alpha: 0)],
          stops: const [0, .55],
        ).createShader(r),
    );
    final specks = (size.width * size.height / (95 * u * u)).round();
    final erase = Paint()..blendMode = BlendMode.dstOut;
    for (var i = 0; i < specks; i++) {
      final o = Offset(rng.next() * size.width, rng.next() * size.height);
      final big = rng.next() > .93;
      canvas.drawCircle(o, (big ? 1.6 + rng.next() * 1.4 : .35 + rng.next() * .8) * u, erase..color = Colors.black.withValues(alpha: big ? .35 : .5 + rng.next() * .45));
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_StampPainter o) => o.e.key != e.key || o.ink != ink || o.u != u || o.foil != foil || o.glow != glow || o.e.gilded != e.gilded;
}

/// The stamp coming down: from above the page, a quick press, a settle.
class _Land extends StatefulWidget {
  final Duration delay;
  final Widget child;
  const _Land({required this.delay, required this.child});
  @override
  State<_Land> createState() => _LandState();
}

class _LandState extends State<_Land> with SingleTickerProviderStateMixin {
  static const _strike = Duration(milliseconds: 460);
  late final AnimationController _c = AnimationController(vsync: this, duration: widget.delay + _strike)..forward();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final start = widget.delay.inMicroseconds / _c.duration!.inMicroseconds;
    return AnimatedBuilder(
      animation: _c,
      child: widget.child,
      builder: (context, child) {
        final t = ((_c.value - start) / (1 - start)).clamp(0.0, 1.0);
        // Down fast (0 → .45), a squash on the paper, then settle.
        final down = Curves.easeInCubic.transform((t / .45).clamp(0.0, 1.0));
        final settle = Curves.easeOutBack.transform(((t - .45) / .55).clamp(0.0, 1.0));
        final scale = t < .45 ? 1.7 - .76 * down : .94 + .06 * settle;
        return Opacity(opacity: (t / .3).clamp(0.0, 1.0), child: Transform.scale(scale: scale, child: child));
      },
    );
  }
}

// ── the paper ───────────────────────────────────────────────────────────────
/// The fine engraved lines under a passport page: a rosette of waves in faint
/// amber, the way banknotes and passports guard their paper.
class Guilloche extends StatelessWidget {
  final Widget child;
  final Alignment centre;
  final double strength;
  const Guilloche({super.key, required this.child, this.centre = const Alignment(.9, -.9), this.strength = 1});
  @override
  Widget build(BuildContext context) => CustomPaint(painter: _GuillochePainter(context.bd.accent, context.bd.dark, centre, strength), child: child);
}

class _GuillochePainter extends CustomPainter {
  final Color accent;
  final bool dark;
  final Alignment centre;
  final double strength;
  const _GuillochePainter(this.accent, this.dark, this.centre, this.strength);
  @override
  void paint(Canvas canvas, Size size) {
    final c = centre.alongSize(size);
    final reach = size.longestSide * 1.05;
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = .6
      ..color = accent.withValues(alpha: (dark ? .075 : .11) * strength);
    for (var k = 0; k < 16; k++) {
      final base = reach * (.18 + k * .052);
      final path = Path();
      for (var i = 0; i <= 720; i++) {
        final a = i * math.pi / 360;
        final rr = base + base * .055 * math.sin(12 * a + k * .55) + base * .02 * math.sin(31 * a);
        final o = c + Offset(math.cos(a) * rr, math.sin(a) * rr);
        i == 0 ? path.moveTo(o.dx, o.dy) : path.lineTo(o.dx, o.dy);
      }
      canvas.drawPath(path, p);
    }
  }

  @override
  bool shouldRepaint(_GuillochePainter o) => o.accent != accent || o.dark != dark || o.centre != centre || o.strength != strength;
}

/// A passport page: opaque (so it shares as a picture), a soft amber glow in one
/// corner and the engraved lines across it.
class StampPaper extends StatelessWidget {
  final Widget child;
  final EdgeInsets padding;
  const StampPaper({super.key, required this.child, this.padding = const EdgeInsets.fromLTRB(18, 16, 18, 14)});
  @override
  Widget build(BuildContext context) {
    final bd = context.bd;
    return ClipRRect(
      borderRadius: BorderRadius.circular(rTile),
      child: ColoredBox(
        color: bd.sheet,
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: RadialGradient(center: const Alignment(-1, -1), radius: 1.3, colors: [bd.accent.withValues(alpha: bd.dark ? .13 : .10), bd.accent.withValues(alpha: 0)]),
            border: Border.all(color: bd.glassBorder),
            borderRadius: BorderRadius.circular(rTile),
          ),
          child: Guilloche(child: Padding(padding: padding, child: child)),
        ),
      ),
    );
  }
}

// ── a page of stamps ────────────────────────────────────────────────────────
/// A visa page: a few stamps scattered across it in the order they were struck
/// (the newest on top), with the period and a page number. [land] brings the
/// newest one down as the page opens.
class StampPage extends StatelessWidget {
  final String title;
  final List<MileEvent> stamps; // any order; laid out oldest first
  final int? pageNo;
  final bool land;
  final String? footnote;
  final void Function(MileEvent)? onTap;
  final String empty;
  const StampPage({super.key, required this.title, required this.stamps, this.pageNo, this.land = false, this.footnote, this.onTap, this.empty = 'Your first stamp comes with your first log — a drink or a dry night.'});

  @override
  Widget build(BuildContext context) {
    final bd = context.bd;
    final ordered = [...stamps]..sort((a, b) => a.date.compareTo(b.date));
    final miles = stamps.fold<int>(0, (a, e) => a + e.miles);
    return StampPaper(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Text('VISAS', style: T.rawSans(9, bd.faint, weight: FontWeight.w600, spacing: 2.4)),
          const Spacer(),
          Flexible(child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: T.rawSerif(18, bd.ink, italic: true))),
        ]),
        const SizedBox(height: 8),
        Container(height: .8, color: bd.line),
        const SizedBox(height: 10),
        if (ordered.isEmpty)
          Padding(padding: const EdgeInsets.symmetric(vertical: 30), child: Text(empty, textAlign: TextAlign.center, style: T.rawSerif(15, bd.muted, italic: true, height: 1.4)))
        else
          _Scatter(stamps: ordered, land: land, onTap: onTap),
        const SizedBox(height: 8),
        Row(children: [
          Text(
            footnote ?? (ordered.isEmpty ? '' : '${ordered.length} ${ordered.length == 1 ? 'stamp' : 'stamps'} · +$miles miles'),
            style: T.rawSans(10.5, bd.faint, weight: FontWeight.w500, spacing: .3),
          ),
          const Spacer(),
          if (pageNo != null) Text('— ${pageNo.toString().padLeft(2, '0')} —', style: T.rawMono(10, bd.faint, spacing: 1)),
        ]),
      ]),
    );
  }
}

class _Scatter extends StatelessWidget {
  final List<MileEvent> stamps;
  final bool land;
  final void Function(MileEvent)? onTap;
  const _Scatter({required this.stamps, required this.land, this.onTap});
  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final w = box.maxWidth;
        final cols = w >= 520 ? 3 : 2;
        final cellW = w / cols;
        final size = math.min(108.0, cellW / 1.45);
        final rowH = size * 1.1;
        final rows = (stamps.length / cols).ceil();
        final children = <Widget>[];
        for (var i = 0; i < stamps.length; i++) {
          final e = stamps[i];
          final row = i ~/ cols, col = i % cols;
          final ext = PassportStamp.extent(e.source, size);
          final rng = _Rng(_hash(e.key) ^ 0x5bd1e995);
          // A loose grid: every other row nudged across, and each stamp a little off.
          final dx = (rng.next() - .5) * cellW * .14 + (row.isOdd ? cellW * .06 : -cellW * .04);
          final dy = (rng.next() - .5) * size * .12;
          final left = (col * cellW + (cellW - ext.width) / 2 + dx).clamp(-6.0, w - ext.width + 6);
          children.add(Positioned(
            left: left,
            top: row * rowH + (rowH - ext.height) / 2 + dy + size * .08,
            child: PassportStamp(
              e,
              size: size,
              landAfter: land && i == stamps.length - 1 ? const Duration(milliseconds: 380) : null,
              onTap: onTap == null ? null : () => onTap!(e),
            ),
          ));
        }
        return SizedBox(height: rows * rowH + size * .2, child: Stack(clipBehavior: Clip.none, children: children));
      });
}

// ── one stamp, up close ─────────────────────────────────────────────────────
Future<void> showStamp(BuildContext context, MileEvent e) => showBdSheet<void>(
      context,
      builder: (sheet) {
        final bd = sheet.bd;
        return Column(children: [
          const SizedBox(height: S.l),
          SizedBox(
            height: PassportStamp.extent(e.source, 176).height + 24,
            child: Center(child: PassportStamp(e, size: 176, tilt: false, landAfter: const Duration(milliseconds: 160))),
          ),
          const SizedBox(height: S.l),
          Text(mileLine(e), textAlign: TextAlign.center, style: T.serif(bd, size: 26, height: 1.15)),
          const SizedBox(height: S.s),
          Text('${formatDayLongYear(e.date)} · +${e.miles} miles', textAlign: TextAlign.center, style: T.bodyMuted(bd)),
          if (e.gilded) ...[
            const SizedBox(height: S.s),
            Text('Gilded — about one first taste in six comes out in foil.', textAlign: TextAlign.center, style: T.caption(bd, color: bd.accentText)),
          ],
          const SizedBox(height: S.xl),
        ]);
      },
    );

// ── the stamp book ──────────────────────────────────────────────────────────
/// Every stamp, a page per month (a busy month runs onto more pages), oldest
/// first like a real passport. Opens on [month] ('YYYY-MM' or 'YYYY') or the latest.
Future<void> showStampBook(BuildContext context, List<MileEvent> ledger, {String? month}) =>
    Navigator.of(context).push(MaterialPageRoute(fullscreenDialog: true, builder: (_) => StampBook(ledger: ledger, month: month)));

/// The pages of the book: (period title, stamps) in order.
List<(String, String, List<MileEvent>)> stampBookPages(List<MileEvent> ledger, {int perPage = 8}) {
  final byMonth = <String, List<MileEvent>>{};
  for (final e in ledger) {
    byMonth.putIfAbsent(e.date.substring(0, 7), () => []).add(e);
  }
  final months = byMonth.keys.toList()..sort();
  final pages = <(String, String, List<MileEvent>)>[];
  for (final m in months) {
    final list = byMonth[m]!..sort((a, b) => a.date.compareTo(b.date));
    final d = parseKey('$m-01');
    final title = '${monthNames[d.month - 1]} ${d.year}';
    for (var i = 0; i < list.length; i += perPage) {
      pages.add((m, title, list.sublist(i, math.min(i + perPage, list.length))));
    }
  }
  return pages;
}

class StampBook extends StatefulWidget {
  final List<MileEvent> ledger;
  final String? month;
  const StampBook({super.key, required this.ledger, this.month});
  @override
  State<StampBook> createState() => _StampBookState();
}

class _StampBookState extends State<StampBook> {
  late final List<(String, String, List<MileEvent>)> _pages = stampBookPages(widget.ledger);
  late final int _start = _startPage();
  late final PageController _pc = PageController(initialPage: _start);
  late int _at = _start;

  int _startPage() {
    if (_pages.isEmpty) return 0;
    final m = widget.month;
    if (m != null) {
      final last = _pages.lastIndexWhere((p) => p.$1.startsWith(m));
      if (last >= 0) return last;
    }
    return _pages.length - 1;
  }

  @override
  void dispose() {
    _pc.dispose();
    super.dispose();
  }

  void _go(int i) {
    if (i < 0 || i >= _pages.length) return;
    if (context.reduceMotion) {
      _pc.jumpToPage(i);
    } else {
      _pc.animateToPage(i, duration: const Duration(milliseconds: 420), curve: Curves.easeInOutCubic);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bd = context.bd;
    final still = context.reduceMotion;
    return SubPage(
      title: 'Stamp book',
      scroll: false,
      actions: [IconBtn(Ph.listBullets, tooltip: 'Every stamp as a list', onTap: () => showBdSheet<void>(context, title: 'Every stamp', builder: (_) => MilesLedger(widget.ledger)))],
      child: _pages.isEmpty
          ? Padding(
              padding: const EdgeInsets.all(S.gutter),
              child: StampPage(title: 'Page one', stamps: const [], pageNo: 1),
            )
          : Column(children: [
              Expanded(
                child: PageView.builder(
                  controller: _pc,
                  itemCount: _pages.length,
                  onPageChanged: (i) => setState(() => _at = i),
                  itemBuilder: (context, i) {
                    final (_, title, stamps) = _pages[i];
                    final page = SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(S.gutter, S.s, S.gutter, S.xl),
                      child: StampPage(title: title, stamps: stamps, pageNo: i + 1, land: i == _start, onTap: (e) => showStamp(context, e)),
                    );
                    if (still) return page;
                    // Turning a page: it swings on the spine and dims as it goes.
                    return AnimatedBuilder(
                      animation: _pc,
                      child: page,
                      builder: (context, child) {
                        final pos = _pc.hasClients && _pc.position.haveDimensions ? (_pc.page ?? _start.toDouble()) : _start.toDouble();
                        final d = (i - pos).clamp(-1.0, 1.0);
                        return Opacity(
                          opacity: 1 - d.abs() * .5,
                          child: Transform(
                            alignment: d < 0 ? Alignment.centerRight : Alignment.centerLeft,
                            transform: Matrix4.identity()
                              ..setEntry(3, 2, .0011)
                              ..rotateY(d * -.55),
                            child: child,
                          ),
                        );
                      },
                    );
                  },
                ),
              ),
              SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(S.l, 0, S.l, S.s),
                  child: Row(children: [
                    IconBtn(Ph.arrowLeft, tooltip: 'Page before', onTap: _at > 0 ? () => _go(_at - 1) : null),
                    Expanded(
                      child: Text(
                        'Page ${_at + 1} of ${_pages.length} · ${_pages[_at].$2}',
                        textAlign: TextAlign.center,
                        style: T.sans(bd, size: 13, color: bd.muted).copyWith(fontFeatures: T.tnum),
                      ),
                    ),
                    IconBtn(Ph.arrowRight, tooltip: 'Page after', onTap: _at < _pages.length - 1 ? () => _go(_at + 1) : null),
                  ]),
                ),
              ),
            ]),
    );
  }
}
