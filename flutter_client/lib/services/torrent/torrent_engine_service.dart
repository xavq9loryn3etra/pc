import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart' show ValueNotifier;
import 'package:flutter/widgets.dart' show AppLifecycleListener;
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:libtorrent_flutter/libtorrent_flutter.dart';
import 'free_space.dart';
import 'torrent_download_registry.dart';
import 'torrent_paths.dart';
import 'torrent_storage_service.dart';
import 'warm_owners.dart';
import '../tv_device.dart';

class TorrentEngineService {
  static final TorrentEngineService _instance = TorrentEngineService._();
  static TorrentEngineService get instance => _instance;
  TorrentEngineService._();

  bool _initialized = false;
  // Why the last init() attempt failed, if it did — surfaced by
  // streamMagnet() instead of the much vaguer "init() not called" that
  // LibtorrentFlutter.instance throws afterwards.
  Object? _initError;

  static const int _downloadLimitBytesPerSec = 10 * 1024 * 1024; // 10 MB/s
  static const int _uploadLimitBytesPerSec = 1 * 1024 * 1024; // 1 MB/s

  /// Normal foreground piece-cache size — how far ahead of the read head a
  /// stream is allowed to buffer. See [setStreamCacheCapacity].
  static const int defaultStreamCacheBytes = 500 * 1024 * 1024; // 500 MB

  /// What a stream may fetch ahead until its video is playing (or for a
  /// head start): the engine's minimum read-ahead. At [defaultStreamCacheBytes]
  /// from the start, a whole small file was wanted at once, and on a thin
  /// swarm (one peer) the few pieces the player needed to begin shared the
  /// connection with all the rest — an SD episode took ~55 s to start. The
  /// player raises it once the video plays (see setStreamCacheCapacity).
  static const int startupStreamCacheBytes = 16 * 1024 * 1024; // 16 MB

  // The start in progress, so callers arriving meanwhile wait for it
  // instead of starting the engine a second time.
  Future<void>? _initializing;

  Future<void> init() {
    if (_initialized) return Future.value();
    return _initializing ??= _init().whenComplete(() => _initializing = null);
  }

  Future<void> _init() async {
    try {
      // Application-support dir, not the OS temp dir — see TorrentPaths for
      // why: temp can be purged by the OS independently of app logic, which
      // would silently undo the "keep downloaded data" behavior below.
      final savePath = await TorrentPaths.torrentsDir();
      await TorrentPaths.prepare();

      await LibtorrentFlutter.init(
        downloadLimit: _downloadLimitBytesPerSec,
        uploadLimit: _uploadLimitBytesPerSec,
        fetchTrackers: true, // Inject public trackers
        defaultSavePath: savePath,
        sessionStatePath: await TorrentPaths.engineStateFile(),
      );
      _keepSessionStateSaved();

      // Apply explicit session tuning instead of relying on whatever the
      // native library's own hardcoded defaults happen to be. In particular:
      // keep DHT/encryption/transports permissive — a smaller compatible-peer
      // pool makes "fails to stream despite seeds" worse, not better — and
      // raise the per-reader connection limit + preload share so a stream
      // fills its buffer faster once peers are actually available.
      // downloadRateLimit/uploadRateLimit here are in KB/s (vs. bytes/sec
      // above) — kept in sync so this doesn't silently override the caps
      // just set via LibtorrentFlutter.init().
      final defaults = engine.getDefaultConfig();
      engine.configureSession(defaults.copyWith(
        connectionsLimit: 50,
        preloadCache: 70,
        downloadRateLimit: _downloadLimitBytesPerSec ~/ 1024,
        uploadRateLimit: _uploadLimitBytesPerSec ~/ 1024,
        responsiveMode: true,
      ));

      // A weak TV (TvDevice.isLowMemory): half the engine's memory cache
      // and a smaller disk write queue (no-op with an older engine build).
      if (TvDevice.isLowMemory) {
        print('[engine] low-memory mode: '
            '${engine.setLowMemory(true) ? 'on' : 'not in this engine'}');
      }

      _initialized = true;
      _initError = null;
      _watchMetered();
    } catch (e) {
      _initError = e;
      print('Error initializing Torrent Engine: $e');
    }
  }

  LibtorrentFlutter get engine => LibtorrentFlutter.instance;

  Timer? _stateSaveTimer;
  AppLifecycleListener? _lifecycle;
  StreamSubscription<List<ConnectivityResult>>? _meteredWatch;

  bool _onMobileData = false;
  bool _uploadEased = false;

  // (A no-op with an engine build that predates it.)
  void _applyUploadProfile() => engine.setMetered(_onMobileData || _uploadEased);

  /// While the film playing is struggling ([eased]: see UploadEasing), the
  /// engine uploads as little as on mobile data, leaving a slow line to the
  /// download.
  void easeUpload(bool eased) {
    if (!_initialized || eased == _uploadEased) return;
    _uploadEased = eased;
    try {
      _applyUploadProfile();
      print('[engine] uploading ${eased ? 'eased: the film comes first' : 'as usual'}');
    } catch (e) {
      print('Error easing the upload: $e');
    }
  }

  /// Tells the engine when the device moves between mobile data and
  /// Wi-Fi/ethernet, so on mobile data it uploads little and keeps few
  /// peers unchoked (see LibtorrentFlutter.setMetered; a no-op with an
  /// engine build that predates it). Offline leaves the last setting.
  void _watchMetered() {
    void apply(List<ConnectivityResult> links) {
      try {
        if (links.contains(ConnectivityResult.wifi) ||
            links.contains(ConnectivityResult.ethernet)) {
          _onMobileData = false;
        } else if (links.contains(ConnectivityResult.mobile)) {
          _onMobileData = true;
        }
        _applyUploadProfile();
      } catch (e) {
        print('Error setting the metered profile: $e');
      }
    }

    _meteredWatch?.cancel();
    try {
      _meteredWatch = Connectivity().onConnectivityChanged.listen(apply);
      Connectivity().checkConnectivity().then(apply, onError: (Object _) {});
    } catch (_) {}
  }

