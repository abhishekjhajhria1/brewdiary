// Shared building blocks — the house components. Every interactive element here
// meets a 44pt minimum touch target, gives press feedback within a frame, and has
// a disabled state. Surfaces are glass WITHOUT drop shadows (see theme.dart).
import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/material.dart';

import 'icons.dart';
import 'theme.dart';
import 'motion.dart';

export 'icons.dart';
export 'motion.dart';
export 'tab_bar.dart';


/// Height of the floating tab bar (bar + its margins), excluding the safe area.
const kTabBarSpace = 56.0 + S.m;

// ── keyboard ─────────────────────────────────────────────────────────────────
/// The on-screen keyboard's height, published once above the navigator. (Scaffolds
/// resize for the keyboard and so report zero viewInsets to their body; this keeps
/// the real value reachable.) Depend on [isUp] to rebuild only when it opens or
/// closes, [insetOf] for the height itself.
class KeyboardScope extends InheritedModel<bool> {
  final double inset;
  const KeyboardScope({super.key, required this.inset, required super.child});

  static bool isUp(BuildContext context) =>
      (InheritedModel.inheritFrom<KeyboardScope>(context, aspect: true)?.inset ?? MediaQuery.viewInsetsOf(context).bottom) > 0;

  static double insetOf(BuildContext context) =>
      InheritedModel.inheritFrom<KeyboardScope>(context, aspect: false)?.inset ?? MediaQuery.viewInsetsOf(context).bottom;

  @override
  bool updateShouldNotify(KeyboardScope oldWidget) => oldWidget.inset != inset;

  @override
  bool updateShouldNotifyDependent(KeyboardScope oldWidget, Set<bool> dependencies) =>
      (dependencies.contains(true) && (oldWidget.inset > 0) != (inset > 0)) || (dependencies.contains(false) && oldWidget.inset != inset);
}

// ── background ───────────────────────────────────────────────────────────────
/// The vibrant ambient layer — four soft drink-hued blobs over the base.
class Ambient extends StatelessWidget {
  final Widget child;
  const Ambient({super.key, required this.child});

  @override
  Widget build(BuildContext context) => CustomPaint(painter: _AmbientPainter(context.bd), child: child);
}

class _AmbientPainter extends CustomPainter {
  final BD bd;
  _AmbientPainter(this.bd);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = bd.base);
    // (x%, y%, radiusX%, radiusY%) from the CSS radial-gradients.
    const blobs = [(0.12, 0.08, 0.60, 0.50), (0.92, 0.14, 0.55, 0.45), (0.78, 0.92, 0.60, 0.55), (0.18, 0.88, 0.55, 0.50)];
    for (var i = 0; i < 4; i++) {
      final b = blobs[i];
      final center = Offset(size.width * b.$1, size.height * b.$2);
      final r = math.max(size.width * b.$3, size.height * b.$4 * .6);
      final paint = Paint()
        ..shader = RadialGradient(colors: [bd.ambient[i], bd.ambient[i].withValues(alpha: 0)], stops: const [0, .7])
            .createShader(Rect.fromCircle(center: center, radius: r));
      canvas.drawCircle(center, r, paint);
    }
  }

  @override
  bool shouldRepaint(_AmbientPainter old) => old.bd != bd;
}

// ── blur ─────────────────────────────────────────────────────────────────────
/// Backdrop blur, in one place so both apps frost alike. Strengths are kept modest:
/// the cost of a blur grows with its radius, and past ~16 the eye can't tell.
abstract final class Blur {
  /// The top bar and the tab bar — chrome that content scrolls under.
  static const chrome = 16.0;

  /// Sheets.
  static const sheet = 20.0;

  /// Off on devices that struggle (a switch in Settings). Surfaces then use their
  /// firm fill instead, so text over them stays readable.
  static final setting = ValueNotifier<bool>(true);
  static bool get on => setting.value;
}

/// A real backdrop blur behind [builder]'s surface, clipped to [radius]. The blur is
/// grouped with its siblings under the nearest [BackdropGroup] (the shells set one),
/// so the top bar and the tab bar cost one backdrop read, not two. [builder] is told
/// whether the blur is on, so it can pick a firmer fill when it's off.
class GlassBlur extends StatelessWidget {
  final double sigma;
  final BorderRadius radius;
  final Widget Function(BuildContext context, bool blurred) builder;
  const GlassBlur({super.key, required this.sigma, required this.radius, required this.builder});

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
        valueListenable: Blur.setting,
        builder: (context, on, _) => ClipRRect(
          borderRadius: radius,
          child: BackdropFilter.grouped(enabled: on, filter: ImageFilter.blur(sigmaX: sigma, sigmaY: sigma), child: builder(context, on)),
        ),
      );
}

// ── surfaces ─────────────────────────────────────────────────────────────────
/// The glass surface. A soft top-lit fill + one hairline — no drop shadow (a
/// translucent card would show its own shadow through itself). `blur` adds a real
/// backdrop blur; reserve it for chrome that content scrolls under.
class Glass extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry? padding;
  final double radius;
  final bool strong;
  final bool blur;
  final VoidCallback? onTap;
  final EdgeInsetsGeometry? margin;
  final String? semanticLabel;
  const Glass({super.key, required this.child, this.padding, this.radius = rTile, this.strong = false, this.blur = false, this.onTap, this.margin, this.semanticLabel});

  @override
  Widget build(BuildContext context) {
    final bd = context.bd;
    Widget box = DecoratedBox(
      decoration: BoxDecoration(
        color: strong ? bd.glassStrong : null,
        gradient: strong ? null : LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [bd.glassTop, bd.glass], stops: const [0, .6]),
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: bd.glassBorder, width: .8),
      ),
      child: padding == null ? child : Padding(padding: padding!, child: child),
    );
    if (blur) {
      final inner = box;
      box = GlassBlur(sigma: Blur.chrome, radius: BorderRadius.circular(radius), builder: (_, _) => inner);
    }
    if (onTap != null) {
      // A card opens something: the page that slides in is the answer, so no tick,
      // and a big surface sinks less than a button.
      box = Semantics(button: true, label: semanticLabel, child: Pressable(onTap: onTap!, haptic: false, scale: .985, child: box));
    }
    return margin == null ? box : Padding(padding: margin!, child: box);
  }
}

// ── type ─────────────────────────────────────────────────────────────────────
/// Micro-caption (uppercase, tracked). For stat captions and field labels only.
class Label extends StatelessWidget {
  final String text;
  final Color? color;
  final TextAlign? align;
  const Label(this.text, {super.key, this.color, this.align});
  @override
  Widget build(BuildContext context) => Text(text.toUpperCase(), style: T.label(context.bd, color: color), textAlign: align);
}

