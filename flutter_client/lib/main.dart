import 'dart:io' show File, Platform;
import 'dart:ui';
import 'package:flutter/foundation.dart'
    show LicenseRegistry, LicenseEntryWithLineBreaks, kReleaseMode;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:media_kit/media_kit.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'dart:async';

import 'screens/welcome_screen.dart';
import 'screens/onboarding_screen.dart';
import 'screens/mode_selector_screen.dart';
import 'screens/main_screen.dart';
import 'screens/update_overlay.dart';
import 'screens/maintenance_overlay.dart';
import 'screens/no_internet_overlay.dart';
import 'screens/splash_screen.dart';
import 'theme/app_theme.dart';
import 'widgets/app_message.dart';
import 'widgets/effects_rehearsal.dart';
import 'widgets/glass_blur.dart';
import 'widgets/mouse_drag_scroll.dart';
import 'widgets/tv_focus.dart';
import 'widgets/tv_screen_scale.dart';

import 'services/app_mode_service.dart';
import 'enums/app_mode.dart';
import 'services/background_download_service.dart';
import 'services/crash_reports.dart';
import 'services/new_episode_watch.dart';
import 'services/season_posters.dart';
import 'services/saved_movies_service.dart';
import 'services/subtitle_timing_store.dart';
import 'services/sync/sync_ledger.dart';
import 'services/sync/sync_service.dart';
import 'services/movie_tab_service.dart';
import 'widgets/floating_bottom_nav_bar.dart' show BottomNavTab;
import 'services/tmdb_service.dart';
import 'services/ask_suggestions.dart';
import 'services/deep_link_service.dart';
import 'services/feature_flags_service.dart';
import 'services/gemini_key_service.dart';
import 'services/torrent/built_in_subtitles.dart';
import 'services/torrent/torrent_engine_service.dart';
import 'services/torrent/torrent_storage_service.dart';
import 'services/trending_service.dart';
import 'services/tv_device.dart';
import 'services/smooth_wheel_binding.dart';
import 'services/visual_effects_service.dart';
import 'services/video_chip.dart';
import 'services/window_full_screen.dart';
import 'services/update_installer.dart';
import 'services/windows_app_folder.dart';
import 'services/windows_settings_store.dart';