  /// Saves the engine's map of the network (its DHT routing table) every
  /// few minutes and whenever the app leaves the screen — mobile apps are
  /// usually killed in the background rather than closed — so the next
  /// launch restores it (see LibtorrentFlutter.init's sessionStatePath)
  /// and finds peers right away instead of rediscovering the network for
  /// a minute or more first.
  void _keepSessionStateSaved() {
    void save() {
      try {
        if (engine.saveSessionState()) print('Torrent engine state saved');
      } catch (e) {
        print('Error saving torrent engine state: $e');
      }
    }

    // (Off the thread that draws: it waits for the engine.)
    _stateSaveTimer = Timer.periodic(const Duration(minutes: 3), (_) async {
      try {
        if (await engine.saveSessionStateInBackground()) {
          print('Torrent engine state saved');
        }
      } catch (e) {
        print('Error saving torrent engine state: $e');
      }
    });
    _lifecycle = AppLifecycleListener(onHide: save);
  }

  // High-availability public trackers — appended to every magnet so
  // libtorrent can connect to the swarm immediately via announce URLs
  // instead of relying solely on DHT bootstrap (which can take 1–2 min).
  // Long-running ones from ngosang/trackerslist's "best" list (Oct 2026);
  // UDP only, as our own engine build has no HTTPS support.
  /// Public trackers, asked for every torrent (and, by StreamResolver,
  /// for live sharer counts — see TrackerScrape).
  static const publicTrackers = [
    'udp://tracker.opentrackr.org:1337/announce',
    'udp://open.stealth.si:80/announce',
    'udp://tracker.torrent.eu.org:451/announce',
    'udp://open.demonii.com:1337/announce',
    'udp://exodus.desync.com:6969/announce',
    'udp://explodie.org:6969/announce',
    'udp://tracker.dler.org:6969/announce',
    'udp://open.tracker.cl:1337/announce',
  ];

  // Torrents added this session, by lowercase info hash — so a torrent
  // that's already connecting (a head start, an earlier play) is reused
  // rather than added again under a second id.
  final Map<String, int> _idsByHash = {};
  // Connections in progress, by lowercase info hash: callers wanting the
  // same torrent at the same time share one wait.
  final Map<String, Future<int>> _connecting = {};
  // Torrents with a stream running: a head start or a lost race finishing
  // late must never pause one of these.
  final Set<int> _streaming = {};
  // Head starts still fetching, by lowercase info hash (see warmUp).
  final Set<String> _warming = {};
  // Who holds each head start, so coolDown ends it only for the last one.
  final WarmOwners _warmOwners = WarmOwners();
  // Torrents whose folder already had files when they were added: a failed
  // start doesn't delete them (see discardFailedStart).
  final Set<String> _hadData = {};
  // Torrents added only to see what's inside them (see lookInside), by
  // lowercase info hash: paused once their metadata is in, until a head
  // start or Play takes one over or it's put away (see putAway).
  final Set<String> _lookedInside = {};
  // Of those, the ones put away while still connecting: removed once their
  // metadata comes (see lookInside).
  final Set<String> _putAwayEarly = {};

  /// Add magnet, wait for metadata, start stream, return local URL
  Future<StreamResult> streamMagnet(
    String infoHash, {
    int? fileIndex,
    List<String> trackers = const [],
  }) async {
    final id = await connect(infoHash, trackers: trackers);
    try {
      return await startStream(id, fileIndex: fileIndex);
    } catch (e) {
      discardFailedStart(id);
      rethrow;
    }
  }

  /// For a torrent [startStream] failed on: removes it, with its files, only
  /// when that loses nothing — nothing downloaded yet, no files there
  /// before, no head start holding it. Otherwise just pauses it.
  void discardFailedStart(int id) {
    final key = _keyOf(id);
    final hasData = (engine.torrents[id]?.totalDone ?? 0) > 0 ||
        (key != null && (_hadData.contains(key) || _warmOwners.owns(key)));
    if (hasData) {
      pause(id);
    } else {
      cleanup(id);
    }
  }

  /// The files inside torrent [infoHash]: only its metadata (a few KB) is
  /// fetched, none of the video. One this call adds is paused as soon as
  /// its metadata is in, and stays in the session for a head start or Play
  /// to take over at once (both [connect] and resume it) until [putAway].
  /// Throws as [connect] does when its metadata doesn't come.
  Future<List<FileInfo>> lookInside(
    String infoHash, {
    List<String> trackers = const [],
  }) async {
    final key = infoHash.toLowerCase();
    final added = _liveId(key) == null && !_connecting.containsKey(key);
    if (added) {
      _lookedInside.add(key);
      _putAwayEarly.remove(key);
    }
    final int id;
    try {
      id = await connect(key, trackers: trackers);
    } catch (_) {
      _lookedInside.remove(key);
      _putAwayEarly.remove(key);
      rethrow;
    }
    final files = filesOf(id);
    if (added && !_streaming.contains(id) && !_warmOwners.owns(key)) {
      if (_lookedInside.contains(key)) {
        // Nothing of the video: Play resumes it.
        try {
          engine.pauseTorrent(id);
        } catch (_) {}
      } else if (_putAwayEarly.remove(key)) {
        _discard(id);
      }
    }
    return files;
  }

  /// Ends what [lookInside] added for [infoHashes] and nobody has taken
  /// over since (a head start, Play): out of the session, its folder too
  /// when nothing was in it before. Others are left alone.
  void putAway(Iterable<String> infoHashes) {
    for (final infoHash in infoHashes) {
      final key = infoHash.toLowerCase();
      if (!_lookedInside.remove(key)) continue;
      if (_connecting.containsKey(key)) {
        // Removed once its metadata comes (see lookInside).
        _putAwayEarly.add(key);
        continue;
      }
      final id = _liveId(key);
      if (id == null || _streaming.contains(id) || _warmOwners.owns(key)) {
        continue;
      }
      _discard(id);
    }
  }

  /// Removes torrent [infoHash], found to be a fake (see
  /// StreamResolver.insideProblem), unless it's playing: with its folder,
  /// unless that had files before it was added.
  void discardFake(String infoHash) {
    final key = infoHash.toLowerCase();
    _lookedInside.remove(key);
    if (_connecting.containsKey(key)) {
      _putAwayEarly.add(key);
      return;
    }
    final id = _liveId(key);
    if (id == null || _streaming.contains(id)) return;
    _warmOwners.clear(key);
    _discard(id);
  }

