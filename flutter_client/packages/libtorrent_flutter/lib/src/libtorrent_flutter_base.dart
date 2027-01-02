// LibtorrentFlutter — Main engine class.
// Manages a libtorrent session with automatic tracker injection,
// status polling, and a built-in HTTP streaming server.

import 'dart:async';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';

import 'package:ffi/ffi.dart';

import 'background_reader.dart';
import 'ffi_bindings.dart';
import 'models.dart';

// ─── Tracker Management ─────────────────────────────────────────────────────

/// Automatically fetches and injects best public trackers into magnet URIs.
class TrackerManager {
  static final List<String> _extraTrackers = [];

  /// Fetch the latest best-performing tracker list from GitHub.
  static Future<void> fetchBestTrackers() async {
    try {
      final client = HttpClient();
      client.connectionTimeout = const Duration(seconds: 5);
      final req = await client.getUrl(Uri.parse(
          'https://raw.githubusercontent.com/ngosang/trackerslist/master/trackers_best.txt'));
      final res = await req.close();
      if (res.statusCode == 200) {
        final body = await res.transform(const SystemEncoding().decoder).join();
        final list = body
            .split('\n')
            .map((s) => s.trim())
            // This build has no HTTPS tracker support, and the list comes
            // from a third party: keep only UDP trackers, and only a few.
            .where((s) => s.startsWith('udp://'))
            .take(8)
            .toList();
        _extraTrackers.clear();
        _extraTrackers.addAll(list);
      }
      client.close(force: true);
    } catch (_) {}
  }

  /// Inject extra trackers into a magnet URI for better peer discovery.
  static String injectTrackers(String magnetUri) {
    if (_extraTrackers.isEmpty) return magnetUri;
    var uri = magnetUri;
    for (final tr in _extraTrackers) {
      if (!uri.contains(Uri.encodeComponent(tr))) {
        uri += '&tr=${Uri.encodeComponent(tr)}';
      }
    }
    return uri;
  }
}

// ─── Status converters ──────────────────────────────────────────────────────

TorrentInfo _toTorrentInfo(LtTorrentStatus s) => TorrentInfo(
  id:            s.id,
  name:          readCharArray(s.name, 512),
  savePath:      readCharArray(s.savePath, 1024),
  errorMsg:      readCharArray(s.errorMsg, 256),
  state:         stateFromInt(s.state),
  progress:      s.progress.clamp(0.0, 1.0),
  downloadRate:  s.downloadRate,
  uploadRate:    s.uploadRate,
  totalDone:     s.totalDone,
  totalWanted:   s.totalWanted,
  totalUploaded: s.totalUploaded,
  numPeers:      s.numPeers,
  numSeeds:      s.numSeeds,
  isPaused:      s.isPaused != 0,
  isFinished:    s.isFinished != 0,
  hasMetadata:   s.hasMetadata != 0,
  queuePosition: s.queuePosition,
);

FileInfo _toFileInfo(LtFileInfo f) => FileInfo(
  index:        f.index,
  name:         readCharArray(f.name, 512),
  path:         readCharArray(f.path, 1024),
  size:         f.size,
  isStreamable: f.isStreamable != 0,
);

StreamInfo _toStreamInfo(LtStreamStatus s) => StreamInfo(
  id:              s.id,
  torrentId:       s.torrentId,
  fileIndex:       s.fileIndex,
  url:             readCharArray(s.url, 256),
  fileSize:        s.fileSize,
  readHead:        s.readHead,
  streamState:     streamStateFromInt(s.streamState),
  bufferSeconds:   s.bufferSeconds,
  bufferPieces:    s.bufferPieces,
  readaheadWindow: s.readaheadWindow,
  activePeers:     s.activePeers,
  downloadRate:    s.downloadRate,
);

// ─── Off-UI-thread native calls ─────────────────────────────────────────────
// These run in a short-lived isolate: they re-open the native library there
// (already loaded in the process, so cheap) and take the session as an
// address, since pointers can't be captured by an isolate closure.

void _nativeStopStreams(int sessionAddress, List<int> streamIds) {
  final b = TorrentBridgeBindings.open();
  final session = Pointer<LtSessionOpaque>.fromAddress(sessionAddress);
  for (final id in streamIds) {
    try {
      b.stopStream(session, id);
    } catch (_) {}
  }
}

void _nativeDestroySession(int sessionAddress) {
  final b = TorrentBridgeBindings.open();
  b.destroySession(Pointer<LtSessionOpaque>.fromAddress(sessionAddress));
}

