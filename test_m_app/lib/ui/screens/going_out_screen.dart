// Going out (supabase/061): a place's page, booking a table, joining the queue from your
// phone, and a quiet word after — plus "Going out", where your tables, queues and the
// words you left live, and the calendar's card for what's coming up.
//
// A place's page is a DIRECTORY ENTRY, never an offer: what it is, its hours, a price
// band, a few highlights, and whether it books or queues. No deal, discount or "perk"
// is ever on it. A booking carries your display name — never your number or your diary.
// A word after is private to the place, anonymous unless you say, and earns nothing.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:brewdiary_core/date.dart';
import 'package:brewdiary_core/going_out.dart';
import 'package:brewdiary_core/money.dart';
import 'package:brewdiary_core/offers.dart';

import '../../data/auth.dart';
import '../../data/base.dart';
import '../../data/going_out.dart';
import '../../data/reminder.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/page.dart';
import 'discover_screen.dart';
import 'menu_screen.dart';
import 'taste_card.dart' show showGuestCard;

// ── a place's page ───────────────────────────────────────────────────────────
class VenuePageScreen extends StatelessWidget {
  final String slug;

  /// The name from the listing that opened this, for the title while the page loads.
  final String? name;

  /// Tests and previews: the page without the cloud.
  final VenuePage? preview;
  const VenuePageScreen({super.key, required this.slug, this.name, this.preview});

  @override
  Widget build(BuildContext context) {
    if (preview != null) return VenuePageView(page: preview!);
    final title = name ?? 'A place';
    if (db == null) {
      return SubPage(
        title: title,
        child: const EmptyNote("This build isn't connected to the brewdiary cloud, so it can't open a place's page.", icon: Ph.cloudSlash),
      );
    }
    return Loader<VenuePage?>(
      load: () => GoingOutApi.page(slug),
      cacheKey: 'venue-page:$slug',
      failed: (context, retry) => SubPage(title: title, child: LoadError(onRetry: retry)),
      builder: (context, page, loading) {
        if (page != null) return VenuePageView(page: page);
        return SubPage(
          title: title,
          child: loading
              ? const Column(children: [Skeleton(height: 96), SizedBox(height: S.m), Skeleton(height: 52), SizedBox(height: S.m), Skeleton(height: 220)])
              : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  const EmptyNote("This place's page isn't up yet — its menu may be.", icon: Ph.storefront),
                  const SizedBox(height: S.m),
                  BdButton('See the menu', kind: BtnKind.secondary, icon: Ph.notebook, onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => MenuScreen(slug: slug)))),
                ]),
        );
      },
    );
  }
}

class VenuePageView extends StatelessWidget {
  final VenuePage page;
  const VenuePageView({super.key, required this.page});

  void _openMenu(BuildContext context) => Navigator.of(context).push(MaterialPageRoute(builder: (_) => MenuScreen(slug: page.slug)));

  void _directions() => launchUrl(
        Uri.parse('https://www.google.com/maps/search/?api=1&query=${Uri.encodeComponent('${page.name} ${page.city ?? ''}'.trim())}'),
        mode: LaunchMode.externalApplication,
      );

