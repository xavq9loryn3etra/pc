import 'dart:math' as math;

import '../services/quick_play_state.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shimmer/shimmer.dart';
import '../models/movie.dart';
import '../theme/app_theme.dart';
import '../services/saved_movies_service.dart';
import '../services/season_posters.dart';
import '../services/feature_flags_service.dart';
import 'artwork_glow.dart';
import 'card_menu.dart';
import 'episode_card.dart';
import 'picture_brightness.dart';
import 'tv_focus.dart';
import '../services/tv_device.dart';
import '../services/window_full_screen.dart';
import '../screens/details_screen.dart';

/// What a watched title's poster melts into: its blurred copy, darkened
/// more where the poster is pale at the bottom, so the light label and bar
/// on it are always seen (a pale Mentalist poster hid them: owner, 1 Jan
/// 2027).
class _BlurredStrip extends StatefulWidget {
  final String? image;

  /// How far down the poster (0 to 1) it starts to show on its own.
  final double from;

  const _BlurredStrip({required this.image, required this.from});

  @override
  State<_BlurredStrip> createState() => _BlurredStripState();
}

class _BlurredStripState extends State<_BlurredStrip> {
  // Kept for the run, so a card seen before is right from its first frame.
  static final _dims = <String, double>{};

  @override
  void initState() {
    super.initState();
    _read();
  }

  @override
  void didUpdateWidget(_BlurredStrip old) {
    super.didUpdateWidget(old);
    if (old.image != widget.image) _read();
  }

  Future<void> _read() async {
    final image = widget.image;
    if (image == null || _dims.containsKey(image)) return;
    // The very copy EpisodeBackdrop draws.
    final brightness = await PictureBrightness.of(ResizeImage.resizeIfNeeded(
        EpisodeBackdrop.cacheWidth, null, CachedNetworkImageProvider(image)));
    if (brightness == null) return;
    const box = Size(2, 3);
    _dims[image] = MoviePoster.stripDim(brightness.brightestIn(
        Rect.fromLTRB(0, box.height * widget.from, box.width, box.height),
        box,
        Alignment.center));
    if (mounted && image == widget.image) setState(() {});
  }

  @override
  Widget build(BuildContext context) => EpisodeBackdrop(
      image: widget.image, dim: _dims[widget.image] ?? MoviePoster.stripDim(0));
}

class MoviePoster extends StatefulWidget {
  final Movie movie;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  /// Opens the card's menu (see showCardMenu), given the poster's rect on
  /// screen: on a long press on a phone or tablet, a right-click on a
  /// computer (whose long press does nothing then). Never on a TV, whose
  /// remote has the card's own buttons instead.
  final void Function(Rect posterRect)? onMenu;

  /// Plays it at once, from where it was left (Continue Watching). Given,
  /// a part-way watched title has a round play button at the start of its
  /// progress bar for it; the rest of the poster still opens its page.
  final VoidCallback? onPlay;
  final double width;
  final double height;
  final String? heroTag;
  final bool showTitle;

  /// Which of a series' posters: its main one unless said.
  final SeasonPoster seasonPoster;

  /// How much the strip under the label and bar is darkened (0 to 1), its
  /// poster this bright there: as ever, unless it would still be too pale
  /// for them.
  static double stripDim(double brightness) =>
      brightness <= 0 ? 0.45 : math.max(0.45, 1 - 0.25 / brightness);

  const MoviePoster({
    super.key,
    required this.movie,
    this.onTap,
    this.onLongPress,
    this.onMenu,
    this.onPlay,
    this.width = 120,
    this.height = 180,
    this.showTitle = false,
    this.heroTag,
    this.seasonPoster = SeasonPoster.none,
  });

  @override
  State<MoviePoster> createState() => _MoviePosterState();
}

class _MoviePosterState extends State<MoviePoster> {
  // The play button's circle, and the target round it a finger can hit.
  static const double _playSize = 28;
  static const double _barHeight = 3;
  static const double _badgeGap = 6;
  static const double _playTarget = 44;

