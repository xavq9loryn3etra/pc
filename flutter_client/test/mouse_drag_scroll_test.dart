import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_client/widgets/mouse_drag_scroll.dart';
import 'package:flutter_test/flutter_test.dart';

/// Lists as the app has them on a computer: they don't take a mouse
/// themselves (no mouse in the scroll behaviour's drag devices — Flutter's
/// default), MouseDragScroll around them all.
Widget _app(Widget child) => MaterialApp(
      scrollBehavior: const MaterialScrollBehavior(),
      home: MouseDragScroll(child: Scaffold(body: child)),
    );

void main() {
  late int taps;
  late ScrollController down;
  late ScrollController across;

  setUp(() {
    taps = 0;
    down = ScrollController();
    across = ScrollController();
  });

  Widget page() => ListView(
        controller: down,
        children: [
          SizedBox(
            height: 200,
            child: ListView(
              controller: across,
              scrollDirection: Axis.horizontal,
              children: [
                for (var i = 0; i < 20; i++)
                  SizedBox(
                    width: 150,
                    child: InkWell(
                      key: ValueKey('card$i'),
                      onTap: () => taps++,
                      child: Text('card $i'),
                    ),
                  ),
              ],
            ),
          ),
          for (var i = 0; i < 40; i++)
            SizedBox(
              height: 100,
              child: InkWell(onTap: () => taps++, child: Text('row $i')),
            ),
        ],
      );

  Future<TestGesture> press(WidgetTester tester, Offset at) =>
      tester.startGesture(at, kind: PointerDeviceKind.mouse);

  testWidgets('a click that slips a few pixels still clicks', (tester) async {
    await tester.pumpWidget(_app(page()));
    final at = tester.getCenter(find.byKey(const ValueKey('card1')));
    for (final slip in const [Offset(1, 1), Offset(3, -2), Offset(-5, 4)]) {
      final g = await press(tester, at);
      await g.moveBy(slip);
      await g.up();
      await tester.pumpAndSettle();
    }
    expect(taps, 3);
    expect(down.offset, 0);
    expect(across.offset, 0);
  });

  testWidgets('a mouse drag down the page scrolls it, without a click',
      (tester) async {
    await tester.pumpWidget(_app(page()));
    final g = await press(tester, const Offset(400, 400));
    for (var i = 0; i < 10; i++) {
      await g.moveBy(const Offset(0, -20));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await g.up();
    await tester.pumpAndSettle();
    expect(down.offset, greaterThanOrEqualTo(200));
    expect(across.offset, 0);
    expect(taps, 0);
  });

  testWidgets('a sideways drag on a row scrolls the row, not the page',
      (tester) async {
    await tester.pumpWidget(_app(page()));
    final at = tester.getCenter(find.byKey(const ValueKey('card2')));
    final g = await press(tester, at);
    for (var i = 0; i < 10; i++) {
      await g.moveBy(const Offset(-20, 1));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await g.up();
    await tester.pumpAndSettle();
    expect(across.offset, greaterThanOrEqualTo(200));
    expect(down.offset, 0);
    expect(taps, 0);
  });

  testWidgets('a finger still swipes as before', (tester) async {
    await tester.pumpWidget(_app(page()));
    await tester.drag(find.text('row 3'), const Offset(0, -300));
    await tester.pumpAndSettle();
    expect(down.offset, greaterThan(250));
  });

  testWidgets('a page view snaps to a page after a mouse drag',
      (tester) async {
    final pages = PageController();
    await tester.pumpWidget(_app(PageView(
      controller: pages,
      children: [
        for (var i = 0; i < 3; i++) Center(child: Text('page $i')),
      ],
    )));
    final g = await press(tester, const Offset(600, 300));
    for (var i = 0; i < 25; i++) {
      await g.moveBy(const Offset(-20, 0));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await g.up();
    await tester.pumpAndSettle();
    expect(pages.page, 1);
  });
}
