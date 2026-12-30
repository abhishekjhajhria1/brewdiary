// Offers and cashback (supabase/062): a place's discount or cashback, in words both apps
// show, and the bill maths — the twin of public.offer_live() and public.bill_math(). The
// DATABASE is the authority (settle_tab() works the bill out again and keeps it); this
// copy lets the phone say "20% off · up to ₹500 · Mon–Thu 6–8 pm" and lets the venue
// app's test stand-in behave like the server.
import 'going_out.dart';
import 'money.dart';

class Offer {
  final String id;
  final String title;

  /// discount | cashback
  final String kind;

  /// percent | flat
  final String valueType;
  final double value;
  final double? maxAmount;
  final double minBill;

  /// all | food_soft
  final String appliesTo;

  /// ISO weekdays (1 = Monday); empty = every day.
  final List<int> days;
  final String? fromTime;
  final String? toTime;
  final DateTime? startsOn;
  final DateTime? endsOn;

  /// Cashback: days to spend the credit.
  final int creditDays;
  final String? terms;
  final bool active;

  /// From a place's page: on right now (the server's answer).
  final bool? liveNow;
  const Offer({
    this.id = '',
    required this.title,
    required this.kind,
    this.valueType = 'percent',
    required this.value,
    this.maxAmount,
    this.minBill = 0,
    this.appliesTo = 'all',
    this.days = const [],
    this.fromTime,
    this.toTime,
    this.startsOn,
    this.endsOn,
    this.creditDays = 30,
    this.terms,
    this.active = true,
    this.liveNow,
  });

  bool get isCashback => kind == 'cashback';
  bool get isPercent => valueType == 'percent';

  static double _num(Object? v, [double or = 0]) => v is num ? v.toDouble() : (double.tryParse('$v') ?? or);
  static DateTime? _date(Object? v) => v == null ? null : DateTime.tryParse('$v');

  factory Offer.fromJson(Map<String, dynamic> j) => Offer(
        id: (j['id'] as String?) ?? '',
        title: '${j['title']}',
        kind: (j['kind'] as String?) ?? 'discount',
        valueType: (j['value_type'] as String?) ?? 'percent',
        value: _num(j['value']),
        maxAmount: j['max_amount'] == null ? null : _num(j['max_amount']),
        minBill: _num(j['min_bill']),
        appliesTo: (j['applies_to'] as String?) ?? 'all',
        days: [for (final d in (j['days'] as List? ?? const [])) (d as num).toInt()],
        fromTime: j['from_time'] as String?,
        toTime: j['to_time'] as String?,
        startsOn: _date(j['starts_on']),
        endsOn: _date(j['ends_on']),
        creditDays: (_num(j['credit_days'], 30)).toInt(),
        terms: j['terms'] as String?,
        active: j['active'] != false,
        liveNow: j['live_now'] as bool?,
      );

  /// What save_offer() takes.
  Map<String, Object?> toJson() => {
        'id': id,
        'title': title.trim(),
        'kind': kind,
        'value_type': valueType,
        'value': value,
        'max_amount': maxAmount,
        'min_bill': minBill,
        'applies_to': appliesTo,
        'days': days,
        'from_time': fromTime,
        'to_time': toTime,
        'starts_on': startsOn == null ? null : _day(startsOn!),
        'ends_on': endsOn == null ? null : _day(endsOn!),
        'credit_days': creditDays,
        'terms': (terms ?? '').trim().isEmpty ? null : terms!.trim(),
        'active': active,
      };

