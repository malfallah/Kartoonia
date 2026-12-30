import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import '../models/catalog_source.dart';
import '../models/content_item.dart';
import '../services/playback_error_policy.dart';
import '../services/playback_resolver.dart';
import '../services/player_service.dart';
import '../services/storage_service.dart';
import '../state/app_state.dart';
import '../theme/theme.dart';
import '../web_demo.dart';
import '../widgets/focusable.dart';
import '../widgets/tv_scaler.dart';

class PlayerArgs {
  final String itemId;

  /// Arabic Toons: the episode/movie PAGE url to fetch fresh tokens from.
  /// Stardima: the `play_url` to run through the resolver pipeline.
  final String pageUrl;
  final String title; // Arabic title (shown in the player header)
  final String episodeLabel;
  final int episodeNumber;
  final List<Episode>? episodes; // for prev/next (shows)
  final CatalogSource source;

  /// Browser demo only: `tv/<id>` or `movie/<id>` on TMDB, to find the trailer.
  final String? trailerKey;

  const PlayerArgs({
    required this.itemId,
    required this.pageUrl,
    required this.title,
    required this.episodeLabel,
    required this.episodeNumber,
    this.episodes,
    this.source = CatalogSource.arabicToons,
    this.trailerKey,
  });
}

const _controlsTimeout = Duration(milliseconds: 4200);
const _seekStep = Duration(seconds: 10);
const _saveInterval = Duration(seconds: 5);

/// How many times, after EVERY server has failed, to silently re-run the whole
/// resolver pipeline before surfacing the error overlay. A fresh resolve very
/// often succeeds (stale links/tokens), which is exactly what a manual Retry
/// does — so we do it automatically first.
const _maxAutoRetries = 3;

