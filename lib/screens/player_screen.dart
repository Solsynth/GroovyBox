import 'dart:async';
import 'dart:math' as math;
import 'dart:ui';

import 'package:auto_route/auto_route.dart';
import 'package:easy_localization/easy_localization.dart' hide TextDirection;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:groovy_box/core/app.dart';
import 'package:groovy_box/core/pill_surface.dart';
import 'package:groovy_box/core/responsive.dart';
import 'package:groovy_box/core/theme.dart';
import 'package:groovy_box/core/router.gr.dart';
import 'package:groovy_box/desktop/lyrics/settings.dart';
import 'package:groovy_box/desktop/lyrics/window.dart';
import 'package:groovy_box/desktop/mini_player/window.dart';
import 'package:groovy_box/library/models.dart';
import 'package:groovy_box/shell/dock_morph.dart';
import 'package:groovy_box/shell/window_frame.dart';
import 'package:groovy_box/library/source.dart';
import 'package:groovy_box/library/providers.dart';
import 'package:groovy_box/pulsar/providers.dart';
import 'package:groovy_box/player/player.dart';
import 'package:groovy_box/player/sleep_timer.dart';
import 'package:groovy_box/screens/video_mode.dart';
import 'package:video_player/video_player.dart';
import 'package:groovy_box/widgets/artist_navigation.dart';
import 'package:groovy_box/widgets/artwork.dart';
import 'package:groovy_box/widgets/common.dart';
import 'package:groovy_box/widgets/download_actions.dart';
import 'package:groovy_box/widgets/lyrics_view.dart';
import 'package:groovy_box/widgets/queue_panel.dart';
import 'package:groovy_box/widgets/song_actions.dart';
import 'package:groovy_box/widgets/track_versions.dart';
import 'package:groovy_box/widgets/transport.dart';
import 'package:groovy_box/widgets/volume_button.dart';
import 'package:groovy_box/widgets/volume_hud.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:marqueer/marqueer.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

/// Room the page keeps at the top and bottom of the window.
///
/// Both arrangements are one full-bleed surface, so without it the cover sits
/// on the window edge and the transport on the pill edge; the corner
/// controls also need somewhere to sit that is not on top of the artwork.
/// Wider than the [SolSpace.xl] side gutters on purpose: the page is read
/// top-to-bottom, so the breathing room belongs above and below.
const double _kPageMargin = SolSpace.xxxl;

/// Clearance between the floating corner controls and the window edges.
///
/// They are not in a bar: they sit on the page's field above the artwork. On
/// the pill edge they read as cropped, so they keep their own inset — smaller
/// than [_kPageMargin] because a button already carries its own tap padding.
const double _kCornerInset = SolSpace.lg;

/// Room the page keeps above its body for the floating corner controls.
///
/// They float over the body rather than taking a row of their own, so each
/// page has to leave the row's height free itself: the slot started at the
/// page's own margin and the artwork ran under the close and view buttons,
/// which reads as a cropped cover rather than as controls over it. A button's
/// own box, not its icon, because the tap target is what must clear the art.
const double _kTopInset = _kCornerInset + 48;

/// Height the column under the cover takes on a wide window at the default
/// type size: the copy, the scrubber and the transport, plus the gaps
/// between them.
///
/// The wide layout sizes the cover and the words against it, and its controls
/// sit in that column. The compact page measures its own tail instead; this
/// is the wide column's number.
const double _kBodyTail = 240;

/// Narrowest the copy, scrubber and transport column gets before it spills.
///
/// The transport is five icon buttons plus their gaps and does not shrink
/// with the window; a column narrower than this clips the first and last one,
/// so the square above it is what gives way instead.
const double _kControlsMinWidth = 288;

/// Share of the window's height a downward swipe must cover before letting go
/// leaves the player.
///
/// A quarter of the page is far enough that the pull reads as a decision, and
/// short enough that the gesture does not have to travel the whole screen.
const double _kSwipeLeaveFraction = 0.25;

/// Downward speed, in logical pixels per second, that leaves the player even
/// when the finger stopped short of [_kSwipeLeaveFraction].
///
/// A flick is a decision the distance alone cannot see; below this the page
/// springs back rather than closing under an accidental brush.
const double _kSwipeLeaveVelocity = 700;

/// Whether the page is on a phone, where a downward swipe is the way back.
///
/// The gesture is for touch, not for a narrow desktop window: on a trackpad a
/// two-finger scroll would otherwise close the player. Web is excluded rather
/// than guessed at — a phone browser and a desktop browser share this build
/// and cannot be told apart by the framework alone.
bool get _isPhone =>
    !kIsWeb &&
    (defaultTargetPlatform == TargetPlatform.iOS ||
        defaultTargetPlatform == TargetPlatform.android);

/// Side of the sleeve in the compact page's docked bar.
///
/// Also the cover's landing size: the artwork flies out of the slot and into
/// this box when the words or the queue take the slot, so it is a measurement
/// rather than a preference.
const double _kDockSleeve = 44;

/// Inset of the docked bar's contents inside its capsule.
///
/// The leading edge matches the sleeve's own corner, so the artwork sits
/// square in the capsule's start the way the dock's thumbnail does. Fixed
/// because the cover's flight ends at that sleeve, and its position is
/// arithmetic taken before the bar has been laid out.
const double _kDockPad = SolSpace.md;

/// Gap the docked bar keeps under itself, on top of the page's own margin: a
/// capsule on the page's last pixel reads as the floor rather than as a bar
/// floating above it.
const double _kDockMargin = SolSpace.xl;

/// Height the bar's track row takes at the default type size: the sleeve is
/// the tallest thing in it.
const double _kDockRowHeight = 48;

/// Height a slider block takes at the default type size: the slider's tap box
/// and the two clocks under it, plus the type size's own share.
const double _kSeekHeight = 40;

/// Height a transport row takes: the play button's own box, asked of the
/// widget rather than repeated here — a row shorter than the tallest button
/// overflows rather than clipping.
double _transportHeight({bool compact = false}) =>
    Transport.height(compact: compact);

/// Height the compact copy block takes at the default type size: one line of
/// headline and the credit line under it.
///
/// Measured rather than assumed — a headline line, a body line and the gap
/// between them — because the block is what the copy is allowed to take
/// before the artwork above it gives way.
const double _kCopyHeight = 72;

/// The tail under the compact slot, in either arrangement.
///
/// Two tails share the page's floor and swap on the morph: the cover's, which
/// is the copy and the controls laid on the page, and the alternate's, which
/// is one docked capsule. [total] is what each takes, so the slot above them
/// is arithmetic rather than a leftover.
typedef _TailMetrics = ({double seek, double total});

_TailMetrics _coverTail(double textScale) {
  final seek = _kSeekHeight + textScale * 16;
  return (
    seek: seek,
    total:
        SolSpace.lg +
        textScale * _kCopyHeight +
        SolSpace.sm +
        seek +
        SolSpace.sm +
        _transportHeight(),
  );
}

/// The docked bar's geometry at a given text size, with the cover's landing
/// box inside it.
///
/// Shared by the bar and by the cover's flight, which has to know where the
/// sleeve sits before the bar itself has been laid out: both read the same
/// numbers rather than measuring each other. [total] is the bar's own height
/// — the slot above it is what is left of the page.
typedef _DockMetrics = ({
  double row,
  double seek,
  double total,
  double sleeveTop,
});

_DockMetrics _dockMetrics(double textScale) {
  final row = math.max(_kDockRowHeight, textScale * _kDockRowHeight);
  final seek = _kSeekHeight + textScale * 16;
  return (
    row: row,
    seek: seek,
    // Three rows: the track, the seek bar on its own, then the transport.
    total:
        _kDockPad * 2 +
        row +
        SolSpace.xs +
        seek +
        SolSpace.xs +
        _transportHeight(compact: true) +
        _kDockMargin,
    sleeveTop: _kDockPad + (row - _kDockSleeve) / 2,
  );
}

/// [Curve.transform] solves its cubic numerically and stops at a tolerance, so
/// `Curves.easeOutCubic.transform(1)` is 0.9999997 rather than 1. Any code
/// that compares progress against 1 to decide whether a subtree is
/// interactive (`IgnorePointer(ignoring: value < 1)`) would then leave the
/// pane permanently untappable once the animation settled. Answering the ends
/// directly is the only place this can be fixed once: every ramp downstream
/// divides or offsets the value, and each of those would have to repeat it.
class _EndExact extends Curve {
  final Curve curve;

  const _EndExact(this.curve);

  @override
  double transformInternal(double t) =>
      t <= 0 ? 0 : (t >= 1 ? 1 : curve.transform(t));
}

/// Eases [t], landing on exactly 0 and exactly 1 at the ends.
///
/// For the ramps that carve a sub-range out of an already-curved value.
///
/// Tolerant at the ends because the ramp arithmetic is not exact: at `v = 1`,
/// `((1 - 0.34) / 0.66)` is 0.9999999999999999, not 1. A strict comparison
/// there is the same bug as the curve's own, one multiplication further on.
double _eased(Curve curve, double t) {
  if (t >= 1 - 1e-9) return 1;
  if (t <= 1e-9) return 0;
  return curve.transform(t);
}

/// Room the lyrics and queue keep inside the slot.
///
/// The slot is the cover's footprint, and the cover is an object sitting in
/// space; a pane that filled it edge to edge would put its first line on the
/// track title. Horizontal is wider than vertical because lines of text need
/// the break at the ends.
const EdgeInsets _kPanePadding = EdgeInsets.fromLTRB(
  SolSpace.sm,
  SolSpace.sm,
  SolSpace.sm,
  SolSpace.sm,
);

/// Full-window player: large cover, scrubber and transport.
///
/// The volume is a control of this page, not a Settings row: it sits beside
/// the transport, opens a slider on hover or tap, and the arrow keys move it
/// with a pill saying what the level became.
///
/// This is the only place seeking happens from the page stack; the dock shows
/// position but leaves dragging to a control with room for it.
///
/// The page is built around a color field taken from the cover, and nothing is
/// laid over that field: the cover, the copy and the controls sit directly on
/// it, so the artwork stays the page rather than the wallpaper behind a panel.
/// On a wide window the cover and the controls sit side by side instead of
/// stacking in a narrow column.
///
/// Lyrics and the queue are not second pages: they are the same page in
/// another shape. One controller drives the change, and every box that differs
/// between the arrangements — the slot's height, the frame's width, the cover's
/// size, the side the controls hang from — is interpolated from it, so there is
/// no frame where the player is neither one layout nor the other.
///
/// The cover, the words and the queue compete for the same column, so the two
/// alternates sit behind one pair of corner controls and only one can be open.
@RoutePage()
class PlayerScreen extends ConsumerStatefulWidget {
  const PlayerScreen({super.key});

  @override
  ConsumerState<PlayerScreen> createState() => _PlayerScreenState();
}

/// Persisted key for the player's last active view (`cover`, `lyrics`, `queue`).
const _kPlayerViewKey = 'app_player_view';

/// What the page's slot shows instead of the cover.
enum _PlayerView { cover, lyrics, queue }

_PlayerView _parsePlayerView(String? raw) => switch (raw) {
  'lyrics' => _PlayerView.lyrics,
  'queue' => _PlayerView.queue,
  _ => _PlayerView.cover,
};

