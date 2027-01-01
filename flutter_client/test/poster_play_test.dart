import 'package:flutter/material.dart';
import 'package:flutter_client/models/movie.dart';
import 'package:flutter_client/widgets/movie_poster.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Movie film(double? progress) => Movie(
        id: '1',
        title: 'A Film',
        year: 2024,
        rating: '7.0',
        voteCount: 10,
        description: '',
        type: 'movie',
        inCinemas: false,
        progress: progress,
      );

  Future<({int taps, int plays})> pump(WidgetTester tester, double? progress,
      {bool withPlay = true, bool tapPlay = false}) async {
    var taps = 0, plays = 0;
    await tester.pumpWidget(MaterialApp(
      home: Center(
        child: MoviePoster(
          movie: film(progress),
          onTap: () => taps++,
          onPlay: withPlay ? () => plays++ : null,
        ),
      ),
    ));
    if (tapPlay) {
      await tester.tap(find.byTooltip('Resume'));
      await tester.pump();
    }
    return (taps: taps, plays: plays);
  }

  testWidgets('part-way watched: a play button that plays', (tester) async {
    final r = await pump(tester, 0.4, tapPlay: true);
    expect(r.plays, 1);
    expect(r.taps, 0, reason: "the title's page mustn't open too");
  });

  testWidgets('a finger-sized button, clear of the edges', (tester) async {
    await pump(tester, 0.4);
    final poster = tester.getRect(find.byType(MoviePoster));
    final target = tester.getRect(find.byTooltip('Resume'));
    expect(target.width, 44);
    expect(target.height, 44);
    final circle = tester.getRect(find.byWidgetPredicate((w) =>
        w is Container &&
        w.decoration is BoxDecoration &&
        (w.decoration as BoxDecoration).shape == BoxShape.circle));
    expect(circle.width, 28);
    expect(poster.bottom - circle.bottom, 8);
    expect(circle.left - poster.left, 8);
  });

  testWidgets(
      'not started yet (a series moved on to its next episode): '
      'the play button and an empty bar', (tester) async {
    for (final progress in [null, 0.0]) {
      final r = await pump(tester, progress, tapPlay: true);
      expect(r.plays, 1);
      final bar = find.byWidgetPredicate((w) =>
          w is FractionallySizedBox && w.widthFactor == 0.0);
      expect(bar, findsOneWidget);
    }
  });

  testWidgets("a series' label sits above the bar, which stays full length",
      (tester) async {
    Future<Rect> bar(Movie movie) async {
      await tester.pumpWidget(MaterialApp(
        home: Center(
          child: SizedBox(
            width: 121,
            child: MoviePoster(key: UniqueKey(), movie: movie, onPlay: () {}),
          ),
        ),
      ));
      return tester.getRect(find
          .ancestor(
              of: find.byType(FractionallySizedBox),
              matching: find.byType(Container))
          .first);
    }

    final filmBar = await bar(film(0.4));
    for (final (season, episode) in [(5, 1), (12, 24), (22, 1100)]) {
      final seriesBar = await bar(Movie(
        id: '2',
        title: 'A Series',
        year: 2024,
        rating: '7.0',
        voteCount: 10,
        description: '',
        type: 'tv',
        inCinemas: false,
        progress: 0.4,
        currentSeason: season,
        currentEpisode: episode,
      ));
      final label = tester.getRect(find.text('S$season · E$episode'));
      expect(seriesBar.width, filmBar.width);
      expect(label.bottom, lessThan(seriesBar.top));
      expect(label.left, seriesBar.left);
      // Centred on the play button, and never taller than it together.
      final button = tester.getRect(find.byWidgetPredicate((w) =>
          w is Container &&
          w.decoration is BoxDecoration &&
          (w.decoration as BoxDecoration).shape == BoxShape.circle));
      expect((label.top + seriesBar.bottom) / 2,
          moreOrLessEquals(button.center.dy, epsilon: 0.5));
      expect(label.top, greaterThanOrEqualTo(button.top));
      expect(seriesBar.bottom, lessThanOrEqualTo(button.bottom));
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('no play button when watched, or not asked for',
      (tester) async {
    await pump(tester, null, withPlay: false);
    expect(find.byTooltip('Resume'), findsNothing);
    await pump(tester, 0.97);
    expect(find.byTooltip('Resume'), findsNothing);
    await pump(tester, 0.4, withPlay: false);
    expect(find.byTooltip('Resume'), findsNothing);
  });
}
