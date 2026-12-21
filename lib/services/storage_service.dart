import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/library_mode.dart';

/// Persistence for watchlist, watch progress (continue watching) and prefs.
/// Backed by SharedPreferences. Ported from the RN `storageService.ts`.

class ProgressEntry {
  final String itemId;
  final String episodeUrl; // PAGE url (token-fetch url), the storage key
  final int episodeNumber;
  final double currentTime;
  final double duration;
  final int updatedAt;

  const ProgressEntry({
    required this.itemId,
    required this.episodeUrl,
    required this.episodeNumber,
    required this.currentTime,
    required this.duration,
    required this.updatedAt,
  });

  double get fraction => duration > 0 ? currentTime / duration : 0;

  Map<String, dynamic> toJson() => {
        'itemId': itemId,
        'episodeUrl': episodeUrl,
        'episodeNumber': episodeNumber,
        'currentTime': currentTime,
        'duration': duration,
        'updatedAt': updatedAt,
      };

  factory ProgressEntry.fromJson(Map<String, dynamic> j) => ProgressEntry(
        itemId: j['itemId'] as String,
        episodeUrl: j['episodeUrl'] as String,
        episodeNumber: (j['episodeNumber'] as num?)?.toInt() ?? 0,
        currentTime: (j['currentTime'] as num?)?.toDouble() ?? 0,
        duration: (j['duration'] as num?)?.toDouble() ?? 0,
        updatedAt: (j['updatedAt'] as num?)?.toInt() ?? 0,
      );
}

class StorageService {
  static const _kWatchlist = 'kt/watchlist';
  static const _kProgress = 'kt/progress';
  static const _kPreferredServer = 'kt/preferredServer';
  static const _kLang = 'kt/lang';
  static const _kPrefs = 'kt/prefs'; // autoplay
  static const _kEverythingMode = 'kt/everythingMode'; // legacy; migrated once
  static const _kLibraryMode = 'kt/libraryMode'; // arabic | wcoflix
  static const _kSkippedUpdate = 'kt/skippedUpdate'; // release the user dismissed

  final SharedPreferences _prefs;
  StorageService(this._prefs);

  static Future<StorageService> create() async =>
      StorageService(await SharedPreferences.getInstance());

  // ---- Watchlist ----
  List<String> getWatchlistIds() =>
      _prefs.getStringList(_kWatchlist) ?? const [];

  bool isInWatchlist(String itemId) => getWatchlistIds().contains(itemId);

  Future<bool> toggleWatchlist(String itemId) async {
    final ids = [...getWatchlistIds()];
    final present = ids.contains(itemId);
    if (present) {
      ids.remove(itemId);
    } else {
      ids.insert(0, itemId);
    }
    await _prefs.setStringList(_kWatchlist, ids);
    return !present;
  }

  // ---- Progress / continue watching ----
  // In-memory cache of the decoded progress map. [getProgress]/[progressForItem]
  // are called once per episode card and per continue-watching item, and the
  // store holds every episode ever watched — decoding that JSON on every call
  // was a visible source of scroll jank on the detail/home screens. Decode
  // once; every write updates the cache in place and re-serializes.
  Map<String, ProgressEntry>? _progressCache;

  Map<String, ProgressEntry> _readProgress() {
    final cached = _progressCache;
    if (cached != null) return cached;
    final raw = _prefs.getString(_kProgress);
    if (raw == null) return _progressCache = {};
    try {
      final map = jsonDecode(raw) as Map<String, dynamic>;
      return _progressCache = map.map((k, v) =>
          MapEntry(k, ProgressEntry.fromJson(v as Map<String, dynamic>)));
    } catch (_) {
      return _progressCache = {};
    }
  }

  Future<void> _writeProgress(Map<String, ProgressEntry> map) async {
    _progressCache = map;
    await _prefs.setString(
        _kProgress, jsonEncode(map.map((k, v) => MapEntry(k, v.toJson()))));
  }

  /// Most episodes kept in the progress store. It is re-encoded on every save
  /// (every few seconds while playing), so it must not grow forever.
  static const maxProgressEntries = 1000;