void main() async {
  // Errors nothing else caught: logged, never the end of the app.
  FlutterError.onError = (details) {
    FlutterError.presentError(details);
  };
  PlatformDispatcher.instance.onError = (e, s) {
    debugPrint('Uncaught error: $e\n$s');
    return true;
  };
  // A widget that fails to build: a quiet note in its place, not the red
  // debug screen (release only; debug builds keep the details).
  if (kReleaseMode) {
    ErrorWidget.builder = (_) => const ColoredBox(
          color: AppTheme.scaffoldColor,
          child: Center(
            child: Text(
              'Something went wrong',
              textDirection: TextDirection.ltr,
              style: TextStyle(color: Colors.white70, fontSize: 14),
            ),
          ),
        );
  }

  // On Windows, saved videos and caches go beside Popcorn.exe — on the
  // drive it was installed to — rather than on C:. Before anything asks
  // where to save.
  WindowsAppFolder.init();

  // Smooth mouse-wheel scrolling on Windows; the stock binding elsewhere.
  SmoothWheelBinding.ensureInitialized();

  // Crash reports (release builds): after the binding above, so Sentry
  // doesn't make the stock one, and after the error handlers at the top,
  // which it passes errors on to. Not awaited: it mustn't hold up the
  // first frame.
  unawaited(CrashReports.start());

  // Apache 2.0 attribution for the bundled Yellowtail font.
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks(
      ['Yellowtail font'],
      await rootBundle.loadString('assets/fonts/Yellowtail-LICENSE.txt'),
    );
  });
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks(
      ['Noto Sans Sinhala font'],
      await rootBundle.loadString('assets/fonts/NotoSansSinhala-OFL.txt'),
    );
  });
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks(
      ['Outfit font'],
      await rootBundle.loadString('assets/google_fonts/OFL.txt'),
    );
  });

  // The app font comes from assets/google_fonts/ only, never downloaded:
  // a phone that hadn't downloaded it yet (or couldn't) showed the
  // system font instead, which looks heavier, so text weight differed
  // from phone to phone.
  GoogleFonts.config.allowRuntimeFetching = false;

  // Always start in portrait, regardless of whatever orientation the OS
  // Activity was left in. PlayerScreen/WebPlayer lock to landscape and only
  // reset back to portrait in their own dispose() — but if Android kills the
  // app process outright (common after the screen turns off mid-playback,
  // to reclaim memory) that dispose() never runs, since the process is
  // terminated abruptly rather than closed gracefully. The landscape lock
  // is held at the Activity level and survives the kill, so without this,
  // reopening from Recents cold-starts fresh into the mode selector screen
  // while still stuck in landscape.
  //
  // Not on a TV: its screen never turns, and an app that asks for portrait
  // there is shown as a phone-shaped strip with black bars either side.
  await TvDevice.init();
  // A weak TV: a smaller store of decoded pictures than Flutter's 100 MB
  // (those scrolled out of view go first, and come back quickly from the
  // disk) — with 1.5 GB in all, a full one helped switch a TV off.
  if (TvDevice.isLowMemory) {
    PaintingBinding.instance.imageCache
      ..maximumSizeBytes = 40 << 20
      ..maximumSize = 300;
  }
  if (!TvDevice.isTv) {
    SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  }

  // Draw behind the system bars from the start (Android 15+ enforces this
  // anyway; the players already restore edgeToEdge when they close), and
  // drop Android's default translucent status bar scrim. See
  // AppTheme.systemUiStyle — it's also the root AnnotatedRegion below, so
  // screens that override it revert on leave.
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  SystemChrome.setSystemUIOverlayStyle(AppTheme.systemUiStyle);

  MediaKit.ensureInitialized();
  // Each startup step on its own: one that fails (say, a settings file cut
  // short by a power cut) leaves that service on its defaults, rather than
  // stopping the app before its first frame and leaving an empty window.
  WindowsSettingsStore.install(WindowsAppFolder.settingsDir);
  await _initStep('prefs', _recoverCorruptPrefs);
  await _initStep('WindowFullScreen', WindowFullScreen.init);
  // When each synced item last changed: read before anything can change.
  await _initStep('SyncLedger', SyncLedger().init);
  await _initStep('SavedMoviesService', SavedMoviesService().init);
  // Series waiting for a new episode (synced, so before SyncService).
  await _initStep('NewEpisodeWatch', () async {
    await NewEpisodeWatch().init();
    NewEpisodeWatch().restoreLostMarks();
  });
  await _initStep('SeasonPosters', SeasonPosters().init);
  // Confirmed subtitle timings (synced, so before SyncService).
  await _initStep('SubtitleTimingStore', SubtitleTimingStore().init);
  await _initStep('AppModeService', AppModeService().init);
  await _initStep('FeatureFlagsService', FeatureFlagsService().init);
  await _initStep('VisualEffectsService', VisualEffectsService().init);
  await _initStep('GeminiKeyService', GeminiKeyService().init);
  // Which copies have subtitles built in, and the subtitle language, for
  // ranking copies (StreamResolver).
  await _initStep('BuiltInSubtitles', BuiltInSubtitles.init);
  // Whether films play the video chip's way (a TV), read before any plays.
  await _initStep('VideoChip', VideoChip.init);
  // Syncing with Google Drive, if it's on — after everything it syncs has
  // loaded. Its first sync starts at once, in the background, while the
  // splash plays, so Home usually opens with the lists up to date.
  await _initStep('SyncService', SyncService().init);
  // Ask's four suggestions, new each day: made in the background while
  // the splash plays (after the sync above brings in another device's, if
  // it made today's already).
  await _initStep('AskSuggestions', AskSuggestions().init);
  unawaited(AskSuggestions().refresh());
  // A TV or a computer: Home stays open, the app's seldom put away — a
  // quiet check every few minutes while it's on screen.
  if (TvDevice.isTv ||
      Platform.isWindows ||
      Platform.isMacOS ||
      WindowFullScreen.isMac) {
    SyncService().startForegroundChecks();
  }
  // Opening a tab that shows synced lists (Continue Watching on Home, My
  // List, Settings' sync status) is a moment to check what the other
  // devices did. Not Search: nothing synced shows there.
  MovieTabService().currentTab.addListener(() {
    if (MovieTabService().currentTab.value != BottomNavTab.search) {
      SyncService().onTabSwitch();
    }
  });
  // A background-buffering service left running by a previous run (the
  // app swiped away mid-playback) has nothing to keep alive now. Not
  // awaited: nothing at startup depends on it.
  unawaited(_initStep(
      'BackgroundDownloadService', BackgroundDownloadService.instance.stop));
  // An update downloaded from the update screen: installed by now.
  unawaited(_initStep('UpdateInstaller', UpdateInstaller.cleanUp));
  // Not awaited: this spins up the native libtorrent engine (DHT bootstrap,
  // tracker connections), which isn't needed until the user actually starts
  // streaming something. Awaiting it here delayed the first frame on every
  // cold start, even for users who just want to browse. And not straight
  // away either: part of it runs on the thread that draws the screen, so
  // it waits until the first screens are up (owner, 12 Dec 2026: the
  // Windows app stuttered as it opened). Anything that needs it sooner
  // starts it itself (connect() awaits init()). Then the downloads limit
  // catches up on what the last run left over.
  unawaited(Future.delayed(
    _engineStartDelay,
    () => TorrentEngineService.instance
        .init()
        .then((_) => TorrentStorageService.enforceLimit()),
  ));

  try {
    await dotenv.load(fileName: ".env");
  } catch (e) {
    print(
      "Warning: .env not found, TMDB API calls might fail if key is missing.",
    );
  }

  // Stand-up specials and softcore films to leave out of every list: the
  // saved ones, read before any list loads (a week-old list is fetched
  // again behind).
  await _initStep('TaggedLists', TMDBService().loadTaggedLists);

  // Not awaited: warms up the mode selector's background slideshow while
  // the splash plays (needs the TMDB key from .env above).
  unawaited(TrendingService().fetch(AppModeService().currentMode.value));

  // Where anime is Ramen's alone: titles saved before the anime mark
  // existed are marked, so they show in the right mode (needs the TMDB key).
  if (AppModeService.splitsAnime) {
    unawaited(_initStep('MarkAnime',
        () => SavedMoviesService().markAnime(TMDBService().isAnimeTitle)));
  }

  runApp(const MyApp());
}

