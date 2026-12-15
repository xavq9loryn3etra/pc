import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;

/// The speech detector subtitle sync listens with (SubtitleSync.findAll's
/// speech): Silero VAD (MIT licence; only its 16 kHz network, in ONNX
/// Runtime's own format: assets/speech/silero_vad_16k.ort), run on one
/// core by Microsoft's ONNX Runtime (MIT licence), built with only what
/// this model uses (native/speech-detector: 4.5 MB for an Android phone,
/// where the whole runtime is 36 MB). It tells, every 32 ms of sound, how
/// likely someone is talking. Tried against the loudness of the voice's
/// band it replaced (14 Dec 2026, on the PC: four films and an episode,
/// subtitles moved, sped up and cut on purpose): right as often, in about
/// 2.3 listens instead of 3–3.5, never failing where it was possible, and
/// never confirming a wrong film's subtitles.
///
/// Android, Windows and iPhone/iPad (and the iPad app on a Mac). Where the
/// runtime won't load or run, sync measures the loudness as before
/// ([usable] turns false for the rest of the run). The test switch
/// `--dart-define=SPEECH_DETECTOR=off` measures loudness throughout.
abstract final class SpeechDetector {
  static const String _switch = String.fromEnvironment('SPEECH_DETECTOR');
  static const String _asset = 'assets/speech/silero_vad_16k.ort';

  static bool _failed = false;
  static Uint8List? _model;

  /// Whether listening should use the detector.
  static bool get usable =>
      !_failed &&
      _switch != 'off' &&
      !kIsWeb &&
      (Platform.isAndroid || Platform.isWindows || Platform.isIOS);

  /// The model, read once from the app's assets; null if it can't be.
  static Future<Uint8List?> model() async {
    if (_model != null) return _model;
    try {
      final data = await rootBundle.load(_asset);
      return _model = data.buffer.asUint8List(
          data.offsetInBytes, data.lengthInBytes);
    } catch (e) {
      print('[speech] model not read: $e');
      _failed = true;
      return null;
    }
  }

  /// After the detector failed in a listen: today's measure from now on.
  static void failed(String why) {
    if (_failed) return;
    _failed = true;
    print('[speech] detector off for this run: $why');
  }

  /// Where the runtime is: beside the app's program on Windows (by full
  /// path: Windows has a system onnxruntime.dll of its own), the app's
  /// libraries on Android, its frameworks on iPhone/iPad.
  static String get library {
    if (Platform.isWindows) {
      return '${File(Platform.resolvedExecutable).parent.path}'
          '${Platform.pathSeparator}onnxruntime.dll';
    }
    if (Platform.isIOS) return 'onnxruntime.framework/onnxruntime';
    return 'libonnxruntime.so';
  }

  /// The samples the model takes at a time (32 ms at 16 kHz) and the ones
  /// before them it's shown too.
  static const int chunk = 512;
  static const int _context = 64;

  /// The chance of talking in each [chunk] of [pcm] (16 kHz mono 16-bit,
  /// as SubtitleSync.decodeSound gives it), by the model ([model]'s bytes)
  /// through the runtime at [library]. Runs on the isolate that calls it,
  /// which should be a background one: about a second of one core for two
  /// minutes of sound on a Galaxy S10. [gentle] (TVs, slow phones, as the
  /// listening player): it rests as long as it worked after every few
  /// seconds of sound, so the video being watched keeps the processor it
  /// needs. Throws [SpeechDetectorError] when the runtime won't load or run.
  static Float32List chances(Uint8List model, String library, Int16List pcm,
      {bool gentle = false}) {
    final ort = _Ort.open(library);
    return ort.run(model, pcm, gentle: gentle);
  }

  /// [chances]' chunks between rests when gentle: about 3 s of sound.
  static const int _gentleBatch = 100;

