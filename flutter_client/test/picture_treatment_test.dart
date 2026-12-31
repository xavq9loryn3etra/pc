import 'package:flutter/widgets.dart';
import 'package:flutter_client/services/picture_treatment.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Size drawn(Size film, Size screen, [BoxFit fit = BoxFit.contain]) =>
      PictureTreatment.drawnSize(film, screen, fit);

  test('a film is drawn at the size it has on the screen', () {
    const hd = Size(1920, 1080);
    expect(drawn(const Size(1280, 720), hd), hd);
    // Wider than the screen: whole, with bars; or filling it, cropped.
    expect(drawn(const Size(1280, 536), hd), const Size(1920, 804));
    expect(drawn(const Size(1280, 536), hd, BoxFit.cover),
        const Size(2579, 1080));
    // A 4K film on a full-HD screen: no bigger than it's seen.
    expect(drawn(const Size(3840, 2160), hd), hd);
  });

  test('never more than 4K of picture, and always the film\'s shape', () {
    final huge = drawn(const Size(1920, 800), const Size(7680, 4320));
    expect(huge.width * huge.height, lessThan(3840 * 2160 * 1.001));
    expect(huge.width / huge.height, closeTo(1920 / 800, 0.01));
    // A window all but closed.
    expect(drawn(const Size(1920, 800), const Size(1, 1)), const Size(2, 2));
  });

  test('HDR is told by the film\'s curve', () {
    expect(PictureTreatment.isHdr('pq'), isTrue);
    expect(PictureTreatment.isHdr('hlg'), isTrue);
    expect(PictureTreatment.isHdr('bt.1886'), isFalse);
    expect(PictureTreatment.isHdr('gamma2.2'), isFalse);
  });
}