/// Runs one startup step, logging (not throwing) if it fails — or if it
/// hasn't finished in [_stepTimeLimit]: the app starts without waiting
/// any longer (the step carries on behind). Each is local and quick; one
/// that hung kept a Windows copy from ever showing its window (owner's
/// PC, 4.6.0, 24 Nov 2026), and the report says which.
Future<void> _initStep(String name, Future<void> Function() step) async {
  try {
    await step().timeout(_stepTimeLimit);
  } on TimeoutException catch (_, s) {
    debugPrint('init slow ($name): not done after $_stepTimeLimit');
    CrashReports.report(
      StateError('Startup step "$name" not done after '
          '${_stepTimeLimit.inSeconds} s'),
      s,
      where: 'startup: $name',
    );
  } catch (e, s) {
    debugPrint('init failed ($name): $e\n$s');
    CrashReports.report(e, s, where: 'startup: $name');
  }
}

const _stepTimeLimit = Duration(seconds: 15);

/// How long after start-up the torrent engine starts, if nothing has
/// needed it sooner.
const _engineStartDelay = Duration(seconds: 5);

/// On Windows the settings live in one JSON file, rewritten as they change.
/// One cut short (a crash or power cut mid-write) made reading the settings
/// throw on every launch; set it aside as `.bak` and start afresh instead.
Future<void> _recoverCorruptPrefs() async {
  if (!Platform.isWindows) return;
  try {
    await SharedPreferences.getInstance();
  } on FormatException catch (e) {
    debugPrint('Settings file unreadable ($e); moving it aside');
    final dir = await WindowsAppFolder.settingsDir();
    if (dir == null) return;
    final file = File('$dir${Platform.pathSeparator}shared_preferences.json');
    if (await file.exists()) {
      await file.rename('${file.path}.bak');
    }
    await SharedPreferences.getInstance();
  }
}

class MyApp extends StatefulWidget {
  const MyApp({super.key});

  @override
  State<MyApp> createState() => _MyAppState();
}

enum _AppScreen {
  checking,
  updateRequired,
  maintenance,
  welcome,
  onboarding,
  modeSelector,
}