  /// The detector's answers ([chances], one per [chunk]) spread over
  /// [frames] steps of 10 ms, each from the answers either side of it.
  static Float32List every10ms(Float32List chunks, int frames) {
    final out = Float32List(frames);
    if (chunks.isEmpty) return out;
    for (var f = 0; f < frames; f++) {
      final x = (f * 160 + 80) / chunk - 0.5;
      final i = x.floor().clamp(0, chunks.length - 1);
      final j = (i + 1).clamp(0, chunks.length - 1);
      final w = (x - i).clamp(0.0, 1.0);
      out[f] = chunks[i] * (1 - w) + chunks[j] * w;
    }
    return out;
  }
}

/// The runtime wouldn't load or run (its message).
class SpeechDetectorError implements Exception {
  final String message;
  const SpeechDetectorError(this.message);
  @override
  String toString() => message;
}

// ONNX Runtime's C API, as onnxruntime_c_api.h (1.32.0) declares it: a
// table of functions got from OrtGetApiBase()->GetApi(version). Only what
// the detector uses; the numbers are their places in that table, which
// never change (new functions are only added at its end).
typedef _Status = Pointer<Void>;
typedef _GetApiN = Pointer<Void> Function(Uint32);
typedef _GetApiD = Pointer<Void> Function(int);
typedef _VersionN = Pointer<Utf8> Function();
typedef _ErrorMessageN = Pointer<Utf8> Function(_Status);
typedef _CreateEnvN = _Status Function(Int32, Pointer<Utf8>, Pointer<Pointer<Void>>);
typedef _CreateEnvD = _Status Function(int, Pointer<Utf8>, Pointer<Pointer<Void>>);
typedef _CreateSessionFromArrayN = _Status Function(Pointer<Void>, Pointer<Uint8>,
    Size, Pointer<Void>, Pointer<Pointer<Void>>);
typedef _CreateSessionFromArrayD = _Status Function(Pointer<Void>, Pointer<Uint8>,
    int, Pointer<Void>, Pointer<Pointer<Void>>);
typedef _RunN = _Status Function(
    Pointer<Void>,
    Pointer<Void>,
    Pointer<Pointer<Utf8>>,
    Pointer<Pointer<Void>>,
    Size,
    Pointer<Pointer<Utf8>>,
    Size,
    Pointer<Pointer<Void>>);
typedef _RunD = _Status Function(
    Pointer<Void>,
    Pointer<Void>,
    Pointer<Pointer<Utf8>>,
    Pointer<Pointer<Void>>,
    int,
    Pointer<Pointer<Utf8>>,
    int,
    Pointer<Pointer<Void>>);
typedef _OutN = _Status Function(Pointer<Pointer<Void>>);
typedef _SetThreadsN = _Status Function(Pointer<Void>, Int32);
typedef _SetThreadsD = _Status Function(Pointer<Void>, int);
typedef _CpuMemoryInfoN = _Status Function(Int32, Int32, Pointer<Pointer<Void>>);
typedef _CpuMemoryInfoD = _Status Function(int, int, Pointer<Pointer<Void>>);
typedef _TensorN = _Status Function(Pointer<Void>, Pointer<Void>, Size,
    Pointer<Int64>, Size, Int32, Pointer<Pointer<Void>>);
typedef _TensorD = _Status Function(Pointer<Void>, Pointer<Void>, int,
    Pointer<Int64>, int, int, Pointer<Pointer<Void>>);
typedef _DataN = _Status Function(Pointer<Void>, Pointer<Pointer<Void>>);
typedef _ReleaseN = Void Function(Pointer<Void>);
typedef _ReleaseD = void Function(Pointer<Void>);

