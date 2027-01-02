import 'package:flutter/material.dart';
import '../widgets/glass_blur.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter_animate/flutter_animate.dart';
import '../theme/app_theme.dart';
import '../models/movie.dart';
import '../widgets/movie_poster.dart';
import '../widgets/desktop_details_panel.dart';
import 'quick_play.dart';
import 'details_screen.dart';
import '../widgets/image_precache.dart';
import '../services/saved_movies_service.dart';
import '../services/season_posters.dart';
import '../services/movie_tab_service.dart';
import '../services/tv_device.dart';
import '../widgets/artwork_glow.dart';
import '../widgets/hero_carousel.dart';
import '../widgets/hero_main_button.dart';
import '../widgets/smooth_scroll_controller.dart';
import '../widgets/custom_app_bar.dart' show ScrollsAway;

class DesktopHomeScreen extends StatefulWidget {
  /// The hero slideshow's titles (see HeroCarousel), in order; the first's
  /// details already loaded.
  final List<Movie> heroMovies;

  /// See HeroCarousel.
  final List<Movie> heroStandIns;
  final Movie? heroOpening;
  final void Function(Movie movie)? onHeroDownloaded;
  final List<Movie> trendingMovies;
  final List<Movie> historyMovies;
  final List<Movie> topRatedMovies;
  /// A hero title's Trailer button (only titles with a trailer have one).
  final void Function(Movie movie) onTrailerHero;
  final Function(Movie) onMovieTap;
  /// Opens a Continue Watching card's menu (see showCardMenu): the title,
  /// its poster's rect on screen, and what More Info in it does (as a tap
  /// on the card).
  final void Function(Movie movie, Rect posterRect, VoidCallback onInfo)?
      onHistoryMenu;

  /// The trending row's name ("Trending This Week", Ramen's "Popular
  /// Right Now"). (The hero has no "#3 Trending This Week" line: the
  /// owner took it out, 24 Nov 2026, so the logo sits lower.)
  final String rankLabel;

  /// Ramen's: its rows between the trending and top rated ones (this
  /// season's series, anime films), its own row names, and its logo.
  final List<Movie> newSeries;
  final List<Movie> films;
  final String topRatedTitle;
  final bool ramen;

  const DesktopHomeScreen({
    super.key,
    required this.heroMovies,
    this.heroStandIns = const [],
    this.heroOpening,
    this.onHeroDownloaded,
    required this.trendingMovies,
    required this.historyMovies,
    required this.topRatedMovies,
    required this.onTrailerHero,
    required this.onMovieTap,
    this.onHistoryMenu,
    this.rankLabel = 'Trending This Week',
    this.newSeries = const [],
    this.films = const [],
    this.topRatedTitle = 'Top Rated',
    this.ramen = false,
  });

  // The hero's images and decode sizes, shared by the state's build and
  // precacheHero() so the preload warms exactly what the hero requests.
  static String? _heroBackdropUrlFor(Movie m) =>
      m.backdropHighRes ?? m.backdrop ?? m.posterUrl;
  static String? _heroLogoUrlFor(Movie m) =>
      m.logoForHeight(_heroLogoHeight);
  static const double _heroLogoHeight = 150;
  // Cap the backdrop's decode to the screen width — it fills the whole
  // background, so it'd otherwise decode at the source's native resolution
  // regardless of how big the window actually is.
  static int _heroBackdropCacheWidth(BuildContext context) =>
      (MediaQuery.of(context).size.width *
              MediaQuery.of(context).devicePixelRatio)
          .toInt();

  /// The pictures [movie]'s slide draws (see HeroCarousel).
  static List<String> heroPictures(BuildContext context, Movie movie) =>
      [_heroBackdropUrlFor(movie), _heroLogoUrlFor(movie)]
          .whereType<String>()
          .toList();

