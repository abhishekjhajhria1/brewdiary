// The taste passport's pages, drawn: the data page at the front (your photo slot,
// name, rank and miles, the machine-readable strip at the foot), the palate page,
// and the paper they're printed on. The stamps themselves are in stamps.dart.
// Used by the full passport (screens/taste_card.dart), the share poster and the
// calendar's month and year cards.
import 'package:flutter/material.dart';

import 'package:brewdiary_core/date.dart';
import 'package:brewdiary_core/derive.dart';
import 'package:brewdiary_core/game.dart';
import '../theme.dart';
import 'common.dart';
import 'game.dart' show RankEmblem;
import 'stamps.dart' show StampPaper;

// ── the look: brewdiary's own ───────────────────────────────────────────────
// Dark glass, one amber accent, the mosaic. Stamps are amber, told apart by their
// shape (a dry night's is the quieter muted ink). Every surface is opaque
// underneath, so a page shared as a picture looks the same as on the screen.

const kindWords = {
  'cocktail': 'Cocktails',
  'beer': 'Beer',
  'wine': 'Wine',
  'spirit': 'Spirits',
  'coffee': 'Coffee',
  'tea': 'Tea',
  'soft': 'Soft drinks',
  'other': 'Something else',
};

TextStyle _sans(double size, Color color, {FontWeight weight = FontWeight.w700, double spacing = 1}) =>
    TextStyle(fontFamily: T.sansFamily, fontFamilyFallback: T.fallback, fontSize: size, color: color, fontWeight: weight, letterSpacing: spacing, height: 1.15);
TextStyle _serif(double size, Color color, {bool italic = false, double height = 1.1}) =>
    TextStyle(fontFamily: T.serifFamily, fontSize: size, color: color, fontStyle: italic ? FontStyle.italic : FontStyle.normal, height: height);

// ── the surface ─────────────────────────────────────────────────────────────
/// A passport page in the app's own material: a deep glass card with a soft amber
/// glow in one corner and a faint mosaic in the other. Opaque, so it shares well.
class PassportPaper extends StatelessWidget {
  final Widget child;
  final EdgeInsets padding;
  final double radius;
  final bool glow;
  const PassportPaper({super.key, required this.child, this.padding = const EdgeInsets.all(S.l), this.radius = rTile, this.glow = true});
  @override
  Widget build(BuildContext context) {
    final bd = context.bd;
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: CustomPaint(
        painter: _PageGround(bd, glow),
        child: Container(
          padding: padding,
          decoration: BoxDecoration(border: Border.all(color: bd.glassBorder, width: 1), borderRadius: BorderRadius.circular(radius)),
          child: child,
        ),
      ),
    );
  }
}

class _PageGround extends CustomPainter {
  final BD bd;
  final bool glow;
  const _PageGround(this.bd, this.glow);
  @override
  void paint(Canvas canvas, Size size) {
    final r = Offset.zero & size;
    canvas.drawRect(r, Paint()..color = bd.sheet);
    canvas.drawRect(r, Paint()..color = bd.glass);
    if (glow) {
      canvas.drawRect(
        r,
        Paint()
          ..shader = RadialGradient(
            center: const Alignment(-1, -1),
            radius: 1.25,
            colors: [bd.accent.withValues(alpha: bd.dark ? .16 : .12), bd.accent.withValues(alpha: 0)],
          ).createShader(r),
      );
    }
    // A faint mosaic in the far corner — the diary's own pattern.
    const cell = 7.0, gap = 2.5, cols = 6, rows = 4;
    final ox = size.width - cols * (cell + gap) - 14, oy = size.height - rows * (cell + gap) - 14;
    for (var c = 0; c < cols; c++) {
      for (var row = 0; row < rows; row++) {
        final level = ((c * 7 + row * 3) % 5) / 4;
        canvas.drawRRect(
          RRect.fromRectAndRadius(Rect.fromLTWH(ox + c * (cell + gap), oy + row * (cell + gap), cell, cell), const Radius.circular(1.6)),
          Paint()..color = bd.accent.withValues(alpha: .03 + level * .07),
        );
      }
    }
  }

  @override
  bool shouldRepaint(_PageGround old) => old.bd != bd || old.glow != glow;
}

