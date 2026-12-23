import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// The app opens on the label maker. This takes the one tap to the coffee side.
///
/// Fixed pumps, not pumpAndSettle: the coffee opening screen pulses forever
/// while a session is still being restored.
Future<void> openCoffee(WidgetTester tester) async {
  await tester.pump();
  await tester.tap(find.byKey(const Key('open-coffee')));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 600));
}