  /// Out of the session: with its folder when nothing was downloaded and
  /// nothing was there before, else keeping its files (see dropLoser).
  void _discard(int id) {
    final key = _keyOf(id);
    final hasData = (engine.torrents[id]?.totalDone ?? 0) > 0 ||
        (key != null && _hadData.contains(key));
    if (hasData) {
      unawaited(dropLoser(id));
    } else {
      cleanup(id);
    }
  }

  String? _keyOf(int id) {
    for (final e in _idsByHash.entries) {
      if (e.value == id) return e.key;
    }
    return null;
  }

  /// Adds [infoHash] (or finds it already added this session), lets it run
  /// and waits for its metadata — the torrent's table of contents, which
  /// has to come from the people sharing it before anything can play.
  /// Returns its id. [trackers] are the finder's own for this torrent, used
  /// next to ours. One that doesn't get its metadata in time is removed if
  /// this call added it.
  Future<int> connect(
    String infoHash, {
    List<String> trackers = const [],
  }) async {
    if (!_initialized) {
      await init();
    }
    if (!_initialized) {
      throw StateError(
          'The torrent engine failed to start on this device ($_initError)');
    }
    if (!isValidInfoHash(infoHash)) {
      throw ArgumentError.value(infoHash, 'infoHash', 'Not an info hash');
    }
    final key = infoHash.toLowerCase();
    // A trim of this same torrent in flight (the player just closed): wait,
    // so it isn't added again while still being released.
    final trimming = _trimming[key];
    if (trimming != null) {
      try {
        await trimming;
      } catch (_) {}
    }
    // Possibly paused (a finished head start, a closed player): resumed
    // even when a connection is already in progress, which a page left
    // mid-head-start pauses (see coolDown).
    final known = _liveId(key);
    if (known != null) engine.resumeTorrent(known);
    // A block body, not `=> _connecting.remove(key)`: that returns the
    // removed future — this one — and whenComplete waits for a returned
    // future, so it would wait on itself forever.
    return _connecting[key] ??= _connect(key, trackers).whenComplete(() {
      _connecting.remove(key);
    });
  }

  /// The id torrent [key] was added under, unless it has since been
  /// removed — Settings > Storage and the player's stall recovery remove
  /// torrents straight from the engine.
  int? _liveId(String key) {
    final id = _idsByHash[key];
    if (id == null) return null;
    // One still connecting may not be in engine.torrents yet.
    if (engine.torrents.containsKey(id) || _connecting.containsKey(key)) {
      return id;
    }
    _idsByHash.remove(key);
    _streaming.remove(id);
    return null;
  }

  Future<int> _connect(String key, List<String> trackers) async {
    final stopwatch = Stopwatch()..start();
    var id = _liveId(key);
    final added = id == null;
    if (id == null) {
      // Build magnet with tracker list for instant swarm discovery
      final trackerParams = {...publicTrackers, ...trackers}
          .map((t) => '&tr=${Uri.encodeComponent(t)}')
          .join();
      final magnetUri = 'magnet:?xt=urn:btih:$key$trackerParams';

      // Deterministic, per-content save path (not the shared default) — one
      // directory per infoHash means re-streaming the same content later
      // finds and reuses whatever was already downloaded there (libtorrent
      // hash-checks existing files against the piece list on add), and it
      // also means the Storage screen can list/delete cached downloads one
      // directory at a time without risking touching another torrent's
      // files.
      final savePath = await TorrentPaths.savePathFor(key);
      if (await Directory(savePath).exists()) {
        _hadData.add(key);
      } else {
        _hadData.remove(key);
      }
      id = await engine.addMagnetInBackground(magnetUri, savePath);
      _idsByHash[key] = id;
    }
    // In case `id` refers to a torrent paused earlier (see startStream).
    engine.resumeTorrent(id);

    try {
      await _waitForMetadata(id);
      print('[timing] metadata for $key after '
          '${stopwatch.elapsedMilliseconds} ms${added ? '' : ' (reused)'}');
      return id;
    } catch (e) {
      print('[timing] no metadata for $key after '
          '${stopwatch.elapsedMilliseconds} ms');
      // Don't leave a dead torrent behind — especially important now that
      // resolveWithFallback() tries several candidates at once.
      if (added) cleanup(id);
      rethrow;
    }
  }

  /// Starts streaming torrent [id], already [connect]ed, and returns its
  /// local URL. Pauses every other torrent so this one gets the full
  /// download budget.
  Future<StreamResult> startStream(int id, {int? fileIndex}) async {
    _streaming.add(id);
    // Playing it again: a trim put off when it was last closed no longer
    // applies (a new one is worked out when this player closes).
    final playingKey = _keyOf(id);
    if (playingKey != null) {
      _pendingTrims.remove(playingKey);
      _lookedInside.remove(playingKey);
      _putAwayEarly.remove(playingKey);
    }
    _held.remove(id); // Resumed below.
    _liftCap(); // Playback gets the full speed, whichever head start held it.
    _watchDisk();

    // Torrents stay registered after their player closes (see pause()), so
    // a resumed watch doesn't need to refetch already-cached bytes. Pause
    // everything else so the current stream gets the full session-wide
    // _downloadLimitBytesPerSec budget; their downloaded bytes stay on disk
    // untouched. (Includes copies still racing to connect, which then time
    // out and are removed — see connect.)
    for (final otherId in {...engine.torrents.keys, ..._idsByHash.values}) {
      if (otherId != id) {
        // A paused torrent's stream stays open (the player may go back to
        // it — see resume()), so it still counts as streaming.
        try {
          engine.pauseTorrent(otherId);
        } catch (_) {}
      }
    }
    engine.resumeTorrent(id);

    // Get files list
    final files = engine.getFiles(id);
    if (files.isEmpty) {
      throw Exception('No files found in torrent');
    }

    final videoIdx = fileIndex ?? _findLargestVideoFile(files);
    // Play has taken it over: no head start's to clean up any more.
    final key = _keyOf(id);
    if (key != null) _warmOwners.clear(key);

    // The head start's stream, already downloading the file's start (see
    // warmUp) — when it's for this same file.
    final warm = _warmStreams.remove(id);
    final StreamInfo stream;
    if (warm != null && warm.fileIndex == videoIdx) {
      stream = warm;
      print('[timing] playing from the head start '
          '(${((engine.torrents[id]?.totalDone ?? 0) / (1024 * 1024)).toStringAsFixed(1)} MB in)');
    } else {
      // One stream to a torrent: any other of its streams goes first — a
      // head start for another file, or the file played until now (a
      // season pack's previous episode, the next one being another file
      // of the same torrent). The engine tells only the first stream of a
      // torrent its pieces have arrived, so a second one waited forever
      // for pieces already downloaded: the next episode never started.
      try {
        // Waits for the native stop (which runs off the UI thread): the
        // new stream must not open while the old one is still closing.
        await engine.stopAllStreamsForTorrent(id);
      } catch (e) {
        print('Error stopping streams of torrent $id: $e');
      }
      if (!_streaming.contains(id)) {
        // The player closed (pause) while the old stream was closing.
        throw StateError('Stopped while the previous stream was closing');
      }
      stream = _openStream(id, videoIdx);
    }
    _logOpening(id);

    return StreamResult(
      torrentId: id,
      streamId: stream.id,
      streamUrl: stream.url,
      fileName: files
          .firstWhere((f) => f.index == videoIdx, orElse: () => files.first)
          .name,
      fileSize: files
          .firstWhere((f) => f.index == videoIdx, orElse: () => files.first)
          .size,
    );
  }

