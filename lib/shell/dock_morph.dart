import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:auto_route/auto_route.dart';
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

  /// Whether a downward swipe is driving the route's clock directly.
  static bool _scrubbing = false;

  /// Whether the player's route animation is being scrubbed by a gesture.
  ///
  /// The transition's curves are timed for a 420ms push, not for a finger.
  /// While the finger owns the clock the clip has to interpolate linearly, or
  /// the page lags behind the finger and then jumps to the curve's position
  /// when the clock takes over again on release.
  static bool get scrubbing => _scrubbing;

  /// Hands the route's clock to a swipe.
  static void beginScrub() => _scrubbing = true;

  /// Gives the route's clock back to the transition's own curves.
  static void endScrub() => _scrubbing = false;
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
    final double t;
    if (DockMorphOrigin.scrubbing) {
      // Neither direction gets an ease while a finger owns the clock: the
      // page has to stay under the finger for the whole pull, including the
      // moment the release hands the clock back to the route.
      t = v.clamp(0.0, 1.0);
    } else {
      final curve = animation.status == AnimationStatus.reverse
          ? Curves.easeInCubic
          : Curves.easeOutCubic;
      t = curve.transform(v.clamp(0.0, 1.0));
    }
    final rect = Rect.lerp(from, screen, t)!;
    // Clamp the starting radius to the capsule's actual rendered corner radius
    // (half its height, ~28px) rather than lerping from the logical pill token
    // (999px), which otherwise blows up into giant oval corners mid-transition.
    final startRadius = math.min(
      DockMorphOrigin.radius,
      from.shortestSide / 2,
    );
    final radius = lerpDouble(
      startRadius,
      0,
      DockMorphOrigin.scrubbing ? t : Curves.easeOutQuart.transform(t),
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
/// with the corner radius easing cleanly from the capsule's visual pill radius
/// (~28px) to square.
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
  final contentOpacity = CurvedAnimation(
    parent: animation,
    curve: const Interval(0.0, 0.25, curve: Curves.easeOut),
  );
  return ClipRRect(
    clipper: _DockMorphClipper(animation: animation),
    child: ColoredBox(
      color: Theme.of(context).colorScheme.surface,
      child: FadeTransition(opacity: contentOpacity, child: child),
    ),
  );
}

/// The player's route, with its transition clock exposed to the page.
///
/// The clock is protected on [TransitionRoute] because a page is not normally
/// supposed to scrub it. The player is the exception: the page *is* the dock
/// capsule expanded, so a downward swipe has to drive the same morph the push
/// and pop use. Exposing it on this one route keeps every other route on the
/// framework's terms.
class PlayerPageRoute<T> extends PageRouteBuilder<T> {
  PlayerPageRoute({required Widget child, super.settings})
    : super(
        pageBuilder: (context, animation, secondaryAnimation) => Semantics(
          scopesRoute: true,
          explicitChildNodes: true,
          child: child,
        ),
        transitionsBuilder: dockMorphTransition,
        transitionDuration: const Duration(milliseconds: 420),
        reverseTransitionDuration: const Duration(milliseconds: 320),
      );

  /// The route's transition clock: 0 is the dock capsule, 1 is the page.
  ///
  /// The page drives it while a finger owns the swipe, then hands it back to
  /// the route — [forward] to spring home, or a router pop to finish leaving.
  AnimationController get progress => controller!;

  @override
  void install() {
    super.install();
    // AutoRoute hands every route its page and expects the page to know the
    // clock its transition runs on: navigation waits for a route that is still
    // animating before it moves on. The page is the same [AutoRoutePage] the
    // stock route receives; only the route subclass differs.
    final page = settings;
    if (page is AutoRoutePage) page.routeData.setAnimation(animation);
  }
}
