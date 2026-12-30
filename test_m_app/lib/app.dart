// The root: themes, the age gate, and the tabbed shell.
//
// Shell: each tab is its own scrolling page (pinned frosted top bar + large title,
// see ui/widgets/page.dart) kept alive in an IndexedStack, and a floating glass tab
// bar with icon + label that slides away while the keyboard is up. Together is
// always in the bar; until you're signed in to the cloud it's the introduction.
import 'dart:async';

import 'package:app_links/app_links.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:brewdiary_core/date.dart';
import 'package:brewdiary_core/menus.dart';
import 'package:brewdiary_ui/shortcuts.dart';
import 'data/auth.dart';
import 'data/base.dart';
import 'data/entries.dart';
import 'data/reminder.dart';
import 'data/settings.dart';
import 'device/scan.dart';
import 'ui/screens/bartender_screen.dart';
import 'ui/screens/calendar_screen.dart';
import 'ui/screens/discover_screen.dart';
import 'ui/screens/landing_screen.dart';
import 'ui/screens/going_out_screen.dart';
import 'ui/screens/menu_screen.dart';
import 'ui/screens/morning_after.dart';
import 'ui/screens/party_screens.dart';
import 'ui/screens/profile_screen.dart';
import 'ui/screens/split_screen.dart';
import 'ui/screens/together_intro.dart';
import 'ui/screens/together_screen.dart';
import 'ui/screens/you_screen.dart';
import 'ui/theme.dart';
import 'ui/widgets/app_lock.dart';
import 'ui/widgets/common.dart';
import 'ui/widgets/moments.dart';
import 'ui/widgets/page.dart';

final navigatorKey = GlobalKey<NavigatorState>();

class BrewdiaryApp extends StatelessWidget {
  const BrewdiaryApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: ThemeStore.instance,
      builder: (context, _) => MaterialApp(
        title: 'brewdiary',
        debugShowCheckedModeBanner: false,
        navigatorKey: navigatorKey,
        theme: buildTheme(BD.light),
        darkTheme: buildTheme(BD.darkTokens),
        themeMode: ThemeStore.instance.mode,
        builder: (context, child) {
          final mq = MediaQuery.of(context);
          final dark = Theme.of(context).brightness == Brightness.dark;
          return AnnotatedRegion<SystemUiOverlayStyle>(
            value: (dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark).copyWith(
              statusBarColor: Colors.transparent,
              systemNavigationBarColor: Colors.transparent,
              systemNavigationBarContrastEnforced: false,
            ),
            // Honour the person's text size, within the range the layouts are built for.
            child: MediaQuery(
              data: mq.copyWith(textScaler: mq.textScaler.clamp(minScaleFactor: .9, maxScaleFactor: 1.3)),
              child: AppLockGate(child: KeyboardScope(inset: mq.viewInsets.bottom, child: child!)),
            ),
          );
        },
        home: const _Root(),
      ),
    );
  }
}

class _Root extends StatelessWidget {
  const _Root();
  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([PlaceStore.instance, auth]),
      builder: (context, _) {
        Widget body;
        if (!PlaceStore.instance.ageConfirmed) {
          body = const AgeGateScreen();
        } else if (auth.status == AuthStatus.loading) {
          body = const SizedBox.shrink();
        } else {
          body = const Shell();
        }
        // The scaffold resizes for the keyboard (so a focused field scrolls into
        // view); the ambient layer stays outside it so the background never jumps.
        // Passing the age gate cross-fades into the app rather than cutting to it.
        return Ambient(
          child: Scaffold(
            backgroundColor: Colors.transparent,
            body: AnimatedSwitcher(duration: context.reduceMotion ? Duration.zero : Motion.slow, child: KeyedSubtree(key: ValueKey(body.runtimeType), child: body)),
          ),
        );
      },
    );
  }
}

enum Tab { calendar, together, ninkasi, you }

class Shell extends StatefulWidget {
  /// Off in widget tests, where the native link plugin doesn't exist.
  static bool deepLinks = true;
  const Shell({super.key});

  /// Open a link as if the phone had just handed it over: a code scanned or a tag read
  /// inside the app (device/scan.dart), and the tests. Links from outside come through
  /// the link plugin.
  static void openLink(Uri uri) => _ShellState._live?._route(uri);

  /// Switch to a tab from anywhere (the guide's "take me there").
  static void goTo(Tab t) => _ShellState._live?._select(t);

  /// A context inside the navigator (for a sheet or a toast raised from outside a screen).
  static BuildContext? get contextOrNull {
    final s = _ShellState._live;
    return s != null && s.mounted ? s.context : null;
  }
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  static _ShellState? _live;
  Tab _tab = Tab.calendar;
  final Set<Tab> _visited = {Tab.calendar};
  final Map<String, ScrollController> _scrollers = {};
  StreamSubscription<Uri>? _links;

