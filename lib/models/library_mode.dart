import 'catalog_source.dart';

/// The two libraries the user picks between in Settings. A mode scopes **Home
/// and Browse only** — My List, Detail and playback work across every source.
///
///  - [arabic]   Arabic Toons + Stardima + Carateen, merged into one library
///               (a title on several sources shows once, with a source picker).
///  - [wcoflix]  The English WCOFlix library.
enum LibraryMode {
  arabic(
    id: 'arabic',
    bundled: {
      CatalogSource.arabicToons,
      CatalogSource.stardima,
      CatalogSource.carateen
    },
  ),
  wcoflix(id: 'wcoflix', bundled: {});

  const LibraryMode({required this.id, required this.bundled});

  /// Stable persistence key value.
  final String id;

  /// Bundled Arabic catalogs this mode shows (empty for WCOFlix).
  final Set<CatalogSource> bundled;

  bool get isWcoflix => this == wcoflix;

  /// Unknown and retired ids (the old dubbed / carateen / everything modes)
  /// fall back to the Arabic library.
  static LibraryMode fromId(String? id) => LibraryMode.values.firstWhere(
        (m) => m.id == id,
        orElse: () => LibraryMode.arabic,
      );
}
