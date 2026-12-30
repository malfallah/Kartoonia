import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'dart:ui_web' as ui_web;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import '../state/app_state.dart';
import '../theme/theme.dart';
import '../widgets/tv_scaler.dart';
import 'player_screen.dart';

Widget playerFor(PlayerArgs args) => args.trailerKey == null
    ? PlayerScreen(args: args)
    : TrailerScreen(args: args);

// web/demo/trailer.js, a thin wrapper over YouTube's IFrame Player API.
@JS('ktTrailer.create')
external JSObject _create(String videoId, JSFunction onEvent);
@JS('ktTrailer.element')
external JSObject _element();
@JS('ktTrailer.toggle')
external void _toggle();
@JS('ktTrailer.seek')
external void _seek(double seconds);
@JS('ktTrailer.destroy')
external void _destroy(JSObject player);

const _viewType = 'kartoonia-trailer';
bool _registered = false;

/// TMDB key -> YouTube id, fetched once, on the first Play.
Future<Map<String, dynamic>>? _trailers;
Future<Map<String, dynamic>> _loadTrailers() async {
  try {
    final r = await http.get(Uri.base.resolve('demo/trailers.json'));
    if (r.statusCode == 200) return jsonDecode(r.body) as Map<String, dynamic>;
  } catch (_) {}
  _trailers = null; // let the next Play try again
  return const {};
}

/// Plays the title's official YouTube trailer inside the app's player layout.
/// YouTube doesn't allow anything drawn over its player, so the title sits
/// above the picture and the controls below it. Titles without a trailer, or
/// whose trailer won't play here, get the regular player with the demo clip.
class TrailerScreen extends ConsumerStatefulWidget {
  final PlayerArgs args;
  const TrailerScreen({super.key, required this.args});
  @override
  ConsumerState<TrailerScreen> createState() => _TrailerScreenState();
}

class _TrailerScreenState extends ConsumerState<TrailerScreen> {
  JSObject? _player;
  bool _fallback = false;
  bool _playing = false;
  Duration _pos = Duration.zero;
  Duration _dur = Duration.zero;

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    final all = await (_trailers ??= _loadTrailers());
    if (!mounted) return;
    final id = all[widget.args.trailerKey];
    if (id is! String) return setState(() => _fallback = true);
    if (!_registered) {
      _registered = true;
      ui_web.platformViewRegistry
          .registerViewFactory(_viewType, (int _) => _element());
    }
    setState(() => _player = _create(id, _onEvent.toJS));
  }

  void _onEvent(String type, double position, double duration) {
    if (!mounted) return;
    switch (type) {
      case 'error':
        _stop();
        setState(() => _fallback = true);
      case 'ended':
        Navigator.maybePop(context);
      default:
        setState(() {
          _playing = type == 'playing';
          _pos = Duration(milliseconds: (position * 1000).round());
          _dur = Duration(milliseconds: (duration * 1000).round());
        });
    }
  }

  void _stop() {
    final p = _player;
    _player = null;
    if (p != null) _destroy(p);
  }

  @override
  void dispose() {
    _stop();
    super.dispose();
  }

  void _seekTo(Duration to) {
    final ms = to.inMilliseconds.clamp(0, _dur.inMilliseconds);
    _seek(ms / 1000);
    setState(() => _pos = Duration(milliseconds: ms));
  }

  void _seekBy(Duration by) => _seekTo(_pos + by);

  @override
  Widget build(BuildContext context) {
    if (_fallback) return PlayerScreen(args: widget.args);
    final ar = ref.watch(settingsProvider).isRtl;
    return Scaffold(
      backgroundColor: Colors.black,
      body: TvScaler(
        background: Colors.black,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(Spacing.pad, 26, Spacing.pad, 24),
          child: Column(children: [
            Row(children: [
              PlayerButton(
                  icon: Icons.arrow_back,
                  onPressed: () => Navigator.maybePop(context)),
              const SizedBox(width: 20),
              Expanded(
                child: Text(widget.args.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontFamily: Fonts.display,
                        fontFamilyFallback: Fonts.fallback,
                        fontWeight: FontWeight.w500,
                        fontSize: 38,
                        color: AppColors.ink)),
              ),
              const SizedBox(width: 20),
              Text(ar ? 'الإعلان الرسمي على يوتيوب' : 'Official trailer on YouTube',
                  style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                      color: AppColors.inkSoft)),
            ]),
            const SizedBox(height: 18),
            Expanded(
              child: AspectRatio(
                aspectRatio: 16 / 9,
                child: _player == null
                    ? const Center(
                        child: CircularProgressIndicator(
                            color: AppColors.primary))
                    : const HtmlElementView(viewType: _viewType),
              ),
            ),
            const SizedBox(height: 18),
            // Left-to-right in Arabic too, like the main player.
            Directionality(
              textDirection: TextDirection.ltr,
              child: Column(children: [
                PlayerScrubBar(
                  position: _pos,
                  duration: _dur,
                  onSeekBy: _seekBy,
                  onSeekToFraction: (f) => _seekTo(_dur * f),
                ),
                const SizedBox(height: 14),
                Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  PlayerButton(
                      icon: Icons.replay_10,
                      onPressed: () => _seekBy(const Duration(seconds: -10))),
                  PlayerButton(
                      icon: _playing ? Icons.pause : Icons.play_arrow,
                      big: true,
                      autofocus: true,
                      onPressed: () => _toggle()),
                  PlayerButton(
                      icon: Icons.forward_10,
                      onPressed: () => _seekBy(const Duration(seconds: 10))),
                ]),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}
