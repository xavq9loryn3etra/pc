import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../services/visual_effects_service.dart';
import 'app_icon.dart';
import 'poster_wall.dart';

/// The app-wide screens' look (welcome, update, offline, maintenance): the
/// poster wall frosted over, with the app's icon cut out of the frost —
/// large, no outline, the posters moving sharp through the cut — and the
/// words beside it on a wide window, below it on a phone.
class FrostedLogoLayout extends StatelessWidget {
  /// The words and actions, laid out for [sideBySide] (beside the logo, on
  /// a wide window) and [large] (a wide window or a tablet).
  final Widget Function(BuildContext context, bool sideBySide, bool large)
      details;

  /// Fades the words in.
  final Animation<double> opacity;

  /// Keeps the words clear of the logo (below it on a phone, inside the
  /// window's height beside it): a part of them that can shrink (a
  /// Flexible, like the release notes, which scroll) gets only the room
  /// left. Otherwise the words are as tall as they need.
  final bool fitWords;

  /// Whether the wall shows, frosted, around the logo. If not, that's solid
  /// black: the update's screen (owner, 1 Jan 2027), whose frost, a blur
  /// over the whole screen, made it stutter as it opened.
  final bool frosted;

  const FrostedLogoLayout({
    super.key,
    required this.details,
    required this.opacity,
    this.fitWords = false,
    this.frosted = true,
  });

  static bool _sideBySide(Size size) =>
      size.width >= 900 && size.width > size.height;

  // A tablet held upright: phone-sized words look lost on it.
  static bool _large(Size size) => _sideBySide(size) || size.width >= 700;

  static Rect _logoRect(Size size, EdgeInsets padding) {
    if (_sideBySide(size)) {
      final frostWidth = size.width * 0.55;
      final side = math.min(frostWidth * 0.7, size.height * 0.62);
      return Rect.fromCenter(
        center: Offset(frostWidth / 2, size.height / 2),
        width: side,
        height: side,
      );
    } else {
      final side = math.min(size.width * 0.8, size.height * 0.42);
      return Rect.fromCenter(
        center: Offset(
          size.width / 2,
          // A little above a third of the way down, well clear of the
          // words at the foot.
          padding.top + (size.height - padding.top) * 0.27,
        ),
        width: side,
        height: side,
      );
    }
  }

  /// The artwork's size: smaller where the logo is smaller, so a good few
  /// posters still show through it. With movies and anime, sized so exactly
  /// two rows fill the logo: one of each.
  static double _wallScale(Size size, Rect logoRect) => PosterWall.twoKinds
      ? logoRect.height / (2 * PosterWall.rowExtent)
      : (_sideBySide(size) ? 1.0 : (_large(size) ? 0.8 : 0.6));

  /// Gets the artwork ready, so a page in this look is whole as it slides
  /// in, its posters not appearing one by one.
  static Future<void> precache(BuildContext context) async {
    final size = MediaQuery.sizeOf(context);
    await PosterWall.precache(context,
        _wallScale(size, _logoRect(size, MediaQuery.paddingOf(context))));
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final padding = MediaQuery.paddingOf(context);
    final sideBySide = _sideBySide(size);
    final large = _large(size);

    final logoRect = _logoRect(size, padding);

    final words = details(context, sideBySide, large);

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          Positioned.fill(
            // Without frost only the logo's box is ever seen: nothing else
            // of the wall is drawn.
            child: ClipRect(
              clipper: frosted ? null : _BoxClipper(logoRect),
              child: PosterWall(
                scale: _wallScale(size, logoRect),
                // A row of movies through the middle of the logo.
                focus: logoRect.center.dy / size.height,
              ),
            ),
          ),

          if (!frosted)
            Positioned.fill(
              child: CustomPaint(painter: _BlackAroundLogo(logoRect)),
            )
          else ...[
          // Frost over the whole wall, with the icon's silhouette left
          // clear. Where the phone has the app's glass turned down (too
          // slow, saving power, or a TV), solid black stands in for the
          // blur: the posters only through the icon.
          Positioned.fill(
            child: ClipPath(
              clipper: _FrostClipper(logoRect),
              clipBehavior: Clip.antiAlias,
              child: ValueListenableBuilder<bool>(
                valueListenable: VisualEffectsService().reduceGlass,
                builder: (context, reduced, _) => reduced
                    ? const ColoredBox(color: Colors.black)
                    : BackdropFilter(
                        filter: ui.ImageFilter.blur(sigmaX: 36, sigmaY: 36),
                        child: ColoredBox(
                          color: Colors.black.withValues(alpha: 0.35),
                        ),
                      ),
              ),
            ),
          ),

          // A little darker behind the words, so they read on the frost.
          Positioned.fill(
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: sideBySide
                      ? LinearGradient(
                          colors: [
                            Colors.black.withValues(alpha: 0.0),
                            Colors.black.withValues(alpha: 0.45),
                          ],
                          stops: const [0.55, 1.0],
                        )
                      : LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            Colors.black.withValues(alpha: 0.0),
                            Colors.black.withValues(alpha: 0.55),
                          ],
                          stops: const [0.5, 1.0],
                        ),
                ),
              ),
            ),
          ),
          ],

          if (sideBySide)
            Positioned(
              left: size.width * 0.55,
              top: 0,
              right: 0,
              bottom: 0,
              child: FadeTransition(
                opacity: opacity,
                child: Padding(
                  padding: EdgeInsets.symmetric(
                      horizontal: 64, vertical: fitWords ? 32 : 0),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 560),
                      child: words,
                    ),
                  ),
                ),
              ),
            )
          else
            Positioned(
              left: 0,
              right: 0,
              // Kept below the logo: the words' room ends there.
              top: fitWords ? logoRect.bottom + 8 : null,
              bottom: 0,
              child: FadeTransition(
                opacity: opacity,
                child: Align(
                  alignment: Alignment.bottomCenter,
                  child: Padding(
                    // Low on the screen, away from the logo.
                    padding: EdgeInsets.fromLTRB(
                        32, 0, 32, (large ? 40 : 20) + padding.bottom),
                    child: words,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// The frost's shape: all of it except the app icon's silhouette in
/// [logoRect].
class _FrostClipper extends CustomClipper<Path> {
  final Rect logoRect;

  const _FrostClipper(this.logoRect);

  @override
  Path getClip(Size size) => Path.combine(
        PathOperation.difference,
        Path()..addRect(Offset.zero & size),
        AppIcon.silhouetteIn(logoRect.size).shift(logoRect.topLeft),
      );

  @override
  bool shouldReclip(_FrostClipper old) => old.logoRect != logoRect;
}

/// Only [box], for the wall behind the black.
class _BoxClipper extends CustomClipper<Rect> {
  final Rect box;

  const _BoxClipper(this.box);

  @override
  Rect getClip(Size size) => box;

  @override
  bool shouldReclip(_BoxClipper old) => old.box != box;
}

/// Solid black, the icon's silhouette in [logoRect] left clear.
class _BlackAroundLogo extends CustomPainter {
  final Rect logoRect;

  const _BlackAroundLogo(this.logoRect);

  @override
  void paint(Canvas canvas, Size size) => canvas.drawPath(
        _FrostClipper(logoRect).getClip(size),
        Paint()..color = Colors.black,
      );

  @override
  bool shouldRepaint(_BlackAroundLogo old) => old.logoRect != logoRect;
}