int _nativeReleaseAndTrim(
    int sessionAddress, int torrentId, int fileIndex, int keepFrom, int timeoutMs) {
  final b = TorrentBridgeBindings.open();
  final fn = b.releaseAndTrim;
  if (fn == null) return -1;
  return fn(Pointer<LtSessionOpaque>.fromAddress(sessionAddress), torrentId,
      fileIndex, keepFrom, timeoutMs);
}

List<int> _nativeFetchFiles(
    int sessionAddress, int torrentId, List<int> fileIndexes) {
  final fn = TorrentBridgeBindings.open().fetchFile;
  final session = Pointer<LtSessionOpaque>.fromAddress(sessionAddress);
  return [
    for (final i in fileIndexes) fn == null ? -1 : fn(session, torrentId, i),
  ];
}

bool _nativeSaveSessionState(int sessionAddress, String path) {
  final save = TorrentBridgeBindings.open().saveSessionState;
  if (save == null) return false;
  final p = path.toNativeUtf8();
  try {
    return save(Pointer<LtSessionOpaque>.fromAddress(sessionAddress), p) == 1;
  } finally {
    malloc.free(p);
  }
}

// ─── Status polling, off the UI thread ──────────────────────────────────────

typedef _EngineStatus = ({List<TorrentInfo> torrents, List<StreamInfo> streams});

int _nativeAddMagnet(int sessionAddress, String magnetUri, String savePath) {
  final b = TorrentBridgeBindings.open();
  final m = magnetUri.toNativeUtf8();
  final s = savePath.toNativeUtf8();
  try {
    final id = b.addMagnet(
        Pointer<LtSessionOpaque>.fromAddress(sessionAddress), m, s, 0);
    if (id < 0) throw Exception(b.lastError().toDartString());
    return id;
  } finally {
    malloc.free(m);
    malloc.free(s);
  }
}

/// Makes the reading of the session at [sessionAddress]'s statuses, for a
/// [BackgroundReader] (top-level: it's sent to its isolate, so it holds the
/// address alone).
Reading<_EngineStatus> Function() _statusReading(int sessionAddress) =>
    () => _StatusReading(sessionAddress);

class _StatusReading implements Reading<_EngineStatus> {
  _StatusReading(int sessionAddress)
      : _session = Pointer<LtSessionOpaque>.fromAddress(sessionAddress);

  static const _maxStreams = 64;

  final _b = TorrentBridgeBindings.open();
  final Pointer<LtSessionOpaque> _session;

  // Kept between reads (the torrents' was ~1.9 MB calloc'd every 600 ms);
  // grown when there are more torrents.
  Pointer<LtTorrentStatus> _torrents = nullptr;
  int _torrentsCap = 0;
  final Pointer<LtStreamStatus> _streams = calloc<LtStreamStatus>(_maxStreams);

  @override
  _EngineStatus read() {
    final count = _b.getTorrentCount(_session);
    if (count > _torrentsCap) {
      if (_torrents != nullptr) calloc.free(_torrents);
      _torrentsCap = count + 8;
      _torrents = calloc<LtTorrentStatus>(_torrentsCap);
    }
    final n = _torrents == nullptr
        ? 0
        : _b.getAllStatuses(_session, _torrents, _torrentsCap);
    final s = _b.getAllStreamStatuses(_session, _streams, _maxStreams);
    return (
      torrents: [for (var i = 0; i < n; i++) _toTorrentInfo(_torrents[i])],
      streams: [for (var i = 0; i < s; i++) _toStreamInfo(_streams[i])],
    );
  }

  @override
  void close() {
    if (_torrents != nullptr) calloc.free(_torrents);
    calloc.free(_streams);
  }
}

// ─── LibtorrentFlutter ──────────────────────────────────────────────────────

/// The main libtorrent engine for Flutter.
///
/// Usage:
/// ```dart
/// await LibtorrentFlutter.init();
/// final torrentId = LibtorrentFlutter.instance.addMagnet(magnetUri, savePath);
/// final stream = LibtorrentFlutter.instance.startStream(torrentId);
/// // Pass stream.url to your video player
/// ```
class LibtorrentFlutter {
  static LibtorrentFlutter? _instance;

  late final TorrentBridgeBindings _b;
  late final Pointer<LtSessionOpaque> _session;
  late final String _defaultSavePath;
  String? _sessionStatePath;

  // Torrent status
  final _torrentsCtrl = StreamController<Map<int, TorrentInfo>>.broadcast();
  final Map<int, TorrentInfo> _torrents = {};
  Timer? _pollTimer;

