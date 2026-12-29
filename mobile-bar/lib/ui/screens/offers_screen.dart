// Offers and cashback (062): what a place runs to bring people in and back — a DISCOUNT
// ("20% off the bill", "₹300 off over ₹1,500") or CASHBACK as credit here with a date to
// spend it by — with a cap, a minimum bill, days and happy hours on the place's clock,
// and an end date. Guests see them on the place's page and in Discover; staff apply one
// when they settle a bill and the server works the numbers out. Below: how each did, the
// credit book, and goodwill credit for a guest ("sorry about the wait").
import 'package:flutter/material.dart';

import 'package:brewdiary_core/money.dart' show currencySymbol;

import '../../data/backend.dart';
import '../../data/models.dart';
import '../../data/prefs.dart';
import '../theme.dart';
import '../widgets/bits.dart';
import '../widgets/common.dart';
import '../widgets/page.dart';

class OffersScreen extends StatelessWidget {
  final Venue venue;
  const OffersScreen({super.key, required this.venue});

  Future<void> _edit(BuildContext context, [Offer? o]) async {
    await showBdSheet<bool>(context, title: o == null ? 'A new offer' : 'Change the offer', builder: (_) => OfferEditor(venue: venue, offer: o));
  }

  @override
  Widget build(BuildContext context) {
    final bd = context.bd;
    final v = venue;
    return Scaffold(
      body: Ambient(
        child: ScrollPage(
          title: 'Offers & cashback',
          subtitle: v.name,
          back: true,
          tabBar: false,
          onRefresh: () async => offersRev.bump(),
          children: [
            Loader<List<Offer>>(
              cacheKey: 'offers:${v.id}',
              load: () => Backend.i.offers(v.id),
              refresh: offersRev,
              retry: true,
              builder: (context, list, loading) {
                if (list == null) return const Skeleton(height: 160);
                final now = DateTime.now();
                return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  if (list.isEmpty)
                    const EmptyNote('No offers yet. A discount or cashback shows on your page and in Discover — and your staff apply it when they settle the bill.', icon: Ph.tag)
                  else
                    Group(children: [
                      for (final o in list)
                        GroupTile(
                          icon: o.isCashback ? Ph.wallet : Ph.tag,
                          title: '${o.headline(v.currency)} · ${o.title}',
                          subtitle: [
                            o.details(v.currency),
                            if (!o.active) 'switched off' else if (offerLive(o, now, v.country)) 'on now',
                          ].where((x) => x.isNotEmpty).join(' · '),
                          trailing: BdToggle(on: o.active, label: o.title, onChanged: (on) => runAction(context, () => Backend.i.setOfferActive(o.id, on))),
                          onTap: () => _edit(context, o),
                        ),
                    ]),
                  const SizedBox(height: S.m),
                  BdButton('New offer', icon: Ph.plus, kind: BtnKind.accent, onTap: () => _edit(context)),
                ]);
              },
            ),
            const SectionHeader('How they did · last 30 days'),
            Loader<List<OfferStat>>(
              cacheKey: 'offer-stats:${v.id}',
              load: () => Backend.i.offerStats(v.id),
              refresh: offersRev,
              builder: (context, stats, _) {
                final used = (stats ?? const <OfferStat>[]).where((s) => s.bills > 0).toList();
                if (used.isEmpty) return Text('Nothing yet — bills settled with an offer show here.', style: T.caption(bd));
                return Group(children: [
                  for (final s in used)
                    GroupTile(
                      title: s.title,
                      subtitle: [
                        '${s.bills} ${s.bills == 1 ? 'bill' : 'bills'}',
                        'sales ${money(s.sales, v.currency)}',
                        if (s.discount > 0) 'given ${money(s.discount, v.currency)} off',
                        if (s.cashback > 0) 'gave ${money(s.cashback, v.currency)} back',
                      ].join(' · '),
                    ),
                ]);
              },
            ),
            const SectionHeader('Credit'),
            Loader<CreditTotals>(
              cacheKey: 'credit-totals:${v.id}',
              load: () => Backend.i.creditTotals(v.id),
              refresh: offersRev,
              builder: (context, c, _) {
                final t = c ?? const CreditTotals();
                return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Group(children: [
                    GroupTile(title: 'Out with guests now', trailing: Text(money(t.outstanding, v.currency), style: T.row(bd).copyWith(fontFeatures: T.tnum))),
                    GroupTile(title: 'Given · 30 days', trailing: Text(money(t.given30, v.currency), style: T.row(bd).copyWith(fontFeatures: T.tnum))),
                    GroupTile(title: 'Spent here · 30 days', trailing: Text(money(t.spent30, v.currency), style: T.row(bd).copyWith(fontFeatures: T.tnum))),
                    GroupTile(title: 'Ran out unspent · 30 days', trailing: Text(money(t.expired30, v.currency), style: T.row(bd, color: bd.muted).copyWith(fontFeatures: T.tnum))),
                  ]),
                  const SizedBox(height: S.m),
                  BdButton('Give a guest credit', icon: Ph.handHeart, kind: BtnKind.secondary, onTap: () => showBdSheet<bool>(context, title: 'Give credit', builder: (_) => GoodwillSheet(venue: v))),
                  Padding(
                    padding: const EdgeInsets.only(top: S.s),
                    child: Text('Credit is for this place only and runs out on its date. Staff take it off a bill when the guest shows their card.', style: T.caption(bd)),
                  ),
                ]);
              },
            ),
          ],
        ),
      ),
    );
  }
}

