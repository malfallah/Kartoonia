import 'package:flutter/material.dart';
import '../theme/theme.dart';
import '../theme/layout.dart';
import 'ensure_visible.dart';

/// A titled horizontal rail. Children are pre-built cards; focusing a card
/// scrolls the rail sideways to it, and focus entering the row brings the row
/// to the top of the page's scroll area.
class ContentRow extends StatelessWidget {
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
  Widget build(BuildContext context) {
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
                      child: const Text(
                        'TOP 10',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 1.5,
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
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                // Room for a focused card's zoom + ring on every side.
                padding: const EdgeInsets.symmetric(
                  horizontal: Spacing.pad,
                  vertical: 26,
                ),
                itemCount: cards.length,
                clipBehavior: Clip.none,
                separatorBuilder: (_, _) => const SizedBox(width: Dims.rowGap),
                itemBuilder: (context, i) => Center(
                  child: EnsureVisibleOnFocus(
                    alignment: 0.15,
                    nearestOnly: true,
                    child: cards[i],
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
