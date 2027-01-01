import 'dart:async';

import 'package:flutter/material.dart';

import '../enums/app_mode.dart';
import '../services/app_mode_service.dart';
import '../services/slide_pictures.dart';
import '../services/trending_service.dart';
import '../services/visual_effects_service.dart';
import '../widgets/glass_blur.dart';
import '../widgets/glass_probe.dart';
import '../widgets/floating_bottom_nav_bar.dart';
import '../widgets/mode_switch_row.dart';
import 'home_screen.dart';
import 'main_screen.dart';

/// Start screen: a full-bleed, slowly zooming slideshow of the top three
/// trending titles for the last opened mode, with the mode buttons on a
/// floating glass island below.
class ModeSelectorScreen extends StatefulWidget {
  const ModeSelectorScreen({super.key});

  @override
  State<ModeSelectorScreen> createState() => _ModeSelectorScreenState();
}

class _ModeSelectorScreenState extends State<ModeSelectorScreen> {
  static const _slideDuration = Duration(seconds: 6);
  static const _fadeDuration = Duration(milliseconds: 1000);

  late final AppMode _mode = AppModeService().currentMode.value;

  // The slides: this week's once their list is in, each in its place as
  // soon as its pictures are on the device, one of last time's there until
  // then (owner, 1 Jan 2027: the slideshow never waits for a picture).
  // Before the list: last time's.
  SlideSlots<TrendingItem>? _slots;
  int _at = -1; // the place on screen

  // What's on screen (null until the first image has loaded), and a
  // counter that gives every slide its own key.
  TrendingItem? _current;
  int _slide = 0;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  static SlideSlots<TrendingItem> _slotsFor(List<TrendingItem> items) =>
      SlideSlots(items, (i) => i.title);

  Future<void> _load() async {
    final service = TrendingService();
    final starting = await service.startingSlides(_mode);
    if (!mounted) return;
    final shown = await service.shown(_mode);
    final here = <TrendingItem>[];
    for (final item in shown) {
      if (!mounted) return;
      if (await SlidePictures.instance.onDevice(_picturesOf(item))) {
        here.add(item);
      }
    }
    if (!mounted) return;
    if (here.isNotEmpty) {
      _slots = _slotsFor(here)..fill(here);
      await _show(0);
    } else if (starting.isNotEmpty) {
      // A first launch: nothing kept to show meanwhile.
      _slots = _slotsFor(starting);
      unawaited(_download(_slots!));
    }
    if (!mounted) return;
    unawaited(_readyHomes());

    final fresh = await service.fetch(_mode);
    if (!mounted || fresh.isEmpty || identical(fresh, _slots?.targets)) return;
    final before = _slots;
    final slots = _slotsFor(fresh)
      ..fill([
        ...here,
        if (before != null)
          for (final i in before.filled) before[i]!,
      ]);
    _slots = slots;
    // Carry on from whatever's on screen: the new list usually starts with
    // the same title, which would repeat it.
    _at = [
      for (var i = 0; i < slots.length; i++) slots[i]?.title,
    ].indexOf(_current?.title);
    _prepareNext();
    await _download(slots);
  }

  /// Gets [slots]' own pictures onto the device, one title after another;
  /// each takes its place for the next time round. Any that fail are tried
  /// again a little later.
  Future<void> _download(SlideSlots<TrendingItem> slots) async {
    while (true) {
      for (var i = 0; i < slots.length; i++) {
        if (slots.hasOwn(i)) continue;
        final item = slots.targets[i];
        final here =
            await SlidePictures.instance.download(_picturesOf(item));
        if (!mounted || !identical(slots, _slots)) return;
        if (!here) continue;
        slots.arrive(i, item);
        // Nothing on screen yet, or nothing to go on to: straight away.
        if (_current == null) await _show(i);
        if (!mounted || !identical(slots, _slots)) return;
        _prepareNext();
      }
      if ([for (var i = 0; i < slots.length; i++) slots.hasOwn(i)]
          .every((own) => own)) {
        return;
      }
      await Future<void>.delayed(_slideDuration);
      if (!mounted || !identical(slots, _slots)) return;
    }
  }