  @override
  Widget build(BuildContext context) {
    final bd = context.bd;
    final p = page;
    final now = appNow();
    final line = hoursLine(p.hours, now, p.country);
    final open = line.startsWith('Open now');
    final canBook = p.bookingsOpen && !p.isCounter;
    final canQueue = p.queueOpen && !p.isCounter;
    final today = venueWall(now, p.country).weekday;
    return SubPage(
      title: p.name,
      subtitle: [p.kindWord, if (p.city != null && p.city!.isNotEmpty) p.city!].join(' · '),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (line.isNotEmpty || p.priceBand != null)
          Text.rich(
            TextSpan(children: [
              if (line.isNotEmpty) TextSpan(text: line, style: T.sans(bd, size: 14, weight: FontWeight.w500, color: open ? bd.tone(Tone.good) : bd.muted)),
              if (line.isNotEmpty && p.priceBand != null) TextSpan(text: '  ·  ', style: T.sans(bd, size: 14, color: bd.faint)),
              if (p.priceBand != null) ...[
                TextSpan(text: priceBandMark(p.priceBand!, currencySymbol(p.currency)), style: T.sans(bd, size: 14, weight: FontWeight.w600, color: bd.ink)),
                TextSpan(text: ' ${priceBandWord[p.priceBand!]}', style: T.sans(bd, size: 14, color: bd.muted)),
              ],
            ]),
          ),
        if (p.about != null) ...[
          const SizedBox(height: S.m),
          Text(p.about!, style: T.bodyMuted(bd)),
        ],
        if (p.highlights.isNotEmpty) ...[
          const SizedBox(height: S.m),
          Wrap(spacing: S.xs, runSpacing: S.xs, children: [for (final h in p.highlights) _Tag(highlightWord[h] ?? h)]),
        ],
        if (p.offers.isNotEmpty) ...[
          const SectionHeader('Offers', padding: EdgeInsets.only(top: S.l, bottom: S.s)),
          Group(
            footer: 'Staff take an offer off when you pay — show your guest card for cashback or credit.${p.offersCoverAlcohol ? '' : ' Here, offers cover food and soft drinks.'}',
            children: [
              for (final o in p.offers)
                GroupTile(
                  icon: o.isCashback ? Ph.wallet : Ph.tag,
                  title: '${o.headline(p.currency)} · ${o.title}',
                  subtitle: [
                    o.details(p.currency, alcoholCovered: p.offersCoverAlcohol),
                    if (o.liveNow == true) 'on now',
                    if (o.terms != null) o.terms!,
                  ].where((x) => x.isNotEmpty).join(' · '),
                ),
            ],
          ),
        ],
        const SizedBox(height: S.l),
        _MineHere(slug: p.slug),
        if (canBook || canQueue) ...[
          if (!auth.isAuthed)
            Padding(
              padding: const EdgeInsets.only(bottom: S.s),
              child: Text('Sign in to brewdiary to ${canBook ? 'book a table' : 'join the queue'} here.', style: T.caption(bd)),
            ),
          if (canBook)
            BdButton(
              'Book a table',
              kind: BtnKind.accent,
              icon: Ph.calendarCheck,
              onTap: auth.isAuthed ? () => showBookingSheet(context, p) : null,
            ),
          if (canBook && canQueue) const SizedBox(height: S.s),
          if (canQueue)
            BdButton(
              'Join the queue',
              kind: canBook ? BtnKind.secondary : BtnKind.accent,
              icon: Ph.hourglass,
              onTap: auth.isAuthed ? () => showQueueSheet(context, p) : null,
            ),
        ] else if (!p.isCounter)
          Text('Walk in — this place doesn\'t take bookings in the app.', style: T.caption(bd)),
        const SizedBox(height: S.s),
        Row(children: [
          if (p.hasMenu) Expanded(child: BdButton('See the menu', kind: BtnKind.quiet, icon: Ph.notebook, onTap: () => _openMenu(context))),
          Expanded(child: BdButton('Directions', kind: BtnKind.quiet, icon: Ph.navigationArrow, onTap: _directions)),
        ]),
        if (p.hours.isNotEmpty) ...[
          const SectionHeader('Hours'),
          Group(children: [
            for (final d in weekHours(p.hours))
              GroupTile(
                title: weekdayLong(d.day),
                trailing: Text(
                  d.words,
                  style: T.sans(bd, size: 15, weight: d.day == today ? FontWeight.w600 : FontWeight.w400, color: d.words == 'closed' ? bd.faint : bd.ink),
                ),
              ),
          ]),
        ],
        Padding(
          padding: const EdgeInsets.fromLTRB(S.xs, S.l, S.xs, 0),
          child: Text('Offers are the place\'s own. Cashback lands as credit here, to spend by its date.', style: T.caption(bd)),
        ),
      ]),
    );
  }
}

/// A highlight: a quiet label, not a button.
class _Tag extends StatelessWidget {
  final String text;
  const _Tag(this.text);
  @override
  Widget build(BuildContext context) {
    final bd = context.bd;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(color: bd.glass, borderRadius: BorderRadius.circular(rCtl), border: Border.all(color: bd.line, width: .8)),
      child: Text(text, style: T.sans(bd, size: 13, color: bd.muted)),
    );
  }
}

/// On a place's page: the table or the queue you already have here, so you don't ask
/// twice.
class _MineHere extends StatelessWidget {
  final String slug;
  const _MineHere({required this.slug});
  @override
  Widget build(BuildContext context) {
    if (db == null || !auth.isAuthed) return const SizedBox.shrink();
    return Loader<(List<MyBooking>, List<MyQueue>)>(
      refresh: goingOutRev,
      load: () async {
        final r = await Future.wait([GoingOutApi.bookings(), GoingOutApi.queue()]);
        return (r[0] as List<MyBooking>, r[1] as List<MyQueue>);
      },
      builder: (context, d, _) {
        if (d == null) return const SizedBox.shrink();
        final now = DateTime.now();
        final books = d.$1.where((b) => b.slug == slug && b.upcoming(now)).toList()..sort((a, b) => a.startsAt.compareTo(b.startsAt));
        final queue = d.$2.where((q) => q.slug == slug).toList();
        if (books.isEmpty && queue.isEmpty) return const SizedBox.shrink();
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (final q in queue) ...[QueueCard(queue: q, onLeave: () => _leave(context, q)), const SizedBox(height: S.s)],
          for (final b in books) ...[BookingCard(booking: b, onCancel: () => _cancel(context, b), onLate: () => showRunningLate(context, b)), const SizedBox(height: S.s)],
          const SizedBox(height: S.s),
        ]);
      },
    );
  }
}

