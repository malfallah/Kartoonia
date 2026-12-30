import 'dart:js_interop';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../state/app_state.dart';
import '../theme/theme.dart';
import '../widgets/pill.dart';
import '../widgets/tv_scaler.dart';
import 'player_screen.dart';

Widget playerFor(PlayerArgs args) => TrailerScreen(args: args);

// web/demo/trailer.js: YouTube's own player, laid over the app.
@JS('ktTrailer.open')
external void _open(
    String keys, String title, String backLabel, bool rtl, JSFunction onEvent);
@JS('ktTrailer.close')
external void _close();

/// The browser demo's player: the title's trailer in YouTube's own player. This
/// widget is the page behind it, and what shows when there is nothing to play.
class TrailerScreen extends ConsumerStatefulWidget {
  final PlayerArgs args;
  const TrailerScreen({super.key, required this.args});
  @override
  ConsumerState<TrailerScreen> createState() => _TrailerScreenState();
}

class _TrailerScreenState extends ConsumerState<TrailerScreen> {
  bool _nothing = false;

  @override
  void initState() {
    super.initState();
    _open(
      widget.args.trailerKeys.join(','),
      widget.args.title,
      ref.read(stringsProvider)['back']!,
      ref.read(settingsProvider).isRtl,
      _onEvent.toJS,
    );
  }

  /// 'back' (the user left, or it ended) or 'none' (no video that plays here).
  void _onEvent(String type) {
    if (!mounted) return;
    if (type == 'none') {
      setState(() => _nothing = true);
    } else {
      Navigator.maybePop(context);
    }
  }

  @override
  void dispose() {
    _close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ar = ref.watch(settingsProvider).isRtl;
    final t = ref.watch(stringsProvider);
    return Scaffold(
      backgroundColor: AppColors.bg0,
      body: !_nothing
          ? null
          : TvScaler(
              background: AppColors.bg0,
              child: Center(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Text(widget.args.title,
                      textAlign: TextAlign.center,
                      maxLines: 2,
                      style: const TextStyle(
                          fontFamily: Fonts.display,
                          fontFamilyFallback: Fonts.fallback,
                          fontWeight: FontWeight.w600,
                          fontSize: 64,
                          color: AppColors.ink)),
                  const SizedBox(height: 20),
                  SizedBox(
                    width: 900,
                    child: Text(
                        ar
                            ? 'لا يوجد إعلان لهذا العنوان. الحلقات الكاملة تعمل في تطبيق التلفاز.'
                            : 'There is no trailer for this title. Full episodes play in the TV app.',
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                            fontSize: 28,
                            height: 1.5,
                            color: AppColors.inkSoft)),
                  ),
                  const SizedBox(height: 40),
                  Row(mainAxisSize: MainAxisSize.min, children: [
                    Pill(
                      label: t['back']!,
                      icon: Icons.arrow_back,
                      variant: PillVariant.primary,
                      autofocus: true,
                      onPressed: () => Navigator.maybePop(context),
                    ),
                    const SizedBox(width: 16),
                    Pill(
                      label: ar ? 'ابحث في يوتيوب' : 'Search YouTube',
                      icon: Icons.search,
                      onPressed: () => launchUrl(Uri.https('www.youtube.com',
                          '/results', {'search_query': widget.args.title})),
                    ),
                  ]),
                ]),
              ),
            ),
    );
  }
}
