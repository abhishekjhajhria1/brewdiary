// Offers and cashback (supabase/062): the words and the bill maths, with the cases the
// database's offer_live() and bill_math() answer in scripts/verify-flow.mjs (scene 31).
import 'package:brewdiary_core/offers.dart';
import 'package:test/test.dart';

void main() {
  DateTime ist(int d, int h, [int m = 0]) => DateTime.utc(2026, 3, d, h, m).subtract(const Duration(minutes: 330)); // 13 Mar 2026 is a Friday
  const happy = Offer(title: 'Happy hours', kind: 'discount', value: 20, maxAmount: 500, days: [1, 2, 3, 4], fromTime: '18:00', toTime: '20:00');
  const back = Offer(title: '10% back', kind: 'cashback', value: 10, creditDays: 30);
  const flat = Offer(title: '₹300 off', kind: 'discount', valueType: 'flat', value: 300, minBill: 1500, appliesTo: 'food_soft');

  test('the words: headline and details', () {
    expect(happy.headline('INR'), '20% off');
    expect(back.headline('INR'), '10% back as credit');
    expect(flat.headline('INR'), '₹300 off');
    expect(happy.details('INR'), 'up to ₹500 · Mon–Thu, 6 pm – 8 pm');
    expect(back.details('INR'), 'every day · spend within 30 days');
    expect(flat.details('INR'), 'on bills over ₹1,500 · food and soft drinks · every day');
    expect(happy.details('INR', alcoholCovered: false), contains('food and soft drinks'));
  });

  test('days in words', () {
    expect(daysWords(const []), 'every day');
    expect(daysWords(const [1, 2, 3, 4, 5]), 'weekdays');
    expect(daysWords(const [6, 7]), 'weekends');
    expect(daysWords(const [2, 3, 4]), 'Tue–Thu');
    expect(daysWords(const [1, 3, 5]), 'Mon, Wed, Fri');
    expect(daysWords(const [7, 1, 2, 3, 4, 5, 6]), 'every day');
  });

  test('on right now — the twin of offer_live()', () {
    expect(offerLive(happy, ist(12, 19), 'IN'), isTrue, reason: 'Thursday 7 pm');
    expect(offerLive(happy, ist(12, 20), 'IN'), isFalse, reason: 'the window closes at 8');
    expect(offerLive(happy, ist(13, 19), 'IN'), isFalse, reason: 'not on Fridays');
    expect(offerLive(back, ist(13, 3), 'IN'), isTrue);
    expect(offerLive(back.copyWith(active: false), ist(13, 19), 'IN'), isFalse);
    const late = Offer(title: 'Late', kind: 'discount', value: 10, days: [5], fromTime: '22:00', toTime: '02:00');
    expect(offerLive(late, ist(13, 23), 'IN'), isTrue, reason: 'Friday 11 pm');
    expect(offerLive(late, ist(14, 1), 'IN'), isTrue, reason: 'Saturday 1 am is still Friday\'s window');
    expect(offerLive(late, ist(14, 23), 'IN'), isFalse, reason: 'Saturday night is not Friday');
    final ended = Offer(title: 'x', kind: 'discount', value: 5, endsOn: DateTime(2026, 3, 12));
    expect(offerLive(ended, ist(13, 12), 'IN'), isFalse);
  });

  test('the bill — the same numbers as the database (scene 31)', () {
    const lines = <BillLine>[(amount: 600, alcohol: false), (amount: 700, alcohol: true)];
    final d = billMath(lines: lines, offer: const Offer(title: '20%', kind: 'discount', value: 20, maxAmount: 500), alcoholCovered: true);
    expect((d.subtotal, d.discount, d.due, d.cashback, d.why), (1300.0, 260.0, 1040.0, 0.0, null));
    final c = billMath(lines: lines, offer: back, alcoholCovered: true);
    expect((c.cashback, c.due), (130.0, 1300.0));
    final credit = billMath(lines: const [(amount: 1000, alcohol: false)], offer: const Offer(title: '20%', kind: 'discount', value: 20), alcoholCovered: true, creditAvailable: 130, wantCredit: 100);
    expect((credit.discount, credit.creditUsed, credit.due), (200.0, 100.0, 700.0));
  });

  test('where the law says no to drink offers, an offer covers the food', () {
    const lines = <BillLine>[(amount: 1000, alcohol: false), (amount: 1000, alcohol: true)];
    final uk = billMath(lines: lines, offer: const Offer(title: '20%', kind: 'discount', value: 20), alcoholCovered: false);
    expect((uk.covered, uk.discount), (1000.0, 200.0));
    final soft = billMath(lines: lines, offer: const Offer(title: '20%', kind: 'discount', value: 20, appliesTo: 'food_soft'), alcoholCovered: true);
    expect(soft.covered, 1000.0, reason: 'the place chose food and soft drinks only');
  });

  test('a minimum bill, a cap, credit never past the bill, cashback only on what\'s paid', () {
    final under = billMath(lines: const [(amount: 1200, alcohol: false)], offer: flat, alcoholCovered: true);
    expect(under.why, startsWith('the offer starts at 1500'));
    expect(under.discount, 0);
    final capped = billMath(lines: const [(amount: 5000, alcohol: false)], offer: happy, alcoholCovered: true);
    expect(capped.discount, 500);
    final all = billMath(lines: const [(amount: 300, alcohol: false)], alcoholCovered: true, creditAvailable: 1000, wantCredit: 1000);
    expect((all.creditUsed, all.due), (300.0, 0.0));
    final paidWithCredit = billMath(lines: const [(amount: 1000, alcohol: false)], offer: back, alcoholCovered: true, creditAvailable: 950, wantCredit: 950);
    expect(paidWithCredit.cashback, 50.0, reason: 'cashback is on the ₹50 paid, not the credit spent');
    final notNow = billMath(lines: const [(amount: 1000, alcohol: false)], offer: happy, alcoholCovered: true, at: ist(13, 19), country: 'IN');
    expect(notNow.why, 'that offer isn\'t on right now');
  });

  test('when credit runs out, in words', () {
    final now = DateTime(2026, 3, 13, 10);
    expect(creditExpiryWords(DateTime(2026, 3, 13, 23), now), 'runs out today');
    expect(creditExpiryWords(DateTime(2026, 3, 14, 9), now), 'runs out tomorrow');
    expect(creditExpiryWords(DateTime(2026, 3, 18, 9), now), 'runs out in 5 days');
    expect(creditExpiryWords(DateTime(2026, 4, 12), now), 'runs out 12 Apr');
    expect(creditExpiryWords(DateTime(2026, 3, 13, 9), now), 'ran out');
  });

  test('an offer round-trips through save_offer\'s shape', () {
    final o = Offer.fromJson({...happy.toJson(), 'id': 'o1', 'live_now': true});
    expect((o.id, o.title, o.kind, o.value, o.maxAmount, o.fromTime, o.liveNow), ('o1', 'Happy hours', 'discount', 20.0, 500.0, '18:00', true));
    expect(o.days, [1, 2, 3, 4]);
    expect(Offer.fromJson({'title': 'x', 'kind': 'cashback', 'value': '15', 'ends_on': '2026-04-01'}).endsOn, DateTime(2026, 4, 1));
  });
}