  /// Gets the homes ready while this screen's up, so the one picked opens
  /// filled in: the last opened mode's first, with its pictures, then the
  /// other's lists (its pictures only if it's opened, to spare mobile data).
  /// A moment after the first slide, which comes first.
  Future<void> _readyHomes() async {
    await Future<void>.delayed(const Duration(milliseconds: 600));
    for (final mode in {_mode, ...AppModeService.modes}) {
      if (!mounted) return;
      if (!mode.isVideo) continue;
      await MovieHomeScreen.preload(context, mode, pictures: mode == _mode);
    }
  }

  // The slide: the full-size original, decoded at the screen's size (see
  // TrendingService.slideImage) — the one the splash loads.
  ImageProvider _imageFor(TrendingItem item) =>
      TrendingService.slideImage(context, item);

  // The mode panel's "frosted glass": the slide decoded tiny and stretched
  // smoothly reads as the artwork blurred, without a live BackdropFilter —
  // which re-blurred the always-zooming slideshow on every frame.
  ImageProvider _blurredImageFor(TrendingItem item) =>
      TrendingService.slideBlur(context, item);

  ImageProvider _logoFor(String url) => _titleLogo(context, url);

  List<String> _picturesOf(TrendingItem item) {
    final size = MediaQuery.sizeOf(context);
    return [
      item.imageFor(wide: size.width > size.height),
      if (item.logoUrl != null) item.logoUrl!,
    ];
  }

  /// Decodes [item]'s pictures (on the device already). False if its
  /// picture can't be.
  Future<bool> _decode(TrendingItem item) async {
    var loaded = true;
    try {
      await Future.wait([
        precacheImage(_imageFor(item), context,
            onError: (_, __) => loaded = false),
        // So the panel's blurred copy switches with the slide, not after.
        precacheImage(_blurredImageFor(item), context, onError: (_, __) {}),
        // A logo that fails to load just falls back to the text title.
        if (item.logoUrl != null)
          precacheImage(_logoFor(item.logoUrl!), context, onError: (_, __) {}),
      ]).timeout(const Duration(seconds: 12));
    } catch (_) {
      loaded = false;
    }
    return loaded;
  }

  /// Shows the slide at [place], then the next one when its time's up.
  Future<void> _show(int place) async {
    _timer?.cancel();
    final slots = _slots!;
    final item = slots[place]!;
    final loaded = await _decode(item);
    if (!mounted) return;
    if (loaded) {
      setState(() {
        _current = item;
        _slide++;
      });
      // Shown at once next time. (Not one filling in: it's one of those
      // already, and not this week's.)
      if (slots.hasOwn(place)) {
        unawaited(TrendingService().markShown(_mode, item));
      }
    }
    // (This week's list came in meanwhile: it has its own place.)
    if (identical(slots, _slots)) _at = place;
    _prepareNext();
    _timer = Timer(loaded ? _slideDuration : const Duration(seconds: 1), _next);
  }

  /// Decodes the next slide now, while this one shows, so it's there the
  /// moment it's due.
  void _prepareNext() {
    final next = _slots?.next(_at, current: _current);
    if (next != null && mounted) _decode(_slots![next]!);
  }

  void _next() {
    final next = _slots?.next(_at, current: _current);
    if (next != null) {
      _show(next);
    } else {
      // Only this one on the device so far: it stays until there's another.
      _timer = Timer(const Duration(seconds: 1), _next);
    }
  }

  void _selectMode(AppMode mode) {
    AppModeService().setMode(mode);
    // Get to the destination as fast as possible rather than making the
    // user sit through a long fade — the destination screen's own skeleton
    // loaders (TMDB fetch, etc.) already communicate "still loading" once
    // we're there, so there's nothing to gain from a slow transition on
    // top of that. Kept brief instead of instant (Duration.zero) purely so
    // it doesn't read as a rendering glitch.
    Navigator.of(context).pushReplacement(MainScreenRoute());
  }