class _Ort {
  // Places in the OrtApi table.
  static const _getErrorMessage = 2;
  static const _createEnv = 3;
  static const _createSessionFromArray = 8;
  static const _run = 9;
  static const _createSessionOptions = 10;
  static const _setIntraOpNumThreads = 24;
  static const _setInterOpNumThreads = 25;
  static const _createTensorWithDataAsOrtValue = 49;
  static const _getTensorMutableData = 51;
  static const _createCpuMemoryInfo = 69;
  static const _releaseEnv = 92;
  static const _releaseStatus = 93;
  static const _releaseMemoryInfo = 94;
  static const _releaseSession = 95;
  static const _releaseValue = 96;
  static const _releaseSessionOptions = 100;

  /// The API version asked for: one the runtime certainly has (it's 1.32,
  /// API 32), with everything above in it.
  static const _apiVersion = 16;

  final Pointer<Pointer<Void>> _api;

  _Ort._(this._api);

  static _Ort? _opened;
  static String? _openedFrom;

  static _Ort open(String library) {
    if (_opened != null && _openedFrom == library) return _opened!;
    DynamicLibrary? lib;
    // On iPhone/iPad the app is linked with the framework, so it's loaded
    // already: its functions are found in the app's own.
    if (Platform.isIOS) {
      final own = DynamicLibrary.process();
      if (own.providesSymbol('OrtGetApiBase')) lib = own;
    }
    try {
      lib ??= DynamicLibrary.open(library);
    } catch (e) {
      throw SpeechDetectorError('runtime not loaded: $e');
    }
    final base = lib
        .lookupFunction<Pointer<Pointer<Void>> Function(),
            Pointer<Pointer<Void>> Function()>('OrtGetApiBase')();
    final getApi = base[0].cast<NativeFunction<_GetApiN>>().asFunction<_GetApiD>();
    final version =
        base[1].cast<NativeFunction<_VersionN>>().asFunction<_VersionN>()();
    final api = getApi(_apiVersion);
    if (api == nullptr) {
      throw SpeechDetectorError(
          'runtime ${version.toDartString()} has no API $_apiVersion');
    }
    _openedFrom = library;
    return _opened = _Ort._(api.cast());
  }

  Pointer<NativeFunction<T>> _fn<T extends Function>(int place) =>
      _api[place].cast<NativeFunction<T>>();

  late final _errorMessage =
      _fn<_ErrorMessageN>(_getErrorMessage).asFunction<_ErrorMessageN>();
  late final _releaseStatusF =
      _fn<_ReleaseN>(_releaseStatus).asFunction<_ReleaseD>();

  /// Throws if [status] is an error (and frees it).
  void _check(_Status status, String what) {
    if (status == nullptr) return;
    final message = _errorMessage(status).toDartString();
    _releaseStatusF(status);
    throw SpeechDetectorError('$what: $message');
  }

  void _release(int place, Pointer<Void> p) {
    if (p == nullptr) return;
    _fn<_ReleaseN>(place).asFunction<_ReleaseD>()(p);
  }

