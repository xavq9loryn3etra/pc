import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';

/// A small speech detector (Silero VAD, MIT licence: a 2 MB model run by
/// ONNX Runtime on one core) that tells, every 32 ms of sound, how likely
/// someone is talking — for lining subtitles up with the talking
/// (SubtitleSync.findAll's speech) instead of the loudness of the voice's
/// band. On trial: Android only, and only with
/// `--dart-define=SPEECH_DETECTOR=on` (never in real builds); the player
/// then logs both measures' answers and what each cost.
abstract final class SpeechDetector {
  static const String _test = String.fromEnvironment('SPEECH_DETECTOR');

  static bool get on => _test == 'on' && Platform.isAndroid;

  static const MethodChannel _channel = MethodChannel('popcorn/speech');

  /// The chance of talking every 10 ms of [pcm] (16 kHz mono 16-bit, as
  /// SubtitleSync.decodeSound gives it), and what it took: the processor
  /// time of the one thread it ran on, and the time it took. Null if the
  /// detector couldn't run.
  static Future<({Float32List speech, int cpuMs, int wallMs})?> listen(
      Int16List pcm) async {
    try {
      final r = await _channel.invokeMapMethod<String, Object?>(
          'probabilities', {'pcm': pcm.buffer.asUint8List(
              pcm.offsetInBytes, pcm.lengthInBytes)});
      final chunks = r?['probabilities'] as Float32List?;
      if (r == null || chunks == null) return null;
      return (
        speech: _every10ms(chunks, pcm.length ~/ 160),
        cpuMs: (r['cpuMs'] as num).toInt(),
        wallMs: (r['wallMs'] as num).toInt(),
      );
    } catch (e) {
      print('[speech] detector failed: $e');
      return null;
    }
  }

  /// The detector's answers (one per 512 samples: 32 ms) spread over
  /// [frames] steps of 10 ms, each from the answers either side of it.
  static Float32List _every10ms(Float32List chunks, int frames) {
    final out = Float32List(frames);
    if (chunks.isEmpty) return out;
    for (var f = 0; f < frames; f++) {
      final x = (f * 160 + 80) / 512 - 0.5;
      final i = x.floor().clamp(0, chunks.length - 1);
      final j = (i + 1).clamp(0, chunks.length - 1);
      final w = (x - i).clamp(0.0, 1.0);
      out[f] = chunks[i] * (1 - w) + chunks[j] * w;
    }
    return out;
  }
}