class _PlayerScreenState extends ConsumerState<PlayerScreen>
    with TickerProviderStateMixin {
  /// The slot's current shape. Apple Music's player keeps the alternatives
  /// behind controls in the corner, because they compete for the cover's
  /// column rather than stacking above it.
  _PlayerView _view = _PlayerView.cover;

  /// The alternate the slot last showed. The slot keeps it mounted while the
  /// cover comes back, so closing fades the panel out instead of deleting it
  /// on the frame the button was tapped.
  _PlayerView _pane = _PlayerView.cover;

  /// Whether the hand-off in [swap] is running backwards, which means the
  /// pane it was leaving is the one that ends up in the slot.
  bool _swapUndoing = false;

  /// The alternate the slot is handing over to [_pane], while it leaves.
  ///
  /// Only set while one pane replaces the other: picking the queue with the
  /// words open is not a close and a reopen, so [_morph] is already at its far
  /// end and cannot animate it. This is that second move, on its own clock.
  _PlayerView? _swapFrom;

  /// Drives the morph between the arrangements: 0 is the cover, 1 is whichever
  /// alternate is asked for. It runs in both directions, so closing the words
  /// is the opening played backwards rather than a second, different
  /// animation.
  late final AnimationController _morph = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 480),
  );

  late final CurvedAnimation _morphT = CurvedAnimation(
    parent: _morph,
    curve: const _EndExact(Curves.easeInOutCubic),
    reverseCurve: const _EndExact(Curves.easeInOutCubic),
  );

  /// One alternate giving the slot to the other. Shorter than [_morph]
  /// because it moves far less: the slot keeps its size, only its contents
  /// change.
  late final AnimationController _swap = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 360),
  );

  late final CurvedAnimation _swapT = CurvedAnimation(
    parent: _swap,
    curve: const _EndExact(Curves.easeInOutCubic),
    reverseCurve: const _EndExact(Curves.easeInOutCubic),
  );

  /// The page's own focus: the transport keys belong to it while nothing
  /// inside the page has been tabbed to, and it is the primary focus on
  /// arrival so the keys work the moment the page opens.
  final _shortcutFocus = FocusNode(debugLabel: 'player-shortcuts');

  /// Writes the volume once the last key repeat has passed rather than on
  /// every step: a held arrow key changes the transport dozens of times, and
  /// each change would otherwise be its own prefs write.
  Timer? _volumeSaveTimer;

  /// The inline video surface, while the current song is being watched.
  ///
  /// The audio deck keeps running underneath: this controller is muted and
  /// follows the transport's position, so there is still exactly one source
  /// of truth for playing, seeking and finishing a track.
  VideoPlayerController? _videoController;

  /// The song the video was resolved for, and the request in flight. A track
  /// change invalidates both before the new row can paint.
  String? _videoSongId;
  bool _videoLoading = false;

  /// Identifies the current resolve. Cancelling or asking again increments
  /// this, so a late answer cannot replace the picture a newer request owns.
  int _videoEpoch = 0;

  /// The player route's transition clock, when it is mounted under one.
  ///
  /// The swipe scrubs this rather than translating the body inside a static
  /// clip: the page is the dock capsule expanded, so following the finger
  /// means shrinking the clip back towards the capsule. Letting go then hands
  /// the same clock to the router, and the pop continues from where the
  /// finger left it instead of starting over.
  AnimationController? _routeController;

  /// The clock the finger is currently driving, or null when no drag is live.
  ///
  /// Separate from [_routeController] because the route outlives the gesture:
  /// after release the route still needs its status listener, but a new drag
  /// must not take over a page that is already settling or leaving.
  AnimationController? _swipeController;

  /// How far, in logical pixels, the live swipe has pulled the page down.
  ///
  /// Tracked in distance rather than read back from the clock so pulling up
  /// again returns the page exactly to the finger, with no accumulated drift
  /// from repeated rounding at the animation's bounds.
  double _swipeTravel = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    final controller = route is PlayerPageRoute ? route.progress : null;
    if (identical(controller, _routeController)) return;
    _routeController?.removeStatusListener(_onRouteStatus);
    _routeController = controller;
    _routeController?.addStatusListener(_onRouteStatus);
  }

  /// Ends a scrub when the clock lands, whether it sprang back home or
  /// collapsed into the capsule and is about to dispose.
  ///
  /// The transition's easing is restored here rather than in the release
  /// handler so the pop a swipe starts is linear from the finger's last value
  /// all the way down; switching curves halfway would show a jump.
  void _onRouteStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed ||
        status == AnimationStatus.dismissed) {
      DockMorphOrigin.endScrub();
    }
  }

  /// Starts following the finger only from a fully open page.
  ///
  /// A drag that arrived while the push was still growing the capsule knows
  /// nothing about where the finger started; claiming the clock there would
  /// pull the page out from under the opening animation.
  void _onSwipeStart(DragStartDetails details) {
    final controller = _routeController;
    if (controller == null || !controller.isCompleted) return;
    _swipeController = controller;
    _swipeTravel = 0;
  }

  void _onSwipeUpdate(DragUpdateDetails details) {
    final controller = _swipeController;
    if (controller == null) return;
    final height = math.max(MediaQuery.sizeOf(context).height, 1.0);
    // Upward movement gives back the travel already spent, so the page
    // cannot end up lower than the finger that is holding it.
    _swipeTravel = math.max(0.0, _swipeTravel + details.delta.dy);
    final value = (1 - _swipeTravel / height).clamp(0.0, 1.0);
    if (value >= 1.0) {
      // Back to the top: the page is whole again, so the transition can take
      // its clock back even if the finger is still down.
      DockMorphOrigin.endScrub();
    } else {
      DockMorphOrigin.beginScrub();
    }
    controller.value = value;
  }

  void _onSwipeEnd(DragEndDetails details) {
    final controller = _swipeController;
    if (controller == null) return;
    _swipeController = null;
    final height = math.max(MediaQuery.sizeOf(context).height, 1.0);
    final leaves =
        _swipeTravel >= height * _kSwipeLeaveFraction ||
        details.velocity.pixelsPerSecond.dy >= _kSwipeLeaveVelocity;
    if (leaves) {
      unawaited(_leaveFromSwipe(controller));
    } else {
      controller.forward();
      // A pull that never moved the clock did not start a scrub, and an
      // already-completed forward reports no new status to end one.
      if (controller.isCompleted) DockMorphOrigin.endScrub();
    }
  }

  void _onSwipeCancel() {
    final controller = _swipeController;
    _swipeController = null;
    controller?.forward();
    if (controller?.isCompleted ?? false) DockMorphOrigin.endScrub();
  }

  /// Lets the router finish the pop the swipe started.
  ///
  /// The route guard is the only thing that can say no, and a page left half
  /// collapsed would read as a broken drag: if the pop is refused, the clock
  /// runs home instead.
  Future<void> _leaveFromSwipe(AnimationController controller) async {
    final popped = await context.router.maybePop();
    if (!popped && mounted && controller.value < controller.upperBound) {
      controller.forward();
    }
  }

  @override
  void initState() {
    super.initState();
    // Restore the last view the user chose so reopening the player (or
    // relaunching the app) keeps lyrics/queue active until they switch away.
    final saved = _parsePlayerView(
      ref.read(sharedPreferencesProvider).getString(_kPlayerViewKey),
    );
    if (saved != _PlayerView.cover) {
      _view = saved;
      _pane = saved;
      _morph.value = 1.0;
    }
    // The lyrics pane is only built while the morph is off its cover end, so
    // the last frame has to rebuild once the controller settles back at 0.
    _morph.addStatusListener(_onMorphStatus);
    _swap.addStatusListener(_onSwapStatus);
    // The page is what has the keys when it opens, not whichever control the
    // route happened to hand focus to.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _shortcutFocus.requestFocus();
    });
  }

  void _onMorphStatus(AnimationStatus status) {
    if (status.isDismissed && mounted) setState(() {});
  }

  void _onSwapStatus(AnimationStatus status) {
    if (_swapFrom == null || !mounted) return;
    if (status == AnimationStatus.completed) {
      // Reached the far end: the arriving pane is the slot's pane and the one
      // that left can be dropped.
      setState(() => _swapFrom = null);
    } else if (status == AnimationStatus.dismissed && _swapUndoing) {
      // Ran back to zero because the hand-off was undone, so the pane being
      // dropped is the one that had arrived and the slot belongs to the pane
      // that never finished leaving. A dismissed status also arrives when the
      // clock is rewound to start a fresh hand-off; [_swapUndoing] tells the
      // two apart.
      setState(() {
        _pane = _swapFrom!;
        _swapFrom = null;
        _swapUndoing = false;
      });
    }
  }

  @override
  void dispose() {
    _volumeSaveTimer?.cancel();
    // A route left mid-scrub never reports a final status, so the transition
    // must not keep the linear clip for whatever route comes next.
    _routeController?.removeStatusListener(_onRouteStatus);
    DockMorphOrigin.endScrub();
    _shortcutFocus.dispose();
    _morph.removeStatusListener(_onMorphStatus);
    _morphT.dispose();
    _morph.dispose();
    _swap.removeStatusListener(_onSwapStatus);
    _swapT.dispose();
    _swap.dispose();
    final video = _videoController;
    _videoController = null;
    if (video != null) unawaited(video.dispose());
    super.dispose();
  }

  /// Swaps the slot's alternate. Asking for the one already open closes it,
  /// so each corner button toggles itself and picking the other one hands the
  /// slot over rather than opening both.
  void _showView(_PlayerView view) {
    final next = _view == view ? _PlayerView.cover : view;
    if (next == _view) return;
    // The words and the queue take the cover's slot; a playing picture has
    // nowhere to go there, so putting a pane up puts the sleeve back.
    if (next != _PlayerView.cover &&
        (_videoController != null || _videoLoading)) {
      _closeVideo();
    }
    final wasAlternate = _view != _PlayerView.cover;
    // Asking again for the pane that is still on its way out is not a new
    // hand-off: it is this one undone. The slot's fields stay as they are and
    // the clock runs backwards, so that pane returns from where it stands
    // instead of blinking to the far end and sliding a second time.
    final back = wasAlternate && _swap.isAnimating && _swapFrom == next;
    setState(() {
      if (back) {
        // Nothing to change in the slot: [_swapFrom] is the pane being asked
        // back and [_pane] is the one it took the slot from. Running the clock
        // down returns both.
        _swapUndoing = true;
      } else if (next == _PlayerView.cover) {
        // Closing: the pane on show is the one that leaves, so nothing is
        // handing over to anything.
        _swapFrom = null;
        _swapUndoing = false;
      } else if (!wasAlternate) {
        // Opening from the cover: the morph carries the pane in, so there is
        // nothing to hand over from.
        _swapFrom = null;
        _swapUndoing = false;
        _pane = next;
      } else {
        // Queue and words share the slot, so this is not a close and a reopen:
        // the slot keeps its size and one pane gives way to the other.
        _swapFrom = _pane;
        _swapUndoing = false;
        _pane = next;
      }
      _view = next;
    });
    unawaited(
      ref.read(sharedPreferencesProvider).setString(_kPlayerViewKey, next.name),
    );
    if (next == _PlayerView.cover) {
      _swap.stop();
      _morph.reverse();
    } else if (_swapFrom == null) {
      _morph.forward();
    } else if (back) {
      _swap.reverse();
    } else if (!_swap.isAnimating) {
      _swap.forward(from: 0);
    }
  }

  /// Toggles the inline picture for [song].
  ///
  /// A second tap while resolving cancels the request; the audio deck never
  /// stops, because the video is the muted picture over it.
  void _toggleVideo(LibrarySong song) {
    if (_videoLoading) {
      _videoEpoch++;
      setState(() {
        _videoLoading = false;
        _videoSongId = null;
      });
      return;
    }
    if (_videoController != null) {
      _closeVideo();
      return;
    }
    unawaited(_openVideo(song));
  }

  Future<void> _openVideo(LibrarySong song) async {
    if (_videoLoading || _videoController != null) return;
    final source = ref.read(librarySourceByIdProvider)[song.sourceId];
    if (source is! VideoStreamSource || song.videoAspectRatio == null) return;

    final epoch = ++_videoEpoch;
    setState(() {
      _videoLoading = true;
      _videoSongId = song.id;
    });

    VideoPlayerController? pending;
    try {
      final stream = await source.resolveVideoStream(song);
      if (stream == null) {
        throw const LibraryException(
          'This track has no video to watch.',
          messageKey: 'videoModeUnavailable',
        );
      }
      pending = VideoPlayerController.networkUrl(
        stream.uri,
        httpHeaders: stream.headers,
        // The audio deck is the sound; a muted picture must not take the
        // audio focus away from it on Android.
        videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true),
      );
      await pending.initialize();
      if (!mounted || epoch != _videoEpoch) {
        await pending.dispose();
        return;
      }
      if (!_videoLoading ||
          _videoSongId != song.id ||
          ref.read(playbackProvider).current?.id != song.id) {
        await pending.dispose();
        if (mounted && epoch == _videoEpoch) {
          setState(() {
            _videoLoading = false;
            _videoSongId = null;
          });
        }
        return;
      }
      // The audio deck is the clock and the sound; the picture follows it.
      await pending.setVolume(0);
      final position = ref.read(playbackProvider).position;
      if (position > Duration.zero) {
        final end = pending.value.duration;
        await pending.seekTo(
          end > Duration.zero && position > end ? end : position,
        );
      }
      if (ref.read(playbackProvider).playing) await pending.play();
      if (!mounted || epoch != _videoEpoch || !_videoLoading) {
        await pending.dispose();
        return;
      }
      setState(() {
        _videoController = pending;
        _videoLoading = false;
      });
    } catch (error) {
      if (pending != null && !identical(pending, _videoController)) {
        unawaited(pending.dispose());
      }
      if (!mounted || epoch != _videoEpoch) return;
      setState(() {
        _videoLoading = false;
        _videoSongId = null;
      });
      ScaffoldMessenger.maybeOf(context)
          ?.showSnackBar(SnackBar(content: Text(describeServerError(error))));
    }
  }

  void _closeVideo() {
    _videoEpoch++;
    final controller = _videoController;
    _videoController = null;
    _videoLoading = false;
    _videoSongId = null;
    if (controller != null) unawaited(controller.dispose());
    if (mounted) setState(() {});
  }

  /// Keeps the muted picture on the transport's clock.
  ///
  /// The audio state arrives once a second, close enough for a visual to stay
  /// glued to the sound; a seek past a couple of seconds is the one case worth
  /// correcting, and doing it on every tick would make the picture stutter.
  void _syncVideo(({Duration position, bool playing, String? songId}) state) {
    if (_videoSongId == null && !_videoLoading) return;
    if (state.songId != _videoSongId) {
      if (_videoController != null) {
        _closeVideo();
      } else if (_videoLoading) {
        _videoEpoch++;
        setState(() {
          _videoLoading = false;
          _videoSongId = null;
        });
      }
      return;
    }
    final controller = _videoController;
    if (controller == null) return;
    if (state.playing != controller.value.isPlaying) {
      if (state.playing) {
        unawaited(controller.play());
      } else {
        unawaited(controller.pause());
      }
    }
    final drift = (state.position - controller.value.position).abs();
    if (drift > const Duration(seconds: 2)) {
      unawaited(controller.seekTo(state.position));
    }
  }

  /// The slot's alternate, by name. One builder for both the pane on show and
  /// the one leaving, so a hand-off never changes how a panel is built.
  Widget _paneWidget(_PlayerView view) {
    final pane = switch (view) {
      _PlayerView.queue => const QueuePanel(),
      _ => const SongLyricsPane(
        padding: EdgeInsets.symmetric(horizontal: SolSpace.xs),
        // Fading the column's edges: with the scrollbar gone, a line cut off
        // at the slot's edge reads as broken rather than as more to come.
        fade: true,
      ),
    };
    // Inset inside the slot, not just inside the pane: the words and the queue
    // take the cover's footprint, and the cover is an object with air around
    // it. Flush, the first lyric line sat under the corner controls and the
    // last on the track title.
    return Padding(padding: _kPanePadding, child: pane);
  }

  /// One arrow press's worth of level, and the pill that says what it became.
  void _nudgeVolume(double volume, double delta) {
    final next = (volume + delta).clamp(0.0, 100.0);
    ref.read(playbackProvider.notifier).setVolume(next);
    _volumeSaveTimer?.cancel();
    _volumeSaveTimer = Timer(const Duration(milliseconds: 400), () {
      if (mounted) saveVolume(ref, next);
    });
    // The receipt for a change that had no control under the user's hand.
    ref.read(volumeHudProvider.notifier).show(next);
  }

  /// Seeks by [by], kept inside the track by the transport's own length.
  ///
  /// Read here rather than taken as an argument: this runs on a key press,
  /// and the page no longer rebuilds on every position tick just to hand it
  /// a fresher duration.
  void _seekBy(Duration position, Duration by) {
    final playback = ref.read(playbackProvider);
    final duration = playback.duration == Duration.zero
        ? playback.current?.duration ?? Duration.zero
        : playback.duration;
    final target = position + by;
    ref
        .read(playbackProvider.notifier)
        .seek(
          target < Duration.zero
              ? Duration.zero
              : (target > duration ? duration : target),
        );
  }

  /// Escape backs out one layer at a time: the open alternate first, the page
  /// second. Leaving the player from under a panel would take the panel with
  /// it, and closing it is what the same key means everywhere else.
  void _backOut() {
    if (_view != _PlayerView.cover) {
      _showView(_view);
    } else {
      context.router.maybePop();
    }
  }

  /// Escape, from anywhere on the page.
  ///
  /// Sits on a node that cannot take focus, so it never competes with a
  /// control: it only sees the key after the focused widget has declined it,
  /// and no widget in the app binds Escape for itself.
  KeyEventResult _onEscape(KeyEvent event) {
    if (event is! KeyDownEvent ||
        event.logicalKey != LogicalKeyboardKey.escape) {
      return KeyEventResult.ignored;
    }
    _backOut();
    return KeyEventResult.handled;
  }

  /// Transport keys, while the page itself is what has the focus.
  ///
  /// A focused control keeps its own keys: Space activates the button the
  /// user tabbed to, which is what a keyboard user expects. These apply to
  /// the page's own focus, which is where the page starts and where a click
  /// on empty space returns. The arrows still set the volume, which lives
  /// beside the transport rather than in Settings.
  ///
  /// Reads the transport at key time rather than taking it as an argument:
  /// the page watches only the song, so a position tick does not rebuild the
  /// whole window just to hand this handler a fresher number.
  KeyEventResult _onTransportKey(KeyEvent event) {
    if (!_shortcutFocus.hasPrimaryFocus) return KeyEventResult.ignored;
    // Repeats are wanted for seeking and volume — those are the keys people
    // hold down — and not for the toggles, which would otherwise flap.
    final repeat = event is KeyRepeatEvent;
    if (event is! KeyDownEvent && !repeat) return KeyEventResult.ignored;

    final playback = ref.read(playbackProvider);
    final controller = ref.read(playbackProvider.notifier);
    final shift = HardwareKeyboard.instance.isShiftPressed;
    switch (event.logicalKey) {
      case LogicalKeyboardKey.space:
        if (!repeat) controller.togglePlayPause();
      case LogicalKeyboardKey.arrowLeft:
        if (shift) {
          if (!repeat) controller.previous();
        } else {
          _seekBy(playback.position, const Duration(seconds: -5));
        }
      case LogicalKeyboardKey.arrowRight:
        if (shift) {
          if (!repeat) controller.next();
        } else {
          _seekBy(playback.position, const Duration(seconds: 5));
        }
      // A platform-played track owns its level: nudging the app's own number
      // would show a change that never reaches the speakers.
      case LogicalKeyboardKey.arrowUp:
        if (!playback.volumeIsSystemControlled) {
          _nudgeVolume(playback.volume, 5);
        }
      case LogicalKeyboardKey.arrowDown:
        if (!playback.volumeIsSystemControlled) {
          _nudgeVolume(playback.volume, -5);
        }
      case LogicalKeyboardKey.keyL:
        if (!repeat) _showView(_PlayerView.lyrics);
      case LogicalKeyboardKey.keyQ:
        if (!repeat) _showView(_PlayerView.queue);
      default:
        return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  /// The floating lyrics open where the user parked them in settings.
  void _toggleDesktopLyrics() {
    unawaited(
      toggleDesktopLyrics(
        alignment: ref.read(desktopLyricsPlacementProvider).alignment,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // The song, not the transport: a position tick arrives once a second and
    // the cover, the panes and the corner controls have nothing to say about
    // it. The scrubber and the transport watch the state themselves, so a
    // tick repaints two small rows instead of the whole window.
    final song = ref.watch(playbackProvider.select((state) => state.current));
    ref.listen(
      playbackProvider.select(
        (state) => (
          position: state.position,
          playing: state.playing,
          songId: state.current?.id,
        ),
      ),
      (_, next) => _syncVideo(next),
    );
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    if (song == null) {
      return Scaffold(
        // Opaque like the page it replaces: a song that ends while the player
        // is open must not turn the window into a hole over the shell.
        backgroundColor: colorScheme.surface,
        body: Center(
          child: TextButton.icon(
            onPressed: () => context.router.maybePop(),
            icon: const Icon(Symbols.arrow_back_rounded),
            label: Text('playerNothingPlaying'.tr()),
          ),
        ),
      );
    }

    // A video control belongs only where the current item really has a video
    // and the platform has a surface to show it on.
    final videoSource = ref.watch(librarySourceByIdProvider)[song.sourceId];
    final videoAvailable =
        videoPlaybackSupported &&
        song.playing.videoAspectRatio != null &&
        videoSource is VideoStreamSource;
    final videoController = _videoController;
    final showingVideo = videoController != null || _videoLoading;
    final video = videoController != null
        ? VideoSurface(
            controller: videoController,
            onTogglePlay: () =>
                ref.read(playbackProvider.notifier).togglePlayPause(),
          )
        : _videoLoading
        ? const VideoLoading()
        : null;
    final videoAspect =
        videoController?.value.aspectRatio ??
        song.playing.videoAspectRatio ??
        (16 / 9);

    // A station has no length and no end, so a scrubber over it would be a
    // control with nothing to move.
    final Widget bottom = song.isRadio ? const _LiveBadge() : const Scrubber();
    // Built once per page build, not per animation frame: whichever pane is
    // on show keeps its scroll position while the morph runs.
    final alternate = _paneWidget(_pane);
    // The pane it is replacing, while that fade is still running. Built from
    // the same builder so the hand-off is between identical subtrees, and
    // only while it is needed, so a closed player holds one panel not two.
    final leaving = _swapFrom == null ? null : _paneWidget(_swapFrom!);
    final wide = isWideScreen(context);
    // A downward swipe is a phone gesture: a desktop build keeps the corner
    // controls and the keyboard, and a trackpad scroll must not close the
    // player. The wide layout uses it too when the phone is turned sideways.
    final swipeToLeave = _isPhone;
    final body = wide
        ? _WidePlayerBody(
            song: song,
            scrubber: bottom,
            alternate: alternate,
            leaving: leaving,
            swap: _swapT,
            morph: _morphT,
            video: video,
            videoAspect: videoAspect,
          )
        : _CompactPlayerBody(
            song: song,
            scrubber: bottom,
            alternate: alternate,
            leaving: leaving,
            swap: _swapT,
            alternateAlive: _view != _PlayerView.cover,
            morph: _morphT,
            video: video,
            videoAspect: videoAspect,
          );

    return Focus(
      // Cannot take focus itself, so it only ever sees the keys a control has
      // already declined; Escape is the one the page owns outright.
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: (_, event) => _onEscape(event),
      child: Scaffold(
        // Opaque: this page owns the whole window, and the page it grew out of
        // must not show through the artwork blur.
        backgroundColor: colorScheme.surface,
        body: Stack(
          children: [
            // The blurred cover gives the page a colour field without
            // introducing a gradient of our own. It is not the tap target:
            // the surface above it is, so content that covers the field still
            // hands the keys back.
            Positioned.fill(
              child: RepaintBoundary(
                child: ClipRect(
                  child: ImageFiltered(
                    imageFilter: ImageFilter.compose(
                      outer: ImageFilter.blur(sigmaX: 60, sigmaY: 60),
                      // Fold the 0.4 alpha into the same filter pass instead of
                      // wrapping an extra Opacity saveLayer inside the blur.
                      inner: const ColorFilter.matrix(<double>[
                        1, 0, 0, 0, 0, //
                        0, 1, 0, 0, 0, //
                        0, 0, 1, 0, 0, //
                        0, 0, 0, 0.4, 0, //
                      ]),
                    ),
                    child: LibraryArtwork(
                      sourceId: song.sourceId,
                      artId: song.artId,
                      radius: 0,
                      // Blurred past recognition: detail here would be
                      // decoded and thrown away, so ask for a thumbnail,
                      // not the cover.
                      pixelSize: 256,
                      fallbackIcon: Symbols.music_note_rounded,
                    ),
                  ),
                ),
              ),
            ),
            // A scrim so text and controls always have a backing even behind a
            // bright cover; without it the blurred art washes the labels out.
            Positioned.fill(
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        colorScheme.surface.withValues(alpha: 0.55),
                        colorScheme.surface.withValues(alpha: 0.82),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            // The whole surface is the way back to the page's own keys: after
            // tabbing onto a control, Space and the arrows belong to that
            // control, and a tap anywhere that is not one hands them back
            // instead of leaving the user to tab around in a circle. It wraps
            // the content rather than sitting under it, so the artwork and the
            // lyrics are covered by it too; a control still wins the tap
            // because it is the deeper target.
            SafeArea(
              child: GestureDetector(
                behavior: HitTestBehavior.translucent,
                onTap: _shortcutFocus.requestFocus,
                // The page is a sheet on a phone: pulling it down reveals the
                // shell it grew out of. The recognizer sits above the body
                // rather than on the artwork so a pull anywhere that is not a
                // control or a scrolled pane closes the player; a pane or a
                // list that can actually scroll still wins the gesture, so
                // reading lyrics is never mistaken for leaving.
                onVerticalDragStart: swipeToLeave ? _onSwipeStart : null,
                onVerticalDragUpdate: swipeToLeave ? _onSwipeUpdate : null,
                onVerticalDragEnd: swipeToLeave ? _onSwipeEnd : null,
                onVerticalDragCancel: swipeToLeave ? _onSwipeCancel : null,
                child: Focus(
                  focusNode: _shortcutFocus,
                  autofocus: true,
                  includeSemantics: false,
                  onKeyEvent: (_, event) => _onTransportKey(event),
                  // The body owns the whole page: the close and view
                  // controls float over it rather than sitting in a bar above
                  // it, so the artwork is not charged a row it does not need
                  // and the player reads as one full-bleed surface.
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      Positioned.fill(child: body),
                      // Floated off the edges rather than flush with them: the
                      // page is full-bleed, so a control on the pill edge
                      // reads as cropped instead of placed.
                      if (wide) ...[
                        Positioned(
                          top: _kCornerInset,
                          left: _kCornerInset,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                tooltip: 'playerClose'.tr(),
                                onPressed: () => context.router.maybePop(),
                                icon: const Icon(
                                  Symbols.keyboard_arrow_down_rounded,
                                ),
                              ),
                              // A second window onto the same transport: it
                              // sits with the way out because both are window
                              // actions rather than views of this page.
                              if (DesktopWindowFrame.isPlatformDesktop) ...[
                                IconButton(
                                  tooltip: 'playerMiniShow'.tr(),
                                  onPressed: () => unawaited(openMiniPlayer()),
                                  icon: const Icon(
                                    Symbols.picture_in_picture_rounded,
                                  ),
                                ),
                                ValueListenableBuilder<bool>(
                                  valueListenable: desktopLyricsOpen,
                                  builder: (context, open, _) => IconButton(
                                    tooltip: open
                                        ? 'playerDesktopLyricsClose'.tr()
                                        : 'playerDesktopLyricsShow'.tr(),
                                    isSelected: open,
                                    onPressed: _toggleDesktopLyrics,
                                    icon: const Icon(Symbols.subtitles_rounded),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        Positioned(
                          top: _kCornerInset,
                          right: _kCornerInset,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (videoAvailable)
                                IconButton(
                                  tooltip: 'playerVideo'.tr(),
                                  isSelected: showingVideo,
                                  onPressed: () => _toggleVideo(song),
                                  icon: const Icon(
                                    Symbols.smart_display_rounded,
                                  ),
                                ),
                              const VolumeButton(),
                            ],
                          ),
                        ),
                        // Lyrics and queue live together in a tonal capsule at
                        // the bottom-right corner, keeping the top bar quiet
                        // for window actions and volume.
                        Positioned(
                          bottom: _kCornerInset,
                          right: _kCornerInset,
                          child: _ViewSwitcherPill(
                            view: _view,
                            onSelect: _showView,
                          ),
                        ),
                      ] else
                        Positioned(
                          left: SolSpace.xl,
                          right: SolSpace.xl,
                          top: _kCornerInset,
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  IconButton(
                                    tooltip: 'playerClose'.tr(),
                                    onPressed: () => context.router.maybePop(),
                                    icon: const Icon(
                                      Symbols.keyboard_arrow_down_rounded,
                                    ),
                                  ),
                                  // Same second window, in the compact row:
                                  // beside the way out, away from the pair of
                                  // view toggles on the trailing edge.
                                  if (DesktopWindowFrame.isPlatformDesktop) ...[
                                    IconButton(
                                      tooltip: 'playerMiniShow'.tr(),
                                      onPressed: () =>
                                          unawaited(openMiniPlayer()),
                                      icon: const Icon(
                                        Symbols.picture_in_picture_rounded,
                                      ),
                                    ),
                                    ValueListenableBuilder<bool>(
                                      valueListenable: desktopLyricsOpen,
                                      builder: (context, open, _) => IconButton(
                                        tooltip: open
                                            ? 'playerDesktopLyricsClose'.tr()
                                            : 'playerDesktopLyricsShow'.tr(),
                                        isSelected: open,
                                        onPressed: _toggleDesktopLyrics,
                                        icon: const Icon(
                                          Symbols.subtitles_rounded,
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  // The picture toggle sits before the level,
                                  // leaving the queue and lyric toggles exactly
                                  // where they were.
                                  if (videoAvailable)
                                    IconButton(
                                      tooltip: 'playerVideo'.tr(),
                                      isSelected: showingVideo,
                                      onPressed: () => _toggleVideo(song),
                                      icon: const Icon(
                                        Symbols.smart_display_rounded,
                                      ),
                                    ),
                                  // The level beside the view toggles: the
                                  // compact row has no corner room where the
                                  // wide layout keeps it.
                                  const VolumeButton(),
                                  // Same control, in the compact row: it is
                                  // the words that offer to replace
                                  // themselves, so it appears only while they
                                  // are the pane on show.
                                  IconButton(
                                    tooltip: _view == _PlayerView.queue
                                        ? 'playerQueueHide'.tr()
                                        : 'playerQueueShow'.tr(),
                                    isSelected: _view == _PlayerView.queue,
                                    onPressed: () =>
                                        _showView(_PlayerView.queue),
                                    icon: const Icon(
                                      Symbols.queue_music_rounded,
                                    ),
                                  ),
                                  IconButton(
                                    tooltip: _view == _PlayerView.lyrics
                                        ? 'playerLyricsHide'.tr()
                                        : 'playerLyricsShow'.tr(),
                                    isSelected: _view == _PlayerView.lyrics,
                                    onPressed: () =>
                                        _showView(_PlayerView.lyrics),
                                    icon: const Icon(Symbols.lyrics_rounded),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      // Floating sleep-timer pill near the bottom screen edge,
                      // styled like the volume HUD but seated below it.
                      const Positioned(
                        bottom: SolSpace.sm,
                        left: SolSpace.xl,
                        right: SolSpace.xl,
                        child: _SleepTimerDock(),
                      ),
                    ],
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

/// Compact: the artwork on top, the copy under it, and the page's corner
/// controls floated at the top edge.
///
/// Nothing here is a card. The page's own field — the blown-up cover under a
/// scrim — is the surface, so the controls sit straight on it; a tonal panel
/// on top of that only reads as a second background.
///
/// The cover and one alternate are one slot rather than two layouts, so the
/// corner controls morph that slot instead of swapping its child.
class _CompactPlayerBody extends StatelessWidget {
  final LibrarySong song;
  final Widget scrubber;
  final Widget alternate;
  final Widget? leaving;
  final Animation<double> swap;
  final bool alternateAlive;
  final Animation<double> morph;
  final Widget? video;
  final double videoAspect;

  const _CompactPlayerBody({
    required this.song,
    required this.scrubber,
    required this.alternate,
    required this.leaving,
    required this.swap,
    required this.alternateAlive,
    required this.morph,
    required this.video,
    required this.videoAspect,
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        // Two tails share the page's floor: the cover's copy and controls,
        // and the docked capsule the alternates use. Each reserves its own
        // height, so the words get the capsule's room back while the square
        // above them gives way rather than both claiming the same pixels.
        // engine's `scaleFontSize` asserts when the platform's scaling
        // configuration goes stale (a macOS debug failure that has been seen
        // mid-layout), and these constants are plain layout arithmetic —
        // ignore: deprecated_member_use
        final textScale = MediaQuery.textScalerOf(context).textScaleFactor;
        final contentWidth = math.max(
          constraints.maxWidth - SolSpace.xl * 2,
          0.0,
        );
        // The corner controls float over the body, so the page pays for their
        // row before anything is measured: the slot starts under them rather
        // than under the window edge.
        final topInset = _kTopInset;
        final available = math.max(
          constraints.maxHeight - topInset - _kPageMargin,
          0.0,
        );
        final coverTail = _coverTail(textScale);
        final dock = _dockMetrics(textScale);
        // The square a window this size can take, with the tail under it
        // paid for first. This is a ceiling, not the slot: the slot is the
        // square itself, so a tall window never grows the empty box around
        // the cover and leaves the controls hanging on its floor.
        final coverSize = math.min(
          math.min(math.max(available - coverTail.total, 0.0), contentWidth) *
              0.92,
          360.0,
        );
        // A square sleeve keeps the size it always had. A video's wide frame
        // gets the width the page can afford and the height that follows from
        // it, so the slot is the picture rather than a square with bars above
        // and below it. The tail still reserves its own room first.
        final artAspect = video != null
            ? videoAspect
            : song.playing.artAspectRatio ?? 1;
        final room = math.max(available - coverTail.total, 0.0);
        final double coverWidth;
        final double coverHeight;
        if ((artAspect - 1).abs() <= 0.01) {
          coverWidth = coverSize;
          coverHeight = coverSize;
        } else if (artAspect > 1) {
          coverWidth = math.min(
            math.min(contentWidth, 640.0),
            room * artAspect * 0.92,
          );
          coverHeight = coverWidth / artAspect;
        } else {
          coverHeight = math.min(
            math.min(room, contentWidth / artAspect) * 0.92,
            360.0,
          );
          coverWidth = coverHeight * artAspect;
        }
        // The cover end's slot is the artwork and nothing else. The words and
        // the queue, whose slot has to be as tall as the page allows, get
        // theirs from the docked capsule's reservation instead.
        final coverSlot = coverHeight;
        final dockSlot = math.max(available - dock.total, 0.0);
        // The copy, the seek bar and the transport keep the art's width, so
        // the column reads as one object rather than three rows of different
        // lengths.
        final controlsWidth = math.max(
          coverWidth,
          math.min(320.0, contentWidth),
        );
        final isRtl = Directionality.of(context) == TextDirection.rtl;
        final startRect = Rect.fromLTWH(
          (contentWidth - coverWidth) / 2,
          (coverSlot - coverHeight) / 2,
          coverWidth,
          coverHeight,
        );
        // The flight's landing box is the bar's own sleeve, taken from the
        // bar's arithmetic rather than from its laid-out children: the
        // artwork is placed in the stack before the bar has been inflated,
        // so the two cannot read each other.
        final endRect = Rect.fromLTWH(
          isRtl ? contentWidth - _kDockPad - _kDockSleeve : _kDockPad,
          dockSlot + dock.sleeveTop,
          _kDockSleeve,
          _kDockSleeve,
        );
        final coverPixelSize = LibraryArtwork.quantizedPixelsFor(
          math.max(coverWidth, coverHeight),
          MediaQuery.devicePixelRatioOf(context),
        );
        // Built once per layout pass, not per animation frame: the tails and
        // the slot do not depend on `morph.value`, so keeping their widget
        // references stable lets Flutter skip rebuilding _TrackCopy,
        // _MarqueeTitle (and its TextPainter), Scrubber, Transport and
        // PillSurface on every tick of the 480ms morph.
        final morphSlot = _MorphSlot(
          t: morph,
          alternate: alternate,
          leaving: leaving,
          swap: swap,
          alternateAlive: alternateAlive,
        );
        final pageTail = _PageTail(
          song: song,
          scrubber: scrubber,
          width: controlsWidth,
        );
        final dockBar = _DockBar(song: song, scrubber: scrubber);
        return AnimatedBuilder(
          animation: morph,
          builder: (context, _) {
            final t = morph.value;
            final slotHeight = lerpDouble(coverSlot, dockSlot, t)!;
            final tailHeight = lerpDouble(coverTail.total, dock.total, t)!;
            final artRect = Rect.lerp(startRect, endRect, t)!;
            final artRadius = lerpDouble(SolRadius.xl, SolRadius.sm, t)!;
            // The copy hands over to the capsule: it fades out as the words
            // take the slot, and the bar settles in behind them. The ramps
            // overlap by more than half the morph — the bar is already rising
            // while the copy is still leaving — because ending one before
            // starting the other left a stretch of the morph with neither a
            // headline nor a way to seek: the controls blinked out and back
            // instead of handing over.
            final copyOut =
                1 - _eased(Curves.easeInOut, (t / 0.62).clamp(0.0, 1.0));
            final barIn = _eased(
              Curves.easeInOut,
              ((t - 0.20) / 0.80).clamp(0.0, 1.0),
            );
            // The page's content is shorter than the window once the slot is
            // the artwork itself, so the leftover is split above and below
            // rather than dumped at the floor: a cover pinned to the top with
            // a void under it reads as a short page, while the same content
            // centred between the controls row and the page edge reads as the
            // player. A window too short for the content still scrolls — the
            // minimum height only ever adds room, never takes it away.
            final slack = math.max(
              constraints.maxHeight -
                  topInset -
                  _kPageMargin -
                  slotHeight -
                  tailHeight,
              0.0,
            );
            return SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(
                SolSpace.xl,
                // Room for the corner controls, which float over the body
                // instead of taking a row: the cover starts under them, plus
                // half the slack this window has to spare.
                topInset + slack / 2,
                SolSpace.xl,
                // Clear of the phone's own bottom inset, which [SafeArea] has
                // already applied, and of the window edge: the transport is
                // the last thing on the page, and a button on the pill edge
                // reads as clipped rather than placed.
                _kPageMargin + slack / 2,
              ),
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // The slot takes what the tail does not: the cover, or
                      // the words and the queue in its place.
                      SizedBox(height: slotHeight, child: morphSlot),
                      // One frame holds whichever tail is on show; the two
                      // trade places on the morph. Only the visible one is
                      // mounted, so a page at rest has one seek bar and one
                      // transport, not two of each.
                      SizedBox(
                        height: tailHeight,
                        child: ClipRect(
                          child: Stack(
                            children: [
                              // The cover's tail: the copy and the controls,
                              // laid on the page, anchored to the top so the
                              // headline stays where the artwork left it.
                              if (copyOut > 0)
                                Positioned(
                                  top: 0,
                                  left: 0,
                                  right: 0,
                                  child: IgnorePointer(
                                    ignoring: copyOut < 1,
                                    child: Opacity(
                                      opacity: copyOut,
                                      child: pageTail,
                                    ),
                                  ),
                                ),
                              // Docked, and only while an alternate is up:
                              // the capsule is what buys the words their
                              // height, so the cover keeps the roomier tail.
                              // Anchored to the floor so it rises out of the
                              // page edge as the frame shrinks under it.
                              if (barIn > 0)
                                Positioned(
                                  bottom: 0,
                                  left: 0,
                                  right: 0,
                                  child: IgnorePointer(
                                    ignoring: barIn < 1,
                                    child: Opacity(
                                      opacity: barIn,
                                      child: dockBar,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                  // Single persistent artwork widget that flies like a hero
                  // between the slot's center and the bar's sleeve.
                  Positioned.fromRect(
                    rect: artRect,
                    child: video != null
                        ? ClipRRect(
                            borderRadius: BorderRadius.circular(artRadius),
                            child: video,
                          )
                        : _Cover(
                            song: song,
                            width: artRect.width,
                            height: artRect.height,
                            radius: artRadius,
                            pixelSize: coverPixelSize,
                            shadowOpacity: lerpDouble(0.20, 0.06, t)!,
                            shadowBlur: lerpDouble(40, 6, t)!,
                            shadowOffsetY: lerpDouble(10, 2, t)!,
                          ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }
}

/// The compact cover's tail: the track's copy, the seek bar and the transport,
/// straight on the page's own field.
///
/// This is the arrangement the page opens in, and the one it returns to when
/// the words close: nothing is docked here, so the copy is the page's headline
/// and each control owns its row.
class _PageTail extends StatelessWidget {
  final LibrarySong song;
  final Widget scrubber;
  final double width;

  const _PageTail({
    required this.song,
    required this.scrubber,
    required this.width,
  });

  @override
  Widget build(BuildContext context) {
    // Same arithmetic the flight and the bar use, at the same type size.
    // engine's `scaleFontSize` asserts when the platform's scaling
    // configuration goes stale mid-layout.
    // ignore: deprecated_member_use
    final textScale = MediaQuery.textScalerOf(context).textScaleFactor;
    final tail = _coverTail(textScale);

    return Center(
      child: SizedBox(
        width: width,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: SolSpace.lg),
            SizedBox(
              height: textScale * _kCopyHeight,
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: _TrackCopy(song: song),
              ),
            ),
            const SizedBox(height: SolSpace.sm),
            SizedBox(height: tail.seek, child: scrubber),
            const SizedBox(height: SolSpace.sm),
            SizedBox(
              height: _transportHeight(),
              child: const Transport(showSecondary: true),
            ),
          ],
        ),
      ),
    );
  }
}

/// Alternate pane slot, uncovered as the hero artwork lifts into the bar.
///
/// The alternate exists only while it is wanted or still leaving, and rises
/// into place as the cover flies out of the slot's center down to the bar.
class _MorphSlot extends StatelessWidget {
  final Animation<double> t;
  final Widget alternate;

  /// The pane [alternate] is replacing, while that hand-off runs. Null at
  /// every other moment, so the slot never holds two panels it is not
  /// cross-fading between.
  final Widget? leaving;

  /// 0 while [leaving] still fills the slot, 1 once [alternate] does.
  final Animation<double> swap;

  /// Whether the alternate is wanted at all. Kept separate from [t] because
  /// the controller reaches 0 one frame before the pane can be dropped.
  final bool alternateAlive;

  const _MorphSlot({
    required this.t,
    required this.alternate,
    required this.leaving,
    required this.swap,
    required this.alternateAlive,
  });

  @override
  Widget build(BuildContext context) {
    // Built once per slot build, not per animation frame.
    final pane = leaving == null
        ? alternate
        : _PaneSwap(swap: swap, leaving: leaving!, child: alternate);
    return AnimatedBuilder(
      animation: t,
      builder: (context, _) {
        final v = t.value;
        // End-exact: the value that decides whether the pane is interactive is
        // exactly 1, and the curve's own numeric solve never quite reaches it.
        final into = _eased(
          Curves.easeOutCubic,
          ((v - 0.28) / 0.72).clamp(0.0, 1.0),
        );
        if (!alternateAlive && into <= 0) {
          return const SizedBox.shrink();
        }
        final scale = 0.97 + 0.03 * into;
        final matrix = Matrix4.translationValues(0, 24 * (1 - into), 0)
          ..scaleByDouble(scale, scale, 1, 1);
        return IgnorePointer(
          ignoring: into < 1,
          child: Opacity(
            opacity: into,
            child: Transform(
              alignment: Alignment.center,
              transform: matrix,
              child: pane,
            ),
          ),
        );
      },
    );
  }
}

/// One alternate giving the slot to the other.
///
/// The queue and the words are the same page in different shapes, so moving
/// between them is not a close and a reopen: the slot keeps its size and only
/// its contents change. They slide past each other rather than dissolving in
/// place — the leaving pane drops away while the arriving one rises into the
/// space — because a cross-fade of two panels with different text would read
/// for a moment as one garbled panel.
class _PaneSwap extends StatelessWidget {
  final Animation<double> swap;
  final Widget leaving;
  final Widget child;

  const _PaneSwap({
    required this.swap,
    required this.leaving,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: swap,
      builder: (context, _) {
        final v = swap.value;
        // End-exact, like the slot's: whether the arriving pane is tappable
        // is decided by comparing this against 1.
        final out = _eased(Curves.easeInCubic, v);
        final into = _eased(Curves.easeOutCubic, v);
        return Stack(
          fit: StackFit.expand,
          children: [
            // The pane on its way out stays under the incoming one, so the
            // arrival is never seen through a half-faded predecessor.
            IgnorePointer(
              child: Opacity(
                opacity: 1 - out,
                child: Transform.translate(
                  offset: Offset(0, -20 * out),
                  child: leaving,
                ),
              ),
            ),
            IgnorePointer(
              // Only the pane that stays is tappable, and only once it is
              // fully in place: a half-slid list would scroll under a finger
              // that did not mean to touch it.
              ignoring: into < 1,
              child: Opacity(
                opacity: into,
                child: Transform.translate(
                  offset: Offset(0, 20 * (1 - into)),
                  child: child,
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Wide: cover on the left, everything you can do to the track on the right.
///
/// No panel groups the pair: the page's blurred field already reads as one
/// object, and a card over it would only add a tonal rectangle on top of the
/// artwork it is meant to show.
///
/// Every box that differs between the cover and the words — the frame's width,
/// the cover's side, the row's height, and the controls' hand-off — rides the
/// single [morph] clock directly rather than competing implicit animations, so
/// resizing the window mid-morph updates geometry immediately without letting
/// either column collapse below [_kControlsMinWidth].
///
/// The body is centred in the room the floating corner controls leave, not in
/// the whole window: the controls are not a bar, so the page owns their row,
/// and a column laid out against the window edge put the cover's top corner
/// under the close and view buttons.
class _WidePlayerBody extends StatelessWidget {
  final LibrarySong song;
  final Widget scrubber;
  final Widget alternate;
  final Widget? leaving;
  final Animation<double> swap;
  final Animation<double> morph;
  final Widget? video;
  final double videoAspect;

  const _WidePlayerBody({
    required this.song,
    required this.scrubber,
    required this.alternate,
    required this.leaving,
    required this.swap,
    required this.morph,
    required this.video,
    required this.videoAspect,
  });

  /// Clamps the cover's side so both the cover column and the right-hand
  /// column stay wide enough for the transport when space allows, and never
  /// starve the right column if the window is squeezed.
  static double _clampedCoverSize({
    required double inner,
    required double fraction,
    required double maxHeight,
  }) {
    final target = math.min(inner * fraction, maxHeight);
    final floor = math.min(_kControlsMinWidth, inner / 2);
    final ceiling = math.max(inner - _kControlsMinWidth, inner / 2);
    return target.clamp(floor, math.max(floor, ceiling));
  }

  @override
  Widget build(BuildContext context) {
    // One column shape, reused at both ends of the morph so the handoff is
    // between identical blocks. Its width always follows the artwork: at the
    // cover end the right column is exactly the cover's width, and under the
    // words it sits in the cover's own column, so the title, scrubber and
    // transport all align to the artwork's left and right edges.
    final controls = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _TrackCopy(song: song),
        const SizedBox(height: SolSpace.sm),
        scrubber,
        const SizedBox(height: SolSpace.sm),
        const Transport(showSecondary: true),
      ],
    );
    final leftControlsChild = Padding(
      padding: const EdgeInsets.only(top: SolSpace.xl),
      child: controls,
    );
    final pane = leaving == null
        ? alternate
        : _PaneSwap(swap: swap, leaving: leaving!, child: alternate);

    return LayoutBuilder(
      builder: (context, constraints) {
        // Same linear factor as the compact body: the engine's
        // `scaleFontSize` asserts when the platform's configuration goes
        // stale mid-layout.
        // ignore: deprecated_member_use
        final textScale = MediaQuery.textScalerOf(context).textScaleFactor;
        final availWidth = constraints.maxWidth;
        final availHeight = constraints.maxHeight;

        // The column is exactly one cover wide at both arrangements. Sizing
        // it as a fraction of the frame instead let the scrubber outgrow the
        // square above it, and a progress bar wider than the artwork reads
        // as a separate control rather than as the artwork's own ruler.
        final viewport = math.max(availWidth - SolSpace.xxl * 2, 0.0);
        final coverFrameWidth = math.min(1000.0, viewport);
        final altFrameWidth = math.min(1200.0, viewport);
        final coverInner = math.max(coverFrameWidth - SolSpace.huge, 0.0);
        final altInner = math.max(altFrameWidth - SolSpace.huge, 0.0);

        // The corner controls float over the body rather than taking a row of
        // their own, so the room the body may use starts under them — the
        // same runway the compact page reserves. Measured here rather than
        // added to the scroll's padding so the leftover can be split evenly.
        final topInset = _kTopInset;
        final bodyHeight = math.max(
          availHeight - topInset - _kPageMargin,
          240.0,
        );
        final controlsHeight = textScale * _kBodyTail;
        final maxCoverHeight = math.min(availHeight * 0.56, bodyHeight);

        // The picture earns a wider column than the sleeve: its 16:9 frame is
        // shorter at the same width, so the copy still has the right-hand
        // column and the artwork actually grows when video mode opens.
        final videoWide = video != null;
        final coverSizeAt0 = _clampedCoverSize(
          inner: coverInner,
          fraction: videoWide ? 0.62 : 0.44,
          maxHeight: maxCoverHeight,
        );
        final coverSizeAt1 = _clampedCoverSize(
          inner: altInner,
          fraction: videoWide ? 0.54 : 0.38,
          maxHeight: math.min(
            maxCoverHeight,
            math.max(bodyHeight - controlsHeight - SolSpace.xl, 200.0),
          ),
        );

        // Quantized once per layout pass rather than letting LibraryArtwork's
        // LayoutBuilder mint a new provider on every Hero/morph size bucket.
        final coverPixelSize = LibraryArtwork.quantizedPixelsFor(
          math.max(coverSizeAt0, coverSizeAt1),
          MediaQuery.devicePixelRatioOf(context),
        );
        // A wide video thumbnail keeps its own frame; music stays square. The
        // width is the measured column, and the shorter height leaves the
        // row's remaining space for the copy rather than blank bars.
        final artAspect = video != null
            ? videoAspect
            : song.playing.artAspectRatio ?? 1;
        final coverFrameWidthAt0 = artAspect < 1
            ? coverSizeAt0 * artAspect
            : coverSizeAt0;
        final coverFrameWidthAt1 = artAspect < 1
            ? coverSizeAt1 * artAspect
            : coverSizeAt1;
        final coverFrameHeightAt0 = artAspect > 1
            ? coverSizeAt0 / artAspect
            : coverSizeAt0;
        final coverFrameHeightAt1 = artAspect > 1
            ? coverSizeAt1 / artAspect
            : coverSizeAt1;
        final cover = video != null
            ? video!
            : Center(
                child: AspectRatio(
                  aspectRatio: artAspect,
                  child: _Cover(
                    song: song,
                    size: null,
                    pixelSize: coverPixelSize,
                  ),
                ),
              );

        final coverHeight = math.max(coverFrameHeightAt0, controlsHeight);
        final altHeight = math.max(
          (bodyHeight * 0.94).clamp(420.0, 860.0),
          coverFrameHeightAt1 + SolSpace.xl + controlsHeight,
        );

        return AnimatedBuilder(
          animation: morph,
          builder: (context, _) {
            final t = morph.value;
            final width = lerpDouble(coverFrameWidth, altFrameWidth, t)!;
            final coverSize = lerpDouble(coverSizeAt0, coverSizeAt1, t)!;
            final artFrameWidth = lerpDouble(
              coverFrameWidthAt0,
              coverFrameWidthAt1,
              t,
            )!;
            final artFrameHeight = lerpDouble(
              coverFrameHeightAt0,
              coverFrameHeightAt1,
              t,
            )!;

            // The controls hand off rather than cross-fade in place: they are
            // on the right for the cover and under the artwork for the words,
            // and the second copy fades in as the first lets go on the morph,
            // so there is no value of t at which the page has no transport at
            // all.
            final rightControls =
                1 - _eased(Curves.linear, (t / 0.52).clamp(0.0, 1.0));
            final leftControls = _eased(
              Curves.linear,
              ((t - 0.26) / 0.74).clamp(0.0, 1.0),
            );
            final words = _eased(
              Curves.linear,
              ((t - 0.40) / 0.60).clamp(0.0, 1.0),
            );

            // At the cover end the row is as tall as the artwork (or the
            // controls beside it, because they cannot shrink); under the words
            // it is the pane's height.
            final wordsHeight = math.max(
              lerpDouble(coverHeight, altHeight, t)!,
              artFrameHeight + (SolSpace.xl + controlsHeight) * leftControls,
            );

            // The leftover goes above and below rather than under the block:
            // the body sits in the middle of the room under the corner
            // controls, the way the compact page splits its own slack. A page
            // too short for its content still scrolls; the padding only ever
            // adds room.
            final slack = math.max(bodyHeight - wordsHeight, 0.0);
            return Center(
              child: SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(
                  SolSpace.xxl,
                  topInset + slack / 2,
                  SolSpace.xxl,
                  _kPageMargin + slack / 2,
                ),
                child: SizedBox(
                  width: width,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      SizedBox(
                        width: coverSize,
                        height: wordsHeight,
                        child: Column(
                          // Centred, like the compact page's column: with an
                          // alternate open the row is taller than the cover
                          // and its controls, and a block pinned to the top of
                          // that row drifted up towards the corner controls
                          // while the words ran the height of the window
                          // beside it.
                          mainAxisAlignment: MainAxisAlignment.center,
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            // The frame is the measurement, not a leftover:
                            // its width is exactly the column's width, so the
                            // scrubber under it can never be wider than the
                            // art it rules.
                            Center(
                              child: SizedBox(
                                width: artFrameWidth,
                                height: artFrameHeight,
                                child: cover,
                              ),
                            ),
                            if (leftControls > 0)
                              ClipRect(
                                child: Align(
                                  alignment: Alignment.topCenter,
                                  heightFactor: leftControls,
                                  child: Opacity(
                                    opacity: leftControls,
                                    child: leftControlsChild,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(width: SolSpace.huge),
                      Expanded(
                        child: SizedBox(
                          height: wordsHeight,
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              if (rightControls > 0)
                                IgnorePointer(
                                  ignoring: rightControls < 1,
                                  child: Opacity(
                                    opacity: rightControls,
                                    child: Center(
                                      // The same width as the art at the cover
                                      // end, where the right pane is already
                                      // exactly one cover wide.
                                      child: SizedBox(
                                        width: coverSize,
                                        child: controls,
                                      ),
                                    ),
                                  ),
                                ),
                              if (words > 0)
                                IgnorePointer(
                                  ignoring: words < 1,
                                  child: Opacity(
                                    opacity: words,
                                    child: Transform.translate(
                                      offset: Offset(28 * (1 - words), 0),
                                      child: pane,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }
}

/// The compact page's docked bar: the now-playing capsule, with more on it
/// than the shell's dock carries.
///
/// The shell's dock is a strip under every page, so it holds the thumbnail,
/// the track and the transport and nothing else — a seek bar and two clocks
/// there would cost every page its bottom. Here the bar is the player's own
/// floor instead, so it takes the seek bar as well, and the track row keeps a
/// menu for the few things that are about this track rather than about the
/// page.
///
/// [PillSurface] paints it, the same material the dock uses, so a page that is
/// the dock expanded keeps the dock's language at its floor.
///
/// The sleeve carries the same artwork the hero flies: the bar is on screen
/// at both ends of the morph, so it cannot be a hole waiting for the cover to
/// land in it — the player whose cover is up needs its thumbnail at the floor
/// too. The flight ends exactly on the sleeve's box, at the sleeve's radius,
/// so the landing reads as the cover settling rather than as a second copy
/// appearing beside it.
class _DockBar extends ConsumerWidget {
  final LibrarySong song;
  final Widget scrubber;

  const _DockBar({required this.song, required this.scrubber});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final loading = ref.watch(
      playbackProvider.select((state) => state.preparing),
    );
    final theme = Theme.of(context);
    final playing = song.playing;
    // Same arithmetic the cover's flight lands on, at the same type size.
    // engine's `scaleFontSize` asserts when the platform's scaling
    // configuration goes stale mid-layout.
    // ignore: deprecated_member_use
    final textScale = MediaQuery.textScalerOf(context).textScaleFactor;
    final metrics = _dockMetrics(textScale);

    return Padding(
      // Room under the capsule: on the page's last pixel it reads as the
      // floor of the window rather than as a bar floating above it. Part of
      // the bar's own height, so the slot above it is sized for the gap too.
      padding: const EdgeInsets.only(bottom: _kDockMargin),
      child: PillSurface(
        // The page's own surface, not a bar floating over content that
        // scrolls under it: no margin, and the page's field is what it
        // refracts.
        radius: const BorderRadius.all(Radius.circular(SolRadius.sheet)),
        loading: loading,
        contentPadding: EdgeInsets.fromLTRB(
          _kDockPad,
          _kDockPad,
          SolSpace.md,
          _kDockPad,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              height: metrics.row,
              child: Row(
                children: [
                  // The hero's landing slot: reserved space for the single
                  // persistent `_Cover` that flies here from the cover slot,
                  // avoiding a duplicate artwork painted underneath it.
                  const SizedBox.square(dimension: _kDockSleeve),
                  const SizedBox(width: SolSpace.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        // Same marquee as the cover's headline: the bar's
                        // row is narrower than a long title, and a menu
                        // button at its end leaves no room to clamp it.
                        SizedBox(
                          height: theme.textTheme.bodyMedium!.fontSize! * 1.5,
                          child: _MarqueeTitle(
                            title: playing.title,
                            centered: false,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        // The credits are links here too, so the bar is not a
                        // read-only copy of the page's own row.
                        Wrap(
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            if (playing.artistId != null && !playing.isRadio)
                              _CreditLink(
                                label: playing.artist ?? playing.subtitle,
                                onTap: () => openArtistFromCredit(
                                  context,
                                  sourceId: playing.sourceId,
                                  artistId: playing.artistId,
                                  artistName:
                                      playing.artist ?? playing.subtitle,
                                ),
                              )
                            else
                              _CreditText(
                                label: playing.subtitle,
                                centered: false,
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  // The track's everything else — favourite, playlist, share,
                  // playback info and other versions. The shell's dock has no
                  // room for a menu; this row is the track's own, so it rides
                  // here instead of beside the corner controls.
                  _TrackMoreMenu(),
                ],
              ),
            ),
            const SizedBox(height: SolSpace.xs),
            // The seek bar takes a row of its own: beside the transport it was
            // squeezed into whatever the buttons left, and a ruler that short
            // cannot be dragged accurately. Its clocks scale with the type
            // size, so the row is a fixed height — the sleeve above must not
            // move while they re-render once a second.
            SizedBox(height: metrics.seek, child: scrubber),
            const SizedBox(height: SolSpace.xs),
            // Fixed to the exact height `_dockMetrics` reserves so `_DockBar`'s
            // top edge always lines up with `dockSlot` on every platform and
            // density, keeping the flying `_Cover` centered on the track row.
            SizedBox(
              height: _transportHeight(compact: true),
              child: const Transport(compact: true),
            ),
          ],
        ),
      ),
    );
  }
}

class _Cover extends StatelessWidget {
  final LibrarySong song;

  /// A square sleeve side, used by callers that have one measurement.
  final double? size;

  /// A non-square frame, used while a wide video cover morphs into the dock.
  final double? width;
  final double? height;
  final double radius;
  final int? pixelSize;
  final double shadowOpacity;
  final double shadowBlur;
  final double shadowOffsetY;

  const _Cover({
    required this.song,
    this.size,
    this.width,
    this.height,
    this.radius = SolRadius.xl,
    this.pixelSize,
    this.shadowOpacity = 0.20,
    this.shadowBlur = 40,
    this.shadowOffsetY = 10,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    // One Hero flight for the route transition: the tag is the track itself,
    // so the same artwork flies from wherever it was showing (the dock's
    // thumbnail) into the page.
    // A regular video's thumbnail is 16:9 while a music cover is square.
    // Contain the wide one instead of cropping its sides away; the box keeps
    // its own geometry so the morph and Hero flight are unchanged.
    final wide = ((song.playing.artAspectRatio ?? 1) - 1).abs() > 0.01;
    final artwork = Hero(
      tag: 'player-artwork-${song.sourceId}-${song.playing.id}',
      child: LibraryArtwork(
        sourceId: song.sourceId,
        artId: song.artId,
        radius: radius,
        size: width == null && height == null ? size : null,
        width: width,
        height: height,
        pixelSize: pixelSize,
        fit: wide ? BoxFit.contain : BoxFit.cover,
        fallbackIcon: Symbols.album,
      ),
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        boxShadow: [
          BoxShadow(
            color: colorScheme.shadow.withValues(alpha: shadowOpacity),
            blurRadius: shadowBlur,
            offset: Offset(0, shadowOffsetY),
          ),
        ],
      ),
      child: width != null && height != null
          ? SizedBox(width: width, height: height, child: artwork)
          : size == null
          ? SizedBox.expand(child: artwork)
          : SizedBox.square(dimension: size, child: artwork),
    );
  }
}

/// The sleeve credits under the artwork: what is playing, by whom, from
/// which record — with interactive favourite and more controls on the trailing
/// edge.
///
/// Left-aligned to match the artwork's leading edge, while favourite and more
/// anchor to the artwork's trailing edge, creating a single vertical grid
/// across the cover, track info, scrubber and transport.
class _TrackCopy extends ConsumerWidget {
  final LibrarySong song;

  const _TrackCopy({required this.song});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final playing = song.playing;
    // Both credits lead somewhere when the track carries the id: the artist
    // opens their page, the album its own. No id — a radio track, an
    // unmapped server — stays plain text; guessing a page by name would forge
    // one the source never described.
    final artistRef = (playing.artistId == null || playing.isRadio)
        ? null
        : (sourceId: playing.sourceId, id: playing.artistId!);
    final albumRef = playing.albumId == null
        ? null
        : (sourceId: playing.sourceId, id: playing.albumId!);
    final albumCredit = playing.album;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              _MarqueeTitle(
                // A station's row carries what it is playing, so the page
                // names the track rather than the station it was started
                // from.
                title: playing.title,
                centered: false,
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.3,
                  height: 1.2,
                ),
              ),
              const SizedBox(height: SolSpace.xxs),
              // The credit line: the artist, then the album, each tappable
              // when the track carries its id. Kept to a single row so a long
              // pair of names never pushes the controls down.
              Row(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.start,
                children: [
                  Flexible(
                    child: artistRef != null
                        ? _CreditLink(
                            label: playing.artist ?? playing.subtitle,
                            onTap: () => openArtistFromCredit(
                              context,
                              sourceId: artistRef.sourceId,
                              artistId: artistRef.id,
                              artistName: playing.artist ?? playing.subtitle,
                            ),
                          )
                        : _CreditText(
                            label: playing.subtitle,
                            centered: false,
                          ),
                  ),
                  if (albumCredit != null) ...[
                    const SizedBox(width: 6),
                    const _CreditText(label: '—', centered: false),
                    const SizedBox(width: 6),
                    Flexible(
                      child: albumRef != null
                          ? _CreditLink(
                              label: albumCredit,
                              onTap: () => context.router.push(
                                AlbumDetailRoute(
                                  sourceId: albumRef.sourceId,
                                  albumId: albumRef.id,
                                  albumName: albumCredit,
                                ),
                              ),
                            )
                          : _CreditText(label: albumCredit, centered: false),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
        const SizedBox(width: SolSpace.sm),
        const _FavouriteButton(),
        _TrackMoreMenu(),
      ],
    );
  }
}

/// The track's name, scrolling when it does not fit.
///
/// The headline is the one string on the page that can outgrow its row and
/// cannot be shortened: clamping it to two lines either pushes the controls
/// down or cuts off the name the reader came to see. The marquee runs only
/// when the text is wider than the box it was given, so a short title sits
/// still and centred like ordinary copy.
class _MarqueeTitle extends StatelessWidget {
  final String title;
  final bool centered;
  final TextStyle? style;

  const _MarqueeTitle({
    required this.title,
    required this.centered,
    required this.style,
  });

  @override
  Widget build(BuildContext context) {
    final text = Text(
      title,
      maxLines: 1,
      softWrap: false,
      overflow: TextOverflow.visible,
      textAlign: centered ? TextAlign.center : TextAlign.start,
      style: style,
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        // Measured with the style the text actually draws in, so the two
        // cannot disagree about whether the row overflows.
        final painter = TextPainter(
          text: TextSpan(text: title, style: style),
          maxLines: 1,
          textDirection: Directionality.of(context),
        )..layout();
        final overflows = painter.width > constraints.maxWidth;
        painter.dispose();
        if (!overflows) return centered ? Center(child: text) : text;
        // The mask is alpha only — `dstOut` erases by the mask's own alpha —
        // so the headline's colour and any emphasis survive untouched, and
        // the fade itself never paints a pixel of its own.
        const fade = Color(0xFF000000);
        const clear = Color(0x00000000);
        return ShaderMask(
          blendMode: BlendMode.dstOut,
          shaderCallback: (bounds) {
            // A third of the box on each side, clamped so a narrow row keeps
            // a middle wide enough to read through the fade.
            final span = math.max(bounds.width, 1.0);
            final edge = math.min(bounds.width / 3, 24.0) / span;
            return LinearGradient(
              begin: Alignment.centerLeft,
              end: Alignment.centerRight,
              colors: const [fade, clear, clear, fade],
              stops: [0, edge, 1 - edge, 1],
            ).createShader(bounds);
          },
          child: Marqueer(
            key: ValueKey(title),
            // Left to right is the reading direction, and a title that
            // starts off screen is a title nobody reads from the beginning.
            direction: MarqueerDirection.ltr,
            // Slow enough to read: this is the page's headline, not a ticker
            // across the bottom of a broadcast.
            pps: 40,
            // One pass and then rest at the end. A headline that loops
            // forever makes a page at rest look busy.
            infinity: false,
            edgeDuration: const Duration(seconds: 2),
            // A horizontal viewport expands across its own axis, and the
            // row's height is not bounded: the marquee measures the title's
            // line instead of claiming the whole column.
            intrinsicCrossAxisSize: true,
            child: text,
          ),
        );
      },
    );
  }
}

/// One quiet credit on the copy's second line.
class _CreditText extends StatelessWidget {
  final String label;
  final bool centered;

  const _CreditText({required this.label, required this.centered});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Text(
      label,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      textAlign: centered ? TextAlign.center : TextAlign.start,
      style: Theme.of(context).textTheme.bodyMedium
          ?.copyWith(color: colorScheme.onSurfaceVariant),
    );
  }
}

/// A credit that leads somewhere: the artist's page, or the album's.
///
/// A quiet link: the name keeps the credit line's own colour and only the
/// cursor and the ripple say it is tappable, because on this page nine words
/// out of ten are not links and one that shouts would be noise.
class _CreditLink extends StatelessWidget {
  final String label;
  final VoidCallback onTap;

  const _CreditLink({required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: onTap,
        child: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.bodyMedium
              ?.copyWith(color: colorScheme.onSurfaceVariant),
        ),
      ),
    );
  }
}

/// The more button at the track copy's trailing edge, and its menu.
///
/// A [MenuAnchor] rather than a sheet: the actions are few and read as a
/// continuation of the copy they act on, so the menu opens from the button
/// that named them. The sheet items — playback info, other versions — anchor
/// to the same button, so on iPad they land beside what was tapped rather
/// than at the window edge.
class _TrackMoreMenu extends ConsumerWidget {
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final song = ref.watch(playbackProvider.select((state) => state.current));
    if (song == null) return const SizedBox.shrink();

    return MenuAnchor(
      animated: true,
      builder: (context, controller, child) => IconButton(
        tooltip: 'playerMore'.tr(),
        // Smaller than a toolbar button: it rides beside the title rather
        // than standing in a row of its own, and its tap target keeps the
        // standard 48 box while the glyph and the hover ink stay compact.
        visualDensity: VisualDensity.compact,
        iconSize: 20,
        constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
        padding: EdgeInsets.zero,
        onPressed: () =>
            controller.isOpen ? controller.close() : controller.open(),
        icon: const Icon(Symbols.more_horiz_rounded),
      ),
      menuChildren: [
        // The credits, as navigation. In the menu rather than on the copy:
        // they are two of nine words that are links, and on the page one that
        // shouts would be noise — here a menu item is allowed to say where it
        // goes. Disabled when the track carries no id: a radio track or an
        // unmapped server has no page to go to, and guessing one by name
        // would forge a page the source never described.
        MenuItemButton(
          leadingIcon: const Icon(Symbols.person_rounded),
          // The gate reads the track on the air, not the row: a station's
          // folded track carries the store's artist id, so its artist page
          // opens like any other track's.
          onPressed: song.playing.artistId == null || song.playing.isRadio
              ? null
              : () => openArtistFromCredit(
                  context,
                  sourceId: song.sourceId,
                  artistId: song.playing.artistId,
                  artistName: song.playing.artist ?? song.playing.subtitle,
                ),
          child: Text('playerGoToArtist'.tr()),
        ),
        MenuItemButton(
          leadingIcon: const Icon(Symbols.album_rounded),
          onPressed: song.playing.albumId == null || song.playing.isRadio
              ? null
              : () => context.router.push(
                  AlbumDetailRoute(
                    sourceId: song.sourceId,
                    albumId: song.playing.albumId!,
                    albumName: song.playing.album,
                  ),
                ),
          child: Text('playerGoToAlbum'.tr()),
        ),
        MenuItemButton(
          leadingIcon: const Icon(Symbols.info_rounded),
          onPressed: () => PlaybackInfoSheet.show(context, song),
          child: Text('playerPlaybackInfo'.tr()),
        ),
        MenuItemButton(
          leadingIcon: const Icon(Symbols.content_copy_rounded),
          onPressed: song.isRadio
              ? null
              : () => TrackVersionsPanel.show(context, song),
          child: Text('versionsTitle'.tr()),
        ),
        TrackDownloadMenuItem(song: song, hostContext: context),
        const Divider(height: 1),
        _SleepTimerMenuItem(hostContext: context),
        _SongActionsMenuItems(hostContext: context),
      ],
    );
  }
}

/// Arms and retires the sleep timer, as a menu item: the pick when nothing is
/// armed, the countdown — a tap cancels it — when one is.
class _SleepTimerMenuItem extends ConsumerWidget {
  /// The context of the widget hosting the menu, as [_SongActionsMenuItems]
  /// takes it: the item's own element is deactivated the frame the menu
  /// closes, and the pick sheet has to outlive that.
  final BuildContext hostContext;

  const _SleepTimerMenuItem({required this.hostContext});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final timer = ref.watch(sleepTimerProvider);
    final notifier = ref.read(sleepTimerProvider.notifier);
    if (timer == null) {
      return MenuItemButton(
        leadingIcon: const Icon(Symbols.bedtime_rounded),
        onPressed: () => _SleepTimerSheet.show(hostContext),
        child: Text('playerSleepTimer'.tr()),
      );
    }
    // A minute still counts in its first second: the label never reads zero
    // while the fade is under way.
    final minutes = (timer.remaining.inSeconds / 60).ceil().clamp(1, 600);
    return MenuItemButton(
      leadingIcon: const Icon(Symbols.bedtime_rounded),
      onPressed: () => notifier.cancel(),
      child: Text('playerSleepTimerRemaining'.plural(minutes)),
    );
  }
}

/// The preset durations the sleep timer offers, in minutes.
const _kSleepTimerChoices = [15, 30, 45, 60, 90];

/// Upper bound for a custom sleep timer duration, in minutes (10 hours).
const int _kSleepTimerMaxMinutes = 600;

/// Window after the first tap on the sleep-timer dock during which a second
/// tap cancels the timer.
const _kSleepCancelConfirmWindow = Duration(seconds: 3);

/// Formats the sleep timer's remaining countdown as `MM:SS` (or `H:MM:SS` once
/// an hour or more remains).
String _formatSleepRemaining(Duration remaining) {
  final totalSeconds = remaining.inSeconds.clamp(0, 86400);
  final hours = totalSeconds ~/ 3600;
  final minutes = (totalSeconds % 3600) ~/ 60;
  final seconds = totalSeconds % 60;
  final mm = minutes.toString().padLeft(2, '0');
  final ss = seconds.toString().padLeft(2, '0');
  return hours > 0 ? '$hours:$mm:$ss' : '$mm:$ss';
}

/// Floating bottom-edge pill shown on the player while a sleep timer is armed.
///
/// Mirrors the volume HUD's inverted pill, seated closer to the bottom edge so
/// it stays clear of the transport and the volume overlay. Tap once to arm
/// cancellation, and tap again within [_kSleepCancelConfirmWindow] to cancel.
class _SleepTimerDock extends ConsumerStatefulWidget {
  const _SleepTimerDock();

  @override
  ConsumerState<_SleepTimerDock> createState() => _SleepTimerDockState();
}

class _SleepTimerDockState extends ConsumerState<_SleepTimerDock> {
  bool _confirmCancel = false;
  Timer? _confirmTimer;

  @override
  void dispose() {
    _confirmTimer?.cancel();
    super.dispose();
  }

  void _resetConfirm() {
    _confirmTimer?.cancel();
    _confirmTimer = null;
    if (_confirmCancel && mounted) {
      setState(() => _confirmCancel = false);
    } else {
      _confirmCancel = false;
    }
  }

  void _onTap() {
    if (_confirmCancel) {
      _resetConfirm();
      unawaited(ref.read(sleepTimerProvider.notifier).cancel());
      return;
    }
    _confirmTimer?.cancel();
    setState(() => _confirmCancel = true);
    _confirmTimer = Timer(_kSleepCancelConfirmWindow, () {
      if (!mounted) return;
      setState(() => _confirmCancel = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<SleepTimerState?>(sleepTimerProvider, (_, next) {
      if (next == null) _resetConfirm();
    });

    final timer = ref.watch(sleepTimerProvider);
    final reduceMotion =
        MediaQuery.maybeOf(context)?.disableAnimations ?? false;

    return AnimatedSwitcher(
      duration: reduceMotion
          ? Duration.zero
          : const Duration(milliseconds: 180),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      transitionBuilder: (child, animation) => FadeTransition(
        opacity: animation,
        child: SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(0, 0.35),
            end: Offset.zero,
          ).animate(animation),
          child: child,
        ),
      ),
      child: timer == null
          ? const SizedBox.shrink()
          : Center(
              key: const ValueKey('sleep-timer-dock'),
              child: _buildPill(context, timer, reduceMotion),
            ),
    );
  }

  Widget _buildPill(
    BuildContext context,
    SleepTimerState timer,
    bool reduceMotion,
  ) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final foreground = scheme.onInverseSurface;
    final countdown = _formatSleepRemaining(timer.remaining);

    return Semantics(
      container: true,
      button: true,
      label: _confirmCancel
          ? 'playerSleepTimerTapAgain'.tr()
          : 'playerSleepTimerDockLabel'.tr(args: [countdown]),
      child: Material(
        color: scheme.inverseSurface,
        elevation: 3,
        shadowColor: scheme.shadow.withValues(alpha: 0.24),
        borderRadius: SolRadius.pillRadius,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: _onTap,
          borderRadius: SolRadius.pillRadius,
          splashColor: foreground.withValues(alpha: 0.12),
          highlightColor: foreground.withValues(alpha: 0.08),
          child: AnimatedSize(
            duration: reduceMotion
                ? Duration.zero
                : const Duration(milliseconds: 180),
            curve: Curves.easeOutCubic,
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: SolSpace.lg,
                vertical: SolSpace.sm,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    _confirmCancel
                        ? Symbols.close_rounded
                        : Symbols.bedtime_rounded,
                    size: 18,
                    color: foreground,
                  ),
                  const SizedBox(width: SolSpace.sm),
                  Text(
                    _confirmCancel
                        ? 'playerSleepTimerTapAgain'.tr()
                        : countdown,
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: foreground,
                      fontWeight: FontWeight.w600,
                      fontFeatures: _confirmCancel
                          ? null
                          : const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

Future<int?> _askCustomSleepMinutes(
  BuildContext context, {
  int? initialMinutes,
}) async {
  var typed = initialMinutes?.toString() ?? '';
  int? parse(String raw) {
    final value = int.tryParse(raw.trim());
    if (value == null || value < 1 || value > _kSleepTimerMaxMinutes) {
      return null;
    }
    return value;
  }

  return showDialog<int>(
    context: context,
    builder: (dialogContext) => StatefulBuilder(
      builder: (dialogContext, setDialogState) {
        final parsed = parse(typed);
        return AlertDialog(
          title: Text('playerSleepTimerCustom'.tr()),
          content: TextFormField(
            initialValue: typed,
            autofocus: true,
            keyboardType: TextInputType.number,
            textInputAction: TextInputAction.done,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            decoration: InputDecoration(
              labelText: 'playerSleepTimerCustomHint'.tr(),
            ),
            onChanged: (value) => setDialogState(() => typed = value),
            onFieldSubmitted: (value) {
              final result = parse(value);
              if (result != null) Navigator.of(dialogContext).pop(result);
            },
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: Text('commonCancel'.tr()),
            ),
            FilledButton(
              onPressed: parsed == null
                  ? null
                  : () => Navigator.of(dialogContext).pop(parsed),
              child: Text('playerSleepTimerConfirm'.tr()),
            ),
          ],
        );
      },
    ),
  );
}

class _SleepTimerSheet extends ConsumerWidget {
  const _SleepTimerSheet();

  static void show(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (_) => const _SleepTimerSheet(),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final timer = ref.watch(sleepTimerProvider);
    final notifier = ref.read(sleepTimerProvider.notifier);
    final isCustomActive =
        timer != null && !_kSleepTimerChoices.contains(timer.minutes);
    return SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                'playerSleepTimer'.tr(),
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
          ),
          for (final minutes in _kSleepTimerChoices)
            ListTile(
              leading: const Icon(Symbols.bedtime_rounded),
              title: Text('playerSleepTimerMinutes'.plural(minutes)),
              trailing: timer?.minutes == minutes
                  ? const Icon(Symbols.check_rounded)
                  : null,
              onTap: () {
                Navigator.of(context).pop();
                notifier.start(minutes);
              },
            ),
          ListTile(
            leading: const Icon(Symbols.schedule_rounded),
            title: Text('playerSleepTimerCustom'.tr()),
            subtitle: isCustomActive
                ? Text('playerSleepTimerMinutes'.plural(timer.minutes))
                : null,
            trailing: isCustomActive ? const Icon(Symbols.check_rounded) : null,
            onTap: () async {
              final minutes = await _askCustomSleepMinutes(
                context,
                initialMinutes: isCustomActive ? timer.minutes : null,
              );
              if (minutes == null) return;
              if (context.mounted) Navigator.of(context).pop();
              await notifier.start(minutes);
            },
          ),
          if (timer != null)
            ListTile(
              leading: const Icon(Symbols.close_rounded),
              title: Text('playerSleepTimerOff'.tr()),
              onTap: () {
                Navigator.of(context).pop();
                notifier.cancel();
              },
            ),
          const SizedBox(height: 16),
        ],
      ),
    );
  }
}

/// The track's own writes — favourite, playlist, share — as menu items.
///
/// The same capabilities the action bar drew, asked again here so the menu
/// offers only what the playing source can actually do.
///
/// Watches come through [ref] while the menu is open; the writes go through
/// the host context instead, because the item's own element is deactivated
/// the frame the menu closes and its ref is dead before the handler runs.
class _SongActionsMenuItems extends ConsumerWidget {
  /// The context of the widget hosting the menu — the more button, which
  /// stays mounted across the close — not a menu item's.
  final BuildContext hostContext;

  const _SongActionsMenuItems({required this.hostContext});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final song = ref.watch(playbackProvider.select((state) => state.current));
    if (song == null) return const SizedBox.shrink();
    // The menu item and the prefix heart both read the same provider, so a
    // write through either one turns both surfaces together.
    final favourited = ref.watch(
      solarFavouriteStateProvider(song).select((value) => value.value ?? false),
    );
    final source = ref.watch(
      librarySourceByIdProvider.select((sources) => sources[song.sourceId]),
    );
    final actions = SongActions(
      source is RatedSource ? source : null,
      source is ExtendableSource ? source : null,
      song,
    );
    if (!actions.canFavourite && !actions.canAddToPlaylist) {
      return const SizedBox.shrink();
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (actions.canFavourite)
          MenuItemButton(
            leadingIcon: Icon(
              Symbols.favorite_rounded,
              fill: favourited ? 1 : null,
            ),
            onPressed: () =>
                SongActionsRunner.toggleFavourite(hostContext, actions),
            child: Text(
              favourited ? 'playerFavourited'.tr() : 'playerFavourite'.tr(),
            ),
          ),
        if (actions.canAddToPlaylist)
          MenuItemButton(
            leadingIcon: const Icon(Symbols.playlist_add_rounded),
            onPressed: () =>
                SongActionsRunner.pickPlaylist(hostContext, actions),
            child: Text('playerAddToPlaylist'.tr()),
          ),
        // Always offered, session or not: without an account the runner says
        // so in a snackbar rather than the item vanishing from the menu — a
        // reader looking for Share should find the entry, not guess why the
        // menu is shorter today.
        MenuItemButton(
          leadingIcon: const Icon(Symbols.ios_share_rounded),
          onPressed: () => SongActionsRunner.share(hostContext, song),
          child: Text('playerShare'.tr()),
        ),
      ],
    );
  }
}

/// Interactive favourite button at the trailing edge of the track copy, beside
/// the more menu. Hidden only when the playing source does not support
/// favouriting.
class _FavouriteButton extends ConsumerWidget {
  const _FavouriteButton();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final song = ref.watch(playbackProvider.select((state) => state.current));
    if (song == null) return const SizedBox.shrink();
    final source = ref.watch(
      librarySourceByIdProvider.select((sources) => sources[song.sourceId]),
    );
    final actions = SongActions(
      source is RatedSource ? source : null,
      source is ExtendableSource ? source : null,
      song,
    );
    if (!actions.canFavourite) return const SizedBox.shrink();
    final favourited = ref.watch(
      solarFavouriteStateProvider(song).select((value) => value.value ?? false),
    );
    final colorScheme = Theme.of(context).colorScheme;

    return IconButton(
      tooltip: favourited ? 'playerFavourited'.tr() : 'playerFavourite'.tr(),
      visualDensity: VisualDensity.compact,
      iconSize: 20,
      constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
      padding: EdgeInsets.zero,
      onPressed: () => SongActionsRunner.toggleFavourite(context, actions),
      icon: Icon(
        Symbols.favorite_rounded,
        color: favourited ? colorScheme.error : colorScheme.onSurfaceVariant,
        fill: favourited ? 1 : 0,
      ),
    );
  }
}

/// Tonal capsule in the wide player's bottom-right corner for switching
/// between lyrics and queue without cluttering the top corner bar.
class _ViewSwitcherPill extends StatelessWidget {
  final _PlayerView view;
  final ValueChanged<_PlayerView> onSelect;

  const _ViewSwitcherPill({required this.view, required this.onSelect});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final lyricsSelected = view == _PlayerView.lyrics;
    final queueSelected = view == _PlayerView.queue;

    Widget button({
      required String tooltip,
      required bool selected,
      required VoidCallback onPressed,
      required IconData icon,
    }) {
      return IconButton(
        tooltip: tooltip,
        isSelected: selected,
        visualDensity: VisualDensity.compact,
        iconSize: 20,
        style: IconButton.styleFrom(
          backgroundColor: selected
              ? colorScheme.secondaryContainer
              : Colors.transparent,
          foregroundColor: selected
              ? colorScheme.onSecondaryContainer
              : colorScheme.onSurfaceVariant,
          shape: const CircleBorder(),
        ),
        onPressed: onPressed,
        icon: Icon(icon),
      );
    }

    return PillSurface(
      radius: SolRadius.pillRadius,
      contentPadding: const EdgeInsets.all(SolSpace.xs),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          button(
            tooltip: lyricsSelected
                ? 'playerLyricsHide'.tr()
                : 'playerLyricsShow'.tr(),
            selected: lyricsSelected,
            onPressed: () => onSelect(_PlayerView.lyrics),
            icon: Symbols.lyrics_rounded,
          ),
          const SizedBox(width: SolSpace.xxs),
          button(
            tooltip: queueSelected
                ? 'playerQueueHide'.tr()
                : 'playerQueueShow'.tr(),
            selected: queueSelected,
            onPressed: () => onSelect(_PlayerView.queue),
            icon: Symbols.queue_music_rounded,
          ),
        ],
      ),
    );
  }
}

/// Stands where the scrubber would be for a station: there is no position to
/// drag, only the fact that the run has no end.
class _LiveBadge extends StatelessWidget {
  const _LiveBadge();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Icon(
          Symbols.podcasts_rounded,
          size: 16,
          color: theme.colorScheme.onSurfaceVariant,
        ),
        const SizedBox(width: SolSpace.sm),
        Text(
          'playerRadio'.tr(),
          style: theme.textTheme.labelMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
            letterSpacing: 0.8,
          ),
        ),
      ],
    );
  }
}
