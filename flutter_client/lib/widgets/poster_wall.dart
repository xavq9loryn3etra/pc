import 'package:flutter/material.dart';

import '../services/app_mode_service.dart';

/// The straight (owner, 2 Dec 2026: no tilt), endlessly scrolling wall of movie and anime artwork (book /
/// album too, when those modes are on)
/// behind the welcome screen and the app-wide status screens (update,
/// maintenance, offline). Uses bundled assets, so it renders instantly and
/// works without a connection.
class PosterWall extends StatelessWidget {
  /// The artwork's size against the usual (1). Smaller on a phone's welcome
  /// screen, so more of it shows through the logo cut out of the frost.
  final double scale;

  /// How far down the wall (0 top, 1 bottom) its middle row of movies runs:
  /// through the welcome screen's logo, wherever that sits. With movies
  /// and anime ([twoKinds]), their two rows are centred on it instead: the
  /// movie row just above, the anime row just below.
  final double focus;

  const PosterWall({super.key, this.scale = 1.0, this.focus = 0.5});

  /// Rows of movies and anime in turn: where anime is Ramen's
  /// (AppModeService.splitsAnime) and Books and Music are off.
  static bool get twoKinds =>
      AppModeService.splitsAnime && !AppModeService.booksAndMusic;

  /// A row's full height, its gap included, at [scale] 1: what sizes the
  /// wall to fit two rows in the welcome screen's logo (FrostedLogoLayout).
  static const double rowExtent = 155.0 + 8;

  static const _movieAssets = [
    'assets/welcome/movies/movie_1.jpg',
    'assets/welcome/movies/movie_2.jpg',
    'assets/welcome/movies/movie_3.jpg',
    'assets/welcome/movies/movie_4.jpg',
    'assets/welcome/movies/movie_5.jpg',
    'assets/welcome/movies/movie_6.jpg',
    'assets/welcome/movies/movie_7.jpg',
    'assets/welcome/movies/movie_8.jpg',
  ];

  static const _musicAssets = [
    'assets/welcome/music/music_1.jpg',
    'assets/welcome/music/music_2.jpg',
    'assets/welcome/music/music_3.jpg',
    'assets/welcome/music/music_4.jpg',
    'assets/welcome/music/music_5.jpg',
    'assets/welcome/music/music_6.jpg',
    'assets/welcome/music/music_7.jpg',
    'assets/welcome/music/music_8.jpg',
  ];

  static const _bookAssets = [
    'assets/welcome/books/book_1.jpg',
    'assets/welcome/books/book_2.jpg',
    'assets/welcome/books/book_3.jpg',
    'assets/welcome/books/book_4.jpg',
    'assets/welcome/books/book_5.jpg',
    'assets/welcome/books/book_6.jpg',
    'assets/welcome/books/book_7.jpg',
    'assets/welcome/books/book_8.jpg',
  ];

  // At least this many rows; more when smaller artwork or a taller screen
  // needs them to fill it.
  static const _minRows = 6;

  static const _animeAssets = [
    'assets/welcome/anime/anime_1.jpg',
    'assets/welcome/anime/anime_2.jpg',
    'assets/welcome/anime/anime_3.jpg',
    'assets/welcome/anime/anime_4.jpg',
    'assets/welcome/anime/anime_5.jpg',
    'assets/welcome/anime/anime_6.jpg',
    'assets/welcome/anime/anime_7.jpg',
    'assets/welcome/anime/anime_8.jpg',
  ];

  static const _books = 0, _music = 1, _movies = 2, _anime = 3;

  /// Each row's artwork, counted from the middle row ([middle]), which is
  /// movies: movies and anime in turn ([twoKinds]); books, music and
  /// movies in turn when those modes are on; else (a TV) every row movies.
  static int _kindOf(int rowIndex, int middle) {
    if (twoKinds) return (rowIndex - middle).isEven ? _movies : _anime;
    return AppModeService.booksAndMusic && AppModeService.canSwitchMode
        ? ((rowIndex - middle + _movies) % 3 + 3) % 3
        : _movies;
  }

