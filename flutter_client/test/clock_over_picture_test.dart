import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_client/theme/app_theme.dart';
import 'package:flutter_client/widgets/custom_app_bar.dart';
import 'package:flutter_client/widgets/picture_brightness.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets("Home's bar lets the picture under it colour the clock",
      (tester) async {
    tester.view.physicalSize = const Size(412, 900);
    tester.view.devicePixelRatio = 1;
    tester.view.padding = const FakeViewPadding(top: 30);
    addTearDown(tester.view.reset);
    final scroll = ScrollController();
    addTearDown(scroll.dispose);

    // A page bright for its first 300, as Home's: the app's own style
    // round it, the bar over it.
    await tester.pumpWidget(MaterialApp(
      builder: (context, child) => AnnotatedRegion<SystemUiOverlayStyle>(
        value: AppTheme.systemUiStyle,
        child: child!,
      ),
      home: Scaffold(
        extendBodyBehindAppBar: true,
        appBar: CustomAppBar(
            forceOpacity: 0,
            showActions: false,
            showModeSwitch: false,
            logoScroll: scroll),
        body: SingleChildScrollView(
          controller: scroll,
          child: Column(children: [
            AnnotatedRegion<SystemUiOverlayStyle>(
              value: PictureBrightness.darkClock,
              child: const SizedBox(height: 300, width: 412),
            ),
            const SizedBox(height: 2000),
          ]),
        ),
      ),
    ));
    await tester.pump();
    expect(SystemChrome.latestStyle?.statusBarIconBrightness, Brightness.dark);
    expect(SystemChrome.latestStyle?.statusBarBrightness, Brightness.light);

    scroll.jumpTo(400);
    await tester.pump();
    await tester.pump();
    expect(SystemChrome.latestStyle?.statusBarIconBrightness, Brightness.light);
  }, variant: const TargetPlatformVariant({TargetPlatform.android}));
}
