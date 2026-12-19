import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nova_iptv/core/widgets/tv_focusable.dart';

void main() {
  testWidgets('TvFocusable renders child and responds to tap/activation', (WidgetTester tester) async {
    bool wasPressed = false;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: TvFocusable(
              autofocus: true,
              onPressed: () {
                wasPressed = true;
              },
              child: const Text('TV Channel Item'),
            ),
          ),
        ),
      ),
    );

    expect(find.text('TV Channel Item'), findsOneWidget);

    // Tap to activate
    await tester.tap(find.text('TV Channel Item'));
    await tester.pumpAndSettle();

    expect(wasPressed, isTrue);
  });
}
