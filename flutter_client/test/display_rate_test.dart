import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_client/services/display_rate.dart';

void main() {
  const hd60 = DisplayMode(1, 1920, 1080, 60);
  const hd5994 = DisplayMode(2, 1920, 1080, 59.94);
  const hd50 = DisplayMode(3, 1920, 1080, 50);
  const hd24 = DisplayMode(4, 1920, 1080, 24);
  const hd23 = DisplayMode(5, 1920, 1080, 23.976);
  const uhd23 = DisplayMode(6, 3840, 2160, 23.976);
  const hd120 = DisplayMode(7, 1920, 1080, 120);
  const hd11988 = DisplayMode(8, 1920, 1080, 119.88);
  const hd25 = DisplayMode(9, 1920, 1080, 25);

  test('a 23.976 film on a 60 Hz TV goes to 23.976, not 24', () {
    expect(DisplayRate.pick([hd60, hd24, hd23, uhd23], hd60, 23.976), hd23);
  });

  test('only 24 Hz there: nearly fits, still better than 60', () {
    expect(DisplayRate.pick([hd60, hd50, hd24], hd60, 23.976), hd24);
  });

  test('never another size', () {
    expect(DisplayRate.pick([hd60, uhd23], hd60, 23.976), isNull);
  });

  test('a 25 fps copy on 60 Hz goes to 50 (or 25: the higher)', () {
    expect(DisplayRate.pick([hd60, hd50, hd25], hd60, 25), hd50);
  });

  test('stays when the screen fits already', () {
    expect(DisplayRate.pick([hd60, hd5994, hd23], hd5994, 29.97), isNull);
    expect(DisplayRate.pick([hd60, hd23], hd60, 30), isNull);
    expect(DisplayRate.pick([hd60, hd23], hd23, 23.976), isNull);
    // 120 Hz is 5 × 24 and within 0.1% of 5 × 23.976.
    expect(DisplayRate.pick([hd120, hd23], hd120, 23.976), hd23);
    expect(DisplayRate.pick([hd120, hd11988, hd23], hd120, 23.976), hd11988);
  });

  test('120 Hz TV with no exact mode stays (it nearly fits)', () {
    expect(DisplayRate.pick([hd120, hd60], hd120, 23.976), isNull);
  });

  test('nothing fits: stays', () {
    expect(DisplayRate.pick([hd60, hd5994], hd60, 23.976), isNull);
  });

  test('odd or unknown frame rates: stays', () {
    expect(DisplayRate.pick([hd60, hd23], hd60, 0), isNull);
    expect(DisplayRate.pick([hd60, hd23], hd60, 119.88), isNull);
    expect(DisplayRate.pick([hd60, hd23], hd60, double.nan), isNull);
  });
}
