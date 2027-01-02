import 'dart:ui';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../enums/app_mode.dart';
import '../models/movie.dart';
import '../services/app_mode_service.dart';
import '../services/tmdb_service.dart';
import 'quick_play.dart';
import 'details_screen.dart';
import '../widgets/hero_banner.dart';
import '../widgets/movie_poster.dart';
import '../services/saved_movies_service.dart';
import '../services/season_posters.dart';
import '../services/slide_pictures.dart';
import '../services/feature_flags_service.dart';
import '../services/tv_device.dart';
import '../widgets/skeletons.dart';
import 'desktop_home_screen.dart';
import '../widgets/desktop_skeletons.dart';
import '../widgets/custom_app_bar.dart';
import '../widgets/picture_brightness.dart';
import '../widgets/app_message.dart';
import '../widgets/card_menu.dart';
import '../widgets/floating_bottom_nav_bar.dart' show navBarAtTop;
import '../widgets/smooth_scroll_controller.dart';
import '../widgets/pixel_snap.dart';

/// A video mode's home: Popcorn's ([AppMode.movies]) or Ramen's
/// ([AppMode.anime]), the same page with each one's own lists.
class MovieHomeScreen extends StatefulWidget {
  final AppMode mode;

  const MovieHomeScreen({super.key, this.mode = AppMode.movies});

  /// True once the home has loaded and its skeleton started fading, for
  /// MovieTabShell's bottom nav bar to make its entrance then. Stays true
  /// for the rest of the session, like the home's cached data.
  static final revealed = ValueNotifier<bool>(false);

  /// Gets [mode]'s home ready before it's opened, from the mode picker, so
  /// it opens filled in rather than on its skeleton: its lists and, with
  /// [pictures], its first slide's pictures. Opened meanwhile, the home
  /// waits for the same load rather than starting another.
  static Future<void> preload(BuildContext context, AppMode mode,
          {bool pictures = true}) =>
      _MovieHomeScreenState._preload(context, mode, pictures: pictures);

  @override
  State<MovieHomeScreen> createState() => _MovieHomeScreenState();
}

class _MovieHomeScreenState extends State<MovieHomeScreen> {
  // The bottom nav bar swaps tabs via pushReplacement (to avoid back-stack
  // buildup), which tears down and recreates this widget on every visit to
  // the Home tab. Caching the loaded data at the class level survives that
  // recreation, so we only hit the network once per app session instead of
  // re-fetching every time.
  // Per mode: Popcorn's and Ramen's homes each load their own.
  static final Map<AppMode, _HomeData> _cache = {};
  // Loads under way, and the modes whose opening slide's pictures are
  // loaded too: those open without the skeleton.
  static final Map<AppMode, Future<_HomeData>> _loads = {};
  static final Set<AppMode> _ready = {};
  // What the slideshow opens with where its first title's pictures weren't
  // on the device yet: one of last time's (see HeroCarousel.opening).
  static final Map<AppMode, Movie> _openings = {};

  AppMode get _mode => widget.mode;
  bool get _isRamen => _mode == AppMode.anime;
  String get _rankLabel =>
      _isRamen ? 'Popular Right Now' : 'Trending This Week';

  final ScrollController _scrollController = SmoothScrollController();
  final _logoShade = LogoShade();

  List<Movie> _trendingMovies = [];
  List<Movie> _topRatedMovies = [];
  // Ramen's rows between those two: this season's series, then films.
  List<Movie> _newSeries = [];
  List<Movie> _films = [];
  // The hero slideshow's titles (see HeroCarousel): the top of the
  // trending list, the first's details loaded.
  List<Movie> _heroMovies = [];
  List<Movie> _heroStandIns = const [];
  static const _heroCount = 10;

  // Popcorn's Top Rated row, about as long as Trending (owner, 2 Jan 2027:
  // up to 120 was too many).
  static const _topRatedCount = 20;

  bool _loading = true;
  // Skeleton reveal stages after _loading turns false: fading out, then
  // removed (see _revealOverSkeleton).
  bool _skeletonFading = false;
  bool _skeletonDone = false;

  // Longest the skeleton waits on the hero's images before showing the
  // page anyway; anything slower finishes loading in place.
  static const _maxPreloadWait = Duration(seconds: 4);

