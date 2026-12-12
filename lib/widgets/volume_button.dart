import 'dart:async';
import 'dart:math' as math;

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/gestures.dart';
import 'package:groovy_box/core/app.dart';
import 'package:groovy_box/core/pill_surface.dart';
import 'package:groovy_box/core/theme.dart';
import 'package:groovy_box/player/player.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

/// Width of the popup panel, and the height it claims before it is laid out.
///
/// The panel is a fixed vertical fader: the number, the rail, the glyph. Its
/// size is known up front because the choice of opening up or down has to be
/// made in the same pass that positions it.
const double _kPanelWidth = 64;
const double _kPanelHeight = 212;

/// Length of the rail itself, clear of the number above and the glyph below.
const double _kRailLength = 128;

/// The glyph a level deserves: silent, quiet, or full.
///
/// One function for the button and the keyboard's own readout, so a nudged
/// level and the hand on the slider never disagree about what they show.
IconData symbolForVolume(double volume) {
  if (volume <= 0) return Symbols.volume_off_rounded;
  if (volume < 45) return Symbols.volume_down_rounded;
  return Symbols.volume_up_rounded;
}

/// The window's volume, as a button that opens into a vertical fader.
///
/// At rest it is one icon in a row of controls. Hovering it (or tapping it on
/// a touch screen) raises a fader above it; the panel stays while the pointer
/// is on either the button or the panel, and a tap elsewhere puts it away.
/// The wheel over the button is the fast path: one notch is one 5% step,
/// claimed so the page underneath does not scroll instead.
///
/// Hidden while the system player owns the level: MusicKit exposes no volume
/// API, so a fader that moved without changing anything would lie. The button
/// leaves the row entirely rather than sitting there greyed out.
///
/// Watches only the level it draws, so a track's position tick does not
/// repaint it, and a drag does not repaint the page around it.
class VolumeButton extends ConsumerStatefulWidget {
  /// The docked row's tighter geometry: a smaller glyph and a compact tap
  /// target, because the capsule already carries other controls.
  final bool compact;

  const VolumeButton({super.key, this.compact = false});

  @override
  ConsumerState<VolumeButton> createState() => _VolumeButtonState();
}