  // Stream status
  final _streamsCtrl = StreamController<Map<int, StreamInfo>>.broadcast();
  final Map<int, StreamInfo> _streams = {};

  LibtorrentFlutter._();

  /// The singleton instance. Only available after [init] completes.
  static LibtorrentFlutter get instance {
    if (_instance == null) throw StateError('LibtorrentFlutter.init() not called');
    return _instance!;
  }

  /// Whether the engine has been initialized.
  static bool get isInitialized => _instance != null;

  /// Initialize the libtorrent engine.
  ///
  /// - [listenInterface] — network interface to listen on (empty = all).
  /// - [downloadLimit] / [uploadLimit] — speed limits in bytes/sec (0 = unlimited).
  /// - [pollInterval] — how often to poll for torrent/stream status updates.
  /// - [fetchTrackers] — automatically fetch best public trackers on startup.
  /// - [defaultSavePath] — where to save torrent data. Defaults to system temp dir.
  /// - [sessionStatePath] — a file to restore the DHT routing table from,
  ///   and that [saveSessionState] writes it to, so a launch doesn't have
  ///   to find the network from scratch.
  static Future<void> init({
    String listenInterface = '',
    int downloadLimit = 0,
    int uploadLimit = 0,
    Duration pollInterval = const Duration(milliseconds: 600),
    bool fetchTrackers = true,
    String? defaultSavePath,
    String? sessionStatePath,
  }) async {
    if (_instance != null) return;
    final engine = LibtorrentFlutter._();

    // Fetch best trackers in background (fire & forget)
    if (fetchTrackers) {
      TrackerManager.fetchBestTrackers();
    }

    final lib = TorrentBridgeBindings.open();
    engine._b = lib;

    final iface = listenInterface.toNativeUtf8();
    final statePath = sessionStatePath?.toNativeUtf8() ?? nullptr;
    try {
      final withState = engine._b.createSessionWithState;
      final session = withState != null
          ? withState(iface, downloadLimit, uploadLimit, statePath)
          : engine._b.createSession(iface, downloadLimit, uploadLimit);
      if (session == nullptr) {
        final err = engine._b.lastError().toDartString();
        throw StateError('Failed to create libtorrent session: $err');
      }
      engine._session = session;
    } finally {
      malloc.free(iface);
      if (statePath != nullptr) malloc.free(statePath);
    }

    _instance = engine;
    engine._sessionStatePath = sessionStatePath;
    engine._defaultSavePath = defaultSavePath ?? Directory.systemTemp.path;
    engine._startPolling(pollInterval);
  }

  // ─── Public Streams ─────────────────────────────────────────────────────────

  /// Stream of all torrent statuses, emitted on every poll update.
  Stream<Map<int, TorrentInfo>> get torrentUpdates => _torrentsCtrl.stream;

  /// Stream of all active stream statuses.
  Stream<Map<int, StreamInfo>> get streamUpdates => _streamsCtrl.stream;

  /// Current snapshot of all known torrents.
  Map<int, TorrentInfo> get torrents => Map.unmodifiable(_torrents);

  /// Current snapshot of all active streams.
  Map<int, StreamInfo> get streams => Map.unmodifiable(_streams);

  /// libtorrent version string.
  String get libraryVersion => _b.version().toDartString();

  /// Writes the DHT routing table to the `sessionStatePath` given to
  /// [init], for the next launch to start from. Returns false when there's
  /// no path, the native library can't (see
  /// TorrentBridgeBindings.saveSessionState), or the write failed.
  bool saveSessionState() {
    final save = _b.saveSessionState;
    final path = _sessionStatePath;
    if (save == null || path == null) return false;
    final p = path.toNativeUtf8();
    try {
      return save(_session, p) == 1;
    } finally {
      malloc.free(p);
    }
  }

  /// [saveSessionState] off the UI thread, for the now-and-then saves while
  /// the app's in use: it waits for the engine's network thread, and writes
  /// a file. (Leaving the app, the plain one: this might not get to finish.)
  Future<bool> saveSessionStateInBackground() {
    final path = _sessionStatePath;
    if (path == null || _disposed) return Future.value(false);
    final addr = _session.address;
    return _inBackground(() => _nativeSaveSessionState(addr, path));
  }

  // Calls under way in the background, so dispose can wait for them: they
  // use the session.
  final Set<Future<void>> _pendingAsks = {};