/// Make or change an offer.
class OfferEditor extends StatefulWidget {
  final Venue venue;
  final Offer? offer;
  const OfferEditor({super.key, required this.venue, this.offer});
  @override
  State<OfferEditor> createState() => _OfferEditorState();
}

class _OfferEditorState extends State<OfferEditor> {
  late final Offer? _o = widget.offer;
  late final _title = TextEditingController(text: _o?.title ?? '');
  late final _value = TextEditingController(text: _o == null ? '' : _num(_o.value));
  late final _max = TextEditingController(text: _o?.maxAmount == null ? '' : _num(_o!.maxAmount!));
  late final _min = TextEditingController(text: (_o?.minBill ?? 0) > 0 ? _num(_o!.minBill) : '');
  late final _from = TextEditingController(text: _o?.fromTime ?? '');
  late final _to = TextEditingController(text: _o?.toTime ?? '');
  late final _terms = TextEditingController(text: _o?.terms ?? '');
  late String _kind = _o?.kind ?? 'discount';
  late String _type = _o?.valueType ?? 'percent';
  late String _covers = _o?.appliesTo ?? 'all';
  late final Set<int> _days = {...?_o?.days};
  late bool _window = _o?.fromTime != null;
  late int _creditDays = _o?.creditDays ?? 30;
  late DateTime? _ends = _o?.endsOn;
  bool _busy = false;
  String? _error;

  static String _num(double x) => x == x.roundToDouble() ? x.toStringAsFixed(0) : x.toStringAsFixed(2);

  @override
  void dispose() {
    for (final c in [_title, _value, _max, _min, _from, _to, _terms]) {
      c.dispose();
    }
    super.dispose();
  }

  Offer? _build() {
    final v = double.tryParse(_value.text.trim());
    if (v == null || v <= 0) {
      setState(() => _error = _type == 'percent' ? 'How many percent?' : 'How much?');
      return null;
    }
    final hhmm = RegExp(r'^([01]\d|2[0-3]):[0-5]\d$');
    if (_window && (!hhmm.hasMatch(_from.text.trim()) || !hhmm.hasMatch(_to.text.trim()))) {
      setState(() => _error = 'Times as 18:00 and 20:00.');
      return null;
    }
    final title = _title.text.trim().isEmpty ? (_kind == 'cashback' ? '${_num(v)}${_type == 'percent' ? '%' : ''} back as credit' : '${_num(v)}${_type == 'percent' ? '%' : ''} off') : _title.text.trim();
    return Offer(
      id: _o?.id ?? '',
      title: title,
      kind: _kind,
      valueType: _type,
      value: v,
      maxAmount: double.tryParse(_max.text.trim()),
      minBill: double.tryParse(_min.text.trim()) ?? 0,
      appliesTo: _covers,
      days: _days.toList()..sort(),
      fromTime: _window ? _from.text.trim() : null,
      toTime: _window ? _to.text.trim() : null,
      endsOn: _ends,
      creditDays: _creditDays,
      terms: _terms.text.trim().isEmpty ? null : _terms.text.trim(),
      active: _o?.active ?? true,
    );
  }

