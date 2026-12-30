// Your year, as a story: worked out from the diary, never stored.
import 'package:brewdiary_core/types.dart';
import 'package:brewdiary_core/year_story.dart';
import 'package:test/test.dart';

var _n = 0;
Entry e(String date, String drink, {String? venue, String? mood, DrinkType? type, List<String>? who}) =>
    Entry(id: 'y${_n++}', date: date, createdAt: '${date}T20:00:00Z', drink: drink, venue: venue, mood: mood, type: type, whoWith: who);

void main() {
  final diary = [
    e('2025-12-31', 'Champagne'), // last year: not in 2026's story
    e('2026-01-02', 'Filter coffee', venue: 'Third Wave'),
    e('2026-01-03', 'Negroni', venue: 'Soka, Bandra', mood: 'smoky'),
    e('2026-01-04', 'negroni', venue: 'soka, bandra', mood: 'smoky', who: ['Mira']),
    e('2026-01-05', 'Dry day', type: DrinkType.none),
    e('2026-01-06', 'Kombucha', mood: 'bright'),
    e('2026-03-10', 'Negroni', venue: 'Soka, Bandra', mood: 'smoky'),
    e('2026-03-10', 'Lime soda', venue: 'Soka, Bandra'),
    e('2026-03-11', 'IPA', venue: 'Toit'),
    e('2026-07-20', 'Filter coffee', venue: 'Third Wave', mood: 'bright'),
  ];

  test('the year\'s numbers', () {
    final s = yearStory(diary, 2026);
    expect(s.isEmpty, isFalse);
    expect(s.nights, 8, reason: 'days with anything — a dry day counts');
    expect(s.drinks, 8);
    expect(s.kinds, 5, reason: 'negroni counts once whatever the casing');
    expect(s.dryDays, 1);
    expect(s.longestRun, 5, reason: '2–6 January, the dry day keeps the run');
    expect(s.firstDrink, 'Filter coffee');
    expect(s.firstDate, '2026-01-02');
    expect(s.withFriends, 1);
  });

  test('drink of the year, places, words — the first spelling wins', () {
    final s = yearStory(diary, 2026);
    expect(s.topDrink, (name: 'Negroni', count: 3));
    expect(s.topDrinks.map((d) => d.name).toList(), ['Negroni', 'Filter coffee', 'IPA']);
    expect(s.topPlace, (name: 'Soka, Bandra', count: 4));
    expect(s.places, 3);
    expect(s.words.first, 'smoky');
  });

  test('months, the busiest one, and the mosaic counts', () {
    final s = yearStory(diary, 2026);
    expect(s.months, [4, 0, 3, 0, 0, 0, 1, 0, 0, 0, 0, 0]);
    expect(s.busiestMonth, 1);
    expect(monthNamesLong[s.busiestMonth! - 1], 'January');
    expect(s.counts['2026-03-10'], 2);
    expect(s.counts.containsKey('2025-12-31'), isFalse);
  });

  test('a year with nothing in it is empty, not an error', () {
    final s = yearStory(diary, 2024);
    expect(s.isEmpty, isTrue);
    expect(s.topDrink, isNull);
    expect(s.busiestMonth, isNull);
    expect(yearStory(const [], 2026).isEmpty, isTrue);
  });

  test('the season: December, and the first half of January for last year', () {
    expect(yearStorySeason(DateTime(2026, 12, 1)), isTrue);
    expect(yearStorySeason(DateTime(2027, 1, 15)), isTrue);
    expect(yearStorySeason(DateTime(2027, 1, 16)), isFalse);
    expect(yearStorySeason(DateTime(2026, 11, 30)), isFalse);
    expect(yearStoryYear(DateTime(2026, 12, 30)), 2026);
    expect(yearStoryYear(DateTime(2027, 1, 3)), 2026);
  });
}
