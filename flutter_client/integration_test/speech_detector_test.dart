import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_client/services/speech_detector.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

/// The speech detector on a phone, through the runtime and model the app
/// ships, against Microsoft's own answers (test/fixtures/speech). Copy the
/// two files to the app's files folder first, then run it on the device:
///
///   adb push test/fixtures/speech/clip.pcm test/fixtures/speech/clip_chances.txt
///       /sdcard/Android/data/com.popcorn.flutter_client/files/
///   flutter test integration_test/speech_detector_test.dart -d DEVICE
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  test('the detector gives the reference answers on the device', () async {
    const dir = '/sdcard/Android/data/com.popcorn.flutter_client/files';
    final raw = File('$dir/clip.pcm').readAsBytesSync();
    final pcm = raw.buffer.asInt16List(raw.offsetInBytes, raw.length ~/ 2);
    final expected = File('$dir/clip_chances.txt')
        .readAsLinesSync()
        .where((l) => l.trim().isNotEmpty)
        .map(double.parse)
        .toList();
    final model = await SpeechDetector.model();
    expect(model, isNotNull);

    final clock = Stopwatch()..start();
    final Float32List chances =
        SpeechDetector.chances(model!, SpeechDetector.library, pcm);
    // ignore: avoid_print
    print('[speech] ${pcm.length ~/ 16000} s in ${clock.elapsedMilliseconds} ms');

    expect(chances.length, expected.length);
    for (var i = 0; i < chances.length; i++) {
      expect(chances[i], closeTo(expected[i], 1e-4), reason: 'chunk $i');
    }
  });
}