  Future<void> _save() async {
    final o = _build();
    if (o == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await Backend.i.saveOffer(widget.venue.id, o);
      if (mounted) Navigator.pop(context, true);
    } on BackendError catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = e.message;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final bd = context.bd;
    final cur = widget.venue.currency;
    final preview = () {
      final v = double.tryParse(_value.text.trim());
      if (v == null || v <= 0) return null;
      return Offer(title: '', kind: _kind, valueType: _type, value: v, maxAmount: double.tryParse(_max.text.trim()), minBill: double.tryParse(_min.text.trim()) ?? 0, appliesTo: _covers, days: _days.toList(), fromTime: _window ? _from.text.trim() : null, toTime: _window ? _to.text.trim() : null, endsOn: _ends, creditDays: _creditDays);
    }();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Segmented<String>(options: const [('discount', 'Discount'), ('cashback', 'Cashback')], value: _kind, onChanged: (k) => setState(() => _kind = k)),
      const SizedBox(height: S.m),
      Row(children: [
        Expanded(child: LineField(controller: _value, label: _type == 'percent' ? 'Percent' : 'Amount', keyboard: const TextInputType.numberWithOptions(decimal: true), onChanged: (_) => setState(() {}))),
        const SizedBox(width: S.m),
        Segmented<String>(compact: true, options: [('percent', '%'), ('flat', currencySymbol(cur))], value: _type, onChanged: (t) => setState(() => _type = t)),
      ]),
      const SizedBox(height: S.s),
      Row(children: [
        Expanded(child: LineField(controller: _max, label: 'Up to (optional)', keyboard: const TextInputType.numberWithOptions(decimal: true), onChanged: (_) => setState(() {}))),
        const SizedBox(width: S.m),
        Expanded(child: LineField(controller: _min, label: 'Bills over (optional)', keyboard: const TextInputType.numberWithOptions(decimal: true), onChanged: (_) => setState(() {}))),
      ]),
      const SizedBox(height: S.s),
      LineField(controller: _title, label: 'Title (optional)', hint: 'Happy hours · 20% off', maxLength: 60),
      const SizedBox(height: S.m),
      Text('COVERS', style: T.label(bd)),
      const SizedBox(height: S.xs),
      Wrap(spacing: S.s, runSpacing: S.s, children: [
        BdChip('The whole bill', active: _covers == 'all', onTap: () => setState(() => _covers = 'all')),
        BdChip('Food and soft drinks', active: _covers == 'food_soft', onTap: () => setState(() => _covers = 'food_soft')),
      ]),
      const SizedBox(height: S.m),
      Text('DAYS · NONE PICKED IS EVERY DAY', style: T.label(bd)),
      const SizedBox(height: S.xs),
      Wrap(spacing: S.xs, runSpacing: S.xs, children: [
        for (var d = 1; d <= 7; d++)
          BdChip(const ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'][d - 1], active: _days.contains(d), onTap: () => setState(() => _days.contains(d) ? _days.remove(d) : _days.add(d))),
      ]),
      const SizedBox(height: S.s),
      SettingRow(title: 'Only some hours', hint: 'Happy hours, on your own clock', trailing: BdToggle(on: _window, label: 'Only some hours', onChanged: (on) => setState(() => _window = on))),
      if (_window)
        Row(children: [
          Expanded(child: LineField(controller: _from, label: 'From', hint: '18:00', keyboard: TextInputType.datetime, onChanged: (_) => setState(() {}))),
          const SizedBox(width: S.m),
          Expanded(child: LineField(controller: _to, label: 'Until', hint: '20:00', keyboard: TextInputType.datetime, onChanged: (_) => setState(() {}))),
        ]),
      const SizedBox(height: S.m),
      Text('RUNS', style: T.label(bd)),
      const SizedBox(height: S.xs),
      Wrap(spacing: S.s, runSpacing: S.s, children: [
        BdChip('Until I stop it', active: _ends == null, onTap: () => setState(() => _ends = null)),
        for (final (label, days) in const [('A week', 7), ('A month', 30), ('Three months', 90)])
          BdChip(label, active: _ends != null && _ends!.difference(DateTime.now()).inDays.abs() == days - 1, onTap: () => setState(() => _ends = DateTime.now().add(Duration(days: days - 1)))),
      ]),
      if (_kind == 'cashback') ...[
        const SizedBox(height: S.m),
        Text('CREDIT TO SPEND WITHIN', style: T.label(bd)),
        const SizedBox(height: S.xs),
        Wrap(spacing: S.s, runSpacing: S.s, children: [
          for (final d in const [7, 14, 30, 60, 90]) BdChip('$d days', active: _creditDays == d, onTap: () => setState(() => _creditDays = d)),
        ]),
      ],
      const SizedBox(height: S.m),
      LineField(controller: _terms, label: 'Terms (optional)', hint: 'Not with other offers', maxLength: 200),
      if (preview != null) ...[
        const SizedBox(height: S.m),
        Glass(
          padding: const EdgeInsets.all(S.m),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('GUESTS SEE', style: T.label(bd)),
            const SizedBox(height: 2),
            Text(preview.headline(cur), style: T.serif(bd, size: 22)),
            Text(preview.details(cur), style: T.caption(bd)),
          ]),
        ),
      ],
      if (_error != null) ...[
        const SizedBox(height: S.s),
        Text(_error!, style: T.sans(bd, size: 14, color: bd.tone(Tone.late))),
      ],
      const SizedBox(height: S.l),
      BdButton(widget.offer == null ? 'Start the offer' : 'Save', kind: BtnKind.accent, busy: _busy, onTap: _save),
      const SizedBox(height: S.m),
    ]);
  }
}