  Future<R> _inBackground<R>(R Function() ask) {
    final answer = Isolate.run(ask);
    late final Future<void> done;
    done = answer.then<void>((_) {}, onError: (_) {}).whenComplete(
        () => _pendingAsks.remove(done));
    _pendingAsks.add(done);
    return answer;
  }

  // ─── Torrent Management ─────────────────────────────────────────────────────

  /// Add a torrent from a magnet URI.
  ///
  /// Returns the torrent ID. [savePath] defaults to the path set in init().
  /// Set [streamOnly] to true to prevent background downloading.
  int addMagnet(String magnetUri, [String? savePath, bool streamOnly = false]) {
    final enhanced = TrackerManager.injectTrackers(magnetUri);
    final m = enhanced.toNativeUtf8();
    final s = (savePath ?? _defaultSavePath).toNativeUtf8();
    try {
      final id = _b.addMagnet(_session, m, s, streamOnly ? 1 : 0);
      if (id < 0) throw Exception(_b.lastError().toDartString());
      return id;
    } finally {
      malloc.free(m); malloc.free(s);
    }
  }

  /// As [addMagnet], off the thread that draws: adding waits for the
  /// engine's network thread (some 6 ms each on a PC that's idle, far more
  /// on a phone or while that thread is busy), and opening a title adds
  /// several at once.
  Future<int> addMagnetInBackground(String magnetUri, [String? savePath]) {
    if (_disposed) return Future.error(StateError('The engine is closed'));
    final addr = _session.address;
    final enhanced = TrackerManager.injectTrackers(magnetUri);
    final path = savePath ?? _defaultSavePath;
    return _inBackground(() => _nativeAddMagnet(addr, enhanced, path));
  }

  /// Add a torrent from a .torrent file path.
  int addTorrentFile(String filePath, [String? savePath, bool streamOnly = false]) {
    final f = filePath.toNativeUtf8();
    final s = (savePath ?? _defaultSavePath).toNativeUtf8();
    try {
      final id = _b.addTorrentFile(_session, f, s, streamOnly ? 1 : 0);
      if (id < 0) throw Exception(_b.lastError().toDartString());
      return id;
    } finally {
      malloc.free(f); malloc.free(s);
    }
  }

  /// Remove a torrent. Optionally delete downloaded files.
  ///
  /// Its streams are stopped first. The torrent leaves [torrents] at once;
  /// when streams had to be stopped, the native removal follows once those
  /// stops (which run off the UI thread) have finished.
  void removeTorrent(int id, {bool deleteFiles = false}) {
    final hadStreams = _streams.values.any((s) => s.torrentId == id);
    stopAllStreamsForTorrent(id);
    _torrents.remove(id);
    _goneTorrents.add(id);
    _torrentsCtrl.add(Map.unmodifiable(_torrents));
    final session = _session;
    void nativeRemove() => _b.removeTorrent(session, id, deleteFiles ? 1 : 0);
    if (!hadStreams && _pendingStops.isEmpty) {
      nativeRemove();
    } else {
      Future.wait(_pendingStops.toList()).then((_) => nativeRemove());
    }
  }

  /// Whether the native library can [releaseAndTrim] (engine v4 and later).
  bool get canReleaseAndTrim => _b.releaseAndTrim != null;

  // Torrents a releaseAndTrim is working on: the status poll leaves them
  // out until it's done.
  final Set<int> _releasing = {};

  /// Stops a torrent's streams, pauses it, saves its resume data and takes
  /// it out of the session WITHOUT deleting its files; then shrinks what's
  /// kept on disk to bytes [keepFrom] onwards of file [fileIndex] (plus
  /// every file's head and tail). A negative [keepFrom] only releases.
  /// Runs off the UI thread. Returns the bytes still kept on disk; -1 when
  /// the torrent was taken out of the session but not trimmed; or null when
  /// it is still in the session (the native library can't do this — older
  /// than engine v4 — or it failed before releasing it).
  Future<int?> releaseAndTrim(
    int torrentId, {
    required int fileIndex,
    required int keepFrom,
  }) async {
    final fn = _b.releaseAndTrim;
    if (fn == null) return null;
    final streamIds = _streams.entries
        .where((e) => e.value.torrentId == torrentId)
        .map((e) => e.key)
        .toList();
    for (final sid in streamIds) {
      _streams.remove(sid);
    }
    _stopping.addAll(streamIds);
    _goneStreams.addAll(streamIds);
    _releasing.add(torrentId);
    _goneTorrents.add(torrentId);
    _torrents.remove(torrentId);
    _streamsCtrl.add(Map.unmodifiable(_streams));
    _torrentsCtrl.add(Map.unmodifiable(_torrents));
    final addr = _session.address;
    try {
      final kept = await Isolate.run(
          () => _nativeReleaseAndTrim(addr, torrentId, fileIndex, keepFrom, 10000));
      // >= 0: released and trimmed; -1: released, not trimmed; -2: still
      // in the session. Anything else: ask the session.
      if (kept >= 0) return kept;
      if (kept == -1 || kept == -2) return kept == -1 ? -1 : null;
      return _inSession(torrentId) ? null : -1;
    } catch (_) {
      return _inSession(torrentId) ? null : -1;
    } finally {
      _stopping.removeAll(streamIds);
      _releasing.remove(torrentId);
    }
  }