/// The passport's data page: a photo slot with your initials and the rank seal
/// over its corner, your name, rank, miles and the month you started, and the
/// machine-readable strip at the foot — the way a real passport opens. A sheen of
/// light crosses it once as it opens (not with reduce motion on).
class PassportIdCard extends StatelessWidget {
  final PassportGame game;
  final String? name;
  final String? since; // the diary's first day key
  final int places;
  final int dryNights;
  const PassportIdCard({super.key, required this.game, this.name, this.since, this.places = 0, this.dryNights = 0});

  @override
  Widget build(BuildContext context) {
    final bd = context.bd;
    final g = game;
    final who = (name ?? '').trim();
    final parts = who.split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    final initials = parts.take(2).map((p) => p.characters.first.toUpperCase()).join();
    final start = since == null ? null : parseKey(since!);
    Widget field(String label, Widget value) => Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          Text(label.toUpperCase(), style: _sans(8, bd.faint, weight: FontWeight.w600, spacing: 1.6)),
          const SizedBox(height: 3),
          value,
        ]);
    final card = StampPaper(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Text('TASTE PASSPORT', style: _sans(10, bd.accentText, weight: FontWeight.w600, spacing: 2.6)),
          const Spacer(),
          Text('brewdiary', style: _serif(15, bd.muted, italic: true)),
        ]),
        const SizedBox(height: 14),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _Photo(initials: initials, rank: g.rank.index),
          const SizedBox(width: 22),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              field('Name', Text(who.isEmpty ? 'Your passport' : who, maxLines: 1, overflow: TextOverflow.ellipsis, style: _serif(26, bd.ink, height: 1.05))),
              const SizedBox(height: 10),
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(flex: 3, child: field('Rank', Text(g.rank.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: _serif(18, bd.accentText, italic: true)))),
                const SizedBox(width: 8),
                Expanded(flex: 2, child: field('Miles', CountUp(g.miles, style: _serif(18, bd.ink).copyWith(fontFeatures: T.tnum)))),
              ]),
              const SizedBox(height: 10),
              field('Since', Text(start == null ? 'a fresh passport' : '${monthNames[start.month - 1]} ${start.year}', style: _serif(17, bd.ink))),
            ]),
          ),
        ]),
        const SizedBox(height: 16),
        MrzStrip(passportMrz(name: who, rank: g.rank.title, miles: g.miles, tastes: g.families, places: places, dryNights: dryNights, since: since)),
      ]),
    );
    return _Sheen(child: card);
  }
}

/// The photo slot: your initials on fine engraved lines, the rank seal on the corner.
class _Photo extends StatelessWidget {
  final String initials;
  final int rank;
  const _Photo({required this.initials, required this.rank});
  @override
  Widget build(BuildContext context) {
    final bd = context.bd;
    return SizedBox(
      width: 84,
      height: 104,
      child: Stack(clipBehavior: Clip.none, children: [
        Positioned.fill(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: CustomPaint(
              painter: _Hatch(bd.accent.withValues(alpha: bd.dark ? .10 : .14)),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: bd.accent.withValues(alpha: bd.dark ? .07 : .06),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: bd.lineStrong),
                ),
                child: Center(child: Text(initials.isEmpty ? '·' : initials, style: _serif(40, bd.accentText))),
              ),
            ),
          ),
        ),
        Positioned(
          right: -16,
          bottom: -14,
          child: Container(
            decoration: BoxDecoration(shape: BoxShape.circle, color: bd.sheet),
            padding: const EdgeInsets.all(2),
            child: RankEmblem(rank, size: 42),
          ),
        ),
      ]),
    );
  }
}

class _Hatch extends CustomPainter {
  final Color color;
  const _Hatch(this.color);
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = color
      ..strokeWidth = .7;
    for (var x = -size.height; x < size.width; x += 5) {
      canvas.drawLine(Offset(x, size.height), Offset(x + size.height, 0), p);
    }
  }

  @override
  bool shouldRepaint(_Hatch o) => o.color != color;
}

/// A band of light crossing the card once, like tilting a laminated page.
class _Sheen extends StatefulWidget {
  final Widget child;
  const _Sheen({required this.child});
  @override
  State<_Sheen> createState() => _SheenState();
}

class _SheenState extends State<_Sheen> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1700));
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (!context.reduceMotion) _c.forward();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bd = context.bd;
    return AnimatedBuilder(
      animation: _c,
      child: widget.child,
      builder: (context, child) {
        final t = Curves.easeInOutCubic.transform(((_c.value - .15) / .85).clamp(0.0, 1.0));
        if (t <= 0 || t >= 1) return child!;
        return CustomPaint(foregroundPainter: _SheenPainter(t, bd.dark ? Colors.white.withValues(alpha: .09) : bd.accent.withValues(alpha: .16)), child: child);
      },
    );
  }
}

