import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:expense_app/main.dart';

void main() {
  testWidgets('theme settings page renders', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: ThemeSettingsPage()),
    );

    expect(find.text('অ্যাপের রং'), findsOneWidget);
  });
}
