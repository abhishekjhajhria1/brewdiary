// The venue shell. Tabs follow the role: a manager gets the numbers and the menu, a
// server gets tonight and the guests, the kitchen gets the 86 list. What a role can't
// do it doesn't see — and the database refuses it anyway.
import 'package:flutter/material.dart';

import 'package:brewdiary_ui/shortcuts.dart';

import '../data/live.dart';
import '../data/models.dart';
import '../data/session.dart';
import '../logic/roles.dart';
import '../logic/venue_kinds.dart';
import 'screens/floor_screen.dart';
import 'screens/guests_screen.dart';
import 'screens/menu_screen.dart';
import 'screens/more_screen.dart';
import 'screens/numbers_screen.dart';
import 'screens/station_screen.dart';
import 'screens/tonight_screen.dart';
import 'screens/till_screen.dart';
import 'widgets/common.dart';

enum BarTab { service, guests, menu, numbers, more }

/// The tabs a role sees at a venue, in order.
List<BarTab> tabsFor(Venue v) {
  bool can(Cap c) => roleCan(v.myRole, c);
  return [
    if (can(Cap.floorView) || can(Cap.redeemPerk) || can(Cap.openRoom) || can(Cap.kitchenStation)) BarTab.service,
    if (can(Cap.guestCard)) BarTab.guests,
    if (can(Cap.editMenu) || can(Cap.mark86)) BarTab.menu,
    if (can(Cap.reports)) BarTab.numbers,
    BarTab.more,
  ];
}

String tabLabel(BarTab t, Venue v) => switch (t) {
      BarTab.service => v.kind.isCounter ? 'Till' : (roleCan(v.myRole, Cap.floorView) ? 'Floor' : (roleCan(v.myRole, Cap.kitchenStation) ? 'Kitchen' : serviceWord(v.kind))),
      BarTab.guests => 'Guests',
      BarTab.menu => menuWord(v.kind),
      BarTab.numbers => 'Numbers',
      BarTab.more => 'More',
    };

/// Long-press the app icon: only what this role can open at this venue.
List<AppShortcut> shortcutsForVenue(Venue v) {
  bool can(Cap c) => roleCan(v.myRole, c);
  final tabs = tabsFor(v);
  return [
    if (!v.kind.isCounter && can(Cap.barStation)) (type: 'bar', title: 'Bar screen', androidIcon: 'ic_shortcut_bar'),
    if (!v.kind.isCounter && can(Cap.kitchenStation)) (type: 'kitchen', title: 'Kitchen screen', androidIcon: 'ic_shortcut_kitchen'),
    if (tabs.contains(BarTab.service)) (type: 'service', title: tabLabel(BarTab.service, v), androidIcon: 'ic_shortcut_floor'),
    if (tabs.contains(BarTab.guests)) (type: 'guests', title: 'Guests', androidIcon: 'ic_shortcut_guests'),
  ];
}

class Shell extends StatefulWidget {
  const Shell({super.key});
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  BarTab _tab = BarTab.service;

  /// Tabs opened so far, per venue. A tab is built the first time it's opened, not
  /// all five at once on arrival (which fired every tab's loads together).
  final Set<String> _visited = {};

  @override
  void initState() {
    super.initState();
    AppShortcuts.listen(_shortcut);
  }

  @override
  void dispose() {
    Live.instance.follow(null); // left the venue: stop listening
    AppShortcuts.show(const []); // no venue open: nothing to jump to
    super.dispose();
  }

  void _shortcut(String type) {
    final v = Session.instance.venue;
    if (v == null || !mounted) return;
    final tabs = tabsFor(v);
    switch (type) {
      case 'bar' when roleCan(v.myRole, Cap.barStation):
        Navigator.of(context).push(MaterialPageRoute(builder: (_) => StationScreen(venue: v, station: 'bar')));
      case 'kitchen' when roleCan(v.myRole, Cap.kitchenStation):
        Navigator.of(context).push(MaterialPageRoute(builder: (_) => StationScreen(venue: v, station: 'kitchen')));
      case 'service' when tabs.contains(BarTab.service):
        setState(() => _tab = BarTab.service);
      case 'guests' when tabs.contains(BarTab.guests):
        setState(() => _tab = BarTab.guests);
    }
  }

  Widget _page(BarTab t, Venue v) => switch (t) {
        // Counters run a till; places with tables run the floor; a kitchen-only role
        // lands on its tickets.
        BarTab.service => v.kind.isCounter
            ? TillScreen(venue: v)
            : (roleCan(v.myRole, Cap.floorView)
                ? FloorScreen(venue: v)
                : (roleCan(v.myRole, Cap.kitchenStation) ? StationScreen(venue: v, station: 'kitchen', pushed: false) : TonightScreen(venue: v))),
        BarTab.guests => GuestsScreen(venue: v),
        BarTab.menu => MenuScreen(venue: v),
        BarTab.numbers => NumbersScreen(venue: v),
        BarTab.more => MoreScreen(venue: v),
      };

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Session.instance,
      builder: (context, _) {
        final v = Session.instance.venue;
        if (v == null) return const SizedBox.shrink();
        final tabs = tabsFor(v);
        final current = tabs.contains(_tab) ? _tab : tabs.first;
        _visited.add('${v.id}/${current.name}');
        // While this venue is open here, its screens hear changes as they happen (060).
        Live.instance.follow(v.id);
        WidgetsBinding.instance.addPostFrameCallback((_) => AppShortcuts.show(shortcutsForVenue(v)));
        return Scaffold(
          resizeToAvoidBottomInset: true,
          body: Ambient(
            // One shared backdrop for the frosted top bar and the tab bar: the engine
            // reads what's behind them once, not once per bar.
            child: BackdropGroup(
              child: Stack(children: [
                Positioned.fill(
                  child: FadeThroughStack(
                    index: tabs.indexOf(current),
                    children: [
                      for (final t in tabs)
                        KeyedSubtree(
                          key: ValueKey('page-${t.name}-${v.id}'),
                          // Only the tab on screen runs its animations and clocks.
                          child: TickerMode(
                            enabled: t == current,
                            child: _visited.contains('${v.id}/${t.name}') ? _page(t, v) : const SizedBox.shrink(),
                          ),
                        ),
                    ],
                  ),
                ),
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: FloatingTabBar(
                    tabs: [for (final t in tabs) ShellTab(t.name, tabLabel(t, v))],
                    current: tabs.indexOf(current),
                    onSelect: (i) => setState(() => _tab = tabs[i]),
                  ),
                ),
              ]),
            ),
          ),
        );
      },
    );
  }
}
