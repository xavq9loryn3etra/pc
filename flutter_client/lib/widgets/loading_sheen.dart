import 'package:flutter/material.dart';

/// A picture's box while it loads: dark grey with a lighter band sweeping
/// across, as Shimmer.fromColors over a plain box — but painted straight,
/// as one rectangle. Shimmer draws its child to a layer of its own and
/// colours that, and again to fade it out over the picture: two layers for
/// every poster loading, each a good half a millisecond a frame on a
/// Galaxy S10 (2 Jan 2027), with a dozen of them on screen.
class LoadingSheen extends StatefulWidget {
  const LoadingSheen({super.key});

  @override
  State<LoadingSheen> createState() => _LoadingSheenState();
}

class _LoadingSheenState extends State<LoadingSheen>
    with SingleTickerProviderStateMixin {
  // Shimmer's own pace.
  late final _sweep = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1500),
  )..repeat();

  @override
  void dispose() {
    _sweep.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => CustomPaint(
        size: Size.infinite,
        painter: _SheenPainter(_sweep),
      );
}

class _SheenPainter extends CustomPainter {
  final Animation<double> sweep;

  _SheenPainter(this.sweep) : super(repaint: sweep);

  static final _base = Colors.grey[900]!;
  static final _band = Colors.grey[800]!;

  // Shimmer.fromColors' gradient.
  static final _gradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.centerRight,
    colors: [_base, _base, _band, _base, _base],
    stops: const [0.0, 0.35, 0.5, 0.65, 1.0],
  );

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final w = size.width;
    // From a width to the left of the box to a width to its right.
    final dx = -w + 2 * w * sweep.value;
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = _gradient
            .createShader(Rect.fromLTWH(dx - w, 0, 3 * w, size.height)),
    );
  }

  @override
  bool shouldRepaint(_SheenPainter old) => old.sweep != sweep;
}
