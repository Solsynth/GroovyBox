import 'dart:async';

import 'package:easy_localization/easy_localization.dart';
import 'package:groovy_box/core/theme.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'volume_button.dart';

/// Distance from the window's floor to the pill.
///
/// High enough to clear the shell's two capsules and the player's own
/// transport row, so the same overlay reads as the floor of whichever surface
/// is on screen.
const double _kVolumeHudBottom = 144;

/// A brief reading of the output level, after a change that had no slider
/// under the user's eyes: an arrow key, or the wheel over either button.
class VolumeHudState {
  const VolumeHudState({this.volume, this.serial = 0});

  /// The level to draw, or null when the pill is away.
  final double? volume;

  /// Bumped by every [VolumeHud.show], so a second nudge while the first pill
  /// is still up restarts its clock instead of being lost to equality.
  final int serial;

  bool get visible => volume != null;

  @override
  bool operator ==(Object other) =>
      other is VolumeHudState &&
      other.volume == volume &&
      other.serial == serial;

  @override
  int get hashCode => Object.hash(volume, serial);
}

/// Owns the pill's clock: one timer per change, cancelled by the next.
class VolumeHud extends Notifier<VolumeHudState> {
  Timer? _timer;
  int _serial = 0;

  @override
  VolumeHudState build() {
    ref.onDispose(() => _timer?.cancel());
    return const VolumeHudState();
  }

  /// Shows [volume] and hides it again after a beat.
  void show(double volume) {
    _timer?.cancel();
    state = VolumeHudState(volume: volume, serial: ++_serial);
    _timer = Timer(const Duration(milliseconds: 1400), () {
      if (!ref.mounted) return;
      state = VolumeHudState(serial: _serial);
    });
  }
}

final volumeHudProvider = NotifierProvider<VolumeHud, VolumeHudState>(
  VolumeHud.new,
);

/// The window's bottom-edge level pill, in the frame's overlay stack.
///
/// Frame-wide rather than page-local: the level can be moved from the player
/// page's keys and from either volume button, and the receipt must not depend
/// on which page drew the control. It is not a tap target — it reports.
class GlobalVolumeHud extends ConsumerWidget {
  const GlobalVolumeHud({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hud = ref.watch(volumeHudProvider);
    final reduceMotion =
        MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    final safeBottom = MediaQuery.viewPaddingOf(context).bottom;

    return Positioned(
      bottom: safeBottom + _kVolumeHudBottom,
      left: SolSpace.xl,
      right: SolSpace.xl,
      child: IgnorePointer(
        child: AnimatedSwitcher(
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
          child: !hud.visible
              ? const SizedBox.shrink()
              : Center(
                  child: _VolumePill(
                    key: ValueKey(hud.serial),
                    volume: hud.volume!,
                  ),
                ),
        ),
      ),
    );
  }
}

/// The pill itself: the level's own glyph and the percentage, on the inverted
/// surface so it reads over any page field.
class _VolumePill extends StatelessWidget {
  final double volume;

  const _VolumePill({super.key, required this.volume});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final foreground = scheme.onInverseSurface;
    final percent = volume.round();

    return Semantics(
      container: true,
      liveRegion: true,
      label: 'playerVolumeHud'.tr(args: ['$percent']),
      child: Material(
        color: scheme.inverseSurface,
        elevation: 3,
        shadowColor: scheme.shadow.withValues(alpha: 0.24),
        borderRadius: SolRadius.pillRadius,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: SolSpace.lg,
            vertical: SolSpace.sm,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(symbolForVolume(volume), size: 18, color: foreground),
              const SizedBox(width: SolSpace.md),
              Text(
                '$percent%',
                style: theme.textTheme.labelMedium?.copyWith(
                  color: foreground,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
