import 'package:flutter/material.dart';
import 'package:flutter_client/widgets/skeletons.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets("the title page's placeholder fades by its own colours",
      (tester) async {
    Future<List<double>> shapes(double opacity) async {
      await tester.pumpWidget(MaterialApp(
        home: SkeletonDetails(animate: false, opacity: opacity),
      ));
      return [
        for (final c in tester.widgetList<Container>(find.descendant(
            of: find.byType(SkeletonDetails), matching: find.byType(Container))))
          (c.color ?? (c.decoration! as BoxDecoration).color!).a,
      ];
    }

    expect(await shapes(1), everyElement(1));
    final half = await shapes(0.5);
    expect(half.length, greaterThan(4));
    expect(half, everyElement(closeTo(0.5, 0.01)));
    expect(await shapes(0), everyElement(0));
    // (A layer of its own stuttered on phones: see DetailsScreen.)
    expect(find.byType(Opacity), findsNothing);
  });
}
