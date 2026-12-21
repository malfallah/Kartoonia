import 'package:flutter_test/flutter_test.dart';
import 'package:kartoonia/services/wcoflix/wcoflix_quality.dart';
import 'package:kartoonia/services/wcoflix/wcoflix_resolver.dart';

/// Fake I/O that serves canned bodies by URL substring, records POSTs, and
/// makes sleep instant — so the full getvid handshake is exercised offline.
class _FakeHttp implements WcoHttp {
  final Map<String, String> routes;
  final posts = <String>[];
  final gets = <String>[];
  /// Optional per-key dynamic responder (call index -> body) for retry tests.
  final Map<String, String Function(int)> dynamicRoutes;
  final _hits = <String, int>{};
  _FakeHttp(this.routes, {this.dynamicRoutes = const {}});
  @override
  Future<String> get(String url, {Map<String, String>? headers}) async {
    gets.add(url);
    for (final e in dynamicRoutes.entries) {
      if (url.contains(e.key)) {
        final n = _hits[e.key] = (_hits[e.key] ?? 0);
        _hits[e.key] = n + 1;
        return e.value(n);
      }
    }
    for (final e in routes.entries) {
      if (url.contains(e.key)) return e.value;
    }
    return '';
  }
  @override
  Future<void> post(String url, String body, {Map<String, String>? headers}) async {
    posts.add('$url|$body');
  }
  @override
  Future<void> sleep(Duration d) async {}
}

const _episode =
    '<iframe rel="nofollow" id="cizgi-js-0" '
    'src="https://embed.wcostream.com/inc/embed/index.php?file=x.flv&fullhd=1&pid=1012000&h=abc&t=1&embed=neptun"></iframe>';

const _player = 'stuff getvid?evid stuff getRedirectedUrl(videoUrl) '
    r'$.getJSON("/inc/embed/getvidlink.php?v=neptun/x.mp4&embed=neptun&fullhd=1", function(){})';

const _getvidJson =
    '{"enc":"E576","server":"https://neptun.wcostream.com","cdn":"https://cdn.x","hd":"H720","fhd":"F1080"}';

const _adWall =
    '<!DOCTYPE html><html><head><title>Announcement</title></head>'
    '<body><div id="announcement"><a>Get PREMIUM Now!</a></div></body></html>';