/// A manager gives a guest credit ("sorry about the wait").
class GoodwillSheet extends StatefulWidget {
  final Venue venue;
  const GoodwillSheet({super.key, required this.venue});
  @override
  State<GoodwillSheet> createState() => _GoodwillSheetState();
}

class _GoodwillSheetState extends State<GoodwillSheet> {
  final _code = TextEditingController();
  final _amount = TextEditingController();
  final _note = TextEditingController();
  int _days = 30;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _code.dispose();
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _go() async {
    final a = double.tryParse(_amount.text.trim());
    if (_code.text.trim().length != 6 || a == null || a <= 0) {
      setState(() => _error = 'The 6-letter code on their card, and an amount.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final until = await Backend.i.goodwillCredit(widget.venue.id, _code.text.trim(), a, note: _note.text.trim().isEmpty ? null : _note.text.trim(), days: _days);
      if (!mounted) return;
      Navigator.pop(context, true);
      toast(context, 'Given — ${money(a, widget.venue.currency)}, ${creditExpiryWords(until, DateTime.now())}.', tone: ToastTone.success);
    } on BackendError catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = e.message;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final bd = context.bd;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      LineField(controller: _code, label: 'The code on their card', hint: 'K7P2QX', caps: TextCapitalization.characters, maxLength: 6),
      const SizedBox(height: S.s),
      LineField(controller: _amount, label: 'Credit', keyboard: const TextInputType.numberWithOptions(decimal: true)),
      const SizedBox(height: S.s),
      LineField(controller: _note, label: 'Why (they see it)', hint: 'Sorry about the wait', maxLength: 120),
      const SizedBox(height: S.m),
      Text('TO SPEND WITHIN', style: T.label(bd)),
      const SizedBox(height: S.xs),
      Wrap(spacing: S.s, runSpacing: S.s, children: [
        for (final d in const [7, 14, 30, 60, 90]) BdChip('$d days', active: _days == d, onTap: () => setState(() => _days = d)),
      ]),
      if (_error != null) ...[
        const SizedBox(height: S.s),
        Text(_error!, style: T.sans(bd, size: 14, color: bd.tone(Tone.late))),
      ],
      const SizedBox(height: S.l),
      BdButton('Give the credit', kind: BtnKind.accent, busy: _busy, onTap: _go),
      const SizedBox(height: S.m),
    ]);
  }
}