/// A section title — small spaced capitals like the website — with an optional action on the right.
class SectionHeader extends StatelessWidget {
  final String title;
  final String? action;
  final VoidCallback? onAction;
  final Widget? trailing;
  final EdgeInsetsGeometry padding;
  const SectionHeader(this.title, {super.key, this.action, this.onAction, this.trailing, this.padding = const EdgeInsets.only(top: S.section, bottom: S.m)});
  @override
  Widget build(BuildContext context) {
    final bd = context.bd;
    return Padding(
      padding: padding,
      child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
        Expanded(child: Semantics(header: true, label: title, excludeSemantics: true, child: Text(title.toUpperCase(), style: T.section(bd)))),
        ?trailing,
        if (action != null) TextAction(action!, accent: true, onTap: onAction),
      ]),
    );
  }
}

// ── controls ─────────────────────────────────────────────────────────────────
/// A quick-pick chip — tap to fill a field. 36pt tall, 44pt hit area.
class BdChip extends StatelessWidget {
  final String text;
  final bool active;
  final VoidCallback onTap;
  final IconData? icon;
  const BdChip(this.text, {super.key, this.active = false, required this.onTap, this.icon});
  @override
  Widget build(BuildContext context) {
    final bd = context.bd;
    return Semantics(
      button: true,
      selected: active,
      child: Pressable(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: S.tap),
          child: Center(
            widthFactor: 1,
            child: AnimatedContainer(
              duration: Motion.fast,
              constraints: const BoxConstraints(minHeight: 36),
              padding: const EdgeInsets.symmetric(horizontal: 14),
              decoration: BoxDecoration(
                color: active ? bd.ink : bd.glass,
                borderRadius: BorderRadius.circular(rCtl),
                border: Border.all(color: active ? bd.ink : bd.lineStrong, width: .8),
              ),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                if (icon != null) ...[Icon(icon, size: 16, color: active ? bd.base : bd.muted), const SizedBox(width: 6)],
                Text(text, style: T.sans(bd, size: 14, color: active ? bd.base : bd.ink, weight: active ? FontWeight.w500 : FontWeight.w400)),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

/// A reason chip ("great vibe", "looked after us") — turns into a check once sent.
class GlassChip extends StatelessWidget {
  final String text;
  final bool done;
  final VoidCallback? onTap;
  const GlassChip(this.text, {super.key, this.done = false, this.onTap});
  @override
  Widget build(BuildContext context) => BdChip(text, active: done, icon: done ? Ph.check : null, onTap: done ? () {} : (onTap ?? () {}));
}

/// A segmented control: two to five mutually exclusive choices on one line.
/// `compact` (32pt, sized to its labels) fits a top bar; otherwise it fills the
/// width at 40pt. The hit area is always 44pt tall.
class Segmented<V> extends StatelessWidget {
  final List<(V, String)> options;
  final V value;
  final ValueChanged<V> onChanged;
  final bool compact;
  const Segmented({super.key, required this.options, required this.value, required this.onChanged, this.compact = false});

  @override
  Widget build(BuildContext context) {
    final bd = context.bd;
    final index = options.indexWhere((o) => o.$1 == value);
    // Full width: one ink thumb that slides to the choice (the labels sit over it).
    // Compact (sized to its labels): each segment fills in place.
    final slides = !compact && options.length > 1 && index >= 0;
    Widget segment((V, String) o) {
      final selected = o.$1 == value;
      return Semantics(
        button: true,
        selected: selected,
        label: o.$2,
        excludeSemantics: true,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () {
            if (selected) return;
            Haptics.tick();
            onChanged(o.$1);
          },
          child: AnimatedContainer(
            duration: Motion.fast,
            curve: Motion.curve,
            padding: EdgeInsets.symmetric(horizontal: compact ? 12 : 6),
            alignment: Alignment.center,
            // The website's tabs: spaced capitals; the chosen one filled in ink.
            decoration: BoxDecoration(
              color: selected && !slides ? bd.ink : Colors.transparent,
              borderRadius: BorderRadius.circular(rCtl - 4),
            ),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: AnimatedDefaultTextStyle(
                duration: Motion.fast,
                style: T.sans(bd, size: 11, spacing: 11 * .14, weight: FontWeight.w500, color: selected ? bd.base : bd.faint),
                child: Text(o.$2.toUpperCase(), maxLines: 1),
              ),
            ),
          ),
        ),
      );
    }

    final row = Row(mainAxisSize: compact ? MainAxisSize.min : MainAxisSize.max, children: [
      for (final o in options) compact ? segment(o) : Expanded(child: segment(o)),
    ]);
    return SizedBox(
      height: compact ? S.tap : 50,
      child: Center(
        child: Container(
          height: compact ? 34 : 46,
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [bd.glassTop, bd.glass]),
            borderRadius: BorderRadius.circular(rCtl),
            border: Border.all(color: bd.glassBorder, width: .8),
          ),
          child: !slides
              ? row
              : Stack(children: [
                  AnimatedAlign(
                    duration: context.reduceMotion ? Duration.zero : Motion.slow,
                    curve: Easing.emphasizedDecelerate,
                    alignment: Alignment(-1 + 2 * index / (options.length - 1), 0),
                    child: FractionallySizedBox(
                      widthFactor: 1 / options.length,
                      heightFactor: 1,
                      child: DecoratedBox(decoration: BoxDecoration(color: bd.ink, borderRadius: BorderRadius.circular(rCtl - 4))),
                    ),
                  ),
                  row,
                ]),
        ),
      ),
    );
  }
}

enum BtnKind { primary, accent, secondary, quiet }

/// The one button. Primary = ink fill, accent = amber, secondary = glass, quiet = text.
class BdButton extends StatelessWidget {
  final String text;
  final VoidCallback? onTap;
  final BtnKind kind;
  final bool busy;
  final double height;
  final IconData? icon;
  final bool expand;
  const BdButton(this.text, {super.key, this.onTap, this.kind = BtnKind.primary, this.busy = false, this.height = 52, this.icon, this.expand = true});

