import 'package:flutter/material.dart';
import 'package:flutter_client/services/visual_effects_service.dart';
import 'package:flutter_client/widgets/ask_orb.dart';
import 'package:flutter_client/widgets/screen_shade.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final slow = VisualEffectsService().slowDevice;
  tearDown(() => slow.value = false);

  const page = MaterialApp(
    home: Stack(children: [
      TabGlow(colors: [Colors.red, Colors.green, Colors.blue]),
      AskOrb(size: 52),
    ]),
  );

  testWidgets('the colours drift on a device that keeps up', (tester) async {
    await tester.pumpWidget(page);
    expect(AskClock.running, isTrue);
    await tester.pumpWidget(const SizedBox());
    expect(AskClock.running, isFalse);
  });

  testWidgets('they keep still on a slow one, and are still there',
      (tester) async {
    slow.value = true;
    await tester.pumpWidget(page);
    await tester.pump(const Duration(seconds: 2)); // The glow's bloom.
    expect(AskClock.running, isFalse);
    expect(find.byType(AskOrb), findsOneWidget);
    expect(tester.binding.hasScheduledFrame, isFalse);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('they stop when a device is found slow partway, and start again',
      (tester) async {
    await tester.pumpWidget(page);
    expect(AskClock.running, isTrue);
    slow.value = true;
    expect(AskClock.running, isFalse);
    slow.value = false;
    expect(AskClock.running, isTrue);
    await tester.pumpWidget(const SizedBox());
  });
}
