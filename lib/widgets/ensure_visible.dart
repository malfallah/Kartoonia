import 'package:flutter/material.dart';

/// Scrolls its subtree into view whenever any descendant gains focus.
///
/// By default this reveals it in every enclosing scrollable. With
/// [nearestOnly] it scrolls only the closest one: a card inside a row then
/// moves just its row sideways, while the row (wrapped separately) decides the
/// page's vertical position. That split keeps the page from settling at
/// whatever offset the card's own reveal happened to pick.
class EnsureVisibleOnFocus extends StatelessWidget {
  final Widget child;
  final double alignment;
  final bool nearestOnly;
  const EnsureVisibleOnFocus({
    super.key,
    required this.child,
    this.alignment = 0.1,
    this.nearestOnly = false,
  });

  @override
  Widget build(BuildContext context) {
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onFocusChange: (focused) {
        if (!focused) return;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          final ctx = context;
          if (!ctx.mounted) return;
          const duration = Duration(milliseconds: 280);
          const curve = Curves.easeOutCubic;
          if (!nearestOnly) {
            Scrollable.ensureVisible(ctx,
                alignment: alignment, duration: duration, curve: curve);
            return;
          }
          final position = Scrollable.maybeOf(ctx)?.position;
          final object = ctx.findRenderObject();
          if (position == null || object == null) return;
          position.ensureVisible(object,
              alignment: alignment, duration: duration, curve: curve);
        });
      },
      child: child,
    );
  }
}
