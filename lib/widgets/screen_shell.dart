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

  /// The content's first data is still loading. The focus safety net waits
  /// (it would otherwise grab whatever control is already built, e.g. a
  /// filter chip, and the card that autofocuses when the data arrives would
  /// lose its turn).
  final bool contentLoading;

  const ScreenShell({
    super.key,
    required this.current,
    required this.child,
    this.showChrome = true,
    this.background,
    this.backdrop,
    this.solidBar = false,
    this.contentLoading = false,
  });

  @override
  State<ScreenShell> createState() => _ScreenShellState();
}

class _ScreenShellState extends State<ScreenShell> {
  final FocusScopeNode _tabsScope = FocusScopeNode(debugLabel: 'tabs');
  final FocusScopeNode _contentScope = FocusScopeNode(debugLabel: 'content');
  final FocusNode _activeTab = FocusNode(debugLabel: 'activeTab');

  /// An invisible node in the content, focused for an instant when the user
  /// starts moving along the tabs before the content ever had focus. It
  /// gives the content scope a focus history, which cancels the first
  /// card's pending autofocus: otherwise that card would pull focus off the
  /// tabs when its data arrives, mid-navigation.
  final FocusNode _hold = FocusNode(
    debugLabel: 'contentHold',
    skipTraversal: true,
  );

  /// The content's last focused control, if it had a real one.
  bool get _contentHadFocus {
    final c = _contentScope.focusedChild;
    return c != null && c != _hold;
  }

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
      const Duration(milliseconds: 150),
      (_) => _ensureVisibleFocus(),
    );
  }

  /// The first focusable control in [scope] in SCREEN order: top row first,
  /// then from the reading start (left, or right in RTL). Focus-tree order
  /// differs once lazily built items are rebuilt.
  FocusNode? _firstIn(FocusScopeNode scope) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    FocusNode? best;
    Rect? bestRect;
    for (final n in scope.traversalDescendants) {
      if (!n.canRequestFocus || n.skipTraversal || n.context == null) continue;
      final r = n.rect;
      if (best == null) {
        best = n;
        bestRect = r;
        continue;
      }
      final b = bestRect!;
      // Same visual row when their tops are within half a control's height.
      final sameRow = (r.top - b.top).abs() < r.height / 2;
      final better = sameRow
          ? (rtl ? r.right > b.right : r.left < b.left)
          : r.top < b.top;
      if (better) {
        best = n;
        bestRect = r;
      }
    }
    return best;
  }

  void _ensureVisibleFocus() {
    if (!mounted) return;
    final route = ModalRoute.of(context);
    // Leave focus alone while another route (a dialog, the next screen) is
    // on top.
    if (route != null && !route.isCurrent) return;
    final f = FocusManager.instance.primaryFocus;
    // Focus on a real control of THIS screen: all good. (A control of a
    // screen underneath, e.g. a Home card that autofocused while Settings
    // was open, is invisible: take focus back.)
    // The route's own scope encloses this shell (and both of its scopes).
    final routeScope = FocusScope.of(context);
    final mine =
        f != null && (f == routeScope || f.ancestors.contains(routeScope));
    if (mine && f is! FocusScopeNode && f != _hold) {
      _emptyChecks = 0;
      return;
    }
    if (widget.contentLoading) {
      // Don't grab a control that's already built (the content's own
      // autofocus card takes focus when the data arrives); meanwhile show
      // a highlight on the screen's tab.
      if (++_emptyChecks >= 3 && widget.showChrome) _focusTabs();
      return;
    }
    // Where this screen last had focus, if that control still exists.
    if (_contentHadFocus) {
      _contentScope.requestFocus();
      return;
    }
    if (_tabsScope.focusedChild != null) {
      _tabsScope.requestFocus();
      return;
    }
    final first = _firstIn(_contentScope);
    if (first != null) {
      _emptyChecks = 0;
      first.requestFocus();
    } else if (++_emptyChecks >= 3 && widget.showChrome) {
      // Content has nothing to focus: the tabs.
      _focusTabs();
    }
  }

  @override
  void dispose() {
    _focusCheck?.cancel();
    _tabsScope.dispose();
    _contentScope.dispose();
    _activeTab.dispose();
    _hold.dispose();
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
    final k = event.logicalKey;
    if (k == LogicalKeyboardKey.arrowDown) {
      // Back to where focus was in the content; if it never had a control
      // focused, its first one (e.g. a filter chip above a loading grid).
      // Nothing to go to yet: stay on the tab — focusing the bare content
      // highlights nothing.
      if (_contentHadFocus) {
        _contentScope.requestFocus();
      } else {
        _firstIn(_contentScope)?.requestFocus();
      }
      return KeyEventResult.handled;
    }
    if ((k == LogicalKeyboardKey.arrowLeft ||
            k == LogicalKeyboardKey.arrowRight) &&
        _contentScope.focusedChild == null) {
      // The user is choosing a tab: the content's autofocus must not pull
      // focus away when it loads (see [_hold]). Focus returns to this tab at
      // once, and the arrow then moves along the tabs as usual.
      final here = FocusManager.instance.primaryFocus;
      _hold.requestFocus();
      here?.requestFocus();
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
        child: Stack(
          fit: StackFit.expand,
          children: [
            widget.child,
            Focus(focusNode: _hold, child: const SizedBox.shrink()),
          ],
        ),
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
