import 'dart:convert';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart' show rootBundle;

import '../models/carateen_adapter.dart';
import '../models/catalog_source.dart';
import '../models/content_item.dart';
import '../models/stardima_adapter.dart';

/// Typed result of parsing one catalog source.
class ParsedCatalog {
  final List<Show> shows;
  final List<Movie> movies;
  const ParsedCatalog(this.shows, this.movies);
}

/// Loads and parses a bundled catalog into typed models entirely OFF the UI
/// isolate.
///
/// The catalogs are 7–30 MB of JSON; decoding them plus building thousands of
/// [Show]/[Movie] objects takes seconds of CPU on a low-end TV box. The main
/// isolate only fetches the asset bytes (rootBundle needs it); the UTF-8 +
/// JSON decode and model construction run in [Isolate.run], and the models
/// come back via `Isolate.exit`, which transfers the object graph without
/// copying.
Future<ParsedCatalog> loadCatalogModels(CatalogSource src) async {
  final data = await rootBundle.load(src.assetPath);
  final bytes = data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
  // Browsers have no isolates; there the parse runs behind the splash.
  if (kIsWeb) return _parseCatalog(src, bytes);
  return Isolate.run(() => _parseCatalog(src, bytes));
}

ParsedCatalog _parseCatalog(CatalogSource src, Uint8List bytes) {
  final json = _decodeJsonBytes(bytes) as Map<String, dynamic>;
  switch (src) {
    case CatalogSource.arabicToons:
      final shows = ((json['shows'] as List?) ?? const [])
          .map((e) => Show.fromJson((e as Map).cast<String, dynamic>()))
          .toList();
      final movies = ((json['movies'] as List?) ?? const [])
          .map((e) => Movie.fromJson((e as Map).cast<String, dynamic>()))
          .toList();
      return ParsedCatalog(shows, movies);
    case CatalogSource.stardima:
      final (shows, movies) = StardimaAdapter.parse(json);
      return ParsedCatalog(shows, movies);
    case CatalogSource.carateen:
      final (shows, movies) = CarateenAdapter.parse(json);
      return ParsedCatalog(shows, movies);
    case CatalogSource.wcoflix:
      return const ParsedCatalog([], []); // live-scraped, no bundled asset
  }
}

/// Fused UTF-8 + JSON decode — skips materialising the intermediate 30 MB
/// string that `jsonDecode(utf8.decode(bytes))` would allocate.
Object? _decodeJsonBytes(Uint8List bytes) =>
    utf8.decoder.fuse(json.decoder).convert(bytes);
