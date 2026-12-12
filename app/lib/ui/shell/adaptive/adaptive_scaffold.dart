// The home screen's frame on tablets and foldables:
// the conversation list as a rail or a sidebar on the left, the chat in the
// middle, 对话详情 as a column on the right (DSH Web's AppFrame, `push`
// presentation: the chat gives way, the panel's left edge moves with it).

import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';

import '../../../l10n/l10n.dart';
import '../../common/side_insets.dart';
import '../../theme/backdrop_frame.dart';
import '../../theme/theme.dart';
import 'adaptive_layout.dart';

/// The resolved [AdaptiveLayout] for everything under the home frame.
///
/// The chat header reads it to drop its ≡ key next to the rail, to name what
/// ≡ does, and to show the corner key that brings a folded panel back; 对话详情
/// reads it to choose page, sheet or panel.
class AdaptiveChrome extends InheritedWidget {
  const AdaptiveChrome({
    super.key,
    required this.layout,
    this.cornerKeys = false,
    this.railInset = 0,
    required super.child,
  });

  final AdaptiveLayout layout;

  /// The window puts its system bars in a rail along the right edge (the
  /// Duo), and this column is the phone-sized one: an app's keys belong in
  /// that rail's bottom corner, so the chat header stows its own.
  final bool cornerKeys;

  /// The width of that rail, which a corner-key column keeps its keys inside
  /// and the chat keeps clear of itself (the column is window-wide then).
  final double railInset;

  static AdaptiveChrome? maybeOf(BuildContext context) => context.dependOnInheritedWidgetOfExactType<AdaptiveChrome>();

  /// The layout without listening (for a tap handler).
  static AdaptiveLayout? layoutOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<AdaptiveChrome>()?.layout;

  /// The chat header draws its ≡ key (the rail carries its own).
  bool get showsMenuKey => layout.left != LeftPane.rail && !cornerKeys;

  /// What the ≡ key says it does.
  String get menuTooltip => menuTooltipFor(layout);

  static String menuTooltipFor(AdaptiveLayout layout) => switch (layout.menuAction) {
    MenuAction.collapse => appL10n.shellCollapseChatList,
    MenuAction.expand => appL10n.shellExpandChatList,
    MenuAction.overlay => appL10n.shellChatList,
  };

  /// The chat header shows the key that unfolds 对话详情 again.
  bool get showsPanelKey => layout.panelAvailable && !layout.panelShown;

  @override
  bool updateShouldNotify(AdaptiveChrome oldWidget) =>
      oldWidget.layout != layout || oldWidget.cornerKeys != cornerKeys || oldWidget.railInset != railInset;
}

/// Lays out the home screen by [layout]:
///
/// ```
/// compact            ┌──────────── body ────────────┐
///
/// medium             ┌ rail ┬──────── body ─────────┐
///
/// expanded           ┌ rail ┬──── body ────┬ panel ┐   (panel shown)
///                    ┌── sidebar ──┬──── body ────┐    (room for the list)
/// ```
///
/// - Columns move on one curve when the person folds or unfolds one (the
///   chat's edges travel with the sidebar's and the panel's); a new window
///   size or class snaps instead.
/// - Each column sees itself as the window ([MediaQuery] size and insets):
///   the system insets belong to the rail, the sidebar and the panel at
///   their edge; the chat is set in from them instead (each side on its own,
///   mirrored for a phone on its side, see [MirroredSideInsets]) and sees
///   none, and [BackdropFrame] tells its veils where the column sits in the
///   one page backdrop painted behind all of them.
/// - The body keeps its element across every change (rotation, unfolding),
///   so the chat keeps its scroll position and draft.
/// - The panel is a flat column on the page (not a card), set off from the
///   chat by a hairline. The sidebar keeps the drawer's own glass.
class AdaptiveScaffold extends StatefulWidget {
  const AdaptiveScaffold({
    super.key,
    required this.layout,
    required this.body,
    this.sidebar,
    this.rail,
    this.panel,
    this.animate = true,
  });

  final AdaptiveLayout layout;

  /// The chat.
  final Widget body;

  /// The persistent conversation list ([LeftPane.sidebar]).
  final Widget? sidebar;

  /// The folded list ([LeftPane.rail]).
  final Widget? rail;

  /// 对话详情 in panel form, for the open conversation (null without one).
  /// The last one is kept while it slides away.
  final Widget? panel;

  /// False snaps every change (stored choices arriving at launch).
  final bool animate;

  @override
  State<AdaptiveScaffold> createState() => _AdaptiveScaffoldState();
}

class _AdaptiveScaffoldState extends State<AdaptiveScaffold> with TickerProviderStateMixin {
  /// 0 = rail, 1 = sidebar.
  late final AnimationController _side = AnimationController(vsync: this);