// ── booking a table ──────────────────────────────────────────────────────────
Future<void> showBookingSheet(BuildContext context, VenuePage page) async {
  final done = await showBdSheet<String>(context, title: 'A table at ${page.name}', builder: (_) => BookingSheet(page: page));
  if (done == null || !context.mounted) return;
  // So the reminder before your table reaches a phone in a pocket (asked once).
  unawaited(ReminderStore.instance.askForReady());
  toast(
    context,
    done == 'booked' ? 'Booked. It\'s on your calendar.' : 'Asked — ${page.name} will confirm. You\'ll see it on your calendar.',
    tone: ToastTone.success,
  );
}

class BookingSheet extends StatefulWidget {
  final VenuePage page;

  /// Tests: what "now" is, and a stand-in for the server.
  final DateTime? now;
  final Future<String> Function(DateTime at, int people, String? occasion, String? note)? send;
  const BookingSheet({super.key, required this.page, this.now, this.send});
  @override
  State<BookingSheet> createState() => _BookingSheetState();
}

class _BookingSheetState extends State<BookingSheet> {
  late final DateTime _now = (widget.now ?? appNow()).toUtc();
  late final List<DateTime> _days = bookableDays(widget.page.hours, country: widget.page.country, now: _now);
  late DateTime? _day = _days.firstOrNull;
  DateTime? _slot;
  late int _people = 2.clamp(1, widget.page.bookingMaxParty);
  String? _occasion;
  final _note = TextEditingController();
  final _id = newId(); // one per ask, so a retry on a bad signal never books twice
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  List<DateTime> get _slots => _day == null ? const [] : bookingSlots(widget.page.hours, day: _day!, country: widget.page.country, now: _now);

  Future<void> _go() async {
    final at = _slot;
    if (at == null || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final note = _note.text.trim().isEmpty ? null : _note.text.trim();
      final r = widget.send != null
          ? await widget.send!(at, _people, _occasion, note)
          : await GoingOutApi.book(id: _id, slug: widget.page.slug, at: at, people: _people, note: note, occasion: _occasion);
      if (mounted) Navigator.of(context).pop(r);
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = goingOutError(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final bd = context.bd;
    final p = widget.page;
    if (_days.isEmpty) {
      return const Padding(
        padding: EdgeInsets.only(bottom: S.l),
        child: EmptyNote('No times to book in the next two months — try again later, or walk in.', icon: Ph.calendarBlank),
      );
    }
    final slots = _slots;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const Label('Day'),
      const SizedBox(height: S.xs),
      SizedBox(
        height: S.tap,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          itemCount: _days.length,
          separatorBuilder: (_, _) => const SizedBox(width: S.xs),
          itemBuilder: (_, i) {
            final d = _days[i];
            return BdChip(
              bookingDayWords(d, country: p.country, now: _now),
              active: d == _day,
              onTap: () => setState(() {
                _day = d;
                _slot = null;
              }),
            );
          },
        ),
      ),
      const SizedBox(height: S.l),
      const Label('Time'),
      const SizedBox(height: S.xs),
      Wrap(spacing: S.xs, runSpacing: S.xs, children: [
        for (final s in slots)
          BdChip(
            _clock(s, p.country),
            active: s == _slot,
            onTap: () => setState(() => _slot = s),
          ),
      ]),
      const SizedBox(height: S.l),
      Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Label('People'),
            const SizedBox(height: 2),
            Text('For more than ${p.bookingMaxParty}, call the place.', style: T.caption(bd)),
          ]),
        ),
        IconBtn(Ph.minus, glass: true, size: 18, tooltip: 'Fewer people', onTap: _people <= 1 ? null : () => setState(() => _people--)),
        SizedBox(
          width: 44,
          child: Semantics(
            liveRegion: true,
            label: '$_people ${_people == 1 ? 'person' : 'people'}',
            excludeSemantics: true,
            child: Text('$_people', textAlign: TextAlign.center, style: T.sans(bd, size: 20, weight: FontWeight.w600).copyWith(fontFeatures: T.tnum)),
          ),
        ),
        IconBtn(Ph.plus, glass: true, size: 18, tooltip: 'More people', onTap: _people >= p.bookingMaxParty ? null : () => setState(() => _people++)),
      ]),
      const SizedBox(height: S.l),
      const Label('Occasion · if you like'),
      const SizedBox(height: S.xs),
      Wrap(spacing: S.xs, runSpacing: S.xs, children: [
        for (final e in occasionWord.entries)
          BdChip(e.value, active: _occasion == e.key, onTap: () => setState(() => _occasion = _occasion == e.key ? null : e.key)),
      ]),
      const SizedBox(height: S.l),
      const Label('A note · if you like'),
      const SizedBox(height: S.xs),
      GlassField(controller: _note, hint: 'A high chair, a quiet corner…', maxLength: 160, maxLines: 2),
      const SizedBox(height: S.s),
      Text('${p.name} sees your display name and party size — never your number or your diary.', style: T.caption(bd)),
      if (_error != null) ...[
        const SizedBox(height: S.s),
        Text(_error!, style: T.sans(bd, size: 14, color: bd.tone(Tone.late))),
      ],
      const SizedBox(height: S.l),
      BdButton(
        _slot == null ? 'Pick a time' : (p.bookingsAuto ? 'Book it' : 'Ask for a table'),
        kind: BtnKind.accent,
        busy: _busy,
        onTap: _slot == null ? null : _go,
      ),
      if (!p.bookingsAuto && _slot != null)
        Padding(
          padding: const EdgeInsets.only(top: S.s),
          child: Text('${p.name} confirms each table — you\'ll see it on your calendar.', style: T.caption(bd), textAlign: TextAlign.center),
        ),
      const SizedBox(height: S.m),
    ]);
  }
}

