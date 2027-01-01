import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart' show SystemUiOverlayStyle;
import 'package:flutter/widgets.dart';

import '../theme/app_theme.dart';
import 'artwork_glow.dart';

/// How bright a picture is where the phone's clock and icons lie over it, so
/// they can be dark on a bright one (a white season picture hid them: owner,
/// 1 Jan 2027). Read from a copy of the picture a few pixels wide.
class PictureBrightness {
  final int width;
  final int height;

  /// The copy's pixels, 4 bytes each (red, green, blue, opacity).
  final Uint8List pixels;

  const PictureBrightness(this.width, this.height, this.pixels);

  /// Brighter than this (0 to 1), dark icons are easier to see.
  static const double brightFrom = 0.58;

  /// The phone's bars with a dark clock and icons, for over a bright picture.
  static final SystemUiOverlayStyle darkClock = AppTheme.systemUiStyle.copyWith(
    statusBarIconBrightness: Brightness.dark, // Android
    statusBarBrightness: Brightness.light, // iOS
  );

  /// Reads [picture]; null if it can't be loaded.
  static Future<PictureBrightness?> of(ImageProvider picture) async {
    final image = Completer<ui.Image?>();
    final stream = picture.resolve(ImageConfiguration.empty);
    final listener = ImageStreamListener(
      (info, _) {
        if (!image.isCompleted) {
          image.complete(info.image.clone());
        }
        info.dispose();
      },
      onError: (_, __) {
        if (!image.isCompleted) image.complete(null);
      },
    );
    stream.addListener(listener);
    final copy = await image.future;
    stream.removeListener(listener);
    if (copy == null) return null;
    try {
      final data = await copy.toByteData(format: ui.ImageByteFormat.rawRgba);
      return data == null
          ? null
          : PictureBrightness(
              copy.width, copy.height, data.buffer.asUint8List());
    } catch (_) {
      return null;
    } finally {
      copy.dispose();
    }
  }

  /// The brightness (0 to 1) [y] down a [box] the picture covers (as
  /// BoxFit.cover at [alignment]), in the thirds at its sides, where the
  /// clock and the icons are.
  double at(double y, Size box, Alignment alignment) {
    final whole = Size(width.toDouble(), height.toDouble());
    final shown = alignment.inscribe(
        applyBoxFit(BoxFit.cover, whole, box).source, Offset.zero & whole);
    final row = (shown.top + shown.height * (y / box.height).clamp(0.0, 1.0))
        .floor()
        .clamp(0, height - 1);
    var sum = 0.0;
    const across = [0.05, 0.15, 0.25, 0.75, 0.85, 0.95];
    for (final x in across) {
      final column = math.min(
          width - 1, math.max(0, (shown.left + shown.width * x).floor()));
      final i = (row * width + column) * 4;
      sum += 0.2126 * pixels[i] +
          0.7152 * pixels[i + 1] +
          0.0722 * pixels[i + 2];
    }
    return sum / across.length / 255;
  }

  /// The brightest spot (0 to 1) of the picture in [part] of a [box] it
  /// covers (as BoxFit.cover at [alignment]).
  double brightestIn(Rect part, Size box, Alignment alignment) {
    final whole = Size(width.toDouble(), height.toDouble());
    final shown = alignment.inscribe(
        applyBoxFit(BoxFit.cover, whole, box).source, Offset.zero & whole);
    int column(double x) => (shown.left + shown.width * x / box.width)
        .floor()
        .clamp(0, width - 1);
    int row(double y) => (shown.top + shown.height * y / box.height)
        .floor()
        .clamp(0, height - 1);
    var most = 0.0;
    for (var y = row(part.top); y <= row(part.bottom); y++) {
      for (var x = column(part.left); x <= column(part.right); x++) {
        final i = (y * width + x) * 4;
        most = math.max(
            most,
            0.2126 * pixels[i] +
                0.7152 * pixels[i + 1] +
                0.0722 * pixels[i + 2]);
      }
    }
    return most / 255;
  }
}

/// How strongly (0 to 1) the home's logo needs its soft dark shadow: none
/// over most pictures, all of it over a bright one, where the cream logo
/// nearly disappeared (owner, 1 Jan 2027).
class LogoShade extends ValueNotifier<double> {
  LogoShade() : super(0);

  String? _url;
  bool _disposed = false;