  /// Whether torrent [id] is still in the native session.
  bool _inSession(int id) {
    final out = calloc<LtTorrentStatus>();
    try {
      return _b.getStatus(_session, id, out) == 1;
    } catch (_) {
      return false;
    } finally {
      calloc.free(out);
    }
  }

  /// Pause a torrent.
  void pauseTorrent(int id) => _b.pauseTorrent(_session, id);

  /// Resume a paused torrent.
  void resumeTorrent(int id) => _b.resumeTorrent(_session, id);

  /// Recheck torrent integrity.
  void recheckTorrent(int id) => _b.recheckTorrent(_session, id);

  // ─── File Enumeration ───────────────────────────────────────────────────────

  /// Get the list of files in a torrent (requires metadata).
  List<FileInfo> getFiles(int torrentId) {
    final count = _b.getFileCount(_session, torrentId);
    if (count <= 0) return [];
    final buf = calloc<LtFileInfo>(count);
    try {
      final n = _b.getFiles(_session, torrentId, buf, count);
      return List.generate(n, (i) => _toFileInfo(buf[i]));
    } finally {
      calloc.free(buf);
    }
  }

  /// Set download priorities per file (0 = skip, 1-7 = priority levels).
  void setFilePriorities(int torrentId, List<int> priorities) {
    final count = priorities.length;
    final buf = calloc<Int32>(count);
    try {
      for (var i = 0; i < count; i++) {
        buf[i] = priorities[i];
      }
      _b.setFilePriorities(_session, torrentId, buf, count);
    } finally {
      calloc.free(buf);
    }
  }

  // ─── Streaming ──────────────────────────────────────────────────────────────

  /// Start streaming a file from a torrent.
  ///
  /// Returns [StreamInfo] with an HTTP URL that can be passed to any video player.
  /// [fileIndex] = -1 auto-selects the largest streamable file.
  /// [maxCacheBytes] controls how much RAM the piece cache uses (0 = default ~128MB).
  StreamInfo startStream(int torrentId, {int fileIndex = -1, int maxCacheBytes = 0}) {
    final streamId = _b.startStream(_session, torrentId, fileIndex, maxCacheBytes);
    if (streamId < 0) {
      throw Exception('startStream failed: ${_b.lastError().toDartString()}');
    }
    final statusBuf = calloc<LtStreamStatus>();
    try {
      final ok = _b.getStreamStatus(_session, streamId, statusBuf);
      if (ok == 0) throw Exception('Failed to get stream status');
      final info = _toStreamInfo(statusBuf.ref);
      _streams[streamId] = info;
      _streamsCtrl.add(Map.unmodifiable(_streams));
      return info;
    } finally {
      calloc.free(statusBuf);
    }
  }

  /// Stop a stream.
  ///
  /// The stream disappears from [streams] at once; the native stop (which
  /// can block for a few hundred ms) runs off the UI thread. The returned
  /// future completes when it has finished — await it before starting
  /// another stream of the same torrent.
  Future<void> stopStream(int streamId) => _stopStreams([streamId]);

  /// Stop all streams for a specific torrent. See [stopStream] for the
  /// returned future.
  Future<void> stopAllStreamsForTorrent(int torrentId) {
    final toStop = _streams.entries
        .where((e) => e.value.torrentId == torrentId)
        .map((e) => e.key)
        .toList();
    return _stopStreams(toStop);
  }

  // Stream ids whose native stop is still running: the status poll must not
  // bring them back into [streams].
  final Set<int> _stopping = {};
  // Native stops in flight, so dispose can wait for them.
  final Set<Future<void>> _pendingStops = {};