class PlayerScreen extends ConsumerStatefulWidget {
  final PlayerArgs args;
  const PlayerScreen({super.key, required this.args});
  @override
  ConsumerState<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends ConsumerState<PlayerScreen>
    with WidgetsBindingObserver {
  // The ONE shared libmpv player. We never build/dispose a player here — we only
  // swap its media (see PlayerService) — so a hardware decoder is acquired once
  // and the Android-TV decoder pool can't be drained by opening many episodes.
  Player get _player => PlayerService.instance.player;

  // Per-screen stream subscriptions; cancelled on dispose so the next screen's
  // subscriptions take over while the underlying player keeps living.
  final List<StreamSubscription> _subs = [];

  // current episode (mutable for prev/next)
  late String _pageUrl;
  late String _epLabel;
  late int _epNumber;

  // Held here because dispose() saves progress too, and `ref` throws there.
  late final StorageService _storage;

  int _server = 1;
  List<int> _available = const [1];
  Map<int, PlayableServer> _serverMap = const {};
  int _retry = 0;
  int _autoRetries = 0; // full-pipeline re-resolves after all servers failed
  int _reqId = 0;
  // The shared-player ownership generation this screen's current load holds
  // (returned by PlayerService.stop()). A stale generation means another screen
  // took the player over, so our open() must not land.
  int _session = 0;

  // Stardima resolution is expensive (multi-request pipeline), so cache the
  // resolved server list per play_url to make server-switching instant. Arabic
  // Toons must always re-fetch (tokens are IP/time-bound and expire).
  List<PlayableServer>? _resolvedCache;
  String? _resolvedFor;

  bool _loading = true;
  bool _error = false;
  // String-table key of the error message ('failedAllServers' by default).
  String _errorKey = 'failedAllServers';
  bool _restored = false;
  // Set when a load succeeds; the resume seek runs on the first real
  // position tick after that (see [_subscribe]).
  bool _restorePending = false;
  int _seeksAtLoad = 0; // [_userSeeks] when the pending resume was armed
  // Bumped by every user seek, so the resume check never undoes one.
  int _userSeeks = 0;
  bool _ended = false;

  // Position ticks arrive many times a second. They update only this notifier
  // (read by the scrub bar), never setState on the whole screen — rebuilding
  // the full overlay that often competes with video rendering on weak boxes.
  final ValueNotifier<Duration> _pos = ValueNotifier(Duration.zero);
  Duration get _position => _pos.value;
  Duration _duration = Duration.zero;
  bool _playing = false;

  bool _controlsShown = true;
  Timer? _hideTimer;
  Timer? _saveTimer;
  // "Up next" card + its autoplay countdown. The countdown starts a few seconds
  // BEFORE the episode ends (so it auto-advances right as playback finishes).
  static const int _autoNextLeadSeconds = 5;
  bool _showNextCard = false;
  int _nextCountdown = _autoNextLeadSeconds;
  Timer? _nextTimer;
  bool _advancing = false; // guards against a double episode-advance
  // Pending confirmation that a mid-playback error is a real stall (see
  // [_onPlaybackError]); null/inactive when no error is being confirmed.
  Timer? _errorConfirmTimer;
  bool _serverPanelOpen = false;

  // Focus: a scope for the whole player + a node for the play/pause button so
  // the D-pad always lands on a usable control when the controls appear.
  final FocusScopeNode _playerScope = FocusScopeNode(debugLabel: 'player');
  final FocusNode _playFocus = FocusNode(debugLabel: 'playPause');

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _storage = ref.read(storageProvider);
    PlayerService.instance.ensureCreated();
    _pageUrl = widget.args.pageUrl;
    _epLabel = widget.args.episodeLabel;
    _epNumber = widget.args.episodeNumber;
    // Stardima: always open the FIRST resolved link; Arabic Toons honors the
    // user's saved preferred server.
    _server = widget.args.source == CatalogSource.stardima
        ? 1
        : ref.read(storageProvider).getPreferredServer();
    _subscribe();
    _load(_server);
    _flashControls();
    _saveTimer = Timer.periodic(_saveInterval, (_) => _saveProgress());
    // land focus on play/pause once the controls are mounted
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _playFocus.requestFocus();
    });
  }

  /// Wire this screen to the shared player's state streams. The `error` handler
  /// only acts mid-playback (`!_loading`); errors *during* a load are caught by
  /// [_openAndWait] so a failing host advances to the next server cleanly.
  void _subscribe() {
    final p = _player;
    final svc = PlayerService.instance;
    // position/playing/completed come from the service's LIVE views, which drop
    // events the shared player still emits for the previous media during a
    // swap (they queued phantom "up next" cards and stray auto-advances).
    // duration/error stay raw: _openAndWait needs the first duration/error to
    // detect readiness/failure before the live gate opens.
    _subs.addAll([
      svc.positionLive.listen((pos) {
        if (!mounted) return;
        _pos.value = pos;
        // Resume only once playback has really started: a seek sent while
        // the stream is still starting is reported as done and then lost
        // (seen on a TV: position read 2:18, playback carried on from 0:01).
        if (_restorePending &&
            !_loading &&
            _duration > Duration.zero &&
            pos > const Duration(milliseconds: 500)) {
          _restorePending = false;
          if (_userSeeks != _seeksAtLoad) {
            _restored = true; // the user already moved it; keep their spot
          } else {
            _maybeRestore();
          }
        }
        _maybeStartAutoNext();
      }),
      // Restore is NOT triggered from here: during a load this stream can still
      // carry the PREVIOUS media's duration (the player is shared), and burning
      // the one-shot _restored flag on that stale event skipped the real
      // resume seek. _load calls _maybeRestore once playback is actually ready.
      p.stream.duration.listen((d) {
        if (!mounted) return;
        setState(() => _duration = d);
      }),
      svc.playingLive.listen((pl) {
        if (mounted) setState(() => _playing = pl);
      }),
      svc.completedLive.listen((done) {
        if (done && mounted && !_ended && !_loading) {
          _ended = true;
          _onEnd();
        }
      }),
      p.stream.error.listen((_) {
        if (mounted && !_loading && !_error) _onPlaybackError();
      }),
    ]);
  }

  /// Resolve the playable server list for the current page/play url. Stardima
  /// results are cached per url; Arabic Toons always fetches fresh tokens.
  Future<List<PlayableServer>> _resolveServers() async {
    if (widget.args.source == CatalogSource.stardima) {
      if (_resolvedFor == _pageUrl && _resolvedCache != null) {
        return _resolvedCache!;
      }
      final servers = await resolvePlayback(widget.args.source, _pageUrl);
      _resolvedFor = _pageUrl;
      _resolvedCache = servers;
      return servers;
    }
    return resolvePlayback(widget.args.source, _pageUrl);
  }

  Future<void> _load(int server) async {
    final id = ++_reqId;
    // A new load supersedes any pending error confirmation for the old media.
    _errorConfirmTimer?.cancel();
    setState(() {
      _loading = true;
      _error = false;
      _restored = false;
      _restorePending = false;
      _ended = false;
      _advancing = false;
      _server = server;
      // Nothing plays while loading (the stopped media's 'paused' event is
      // filtered out), so show the play state honestly and keep controls up.
      _playing = false;
    });
    // Take ownership of the shared player for THIS load: silence whatever the
    // previous owner (or our own previous episode) left in it, and hold the
    // generation our open() must present. Anything an older owner still has in
    // flight is now stale and can no longer hijack playback.
    _session = await PlayerService.instance.stop();
    if (id != _reqId || !mounted) return;

    try {
      final servers = await _resolveServers();
      if (id != _reqId || !mounted) return;
      if (servers.isEmpty) throw Exception('no servers');
      _serverMap = {for (final s in servers) s.number: s};
      _available = servers.map((s) => s.number).toList();
      final pick = _serverMap[server] ?? servers.first;
      _server = pick.number;

      // Cap loads so a dead/hanging host can't wedge the player forever.
      // Stardima fails fast to the next link; Arabic Toons gets a longer budget
      // for a fresh token fetch.
      final budget = widget.args.source == CatalogSource.stardima
          ? const Duration(seconds: 18)
          : const Duration(seconds: 30);

      // Reuse the ONE shared player: just point it at the new URL. No decoder is
      // released or re-acquired, so the pool can never be exhausted.
      await _openAndWait(pick.url, pick.headers, budget);
      if (id != _reqId || !mounted) return;

      // The live views only pass events once the new media is marked live,
      // but libmpv reports "playing" while the media is still opening, so
      // that first event is dropped and never repeats. Read the real state
      // now; otherwise the screen believes it is paused (play icon showing,
      // controls never auto-hide).
      final st = _player.state;
      _pos.value = st.position;
      setState(() {
        _loading = false;
        _playing = st.playing;
        if (st.duration > Duration.zero) _duration = st.duration;
      });
      // Playback is live: the saved-progress seek runs on the first real
      // position tick (see [_subscribe]).
      _restorePending = true;
      _seeksAtLoad = _userSeeks;
      _retry = 0;
      _autoRetries = 0;
      // Re-arm the auto-hide timer now that playback is actually ready. Without
      // this, a slow resolve (Stardima's multi-request pipeline routinely
      // outlasts the initial _flashControls timer) leaves the timer already
      // expired when playback finally starts, so the controls stay on screen
      // until the user presses a key. Flashing here makes them hide on their own.
      _flashControls();
    } catch (e) {
      // Logged so a failing source can be diagnosed over adb (`adb logcat`).
      debugPrint('Kartoonia: ${widget.args.source.id} server $server failed: $e');
      if (e is PlaybackUnavailable) {
        // No server can play this title; retrying would only waste time.
        if (id != _reqId || !mounted) return;
        setState(() {
          _error = true;
          _loading = false;
          _errorKey = e.messageKey;
        });
        return;
      }
      // Resolve/open/init failed or timed out. The shared player keeps its
      // decoder — nothing to release — so just decide what to try next.
      if (id != _reqId || !mounted) return;
      _onError();
    }
  }

  /// Swap the shared player's media to [url] and complete once playback actually
  /// starts (first known duration), or fail fast on a playback error / [budget]
  /// timeout so a dead host advances to the next server instead of hanging on a
  /// black screen. Subscribes BEFORE opening so the first duration/error event
  /// can't slip past us.
  Future<void> _openAndWait(
      String url, Map<String, String> headers, Duration budget) {
    final p = _player;
    final c = Completer<void>();
    var settled = false;
    late final StreamSubscription dSub;
    late final StreamSubscription eSub;
    void finish([Object? err]) {
      if (settled) return;
      settled = true;
      dSub.cancel();
      eSub.cancel();
      if (!c.isCompleted) {
        err == null ? c.complete() : c.completeError(err);
      }
    }

    // Ready = a known duration AND open() fully returned. open() ends by
    // (re)starting the playlist entry, which resets playback to 0:00 — a
    // resume seek sent on the first duration event, before that, was lost
    // (seen on a TV: it jumped to the saved spot, then back to the start).
    var hasDuration = false;
    var opened = false;
    void maybeReady() {
      if (hasDuration && opened) finish();
    }

    dSub = p.stream.duration.listen((d) {
      if (d > Duration.zero) {
        hasDuration = true;
        maybeReady();
      }
    });
    eSub = p.stream.error.listen((e) => finish(e));
    // Open after the listeners are attached, routing an open() failure through
    // the same completion path. The session stamp keeps this open from landing
    // if another screen has taken the player over meanwhile.
    PlayerService.instance
        .open(url, headers: headers, session: _session)
        .then((_) {
      opened = true;
      if (p.state.duration > Duration.zero) hasDuration = true;
      maybeReady();
    }, onError: (Object e) => finish(e));
    return c.future.timeout(budget, onTimeout: () {
      finish();
      throw TimeoutException('open timed out');
    });
  }

  /// Handle an error reported *during* playback. libmpv logs at error level for
  /// transient, self-recovering problems too (a retried segment/range request, a
  /// momentary connection reset, a cache underrun), so a single error event does
  /// NOT mean the server died. Treating it as fatal is what popped the
  /// "All servers failed" overlay over a stream that was still playing fine.
  ///
  /// So an error is only a suspicion: snapshot the position, wait briefly, and
  /// fail over ONLY if playback is genuinely stalled (still trying to play yet
  /// not advancing). If it kept advancing, finished, or the user paused, the
  /// error was transient and we leave the running stream untouched.
  void _onPlaybackError() {
    // A confirmation window is already running — let it decide.
    if (_errorConfirmTimer?.isActive ?? false) return;
    final before = _player.state.position;
    _errorConfirmTimer = Timer(const Duration(seconds: 6), () {
      if (!mounted || _loading || _error) return;
      final s = _player.state;
      if (shouldFailOverAfterError(
        positionBefore: before,
        positionNow: s.position,
        playing: s.playing,
        buffering: s.buffering,
        completed: s.completed,
      )) {
        _onError();
      }
    });
  }

  void _onError() {
    if (!mounted) return;
    // Arabic Toons benefits from retrying the same server (a fresh token fetch
    // can succeed). Stardima hosts that fail won't recover on retry, so move to
    // the next resolved link immediately — open them one by one.
    final maxRetry = widget.args.source == CatalogSource.stardima ? 0 : 2;
    if (_retry < maxRetry) {
      _retry++;
      Future.delayed(const Duration(milliseconds: 1500), () {
        if (mounted) _load(_server);
      });
      return;
    }
    // Try the next link in order, one by one.
    final idx = _available.indexOf(_server);
    if (idx >= 0 && idx < _available.length - 1) {
      _retry = 0;
      _load(_available[idx + 1]);
      return;
    }
    // Every link failed. Drop any cached resolution so the next pass re-runs the
    // full resolver pipeline (links/tokens may simply have gone stale).
    _resolvedCache = null;
    _resolvedFor = null;
    // Auto-retry the WHOLE pipeline a few times before surfacing the error — a
    // fresh resolve very often succeeds (exactly what a manual Retry does). The
    // loading spinner stays up meanwhile, so the user just sees it keep trying.
    if (_autoRetries < _maxAutoRetries) {
      _autoRetries++;
      _retry = 0;
      Future.delayed(Duration(milliseconds: 800 * _autoRetries), () {
        if (mounted) _load(1);
      });
      return;
    }
    setState(() {
      _error = true;
      _loading = false;
      _errorKey = 'failedAllServers';
    });
  }

  void _maybeRestore() {
    if (_restored) return;
    final dur = _duration.inSeconds;
    if (dur <= 0) return;
    _restored = true;
    final saved = ref.read(storageProvider).getProgress(_pageUrl);
    debugPrint('Kartoonia: saved progress ${saved?.currentTime}s of ${dur}s');
    if (saved != null &&
        saved.currentTime > 10 &&
        saved.currentTime < dur - 10) {
      _seekToResume(Duration(seconds: saved.currentTime.round()), _reqId, 2);
    }
  }

  /// Seek to the resume point and confirm from the real position a few
  /// seconds later that playback continued from there; re-seek up to
  /// [retries] more times if the stream dropped it.
  void _seekToResume(Duration target, int reqId, int retries) {
    debugPrint('Kartoonia: resume to $target (retries left $retries)');
    _player.seek(target);
    _pos.value = target;
    final seeks = _userSeeks;
    Future.delayed(const Duration(seconds: 3), () {
      if (!mounted || reqId != _reqId || retries <= 0) return;
      if (seeks != _userSeeks) return; // the user moved it themselves
      final at = _player.state.position;
      if (at < target - const Duration(seconds: 5)) {
        _seekToResume(target, reqId, retries - 1);
      }
    });
  }

  void _saveProgress() {
    // Until the resume step has run, the position is still ~0:00; saving it
    // would overwrite the user's saved spot before it is read (seen on a TV:
    // the 5 s save timer fired first and Resume then started from 0:00).
    if (_duration.inSeconds <= 0 || !_restored) return;
    _storage.saveProgress(ProgressEntry(
          itemId: widget.args.itemId,
          episodeUrl: _pageUrl,
          episodeNumber: _epNumber,
          currentTime: _position.inSeconds.toDouble(),
          duration: _duration.inSeconds.toDouble(),
          updatedAt: DateTime.now().millisecondsSinceEpoch,
        ));
  }

  // ---- episode navigation ----
  int get _epIndex {
    final eps = widget.args.episodes;
    if (eps == null) return -1;
    return eps.indexWhere((e) => e.episodeUrl == _pageUrl);
  }

  bool get _hasPrev => _epIndex > 0;
  bool get _hasNext {
    final eps = widget.args.episodes;
    return eps != null && _epIndex >= 0 && _epIndex < eps.length - 1;
  }

  void _goEpisode(Episode ep) {
    _saveProgress();
    _nextTimer?.cancel();
    setState(() {
      _showNextCard = false;
      _pageUrl = ep.episodeUrl;
      _epLabel = '${ref.read(stringsProvider)['epShort']}${ep.episodeNumber}';
      _epNumber = ep.episodeNumber;
      _duration = Duration.zero;
      _retry = 0;
      _autoRetries = 0;
    });
    _pos.value = Duration.zero;
    _load(_server);
    _flashControls();
  }

  void _prev() {
    if (_hasPrev) _goEpisode(widget.args.episodes![_epIndex - 1]);
  }

  void _next() {
    if (_hasNext) _goEpisode(widget.args.episodes![_epIndex + 1]);
  }

  /// While playing, pop the "Up next" card + start its countdown a few seconds
  /// BEFORE the episode ends, so autoplay advances right as playback finishes.
  void _maybeStartAutoNext() {
    // During a load the shared player's position/duration may still describe
    // the PREVIOUS media (near ITS end) — acting on that queued up the next
    // episode of a show the user had only just opened.
    if (_loading || _showNextCard || _ended || _advancing || !_hasNext) return;
    if (_duration <= Duration.zero || _position <= Duration.zero) return;
    if (ref.read(settingsProvider).prefs['autoplay'] == 'off') return;
    if (_duration - _position >
        const Duration(seconds: _autoNextLeadSeconds)) {
      return;
    }
    _startNextCard(countdown: true);
  }

  void _startNextCard({required bool countdown}) {
    _nextTimer?.cancel();
    setState(() {
      _showNextCard = true;
      _nextCountdown = _autoNextLeadSeconds;
      _controlsShown = true;
    });
    if (!countdown) return;
    _nextTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() => _nextCountdown--);
      if (_nextCountdown <= 0) _playNextFromCard();
    });
  }

  void _onEnd() {
    _saveProgressComplete();
    if (!_hasNext) {
      Navigator.maybePop(context);
      return;
    }
    final autoplay = ref.read(settingsProvider).prefs['autoplay'] != 'off';
    if (autoplay) {
      // The pre-end countdown normally advances us; if it never showed (very
      // short episode / seek to the end), advance now.
      _playNextFromCard();
    } else {
      // Manual: show the card and wait for the user to pick Play next / Cancel.
      _startNextCard(countdown: false);
    }
  }

  void _playNextFromCard() {
    if (_advancing) return; // countdown-hit and episode-end can race
    _advancing = true;
    _nextTimer?.cancel();
    setState(() => _showNextCard = false);
    _next();
  }

  void _cancelNextCard() {
    _nextTimer?.cancel();
    setState(() => _showNextCard = false);
  }

  void _saveProgressComplete() {
    if (_duration.inSeconds <= 0) return;
    _storage.saveProgress(ProgressEntry(
          itemId: widget.args.itemId,
          episodeUrl: _pageUrl,
          episodeNumber: _epNumber,
          currentTime: _duration.inSeconds.toDouble(),
          duration: _duration.inSeconds.toDouble(),
          updatedAt: DateTime.now().millisecondsSinceEpoch,
        ));
  }

  // ---- controls ----
  void _flashControls() {
    if (!_controlsShown) setState(() => _controlsShown = true);
    _hideTimer?.cancel();
    _hideTimer = Timer(_controlsTimeout, () {
      if (mounted && _playing && !_serverPanelOpen) {
        setState(() => _controlsShown = false);
      }
    });
  }

  // Tap anywhere (touch devices) toggles the controls.
  void _onSurfaceTap() {
    if (_serverPanelOpen || _error) return;
    if (_controlsShown) {
      _hideTimer?.cancel();
      setState(() => _controlsShown = false);
    } else {
      _flashControls();
    }
  }

  void _togglePlay() {
    _player.playOrPause();
    _flashControls();
  }

  void _seekBy(Duration delta) {
    var target = _position + delta;
    if (target < Duration.zero) target = Duration.zero;
    if (_duration > Duration.zero && target > _duration) target = _duration;
    _userSeeks++;
    _player.seek(target);
    _pos.value = target;
    _flashControls();
  }

  /// Absolute seek used by touch tap/drag on the scrub bar (the D-pad path uses
  /// the relative [_seekBy]). [fraction] is 0..1 of the total duration.
  void _seekToFraction(double fraction) {
    if (_duration <= Duration.zero) return;
    final clamped = fraction.clamp(0.0, 1.0);
    final target = Duration(
        milliseconds: (_duration.inMilliseconds * clamped).round());
    _userSeeks++;
    _player.seek(target);
    _pos.value = target;
    _flashControls();
  }

  String _serverLabel(int n, Map<String, String> t) {
    final label = _serverMap[n]?.label ?? '';
    return label.isEmpty ? '${t['server']} $n' : label;
  }

  void _switchServer(int n) {
    setState(() {
      _serverPanelOpen = false;
      _retry = 0;
      _autoRetries = 0;
    });
    _load(n);
    _flashControls();
  }

  /// Netflix-style: stop playback the moment the player is no longer on screen.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // In a browser, 'inactive' only means the click went elsewhere on the page.
    if (kWebDemo && state == AppLifecycleState.inactive) return;
    if (state != AppLifecycleState.resumed) {
      _saveProgress();
      _player.pause();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _saveProgress();
    _hideTimer?.cancel();
    _saveTimer?.cancel();
    _errorConfirmTimer?.cancel();
    _nextTimer?.cancel();
    for (final s in _subs) {
      s.cancel();
    }
    // Stop playback but DO NOT dispose the player — it is shared and lives for
    // the whole app, so its decoder is reused (never re-acquired) by the next
    // screen. This is what makes the decoder pool impossible to exhaust.
    PlayerService.instance.stop();
    _playFocus.dispose();
    _playerScope.dispose();
    _pos.dispose();
    super.dispose();
  }

  /// Catches every remote key so the user is never locked out: when the
  /// controls are hidden, the first key just reveals them (and keeps focus on a
  /// control); otherwise it resets the auto-hide timer and lets navigation run.
  KeyEventResult _playerKeys(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    // Escape is Back in the browser, and Back leaves the player at once.
    if (kWebDemo && event.logicalKey == LogicalKeyboardKey.escape) {
      return KeyEventResult.ignored;
    }
    if (!_controlsShown) {
      setState(() => _controlsShown = true);
      _flashControls();
      if (!_playFocus.hasFocus &&
          (FocusManager.instance.primaryFocus?.context == null)) {
        _playFocus.requestFocus();
      }
      return KeyEventResult.handled; // swallow the reveal press
    }
    _flashControls();
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final t = ref.watch(stringsProvider);
    return PopScope(
      // Pop fires this BEFORE the route's fade-out + dispose, so stop audio here
      // for an instant, reliable cut the moment the user presses back — dispose
      // then stops the shared player once the transition completes.
      onPopInvokedWithResult: (didPop, _) {
        _player.pause();
        _saveProgress();
      },
      child: FocusScope(
        node: _playerScope,
        child: Focus(
          autofocus: true,
          skipTraversal: true,
          onKeyEvent: _playerKeys,
          child: Scaffold(
            backgroundColor: Colors.black,
            body: Stack(children: [
              // The single shared player surface. media_kit's Video widget
              // letterboxes the stream itself (BoxFit.contain), so no manual
              // AspectRatio/transform is needed.
              Positioned.fill(
                child: Video(
                  controller: PlayerService.instance.controller,
                  controls: NoVideoControls,
                  fit: BoxFit.contain,
                  fill: Colors.black,
                  // Bilinear: cubic upscaling of a full-screen video quad every
                  // frame is heavy on the weak GPUs in cheap TV boxes, and the
                  // gain is invisible at TV viewing distance.
                  filterQuality: FilterQuality.low,
                ),
              ),
              // Touch layer below the controls: a tap toggles them.
              Positioned.fill(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: _onSurfaceTap,
                ),
              ),
              // Control overlays on the scaled 1920×1080 design canvas. The
              // backdrop MUST be transparent — an opaque one would paint over
              // (and hide) the video surface stacked beneath it.
              Positioned.fill(
                child: TvScaler(
                  background: Colors.transparent,
                  child: Stack(children: [
                    if (_loading && !_error)
                      Positioned.fill(
                        child: Center(
                          child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const CircularProgressIndicator(
                                    color: AppColors.primary),
                                const SizedBox(height: 20),
                                Text(
                                    widget.args.source == CatalogSource.stardima
                                        ? t['resolving']!
                                        : t['preparing']!,
                                    style: const TextStyle(
                                        fontSize: 24,
                                        fontWeight: FontWeight.w700,
                                        color: AppColors.ink)),
                              ]),
                        ),
                      ),
                    if (_error) Positioned.fill(child: _errorOverlay(t)),
                    if (!_error)
                      Positioned.fill(
                        child: AnimatedOpacity(
                          opacity: _controlsShown ? 1 : 0,
                          duration: const Duration(milliseconds: 350),
                          child: IgnorePointer(
                            ignoring: !_controlsShown,
                            child: _controls(t),
                          ),
                        ),
                      ),
                    if (_showNextCard && _hasNext)
                      Positioned(
                        right: Spacing.pad,
                        bottom: 56,
                        child: _NextCard(
                          epLabel:
                              '${t['epShort']}${widget.args.episodes![_epIndex + 1].episodeNumber}',
                          nextLabel: t['next_episode']!,
                          playLabel: t['play_now']!,
                          cancelLabel: t['back']!,
                          upNextLabel: t['playing_in']!,
                          countdown:
                              (_nextTimer?.isActive ?? false) ? _nextCountdown : null,
                          onPlay: _playNextFromCard,
                          onCancel: _cancelNextCard,
                        ),
                      ),
                    if (_serverPanelOpen)
                      Positioned.fill(child: _serverPanel(t)),
                  ]),
                ),
              ),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _errorOverlay(Map<String, String> t) => Container(
        color: Colors.black.withValues(alpha: 0.85),
        alignment: Alignment.center,
        padding: const EdgeInsets.all(48),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(t[_errorKey] ?? t['failedAllServers']!,
              textAlign: TextAlign.center,
              style: const TextStyle(
                  fontSize: 24, color: AppColors.inkSoft, height: 1.4)),
          const SizedBox(height: 24),
          PlayerButton(
            icon: Icons.refresh,
            label: t['retry'],
            autofocus: true,
            big: true,
            onPressed: () {
              _retry = 0;
              _autoRetries = 0;
              _load(1);
            },
          ),
        ]),
      );

  Widget _controls(Map<String, String> t) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.bottomCenter,
          end: Alignment.topCenter,
          colors: [Color(0xD9000000), Colors.transparent],
          stops: [0, 0.34],
        ),
      ),
      child: Stack(children: [
        // top
        Positioned(
          top: 48,
          left: Spacing.pad,
          right: Spacing.pad,
          child: Row(children: [
            PlayerButton(
                icon: Icons.arrow_back,
                onPressed: () => Navigator.maybePop(context)),
            const SizedBox(width: 20),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(widget.args.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontFamily: Fonts.display,
                          fontFamilyFallback: Fonts.fallback,
                          fontWeight: FontWeight.w500,
                          fontSize: 38,
                          color: AppColors.ink)),
                  Text(_epLabel,
                      style: TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w800,
                          color: AppColors.inkSoft)),
                ],
              ),
            ),
            Container(
              padding: EdgeInsets.symmetric(
                  horizontal: 20, vertical: 11),
              decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(999)),
              child: Text.rich(TextSpan(children: [
                TextSpan(
                    text: '${t['nowPlaying']} ',
                    style: const TextStyle(color: AppColors.inkSoft)),
                TextSpan(
                    text: _serverLabel(_server, t),
                    style: const TextStyle(color: AppColors.ink)),
              ]),
                  style: TextStyle(
                      fontSize: 20, fontWeight: FontWeight.w800)),
            ),
          ]),
        ),
        // bottom (native transport)
        Positioned(
          left: Spacing.pad,
          right: Spacing.pad,
          bottom: 56,
          child: Column(children: [
            // Force LTR so the seek bar always fills/drags left→right (start on
            // the left, end on the right) even when the app is in Arabic/RTL.
            Directionality(
              textDirection: TextDirection.ltr,
              child: ValueListenableBuilder<Duration>(
                valueListenable: _pos,
                builder: (_, pos, _) => PlayerScrubBar(
                position: pos,
                duration: _duration,
                onSeekBy: _seekBy,
                onSeekToFraction: _seekToFraction,
              ),
              ),
            ),
            const SizedBox(height: 26),
            Directionality(
              textDirection: TextDirection.ltr,
              child:
                  Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              if (widget.args.episodes != null)
                PlayerButton(
                    icon: Icons.skip_previous,
                    onPressed: _hasPrev ? _prev : null),
              PlayerButton(
                  icon: Icons.replay_10,
                  onPressed: () => _seekBy(-_seekStep)),
              PlayerButton(
                icon: _playing ? Icons.pause : Icons.play_arrow,
                big: true,
                focusNode: _playFocus,
                onPressed: _togglePlay,
              ),
              PlayerButton(
                  icon: Icons.forward_10,
                  onPressed: () => _seekBy(_seekStep)),
              if (widget.args.episodes != null)
                PlayerButton(
                    icon: Icons.skip_next,
                    onPressed: _hasNext ? _next : null),
              const SizedBox(width: 26),
              PlayerButton(
                icon: Icons.dns_outlined,
                label: t['server'],
                onPressed: () {
                  setState(() => _serverPanelOpen = true);
                },
              ),
            ]),
            ),
          ]),
        ),
      ]),
    );
  }

  Widget _serverPanel(Map<String, String> t) {
    final servers = _available.isEmpty ? [1] : _available;
    return Align(
      alignment: AlignmentDirectional.centerEnd,
      child: Container(
        width: 560,
        height: double.infinity,
        color: AppColors.bg1,
        padding: const EdgeInsets.fromLTRB(44, 80, 44, 28),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Container(
                width: 62,
                height: 62,
                decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(17),
                    gradient:
                        const LinearGradient(colors: AppColors.primaryGradient)),
                child: const Icon(Icons.dns_outlined,
                    size: 32, color: AppColors.onPrimary),
              ),
              const SizedBox(width: 18),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(t['servers']!,
                        style: const TextStyle(
                            fontFamily: Fonts.display,
                            fontFamilyFallback: Fonts.fallback,
                            fontWeight: FontWeight.w600,
                            fontSize: 38,
                            color: AppColors.ink)),
                    Text(t['chooseServer']!,
                        style: const TextStyle(
                            fontSize: 19,
                            fontWeight: FontWeight.w700,
                            color: AppColors.inkMute)),
                  ],
                ),
              ),
            ]),
            const SizedBox(height: 26),
            Expanded(
              child: ListView(
                children: [
                  for (int i = 0; i < servers.length; i++)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 14),
                      child: _ServerOption(
                        label: _serverLabel(servers[i], t),
                        selected: servers[i] == _server,
                        autofocus: servers[i] == _server,
                        onPressed: () => _switchServer(servers[i]),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            PlayerButton(
              icon: Icons.close,
              label: t['back'],
              onPressed: () => setState(() => _serverPanelOpen = false),
            ),
          ],
        ),
      ),
    );
  }

}

