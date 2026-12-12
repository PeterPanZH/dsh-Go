// The horizontal safe area, mirrored.
//
// A phone on its side reports its camera cutout (or a three-button
// navigation bar) on one side only. Content keeps clear of it on both sides,
// the way iOS hands out landscape safe areas, so a centred layout stays
// centred on the glass and left / right keys stay mirror images.
//
// A bar along an edge is not a cutout: the iPhone Duo's open display puts
// the status and navigation bars in an 84pt column on one edge, and content
// stays clear of that edge only — mirroring it would cost the chat a quarter
// of a narrow window.

import 'dart:io' show Platform;
import 'dart:math' as math;
import 'dart:ui' show DisplayFeatureType;

import 'package:flutter/widgets.dart';

/// The larger of the left and right system insets: what content keeps clear
/// of on each side.
double sideInsetOf(BuildContext context) => sideInsetFor(MediaQuery.paddingOf(context));

/// [sideInsetOf] for a known [padding].
double sideInsetFor(EdgeInsets padding) => math.max(padding.left, padding.right);

/// [media] for content [inset] in from both sides: narrower by both insets,
/// with no horizontal system insets left (they are behind it now).
MediaQueryData sideTrimmed(MediaQueryData media, double inset) {
  EdgeInsets trim(EdgeInsets e) => EdgeInsets.fromLTRB(0, e.top, 0, e.bottom);
  return media.copyWith(
    size: Size(math.max(0, media.size.width - 2 * inset), media.size.height),
    padding: trim(media.padding),
    viewPadding: trim(media.viewPadding),
    viewInsets: trim(media.viewInsets),
    systemGestureInsets: trim(media.systemGestureInsets),
  );
}

/// Insets [child] by [sideInsetOf] on both sides and hands it a window
/// without horizontal insets, so it lays out as if there were no cutout.
///
/// Draws nothing itself: a page's backdrop stays edge to edge behind it.
/// The same widgets wrap [child] at every inset (zero when upright), so
/// turning the phone keeps its state.
class SideSafeArea extends StatelessWidget {
  const SideSafeArea({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final inset = sideInsetFor(media.padding);
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: inset),
      child: MediaQuery(data: sideTrimmed(media, inset), child: child),
    );
  }
}

/// Hands everything under it symmetric side insets: both the larger of the
/// two (padding and view padding alike). Sits at the app's root, so every
/// [SafeArea], sheet and dialog stays centred on a phone on its side, as on
/// iOS.
class MirroredSideInsets extends StatelessWidget {
  const MirroredSideInsets({super.key, required this.child});

  final Widget child;

  static EdgeInsets mirror(EdgeInsets e, [double cutout = 0]) {
    final side = math.max(sideInsetFor(e), cutout);
    return EdgeInsets.fromLTRB(side, e.top, side, e.bottom);
  }

  /// How far a cutout reaches in from the side of a phone held on its side.
  /// HarmonyOS reports it only as a display feature, never in the padding.
  static double cutoutInset(MediaQueryData media) {
    final width = media.size.width;
    final height = media.size.height;
    if (width <= height) return 0;
    var inset = 0.0;
    for (final feature in media.displayFeatures) {
      if (feature.type != DisplayFeatureType.cutout) continue;
      final bounds = feature.bounds;
      // A landscape tablet's camera may be on the top or bottom edge.
      final sideGap = math.min(bounds.left, width - bounds.right);
      if (sideGap > math.min(bounds.top, height - bounds.bottom)) continue;
      inset = math.max(inset, sideGap + bounds.width);
    }
    return inset;
  }

  /// Wider than a landscape phone's cutout (a Dynamic Island side runs to
  /// 62) and narrower than the Duo's edge rail (84): an inset this wide is a
  /// bar of keys, not a notch.
  static const cutoutInsetMax = 72.0;

  /// Whether a window's side inset is a cutout to mirror, rather than a bar
  /// along one edge that content only keeps clear of on that side.
  static bool mirrorSides(MediaQueryData media, [double cutout = 0]) =>
      media.size.width > media.size.height && math.max(sideInsetFor(media.padding), cutout) <= cutoutInsetMax;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final cutout = Platform.operatingSystem == 'ohos' ? cutoutInset(media) : 0.0;
    final mirrored = mirrorSides(media, cutout);
    return MediaQuery(
      data: media.copyWith(
        padding: mirrored ? mirror(media.padding, cutout) : media.padding,
        viewPadding: mirrored ? mirror(media.viewPadding, cutout) : media.viewPadding,
      ),
      child: child,
    );
  }
}

/// The air a floating bar keeps above the window's top edge. The Duo's
/// displays put the status bar in a right-edge rail, so they report no top
/// inset at all; a row of 44pt keys still reads as cramped and clips its
/// corner radius when it touches the glass.
const minTopInset = 10.0;

/// [MediaQuery.paddingOf] with that floor under the top edge.
double topInsetOf(BuildContext context) =>
    math.max(MediaQuery.paddingOf(context).top, minTopInset);

/// [topInsetOf] for a known [padding].
double topInsetFor(EdgeInsets padding) => math.max(padding.top, minTopInset);

/// The width of a bar along the right edge — the Duo's status and
/// navigation rail — or 0 where the right inset is a cutout to mirror.
///
/// Content keeps clear of it on that side alone, and on a phone it is where
/// the Duo puts an app's menu bar: keys go to the bottom-right corner there.
double rightBarInsetFor(MediaQueryData media) {
  if (MirroredSideInsets.mirrorSides(media)) return 0;
  return media.padding.right > MirroredSideInsets.cutoutInsetMax ? media.padding.right : 0;
}

/// [rightBarInsetFor] for the window around [context].
double rightBarInsetOf(BuildContext context) => rightBarInsetFor(MediaQuery.of(context));

/// Horizontal edges a page keeps clear of, mirrored only for a cutout: a bar
/// along one edge (the Duo's 84pt rail) is cleared on that side alone.
EdgeInsets pageInsetsFor(MediaQueryData media) {
  final side = sideInsetFor(media.padding);
  if (MirroredSideInsets.mirrorSides(media)) {
    return EdgeInsets.symmetric(horizontal: side);
  }
  return EdgeInsets.fromLTRB(media.padding.left, media.padding.top, media.padding.right, media.padding.bottom);
}