  /// Starts streaming file [fileIndex] of torrent [id].
  StreamInfo _openStream(int id, int fileIndex) {
    // Start stream with a sliding-window piece cache
    final stream = engine.startStream(
      id,
      fileIndex: fileIndex,
      maxCacheBytes: startupStreamCacheBytes,
    );

    // Preload head + tail of the file (TorrServer-style) so the player's
    // initial probe doesn't stall waiting for container index data —
    // often located at the file's end for MP4 — that hasn't been
    // prioritized yet. This is a likely cause of "has seeds but still
    // fails to start" for certain containers/encodes.
    engine.preloadStream(stream.id);
    return stream;
  }

  void _stopStream(int streamId) {
    try {
      unawaited(engine.stopStream(streamId));
    } catch (e) {
      print('Error stopping stream $streamId: $e');
    }
  }

  /// Logs torrent [id]'s connections and speed each second for its first
  /// 30s of streaming ("[timing] +3s: …"), to show where a slow start's
  /// time goes: finding people to download from, or downloading from them.
  void _logOpening(int id) {
    var second = 0;
    Timer.periodic(const Duration(seconds: 1), (timer) {
      second++;
      final t = engine.torrents[id];
      if (second > 30 || t == null || !_streaming.contains(id)) {
        timer.cancel();
        return;
      }
      print('[timing] +${second}s: ${t.numPeers} connected '
          '(${t.numSeeds} with the whole file), '
          '${t.downloadRate ~/ 1024} KB/s, '
          '${(t.totalDone / (1024 * 1024)).toStringAsFixed(1)} MB in');
    });
  }

  /// Whether torrent [id] has a stream running.
  bool isStreaming(int id) => _streaming.contains(id);

  /// Whether torrent [infoHash] is in use right now: playing, or getting a
  /// head start (see warmUp). TorrentStorageService's size limit leaves
  /// those alone.
  bool isInUse(String infoHash) {
    final key = infoHash.toLowerCase();
    if (_warming.contains(key)) return true;
    final id = _liveId(key);
    return id != null &&
        (_streaming.contains(id) || _warmStreams.containsKey(id));
  }

  // Streams a head start opened ahead of Play (see warmUp), by torrent id:
  // startStream takes one over instead of opening its own.
  final Map<int, StreamInfo> _warmStreams = {};

  /// How much a head start downloads on mobile data (always, since the
  /// owner's 2 Dec 2026 call; it used to be a switch in Settings): enough to
  /// cut most of the wait, little enough not to matter.
  static const int _mobileHeadStartBytes = 6 * 1024 * 1024;

  /// How much a head start reads at the resume position: the player starts
  /// there, so the start of the file is no use to it.
  static const int _resumeReadBytes = 16 * 1024 * 1024;

  /// Whether torrent [infoHash] could start at once: added this session
  /// and its metadata in. StreamResolver.resolveWithFallback tries such
  /// copies first.
  bool isReady(String infoHash) {
    final id = _liveId(infoHash.toLowerCase());
    return id != null && (engine.torrents[id]?.hasMetadata ?? false);
  }

  /// Whether torrent [infoHash] got a head start's download going (see
  /// warmUp): of the copies it raced, the one that connected — and has
  /// some of the file already. StreamResolver.resolveWithFallback tries it
  /// before any other.
  bool hasHeadStart(String infoHash) {
    final id = _liveId(infoHash.toLowerCase());
    return id != null && _warmStreams.containsKey(id);
  }