  // Under the mouse: only the poster's zoom listens (see _zoomed), not the
  // whole card rebuilt on every hover.
  final ValueNotifier<bool> _hovered = ValueNotifier(false);

  // The poster's picture, for where its menu opens (see onMenu).
  final GlobalKey _posterKey = GlobalKey();

  // The season's poster shown in the main one's place (see
  // MoviePoster.seasonPoster), and the one being loaded to be.
  String? _seasonUrl;
  String? _seasonLoading;

  bool get _bySeason =>
      widget.seasonPoster != SeasonPoster.none && widget.movie.type == 'tv';

  @override
  void initState() {
    super.initState();
    SeasonPosters().addListener(_updateSeasonPoster);
    _seasonUrl = _wantedSeasonUrl();
  }

  @override
  void didUpdateWidget(MoviePoster old) {
    super.didUpdateWidget(old);
    if (old.movie.storageKey != widget.movie.storageKey) {
      // Another title's card now.
      _seasonLoading = null;
      _seasonUrl = _wantedSeasonUrl();
    } else {
      _updateSeasonPoster();
    }
  }

  String? _wantedSeasonUrl() {
    if (!_bySeason) return null;
    final posters = SeasonPosters()..request(widget.movie.id);
    return posters.of(widget.movie.id, widget.seasonPoster,
        season: widget.movie.currentSeason);
  }

