import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_client/services/speech_detector.dart';
import 'package:flutter_test/flutter_test.dart';

/// The speech detector through the trimmed runtime the Windows app ships
/// (windows/onnxruntime/onnxruntime.dll), against the answers of
/// Microsoft's own Python runtime for the same 6 s (fixtures/speech: a
/// second of silence, then Windows' voice talking). Checks the places of
/// the C API's functions (SpeechDetector's _Ort) as much as the runtime.
/// Windows only. `ORT_LIBRARY` can name another onnxruntime.dll.
void main() {
  final library = Platform.environment['ORT_LIBRARY'] ??
      'windows${Platform.pathSeparator}onnxruntime'
          '${Platform.pathSeparator}onnxruntime.dll';

  test('the detector gives the reference answers', () {
    final model =
        File('assets/speech/silero_vad_16k.ort').readAsBytesSync();
    final raw = File('test/fixtures/speech/clip.pcm').readAsBytesSync();
    final pcm = raw.buffer.asInt16List(raw.offsetInBytes, raw.length ~/ 2);
    final expected = File('test/fixtures/speech/clip_chances.txt')
        .readAsLinesSync()
        .where((l) => l.trim().isNotEmpty)
        .map(double.parse)
        .toList();

    final chances = SpeechDetector.chances(
        Uint8List.fromList(model), File(library).absolute.path, pcm);

    expect(chances.length, expected.length);
    for (var i = 0; i < chances.length; i++) {
      expect(chances[i], closeTo(expected[i], 1e-4), reason: 'chunk $i');
    }
    // Silence first, then talking.
    expect(chances.take(30).every((p) => p < 0.5), isTrue);
    expect(chances.where((p) => p > 0.5).length, greaterThan(80));
  }, skip: Platform.isWindows ? false : 'Windows only');
}