/// End-of-episode "next up" card. Shows the upcoming episode label, an optional
/// autoplay countdown, and Play-now / Cancel controls.
class _NextCard extends StatelessWidget {
  final String epLabel;
  final String nextLabel;
  final String playLabel;
  final String cancelLabel;
  final String upNextLabel;
  final int? countdown;
  final VoidCallback onPlay;
  final VoidCallback onCancel;
  const _NextCard({
    required this.epLabel,
    required this.nextLabel,
    required this.playLabel,
    required this.cancelLabel,
    required this.upNextLabel,
    required this.countdown,
    required this.onPlay,
    required this.onCancel,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 520,
      padding: const EdgeInsets.fromLTRB(28, 24, 28, 24),
      decoration: BoxDecoration(
        color: AppColors.bg1.withValues(alpha: 0.96),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
        boxShadow: [
          BoxShadow(
              color: Colors.black.withValues(alpha: 0.6),
              blurRadius: 40,
              offset: const Offset(0, 18)),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            countdown != null ? '$upNextLabel $countdown' : nextLabel,
            style: const TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w800,
                color: AppColors.inkSoft),
          ),
          const SizedBox(height: 6),
          Text(epLabel,
              style: const TextStyle(
                  fontFamily: Fonts.display,
                  fontFamilyFallback: Fonts.fallback,
                  fontWeight: FontWeight.w600,
                  fontSize: 30,
                  color: AppColors.ink)),
          const SizedBox(height: 18),
          Row(children: [
            PlayerButton(
                icon: Icons.play_arrow,
                label: playLabel,
                autofocus: true,
                onPressed: onPlay),
            const SizedBox(width: 12),
            PlayerButton(
                icon: Icons.close,
                label: cancelLabel,
                onPressed: onCancel),
          ]),
        ],
      ),
    );
  }
}