String _clock(DateTime at, String? country) {
  final w = venueWall(at, country);
  return clockWords(w.hour * 60 + w.minute);
}

// ── the queue ────────────────────────────────────────────────────────────────
Future<void> showQueueSheet(BuildContext context, VenuePage page) async {
  final place = await showBdSheet<int>(context, title: 'The queue at ${page.name}', builder: (_) => QueueSheet(page: page));
  if (place == null || !context.mounted) return;
  toast(context, '${place == 1 ? 'You\'re next in line' : 'You\'re ${ordinal(place)} in line'}. Your calendar shows when your table\'s ready.', tone: ToastTone.success);
}

class QueueSheet extends StatefulWidget {
  final VenuePage page;
  final Future<int> Function(int people)? send;
  const QueueSheet({super.key, required this.page, this.send});
  @override
  State<QueueSheet> createState() => _QueueSheetState();
}

class _QueueSheetState extends State<QueueSheet> {
  int _people = 2;
  final _id = newId();
  bool _busy = false;
  String? _error;

  Future<void> _go() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final place = widget.send != null ? await widget.send!(_people) : await GoingOutApi.joinQueue(id: _id, slug: widget.page.slug, people: _people);
      if (mounted) Navigator.of(context).pop(place);
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = goingOutError(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final bd = context.bd;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text('Join tonight\'s line without standing at the door. When the host is ready for you, your phone says so.', style: T.bodyMuted(bd)),
      const SizedBox(height: S.l),
      Row(children: [
        const Expanded(child: Label('People')),
        IconBtn(Ph.minus, glass: true, size: 18, tooltip: 'Fewer people', onTap: _people <= 1 ? null : () => setState(() => _people--)),
        SizedBox(
          width: 44,
          child: Semantics(
            liveRegion: true,
            label: '$_people ${_people == 1 ? 'person' : 'people'}',
            excludeSemantics: true,
            child: Text('$_people', textAlign: TextAlign.center, style: T.sans(bd, size: 20, weight: FontWeight.w600).copyWith(fontFeatures: T.tnum)),
          ),
        ),
        IconBtn(Ph.plus, glass: true, size: 18, tooltip: 'More people', onTap: _people >= 20 ? null : () => setState(() => _people++)),
      ]),
      const SizedBox(height: S.s),
      Text('${widget.page.name} sees your display name and party size, for tonight only.', style: T.caption(bd)),
      if (_error != null) ...[
        const SizedBox(height: S.s),
        Text(_error!, style: T.sans(bd, size: 14, color: bd.tone(Tone.late))),
      ],
      const SizedBox(height: S.l),
      BdButton('Join the queue', kind: BtnKind.accent, busy: _busy, onTap: _go),
      const SizedBox(height: S.m),
    ]);
  }
}

// ── a word after ─────────────────────────────────────────────────────────────
Future<void> showFeedbackSheet(BuildContext context, {required String venue, required String slug}) async {
  final sent = await showBdSheet<bool>(context, title: 'How was $venue?', builder: (_) => FeedbackSheet(venue: venue, slug: slug));
  if (sent == true && context.mounted) toast(context, 'Sent to $venue — thank you.', tone: ToastTone.success);
}

