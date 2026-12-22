import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../theme/theme.dart';
import 'top_bar.dart';
import 'tv_scaler.dart';

/// Wraps a screen with the persistent top bar + content on the scaled 1920×1080
/// canvas, with **separate focus scopes** for the tabs and the content.
///
/// Directional focus traversal is bounded by the nearest [FocusScope], so
/// LEFT/RIGHT within the content can never leak up to the tabs. Crossing is
/// explicit: UP from the top of the content jumps to the tabs; DOWN from the
/// tabs re-enters the content.
class ScreenShell extends StatefulWidget {
  final String current;
  final Widget child;
  final bool showChrome;
  final Color? background;

  /// Full-screen layer painted behind the letterboxed canvas (see
  /// [TvScaler.backdrop]) — Home passes a blurred hero backdrop so the hero
  /// fills the physical width on non-16:9 panels.
  final Widget? backdrop;

  /// Give the top bar an opaque background (see [TopBar.solid]).
  final bool solidBar;

  const ScreenShell({
    super.key,
    required this.current,
    required this.child,
    this.showChrome = true,
    this.background,
    this.backdrop,
    this.solidBar = false,
  });

  @override
  State<ScreenShell> createState() => _ScreenShellState();
}

class _ScreenShellState extends State<ScreenShell> {
  final FocusScopeNode _tabsScope = FocusScopeNode(debugLabel: 'tabs');
  final FocusScopeNode _contentScope = FocusScopeNode(debugLabel: 'content');
  final FocusNode _activeTab = FocusNode(debugLabel: 'activeTab');
  Timer? _focusCheck;
  // Consecutive checks that found nothing focused and nothing to focus.
  int _emptyChecks = 0;

  @override
  void initState() {
    super.initState();
    // Safety net, for the screen's whole life: a VISIBLE control must have
    // focus. If none does (no card autofocused, an empty My List, the
    // focused card replaced after a library switch), focus the first control
    // in the content, or the screen's own tab. Costs nothing while focus is
    // on a control.
    _focusCheck = Timer.periodic(
        const Duration(milliseconds: 150), (_) => _ensureVisibleFocus());
  }

  /// True when nothing that draws a highlight has focus: no focus at all, or
  /// only a bare scope (the route's, the content's or the tabs').
  bool _nothingHighlighted() {
    final f = FocusManager.instance.primaryFocus;
    return f == null || f is FocusScopeNode;
  }

  FocusNode? _firstIn(FocusScopeNode scope) {
    for (final n in scope.traversalDescendants) {
      if (n.canRequestFocus && !n.skipTraversal && n.context != null) return n;
    }
    return null;
  }

  void _ensureVisibleFocus() {
    if (!mounted || !_nothingHighlighted()) {
      _emptyChecks = 0;
      return;
    }
    // Leave focus alone while another route (a dialog, the next screen) is
    // on top.
    if (!(ModalRoute.of(context)?.isCurrent ?? true)) return;
    final first = _firstIn(_contentScope);
    if (first != null) {
      _emptyChecks = 0;
      first.requestFocus();
    } else if (++_emptyChecks >= 3 && widget.showChrome) {
      // Content has nothing to focus (empty, or still loading): the tabs.
      _focusTabs();
    }
  }

  @override
  void dispose() {
    _focusCheck?.cancel();
    _tabsScope.dispose();
    _contentScope.dispose();
    _activeTab.dispose();
    super.dispose();
  }

  KeyEventResult _contentKeys(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
      // Move up within the content; if already at the top, cross to the tabs.
      final moved = _contentScope.focusInDirection(TraversalDirection.up);
      if (!moved && widget.showChrome) _focusTabs();
      return KeyEventResult.handled;
    }
    return KeyEventResult
        .ignored; // left/right/down use default (scoped) traversal
  }

  /// Move focus into the top bar ONTO A TAB: the one last used there, else
  /// the current screen's tab, else the first. (Focusing the bare scope
  /// highlights nothing, so the user couldn't see where focus went.)
  void _focusTabs() {
    if (_tabsScope.focusedChild != null) {
      _tabsScope.requestFocus();
      return;
    }
    if (_activeTab.context != null && _activeTab.canRequestFocus) {
      _activeTab.requestFocus();
      return;
    }
    for (final n in _tabsScope.traversalDescendants) {
      if (n.canRequestFocus && !n.skipTraversal) {
        n.requestFocus();
        return;
      }
    }
    _tabsScope.requestFocus();
  }

  KeyEventResult _tabKeys(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
      // Back to where focus was in the content; if it never had a control
      // focused, its first one (focusing the bare scope highlights nothing).
      if (_contentScope.focusedChild != null) {
        _contentScope.requestFocus();
      } else {
        (_firstIn(_contentScope) ?? _contentScope).requestFocus();
      }
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final content = FocusScope(
      node: _contentScope,
      child: Focus(
        skipTraversal: true,
        canRequestFocus: false,
        onKeyEvent: _contentKeys,
        child: widget.child,
      ),
    );

    return TvScaler(
      backdrop: widget.backdrop,
      child: ColoredBox(
        color: widget.background ?? AppColors.bg1,
        child: Stack(
          children: [
            Positioned.fill(child: content),
            if (widget.showChrome)
              Positioned(
                left: 0,
                right: 0,
                top: 0,
                child: FocusScope(
                  node: _tabsScope,
                  child: Focus(
                    skipTraversal: true,
                    canRequestFocus: false,
                    onKeyEvent: _tabKeys,
                    child: TopBar(
                      solid: widget.solidBar,
                      current: widget.current,
                      activeTabNode: _activeTab,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
