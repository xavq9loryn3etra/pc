import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_client/models/movie.dart';
import 'package:flutter_client/services/season_posters.dart';
import 'package:flutter_client/widgets/artwork_glow.dart';
import 'package:flutter_client/widgets/movie_poster.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final posters = SeasonPosters();
  final now = DateTime(2027, 1, 1);

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    posters.reset();
  });

  const seasons = <int, SeasonArt>{
    0: (poster: 'specials', airDate: '2026-12-01'),
    1: (poster: 'one', airDate: '2024-01-01'),
    2: (poster: 'two', airDate: '2026-11-20'),
    3: (poster: 'three', airDate: '2027-06-01'), // announced only
  };

  test('a new season: its poster for three months', () {
    expect(SeasonPosters.newest(seasons, now), 'two');
    expect(SeasonPosters.newest(seasons, DateTime(2027, 3, 1)), isNull);
  });

  test('the main poster for a first season, or a season without one', () {
    expect(
        SeasonPosters.newest(
            {1: (poster: 'one', airDate: '2026-12-25')}, now),
        isNull);
    expect(
        SeasonPosters.newest({
          1: (poster: 'one', airDate: '2024-01-01'),
          2: (poster: null, airDate: '2026-12-25'),
        }, now),
        isNull);
    expect(SeasonPosters.newest({}, now), isNull);
  });

  test('looked up once, and kept on the device', () async {
    var asked = 0;
    posters.ask = (_) async {
      asked++;
      return seasons;
    };
    posters.request('7');
    posters.request('7');
    await Future<void>.delayed(const Duration(milliseconds: 300));
    posters.request('7');
    expect(asked, 1);
    expect(posters.of('7', SeasonPoster.watching, season: 1), 'one');
    expect(posters.of('7', SeasonPoster.watching, season: 9), isNull);
    expect(posters.of('7', SeasonPoster.none, season: 1), isNull);

    posters.reset();
    expect(posters.of('7', SeasonPoster.watching, season: 1), isNull);
    await posters.init();
    expect(posters.of('7', SeasonPoster.watching, season: 1), 'one');
  });

  testWidgets('a card opens on the season being watched, and follows it',
      (tester) async {
    const main = 'https://x.test/main.jpg';
    posters.ask = (_) async => {
          1: (poster: 'https://x.test/s1.jpg', airDate: '2024-01-01'),
          2: (poster: 'https://x.test/s2.jpg', airDate: '2025-01-01'),
        };
    posters.request('7');
    await tester.pump(const Duration(milliseconds: 300));

    Widget card(int season, SeasonPoster kind) => MaterialApp(
          home: Center(
            child: MoviePoster(
              key: ValueKey('$season$kind'),
              movie: Movie(
                id: '7',
                title: 'A Show',
                year: 2024,
                image: main,
                rating: '8',
                voteCount: 1,
                description: '',
                type: 'tv',
                inCinemas: false,
                currentSeason: season,
                currentEpisode: 1,
              ),
              seasonPoster: kind,
            ),
          ),
        );
    Set<String?> shown() => {
          ...tester
              .widgetList<FadingCoverImage>(find.byType(FadingCoverImage))
              .map((w) => w.url),
          ...tester
              .widgetList<CachedNetworkImage>(find.byType(CachedNetworkImage))
              .map((w) => w.imageUrl),
        };

    await tester.pumpWidget(card(2, SeasonPoster.watching));
    expect(shown(), contains('https://x.test/s2.jpg'));
    expect(shown(), isNot(contains(main)));
    await tester.pumpWidget(card(1, SeasonPoster.watching));
    expect(shown(), contains('https://x.test/s1.jpg'));
    // A season it has no poster for, and rows that don't go by season.
    await tester.pumpWidget(card(5, SeasonPoster.watching));
    expect(shown(), contains(main));
    await tester.pumpWidget(card(2, SeasonPoster.none));
    expect(shown(), contains(main));
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });
}