  /// The shadow over a picture this bright under the logo.
  static double over(double brightness) =>
      ((brightness - 0.5) / 0.2).clamp(0.0, 1.0);

  /// The picture under the logo is [url]'s now, covering [box] (as
  /// BoxFit.cover at [alignment]), the logo at [logo] on it.
  Future<void> follow(
      String url, Rect logo, Size box, Alignment alignment) async {
    if (url == _url) return;
    _url = url;
    final brightness = url.isEmpty || url.toLowerCase().endsWith('.svg')
        ? null
        : await PictureBrightness.of(ArtworkGlow.tiny(url));
    if (_disposed || url != _url) return;
    value = brightness == null
        ? 0
        : over(brightness.brightestIn(logo, box, alignment));
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

/// Marks the bright parts of [url]'s picture, drawn over this box (as
/// BoxFit.cover at [alignment]), so the phone's clock and icons are dark
/// while one of them is under them. The system looks for the mark at the
/// middle of the top of the screen in every frame, so it goes with the
/// picture as it's scrolled, or swiped for the next one.
class BrightPictureMarks extends StatefulWidget {
  final String url;
  final Alignment alignment;

  /// How dark the shading drawn over the picture is (0 to 1), [y] down it.
  final double Function(double y) shade;

  const BrightPictureMarks({
    super.key,
    required this.url,
    required this.alignment,
    required this.shade,
  });

  @override
  State<BrightPictureMarks> createState() => _BrightPictureMarksState();
}

class _BrightPictureMarksState extends State<BrightPictureMarks> {
  static const _strip = 20.0;

  PictureBrightness? _brightness;

  @override
  void initState() {
    super.initState();
    _read();
  }

  @override
  void didUpdateWidget(BrightPictureMarks old) {
    super.didUpdateWidget(old);
    if (old.url != widget.url) {
      _brightness = null;
      _read();
    }
  }

  Future<void> _read() async {
    final url = widget.url;
    if (url.isEmpty || url.toLowerCase().endsWith('.svg')) return;
    final brightness = await PictureBrightness.of(ArtworkGlow.tiny(url));
    if (mounted && url == widget.url) setState(() => _brightness = brightness);
  }

  @override
  Widget build(BuildContext context) {
    final brightness = _brightness;
    if (brightness == null) return const SizedBox.expand();
    return IgnorePointer(
      child: LayoutBuilder(builder: (context, constraints) {
        final box = constraints.biggest;
        bool bright(double y) =>
            brightness.at(y, box, widget.alignment) * (1 - widget.shade(y)) >
            PictureBrightness.brightFrom;
        // Strips of the same kind in a row are one.
        final marks = <(double, double)>[];
        for (var y = 0.0; y < box.height; y += _strip) {
          if (!bright(y + _strip / 2)) continue;
          if (marks.isNotEmpty && marks.last.$2 == y) {
            marks.last = (marks.last.$1, y + _strip);
          } else {
            marks.add((y, y + _strip));
          }
        }
        return Stack(
          children: [
            for (final (top, bottom) in marks)
              Positioned(
                top: top,
                left: 0,
                right: 0,
                height: bottom - top,
                child: AnnotatedRegion<SystemUiOverlayStyle>(
                  value: PictureBrightness.darkClock,
                  child: const SizedBox.expand(),
                ),
              ),
          ],
        );
      }),
    );
  }
}

/// [child] without a say in the colour of the phone's clock and icons: what's
/// under it decides (BrightPictureMarks).
class ClockFromBelow extends SingleChildRenderObjectWidget {
  const ClockFromBelow({super.key, super.child});

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderClockFromBelow();
}

class _RenderClockFromBelow extends RenderProxyBox {
  @override
  bool get alwaysNeedsCompositing => child != null;

  @override
  void paint(PaintingContext context, Offset offset) {
    if (child == null) return;
    final unmarked = (layer as _UnmarkedLayer?) ?? _UnmarkedLayer();
    context.pushLayer(unmarked, super.paint, offset);
    layer = unmarked;
  }
}

/// Draws as any layer; the system's look for a clock colour goes past it.
class _UnmarkedLayer extends ContainerLayer {
  @override
  bool findAnnotations<S extends Object>(
          AnnotationResult<S> result, Offset localPosition,
          {required bool onlyFirst}) =>
      false;
}