/// Circular / text control button (design `.ctrl`).
/// Round (or labelled) control shared by the players.
class PlayerButton extends StatelessWidget {
  final IconData icon;
  final String? label;
  final VoidCallback? onPressed;
  final bool big;
  final bool autofocus;
  final FocusNode? focusNode;
  const PlayerButton({
    super.key,
    required this.icon,
    this.label,
    this.onPressed,
    this.big = false,
    this.autofocus = false,
    this.focusNode,
  });

  @override
  Widget build(BuildContext context) {
    final disabled = onPressed == null;
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: 8),
      child: Opacity(
        opacity: disabled ? 0.35 : 1,
        child: Focusable(
          autofocus: autofocus,
          focusNode: focusNode,
          onPressed: onPressed,
          builder: (context, focused) {
            final size = big
                ? 80.0
                : 64.0;
            final iconSize = big
                ? 38.0
                : 30.0;
            final fg = focused ? AppColors.onFocus : AppColors.ink;
            final bg = focused
                ? Colors.white
                : Colors.white.withValues(alpha: 0.12);
            return AnimatedScale(
              scale: focused ? 1.06 : 1,
              duration: const Duration(milliseconds: 150),
              child: label == null
                  ? Container(
                      width: size,
                      height: size,
                      decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: bg,
                          boxShadow: focused ? FocusStyle.button : null),
                      child: Icon(icon, size: iconSize, color: fg),
                    )
                  : Container(
                      height: 64,
                      padding: EdgeInsets.symmetric(horizontal: 24),
                      decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(999),
                          color: bg,
                          boxShadow: focused ? FocusStyle.button : null),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        Icon(icon, size: 28, color: fg),
                        SizedBox(width: 10),
                        Text(label!,
                            style: TextStyle(
                                fontSize: 20,
                                fontWeight: FontWeight.w800,
                                color: fg)),
                      ]),
                    ),
            );
          },
        ),
      ),
    );
  }
}

