// FFI bindings mirroring torrent_bridge.h — cross-platform library loader.

import 'dart:ffi';
import 'dart:convert';
import 'dart:io';
import 'package:ffi/ffi.dart';

// ─── Opaque native types ──────────────────────────────────────────────────────
final class LtSessionOpaque extends Opaque {}

// ─── lt_torrent_status ────────────────────────────────────────────────────────
final class LtTorrentStatus extends Struct {
  @Int64()   external int id;
  @Array(512)  external Array<Char> name;
  @Array(1024) external Array<Char> savePath;
  @Array(256)  external Array<Char> errorMsg;
  @Int32()   external int state;
  @Float()   external double progress;
  @Int32()   external int downloadRate;
  @Int32()   external int uploadRate;
  @Int64()   external int totalDone;
  @Int64()   external int totalWanted;
  @Int64()   external int totalUploaded;
  @Int32()   external int numPeers;
  @Int32()   external int numSeeds;
  @Int32()   external int numPieces;
  @Int32()   external int piecesDone;
  @Int32()   external int isPaused;
  @Int32()   external int isFinished;
  @Int32()   external int hasMetadata;
  @Int32()   external int queuePosition;
}

// ─── lt_file_info ─────────────────────────────────────────────────────────────
final class LtFileInfo extends Struct {
  @Int32()     external int index;
  @Array(512)  external Array<Char> name;
  @Array(1024) external Array<Char> path;
  @Int64()     external int size;
  @Int32()     external int isStreamable;
}

// ─── lt_stream_status ─────────────────────────────────────────────────────────
final class LtStreamStatus extends Struct {
  @Int64()    external int id;
  @Int64()    external int torrentId;
  @Int32()    external int fileIndex;
  @Array(256) external Array<Char> url;
  @Int64()    external int fileSize;
  @Int64()    external int readHead;
  @Int32()    external int streamState;
  @Float()    external double bufferSeconds;
  @Int32()    external int bufferPieces;
  @Int32()    external int readaheadWindow;
  @Int32()    external int activePeers;
  @Int32()    external int downloadRate;
}

// ─── Alert callback ───────────────────────────────────────────────────────────
typedef LtAlertCallbackNative = Void Function(
    Int32 alertType, Int64 id, Pointer<Utf8> message, Pointer<Void> userData);
typedef LtAlertCallbackDart = void Function(
    int alertType, int id, Pointer<Utf8> message, Pointer<Void> userData);

// ─── Session ──────────────────────────────────────────────────────────────────
typedef _CreateSessionN = Pointer<LtSessionOpaque> Function(
    Pointer<Utf8>, Int32, Int32);
typedef LtCreateSession = Pointer<LtSessionOpaque> Function(
    Pointer<Utf8>, int, int);

typedef _DestroySessionN = Void Function(Pointer<LtSessionOpaque>);
typedef LtDestroySession = void Function(Pointer<LtSessionOpaque>);

typedef _PollAlertsN = Void Function(
    Pointer<LtSessionOpaque>,
    Pointer<NativeFunction<LtAlertCallbackNative>>,
    Pointer<Void>);
typedef LtPollAlerts = void Function(
    Pointer<LtSessionOpaque>,
    Pointer<NativeFunction<LtAlertCallbackNative>>,
    Pointer<Void>);

typedef _SetAlertCallbackN = Void Function(
    Pointer<LtSessionOpaque>,
    Pointer<NativeFunction<LtAlertCallbackNative>>,
    Pointer<Void>);
typedef LtSetAlertCallback = void Function(
    Pointer<LtSessionOpaque>,
    Pointer<NativeFunction<LtAlertCallbackNative>>,
    Pointer<Void>);

// ─── Torrent management ──────────────────────────────────────────────────────
typedef _AddMagnetN = Int64 Function(
    Pointer<LtSessionOpaque>, Pointer<Utf8>, Pointer<Utf8>, Int32);
typedef LtAddMagnet = int Function(
    Pointer<LtSessionOpaque>, Pointer<Utf8>, Pointer<Utf8>, int);

typedef _AddTorrentFileN = Int64 Function(
    Pointer<LtSessionOpaque>, Pointer<Utf8>, Pointer<Utf8>, Int32);
typedef LtAddTorrentFile = int Function(
    Pointer<LtSessionOpaque>, Pointer<Utf8>, Pointer<Utf8>, int);

typedef _RemoveTorrentN = Void Function(
    Pointer<LtSessionOpaque>, Int64, Int32);
typedef LtRemoveTorrent = void Function(
    Pointer<LtSessionOpaque>, int, int);