  @override
  Widget build(BuildContext context) {
    final bd = context.bd;
    final enabled = onTap != null && !busy;
    final (bg, fg, border) = switch (kind) {
      BtnKind.primary => (bd.ink, bd.base, null),
      BtnKind.accent => (bd.accent, bd.accentContrast, null),
      BtnKind.secondary => (bd.glass, bd.ink, bd.lineStrong),
      BtnKind.quiet => (Colors.transparent, bd.muted, null),
    };
    return Semantics(
      button: true,
      enabled: enabled,
      label: text,
      excludeSemantics: true,
      child: Pressable(
        onTap: onTap ?? () {},
        enabled: enabled,
        child: AnimatedOpacity(
          duration: Motion.fast,
          opacity: onTap == null ? .38 : 1,
          child: Container(
            height: math.max(height, S.tap),
            width: expand ? double.infinity : null,
            padding: const EdgeInsets.symmetric(horizontal: 18),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(rCtl),
              border: border == null ? null : Border.all(color: border, width: .8),
            ),
            // The label and the spinner cross-fade; a new label (Log → Logged) slides up.
            child: AnimatedSwitcher(
              duration: context.reduceMotion ? Duration.zero : Motion.med,
              switchInCurve: Easing.emphasizedDecelerate,
              transitionBuilder: (c, a) => FadeTransition(
                opacity: a,
                child: SlideTransition(position: Tween(begin: const Offset(0, .35), end: Offset.zero).animate(a), child: c),
              ),
              child: busy
                  ? SizedBox(key: const ValueKey('busy'), width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: fg))
                  : Row(key: ValueKey('$text$icon'), mainAxisSize: MainAxisSize.min, children: [
                      if (icon != null) ...[Icon(icon, size: 18, color: fg), const SizedBox(width: 8)],
                      Flexible(child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: T.sans(bd, size: 15, weight: FontWeight.w600, color: fg))),
                    ]),
            ),
          ),
        ),
      ),
    );
  }
}

/// Primary ink button (kept name for existing call sites). `uppercase` is ignored —
/// sentence-case labels read better on a phone.
class InkButton extends StatelessWidget {
  final String text;
  final VoidCallback? onTap;
  final bool busy;
  final double height;
  final bool uppercase;
  final IconData? icon;
  const InkButton(this.text, {super.key, this.onTap, this.busy = false, this.height = 52, this.uppercase = false, this.icon});
  @override
  Widget build(BuildContext context) => BdButton(text, onTap: onTap, busy: busy, height: height, icon: icon);
}

/// Secondary (glass, hairline) button.
class LineButton extends StatelessWidget {
  final String text;
  final VoidCallback? onTap;
  final double height;
  final IconData? icon;
  const LineButton(this.text, {super.key, this.onTap, this.height = 48, this.icon});
  @override
  Widget build(BuildContext context) => BdButton(text, onTap: onTap, kind: BtnKind.secondary, height: height, icon: icon);
}

/// Amber pill (compact CTA).
class AccentPill extends StatelessWidget {
  final String text;
  final VoidCallback onTap;
  final IconData? icon;
  const AccentPill(this.text, {super.key, required this.onTap, this.icon});
  @override
  Widget build(BuildContext context) {
    final bd = context.bd;
    return Semantics(
      button: true,
      child: Pressable(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: S.tap),
          child: Center(
            widthFactor: 1,
            child: Container(
              height: 34,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              decoration: BoxDecoration(color: bd.accent, borderRadius: BorderRadius.circular(999)),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                if (icon != null) ...[Icon(icon, size: 16, color: bd.accentContrast), const SizedBox(width: 6)],
                Text(text.toUpperCase(), style: T.sans(bd, size: 11.5, weight: FontWeight.w600, spacing: 11.5 * .16, color: bd.accentContrast)),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

/// A text action ("Accept", "Remove") with a full 44pt hit area.
class TextAction extends StatelessWidget {
  final String text;
  final VoidCallback? onTap;
  final bool accent;
  final bool faint;
  final double size;
  final IconData? icon;
  const TextAction(this.text, {super.key, this.onTap, this.accent = false, this.faint = false, this.size = 14, this.icon});
  @override
  Widget build(BuildContext context) {
    final bd = context.bd;
    final color = onTap == null ? bd.faint.withValues(alpha: .6) : (accent ? bd.accentText : (faint ? bd.faint : bd.muted));
    return Semantics(
      button: true,
      enabled: onTap != null,
      child: Pressable(
        onTap: onTap ?? () {},
        enabled: onTap != null,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: S.tap, minWidth: S.tap),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              if (icon != null) ...[Icon(icon, size: size + 3, color: color), const SizedBox(width: 6)],
              Text(text, style: T.sans(bd, size: size, color: color, weight: accent ? FontWeight.w600 : FontWeight.w500)),
            ]),
          ),
        ),
      ),
    );
  }
}

/// A 44pt icon button, optionally on a glass disc.
class IconBtn extends StatelessWidget {
  final IconData icon;
  final VoidCallback? onTap;
  final String tooltip;
  final bool glass;
  final Color? color;
  final double size;
  const IconBtn(this.icon, {super.key, required this.onTap, required this.tooltip, this.glass = false, this.color, this.size = 22});
  @override
  Widget build(BuildContext context) {
    final bd = context.bd;
    final c = color ?? (onTap == null ? bd.faint.withValues(alpha: .5) : bd.ink);
    return Tooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        label: tooltip,
        excludeSemantics: true,
        child: Pressable(
          onTap: onTap ?? () {},
          enabled: onTap != null,
          child: SizedBox(
            width: S.tap,
            height: S.tap,
            child: Center(
              child: glass
                  ? Container(
                      width: 38,
                      height: 38,
                      decoration: BoxDecoration(color: bd.glass, shape: BoxShape.circle, border: Border.all(color: bd.glassBorder, width: .8)),
                      child: Icon(icon, size: size - 2, color: c),
                    )
                  : Icon(icon, size: size, color: c),
            ),
          ),
        ),
      ),
    );
  }
}

/// A 44pt tappable frame around a custom face (with tooltip + semantics).
class IconBtnFrame extends StatelessWidget {
  final Widget child;
  final VoidCallback onTap;
  final String tooltip;
  const IconBtnFrame({super.key, required this.child, required this.onTap, required this.tooltip});
  @override
  Widget build(BuildContext context) => Tooltip(
        message: tooltip,
        child: Semantics(
          button: true,
          label: tooltip,
          excludeSemantics: true,
          child: Pressable(onTap: onTap, child: SizedBox(width: S.tap, height: S.tap, child: Center(child: child))),
        ),
      );
}

