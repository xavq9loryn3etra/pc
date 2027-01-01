import 'package:flutter_client/services/tmdb_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group("a season's picture", () {
    Map p(String path, {String? words, double vote = 5, int width = 2000}) => {
          'file_path': path,
          'iso_639_1': words,
          'vote_average': vote,
          'width': width,
        };

    test('the best without words, sharp enough', () {
      expect(
          TMDBService.bestSeasonPicture([
            p('/words', words: 'en', vote: 9),
            p('/small', vote: 8, width: 680),
            p('/good', vote: 6),
            p('/fine'),
          ]),
          '/good');
    });

    test('none: the series keeps its own', () {
      expect(TMDBService.bestSeasonPicture([p('/words', words: 'en')]), isNull);
      expect(TMDBService.bestSeasonPicture(const []), isNull);
      expect(TMDBService.bestSeasonPicture(null), isNull);
    });
  });
}