  static String _day(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  Offer copyWith({bool? active, String? title}) => Offer(
        id: id,
        title: title ?? this.title,
        kind: kind,
        valueType: valueType,
        value: value,
        maxAmount: maxAmount,
        minBill: minBill,
        appliesTo: appliesTo,
        days: days,
        fromTime: fromTime,
        toTime: toTime,
        startsOn: startsOn,
        endsOn: endsOn,
        creditDays: creditDays,
        terms: terms,
        active: active ?? this.active,
        liveNow: liveNow,
      );

  /// "20% off", "₹300 off", "10% back as credit", "₹200 back as credit".
  String headline(String currency) {
    final v = isPercent ? '${_trim(value)}%' : formatMoney(value, currency, true);
    return isCashback ? '$v back as credit' : '$v off';
  }

  /// "up to ₹500 · on bills over ₹1,500 · Mon–Thu, 6 pm – 8 pm · until 31 Jan · spend within 30 days"
  String details(String currency, {bool alcoholCovered = true}) => [
        if (maxAmount != null) 'up to ${formatMoney(maxAmount!, currency, true)}',
        if (minBill > 0) 'on bills over ${formatMoney(minBill, currency, true)}',
        if (appliesTo == 'food_soft' || !alcoholCovered) 'food and soft drinks',
        when,
        if (endsOn != null) 'until ${_short(endsOn!)}',
        if (isCashback) 'spend within $creditDays ${creditDays == 1 ? 'day' : 'days'}',
      ].where((s) => s.isNotEmpty).join(' · ');

  /// "every day", "Mon–Thu, 6 pm – 8 pm", "weekends".
  String get when {
    final d = daysWords(days);
    if (fromTime == null || toTime == null) return d;
    final f = _mins(fromTime!), t = _mins(toTime!);
    return '$d, ${clockWords(f)} – ${clockWords(t)}';
  }
}

String _trim(double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);
int _mins(String hhmm) => int.parse(hhmm.substring(0, 2)) * 60 + int.parse(hhmm.substring(3, 5));
const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
String _short(DateTime d) => '${d.day} ${_months[d.month - 1]}';

/// "every day", "weekdays", "weekends", "Mon–Thu", "Mon, Wed, Fri".
String daysWords(List<int> days) {
  final ds = {...days}.where((d) => d >= 1 && d <= 7).toList()..sort();
  if (ds.isEmpty || ds.length == 7) return 'every day';
  if (ds.join() == '12345') return 'weekdays';
  if (ds.join() == '67') return 'weekends';
  final run = ds.length >= 3 && ds.last - ds.first == ds.length - 1;
  if (run) return '${weekdayShort(ds.first)}–${weekdayShort(ds.last)}';
  return ds.map(weekdayShort).join(', ');
}

/// Is the offer on at [at], on the place's clock? The twin of public.offer_live(): a
/// window like 22:00–02:00 runs past midnight and counts by its start day.
bool offerLive(Offer o, DateTime at, String? country) {
  if (!o.active) return false;
  final w = venueWall(at, country);
  final t = w.hour * 60 + w.minute;
  var day = w.weekday;
  if (o.fromTime != null && o.toTime != null) {
    final f = _mins(o.fromTime!), e = _mins(o.toTime!);
    if (e > f) {
      if (!(t >= f && t < e)) return false;
    } else {
      if (!(t >= f || t < e)) return false;
      if (t < e) day = day == 1 ? 7 : day - 1;
    }
  }
  if (o.days.isNotEmpty && !o.days.contains(day)) return false;
  final date = DateTime.utc(w.year, w.month, w.day);
  if (o.startsOn != null && date.isBefore(DateTime.utc(o.startsOn!.year, o.startsOn!.month, o.startsOn!.day))) return false;
  if (o.endsOn != null && date.isAfter(DateTime.utc(o.endsOn!.year, o.endsOn!.month, o.endsOn!.day))) return false;
  return true;
}

/// One line on the bill: what it came to, and whether it's a drink with alcohol.
typedef BillLine = ({double amount, bool alcohol});

/// The bill with an offer and credit — the twin of public.bill_math().
typedef BillMath = ({double subtotal, double covered, double discount, double creditUsed, double due, double cashback, String? why});

double _r2(double x) => (x * 100).roundToDouble() / 100;

BillMath billMath({
  required List<BillLine> lines,
  Offer? offer,
  required bool alcoholCovered,
  double creditAvailable = 0,
  double wantCredit = 0,
  DateTime? at,
  String? country,
}) {
  final sub = _r2(lines.fold<double>(0, (s, l) => s + l.amount));
  var covered = 0.0, disc = 0.0, cb = 0.0;
  String? why;
  final o = offer;
  if (o != null) {
    if (at != null && !offerLive(o, at, country)) {
      why = 'that offer isn\'t on right now';
    } else {
      final all = o.appliesTo == 'all' && alcoholCovered;
      covered = _r2(lines.where((l) => all || !l.alcohol).fold<double>(0, (s, l) => s + l.amount));
      if (covered < o.minBill) {
        why = 'the offer starts at ${_trim(o.minBill)} on what it covers (this bill has ${_trim(covered)})';
      } else {
        var amt = o.isPercent ? _r2(covered * o.value / 100) : (o.value < covered ? o.value : covered);
        if (o.maxAmount != null && amt > o.maxAmount!) amt = o.maxAmount!;
        if (o.isCashback) {
          cb = amt;
        } else {
          disc = amt;
        }
      }
    }
  }
  var used = wantCredit;
  if (used > creditAvailable) used = creditAvailable;
  if (used > sub - disc) used = sub - disc;
  if (used < 0) used = 0;
  final due = _r2(sub - disc - used);
  if (cb > due) cb = due;
  return (subtotal: sub, covered: covered, discount: _r2(disc), creditUsed: _r2(used), due: due, cashback: _r2(cb), why: why);
}

/// "runs out today", "runs out tomorrow", "runs out in 5 days", "runs out 28 Jan", "ran out".
String creditExpiryWords(DateTime expires, DateTime now) {
  if (!expires.isAfter(now)) return 'ran out';
  final a = DateTime(now.year, now.month, now.day);
  final e = expires.toLocal();
  final b = DateTime(e.year, e.month, e.day);
  final days = b.difference(a).inDays;
  if (days <= 0) return 'runs out today';
  if (days == 1) return 'runs out tomorrow';
  if (days <= 7) return 'runs out in $days days';
  return 'runs out ${_short(b)}';
}