typedef _PauseTorrentN = Void Function(Pointer<LtSessionOpaque>, Int64);
typedef LtPauseTorrent = void Function(Pointer<LtSessionOpaque>, int);

typedef _ResumeTorrentN = Void Function(Pointer<LtSessionOpaque>, Int64);
typedef LtResumeTorrent = void Function(Pointer<LtSessionOpaque>, int);

typedef _RecheckTorrentN = Void Function(Pointer<LtSessionOpaque>, Int64);
typedef LtRecheckTorrent = void Function(Pointer<LtSessionOpaque>, int);

// ─── Status ──────────────────────────────────────────────────────────────────
typedef _GetTorrentCountN = Int32 Function(Pointer<LtSessionOpaque>);
typedef LtGetTorrentCount = int Function(Pointer<LtSessionOpaque>);

typedef _GetAllStatusesN = Int32 Function(
    Pointer<LtSessionOpaque>, Pointer<LtTorrentStatus>, Int32);
typedef LtGetAllStatuses = int Function(
    Pointer<LtSessionOpaque>, Pointer<LtTorrentStatus>, int);

typedef _GetStatusN = Int32 Function(
    Pointer<LtSessionOpaque>, Int64, Pointer<LtTorrentStatus>);
typedef LtGetStatus = int Function(
    Pointer<LtSessionOpaque>, int, Pointer<LtTorrentStatus>);

// ─── File enumeration ────────────────────────────────────────────────────────
typedef _GetFileCountN = Int32 Function(Pointer<LtSessionOpaque>, Int64);
typedef LtGetFileCount = int Function(Pointer<LtSessionOpaque>, int);

typedef _GetFilesN = Int32 Function(
    Pointer<LtSessionOpaque>, Int64, Pointer<LtFileInfo>, Int32);
typedef LtGetFiles = int Function(
    Pointer<LtSessionOpaque>, int, Pointer<LtFileInfo>, int);

typedef _SetFilePrioritiesN = Void Function(
    Pointer<LtSessionOpaque>, Int64, Pointer<Int32>, Int32);
typedef LtSetFilePriorities = void Function(
    Pointer<LtSessionOpaque>, int, Pointer<Int32>, int);

// ─── Stream management ──────────────────────────────────────────────────────
typedef _StartStreamN = Int64 Function(
    Pointer<LtSessionOpaque>, Int64, Int32, Int64);
typedef LtStartStream = int Function(
    Pointer<LtSessionOpaque>, int, int, int);

typedef _StopStreamN = Void Function(Pointer<LtSessionOpaque>, Int64);
typedef LtStopStream = void Function(Pointer<LtSessionOpaque>, int);

typedef _GetStreamStatusN = Int32 Function(
    Pointer<LtSessionOpaque>, Int64, Pointer<LtStreamStatus>);
typedef LtGetStreamStatus = int Function(
    Pointer<LtSessionOpaque>, int, Pointer<LtStreamStatus>);

typedef _GetAllStreamStatusesN = Int32 Function(
    Pointer<LtSessionOpaque>, Pointer<LtStreamStatus>, Int32);
typedef LtGetAllStreamStatuses = int Function(
    Pointer<LtSessionOpaque>, Pointer<LtStreamStatus>, int);

// ─── Preload — port of torr/preload.go ────────────────────────────────────────
typedef _PreloadStreamN = Int32 Function(
    Pointer<LtSessionOpaque>, Int64, Int64);
typedef LtPreloadStream = int Function(
    Pointer<LtSessionOpaque>, int, int);

// ─── Prefetch / start hint ───────────────────────────────────────────────────
typedef _PrefetchRangeN = Void Function(
    Pointer<LtSessionOpaque>, Int64, Int64, Int64, Int32);
typedef LtPrefetchRange = void Function(
    Pointer<LtSessionOpaque>, int, int, int, int);
typedef _SetStreamStartN = Void Function(
    Pointer<LtSessionOpaque>, Int64, Int64);
typedef LtSetStreamStart = void Function(
    Pointer<LtSessionOpaque>, int, int);

// ─── Cache settings — port of settings/btsets.go ─────────────────────────────
typedef _SetCacheSettingsN = Void Function(
    Pointer<LtSessionOpaque>, Int64, Int64, Int32, Int32);
typedef LtSetCacheSettings = void Function(
    Pointer<LtSessionOpaque>, int, int, int, int);

