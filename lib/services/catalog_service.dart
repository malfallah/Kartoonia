import '../models/catalog_source.dart';
import '../models/content_item.dart';
import '../models/library_mode.dart';
import 'catalog_loader.dart';
import 'device_perf.dart';
import 'fame_ranking.dart';

/// The merged Arabic library: Arabic Toons + Stardima + Carateen, loaded from
/// the bundled catalogs, indexed and queried here. Each source has its own
/// parser but all normalize into the same [ContentItem] model, so every
/// query/render path below is source-agnostic.
class CatalogService {
  /// Active Home/Browse mode. Does NOT affect [all]/[shows]/[movies]/[search]
  /// — those stay global so My List, Search and Detail are mode-independent.
  LibraryMode activeMode = LibraryMode.arabic;

  List<Show> shows = const [];
  List<Movie> movies = const [];
  List<ContentItem> all = const [];
  Map<String, ContentItem> _byId = const {};

  /// item.id -> its cross-source twins (all OTHER sources). The single source of
  /// truth for the detail-screen source picker. Built from the Arabic-Toons↔
  /// Stardima tmdb pairs PLUS carateen title-matches, so a title can now have up
  /// to three playable sources.
  Map<String, List<ContentItem>> _altsById = const {};

  /// Source preference when collapsing a group to one "primary" card: Arabic
  /// Toons first (richest metadata), then Stardima, then carateen.
  static const List<CatalogSource> _sourcePriority = [
    CatalogSource.arabicToons,
    CatalogSource.stardima,
    CatalogSource.carateen,
    CatalogSource.wcoflix,
  ];

  // Memoized famous pools + genre rows. Each [famousPool]/[genreRowsFor] pass
  // filters and sorts the WHOLE catalog (~3k items); Home alone asks for these
  // ~7× per build and rebuilds on every user/settings change. Computing once
  // and caching turns that from ~7 full sorts per frame into zero. Cleared by
  // [_invalidateDerived] whenever the loaded catalog changes.
  List<ContentItem>? _popularPool;
  List<Show>? _popularShows;
  List<Movie>? _popularMovies;
  List<ContentItem>? _featuredPool;
  List<MapEntry<String, List<ContentItem>>>? _genreRows;
  List<(ContentItem, String)>? _searchIndex;

  /// Mode-scoped display pool for [activeMode] (memoized). Search stays on the
  /// global index, so this is NOT reset when the search index is.
  List<ContentItem>? _viewAll;

  void _invalidateDerived() {
    _popularPool = null;
    _popularShows = null;
    _popularMovies = null;
    _featuredPool = null;
    _genreRows = null;
    _searchIndex = null;
    _viewAll = null;
  }

  CatalogService._();

  /// An empty, render-safe catalog — every query returns nothing. The app
  /// boots against this instantly (the splash shows while the real catalogs
  /// parse in background isolates), then [loadMergedInPlace] fills it in.
  factory CatalogService.empty() => CatalogService._();

  /// Load BOTH bundled catalogs into one merged library. A title present in
  /// both sources is collapsed to a single entry (its Arabic Toons primary);
  /// the Stardima twin stays reachable via [alternateFor] and [getById]. Items
  /// keep their own [ContentItem.source], so playback dispatches correctly.
  static Future<CatalogService> loadMerged() async {
    final svc = CatalogService._();
    await svc.loadMergedInPlace();
    return svc;
  }