  Future<void> _stopStreams(List<int> ids) {
    if (ids.isEmpty) return Future.value();
    for (final id in ids) {
      _streams.remove(id);
      _stopping.add(id);
      _goneStreams.add(id);
    }
    _streamsCtrl.add(Map.unmodifiable(_streams));
    final addr = _session.address;
    late final Future<void> done;
    done = Isolate.run(() => _nativeStopStreams(addr, ids)).catchError((_) {})
        .whenComplete(() {
      _stopping.removeAll(ids);
      _pendingStops.remove(done);
    });
    _pendingStops.add(done);
    return done;
  }

  /// Get the current info for a specific stream, or null if not found.
  StreamInfo? getStreamInfo(int streamId) => _streams[streamId];

  /// Whether a torrent is currently being streamed.
  bool isStreaming(int torrentId) =>
      _streams.values.any((s) => s.torrentId == torrentId && s.isActive);

  /// Preload head + tail of the stream file for fast playback start.
  /// Port of TorrServer's torr/preload.go Preload() function.
  /// [preloadBytes] = 0 defaults to 16MB (head + tail).
  bool preloadStream(int streamId, {int preloadBytes = 0}) {
    return _b.preloadStream(_session, streamId, preloadBytes) != 0;
  }

  /// Has stream [streamId] download bytes [offset, offset + length) of its
  /// file soon, without a reader — a spot playback is about to go to (a
  /// resume's start, a Skip button's target). [deadlineMs] 0 puts them
  /// before anything else; a few seconds, after the pieces playback is
  /// waiting on. Does nothing with an engine built before this was added.
  void prefetchRange(int streamId, int offset, int length,
      {int deadlineMs = 0}) {
    _b.prefetchRange?.call(_session, streamId, offset, length, deadlineMs);
  }

  /// Playback of stream [streamId] will start at byte [offset] of its file
  /// (resuming partway in), or nowhere in particular (null). Until it gets
  /// there, the player's reads well before it are of the file's headers:
  /// they fetch little more than they read, and leave the start's pieces
  /// (see [prefetchRange]) be. Does nothing with an engine built before
  /// this was added.
  void setStreamStart(int streamId, int? offset) {
    _b.setStreamStart?.call(_session, streamId, offset ?? -1);
  }

  /// Configure the TorrServer-style cache for an active stream.
  /// Port of TorrServer's settings/btsets.go BTSets fields.
  ///
  /// - [capacity] — cache size in bytes (default 64MB).
  /// - [readAheadPct] — percentage 5-100 of cache used for read-ahead (default 95%).
  /// - [connectionsLimit] — max concurrent piece requests per reader (default 25).
  void setCacheSettings(int streamId, {
    int capacity = 0,
    int readAheadPct = 0,
    int connectionsLimit = 0,
  }) {
    _b.setCacheSettings(_session, streamId, capacity, readAheadPct, connectionsLimit);
  }

  // ─── Speed Limits ─────────────────────────────────────────────────────────

  /// Set download speed limit in bytes/sec (0 = unlimited).
  void setDownloadLimit(int bps) => _b.setDownloadLimit(_session, bps);

  /// Set upload speed limit in bytes/sec (0 = unlimited).
  void setUploadLimit(int bps) => _b.setUploadLimit(_session, bps);

  /// Tells the engine whether the device is on mobile data ([metered]: few
  /// unchoke slots and a low upload cap) or on Wi-Fi/ethernet (normal).
  /// Returns false, doing nothing, with a native library that predates the
  /// call.
  bool setMetered(bool metered) {
    final fn = _b.setMetered;
    if (fn == null) return false;
    fn(_session, metered ? 1 : 0);
    return true;
  }

  /// Tells the engine the device has little memory ([low]: a smaller
  /// memory cache and disk write queue). Returns false, doing nothing, with
  /// a native library that predates the call.
  bool setLowMemory(bool low) {
    final fn = _b.setLowMemory;
    if (fn == null) return false;
    fn(_session, low ? 1 : 0);
    return true;
  }

  /// Has the small files [fileIndexes] of torrent [torrentId] (subtitles
  /// beside the video) downloaded into its save path, without disturbing
  /// what's streaming. Asks again each call, off the UI thread; for each, in
  /// order: true once it's all on disk, false while it's on its way, null
  /// when it can't be (unknown torrent or file, or a native library that
  /// predates the call).
  Future<List<bool?>> fetchFiles(int torrentId, List<int> fileIndexes) async {
    if (_b.fetchFile == null || _disposed) {
      return List.filled(fileIndexes.length, null);
    }
    final addr = _session.address;
    final got = await _inBackground(
        () => _nativeFetchFiles(addr, torrentId, fileIndexes));
    return [for (final r in got) r < 0 ? null : r == 1];
  }

