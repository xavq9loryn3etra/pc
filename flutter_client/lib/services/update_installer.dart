import 'dart:async';
import 'dart:ffi' show Abi;
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import 'tv_device.dart';
import 'windows_settings_store.dart';

/// Updates the app from the update screen, without the round trip through
/// the website: downloads the latest release and starts installing it.
///
/// - Windows: the installer runs silently, closes Popcorn and opens the new
///   version (see windows/installer/popcorn.iss, `/relaunch=yes`).
/// - Android: hands the APK to Android's own installer, which asks "Update
///   this app?" — no app outside the Play Store may skip that. The first
///   time, Android also wants Popcorn allowed to install apps
///   ([canInstall], [openInstallPermission]).
/// - iPhone: not here; it updates through TestFlight.
class UpdateInstaller {
  UpdateInstaller._();

  /// The latest release's files, at the same address every release (see
  /// .github/workflows/publish-release.yml). The app only asks for an
  /// update once that release is out (docs/flags.json is changed after it).
  static const _latest =
      'https://github.com/popcorn-organization/popcorn/releases/latest/download';

  static const _channel = MethodChannel('popcorn/device');

  static bool get supported => Platform.isAndroid || Platform.isWindows;

  static String get _fileName {
    if (!Platform.isAndroid) return 'Popcorn-Windows-Setup.exe';
    // TVs get the download that also runs on 32-bit sticks; so does anything
    // already running the 32-bit app (it couldn't run the phone download).
    if (TvDevice.isTv || Abi.current() == Abi.androidArm) {
      return 'Popcorn-Android-TV.apk';
    }
    return 'Popcorn-Android.apk';
  }

  static Future<Directory> _folder() async {
    final temp = await getTemporaryDirectory();
    return Directory('${temp.path}${Platform.pathSeparator}updates');
  }

  /// Removes an update downloaded before — installed by now, or given up
  /// on. Run at startup.
  static Future<void> cleanUp() async {
    if (!supported) return;
    try {
      final folder = await _folder();
      if (await folder.exists()) await folder.delete(recursive: true);
    } catch (_) {
      // The Windows installer can still be running just after an update;
      // it's cleared next time.
    }
  }

  /// Downloads the latest release's file for this device, reporting
  /// [onProgress] from 0 to 1.
  static Future<File> download({
    required void Function(double progress) onProgress,
    CancelToken? cancelToken,
  }) async {
    final folder = await _folder();
    await folder.create(recursive: true);
    final file = File('${folder.path}${Platform.pathSeparator}$_fileName');
    return downloadResuming(
      '$_latest/$_fileName',
      file,
      onProgress: onProgress,
      cancelToken: cancelToken,
    );
  }

