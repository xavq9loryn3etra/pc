import 'package:flutter/material.dart';
import 'package:flutter_client/screens/update_overlay.dart';
import 'package:flutter_client/services/app_update_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets(
      "the small update's page opens, once, though its pictures aren't ready",
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    late BuildContext context;
    await tester.pumpWidget(MaterialApp(home: Builder(builder: (c) {
      context = c;
      return const SizedBox();
    })));
    // In a test the pictures never finish decoding.
    UpdateOverlay.openSmall(context, const AppUpdate('9.9.9', []));
    UpdateOverlay.openSmall(context, const AppUpdate('9.9.9', []));
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump(const Duration(seconds: 1));
    expect(tester.takeException(), isNull);
    expect(find.byType(UpdateOverlay, skipOffstage: false), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}