  // ─── Engine Configuration — port of settings/btsets.go + btserver.go ───────

  /// Apply TorrServer-style engine configuration.
  ///
  /// Port of btserver.go configure(). Maps [BtConfig] fields to libtorrent
  /// settings_pack values: encryption, DHT, UPnP, rate limits, etc.
  /// Also applies cache/reader settings to all future streams.
  void configureSession(BtConfig config) {
    final cfgPtr = calloc<LtBtConfig>();
    try {
      cfgPtr.ref.cacheSize = config.cacheSize;
      cfgPtr.ref.readerReadAhead = config.readerReadAhead;
      cfgPtr.ref.preloadCache = config.preloadCache;
      cfgPtr.ref.connectionsLimit = config.connectionsLimit;
      cfgPtr.ref.torrentDisconnectTimeout = config.torrentDisconnectTimeout;
      cfgPtr.ref.forceEncrypt = config.forceEncrypt ? 1 : 0;
      cfgPtr.ref.disableTcp = config.disableTcp ? 1 : 0;
      cfgPtr.ref.disableUtp = config.disableUtp ? 1 : 0;
      cfgPtr.ref.disableUpload = config.disableUpload ? 1 : 0;
      cfgPtr.ref.disableDht = config.disableDht ? 1 : 0;
      cfgPtr.ref.disableUpnp = config.disableUpnp ? 1 : 0;
      cfgPtr.ref.enableIpv6 = config.enableIpv6 ? 1 : 0;
      cfgPtr.ref.downloadRateLimit = config.downloadRateLimit;
      cfgPtr.ref.uploadRateLimit = config.uploadRateLimit;
      cfgPtr.ref.peersListenPort = config.peersListenPort;
      cfgPtr.ref.responsiveMode = config.responsiveMode ? 1 : 0;
      _b.configureSession(_session, cfgPtr);
    } finally {
      calloc.free(cfgPtr);
    }
  }

  /// Get TorrServer's default engine configuration.
  ///
  /// Port of settings.SetDefaultConfig(). Returns a [BtConfig] with the
  /// same defaults TorrServer uses out of the box.
  BtConfig getDefaultConfig() {
    final cfgPtr = calloc<LtBtConfig>();
    try {
      _b.getDefaultConfig(cfgPtr);
      return BtConfig(
        cacheSize: cfgPtr.ref.cacheSize,
        readerReadAhead: cfgPtr.ref.readerReadAhead,
        preloadCache: cfgPtr.ref.preloadCache,
        connectionsLimit: cfgPtr.ref.connectionsLimit,
        torrentDisconnectTimeout: cfgPtr.ref.torrentDisconnectTimeout,
        forceEncrypt: cfgPtr.ref.forceEncrypt != 0,
        disableTcp: cfgPtr.ref.disableTcp != 0,
        disableUtp: cfgPtr.ref.disableUtp != 0,
        disableUpload: cfgPtr.ref.disableUpload != 0,
        disableDht: cfgPtr.ref.disableDht != 0,
        disableUpnp: cfgPtr.ref.disableUpnp != 0,
        enableIpv6: cfgPtr.ref.enableIpv6 != 0,
        downloadRateLimit: cfgPtr.ref.downloadRateLimit,
        uploadRateLimit: cfgPtr.ref.uploadRateLimit,
        peersListenPort: cfgPtr.ref.peersListenPort,
        responsiveMode: cfgPtr.ref.responsiveMode != 0,
      );
    } finally {
      calloc.free(cfgPtr);
    }
  }

  /// Number of active streams across all torrents.
  int get activeStreamCount => _b.getActiveStreams(_session);

  // ─── Polling ──────────────────────────────────────────────────────────────

  void _startPolling(Duration interval) {
    _statusReader = BackgroundReader(_statusReading(_session.address));
    _pollTimer = Timer.periodic(interval, (_) => _poll());
  }

  // Asks the engine off the UI thread: every status waits for the engine's
  // network thread, which can be busy for seconds (see BackgroundReader).
  late final BackgroundReader<_EngineStatus> _statusReader;
  bool _polling = false;
  bool _disposed = false;

  // Torrents and streams let go of while a poll's answer is on its way: it
  // may still have them, from just before, and mustn't bring them back.
  final Set<int> _goneTorrents = {};
  final Set<int> _goneStreams = {};

