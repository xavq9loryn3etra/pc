import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_client/widgets/pixel_snap.dart';

/// Notes where it's painted.
class _Where extends CustomPainter {
  final List<double> seen;
  _Where(this.seen);

  @override
  void paint(Canvas canvas, Size size) =>
      seen.add(canvas.getTransform()[12]);

  @override
  bool shouldRepaint(_Where old) => true;
}

void main() {
  test('snaps to the nearest whole pixel of the screen', () {
    expect(RenderPixelSnap.snap(10.2, 1), 10);
    expect(RenderPixelSnap.snap(10.4, 2.5), closeTo(10.4, 1e-9));
    expect(RenderPixelSnap.snap(10.5, 2.5), closeTo(10.4, 1e-9));
    expect(RenderPixelSnap.snap(-33.3, 3) * 3, closeTo(-100, 1e-9));
    expect(RenderPixelSnap.snap(0, 3), 0);
  });

  testWidgets('a page slides in on whole pixels, and ends in place',
      (tester) async {
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    final nav = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
        MaterialApp(navigatorKey: nav, home: const Text('under')));
    nav.currentState!.push(SlidingPageRoute<void>(
        builder: (_) => const Scaffold(body: Text('over'))));
    await tester.pump();
    final box = find.byType(PixelSnap);
    var moved = 0;
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      expect(box, findsWidgets);
      if (tester.getTopLeft(find.text('over')).dx > 0) moved++;
    }
    expect(moved, greaterThan(3));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.text('over')).dx, 0);
    nav.currentState!.pop();
    await tester.pumpAndSettle();
    expect(find.text('over'), findsNothing);
    expect(tester.getTopLeft(find.text('under')).dx, 0);
  });

  testWidgets('what it holds is painted on whole pixels', (tester) async {
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.reset);
    final seen = <double>[];
    for (final dx in [0.1, 0.3, 7.13, -4.77]) {
      await tester.pumpWidget(Align(
        alignment: Alignment.topLeft,
        child: FractionalTranslation(
          translation: Offset(dx / 100, 0),
          child: PixelSnap(
            child: CustomPaint(
                painter: _Where(seen), size: const Size(100, 100)),
          ),
        ),
      ));
    }
    expect(seen, isNotEmpty);
    for (final x in seen) {
      expect(x * 2 - (x * 2).roundToDouble(), closeTo(0, 1e-6), reason: '$x');
    }
  });
}
