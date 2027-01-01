import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../models/movie.dart';
import '../services/movie_tab_service.dart';
import '../services/quick_play_state.dart';
import '../services/slide_pictures.dart';
import '../services/tmdb_service.dart';
import '../services/tv_device.dart';
import 'floating_bottom_nav_bar.dart' show BottomNavTab, isComputer;

/// What a hero slide's builder knows about the slide it's building.
class HeroSlide {
  /// Where it is among the carousel's movies (0 = first).
  final int index;

  /// For the slide's main button (More Info): a TV remote's selection
  /// follows the slideshow onto the next slide's.
  final FocusNode primaryFocus;

  /// True for the slide the carousel opened on, until it first moves: its
  /// logo and buttons make their entrance. Any other slide's arrive with it.
  final bool entrance;

  const HeroSlide({
    required this.index,
    required this.primaryFocus,
    required this.entrance,
  });
}

/// The home hero as a slideshow, Apple TV style: [movies] one after
/// another, on their own every few seconds and round again after the last,
/// or swiped (dragged, with a mouse) by hand.
///
/// Everything moves with the finger: a slide's logo, text and buttons
/// ([content]) and the pictures behind ([background]), joined edge to edge
/// in a strip. Inside its frame, each picture moves at half that speed
/// (parallax, see [_pictureParallax]), so the pictures seem to move slowly
/// behind the text — without ever moving against it.
///
/// It holds still while a finger's on it, the hero's scrolled out of view
/// ([scrollController] past [pauseAfterScroll]), its page is covered or the
/// app's in the background (on a computer, minimized: not just another
/// window selected), a title's open beside the home, or [paused].
///
/// A title's slide is shown only once its details (logo, genres, trailer)
/// and [pictures] are on the device (owner, 1 Jan 2027). They download in
/// the background; until then its place shows a title downloaded earlier
/// ([standIns]) that isn't in the slideshow, or is passed over if there's
/// none. A title that arrives takes its place while that's out of view, so
/// it's there the next time round. See [SlideSlots].
///
/// [layout] places the pieces: the picture strip, the slides' content
/// (which also takes the swipes: give it the hero's whole area) and the
/// dots.
class HeroCarousel extends StatefulWidget {
  final List<Movie> movies;

  /// Titles whose slides were on the device earlier, latest first.
  final List<Movie> standIns;

  /// What the first place opens with, if not its own title (its pictures
  /// aren't here yet).
  final Movie? opening;

  /// The pictures [movie]'s slide draws.
  final List<String> Function(BuildContext context, Movie movie) pictures;

  /// [movie]'s slide is on the device.
  final void Function(Movie movie)? onDownloaded;

  /// [movie]'s slide is the one in view.
  final void Function(Movie movie)? onShowing;

  /// A title with its details, or null if they couldn't be loaded.
  final Future<Movie?> Function(Movie movie)? details;

  final Widget Function(BuildContext context, Movie movie) background;
  final Widget Function(BuildContext context, Movie movie, HeroSlide slide)
      content;
  final Future<void> Function(BuildContext context, Movie movie) precache;
  final Widget Function(
          BuildContext context, Widget strip, Widget slides, Widget dots)
      layout;
  final ScrollController? scrollController;
  final double pauseAfterScroll;
  final bool paused;

  const HeroCarousel({
    super.key,
    required this.movies,
    this.standIns = const [],
    this.opening,
    required this.pictures,
    this.onDownloaded,
    this.onShowing,
    this.details,
    required this.background,
    required this.content,
    required this.precache,
    required this.layout,
    this.scrollController,
    this.pauseAfterScroll = 300,
    this.paused = false,
  });

  @override
  State<HeroCarousel> createState() => _HeroCarouselState();
}

/// How much of its frame's movement a picture takes back: at 0.5 it moves
/// at half the speed of its frame (and the finger). A frame a slide off to
/// the side has its picture half a slide back towards the middle — still
/// covering all of the frame that's on screen.
///
/// (Pictures that trailed the finger and then caught up as a slide landed
/// overtook the text in the second half of the move, which made the text
/// seem to slide backwards.)
const double _pictureParallax = 0.5;