  Future<void> saveProgress(ProgressEntry entry) async {
    final map = _readProgress();
    map[entry.episodeUrl] = entry;
    if (map.length > maxProgressEntries) {
      // Never evict the entry just saved, even if the box's clock is behind
      // the stored timestamps (cheap sticks can boot at 1970 before NTP).
      final oldest = map.values
          .where((e) => e.episodeUrl != entry.episodeUrl)
          .toList()
        ..sort((a, b) => a.updatedAt.compareTo(b.updatedAt));
      for (final e in oldest.take(map.length - maxProgressEntries)) {
        map.remove(e.episodeUrl);
      }
    }
    await _writeProgress(map);
  }

  ProgressEntry? getProgress(String episodeUrl) => _readProgress()[episodeUrl];

  /// In-progress entries (<95% watched), most-recent first, **one per title**.
  /// A show contributes a single Continue-Watching card carrying its most-
  /// recently-watched episode — not a separate card per episode.
  List<ProgressEntry> getContinueWatching() {
    final sorted = _readProgress()
        .values
        .where((e) => e.duration > 0 && e.fraction < 0.95)
        .toList()
      ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    final seen = <String>{};
    final out = <ProgressEntry>[];
    for (final e in sorted) {
      if (seen.add(e.itemId)) out.add(e); // keep first (most recent) per title
    }
    return out;
  }

  /// Best progress fraction for an item across its episodes (for cards).
  double progressForItem(String itemId) {
    double best = 0;
    for (final e in _readProgress().values) {
      if (e.itemId == itemId && e.fraction > best) best = e.fraction;
    }
    return best;
  }

  /// Drop a single episode's progress (keyed by its page/episode url).
  Future<void> removeProgress(String episodeUrl) async {
    await _writeProgress(_readProgress()..remove(episodeUrl));
  }

  /// Drop all progress for a show/movie (clears the whole title from the
  /// Continue Watching row).
  Future<void> removeProgressForItem(String itemId) async {
    await _writeProgress(_readProgress()..removeWhere((_, v) => v.itemId == itemId));
  }

  // ---- Preferences ----
  int getPreferredServer() => _prefs.getInt(_kPreferredServer) ?? 1;
  Future<void> setPreferredServer(int n) =>
      _prefs.setInt(_kPreferredServer, n);

  // First launch defaults to English; persisted once the user picks a language.
  String getLang() => _prefs.getString(_kLang) ?? 'en';
  Future<void> setLang(String l) => _prefs.setString(_kLang, l);

  // Library mode scopes Home + Browse. Migrates the legacy everythingMode bool:
  // a one-time read maps true→wcoflix, false→arabic when libraryMode is unset.
  LibraryMode getLibraryMode() {
    final id = _prefs.getString(_kLibraryMode);
    if (id != null) return LibraryMode.fromId(id);
    final legacy = _prefs.getBool(_kEverythingMode);
    return legacy == true ? LibraryMode.wcoflix : LibraryMode.arabic;
  }

  Future<void> setLibraryMode(LibraryMode m) =>
      _prefs.setString(_kLibraryMode, m.id);

  Map<String, String> getPrefs() {
    final raw = _prefs.getString(_kPrefs);
    final defaults = {'autoplay': 'on'};
    if (raw == null) return defaults;
    try {
      final m = (jsonDecode(raw) as Map).cast<String, dynamic>();
      return {...defaults, ...m.map((k, v) => MapEntry(k, v.toString()))};
    } catch (_) {
      return defaults;
    }
  }

  Future<void> setPref(String key, String value) async {
    final p = getPrefs()..[key] = value;
    await _prefs.setString(_kPrefs, jsonEncode(p));
  }

  // ---- App update ----
  /// The release version the user chose to skip (e.g. "1.22.0"), or '' if none.
  /// The update prompt is suppressed for exactly this version; a newer release
  /// still prompts.
  String getSkippedUpdate() => _prefs.getString(_kSkippedUpdate) ?? '';
  Future<void> setSkippedUpdate(String version) =>
      _prefs.setString(_kSkippedUpdate, version);
}