class _VolumeButtonState extends ConsumerState<VolumeButton>
    with SingleTickerProviderStateMixin {
  /// The fader, shown in the nearest overlay so it can rise above the dock
  /// instead of being clipped by the capsule's own row.
  final _portal = OverlayPortalController(debugLabel: 'volume');

  /// The fader's rise and fall. The overlay child stays mounted until the
  /// reverse finishes, so closing is a fade back into the button rather than
  /// a cut.
  late final AnimationController _panel = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 180),
    reverseDuration: const Duration(milliseconds: 140),
  );

  late final CurvedAnimation _panelCurve = CurvedAnimation(
    parent: _panel,
    curve: Curves.easeOutCubic,
    reverseCurve: Curves.easeInCubic,
  );

  late final Animation<double> _panelScale = Tween<double>(
    begin: 0.94,
    end: 1,
  ).animate(_panelCurve);

  /// Whether the pointer is on the button or its panel. Drives the popup for
  /// a mouse; a touch screen never sends enter, so it stays false there.
  bool _hovering = false;

  /// Whether the panel was asked to stay by a tap. A pinned panel survives
  /// the pointer leaving, which is what makes the touch gesture work.
  bool _pinned = false;

  /// A grace period after the pointer leaves: moving from the button into the
  /// panel crosses a narrow gap, and an instant close would make the fader
  /// impossible to reach.
  Timer? _hoverClose;

  /// Writes the level once the last step has passed, so a held wheel or a
  /// drag is one prefs write rather than dozens.
  Timer? _saveTimer;
  double? _pendingSave;

  bool get _showing => _hovering || _pinned;

  bool get _locked => ref.read(playbackProvider).volumeIsSystemControlled;

  @override
  void initState() {
    super.initState();
    // The overlay outlives the gesture that opened it: it is removed only
    // once the closing animation has finished.
    _panel.addStatusListener(_onPanelStatus);
  }

  @override
  void dispose() {
    _hoverClose?.cancel();
    _saveTimer?.cancel();
    _panelCurve.dispose();
    _panel.dispose();
    super.dispose();
  }

  void _onPanelStatus(AnimationStatus status) {
    if (status != AnimationStatus.dismissed) return;
    // The button may have left the tree while the fader was closing (the
    // system player took the level); the portal is already gone with it.
    if (_portal.isShowing) _portal.hide();
  }

  void _syncVisibility() {
    if (_showing) {
      if (!_portal.isShowing) _portal.show();
      if (MediaQuery.disableAnimationsOf(context)) {
        _panel.value = 1;
      } else {
        _panel.forward();
      }
      return;
    }
    if (MediaQuery.disableAnimationsOf(context)) {
      _panel.value = 0;
      if (_portal.isShowing) _portal.hide();
      return;
    }
    _panel.reverse();
  }

  void _setHovering(bool hovering) {
    _hoverClose?.cancel();
    if (_locked || hovering == _hovering) return;
    setState(() => _hovering = hovering);
    _syncVisibility();
  }

  void _scheduleHoverClose() {
    _hoverClose?.cancel();
    _hoverClose = Timer(const Duration(milliseconds: 160), () {
      if (mounted) _setHovering(false);
    });
  }

  void _togglePinned() {
    if (_locked) return;
    setState(() => _pinned = !_pinned);
    _syncVisibility();
  }

  void _close() {
    if (!_showing) return;
    setState(() {
      _pinned = false;
      _hovering = false;
    });
    _syncVisibility();
  }

  void _setLevel(double volume) {
    final next = volume.clamp(0.0, 100.0);
    ref.read(playbackProvider.notifier).setVolume(next);
    _pendingSave = next;
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 400), () {
      if (!mounted) return;
      final value = _pendingSave;
      if (value != null) saveVolume(ref, value);
    });
  }

  void _commitLevel(double volume) {
    _saveTimer?.cancel();
    _pendingSave = null;
    saveVolume(ref, volume.clamp(0.0, 100.0));
  }

  /// One wheel notch is one 5% step.
  ///
  /// Claimed through the pointer signal resolver rather than merely observed:
  /// an unclaimed vertical scroll would also move the page or the queue
  /// behind the dock.
  void _onPointerSignal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent) return;
    if (_locked) return;
    final dy = event.scrollDelta.dy;
    if (dy == 0) return;
    GestureBinding.instance.pointerSignalResolver.register(event, (_) {
      _setLevel(ref.read(playbackProvider).volume + (dy < 0 ? 5 : -5));
    });
  }

  @override
  Widget build(BuildContext context) {
    final volume = ref.watch(playbackProvider.select((state) => state.volume));
    final system = ref.watch(
      playbackProvider.select((state) => state.volumeIsSystemControlled),
    );
    // The track can change under an open fader: once the system player owns
    // the level, the panel has nothing truthful to move. Take it down before
    // the button itself leaves, and park the animation so the next track's
    // fader starts from the button again.
    ref.listen(
      playbackProvider.select((state) => state.volumeIsSystemControlled),
      (_, next) {
        if (!next) return;
        _close();
        _panel.stop();
        _panel.value = 0;
      },
    );

    // The native MusicKit SDKs have no volume API: a control that is still
    // there but does nothing is worse than no control at all, so the row
    // closes up around the missing button. MusicKit JS sources report false
    // here, so the fader stays.
    if (system) return const SizedBox.shrink();

    final anchor = Listener(
      onPointerSignal: _onPointerSignal,
      child: TapRegion(
        // The button and the panel share one region, so a pointer on either
        // is inside the gesture and only a tap elsewhere counts as outside.
        groupId: this,
        onTapOutside: (_) => _close(),
        child: MouseRegion(
          onEnter: (_) => _setHovering(true),
          onExit: (_) => _scheduleHoverClose(),
          child: IconButton(
            tooltip: 'playerVolume'.tr(),
            visualDensity: widget.compact ? VisualDensity.compact : null,
            iconSize: widget.compact ? 20 : 24,
            onPressed: _togglePinned,
            icon: Icon(symbolForVolume(volume)),
          ),
        ),
      ),
    );

    return OverlayPortal.overlayChildLayoutBuilder(
      controller: _portal,
      overlayChildBuilder: (context, info) {
        final rect = MatrixUtils.transformRect(
          info.childPaintTransform,
          Offset.zero & info.childSize,
        );
        final left = (rect.center.dx - _kPanelWidth / 2)
            .clamp(
              8.0,
              math.max(8.0, info.overlaySize.width - _kPanelWidth - 8),
            )
            .toDouble();
        // A control near the top of the page — the corner rows — has a fader's
        // height below it; one on the floor opens up into the page. The panel
        // is measured here rather than guessed, so it never covers the button
        // it belongs to.
        final opensUp = rect.top >= _kPanelHeight + 8;

        return Positioned(
          left: left,
          top: opensUp ? null : rect.bottom + 8,
          bottom: opensUp ? info.overlaySize.height - rect.top + 8 : null,
          child: IgnorePointer(
            // A closing fader is on its way out: the button and a fresh
            // hover decide what happens next, not a panel halfway gone.
            ignoring: !_showing,
            child: FadeTransition(
              opacity: _panelCurve,
              child: ScaleTransition(
                // The panel grows out of the edge nearest the button, so
                // the motion points back to the control that raised it.
                alignment: opensUp
                    ? Alignment.bottomCenter
                    : Alignment.topCenter,
                scale: _panelScale,
                child: _VolumePanel(
                  groupId: this,
                  onHover: _setHovering,
                  onClose: _close,
                  onChanged: _setLevel,
                  onChangeEnd: _commitLevel,
                ),
              ),
            ),
          ),
        );
      },
      child: anchor,
    );
  }
}

