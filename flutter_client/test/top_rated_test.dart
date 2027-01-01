import 'package:flutter_client/services/tmdb_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Map<String, dynamic> film(int id, String title,
          {double rating = 9, List<int> genres = const [18]}) =>
      {
        'id': id,
        'title': title,
        'poster_path': '/$id.jpg',
        'genre_ids': genres,
        'release_date': '1994-09-23',
        'media_type': 'movie',
        'vote_count': 9000,
        'imdb_rating': rating,
      };
  Map<String, dynamic> show(int id, String name) => {
        'id': id,
        'name': name,
        'poster_path': '/$id.jpg',
        'genre_ids': const [18],
        'first_air_date': '2008-01-20',
        'media_type': 'tv',
        'vote_count': 9000,
      };

  test("the website's order kept, a film and a series in turn", () {
    final row = TMDBService().topRatedByImdb({
      'movies': [
        film(1, 'The Shawshank Redemption', rating: 9.3),
        film(2, 'The Godfather', rating: 9.2),
        film(3, 'The Dark Knight', rating: 9.1),
      ],
      'series': [show(4, 'Breaking Bad'), show(5, 'Band of Brothers')],
    });
    expect([for (final m in row) m.title], [
      'The Shawshank Redemption',
      'Breaking Bad',
      'The Godfather',
      'Band of Brothers',
      'The Dark Knight',
    ]);
    expect([for (final m in row) m.type],
        ['movie', 'tv', 'movie', 'tv', 'movie']);
  });

  test('what Popcorn never shows is left out', () {
    final row = TMDBService().topRatedByImdb({
      'movies': [
        film(1, 'A Documentary', genres: const [99]),
        film(2, 'The Godfather'),
      ],
      'series': const [],
    });
    expect([for (final m in row) m.title], ['The Godfather']);
  });

  test('nothing usable gives nothing, so the backup is used', () {
    for (final data in [null, <String, dynamic>{}, '[]', {'movies': 3}]) {
      expect(TMDBService().topRatedByImdb(data), isEmpty);
    }
  });
}
