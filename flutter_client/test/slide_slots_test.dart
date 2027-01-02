import 'package:flutter_client/enums/app_mode.dart';
import 'package:flutter_client/models/movie.dart';
import 'package:flutter_client/services/slide_pictures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The slideshows' places (start screen and home): only titles whose
/// pictures are on the device, none twice.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  SlideSlots<String> slots(List<String> titles) =>
      SlideSlots(titles, (t) => t.toLowerCase());
  List<String?> showing(SlideSlots<String> s) =>
      [for (var i = 0; i < s.length; i++) s[i]];

  test('blanks are filled with earlier titles, none twice', () {
    final s = slots(['a', 'b', 'c', 'd'])..arrive(0, 'a');
    // 'A' is showing, 'C' is this week's too (kept from last time), 'x'
    // comes twice.
    s.fill(['A', 'x', 'C', 'X', 'y']);
    expect(showing(s), ['a', 'x', 'C', 'y']);
    expect([for (var i = 0; i < 4; i++) s.hasOwn(i)],
        [true, false, false, false]);
  });

  test('too few earlier titles: the place stays empty and is passed over', () {
    final s = slots(['a', 'b', 'c', 'd'])
      ..arrive(0, 'a')
      ..fill(['x']);
    expect(showing(s), ['a', 'x', null, null]);
    expect(s.filled, [0, 1]);
    expect(s.next(1), 0);
    s.arrive(3, 'd');
    expect(s.next(1), 3);
    s.arrive(1, 'b');
    expect(showing(s), ['a', 'b', null, 'd']);
  });

  test('never the same title twice running', () {
    final s = slots(['a', 'b'])..arrive(0, 'a');
    expect(s.next(0, current: 'a'), isNull, reason: 'only this one: it stays');
    expect(s.next(-1, current: 'a'), isNull);
    s.arrive(1, 'b');
    expect(s.next(-1, current: 'a'), 1);
  });

  test("the home's earlier titles are kept with what a slide draws", () async {
    SharedPreferences.setMockInitialValues({});
    Movie movie(int i) => Movie(
          id: '$i',
          title: 'Title $i',
          year: 2026,
          rating: '8.1',
          voteCount: 10,
          description: 'About $i',
          type: i.isEven ? 'movie' : 'tv',
          inCinemas: false,
          backdrop: 'https://image.tmdb.org/t/p/w1280/b$i.jpg',
          textlessPoster: 'https://image.tmdb.org/t/p/w780/t$i.jpg',
          logoUrl: 'https://image.tmdb.org/t/p/w500/l$i.png',
          logoAspectRatio: 2.5,
          genres: const ['Drama', 'Crime'],
          certification: 'PG-13',
          trailerUrl: 'https://youtu.be/$i',
        );
    // All at once, as slides can arrive.
    await Future.wait([
      for (var i = 0; i < 25; i++) HeroStandIns.add(AppMode.movies, movie(i)),
    ]);
    await HeroStandIns.add(AppMode.movies, movie(10));
    final kept = await HeroStandIns.load(AppMode.movies);
    expect(kept.length, 20);
    expect([for (final m in kept.take(3)) m.id], ['10', '24', '23']);
    final m = kept.first, was = movie(10);
    expect(
        [m.storageKey, m.title, m.backdropHighRes, m.textlessPosterHighRes],
        [was.storageKey, was.title, was.backdropHighRes, was.textlessPosterHighRes]);
    expect([m.logoForWidth(200), m.logoAspectRatio, m.genres, m.certification],
        [was.logoForWidth(200), 2.5, was.genres, 'PG-13']);
    expect([m.trailerUrl, m.description], [was.trailerUrl, was.description]);
    expect(await HeroStandIns.load(AppMode.anime), isEmpty);
  });
}
