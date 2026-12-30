import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'models/content_item.dart';
import 'services/wcoflix/wcoflix_parsers.dart';

/// Everything that is different in the browser demo
/// (https://malfallah.github.io/Kartoonia/app/). The Android TV app never
/// takes any of these paths: they are all behind [kWebDemo].
///
/// A browser can't scrape the source sites (no cross-origin access, no
/// Referer/User-Agent control), so the demo runs the real UI over the real
/// catalogs and plays the title's official YouTube trailer instead of the real
/// streams, or one openly licensed clip when it has none.
const bool kWebDemo = kIsWeb;

/// Shown in the player header and the server picker, which doubles as the
/// attribution the clip's licence asks for.
const kDemoClipLabel = 'Big Buck Bunny © Blender Foundation, CC BY 3.0 (demo)';

/// The bundled clip, resolved against the page so it works under any path.
String demoClipUrl() => Uri.base.resolve('demo/big-buck-bunny.mp4').toString();

/// English titles load their episodes from the live site; the demo stands in
/// a few clearly named episodes.
WcoSeries demoSeries(String pageUrl) => WcoSeries(null, '', [
      for (var i = 1; i <= 6; i++) WcoLink('$pageUrl/demo-$i', 'Demo Episode $i'),
    ]);

/// The title's key in demo/trailers.json (see scripts/fetch_trailers.py), or
/// null when it has no trustworthy TMDB match.
String? demoTrailerKey(ContentItem item) {
  final id = item.tmdbId;
  if (!kWebDemo || id == null) return null;
  final type = item.tmdb?.mediaType ?? '';
  return '${type.isNotEmpty ? type : (item is Movie ? 'movie' : 'tv')}/$id';
}

/// Only TMDB serves its images to other origins; the rest would just fail.
bool demoCanLoadImage(String url) => url.contains('image.tmdb.org');

/// Browsers map the arrows to scrolling and Enter to buttons only. Restore the
/// TV behaviour: arrows move the highlight, Enter/Space activate it.
final Map<ShortcutActivator, Intent>? demoShortcuts = !kWebDemo
    ? null
    : {
        ...WidgetsApp.defaultShortcuts,
        const SingleActivator(LogicalKeyboardKey.arrowUp):
            const DirectionalFocusIntent(TraversalDirection.up),
        const SingleActivator(LogicalKeyboardKey.arrowDown):
            const DirectionalFocusIntent(TraversalDirection.down),
        const SingleActivator(LogicalKeyboardKey.arrowLeft):
            const DirectionalFocusIntent(TraversalDirection.left),
        const SingleActivator(LogicalKeyboardKey.arrowRight):
            const DirectionalFocusIntent(TraversalDirection.right),
        const SingleActivator(LogicalKeyboardKey.enter): const ActivateIntent(),
        const SingleActivator(LogicalKeyboardKey.numpadEnter):
            const ActivateIntent(),
        const SingleActivator(LogicalKeyboardKey.space): const ActivateIntent(),
      };

/// Lets a mouse drag the rows, like a finger does.
class DemoScrollBehavior extends MaterialScrollBehavior {
  const DemoScrollBehavior();
  @override
  Set<PointerDeviceKind> get dragDevices => PointerDeviceKind.values.toSet();
}

/// Escape is the browser's stand-in for the remote's Back button.
class DemoBackKey extends StatelessWidget {
  final GlobalKey<NavigatorState> navigatorKey;
  final Widget child;
  const DemoBackKey({
    super.key,
    required this.navigatorKey,
    required this.child,
  });

  @override
  Widget build(BuildContext context) => Focus(
        canRequestFocus: false,
        skipTraversal: true,
        onKeyEvent: (_, e) {
          if (e.logicalKey != LogicalKeyboardKey.escape) {
            return KeyEventResult.ignored;
          }
          if (e is KeyDownEvent) navigatorKey.currentState?.maybePop();
          return KeyEventResult.handled;
        },
        child: child,
      );
}
