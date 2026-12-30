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
/// catalogs and plays the title's YouTube trailer instead of the real streams.
const bool kWebDemo = kIsWeb;

/// English titles load their episodes from the live site; the demo stands in
/// a few clearly named episodes.
WcoSeries demoSeries(String pageUrl) => WcoSeries(null, '', [
      for (var i = 1; i <= 6; i++) WcoLink('$pageUrl/demo-$i', 'Demo Episode $i'),
    ]);

/// Where to look for a trailer in demo/trailers.json (made by
/// scripts/fetch_trailers.py): the title itself, then its copies on the other
/// sources, since not every copy has a TMDB match.
List<String> demoTrailerKeys(ContentItem item, List<ContentItem> copies) {
  if (!kWebDemo) return const [];
  return {
    for (final i in [item, ...copies])
      if (i.tmdbId != null)
        '${(i.tmdb?.mediaType ?? '').isNotEmpty ? i.tmdb!.mediaType : (i is Movie ? 'movie' : 'tv')}/${i.tmdbId}',
  }.toList();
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
