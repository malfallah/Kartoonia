import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:media_kit/media_kit.dart';
import 'package:path_provider/path_provider.dart';
import 'app.dart';
import 'services/catalog_service.dart';
import 'services/device_perf.dart';
import 'services/storage_service.dart';
import 'state/app_state.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // A TV is driven by a remote: always draw the focus highlight. (Flutter's
  // default on Android hides it until the first key press.)
  FocusManager.instance.highlightStrategy =
      FocusHighlightStrategy.alwaysTraditional;
  // Initialize libmpv once for the process (required before any Player is built).
  MediaKit.ensureInitialized();
  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  await SystemChrome.setPreferredOrientations(const [
    DeviceOrientation.landscapeLeft,
    DeviceOrientation.landscapeRight,
  ]);

  // Size the decoded-image cache to the box: a big cache stops scrolled-away
  // posters being re-fetched, but on a ~1 GB TV stick it drives GC churn and
  // invites the low-memory killer, which reads as "the whole app is laggy".
  final lowRam = await _isLowRamDevice();
  DevicePerf.lowSpec = lowRam;
  PaintingBinding.instance.imageCache
    ..maximumSizeBytes = (lowRam ? 96 : 192) << 20
    ..maximumSize = lowRam ? 800 : 1500;

  final storage = await StorageService.create();

  // The catalogs are NOT awaited: tens of MB of JSON take seconds to parse on
  // a low-end TV box. The UI boots instantly against an empty catalog, the
  // parse runs in background isolates, and the splash waits on
  // [catalogReadyProvider] before routing to Home.
  final catalog = CatalogService.empty();
  final catalogReady = Completer<void>();

  final container = ProviderContainer(
    overrides: [
      storageProvider.overrideWithValue(storage),
      catalogProvider.overrideWithValue(catalog),
      catalogReadyProvider.overrideWithValue(catalogReady.future),
    ],
  );

  runApp(
    UncontrolledProviderScope(
      container: container,
      child: const KartooniaApp(),
    ),
  );

  unawaited(() async {
    try {
      await catalog.loadMergedInPlace();
    } catch (_) {
      // Even a failed load must release the splash — Home renders what exists.
    } finally {
      catalogReady.complete();
      container.read(catalogRevProvider.notifier).state++;
    }
    unawaited(_deleteOldCatalogDownloads());
  }());
}

/// Older versions downloaded catalog updates (tens of MB) into app storage.
/// The app now only uses the catalogs bundled in the APK, so reclaim that
/// space on cheap TV sticks. Best-effort and idempotent.
Future<void> _deleteOldCatalogDownloads() async {
  try {
    final dir = Directory('${(await getApplicationSupportDirectory()).path}/catalogs');
    if (await dir.exists()) await dir.delete(recursive: true);
  } catch (_) {}
}

/// True on boxes with less than ~1.6 GB of RAM (the cheap TV-stick class the
/// app must stay smooth on). Any failure → assume enough memory.
Future<bool> _isLowRamDevice() async {
  try {
    const channel = MethodChannel('kartoonia/app');
    final total = await channel.invokeMethod<int>('totalMemBytes') ?? -1;
    return total > 0 && total < 1600 * 1024 * 1024;
  } catch (_) {
    return false;
  }
}