/// The on/off switch (iOS proportions, house colours).
class BdToggle extends StatelessWidget {
  final bool on;
  final ValueChanged<bool> onChanged;
  final String? label;
  const BdToggle({super.key, required this.on, required this.onChanged, this.label});
  @override
  Widget build(BuildContext context) {
    final bd = context.bd;
    return Semantics(
      toggled: on,
      button: true,
      label: label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          Haptics.tick();
          onChanged(!on);
        },
        child: SizedBox(
          height: S.tap,
          child: Center(
            child: AnimatedContainer(
              duration: Motion.med,
              width: 50,
              height: 30,
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(color: on ? bd.accent : bd.ink.withValues(alpha: bd.dark ? .16 : .12), borderRadius: BorderRadius.circular(999)),
              child: AnimatedAlign(
                duration: Motion.med,
                curve: Motion.curve,
                alignment: on ? Alignment.centerRight : Alignment.centerLeft,
                child: Container(
                  width: 24,
                  height: 24,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    shape: BoxShape.circle,
                    boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: .18), blurRadius: 3, offset: const Offset(0, 1))],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A settings row: title + hint on the left, a control on the right.
class SettingRow extends StatelessWidget {
  final String title;
  final String? hint;
  final Widget trailing;
  const SettingRow({super.key, required this.title, this.hint, required this.trailing});
  @override
  Widget build(BuildContext context) {
    final bd = context.bd;
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 56),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              Text(title, style: T.row(bd)),
              if (hint != null) Padding(padding: const EdgeInsets.only(top: 3), child: Text(hint!, style: T.caption(bd))),
            ]),
          ),
          const SizedBox(width: S.m),
          trailing,
        ]),
      ),
    );
  }
}

// ── grouped lists (settings-style) ───────────────────────────────────────────
/// A glass group of rows with inset hairlines between them.
class Group extends StatelessWidget {
  final List<Widget> children;
  final String? footer;
  const Group({super.key, required this.children, this.footer});
  @override
  Widget build(BuildContext context) {
    final bd = context.bd;
    final rows = children.where((w) => w is! SizedBox || (w.width != 0 || w.height != 0)).toList();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Glass(
        padding: const EdgeInsets.symmetric(horizontal: S.l),
        child: Column(children: [
          for (var i = 0; i < rows.length; i++) ...[
            if (i > 0) Divider(height: 1, thickness: .8, color: bd.line),
            rows[i],
          ],
        ]),
      ),
      if (footer != null) Padding(padding: const EdgeInsets.fromLTRB(S.l, S.s, S.l, 0), child: Text(footer!, style: T.caption(bd))),
    ]);
  }
}

/// One row in a Group: leading icon, title/subtitle, trailing widget or chevron.
class GroupTile extends StatelessWidget {
  final IconData? icon;
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool chevron;
  final bool destructive;
  const GroupTile({super.key, this.icon, required this.title, this.subtitle, this.trailing, this.onTap, this.chevron = false, this.destructive = false});
  @override
  Widget build(BuildContext context) {
    final bd = context.bd;
    final color = destructive ? bd.accentText : bd.ink;
    final row = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 54),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(children: [
          if (icon != null) ...[Icon(icon, size: 21, color: destructive ? bd.accentText : bd.muted), const SizedBox(width: 14)],
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              Text(title, style: T.row(bd, color: color)),
              if (subtitle != null) Padding(padding: const EdgeInsets.only(top: 2), child: Text(subtitle!, style: T.caption(bd))),
            ]),
          ),
          if (trailing != null) ...[const SizedBox(width: S.s), trailing!],
          if (chevron) ...[const SizedBox(width: 4), Icon(Ph.caretRight, size: 16, color: bd.faint)],
        ]),
      ),
    );
    return onTap == null ? row : Semantics(button: true, child: Pressable(onTap: onTap!, haptic: false, scale: .985, child: row));
  }
}

// ── fields ───────────────────────────────────────────────────────────────────
/// Underlined text field (the web's form idiom), label above, error below.
class LineField extends StatelessWidget {
  final TextEditingController controller;
  final String? hint;
  final String? label;
  final String? error;
  final bool italic;
  final double size;
  final bool autofocus;
  final bool obscure;
  final TextInputType? keyboard;
  final TextInputAction? action;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final FocusNode? focusNode;
  final int maxLines;
  final TextCapitalization caps;
  final int? maxLength;
  final List<String>? autofill;
  const LineField({
    super.key,
    required this.controller,
    this.hint,
    this.label,
    this.error,
    this.italic = false,
    this.size = 16,
    this.autofocus = false,
    this.obscure = false,
    this.keyboard,
    this.action,
    this.onChanged,
    this.onSubmitted,
    this.focusNode,
    this.maxLines = 1,
    this.caps = TextCapitalization.sentences,
    this.maxLength,
    this.autofill,
  });
  @override
  Widget build(BuildContext context) {
    final bd = context.bd;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      if (label != null) Padding(padding: const EdgeInsets.only(bottom: 6), child: Label(label!)),
      TextField(
        controller: controller,
        focusNode: focusNode,
        autofocus: autofocus,
        obscureText: obscure,
        keyboardType: keyboard,
        textInputAction: action,
        onChanged: onChanged,
        onSubmitted: onSubmitted,
        maxLines: maxLines,
        maxLength: maxLength,
        textCapitalization: caps,
        autofillHints: autofill,
        style: T.sans(bd, size: size).copyWith(fontStyle: italic ? FontStyle.italic : FontStyle.normal),
        decoration: InputDecoration(
          isDense: true,
          counterText: '',
          hintText: hint,
          hintStyle: T.sans(bd, size: size, color: bd.faint),
          contentPadding: const EdgeInsets.only(bottom: 10, top: 8),
          enabledBorder: UnderlineInputBorder(borderSide: BorderSide(color: error != null ? bd.accentText : bd.lineStrong)),
          focusedBorder: UnderlineInputBorder(borderSide: BorderSide(color: error != null ? bd.accentText : bd.ink, width: 1.4)),
        ),
      ),
      if (error != null) ErrorLine(error!, padding: const EdgeInsets.only(top: 6), style: T.sans(bd, size: 13, color: bd.accentText)),
    ]);
  }
}

