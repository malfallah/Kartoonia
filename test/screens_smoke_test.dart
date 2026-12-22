import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kartoonia/app.dart';
import 'package:kartoonia/models/library_mode.dart';
import 'package:kartoonia/screens/browse_screen.dart';
import 'package:kartoonia/screens/detail_screen.dart';
import 'package:kartoonia/screens/home_screen.dart';
import 'package:kartoonia/screens/search_screen.dart';
import 'package:kartoonia/screens/settings_screen.dart';
import 'package:kartoonia/services/catalog_service.dart';
import 'package:kartoonia/services/storage_service.dart';
import 'package:kartoonia/state/app_state.dart';
import 'package:kartoonia/state/wcoflix_providers.dart';
import 'package:kartoonia/widgets/content_card.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Boots the real app (real bundled catalogs) on a 1920×1080 TV surface and
/// drives it with remote-control keys through every screen except the player,
/// failing on any exception thrown while building or laying out a screen.
/// Set the KT_SHOTS environment variable to a directory to also save a PNG of
/// each screen there.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final shots = Platform.environment['KT_SHOTS'];

  late CatalogService catalog;
  setUpAll(() async {
    // The image cache stores files via path_provider; give it a temp dir.
    final tmp = Directory.systemTemp.createTempSync('kt_smoke');
    addTearDown(() => tmp.deleteSync(recursive: true));
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (_) async => tmp.path,
        );
    catalog = await CatalogService.loadMerged();
    if (shots != null) await _loadFonts();
  });

  Future<void> pumpFor(WidgetTester tester, Duration d) async {
    final end = tester.binding.clock.now().add(d);
    while (tester.binding.clock.now().isBefore(end)) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> key(
    WidgetTester tester,
    LogicalKeyboardKey k, {
    int times = 1,
  }) async {
    for (var i = 0; i < times; i++) {
      await tester.sendKeyEvent(k);
      await tester.pump(const Duration(milliseconds: 200));
    }
  }

  Future<void> shot(WidgetTester tester, String name) async {
    if (shots == null) return;
    await tester.runAsync(() async {
      final ro = tester.binding.rootElement!.renderObject!;
      final layer = (ro as RenderView).debugLayer! as OffsetLayer;
      final img = await layer.toImage(const Rect.fromLTWH(0, 0, 1920, 1080));
      final png = await img.toByteData(format: ui.ImageByteFormat.png);
      File('$shots/$name.png').writeAsBytesSync(png!.buffer.asUint8List());
    });
  }

  for (final lang in ['ar', 'en']) {
    testWidgets('every TV screen builds and navigates ($lang)', (tester) async {
      tester.view.physicalSize = const Size(1920, 1080);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      SharedPreferences.setMockInitialValues({'kt/lang': lang});
      final storage = await StorageService.create();

      final container = ProviderContainer(
        overrides: [
          storageProvider.overrideWithValue(storage),
          catalogProvider.overrideWithValue(catalog),
          // The real one ticks every 6 hours; a pending timer fails the test.
          wcoLiveRefreshProvider.overrideWith((ref) => Stream.value(0)),
        ],
      );
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const KartooniaApp(),
        ),
      );

      // Splash → Home.
      await pumpFor(tester, const Duration(seconds: 2));
      await shot(tester, '${lang}_1_home');
      expect(find.byType(HomeScreen), findsOneWidget);

      // Scroll the Top 10 row (the first row here) to its end so rank 10
      // (the widest numeral) is laid out too, then back.
      final top10Scroll = tester.state<ScrollableState>(
        find
            .ancestor(
              of: find.byType(Top10Card).first,
              matching: find.byType(Scrollable),
            )
            .first,
      );
      top10Scroll.position.jumpTo(top10Scroll.position.maxScrollExtent);
      await tester.pump();
      expect(find.text('10'), findsOneWidget, reason: 'rank 10 laid out');
      top10Scroll.position.jumpTo(0);
      await tester.pump();

      // Down into the rows, open a title (Detail).
      await key(tester, LogicalKeyboardKey.arrowDown, times: 2);
      await pumpFor(tester, const Duration(seconds: 1)); // scroll settles
      await shot(tester, '${lang}_2_home_rows');
      await key(tester, LogicalKeyboardKey.select);
      await pumpFor(tester, const Duration(seconds: 1));
      await shot(tester, '${lang}_3_detail');
      expect(find.byType(DetailScreen), findsOneWidget);
      await key(tester, LogicalKeyboardKey.arrowDown, times: 3);
      await shot(tester, '${lang}_4_detail_episodes');
      // The remote's Back button arrives as a system back (pop route).
      await tester.binding.handlePopRoute();
      await pumpFor(tester, const Duration(seconds: 1));
      expect(find.byType(DetailScreen), findsNothing);

      // The first Up press that reaches the top menu must land ON A TAB (a
      // visible highlight), not on the bare menu scope.
      bool inTabs(FocusNode n) {
        for (FocusNode? p = n; p != null; p = p.parent) {
          if (p is FocusScopeNode && p.debugLabel == 'tabs') return true;
        }
        return false;
      }

      FocusNode? focused;
      for (var i = 0; i < 8; i++) {
        await key(tester, LogicalKeyboardKey.arrowUp);
        focused = FocusManager.instance.primaryFocus;
        if (focused != null && inTabs(focused)) break;
      }
      expect(
        focused != null && inTabs(focused),
        isTrue,
        reason: 'Up reaches the top menu',
      );
      expect(
        focused,
        isNot(isA<FocusScopeNode>()),
        reason: 'focus lands on a tab, not the bare menu',
      );
      await key(tester, LogicalKeyboardKey.arrowDown);

      final t = container.read(stringsProvider);
      Future<void> tab(String label, String shotName, Type screen) async {
        await tester.tap(find.text(label).first);
        await pumpFor(tester, const Duration(seconds: 1));
        await shot(tester, shotName);
        expect(find.byType(screen), findsOneWidget, reason: shotName);
        // The screen must open with a highlighted control, not a bare scope.
        final f = FocusManager.instance.primaryFocus;
        expect(f, isNotNull, reason: '$shotName: something has focus');
        expect(
          f,
          isNot(isA<FocusScopeNode>()),
          reason: '$shotName: focus is on a visible control',
        );
      }

      await tab(t['nav_tv']!, '${lang}_5_browse_tv', BrowseScreen);
      await tab(t['nav_movies']!, '${lang}_6_browse_movies', BrowseScreen);
      await tab(t['nav_mylist']!, '${lang}_7_mylist', BrowseScreen);
      await tab(t['nav_search']!, '${lang}_8_search', SearchScreen);
      // The search box opens highlighted; OK starts typing with the TV's
      // own keyboard (voice input works there); Down leaves the box.
      bool editing() =>
          FocusManager.instance.primaryFocus?.context
              ?.findAncestorWidgetOfExactType<EditableText>() !=
          null;
      expect(editing(), isFalse, reason: 'keyboard closed until OK');
      await key(tester, LogicalKeyboardKey.select);
      await pumpFor(tester, const Duration(milliseconds: 300));
      expect(editing(), isTrue, reason: 'OK on the box starts typing');
      await tester.enterText(find.byType(TextField), 'abc');
      await pumpFor(tester, const Duration(milliseconds: 300));
      expect(container.read(searchProvider).query, 'abc');
      await key(tester, LogicalKeyboardKey.arrowDown);
      await pumpFor(tester, const Duration(milliseconds: 300));
      expect(editing(), isFalse, reason: 'Down leaves the box');
      // Down from the box lands on the FIRST result.
      await key(tester, LogicalKeyboardKey.arrowDown);
      await pumpFor(tester, const Duration(milliseconds: 300));
      final firstCard = tester.widgetList<PosterCard>(find.byType(PosterCard));
      expect(
        FocusManager.instance.primaryFocus?.context
            ?.findAncestorWidgetOfExactType<PosterCard>()
            ?.item,
        firstCard.first.item,
        reason: 'Down from the search box goes to the first result',
      );
      container
          .read(searchProvider.notifier)
          .setQuery(lang == 'ar' ? 'نار' : 'naruto');
      await pumpFor(tester, const Duration(milliseconds: 500));
      expect(
        find.byType(PosterCard),
        findsWidgets,
        reason: 'search finds titles',
      );
      await shot(tester, '${lang}_9_search_typed');

      await tester.tap(find.byIcon(Icons.settings));
      await pumpFor(tester, const Duration(seconds: 1));
      await shot(tester, '${lang}_10_settings');
      expect(find.byType(SettingsScreen), findsOneWidget);

      // English library: switch mode and render its Home and Browse.
      await container
          .read(libraryModeProvider.notifier)
          .set(LibraryMode.wcoflix);
      // Home rebuilds underneath (English, then Arabic again, whose first
      // card autofocuses); it must not take focus away from Settings on top.
      await pumpFor(tester, const Duration(milliseconds: 300));
      await container
          .read(libraryModeProvider.notifier)
          .set(LibraryMode.arabic);
      await pumpFor(tester, const Duration(seconds: 1));
      expect(
        FocusManager.instance.primaryFocus?.context
            ?.findAncestorWidgetOfExactType<SettingsScreen>(),
        isNotNull,
        reason: 'focus stays on the Settings screen',
      );
      await container
          .read(libraryModeProvider.notifier)
          .set(LibraryMode.wcoflix);
      await tab(t['nav_home']!, '${lang}_11_home_english', HomeScreen);
      await tab(t['nav_tv']!, '${lang}_12_browse_english', BrowseScreen);
      await container
          .read(libraryModeProvider.notifier)
          .set(LibraryMode.arabic);
      await tab(t['nav_home']!, '${lang}_13_home_back', HomeScreen);

      expect(tester.takeException(), isNull);
      // Unmount and dispose so periodic refresh timers are cancelled, and let
      // the image cache's 10 s cleanup timer run out.
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 11));
      container.dispose();
    });
  }
}

Future<void> _loadFonts() async {
  final manifest = {
    'Fredoka': ['Medium', 'SemiBold', 'Bold'],
    'Nunito': ['Bold', 'ExtraBold', 'Black'],
    'Cairo': ['SemiBold', 'Bold', 'ExtraBold', 'Black'],
  };
  for (final e in manifest.entries) {
    final loader = FontLoader(e.key);
    for (final w in e.value) {
      loader.addFont(rootBundle.load('assets/fonts/${e.key}-$w.ttf'));
    }
    await loader.load();
  }
  final roboto = FontLoader('Roboto');
  for (final w in ['Bold', 'Black']) {
    roboto.addFont(rootBundle.load('assets/fonts/Nunito-$w.ttf'));
  }
  await roboto.load();
}