class FeedbackSheet extends StatefulWidget {
  final String venue;
  final String slug;
  final Future<void> Function(String feeling, String? note, bool named)? send;
  const FeedbackSheet({super.key, required this.venue, required this.slug, this.send});
  @override
  State<FeedbackSheet> createState() => _FeedbackSheetState();
}

class _FeedbackSheetState extends State<FeedbackSheet> {
  String? _feeling;
  bool _named = false;
  final _note = TextEditingController();
  final _id = newId();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _go() async {
    final f = _feeling;
    if (f == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final note = _note.text.trim().isEmpty ? null : _note.text.trim();
      if (widget.send != null) {
        await widget.send!(f, note, _named);
      } else {
        await GoingOutApi.leaveFeedback(id: _id, slug: widget.slug, feeling: f, note: note, named: _named);
      }
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = goingOutError(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final bd = context.bd;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Wrap(spacing: S.xs, runSpacing: S.xs, children: [
        for (final e in feelingWord.entries) BdChip(e.value, active: _feeling == e.key, onTap: () => setState(() => _feeling = e.key)),
      ]),
      const SizedBox(height: S.l),
      const Label('Anything to tell them · if you like'),
      const SizedBox(height: S.xs),
      GlassField(controller: _note, hint: 'The window table was perfect…', maxLength: 400, maxLines: 4),
      const SizedBox(height: S.s),
      SettingRow(
        title: 'Let them know it\'s me',
        hint: _named ? 'They\'ll see your display name with it.' : 'Anonymous — they see only what you wrote.',
        trailing: BdToggle(on: _named, label: 'Let them know it\'s me', onChanged: (v) => setState(() => _named = v)),
      ),
      const SizedBox(height: S.s),
      Text('Only ${widget.venue} reads this. It\'s never public, and nobody earns anything for writing it.', style: T.caption(bd)),
      if (_error != null) ...[
        const SizedBox(height: S.s),
        Text(_error!, style: T.sans(bd, size: 14, color: bd.tone(Tone.late))),
      ],
      const SizedBox(height: S.l),
      BdButton(_feeling == null ? 'Pick how it went' : 'Send to ${widget.venue}', kind: BtnKind.accent, busy: _busy, onTap: _feeling == null ? null : _go),
      const SizedBox(height: S.m),
    ]);
  }
}

// ── cards ────────────────────────────────────────────────────────────────────
/// A row in the going-out style: a round icon, two lines, an optional action.
class _OutRow extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final bool lit;
  final VoidCallback? onTap;
  final Widget? trailing;
  const _OutRow({required this.icon, required this.title, required this.subtitle, this.lit = false, this.onTap, this.trailing});
  @override
  Widget build(BuildContext context) {
    final bd = context.bd;
    return Pulse(
      active: lit,
      color: bd.accent,
      child: Glass(
        onTap: onTap,
        semanticLabel: onTap == null ? null : '$title. $subtitle',
        padding: const EdgeInsets.fromLTRB(S.l, S.l, S.m, S.l),
        child: Row(children: [
          Container(
            width: 40,
            height: 40,
            alignment: Alignment.center,
            decoration: BoxDecoration(shape: BoxShape.circle, color: bd.accent.withValues(alpha: lit ? .28 : .16)),
            child: Icon(icon, size: 20, color: bd.accentText),
          ),
          const SizedBox(width: S.m),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: T.row(bd, color: lit ? bd.accentText : null)),
              const SizedBox(height: 2),
              Text(subtitle, style: T.caption(bd)),
            ]),
          ),
          if (trailing != null) trailing! else if (onTap != null) Icon(Ph.caretRight, size: 16, color: bd.faint),
        ]),
      ),
    );
  }
}

class QueueCard extends StatelessWidget {
  final MyQueue queue;
  final VoidCallback? onTap;
  final VoidCallback? onLeave;
  const QueueCard({super.key, required this.queue, this.onTap, this.onLeave});
  @override
  Widget build(BuildContext context) {
    final q = queue;
    return _OutRow(
      icon: q.ready ? Ph.bellRinging : Ph.hourglass,
      lit: q.ready,
      title: q.ready ? 'Your table at ${q.venue} is ready' : '${q.words} at ${q.venue}',
      subtitle: q.ready ? 'Head to the host — party of ${q.party}.' : 'Party of ${q.party} · your phone says when it\'s ready.',
      onTap: onTap,
      trailing: onLeave == null ? null : TextAction('Leave', faint: true, size: 13, onTap: onLeave),
    );
  }
}

class BookingCard extends StatelessWidget {
  final MyBooking booking;
  final VoidCallback? onTap;
  final VoidCallback? onCancel;