  Future<void> _poll() async {
    // The last answer's still on its way (the engine's busy): this one's
    // skipped, and what's known stays as it was.
    if (_polling || _disposed) return;
    _polling = true;
    _goneTorrents
      ..clear()
      ..addAll(_releasing);
    _goneStreams
      ..clear()
      ..addAll(_stopping);
    try {
      final status = await _statusReader.read();
      if (status == null || _disposed) return;
      _applyTorrents(status.torrents);
      _applyStreams(status.streams);
    } finally {
      _polling = false;
    }
  }

  void _applyTorrents(List<TorrentInfo> all) {
    bool changed = false;
    final seen = <int>{};
    for (final info in all) {
      seen.add(info.id);
      if (_releasing.contains(info.id) || _goneTorrents.contains(info.id)) {
        continue;
      }
      final old = _torrents[info.id];
      if (old == null || _changed(old, info)) {
        _torrents[info.id] = info;
        changed = true;
      }
    }
    final stale = _torrents.keys.where((k) => !seen.contains(k)).toList();
    for (final k in stale) {
      _torrents.remove(k);
      changed = true;
    }
    if (changed) _torrentsCtrl.add(Map.unmodifiable(_torrents));
  }

  void _applyStreams(List<StreamInfo> all) {
    bool changed = false;
    for (final info in all) {
      if (_stopping.contains(info.id) || _goneStreams.contains(info.id)) {
        continue;
      }
      final old  = _streams[info.id];
      if (old == null ||
          old.streamState != info.streamState ||
          old.bufferPieces != info.bufferPieces ||
          old.readHead    != info.readHead ||
          old.activePeers != info.activePeers) {
        _streams[info.id] = info;
        changed = true;
      }
      if (!info.isActive) {
        _streams.remove(info.id);
        changed = true;
      }
    }
    if (changed) _streamsCtrl.add(Map.unmodifiable(_streams));
  }

  bool _changed(TorrentInfo a, TorrentInfo b) =>
      a.state       != b.state       ||
      a.progress    != b.progress    ||
      a.downloadRate!= b.downloadRate||
      a.uploadRate  != b.uploadRate  ||
      a.totalDone   != b.totalDone   ||
      a.numPeers    != b.numPeers    ||
      a.isPaused    != b.isPaused    ||
      a.hasMetadata != b.hasMetadata ||
      a.name        != b.name;

  // ─── Cleanup ───────────────────────────────────────────────────────────────

  /// Clean up a single torrent: stops its streams, removes it, deletes files.
  ///
  /// Returns true if the torrent existed and was removed, false if it was
  /// already gone.
  bool disposeTorrent(int torrentId) {
    if (!_torrents.containsKey(torrentId)) return false;

    // Stop any active streams for this torrent
    stopAllStreamsForTorrent(torrentId);

    // Remove the torrent and delete its files
    removeTorrent(torrentId, deleteFiles: true);
    return true;
  }

  /// Clean up ALL torrents: stops every stream, removes every torrent,
  /// deletes all downloaded files. Call this on your exit button.
  void disposeAll() {
    // Stop all streams first
    for (final sid in _streams.keys.toList()) {
      try { stopStream(sid); } catch (_) {}
    }

    // Remove all torrents and delete their files
    for (final tid in _torrents.keys.toList()) {
      try { removeTorrent(tid, deleteFiles: true); } catch (_) {}
    }
  }

  /// Shut down the engine entirely. Calls [disposeAll] first — or, with
  /// [deleteFiles] false, just stops the streams, keeping every torrent's
  /// downloaded data on disk for next time — then destroys the native
  /// session. After this, you'd need to call [init] again to use the
  /// engine.
  Future<void> dispose({bool deleteFiles = true}) async {
    if (deleteFiles) {
      disposeAll();
    } else {
      for (final sid in _streams.keys.toList()) {
        try { stopStream(sid); } catch (_) {}
      }
    }
    _pollTimer?.cancel();
    _disposed = true;
    // Let a status being read finish: it uses the session.
    await _statusReader.close();
    await Future.wait(_pendingAsks.toList());
    // Let the stops in flight finish, then tear the session down off the UI
    // thread (it can block for seconds).
    await Future.wait(_pendingStops.toList());
    final addr = _session.address;
    await Isolate.run(() => _nativeDestroySession(addr));
    await _torrentsCtrl.close();
    await _streamsCtrl.close();
    _instance = null;
  }
}
