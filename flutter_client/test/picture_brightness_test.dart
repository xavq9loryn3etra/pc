import 'dart:typed_data';

import 'package:flutter/painting.dart';
import 'package:flutter_client/widgets/movie_poster.dart';
import 'package:flutter_client/widgets/picture_brightness.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  /// A picture 6 across, one brightness (0–255) a row.
  PictureBrightness rows(List<int> values) => PictureBrightness(
        6,
        values.length,
        Uint8List.fromList([
          for (final v in values)
            for (var x = 0; x < 6; x++) ...[v, v, v, 255],
        ]),
      );

  // A phone's header, and a poster (2:3) in it.
  const box = Size(412, 520);
  const poster = Alignment(0, -0.4);

  test('a picture white at the top: bright there, not further down', () {
    final p = rows([255, 255, 255, 20, 20, 20, 20, 20, 20]);
    expect(p.at(18, box, poster), greaterThan(PictureBrightness.brightFrom));
    expect(p.at(300, box, poster), lessThan(PictureBrightness.brightFrom));
  });

  test('a dark picture, or a mid-grey one, keeps the icons light', () {
    for (final v in [0, 60, 128]) {
      expect(rows(List.filled(9, v)).at(18, box, poster),
          lessThan(PictureBrightness.brightFrom));
    }
  });

  test('only the sides count: the middle has no icons', () {
    final p = PictureBrightness(
      6,
      1,
      Uint8List.fromList([
        for (final v in [0, 0, 255, 255, 0, 0]) ...[v, v, v, 255],
      ]),
    );
    expect(p.at(0, const Size(60, 10), Alignment.center), lessThan(0.05));
  });

  test('past the ends of the picture is its first or last row', () {
    final p = rows([255, 255, 255, 255, 255, 255, 255, 255, 0]);
    expect(p.at(-50, box, poster), closeTo(1, 0.01));
    expect(p.at(5000, box, Alignment.bottomCenter), closeTo(0, 0.01));
  });

  test('the brightest spot of a part: only that part counts', () {
    final p = rows([0, 0, 0, 0, 0, 0, 0, 0, 255]);
    expect(
        p.brightestIn(const Rect.fromLTRB(0, 8.5, 6, 9), const Size(6, 9),
            Alignment.center),
        closeTo(1, 0.01));
    expect(
        p.brightestIn(const Rect.fromLTRB(0, 0, 6, 7), const Size(6, 9),
            Alignment.center),
        0);
  });

  test("the home logo's shadow: over bright pictures only", () {
    expect(LogoShade.over(0.1), 0);
    expect(LogoShade.over(0.45), 0);
    expect(LogoShade.over(0.6), inExclusiveRange(0, 1));
    expect(LogoShade.over(0.9), 1);
  });

  test('a pale card is darkened until its label shows, others as ever', () {
    expect(MoviePoster.stripDim(0), 0.45);
    expect(MoviePoster.stripDim(0.3), 0.45);
    for (final pale in [0.5, 0.8, 1.0]) {
      expect(pale * (1 - MoviePoster.stripDim(pale)), lessThanOrEqualTo(0.251));
    }
  });
}