  @override
  void dispose() {
    _scrollController.dispose();
    _logoShade.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    final cached = _cache[_mode];
    if (cached != null && _ready.contains(_mode)) {
      _take(cached);
      _loading = false;
      _skeletonDone = true;
      // After this frame: opened straight from the mode picker, the tab bar
      // (which listens) is being built in this one.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        MovieHomeScreen.revealed.value = true;
        if (mounted) _prefetchFirst();
      });
    } else {
      _loadData();
    }
  }

  void _take(_HomeData data) {
    _trendingMovies = data.trending;
    _topRatedMovies = data.topRated;
    _newSeries = data.newSeries;
    _films = data.films;
    _heroMovies = data.heroes;
    _heroStandIns = data.standIns;
  }

  /// [mode]'s lists, and its slideshow's titles. Kept for the session,
  /// unless they couldn't be loaded (offline): tried again next time.
  static Future<_HomeData> _load(AppMode mode) =>
      _loads[mode] ??= _fetch(mode).then((data) {
        if (data.trending.isNotEmpty) _cache[mode] = data;
        return data;
      }).whenComplete(() {
        _loads.remove(mode);
      });

  static Future<_HomeData> _fetch(AppMode mode) async {
    final tmdb = TMDBService();
    final List<Movie> trending;
    final List<Movie> topRated;
    var newSeries = const <Movie>[];
    var films = const <Movie>[];
    if (mode == AppMode.anime) {
      final lists = await Future.wait([
        tmdb.popularAnimeSeries(),
        tmdb.topRatedAnimeSeries(),
        tmdb.newAnimeSeries(),
        tmdb.popularAnimeFilms(),
      ]);
      trending = lists[0];
      topRated = lists[1];
      newSeries = lists[2];
      films = lists[3];
    } else {
      // Anime is Ramen's, where there's Ramen.
      final lists = await Future.wait([tmdb.getTrending(), tmdb.topRated()]);
      List<Movie> here(List<Movie> list) => list
          .where((m) => AppModeService.belongsIn(mode, isAnime: m.isAnime))
          .toList();
      trending = here(lists[0]);
      topRated = here(lists[1]).take(_topRatedCount).toList();
    }

    // New seasons' posters, meanwhile, so the row opens with them.
    for (final m in trending) {
      if (m.type == 'tv') SeasonPosters().request(m.id);
    }

    // The hero's slideshow: the top ten with a picture to show, from
    // the top. The first's details (its logo, genres, trailer) before
    // the page shows; the rest's load as it runs (see HeroCarousel).
    final heroes =
        trending.where((m) => m.backdrop != null).take(_heroCount).toList();
    if (heroes.isNotEmpty) {
      try {
        final first =
            await tmdb.getDetails(heroes.first.id, type: heroes.first.type);
        if (first != null) heroes[0] = first;
      } catch (_) {}
    }
    return _HomeData(
      trending: trending,
      topRated: topRated,
      newSeries: newSeries,
      films: films,
      heroes: heroes,
      standIns: await HeroStandIns.load(mode),
    );
  }

  /// See [MovieHomeScreen.preload].
  static Future<void> _preload(BuildContext context, AppMode mode,
      {required bool pictures}) async {
    try {
      final data = _cache[mode] ?? await _load(mode);
      if (!pictures || data.heroes.isEmpty || !context.mounted) return;
      final first = data.heroes.first;
      if (await SlidePictures.instance
              .download(_heroPictures(context, first)) &&
          context.mounted) {
        await _precacheHero(context, first);
        // (Opened meanwhile, the home has chosen its own opening slide.)
        if (_ready.add(mode)) _openings.remove(mode);
      }
    } catch (e) {
      // The home loads it itself when it's opened.
      debugPrint('Home not ready ahead: $e');
    }
  }

  Future<void> _loadData() async {
    try {
      final data = _cache[_mode] ?? await _load(_mode);
      if (!mounted) return;
      // Still behind the skeleton (_loading stays true).
      setState(() => _take(data));

      // Keep the skeleton up until the hero's backdrop and logo are
      // decoded, so the page doesn't appear with an empty black hero that
      // its artwork then pops into.
      if (data.heroes.isNotEmpty) {
        try {
          final opening = await _openingFor(context, data);
          if (!mounted) return;
          await _precacheHero(context, opening ?? data.heroes.first)
              .timeout(_maxPreloadWait);
          if (opening != null) _openings[_mode] = opening;
        } catch (_) {
          // Timed out: show the page regardless.
        }
        _ready.add(_mode);
      }
    } catch (e) {
      print('Error loading home data: $e');
    }
    await _reveal();
    if (mounted) _prefetchFirst();
  }

  /// One of last time's titles to open with, if the first one's pictures
  /// aren't on the device: shown at once, rather than waiting for them.
  static Future<Movie?> _openingFor(BuildContext context, _HomeData data) async {
    final pictures = SlidePictures.instance;
    if (await pictures.onDevice(_heroPictures(context, data.heroes.first))) {
      return null;
    }
    final inShow = {for (final m in data.heroes) m.storageKey};
    for (final m in data.standIns) {
      if (!context.mounted) return null;
      if (inShow.contains(m.storageKey)) continue;
      if (await pictures.onDevice(_heroPictures(context, m))) return m;
    }
    return null;
  }

  static List<String> _heroPictures(BuildContext context, Movie movie) =>
      _isWide(MediaQuery.sizeOf(context).width)
          ? DesktopHomeScreen.heroPictures(context, movie)
          : MovieHeroBanner.pictures(context, movie);

  /// A slide's title is on the device: kept, to fill in another day, and
  /// the first's opens the slideshow from now on.
  void _onHeroDownloaded(Movie movie) {
    HeroStandIns.add(_mode, movie);
    if (movie.storageKey == _heroMovies.firstOrNull?.storageKey) {
      _openings.remove(_mode);
    }
  }

  /// The hero's first title is the likeliest first tap: has its page ready
  /// (once a session).
  void _prefetchFirst() {
    final first = _heroMovies.firstOrNull;
    if (first != null && _prefetched.add(_mode)) {
      DetailsScreen.prefetch(context, first);
    }
  }

  static final Set<AppMode> _prefetched = {};

  /// The wide (desktop) home, or the phone's. On a TV, still the wide one
  /// beside the side column (about 760 of its 1280): the phone's took its
  /// place as the column opened, back at its top, the remote's selection
  /// on a poster lost with it.
  static bool _isWide(double width) => width > (TvDevice.isTv ? 600 : 800);

  static Future<void> _precacheHero(BuildContext context, Movie movie) {
    // Same breakpoint as build(): the desktop hero requests its images at
    // different sizes.
    return _isWide(MediaQuery.sizeOf(context).width)
        ? DesktopHomeScreen.precacheHero(context, movie)
        : MovieHeroBanner.precache(context, movie);
  }

  /// Builds the page under the still-opaque skeleton, gives it a few
  /// frames to settle, then fades the skeleton off it (see
  /// _revealOverSkeleton).
  Future<void> _reveal() async {
    if (!mounted) return;
    setState(() => _loading = false);
    MovieHomeScreen.revealed.value = true;
    await Future.delayed(const Duration(milliseconds: 120));
    if (mounted) setState(() => _skeletonFading = true);
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = _isWide(constraints.maxWidth);
        return Stack(
          fit: StackFit.expand,
          children: [
            if (!_loading)
              // Scoped to SavedMoviesService so Continue Watching (and the
              // desktop panel's historyMovies prop) only refresh when
              // history actually changes, instead of after every single
              // navigation return regardless of whether anything changed.
              ListenableBuilder(
                listenable: Listenable.merge([
                  SavedMoviesService(),
                  FeatureFlagsService().hidePlayback,
                ]),
                builder: (context, _) => _buildContent(context, constraints),
              ),
            if (!_skeletonDone) _revealOverSkeleton(wide: wide),
            // The bottom nav bar is MovieTabShell's, over this.
          ],
        );
      },
    );
  }

  /// Skeleton → page reveal, as on DetailsScreen: once loaded, the page is
  /// built *underneath* the still-opaque skeleton (so its expensive first
  /// frames — layout, uploading the hero images — happen out of sight),
  /// then the skeleton fades off it instead of hard-cutting in one frame.
  Widget _revealOverSkeleton({required bool wide}) {
    return IgnorePointer(
      ignoring: !_loading,
      child: AnimatedOpacity(
        opacity: _skeletonFading ? 0 : 1,
        duration: const Duration(milliseconds: 350),
        curve: Curves.easeOut,
        onEnd: () {
          if (_skeletonFading && mounted) {
            setState(() => _skeletonDone = true);
          }
        },
        child: Scaffold(
          body: wide ? const DesktopSkeletonHome() : const SkeletonHome(),
        ),
      ),
    );
  }

  Widget _buildContent(BuildContext context, BoxConstraints constraints) {
    final hidePlayback = FeatureFlagsService().hidePlayback.value;
    // Each mode's own: anime in Ramen, the rest in Popcorn.
    final history = hidePlayback
        ? const <Movie>[]
        : SavedMoviesService()
            .history
            .where((m) => AppModeService.belongsIn(_mode, isAnime: m.isAnime))
            .toList();
    // The hero shows More Info + Trailer (only on titles with one), or
    // Resume + More Info on a title being watched (see HeroMainButton).
    void onTrailer(Movie movie) => _openTrailer(movie.trailerUrl!);

    if (_isWide(constraints.maxWidth) && _heroMovies.isNotEmpty) {
      return DesktopHomeScreen(
        heroMovies: _heroMovies,
        heroStandIns: _heroStandIns,
        heroOpening: _openings[_mode],
        onHeroDownloaded: _onHeroDownloaded,
        trendingMovies: _trendingMovies,
        historyMovies: history,
        topRatedMovies: _topRatedMovies,
        rankLabel: _rankLabel,
        newSeries: _newSeries,
        films: _films,
        topRatedTitle: _isRamen ? 'Top Rated of All Time' : 'Top Rated',
        ramen: _isRamen,
        onTrailerHero: onTrailer,
        onMovieTap: (movie) => _navigateToDetails(
          movie,
          heroTag: 'desktop_trending_${movie.id}',
        ),
        onHistoryMenu: (movie, rect, onInfo) =>
            _openHistoryMenu(movie, rect, onInfo: onInfo),
      );
    }

    final scaffold = Scaffold(
      extendBodyBehindAppBar: true,
      // No glass bar or top fade: the logo scrolls away with the page
      // (see CustomAppBar.logoScroll).
      appBar: CustomAppBar(
        forceOpacity: 0,
        showActions: false,
        showModeSwitch: false,
        logoScroll: _scrollController,
        logoShade: _logoShade,
        // In line with the rows' titles (24 in).
        titleSpacing: CustomAppBar.homeLogoLeft,
      ),
      body: SingleChildScrollView(
        controller: _scrollController,
        child: Column(
          children: [
            // Hero Banner
            if (_heroMovies.isNotEmpty)
              MovieHeroBanner(
                scrollController: _scrollController,
                logoShade: _logoShade,
                movies: _heroMovies,
                standIns: _heroStandIns,
                opening: _openings[_mode],
                onDownloaded: _onHeroDownloaded,
                onTrailer: onTrailer,
                onResume: (movie) => quickPlay(context, movie),
                onInfo: (movie) =>
                    _navigateToDetails(movie, heroTag: 'hero_${movie.id}'),
              ),

            const SizedBox(height: 20),

            // Continue Watching (History)
            if (history.isNotEmpty)
              _buildSection(
                title: "Continue Watching",
                movies: history,
                heroPrefix: "history",
              ),

            if (history.isNotEmpty)
              const SizedBox(height: 24),

            // Trending Section
            _buildSection(
              title: _isRamen ? "Popular Right Now" : "Trending This Week",
              movies: _trendingMovies,
              heroPrefix: "trending",
            ),

            const SizedBox(height: 24),

            if (_newSeries.isNotEmpty) ...[
              _buildSection(
                title: "New This Season",
                movies: _newSeries,
                heroPrefix: "new",
              ),
              const SizedBox(height: 24),
            ],

            if (_films.isNotEmpty) ...[
              _buildSection(
                title: "Anime Movies",
                movies: _films,
                heroPrefix: "films",
              ),
              const SizedBox(height: 24),
            ],

            // Top Rated Section
            if (_topRatedMovies.isNotEmpty)
              _buildSection(
                title: _isRamen ? "Top Rated of All Time" : "Top Rated",
                movies: _topRatedMovies,
                heroPrefix: "top",
              ),

            SizedBox(height: 110 + MediaQuery.of(context).padding.bottom),
          ],
        ),
      ),
    );

    // FloatingBottomNavBar is added over this (and the skeleton) in build.
    return scaffold;
  }

  Future<void> _navigateToDetails(Movie movie, {String? heroTag}) async {
    // No manual refresh needed on return — _buildContent is wrapped in a
    // ListenableBuilder(SavedMoviesService()), so it already reacts on its
    // own if history actually changed (and skips a rebuild entirely for
    // the common case of just glancing at a title and backing out).
    await Navigator.push(
      context,
      SlidingPageRoute(
        builder: (_) => DetailsScreen(movie: movie, heroTag: heroTag),
      ),
    );
  }

  Future<void> _openTrailer(String url) async {
    final uri = Uri.parse(url);
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  /// A Continue Watching card's menu (see showCardMenu), its poster at
  /// [posterRect]: More Info ([onInfo], as tapping the card) and Remove.
  Future<void> _openHistoryMenu(
    Movie movie,
    Rect posterRect, {
    required VoidCallback onInfo,
  }) {
    return showCardMenu(
      context,
      anchor: posterRect,
      // The card as it looks, play button and all (not live: the menu's
      // copy only shows).
      preview: MoviePoster(
        movie: movie,
        width: posterRect.width,
        height: posterRect.height,
        onPlay: () {},
        seasonPoster: SeasonPoster.watching,
      ),
      actions: [
        CardMenuAction(
          label: 'More Info',
          icon: Icons.info_outline_rounded,
          onSelected: onInfo,
        ),
        CardMenuAction(
          label: 'Remove from Continue Watching',
          icon: Icons.remove_circle_outline_rounded,
          destructive: true,
          onSelected: () => _removeHistory(movie),
        ),
      ],
    );
  }

  /// Takes [movie] off Continue Watching at once, with Undo in a message
  /// for a few seconds: Undo puts it back exactly as it was (progress,
  /// episode, episodes' progress), and sync spreads that as the latest
  /// change.
  Future<void> _removeHistory(Movie movie) async {
    final saved = SavedMoviesService();
    final snapshot = await saved.snapshotHistory(movie.id, type: movie.type);
    // removeFromHistory() calls notifyListeners() itself — the
    // ListenableBuilder(SavedMoviesService()) around _buildContent picks
    // it up without a manual setState here.
    await saved.removeFromHistory(movie.id, type: movie.type);
    if (!mounted) return;
    showAppMessage(
      context,
      'Removed ${movie.title}',
      // On a phone, clear of the floating bottom nav bar.
      aboveNavBar: !navBarAtTop(context),
      duration: const Duration(seconds: 5),
      actionLabel: 'Undo',
      onAction:
          snapshot == null ? null : () => saved.restoreHistory(snapshot),
    );
  }

  Widget _buildSection({
    required String title,
    required List<Movie> movies,
    required String heroPrefix,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
          child: Text(
            title,
            style: const TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.bold,
              color: Colors.white,
            ),
          ),
        ),
        SizedBox(
          height: 220, // Height for poster + title generic
          child: ListView.separated(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            scrollDirection: Axis.horizontal,
            itemCount: movies.length,
            separatorBuilder: (context, index) => const SizedBox(width: 12),
            itemBuilder: (context, index) {
              final movie = movies[index];
              // Check if we have fresher data in history (for progress bar)
              final historyMovie = SavedMoviesService().getMovieFromHistory(
                movie.id,
                type: movie.type,
              );
              final movieDisplay = historyMovie ?? movie;

              final tag = "${heroPrefix}_${movie.id}_$index";
              return MoviePoster(
                movie: movieDisplay,
                showTitle: true,
                heroTag: tag,
                seasonPoster: switch (heroPrefix) {
                  'history' => SeasonPoster.watching,
                  'trending' => SeasonPoster.newest,
                  _ => SeasonPoster.none,
                },
                onTap: () => _navigateToDetails(movieDisplay, heroTag: tag),
                onMenu: heroPrefix == 'history'
                    ? (rect) => _openHistoryMenu(movieDisplay, rect,
                        onInfo: () =>
                            _navigateToDetails(movieDisplay, heroTag: tag))
                    : null,
                // Continue Watching: straight back into it.
                onPlay: heroPrefix == 'history'
                    ? () => quickPlay(context, movieDisplay)
                    : null,
              );
            },
          ),
        ),
      ],
    );
  }
}

/// One mode's loaded home, kept for the session (see _cache).
class _HomeData {
  final List<Movie> trending;
  final List<Movie> topRated;
  final List<Movie> newSeries;
  final List<Movie> films;
  final List<Movie> heroes;

  /// Titles whose slides were on the device earlier.
  final List<Movie> standIns;

  const _HomeData({
    required this.trending,
    required this.topRated,
    required this.newSeries,
    required this.films,
    required this.heroes,
    required this.standIns,
  });
}