/// The fader the button opens into: the level, its rail, and the glyph.
///
/// Vertical on purpose: it is the shape a volume control has beside a
/// transport, and a horizontal slider in a popup over a docked capsule read as
/// a second seek bar.
class _VolumePanel extends ConsumerWidget {
  final Object groupId;
  final ValueChanged<bool> onHover;
  final VoidCallback onClose;
  final ValueChanged<double> onChanged;
  final ValueChanged<double> onChangeEnd;

  const _VolumePanel({
    required this.groupId,
    required this.onHover,
    required this.onClose,
    required this.onChanged,
    required this.onChangeEnd,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final volume = ref.watch(playbackProvider.select((state) => state.volume));

    return TapRegion(
      groupId: groupId,
      onTapOutside: (_) => onClose(),
      child: MouseRegion(
        onEnter: (_) => onHover(true),
        onExit: (_) => onHover(false),
        child: PillSurface(
          radius: BorderRadius.circular(SolRadius.lg),
          contentPadding: const EdgeInsets.symmetric(
            horizontal: SolSpace.xs,
            vertical: SolSpace.md,
          ),
          child: SizedBox(
            width: _kPanelWidth,
            height: _kPanelHeight - SolSpace.md * 2,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Watches the level itself, so the number moves with the
                // thumb rather than after the drag has been released.
                Text(
                  '${volume.round()}%',
                  style: theme.textTheme.labelMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: SolSpace.sm),
                // A quarter turn anticlockwise puts the slider's minimum at
                // the bottom: the rail is a fader, not a ruler read sideways.
                SizedBox(
                  height: _kRailLength,
                  width: 40,
                  child: RotatedBox(
                    quarterTurns: 3,
                    child: Slider(
                      value: volume.clamp(0, 100),
                      max: 100,
                      padding: const EdgeInsets.symmetric(
                        horizontal: SolSpace.sm,
                      ),
                      onChanged: onChanged,
                      onChangeEnd: onChangeEnd,
                    ),
                  ),
                ),
                const SizedBox(height: SolSpace.sm),
                Icon(
                  symbolForVolume(volume),
                  size: 20,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
