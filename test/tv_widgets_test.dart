import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nova_iptv/core/widgets/tv_focusable.dart';

void main() {
  group('TvFocusable Tests', () {
    testWidgets('activates via remote Enter key', (tester) async {
      bool pressed = false;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TvFocusable(
              autofocus: true,
              onPressed: () => pressed = true,
              child: const Text('Focus Me'),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Focus Me'), findsOneWidget);

      // Send remote Enter key
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();

      expect(pressed, isTrue);
    });

    testWidgets('activates via remote Select key', (tester) async {
      bool pressed = false;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TvFocusable(
              autofocus: true,
              onPressed: () => pressed = true,
              child: const Text('Select Me'),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Send remote Select key (DPAD_CENTER)
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pumpAndSettle();

      expect(pressed, isTrue);
    });
  });

  group('TvBackButton Tests', () {
    testWidgets('renders circular chevron icon and responds to tap', (tester) async {
      bool popped = false;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            appBar: AppBar(
              leading: TvBackButton(
                onPressed: () => popped = true,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.arrow_back_ios_new_rounded), findsOneWidget);

      await tester.tap(find.byType(TvBackButton));
      await tester.pumpAndSettle();

      expect(popped, isTrue);
    });
  });

  group('TvTextField Tests', () {
    testWidgets('renders and handles input typing correctly', (tester) async {
      final controller = TextEditingController();

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TvTextField(
              controller: controller,
              hintText: 'Search channel or movie...',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Search channel or movie...'), findsOneWidget);

      // Tap to activate editing mode (finger click on mobile / touchscreen)
      await tester.tap(find.byType(TextField));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'Al Jazeera');
      await tester.pumpAndSettle();

      expect(controller.text, equals('Al Jazeera'));
      controller.dispose();
    });

    testWidgets('activates via remote Select / Enter key and accepts text', (tester) async {
      final controller = TextEditingController();
      final focusNode = FocusNode();

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TvTextField(
              controller: controller,
              focusNode: focusNode,
              hintText: 'Remote Input',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Focus the field via remote navigation
      focusNode.requestFocus();
      await tester.pumpAndSettle();

      // Press remote Select/OK key to activate editing
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pumpAndSettle();

      // Enter text
      await tester.enterText(find.byType(TextField), 'Sports HD');
      await tester.pumpAndSettle();

      expect(controller.text, equals('Sports HD'));

      controller.dispose();
      focusNode.dispose();
    });

    testWidgets('D-Pad Down moves focus out of TvTextField to the next widget below', (tester) async {
      final textController = TextEditingController();
      final textFocusNode = FocusNode();
      final buttonFocusNode = FocusNode();

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                TvTextField(
                  controller: textController,
                  focusNode: textFocusNode,
                  hintText: 'Field 1',
                ),
                TvFocusable(
                  focusNode: buttonFocusNode,
                  child: const Text('Next Item Below'),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Focus the text field
      textFocusNode.requestFocus();
      await tester.pumpAndSettle();
      expect(textFocusNode.hasFocus, isTrue);
      expect(buttonFocusNode.hasFocus, isFalse);

      // Press D-Pad Down: Must escape text field and focus the widget below
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();

      expect(buttonFocusNode.hasFocus, isTrue);

      textController.dispose();
      textFocusNode.dispose();
      buttonFocusNode.dispose();
    });

    testWidgets('D-Pad Up moves focus out of TvTextField to the widget above', (tester) async {
      final textController = TextEditingController();
      final topFocusNode = FocusNode();
      final textFocusNode = FocusNode();

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                TvFocusable(
                  focusNode: topFocusNode,
                  child: const Text('Top Tab Item'),
                ),
                TvTextField(
                  controller: textController,
                  focusNode: textFocusNode,
                  hintText: 'Field Below',
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Focus the text field
      textFocusNode.requestFocus();
      await tester.pumpAndSettle();
      expect(textFocusNode.hasFocus, isTrue);

      // Press D-Pad Up: Must escape text field and focus the widget above
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pumpAndSettle();

      expect(topFocusNode.hasFocus, isTrue);

      textController.dispose();
      topFocusNode.dispose();
      textFocusNode.dispose();
    });
  });
}
