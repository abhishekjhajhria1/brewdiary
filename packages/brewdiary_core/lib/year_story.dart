// Your year, as a story: the numbers behind the full-screen look-back the guest app plays
// at the end of the year (and any time from You). Worked out from the diary's entries,
// never stored — like everything else in derive.dart.
//
// App-only for now (the maintainer asked for the phone apps first); a website twin would
// live next to src/lib/derive.ts with these same test cases.
import 'date.dart';
import 'derive.dart';
import 'types.dart';

typedef Named = ({String name, int count});

class YearStory {
  final int year;

  /// Days with anything in the diary (a dry day counts — it keeps the streak).
  final int nights;

  /// Drinks logged (dry days aside).
  final int drinks;

  /// Different drinks.
  final int kinds;

  /// The longest run of days in a row with something logged, inside the year.
  final int longestRun;
  final int dryDays;

  /// The most-poured drinks, most first (up to three).
  final List<Named> topDrinks;

  /// Places, most-visited first (up to three), and how many different ones.
  final List<Named> topPlaces;
  final int places;

  /// The words you used most for how it felt (up to three).
  final List<String> words;

  /// Drinks per month, January first (12 numbers).
  final List<int> months;

  /// 1–12, or null when nothing was logged.
  final int? busiestMonth;

  /// The year's first drink, and its day.
  final String? firstDrink;
  final String? firstDate;

  /// Nights you wrote down who you were with.
  final int withFriends;

  /// Day key → entries that day, for the year's mosaic.
  final Map<String, int> counts;

  const YearStory({
    required this.year,
    this.nights = 0,
    this.drinks = 0,
    this.kinds = 0,
    this.longestRun = 0,
    this.dryDays = 0,
    this.topDrinks = const [],
    this.topPlaces = const [],
    this.places = 0,
    this.words = const [],
    this.months = const [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
    this.busiestMonth,
    this.firstDrink,
    this.firstDate,
    this.withFriends = 0,
    this.counts = const {},
  });

  bool get isEmpty => nights == 0;
  Named? get topDrink => topDrinks.isEmpty ? null : topDrinks.first;
  Named? get topPlace => topPlaces.isEmpty ? null : topPlaces.first;
}

const monthNamesLong = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];

List<Named> _top(Iterable<String> names, int n) {
  final count = <String, int>{};
  final casing = <String, String>{};
  for (final raw in names) {
    final name = raw.trim();
    if (name.isEmpty) continue;
    final k = name.toLowerCase();
    count[k] = (count[k] ?? 0) + 1;
    casing.putIfAbsent(k, () => name);
  }
  final keys = count.keys.toList()..sort((a, b) => count[b]!.compareTo(count[a]!) != 0 ? count[b]!.compareTo(count[a]!) : a.compareTo(b));
  return [for (final k in keys.take(n)) (name: casing[k]!, count: count[k]!)];
}

/// The story of [year] from the whole diary.
YearStory yearStory(List<Entry> allEntries, int year) {
  final prefix = '$year-';
  final inYear = allEntries.where((e) => e.date.startsWith(prefix)).toList()..sort((a, b) => a.date != b.date ? a.date.compareTo(b.date) : a.createdAt.compareTo(b.createdAt));
  if (inYear.isEmpty) return YearStory(year: year);
  final drinks = drinkEntries(inYear);
  final logged = loggedDates(inYear).keys.toSet();

  // The longest run of consecutive logged days.
  final days = logged.toList()..sort();
  var longest = 0, run = 0;
  DateTime? prev;
  for (final k in days) {
    final d = parseKey(k);
    run = (prev != null && d.difference(prev).inDays == 1) ? run + 1 : 1;
    if (run > longest) longest = run;
    prev = d;
  }

  final months = List.filled(12, 0);
  for (final e in drinks) {
    months[parseKey(e.date).month - 1]++;
  }
  int? busiest;
  for (var m = 0; m < 12; m++) {
    if (months[m] > 0 && (busiest == null || months[m] > months[busiest - 1])) busiest = m + 1;
  }

  final venues = drinks.map((e) => e.venue ?? '').where((v) => v.trim().isNotEmpty);
  final first = drinks.isEmpty ? null : drinks.first;
  return YearStory(
    year: year,
    nights: logged.length,
    drinks: drinks.length,
    kinds: drinks.map((e) => e.drink.trim().toLowerCase()).where((s) => s.isNotEmpty).toSet().length,
    longestRun: longest,
    dryDays: dryDates(inYear).length,
    topDrinks: _top(drinks.map((e) => e.drink), 3),
    topPlaces: _top(venues, 3),
    places: venues.map((v) => v.trim().toLowerCase()).toSet().length,
    words: lexicon(inYear).take(3).map((m) => m.word).toList(),
    months: months,
    busiestMonth: busiest,
    firstDrink: first?.drink.trim(),
    firstDate: first?.date,
    withFriends: drinks.where((e) => (e.whoWith ?? const []).isNotEmpty).map((e) => e.date).toSet().length,
    counts: countsByDate(inYear),
  );
}

/// The story's season: December, and the first half of January (for last year).
bool yearStorySeason(DateTime now) => now.month == 12 || (now.month == 1 && now.day <= 15);

/// Which year the season's story is about.
int yearStoryYear(DateTime now) => now.month == 1 ? now.year - 1 : now.year;