  Float32List run(Uint8List model, Int16List pcm, {bool gentle = false}) {
    final createEnv = _fn<_CreateEnvN>(_createEnv).asFunction<_CreateEnvD>();
    final createOptions =
        _fn<_OutN>(_createSessionOptions).asFunction<_OutN>();
    final setIntra =
        _fn<_SetThreadsN>(_setIntraOpNumThreads).asFunction<_SetThreadsD>();
    final setInter =
        _fn<_SetThreadsN>(_setInterOpNumThreads).asFunction<_SetThreadsD>();
    final createSession = _fn<_CreateSessionFromArrayN>(_createSessionFromArray)
        .asFunction<_CreateSessionFromArrayD>();
    final cpuInfo = _fn<_CpuMemoryInfoN>(_createCpuMemoryInfo)
        .asFunction<_CpuMemoryInfoD>();
    final tensor = _fn<_TensorN>(_createTensorWithDataAsOrtValue)
        .asFunction<_TensorD>();
    final data =
        _fn<_DataN>(_getTensorMutableData).asFunction<_DataN>();
    final runF = _fn<_RunN>(_run).asFunction<_RunD>();

    const chunk = SpeechDetector.chunk;
    const context = SpeechDetector._context;
    const stateSize = 2 * 1 * 128;
    final n = pcm.length ~/ chunk;
    final out = Float32List(n);

    final arena = Arena();
    final env = arena<Pointer<Void>>();
    final options = arena<Pointer<Void>>();
    final session = arena<Pointer<Void>>();
    final info = arena<Pointer<Void>>();
    final inputs = arena<Pointer<Void>>(2);
    final outputs = arena<Pointer<Void>>(2);
    try {
      _check(createEnv(3 /* errors only */, 'popcorn'.toNativeUtf8(allocator: arena), env),
          'environment');
      _check(createOptions(options), 'options');
      _check(setIntra(options.value, 1), 'threads');
      _check(setInter(options.value, 1), 'threads');
      final modelBytes = arena<Uint8>(model.length);
      modelBytes.asTypedList(model.length).setAll(0, model);
      _check(
          createSession(env.value, modelBytes, model.length, options.value,
              session),
          'model');
      _check(cpuInfo(1 /* arena allocator */, 0 /* default memory */, info),
          'memory');

      // The two inputs, made once over buffers refilled for each chunk:
      // the chunk with the samples before it, and the model's state.
      final input = arena<Float>(context + chunk);
      final state = arena<Float>(stateSize);
      final inputShape = arena<Int64>(2)
        ..[0] = 1
        ..[1] = context + chunk;
      final stateShape = arena<Int64>(3)
        ..[0] = 2
        ..[1] = 1
        ..[2] = 128;
      const float = 1; // ONNX_TENSOR_ELEMENT_DATA_TYPE_FLOAT
      _check(
          tensor(info.value, input.cast(), (context + chunk) * 4, inputShape,
              2, float, inputs),
          'input');
      _check(
          tensor(info.value, state.cast(), stateSize * 4, stateShape, 3,
              float, inputs + 1),
          'state');
      final inputNames = arena<Pointer<Utf8>>(2)
        ..[0] = 'input'.toNativeUtf8(allocator: arena)
        ..[1] = 'state'.toNativeUtf8(allocator: arena);
      final outputNames = arena<Pointer<Utf8>>(2)
        ..[0] = 'output'.toNativeUtf8(allocator: arena)
        ..[1] = 'stateN'.toNativeUtf8(allocator: arena);

      final samples = input.asTypedList(context + chunk);
      final states = state.asTypedList(stateSize);
      final result = arena<Pointer<Void>>();
      final batch = Stopwatch()..start();
      for (var i = 0; i < n; i++) {
        if (gentle && i > 0 && i % SpeechDetector._gentleBatch == 0) {
          sleep(batch.elapsed);
          batch.reset();
        }
        // The last samples of the chunk before, then this chunk.
        samples.setRange(0, context, samples, chunk);
        for (var k = 0; k < chunk; k++) {
          samples[context + k] = pcm[i * chunk + k] / 32768;
        }
        outputs[0] = nullptr;
        outputs[1] = nullptr;
        try {
          _check(
              runF(session.value, nullptr, inputNames, inputs, 2, outputNames,
                  2, outputs),
              'run');
          _check(data(outputs[0], result), 'output');
          out[i] = result.value.cast<Float>().value;
          _check(data(outputs[1], result), 'state');
          states.setAll(
              0, result.value.cast<Float>().asTypedList(stateSize));
        } finally {
          _release(_releaseValue, outputs[0]);
          _release(_releaseValue, outputs[1]);
        }
      }
      return out;
    } finally {
      _release(_releaseValue, inputs[0]);
      _release(_releaseValue, inputs[1]);
      _release(_releaseMemoryInfo, info.value);
      _release(_releaseSession, session.value);
      _release(_releaseSessionOptions, options.value);
      _release(_releaseEnv, env.value);
      arena.releaseAll();
    }
  }
}