  /// A head start for what the user is likely to play next — the movie
  /// page's top pick, an episode's, the next episode near the end of one:
  /// the [targets] are that pick and a couple of others of its quality, as
  /// the pick may turn out to have no one sharing it. They connect at once
  /// and the first to get its metadata is kept, so Play needn't wait for
  /// that. Then, on Wi-Fi, it goes on to download the start of the file
  /// (and its end, which some formats need first) — or, with [resumeAt]
  /// (how far in it was left, 0–1), from there — so Play starts at once,
  /// rather than after the 10–20s it takes the people sharing it to let a
  /// newcomer download at speed. That's some 20–30 MB; on mobile data it's
  /// ~6 MB; on a connection it
  /// can't tell, it stops at the metadata (a few KB). Does nothing if a target is already
  /// added (resuming from this session's download, or already warm).
  Future<void> warmUp(List<WarmTarget> targets, {double? resumeAt}) async {
    if (targets.isEmpty) return;
    final keys = [for (final t in targets) t.infoHash.toLowerCase()];
    // One only looked inside (see lookInside) is no one's yet: the head
    // start takes it over, its metadata already in.
    if (keys.any((k) => _liveId(k) != null && !_lookedInside.contains(k))) {
      // Already added. Those a head start holds are shared with this page
      // (so its coolDown doesn't end it for the other); the rest —
      // playing, or downloaded earlier — are never this page's to clean up.
      _warmOwners.share(keys);
      return;
    }
    _warmOwners.acquire(keys);
    _lookedInside.removeAll(keys);
    _putAwayEarly.removeAll(keys);
    _warming.addAll(keys);
    try {
      final winner = Completer<(WarmTarget, int)?>();
      var failed = 0;
      for (final target in targets) {
        final key = target.infoHash.toLowerCase();
        connect(key, trackers: target.trackers).then((id) {
          if (!winner.isCompleted) {
            winner.complete((target, id));
          } else if (!_streaming.contains(id)) {
            // Lost the race: paused, and removed with the rest when the
            // page is left (see coolDown). Not removed now — Play may be
            // starting it this very moment.
            engine.pauseTorrent(id);
          }
        }, onError: (Object _) {
          if (++failed == targets.length && !winner.isCompleted) {
            winner.complete(null);
          }
        });
      }
      final won = await winner.future;
      if (won == null) return;
      final (target, id) = won;
      final key = target.infoHash.toLowerCase();
      // Play got here first, or the page was left meanwhile.
      if (_streaming.contains(id) || !_warming.contains(key)) return;
      final network = await _network();
      if (_streaming.contains(id) || !_warming.contains(key)) return;
      if (network == _Network.unmetered || network == _Network.mobile) {
        _prebuffer(id, target.fileIndex,
            resumeAt: resumeAt, small: network == _Network.mobile);
      } else {
        engine.pauseTorrent(id);
      }
    } catch (_) {
      // Only a head start: Play tries again (and other copies) anyway.
    } finally {
      _warming.removeAll(keys);
    }
  }

  Future<_Network> _network() async {
    try {
      final links = await Connectivity().checkConnectivity();
      if (links.contains(ConnectivityResult.wifi) ||
          links.contains(ConnectivityResult.ethernet)) {
        return _Network.unmetered;
      }
      if (links.contains(ConnectivityResult.mobile)) return _Network.mobile;
    } catch (_) {}
    return _Network.none;
  }

  void _prebuffer(
    int id,
    int? fileIndex, {
    double? resumeAt,
    required bool small,
  }) {
    // One head start downloads at a time: one from a page further back
    // waits, paused (startStream resumes it if it's played after all).
    for (final other in _warmStreams.keys) {
      if (other != id) {
        try {
          engine.pauseTorrent(other);
        } catch (_) {}
      }
    }
    try {
      final files = engine.getFiles(id);
      if (files.isEmpty) return;
      final index = fileIndex ?? _findLargestVideoFile(files);
      final file =
          files.firstWhere((f) => f.index == index, orElse: () => files.first);
      // Barely started (under 2%): the start of the file covers it, and
      // gets the full preload.
      final resuming = resumeAt != null && resumeAt > 0.02 && resumeAt < 0.95;
      // Opening the stream already has the engine fetch the file's first
      // and last pieces; preloading adds 16 MB of the start — no use when
      // resuming, or on mobile data.
      final stream = engine.startStream(
        id,
        fileIndex: index,
        maxCacheBytes: startupStreamCacheBytes,
      );
      if (!resuming && !small) engine.preloadStream(stream.id);
      _warmStreams[id] = stream;
      if (resuming) {
        // A little before the spot, as the player lands on the keyframe
        // before it; the byte offset is a rough guess from the time.
        final offset = (file.size * resumeAt - 2 * 1024 * 1024)
            .clamp(0, file.size)
            .toInt();
        // Playback starts there: that part's fetched first, and the
        // player's reading of the file's headers isn't taken for playing
        // from the start (see resumeStreamAt).
        engine.setStreamStart(stream.id, offset);
        engine.prefetchRange(stream.id, offset,
            small ? _mobileHeadStartBytes : _resumeReadBytes);
      }
      if (small) _capDownload(id, _mobileHeadStartBytes);
      print('[timing] head start downloading ahead (torrent $id'
          '${resuming ? ', from ${(resumeAt * 100).round()}%' : ''}'
          '${small ? ', mobile data' : ''})');
    } catch (e) {
      print('Error starting head start for torrent $id: $e');
      engine.pauseTorrent(id);
    }
  }

  /// The player will start stream [streamId] [share] (0–1) of the way into
  /// its file — a resume — or from the start (null). Resuming, the engine
  /// fetches that part first, and takes the player's reads of the file's
  /// start for what they are: its headers (what the video is, its tracks,
  /// its fonts), not playback from the start. It used to fetch some 40 MB
  /// from the start before the spot, on a copy shared by one person a
  /// minute's wait. Once the video's playing, [streamStarted].
  void resumeStreamAt(int streamId, double? share) {
    try {
      final size = engine.getStreamInfo(streamId)?.fileSize ?? 0;
      if (share == null || share <= 0.02 || share >= 0.98 || size <= 0) {
        engine.setStreamStart(streamId, null);
        return;
      }
      // A little before the spot, as the player lands on the keyframe
      // before it; the byte offset is a rough guess from the time.
      final offset =
          (size * share - 2 * 1024 * 1024).clamp(0, size - 1).toInt();
      engine.setStreamStart(streamId, offset);
      engine.prefetchRange(streamId, offset, _resumeReadBytes);
    } catch (e) {
      print('Error marking where stream $streamId starts: $e');
    }
  }

  /// Stream [streamId]'s video is playing: see [resumeStreamAt].
  void streamStarted(int streamId) {
    try {
      engine.setStreamStart(streamId, null);
    } catch (_) {}
  }

  /// Has stream [streamId] fetch [length] bytes from [offset] of its file
  /// soon — a spot playback's about to jump to — after the pieces playback
  /// is waiting on (see LibtorrentFlutter.prefetchRange).
  void prefetch(int streamId, int offset, int length) {
    try {
      engine.prefetchRange(streamId, offset, length, deadlineMs: 3000);
    } catch (e) {
      print('Error prefetching for stream $streamId: $e');
    }
  }