  /// 0 = panel away, 1 = panel shown.
  late final AnimationController _panel = AnimationController(vsync: this);

  AdaptiveLayout? _last;

  /// While the panel slides away it keeps its width and content.
  double _panelWidth = 0;
  Widget? _panelChild;

  @override
  void initState() {
    super.initState();
    _panel.addStatusListener((status) {
      // Gone for good: let the content go (its tab is in the shared state).
      if (status == AnimationStatus.dismissed && !widget.layout.panelShown) {
        setState(() => _panelChild = widget.panel);
      }
    });
  }

  @override
  void dispose() {
    _side.dispose();
    _panel.dispose();
    super.dispose();
  }

  void _sync(AdaptiveLayout layout) {
    final last = _last;
    _last = layout;
    if (layout.panelWidth > 0) _panelWidth = layout.panelWidth;
    if (widget.panel != null) _panelChild = widget.panel;
    final side = layout.left == LeftPane.sidebar ? 1.0 : 0.0;
    final panel = layout.panelShown ? 1.0 : 0.0;
    final snap =
        last == null ||
        !widget.animate ||
        last.window != layout.window ||
        last.windowClass != layout.windowClass ||
        !layout.isExpanded;
    if (snap) {
      // Children are built after this, in the same frame: they see the new
      // values directly.
      _side.value = side;
      _panel.value = panel;
      if (!layout.panelShown) _panelChild = widget.panel;
      return;
    }
    final duration = AppMotion.of(context, AppMotion.emphasized);
    if (_side.value != side && (_side.isAnimating ? _sideTarget != side : true)) {
      _sideTarget = side;
      _side.animateTo(side, duration: duration, curve: AppMotion.glide);
    }
    if (_panel.value != panel && (_panel.isAnimating ? _panelTarget != panel : true)) {
      _panelTarget = panel;
      _panel.animateTo(panel, duration: duration, curve: AppMotion.glide);
    }
  }

  double? _sideTarget;
  double? _panelTarget;

  @override
  Widget build(BuildContext context) {
    final layout = widget.layout;
    _sync(layout);
    // A phone-shaped column beside a system rail: the Duo's own menu corner.
    final railInset = MediaQuery.paddingOf(context).right;
    final cornerKeys = layout.left == LeftPane.none && railInset > MirroredSideInsets.cutoutInsetMax;
    return AdaptiveChrome(
      cornerKeys: cornerKeys,
      railInset: cornerKeys ? railInset : 0,
      layout: layout,
      child: LayoutBuilder(
        builder: (context, constraints) => AnimatedBuilder(
          animation: Listenable.merge([_side, _panel]),
          builder: (context, _) => _frame(context, layout, constraints.biggest),
        ),
      ),
    );
  }