  /// Decodes the wall's artwork as it'll be drawn at [scale], so a page
  /// with it is whole on its first frame.
  static Future<void> precache(BuildContext context, double scale) {
    final height =
        (155.0 * scale * MediaQuery.devicePixelRatioOf(context)).round();
    return Future.wait([
      for (final asset in [
        ..._movieAssets,
        if (twoKinds) ..._animeAssets,
        if (!twoKinds && AppModeService.booksAndMusic) ..._bookAssets,
      ])
        precacheImage(
          ResizeImage.resizeIfNeeded(null, height, AssetImage(asset)),
          context,
          onError: (_, __) {},
        ),
    ]);
  }

  double _rowHeight(int kind) => ((kind == _music ? 135.0 : 155.0) + 8) * scale;

  Widget _buildRow(int rowIndex, int kind) {
    final assets = switch (kind) {
      _books => _bookAssets,
      _music => _musicAssets,
      _anime => _animeAssets,
      _ => _movieAssets,
    };
    final isMusic = kind == _music;
    final scrollRight = rowIndex.isEven;
    // Repeats every six rows, so extra rows don't get ever faster.
    final speed = 1.0 + ((rowIndex % _minRows) * 0.15);

    // Music uses 1:1 square aspect ratio; movies and books use ~2:3 portrait
    final double itemWidth = (isMusic ? 135.0 : 105.0) * scale;
    final double itemHeight = (isMusic ? 135.0 : 155.0) * scale;

    return _ScrollingRow(
      imageAssets: assets,
      scrollRight: scrollRight,
      speed: speed,
      itemWidth: itemWidth,
      itemHeight: itemHeight,
      gap: 8 * scale,
      radius: 12 * scale,
    );
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, constraints) {
      final height =
          constraints.maxHeight.isFinite ? constraints.maxHeight : 800.0;
      // How far the middle row is moved off the wall's centre to sit at
      // [focus]; the wall needs that many more rows above or below.
      // With movies and anime, the middle (movie) row half a row above it,
      // the anime row below it half a row under.
      final shift =
          (focus - 0.5) * height - (twoKinds ? rowExtent * scale / 2 : 0);
      // Rows average (155 + 135 + 155) / 3 tall, plus their gap; a couple
      // more than fit. An odd count, so there's a middle row.
      final averageRow = (445 / 3 + 8) * scale;
      var rows = ((height + 2 * shift.abs()) / averageRow).ceil() + 2;
      rows = rows.clamp(_minRows, 60);
      if (rows.isEven) rows++;
      final middle = rows ~/ 2;

      // The column is centred, but its rows above and below the middle
      // aren't quite the same height: where that leaves the middle row's
      // centre, against the column's.
      var above = 0.0, below = 0.0;
      for (var i = 0; i < rows; i++) {
        final h = _rowHeight(_kindOf(i, middle));
        if (i < middle) above += h;
        if (i > middle) below += h;
      }
      final offset = shift - (above - below) / 2;

      // The rows scroll every frame; the boundary keeps that repaint to the
      // wall, instead of also repainting the text and buttons over it.
      return RepaintBoundary(
        child: ClipRect(
          child: OverflowBox(
            maxHeight: double.infinity,
            alignment: Alignment.center,
            child: Transform.translate(
              offset: Offset(0, offset),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: List.generate(rows, (i) {
                  return Padding(
                    padding: EdgeInsets.symmetric(vertical: 4 * scale),
                    child: _buildRow(i, _kindOf(i, middle)),
                  );
                }),
              ),
            ),
          ),
        ),
      );
    });
  }
}

class _ScrollingRow extends StatefulWidget {
  final List<String> imageAssets;
  final bool scrollRight;
  final double speed;
  final double itemWidth;
  final double itemHeight;
  final double gap;
  final double radius;

  const _ScrollingRow({
    required this.imageAssets,
    required this.scrollRight,
    required this.speed,
    required this.itemWidth,
    required this.itemHeight,
    required this.gap,
    required this.radius,
  });

  @override
  State<_ScrollingRow> createState() => _ScrollingRowState();
}