  /// Puts the poster it should have in place, once it's loaded: the one
  /// before stays till then, and for good if it won't load.
  void _updateSeasonPoster() {
    if (!_bySeason && _seasonUrl == null) return;
    final wanted = _wantedSeasonUrl();
    if (wanted == _seasonUrl) {
      _seasonLoading = null;
      return;
    }
    if (wanted == null) {
      _seasonLoading = null;
      // (After this frame: didUpdateWidget calls it too.)
      _seasonUrl = null;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() {});
      });
      WidgetsBinding.instance.scheduleFrame();
      return;
    }
    if (wanted == _seasonLoading) return;
    _seasonLoading = wanted;
    var loaded = true;
    precacheImage(
      ResizeImage.resizeIfNeeded(
        null,
        widget.height == double.infinity
            ? null
            : _decodeHeight(
                widget.height, MediaQuery.devicePixelRatioOf(context)),
        CachedNetworkImageProvider(wanted),
      ),
      context,
      onError: (_, __) => loaded = false,
    ).then((_) {
      if (!mounted || _seasonLoading != wanted) return;
      _seasonLoading = null;
      if (loaded) setState(() => _seasonUrl = wanted);
    });
  }

  // Decoded at the size it's drawn, with a little to spare for growing when
  // selected (a TV).
  static int _decodeHeight(double drawn, double dpr) =>
      (drawn * dpr * 1.15).ceil().clamp(64, 2400);

  Future<void> _openMenu() async {
    final onMenu = widget.onMenu;
    final poster = _posterKey.currentContext;
    if (onMenu == null || poster == null) return;
    var rect = globalRectOf(poster);
    if (rect == null) return;
    // Partly off the bottom or top of the screen (a wide window's
    // Continue Watching row starts below the fold): scrolled fully into
    // view first, so its lifted copy isn't cut off at the edge.
    final height = MediaQuery.sizeOf(context).height;
    if (rect.bottom > height || rect.top < 0) {
      await Scrollable.ensureVisible(
        poster,
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
        alignmentPolicy: rect.bottom > height
            ? ScrollPositionAlignmentPolicy.keepVisibleAtEnd
            : ScrollPositionAlignmentPolicy.keepVisibleAtStart,
      );
      if (!mounted || !poster.mounted) return;
      rect = globalRectOf(poster);
      if (rect == null) return;
    }
    // Not left grown under the mouse beneath the menu's lifted copy.
    _hovered.value = false;
    onMenu(rect);
  }

  /// The long press: the menu's on a phone or tablet (with a tap of the
  /// phone's haptics, as a lifted card has on an iPhone), not on a
  /// computer — a right-click there — nor a TV.
  VoidCallback? get _longPress {
    if (widget.onMenu == null) return widget.onLongPress;
    if (TvDevice.isTv || _onComputer) return null;
    return () {
      HapticFeedback.mediumImpact();
      _openMenu();
    };
  }

  /// A computer's (as isComputer, but asked each time: tests set the
  /// platform).
  static bool get _onComputer =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.windows ||
          defaultTargetPlatform == TargetPlatform.macOS ||
          defaultTargetPlatform == TargetPlatform.linux ||
          WindowFullScreen.isMac);

  /// A right-click (or a two-finger click on an iPad's trackpad): the menu,
  /// anywhere but on a TV.
  VoidCallback? get _secondaryTap =>
      widget.onMenu == null || TvDevice.isTv ? null : _openMenu;

  @override
  void dispose() {
    SeasonPosters().removeListener(_updateSeasonPoster);
    _hovered.dispose();
    super.dispose();
  }

  /// The poster, a touch larger under the mouse: just the picture (the
  /// title stays still — text redrawn at every in-between size shimmered),
  /// drawn once and that zoomed (filterQuality) rather than redrawn each
  /// frame, easing out softly.
  Widget _zoomed(Widget poster) => ValueListenableBuilder<bool>(
        valueListenable: _hovered,
        builder: (context, hovered, child) => AnimatedScale(
          scale: hovered ? 1.03 : 1.0,
          duration: const Duration(milliseconds: 260),
          curve: Curves.easeOutCubic,
          filterQuality: FilterQuality.medium,
          child: child,
        ),
        child: RepaintBoundary(child: poster),
      );

  // A finger touching the poster usually means it's about to be opened:
  // its page starts loading now, the moment before the tap lands.
  void _prefetchDetails(TapDownDetails _) {
    if (widget.onTap != null) DetailsScreen.prefetch(context, widget.movie);
  }

  @override
  Widget build(BuildContext context) {
    // Measured here, outside the Hero: a poster flying back from a title
    // page is laid out at a new size every frame, and its decode size (see
    // decodeHeightFor) must not change with it.
    Widget imageContent = LayoutBuilder(builder: (context, constraints) {
      final drawnHeight = widget.height != double.infinity
          ? widget.height
          : constraints.maxHeight.isFinite
              ? constraints.maxHeight
              : 400.0;
      return Hero(
        tag: widget.heroTag ?? 'movie_${widget.movie.id}_${hashCode}',
        child: Container(
          width:
              widget.width == double.infinity ? double.infinity : widget.width,
          height: widget.height == double.infinity
              ? double.infinity
              : widget.height,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            boxShadow: const [
              BoxShadow(
                color: Colors.black45,
                blurRadius: 8,
                offset: Offset(0, 4),
              ),
            ],
          ),
          clipBehavior: Clip.antiAlias,
          child: ListenableBuilder(
            listenable: Listenable.merge([
              SavedMoviesService(),
              FeatureFlagsService().hidePlayback,
            ]),
            builder: (context, _) {
              final hidePlayback = FeatureFlagsService().hidePlayback.value;
              final historyMovie = hidePlayback
                  ? null
                  : SavedMoviesService().getMovieFromHistory(widget.movie.id,
                      type: widget.movie.type);
              final progress = hidePlayback
                  ? null
                  : historyMovie?.progress ?? widget.movie.progress;
              final currentSeason = hidePlayback
                  ? null
                  : historyMovie?.currentSeason ?? widget.movie.currentSeason;
              final currentEpisode = hidePlayback
                  ? null
                  : historyMovie?.currentEpisode ?? widget.movie.currentEpisode;
              // In Continue Watching (a play button: onPlay), the bar shows
              // empty too: a series moved on to its next episode, not yet
              // started (owner, 3 Dec 2026: it had neither the bar nor the
              // play button, nor on a TV the "i").
              final continuing = widget.onPlay != null && !hidePlayback;
              final hasProgress =
                  continuing || (progress != null && progress > 0);
              // Not watched (95%, as an episode card): the play button (see
              // onPlay).
              final resumable = continuing && (progress ?? 0) < 0.95;
              // On a TV, an info button before it: the remote's selection
              // lands on the buttons inside a card rather than the card
              // itself (see TvTraversalPolicy), so without one OK could only
              // play it, never open its page.
              final tvInfo = TvDevice.isTv && resumable && widget.onTap != null;
              // Where the play button's circle starts, from the card's edge.
              final playLeft = tvInfo ? 8 + _playSize + 8 : 8.0;
              final lineHeight =
                  MediaQuery.textScalerOf(context).scale(11) * 1.2;
              final showBadge = widget.movie.type == 'tv' &&
                  currentSeason != null &&
                  currentEpisode != null;
              // With play buttons (Continue Watching), the label goes above
              // the bar, not after it: beside the button, "S12 · E24" left
              // the bar a third of its length, and a long anime's label a
              // seventh (owner, 1 Jan 2027).
              final stacked = widget.onPlay != null && showBadge && hasProgress;
              // There, the bar (with its label) is centred on the button's
              // line, and the two never stand taller than the button (owner,
              // 1 Jan 2027).
              final rowHeight =
                  widget.onPlay != null ? _playSize : lineHeight;
              final bar = Container(
                height: _barHeight,
                decoration: BoxDecoration(
                  color: Colors.white24,
                  borderRadius: BorderRadius.circular(2),
                ),
                alignment: Alignment.centerLeft,
                child: FractionallySizedBox(
                  widthFactor: (progress ?? 0).clamp(0.0, 1.0),
                  child: Container(
                    decoration: BoxDecoration(
                      color: AppTheme.accent,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
              );
              final badge = Text(
                'S$currentSeason · E$currentEpisode',
                maxLines: 1,
                textScaler: stacked
                    ? MediaQuery.textScalerOf(context)
                        .clamp(maxScaleFactor: 1.9)
                    : null,
                style: TextStyle(
                  fontSize: 11,
                  // Stacked, its box is just the capitals' height (0.7 in
                  // Outfit), so the two look centred on the button.
                  height: stacked ? 0.7 : 1.2,
                  leadingDistribution: TextLeadingDistribution.even,
                  fontWeight: FontWeight.w500,
                  color: Colors.white60,
                ),
              );

              final posterUrl = _seasonUrl ?? widget.movie.posterUrl;
              final hasPoster = posterUrl != null && posterUrl.isNotEmpty;
              final isSvg =
                  hasPoster && posterUrl.toLowerCase().endsWith('.svg');
              // Decoded at the size it's drawn (a grid's posters: measured,
              // see below), with a little to spare for growing when selected
              // (a TV) — not a fixed 400 tall and half again, several times
              // the memory of each poster on a phone's grid.
              final dpr = MediaQuery.of(context).devicePixelRatio;
              int decodeHeightFor(double drawn) => _decodeHeight(drawn, dpr);
              final Widget image = !hasPoster
                  ? Container(
                      color: Colors.grey[900],
                      child: const Center(
                        child: Icon(Icons.movie_rounded, color: Colors.white24),
                      ),
                    )
                  : isSvg
                      ? SvgPicture.network(
                          posterUrl,
                          fit: BoxFit.cover,
                          alignment: Alignment.topCenter,
                          placeholderBuilder: (context) => Shimmer.fromColors(
                            baseColor: Colors.grey[900]!,
                            highlightColor: Colors.grey[800]!,
                            child: Container(color: Colors.black),
                          ),
                        )
                      : CachedNetworkImage(
                          imageUrl: posterUrl,
                          fit: BoxFit.cover,
                          alignment: Alignment.topCenter,
                          memCacheHeight: decodeHeightFor(drawnHeight),
                          placeholder: (context, url) => Shimmer.fromColors(
                            baseColor: Colors.grey[900]!,
                            highlightColor: Colors.grey[800]!,
                            child: Container(color: Colors.black),
                          ),
                          errorWidget: (context, url, error) => Container(
                            color: Colors.grey[900],
                            child: const Center(
                              child: Icon(
                                Icons.broken_image_rounded,
                                color: Colors.white24,
                              ),
                            ),
                          ),
                        );

              if (!showBadge && !hasProgress) return image;

              // Where the poster has faded out: with a play button, just
              // above it, so none of its lettering shows behind the label
              // and the bar (owner, 1 Jan 2027).
              final fadeTo = widget.onPlay == null
                  ? 0.88
                  : math.min(0.88, 1 - (8 + _playSize + 2) / drawnHeight);
              final fadeFrom = math.max(0.0, fadeTo - 0.2);

              // Watch history, in the episode cards' style (see EpisodeCard):
              // the poster melts at the bottom into a blurred, darkened copy
              // of itself, with the progress bar and "S1 · E3" on it.
              return Stack(
                fit: StackFit.expand,
                children: [
                  _BlurredStrip(
                    image: hasPoster && !isSvg ? posterUrl : null,
                    from: fadeTo,
                  ),
                  if (hasPoster && !isSvg)
                    // Faded as it's drawn, not with a ShaderMask: that drew
                    // each card to a layer of its own on every frame — some
                    // four at once in Continue Watching, still drawn under a
                    // details page as it slides in, where they cost a Galaxy
                    // S25 Ultra frames.
                    FadingCoverImage(
                      url: posterUrl,
                      cacheHeight: decodeHeightFor(drawnHeight),
                      alignment: Alignment.topCenter,
                      fadeFrom: fadeFrom,
                      fadeTo: fadeTo,
                    )
                  else
                    ShaderMask(
                      blendMode: BlendMode.dstIn,
                      shaderCallback: (rect) => LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: const [
                          Colors.white,
                          Colors.white,
                          Colors.transparent
                        ],
                        stops: [0, fadeFrom, fadeTo],
                      ).createShader(rect),
                      child: image,
                    ),
                  Positioned(
                    left: 8,
                    right: 8,
                    // One text line high whether or not there's an "S1 · E3"
                    // in it, so the bar sits at the same height on movie and
                    // show cards side by side — or the play button's height,
                    // 8px in from the edge, as the bar is.
                    bottom: 8,
                    height: rowHeight,
                    child: Row(
                      children: [
                        // Room for the play button (drawn below, with a
                        // finger-sized target round it).
                        if (resumable) SizedBox(width: playLeft + _playSize),
                        if (stacked)
                          Expanded(
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                // Narrower rather than cut short, with a
                                // phone's text set very large.
                                FittedBox(
                                  fit: BoxFit.scaleDown,
                                  alignment: Alignment.centerLeft,
                                  child: badge,
                                ),
                                const SizedBox(height: _badgeGap),
                                bar,
                              ],
                            ),
                          )
                        else ...[
                          if (hasProgress) Expanded(child: bar),
                          if (showBadge) ...[
                            if (hasProgress) const SizedBox(width: 6),
                            badge,
                          ],
                        ],
                      ],
                    ),
                  ),
                  // The play button: a 28px white circle, 8px in from the
                  // corner, in a 44px target (a finger's) centred on it —
                  // the extra reaching into the poster's corner.
                  // The TV's info button, a frosted-dark circle with an "i",
                  // where the play button would be; the play button after it.
                  if (tvInfo)
                    Positioned(
                      left: 8 - (_playTarget - _playSize) / 2,
                      bottom: 8 +
                          (rowHeight - _playSize) / 2 -
                          (_playTarget - _playSize) / 2,
                      width: _playTarget,
                      height: _playTarget,
                      child: Material(
                        type: MaterialType.transparency,
                        child: InkWell(
                          customBorder: const CircleBorder(),
                          // The card's menu (More Info, Remove from
                          // Continue Watching), as a long press opens it
                          // on a phone (owner, 3 Dec 2026); its page
                          // where there's no menu.
                          onTap:
                              widget.onMenu != null ? _openMenu : widget.onTap,
                          child: Center(
                            child: Container(
                              width: _playSize,
                              height: _playSize,
                              decoration: BoxDecoration(
                                color: Colors.black54,
                                shape: BoxShape.circle,
                                border: Border.all(color: Colors.white54),
                              ),
                              child: const Icon(Icons.info_outline_rounded,
                                  size: 18,
                                  color: Colors.white,
                                  semanticLabel: 'More Info'),
                            ),
                          ),
                        ),
                      ),
                    ),
                  if (resumable)
                    Positioned(
                      left: playLeft - (_playTarget - _playSize) / 2,
                      bottom: 8 +
                          (rowHeight - _playSize) / 2 -
                          (_playTarget - _playSize) / 2,
                      width: _playTarget,
                      height: _playTarget,
                      child: Tooltip(
                        message: 'Resume',
                        child: Material(
                          type: MaterialType.transparency,
                          child: InkWell(
                            mouseCursor: WidgetStateMouseCursor.clickable,
                            customBorder: const CircleBorder(),
                            onTap: widget.onPlay,
                            child: Center(
                              // Starting (quickPlay): a loading ring round
                              // the button; pressed again, it's given up.
                              child: ValueListenableBuilder<String?>(
                                valueListenable: quickPlayStarting,
                                builder: (context, starting, button) => Stack(
                                  alignment: Alignment.center,
                                  clipBehavior: Clip.none,
                                  children: [
                                    button!,
                                    if (starting == widget.movie.storageKey)
                                      const SizedBox.square(
                                        dimension: _playSize + 10,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2.5,
                                          color: Colors.white,
                                        ),
                                      ),
                                  ],
                                ),
                                child: Container(
                                  width: _playSize,
                                  height: _playSize,
                                  decoration: const BoxDecoration(
                                    color: Colors.white,
                                    shape: BoxShape.circle,
                                  ),
                                  child: const Icon(Icons.play_arrow_rounded,
                                      size: 20, color: Colors.black),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      );
    });

    // If height is infinite (e.g. in GridView), we want the image to take available space
    // minus the text height.
    // Only with the title: it's what puts the image in a Column. Without one
    // the grid cell's own size bounds it, and Expanded outside a Column
    // broke the layout (the person sheet's grid of their films).
    imageContent = _zoomed(imageContent);
    // On a TV: the remote selects the picture (it grows, as under a mouse)
    // and OK opens it.
    imageContent = TvFocusable(
      onPressed: widget.onTap,
      borderRadius: 8,
      onFocusChange: (focused) => _hovered.value = focused,
      child: imageContent,
    );
    imageContent = KeyedSubtree(key: _posterKey, child: imageContent);
    if (widget.height == double.infinity && widget.showTitle) {
      imageContent = Expanded(child: imageContent);
    }

    if (!widget.showTitle) {
      return MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => _hovered.value = true,
        onExit: (_) => _hovered.value = false,
        child: GestureDetector(
          onTapDown: _prefetchDetails,
          onTap: widget.onTap,
          onLongPress: _longPress,
          onSecondaryTap: _secondaryTap,
          child: imageContent,
        ),
      );
    }

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => _hovered.value = true,
      onExit: (_) => _hovered.value = false,
      child: GestureDetector(
        onTapDown: _prefetchDetails,
        onTap: widget.onTap,
        onLongPress: _longPress,
        onSecondaryTap: _secondaryTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            imageContent,
            if (widget.showTitle) ...[
              const SizedBox(height: 8),
              SizedBox(
                width: widget.width == double.infinity ? null : widget.width,
                child: Text(
                  widget.movie.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: Colors.white70,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