  Widget _frame(BuildContext context, AdaptiveLayout layout, Size window) {
    final media = MediaQuery.of(context);
    final inset = media.padding;
    final expanded = layout.isExpanded;
    final side = _side.value;
    final shown = _panel.value;

    final railExtent = AdaptiveMetrics.railWidth + inset.left;
    final sidebarExtent = AdaptiveMetrics.sidebarWidth + inset.left;
    // Any window wider than a phone keeps the list on screen: a rail at
    // 600–840 (an open foldable), a rail or the sidebar above.
    final persistent = layout.left != LeftPane.none;
    final leftExtent = persistent ? lerpDouble(railExtent, sidebarExtent, side)! : 0.0;
    // 对话详情 stands clear of the right inset itself (the Duo's status rail,
    // a tablet's navigation bar) instead of drawing under it.
    final panelFull = _panelWidth;
    final panelExtent = expanded && _panelChild != null ? panelFull * shown : 0.0;
    // The chat keeps clear of the system insets at its edges: the rail or
    // sidebar covers the left one, 对话详情 or the chat itself the right one
    // (a phone on its side has one cutout-side inset, mirrored there).
    final chatLeft = leftExtent > 0 ? leftExtent : inset.left;
    // Corner keys: the chat keeps its own clear of the rail, so its column
    // reaches the window edge and the keys can sit inside the rail's bottom.
    final cornerKeys = layout.left == LeftPane.none && inset.right > MirroredSideInsets.cutoutInsetMax;
    final chatRight = cornerKeys ? panelExtent : math.max(panelExtent + inset.right, inset.right);
    final chatWidth = (window.width - chatLeft - chatRight).clamp(0.0, window.width);

    return Stack(
      fit: StackFit.expand,
      children: [
        // The chat. Always the first child, always the same subtree.
        Positioned(
          left: chatLeft,
          top: 0,
          bottom: 0,
          width: chatWidth,
          child: _Column(
            media: media,
            origin: Offset(chatLeft, 0),
            area: window,
            width: chatWidth,
            leftEdge: false,
            rightEdge: false,
            child: widget.body,
          ),
        ),
        // 对话详情: full width while it slides, its left edge with the chat's.
        Positioned(
          left: window.width - panelExtent - inset.right,
          top: 0,
          bottom: 0,
          width: panelFull,
          child: panelExtent == 0
              ? const SizedBox.shrink()
              : _PanelColumn(
                  media: media,
                  origin: Offset(window.width - panelExtent - inset.right, 0),
                  area: window,
                  width: _panelWidth,
                  child: _panelChild!,
                ),
        ),
        // The rail fades as the sidebar slides over it.
        Positioned(
          left: 0,
          top: 0,
          bottom: 0,
          width: railExtent,
          child: !persistent || widget.rail == null || side == 1
              ? const SizedBox.shrink()
              : IgnorePointer(
                  ignoring: side > 0.5,
                  child: Opacity(
                    opacity: (1 - side * 2).clamp(0.0, 1.0),
                    child: _Column(
                      media: media,
                      origin: Offset.zero,
                      area: window,
                      width: railExtent,
                      leftEdge: true,
                      rightEdge: false,
                      child: widget.rail!,
                    ),
                  ),
                ),
        ),
        Positioned(
          left: (side - 1) * sidebarExtent,
          top: 0,
          bottom: 0,
          width: sidebarExtent,
          child: layout.left != LeftPane.sidebar || widget.sidebar == null || side == 0
              ? const SizedBox.shrink()
              : _Column(
                  media: media,
                  origin: Offset((side - 1) * sidebarExtent, 0),
                  area: window,
                  width: sidebarExtent,
                  leftEdge: true,
                  rightEdge: false,
                  child: RepaintBoundary(child: widget.sidebar),
                ),
        ),
      ],
    );
  }
}

/// One column: its own [MediaQuery] (size, and the system insets only on the
/// window edges it touches) and its place in the backdrop.
class _Column extends StatelessWidget {
  const _Column({
    required this.media,
    required this.origin,
    required this.area,
    required this.width,
    required this.leftEdge,
    required this.rightEdge,
    required this.child,
  });

  final MediaQueryData media;
  final Offset origin;
  final Size area;
  final double width;
  final bool leftEdge;
  final bool rightEdge;
  final Widget child;

  @override
  Widget build(BuildContext context) => MediaQuery(
    data: columnMedia(media, width: width, leftEdge: leftEdge, rightEdge: rightEdge),
    child: BackdropFrame(origin: origin, area: area, child: child),
  );
}

/// The panel: a hairline on its left edge, its content clear of the right
/// inset (the navigation bar of a landscape tablet), which shows the page.
class _PanelColumn extends StatelessWidget {
  const _PanelColumn({
    required this.media,
    required this.origin,
    required this.area,
    required this.width,
    required this.child,
  });

  final MediaQueryData media;
  final Offset origin;
  final Size area;
  final double width;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final hairline = DshSurfaces.of(context).chrome.hairline;
    final line = 1 / media.devicePixelRatio;
    return Stack(
      fit: StackFit.expand,
      children: [
        Positioned(
          left: 0,
          top: 0,
          bottom: 0,
          width: width,
          child: MediaQuery(
            data: columnMedia(media, width: width, leftEdge: false, rightEdge: false),
            child: BackdropFrame(
              origin: origin,
              area: area,
              child: RepaintBoundary(
                child: Material(type: MaterialType.transparency, child: child),
              ),
            ),
          ),
        ),
        Positioned(
          key: const ValueKey('adaptive-panel-hairline'),
          left: 0,
          top: 0,
          bottom: 0,
          width: line,
          child: IgnorePointer(child: ColoredBox(color: hairline)),
        ),
      ],
    );
  }
}

/// [media] for a column [width] wide that touches the window's left / right
/// edge or not: insets on a side it doesn't touch belong to its neighbour.
MediaQueryData columnMedia(
  MediaQueryData media, {
  required double width,
  required bool leftEdge,
  required bool rightEdge,
}) {
  EdgeInsets trim(EdgeInsets e) => EdgeInsets.fromLTRB(leftEdge ? e.left : 0, e.top, rightEdge ? e.right : 0, e.bottom);
  return media.copyWith(
    size: Size(width, media.size.height),
    padding: trim(media.padding),
    viewPadding: trim(media.viewPadding),
    viewInsets: trim(media.viewInsets),
    systemGestureInsets: trim(media.systemGestureInsets),
  );
}
