import 'dart:async';
import 'dart:math' as math;

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/gestures.dart';
import 'package:groovy_box/core/app.dart';
import 'package:groovy_box/core/glass.dart';
import 'package:groovy_box/core/theme.dart';
import 'package:groovy_box/player/player.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

/// The glyph a level deserves: silent, quiet, or full.
///
/// One function for the button and the keyboard's own readout, so a nudged
/// level and the hand on the slider never disagree about what they show.
IconData symbolForVolume(double volume) {
  if (volume <= 0) return Symbols.volume_off_rounded;
  if (volume < 45) return Symbols.volume_down_rounded;
  return Symbols.volume_up_rounded;
}

/// The window's volume, as a button that opens into a slider.
///
/// At rest it is one icon in a row of controls. Hovering it (or tapping it on
/// a touch screen) raises a small slider beside it; the panel stays while the
/// pointer is on either the button or the panel, and a tap elsewhere puts it
/// away. The wheel over the button is the fast path: one notch is one 5%
/// step, claimed so the page underneath does not scroll instead.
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

class _VolumeButtonState extends ConsumerState<VolumeButton> {
  /// The slider panel, shown in the nearest overlay so it can rise above the
  /// dock instead of being clipped by the capsule's own row.
  final _portal = OverlayPortalController(debugLabel: 'volume');

  /// Whether the pointer is on the button or its panel. Drives the popup for
  /// a mouse; a touch screen never sends enter, so it stays false there.
  bool _hovering = false;

  /// Whether the panel was asked to stay by a tap. A pinned panel survives
  /// the pointer leaving, which is what makes the touch gesture work.
  bool _pinned = false;

  /// A grace period after the pointer leaves: moving from the button into the
  /// panel crosses a narrow gap, and an instant close would make the slider
  /// impossible to reach.
  Timer? _hoverClose;

  /// Writes the level once the last step has passed, so a held wheel or a
  /// drag is one prefs write rather than dozens.
  Timer? _saveTimer;
  double? _pendingSave;

  bool get _showing => _hovering || _pinned;

  @override
  void dispose() {
    _hoverClose?.cancel();
    _saveTimer?.cancel();
    super.dispose();
  }

  void _syncVisibility() {
    if (_showing) {
      _portal.show();
    } else {
      _portal.hide();
    }
  }

  void _setHovering(bool hovering) {
    _hoverClose?.cancel();
    if (hovering == _hovering) return;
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
    setState(() => _pinned = !_pinned);
    _syncVisibility();
  }

  void _close() {
    if (!_showing) return;
    setState(() {
      _pinned = false;
      _hovering = false;
    });
    _portal.hide();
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
    if (ref.read(playbackProvider).volumeIsSystemControlled) return;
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
            tooltip: system
                ? 'playerVolumeSystemHint'.tr()
                : 'playerVolume'.tr(),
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
        final panelWidth = math.min(264.0, info.overlaySize.width - 16);
        final left = (rect.center.dx - panelWidth / 2)
            .clamp(8.0, math.max(8.0, info.overlaySize.width - panelWidth - 8))
            .toDouble();
        // Anchored to the button's edge rather than to a guessed panel
        // height, so the panel's own size decides how far it reaches: a
        // reserved height that came up short would leave a gap the pointer
        // could not cross. A control near the top of the page opens
        // downwards; one on the floor opens up into the page.
        final opensUp = rect.top > info.overlaySize.height * 0.45;

        return Positioned(
          left: left,
          top: opensUp ? null : rect.bottom + 8,
          bottom: opensUp ? info.overlaySize.height - rect.top + 8 : null,
          child: _VolumePanel(
            groupId: this,
            width: panelWidth,
            onHover: _setHovering,
            onClose: _close,
            onChanged: _setLevel,
            onChangeEnd: _commitLevel,
          ),
        );
      },
      child: anchor,
    );
  }
}

/// The slider the button opens into: the level, its percentage, and why it
/// cannot move when the system player owns the output.
class _VolumePanel extends ConsumerWidget {
  final Object groupId;
  final double width;
  final ValueChanged<bool> onHover;
  final VoidCallback onClose;
  final ValueChanged<double> onChanged;
  final ValueChanged<double> onChangeEnd;

  const _VolumePanel({
    required this.groupId,
    required this.width,
    required this.onHover,
    required this.onClose,
    required this.onChanged,
    required this.onChangeEnd,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final volume = ref.watch(playbackProvider.select((state) => state.volume));
    final system = ref.watch(
      playbackProvider.select((state) => state.volumeIsSystemControlled),
    );

    return TapRegion(
      groupId: groupId,
      onTapOutside: (_) => onClose(),
      child: MouseRegion(
        onEnter: (_) => onHover(true),
        onExit: (_) => onHover(false),
        child: PillSurface(
          radius: BorderRadius.circular(SolRadius.lg),
          contentPadding: const EdgeInsets.symmetric(
            horizontal: SolSpace.sm,
            vertical: SolSpace.xs,
          ),
          child: SizedBox(
            width: width,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(
                      symbolForVolume(volume),
                      size: 20,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                    Expanded(
                      child: Slider(
                        value: volume.clamp(0, 100),
                        max: 100,
                        padding: const EdgeInsets.symmetric(
                          horizontal: SolSpace.sm,
                        ),
                        onChanged: system ? null : onChanged,
                        onChangeEnd: system ? null : onChangeEnd,
                      ),
                    ),
                    // Watches the level itself, so the number moves with the
                    // thumb rather than after the drag has been released.
                    SizedBox(
                      width: 40,
                      child: Text(
                        '${volume.round()}%',
                        textAlign: TextAlign.end,
                        style: theme.textTheme.labelMedium,
                      ),
                    ),
                  ],
                ),
                if (system)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      SolSpace.sm,
                      0,
                      SolSpace.sm,
                      SolSpace.sm,
                    ),
                    child: Text(
                      'playerVolumeSystem'.tr(),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
