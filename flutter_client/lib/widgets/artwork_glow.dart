import 'dart:ui' as ui;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import 'image_precache.dart';

/// A title's artwork as a soft wash of its colours, Apple TV style: what
/// the details page's header and the home hero melt their picture into,
/// under their title and buttons. Blurred by decoding the image tiny and
/// stretching it — the same stand-in for a live blur as EpisodeBackdrop —
/// so scrolling costs nothing. Not colour-boosted like the glass: it's
/// background to buttons, and vivid colours competed with them.
class ArtworkGlow extends StatelessWidget {
  final String url;

  const ArtworkGlow({super.key, required this.url});

  // So few pixels that no shapes survive the stretch, only the colours:
  // at 24, figures and spots still showed through.
  static const _decodeWidth = 6;

  /// Decodes [url]'s glow into the image cache, keyed as the widget looks
  /// it up, so it paints on its first frame. Worth doing ahead: the tiny
  /// result still means decoding the whole full-size picture, ~100ms on a
  /// Galaxy S10, which otherwise landed as the page appeared.
  static Future<void> precache(BuildContext context, String url) =>
      precacheNetworkImage(context, url, cacheWidth: _decodeWidth);

  /// The tiny copy [precache] makes: also enough to tell how bright the
  /// picture is (see PictureBrightness).
  static ImageProvider tiny(String url) => ResizeImage.resizeIfNeeded(
      _decodeWidth, null, CachedNetworkImageProvider(url));

  @override
  Widget build(BuildContext context) {
    if (url.isEmpty || url.toLowerCase().endsWith('.svg')) {
      return const SizedBox.shrink();
    }
    return CachedNetworkImage(
      imageUrl: url,
      memCacheWidth: _decodeWidth,
      fit: BoxFit.cover,
      // Smooth (bicubic) upscaling turns the tiny decode into a soft blur
      // rather than visible blocks.
      filterQuality: FilterQuality.high,
      fadeInDuration: Duration.zero,
      placeholder: (_, __) => const SizedBox.shrink(),
      errorWidget: (_, __, ___) => const SizedBox.shrink(),
    );
  }
}

/// [url]'s picture covering its box (as BoxFit.cover at [alignment]) and
/// fading out from [fadeFrom] of the way down to nothing at [fadeTo] (the
/// bottom, by default) — how the hero headers melt their picture into an
/// [ArtworkGlow] under it, and watch-history posters into their blurred
/// strip. Decoded at [cacheWidth] / [cacheHeight], keyed as a
/// CachedNetworkImage of that size (see precacheNetworkImage).
///
/// Drawn in one pass, the fade carried by the corners of the shape the
/// picture is drawn on. A ShaderMask did the same by drawing the picture
/// to an offscreen layer and masking that, on every frame it showed —
/// the bulk of the stutter as a details page appeared, and a cost on every
/// frame of scrolling.
class FadingCoverImage extends StatefulWidget {
  final String url;
  final int? cacheWidth;
  final int? cacheHeight;
  final Alignment alignment;
  final double fadeFrom;
  final double fadeTo;

  /// How solid the picture is at its most (an episode that isn't out yet
  /// is drawn at half).
  final double opacity;

  /// Without its colours.
  final bool grey;

  /// How long it takes to appear, when it wasn't ready at once.
  final Duration fadeIn;

  const FadingCoverImage({
    super.key,
    required this.url,
    this.cacheWidth,
    this.cacheHeight,
    this.alignment = Alignment.center,
    this.fadeFrom = 0.55,
    this.fadeTo = 1,
    this.opacity = 1,
    this.grey = false,
    this.fadeIn = Duration.zero,
  });

  /// A picture already in hand drawn the same way (see EffectsRehearsal).
  static Widget sample(ui.Image image) => CustomPaint(
        size: Size.infinite,
        painter: _FadingCoverPainter(
            image, Alignment.center, 0.55, 1, const AlwaysStoppedAnimation(1)),
      );

  @override
  State<FadingCoverImage> createState() => _FadingCoverImageState();
}