class _HeroCarouselState extends State<HeroCarousel>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  /// How long each slide stays: the active dot's fill.
  static const _dwell = Duration(seconds: 7);
  static const _slideDuration = Duration(milliseconds: 800);
  static const _slideCurve = Curves.easeInOutCubic;

  /// Longest the slideshow waits for the next slide's pictures (on the
  /// device already) to be decoded before moving on regardless.
  static const _maxWaitForNext = Duration(seconds: 3);

  // The slides are an endless PageView, opening far enough in to swipe
  // back from the first. Its pages run through the places with something
  // to show ([_order]), the first of them at page [_origin]: moved as
  // places fill, so the page in view keeps its slide (see _place).
  static const _openPage = 10000;
  int _origin = _openPage;
  late final PageController _pages = PageController(initialPage: _openPage);

  late SlideSlots<Movie> _slots;
  List<int> _order = const [0];
  // Titles on the device waiting for their place to be out of view.
  final Map<int, Movie> _arrived = {};

  late final AnimationController _progress =
      AnimationController(vsync: this, duration: _dwell)
        ..addStatusListener((status) {
          if (status == AnimationStatus.completed) _advance();
        });

  // The pictures decoded (or being) for each place, and for which title.
  final Map<int, (Movie, Future<void>)> _readies = {};
  final Map<int, FocusNode> _focus = {};
  bool _downloading = false;
  // Counts the lists shown: work begun for an old one is dropped.
  int _list = 0;

  int _slide = 0; // the slide in view, for the dots
  int _left = -1; // the one in view before it
  bool _moved = false;

  int _pointers = 0;
  bool _dragging = false;
  bool _waiting = false; // for the next slide to be ready (see _advance)
  bool _sliding = false; // to another slide (see _goTo)
  bool _foreground = true;
  bool _tickerOn = true;
  bool _scrolledAway = false;
  bool _focusInside = false;
  ValueListenable<TickerModeData>? _tickerMode;

  /// How many slides there are to go through now.
  int get _count => _order.length;
  int _slideAt(int page) => _order[(page - _origin) % _count];
  Movie _movie(int slide) => _slots[slide] ?? widget.movies[slide];

  int get _page => _pages.hasClients && _pages.position.hasContentDimensions
      ? _pages.page!.round()
      : _openPage;

  bool get _blocked =>
      _count < 2 ||
      widget.paused ||
      _pointers > 0 ||
      _dragging ||
      !_foreground ||
      !_tickerOn ||
      _scrolledAway ||
      MovieTabService().columnPages.value > 0 ||
      // A title starting (its slide's Resume, say): its loading ring stays
      // in view.
      quickPlayStarting.value != null ||
      // A weak TV: held while another tab's open in the column beside it
      // too (Search, My List…), so it isn't loading the next slide's big
      // pictures while that tab's are scrolled (see TvDevice.isLowMemory).
      (TvDevice.isLowMemory &&
          MovieTabService().currentTab.value != BottomNavTab.home);

  @override
  void initState() {
    super.initState();
    _newSlots(opening: widget.opening);
    WidgetsBinding.instance.addObserver(this);
    widget.scrollController?.addListener(_onScroll);
    MovieTabService().columnPages.addListener(_sync);
    MovieTabService().currentTab.addListener(_sync);
    quickPlayStarting.addListener(_sync);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _tellShowing();
      _sync();
      _fill();
    });
  }

  Movie? _told;
  void _tellShowing() {
    if (!mounted || widget.movies.isEmpty) return;
    final movie = _movie(_slide);
    if (identical(movie, _told)) return;
    _told = movie;
    widget.onShowing?.call(movie);
  }

  void _newSlots({Movie? opening}) {
    _list++;
    _slots = SlideSlots(widget.movies, (m) => m.storageKey);
    if (widget.movies.isNotEmpty) {
      _slots.standIn(0, opening ?? widget.movies.first);
    }
    _order = const [0];
    _arrived.clear();
    _readies.clear();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _tickerMode?.removeListener(_onTickerMode);
    _tickerMode = TickerMode.getValuesNotifier(context)
      ..addListener(_onTickerMode);
    _onTickerMode();
  }

  @override
  void didUpdateWidget(HeroCarousel old) {
    super.didUpdateWidget(old);
    if (old.scrollController != widget.scrollController) {
      old.scrollController?.removeListener(_onScroll);
      widget.scrollController?.addListener(_onScroll);
    }
    final sameMovies = old.movies.length == widget.movies.length &&
        [
          for (var i = 0; i < widget.movies.length; i++)
            old.movies[i].id == widget.movies[i].id
        ].every((same) => same);
    if (!sameMovies) {
      // A new list (rare: the home reloaded): back to its first slide.
      _newSlots();
      _slide = 0;
      _left = -1;
      _moved = false;
      _origin = _openPage;
      if (_pages.hasClients) _pages.jumpToPage(_openPage);
      _progress.value = 0;
      Future.microtask(_fill);
    }
    _sync();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.scrollController?.removeListener(_onScroll);
    MovieTabService().columnPages.removeListener(_sync);
    MovieTabService().currentTab.removeListener(_sync);
    quickPlayStarting.removeListener(_sync);
    _tickerMode?.removeListener(_onTickerMode);
    _retry?.cancel();
    _progress.dispose();
    _pages.dispose();
    for (final node in _focus.values) {
      node.dispose();
    }
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // On a computer, a window that's not selected (inactive) is still in
    // view: it holds still only once minimized (hidden). On a phone,
    // inactive is the notification shade or the app switcher over it.
    final desktop = isComputer;
    _foreground = state == AppLifecycleState.resumed ||
        (desktop && state == AppLifecycleState.inactive);
    _sync();
    _downloadMissing();
  }

  void _onTickerMode() {
    _tickerOn = _tickerMode?.value.enabled ?? true;
    _sync();
    _downloadMissing();
  }

  void _onScroll() {
    final controller = widget.scrollController!;
    final away =
        controller.hasClients && controller.offset > widget.pauseAfterScroll;
    if (away == _scrolledAway) return;
    _scrolledAway = away;
    _sync();
  }

  /// Runs the active slide's timer, or holds it, as things stand.
  void _sync() {
    if (!mounted) return;
    if (_blocked || _waiting || _sliding) {
      _progress.stop();
    } else if (_progress.isCompleted) {
      // Its time ran out while held (see _advance).
      _advance();
    } else if (!_progress.isAnimating) {
      _progress.forward();
    }
  }

  FocusNode _focusFor(int slide) =>
      _focus.putIfAbsent(slide, () => FocusNode(debugLabel: 'Hero $slide'));

  /// Fills the places from what's on the device already, then sets about
  /// downloading the rest.
  Future<void> _fill() async {
    if (!mounted) return;
    final list = _list;
    final urls = [
      for (final movie in widget.standIns) widget.pictures(context, movie),
    ];
    final here = await Future.wait(
        [for (final u in urls) SlidePictures.instance.onDevice(u)]);
    if (!mounted || list != _list) return;
    _slots.fill([
      for (var i = 0; i < here.length; i++)
        if (here[i]) widget.standIns[i],
    ]);
    _place();
    // After the page's first busy moments.
    await Future<void>.delayed(const Duration(seconds: 1));
    if (!mounted || list != _list) return;
    _filled = list;
    _readyAround();
    _sync();
    _downloadMissing();
  }

  int _filled = 0; // the last list _fill is done with

  /// Downloads the titles that aren't on the device, two at a time, the
  /// ones coming up first. Not while the page is covered or the app's in
  /// the background (a film may be playing). Any that fail are tried again
  /// a slide's time later.
  Future<void> _downloadMissing() async {
    if (_downloading || _filled != _list || !_tickerOn || !_foreground) return;
    final list = _list;
    final n = widget.movies.length;
    final missing = [
      for (var k = 1; k <= n; k++)
        if (!_slots.hasOwn((_slide + k) % n) &&
            !_arrived.containsKey((_slide + k) % n))
          (_slide + k) % n,
    ].iterator;
    _downloading = true;
    Future<void> worker() async {
      while (mounted &&
          list == _list &&
          _tickerOn &&
          _foreground &&
          missing.moveNext()) {
        await _download(missing.current, list);
      }
    }

    _retry?.cancel();
    await Future.wait([worker(), worker()]);
    _downloading = false;
    if (!mounted) return;
    final left = [
      for (var i = 0; i < n; i++)
        if (!_slots.hasOwn(i) && !_arrived.containsKey(i)) i,
    ];
    if (left.isNotEmpty) _retry = Timer(_dwell, _downloadMissing);
  }

  Timer? _retry;

  Future<void> _download(int slide, int list) async {
    final basic = widget.movies[slide];
    Movie? movie;
    try {
      movie = await (widget.details?.call(basic) ??
          TMDBService().prefetchDetails(basic.id, type: basic.type));
    } catch (_) {}
    // Without its details a slide has its plain title for a logo (Street
    // Fighter, 3 Dec 2026): not ready.
    if (movie == null || !mounted || list != _list) return;
    final here =
        await SlidePictures.instance.download(widget.pictures(context, movie));
    if (!here || !mounted || list != _list) return;
    widget.onDownloaded?.call(movie);
    _arrived[slide] = movie;
    _place();
  }

  /// Puts the titles that have arrived in their places, unseen: not in the
  /// one in view, nor the one just left (swiped back to, it would be
  /// another title), nor while the slides are moving.
  void _place() {
    if (!mounted || _sliding || _dragging || _pointers > 0) return;
    if (_pages.hasClients &&
        _pages.position.hasContentDimensions &&
        (_pages.page! - _page).abs() > 0.001) {
      return;
    }
    for (final slide in _arrived.keys.toList()) {
      final there = _slots[slide];
      final movie = _arrived[slide]!;
      if (there != null && !identical(there, movie)) {
        if (slide == _slide) continue;
        if (slide == _left && _count > 2 && there.storageKey != movie.storageKey) {
          continue;
        }
      }
      _slots.arrive(slide, movie);
      _arrived.remove(slide);
    }
    final order = _slots.filled;
    if (order.isEmpty) return;
    setState(() {
      _order = order;
      _origin = _page - math.max(0, order.indexOf(_slide));
    });
    _tellShowing();
    _readyAround();
    _sync();
  }

  /// [slide]'s pictures decoded.
  Future<void> _ready(int slide) {
    final movie = _movie(slide);
    final had = _readies[slide];
    if (had != null && identical(had.$1, movie)) return had.$2;
    final ready = widget.precache(context, movie).catchError((_) {});
    _readies[slide] = (movie, ready);
    return ready;
  }

  /// The slides either side of the one in view, for a swipe.
  void _readyAround() {
    if (_count < 2 || _filled != _list) return;
    _ready(_slideAt(_page + 1));
    _ready(_slideAt(_page - 1));
  }

  /// On to the next slide, its time up — once it's ready (or has kept us
  /// waiting long enough).
  Future<void> _advance() async {
    if (_waiting || _sliding || _blocked) return;
    _waiting = true;
    final from = _page;
    try {
      await _ready(_slideAt(from + 1)).timeout(_maxWaitForNext);
    } catch (_) {}
    if (!mounted) return;
    _waiting = false;
    // Moved meanwhile (swiped, a dot tapped) or held (_sync moves on once
    // it's let go).
    if (_sliding || _blocked || _page != from || !_progress.isCompleted) {
      _sync();
      return;
    }
    await _goTo(from + 1);
  }

  Future<void> _goTo(int page) async {
    if (!_pages.hasClients) return;
    final to = _slideAt(page);
    _sliding = true;
    _progress.stop();
    // By slide, not by pixels (as animateToPage does): opening a tab in
    // the wide window's side column narrows the home mid-slide, and a
    // slide aimed at the old width's pixels landed thousands of slides
    // away — it raced off to a far one.
    final position = _pages.position;
    final Future<void> moving;
    if (position is ScrollPositionWithSingleContext) {
      final slide = _SlideActivity(
        position,
        from: _pages.page ?? page.toDouble(),
        to: page.toDouble(),
        duration: _slideDuration,
        curve: _slideCurve,
        vsync: position.context.vsync,
      );
      position.beginActivity(slide);
      moving = slide.done;
    } else {
      moving = _pages.animateToPage(
        page,
        duration: _slideDuration,
        curve: _slideCurve,
      );
    }
    // A TV remote's selection was on this slide's buttons: onto the next's
    // (it's focused once it's built, a frame on).
    if (_focusInside) _focusFor(to).requestFocus();
    await moving;
    if (!mounted) return;
    _sliding = false;
    _progress.value = 0;
    _place();
    _readyAround();
    _sync();
  }

  void _onDotTap(int dot) {
    if (_sliding) return;
    // Nothing to show there yet: the next one that has.
    final slide = _slots[dot] != null ? dot : _slots.next(dot);
    if (slide == null || slide == _slide) return;
    // The short way round: from the last slide, the first is the next one.
    var delta = _order.indexOf(slide) - _order.indexOf(_slide);
    if (delta > _count / 2) delta -= _count;
    if (delta < -_count / 2) delta += _count;
    _moved = true;
    _ready(slide);
    _goTo(_page + delta);
  }

  bool _onSlidesScroll(ScrollNotification notification) {
    if (notification.depth != 0) return false;
    if (notification is ScrollStartNotification &&
        notification.dragDetails != null) {
      _dragging = true;
      _sync();
    } else if (notification is ScrollEndNotification) {
      if (_dragging) {
        _dragging = false;
        // Swiped by hand: the slide it landed on gets its full time.
        _progress.value = 0;
      }
      _place();
      _readyAround();
      _sync();
    }
    return false;
  }

  void _onPageChanged(int page) {
    final slide = _slideAt(page);
    setState(() {
      if (slide != _slide) _left = _slide;
      _slide = slide;
      if (page != _openPage) _moved = true;
    });
    _tellShowing();
    // The new slide's dot starts empty (it fills from when it lands).
    _progress.value = 0;
  }

  @override
  Widget build(BuildContext context) {
    final slides = Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onFocusChange: (focused) => _focusInside = focused,
      child: NotificationListener<ScrollNotification>(
        onNotification: _onSlidesScroll,
        child: Listener(
          onPointerDown: (_) {
            _pointers++;
            _sync();
          },
          onPointerUp: (_) {
            _pointers = math.max(0, _pointers - 1);
            _place();
            _sync();
          },
          onPointerCancel: (_) {
            _pointers = math.max(0, _pointers - 1);
            _place();
            _sync();
          },
          child: ScrollConfiguration(
            // (Swiped with a mouse too, on a computer, through
            // MouseDragScroll: taking the mouse here, the slides took it
            // after 1 px, eating clicks on their buttons.)
            behavior: ScrollConfiguration.of(context).copyWith(
              scrollbars: false,
              overscroll: false,
            ),
            child: PageView.builder(
              controller: _pages,
              physics: _count < 2 ? const NeverScrollableScrollPhysics() : null,
              onPageChanged: _onPageChanged,
              itemBuilder: (context, page) {
                final slide = _slideAt(page);
                return widget.content(
                  context,
                  _movie(slide),
                  HeroSlide(
                    index: slide,
                    primaryFocus: _focusFor(slide),
                    entrance: !_moved && page == _openPage,
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );

    final strip = _PictureStrip(
      controller: _pages,
      openPage: _openPage,
      movieAt: (page) => _movie(_slideAt(page)),
      builder: widget.background,
    );

    // A dot for every title, on the device or not.
    final dots = widget.movies.length < 2
        ? const SizedBox.shrink()
        : HeroDots(
            count: widget.movies.length,
            active: _slide,
            progress: _progress,
            onTap: _onDotTap,
          );

    return widget.layout(context, strip, slides, dots);
  }
}

/// The slides' pictures side by side in frames joined edge to edge, moving
/// with the slides above them, each picture moving within its frame (see
/// _pictureParallax). Only
/// the one or two in view are built; each is kept (and drawn once, behind
/// a RepaintBoundary) while it's in view, so moving them is just moving
/// their layers.
class _PictureStrip extends StatefulWidget {
  final PageController controller;
  final int openPage;
  final Movie Function(int page) movieAt;
  final Widget Function(BuildContext context, Movie movie) builder;

  const _PictureStrip({
    required this.controller,
    required this.openPage,
    required this.movieAt,
    required this.builder,
  });

  @override
  State<_PictureStrip> createState() => _PictureStripState();
}

class _PictureStripState extends State<_PictureStrip> {
  // Built pictures by page, with the movie each was built for (a slide's
  // picture is rebuilt once its details arrive).
  final Map<int, (Movie, Widget)> _tiles = {};
  Size? _size;

  Widget _tile(int page) {
    final movie = widget.movieAt(page);
    final kept = _tiles[page];
    if (kept != null && identical(kept.$1, movie)) return kept.$2;
    final tile = RepaintBoundary(child: widget.builder(context, movie));
    _tiles[page] = (movie, tile);
    return tile;
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = constraints.biggest;
        // Resized (a window, a phone turned): the pictures may be wanted
        // at another size, or another picture altogether.
        if (size != _size) {
          _size = size;
          _tiles.clear();
        }
        final width = size.width;
        return ListenableBuilder(
          listenable: widget.controller,
          builder: (context, _) {
            final controller = widget.controller;
            final page =
                controller.hasClients && controller.position.hasContentDimensions
                    ? controller.page!
                    : widget.openPage.toDouble();
            final first = page.floor();
            final pages = [first, if (page - first > 0.0001) first + 1];
            _tiles.removeWhere((key, _) => !pages.contains(key));
            return Stack(
              clipBehavior: Clip.hardEdge,
              children: [
                for (final p in pages)
                  Positioned(
                    key: ValueKey(p),
                    top: 0,
                    bottom: 0,
                    left: (p - page) * width,
                    width: width,
                    // The frame, its picture shifted back towards the
                    // middle within it.
                    child: ClipRect(
                      child: Transform.translate(
                        offset:
                            Offset(-(p - page) * width * _pictureParallax, 0),
                        child: _tile(p),
                      ),
                    ),
                  ),
              ],
            );
          },
        );
      },
    );
  }
}

/// The slideshow's dots, Apple TV style: a dot a slide, the current one a
/// longer pill that fills as its time runs ([progress]). With more slides
/// than fit ([_maxShown]), only a window of them shows, the dots at an edge
/// with more beyond it smaller. Tapping one goes to its slide.
class HeroDots extends StatefulWidget {
  final int count;
  final int active;
  final Animation<double> progress;
  final ValueChanged<int> onTap;

  const HeroDots({
    super.key,
    required this.count,
    required this.active,
    required this.progress,
    required this.onTap,
  });

  @override
  State<HeroDots> createState() => _HeroDotsState();
}

class _HeroDotsState extends State<HeroDots> {
  static const _maxShown = 8;
  static const _dot = 8.0;
  static const _smallDot = 4.5;
  static const _pill = 26.0;
  static const _gap = 10.0;
  static const _duration = Duration(milliseconds: 350);
  static const _curve = Curves.easeOutCubic;

  int _start = 0; // the first dot in the window

  @override
  void initState() {
    super.initState();
    _fit();
  }

  @override
  void didUpdateWidget(HeroDots old) {
    super.didUpdateWidget(old);
    _fit();
  }

  /// Moves the window so the current dot is in it, off its smaller edges.
  void _fit() {
    final count = widget.count;
    final active = widget.active;
    if (count <= _maxShown) {
      _start = 0;
      return;
    }
    if (active <= _start) {
      _start = math.max(0, active - 1);
    } else if (active >= _start + _maxShown - 1) {
      _start = math.min(count - _maxShown, active - _maxShown + 2);
    }
    _start = _start.clamp(0, count - _maxShown);
  }

  @override
  Widget build(BuildContext context) {
    final count = widget.count;
    final end = math.min(count, _start + _maxShown); // past the last shown
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < count; i++) _buildDot(i, end),
      ],
    );
  }

  Widget _buildDot(int i, int end) {
    final shown = i >= _start && i < end;
    final edge =
        (i == _start && _start > 0) || (i == end - 1 && end < widget.count);
    final active = i == widget.active;
    final width = !shown
        ? 0.0
        : active
            ? _pill
            : edge
                ? _smallDot
                : _dot;
    final height = !shown ? 0.0 : (edge && !active ? _smallDot : _dot);

    final dot = AnimatedContainer(
      duration: _duration,
      curve: _curve,
      width: width,
      height: height,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(_dot / 2),
        color: Colors.white.withValues(alpha: active ? 0.35 : 0.6),
      ),
      child: active
          ? AnimatedBuilder(
              animation: widget.progress,
              builder: (context, _) => Align(
                alignment: Alignment.centerLeft,
                child: FractionallySizedBox(
                  widthFactor: widget.progress.value,
                  heightFactor: 1,
                  child: const ColoredBox(color: Colors.white),
                ),
              ),
            )
          : null,
    );

    return MouseRegion(
      cursor: shown ? SystemMouseCursors.click : MouseCursor.defer,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: shown ? () => widget.onTap(i) : null,
        child: AnimatedPadding(
          duration: _duration,
          curve: _curve,
          padding: EdgeInsets.symmetric(
            horizontal: shown ? _gap / 2 : 0,
            vertical: 10,
          ),
          child: SizedBox(
            height: _dot,
            child: Center(child: dot),
          ),
        ),
      ),
    );
  }
}