  /// [loadMerged], but populating THIS instance — so the app can hand an
  /// [CatalogService.empty] service to the UI immediately and fill it once the
  /// background parse lands. The JSON decode and model build happen off the UI
  /// isolate. The three catalogs parse in parallel (one isolate each), except
  /// on low-RAM boxes where decoding them at once would spike peak memory.
  Future<void> loadMergedInPlace() async {
    const sources = [
      CatalogSource.arabicToons,
      CatalogSource.stardima,
      CatalogSource.carateen,
    ];
    final List<ParsedCatalog> parsed;
    if (DevicePerf.lowSpec) {
      parsed = [for (final s in sources) await loadCatalogModels(s)];
    } else {
      parsed = await Future.wait(sources.map(loadCatalogModels));
    }
    final [at, st, car] = parsed;
    final atShows = at.shows;
    final atMovies = at.movies;
    final stShows = st.shows;
    final stMovies = st.movies;
    final svc = this;

    // Index items by tmdbId per source. A tmdbId can map to more than one item
    // within a source (ambiguous/duplicate TMDB matches), so we count them.
    final atById = <int, List<ContentItem>>{};
    final stById = <int, List<ContentItem>>{};
    for (final i in [...atShows, ...atMovies]) {
      final id = i.twinKey;
      if (id != null) (atById[id] ??= []).add(i);
    }
    for (final i in [...stShows, ...stMovies]) {
      final id = i.twinKey;
      if (id != null) (stById[id] ??= []).add(i);
    }

    // Collapsible groups: a tmdbId present EXACTLY once in each source — a clean
    // 1:1 cross-source pair. Ambiguous ids (>1 per source) are left as separate
    // cards to avoid merging distinct titles that share a bad TMDB match.
    final groups = <int, Map<CatalogSource, ContentItem>>{};
    for (final entry in atById.entries) {
      final st = stById[entry.key];
      if (entry.value.length == 1 && st != null && st.length == 1) {
        groups[entry.key] = {
          CatalogSource.arabicToons: entry.value.first,
          CatalogSource.stardima: st.first,
        };
      }
    }

    // Collapsed library: keep every Arabic Toons item; drop the Stardima twin
    // of each clean pair (it stays reachable via alternateFor/_byId).
    final collapsedStIds = {
      for (final g in groups.values) g[CatalogSource.stardima]!.id
    };
    svc.shows =
        [...atShows, ...stShows.where((s) => !collapsedStIds.contains(s.id))];
    svc.movies =
        [...atMovies, ...stMovies.where((m) => !collapsedStIds.contains(m.id))];
    svc.all = [...svc.shows, ...svc.movies];

    // _byId holds BOTH copies so progress/watchlist saved against either id
    // still resolves.
    svc._byId = {};
    for (final i in [...atShows, ...atMovies, ...stShows, ...stMovies]) {
      svc._byId.putIfAbsent(i.id, () => i);
    }

    // Seed cross-source twins from the Arabic-Toons↔Stardima pairs.
    final alts = <String, List<ContentItem>>{};
    void link(Iterable<ContentItem> members) {
      final m = members.toList();
      for (final x in m) {
        (alts[x.id] ??= <ContentItem>[])
            .addAll(m.where((o) => o.id != x.id && !alts[x.id]!.contains(o)));
      }
    }

    for (final g in groups.values) {
      link(g.values);
    }

    // Carateen: a third normal-mode source. Title-match each carateen item into
    // the merged Arabic library — a match becomes a "watch via Carateen"
    // alternate on that title; an un-matched carateen title ENRICHES the library
    // as a new card. (Carateen has no TMDB ids, so we match on normalized title.)
    final byTitle = <String, ContentItem>{};
    for (final i in svc.all) {
      final k = _titleKey(i.title);
      if (k.isNotEmpty) byTitle.putIfAbsent(k, () => i);
    }
    final carEnrich = <ContentItem>[];
    for (final ci in [...car.shows, ...car.movies]) {
      svc._byId.putIfAbsent(ci.id, () => ci);
      final k = _titleKey(ci.title);
      final match = k.isEmpty ? null : byTitle[k];
      if (match != null && match.source != CatalogSource.carateen) {
        link({match, ...?alts[match.id], ci});
      } else {
        carEnrich.add(ci);
      }
    }
    svc.shows = [...svc.shows, ...carEnrich.whereType<Show>()];
    svc.movies = [...svc.movies, ...carEnrich.whereType<Movie>()];
    svc.all = [...svc.shows, ...svc.movies];
    svc._altsById = alts;

    svc._invalidateDerived();
  }

