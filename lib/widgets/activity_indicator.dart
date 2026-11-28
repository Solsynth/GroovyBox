import 'package:easy_localization/easy_localization.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/activity.dart';
import '../core/theme.dart';
import '../shell/window_frame.dart';

/// The window's one background-work indicator.
///
/// It floats above the routed content, so a save started on the player stays
/// visible when the menu closes, and a sync started by the shell is visible
/// from any page. The pill is deliberately small and non-interactive: it
/// reports, it does not ask for attention or take a tap.
///
/// Placement is below the window's own chrome — the desktop title band or the
/// phone's status bar — so it never covers a traffic light or the clock.
class GlobalActivityIndicator extends ConsumerWidget {
  const GlobalActivityIndicator({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final activity = ref.watch(globalActivityProvider);
    final reduceMotion =
        MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    final statusBar = MediaQuery.paddingOf(context).top;
    final titleBand = DesktopWindowFrame.isPlatformDesktop
        ? DesktopWindowFrame.titleBarHeight
        : 0.0;
    final label = activity.label;

    return Positioned(
      top: statusBar + titleBand + SolSpace.sm,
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
                begin: const Offset(0, -0.35),
                end: Offset.zero,
              ).animate(animation),
              child: child,
            ),
          ),
          child: !activity.busy
              ? const SizedBox.shrink()
              : Center(child: _ActivityPill(label: label?.tr())),
        ),
      ),
    );
  }
}

/// The pill itself: a spinner, and the task's name when it has one.
///
/// Painted on [ColorScheme.inverseSurface] rather than the page's own tone:
/// this is a transient status told over whatever the user is reading, and the
/// inverted surface is the one colour every cover, list and player field can
/// sit behind without swallowing it.
class _ActivityPill extends StatelessWidget {
  final String? label;

  const _ActivityPill({required this.label});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final foreground = scheme.onInverseSurface;

    return Semantics(
      container: true,
      liveRegion: true,
      label: label,
      child: Material(
        color: scheme.inverseSurface,
        elevation: 3,
        shadowColor: scheme.shadow.withValues(alpha: 0.24),
        borderRadius: SolRadius.pillRadius,
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: label == null ? SolSpace.md : SolSpace.lg,
            vertical: SolSpace.sm,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: foreground,
                ),
              ),
              if (label != null) ...[
                const SizedBox(width: SolSpace.md),
                Flexible(
                  child: Text(
                    label!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: foreground,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