  @override
  void initState() {
    super.initState();
    // Every tab's header carries the website's DISCOVER pill and theme dot.
    siteHeaderActions = (context) => [
          AccentPill('Discover', onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const DiscoverScreen()))),
          ThemeDot(dark: ThemeStore.instance.isDark, onTap: ThemeStore.instance.toggle),
        ];
    _live = this;
    if (Shell.deepLinks) _listenForLinks();
    ReminderStore.instance.openToday.addListener(_openToday);
    ReminderStore.instance.openMorning.addListener(_openMorning);
    ReminderStore.instance.openGoingOut.addListener(_openGoingOut);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _openMorning();
      _openGoingOut();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _openToday());
    // Long-press the app icon (Android and iOS).
    AppShortcuts.listen(_shortcut);
    AppShortcuts.show(const [
      (type: 'log', title: 'Log a drink', androidIcon: 'ic_shortcut_log'),
      (type: 'scan', title: 'Scan a table', androidIcon: 'ic_shortcut_scan'),
      (type: 'going_out', title: 'Your tables', androidIcon: 'ic_shortcut_tables'),
      (type: 'ninkasi', title: 'Ask Ninkasi', androidIcon: 'ic_shortcut_ninkasi'),
    ]);
  }

  /// A long-press shortcut on the app icon was tapped (or opened the app).
  Future<void> _shortcut(String type) async {
    await _whenSignInSettles();
    if (!mounted) return;
    switch (type) {
      case 'log':
        _select(Tab.calendar);
        ReminderStore.instance.openToday.value = true;
      case 'scan':
        unawaited(scanToOpen(context));
      case 'going_out':
        unawaited(navigatorKey.currentState?.push(MaterialPageRoute(builder: (_) => const GoingOutScreen())));
      case 'ninkasi':
        _select(Tab.ninkasi);
    }
  }

  @override
  void dispose() {
    if (_live == this) _live = null;
    ReminderStore.instance.openToday.removeListener(_openToday);
    ReminderStore.instance.openMorning.removeListener(_openMorning);
    ReminderStore.instance.openGoingOut.removeListener(_openGoingOut);
    _links?.cancel();
    for (final c in _scrollers.values) {
      c.dispose();
    }
    super.dispose();
  }

  /// Invite links (`bwdy.site/p/<code>`), public profiles (`/u/<handle>`), party
  /// pages (`/party/<id>`), table menus (`/m/<slug>`, from an NFC tag or QR) and
  /// a table's own link (`/t/<code>`) open straight into the app when installed.
  void _listenForLinks() {
    final links = AppLinks();
    links.getInitialLink().then((u) {
      if (u != null) _route(u);
    }).catchError((_) {});
    _links = links.uriLinkStream.listen(_route, onError: (_) {});
  }

  /// The nightly reminder was tapped: straight to today's log sheet — one tap, done.
  void _openToday() {
    final pending = ReminderStore.instance.openToday;
    final ctx = navigatorKey.currentContext;
    if (!pending.value || ctx == null || !mounted) return;
    pending.value = false;
    _select(Tab.calendar);
    openLog(ctx, todayKey(), cheer: auth.isAuthed);
  }

  /// The morning check-in was tapped: the morning-after page.
  void _openMorning() {
    final pending = ReminderStore.instance.openMorning;
    if (!pending.value || navigatorKey.currentState == null || !mounted) return;
    pending.value = false;
    navigatorKey.currentState!.push(MaterialPageRoute(builder: (_) => const MorningAfterScreen()));
  }

  /// A going-out reminder was tapped: your tables, the queue and your credit.
  void _openGoingOut() {
    final pending = ReminderStore.instance.openGoingOut;
    if (!pending.value || navigatorKey.currentState == null || !mounted) return;
    pending.value = false;
    navigatorKey.currentState!.push(MaterialPageRoute(builder: (_) => const GoingOutScreen()));
  }

  void _route(Uri uri) {
    // Home-screen widgets open brewdiary://quick/<water|cigarette> and brewdiary://split.
    if (uri.scheme == 'brewdiary') {
      _widgetLink(uri);
      return;
    }
    final seg = uri.pathSegments.where((s) => s.isNotEmpty).toList();
    if (seg.length < 2) return;
    final nav = navigatorKey.currentState;
    if (nav == null) return;
    switch (seg[0]) {
      case 'p':
        nav.push(MaterialPageRoute(builder: (_) => PartyInviteScreen(code: seg[1])));
      case 'u':
        nav.push(MaterialPageRoute(builder: (_) => PublicProfileScreen(handle: seg[1])));
      case 'party':
        nav.push(MaterialPageRoute(builder: (_) => PartyRoomScreen(partyId: seg[1])));
      case 'm':
        // A table's NFC tag or QR (bwdy.site/m/<slug>) — the venue's menu.
        final slug = menuSlugFrom(uri);
        if (slug != null) nav.push(MaterialPageRoute(builder: (_) => MenuScreen(slug: slug)));
      case 't':
        // A table's own link (bwdy.site/t/<code>, 051) — the menu with the table known,
        // ordering and "call staff" when the venue has them on. A counter's (059) is the
        // same link: order there and collect by number.
        final code = tableCodeFrom(uri);
        if (code != null) nav.push(MaterialPageRoute(builder: (_) => TableMenuScreen(code: code)));
      case 'v':
        // A place's page (bwdy.site/v/<slug>, 061/062): hours, offers, book a table.
        final slug = seg[1].toLowerCase();
        if (RegExp(r'^[a-z0-9][a-z0-9-]{1,62}$').hasMatch(slug)) nav.push(MaterialPageRoute(builder: (_) => VenuePageScreen(slug: slug)));
      case 'ready':
        // A venue's ready board is for a screen on the wall: the browser shows it.
        launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  /// A widget tap can be what started the app: the saved sign-in is still being read.
  /// Wait for it (a few seconds at most) so the tap lands in the right diary.
  Future<void> _whenSignInSettles() async {
    if (auth.status != AuthStatus.loading) return;
    final settled = Completer<void>();
    void check() {
      if (auth.status != AuthStatus.loading && !settled.isCompleted) settled.complete();
    }

    auth.addListener(check);
    await settled.future.timeout(const Duration(seconds: 8), onTimeout: () {});
    auth.removeListener(check);
  }

  Future<void> _widgetLink(Uri uri) async {
    await _whenSignInSettles();
    // The shell's own context — it sits inside the navigator, so a toast finds the
    // Overlay above it (the navigator's own context is above that Overlay, and a
    // toast from there silently never showed).
    if (!mounted) return;
    if (uri.host == 'quick') {
      final what = uri.pathSegments.firstOrNull;
      final def = extras.where((d) => d.entryDrink.toLowerCase() == what).firstOrNull;
      if (def == null) return;
      final e = entryStore.addEntry(date: todayKey(), drink: def.entryDrink, type: def.entryType);
      // A home-screen tap can be a pocket tap: say what happened, and offer it back.
      toast(context, 'Logged one ${def.unit} for today.', tone: ToastTone.success, action: 'Undo', onAction: () => entryStore.deleteEntry(e.id));
    } else if (uri.host == 'split') {
      if (auth.isAuthed && db != null) {
        navigatorKey.currentState?.push(MaterialPageRoute(builder: (_) => const SplitScreen()));
      } else {
        toast(context, 'Split needs you signed in to the brewdiary cloud.');
      }
    }
  }

  /// Together needs an account on the brewdiary cloud; without one its tab still
  /// shows — as the introduction to the room rather than the room itself.
  bool get _togetherLive => auth.isAuthed && db != null;

  String _slot(Tab t, bool guest) => switch (t) {
        Tab.calendar when guest => 'landing',
        Tab.together when !_togetherLive => 'together-intro',
        _ => t.name,
      };

  ScrollController _scroller(String slot) => _scrollers.putIfAbsent(slot, ScrollController.new);

  /// Switch tabs; tapping the tab you're on scrolls it back to the top.
  void _select(Tab t) {
    if (t == _tab) {
      final c = _scrollers[_slot(t, !auth.isAuthed)];
      if (c != null && c.hasClients && c.positions.length == 1 && c.offset > 0) c.animateTo(0, duration: Motion.slow, curve: Motion.curve);
      return;
    }
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _tab = t;
      _visited.add(t);
    });
  }

  Widget _screen(Tab t, bool guest) => switch (t) {
        Tab.calendar => guest ? const LandingScreen() : CalendarScreen(onOpenNinkasi: () => _select(Tab.ninkasi)),
        Tab.together => _togetherLive ? const TogetherScreen() : const TogetherIntro(),
        Tab.ninkasi => const BartenderScreen(),
        Tab.you => const YouScreen(),
      };

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: auth,
      builder: (context, _) {
        final signedIn = auth.isAuthed;
        final guest = !signedIn;
        // Together is always in the bar — for guests it's the introduction.
        const tabs = Tab.values;

        // Every visited tab stays alive (scroll position, a half-typed message,
        // the Ninkasi chat); only the current one animates. A different person
        // signing in starts from a clean slate.
        // One shared backdrop for the frosted top bar and the tab bar: the engine
        // reads what's behind them once, not once per bar.
        return BackdropGroup(child: Stack(children: [
          Positioned.fill(
            child: FadeThroughStack(
              key: ValueKey(auth.meId ?? 'guest'),
              index: tabs.indexOf(_tab),
              children: [
                for (final t in tabs)
                  KeyedSubtree(
                    key: ValueKey(_slot(t, guest)),
                    child: TickerMode(
                      enabled: t == _tab,
                      child: _visited.contains(t) ? PrimaryScrollController(controller: _scroller(_slot(t, guest)), child: _screen(t, guest)) : const SizedBox.shrink(),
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
              tabs: [for (final t in tabs) ShellTab(t.name, _tabLabels[t]!)],
              current: tabs.indexOf(_tab),
              onSelect: (i) => _select(tabs[i]),
            ),
          ),
        ]));
      },
    );
  }
}

const _tabLabels = {Tab.calendar: 'Calendar', Tab.together: 'Together', Tab.ninkasi: 'Ninkasi', Tab.you: 'You'};
