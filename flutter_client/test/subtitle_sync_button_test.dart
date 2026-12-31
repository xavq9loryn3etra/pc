import 'package:flutter/material.dart';
import 'package:flutter_client/widgets/glass_blur.dart';
import 'package:flutter_client/widgets/player_settings_panel.dart';
import 'package:flutter_test/flutter_test.dart';

/// The sync button inside the player's Subtitles button (see
/// GlassPillButton.action).
void main() {
  for (final width in [1200.0, 850.0]) {
    testWidgets('sits evenly in the round end, its own button ($width wide)',
        (tester) async {
      tester.view.physicalSize = Size(width, 500);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      var synced = 0, opened = 0;
      Widget page({required bool syncing}) => MaterialApp(
            home: Center(
              child: GlassPillButton(
                icon: Icons.subtitles_rounded,
                label: 'Subtitles',
                onPressed: () => opened++,
                action: SubtitleSyncButton(
                    syncing: syncing, onPressed: () => synced++),
              ),
            ),
          );
      await tester.pumpWidget(page(syncing: false));
      final pill = tester.getRect(find.byType(GlassPillButton));
      final sync = tester.getRect(find.byType(SubtitleSyncButton));
      expect(sync.width, sync.height);
      expect(sync.center.dy, closeTo(pill.center.dy, 0.6));
      expect(pill.right - sync.right, closeTo(sync.top - pill.top, 1.5));

      await tester.tap(find.byType(SubtitleSyncButton));
      expect((synced, opened), (1, 0));
      await tester.tap(find.text('Subtitles'));
      expect((synced, opened), (1, 1));

      // Syncing already: pressing it does nothing.
      await tester.pumpWidget(page(syncing: true));
      await tester.tap(find.byType(SubtitleSyncButton));
      expect((synced, opened), (1, 1));
    });
  }
}