/// A slide from one page to another, as PageController.animateToPage's,
/// but steered by page rather than by pixels: each frame puts the slides
/// where they belong at the page view's width then, so a width change
/// mid-slide (the side column opening) can't send it somewhere else.
class _SlideActivity extends ScrollActivity {
  _SlideActivity(
    ScrollPositionWithSingleContext position, {
    required double from,
    required double to,
    required Duration duration,
    required Curve curve,
    required TickerProvider vsync,
  })  : _position = position,
        _from = from,
        _to = to,
        super(position) {
    _controller = AnimationController(duration: duration, vsync: vsync)
      ..addListener(_tick);
    _controller
        .animateTo(1, curve: curve)
        .whenComplete(() => delegate.goBallistic(0));
  }

  final ScrollPositionWithSingleContext _position;
  final double _from;
  final double _to;
  late final AnimationController _controller;
  final Completer<void> _done = Completer<void>();

  /// Completes when the slide ends, or something else (a swipe) takes over.
  Future<void> get done => _done.future;

  void _tick() {
    final page = _from + (_to - _from) * _controller.value;
    if (delegate.setPixels(page * _position.viewportDimension) != 0) {
      delegate.goIdle();
    }
  }

  @override
  bool get shouldIgnorePointer => true;

  @override
  bool get isScrolling => true;

  @override
  double get velocity =>
      (_to - _from) * _position.viewportDimension * _controller.velocity;

  @override
  void dispose() {
    if (!_done.isCompleted) _done.complete();
    _controller.dispose();
    super.dispose();
  }
}