  /// Downloads [url] to [file], carrying on where it stopped when the
  /// connection stalls. GitHub's download servers often slow to a crawl or
  /// stop at 70–80% (30 Nov 2026), so a download that gets nothing for
  /// [stallLimit], or crawls along under [slowSpeed] for [slowWindow], is
  /// dropped and picked up again from the bytes already saved (a Range
  /// request); so is a server that doesn't answer within [answerLimit]. It
  /// only gives up after [maxTriesWithoutProgress] tries in a row that
  /// brought nothing new. [onProgress] never goes backwards, and
  /// the file is only handed back once it has its full size.
  @visibleForTesting
  static Future<File> downloadResuming(
    String url,
    File file, {
    required void Function(double progress) onProgress,
    CancelToken? cancelToken,
    Duration stallLimit = const Duration(seconds: 8),
    Duration answerLimit = const Duration(seconds: 20),
    Duration slowWindow = const Duration(seconds: 20),
    int slowSpeed = 20 * 1024,
    int maxTriesWithoutProgress = 5,
    Duration retryPause = const Duration(seconds: 1),
  }) async {
    // Under another name until it's whole, so a broken download is never
    // taken for the update.
    final partial = File('${file.path}.part');
    if (await partial.exists()) await partial.delete();
    final dio = Dio(BaseOptions(
      connectTimeout: const Duration(seconds: 15),
      // Long enough never to cut in before the stall check below does.
      receiveTimeout: const Duration(minutes: 1),
    ));
    var shown = 0.0;
    int? total;
    // The file's fingerprint: a resumed piece must come from the same file,
    // not a release that came out meanwhile (If-Range).
    String? validator;
    var triesWithoutProgress = 0;
    Object? lastError;
    try {
      while (true) {
        if (cancelToken?.isCancelled ?? false) {
          throw DioException.requestCancelled(
            requestOptions: RequestOptions(path: url),
            reason: cancelToken!.cancelError,
          );
        }
        final before = await partial.exists() ? await partial.length() : 0;
        if (total != null && before == total) break;
        try {
          final result = await _downloadPiece(
            dio,
            url,
            partial,
            have: before,
            validator: validator,
            cancelToken: cancelToken,
            stallLimit: stallLimit,
            answerLimit: answerLimit,
            slowWindow: slowWindow,
            slowSpeed: slowSpeed,
            onReceived: (received, size) {
              if (size <= 0) return;
              final p = (received / size).clamp(0.0, 1.0);
              if (p > shown) {
                shown = p;
                onProgress(p);
              }
            },
          );
          total = result.total;
          validator = result.validator ?? validator;
          if (result.finished) {
            if (total == null || await partial.length() == total) break;
          }
        } on DioException catch (e) {
          if (CancelToken.isCancel(e) && (cancelToken?.isCancelled ?? false)) {
            rethrow;
          }
          lastError = e;
        } on _PieceProblem catch (e) {
          lastError = e;
        }
        final now = await partial.exists() ? await partial.length() : 0;
        if (now > before) {
          triesWithoutProgress = 0;
        } else if (++triesWithoutProgress >= maxTriesWithoutProgress) {
          throw lastError ??
              const FileSystemException('The download kept stopping');
        }
        await Future<void>.delayed(retryPause * triesWithoutProgress);
      }
    } finally {
      dio.close(force: true);
    }
    final length = await partial.length();
    // Without a size from the server, anything this small is an error page,
    // not the app.
    if ((total != null && length != total) ||
        (total == null && length < 1024 * 1024)) {
      throw const FileSystemException('The download was incomplete');
    }
    if (await file.exists()) await file.delete();
    return partial.rename(file.path);
  }

