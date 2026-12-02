import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_client/services/update_installer.dart';

/// A stand-in for GitHub's download servers, which often stop sending
/// partway (30 Nov 2026). Serves [data] with Range support; [behave] decides
/// per request how many bytes to send before going quiet (null: all).
class _FlakyServer {
  _FlakyServer(this.data, this.behave);

  final Uint8List data;
  final int? Function(int request, int start) behave;
  final ranges = <String?>[];

  /// The file's fingerprint; a new one stands for a new release.
  String etag = '"v1"';
  late HttpServer _server;
  final _hanging = <HttpResponse>[];

  String get url => 'http://127.0.0.1:${_server.port}/Popcorn.apk';

  Future<void> start() async {
    _server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _server.listen((request) async {
      final range = request.headers.value('range');
      ranges.add(range);
      final res = request.response;
      res.headers.set('etag', etag);
      res.headers.set('accept-ranges', 'bytes');
      var start = 0;
      final m = RegExp(r'bytes=(\d+)-').firstMatch(range ?? '');
      final ifRange = request.headers.value('if-range');
      if (m != null && (ifRange == null || ifRange == etag)) {
        start = int.parse(m.group(1)!);
        res.statusCode = 206;
        res.headers.set(
            'content-range', 'bytes $start-${data.length - 1}/${data.length}');
      }
      res.contentLength = data.length - start;
      final send = behave(ranges.length, start);
      if (send == null) {
        res.add(data.sublist(start));
        await res.close();
        return;
      }
      // Sends a little, then nothing: the connection stays open, stuck.
      res.add(data.sublist(start, start + send));
      await res.flush();
      _hanging.add(res);
    });
  }

  Future<void> stop() async {
    await _server.close(force: true);
  }
}

void main() {
  late Directory dir;
  final data = Uint8List.fromList(
      List<int>.generate(3 * 1024 * 1024, (i) => (i * 31 + 7) & 0xff));

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('popcorn_update_test');
  });

  tearDown(() async {
    try {
      await dir.delete(recursive: true);
    } catch (_) {}
  });

  test('a stalled download carries on from where it stopped', () async {
    // First connection stops at 1 MB, the second at 2 MB, the third finishes.
    final server = _FlakyServer(data, (request, start) {
      if (request == 1) return 1024 * 1024;
      if (request == 2) return 1024 * 1024;
      return null;
    });
    await server.start();
    final progress = <double>[];
    final file = await UpdateInstaller.downloadResuming(
      server.url,
      File('${dir.path}/Popcorn.apk'),
      onProgress: progress.add,
      stallLimit: const Duration(seconds: 1),
      retryPause: Duration.zero,
    );
    await server.stop();

    expect(await file.readAsBytes(), data);
    expect(server.ranges, [null, 'bytes=1048576-', 'bytes=2097152-']);
    // The bar never goes backwards and ends full.
    for (var i = 1; i < progress.length; i++) {
      expect(progress[i], greaterThanOrEqualTo(progress[i - 1]));
    }
    expect(progress.last, 1.0);
    expect(File('${dir.path}/Popcorn.apk.part').existsSync(), isFalse);
  });

  test('gives up after several tries that bring nothing', () async {
    final server = _FlakyServer(data, (request, start) {
      if (request == 1) return 512 * 1024;
      return 0; // never another byte
    });
    await server.start();
    await expectLater(
      UpdateInstaller.downloadResuming(
        server.url,
        File('${dir.path}/Popcorn.apk'),
        onProgress: (_) {},
        stallLimit: const Duration(milliseconds: 500),
        answerLimit: const Duration(seconds: 1),
        maxTriesWithoutProgress: 3,
        retryPause: Duration.zero,
      ),
      throwsA(anything),
    );
    await server.stop();
    // The first try plus three that got nothing.
    expect(server.ranges.length, 4);
    expect(File('${dir.path}/Popcorn.apk').existsSync(), isFalse);
  });

  test('a crawling download reconnects', () async {
    // First connection sends 100 KB and then trickles; the check counts it
    // as a stall-like crawl and the next connection finishes.
    final server = _FlakyServer(data, (request, start) {
      if (request == 1) return 100 * 1024;
      return null;
    });
    await server.start();
    final file = await UpdateInstaller.downloadResuming(
      server.url,
      File('${dir.path}/Popcorn.apk'),
      onProgress: (_) {},
      stallLimit: const Duration(seconds: 30),
      slowWindow: const Duration(seconds: 2),
      slowSpeed: 200 * 1024,
      retryPause: Duration.zero,
    );
    await server.stop();
    expect(await file.readAsBytes(), data);
    expect(server.ranges, [null, 'bytes=102400-']);
  });

  test('a file that changed meanwhile starts again, whole', () async {
    late _FlakyServer server;
    server = _FlakyServer(data, (request, start) {
      if (request == 1) {
        // A new release comes out after the first connection: If-Range no
        // longer matches, so the server sends the whole file again.
        server.etag = '"v2"';
        return 1024 * 1024;
      }
      return null;
    });
    await server.start();
    final progress = <double>[];
    final file = await UpdateInstaller.downloadResuming(
      server.url,
      File('${dir.path}/Popcorn.apk'),
      onProgress: progress.add,
      stallLimit: const Duration(seconds: 1),
      retryPause: Duration.zero,
    );
    await server.stop();
    expect(await file.readAsBytes(), data);
    expect(server.ranges, [null, 'bytes=1048576-']);
    for (var i = 1; i < progress.length; i++) {
      expect(progress[i], greaterThanOrEqualTo(progress[i - 1]));
    }
  });
}