class _MyAppState extends State<MyApp> with WidgetsBindingObserver {
  _AppScreen _currentScreen = _AppScreen.checking;
  // The splash intro keeps covering the app until it has played through,
  // even if _checkConfig already resolved the next screen. Then:
  //  1. _splashRevealing: the next screen is built *underneath* the still,
  //     opaque splash, so its expensive first frames (layout, image
  //     decodes) happen where nobody can see them stutter.
  //  2. _splashFading: a moment later the splash fades out on top of it.
  //  3. _splashDone: the splash is removed.
  bool _splashRevealing = false;
  bool _splashFading = false;
  bool _splashDone = false;
  // Whether the mode selector's first background slide is loaded. The
  // splash waits for it (up to a cap) when that's the next screen, so the
  // selector doesn't open on an empty background.
  bool _selectorWarm = false;
  // Whether the drawing effects are prepared, where that's needed.
  bool _rehearsed = !EffectsRehearsal.needed;
  String _maintenanceMsg = "";
  String _updateMsg = "";
  String _updateUrl = "";

  final _navigatorKey = GlobalKey<NavigatorState>();
  // Shared by the app's grouped glass (GlassBlur(grouped: true)) so they
  // read the screen behind them once per frame between them. Kept in state:
  // a BackdropGroup without one makes a new key — and notifies every
  // dependent — on each rebuild.
  final _backdropKey = BackdropKey();
  late StreamSubscription<List<ConnectivityResult>> _connectivitySubscription;
  late final StreamSubscription<String> _syncNotices;
  bool _isOffline = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _checkConfig();
    // Image precaching needs a context below MaterialApp (MediaQuery), so
    // start once the first frame is up.
    WidgetsBinding.instance.addPostFrameCallback((_) => _warmUpSelector());
    // Series waiting for a new episode: looked up in the background, well
    // after the first frame (see NewEpisodeWatch.start).
    WidgetsBinding.instance
        .addPostFrameCallback((_) => NewEpisodeWatch().start());
    _initConnectivity();
    DeepLinkService().init(_navigatorKey);
    // What sync has to say as it happens (another device removed many
    // titles; sync turned off from another device).
    _syncNotices = SyncService().notices.listen((text) {
      final context = _navigatorKey.currentContext;
      if (context != null && context.mounted) {
        showAppMessage(context, text, duration: const Duration(seconds: 8));
      }
    });
  }

  /// Tells the deep-link service whether a link can open now: not before
  /// the splash and first-run screens are done, never over the maintenance
  /// or forced-update screens.
  void _syncDeepLinks() {
    DeepLinkService().setAppState(
      ready: _splashDone && _currentScreen == _AppScreen.modeSelector,
      blocked: _currentScreen == _AppScreen.maintenance ||
          _currentScreen == _AppScreen.updateRequired,
    );
  }

  void _initConnectivity() {
    _connectivitySubscription =
        Connectivity().onConnectivityChanged.listen((results) {
      final offline = results.every((r) => r == ConnectivityResult.none);
      if (offline != _isOffline && mounted) {
        setState(() => _isOffline = offline);
      }
    });
  }

  // Best-effort clean shutdown of the native libtorrent engine (DHT, peer
  // connections) when the OS is tearing the app down, instead of leaving it
  // running until the process is killed outright.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.detached) {
      TorrentEngineService.instance.dispose();
    }
    // Watch history is written in batches (see SavedMoviesService.flush):
    // whatever is waiting goes out before the app can be killed.
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.detached) {
      unawaited(SavedMoviesService().flush());
      unawaited(SyncLedger().flush());
    }
    // What changed goes to the other devices before the app can be put
    // to sleep; and coming back, theirs comes in.
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      SyncService().onPause();
    }
    if (state == AppLifecycleState.resumed) {
      SyncService().onResume();
      // A new day since: Ask's suggestions for it.
      unawaited(AskSuggestions().refresh());
      // At most once a day per show (NewEpisodeWatch.checkEvery).
      NewEpisodeWatch().checkSoon();
    }
    // Picks up flag edits (hide_playback, maintenance) without a cold
    // restart. (A forced update waits for the next start: _recheckConfig.)
    if (state == AppLifecycleState.resumed) {
      unawaited(_recheckConfig());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _connectivitySubscription.cancel();
    _syncNotices.cancel();
    DeepLinkService().dispose();
    super.dispose();
  }

  /// How long the splash waits for the mode picker's first picture. On
  /// Windows, briefly: the splash ignores clicks, and waiting longer read
  /// as the app not taking clicks as it opened (owner, 12 Dec 2026).
  static final _selectorWarmLimit = Platform.isWindows
      ? const Duration(milliseconds: 1500)
      : const Duration(seconds: 4);

  Future<void> _warmUpSelector() async {
    final context = _navigatorKey.currentContext;
    if (context != null) {
      try {
        await TrendingService()
            .warmUp(AppModeService().currentMode.value, context)
            // Slow or offline: give up and let the selector show its
            // placeholder rather than holding the splash indefinitely.
            // The picture fades in over it when it comes.
            .timeout(_selectorWarmLimit);
      } catch (_) {}
    }
    if (mounted) setState(() => _selectorWarm = true);
  }

  Future<void> _checkConfig() async {
    // Flags come from docs/flags.json on GitHub Pages (see
    // FeatureFlagsService). If the fetch fails (offline, slow network),
    // the last fetched values are used instead.
    await FeatureFlagsService().refresh();
    await _resolveScreen();
  }

  /// Re-checks the flags once the app is back in the foreground (or on
  /// "Try Again"), in both directions: maintenance or a forced update can
  /// start, and a stuck maintenance screen can end, without a restart.
  Future<void> _recheckConfig({bool force = false}) async {
    final flags = FeatureFlagsService();
    if (force) {
      await flags.refresh();
    } else {
      await flags.refreshIfStale();
    }
    // The first check (which also resolves the first screen) is still
    // running, or the app is gone.
    if (!mounted || _currentScreen == _AppScreen.checking) return;

    var lock = await _lockScreen();
    if (!mounted) return;
    // A new version is asked for only as the app starts, never on coming
    // back to it: that covered whatever was open (a film, mid-way) with
    // the update screen. Maintenance still can.
    if (lock == _AppScreen.updateRequired &&
        !force &&
        _currentScreen != _AppScreen.updateRequired) {
      lock = null;
    }
    if (lock != null) {
      _showLock(lock);
    } else if (_isLocked) {
      await _resolveScreen();
    }
  }

  bool get _isLocked =>
      _currentScreen == _AppScreen.maintenance ||
      _currentScreen == _AppScreen.updateRequired;

  /// The maintenance or forced-update screen the current flags call for,
  /// or null if neither.
  Future<_AppScreen?> _lockScreen() async {
    final flags = FeatureFlagsService();
    if (flags.maintenanceEnabled) return _AppScreen.maintenance;
    try {
      final packageInfo = await PackageInfo.fromPlatform();
      if (_isVersionLessThan(packageInfo.version, flags.minRequiredVersion)) {
        return _AppScreen.updateRequired;
      }
    } catch (e) {
      print("Failed to check app version: $e");
    }
    return null;
  }

  void _showLock(_AppScreen lock) {
    final flags = FeatureFlagsService();
    // Whatever page the user was on is covered by it.
    if (_currentScreen != lock) {
      _navigatorKey.currentState?.popUntil((route) => route.isFirst);
    }
    setState(() {
      _currentScreen = lock;
      if (lock == _AppScreen.maintenance) {
        _maintenanceMsg = flags.maintenanceMessage;
      } else {
        _updateMsg = flags.updateRequiredMessage;
        _updateUrl = flags.updateUrl;
      }
    });
    _syncDeepLinks();
  }

  Future<void> _resolveScreen() async {
    final lock = await _lockScreen();
    if (!mounted) return;
    if (lock != null) {
      _showLock(lock);
      return;
    }

    // Determine which screen to show based on first-launch state
    try {
      final prefs = await SharedPreferences.getInstance();
      final hasSeenWelcome = prefs.getBool('has_seen_welcome') ?? false;
      // The desktop app is Popcorn only, so it has no modes to introduce.
      final hasSeenOnboarding = !AppModeService.canSwitchMode ||
          (prefs.getBool('has_seen_onboarding') ?? false);

      if (!hasSeenWelcome && mounted) {
        setState(() => _currentScreen = _AppScreen.welcome);
      } else if (!hasSeenOnboarding && mounted) {
        setState(() => _currentScreen = _AppScreen.onboarding);
      } else if (mounted) {
        setState(() => _currentScreen = _AppScreen.modeSelector);
      }
    } catch (_) {
      if (mounted) setState(() => _currentScreen = _AppScreen.modeSelector);
    }
    _syncDeepLinks();
  }

  bool _isVersionLessThan(String current, String minReq) {
    try {
      final cClean = current.split('+')[0];
      final mClean = minReq.split('+')[0];

      List<int> c = cClean.split('.').map((e) => int.parse(e)).toList();
      List<int> m = mClean.split('.').map((e) => int.parse(e)).toList();
      for (int i = 0; i < 3; i++) {
        if (c.length > i && m.length > i) {
          if (c[i] < m[i]) return true;
          if (c[i] > m[i]) return false;
        } else if (c.length <= i && m.length > i) {
          if (m[i] > 0) return true;
        } else if (c.length > i && m.length <= i) {
          if (c[i] > 0) return false;
        }
      }
    } catch (e) {
      // Ignored
    }
    return false;
  }

  Future<void> _onWelcomeComplete() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('has_seen_welcome', true);
    // Straight into Popcorn on the desktop app: the onboarding cards
    // introduce three modes it doesn't have.
    if (!AppModeService.canSwitchMode) return _onOnboardingComplete();
    if (mounted) {
      setState(() => _currentScreen = _AppScreen.onboarding);
    }
  }

  Future<void> _onOnboardingComplete() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('has_seen_onboarding', true);
    if (mounted) {
      setState(() => _currentScreen = _AppScreen.modeSelector);
      _syncDeepLinks();
    }
  }

  void _onSplashFinished() {
    setState(() => _splashRevealing = true);
    // Give the newly mounted screen a couple of frames to lay out and
    // decode its first images before the splash starts fading off it.
    Future.delayed(const Duration(milliseconds: 150), () {
      if (mounted) setState(() => _splashFading = true);
    });
  }

  Widget? _buildScreen() {
    switch (_currentScreen) {
      case _AppScreen.checking:
        return null;
      case _AppScreen.updateRequired:
        return UpdateOverlay(message: _updateMsg, url: _updateUrl);
      case _AppScreen.maintenance:
        return MaintenanceOverlay(
          message: _maintenanceMsg,
          onRetry: () => _recheckConfig(force: true),
        );
      case _AppScreen.welcome:
        return WelcomeScreen(onGetStarted: _onWelcomeComplete);
      case _AppScreen.onboarding:
        return OnboardingScreen(onComplete: _onOnboardingComplete);
      case _AppScreen.modeSelector:
        // Straight into Popcorn where there are no modes (the desktop app).
        return AppModeService.canSwitchMode
            ? const ModeSelectorScreen()
            : const MainScreen();
    }
  }

  @override
  Widget build(BuildContext context) {
    final screen = _splashRevealing ? _buildScreen() : null;

    return MaterialApp(
      title: 'Popcorn',
      navigatorKey: _navigatorKey,
      navigatorObservers: [_BackHomeSync()],
      debugShowCheckedModeBanner: false,
      scrollBehavior: const _AppScrollBehavior(),
      theme: AppTheme.darkTheme,
      builder: (context, child) {
        // In the open mode's colours: Ramen's orange in Ramen.
        final appChild = child;
        final themed = appChild == null
            ? null
            : ValueListenableBuilder<AppMode>(
                valueListenable: AppModeService().currentMode,
                builder: (context, mode, _) =>
                    Theme(data: AppTheme.themeFor(mode), child: appChild),
              );
        // `child` is the app's whole Navigator — swapping it out for
        // NoInternetOverlay (instead of stacking on top of it) unmounts the
        // Navigator entirely, destroying whatever route the user was on. On
        // reconnect, `child!` had to be rebuilt from scratch, restarting at
        // `home: homeWidget` (always ModeSelectorScreen by that point in a
        // session) instead of returning to where they were. Stacking the
        // overlay on top instead keeps the Navigator alive underneath —
        // it's just visually and interactively covered while offline.
        //
        // The root AnnotatedRegion sets the default system-bar style, so a
        // screen's own region stops applying once that screen is gone
        // instead of sticking app-wide.
        return AnnotatedRegion<SystemUiOverlayStyle>(
          value: AppTheme.systemUiStyle,
          // Tells the glass's tints (glassTint) when it's plain: black.
          child: PlainGlassScope(
            child: BackdropGroup(
              backdropKey: _backdropKey,
              // On a TV, the ring around whatever the remote has selected.
              // On a TV, laid out at laptop-window proportions (see
              // TvScreenScale), with the ring drawn at the TV's own size.
              child: TvFocusRing(
                child: TvScreenScale(
                  // A mouse drags lists, without eating clicks.
                  child: MouseDragScroll(
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        if (themed != null) themed,
                        AnimatedSwitcher(
                          duration: const Duration(milliseconds: 350),
                          child: _isOffline
                              ? const NoInternetOverlay()
                              : const SizedBox.shrink(),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
      home: Stack(
        fit: StackFit.expand,
        children: [
          if (screen != null)
            // Cross-fade between later startup screens (welcome →
            // onboarding → mode selector) instead of hard-cutting. The
            // first screen shown appears without a transition — it's
            // revealed by the splash fading off it.
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 500),
              child: KeyedSubtree(
                key: ValueKey(_currentScreen),
                child: screen,
              ),
            ),
          if (!_splashDone)
            IgnorePointer(
              ignoring: _splashRevealing,
              child: AnimatedOpacity(
                opacity: _splashFading ? 0 : 1,
                duration: const Duration(milliseconds: 450),
                curve: Curves.easeOut,
                onEnd: () {
                  setState(() => _splashDone = true);
                  _syncDeepLinks();
                },
                child: Scaffold(
                  backgroundColor: AppTheme.scaffoldColor,
                  body: Stack(
                    children: [
                      // Over this Scaffold's black, not under it: Skia
                      // leaves out what a whole window of it would cover.
                      if (!_rehearsed)
                        Positioned.fill(
                          child: EffectsRehearsal(
                            onDone: () => setState(() => _rehearsed = true),
                          ),
                        ),
                      SplashScreen(
                        ready: _rehearsed &&
                            _currentScreen != _AppScreen.checking &&
                            (_currentScreen != _AppScreen.modeSelector ||
                                _selectorWarm),
                        onFinished: _onSplashFinished,
                      ),
                      if (!EffectsRehearsal.needed) const _ShaderWarmup(),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Forces the BackdropFilter blur shader used throughout the movies UI
/// (nav bar, app bar, hero banner, details back button, etc.) to compile
/// now, during the startup loading screen, instead of the first time a
/// real blur is actually shown on screen — which otherwise freezes the
/// raster thread for a multi-second stall the first time it's needed each
/// app session (classic Flutter shader-compilation jank, most noticeable
/// switching into movies mode since it's the heaviest user of this
/// effect). 1x1 so it's imperceptible — the one-time compile cost is the
/// same regardless of how much screen area actually gets blurred.
class _ShaderWarmup extends StatelessWidget {
  const _ShaderWarmup();

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 1,
      height: 1,
      child: ClipRect(
        child: BackdropFilter(
          // The glass's own filter (GlassBlur.filterFor, at its default
          // sigma) — this widget's only job is to precompile it.
          filter: GlassBlur.filterFor(12),
          child: Container(color: Colors.transparent),
        ),
      ),
    );
  }
}

/// Scrolling as on the phone, wherever the app runs: no scroll bars (on a
/// computer Flutter adds one under every list, which drew a line across
/// the cast row). A mouse drags a list as a finger swipes it — how a row
/// scrolls sideways without a bar to pull — through MouseDragScroll, not
/// the lists themselves: they'd take a mouse drag after 1 px, eating
/// clicks. (The wheel scrolls sideways with Shift held.)
class _AppScrollBehavior extends MaterialScrollBehavior {
  const _AppScrollBehavior();

  @override
  Widget buildScrollbar(
          BuildContext context, Widget child, ScrollableDetails details) =>
      child;
}

/// The player or a page over the app closed, back to its first screen on
/// the Home tab: a moment to check what the other devices did (see
/// SyncService.onBackHome). (A wide layout's title column: see
/// ColumnPageCounter.)
class _BackHomeSync extends NavigatorObserver {
  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route is! PageRoute || !(previousRoute?.isFirst ?? false)) return;
    if (MovieTabService().currentTab.value == BottomNavTab.home) {
      SyncService().onBackHome();
    }
  }
}
