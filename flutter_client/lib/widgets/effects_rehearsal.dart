import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:shimmer/shimmer.dart';

import '../theme/app_theme.dart';
import 'artwork_glow.dart';
import 'floating_bottom_nav_bar.dart';
import 'glass_blur.dart';
import 'hero_carousel.dart' show HeroDots;
import 'skeletons.dart';

/// Draws a sample of everything the home and the title pages are drawn
/// with, a little a frame, hidden under the splash.
///
/// Skia, which draws the Windows app (and the oldest Androids), prepares
/// each effect (a gradient, a rounded picture, a shadow, each also inside a
/// fading page...) the first time it's on screen, some 10 ms each, afresh at
/// every launch: 96 of them, 1.1 s in all, landed on the home's first
/// frames and first scrolls (measured on the owner's PC, 2 Jan 2027). Drawn
/// here first, they're ready. Impeller, on other devices, has them built in:
/// nothing to do there ([needed]).
class EffectsRehearsal extends StatefulWidget {
  /// The splash may go: all done, or its time is up (a slow computer does
  /// the rest as it goes, as before).
  final VoidCallback onDone;

  const EffectsRehearsal({super.key, required this.onDone});

  static bool get needed => !ui.ImageFilter.isShaderFilterSupported;

  @override
  State<EffectsRehearsal> createState() => _EffectsRehearsalState();
}

