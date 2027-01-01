import 'package:flutter/material.dart';
import 'package:flutter_client/models/movie.dart';
import 'package:flutter_client/services/quick_play_state.dart';
import 'package:flutter_client/services/saved_movies_service.dart';
import 'package:flutter_client/services/tmdb_service.dart';
import 'package:flutter_client/widgets/hero_main_button.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Movie _movie(String id, {String type = 'movie'}) => Movie(
      id: id,
      title: 'Title $id',
      year: 2026,
      rating: '8',
      voteCount: 1,
      description: '',
      type: type,
      inCinemas: false,
    );

/// The home slideshow's white button (Resume on a title being watched), and
/// Popcorn's Top Rated row.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await SavedMoviesService().init();
  });

  test('Resume only for a title being watched', () async {
    final service = SavedMoviesService();
    await service.addToHistory(_movie('1'), progress: 0.4);
    await service.addToHistory(_movie('2'), progress: 0.97);
    expect(heroResumable(_movie('1'))?.progress, 0.4,
        reason: 'as history has it, with its place');
    expect(heroResumable(_movie('2')), isNull, reason: 'watched');
    expect(heroResumable(_movie('3')), isNull, reason: 'never opened');
    expect(heroResumable(_movie('1', type: 'tv')), isNull,
        reason: 'a series with the same number is another title');
  });

  testWidgets('More Info, Resume, and the ring while it starts',
      (tester) async {
    var pressed = 0;
    Widget button(bool resume) => MaterialApp(
          home: Center(
            child: HeroMainButton(
              movie: _movie('1'),
              resume: resume,
              onPressed: () => pressed++,
            ),
          ),
        );
    await tester.pumpWidget(button(false));
    expect(find.text('More Info'), findsOneWidget);
    await tester.pumpWidget(button(true));
    final still = tester.getSize(find.byType(ElevatedButton));
    expect(find.text('Resume'), findsOneWidget);
    expect(find.byIcon(Icons.play_arrow_rounded), findsOneWidget);

    addTearDown(() => quickPlayStarting.value = null);
    quickPlayStarting.value = _movie('2').storageKey;
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsNothing,
        reason: 'another title starting');
    quickPlayStarting.value = _movie('1').storageKey;
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(tester.getSize(find.byType(ElevatedButton)), still);
    await tester.tap(find.byType(HeroMainButton));
    expect(pressed, 1, reason: 'pressed again, it gives up');
  });

  test('Top Rated: a film, a series, in turn, each once', () {
    final row = TMDBService.inTurn(
      [_movie('1'), _movie('2'), _movie('2'), _movie('3')],
      [_movie('1', type: 'tv')],
    );
    expect([for (final m in row) '${m.type}${m.id}'],
        ['movie1', 'tv1', 'movie2', 'movie3']);
  });
}
