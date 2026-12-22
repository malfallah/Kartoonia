import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/content_item.dart';
import '../navigation.dart';
import '../state/app_state.dart';
import '../state/wcoflix_providers.dart';
import '../theme/theme.dart';
import '../theme/layout.dart';
import '../widgets/content_card.dart';
import '../widgets/ensure_visible.dart';
import '../widgets/screen_shell.dart';
import '../widgets/selectable_chip.dart';

class SearchScreen extends ConsumerWidget {
  const SearchScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(catalogRevProvider);
    final catalog = ref.watch(catalogProvider);
    final t = ref.watch(stringsProvider);
    final s = ref.watch(searchProvider);
    final notifier = ref.read(searchProvider.notifier);

    bool passFilter(ContentItem x) {
      if (s.filter == 'tv') return x is Show;
      if (s.filter == 'movies') return x is Movie;
      return true;
    }

    final q = s.query.trim();
    // WCOFlix mode searches the WCOFlix catalog; otherwise the Arabic one.
    final everything = ref.watch(libraryModeProvider).isWcoflix;
    final wcoAsync = everything ? ref.watch(wcoSearchProvider(q)) : null;
    final bool wcoLoading = everything && q.isNotEmpty && wcoAsync!.isLoading;
    final List<ContentItem> results = everything
        ? (wcoAsync!.asData?.value ?? const <ContentItem>[])
        : (q.isEmpty
              ? catalog.all
                    .where((x) => x.tmdb != null)
                    .where(passFilter)
                    .take(12)
                    .toList()
              : catalog.search(q).where(passFilter).toList());

