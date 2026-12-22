import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/content_item.dart';
import '../models/library_mode.dart';
import '../navigation.dart';
import '../playback.dart';
import '../services/storage_service.dart';
import '../state/app_state.dart';
import '../state/wcoflix_providers.dart';
import '../theme/theme.dart';
import '../utils/daily_shuffle.dart';
import '../utils/genre_translations.dart';
import '../widgets/catalog_image.dart';
import '../widgets/content_card.dart';
import '../widgets/content_row.dart';
import '../widgets/screen_shell.dart';
import '../widgets/update_gate.dart';

/// Home, "spotlight" layout: the top of the screen shows the art, title and
/// description of whichever card has focus, and the content rows sit below.
///
/// Nothing on Home moves by itself and no focusable control is ever rebuilt
/// out from under the D-pad (the old auto-rotating carousel deleted the
/// focused button on every slide, which dropped focus and scrolled the page).
class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});
  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

/// Height of the spotlight band (canvas px); the rows start a little above its
/// bottom edge, where the art has faded into the background.
const double _spotH = 640;
const double _rowsTop = 560;

class _HomeScreenState extends ConsumerState<HomeScreen> {
  // The title shown in the spotlight. A ValueNotifier so a focus move only
  // repaints the spotlight, never the rows.
  final ValueNotifier<ContentItem?> _spot = ValueNotifier(null);
  Timer? _spotTimer;
  // The library the spotlight belongs to; a switch clears it.
  LibraryMode? _spotMode;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      // Home is on screen — the launch update prompt may now safely show.
      UpdateGate.markHomeShellUp();
      ref.read(userProvider.notifier).refresh();
    });
  }

  @override
  void dispose() {
    _spotTimer?.cancel();
    _spot.dispose();
    super.dispose();
  }

  /// A card gained focus. Wait until focus settles so holding ◀/▶ across a
  /// row doesn't load a backdrop for every card it passes.
  void _onCardFocused(ContentItem item) {
    _spotTimer?.cancel();
    _spotTimer = Timer(const Duration(milliseconds: 250), () {
      if (mounted) _spot.value = item;
    });
  }

  /// Show [first] in the spotlight until a card is focused.
  void _seedSpot(ContentItem? first) {
    if (first == null || _spot.value != null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _spot.value == null) _spot.value = first;
    });
  }

  void _open(ContentItem i) => AppNav.detail(context, i);

  Widget _poster(
    ContentItem i,
    Map<String, String> t, {
    bool autofocus = false,
  }) => PosterCard(
    item: i,
    movieLabel: t['movie']!,
    autofocus: autofocus,
    onPressed: () => _open(i),
    onFocused: _onCardFocused,
  );

  Widget _layout(List<Widget> rows, {bool loading = false}) {
    return ScreenShell(
      current: 'home',
      contentLoading: loading,
      child: Stack(
        children: [
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: _spotH,
            child: _Spotlight(spot: _spot),
          ),
          Positioned.fill(
            top: _rowsTop,
            // Built lazily: off-screen rows (the genre rows) build on demand.
            child: ListView.builder(
              padding: const EdgeInsets.only(bottom: 90),
              itemCount: rows.length,
              itemBuilder: (_, i) => rows[i],
            ),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------- Arabic

  List<Widget> _arabicRows(Map<String, String> t) {
    final catalog = ref.watch(catalogProvider);
    final user = ref.watch(userProvider);
    final rows = <Widget>[];
    // The first card on the page takes the initial focus — but not while
    // another screen (Settings) is on top, where it would steal focus.
    var first = ModalRoute.isCurrentOf(context) ?? true;
    bool takeFirst() {
      final f = first;
      first = false;
      return f;
    }

    // Keep Watching — most recent first, one card per title (a title watched
    // on several sources surfaces once).
    final continueItems = <(ContentItem, ProgressEntry)>[];
    final seenGroups = <String>{};
    for (final e in user.continueWatching) {
      final item = catalog.getById(e.itemId);
      if (item == null) continue;
      if (!seenGroups.add(catalog.primaryFor(item).id)) continue;
      continueItems.add((item, e));
    }
    if (continueItems.isNotEmpty) {
      rows.add(
        ContentRow(
          title: t['row_continue']!,
          cards: [
            for (final (item, e) in continueItems)
              PosterCard(
                item: item,
                wide: true,
                autofocus: takeFirst(),
                progress: e.fraction,
                movieLabel: t['movie']!,
                // Movies already carry the "Movie" corner tag.
                caption: item is Movie
                    ? null
                    : '${t['epShort']}${e.episodeNumber}',
                onPressed: () => playItem(context, ref, item),
                onLongPress: () => _continueWatchingMenu(item, t),
                onFocused: _onCardFocused,
              ),
          ],
        ),
      );
    }

    // My List — most recently added first.
    final myList = [
      for (final id in user.watchlistIds)
        if (catalog.getById(id) != null) catalog.getById(id)!,
    ];
    if (myList.isNotEmpty) {
      rows.add(
        ContentRow(
          title: t['nav_mylist']!,
          count: myList.length,
          cards: [
            for (final i in myList) _poster(i, t, autofocus: takeFirst()),
          ],
        ),
      );
    }

    // Top 10 Today — daily rotation drawn from the popular pool.
    final top10 = dailyShuffled(
      catalog.getTop10Pool().take(40).toList(),
      salt: 'top10',
    ).take(10).toList();
    if (top10.isNotEmpty) {
      rows.add(
        ContentRow(
          title: t['topten']!,
          top10Badge: true,
          cards: [
            for (int i = 0; i < top10.length; i++)
              Top10Card(
                item: top10[i],
                rank: i + 1,
                autofocus: takeFirst(),
                onPressed: () => _open(top10[i]),
                onFocused: _onCardFocused,
              ),
          ],
        ),
      );
    }

    // Popular shows — shuffled daily.
    final shows = dailyShuffled(
      catalog.popularShows().take(60).toList(),
      salt: 'shows',
    ).take(24).toList();
    rows.add(
      ContentRow(
        title: t['row_shows']!,
        count: shows.length,
        cards: [for (final s in shows) _poster(s, t, autofocus: takeFirst())],
      ),
    );

    // Popular movies (landscape cards) — shuffled daily.
    final movies = dailyShuffled(
      catalog.popularMovies().take(30).toList(),
      salt: 'movies',
    ).take(14).toList();
    rows.add(
      ContentRow(
        title: t['row_movies']!,
        count: movies.length,
        cards: [
          for (final m in movies)
            BackdropCard(
              item: m,
              genreLine: m.genres
                  .take(2)
                  .map((g) => translateGenre(context, g))
                  .join(' · '),
              autofocus: takeFirst(),
              onPressed: () => _open(m),
              onFocused: _onCardFocused,
            ),
        ],
      ),
    );

    // Genre rows: fame-sorted within the genre (memoized), shuffled daily.
    for (final entry in catalog.genreRows()) {
      rows.add(
        ContentRow(
          title: translateGenre(context, entry.key),
          count: entry.value.length,
          cards: [
            for (final i in dailyShuffled(
              entry.value.take(24).toList(),
              salt: entry.key,
            ).take(20))
              _poster(i, t),
          ],
        ),
      );
    }

    _seedSpot(
      continueItems.isNotEmpty
          ? continueItems.first.$1
          : (myList.isNotEmpty
                ? myList.first
                : (top10.isNotEmpty ? top10.first : null)),
    );
    return rows;
  }

  // ---------------------------------------------------------------- WCOFlix

  List<Widget> _wcoflixRows(Map<String, String> t) {
    final series = ref.watch(wcoFamousSeriesProvider);
    final movies = ref.watch(wcoFamousMoviesProvider);
    // Autofocus only while this screen is on top (see _arabicRows).
    final current = ModalRoute.isCurrentOf(context) ?? true;

    // A row drawn from an async fame pool. `skip` positions a 3×`take` window
    // into the pool and [salt] rotates a daily selection out of it.
    Widget slice(
      AsyncValue<List<ContentItem>> pool,
      String title,
      int skip,
      int take, {
      required String salt,
      bool lead = false,
    }) {
      return pool.when(
        loading: () => lead ? _loadingRow(title) : const SizedBox.shrink(),
        error: (_, _) => const SizedBox.shrink(),
        data: (items) {
          final window = items.skip(skip).take(take * 3).toList();
          final part = dailyShuffled(window, salt: salt).take(take).toList();
          if (lead && part.isNotEmpty) _seedSpot(part.first);
          return part.isEmpty
              ? const SizedBox.shrink()
              : ContentRow(
                  title: title,
                  count: part.length,
                  cards: [
                    for (var k = 0; k < part.length; k++)
                      _poster(part[k], t, autofocus: lead && k == 0 && current),
                  ],
                );
        },
      );
    }

    // When the series pool can't be shown, the Top 10 row leads instead
    // (initial focus + spotlight), so the page never opens with nothing
    // highlighted.
    final seriesShown = series.valueOrNull?.isNotEmpty ?? false;
    final top10Leads = !seriesShown && !series.isLoading;

    // "Top 10 Today": the site's own current Popular & Ongoing list.
    final top10 = ref.watch(wcoTop10Provider);
    final top10Items = top10.valueOrNull ?? const [];
    if (top10Leads && top10Items.isNotEmpty) _seedSpot(top10Items.first);
    final top10Row = top10Items.isEmpty
        ? const SizedBox.shrink()
        : ContentRow(
            title: t['topten']!,
            top10Badge: true,
            cards: [
              for (int i = 0; i < top10Items.length; i++)
                Top10Card(
                  // Autofocus only applies when a card is first built, and
                  // the row can be built before it is known to lead: rebuild
                  // the first card fresh when that changes.
                  key: i == 0 ? ValueKey('wco-top10-$top10Leads') : null,
                  item: top10Items[i],
                  rank: i + 1,
                  autofocus: top10Leads && i == 0 && current,
                  onPressed: () => _open(top10Items[i]),
                  onFocused: _onCardFocused,
                ),
            ],
          );

    // Series lead (they play for everyone); one Movies row comes last
    // (WCOFlix plays most movies to its premium members only).
    return <Widget>[
      if (top10Leads && !top10.isLoading && top10Items.isEmpty)
        _emptyRow(t['noResults']!),
      slice(series, t['row_shows']!, 0, 24, salt: 'wco_tv1', lead: true),
      top10Row,
      slice(series, t['row_popular']!, 72, 24, salt: 'wco_tv2'),
      slice(series, t['spotlight']!, 144, 24, salt: 'wco_tv3'),
      slice(movies, t['filter_movies']!, 0, 24, salt: 'wco_mv1'),
    ];
  }

  /// Shown when the English library has nothing to list (e.g. offline and
  /// the bundled data failed to load).
  Widget _emptyRow(String message) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: Spacing.pad, vertical: 40),
    child: Text(
      message,
      style: const TextStyle(
        fontSize: 26,
        fontWeight: FontWeight.w700,
        color: AppColors.inkMute,
      ),
    ),
  );

  Widget _loadingRow(String title) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: Spacing.pad, vertical: 22),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: const TextStyle(
            fontFamily: Fonts.display,
            fontFamilyFallback: Fonts.fallback,
            fontWeight: FontWeight.w500,
            fontSize: 30,
            color: AppColors.ink,
          ),
        ),
        const SizedBox(height: 20),
        const SizedBox(
          height: 40,
          child: Center(
            child: SizedBox(
              width: 34,
              height: 34,
              child: CircularProgressIndicator(
                strokeWidth: 3,
                color: AppColors.primary,
              ),
            ),
          ),
        ),
      ],
    ),
  );

  /// Press-and-hold a Continue Watching card: Resume, or Remove (clears all of
  /// the title's progress so it leaves the row).
  void _continueWatchingMenu(ContentItem item, Map<String, String> t) {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.bg2,
        title: Text(
          t['remove_cw_q']!,
          style: const TextStyle(color: AppColors.ink),
        ),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.pop(ctx);
              playItem(context, ref, item);
            },
            child: Text(
              t['resume']!,
              style: const TextStyle(color: AppColors.inkSoft),
            ),
          ),
          TextButton(
            onPressed: () async {
              await ref.read(storageProvider).removeProgressForItem(item.id);
              ref.read(userProvider.notifier).refresh();
              if (ctx.mounted) Navigator.pop(ctx);
            },
            child: Text(
              t['remove']!,
              style: const TextStyle(
                color: AppColors.primary2,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(
              t['cancel']!,
              style: const TextStyle(color: AppColors.inkSoft),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(catalogRevProvider); // rebuild once the catalog has loaded
    final t = ref.watch(stringsProvider);
    final mode = ref.watch(libraryModeProvider);
    if (_spotMode != mode) {
      // Don't keep showing a title from the other library.
      final first = _spotMode == null;
      _spotMode = mode;
      if (!first) {
        _spotTimer?.cancel();
        _spot.value = null;
      }
    }
    if (!mode.isWcoflix) return _layout(_arabicRows(t));
    // English rows arrive from the network: tell the shell while the lead
    // row is pending so its focus safety net waits for the autofocus card.
    final series = ref.watch(wcoFamousSeriesProvider);
    final seriesEmpty = !(series.valueOrNull?.isNotEmpty ?? false);
    return _layout(
      _wcoflixRows(t),
      loading:
          series.isLoading ||
          (seriesEmpty && ref.watch(wcoTop10Provider).isLoading),
    );
  }
}

/// The top band: the focused title's backdrop (faded into the background on
/// the text side and at the bottom), with its kind/year/genres, title and a
/// short description. Cross-fades when the focused title changes.
class _Spotlight extends ConsumerWidget {
  final ValueNotifier<ContentItem?> spot;
  const _Spotlight({required this.spot});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(stringsProvider);
    return ValueListenableBuilder<ContentItem?>(
      valueListenable: spot,
      builder: (context, item, _) => AnimatedSwitcher(
        duration: const Duration(milliseconds: 300),
        child: item == null
            ? const SizedBox.expand(key: ValueKey('empty'))
            : _SpotlightView(key: ValueKey(item.id), item: item, t: t),
      ),
    );
  }
}

class _SpotlightView extends StatelessWidget {
  final ContentItem item;
  final Map<String, String> t;
  const _SpotlightView({super.key, required this.item, required this.t});

  @override
  Widget build(BuildContext context) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final art = item.backdropUrl.isNotEmpty ? item.backdropUrl : item.posterUrl;
    final meta = <String>[
      item is Movie ? t['movie']! : t['series']!,
      if (item.year != null) '${item.year}',
      ...item.genres.take(2).map((g) => translateGenre(context, g)),
    ].join('  •  ');
    final desc = item.descriptionAr.trim();

    return Stack(
      fit: StackFit.expand,
      children: [
        // Art on the far side from the text, so the text sits on plain colour.
        PositionedDirectional(
          top: 0,
          bottom: 0,
          end: 0,
          width: 1300,
          child: CatalogImage(url: art, fallbackUrl: item.thumbnailUrl),
        ),
        // Fade the art into the background: from the text side, and at the
        // bottom where the rows begin.
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: rtl ? Alignment.centerRight : Alignment.centerLeft,
              end: rtl ? Alignment.centerLeft : Alignment.centerRight,
              colors: const [AppColors.bg1, AppColors.bg1, Color(0x000F1430)],
              stops: const [0, 0.36, 0.72],
            ),
          ),
        ),
        const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.bottomCenter,
              end: Alignment.topCenter,
              colors: [AppColors.bg1, Color(0x000F1430)],
              stops: [0.08, 0.5],
            ),
          ),
        ),
        PositionedDirectional(
          top: 150,
          start: Spacing.pad,
          width: 860,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                meta,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  color: AppColors.primary2,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                item.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontFamily: Fonts.display,
                  fontFamilyFallback: Fonts.fallback,
                  fontWeight: FontWeight.w600,
                  fontSize: 66,
                  height: 1.08,
                  color: AppColors.ink,
                ),
              ),
              if (desc.isNotEmpty) ...[
                const SizedBox(height: 16),
                Text(
                  desc,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 23,
                    height: 1.55,
                    color: AppColors.inkSoft,
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}