class _EffectsRehearsalState extends State<EffectsRehearsal>
    with SingleTickerProviderStateMixin {
  static const _limit = Duration(milliseconds: 2200);

  late final Ticker _ticker = createTicker((_) => _next());
  Timer? _limitTimer;
  ui.Image? _picture;
  List<Widget> _steps = const [];
  int _step = 0;
  bool _done = false;

  @override
  void initState() {
    super.initState();
    _limitTimer = Timer(_limit, _finish);
    unawaited(_start());
  }

  Future<void> _start() async {
    try {
      final data = await rootBundle.load('assets/welcome/movies/movie_1.jpg');
      final codec = await ui.instantiateImageCodec(data.buffer.asUint8List(),
          targetWidth: 64);
      _picture = (await codec.getNextFrame()).image;
      codec.dispose();
    } catch (e) {
      debugPrint('No picture to rehearse with: $e');
    }
    final picture = _picture;
    if (!mounted || _done) {
      return;
    }
    if (picture == null) return _finish();
    setState(() => _steps = _build(picture));
    _ticker.start();
  }

  void _next() {
    if (_steps.isEmpty) return;
    if (_step + 1 >= _steps.length) return _finish();
    setState(() => _step++);
  }

  void _finish() {
    if (_done) return;
    _done = true;
    _limitTimer?.cancel();
    if (_ticker.isActive) _ticker.stop();
    widget.onDone();
  }

  @override
  void dispose() {
    _limitTimer?.cancel();
    _ticker.dispose();
    _picture?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_steps.isEmpty) return const SizedBox.shrink();
    return ExcludeSemantics(
      child: ExcludeFocus(
        child: IgnorePointer(
          child: Stack(
            fit: StackFit.expand,
            children: [
              Center(
                child: SizedBox(width: 640, height: 480, child: _steps[_step]),
              ),
              // The cover, in two (overlapping, so no seam shows): one over
              // the whole window makes Skia drop what's under it undrawn.
              for (final side in [Alignment.centerLeft, Alignment.centerRight])
                FractionallySizedBox(
                  alignment: side,
                  widthFactor: 0.6,
                  heightFactor: 1,
                  child: ColoredBox(color: AppTheme.scaffoldColor),
                ),
            ],
          ),
        ),
      ),
    );
  }

  static List<Widget> _build(ui.Image picture) {
    final parts = _parts(picture);
    return [
      for (final wrap in _wraps) ...[
        // Two at a time.
        for (var i = 0; i < parts.length; i += 2)
          wrap(Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: parts[i]),
              if (i + 1 < parts.length) Expanded(child: parts[i + 1]),
            ],
          )),
        wrap(const _Bars()),
      ],
      ..._whole(picture),
      for (final wrap in _wraps.skip(1).take(2)) wrap(_whole(picture).last),
      const Stack(children: [
        FloatingBottomNavBar(activeTab: BottomNavTab.search),
      ]),
    ];
  }

  /// Where the parts are drawn: on the page, in the home shrunk beside the
  /// wide window's side column, in that column, and in each fading in; and
  /// mid-slide or growing, off the pixels.
  static final List<Widget Function(Widget)> _wraps = [
    (child) => child,
    (child) => ClipPath(clipper: const _Notch(), child: child),
    _column,
    (child) => Opacity(opacity: 0.5, child: child),
    (child) => _column(Opacity(opacity: 0.5, child: child)),
    (child) => ClipPath(
        clipper: const _Notch(), child: Opacity(opacity: 0.5, child: child)),
    (child) => Transform.translate(
        offset: const Offset(0.37, 0.61),
        child: Transform.scale(scale: 1.03, child: child)),
  ];

  static Widget _column(Widget child) => ClipRRect(
      borderRadius: const BorderRadius.all(Radius.circular(24)), child: child);

  static List<Widget> _parts(ui.Image picture) {
    Widget image({
      FilterQuality quality = FilterQuality.medium,
      double opacity = 1,
    }) =>
        RawImage(
          image: picture,
          fit: BoxFit.cover,
          filterQuality: quality,
          opacity: AlwaysStoppedAnimation(opacity),
        );
    const shadow = [
      BoxShadow(color: Colors.black45, blurRadius: 8, offset: Offset(0, 4)),
    ];
    Widget card(Widget child) => Center(
          child: Container(
            width: 120.4,
            height: 180.3,
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(8),
              boxShadow: shadow,
            ),
            child: child,
          ),
        );
    Widget text(Color color, {List<Shadow>? shadows}) => Text(
          'Popcorn 9.3 •',
          textDirection: TextDirection.ltr,
          style: TextStyle(fontSize: 16, color: color, shadows: shadows),
        );
    return [
      // A poster: loaded, fading in, and while it loads.
      card(image(quality: FilterQuality.low)),
      card(image(quality: FilterQuality.low, opacity: 0.5)),
      card(Shimmer.fromColors(
        baseColor: Colors.grey[900]!,
        highlightColor: Colors.grey[800]!,
        child: const ColoredBox(color: Colors.black),
      )),
      // A Continue Watching card.
      card(Stack(fit: StackFit.expand, children: [
        image(quality: FilterQuality.high),
        const ColoredBox(color: Colors.black38),
        FadingCoverImage.sample(picture),
      ])),
      // Pictures straight on the page.
      image(),
      image(opacity: 0.5),
      image(quality: FilterQuality.high),
      FadingCoverImage.sample(picture),
      // Shading.
      const DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(colors: [
            Color(0x8A000000),
            Color(0x42000000),
            Colors.transparent
          ], stops: [
            0.0,
            0.35,
            0.7
          ]),
        ),
      ),
      const DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Colors.transparent,
              Colors.transparent,
              Color(0x73000000),
              Color(0xA6000000),
              Colors.black,
              Colors.black,
            ],
            stops: [0, 0.35, 0.62, 0.82, 0.97, 1],
          ),
        ),
      ),
      const DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(colors: [Colors.black, Colors.transparent]),
        ),
      ),
      const DecoratedBox(
        decoration: BoxDecoration(
          gradient:
              RadialGradient(colors: [Colors.white24, Colors.transparent]),
        ),
      ),
      // Buttons, dots, edges, words and icons.
      Column(children: [
        text(Colors.white),
        text(Colors.white70, shadows: const [
          Shadow(color: Colors.black45, offset: Offset(0, 2), blurRadius: 4),
        ]),
        const Icon(Icons.play_arrow_rounded, color: Colors.white70, size: 30),
        for (final color in [Colors.white, Colors.white24])
          Container(
            width: 90.5,
            height: 24.5,
            margin: const EdgeInsets.all(2),
            decoration: BoxDecoration(
                color: color, borderRadius: BorderRadius.circular(30)),
          ),
        Container(
          width: 90.5,
          height: 24.5,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: Colors.white24),
          ),
        ),
        for (final color in [Colors.white, Colors.black54])
          Container(
            width: 28,
            height: 28,
            decoration: BoxDecoration(
              color: color,
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white54),
            ),
          ),
        ClipOval(
            child: SizedBox.square(
                dimension: 40, child: image(quality: FilterQuality.medium))),
      ]),
    ];
  }

  /// Glass, over a picture: round, a pill and a panel, frosting over and
  /// frosted.
  static List<Widget> _whole(ui.Image picture) => [
        for (final sigma in [2.0, 6.0, 12.0])
          Stack(fit: StackFit.expand, children: [
            RawImage(image: picture, fit: BoxFit.cover),
            for (final (at, clip) in [
              (Alignment.topLeft, BorderRadius.circular(30)),
              (Alignment.bottomRight, BorderRadius.circular(8)),
            ])
              Align(
                alignment: at,
                child: ClipRRect(
                  borderRadius: clip,
                  child: BackdropFilter(
                    filter: GlassBlur.filterFor(sigma),
                    child: Container(
                      width: 130,
                      height: 60,
                      decoration: BoxDecoration(
                        color: kGlassTint,
                        borderRadius: clip,
                        border: Border.all(color: const Color(0x0FFFFFFF)),
                      ),
                    ),
                  ),
                ),
              ),
            Center(
              child: ClipOval(
                child: BackdropFilter(
                  filter: GlassBlur.filterFor(sigma),
                  child: const SizedBox.square(
                    dimension: 44,
                    child: Material(
                      color: kGlassTint,
                      shape: CircleBorder(
                          side: BorderSide(color: Color(0x0FFFFFFF))),
                      child: Icon(Icons.close_rounded, color: Colors.white),
                    ),
                  ),
                ),
              ),
            ),
          ]),
      ];
}

