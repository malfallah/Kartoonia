import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kartoonia/i18n/strings.dart';
import 'package:kartoonia/state/app_state.dart';
import 'package:kartoonia/widgets/focusable.dart';
import 'package:kartoonia/widgets/screen_shell.dart';

/// While a screen's content loads, the user can move along the tabs; when
/// the content then arrives, its autofocus card must not pull focus away.
void main() {
  Future<void> pumpShell(WidgetTester tester,
      {required bool loading, required FocusNode card}) async {
    await tester.pumpWidget(ProviderScope(
      overrides: [stringsProvider.overrideWithValue(kStrings['en']!)],
      child: MaterialApp(
        home: ScreenShell(
          current: 'home',
          contentLoading: loading,
          child: loading
              ? const SizedBox.expand()
              : Align(
                  child: Focusable(
                    focusNode: card,
                    autofocus: true,
                    onPressed: () {},
                    builder: (_, _) => const SizedBox(width: 200, height: 300),
                  ),
                ),
        ),
      ),
    ));
  }

  testWidgets('loading content does not steal focus from the tabs',
      (tester) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final card = FocusNode(debugLabel: 'card');
    addTearDown(card.dispose);

    await pumpShell(tester, loading: true, card: card);
    await tester.pump(const Duration(milliseconds: 600));
    final tab = FocusManager.instance.primaryFocus;
    expect(tab, isNot(isA<FocusScopeNode>()),
        reason: 'a tab is highlighted while loading');

    // Down while loading: stays on the tab (nothing to go to yet).
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump(const Duration(milliseconds: 200));
    expect(FocusManager.instance.primaryFocus, same(tab));

    // The user moves along the tabs, then the content arrives.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    final moved = FocusManager.instance.primaryFocus;
    expect(moved, isNot(same(tab)), reason: 'Right moved along the tabs');
    await pumpShell(tester, loading: false, card: card);
    await tester.pump(const Duration(milliseconds: 600));
    expect(FocusManager.instance.primaryFocus, same(moved),
        reason: 'focus stays where the user put it');

    // Down now enters the content on a real control.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    expect(card.hasPrimaryFocus, isTrue);
  });

  testWidgets('content that loads while untouched takes focus',
      (tester) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final card = FocusNode(debugLabel: 'card');
    addTearDown(card.dispose);
    await pumpShell(tester, loading: true, card: card);
    await tester.pump(const Duration(milliseconds: 600));
    await pumpShell(tester, loading: false, card: card);
    await tester.pump(const Duration(milliseconds: 300));
    expect(card.hasPrimaryFocus, isTrue);
  });
}