  /// Pauses torrent [id] once it has downloaded [bytes] more — a head start
  /// on mobile data — unless Play has taken it over by then.
  ///
  /// The session is held to [_mobileHeadStartRate] meanwhile, so the check
  /// (every 500 ms) can't be overshot by much at the full speed limit; the
  /// network is looked at again on each tick, and the limit comes off if
  /// it's no longer mobile data.
  void _capDownload(int id, int bytes) {
    final from = engine.torrents[id]?.totalDone ?? 0;
    _cappedId = id;
    try {
      engine.setDownloadLimit(_mobileHeadStartRate);
    } catch (e) {
      print('Error limiting the head start: $e');
    }
    var checkingNetwork = false;
    Timer.periodic(const Duration(milliseconds: 500), (timer) async {
      final t = engine.torrents[id];
      if (t == null ||
          _streaming.contains(id) ||
          !_warmStreams.containsKey(id)) {
        timer.cancel();
        _liftCap(id);
      } else if (t.totalDone - from >= bytes) {
        timer.cancel();
        _liftCap(id);
        engine.pauseTorrent(id);
      } else if (!checkingNetwork) {
        checkingNetwork = true;
        final network = await _network();
        checkingNetwork = false;
        // On Wi-Fi now: not mobile data's allowance any more.
        if (network == _Network.unmetered && timer.isActive) {
          timer.cancel();
          _liftCap(id);
        }
      }
    });
  }

  /// Download speed for a head start on mobile data: with the check above
  /// every 500 ms, at most about half a megabyte past the cap.
  static const int _mobileHeadStartRate = 1 * 1024 * 1024; // 1 MB/s
  // The torrent whose head start holds the speed limit down, if any.
  int? _cappedId;

  /// Takes the head start speed limit off — when it's [id]'s (null: whoever's).
  void _liftCap([int? id]) {
    if (_cappedId == null || (id != null && _cappedId != id)) return;
    _cappedId = null;
    try {
      engine.setDownloadLimit(_downloadLimitBytesPerSec);
    } catch (e) {
      print('Error lifting the head start limit: $e');
    }
  }

  /// Ends a [warmUp] that Play didn't take — the user left the page, or the
  /// player. [infoHashes] are its targets. Their downloads stop; what they
  /// got ahead is deleted, being only a few MB of something not watched,
  /// unless it's a download the user already had (Settings > Storage).
  Future<void> coolDown(List<String> infoHashes) async {
    final known = await TorrentDownloadRegistry.loadAll();
    for (final infoHash in infoHashes) {
      final key = infoHash.toLowerCase();
      // Not one a head start holds, or another page still wants it.
      if (!_warmOwners.release(key)) continue;
      final stillConnecting = _warming.remove(key);
      final id = _idsByHash[key];
      if (id == null || _streaming.contains(id)) continue;
      final warm = _warmStreams.remove(id);
      if (warm != null) _stopStream(warm.id);
      if (stillConnecting) {
        // Its connection times out and is removed (see connect), unless
        // Play picks it up again first.
        try {
          engine.pauseTorrent(id);
        } catch (_) {}
      } else if (known.containsKey(key)) {
        final trim = _pendingTrims.remove(key);
        if (trim != null) {
          // The trim its player's close had to put off (see releaseAndTrim),
          // then the downloads limit.
          unawaited(releaseAndTrim(id,
                  fileIndex: trim.fileIndex, keepFrom: trim.keepFrom)
              .then((_) => TorrentStorageService.enforceLimit()));
        } else {
          engine.pauseTorrent(id);
        }
      } else {
        cleanup(id);
      }
    }
  }

  Future<void> _waitForMetadata(int id) async {
    final torrent = engine.torrents[id];
    if (torrent != null && torrent.hasMetadata) {
      return;
    }

    final completer = Completer<void>();
    StreamSubscription? subscription;
    subscription = engine.torrentUpdates.listen((torrents) {
      final t = torrents[id];
      if (t != null && t.hasMetadata) {
        subscription?.cancel();
        if (!completer.isCompleted) completer.complete();
      }
    });

    // Give up after 20 seconds: a well-shared torrent's metadata arrives in
    // a few, and the caller usually has other copies to try next (see
    // StreamResolver.resolveWithFallback), so waiting longer mostly just
    // keeps the user staring at "Starting…".
    await completer.future.timeout(
      const Duration(seconds: 20),
      onTimeout: () {
        subscription?.cancel();
        throw TimeoutException(
            'Timed out waiting for torrent metadata. Please check your internet connection or peer availability.');
      },
    );
  }

  int _findLargestVideoFile(List<FileInfo> files) => chooseVideoFile(files);

  /// The files of the connected torrent [id] (empty until its metadata is
  /// in).
  List<FileInfo> filesOf(int id) {
    try {
      return engine.getFiles(id);
    } catch (_) {
      return const [];
    }
  }

  /// Has the small files [fileIndexes] of torrent [id] (subtitles beside
  /// the video) downloaded, behind what's playing; asked again until each is
  /// true: all on disk. Null for one that can't be had.
  Future<List<bool?>> fetchFiles(int id, List<int> fileIndexes) async {
    try {
      return await engine.fetchFiles(id, fileIndexes);
    } catch (_) {
      return List.filled(fileIndexes.length, null);
    }
  }

  // Bonus clips in a release, not the feature.
  static final _bonusPattern = RegExp(
      r'(?<![A-Za-z])(samples?|trailers?|extras|featurettes?|'
      r'behind[ ._-]the[ ._-]scenes|making[ ._-]of|deleted[ ._-]scenes)(?![A-Za-z])',
      caseSensitive: false);

  /// The file to play when the finder didn't say which: the largest video
  /// (by the engine's own list of playable types), leaving out samples,
  /// trailers and extras — the largest file of any kind could be a disc
  /// image or an archive. Throws when there's none, so the next copy is
  /// tried instead (see StreamResolver.resolveWithFallback).
  static int chooseVideoFile(List<FileInfo> files) {
    FileInfo? best;
    for (final file in files) {
      if (!file.isStreamable) continue;
      if (_bonusPattern.hasMatch(file.path) ||
          _bonusPattern.hasMatch(file.name)) {
        continue;
      }
      if (best == null || file.size > best.size) best = file;
    }
    if (best == null) throw Exception('No video file found in torrent');
    return best.index;
  }

