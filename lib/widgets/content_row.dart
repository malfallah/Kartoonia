import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../theme/theme.dart';
import '../theme/layout.dart';
import 'ensure_visible.dart';

/// A titled horizontal rail. Children are pre-built cards; focusing a card
/// scrolls the rail sideways to it, and focus entering the row brings the row
/// to the top of the page's scroll area. Left/Right stop at the row's ends
/// instead of jumping to another row.
class ContentRow extends StatefulWidget {
  final String title;
  final int? count;
  final bool top10Badge;
  final List<Widget> cards;

  /// Where the row settles in the page's scroll area when focus enters it
  /// (an [EnsureVisibleOnFocus] alignment: 0 = flush with the top). Screens
  /// whose scroll area runs under the top bar pass a larger value.
  final double snapAlignment;

  const ContentRow({
    super.key,
    required this.title,
    required this.cards,
    this.count,
    this.top10Badge = false,
    this.snapAlignment = 0,
  });

  @override
  State<ContentRow> createState() => _ContentRowState();
}

class _ContentRowState extends State<ContentRow> {
  // Index of the focused card in this row, or -1.
  int _focused = -1;

  /// At the first/last card, swallow the arrow that would leave the row
  /// sideways. Without this, directional traversal finds no card further that
  /// way in the row and picks the nearest one in that direction anywhere —
  /// usually in the row below.
  KeyEventResult _stopAtEnds(FocusNode node, KeyEvent e) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final k = e.logicalKey;
    if (k != LogicalKeyboardKey.arrowLeft &&
        k != LogicalKeyboardKey.arrowRight) {
      return KeyEventResult.ignored;
    }
    if (_focused < 0) return KeyEventResult.ignored;
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final forward = (k == LogicalKeyboardKey.arrowRight) != rtl;
    if (forward && _focused >= widget.cards.length - 1) {
      return KeyEventResult.handled;
    }
    if (!forward && _focused <= 0) return KeyEventResult.handled;
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final title = widget.title;
    final count = widget.count;
    final top10Badge = widget.top10Badge;
    final cards = widget.cards;
    final snapAlignment = widget.snapAlignment;
    if (cards.isEmpty) return const SizedBox.shrink();
    // When focus enters the row, bring the whole row (title included) to the
    // top of the page's scroll area; cards only scroll the row sideways.
    return EnsureVisibleOnFocus(
      alignment: snapAlignment,
      nearestOnly: true,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                Spacing.pad,
                0,
                Spacing.pad,
                0,
              ),
              child: Row(
                textBaseline: TextBaseline.alphabetic,
                crossAxisAlignment: CrossAxisAlignment.baseline,
                children: [
                  Flexible(
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontFamily: Fonts.display,
                        fontFamilyFallback: Fonts.fallback,
                        fontWeight: FontWeight.w500,
                        fontSize: 32,
                        letterSpacing: 0.2,
                        color: AppColors.ink,
                      ),
                    ),
                  ),
                  const SizedBox(width: 14),
                  if (top10Badge)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 11,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(7),
                        gradient: const LinearGradient(
                          colors: AppColors.primaryGradient,
                        ),
                      ),
                      child: Text(
                        Directionality.of(context) == TextDirection.rtl
                            ? 'الأفضل 10'
                            : 'TOP 10',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w900,
                          // Spacing would pull joined Arabic letters apart.
                          letterSpacing:
                              Directionality.of(context) == TextDirection.rtl
                                  ? 0
                                  : 1.5,
                          color: AppColors.onPrimary,
                        ),
                      ),
                    )
                  else if (count != null)
                    Text(
                      '$count',
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: AppColors.inkMute,
                      ),
                    ),
                ],
              ),
            ),
            SizedBox(
              height: _railHeight,
              child: Focus(
                canRequestFocus: false,
                skipTraversal: true,
                onKeyEvent: _stopAtEnds,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  // Room for a focused card's zoom + ring on every side.
                  padding: const EdgeInsets.symmetric(
                    horizontal: Spacing.pad,
                    vertical: 26,
                  ),
                  itemCount: cards.length,
                  clipBehavior: Clip.none,
                  separatorBuilder: (_, _) =>
                      const SizedBox(width: Dims.rowGap),
                  itemBuilder: (context, i) => Center(
                    child: Focus(
                      canRequestFocus: false,
                      skipTraversal: true,
                      onFocusChange: (f) {
                        if (f) {
                          _focused = i;
                        } else if (_focused == i) {
                          _focused = -1;
                        }
                      },
                      child: EnsureVisibleOnFocus(
                        alignment: 0.15,
                        nearestOnly: true,
                        child: cards[i],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // tall enough for the largest card + its focus zoom and ring
  double get _railHeight => Dims.cardH + 64;
}