class _ScrollingRowState extends State<_ScrollingRow>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;

  @override
  void initState() {
    super.initState();
    final durationMs = (85000 / widget.speed).round();
    _controller = AnimationController(
      vsync: this,
      duration: Duration(milliseconds: durationMs),
    );
  }

  // The page's slide-in, if it's still coming in.
  Animation<double>? _routeAnimation;

  // Another page sliding over this one's: still from then until it's gone
  // again. The Settings card's wall, moving and blurring under the update's
  // page, slowed that page's slide (owner, 1 Jan 2027).
  Animation<double>? _cover;
  bool get _covered => _cover != null && !_cover!.isDismissed;

  void _onCover(AnimationStatus status) {
    if (!mounted) return;
    if (_covered) {
      _controller.stop();
    } else if (_routeAnimation == null && !_controller.isAnimating) {
      _controller.repeat();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final cover = ModalRoute.of(context)?.secondaryAnimation;
    if (!identical(cover, _cover)) {
      _cover?.removeStatusListener(_onCover);
      _cover = cover?..addStatusListener(_onCover);
    }
    if (_controller.isAnimating || _covered) return;
    // Still for as long as its page slides in, then moving: moving all
    // the way in, it stuttered the small update's page opening on the S25
    // (owner, 2 Dec 2026). Already in (Settings' card, the start screen):
    // moving at once.
    final animation = ModalRoute.of(context)?.animation;
    _routeAnimation?.removeStatusListener(_onRoute);
    if (animation == null || animation.isCompleted) {
      _routeAnimation = null;
      _controller.repeat();
    } else {
      _routeAnimation = animation..addStatusListener(_onRoute);
    }
  }

  void _onRoute(AnimationStatus status) {
    if (status != AnimationStatus.completed || !mounted) return;
    _routeAnimation?.removeStatusListener(_onRoute);
    _routeAnimation = null;
    if (!_controller.isAnimating && !_covered) _controller.repeat();
  }

  @override
  void dispose() {
    _cover?.removeStatusListener(_onCover);
    _routeAnimation?.removeStatusListener(_onRoute);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.imageAssets.isEmpty) return const SizedBox.shrink();

    // itemWidth + its horizontal margin
    final double totalItemWidth = widget.itemWidth + widget.gap;
    final double setWidth = totalItemWidth * widget.imageAssets.length;

    // A set slides by, and the screen's width behind it must be covered all
    // along: two sets on a phone (three were built, a third of them never
    // seen), three or four on a wide window.
    return LayoutBuilder(builder: (context, constraints) {
      final width = constraints.maxWidth.isFinite
          ? constraints.maxWidth
          : MediaQuery.sizeOf(context).width;
      final sets = (width / setWidth).ceil() + 1;
      return SizedBox(
      height: widget.itemHeight,
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, child) {
          double offset = _controller.value * setWidth;

          if (widget.scrollRight) {
            offset = offset - setWidth;
          } else {
            offset = -offset;
          }

          return Transform.translate(
            offset: Offset(offset, 0),
            child: child,
          );
        },
        child: OverflowBox(
          maxWidth: double.infinity,
          alignment: Alignment.centerLeft,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var i = 0; i < sets; i++) ..._buildItems(),
            ],
          ),
        ),
      ),
      );
    });
  }

  List<Widget> _buildItems() {
    return widget.imageAssets.map((assetPath) {
      return Container(
        width: widget.itemWidth,
        height: widget.itemHeight,
        margin: EdgeInsets.symmetric(horizontal: widget.gap / 2),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(widget.radius),
          child: Image.asset(
            assetPath,
            fit: BoxFit.cover,
            // Decoded at the size it's shown, not its own: two dozen at
            // full size at once pushed the app's posters out of memory.
            cacheHeight:
                (widget.itemHeight * MediaQuery.devicePixelRatioOf(context))
                    .round(),
            filterQuality: FilterQuality.medium,
            errorBuilder: (_, __, ___) => Container(
              color: Colors.grey[850],
              child: const Icon(Icons.broken_image_rounded, color: Colors.grey),
            ),
          ),
        ),
      );
    }).toList();
  }
}
