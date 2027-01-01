import 'package:flutter_client/models/movie.dart';
import 'package:flutter_client/screens/details_screen.dart';
import 'package:flutter_client/services/saved_movies_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Movie series(String id, int seasons) => Movie(
        id: id,
        title: 'A Series',
        year: 2024,
        rating: '7.0',
        voteCount: 10,
        description: '',
        type: 'tv',
        inCinemas: false,
        seasons: [
          for (var i = 0; i <= seasons; i++) // 0: the specials
            Season(id: i, seasonNumber: i, episodeCount: 8),
        ],
      );

  test("a title page's picture: the watched season's, once it's started",
      () async {
    SharedPreferences.setMockInitialValues({});
    final history = SavedMoviesService();
    await history.init();
    final show = series('77001', 5);

    expect(DetailsScreen.pictureSeason(show), isNull, reason: 'not started');
    await history.addToHistory(show, season: 3, episode: 2);
    expect(DetailsScreen.pictureSeason(show), 3);
    await history.addToHistory(show, season: 4, episode: 1);
    expect(DetailsScreen.pictureSeason(show), 4);
    await history.removeFromHistory(show.id, type: 'tv');
    expect(DetailsScreen.pictureSeason(show), isNull);
  });

  test('a series with one season keeps its own', () async {
    SharedPreferences.setMockInitialValues({});
    final show = series('77002', 1);
    await SavedMoviesService().addToHistory(show, season: 1, episode: 2);
    expect(DetailsScreen.pictureSeason(show), isNull);
  });
}