/// Filled glass input (48pt), for search and boxed fields.
class GlassField extends StatelessWidget {
  final TextEditingController controller;
  final String? hint;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final TextInputType? keyboard;
  final TextInputAction? action;
  final int maxLines;
  final bool autofocus;
  final TextCapitalization caps;
  final int? maxLength;
  final IconData? icon;
  const GlassField({super.key, required this.controller, this.hint, this.onChanged, this.onSubmitted, this.keyboard, this.action, this.maxLines = 1, this.autofocus = false, this.caps = TextCapitalization.sentences, this.maxLength, this.icon});
  @override
  Widget build(BuildContext context) {
    final bd = context.bd;
    return Container(
      constraints: const BoxConstraints(minHeight: 48),
      decoration: BoxDecoration(color: bd.glass, borderRadius: BorderRadius.circular(rCtl), border: Border.all(color: bd.lineStrong, width: .8)),
      padding: EdgeInsets.only(left: icon != null ? 12 : 16, right: 12),
      child: Row(crossAxisAlignment: maxLines > 1 ? CrossAxisAlignment.start : CrossAxisAlignment.center, children: [
        if (icon != null) Padding(padding: EdgeInsets.only(right: 8, top: maxLines > 1 ? 14 : 0), child: Icon(icon, size: 19, color: bd.faint)),
        Expanded(
          child: TextField(
            controller: controller,
            onChanged: onChanged,
            onSubmitted: onSubmitted,
            keyboardType: keyboard,
            textInputAction: action,
            maxLines: maxLines,
            minLines: 1,
            autofocus: autofocus,
            textCapitalization: caps,
            maxLength: maxLength,
            style: T.body(bd),
            decoration: InputDecoration(border: InputBorder.none, isDense: true, counterText: '', hintText: hint, hintStyle: T.sans(bd, color: bd.faint), contentPadding: const EdgeInsets.symmetric(vertical: 13)),
          ),
        ),
      ]),
    );
  }
}

// ── page furniture ───────────────────────────────────────────────────────────
/// Large page title with an optional quiet caption on the right.
class PageHeader extends StatelessWidget {
  final String title;
  final String? trailing;
  final double size;
  const PageHeader(this.title, {super.key, this.trailing, this.size = 40});
  @override
  Widget build(BuildContext context) {
    final bd = context.bd;
    return Padding(
      padding: const EdgeInsets.only(bottom: S.xl),
      child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
        Expanded(child: Semantics(header: true, child: Text(title, style: T.serif(bd, size: size), maxLines: 1, overflow: TextOverflow.ellipsis))),
        if (trailing != null) Padding(padding: const EdgeInsets.only(bottom: 6), child: Text(trailing!, style: T.caption(bd))),
      ]),
    );
  }
}

/// A pulsing placeholder in the final shape while data loads.
class Skeleton extends StatefulWidget {
  final double height;
  final double radius;
  const Skeleton({super.key, this.height = 80, this.radius = rTile});
  @override
  State<Skeleton> createState() => _SkeletonState();
}

class _SkeletonState extends State<Skeleton> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100), value: .6);
  late final _pulse = Tween(begin: .5, end: 1.0).animate(CurvedAnimation(parent: _c, curve: Curves.easeInOut));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (context.reduceMotion) {
      _c.stop();
    } else if (!_c.isAnimating) {
      _c.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bd = context.bd;
    return FadeTransition(
      opacity: _pulse,
      child: Container(
        height: widget.height,
        decoration: BoxDecoration(color: bd.glass, borderRadius: BorderRadius.circular(widget.radius), border: Border.all(color: bd.glassBorder, width: .8)),
      ),
    );
  }
}

/// Composed empty state: a glass card with a small glyph, a muted line that says how
/// to fill it, and an optional secondary action — an empty list reads as an
/// invitation, not as "none". The same in both apps.
class EmptyNote extends StatelessWidget {
  final String text;
  final IconData? icon;
  final String? action;
  final VoidCallback? onAction;
  const EmptyNote(this.text, {super.key, this.icon, this.action, this.onAction});
  @override
  Widget build(BuildContext context) {
    final bd = context.bd;
    return Glass(
      padding: const EdgeInsets.symmetric(vertical: S.xl, horizontal: S.l),
      child: Column(children: [
        Container(
          width: 48,
          height: 48,
          decoration: BoxDecoration(shape: BoxShape.circle, color: bd.accent.withValues(alpha: .12)),
          child: Icon(icon ?? Ph.sparkle, size: 22, color: bd.accentText),
        ),
        const SizedBox(height: S.m),
        Text(text, textAlign: TextAlign.center, style: T.sans(bd, size: 14.5, color: bd.muted, height: 1.55)),
        if (action != null) ...[const SizedBox(height: S.m), BdButton(action!, kind: BtnKind.secondary, expand: false, height: 40, onTap: onAction)],
      ]),
    );
  }
}

/// A room's header: a line of what this room is, then its actions as buttons —
/// the first one primary.
class RoomIntro extends StatelessWidget {
  final String text;
  final List<Widget> actions;
  const RoomIntro(this.text, {super.key, required this.actions});
  @override
  Widget build(BuildContext context) {
    final bd = context.bd;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(text, style: T.sans(bd, size: 14.5, color: bd.muted, height: 1.5)),
      if (actions.isNotEmpty) ...[
        const SizedBox(height: S.m),
        Row(children: [
          for (var i = 0; i < actions.length; i++) ...[
            if (i > 0) const SizedBox(width: S.s),
            Expanded(child: actions[i]),
          ],
        ]),
      ],
    ]);
  }
}

/// A room action for [RoomIntro]: the first is filled, the rest outlined.
class RoomAction extends StatelessWidget {
  final String label;
  final IconData icon;
  final VoidCallback onTap;
  final bool primary;
  const RoomAction(this.label, {super.key, required this.icon, required this.onTap, this.primary = false});
  @override
  Widget build(BuildContext context) => BdButton(label, icon: icon, kind: primary ? BtnKind.primary : BtnKind.secondary, height: 44, onTap: onTap);
}

/// A hairline-divided list (no card).
class Hairlines extends StatelessWidget {
  final List<Widget> children;
  const Hairlines({super.key, required this.children});
  @override
  Widget build(BuildContext context) {
    final bd = context.bd;
    return Column(children: [
      for (var i = 0; i < children.length; i++) ...[
        if (i > 0) Divider(height: 1, thickness: .8, color: bd.line),
        children[i],
      ],
    ]);
  }
}

/// Round initial avatar.
class Initial extends StatelessWidget {
  final String letter;
  final double size;
  final Color? color;
  const Initial(this.letter, {super.key, this.size = 48, this.color});
  @override
  Widget build(BuildContext context) {
    final bd = context.bd;
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: bd.glassTop, shape: BoxShape.circle, border: Border.all(color: bd.glassBorder, width: .8)),
      child: Text(letter, style: T.serif(bd, size: size * .42, color: color)),
    );
  }
}

// ── menu marks ───────────────────────────────────────────────────────────────
/// India's menu mark: a square with a dot, green for veg, brown for non-veg, and a
/// word for screen readers. The same mark on the guest's menu, the bar's order pad
/// and the website (src/components/menu/MenuView.tsx — the light colours are its).
/// In the dark theme the same hues are lifted so the mark still reads at 3:1.
class DietMark extends StatelessWidget {
  final String diet;
  const DietMark(this.diet, {super.key});