  /// "Running late" — offered from 3 hours before the table until an hour after.
  final VoidCallback? onLate;
  final DateTime? now;
  const BookingCard({super.key, required this.booking, this.onTap, this.onCancel, this.onLate, this.now});
  @override
  Widget build(BuildContext context) {
    final b = booking;
    final t = now ?? appNow();
    final late = onLate != null && b.canRunLate(t);
    final actions = [
      if (late) SheetAction('Running late', icon: Ph.clock, onTap: onLate!),
      if (onCancel != null) SheetAction('Cancel the table', icon: Ph.xCircle, destructive: true, onTap: onCancel!),
    ];
    return _OutRow(
      icon: Ph.calendarCheck,
      title: '${b.venue} · ${b.when(t)}',
      subtitle: [
        '${b.party} ${b.party == 1 ? 'person' : 'people'}',
        if (b.occasion != null) occasionWord[b.occasion] ?? b.occasion!,
        b.statusWords,
        if (b.lateMin != null) 'you said ${b.lateMin} min late',
      ].join(' · '),
      onTap: onTap,
      trailing: actions.isEmpty
          ? null
          : actions.length == 1
              ? TextAction(late ? 'Running late' : 'Cancel', accent: late, faint: !late, size: 13, onTap: actions.single.onTap)
              : IconBtn(Ph.dotsThree, tooltip: 'Your table at ${b.venue}', onTap: () => showActions(context, title: '${b.venue} · ${b.when(t)}', actions: actions)),
    );
  }
}

/// "Running late?" — pick how late; the host sees it on the booking at once.
Future<void> showRunningLate(BuildContext context, MyBooking b) async {
  final mins = await showBdSheet<int>(context, title: 'Running late?', builder: (_) => RunningLateSheet(booking: b));
  if (mins != null && context.mounted) toast(context, 'Told ${b.venue} you\'re running $mins minutes late.', tone: ToastTone.success);
}

class RunningLateSheet extends StatefulWidget {
  final MyBooking booking;
  final Future<void> Function(int minutes)? send;
  const RunningLateSheet({super.key, required this.booking, this.send});
  @override
  State<RunningLateSheet> createState() => _RunningLateSheetState();
}

class _RunningLateSheetState extends State<RunningLateSheet> {
  static const _choices = [5, 10, 15, 20, 30, 45, 60];
  late int? _mins = widget.booking.lateMin;
  bool _busy = false;
  String? _error;

  Future<void> _go() async {
    final m = _mins;
    if (m == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      widget.send != null ? await widget.send!(m) : await GoingOutApi.runningLate(widget.booking.id, m);
      if (mounted) Navigator.of(context).pop(m);
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = goingOutError(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final bd = context.bd;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text('${widget.booking.venue} will see it on your booking, so they keep your table.', style: T.bodyMuted(bd)),
      const SizedBox(height: S.l),
      Wrap(spacing: S.xs, runSpacing: S.xs, children: [
        for (final m in _choices) BdChip('$m min', active: _mins == m, onTap: () => setState(() => _mins = m)),
      ]),
      if (_error != null) ...[
        const SizedBox(height: S.s),
        Text(_error!, style: T.sans(bd, size: 14, color: bd.tone(Tone.late))),
      ],
      const SizedBox(height: S.l),
      BdButton(_mins == null ? 'How late?' : 'Tell them', kind: BtnKind.accent, busy: _busy, onTap: _mins == null ? null : _go),
      const SizedBox(height: S.m),
    ]);
  }
}

/// A credit you have at a place: what's left and when it runs out.
class CreditRow extends StatelessWidget {
  final MyCredit credit;
  final DateTime? now;
  const CreditRow({super.key, required this.credit, this.now});
  @override
  Widget build(BuildContext context) {
    final c = credit;
    final t = (now ?? appNow());
    return GroupTile(
      icon: c.reason == 'goodwill' ? Ph.handHeart : Ph.wallet,
      title: '${formatMoney(c.live ? c.remaining : c.amount, c.currency, true)} at ${c.venue}',
      subtitle: [
        c.reason == 'goodwill' ? (c.note ?? 'from the place') : 'cashback',
        switch (c.state) { 'used' => 'spent', 'expired' => 'ran out', _ => creditExpiryWords(c.expiresAt, t) },
        if (c.live && c.remaining < c.amount) 'of ${formatMoney(c.amount, c.currency, true)}',
      ].join(' · '),
    );
  }
}

Future<void> _cancel(BuildContext context, MyBooking b) async {
  var yes = false;
  await showActions(
    context,
    title: 'Cancel your table at ${b.venue}?',
    message: 'They\'ll see it cancelled, so the table can go to someone else.',
    actions: [SheetAction('Cancel the table', destructive: true, onTap: () => yes = true)],
  );
  if (!yes) return;
  try {
    await GoingOutApi.cancel(b.id);
    if (context.mounted) toast(context, 'Cancelled — thanks for letting them know.');
  } catch (e) {
    if (context.mounted) toast(context, goingOutError(e), tone: ToastTone.error);
  }
}