  /// Downloads and decodes [movie]'s hero backdrop and logo as the hero
  /// will request them, so they paint on its first frame.
  static Future<void> precacheHero(BuildContext context, Movie movie) {
    final dpr = MediaQuery.devicePixelRatioOf(context);
    return Future.wait([
      precacheNetworkImage(context, _heroBackdropUrlFor(movie),
          cacheWidth: _heroBackdropCacheWidth(context)),
      ArtworkGlow.precache(context, _heroBackdropUrlFor(movie) ?? ''),
      precacheNetworkImage(context, _heroLogoUrlFor(movie),
          cacheHeight: (_heroLogoHeight * dpr).toInt()),
    ]);
  }

  @override
  State<DesktopHomeScreen> createState() => _DesktopHomeScreenState();
}

class _DesktopHomeScreenState extends State<DesktopHomeScreen> {
  // State for Side Panel
  Movie? _selectedMovie;

  final ScrollController _scrollController = SmoothScrollController();

  @override
  void dispose() {
    if (_selectedMovie != null) MovieTabService().panelsOpen.value--;
    _scrollController.dispose();
    super.dispose();
  }

  void _onMovieSelect(Movie movie) {
    // In the side column beside the home, as on a phone (see
    // MovieTabShell); this side panel only where there's no column.
    if (MovieTabService().openInColumn(DetailsScreen(movie: movie))) return;
    if (_selectedMovie == null) MovieTabService().panelsOpen.value++;
    setState(() {
      _selectedMovie = movie;
    });
  }