  /// Normalized title used to link carateen titles to their Arabic-Toons/
  /// Stardima twins. Folds Arabic letter variants + strips diacritics/spacing so
  /// e.g. "المحقق كونان" matches regardless of source formatting. Empty (skip)
  /// for very short titles to avoid accidental collisions.
  static String _titleKey(String title) {
    final k = normalizeArSearch(title.toLowerCase().trim())
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    return k.length >= 3 ? k : '';
  }

  /// True when this title exists in more than one source (so the detail screen
  /// offers a source picker).
  bool isDuplicated(ContentItem item) => alternatesFor(item).isNotEmpty;

  /// All cross-source twins of [item] (any of Arabic Toons / Stardima /
  /// Carateen), or an empty list when the title exists in only one source.
  List<ContentItem> alternatesFor(ContentItem item) =>
      _altsById[item.id] ?? const [];

  /// True when [item] is playable via [src] — either it IS a [src] item or one
  /// of its cross-source twins is. Drives the browse source filter ("Stardima
  /// only", etc.), so collapsed titles still match through their alternates.
  bool availableOn(ContentItem item, CatalogSource src) =>
      item.source == src || alternatesFor(item).any((a) => a.source == src);

  /// The first cross-source twin of [item], or null. Kept for callers that only
  /// need "is there another source" (e.g. the phone detail screen).
  ContentItem? alternateFor(ContentItem item) {
    final a = alternatesFor(item);
    return a.isEmpty ? null : a.first;
  }

  /// The highest-priority member of [item]'s cross-source group (Arabic Toons →
  /// Stardima → Carateen), or [item] when it is not part of a group. Used for
  /// the single watchlist/progress identity of a collapsed title.
  ContentItem primaryFor(ContentItem item) {
    final alts = _altsById[item.id];
    if (alts == null || alts.isEmpty) return item;
    final group = [item, ...alts];
    group.sort((a, b) => _sourcePriority
        .indexOf(a.source)
        .compareTo(_sourcePriority.indexOf(b.source)));
    return group.first;
  }

  ContentItem? getById(String id) => _byId[id];

  // ---- Fame ranking (internal ordering only; vote_average is never shown) ----
  // All memoized (see [_invalidateDerived]) — these sort the whole catalog.
  /// Curated famous pool (denoised by vote_count), highest fame first.
  List<ContentItem> popularPool() => _popularPool ??= famousPool(viewItems());

  List<Show> popularShows() => _popularShows ??= famousPool(viewShows());

  List<Movie> popularMovies() => _popularMovies ??= famousPool(viewMovies());


  // ---- Featured (hero): popular titles that have a backdrop ----
  /// Pool the rotating hero is drawn from: most-popular items with a backdrop.
  List<ContentItem> getFeaturedPool() {
    if (_featuredPool != null) return _featuredPool!;
    final pool = popularPool();
    final withBackdrop =
        pool.where((i) => i.tmdb?.backdropUrl != null).toList();
    return _featuredPool = withBackdrop.isNotEmpty ? withBackdrop : pool;
  }


  /// Candidate pool for the rotating Top-10 row — drawn from the popular pool.
  List<ContentItem> getTop10Pool() => popularPool();


  // ---- Search: Arabic title + English/original title + description + overviews
  // The English ([TmdbData.enTitle]) and original ([TmdbData.originalTitle])
  // titles let an Arabic-only catalog title still surface from a Latin query
  // (e.g. typing "Hunter" finds القناص = "Hunter x Hunter").
  List<ContentItem> search(String query) {
    final q = normalizeArSearch(query.toLowerCase().trim());
    if (q.isEmpty) return const [];
    // One normalized haystack per item, built once per catalog load (first
    // search pays it) instead of re-normalizing every field of every item on
    // EVERY keystroke — that was the whole-catalog × 6-fields typing lag.
    // Fields are joined with '\n' so a query can't accidentally match across
    // a field boundary.
    final index = _searchIndex ??= [
      for (final i in all)
        (
          i,
          normalizeArSearch([
            i.title,
            i.tmdb?.enTitle ?? '',
            i.tmdb?.originalTitle ?? '',
            i.description,
            i.tmdb?.overviewEn ?? '',
            i.tmdb?.overviewAr ?? '',
          ].join('\n').toLowerCase()),
        ),
    ];
    return [
      for (final (item, hay) in index)
        if (hay.contains(q)) item,
    ];
  }