class _SheenPainter extends CustomPainter {
  final double t;
  final Color color;
  const _SheenPainter(this.t, this.color);
  @override
  void paint(Canvas canvas, Size size) {
    final r = Offset.zero & size;
    final x = -.5 + 2 * t;
    canvas.clipRRect(RRect.fromRectAndRadius(r, const Radius.circular(rTile)));
    canvas.drawRect(
      r,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment(-1 + x * 2, -1),
          end: Alignment(x * 2, 1),
          colors: [color.withValues(alpha: 0), color, color.withValues(alpha: 0)],
          stops: const [.35, .5, .65],
        ).createShader(r),
    );
  }

  @override
  bool shouldRepaint(_SheenPainter o) => o.t != t || o.color != color;
}

/// The two lines of the machine-readable zone, 40 characters each: name, then
/// rank, miles, tastes and — where given — places, dry nights and the month you began. Letters a
/// strip can't print (any script but A–Z) fall back to TRAVELLER.
(String, String) passportMrz({String? name, required String rank, required int miles, required int tastes, int? places, int? dryNights, String? since}) {
  String clean(String s) => s.toUpperCase().replaceAll(RegExp('[^A-Z0-9]+'), '<').replaceAll(RegExp('^<+|<+\$'), '');
  String pad(String s) => s.length >= 40 ? s.substring(0, 40) : s.padRight(40, '<');
  final parts = (name ?? '').trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
  var surname = parts.isEmpty ? '' : clean(parts.last);
  var given = parts.length > 1 ? clean(parts.sublist(0, parts.length - 1).join(' ')) : '';
  if (surname.isEmpty) {
    surname = 'TRAVELLER';
    given = '';
  }
  final yymm = since == null || since.length < 7 ? '' : '${since.substring(2, 4)}${since.substring(5, 7)}';
  return (
    pad('P<BWD$surname<<$given'),
    pad('${clean(rank)}<<${miles.toString().padLeft(5, '0')}M<${tastes}T<${places == null ? '' : '${places}P<'}${dryNights == null ? '' : '${dryNights}D<'}$yymm'),
  );
}

/// The machine-readable strip, in mono on a faint band.
class MrzStrip extends StatelessWidget {
  final (String, String) lines;
  const MrzStrip(this.lines, {super.key});
  @override
  Widget build(BuildContext context) {
    final bd = context.bd;
    return ExcludeSemantics(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 10),
        decoration: BoxDecoration(color: bd.ink.withValues(alpha: bd.dark ? .05 : .045), borderRadius: BorderRadius.circular(6)),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text('${lines.$1}\n${lines.$2}', style: T.rawMono(12, bd.muted, spacing: 1.2, height: 1.5)),
        ),
      ),
    );
  }
}

/// The lines of the identity page: the taste profile, the palate, and what the
/// person has told us (loves, avoid, sweetness, diet, allergies).
List<(String key, String label, String value)> tasteLines(TasteProfile p, {List<PalateNote> notes = const [], List<String> loves = const [], List<String> avoid = const [], String? sweetness, List<String> diet = const [], List<String> allergies = const []}) {
  final into = <String>[];
  for (final x in [...loves, ...p.favourites]) {
    if (!into.any((y) => y.toLowerCase() == x.toLowerCase())) into.add(x);
  }
  return [
    if (into.isNotEmpty) ('into', 'Into', into.take(6).join(', ')),
    if (notes.isNotEmpty) ('palate', 'Palate', notes.take(3).map((n) => n.note).join(' · ')),
    if (p.kinds.isNotEmpty) ('usually', 'Usually', p.kinds.map((k) => kindWords[k.name] ?? k.name).join(' · ')),
    if (sweetness != null) ('sweet', 'Sweetness', switch (sweetness) { 'dry' => 'dry — not sweet', 'sweet' => 'on the sweet side', _ => 'balanced' }),
    if (avoid.isNotEmpty) ('avoid', 'Rather not', avoid.join(', ')),
    if (diet.isNotEmpty) ('diet', 'Diet', diet.join(', ')),
    if (allergies.isNotEmpty) ('allergies', 'Allergic to', allergies.join(', ')),
    if (p.moods.isNotEmpty) ('mood', 'In the mood for', p.moods.join(', ')),
    if (p.noAlcoholShare >= .4) ('free', 'Often', 'alcohol-free — happy with a good non-alcoholic pour'),
  ];
}

