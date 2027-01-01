import 'package:flutter/material.dart';

/// The quality playing as an icon, for the player's round quality button:
/// a white badge with SD, HD, FHD or 4K cut out of it (owner, 1 Jan 2027).
/// Drawn rather than written: Material has no FHD, and its HD's letters are
/// too small to read at this size. A copy whose quality isn't known has a
/// plain screen icon.
class QualityIcon extends StatelessWidget {
  /// As StreamResolver.tierOf: 4 Ultra HD, 3 Full HD, 2 HD, 1 SD.
  final int tier;

  /// As the icons beside it (16 in the player's smaller buttons).
  final double size;

  const QualityIcon({super.key, required this.tier, this.size = 16});

  static String? nameFor(int tier) =>
      const {4: '4K', 3: 'FHD', 2: 'HD', 1: 'SD'}[tier];

  @override
  Widget build(BuildContext context) {
    final name = nameFor(tier);
    if (name == null) {
      return Icon(Icons.display_settings_rounded,
          color: Colors.white, size: size);
    }
    final scale = size / 16;
    return CustomPaint(
      size: Size((name.length == 3 ? 22 : 19) * scale, 14 * scale),
      painter: _QualityPainter(name),
    );
  }
}

class _QualityPainter extends CustomPainter {
  final String name;

  const _QualityPainter(this.name);

  @override
  void paint(Canvas canvas, Size size) {
    // Drawn 14 tall, whatever the size.
    final scale = size.height / 14;
    final box = Offset.zero & Size(size.width / scale, 14);
    final three = name.length == 3;
    final width = three ? 3.5 : 4.4;
    final gap = three ? 2.5 : 3.0;
    const height = 6.4;
    final all = width * name.length + gap * (name.length - 1);

    final letters = Path();
    for (var i = 0; i < name.length; i++) {
      _letter(
        letters,
        name[i],
        Rect.fromLTWH((box.width - all) / 2 + i * (width + gap),
            (box.height - height) / 2, width, height),
      );
    }

    canvas.save();
    canvas.scale(scale);
    canvas.saveLayer(box, Paint());
    canvas.drawRRect(
      RRect.fromRectAndRadius(box, const Radius.circular(3.6)),
      Paint()..color = Colors.white,
    );
    canvas.drawPath(
      letters,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = three ? 1.35 : 1.6
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..blendMode = BlendMode.clear,
    );
    canvas.restore();
    canvas.restore();
  }

  /// Adds [letter]'s strokes to [path], filling [box].
  static void _letter(Path path, String letter, Rect box) {
    double x(double v) => box.left + v * box.width;
    double y(double v) => box.top + v * box.height;
    void move(double a, double b) => path.moveTo(x(a), y(b));
    void line(double a, double b) => path.lineTo(x(a), y(b));
    void curve(double a, double b, double c, double d, double e, double f) =>
        path.cubicTo(x(a), y(b), x(c), y(d), x(e), y(f));
    switch (letter) {
      case 'H':
        move(0, 0);
        line(0, 1);
        move(1, 0);
        line(1, 1);
        move(0, 0.5);
        line(1, 0.5);
      case 'F':
        move(0.95, 0);
        line(0, 0);
        line(0, 1);
        move(0, 0.5);
        line(0.8, 0.5);
      case 'D':
        move(0, 0);
        line(0, 1);
        line(0.35, 1);
        curve(1.22, 1, 1.22, 0, 0.35, 0);
        path.close();
      case 'S':
        move(0.97, 0.17);
        curve(0.8, -0.07, 0, -0.1, 0, 0.26);
        curve(0, 0.58, 1, 0.42, 1, 0.74);
        curve(1, 1.1, 0.2, 1.07, 0, 0.83);
      case '4':
        move(0.74, 1);
        line(0.74, 0);
        line(0, 0.7);
        line(1, 0.7);
      case 'K':
        move(0, 0);
        line(0, 1);
        move(0.95, 0);
        line(0.02, 0.6);
        move(0.36, 0.4);
        line(1, 1);
    }
  }

  @override
  bool shouldRepaint(_QualityPainter old) => old.name != name;
}
