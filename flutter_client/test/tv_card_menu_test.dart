import 'package:flutter/material.dart';
import 'package:flutter_client/models/movie.dart';
import 'package:flutter_client/services/tv_device.dart';
import 'package:flutter_client/widgets/card_menu.dart';
import 'package:flutter_client/widgets/movie_poster.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    TvDevice.debugIsTv = true;
  });
  tearDown(() => TvDevice.debugIsTv = false);

  testWidgets(
      "on a TV, a Continue Watching card's \"i\" opens its menu, "
      'the remote on its first row', (tester) async {
    var pages = 0, removed = 0;
    final movie = Movie(
      id: '1',
      title: 'A Film',
      year: 2024,
      rating: '7.0',
      voteCount: 10,
      description: '',
      type: 'movie',
      inCinemas: false,
      progress: 0.3,
    );
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Center(
          child: MoviePoster(
            movie: movie,
            onTap: () => pages++,
            onPlay: () {},
            onMenu: (rect) => showCardMenu(
              context,
              anchor: rect,
              preview: const SizedBox(),
              actions: [
                CardMenuAction(
                  label: 'More Info',
                  icon: Icons.info_outline_rounded,
                  onSelected: () => pages++,
                ),
                CardMenuAction(
                  label: 'Remove from Continue Watching',
                  icon: Icons.remove_circle_outline_rounded,
                  destructive: true,
                  onSelected: () => removed++,
                ),
              ],
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.bySemanticsLabel('More Info'));
    await tester.pumpAndSettle();
    expect(find.text('Remove from Continue Watching'), findsOneWidget);
    expect(pages, 0, reason: "the menu, not the title's page");
    // The remote starts on More Info; down, then OK, removes it.
    final focused = FocusManager.instance.primaryFocus?.context;
    expect(
        focused != null &&
            find
                .ancestor(
                    of: find.text('More Info'), matching: find.byType(InkWell))
                .evaluate()
                .any((e) =>
                    e == focused ||
                    focused.findAncestorWidgetOfExactType<InkWell>() ==
                        e.widget),
        isTrue);
    await tester.tap(find.text('Remove from Continue Watching'));
    await tester.pumpAndSettle();
    expect(removed, 1);
  });
}
