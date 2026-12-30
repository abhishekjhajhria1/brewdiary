// The place's clock, its hours, and the times a guest can book (supabase/061). The
// database's within_hours() is the authority; these cases are the ones it answers.
import 'package:brewdiary_core/going_out.dart';
import 'package:test/test.dart';

void main() {
  // Friday evening into Saturday, Sunday lunch; closed the rest.
  final hours = parseHours({
    '5': ['18:00', '01:00'],
    '7': ['12:00', '15:00'],
    '9': ['18:00', '23:00'], // not a day
    '3': ['25:00', '23:00'], // not a time
  });
  // 2026-03-13 is a Friday.
  DateTime ist(int d, int h, [int m = 0]) => DateTime.utc(2026, 3, d, h, m).subtract(const Duration(minutes: 330));

  test('hours: only well-formed days survive, and they round-trip', () {
    expect(hours.keys.toList()..sort(), [5, 7]);
    expect(hours[5], (open: 18 * 60, close: 60));
    expect(hoursToJson(hours), {'5': ['18:00', '01:00'], '7': ['12:00', '15:00']});
    expect(parseHours(null), isEmpty);
    expect(parseHours('nope'), isEmpty);
  });

  test('the place\'s clock: India never moves, the UK and Europe keep summer time', () {
    expect(venueOffsetMinutes('IN', DateTime.utc(2026, 1, 1)), 330);
    expect(venueOffsetMinutes('IN', DateTime.utc(2026, 7, 1)), 330);
    expect(venueOffsetMinutes('GB', DateTime.utc(2026, 1, 15)), 0);
    expect(venueOffsetMinutes('GB', DateTime.utc(2026, 7, 15)), 60);
    expect(venueOffsetMinutes('DE', DateTime.utc(2026, 7, 15)), 120);
    // 2026: summer time from 29 March 01:00 UTC to 25 October 01:00 UTC.
    expect(venueOffsetMinutes('GB', DateTime.utc(2026, 3, 29, 0, 59)), 0);
    expect(venueOffsetMinutes('GB', DateTime.utc(2026, 3, 29, 1)), 60);
    expect(venueOffsetMinutes('FR', DateTime.utc(2026, 10, 25, 0, 59)), 120);
    expect(venueOffsetMinutes('FR', DateTime.utc(2026, 10, 25, 1)), 60);
    expect(venueOffsetMinutes('ZZ', DateTime.utc(2026, 7, 15)), 0, reason: 'unlisted reads as UTC, like venue_tz()');
    expect(venueOffsetMinutes(null, DateTime.utc(2026, 7, 15)), 0);
  });

  test('a wall-clock time at the place and back', () {
    final at = fromVenueWall(DateTime.utc(2026, 7, 10, 20, 30), 'GB');
    expect(at, DateTime.utc(2026, 7, 10, 19, 30));
    expect(venueWall(at, 'GB').hour, 20);
    expect(fromVenueWall(DateTime.utc(2026, 3, 13, 20), 'IN'), DateTime.utc(2026, 3, 13, 14, 30));
  });

  test('open or not — the twin of within_hours()', () {
    expect(withinHours(hours, ist(13, 19), 'IN'), isTrue, reason: 'Friday evening');
    expect(withinHours(hours, ist(14, 0, 30), 'IN'), isTrue, reason: 'Friday\'s night runs past midnight');
    expect(withinHours(hours, ist(14, 1), 'IN'), isFalse, reason: 'closing time');
    expect(withinHours(hours, ist(13, 17, 59), 'IN'), isFalse);
    expect(withinHours(hours, ist(15, 14), 'IN'), isTrue, reason: 'Sunday lunch');
    expect(withinHours(hours, ist(15, 15), 'IN'), isFalse);
    expect(withinHours(hours, ist(11, 20), 'IN'), isFalse, reason: 'closed Wednesday');
    expect(withinHours(const {}, ist(11, 4), 'IN'), isTrue, reason: 'no hours set: any time');
    // Sunday's hours close the same afternoon, so nothing spills into Monday.
    expect(withinHours(hours, ist(16, 0, 30), 'IN'), isFalse);
  });

  test('the words for a time and a day', () {
    expect(clockWords(18 * 60), '6 pm');
    expect(clockWords(18 * 60 + 30), '6:30 pm');
    expect(clockWords(0), 'midnight');
    expect(clockWords(12 * 60), 'noon');
    expect(clockWords(9 * 60 + 5), '9:05 am');
    expect(clockWords(24 * 60 + 60), '1 am');
    expect(openingWords(hours[5]!), '6 pm – 1 am');
    expect(weekHours(hours).map((d) => '${weekdayShort(d.day)} ${d.words}').toList(),
        ['Mon closed', 'Tue closed', 'Wed closed', 'Thu closed', 'Fri 6 pm – 1 am', 'Sat closed', 'Sun noon – 3 pm']);
  });

  test('one line for the page: open now, opens at, closed', () {
    expect(hoursLine(hours, ist(13, 19), 'IN'), 'Open now · until 1 am');
    expect(hoursLine(hours, ist(14, 0, 30), 'IN'), 'Open now · until 1 am');
    expect(hoursLine(hours, ist(13, 10), 'IN'), 'Opens at 6 pm');
    expect(hoursLine(hours, ist(14, 2), 'IN'), 'Closed now · opens tomorrow at noon');
    expect(hoursLine(hours, ist(11, 20), 'IN'), 'Closed now · opens Friday at 6 pm');
    expect(hoursLine(const {}, ist(11, 20), 'IN'), '', reason: 'no hours: say nothing rather than guess');
  });

  test('times to book: the evening, past midnight where the hours go, 15 minutes ahead at least', () {
    final fri = DateTime.utc(2026, 3, 13);
    final slots = bookingSlots(hours, day: fri, country: 'IN', now: ist(13, 10));
    expect(slots.first, ist(13, 18));
    expect(slots.last, ist(14, 0, 30), reason: 'the last booking is half an hour before closing');
    expect(slots, hasLength(14));
    expect(slots.every((s) => withinHours(hours, s, 'IN')), isTrue);

    final late = bookingSlots(hours, day: fri, country: 'IN', now: ist(13, 19, 10));
    expect(late.first, ist(13, 19, 30), reason: '19:10 + 15 minutes rounds up to the next half hour');

    expect(bookingSlots(hours, day: DateTime.utc(2026, 3, 11), country: 'IN', now: ist(10, 10)), isEmpty, reason: 'closed Wednesday');
    expect(bookingSlots(hours, day: fri, country: 'IN', now: ist(14, 1)), isEmpty, reason: 'that evening is over');

    final any = bookingSlots(const {}, day: fri, country: 'IN', now: ist(12, 10));
    expect(any.first, ist(13, 12));
    expect(any.last, ist(13, 23));
  });

  test('times to book never go past 60 days', () {
    final far = bookingSlots(const {}, day: DateTime.utc(2026, 6, 1), country: 'IN', now: ist(13, 10));
    expect(far, isEmpty);
  });

  test('bookable days skip the days it\'s closed', () {
    final days = bookableDays(hours, country: 'IN', now: ist(13, 10), count: 4);
    expect(days.map((d) => d.weekday).toList(), [5, 7, 5, 7]);
    expect(bookingDayWords(days.first, country: 'IN', now: ist(13, 10)), 'Today');
    expect(bookingDayWords(days[1], country: 'IN', now: ist(13, 10)), 'Sun 15 Mar');
    expect(bookingDayWords(DateTime.utc(2026, 3, 14), country: 'IN', now: ist(13, 10)), 'Tomorrow');
    expect(bookingWhenWords(ist(13, 20, 30), country: 'IN', now: ist(13, 10)), 'Today, 8:30 pm');
  });

  test('the fixed lists have words, and a price band is a mark, not a price', () {
    expect(highlightWord, hasLength(11));
    expect(feelingWord.keys, ['loved', 'good', 'okay', 'not_great']);
    expect(occasionWord.keys, containsAll(['birthday', 'anniversary', 'date', 'work', 'celebration']));
    expect(priceBandMark(3, '₹'), '₹₹₹');
    expect(priceBandMark(9, '₹'), '₹₹₹₹');
    expect(priceBandWord[1], 'easy on the pocket');
  });
}
