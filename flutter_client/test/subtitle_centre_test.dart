import 'dart:typed_data';

import 'package:flutter_client/services/subtitle_sync.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test("surround sound's centre channel (the third of six) is the one kept",
      () {
    // Three moments of 5.1: each channel's sample says which it is.
    final samples = Int16List.fromList([
      for (var t = 0; t < 3; t++)
        for (var c = 0; c < 6; c++) (c + 1) * 100 + t,
    ]);
    final centre = SubtitleSync.centreChannel(samples.buffer.asUint8List());
    expect(centre, [300, 301, 302]);
  });
}