  // Scrims: keep the status bar legible and darken behind the caption,
  // easing off again under the panel so the art still shows through its
  // glass.
  static const _scrim = DecoratedBox(
    decoration: BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          Color(0x99000000),
          Color(0x00000000),
          Color(0x00000000),
          Color(0xBF000000),
          Color(0x99000000),
        ],
        stops: [0.0, 0.16, 0.34, 0.62, 1.0],
      ),
    ),
  );

  /// The zooming, cross-fading slideshow — sharp as the background, or
  /// [blurred] for the mode panel's glass. Both copies are built in the
  /// same frame with the same slide key, so their zoom and fades run in
  /// step. Behind a RepaintBoundary: it animates every frame, and shouldn't
  /// drag the caption and buttons above it into repainting too.
  Widget _slideshow(TrendingItem? item, {required bool blurred}) {
    return RepaintBoundary(
      child: ClipRect(
        child: AnimatedSwitcher(
          duration: _fadeDuration,
          layoutBuilder: (current, previous) => Stack(
            fit: StackFit.expand,
            children: [...previous, if (current != null) current],
          ),
          child: item == null
              ? _Placeholder(key: const ValueKey('placeholder'), mode: _mode)
              : _KenBurnsImage(
                  key: ValueKey(_slide),
                  image: blurred ? _blurredImageFor(item) : _imageFor(item),
                  // Smooth (bicubic) upscaling turns the tiny decode into
                  // a soft blur rather than visible blocks.
                  filterQuality:
                      blurred ? FilterQuality.high : FilterQuality.medium,
                  // Vary where each slide zooms towards, on a phone's tall
                  // poster; a wide window's backdrop zooms into its middle.
                  focus: navBarAtTop(context)
                      ? Alignment.center
                      : const [
                          Alignment(0, -0.4),
                          Alignment(0.3, 0.1),
                          Alignment(-0.3, -0.1),
                        ][_slide % 3],
                  duration: _slideDuration + _fadeDuration,
                ),
        ),
      ),
    );
  }

  /// The modes on a floating glass island: inset from a phone's edges,
  /// centred and no wider than 640 on a tablet. Its frosted glass is faked
  /// — the slideshow's blurred copy, shifted down by the island's distance
  /// from the bottom so it lines up with the sharp one behind — since a
  /// live blur would re-blur the always-zooming slideshow every frame.
  Widget _modeIsland(TrendingItem? item, Size screen, double bottomInset) {
    final wide = navBarAtTop(context);
    const radius = BorderRadius.all(Radius.circular(32));
    final lift = (wide ? 40 : 16) + bottomInset;
    return Padding(
      padding: EdgeInsets.fromLTRB(wide ? 0 : 16, 0, wide ? 0 : 16, lift),
      // As wide as its modes need (it was sized for three: with Popcorn
      // and Ramen alone, mostly empty on a wide window).
      child: ConstrainedBox(
        constraints:
            BoxConstraints(maxWidth: AppModeService.modes.length * 180.0 + 48),
        child: ClipRRect(
          borderRadius: radius,
          child: Stack(
            children: [
              Positioned.fill(
                child: IgnorePointer(
                  child: OverflowBox(
                    alignment: Alignment.bottomCenter,
                    minWidth: screen.width,
                    maxWidth: screen.width,
                    minHeight: screen.height,
                    maxHeight: screen.height,
                    child: Transform.translate(
                      offset: Offset(0, lift),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          ColorFiltered(
                            colorFilter: GlassBlur.saturate,
                            child: _slideshow(item, blurred: true),
                          ),
                          _scrim,
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              Container(
                width: double.infinity,
                decoration: BoxDecoration(
                  color: kGlassTint,
                  borderRadius: radius,
                  border: Border.all(color: kGlassEdge),
                ),
                padding: wide
                    ? const EdgeInsets.symmetric(horizontal: 24, vertical: 28)
                    : const EdgeInsets.symmetric(horizontal: 8, vertical: 24),
                child: ModeSwitchRow(onSelected: _selectMode),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final screenSize = MediaQuery.sizeOf(context);
    final item = _current;

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          // Under the slideshow, out of sight: times the frosted glass on
          // this phone, once per app version (see GlassProbe).
          if (VisualEffectsService().needsProbe)
            const Positioned.fill(child: GlassProbe()),

          // Background slideshow — full height, so the frosted panel at the
          // bottom has artwork behind it.
          Positioned.fill(child: _slideshow(item, blurred: false)),

          const Positioned.fill(child: _scrim),

          // Title, prompt and mode buttons
          Align(
            alignment: Alignment.bottomCenter,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 32),
                  child: SizedBox(
                    // The logo (up to 80 tall, more on a big screen) and
                    // the subtitle.
                    height: 48 + 80 * _HeroCaption.scaleFor(screenSize),
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 500),
                      transitionBuilder: (child, animation) => FadeTransition(
                        opacity: animation,
                        child: SlideTransition(
                          position: Tween(
                            begin: const Offset(0, 0.08),
                            end: Offset.zero,
                          ).animate(animation),
                          child: child,
                        ),
                      ),
                      child: item == null
                          ? const SizedBox.expand()
                          : _HeroCaption(
                              key: ValueKey(_slide),
                              item: item,
                            ),
                    ),
                  ),
                ),
                const SizedBox(height: 28),
                Text(
                  'Choose your mode',
                  style: TextStyle(
                    fontSize: 16,
                    color: Colors.white.withValues(alpha: 0.6),
                  ),
                ),
                const SizedBox(height: 14),
                _modeIsland(item, screenSize, bottomInset),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Title (logo artwork where available) and subtitle for one slide.
class _HeroCaption extends StatelessWidget {
  final TrendingItem item;

  const _HeroCaption({super.key, required this.item});

  /// How much bigger the logo is on a wide window or a tablet than on a
  /// phone: with the window's height, up to 1.75 times (owner, 2 Dec 2026:
  /// it looked tiny full screen on a PC).
  static double scaleFor(Size screen) =>
      screen.width >= 900 ? (screen.height / 650).clamp(1.0, 1.75) : 1.0;

  @override
  Widget build(BuildContext context) {
    final scale = scaleFor(MediaQuery.sizeOf(context));
    final title = Text(
      item.title,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      textAlign: TextAlign.center,
      style: TextStyle(
        fontSize: 30 * scale,
        height: 1.1,
        fontWeight: FontWeight.w800,
        color: Colors.white,
        letterSpacing: -0.5,
      ),
    );

    return Column(
      mainAxisAlignment: MainAxisAlignment.end,
      children: [
        if (item.logoUrl != null)
          ConstrainedBox(
            constraints:
                BoxConstraints(maxWidth: 260 * scale, maxHeight: 80 * scale),
            child: Image(
              image: _titleLogo(context, item.logoUrl!),
              fit: BoxFit.contain,
              errorBuilder: (_, __, ___) => title,
            ),
          )
        else
          title,
        if (item.subtitle.isNotEmpty) ...[
          const SizedBox(height: 10),
          Text(
            item.subtitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: Colors.white,
            ),
          ),
        ],
      ],
    );
  }
}

/// Slowly zooms into its image for as long as it's on screen: 15% over
/// [duration], at the same pace on past it — the next slide can be late,
/// and the zoom stopping there showed as the slide freezing.
class _KenBurnsImage extends StatelessWidget {
  final ImageProvider image;
  final Alignment focus;
  final Duration duration;
  final FilterQuality filterQuality;

  const _KenBurnsImage({
    super.key,
    required this.image,
    required this.focus,
    required this.duration,
    this.filterQuality = FilterQuality.medium,
  });

  @override
  Widget build(BuildContext context) {
    // A minute of zooming at that pace: far longer than any slide stays.
    const minute = Duration(minutes: 1);
    final end = 1 + 0.15 * minute.inMilliseconds / duration.inMilliseconds;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 1.0, end: end),
      duration: minute,
      builder: (context, scale, child) => Transform.scale(
        scale: scale,
        alignment: focus,
        child: child,
      ),
      child: Image(
        image: image,
        fit: BoxFit.cover,
        gaplessPlayback: true,
        filterQuality: filterQuality,
      ),
    );
  }
}

/// Shown until the first trending image has loaded.
class _Placeholder extends StatelessWidget {
  final AppMode mode;

  const _Placeholder({super.key, required this.mode});

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: RadialGradient(
          center: const Alignment(0, -0.3),
          radius: 1.0,
          colors: [mode.gradientColor, Colors.black],
        ),
      ),
    );
  }
}

/// A slide's title logo (see TrendingService.slideLogo).
ImageProvider _titleLogo(BuildContext context, String url) =>
    TrendingService.slideLogo(context, url);
