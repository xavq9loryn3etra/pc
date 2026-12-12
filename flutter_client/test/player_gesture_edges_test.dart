import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_client/widgets/player_gesture_overlay.dart';

/// Brightness and volume swipes reach the black bars beside a film on a
/// phone held sideways: only a narrow strip at the very edge is left to the
/// phone's own gestures (owner, 12 Dec 2026).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const brightness = MethodChannel('github.com/aaassseee/screen_brightness');
  final calls = <String>[];

  setUp(() {
    calls.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(brightness, (call) async {
      calls.add(call.method);
      return 0.5;
    });
  });

  Future<void> swipeUpFrom(WidgetTester tester, double x) async {
    await tester.pumpWidget(MaterialApp(
      home: PlayerGestureOverlay(child: const SizedBox.expand()),
    ));
    await tester.timedDragFrom(
      Offset(x, 300),
      const Offset(0, -200),
      const Duration(milliseconds: 400),
    );
    await tester.pump(const Duration(seconds: 2));
  }

  bool brightnessSet() =>
      calls.any((m) => m.toLowerCase().contains('set'));

  testWidgets('a swipe in the black bar, 30 from the edge, sets brightness',
      (tester) async {
    await swipeUpFrom(tester, 30);
    expect(brightnessSet(), isTrue, reason: 'calls: $calls');
  });

  testWidgets('a swipe from the very edge is left to the phone',
      (tester) async {
    await swipeUpFrom(tester, 8);
    expect(brightnessSet(), isFalse, reason: 'calls: $calls');
  });
}