// ─── lt_bt_config — port of settings/btsets.go BTSets ────────────────────────
final class LtBtConfig extends Struct {
  @Int64()  external int cacheSize;
  @Int32()  external int readerReadAhead;
  @Int32()  external int preloadCache;
  @Int32()  external int connectionsLimit;
  @Int32()  external int torrentDisconnectTimeout;
  @Int32()  external int forceEncrypt;
  @Int32()  external int disableTcp;
  @Int32()  external int disableUtp;
  @Int32()  external int disableUpload;
  @Int32()  external int disableDht;
  @Int32()  external int disableUpnp;
  @Int32()  external int enableIpv6;
  @Int32()  external int downloadRateLimit;
  @Int32()  external int uploadRateLimit;
  @Int32()  external int peersListenPort;
  @Int32()  external int responsiveMode;
}

// ─── Engine config — port of btserver.go configure() ─────────────────────────
typedef _ConfigureSessionN = Void Function(
    Pointer<LtSessionOpaque>, Pointer<LtBtConfig>);
typedef LtConfigureSession = void Function(
    Pointer<LtSessionOpaque>, Pointer<LtBtConfig>);

typedef _GetDefaultConfigN = Void Function(Pointer<LtBtConfig>);
typedef LtGetDefaultConfig = void Function(Pointer<LtBtConfig>);

typedef _GetActiveStreamsN = Int32 Function(Pointer<LtSessionOpaque>);
typedef LtGetActiveStreams = int Function(Pointer<LtSessionOpaque>);

// ─── Settings ────────────────────────────────────────────────────────────────
typedef _SetDownloadLimitN = Void Function(Pointer<LtSessionOpaque>, Int32);
typedef LtSetDownloadLimit = void Function(Pointer<LtSessionOpaque>, int);

typedef _SetUploadLimitN = Void Function(Pointer<LtSessionOpaque>, Int32);
typedef LtSetUploadLimit = void Function(Pointer<LtSessionOpaque>, int);

// ─── Session state (DHT routing table) ───────────────────────────────────────
typedef _CreateSessionWithStateN = Pointer<LtSessionOpaque> Function(
    Pointer<Utf8>, Int32, Int32, Pointer<Utf8>);
typedef LtCreateSessionWithState = Pointer<LtSessionOpaque> Function(
    Pointer<Utf8>, int, int, Pointer<Utf8>);

typedef _SaveSessionStateN = Int32 Function(
    Pointer<LtSessionOpaque>, Pointer<Utf8>);
typedef LtSaveSessionState = int Function(
    Pointer<LtSessionOpaque>, Pointer<Utf8>);

// ─── Release and trim / metered profile (engine v4+) ─────────────────────────
typedef _ReleaseAndTrimN = Int64 Function(
    Pointer<LtSessionOpaque>, Int64, Int32, Int64, Int32);
typedef LtReleaseAndTrim = int Function(
    Pointer<LtSessionOpaque>, int, int, int, int);

typedef _SetMeteredN = Void Function(Pointer<LtSessionOpaque>, Int32);
typedef LtSetMetered = void Function(Pointer<LtSessionOpaque>, int);
typedef LtSetLowMemory = void Function(Pointer<LtSessionOpaque>, int);

typedef _FetchFileN = Int32 Function(Pointer<LtSessionOpaque>, Int64, Int32);
typedef LtFetchFile = int Function(Pointer<LtSessionOpaque>, int, int);

// ─── Utility ─────────────────────────────────────────────────────────────────
typedef _LastErrorN = Pointer<Utf8> Function();
typedef LtLastError = Pointer<Utf8> Function();

typedef _VersionN = Pointer<Utf8> Function();
typedef LtVersion = Pointer<Utf8> Function();

// ─── Helper: read fixed char array ──────────────────────────────────────────
String readCharArray(Array<Char> arr, int maxLen) {
  final bytes = <int>[];
  for (var i = 0; i < maxLen; i++) {
    final c = arr[i] & 0xFF;
    if (c == 0) break;
    bytes.add(c);
  }
  try {
    return utf8.decode(bytes);
  } catch (_) {
    return String.fromCharCodes(bytes);
  }
}

// ─── Cross-platform library resolution ──────────────────────────────────────
DynamicLibrary _openNativeLib() {
  const libName = 'libtorrent_flutter';
  if (Platform.isWindows) {
    return DynamicLibrary.open('$libName.dll');
  } else if (Platform.isAndroid || Platform.isLinux) {
    return DynamicLibrary.open('lib$libName.so');
  } else if (Platform.isMacOS) {
    return DynamicLibrary.open('lib$libName.dylib');
  } else if (Platform.isIOS) {
    return DynamicLibrary.process();
  }
  throw UnsupportedError('Unsupported platform: ${Platform.operatingSystem}');
}