  /// Clean up after playback — deletes the downloaded data. Only appropriate
  /// when the content is genuinely being abandoned (e.g. switching quality or
  /// episode mid-session discards the old stream on purpose), not for a
  /// normal player close.
  void cleanup(int torrentId) {
    final key = _keyOf(torrentId);
    if (key != null) {
      _hadData.remove(key);
      _warmOwners.clear(key);
      _lookedInside.remove(key);
      _putAwayEarly.remove(key);
    }
    _idsByHash.removeWhere((_, id) => id == torrentId);
    _streaming.remove(torrentId);
    if (_streaming.isEmpty) _stopWatchingDisk();
    _held.remove(torrentId);
    _warmStreams.remove(torrentId); // Its streams go with it.
    try {
      // disposeTorrent() skips a torrent the engine hasn't reported on yet
      // (just added) — remove that one directly.
      if (!engine.disposeTorrent(torrentId)) {
        engine.removeTorrent(torrentId, deleteFiles: true);
      }
    } catch (e) {
      print('Error cleaning up torrent $torrentId: $e');
    }
  }

  /// For a copy that connected but lost the race to start (see
  /// StreamResolver.resolveWithFallback): pauses it and, unless a head
  /// start holds it or it's a saved download, takes it out of the session
  /// — keeping its files — so it doesn't sit there for the whole run.
  Future<void> dropLoser(int id) async {
    if (_streaming.contains(id)) return;
    pause(id);
    final key = _keyOf(id);
    if (key == null || _warmOwners.owns(key)) return;
    final known = await TorrentDownloadRegistry.loadAll();
    // Things may have changed while the registry was read.
    if (known.containsKey(key) ||
        _streaming.contains(id) ||
        _warmOwners.owns(key) ||
        _keyOf(id) != key) {
      return;
    }
    _idsByHash.remove(key);
    _lookedInside.remove(key);
    _warmStreams.remove(id);
    try {
      engine.removeTorrent(id, deleteFiles: false);
    } catch (e) {
      print('Error removing torrent $id: $e');
    }
  }

  /// Removes torrent [infoHash], with its files, if it was added this
  /// session — for deleting a cached download (Settings > Storage, a wipe
  /// after a stall). Returns whether it was there; does nothing otherwise.
  Future<bool> forget(String infoHash) async {
    final key = infoHash.toLowerCase();
    _warming.remove(key);
    final id = _idsByHash[key];
    if (id == null) return false;
    cleanup(id);
    return true;
  }

  /// Stop a torrent entirely — its stream and its downloading — but keep
  /// what it downloaded on disk, so resuming later only fetches the rest.
  /// For a normal player close, and a start the user abandoned (closed the
  /// popup mid-way). Starting the same content again resumes it (see
  /// [streamMagnet]).
  void pause(int torrentId) {
    _streaming.remove(torrentId);
    if (_streaming.isEmpty) _stopWatchingDisk();
    _held.remove(torrentId);
    _warmStreams.remove(torrentId); // Stopped below.
    try {
      unawaited(engine.stopAllStreamsForTorrent(torrentId));
      engine.pauseTorrent(torrentId);
    } catch (e) {
      print('Error pausing torrent $torrentId: $e');
    }
  }

  // Trims in flight, by lowercase info hash: anything adding or resuming the
  // same torrent waits for it first (see connect).
  final Map<String, Future<void>> _trimming = {};

  // Trims put off at a player's close because a head start still held the
  // torrent, by lowercase info hash: done when the last one lets go (see
  // coolDown), dropped if it's played again (see startStream).
  final Map<String, ({int fileIndex, int keepFrom})> _pendingTrims = {};

  /// Like [pause] for a normal player close, but also takes the torrent out
  /// of the session and shrinks what it keeps on disk: from [keepFrom]
  /// (a byte offset in file [fileIndex]; negative: no trimming, just
  /// release) to the end of that file, plus every file's head and tail —
  /// so a download holds the last stretch watched and what was fetched
  /// ahead, not a whole movie. The kept size becomes the download's
  /// recorded size.
  ///
  /// Only pauses, as before, when that isn't possible or wanted: an engine
  /// build without the call, or a torrent a head start or a connection in
  /// progress still wants. Playing the same content again straight away is
  /// safe: [connect] waits for the trim to finish.
  Future<void> releaseAndTrim(
    int torrentId, {
    required int fileIndex,
    required int keepFrom,
  }) async {
    final key = _keyOf(torrentId);
    final stillWanted = key == null ||
        _warmOwners.owns(key) ||
        _warmStreams.containsKey(torrentId) ||
        _connecting.containsKey(key) ||
        _trimming.containsKey(key);
    if (stillWanted || !_initialized || !engine.canReleaseAndTrim) {
      // Wanted by a head start — the details page still open under the
      // player, or the next episode of the same season pack: trimmed when
      // that ends instead (see coolDown), or a pack's other episodes would
      // stay whole on disk.
      if (key != null &&
          keepFrom >= 0 &&
          _initialized &&
          engine.canReleaseAndTrim &&
          (_warmOwners.owns(key) || _warmStreams.containsKey(torrentId))) {
        _pendingTrims[key] = (fileIndex: fileIndex, keepFrom: keepFrom);
        print('[trim] $key: put off while a head start holds it');
      }
      pause(torrentId);
      return;
    }
    // What pause() does for the player's own torrent, and what dropLoser
    // does to take it out of the session.
    _streaming.remove(torrentId);
    if (_streaming.isEmpty) _stopWatchingDisk();
    _held.remove(torrentId);
    _idsByHash.remove(key);

    Future<void> run() async {
      int? kept;
      try {
        kept = await engine.releaseAndTrim(torrentId,
            fileIndex: fileIndex, keepFrom: keepFrom);
      } catch (e) {
        print('Error trimming torrent $torrentId: $e');
      }
      if (kept == null) {
        // Still in the session: keep it known and just pause it, as before.
        _idsByHash.putIfAbsent(key, () => torrentId);
        try {
          engine.pauseTorrent(torrentId);
        } catch (_) {}
        return;
      }
      print(
          '[trim] $key: ${kept < 0 ? 'released, not trimmed' : '${kept ~/ (1 << 20)} MB kept'}');
      // Out of the session but not trimmed (-1): its files and resume data
      // are as a pause leaves them; playing it again adds it afresh.
      if (kept < 0) return;
      if (keepFrom >= 0) {
        // The size on disk can't always be measured (and after hole
        // punching a file's apparent size stays the full one), so record
        // what's kept for the storage limit's estimate.
        try {
          await TorrentDownloadRegistry.updateProgress(key,
              downloadedBytes: kept, force: true);
        } catch (e) {
          print('Error recording the trimmed size: $e');
        }
      }
    }

    final done = run();
    _trimming[key] = done;
    try {
      await done;
    } finally {
      if (identical(_trimming[key], done)) _trimming.remove(key);
    }
  }