  // ---- Genres ----
  List<String> getAllGenres() => genresIn(all);

  List<ContentItem> byGenre(String genre) =>
      all.where((i) => i.genres.contains(genre)).toList();

  /// Genre rows for Home: genres with >= [min] items, capped at [cap] rows,
  /// each row's items fame-sorted (most famous first). The sort lives here —
  /// memoized — because both Home screens used to re-sort every genre row on
  /// EVERY build, which the hero autoplay triggered continuously.
  /// Memoized (default args only) — the whole-catalog genre scan is expensive.
  List<MapEntry<String, List<ContentItem>>> genreRows(
      {int min = 4, int cap = 6}) {
    if (min == 4 && cap == 6) {
      return _genreRows ??= _fameSortedGenreRows(min: min, cap: cap);
    }
    return _fameSortedGenreRows(min: min, cap: cap);
  }

  List<MapEntry<String, List<ContentItem>>> _fameSortedGenreRows(
          {required int min, required int cap}) =>
      [
        for (final e in genreRowsFor(viewItems(), min: min, cap: cap))
          MapEntry(e.key,
              e.value..sort((a, b) => b.fameScore.compareTo(a.fameScore))),
      ];

  // ---- Library-mode views (Home + Browse only) --------------------------
  /// Switch the Home/Browse mode and drop mode-scoped caches.
  void setMode(LibraryMode mode) {
    if (mode == activeMode) return;
    activeMode = mode;
    _invalidateDerived();
  }

  /// The Home/Browse pool for [activeMode]: the merged Arabic library, or
  /// nothing in WCOFlix mode (that library is served by the wcoflix providers).
  List<ContentItem> viewItems() =>
      _viewAll ??= activeMode.isWcoflix ? const [] : all;

  List<Show> viewShows() => viewItems().whereType<Show>().toList();
  List<Movie> viewMovies() => viewItems().whereType<Movie>().toList();

  // ---- Browse filtering + sorting (no rating sort) ----
  List<ContentItem> browse(String kind) {
    switch (kind) {
      case 'movies':
        return viewMovies();
      case 'tv':
        return viewShows();
      default:
        return List.of(viewItems());
    }
  }
}

/// Arabic-aware first letter for the A–Z browse bar (from the design).
String firstLetterFor(String title, String script) {
  final t = title.trim();
  if (t.isEmpty) return '';
  var ch = t[0];
  if (script == 'ar') {
    ch = ch
        .replaceAll(RegExp('[آأإٱ]'), 'ا')
        .replaceAll('ى', 'ي')
        .replaceAll('ة', 'ه');
    return ch;
  }
  return ch.toUpperCase();
}

// Compiled once, not per call: search runs [normalizeArSearch] tens of
// thousands of times per keystroke (every item × every searchable field), and
// recompiling these regexes each time was pure overhead on the typing path.
final RegExp _reAlef = RegExp('[آأإٱ]');
final RegExp _reTashkeel = RegExp('[ً-ْٰ]');

/// Fold Arabic letter variants to a single canonical form so search matches
/// regardless of which form the user typed or the title stored: every alef
/// variant -> ا, taa marbuta -> ه, alef maqsura -> ي, waw/yaa-hamza -> و/ي,
/// and the bare hamza is dropped. Also strips tashkeel (diacritics).
String normalizeArSearch(String s) => s
    .replaceAll(_reAlef, 'ا')
    .replaceAll('ى', 'ي')
    .replaceAll('ئ', 'ي')
    .replaceAll('ة', 'ه')
    .replaceAll('ؤ', 'و')
    .replaceAll('ء', '')
    .replaceAll(_reTashkeel, '');

const alphaEn = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ';
const alphaAr = 'ابتثجحخدذرزسشصضطظعغفقكلمنهوي';