// ─── Binding loader ─────────────────────────────────────────────────────────
class TorrentBridgeBindings {
  final DynamicLibrary _lib;

  late final LtCreateSession      createSession;
  late final LtDestroySession     destroySession;
  late final LtPollAlerts         pollAlerts;
  late final LtSetAlertCallback   setAlertCallback;
  late final LtAddMagnet          addMagnet;
  late final LtAddTorrentFile     addTorrentFile;
  late final LtRemoveTorrent      removeTorrent;
  late final LtPauseTorrent       pauseTorrent;
  late final LtResumeTorrent      resumeTorrent;
  late final LtRecheckTorrent     recheckTorrent;
  late final LtGetTorrentCount    getTorrentCount;
  late final LtGetAllStatuses     getAllStatuses;
  late final LtGetStatus          getStatus;
  late final LtGetFileCount       getFileCount;
  late final LtGetFiles           getFiles;
  late final LtSetFilePriorities  setFilePriorities;
  late final LtStartStream        startStream;
  late final LtStopStream         stopStream;
  late final LtGetStreamStatus    getStreamStatus;
  late final LtGetAllStreamStatuses getAllStreamStatuses;
  late final LtSetDownloadLimit   setDownloadLimit;
  late final LtSetUploadLimit     setUploadLimit;
  late final LtPreloadStream      preloadStream;
  late final LtSetCacheSettings   setCacheSettings;
  // Null in an engine built before they were added.
  late final LtPrefetchRange?     prefetchRange;
  late final LtSetStreamStart?    setStreamStart;
  late final LtConfigureSession   configureSession;
  late final LtGetDefaultConfig   getDefaultConfig;
  late final LtGetActiveStreams   getActiveStreams;
  late final LtLastError          lastError;
  late final LtVersion            version;

  // Null with a native library built before they existed (the prebuilt
  // Windows/macOS ones): sessions then just start cold.
  late final LtCreateSessionWithState? createSessionWithState;
  late final LtSaveSessionState?       saveSessionState;
  // Null with a native library older than engine v4 (lt_release_and_trim,
  // lt_set_metered): callers fall back to the old behaviour.
  late final LtReleaseAndTrim?         releaseAndTrim;
  late final LtSetMetered?             setMetered;
  // Null with a native library older than engine v7 (lt_set_low_memory).
  late final LtSetLowMemory?           setLowMemory;
  // Null with a native library older than engine v8 (lt_fetch_file).
  late final LtFetchFile?              fetchFile;