void main() {
  test('full getvid flow: handshake -> &json redirect -> 720p-first mp4',
      () async {
    final io = _FakeHttp({
      'black-torch': _episode,
      // Matches both `video-js-old.php` and `video-js.php` (either endpoint).
      'video-js': _player,
      'getvidlink.php': _getvidJson,
      'advertisement.js': '',
      // 2026-07 getvid redirect step: `getvid?evid=TOKEN&json` answers with
      // the real edge URL as a JSON string (escaped slashes, like the site).
      'evid=E576&json': r'"https:\/\/e04.wcostream.com\/getvid?evid=E576REAL"',
      'evid=H720&json': r'"https:\/\/e04.wcostream.com\/getvid?evid=H720REAL"',
      'evid=F1080&json': r'"https:\/\/e04.wcostream.com\/getvid?evid=F1080REAL"',
    });
    final streams = await resolveWcoflix(
      'https://www.wcoflix.tv/black-torch-episode-1-english-dubbed',
      http: io,
    );
    // ad-verify was POSTed with a clear nonce for the right pid.
    expect(io.posts.single, contains('/ad-verify'));
    expect(io.posts.single, contains('"status":"clear"'));
    expect(io.posts.single, contains('"id":"1012000"'));
    // First attempt requests the WatchNixtoons2 `video-js-old.php` endpoint.
    expect(io.gets.any((u) => u.contains('video-js-old.php')), isTrue);
    // 720p default is first; all three qualities present.
    expect(streams.first.quality, WcoQuality.p720);
    expect(streams.first.type, 'mp4');
    expect(streams.map((s) => s.quality).toSet(),
        {WcoQuality.p576, WcoQuality.p720, WcoQuality.p1080});
    // Streams carry the REDIRECTED edge URL, not the raw getvid link (which
    // now 404s when fetched directly).
    expect(streams.first.url, 'https://e04.wcostream.com/getvid?evid=H720REAL');
    expect(streams.first.headers['Referer'], 'https://embed.wcostream.com/');
  });

  test('legacy embeds without the &json endpoint fall back to raw getvid URLs',
      () async {
    final io = _FakeHttp({
      'black-torch': _episode,
      'video-js': _player,
      'getvidlink.php': _getvidJson,
      'advertisement.js': '',
      // No &json routes: the fake returns '' for them (endpoint missing).
    });
    final streams = await resolveWcoflix(
      'https://www.wcoflix.tv/black-torch-episode-1-english-dubbed',
      http: io,
    );
    expect(streams.first.url, 'https://neptun.wcostream.com/getvid?evid=H720');
  });

  test('retries the anti-adblock wall until the real player loads', () async {
    // First two player fetches return the ad wall; the third is the player.
    final io = _FakeHttp(
      {
        'black-torch': _episode,
        'getvidlink.php': _getvidJson,
        'advertisement.js': '',
      },
      dynamicRoutes: {
        'video-js': (n) => n < 2 ? _adWall : _player,
      },
    );
    final streams = await resolveWcoflix(
      'https://www.wcoflix.tv/black-torch-episode-1-english-dubbed',
      http: io,
      dwell: Duration.zero,
      retryBackoff: Duration.zero,
    );
    expect(streams.first.url, 'https://neptun.wcostream.com/getvid?evid=H720');
    // One ad handshake per attempt (3 total).
    expect(io.posts.where((p) => p.contains('/ad-verify')).length, 3);
  });

  test('throws when every attempt hits the ad wall', () async {
    final io = _FakeHttp({
      'black-torch': _episode,
      'video-js': _adWall,
      'advertisement.js': '',
    });
    expect(
      () => resolveWcoflix(
        'https://www.wcoflix.tv/black-torch-episode-1-english-dubbed',
        http: io,
        dwell: Duration.zero,
        retryBackoff: Duration.zero,
      ),
      throwsA(isA<WcoflixResolveException>()),
    );
  });

  test('HLS embed path yields a single adaptive stream', () async {
    final io = _FakeHttp({
      '/ep': '<iframe id="anime-js-1" src="https://h.example/frame"></iframe>',
      'frame': '<source src="https://h.example/vid/master.m3u8">',
    });
    final streams = await resolveWcoflix('https://x/ep', http: io);
    expect(streams.single.type, 'hls');
    expect(streams.single.url, 'https://h.example/vid/master.m3u8');
  });

  test('movie title page without a player follows its watch link', () async {
    const titlePage = '<h1>Ratatouille</h1>'
        '<a href="https://www.wcoflix.tv/ratatouille-english-subbed" '
        'class="sonra" rel="bookmark">Ratatouille English Subbed</a>'
        '<a href="https://www.wcoflix.tv/ratatouille-english-dubbed" '
        'class="sonra" rel="bookmark">Ratatouille English Dubbed</a>';
    final io = _FakeHttp({
      'ratatouille-english-dubbed': _episode,
      'wcoflix.tv/ratatouille': titlePage,
      'video-js': _player,
      'getvidlink.php': _getvidJson,
      'advertisement.js': '',
    });
    final streams =
        await resolveWcoflix('https://www.wcoflix.tv/ratatouille', http: io);
    expect(streams, isNotEmpty);
    expect(io.gets.any((u) => u.contains('ratatouille-english-dubbed')), isTrue,
        reason: 'the dubbed watch link is preferred');
  });

  group('movieWatchLink', () {
    const page = 'https://www.wcoflix.tv/up';
    test('prefers a dubbed link, resolves relative hrefs', () {
      const html = '<a href="/up-english-subbed" class="sonra">Up Subbed</a>'
          '<a href="/up-english-dubbed" class="sonra">Up English Dubbed</a>';
      expect(movieWatchLink(html, page),
          'https://www.wcoflix.tv/up-english-dubbed');
    });
    test('falls back to the first watch link', () {
      const html = '<a href="/up-movie" class="dark-episode-item"><span>Up</span></a>';
      expect(movieWatchLink(html, page), 'https://www.wcoflix.tv/up-movie');
    });
    test('null when the page lists nothing, never the page itself', () {
      expect(movieWatchLink('<p>nothing</p>', page), isNull);
      expect(movieWatchLink('<a href="$page" class="sonra">Up</a>', page), isNull);
    });
  });
}