/// Focusable scrub bar. D-pad LEFT/RIGHT seek ±10s (UP/DOWN move focus away);
/// on touch, tapping or dragging anywhere along the bar seeks to that position.
class PlayerScrubBar extends StatelessWidget {
  final Duration position;
  final Duration duration;
  final void Function(Duration) onSeekBy;
  final void Function(double fraction) onSeekToFraction;
  const PlayerScrubBar({
    super.key,
    required this.position,
    required this.duration,
    required this.onSeekBy,
    required this.onSeekToFraction,
  });

  String _fmt(Duration d) {
    final s = d.inSeconds;
    final h = s ~/ 3600;
    final m = (s % 3600) ~/ 60;
    final sec = (s % 60).toString().padLeft(2, '0');
    return h > 0
        ? '$h:${m.toString().padLeft(2, '0')}:$sec'
        : '$m:$sec';
  }

  @override
  Widget build(BuildContext context) {
    final frac = duration.inMilliseconds > 0
        ? (position.inMilliseconds / duration.inMilliseconds).clamp(0.0, 1.0)
        : 0.0;
    final trackH = 8.0;
    final thumb = 26.0;
    final thumbFocused = 30.0;
    return Row(children: [
      Text(_fmt(position),
          style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w800,
              color: AppColors.inkSoft)),
      SizedBox(width: 22),
      Expanded(
        child: Focus(
          onKeyEvent: (node, event) {
            if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
              return KeyEventResult.ignored;
            }
            if (event.logicalKey == LogicalKeyboardKey.arrowLeft) {
              onSeekBy(const Duration(seconds: -10));
              return KeyEventResult.handled;
            }
            if (event.logicalKey == LogicalKeyboardKey.arrowRight) {
              onSeekBy(const Duration(seconds: 10));
              return KeyEventResult.handled;
            }
            return KeyEventResult.ignored;
          },
          child: Builder(builder: (context) {
            final focused = Focus.of(context).hasFocus;
            return LayoutBuilder(builder: (context, c) {
              final width = c.maxWidth;
              void seekAt(double dx) {
                if (width > 0) onSeekToFraction(dx / width);
              }
              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                // Touch: tap or drag anywhere on the bar jumps to that point
                // (the bar is forced LTR, so dx/width maps straight to 0..1).
                onTapDown: (d) => seekAt(d.localPosition.dx),
                onHorizontalDragStart: (d) => seekAt(d.localPosition.dx),
                onHorizontalDragUpdate: (d) => seekAt(d.localPosition.dx),
                child: SizedBox(
                  height: 28,
                  child: Stack(alignment: Alignment.centerLeft, children: [
                Container(
                  height: trackH,
                  decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.22),
                      borderRadius: BorderRadius.circular(6)),
                ),
                FractionallySizedBox(
                  widthFactor: frac,
                  child: Container(
                    height: trackH,
                    decoration: BoxDecoration(
                        gradient: const LinearGradient(
                            colors: AppColors.primaryGradient),
                        borderRadius: BorderRadius.circular(6)),
                  ),
                ),
                Align(
                  alignment: Alignment(frac * 2 - 1, 0),
                  child: Container(
                    width: focused ? thumbFocused : thumb,
                    height: focused ? thumbFocused : thumb,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: Colors.white,
                      boxShadow: [
                        if (focused)
                          BoxShadow(
                              color: Colors.white.withValues(alpha: 0.3),
                              blurRadius: 0,
                              spreadRadius: 8),
                        BoxShadow(
                            color: Colors.black.withValues(alpha: 0.5),
                            blurRadius: 14,
                            offset: const Offset(0, 4)),
                      ],
                    ),
                  ),
                ),
                  ]),
                ),
              );
            });
          }),
        ),
      ),
      SizedBox(width: 22),
      Text(_fmt(duration),
          style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w800,
              color: AppColors.inkSoft)),
    ]);
  }
}