  /// Undo the pause [streamMagnet] puts every other torrent in — for going
  /// back to what was playing when starting something else failed. Its
  /// stream was never stopped, so the player can just carry on.
  ///
  /// Does nothing once the torrent is no longer streaming: [pause] (the
  /// player closing) takes it off, and a late resume from a switch that
  /// finished after the player closed mustn't restart its download.
  void resume(int torrentId) {
    if (!_streaming.contains(torrentId)) return;
    try {
      engine.resumeTorrent(torrentId);
    } catch (e) {
      print('Error resuming torrent $torrentId: $e');
    }
  }

  // Streaming torrents whose download is on hold, and why (see _hold). Only
  // these are let go again, so one paused for another reason — the old
  // copy during a switch — isn't restarted along with them.
  final Map<int, Set<_Hold>> _held = {};

  /// Pauses the download of every streaming torrent, leaving its stream
  /// open, until [_release] with the same [why].
  void _hold(_Hold why) {
    if (!_initialized) return;
    for (final id in _streaming) {
      final reasons = _held[id];
      if (reasons != null) {
        reasons.add(why);
        continue;
      }
      // Already paused by something else: left to whoever did that.
      if (engine.torrents[id]?.isPaused ?? true) continue;
      _held[id] = {why};
      try {
        engine.pauseTorrent(id);
      } catch (e) {
        print('Error pausing torrent $id: $e');
      }
    }
  }

  void _release(_Hold why) {
    for (final id in [..._held.keys]) {
      final reasons = _held[id]!..remove(why);
      if (reasons.isNotEmpty) continue;
      _held.remove(id);
      resume(id); // Nothing, if it has stopped streaming meanwhile.
    }
  }

  /// Stops what's streaming from downloading while the app has been in the
  /// background too long (see BackgroundDownloadService), keeping its
  /// stream open; [resumeFromBackground] lets it carry on.
  void pauseForBackground() => _hold(_Hold.background);

  void resumeFromBackground() => _release(_Hold.background);

  /// True while the device is nearly out of space (under
  /// [FreeSpace.reserveBytes]) during playback: what's streaming has been
  /// paused, its stream left open, until space is freed. Checked every
  /// [_diskCheckEvery] while something streams.
  final ValueNotifier<bool> lowDiskSpace = ValueNotifier(false);
  static const _diskCheckEvery = Duration(seconds: 30);
  Timer? _diskTimer;

  void _watchDisk() {
    if (_diskTimer != null) return;
    _diskTimer = Timer.periodic(_diskCheckEvery, (_) => _checkDisk());
    _checkDisk();
  }

  void _stopWatchingDisk() {
    _diskTimer?.cancel();
    _diskTimer = null;
    lowDiskSpace.value = false;
  }

  Future<void> _checkDisk() async {
    if (_streaming.isEmpty) {
      _stopWatchingDisk();
      return;
    }
    final free = await FreeSpace.bytes();
    if (free == null || _streaming.isEmpty) return;
    final low = FreeSpace.isLow(free, wasLow: lowDiskSpace.value);
    // Also holds a stream started while it was already low.
    if (low) _hold(_Hold.lowDisk);
    if (low == lowDiskSpace.value) return;
    lowDiskSpace.value = low;
    if (low) {
      print('Low disk space (${free ~/ (1024 * 1024)} MB free): paused');
    } else {
      _release(_Hold.lowDisk);
    }
  }

  /// Shrinks or restores how far ahead of the current read position a live
  /// stream is allowed to buffer, without stopping/restarting it. Used to
  /// stop eagerly pre-fetching the rest of the file while the app is
  /// backgrounded and playback isn't advancing — see PlayerScreen's
  /// app-lifecycle handling.
  void setStreamCacheCapacity(int streamId, int capacityBytes) {
    try {
      engine.setCacheSettings(streamId, capacity: capacityBytes);
    } catch (e) {
      print('Error adjusting stream cache: $e');
    }
  }

  /// Full shutdown on app exit
  Future<void> dispose() async {
    _stateSaveTimer?.cancel();
    _lifecycle?.dispose();
    _meteredWatch?.cancel();
    _meteredWatch = null;
    _stopWatchingDisk();
    try {
      engine.saveSessionState();
    } catch (_) {}
    try {
      // Keeps what was downloaded: closing the app mustn't wipe the
      // cached downloads Settings > Storage lists and resuming reuses.
      await engine.dispose(deleteFiles: false);
    } catch (e) {
      print('Error disposing Torrent Engine: $e');
    }
    // Nothing of this session survives: a later init() starts afresh.
    _initialized = false;
    _uploadEased = false;
    _idsByHash.clear();
    _streaming.clear();
    _warmStreams.clear();
    _connecting.clear();
    _warming.clear();
    _held.clear();
    _hadData.clear();
    _warmOwners.clearAll();
    _cappedId = null;
  }
}

/// A torrent for TorrentEngineService.warmUp: its info hash, the finder's
/// trackers for it, and the file Play would stream (null: the largest).
typedef WarmTarget = ({
  String infoHash,
  List<String> trackers,
  int? fileIndex,
});

/// What a head start may spend: Wi-Fi or a cable, metered mobile data, or
/// neither (offline, or unknown).
enum _Network { unmetered, mobile, none }

/// Why a streaming torrent's download is on hold: the app has been in the
/// background too long, or the disk is nearly full.
enum _Hold { background, lowDisk }

class StreamResult {
  final int torrentId;
  final int streamId;
  final String streamUrl; // http://127.0.0.1:PORT/stream/...
  final String fileName;
  final int fileSize;

  StreamResult({
    required this.torrentId,
    required this.streamId,
    required this.streamUrl,
    required this.fileName,
    required this.fileSize,
  });
}
