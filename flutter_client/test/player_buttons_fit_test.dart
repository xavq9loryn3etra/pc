import 'package:flutter/material.dart';
import 'package:flutter_client/widgets/glass_blur.dart';
import 'package:flutter_client/widgets/player_settings_panel.dart';
import 'package:flutter_client/widgets/quality_icon.dart';
import 'package:flutter_test/flutter_test.dart';

/// The player's row of buttons, a phone's too (owner, 1 Jan 2027: no
/// Settings menu): where they don't all fit, some lose their label rather
/// than all of them shrinking.
void main() {
  // In the order they keep their labels.
  const labels = ['Subtitles', 'Full HD', 'Audio', 'Episodes', 'Next', 'Size'];

  for (final screen in [1400.0, 850.0]) {
    testWidgets('as many labels as fit, no fewer ($screen wide)',
        (tester) async {
      tester.view.physicalSize = Size(screen, 400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      // The row's own width, with its first [shown] labels.
      Future<double> rowWidth(int shown) async {
        await tester.pumpWidget(MaterialApp(
          home: Material(
            child: Center(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(key: const Key('row'), children: [
                  for (final (i, label) in labels.indexed) ...[
                    if (i > 0) const SizedBox(width: 10),
                    GlassPillButton(
                      icon: Icons.hd_rounded,
                      label: label,
                      iconOnly: i >= shown,
                      onPressed: () {},
                      action: i > 0
                          ? null
                          : SubtitleSyncButton(
                              syncing: false, onPressed: () {}),
                    ),
                  ],
                ]),
              ),
            ),
          ),
        ));
        await tester.pumpAndSettle();
        return tester.getSize(find.byKey(const Key('row'))).width;
      }

      final widths = [
        for (var n = 0; n <= labels.length; n++) await rowWidth(n)
      ];
      final context = tester.element(find.byKey(const Key('row')));
      int fit(double width) => GlassPillButton.labelsThatFit(context, labels,
          width: width, gap: 10, other: 32);

      for (var n = 1; n <= labels.length; n++) {
        // Never more than there's room for, and with a little to spare,
        // that many.
        expect(widths[fit(widths[n] - 1)], lessThanOrEqualTo(widths[n]));
        expect(fit(widths[n] + 12), greaterThanOrEqualTo(n));
      }
      expect(fit(0), 0);
    });
  }

  testWidgets('just its icon: as tall as the rest, still named and pressed',
      (tester) async {
    final semantics = tester.ensureSemantics();
    var pressed = 0;
    await tester.pumpWidget(MaterialApp(
      home: Center(
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          GlassPillButton(icon: Icons.crop, label: 'With', onPressed: () {}),
          GlassPillButton(
              icon: Icons.fit_screen,
              label: 'Video Size',
              iconOnly: true,
              onPressed: () => pressed++),
        ]),
      ),
    ));
    final pills = find.byType(GlassPillButton);
    final circle = tester.getSize(pills.at(1));
    expect(circle.height, closeTo(tester.getSize(pills.at(0)).height, 0.01));
    expect(circle.width, circle.height);
    expect(
        circle.width,
        closeTo(
            GlassPillButton.circleWidth(tester.element(pills.at(1))), 0.01));
    expect(find.text('Video Size'), findsNothing);
    expect(find.bySemanticsLabel('Video Size'), findsOneWidget);
    await tester.tap(pills.at(1));
    expect(pressed, 1);
    semantics.dispose();
  });

  testWidgets('the quality playing, as an icon in a circle', (tester) async {
    expect([for (var tier = 4; tier >= 0; tier--) QualityIcon.nameFor(tier)],
        ['4K', 'FHD', 'HD', 'SD', null]);
    final semantics = tester.ensureSemantics();
    for (var tier = 0; tier <= 4; tier++) {
      await tester.pumpWidget(MaterialApp(
        home: Center(
          child: GlassPillButton(
            label: 'Quality: Full HD',
            iconOnly: true,
            iconWidget: QualityIcon(tier: tier),
            onPressed: () {},
          ),
        ),
      ));
      final circle = tester.getSize(find.byType(GlassPillButton));
      final icon = tester.getSize(find.byType(QualityIcon));
      expect(circle.width, circle.height);
      // Inside it, corners and all.
      expect(Offset(icon.width, icon.height).distance, lessThan(circle.width));
      // A copy whose quality isn't known: a plain icon instead.
      expect(find.byType(Icon), tier == 0 ? findsOneWidget : findsNothing);
      expect(find.bySemanticsLabel('Quality: Full HD'), findsOneWidget);
    }
    semantics.dispose();
  });
}
