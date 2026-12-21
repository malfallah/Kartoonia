# Kartoonia (كرتونيا)

> Arabic cartoons & anime for Android TV / Google TV — a 10‑foot, D‑pad‑first streaming client built in Flutter.

Kartoonia brings four catalogs together behind one simple TV interface:

- **Arabic library** (the default): **Arabic Toons**, **Stardima** and **Carateen**, merged. A title that exists on several sources shows once, and its detail page has a source picker.
- **English library**: **WCOFlix**.

You switch between the two libraries in Settings. My List and Continue Watching work across all of them.

The hard part is **playback**: none of the sites expose a stable video URL, so every stream is resolved at the moment you press play and handed to one shared libmpv player with the exact headers each CDN needs.

---

## Download

📺 **[Download the latest APK](https://github.com/ItisMoe/Kartoonia/releases/latest/download/Kartoonia.apk)** · [All releases](https://github.com/ItisMoe/Kartoonia/releases/latest)

Sideload the APK onto your Android TV / Google TV device (Android 11+). On most devices: enable **Settings → System → Developer options → Install unknown apps** (or **Apps → Security**), then install via a file manager / [Downloader](https://www.aftvnews.com/downloader/) app using the link above. For a quick manual install over USB/ADB:

```bash
adb install Kartoonia.apk
```

### Install with the Downloader app (easiest on a TV)

The [**Downloader**](https://www.aftvnews.com/downloader/) app (free, on the Play Store / Amazon Appstore) is the standard way to sideload onto a TV with just a remote — no file manager or PC needed.

**Downloader code: `6954638`**

1. Install **Downloader** from your TV's app store and open it.
2. In the **Home** tab's URL box, enter `6954638` (or paste the full APK URL: `https://github.com/ItisMoe/Kartoonia/releases/latest/download/Kartoonia.apk`).
3. Press **Go** → **Download**. When it finishes, choose **Install**, then **Done → Delete** to remove the downloaded APK.
4. First time only: Downloader will prompt you to allow installs from unknown sources — enable it, then back out and retry the install.

#### About the code

The code `6954638` is issued by the free [aftv.news](https://aftv.news/code) service and redirects to the latest-APK URL above. Because that URL points at `releases/latest`, **the code keeps working across new releases** — no need to regenerate it when you publish a new version. If you ever need to re-point or refresh it, go to **https://aftv.news/code** and paste `https://github.com/ItisMoe/Kartoonia/releases/latest/download/Kartoonia.apk` again.

---

## Using the app

The top bar has **Search, Home, TV Shows, Movies, My List**, plus **Surprise Me** (plays something random) and **Settings**.

- **Home**: Keep Watching, My List, Top 10, popular shows, movies, then genre rows. Rows rotate daily.
- **Detail**: Play / Resume, add to My List, pick the season and episode, and pick the source (or Arabic/Original audio) when a title has more than one.
- **Player**: play/pause, ±10 s, previous/next episode, and a server picker. If a server fails, the player moves to the next one on its own and re-resolves a few times before it shows an error. The next episode starts automatically (you can turn this off).
- **Settings**: language (العربية / English), library (Arabic / English), autoplay, and app updates.

New versions are announced in the app. It downloads the APK and installs it over the current one, and your list and progress are kept.

---

## Project layout

```
lib/
├─ main.dart, app.dart, navigation.dart, playback.dart
├─ i18n/strings.dart          # English + Arabic UI strings
├─ models/                    # ContentItem (Show / Movie), source + library enums, adapters
├─ services/
│  ├─ catalog_loader.dart     # parses a bundled catalog off the UI isolate
│  ├─ catalog_service.dart    # merged Arabic library: index, search, rows, twins
│  ├─ playback_resolver.dart  # ONE entry point: source + url → playable servers
│  ├─ token_service.dart      # Arabic Toons fresh-token scrape
│  ├─ stardima_resolver.dart  # Stardima multi-stage embed resolution
│  ├─ carateen_resolver.dart  # Carateen /api/episode + AES decrypt
│  ├─ wcoflix/                # WCOFlix catalog, parsers, resolver
│  ├─ player_service.dart     # the single shared libmpv player
│  ├─ storage_service.dart    # watchlist, progress, prefs (SharedPreferences)
│  └─ update_service.dart     # GitHub Releases check
├─ state/                     # Riverpod providers
├─ screens/                   # splash, home, browse, search, detail, player, settings
└─ widgets/                   # cards, rows, hero, top bar, focus helpers, update prompt

android/.../MainActivity.kt   # APK install + device RAM channel
android/.../NetChannel.kt     # TLS-1.2 HTTP for WCOFlix (Cloudflare)
assets/                       # bundled catalogs, fonts, icon
scripts/                      # catalog scrapers / enrichers (not part of the app)
test/                         # unit tests (parsers, resolvers, catalog merge, ranking)
```

---

## The playback pipeline

Everything goes through one function:

```dart
// lib/services/playback_resolver.dart
Future<List<PlayableServer>> resolvePlayback(CatalogSource source, String pageOrPlayUrl)
```

A `PlayableServer` is a URL plus the headers the CDN requires. The player doesn't know or care which site it came from.

| Source | How a stream is found | Where |
|---|---|---|
| Arabic Toons | GET the episode page, regex out the freshly tokenized server URLs. Tokens are IP- and time-bound: **never** reuse URLs from the catalog JSON. Always send `kStreamHeaders` or the CDN returns 403. | `token_service.dart` |
| Stardima | play page → hyperwatching code → per-host embed links → the `.m3u8`/`.mp4` inside each embed (including packed JS). Resolved servers are cached per episode so switching is instant. | `stardima_resolver.dart` |
| Carateen | `/api/episode` returns an AES-256-CBC encrypted payload; decrypt it to get the HLS URL. | `carateen_resolver.dart` |
| WCOFlix | The page → the embed → `getvid` JSON → the stream. Requests go through `NetChannel.kt` (TLS 1.2) because Cloudflare blocks Dart's default TLS 1.3 client. | `wcoflix/` |

The player (`player_screen.dart` + `player_service.dart`) keeps **one** libmpv player for the whole app and only swaps its media, so cheap TV boxes never run out of hardware decoders.

---

## Building

Requirements: Flutter 3.44 (stable), Java 17, Android SDK (`compileSdk 36`, `minSdk 30`).

```bash
flutter pub get
flutter run -d <device-id>          # debug on a TV / emulator
flutter build apk --release         # release APK
```

Release builds are signed with the committed keystore (`android/app/kartoonia-release.jks` + `android/key.properties`). This is deliberate: the in-app updater installs new APKs over the old one, and Android only allows that when every build has the same signature.

Pushing a `v*` tag runs `.github/workflows/release.yml`, which builds `Kartoonia.apk` and attaches it to a GitHub Release.

## Testing

```bash
flutter analyze
flutter test
```

The tests cover the parsers and resolvers for every source, the catalog merge and cross-source twins, fame ranking, resume and progress logic, and the playback error policy.

## Refreshing catalogs

The catalogs are generated JSON files under `assets/`, produced by the scripts in `scripts/`. TMDB enrichment needs a `TMDB_API_KEY` environment variable. Regenerate a catalog, rebuild, and release; the app always loads the catalogs bundled in the APK.

## When videos stop playing

The resolvers scrape third-party sites, so most maintenance is reacting to changes on those sites:

1. **Arabic Toons**: run `dart run scripts/test_token_fetch.dart "<episode page url>"`. If no servers come back, the page markup changed: update `extractServerLinks` and its test. If it extracts but playback gets 403, update `kStreamHeaders`.
2. **Stardima**: check each stage in `stardima_resolver.dart` against the live pages. The parsing functions are unit-tested, so update the fixtures with the regexes.
3. **Carateen**: check the `/api/episode` response shape and the key in `carateen_resolver.dart`.
4. **WCOFlix**: check the parsers in `wcoflix/` against the live pages, and whether the mirror domain moved (`wcoflix_domain.dart`).

## Conventions

- Keep the player source-agnostic: site-specific logic lives behind `resolvePlayback` and the adapters.
- Ratings are used only for ordering, never shown.
- The 1920×1080 canvas scaling is applied per screen (`ScreenShell` / `TvScaler`), not globally, so the video surface renders at native size.