Future<void> _leave(BuildContext context, MyQueue q) async {
  try {
    await GoingOutApi.leaveQueue(q.id);
    if (context.mounted) toast(context, 'You\'ve left the queue at ${q.venue}.');
  } catch (e) {
    if (context.mounted) toast(context, goingOutError(e), tone: ToastTone.error);
  }
}

/// The calendar's going-out line: the queue you're in (and the moment your table's
/// ready), your next table, a place that would like to know how it went. Nothing when
/// there's nothing — it never nags.
class GoingOutCard extends StatefulWidget {
  /// Tests: the glance without the cloud.
  final GoingOutGlance? preview;
  const GoingOutCard({super.key, this.preview});
  @override
  State<GoingOutCard> createState() => _GoingOutCardState();
}

class _GoingOutCardState extends State<GoingOutCard> {
  static const _every = Duration(seconds: 15);
  final _tick = Rev();
  Timer? _timer;
  String? _lastQueueStatus;

  @override
  void dispose() {
    _timer?.cancel();
    _tick.dispose();
    super.dispose();
  }

  Future<GoingOutGlance> _load() async {
    final g = await GoingOutGlance.load();
    _watch(g);
    unawaited(ReminderStore.instance.armGoingOut(g.bookings, g.credits));
    return g;
  }

  /// While you're in a queue, ask again every 15 seconds; say so the moment it's ready.
  void _watch(GoingOutGlance g) {
    final q = g.queue;
    if (q != null && _timer == null) {
      _timer = Timer.periodic(_every, (_) {
        // Not while the calendar tab is hidden or the app is in the background.
        final awake = WidgetsBinding.instance.lifecycleState == null || WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
        if (mounted && awake && TickerMode.valuesOf(context).enabled) _tick.bump();
      });
    } else if (q == null) {
      _timer?.cancel();
      _timer = null;
    }
    final was = _lastQueueStatus;
    _lastQueueStatus = q?.status;
    if (q != null && q.ready && was == 'waiting' && mounted) {
      HapticFeedback.heavyImpact();
      toast(context, 'Your table at ${q.venue} is ready — head to the host.', tone: ToastTone.success);
    }
  }

  void _openAll() => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const GoingOutScreen()));

  Widget _cards(GoingOutGlance g) {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (g.queue != null) ...[QueueCard(queue: g.queue!, onTap: _openAll), const SizedBox(height: S.m)],
      if (g.next != null) ...[BookingCard(booking: g.next!, onTap: _openAll, onLate: () => showRunningLate(context, g.next!)), const SizedBox(height: S.m)],
      if (g.credit != null) ...[
        _OutRow(
          icon: Ph.wallet,
          title: '${formatMoney(g.credit!.remaining, g.credit!.currency, true)} credit at ${g.credit!.venue}',
          subtitle: '${creditExpiryWords(g.credit!.expiresAt, appNow())} — show your guest card when you pay.',
          onTap: _openAll,
        ),
        const SizedBox(height: S.m),
      ],
      if (g.ask != null) ...[
        _OutRow(
          icon: Ph.chatCircle,
          title: 'How was ${g.ask!.venue}?',
          subtitle: 'A private word for them — only they read it.',
          onTap: () => showFeedbackSheet(context, venue: g.ask!.venue, slug: g.ask!.slug),
        ),
        const SizedBox(height: S.m),
      ],
    ]);
  }

  @override
  Widget build(BuildContext context) {
    if (widget.preview != null) return _cards(widget.preview!);
    return ListenableBuilder(
      listenable: auth,
      builder: (context, _) {
        if (db == null || !auth.isAuthed) return const SizedBox.shrink();
        return Loader<GoingOutGlance>(
          refresh: Listenable.merge([goingOutRev, _tick]),
          load: _load,
          builder: (context, g, _) => g == null || g.isEmpty ? const SizedBox.shrink() : _cards(g),
        );
      },
    );
  }
}

// ── going out: everything in one place ───────────────────────────────────────
typedef GoingOutData = ({List<MyBooking> bookings, List<MyQueue> queue, List<MyFeedback> words, List<MyCredit> credit});

Future<GoingOutData> _loadAll() async {
  final r = await Future.wait([GoingOutApi.bookings(), GoingOutApi.queue(), GoingOutApi.feedback(), WalletApi.mine()]);
  final d = (bookings: r[0] as List<MyBooking>, queue: r[1] as List<MyQueue>, words: r[2] as List<MyFeedback>, credit: r[3] as List<MyCredit>);
  unawaited(ReminderStore.instance.armGoingOut(d.bookings, d.credit));
  return d;
}