  /// One connection's worth of the download: asks for everything from
  /// [have] on and appends it to [partial], until the file ends or the
  /// connection stalls or crawls.
  static Future<_Piece> _downloadPiece(
    Dio dio,
    String url,
    File partial, {
    required int have,
    required String? validator,
    required CancelToken? cancelToken,
    required Duration stallLimit,
    required Duration answerLimit,
    required Duration slowWindow,
    required int slowSpeed,
    required void Function(int received, int total) onReceived,
  }) async {
    final cancel = CancelToken();
    void cancelThis() {
      if (!cancel.isCancelled) cancel.cancel('stalled');
    }

    cancelToken?.whenCancel.then((_) => cancelThis());
    final headers = <String, dynamic>{
      if (have > 0) 'range': 'bytes=$have-',
      if (have > 0 && validator != null) 'if-range': validator,
    };
    // A server that never answers counts as a stall too.
    final response = await dio
        .get<ResponseBody>(
      url,
      cancelToken: cancel,
      options: Options(
        responseType: ResponseType.stream,
        headers: headers,
        validateStatus: (s) => s == 200 || s == 206,
      ),
    )
        .timeout(answerLimit, onTimeout: () {
      cancelThis();
      throw const _PieceProblem('No answer');
    });
    final body = response.data!;
    final tag = response.headers.value('etag') ??
        response.headers.value('last-modified');
    int? total;
    var offset = 0;
    if (response.statusCode == 206) {
      // "bytes 1000-1999/45855570"
      final range = RegExp(r'bytes (\d+)-\d+/(\d+)')
          .firstMatch(response.headers.value('content-range') ?? '');
      final start = int.tryParse(range?.group(1) ?? '');
      if (start != have) {
        cancelThis();
        // Not the piece asked for: start again from the beginning.
        await partial.writeAsBytes(const [], flush: true);
        throw const _PieceProblem('Wrong piece');
      }
      offset = have;
      total = int.tryParse(range!.group(2)!);
    } else {
      // The whole file: the server ignored the Range, or the file changed.
      final length =
          int.tryParse(response.headers.value('content-length') ?? '');
      total = (length != null && length > 0) ? length : null;
    }

    final sink = partial.openWrite(
        mode: offset == 0 ? FileMode.writeOnly : FileMode.append);
    var received = offset;
    var lastData = DateTime.now();
    final started = DateTime.now();
    // (time, bytes received by then), for the crawl check.
    final samples = <(DateTime, int)>[(started, received)];
    final done = Completer<bool>();
    late final StreamSubscription<List<int>> sub;
    final watchdog = Timer.periodic(const Duration(milliseconds: 500), (_) {
      final now = DateTime.now();
      samples.add((now, received));
      while (
          samples.length > 2 && now.difference(samples[1].$1) >= slowWindow) {
        samples.removeAt(0);
      }
      final windowStart = samples.first;
      final crawling = now.difference(started) >= slowWindow &&
          now.difference(windowStart.$1) >= slowWindow &&
          (received - windowStart.$2) <
              slowSpeed * now.difference(windowStart.$1).inSeconds;
      if (now.difference(lastData) >= stallLimit || crawling) {
        if (!done.isCompleted) done.complete(false);
      }
    });
    sub = body.stream.listen(
      (chunk) {
        sink.add(chunk);
        received += chunk.length;
        lastData = DateTime.now();
        onReceived(received, total ?? 0);
      },
      onError: (Object e) {
        if (!done.isCompleted) done.completeError(e);
      },
      onDone: () {
        if (!done.isCompleted) done.complete(true);
      },
      cancelOnError: true,
    );
    try {
      final finished = await done.future;
      return _Piece(finished: finished, total: total, validator: tag);
    } finally {
      watchdog.cancel();
      await sub.cancel();
      cancelThis();
      await sink.flush();
      await sink.close();
    }
  }

  /// Android: whether Popcorn may install apps (Android 8+ asks the user
  /// once, in Settings).
  static Future<bool> canInstall() async {
    if (!Platform.isAndroid) return true;
    return await _channel.invokeMethod<bool>('canInstallPackages') ?? true;
  }

  /// Android: opens the Settings page that allows Popcorn to install apps.
  static Future<void> openInstallPermission() =>
      _channel.invokeMethod<void>('openInstallPermission');

  /// Starts installing [file]. On Windows, Popcorn closes here: the
  /// installer replaces it and opens the new version.
  static Future<void> install(File file) async {
    if (Platform.isAndroid) {
      await _channel.invokeMethod<void>('installApk', {'path': file.path});
      return;
    }
    await WindowsSettingsStore.flushAll();
    await Process.start(
      file.path,
      [
        '/VERYSILENT',
        '/SUPPRESSMSGBOXES',
        '/NORESTART',
        '/CLOSEAPPLICATIONS',
        '/relaunch=yes',
      ],
      mode: ProcessStartMode.detached,
    );
    exit(0);
  }
}

class _Piece {
  const _Piece({required this.finished, this.total, this.validator});

  /// The server sent everything up to the file's end.
  final bool finished;
  final int? total;
  final String? validator;
}

class _PieceProblem implements Exception {
  const _PieceProblem(this.message);
  final String message;

  @override
  String toString() => message;
}