/// The palate page: what you lean towards, as amber bars that brighten with
/// strength — the mosaic's own scale.
class PassportPalate extends StatelessWidget {
  final List<PalateNote> notes;
  final String? sweetness;
  final List<String> avoid;
  const PassportPalate({super.key, required this.notes, this.sweetness, this.avoid = const []});

  @override
  Widget build(BuildContext context) {
    final bd = context.bd;
    final lean = notes.where((n) => n.share >= .99).map((n) => n.note).toList();
    final top = (lean.isEmpty && notes.isNotEmpty ? [notes.first.note] : lean).take(3).toList();
    return PassportPaper(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Text('PALATE', style: _sans(8.5, bd.faint, spacing: 2.2, weight: FontWeight.w600)),
          const Spacer(),
          Text('brewdiary', style: _serif(14, bd.accentText, italic: true)),
        ]),
        const SizedBox(height: 16),
        if (notes.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 28),
            child: Text('Log a few drinks and your palate draws itself here — smoky, citrus, creamy, whatever you lean towards.', textAlign: TextAlign.center, style: _serif(15, bd.muted, italic: true, height: 1.4)),
          )
        else ...[
          Text.rich(
            TextSpan(children: [
              const TextSpan(text: 'Leans '),
              for (var i = 0; i < top.length; i++) ...[
                if (i > 0) TextSpan(text: i == top.length - 1 ? ' and ' : ', '),
                TextSpan(text: top[i], style: TextStyle(color: bd.accentText, fontStyle: FontStyle.italic)),
              ],
              const TextSpan(text: '.'),
            ]),
            style: _serif(28, bd.ink, height: 1.15),
          ),
          const SizedBox(height: 18),
          for (var i = 0; i < notes.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Row(children: [
                SizedBox(width: 74, child: Text(notes[i].note, style: _sans(13, bd.ink, weight: FontWeight.w500, spacing: .2))),
                Expanded(
                  child: LayoutBuilder(
                    builder: (_, c) => Stack(children: [
                      Container(height: 8, decoration: BoxDecoration(color: bd.line, borderRadius: BorderRadius.circular(4))),
                      Container(
                        height: 8,
                        width: c.maxWidth * notes[i].share.clamp(.06, 1.0),
                        decoration: BoxDecoration(
                          color: bd.accent.withValues(alpha: .35 + .65 * notes[i].share),
                          borderRadius: BorderRadius.circular(4),
                          boxShadow: notes[i].share >= .99 ? [BoxShadow(color: bd.accent.withValues(alpha: .45), blurRadius: 10)] : null,
                        ),
                      ),
                    ]),
                  ),
                ),
              ]),
            ),
        ],
        if (sweetness != null || avoid.isNotEmpty) ...[
          const SizedBox(height: 4),
          Container(height: .8, color: bd.line),
          const SizedBox(height: 12),
          Wrap(spacing: 8, runSpacing: 8, children: [
            if (sweetness != null) _Pill(switch (sweetness) { 'dry' => 'Dry — not sweet', 'sweet' => 'On the sweet side', _ => 'Balanced sweetness' }),
            if (avoid.isNotEmpty) _Pill('Rather not: ${avoid.join(', ')}', strong: true),
          ]),
        ],
        const SizedBox(height: 12),
        Text('From what you log — each drink counts once a night.', style: _sans(10, bd.faint, weight: FontWeight.w500, spacing: .2)),
      ]),
    );
  }
}

class _Pill extends StatelessWidget {
  final String text;
  final bool strong;
  const _Pill(this.text, {this.strong = false});
  @override
  Widget build(BuildContext context) {
    final bd = context.bd;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: strong ? bd.accent.withValues(alpha: .14) : bd.glass,
        borderRadius: BorderRadius.circular(rCtl),
        border: Border.all(color: strong ? bd.accent.withValues(alpha: .45) : bd.line),
      ),
      child: Text(text, style: _sans(12, strong ? bd.accentText : bd.ink, weight: FontWeight.w500, spacing: .1)),
    );
  }
}

/// The month's first and last day keys.
(String, String) monthRange(int year, int month0) => (toKey(DateTime(year, month0 + 1, 1)), toKey(DateTime(year, month0 + 2, 0)));
