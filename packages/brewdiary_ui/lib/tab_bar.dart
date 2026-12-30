// The floating glass tab bar — one copy for both apps' shells, so the guest app and
// the venue app switch tabs with the same bar, the same amber mark and the same feel.
//
// Text-only tabs in the website's spaced capitals; a small amber mark over the current
// one. A soft fade behind the bar lets content recede as it scrolls under. While the
// keyboard is up the bar slides away and stops taking taps, so it never covers a field.
import 'package:flutter/material.dart';

import 'common.dart';
import 'theme.dart';

/// One tab. [id] names its key (`tab-<id>`), which tests and the semantics tree use.
class ShellTab {
  final String id;
  final String label;
  const ShellTab(this.id, this.label);
}

class FloatingTabBar extends StatelessWidget {
  final List<ShellTab> tabs;
  final int current;
  final ValueChanged<int> onSelect;
  const FloatingTabBar({super.key, required this.tabs, required this.current, required this.onSelect});

  @override
  Widget build(BuildContext context) {
    final bd = context.bd;
    final keyboard = KeyboardScope.isUp(context);
    return IgnorePointer(
      ignoring: keyboard,
      child: AnimatedOpacity(
        opacity: keyboard ? 0 : 1,
        duration: Motion.fast,
        child: Stack(alignment: Alignment.bottomCenter, clipBehavior: Clip.none, children: [
          // A soft fade under the floating bar, so content scrolling beneath it
          // recedes instead of competing with the tabs.
          Positioned.fill(
            top: -28,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [bd.base.withValues(alpha: 0), bd.base.withValues(alpha: bd.dark ? .72 : .6)],
                  ),
                ),
              ),
            ),
          ),
          AnimatedSlide(
            offset: keyboard ? const Offset(0, 1.4) : Offset.zero,
            duration: Motion.med,
            curve: Motion.curve,
            child: _Bar(tabs: tabs, current: current, onSelect: onSelect),
          ),
        ]),
      ),
    );
  }
}

class _Bar extends StatelessWidget {
  final List<ShellTab> tabs;
  final int current;
  final ValueChanged<int> onSelect;
  const _Bar({required this.tabs, required this.current, required this.onSelect});

  @override
  Widget build(BuildContext context) {
    final bd = context.bd;
    final bottom = MediaQuery.paddingOf(context).bottom;
    return Padding(
      padding: EdgeInsets.fromLTRB(S.l, 0, S.l, bottom > 0 ? bottom : S.m),
      // On a foldable or tablet the bar stays phone-width, centred.
      child: Center(
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: GlassBlur(
            sigma: Blur.chrome,
            radius: BorderRadius.circular(rTile + 4),
            builder: (context, blurred) => Container(
              height: 56,
              decoration: BoxDecoration(
                color: blurred ? bd.bar : bd.sheet,
                borderRadius: BorderRadius.circular(rTile + 4),
                border: Border.all(color: bd.glassBorder, width: .8),
              ),
              child: Row(children: [
                for (var i = 0; i < tabs.length; i++)
                  Expanded(
                    child: Semantics(
                      key: ValueKey('tab-${tabs[i].id}'),
                      selected: i == current,
                      button: true,
                      label: tabs[i].label,
                      excludeSemantics: true,
                      child: Listener(
                        // The tab answers on touch-down's frame, not after the gesture
                        // arena's wait: switching tabs is instant, so the tap must be too.
                        behavior: HitTestBehavior.opaque,
                        onPointerDown: (_) {
                          if (i != current) Haptics.tick();
                        },
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => onSelect(i),
                          child: Stack(alignment: Alignment.topCenter, children: [
                            // The website's amber marker over the current tab.
                            Positioned(
                              top: 4,
                              child: AnimatedContainer(
                                duration: Motion.fast,
                                curve: Motion.curve,
                                width: i == current ? 22 : 0,
                                height: 3,
                                decoration: BoxDecoration(color: bd.accent, borderRadius: BorderRadius.circular(99)),
                              ),
                            ),
                            Positioned.fill(
                              // Large text: the label shrinks to fit instead of being cut off.
                              child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 4),
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text(
                                    tabs[i].label.toUpperCase(),
                                    maxLines: 1,
                                    style: T.sans(bd, size: 11.5, spacing: 11.5 * .16, weight: i == current ? FontWeight.w600 : FontWeight.w500, color: i == current ? bd.ink : bd.faint),
                                  ),
                                ),
                              ),
                            ),
                          ]),
                        ),
                      ),
                    ),
                  ),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}