  TorrentBridgeBindings(this._lib) {
    releaseAndTrim = _lib.providesSymbol('lt_release_and_trim')
        ? _lib.lookup<NativeFunction<_ReleaseAndTrimN>>('lt_release_and_trim').asFunction<LtReleaseAndTrim>()
        : null;
    setMetered = _lib.providesSymbol('lt_set_metered')
        ? _lib.lookup<NativeFunction<_SetMeteredN>>('lt_set_metered').asFunction<LtSetMetered>()
        : null;
    setLowMemory = _lib.providesSymbol('lt_set_low_memory')
        ? _lib.lookup<NativeFunction<_SetMeteredN>>('lt_set_low_memory').asFunction<LtSetLowMemory>()
        : null;
    fetchFile = _lib.providesSymbol('lt_fetch_file')
        ? _lib.lookup<NativeFunction<_FetchFileN>>('lt_fetch_file').asFunction<LtFetchFile>()
        : null;
    createSessionWithState = _lib.providesSymbol('lt_create_session_with_state')
        ? _lib.lookup<NativeFunction<_CreateSessionWithStateN>>('lt_create_session_with_state').asFunction<LtCreateSessionWithState>()
        : null;
    saveSessionState = _lib.providesSymbol('lt_save_session_state')
        ? _lib.lookup<NativeFunction<_SaveSessionStateN>>('lt_save_session_state').asFunction<LtSaveSessionState>()
        : null;
    createSession       = _lib.lookup<NativeFunction<_CreateSessionN>>('lt_create_session').asFunction<LtCreateSession>();
    destroySession      = _lib.lookup<NativeFunction<_DestroySessionN>>('lt_destroy_session').asFunction<LtDestroySession>();
    pollAlerts          = _lib.lookup<NativeFunction<_PollAlertsN>>('lt_poll_alerts').asFunction<LtPollAlerts>();
    setAlertCallback    = _lib.lookup<NativeFunction<_SetAlertCallbackN>>('lt_set_alert_callback').asFunction<LtSetAlertCallback>();
    addMagnet           = _lib.lookup<NativeFunction<_AddMagnetN>>('lt_add_magnet').asFunction<LtAddMagnet>();
    addTorrentFile      = _lib.lookup<NativeFunction<_AddTorrentFileN>>('lt_add_torrent_file').asFunction<LtAddTorrentFile>();
    removeTorrent       = _lib.lookup<NativeFunction<_RemoveTorrentN>>('lt_remove_torrent').asFunction<LtRemoveTorrent>();
    pauseTorrent        = _lib.lookup<NativeFunction<_PauseTorrentN>>('lt_pause_torrent').asFunction<LtPauseTorrent>();
    resumeTorrent       = _lib.lookup<NativeFunction<_ResumeTorrentN>>('lt_resume_torrent').asFunction<LtResumeTorrent>();
    recheckTorrent      = _lib.lookup<NativeFunction<_RecheckTorrentN>>('lt_recheck_torrent').asFunction<LtRecheckTorrent>();
    getTorrentCount     = _lib.lookup<NativeFunction<_GetTorrentCountN>>('lt_get_torrent_count').asFunction<LtGetTorrentCount>();
    getAllStatuses       = _lib.lookup<NativeFunction<_GetAllStatusesN>>('lt_get_all_statuses').asFunction<LtGetAllStatuses>();
    getStatus           = _lib.lookup<NativeFunction<_GetStatusN>>('lt_get_status').asFunction<LtGetStatus>();
    getFileCount        = _lib.lookup<NativeFunction<_GetFileCountN>>('lt_get_file_count').asFunction<LtGetFileCount>();
    getFiles            = _lib.lookup<NativeFunction<_GetFilesN>>('lt_get_files').asFunction<LtGetFiles>();
    setFilePriorities   = _lib.lookup<NativeFunction<_SetFilePrioritiesN>>('lt_set_file_priorities').asFunction<LtSetFilePriorities>();
    startStream         = _lib.lookup<NativeFunction<_StartStreamN>>('lt_start_stream').asFunction<LtStartStream>();
    stopStream          = _lib.lookup<NativeFunction<_StopStreamN>>('lt_stop_stream').asFunction<LtStopStream>();
    getStreamStatus     = _lib.lookup<NativeFunction<_GetStreamStatusN>>('lt_get_stream_status').asFunction<LtGetStreamStatus>();
    getAllStreamStatuses = _lib.lookup<NativeFunction<_GetAllStreamStatusesN>>('lt_get_all_stream_statuses').asFunction<LtGetAllStreamStatuses>();
    setDownloadLimit    = _lib.lookup<NativeFunction<_SetDownloadLimitN>>('lt_set_download_limit').asFunction<LtSetDownloadLimit>();
    setUploadLimit      = _lib.lookup<NativeFunction<_SetUploadLimitN>>('lt_set_upload_limit').asFunction<LtSetUploadLimit>();
    preloadStream       = _lib.lookup<NativeFunction<_PreloadStreamN>>('lt_preload_stream').asFunction<LtPreloadStream>();
    setCacheSettings    = _lib.lookup<NativeFunction<_SetCacheSettingsN>>('lt_set_cache_settings').asFunction<LtSetCacheSettings>();
    prefetchRange = _lib.providesSymbol('lt_prefetch_range')
        ? _lib.lookup<NativeFunction<_PrefetchRangeN>>('lt_prefetch_range').asFunction<LtPrefetchRange>()
        : null;
    setStreamStart = _lib.providesSymbol('lt_set_stream_start')
        ? _lib.lookup<NativeFunction<_SetStreamStartN>>('lt_set_stream_start').asFunction<LtSetStreamStart>()
        : null;
    configureSession    = _lib.lookup<NativeFunction<_ConfigureSessionN>>('lt_configure_session').asFunction<LtConfigureSession>();
    getDefaultConfig    = _lib.lookup<NativeFunction<_GetDefaultConfigN>>('lt_get_default_config').asFunction<LtGetDefaultConfig>();
    getActiveStreams     = _lib.lookup<NativeFunction<_GetActiveStreamsN>>('lt_get_active_streams').asFunction<LtGetActiveStreams>();
    lastError           = _lib.lookup<NativeFunction<_LastErrorN>>('lt_last_error').asFunction<LtLastError>();
    version             = _lib.lookup<NativeFunction<_VersionN>>('lt_version').asFunction<LtVersion>();
  }

  factory TorrentBridgeBindings.open() => TorrentBridgeBindings(_openNativeLib());
}
