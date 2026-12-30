// Your page (061): what guests see when they find this place on brewdiary — a few lines
// about it, a price band for two, highlights, opening hours — and whether they can book a
// table or join the queue from their phone.
//
// A page is a DIRECTORY ENTRY, never an offer: there's nowhere here for a discount, a deal
// or a happy hour, and the database won't take one. It shows only once the place is
// verified.
import 'package:flutter/material.dart';

import '../../data/backend.dart';
import '../../data/models.dart';
import '../../data/session.dart';
import '../theme.dart';
import '../widgets/bits.dart';
import '../widgets/common.dart';
import '../widgets/page.dart';
import '../widgets/pickers.dart';

const _days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

class PageSetupScreen extends StatefulWidget {
  final Venue venue;
  const PageSetupScreen({super.key, required this.venue});
  @override
  State<PageSetupScreen> createState() => _PageSetupScreenState();
}

class _PageSetupScreenState extends State<PageSetupScreen> {
  late final _about = TextEditingController(text: widget.venue.about ?? '');
  late int? _band = widget.venue.priceBand;
  late final Set<String> _highlights = {...widget.venue.highlights};
  late final Map<int, (String, String)> _hours = {...widget.venue.hours};
  late bool _bookings = widget.venue.bookingsOpen;
  late bool _auto = widget.venue.bookingsAuto;
  late int _maxParty = widget.venue.bookingMaxParty;
  late bool _queue = widget.venue.queueOpen;
  bool _saving = false;

  @override
  void dispose() {
    _about.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    final ok = await runAction(context, () async {
      await Backend.i.updateVenue(widget.venue.id,
          about: _about.text,
          priceBand: _band ?? 0,
          highlights: highlightWord.keys.where(_highlights.contains).toList(),
          hours: _hours,
          bookingsOpen: _bookings,
          bookingsAuto: _auto,
          bookingMaxParty: _maxParty,
          queueOpen: _queue);
      await Session.instance.refreshVenues();
    }, done: 'Your page is saved.');
    if (!mounted) return;
    setState(() => _saving = false);
    if (ok) Navigator.of(context).maybePop();
  }

  Future<void> _editDay(int day) async {
    final now = DateTime.now();
    DateTime at(String hhmm) => DateTime(now.year, now.month, now.day, int.parse(hhmm.split(':')[0]), int.parse(hhmm.split(':')[1]));
    final cur = _hours[day] ?? ('18:00', '23:30');
    final open = await pickTime(context, at(cur.$1), title: '${_days[day - 1]} — opens');
    if (open == null || !mounted) return;
    final close = await pickTime(context, at(cur.$2), title: '${_days[day - 1]} — closes');
    if (close == null || !mounted) return;
    String hm(DateTime d) => '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
    setState(() => _hours[day] = (hm(open), hm(close)));
  }

  /// Copy one day's hours to every open day.
  void _sameEveryDay(int from) {
    final h = _hours[from];
    if (h == null) return;
    setState(() {
      for (var d = 1; d <= 7; d++) {
        _hours[d] = h;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final bd = context.bd;
    final v = widget.venue;
    return Scaffold(
      body: Ambient(
        child: ScrollPage(
          title: 'Your page',
          subtitle: v.verified ? 'What guests see when they find you on brewdiary.' : 'Guests see it once you\'re verified.',
          back: true,
          tabBar: false,
          children: [
            const SectionHeader('About'),
            LineField(controller: _about, label: 'A few lines about the place', hint: 'Rooftop dinners, a long bar, Sunday jazz.', maxLines: 3, maxLength: 280, caps: TextCapitalization.sentences),
            const SectionHeader('Price for two'),
            Wrap(spacing: S.s, runSpacing: S.s, children: [
              BdChip('Not shown', active: _band == null, onTap: () => setState(() => _band = null)),
              for (var b = 1; b <= 4; b++) BdChip('₹' * b, active: _band == b, onTap: () => setState(() => _band = b)),
            ]),
            Padding(
              padding: const EdgeInsets.only(top: S.xs),
              child: Text('A rough band for a meal or a night out for two — never a drink\'s price or a deal.', style: T.caption(bd)),
            ),
            SectionHeader('Highlights', action: '${_highlights.length}/6'),
            Wrap(spacing: S.s, runSpacing: S.s, children: [
              for (final e in highlightWord.entries)
                BdChip(e.value, active: _highlights.contains(e.key), onTap: () {
                  setState(() {
                    if (_highlights.contains(e.key)) {
                      _highlights.remove(e.key);
                    } else if (_highlights.length < 6) {
                      _highlights.add(e.key);
                    } else {
                      toast(context, 'Six highlights at most — pick the ones that matter most.');
                    }
                  });
                }),
            ]),
            const SectionHeader('Opening hours'),
            Group(children: [
              for (var d = 1; d <= 7; d++)
                SettingRow(
                  title: _days[d - 1],
                  hint: _hours[d] == null ? 'Closed' : '${_hours[d]!.$1} – ${_hours[d]!.$2}${_runsLate(_hours[d]!) ? ' (past midnight)' : ''}',
                  trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                    if (_hours[d] != null) TextAction('Edit', onTap: () => _editDay(d)),
                    BdToggle(
                      on: _hours[d] != null,
                      label: '${_days[d - 1]} open',
                      onChanged: (open) => open ? _editDay(d) : setState(() => _hours.remove(d)),
                    ),
                  ]),
                ),
            ]),
            if (_hours.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: S.xs),
                child: TextAction('Same hours every day', onTap: () => _sameEveryDay(_hours.keys.first)),
              ),
            const SectionHeader('From guests\' phones'),
            Group(children: [
              SettingRow(
                title: 'Take bookings in the app',
                hint: v.verified ? 'Guests ask for a table on your page; you see it on Bookings.' : 'Once you\'re verified.',
                trailing: BdToggle(on: _bookings, label: 'Take bookings in the app', onChanged: (x) => setState(() => _bookings = x)),
              ),
              if (_bookings) ...[
                SettingRow(
                  title: 'Booked straight away',
                  hint: _auto ? 'A request inside your hours is booked at once.' : 'Off: you confirm each one (they wait for your yes).',
                  trailing: BdToggle(on: _auto, label: 'Booked straight away', onChanged: (x) => setState(() => _auto = x)),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: S.m),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('Largest party they can book', style: T.label(bd)),
                    const SizedBox(height: S.s),
                    Wrap(spacing: S.s, runSpacing: S.s, children: [
                      for (final n in const [2, 4, 6, 8, 10, 12, 20]) BdChip('$n', active: _maxParty == n, onTap: () => setState(() => _maxParty = n)),
                    ]),
                  ]),
                ),
              ],
              SettingRow(
                title: 'Let guests join the queue',
                hint: 'From your page, while you have a wait. They see their place in line; Ready tells their phone.',
                trailing: BdToggle(on: _queue, label: 'Let guests join the queue', onChanged: (x) => setState(() => _queue = x)),
              ),
            ]),
            const SizedBox(height: S.xl),
            BdButton(_saving ? 'Saving…' : 'Save', onTap: _saving ? null : _save),
            const SizedBox(height: S.m),
            Text('No phone numbers are asked for: guests book with their brewdiary name, and the name is forgotten 30 days after.', style: T.caption(bd)),
          ],
        ),
      ),
    );
  }

  static bool _runsLate((String, String) h) => h.$2.compareTo(h.$1) <= 0;
}