  static Color colorFor(String diet, BD bd) => switch (diet) {
        'veg' || 'vegan' => bd.dark ? const Color(0xFF8CC7A4) : const Color(0xFF2E7650),
        'egg' => bd.dark ? const Color(0xFFD8C08E) : const Color(0xFF9A7A2A),
        _ => bd.dark ? const Color(0xFFD9997F) : const Color(0xFF8B3A2A),
      };

  @override
  Widget build(BuildContext context) {
    final color = colorFor(diet, context.bd);
    return Semantics(
      label: switch (diet) { 'veg' => 'vegetarian', 'vegan' => 'vegan', 'egg' => 'contains egg', _ => 'non-vegetarian' },
      child: Container(
        width: 14,
        height: 14,
        decoration: BoxDecoration(border: Border.all(color: color, width: 1.4), borderRadius: BorderRadius.circular(2)),
        alignment: Alignment.center,
        child: Container(width: 6, height: 6, decoration: BoxDecoration(color: color, shape: diet == 'non_veg' ? BoxShape.rectangle : BoxShape.circle)),
      ),
    );
  }
}

// ── sheets, toasts, confirmations ────────────────────────────────────────────
/// Bottom sheet in the house style. It rides ABOVE the keyboard (the whole sheet
/// lifts, so the primary button is never hidden), scrolls when tall, and dismisses
/// the keyboard on drag. Pass `title` for a standard header with a close button.
///
/// It returns once the sheet has fully gone — after its closing animation, not at the
/// pop — so a caller that disposes the sheet's text controllers afterwards never pulls
/// them out from under a field that's still animating (and, if it had focus, still
/// rebuilding).
Future<R?> showBdSheet<R>(BuildContext context, {required WidgetBuilder builder, bool scroll = true, String? title}) async {
  final navigator = Navigator.of(context);
  final l10n = MaterialLocalizations.of(context);
  final route = ModalBottomSheetRoute<R>(
    capturedThemes: InheritedTheme.capture(from: context, to: navigator.context),
    isScrollControlled: true,
    useSafeArea: true,
    // On a foldable or tablet the sheet stays phone-width, centred.
    constraints: const BoxConstraints(maxWidth: 600),
    backgroundColor: Colors.transparent,
    modalBarrierColor: context.bd.scrim,
    // Quick in with a soft landing, quicker out: the sheet arrives, it doesn't drift.
    sheetAnimationStyle: context.reduceMotion
        ? AnimationStyle.noAnimation
        : const AnimationStyle(
            duration: Duration(milliseconds: 280),
            reverseDuration: Duration(milliseconds: 200),
            curve: Easing.emphasizedDecelerate,
            reverseCurve: Curves.easeOutCubic,
          ),
    barrierLabel: l10n.scrimLabel,
    barrierOnTapHint: l10n.scrimOnTapHint(l10n.bottomSheetLabel),
    builder: (_) => _BdSheet(builder: builder, scroll: scroll, title: title),
  );
  final result = await navigator.push(route);
  await route.completed;
  return result;
}

/// The sheet's frame. Its body is built ONCE and kept: only the frame follows the
/// keyboard as it slides, so a tall form isn't rebuilt on every frame of the
/// keyboard's animation (it was, and typing in a sheet stuttered for it).
class _BdSheet extends StatefulWidget {
  final WidgetBuilder builder;
  final bool scroll;
  final String? title;
  const _BdSheet({required this.builder, required this.scroll, this.title});
  @override
  State<_BdSheet> createState() => _BdSheetState();
}

class _BdSheetState extends State<_BdSheet> {
  late final Widget _body = Builder(builder: widget.builder);