class GoingOutScreen extends StatelessWidget {
  final GoingOutData? preview;
  final DateTime? now;
  const GoingOutScreen({super.key, this.preview, this.now});

  @override
  Widget build(BuildContext context) {
    if (preview != null) return _page(context, preview!);
    if (db == null || !auth.isAuthed) {
      return const SubPage(
        title: 'Going out',
        child: EmptyNote('Sign in to book tables and join queues from your phone.', icon: Ph.calendarCheck),
      );
    }
    return Loader<GoingOutData>(
      refresh: goingOutRev,
      load: _loadAll,
      cacheKey: 'going-out:${auth.meId}',
      failed: (context, retry) => SubPage(title: 'Going out', child: LoadError(onRetry: retry)),
      builder: (context, d, loading) => d == null
          ? const SubPage(title: 'Going out', child: Column(children: [Skeleton(height: 80), SizedBox(height: S.m), Skeleton(height: 80)]))
          : _page(context, d),
    );
  }

  Widget _page(BuildContext context, GoingOutData d) {
    final bd = context.bd;
    final t = (now ?? appNow()).toUtc();
    final ahead = d.bookings.where((b) => b.upcoming(t)).toList()..sort((a, b) => a.startsAt.compareTo(b.startsAt));
    final before = d.bookings.where((b) => !b.upcoming(t)).toList();
    return SubPage(
      title: 'Going out',
      subtitle: 'Your tables, your place in a queue, your credit, and what you told places.',
      onRefresh: () async => goingOutRev.bump(),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (d.queue.isNotEmpty) ...[
          const SectionHeader('In the queue', padding: EdgeInsets.only(bottom: S.m)),
          for (final q in d.queue) ...[QueueCard(queue: q, onLeave: () => _leave(context, q)), const SizedBox(height: S.s)],
        ],
        SectionHeader('Tables', padding: d.queue.isEmpty ? const EdgeInsets.only(bottom: S.m) : const EdgeInsets.only(top: S.section, bottom: S.m)),
        if (ahead.isEmpty)
          EmptyNote(
            'No tables booked. Find a place in Discover and book from its page.',
            icon: Ph.calendarBlank,
            action: 'Discover',
            onAction: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const DiscoverScreen())),
          )
        else
          for (final b in ahead) ...[BookingCard(booking: b, now: now, onCancel: () => _cancel(context, b), onLate: () => showRunningLate(context, b)), const SizedBox(height: S.s)],
        if (before.isNotEmpty) ...[
          const SectionHeader('Earlier'),
          Group(children: [
            for (final b in before)
              GroupTile(
                title: b.venue,
                subtitle: '${b.when(t)} · ${b.statusWords}',
              ),
          ]),
        ],
        if (d.credit.isNotEmpty) ...[
          SectionHeader('Your credit', action: 'Guest card', onAction: () => showGuestCard(context)),
          Group(
            footer: 'Cashback and credit from a place, to spend there by its date. Show your guest card when you pay.',
            children: [for (final c in d.credit) CreditRow(credit: c, now: now)],
          ),
        ],
        if (d.words.isNotEmpty) ...[
          const SectionHeader('What you told places'),
          for (final f in d.words) ...[
            Glass(
              padding: const EdgeInsets.all(S.l),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Row(children: [
                  Expanded(child: Text(f.venue, style: T.row(bd))),
                  Text(feelingWord[f.feeling] ?? f.feeling, style: T.sans(bd, size: 13, weight: FontWeight.w500, color: bd.muted)),
                ]),
                if (f.note != null) ...[const SizedBox(height: S.xs), Text(f.note!, style: T.body(bd, color: bd.muted))],
                const SizedBox(height: S.xs),
                Text(f.named ? 'With your name' : 'Anonymous', style: T.caption(bd)),
                if (f.reply != null) ...[
                  const SizedBox(height: S.m),
                  Container(
                    padding: const EdgeInsets.fromLTRB(S.m, S.s, S.m, S.s),
                    decoration: BoxDecoration(border: Border(left: BorderSide(color: bd.accent, width: 2))),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Label('${f.venue} replied'),
                      const SizedBox(height: 2),
                      Text(f.reply!, style: T.body(bd)),
                    ]),
                  ),
                ],
              ]),
            ),
            const SizedBox(height: S.s),
          ],
        ],
        Padding(
          padding: const EdgeInsets.fromLTRB(S.xs, S.l, S.xs, 0),
          child: Text('A place sees your display name on a table or in a queue — never your number or your diary. What you tell a place stays with them.', style: T.caption(bd)),
        ),
      ]),
    );
  }
}