/// A rounded box with a bite out of a corner, as the home's beside the side
/// column.
class _Notch extends CustomClipper<Path> {
  const _Notch();

  @override
  Path getClip(Size size) => Path.combine(
        PathOperation.difference,
        Path()
          ..addRRect(RRect.fromRectAndRadius(
              Offset.zero & size, const Radius.circular(24))),
        Path()
          ..addOval(Rect.fromCircle(center: Offset(size.width, 0), radius: 60)),
      );

  @override
  bool shouldReclip(_Notch oldClipper) => false;
}

/// The app's own bars, buttons and placeholders.
class _Bars extends StatelessWidget {
  const _Bars();

  @override
  Widget build(BuildContext context) => Stack(
        fit: StackFit.expand,
        children: [
          const SkeletonDetails(),
          Align(
            alignment: Alignment.topRight,
            child: SvgPicture.asset('assets/logo.svg', height: 30),
          ),
          Align(
            alignment: Alignment.centerRight,
            child: SvgPicture.asset('assets/logo.svg',
                height: 30,
                colorFilter:
                    const ColorFilter.mode(Colors.white, BlendMode.srcIn)),
          ),
          Align(
            alignment: Alignment.bottomLeft,
            child: GlassActionButton(
                width: 160,
                onTap: () {},
                child: const Icon(Icons.add_rounded, color: Colors.white)),
          ),
          Align(
            alignment: Alignment.bottomCenter,
            child: HeroDots(
                count: 10,
                active: 2,
                progress: const AlwaysStoppedAnimation(0.5),
                onTap: (_) {}),
          ),
        ],
      );
}
