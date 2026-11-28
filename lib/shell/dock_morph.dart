import 'dart:ui' show lerpDouble;

import 'package:material_ui/material_ui.dart';

import '../core/theme.dart';

/// Shared state for the dock's container transform.
///
/// The now-playing capsule *is* the collapsed player, so opening the player is
/// a morph: the capsule grows into the page instead of a new page sliding over
/// it. The mounted [NowPlayingDock] registers its capsule's [GlobalKey] so a
/// window resize that swaps wide and compact docks while the player is open
/// still resolves the live capsule on pop.
class DockMorphOrigin {
  /// The currently mounted capsule's key.
  static GlobalKey? _liveKey;

  /// Whether the current player route was opened from the dock capsule.
  static bool _armed = false;

  /// Radius the capsule had when it was tapped.
  static double radius = SolRadius.pill;

  /// Registers the currently mounted dock capsule's key.
  static void register(GlobalKey key) => _liveKey = key;

  /// Unregisters [key] when its dock disposes, without disturbing a
  /// replacement dock that has already registered.
  static void unregister(GlobalKey key) {
    if (identical(_liveKey, key)) _liveKey = null;
  }

  /// Marks the dock as the origin of the upcoming player push.
  static void arm(GlobalKey key) {
    _liveKey = key;
    _armed = true;
  }

  /// The capsule's current rect in global coordinates, resolved from the live
  /// mounted dock when armed.
  static Rect? get rect {
    if (!_armed) return null;
    final box = _liveKey?.currentContext?.findRenderObject();
    if (box is RenderBox && box.attached && box.hasSize) {
      return box.localToGlobal(Offset.zero) & box.size;
    }
    return null;
  }

  /// Disarms the dock origin so a subsequent push without a dock tap falls
  /// back to the full window.
  static void clear() => _armed = false;
}

/// Clips the player route to the expanding/collapsing dock capsule without
/// relayouting the page on every frame.
///
/// Listening directly to [animation] via [CustomClipper.reclip] avoids per-frame
/// widget rebuilds, and resolving [DockMorphOrigin.rect] inside [getClip] runs
/// after layout has completed for the current frame — so a pop immediately
/// after a window resize reads the dock's new post-layout box.
class _DockMorphClipper extends CustomClipper<RRect> {
  final Animation<double> animation;

  _DockMorphClipper({required this.animation}) : super(reclip: animation);

  @override
  RRect getClip(Size size) {
    final screen = Offset.zero & size;
    final v = animation.value;
    if (v >= 1.0) {
      return RRect.fromRectAndRadius(screen, Radius.zero);
    }
    final from = DockMorphOrigin.rect ?? screen;
    final curve = animation.status == AnimationStatus.reverse
        ? Curves.easeInCubic
        : Curves.easeOutCubic;
    final t = curve.transform(v.clamp(0.0, 1.0));
    final rect = Rect.lerp(from, screen, t)!;
    final radius = lerpDouble(
      DockMorphOrigin.radius,
      0,
      Curves.easeOutCubic.transform(t),
    )!;
    return RRect.fromRectAndRadius(rect, Radius.circular(radius));
  }

  @override
  bool shouldReclip(_DockMorphClipper oldClipper) =>
      oldClipper.animation != animation;
}

/// The container transform used by the player route.
///
/// [animation] runs 0 → 1 on push and 1 → 0 on pop. The page is clipped to a
/// rect that interpolates between the live dock capsule and the full window,
/// with the corner radius easing from the capsule's pill to square.
///
/// The clipped box paints the theme surface behind the page. Without it the
/// page's own translucent layers let the *previous* page through, which reads
/// as a ghost of Browse inside the expanding capsule rather than as one object
/// changing shape.
Widget dockMorphTransition(
  BuildContext context,
  Animation<double> animation,
  Animation<double> secondaryAnimation,
  Widget child,
) {
  return ClipRRect(
    clipper: _DockMorphClipper(animation: animation),
    child: ColoredBox(
      color: Theme.of(context).colorScheme.surface,
      child: child,
    ),
  );
}