class _FadingCoverImageState extends State<FadingCoverImage>
    with SingleTickerProviderStateMixin {
  ImageStream? _stream;
  // What's drawn: the picture, or its copy without colours ([_toGrey]).
  ui.Image? _image;
  late final AnimationController _shown;

  @override
  void initState() {
    super.initState();
    _shown = AnimationController(vsync: this, value: 1);
  }

  late final _listener = ImageStreamListener(
    (info, atOnce) {
      final picture = info.image.clone();
      info.dispose();
      widget.grey ? _toGrey(picture, atOnce) : _show(picture, atOnce);
    },
    // Fails quietly: the glow under it shows on its own.
    onError: (_, __) {},
  );

  void _show(ui.Image image, bool atOnce) {
    if (!mounted) {
      image.dispose();
      return;
    }
    if (_image == null && !atOnce && widget.fadeIn > Duration.zero) {
      _shown
        ..duration = widget.fadeIn
        ..forward(from: 0);
    }
    setState(() {
      _image?.dispose();
      _image = image;
    });
  }

  /// Takes [picture]'s colours out once, for good: a colour filter over it
  /// took a layer of its own on every frame.
  Future<void> _toGrey(ui.Image picture, bool atOnce) async {
    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawImage(
        picture, Offset.zero, Paint()..colorFilter = _greyscale);
    final drawing = recorder.endRecording();
    try {
      final grey = await drawing.toImage(picture.width, picture.height);
      _show(grey, atOnce);
    } catch (_) {
      // Fails quietly, as a picture that won't load.
    } finally {
      drawing.dispose();
      picture.dispose();
    }
  }

  static const _greyscale = ColorFilter.matrix([
    0.2126, 0.7152, 0.0722, 0, 0, //
    0.2126, 0.7152, 0.0722, 0, 0, //
    0.2126, 0.7152, 0.0722, 0, 0, //
    0, 0, 0, 1, 0, //
  ]);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _resolve();
  }

  @override
  void didUpdateWidget(FadingCoverImage old) {
    super.didUpdateWidget(old);
    if (old.url != widget.url ||
        old.cacheWidth != widget.cacheWidth ||
        old.cacheHeight != widget.cacheHeight) {
      _resolve();
    }
  }

  void _resolve() {
    final stream = ResizeImage.resizeIfNeeded(
      widget.cacheWidth,
      widget.cacheHeight,
      CachedNetworkImageProvider(widget.url),
    ).resolve(createLocalImageConfiguration(context));
    if (stream.key == _stream?.key) return;
    _stream?.removeListener(_listener);
    _stream = stream..addListener(_listener);
  }

  @override
  void dispose() {
    _stream?.removeListener(_listener);
    _image?.dispose();
    _shown.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final image = _image;
    if (image == null) return const SizedBox.expand();
    return CustomPaint(
      size: Size.infinite,
      painter: _FadingCoverPainter(
          image, widget.alignment, widget.fadeFrom, widget.fadeTo, _shown,
          most: widget.opacity),
    );
  }
}

class _FadingCoverPainter extends CustomPainter {
  final ui.Image image;
  final Alignment alignment;
  final double fadeFrom;
  final double fadeTo;
  final Animation<double> shown;
  final double most;

  _FadingCoverPainter(
      this.image, this.alignment, this.fadeFrom, this.fadeTo, this.shown,
      {this.most = 1})
      : super(repaint: shown);

  // The fade, top to bottom: (fraction of the height, opacity).
  List<(double, double)> get _stops =>
      [(0, 1), (fadeFrom, 1), (fadeTo, 0), if (fadeTo < 1) (1, 0)];

  @override
  void paint(Canvas canvas, Size size) {
    final solid = shown.value * most;
    if (size.isEmpty || solid <= 0) return;
    final imageSize = Size(image.width.toDouble(), image.height.toDouble());
    final fitted = applyBoxFit(BoxFit.cover, imageSize, size);
    // The part of the picture that covers the box.
    final source = alignment.inscribe(fitted.source, Offset.zero & imageSize);

    // Two vertices (left, right) per stop; a quad between each pair of
    // stops. Each vertex's colour carries the fade's opacity there, which
    // the GPU blends smoothly between them.
    final positions = <Offset>[];
    final textureCoordinates = <Offset>[];
    final colors = <Color>[];
    for (final (at, opacity) in _stops) {
      final y = size.height * at;
      final sourceY = source.top + source.height * at;
      final color = Colors.white.withValues(alpha: opacity * solid);
      positions.addAll([Offset(0, y), Offset(size.width, y)]);
      textureCoordinates.addAll(
          [Offset(source.left, sourceY), Offset(source.right, sourceY)]);
      colors.addAll([color, color]);
    }
    final indices = <int>[
      for (var i = 0; i < _stops.length - 1; i++) ...[
        2 * i, 2 * i + 1, 2 * i + 2, //
        2 * i + 1, 2 * i + 3, 2 * i + 2,
      ],
    ];
    final vertices = ui.Vertices(
      VertexMode.triangles,
      positions,
      textureCoordinates: textureCoordinates,
      colors: colors,
      indices: indices,
    );
    final paint = Paint()
      ..shader = ImageShader(
        image,
        TileMode.clamp,
        TileMode.clamp,
        Matrix4.identity().storage,
        // Not medium: it's decoded at the size it's shown, and medium has
        // the GPU build scaled-down copies of the whole picture on upload.
        filterQuality: FilterQuality.low,
      );
    // Modulate: the picture's colour times the vertex colour — white at
    // the fade's opacity.
    canvas.drawVertices(vertices, BlendMode.modulate, paint);
    vertices.dispose();
  }

  @override
  bool shouldRepaint(_FadingCoverPainter old) =>
      old.image != image ||
      old.alignment != alignment ||
      old.fadeFrom != fadeFrom ||
      old.fadeTo != fadeTo ||
      old.shown != shown ||
      old.most != most;
}
