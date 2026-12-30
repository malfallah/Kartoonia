import 'package:flutter/material.dart';
import 'models/content_item.dart';
import 'screens/browse_screen.dart';
import 'screens/detail_screen.dart';
import 'screens/player_screen.dart';
import 'screens/search_screen.dart';
import 'screens/settings_screen.dart';
import 'screens/trailer_screen_native.dart'
    if (dart.library.js_interop) 'screens/trailer_screen_web.dart';

/// Global navigator key — lets the update prompt show dialogs without a
/// BuildContext.
final GlobalKey<NavigatorState> appNavigatorKey = GlobalKey<NavigatorState>();

Route<T> _fade<T>(Widget page) => PageRouteBuilder<T>(
      pageBuilder: (_, _, _) => page,
      transitionsBuilder: (_, anim, _, child) =>
          FadeTransition(opacity: anim, child: child),
      // Kept short so navigation feels instant (Kodi-snappy) rather than
      // waiting on a long cross-fade of two full-screen canvases.
      transitionDuration: const Duration(milliseconds: 130),
      reverseTransitionDuration: const Duration(milliseconds: 110),
    );

/// Central navigation. Home is the base route; tab switches reset to it, while
/// Detail/Player/Settings push on top (mirrors the design's stack model).
class AppNav {
  static void home(BuildContext c) =>
      Navigator.popUntil(c, (r) => r.isFirst);

  static void _tab(BuildContext c, Widget w) =>
      Navigator.pushAndRemoveUntil(c, _fade(w), (r) => r.isFirst);

  static void search(BuildContext c) => _tab(c, const SearchScreen());
  static void browse(BuildContext c, String kind) =>
      _tab(c, BrowseScreen(kind: kind));

  static void settings(BuildContext c) =>
      Navigator.push(c, _fade(const SettingsScreen()));

  static void detail(BuildContext c, ContentItem item) =>
      Navigator.push(c, _fade(DetailScreen(itemId: item.id, item: item)));

  static void player(BuildContext c, PlayerArgs args) =>
      Navigator.push(c, _fade(playerFor(args)));
}
