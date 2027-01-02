import 'dart:ui';

import 'package:flutter_client/models/movie.dart';
import 'package:flutter_client/services/trending_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Movie film(double? ratio) => Movie(
        id: '1',
        title: 'Film',
        year: 2026,
        rating: '0',
        voteCount: 0,
        description: '',
        type: 'movie',
        inCinemas: false,
        logoUrl: 'https://image.tmdb.org/t/p/w500/l.png',
        logoAspectRatio: ratio,
      );
  String size(String? url) => url!.split('/')[5];

  test('a logo is fetched just big enough for its place', () {
    // A PC's home and title page (469 and 250 pixels), a phone's (700).
    expect(Movie.logoSize(469), 500);
    expect(Movie.logoSize(250), 300);
    expect(Movie.logoSize(700), 780);
    // Never the original.
    expect(Movie.logoSize(9000), 1920);
    expect(Movie.logoSize(9000, small: true), 780);
  });

  test('its height and shape say how wide', () {
    final views = PlatformDispatcher.instance.views;
    final ratio = views.isEmpty ? 1.0 : views.first.devicePixelRatio;
    expect(size(film(2).logoForHeight(150 / ratio)), 'w300');
    expect(size(film(6).logoForHeight(150 / ratio)), 'w1280');
    // No shape known: taken as wide.
    expect(size(film(null).logoForHeight(150 / ratio)), 'w780');
    expect(size(film(6).logoForHeight(150 / ratio, maxWidth: 400 / ratio)),
        'w500');
  });

  test('a slide saved with the original logo gets a smaller one', () {
    final item = TrendingItem.fromJson({
      'title': 'Film',
      'subtitle': '',
      'imageUrl': 'https://image.tmdb.org/t/p/original/p.jpg',
      'logoUrl': 'https://image.tmdb.org/t/p/original/l.png',
    });
    expect(item.logoUrl, 'https://image.tmdb.org/t/p/w780/l.png');
  });

  test('the start screen logo grows with a big window only', () {
    expect(TrendingService.slideLogoScale(const Size(400, 900)), 1);
    expect(TrendingService.slideLogoScale(const Size(2048, 1152)), 1.75);
  });
}