  @override
  Widget build(BuildContext context) {
    final bd = context.bd;
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    final size = MediaQuery.sizeOf(context);
    final pad = MediaQuery.paddingOf(context);
    final title = widget.title;
    return Padding(
      padding: EdgeInsets.only(bottom: keyboard),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: (size.height - keyboard - pad.top - 12).clamp(200, double.infinity)),
        child: GlassBlur(
          sigma: Blur.sheet,
          radius: const BorderRadius.vertical(top: Radius.circular(rSheet)),
          builder: (context, blurred) => DecoratedBox(
            decoration: BoxDecoration(color: blurred ? bd.glassStrong : bd.sheet, border: Border(top: BorderSide(color: bd.glassBorder, width: .8))),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Center(
                child: Padding(
                  padding: const EdgeInsets.only(top: 10, bottom: 6),
                  child: Container(width: 36, height: 5, decoration: BoxDecoration(color: bd.lineStrong, borderRadius: BorderRadius.circular(99))),
                ),
              ),
              if (title != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(S.gutter, 4, 8, 4),
                  child: Row(children: [
                    Expanded(child: Text(title, style: T.title(bd))),
                    IconBtn(Ph.x, tooltip: 'Close', onTap: () => Navigator.of(context).maybePop()),
                  ]),
                ),
              Flexible(
                child: widget.scroll
                    ? SingleChildScrollView(
                        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                        padding: EdgeInsets.fromLTRB(S.gutter, title == null ? 8 : 4, S.gutter, S.xxl + (keyboard > 0 ? 0 : pad.bottom)),
                        child: _body,
                      )
                    : _body,
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

OverlayEntry? _toastEntry;

/// What a toast is saying. A success or a failure carries a mark and its haptic;
/// plain news stays quiet.
enum ToastTone { plain, success, error }

/// Brief, non-blocking feedback. It rides the ROOT overlay, so it shows above
/// sheets too; it floats clear of the tab bar (or the keyboard) and is announced
/// to screen readers. A new toast replaces the one on screen. Plain news never
/// takes a tap (it floats over whatever is under it); with an [action] ("Undo") it
/// stays a little longer, the action can be tapped, and a flick down sends it away.
void toast(BuildContext context, String message, {ToastTone tone = ToastTone.plain, String? action, VoidCallback? onAction}) {
  final overlay = Overlay.maybeOf(context, rootOverlay: true);
  if (overlay == null) return;
  switch (tone) {
    case ToastTone.success:
      Haptics.success();
    case ToastTone.error:
      Haptics.error();
    case ToastTone.plain:
      break;
  }
  _toastEntry?.remove();
  late final OverlayEntry entry;
  entry = OverlayEntry(
    builder: (_) => _Toast(
      message: message,
      tone: tone,
      action: action,
      onAction: onAction,
      onDone: () {
        if (_toastEntry != entry) return;
        entry.remove();
        _toastEntry = null;
      },
    ),
  );
  _toastEntry = entry;
  overlay.insert(entry);
}

class _Toast extends StatefulWidget {
  final String message;
  final ToastTone tone;
  final String? action;
  final VoidCallback? onAction;
  final VoidCallback onDone;
  const _Toast({required this.message, required this.tone, this.action, this.onAction, required this.onDone});
  @override
  State<_Toast> createState() => _ToastState();
}

class _ToastState extends State<_Toast> with SingleTickerProviderStateMixin {
  static const _in = 220, _out = 200;
  late final int _hold = widget.action != null ? 4600 : 2400;

  // One controller for the whole life (in · hold · out), so tests can settle it.
  late final AnimationController _c = AnimationController(vsync: this, duration: Duration(milliseconds: _in + _hold + _out));
  late final Animation<double> _v = TweenSequence<double>([
    TweenSequenceItem(tween: Tween(begin: 0.0, end: 1.0).chain(CurveTween(curve: Easing.emphasizedDecelerate)), weight: _in.toDouble()),
    TweenSequenceItem(tween: ConstantTween(1.0), weight: _hold.toDouble()),
    TweenSequenceItem(tween: Tween(begin: 1.0, end: 0.0).chain(CurveTween(curve: Curves.easeInCubic)), weight: _out.toDouble()),
  ]).animate(_c);
  double _drag = 0;

  double get _outStart => (_in + _hold) / (_in + _hold + _out);

  @override
  void initState() {
    super.initState();
    _c.forward().whenComplete(widget.onDone);
  }

  /// Skip ahead to the fade-out (an action was taken, or a flick sent it away).
  void _dismiss() {
    // Setting the value cancels the running forward (whose completion would have
    // removed the toast), so the fade-out carries that duty itself.
    if (_c.value < _outStart) _c.value = _outStart;
    _c.forward().whenComplete(widget.onDone);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bd = context.bd;
    final mq = MediaQuery.of(context);
    final keyboard = mq.viewInsets.bottom;
    final bottom = keyboard > 0 ? keyboard + S.m : mq.padding.bottom + kTabBarSpace + S.m;
    final ink = bd.dark ? const Color(0xFF14110E) : const Color(0xFFF7F4FA);
    final mark = switch (widget.tone) {
      ToastTone.success => (PhFill.checkCircle, bd.dark ? const Color(0xFF9A6418) : const Color(0xFFE6A64B)),
      ToastTone.error => (Ph.warningCircle, bd.dark ? const Color(0xFFB0402D) : const Color(0xFFE8907F)),
      ToastTone.plain => null,
    };
    final card = Container(
      constraints: const BoxConstraints(minHeight: S.tap),
      padding: EdgeInsets.fromLTRB(mark == null ? S.l : S.m, S.s + 2, widget.action == null ? S.l : S.xs, S.s + 2),
      decoration: BoxDecoration(color: bd.dark ? const Color(0xFFF0EBE2) : const Color(0xFF1C1822), borderRadius: BorderRadius.circular(rCtl)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        if (mark != null) ...[Icon(mark.$1, size: 20, color: mark.$2), const SizedBox(width: S.s)],
        Flexible(
          child: Text(
            widget.message,
            textAlign: mark == null && widget.action == null ? TextAlign.center : TextAlign.start,
            style: T.sans(bd, size: 14, weight: FontWeight.w500, height: 1.35, color: ink),
          ),
        ),
        if (widget.action != null) ...[
          const SizedBox(width: S.xs),
          Semantics(
            button: true,
            label: widget.action,
            excludeSemantics: true,
            child: Pressable(
              onTap: () {
                widget.onAction?.call();
                _dismiss();
              },
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: S.tap, minWidth: S.tap),
                child: Center(
                  widthFactor: 1,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: S.m),
                    child: Text(widget.action!, style: T.sans(bd, size: 14, weight: FontWeight.w700, color: bd.dark ? const Color(0xFF93570F) : const Color(0xFFE6A64B))),
                  ),
                ),
              ),
            ),
          ),
        ],
      ]),
    );
    return Positioned(
      left: S.gutter,
      right: S.gutter,
      bottom: bottom,
      child: AnimatedBuilder(
        animation: _v,
        builder: (context, child) => Opacity(
          opacity: _v.value.clamp(0.0, 1.0),
          child: Transform.translate(offset: Offset(0, (1 - _v.value) * 16 + _drag), child: child),
        ),
        child: Center(
          child: Semantics(
            liveRegion: true,
            child: Material(
              type: MaterialType.transparency,
              // A flick down sends it away; only an action toast takes taps at all.
              child: GestureDetector(
                behavior: HitTestBehavior.deferToChild,
                onVerticalDragUpdate: (d) => setState(() => _drag = math.max(0, _drag + d.delta.dy)),
                onVerticalDragEnd: (d) {
                  if (_drag > 24 || (d.primaryVelocity ?? 0) > 300) {
                    _dismiss();
                  } else {
                    setState(() => _drag = 0);
                  }
                },
                child: widget.action == null ? IgnorePointer(child: card) : card,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Run a call to the server from a tap, and never fail silently: a failure (thrown,
/// or a sentence handed back, the way the data layer reports refusals) is said in
/// a toast with an error buzz, and [done] is said on success. Returns whether it
/// went through.
Future<bool> attempt(BuildContext context, Future<Object?> Function() call, {String? done}) async {
  try {
    final r = await call();
    if (r is String && r.isNotEmpty) {
      if (context.mounted) toast(context, r, tone: ToastTone.error);
      return false;
    }
    if (done != null && context.mounted) toast(context, done, tone: ToastTone.success);
    return true;
  } catch (e) {
    debugPrint('[brewdiary] action failed: $e');
    if (context.mounted) toast(context, "That didn't go through — check your connection and try again.", tone: ToastTone.error);
    return false;
  }
}

/// One choice in an action sheet.
class SheetAction {
  final String label;
  final IconData? icon;
  final VoidCallback onTap;
  final bool destructive;
  const SheetAction(this.label, {this.icon, required this.onTap, this.destructive = false});
}

/// An action sheet: a short list of choices plus Cancel, thumb-reachable. The
/// chosen action runs after the sheet has closed.
Future<void> showActions(BuildContext context, {String? title, String? message, required List<SheetAction> actions}) async {
  final picked = await showBdSheet<SheetAction>(context, builder: (ctx) {
    final bd = ctx.bd;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (title != null) Padding(padding: const EdgeInsets.only(top: 4, bottom: 4), child: Text(title, style: T.section(bd))),
      if (message != null) Padding(padding: const EdgeInsets.only(bottom: 4), child: Text(message, style: T.caption(bd))),
      const SizedBox(height: S.s),
      Group(children: [
        for (final a in actions) GroupTile(icon: a.icon, title: a.label, destructive: a.destructive, onTap: () => Navigator.pop(ctx, a)),
      ]),
      const SizedBox(height: S.m),
      BdButton('Cancel', kind: BtnKind.secondary, onTap: () => Navigator.pop(ctx)),
    ]);
  });
  picked?.onTap();
}

/// Confirm a consequential action with an action sheet (thumb-reachable, clear
/// destructive/cancel split) instead of a centred dialog.
Future<bool> confirm(BuildContext context, {required String title, required String body, String yes = 'Yes', String no = 'Keep'}) async {
  final r = await showBdSheet<bool>(context, builder: (ctx) {
    final bd = ctx.bd;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const SizedBox(height: 4),
      Text(title, style: T.title(bd)),
      const SizedBox(height: S.s),
      Text(body, style: T.bodyMuted(bd)),
      const SizedBox(height: S.xxl),
      BdButton(yes, kind: BtnKind.accent, onTap: () => Navigator.pop(ctx, true)),
      const SizedBox(height: S.s),
      BdButton(no, kind: BtnKind.secondary, onTap: () => Navigator.pop(ctx, false)),
    ]);
  });
  return r == true;
}

// ── data plumbing ────────────────────────────────────────────────────────────
/// Fetch-on-mount + refresh-on-signal: the Flutter mirror of the web hooks that
/// re-run when a module's `version` bumps. Keeps showing the last data while it
/// reloads so lists never flash empty.
class Loader<D> extends StatefulWidget {
  final Future<D> Function() load;
  final Listenable? refresh;
  final Object? deps;
  final Widget Function(BuildContext context, D? data, bool loading) builder;

  /// For lists that come over the network: if a load fails with nothing to show,
  /// say so and offer a retry, instead of an empty state that reads as "none".
  final bool retry;

  /// The same, for a whole page: build the page around the error (keep its top
  /// bar and back button) — `retry` runs the load again.
  final Widget Function(BuildContext context, VoidCallback retry)? failed;

  /// Remember the last answer under this key (include the venue or person it's
  /// for), so coming back to the screen opens with what it showed last time — no
  /// skeleton — while the fresh answer loads quietly behind it.
  final Object? cacheKey;
  const Loader({super.key, required this.load, required this.builder, this.refresh, this.deps, this.retry = false, this.failed, this.cacheKey});
  @override
  State<Loader<D>> createState() => _LoaderState<D>();

  /// Last answers by [cacheKey], newest last; the oldest go past [_keep].
  static final Map<Object, Object?> _answers = {};
  static const _keep = 64;

  /// Forget every remembered answer (on sign-out, so the next person sees none).
  static void forgetAll() => _answers.clear();

  static void _remember(Object key, Object? data) {
    _answers.remove(key);
    _answers[key] = data;
    if (_answers.length > _keep) _answers.remove(_answers.keys.first);
  }
}

class _LoaderState<D> extends State<Loader<D>> {
  D? _data;
  bool _loading = true;
  bool _failed = false;
  int _gen = 0;

  @override
  void initState() {
    super.initState();
    _data = _remembered(widget.cacheKey);
    widget.refresh?.addListener(_reload);
    _reload();
  }

  @override
  void didUpdateWidget(covariant Loader<D> old) {
    super.didUpdateWidget(old);
    if (old.refresh != widget.refresh) {
      old.refresh?.removeListener(_reload);
      widget.refresh?.addListener(_reload);
    }
    if (old.cacheKey != widget.cacheKey) _data = _remembered(widget.cacheKey) ?? _data;
    if (old.deps != widget.deps) _reload();
  }

  @override
  void dispose() {
    widget.refresh?.removeListener(_reload);
    super.dispose();
  }

  /// What was last shown under [key] — only if it's this screen's kind of answer.
  D? _remembered(Object? key) {
    final v = key == null ? null : Loader._answers[key];
    return v is D ? v : null;
  }

  Future<void> _reload() async {
    final gen = ++_gen;
    if (mounted) setState(() => _loading = true);
    try {
      final d = await widget.load();
      if (!mounted || gen != _gen) return;
      final key = widget.cacheKey;
      if (key != null) Loader._remember(key, d);
      setState(() {
        _data = d;
        _loading = false;
        _failed = false;
      });
    } catch (e) {
      debugPrint('[brewdiary] load failed: $e');
      if (!mounted || gen != _gen) return;
      setState(() {
        _loading = false;
        _failed = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_failed && !_loading && _data == null) {
      if (widget.failed != null) return widget.failed!(context, _reload);
      if (widget.retry) return LoadError(onRetry: _reload);
    }
    return _ArrivalFade(arrived: _data != null, child: widget.builder(context, _data, _loading));
  }
}

/// The first data fading in over the skeleton's place; later refreshes update in
/// place without a flicker. Always in the tree, so nothing below it is rebuilt.
class _ArrivalFade extends StatefulWidget {
  final bool arrived;
  final Widget child;
  const _ArrivalFade({required this.arrived, required this.child});
  @override
  State<_ArrivalFade> createState() => _ArrivalFadeState();
}

class _ArrivalFadeState extends State<_ArrivalFade> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 260), value: 1);
  late final Animation<double> _fade = CurvedAnimation(parent: _c, curve: Curves.easeOut);

  @override
  void didUpdateWidget(covariant _ArrivalFade old) {
    super.didUpdateWidget(old);
    if (!old.arrived && widget.arrived && !context.reduceMotion) _c.forward(from: 0);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(opacity: _fade, child: widget.child);
}

/// A load that didn't make it — plainly said, with a way to try again.
class LoadError extends StatelessWidget {
  final VoidCallback onRetry;
  const LoadError({super.key, required this.onRetry});
  @override
  Widget build(BuildContext context) {
    final bd = context.bd;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: S.xxl),
      child: Semantics(
        liveRegion: true,
        child: Column(children: [
          Icon(Ph.cloudSlash, size: 28, color: bd.faint),
          const SizedBox(height: S.m),
          Text("Couldn't reach brewdiary", textAlign: TextAlign.center, style: T.row(bd)),
          const SizedBox(height: 4),
          Text('Check your connection, then try again.', textAlign: TextAlign.center, style: T.sans(bd, size: 14.5, color: bd.muted, height: 1.55)),
          const SizedBox(height: S.s),
          TextAction('Try again', accent: true, icon: Ph.arrowsClockwise, onTap: onRetry),
        ]),
      ),
    );
  }
}

/// Listen to any number of ChangeNotifiers and rebuild.
class Watch extends StatelessWidget {
  final List<Listenable> to;
  final WidgetBuilder builder;
  const Watch({super.key, required this.to, required this.builder});
  @override
  Widget build(BuildContext context) => ListenableBuilder(listenable: Listenable.merge(to), builder: (c, _) => builder(c));
}
