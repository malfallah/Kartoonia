import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kartoonia/widgets/content_row.dart';
import 'package:kartoonia/widgets/focusable.dart';

/// Left/Right must stop at a row's ends, not jump into the row below.
void main() {
  Widget card(String id, FocusNode node) => Focusable(
        focusNode: node,
        onPressed: () {},
        builder: (_, _) => SizedBox(key: ValueKey(id), width: 230, height: 332),
      );

  Future<(List<FocusNode>, List<FocusNode>)> pump(
      WidgetTester tester, TextDirection dir) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final top = List.generate(3, (i) => FocusNode(debugLabel: 'top$i'));
    // The lower row is wider, so a card of it lies beyond the top row's end.
    final bottom = List.generate(7, (i) => FocusNode(debugLabel: 'bottom$i'));
    addTearDown(() {
      for (final n in [...top, ...bottom]) {
        n.dispose();
      }
    });
    await tester.pumpWidget(MaterialApp(
      home: Directionality(
        textDirection: dir,
        child: Material(
          child: ListView(children: [
            ContentRow(title: 'Top', cards: [
              for (var i = 0; i < 3; i++) card('t$i', top[i]),
            ]),
            ContentRow(title: 'Bottom', cards: [
              for (var i = 0; i < 7; i++) card('b$i', bottom[i]),
            ]),
          ]),
        ),
      ),
    ));
    return (top, bottom);
  }

  for (final dir in TextDirection.values) {
    testWidgets('rows stop at both ends ($dir)', (tester) async {
      final (top, _) = await pump(tester, dir);
      final forward = dir == TextDirection.ltr
          ? LogicalKeyboardKey.arrowRight
          : LogicalKeyboardKey.arrowLeft;
      final back = dir == TextDirection.ltr
          ? LogicalKeyboardKey.arrowLeft
          : LogicalKeyboardKey.arrowRight;

      top.last.requestFocus();
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(forward);
      await tester.pumpAndSettle();
      expect(top.last.hasPrimaryFocus, isTrue, reason: 'stays on the last card');

      top.first.requestFocus();
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(back);
      await tester.pumpAndSettle();
      expect(top.first.hasPrimaryFocus, isTrue,
          reason: 'stays on the first card');

      // Inside the row, arrows still move.
      await tester.sendKeyEvent(forward);
      await tester.pumpAndSettle();
      expect(top[1].hasPrimaryFocus, isTrue);
    });
  }
}