class _ServerOption extends StatelessWidget {
  final String label;
  final bool selected;
  final bool autofocus;
  final VoidCallback onPressed;
  const _ServerOption({
    required this.label,
    required this.selected,
    required this.autofocus,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    return Focusable(
      autofocus: autofocus,
      onPressed: onPressed,
      builder: (context, focused) {
        final bg = focused ? Colors.white : AppColors.bg2;
        final fg = focused ? AppColors.onFocus : AppColors.ink;
        return AnimatedScale(
          scale: focused ? 1.04 : 1,
          duration: const Duration(milliseconds: 150),
          child: Container(
            padding: EdgeInsets.symmetric(
                horizontal: 26, vertical: 22),
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(16),
              boxShadow: focused ? FocusStyle.button : null,
              border: Border.all(
                color: selected && !focused
                    ? AppColors.accent
                    : Colors.white.withValues(alpha: 0.06),
                width: 2,
              ),
            ),
            child: Row(children: [
              Text(label,
                  style: TextStyle(
                      fontSize: 25,
                      fontWeight: FontWeight.w800,
                      color: fg)),
              const Spacer(),
              if (selected)
                Icon(Icons.check,
                    color: focused ? AppColors.onFocus : AppColors.accent),
            ]),
          ),
        );
      },
    );
  }
}
