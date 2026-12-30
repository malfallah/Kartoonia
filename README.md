<div align="center">

<img src="assets/icon/icon.png" width="96" alt="Kartoonia icon" />

# Kartoonia · كرتونيا

**Cartoons and anime for your Android TV, in Arabic and English, made for the remote.**

[![Latest release](https://img.shields.io/github/v/release/malfallah/Kartoonia?label=latest&color=ff5a6e)](https://github.com/malfallah/Kartoonia/releases/latest)
![Android TV](https://img.shields.io/badge/Android%20TV%20%2F%20Google%20TV-Android%2011%2B-3ddc84)
![Languages](https://img.shields.io/badge/UI-English%20%7C%20%D8%A7%D9%84%D8%B9%D8%B1%D8%A8%D9%8A%D8%A9-ffa23a)

**[Try it in your browser](https://malfallah.github.io/Kartoonia/)** · **[Download the APK](https://github.com/malfallah/Kartoonia/releases/latest/download/Kartoonia.apk)** · Downloader code **`6954638`** · [All releases](https://github.com/malfallah/Kartoonia/releases)

<img src="docs/screenshots/home.jpg" alt="Kartoonia home screen" width="100%" />

</div>

---

## What it is

Kartoonia is a free TV app that puts thousands of cartoons, anime series and animated movies on one big-screen interface, with no account and no setup. It's built for the living room: everything works with the remote's arrow keys and OK, text is readable from the sofa, and what's focused is always clearly highlighted.

It has two libraries, which you switch between in Settings:

| Library | What's in it |
|---|---|
| **Arabic** (default) | Arabic-dubbed cartoons and anime from **Arabic Toons**, **Stardima** and **Carateen**, merged into one catalog. A title available on several sites shows up once, and you choose the source on its page. |
| **English** | The **WCOFlix** catalog of English-dubbed and subtitled cartoons and anime. |

The interface itself is available in **English** and **Arabic** (right-to-left).

## Highlights

- **Spotlight Home.** The top of the screen shows the artwork, year, genres and story of whatever you're on. Below it: Keep Watching, My List, Top 10 Today (a daily pick of popular titles), popular shows, movie night and genre rows, reshuffled every day.
- **Picks up where you left off.** Every episode and movie remembers its position, and Keep Watching takes you straight back in.
- **My List.** Save shows and movies with one button and find them on their own tab.
- **Search by voice.** Search uses your TV's own keyboard, so you can type with the remote or hold the mic button and say the name.
- **Several sources per title.** When a show exists on more than one site, you can switch between them right on its page, and when an English version exists, between the Arabic dub and the original audio.
- **Reliable playback.** If a server fails, the player tries the next one by itself. The next episode starts automatically (you can turn this off).
- **Surprise Me.** The shuffle button in the top bar plays something random.
- **Stays up to date.** New versions are announced inside the app, which downloads them and opens the installer for you; your list and progress are kept.

## A tour

### Home

The spotlight follows your focus, so you can see what something is before opening it.

<img src="docs/screenshots/home.jpg" alt="Home screen with the spotlight" width="100%" />

### Fully in Arabic

Switch the interface to Arabic in Settings and the whole layout mirrors for right-to-left reading.

<img src="docs/screenshots/home_ar.jpg" alt="Home screen in Arabic" width="100%" />

### Show page

Play or resume, add to My List, pick a season and episode, and see similar titles.

<img src="docs/screenshots/detail.jpg" alt="A show's page with seasons and episodes" width="100%" />

When a title is on more than one site, its page lets you choose the **source**, and when an English version exists, the **audio** (Arabic dub or original).

<img src="docs/screenshots/sources.jpg" alt="Source and audio pickers on a show's page" width="100%" />

### Player

Play/pause, skip 10 seconds back or forward, previous and next episode, and a server picker. The controls fade away while you watch.

<img src="docs/screenshots/player.jpg" alt="The player with its controls" width="100%" />

### TV Shows and Movies

The most popular titles first, then a row per genre. Filter by genre or by first letter (Arabic or Latin) from the bar at the top.

<img src="docs/screenshots/browse.jpg" alt="Browsing TV shows" width="100%" />

### Search with your voice

Highlight the search box and press **OK**: your TV's keyboard opens. Type, or **hold the mic button** and say the title. Results appear as you go, and the keyboard's search key takes you to them.

<img src="docs/screenshots/search.jpg" alt="Search with the TV keyboard and voice input" width="100%" />

### English library

The same interface over the WCOFlix catalog.

<img src="docs/screenshots/home_en.jpg" alt="Home screen in the English library" width="100%" />

### Settings

Interface language, library, autoplay, and a manual update check.

<img src="docs/screenshots/settings.jpg" alt="Settings" width="100%" />

## Install

Kartoonia runs on **Android TV and Google TV devices with Android 11 or newer** (Chromecast with Google TV, Google TV Streamer, Android TV boxes and TVs). It isn't on the Play Store, so you install the APK yourself; it takes about two minutes.

### With the Downloader app (easiest, remote only)

1. Install **Downloader** by AFTVnews from your TV's app store and open it.
2. In the URL box on its **Home** tab, enter the code **`6954638`** and press **Go**.
3. When the download finishes, choose **Install**. If your TV asks, allow Downloader to install unknown apps, then try again.
4. Choose **Done**, then **Delete** to remove the installer file. Kartoonia is now in your apps.

The code always points to the latest release, so it keeps working for future versions.

### From a computer

Download [Kartoonia.apk](https://github.com/malfallah/Kartoonia/releases/latest/download/Kartoonia.apk) and install it over ADB:

```bash
adb install -r Kartoonia.apk
```

### Updating

When a new version is out, Kartoonia tells you on start-up, downloads it and opens Android's installer; just confirm. You can also check from **Settings → Check for updates**. Your list, progress and settings are kept.

## Using the remote

| Button | What it does |
|---|---|
| **Arrows** | Move around. Rows stop at their ends; **Up** from the top of a page goes to the menu. |
| **OK** | Open, play, or select. On the search box, opens the keyboard. |
| **Hold OK** on a Keep Watching card | More options (for example, remove it from the row). |
| **Back** | Close the keyboard, leave the player, or go back a page. |
| **Mic** (with the keyboard open) | Say what you're looking for. |

## When something doesn't play

Kartoonia streams from third-party sites, and they sometimes have outages.

- The player already tries every server for the episode. If it still fails, open the **Server** menu in the player and pick another one.
- If the title is on several sites, go back to its page and choose a different **source**.
- Check **Settings → Check for updates**: fixes for changes on those sites arrive as app updates.

---

## For developers

<details>
<summary><b>Building, testing and how it works</b></summary>

### Stack

Flutter 3.44 with Riverpod, media_kit (libmpv) for playback, bundled JSON catalogs parsed off the UI isolate. The UI is laid out on a fixed 1920×1080 canvas that scales to the screen, and is driven entirely by focus traversal.

### Build

Requirements: Flutter 3.44 (stable), Java 17, Android SDK (`compileSdk 36`, `minSdk 30`).

```bash
flutter pub get
flutter run -d <device-id>          # on a TV or emulator
flutter build apk --release
```

Release builds are signed with the committed keystore (`android/app/kartoonia-release.jks` + `android/key.properties`), deliberately: the in-app updater installs new APKs over the old one, which Android allows only when every build has the same signature.

### Test

```bash
flutter analyze
flutter test
```

The tests cover every source's parsers and resolvers, the catalog merge and cross-source twins, ranking, resume and progress, the playback error policy, D-pad focus behaviour, and a smoke test that opens every screen in both languages.

### Release

Bump `version:` in `pubspec.yaml`, then push a matching tag (`v4.1.0` for `4.1.0+35`). `.github/workflows/release.yml` checks the tag against the version, runs the tests, builds `Kartoonia.apk` and publishes the GitHub Release the app's updater reads.

### Website and browser demo

`scripts/build_site.sh` builds the landing page (`site/`) plus this same app compiled for the browser into `build/site`, and `.github/workflows/pages.yml` publishes it on every push to `main` (set **Settings → Pages → Source** to **GitHub Actions** once). Browsers can't reach the source sites, so the demo plays each title's official YouTube trailer (`web/demo/trailers.json`, refreshed with `scripts/fetch_trailers.py` and a TMDB key), or one open-licensed clip when there isn't one; everything specific to it is in `lib/web_demo.dart`.

### Project layout

```
lib/
├─ screens/        splash, home, browse, search, detail, player, settings
├─ widgets/        cards, rows, top bar, screen shell (focus scopes), focus helpers
├─ services/       catalog loading/merge, per-source resolvers, player, storage, updates
├─ models/         ContentItem (Show / Movie), sources, adapters
├─ state/          Riverpod providers
└─ i18n/           English and Arabic strings
android/           MainActivity (APK install), NetChannel (TLS 1.2 for WCOFlix)
assets/            bundled catalogs, fonts, icon
scripts/           catalog scrapers and enrichers (not part of the app)
```

### Playback

Every stream goes through one function, `resolvePlayback(source, url)` in `lib/services/playback_resolver.dart`, which returns playable servers (a URL plus the headers its CDN needs). The player never knows which site a stream came from, and the app keeps a single libmpv player so low-end TV boxes don't run out of hardware decoders.

| Source | How a stream is found |
|---|---|
| Arabic Toons | Scrape the episode page for freshly tokenized server URLs (they're IP- and time-bound, so never reuse catalog URLs). |
| Stardima | Play page → embed links per host → the `.m3u8`/`.mp4` inside each embed, including packed JS. |
| Carateen | `/api/episode` returns an AES-256-CBC payload that decrypts to the HLS URL. |
| WCOFlix | Page → embed → `getvid` JSON → stream, over TLS 1.2 (`NetChannel.kt`) because Cloudflare rejects Dart's TLS 1.3 client. |

When a site changes, its resolver and the matching unit tests are the place to look (`scripts/test_token_fetch.dart` checks Arabic Toons quickly).

### Catalogs

The catalogs under `assets/` are generated by the scripts in `scripts/` (TMDB enrichment needs a `TMDB_API_KEY` environment variable). `scripts/slim_catalogs.py` trims them for the app and drops TMDB matches that point at live-action titles.

</details>

## Disclaimer

Kartoonia doesn't host any video. It's a viewer for publicly available third-party websites, and all titles, artwork and trademarks belong to their respective owners.