  void _closeSidePanel() {
    if (_selectedMovie != null) MovieTabService().panelsOpen.value--;
    setState(() {
      _selectedMovie = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final double screenHeight = MediaQuery.of(context).size.height;
    // 95vh, to a whole device pixel: at a fraction its bottom row was half
    // covered by the fade to black, and the picture showed through it as a
    // thin line across the page.
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final double heroHeight = (screenHeight * 0.95 * dpr).floorToDouble() / dpr;

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          ScrollConfiguration(
            behavior: ScrollConfiguration.of(context).copyWith(
              scrollbars: false,
              physics: const BouncingScrollPhysics(),
            ),
            child: SingleChildScrollView(
              controller: _scrollController,
              child: Stack(
                children: [
                  // -----------------------------
                  // 1. Hero Section (95vh)
                  // -----------------------------
                  SizedBox(
                    height: heroHeight,
                    width: double.infinity,
                    child: ClipRect(child: _buildHero(context, heroHeight)),
                  ),

                  // -----------------------------
                  // 2. Lists Section (Overlapping)
                  // -----------------------------
                  // Positioned via top padding inside a Stack rather than
                  // Transform.translate(offset: Offset(0, -150)) on a Column,
                  // which shifted the paint layer up by 150px while leaving
                  // 150px of dead layout space at the bottom of the scroll view.
                  Padding(
                    padding: EdgeInsets.only(
                      top: heroHeight - 150,
                      left: 60,
                      bottom: 24,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (widget.historyMovies.isNotEmpty) ...[
                          _buildSectionList(
                            context,
                            title: "Continue Watching",
                            movies: widget.historyMovies,
                            heroPrefix: "desktop_history",
                            onMenu: widget.onHistoryMenu == null
                                ? null
                                : (movie, rect) => widget.onHistoryMenu!(
                                    movie, rect, () => _onMovieSelect(movie)),
                            posterHeight: 300,
                            posterWidth: 200,
                            onTap: _onMovieSelect,
                            // Straight back into it.
                            onPlay: (movie) => quickPlay(context, movie),
                          ),
                          const SizedBox(height: 40),
                        ],

                        // Trending List
                        _buildSectionList(
                          context,
                          title: widget.rankLabel,
                          movies: widget.trendingMovies,
                          heroPrefix: "desktop_trending",
                          posterHeight: 300,
                          posterWidth: 200,
                          onTap: _onMovieSelect,
                        ),
                        const SizedBox(height: 40),

                        // Ramen's.
                        for (final (title, movies, prefix) in [
                          ('New This Season', widget.newSeries, 'desktop_new'),
                          ('Anime Movies', widget.films, 'desktop_films'),
                        ])
                          if (movies.isNotEmpty) ...[
                            _buildSectionList(
                              context,
                              title: title,
                              movies: movies,
                              heroPrefix: prefix,
                              posterHeight: 300,
                              posterWidth: 200,
                              onTap: _onMovieSelect,
                            ),
                            const SizedBox(height: 40),
                          ],

                        if (widget.topRatedMovies.isNotEmpty)
                          _buildSectionList(
                            context,
                            title: widget.topRatedTitle,
                            movies: widget.topRatedMovies,
                            heroPrefix: "desktop_top_rated",
                            posterHeight: 300,
                            posterWidth: 200,
                            onTap: _onMovieSelect,
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),

          // -----------------------------
          // 3. Top Bar (Fixed)
          // -----------------------------
          Positioned(top: 0, left: 0, right: 0, child: _buildTopBar(context)),

          // -----------------------------
          // 4. Side Panel Overlay
          // -----------------------------
          if (_selectedMovie != null)
            Positioned.fill(
              child: Stack(
                children: [
                  // Darkened background overlay
                  GestureDetector(
                    onTap: _closeSidePanel,
                    child: Container(color: Colors.black.withOpacity(0.6)),
                  ).animate().fadeIn(duration: 200.ms),

                  // Side panel
                  Positioned(
                    top: 0,
                    bottom: 0,
                    right: 0,
                    child: DesktopDetailsPanel(
                      movie: _selectedMovie!,
                      onClose: _closeSidePanel,
                    )
                        .animate()
                        .slideX(
                          begin: 1.0,
                          end: 0.0,
                          duration: 300.ms,
                          curve: Curves.easeOutCubic,
                        )
                        .fadeIn(duration: 200.ms),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  // Where the hero's content ends, from its bottom: clear of the rows
  // that overlap it (from heroHeight - 150), with 30 to spare. The dots
  // sit level with its buttons, its last line, at the other side.
  static const double _heroContentBottom = 180;

  /// The hero: a slideshow of the trending titles (see HeroCarousel), the
  /// dots at the right, level with the buttons at the left.
  Widget _buildHero(BuildContext context, double heroHeight) {
    final contentWidth = MediaQuery.sizeOf(context).width * 0.4;
    return HeroCarousel(
      movies: widget.heroMovies,
      standIns: widget.heroStandIns,
      opening: widget.heroOpening,
      pictures: DesktopHomeScreen.heroPictures,
      onDownloaded: widget.onHeroDownloaded,
      scrollController: _scrollController,
      // Holds still once it's mostly scrolled away, or a title's open in
      // the side panel over it.
      pauseAfterScroll: heroHeight * 0.6,
      paused: _selectedMovie != null,
      precache: DesktopHomeScreen.precacheHero,
      background: _buildBackground,
      content: (context, movie, slide) => Stack(
        children: [
          Positioned(
            left: 60,
            bottom: _heroContentBottom,
            child: SizedBox(
              width: contentWidth,
              child: _buildHeroContent(context, movie, slide),
            ),
          ),
        ],
      ),
      layout: (context, strip, slides, dots) => Stack(
        fit: StackFit.expand,
        children: [
          // The pictures, moving at half the page's speed as it scrolls
          // (parallax), as the phone hero's and the details page's: built
          // once (`child`) behind a RepaintBoundary, so scrolling just
          // moves their layer.
          ListenableBuilder(
            listenable: _scrollController,
            builder: (context, child) => Transform.translate(
              offset: Offset(
                0,
                _scrollController.hasClients
                    ? _scrollController.offset * 0.5
                    : 0,
              ),
              child: child,
            ),
            child: RepaintBoundary(child: strip),
          ).animate().fadeIn(duration: 800.ms),
          // Gradients (stationary with the hero section so the fade to
          // black stays anchored above the poster rows)
          _buildGradients(),
          slides,
          Positioned(
            right: 60,
            bottom: _heroContentBottom,
            height: 50, // the buttons'
            child: Center(child: dots),
          ),
        ],
      ),
    );
  }

  /// A hero slide's picture, as the phone hero's (MovieHeroBanner) and the
  /// details page's: melting into a soft wash of its own colours.
  Widget _buildBackground(BuildContext context, Movie movie) {
    // The desktop hero can render wider than TMDB's w1280 backdrop tier on
    // any 1080p+ display, so this one uses the full-resolution `original`
    // source instead of the standard `backdrop` field everything else uses.
    final image = DesktopHomeScreen._heroBackdropUrlFor(movie);
    if (image == null) return const SizedBox.shrink();
    return Stack(
      fit: StackFit.expand,
      children: [
        Positioned.fill(
          child: ArtworkGlow(url: image),
        ),
        FadingCoverImage(
          url: image,
          cacheWidth: DesktopHomeScreen._heroBackdropCacheWidth(context),
          alignment: Alignment.topCenter,
        ),
      ],
    );
  }

  Widget _buildGradients() {
    // Both gradients stay anchored to the hero's bounds while the image
    // layer beneath them moves with parallax, so the fade to black never
    // slides down behind the poster rows below.
    return const Stack(
      fit: StackFit.expand,
      children: [
        // Lighter from the left, behind the text there (it's centred on
        // the phone, so needs none).
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.centerLeft,
              end: Alignment.centerRight,
              colors: [Color(0x8A000000), Color(0x42000000), Colors.transparent],
              stops: [0.0, 0.35, 0.7],
            ),
          ),
        ),
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Colors.transparent,
                Colors.transparent,
                Color(0x73000000), // 45%
                Color(0xA6000000), // 65%
                Colors.black,
                Colors.black,
              ],
              stops: [0, 0.35, 0.62, 0.82, 0.97, 1],
            ),
          ),
        ),
      ],
    );
  }

  // Just the logo over the page, no bar or fade behind it, scrolling away
  // with the page (as the phone's home's, ScrollsAway).
  Widget _buildTopBar(BuildContext context) {
    return Container(
      // 60 in and 24 down: level with the tab buttons.
      padding: const EdgeInsets.symmetric(horizontal: 60, vertical: 24),
      child: Row(
        children: [
          // Ramen's in its own colours, Popcorn's in cream.
          ScrollsAway(
            scroll: _scrollController,
            child: SvgPicture.asset(
              widget.ramen ? 'assets/ramen-app-logo.svg' : 'assets/logo.svg',
              height: 32,
              colorFilter: widget.ramen
                  ? null
                  : const ColorFilter.mode(
                      AppTheme.primaryColor,
                      BlendMode.srcIn,
                    ),
            ),
          ),
          // The tab buttons sit at the right of this row (see
          // FloatingBottomNavBar), over it.
        ],
      ),
    );
  }

  Widget _buildLogo(BuildContext context, Movie movie) {
    final url = DesktopHomeScreen._heroLogoUrlFor(movie)!;
    const height = DesktopHomeScreen._heroLogoHeight;

    return CachedNetworkImage(
      imageUrl: url,
      height: height,
      memCacheHeight:
          (height * MediaQuery.of(context).devicePixelRatio).toInt(),
      fit: BoxFit.contain,
      alignment: Alignment.centerLeft,
      placeholder: (context, url) => const SizedBox(height: height),
      errorWidget: (context, url, err) => _buildHeroTitle(movie),
    );
  }

  /// A hero slide's logo, lines and buttons. The first slide's make an
  /// entrance; the rest arrive with their slide.
  Widget _buildHeroContent(BuildContext context, Movie movie, HeroSlide slide) {
    final from = slide.entrance ? 0.0 : 1.0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (movie.logoUrl != null)
          _buildLogo(context, movie).animate(value: from).fadeIn().slideX()
        else
          _buildHeroTitle(movie).animate(value: from).fadeIn().slideX(),
        const SizedBox(height: 16),
        // Year, what it is (as the phone hero's line) and rating
        Text(
          [
            '${movie.year}',
            movie.type == 'tv' ? 'TV Show' : 'Movie',
            ...?movie.genres?.take(2),
            if (movie.certification?.isNotEmpty ?? false)
              movie.certification!,
          ].join(' • '),
          style: const TextStyle(
            color: Colors.white70,
            fontSize: 16,
            fontWeight: FontWeight.w500,
            shadows: [
              Shadow(
                color: Colors.black45,
                offset: Offset(0, 2),
                blurRadius: 4,
              ),
            ],
          ),
        ).animate(value: from).fadeIn(delay: 200.ms),
        const SizedBox(height: 16),
        SizedBox(
          width: 600,
          child: Text(
            movie.description,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: Colors.white70,
              fontSize: 16,
              height: 1.5,
            ),
          ),
        ).animate(value: from).fadeIn(delay: 200.ms),
        const SizedBox(height: 32),
        ListenableBuilder(
          listenable: heroResumeChanges,
          builder: (context, _) {
            final resuming = heroResumable(movie);
            return GlassGroup(
                  child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            // The phone hero's buttons (MovieHeroBanner): a white More Info
            // pill — here opening the side details panel — then the round
            // frosted Trailer and Like; on a title being watched, Resume,
            // with More Info in Trailer's place.
            HeroMainButton(
              movie: movie,
              resume: resuming != null,
              // Where a TV remote starts on the home.
              focusNode: slide.primaryFocus,
              autofocus: TvDevice.isTv && slide.entrance,
              onPressed: () => resuming != null
                  ? quickPlay(context, resuming)
                  : _onMovieSelect(movie),
            ),
            if (resuming != null) ...[
              const SizedBox(width: 12),
              GlassActionButton(
                grouped: true,
                onTap: () => _onMovieSelect(movie),
                child: const _HeroButtonLabel(
                  icon: Icon(Icons.info_outline_rounded, color: Colors.white),
                  label: 'More Info',
                ),
              ),
            ] else if (movie.trailerUrl != null) ...[
              const SizedBox(width: 12),
              GlassActionButton(
                grouped: true,
                onTap: () => widget.onTrailerHero(movie),
                child: const _HeroButtonLabel(
                  icon: Icon(Icons.movie_creation_rounded, color: Colors.white),
                  label: 'Trailer',
                ),
              ),
            ],
            const SizedBox(width: 12),
            ListenableBuilder(
              listenable: SavedMoviesService(),
              builder: (context, _) {
                final liked =
                    SavedMoviesService().isFavorite(
                          movie.id,
                          type: movie.type,
                        );
                return GlassActionButton(
                  grouped: true,
                  onTap: () =>
                      SavedMoviesService().toggleFavorite(movie),
                  child: _HeroButtonLabel(
                    icon: Icon(
                      liked
                          ? Icons.favorite_rounded
                          : Icons.favorite_border_rounded,
                      color: liked ? AppTheme.accent : Colors.white,
                    ),
                    label: 'My List',
                  ),
                );
              },
            ),
          ],
            ));
          },
        ).animate(value: from).fadeIn(delay: 400.ms),
      ],
    );
  }

  Widget _buildHeroTitle(Movie movie) {
    return Text(
      movie.title.toUpperCase(),
      style: const TextStyle(
        color: Colors.white,
        fontSize: 64,
        fontWeight: FontWeight.w900,
        height: 0.9,
      ),
    );
  }

  Widget _buildSectionList(
    BuildContext context, {
    required String title,
    required List<Movie> movies,
    required String heroPrefix,
    void Function(Movie movie, Rect posterRect)? onMenu,
    Function(Movie)? onTap,
    Function(Movie)? onPlay,
    double posterHeight = 220,
    double posterWidth = 145,
  }) {
    return _DesktopSectionList(
      title: title,
      movies: movies,
      heroPrefix: heroPrefix,
      onMenu: onMenu,
      onPlay: onPlay,
      onTap: onTap != null ? onTap : (movie) => widget.onMovieTap(movie),
      posterHeight: posterHeight,
      posterWidth: posterWidth,
    );
  }
}

class _DesktopSectionList extends StatefulWidget {
  final String title;
  final List<Movie> movies;
  final String heroPrefix;
  final void Function(Movie movie, Rect posterRect)? onMenu;
  final Function(Movie) onTap;
  final Function(Movie)? onPlay;
  final double posterHeight;
  final double posterWidth;

