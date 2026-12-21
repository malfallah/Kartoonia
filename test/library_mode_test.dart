import 'package:flutter_test/flutter_test.dart';
import 'package:kartoonia/models/catalog_source.dart';
import 'package:kartoonia/models/library_mode.dart';

void main() {
  test('arabic mode merges all three bundled sources', () {
    expect(LibraryMode.arabic.bundled, {
      CatalogSource.arabicToons,
      CatalogSource.stardima,
      CatalogSource.carateen
    });
    expect(LibraryMode.arabic.isWcoflix, isFalse);
    expect(LibraryMode.wcoflix.bundled, isEmpty);
    expect(LibraryMode.wcoflix.isWcoflix, isTrue);
  });

  test('fromId round-trips; retired and unknown ids fall back to arabic', () {
    for (final m in LibraryMode.values) {
      expect(LibraryMode.fromId(m.id), m);
    }
    for (final old in ['dubbed', 'carateen', 'everything', 'nonsense', null]) {
      expect(LibraryMode.fromId(old), LibraryMode.arabic);
    }
  });
}
