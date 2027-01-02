import 'dart:async';
import 'dart:ffi';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:libtorrent_flutter/libtorrent_flutter.dart';
// ignore: implementation_imports
import 'package:libtorrent_flutter/src/background_reader.dart';

/// Reads that each take [ms], as the engine's do while it's busy.
class _Slow implements Reading<int> {
  _Slow(this.ms);
  final int ms;
  int _reads = 0;

  @override
  int read() {
    sleep(Duration(milliseconds: ms));
    if (++_reads == 2) throw StateError('one failed');
    return _reads;
  }

  @override
  void close() {}
}

Reading<int> Function() _slow(int ms) => () => _Slow(ms);

/// The longest this thread was kept from running while [during] ran.
Future<int> _longestWait(Future<void> Function() during) async {
  var longest = 0;
  final clock = Stopwatch()..start();
  final ticks = Timer.periodic(const Duration(milliseconds: 5), (_) {
    if (clock.elapsedMilliseconds > longest) {
      longest = clock.elapsedMilliseconds;
    }
    clock.reset();
  });
  await during();
  ticks.cancel();
  return longest;
}

void main() {
  test('a slow answer never holds up the thread that asked', () async {
    final reader = BackgroundReader<int>(_slow(1500));
    addTearDown(reader.close);
    final waited = await _longestWait(() async {
      final first = reader.read();
      // Asked again meanwhile: skipped, not queued.
      expect(await reader.read(), isNull);
      expect(await first, 1);
    });
    expect(waited, lessThan(500));
    // One that fails is no answer; the next is asked as ever.
    expect(await reader.read(), isNull);
    expect(await reader.read(), 3);
  });

  test('closing waits for the read under way, then reads no more', () async {
    final reader = BackgroundReader<int>(_slow(400));
    final read = reader.read();
    await Future<void>.delayed(const Duration(milliseconds: 100));
    var answered = false;
    unawaited(read.then((_) => answered = true));
    await reader.close();
    expect(answered, isTrue);
    expect(await reader.read(), isNull);
  });

  test('the real engine: statuses, streams let go of, and closing', () async {
    // Loaded by its path once, the engine's own "open by name" finds it.
    DynamicLibrary.open(File('packages/libtorrent_flutter/prebuilt/windows/x64/'
            'libtorrent_flutter.dll')
        .absolute
        .path);
    final folder = Directory.systemTemp.createTempSync('popcorn_engine_test');
    addTearDown(() => folder.deleteSync(recursive: true));
    // (This PC alone: no firewall question, nothing downloaded.)
    await LibtorrentFlutter.init(
      listenInterface: '127.0.0.1:0',
      fetchTrackers: false,
      defaultSavePath: folder.path,
      sessionStatePath: '${folder.path}/state',
      pollInterval: const Duration(milliseconds: 100),
    );
    final engine = LibtorrentFlutter.instance;
    Future<void> until(bool Function() there) async {
      for (var i = 0; i < 50 && !there(); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      expect(there(), isTrue);
    }

    final ids = [
      engine.addMagnet('magnet:?xt=urn:btih:${'a' * 40}&dn=Testa'),
      await engine
          .addMagnetInBackground('magnet:?xt=urn:btih:${'b' * 40}&dn=Testb'),
    ];
    await until(() => engine.torrents.length == 2);
    expect(engine.torrents.keys.toSet(), ids.toSet());

    engine.pauseTorrent(ids[1]);
    await until(() => engine.torrents[ids[1]]!.isPaused);

    // Gone at once, and no answer already on its way brings it back.
    engine.removeTorrent(ids[0]);
    for (var i = 0; i < 20; i++) {
      expect(engine.torrents.containsKey(ids[0]), isFalse);
      await Future<void>.delayed(const Duration(milliseconds: 25));
    }
    expect(engine.torrents.keys, [ids[1]]);

    expect(await engine.fetchFiles(ids[1], [0, 1]), [null, null]);
    expect(await engine.saveSessionStateInBackground(), isTrue);
    expect(File('${folder.path}/state').existsSync(), isTrue);

    // Closed with asks still under way: they're waited for.
    unawaited(engine.saveSessionStateInBackground());
    await engine.dispose(deleteFiles: false);
    expect(LibtorrentFlutter.isInitialized, isFalse);
  }, skip: Platform.isWindows ? false : 'Windows only');
}