  const _DesktopSectionList({
    required this.title,
    required this.movies,
    required this.heroPrefix,
    this.onMenu,
    this.onPlay,
    required this.onTap,
    required this.posterHeight,
    required this.posterWidth,
  });

  @override
  State<_DesktopSectionList> createState() => _DesktopSectionListState();
}

class _DesktopSectionListState extends State<_DesktopSectionList> {
  final ScrollController _scrollController = SmoothScrollController();

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          widget.title,
          style: Theme.of(context).textTheme.titleLarge?.copyWith(
                color: Colors.white,
                fontWeight: FontWeight.bold,
              ),
        ).animate().fadeIn(delay: 600.ms),
        const SizedBox(height: 32),
        SizedBox(
          height: widget.posterHeight + 60,
          child: Stack(
            children: [
              RawScrollbar(
                controller: _scrollController,
                thumbColor: Colors.grey[800],
                radius: const Radius.circular(6),
                thickness: 12, // Increased thickness
                thumbVisibility: true,
                trackVisibility: true,
                trackColor: Colors.black45,
                trackBorderColor: Colors.transparent,
                padding: const EdgeInsets.only(left: 0, right: 0, bottom: 0),
                child: ListView.separated(
                  controller: _scrollController,
                  padding: const EdgeInsets.fromLTRB(0, 0, 0, 16),
                  scrollDirection: Axis.horizontal,
                  clipBehavior: Clip.none,
                  itemCount: widget.movies.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 16),
                  itemBuilder: (context, index) {
                    final movie = widget.movies[index];
                    return MoviePoster(
                      movie: movie,
                      showTitle: true,
                      heroTag: '${widget.heroPrefix}_${movie.id}',
                      seasonPoster: switch (widget.heroPrefix) {
                        'desktop_history' => SeasonPoster.watching,
                        'desktop_trending' => SeasonPoster.newest,
                        _ => SeasonPoster.none,
                      },
                      onTap: () => widget.onTap(movie),
                      onMenu: widget.onMenu != null
                          ? (rect) => widget.onMenu!(movie, rect)
                          : null,
                      onPlay: widget.onPlay != null
                          ? () => widget.onPlay!(movie)
                          : null,
                      width: widget.posterWidth,
                      height: widget.posterHeight,
                    );
                  },
                ),
              ),
              Positioned(
                bottom: 0,
                left: 0,
                right: 0,
                height: 14,
                child: MouseRegion(
                  cursor: SystemMouseCursors.click,
                  hitTestBehavior: HitTestBehavior.translucent,
                  child: const SizedBox.expand(),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// A hero button's icon and name: the phone hero's round Trailer and Like
/// buttons are icon-only for room, but here there's room for the name.
class _HeroButtonLabel extends StatelessWidget {
  final Widget icon;
  final String label;

  const _HeroButtonLabel({required this.icon, required this.label});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          icon,
          const SizedBox(width: 8),
          Text(
            label,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 16,
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
      ),
    );
  }
}