    return ScreenShell(
      current: 'search',
      child: Padding(
        padding: const EdgeInsets.fromLTRB(Spacing.pad, 150, Spacing.pad, 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                SizedBox(
                  width: 860,
                  child: _SearchField(
                    query: s.query,
                    hint: t['searchPlaceholder']!,
                    onChanged: notifier.setQuery,
                  ),
                ),
                const SizedBox(width: 32),
                for (final f in const ['all', 'tv', 'movies'])
                  Padding(
                    padding: const EdgeInsetsDirectional.only(end: 12),
                    child: SelectableChip(
                      label: t['filter_$f']!,
                      selected: s.filter == f,
                      onPressed: () => notifier.setFilter(f),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                const Icon(Icons.mic_none, size: 22, color: AppColors.inkMute),
                const SizedBox(width: 8),
                Text(
                  t['searchVoiceHint']!,
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: AppColors.inkMute,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 26),
            Text(
              q.isEmpty
                  ? t['row_popular']!
                  : '${t['resultsFor']} · ${results.length}',
              style: const TextStyle(
                fontFamily: Fonts.display,
                fontFamilyFallback: Fonts.fallback,
                fontWeight: FontWeight.w500,
                fontSize: 30,
                color: AppColors.ink,
              ),
            ),
            const SizedBox(height: 20),
            Expanded(
              child: wcoLoading
                  ? const Center(
                      child: CircularProgressIndicator(
                        color: AppColors.primary,
                      ),
                    )
                  : results.isEmpty
                  ? _empty(t, q.isEmpty)
                  : GridView.builder(
                      clipBehavior: Clip.none,
                      padding: const EdgeInsets.only(top: 12, bottom: 48),
                      gridDelegate:
                          const SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: Dims.browseCols,
                            mainAxisSpacing: 28,
                            crossAxisSpacing: 22,
                            childAspectRatio: Dims.cardW / Dims.cardH,
                          ),
                      itemCount: results.length,
                      itemBuilder: (context, i) => EnsureVisibleOnFocus(
                        child: PosterCard(
                          item: results[i],
                          expand: true,
                          movieLabel: t['movie']!,
                          onPressed: () => AppNav.detail(context, results[i]),
                        ),
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _empty(Map<String, String> t, bool startTyping) => Center(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 120,
          height: 120,
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.05),
            borderRadius: BorderRadius.circular(30),
          ),
          child: const Icon(Icons.search, size: 60, color: AppColors.inkMute),
        ),
        const SizedBox(height: 22),
        Text(
          startTyping ? t['startTyping']! : t['noResults']!,
          style: const TextStyle(
            fontSize: 24,
            fontWeight: FontWeight.w700,
            color: AppColors.inkMute,
          ),
        ),
      ],
    ),
  );
}

/// The search box. Highlight it and press OK to type with the TV's own
/// keyboard (Android's IME), which also takes voice input from its mic key
/// or the remote's mic. Up/Down or Back leave the box; the keyboard's
/// Search key jumps to the results.
class _SearchField extends StatefulWidget {
  final String query;
  final String hint;
  final ValueChanged<String> onChanged;
  const _SearchField({
    required this.query,
    required this.hint,
    required this.onChanged,
  });

  @override
  State<_SearchField> createState() => _SearchFieldState();
}

class _SearchFieldState extends State<_SearchField> {
  final _box = FocusNode(debugLabel: 'searchBox');
  // Not reachable by D-pad traversal: the keyboard opens only on OK, not
  // whenever focus passes over the box.
  late final _edit = FocusNode(
    debugLabel: 'searchEdit',
    skipTraversal: true,
    onKeyEvent: _editKeys,
  );
  late final _ctl = TextEditingController(text: widget.query);

  static bool _isOk(LogicalKeyboardKey k) =>
      k == LogicalKeyboardKey.select ||
      k == LogicalKeyboardKey.enter ||
      k == LogicalKeyboardKey.numpadEnter;

  bool get _editing => _edit.hasFocus;

  @override
  void initState() {
    super.initState();
    _box.addListener(_changed);
    _edit.addListener(_changed);
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void didUpdateWidget(_SearchField old) {
    super.didUpdateWidget(old);
    // The query changed elsewhere (e.g. cleared): show it.
    if (widget.query != _ctl.text) _ctl.text = widget.query;
  }

  @override
  void dispose() {
    _box.dispose();
    _edit.dispose();
    _ctl.dispose();
    super.dispose();
  }

  void _stopEditing() => _box.requestFocus();

  /// Keys while typing (with the keyboard hidden, e.g. after Back): Up/Down
  /// leave the box; OK brings the keyboard back.
  KeyEventResult _editKeys(FocusNode node, KeyEvent e) {
    if (e is! KeyDownEvent) return KeyEventResult.ignored;
    final k = e.logicalKey;
    if (k == LogicalKeyboardKey.arrowUp || k == LogicalKeyboardKey.arrowDown) {
      _stopEditing();
      return KeyEventResult.handled;
    }
    // OK (select, or Enter on remotes that send it) brings the keyboard
    // back. With the keyboard up, its own keys arrive as text, not here.
    if (_isOk(k)) {
      SystemChannels.textInput.invokeMethod<void>('TextInput.show');
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  /// OK on the highlighted box starts typing (opens the keyboard); Down
  /// goes to the FIRST result (plain directional traversal picks the card
  /// nearest the wide box's middle).
  KeyEventResult _boxKeys(FocusNode node, KeyEvent e) {
    if ((e is! KeyDownEvent && e is! KeyRepeatEvent) || !_box.hasPrimaryFocus) {
      return KeyEventResult.ignored;
    }
    if (e is KeyDownEvent && _isOk(e.logicalKey)) {
      _edit.requestFocus();
      return KeyEventResult.handled;
    }
    if (e.logicalKey == LogicalKeyboardKey.arrowDown) {
      final first = _firstResult();
      if (first != null) {
        first.requestFocus();
        return KeyEventResult.handled;
      }
    }
    return KeyEventResult.ignored;
  }

  /// The top/start-most control below the box and its hint line (the first
  /// result card), or null when there are no results.
  FocusNode? _firstResult() {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final below = _box.rect.bottom + 60;
    FocusNode? best;
    for (final n in FocusScope.of(context).traversalDescendants) {
      if (!n.canRequestFocus || n.skipTraversal || n.context == null) continue;
      final r = n.rect;
      if (r.top < below) continue;
      if (best == null) {
        best = n;
        continue;
      }
      final b = best.rect;
      final sameRow = (r.top - b.top).abs() < r.height / 2;
      if (sameRow
          ? (rtl ? r.right > b.right : r.left < b.left)
          : r.top < b.top) {
        best = n;
      }
    }
    return best;
  }

  void _submitted(String _) {
    // Close the keyboard and move to the first result.
    _box.requestFocus();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _firstResult()?.requestFocus();
    });
  }

  @override
  Widget build(BuildContext context) {
    final focused = _box.hasFocus; // the box or its text field
    return PopScope(
      // Back while typing leaves the box instead of the screen.
      canPop: !_editing,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _stopEditing();
      },
      child: Focus(
        focusNode: _box,
        autofocus: true,
        onKeyEvent: _boxKeys,
        child: GestureDetector(
          onTap: () => _edit.requestFocus(),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            height: 84,
            padding: const EdgeInsets.symmetric(horizontal: 26),
            decoration: BoxDecoration(
              color: AppColors.bg2,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: focused
                    ? FocusStyle.ring
                    : Colors.white.withValues(alpha: 0.06),
                width: focused ? 3.5 : 2,
              ),
            ),
            child: Row(
              children: [
                Icon(
                  Icons.search,
                  size: 30,
                  color: focused ? AppColors.ink : AppColors.inkMute,
                ),
                const SizedBox(width: 18),
                Expanded(
                  child: TextField(
                    controller: _ctl,
                    focusNode: _edit,
                    onChanged: widget.onChanged,
                    onSubmitted: _submitted,
                    textInputAction: TextInputAction.search,
                    keyboardType: TextInputType.text,
                    autocorrect: false,
                    cursorColor: AppColors.primary,
                    style: const TextStyle(
                      fontSize: 30,
                      fontWeight: FontWeight.w800,
                      color: AppColors.ink,
                    ),
                    decoration: InputDecoration.collapsed(
                      hintText: widget.hint,
                      hintStyle: const TextStyle(
                        fontSize: 30,
                        fontWeight: FontWeight.w800,
                        color: AppColors.inkMute,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
