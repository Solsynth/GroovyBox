import 'package:easy_localization/easy_localization.dart';
import 'package:groovy_box/core/theme.dart';
import 'package:groovy_box/library/models.dart';
import 'package:groovy_box/widgets/artwork.dart';
import 'package:groovy_box/widgets/cached_image.dart';
import 'package:groovy_box/widgets/common.dart';
import 'package:groovy_box/widgets/format.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

/// Matches a song against an in-playlist search query across title, artist,
/// album, and album artist.
bool matchesPlaylistQuery(LibrarySong song, String rawQuery) {
  final q = rawQuery.trim().toLowerCase();
  if (q.isEmpty) return true;
  return matchesPlaylistText(song.playing.title, song.artist, q) ||
      matchesPlaylistText(null, song.album, q) ||
      matchesPlaylistText(null, song.albumArtist, q);
}

/// Matches a title and optional subtitle against a pre-lowercased [query].
bool matchesPlaylistText(String? title, String? subtitle, String query) {
  final q = query.trim().toLowerCase();
  if (q.isEmpty) return true;
  if (title != null && title.toLowerCase().contains(q)) return true;
  final sub = subtitle?.toLowerCase();
  return sub != null && sub.contains(q);
}

/// The empty state shown when an in-page search filters every row out.
Widget playlistSearchNoMatches({required VoidCallback onClear}) => EmptyState(
  compact: true,
  icon: Symbols.search_off_rounded,
  title: 'playlistSearchNoMatchesTitle'.tr(),
  message: 'playlistSearchNoMatchesMessage'.tr(),
  action: TextButton(onPressed: onClear, child: Text('commonClear'.tr())),
);

/// A page's loading placeholder for a lazily loaded detail route.
SliverToBoxAdapter playlistLoadingSliver() => const SliverToBoxAdapter(
  child: Padding(
    padding: EdgeInsets.all(SolSpace.huge),
    child: Center(child: CircularProgressIndicator()),
  ),
);

/// A page's load failure with a retry action.
SliverToBoxAdapter playlistLoadErrorSliver({
  required BuildContext context,
  required Object error,
  required VoidCallback onRetry,
  String titleKey = 'playlistsDetailLoadError',
}) => SliverToBoxAdapter(
  child: EmptyState(
    icon: Symbols.error_rounded,
    title: titleKey.tr(),
    message: describeServerError(error),
    iconColor: Theme.of(context).colorScheme.error,
    action: FilledButton(
      onPressed: onRetry,
      child: Text('commonTryAgain'.tr()),
    ),
  ),
);

/// Sums the total duration of [songs].
Duration totalPlaylistDuration(Iterable<LibrarySong> songs) {
  var total = Duration.zero;
  for (final song in songs) {
    total += song.duration;
  }
  return total;
}

/// Apple Music-style track subtitle: `Album – Artist` when both are present,
/// falling back to [songRowSubtitle].
String playlistTrackSubtitle(WidgetRef ref, LibrarySong song) {
  final album = song.album?.trim();
  final artist = song.artist?.trim();
  if (album != null &&
      album.isNotEmpty &&
      artist != null &&
      artist.isNotEmpty) {
    return '$album – $artist';
  }
  return songRowSubtitle(ref, song);
}

/// Smooth fade + upward slide (+ optional scale) entrance driven by a single
/// [TweenAnimationBuilder] so staggered motion settles cleanly without timers.
class FadeSlideEntrance extends StatelessWidget {
  final Widget child;
  final Duration duration;
  final double delayFraction;
  final double offsetY;
  final double beginScale;

  const FadeSlideEntrance({
    super.key,
    required this.child,
    this.duration = const Duration(milliseconds: 380),
    this.delayFraction = 0.0,
    this.offsetY = 14.0,
    this.beginScale = 1.0,
  });

  @override
  Widget build(BuildContext context) {
    final curve = delayFraction <= 0
        ? Curves.easeOutCubic
        : Interval(
            delayFraction.clamp(0.0, 0.85),
            1.0,
            curve: Curves.easeOutCubic,
          );
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0.0, end: 1.0),
      duration: duration,
      curve: curve,
      child: child,
      builder: (context, t, child) {
        final dy = offsetY * (1.0 - t);
        final scale = beginScale + (1.0 - beginScale) * t;
        Widget result = Transform.translate(
          offset: Offset(0, dy),
          child: Opacity(opacity: t.clamp(0.0, 1.0), child: child),
        );
        if (beginScale != 1.0) {
          result = Transform.scale(scale: scale, child: result);
        }
        return result;
      },
    );
  }
}

/// Tactile hover & press scale wrapper for prominent Apple Music-style
/// controls (Play pill, circular Shuffle/Play buttons).
class InteractiveScale extends StatefulWidget {
  final Widget child;
  final double hoverScale;
  final double pressScale;
  final bool enabled;

  const InteractiveScale({
    super.key,
    required this.child,
    this.hoverScale = 1.04,
    this.pressScale = 0.95,
    this.enabled = true,
  });

  @override
  State<InteractiveScale> createState() => _InteractiveScaleState();
}

class _InteractiveScaleState extends State<InteractiveScale> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final scale = !widget.enabled
        ? 1.0
        : _pressed
        ? widget.pressScale
        : _hovered
        ? widget.hoverScale
        : 1.0;

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() {
        _hovered = false;
        _pressed = false;
      }),
      child: Listener(
        onPointerDown: (_) {
          if (widget.enabled) setState(() => _pressed = true);
        },
        onPointerUp: (_) {
          if (_pressed) setState(() => _pressed = false);
        },
        onPointerCancel: (_) {
          if (_pressed) setState(() => _pressed = false);
        },
        child: AnimatedScale(
          scale: scale,
          duration: const Duration(milliseconds: 140),
          curve: Curves.easeOutCubic,
          child: widget.child,
        ),
      ),
    );
  }
}

/// Gently staggers the entrance of the first few visible playlist rows on
/// initial load while leaving rows further down instantaneous during scroll.
class PlaylistAnimatedRow extends StatelessWidget {
  final int index;
  final Widget child;

  const PlaylistAnimatedRow({
    super.key,
    required this.index,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    if (index >= 10) return child;
    return FadeSlideEntrance(
      duration: Duration(milliseconds: 260 + index * 28),
      delayFraction: (index * 0.05).clamp(0.0, 0.45),
      offsetY: 10,
      child: child,
    );
  }
}

/// Size shared by every icon control in a [PlaylistHero]'s action deck.
const double _kHeroActionSize = 44;

/// One labelled command in a [PlaylistHero]'s overflow menu.
class HeroMenuAction {
  final String label;
  final IconData icon;
  final VoidCallback? onPressed;

  /// Destructive commands (deleting a playlist) draw in the error colour.
  final bool destructive;

  /// A command that reflects an active state (an adjusted match) tints the
  /// same way the quick actions do.
  final bool active;

  const HeroMenuAction({
    required this.label,
    required this.icon,
    this.onPressed,
    this.destructive = false,
    this.active = false,
  });
}

/// A compact icon control that lives inside a [PlaylistHero]'s action pod.
///
/// It draws no surface of its own: the pod supplies the one tonal capsule the
/// controls share, so favourite, download and More read as one object rather
/// than three differently-weighted buttons.
class HeroIconButton extends StatelessWidget {
  final String tooltip;
  final VoidCallback? onPressed;
  final IconData icon;
  final bool active;
  final bool? isSelected;

  const HeroIconButton({
    super.key,
    required this.tooltip,
    required this.onPressed,
    required this.icon,
    this.active = false,
    this.isSelected,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final disabled = colorScheme.onSurface.withValues(alpha: 0.35);
    return IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      isSelected: isSelected,
      iconSize: 20,
      style:
          IconButton.styleFrom(
            fixedSize: const Size(_kHeroActionSize, _kHeroActionSize),
            minimumSize: const Size(_kHeroActionSize, _kHeroActionSize),
            padding: EdgeInsets.zero,
            backgroundColor: Colors.transparent,
            shape: const CircleBorder(),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ).copyWith(
            foregroundColor: WidgetStateProperty.resolveWith((states) {
              if (states.contains(WidgetState.disabled)) return disabled;
              if (active || (isSelected ?? false)) return colorScheme.primary;
              return colorScheme.onSurface;
            }),
          ),
      icon: Icon(icon),
    );
  }
}

/// Apple Music-inspired playlist hero header.
///
/// On wide viewports (`>= 700px`), renders a large rounded-square cover on the
/// left with the title, metadata, and bottom-aligned action deck on the right:
/// a high-contrast Play pill, a circular Shuffle button, and one tonal pod
/// holding the quick collection actions beside a `More` menu for everything
/// that does not need to stand in the row. On narrow viewports, centers the
/// cover above the title and controls.
class PlaylistHero extends StatelessWidget {
  final String? sourceId;
  final String? artId;
  final String? artworkUrl;
  final String title;
  final String? subtitle;
  final String? meta;
  final IconData fallbackIcon;
  final VoidCallback? onPlay;
  final VoidCallback? onShuffle;

  /// When set, the subtitle is drawn as a link (album → artist).
  final VoidCallback? onSubtitleTap;

  /// Stateful, glanceable controls shown in the action pod (favourite,
  /// download). They must draw themselves with [HeroIconButton].
  final List<Widget> quickActions;

  /// Everything else, folded into the pod's `More` menu.
  final List<HeroMenuAction> menuActions;

  const PlaylistHero({
    super.key,
    required this.title,
    this.sourceId,
    this.artId,
    this.artworkUrl,
    this.subtitle,
    this.meta,
    this.fallbackIcon = Symbols.playlist_play,
    this.onPlay,
    this.onShuffle,
    this.onSubtitleTap,
    this.quickActions = const [],
    this.menuActions = const [],
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final wide = MediaQuery.sizeOf(context).width >= 700;
    final coverSize = wide ? 224.0 : 212.0;

    final cover = FadeSlideEntrance(
      duration: const Duration(milliseconds: 360),
      offsetY: 10,
      beginScale: 0.95,
      child: _PlaylistCover(
        sourceId: sourceId,
        artId: artId,
        artworkUrl: artworkUrl,
        size: coverSize,
        fallbackIcon: fallbackIcon,
      ),
    );

    final podChildren = [
      ...quickActions,
      if (menuActions.isNotEmpty) _HeroMoreButton(actions: menuActions),
    ];

    final actions = FadeSlideEntrance(
      duration: const Duration(milliseconds: 420),
      delayFraction: 0.22,
      offsetY: 10,
      child: Wrap(
        spacing: SolSpace.sm + 2,
        runSpacing: SolSpace.sm,
        alignment: wide ? WrapAlignment.start : WrapAlignment.center,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          InteractiveScale(
            enabled: onPlay != null,
            hoverScale: 1.03,
            pressScale: 0.96,
            child: FilledButton.icon(
              onPressed: onPlay,
              style: FilledButton.styleFrom(
                backgroundColor: colorScheme.onSurface,
                foregroundColor: colorScheme.surface,
                disabledBackgroundColor: colorScheme.onSurface.withValues(
                  alpha: 0.12,
                ),
                disabledForegroundColor: colorScheme.onSurface.withValues(
                  alpha: 0.38,
                ),
                minimumSize: const Size(124, _kHeroActionSize),
                padding: const EdgeInsets.symmetric(
                  horizontal: SolSpace.xl,
                  vertical: 0,
                ),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                shape: const StadiumBorder(),
                textStyle: theme.textTheme.labelLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                  fontSize: 15,
                ),
              ),
              icon: const Icon(Symbols.play_arrow_rounded, size: 20, fill: 1),
              label: Text('commonPlay'.tr()),
            ),
          ),
          if (onShuffle != null)
            _CircleActionButton(
              tooltip: 'libraryShuffle'.tr(),
              onPressed: onShuffle,
              icon: Symbols.shuffle_rounded,
            ),
          if (podChildren.isNotEmpty) _HeroActionPod(children: podChildren),
        ],
      ),
    );

    final subtitleWidget = subtitle == null || subtitle!.isEmpty
        ? null
        : onSubtitleTap != null
        ? _HeroSubtitleLink(
            text: subtitle!,
            onTap: onSubtitleTap!,
            textAlign: wide ? TextAlign.start : TextAlign.center,
          )
        : Text(
            subtitle!,
            textAlign: wide ? TextAlign.start : TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
          );

    final titleStyle =
        (wide ? theme.textTheme.headlineMedium : theme.textTheme.headlineSmall)
            ?.copyWith(
              fontWeight: FontWeight.w800,
              letterSpacing: -0.5,
              height: 1.15,
            );

    if (!wide) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(
          SolSpace.xl,
          SolSpace.sm,
          SolSpace.xl,
          SolSpace.lg,
        ),
        child: Column(
          children: [
            cover,
            const SizedBox(height: SolSpace.lg),
            FadeSlideEntrance(
              duration: const Duration(milliseconds: 380),
              delayFraction: 0.12,
              offsetY: 12,
              child: Column(
                children: [
                  Text(
                    title,
                    textAlign: TextAlign.center,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: titleStyle,
                  ),
                  if (subtitleWidget != null) ...[
                    const SizedBox(height: SolSpace.xs),
                    subtitleWidget,
                  ],
                  if (meta != null && meta!.isNotEmpty) ...[
                    const SizedBox(height: SolSpace.xs),
                    Text(
                      meta!,
                      textAlign: TextAlign.center,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colorScheme.onSurfaceVariant.withValues(
                          alpha: 0.85,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: SolSpace.lg),
            actions,
          ],
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        SolSpace.xxl,
        SolSpace.sm,
        SolSpace.xxl,
        SolSpace.xl,
      ),
      child: SizedBox(
        height: coverSize,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            cover,
            const SizedBox(width: SolSpace.xxl),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: SolSpace.lg),
                    child: FadeSlideEntrance(
                      duration: const Duration(milliseconds: 380),
                      delayFraction: 0.12,
                      offsetY: 12,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: titleStyle,
                          ),
                          if (subtitleWidget != null) ...[
                            const SizedBox(height: SolSpace.xs + 2),
                            subtitleWidget,
                          ],
                          if (meta != null && meta!.isNotEmpty) ...[
                            const SizedBox(height: SolSpace.xs),
                            Text(
                              meta!,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: colorScheme.onSurfaceVariant.withValues(
                                  alpha: 0.82,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(bottom: SolSpace.xs),
                    child: actions,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PlaylistCover extends StatefulWidget {
  final String? sourceId;
  final String? artId;
  final String? artworkUrl;
  final double size;
  final IconData fallbackIcon;

  const _PlaylistCover({
    required this.size,
    required this.fallbackIcon,
    this.sourceId,
    this.artId,
    this.artworkUrl,
  });

  @override
  State<_PlaylistCover> createState() => _PlaylistCoverState();
}

class _PlaylistCoverState extends State<_PlaylistCover> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final url = widget.artworkUrl;
    const radius = SolRadius.md;

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: AnimatedScale(
        scale: _hovered ? 1.02 : 1.0,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(radius),
            border: Border.all(
              color: colorScheme.outlineVariant.withValues(alpha: 0.22),
              width: 0.5,
            ),
            boxShadow: [
              BoxShadow(
                color: colorScheme.shadow.withValues(
                  alpha: _hovered ? 0.36 : 0.26,
                ),
                blurRadius: _hovered ? 34 : 26,
                offset: Offset(0, _hovered ? 14 : 10),
              ),
            ],
          ),
          child: url != null && url.isNotEmpty
              ? ClipRRect(
                  borderRadius: BorderRadius.circular(radius),
                  child: SizedBox.square(
                    dimension: widget.size,
                    child: CachedNetworkImage(
                      url: url,
                      size: widget.size,
                      fit: BoxFit.cover,
                      placeholder: _fallback(context),
                      errorBuilder: (_, _, _) => _fallback(context),
                    ),
                  ),
                )
              : LibraryArtwork(
                  sourceId: widget.sourceId,
                  artId: widget.artId,
                  size: widget.size,
                  radius: radius,
                  fallbackIcon: widget.fallbackIcon,
                ),
        ),
      ),
    );
  }

  Widget _fallback(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return ColoredBox(
      color: colorScheme.surfaceContainerHigh,
      child: Icon(
        widget.fallbackIcon,
        size: widget.size * 0.3,
        color: colorScheme.onSurfaceVariant,
      ),
    );
  }
}

class _CircleActionButton extends StatelessWidget {
  final String tooltip;
  final VoidCallback? onPressed;
  final IconData icon;

  const _CircleActionButton({
    required this.tooltip,
    required this.onPressed,
    required this.icon,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return InteractiveScale(
      enabled: onPressed != null,
      child: IconButton(
        tooltip: tooltip,
        onPressed: onPressed,
        style:
            IconButton.styleFrom(
              foregroundColor: colorScheme.onSurface,
              fixedSize: const Size(_kHeroActionSize, _kHeroActionSize),
              shape: const CircleBorder(),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ).copyWith(
              backgroundColor: WidgetStateProperty.resolveWith((states) {
                if (states.contains(WidgetState.hovered) ||
                    states.contains(WidgetState.pressed)) {
                  return colorScheme.surfaceContainerHighest;
                }
                return colorScheme.surfaceContainerHigh.withValues(alpha: 0.85);
              }),
            ),
        icon: Icon(icon, size: 20),
      ),
    );
  }
}

/// The tonal capsule that gathers quick actions and the More menu beside the
/// transport controls.
class _HeroActionPod extends StatelessWidget {
  final List<Widget> children;

  const _HeroActionPod({required this.children});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Material(
      color: colorScheme.surfaceContainerHigh.withValues(alpha: 0.85),
      shape: const StadiumBorder(),
      clipBehavior: Clip.antiAlias,
      child: Row(mainAxisSize: MainAxisSize.min, children: children),
    );
  }
}

/// The `More` menu at the end of the action pod: every collection verb that
/// does not earn a permanent seat in the hero row.
class _HeroMoreButton extends StatelessWidget {
  final List<HeroMenuAction> actions;

  const _HeroMoreButton({required this.actions});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return MenuAnchor(
      animated: true,
      alignmentOffset: const Offset(0, 6),
      menuChildren: [
        for (final action in actions)
          MenuItemButton(
            leadingIcon: Icon(
              action.icon,
              color: action.destructive
                  ? colorScheme.error
                  : action.active
                  ? colorScheme.primary
                  : null,
            ),
            onPressed: action.onPressed,
            child: Text(
              action.label,
              style: action.destructive
                  ? TextStyle(color: colorScheme.error)
                  : null,
            ),
          ),
      ],
      builder: (context, controller, child) => HeroIconButton(
        tooltip: 'playerMore'.tr(),
        onPressed: () =>
            controller.isOpen ? controller.close() : controller.open(),
        icon: Symbols.more_horiz_rounded,
      ),
    );
  }
}

/// A hero subtitle that navigates somewhere (the album's artist credit).
class _HeroSubtitleLink extends StatefulWidget {
  final String text;
  final VoidCallback onTap;
  final TextAlign textAlign;

  const _HeroSubtitleLink({
    required this.text,
    required this.onTap,
    required this.textAlign,
  });

  @override
  State<_HeroSubtitleLink> createState() => _HeroSubtitleLinkState();
}

class _HeroSubtitleLinkState extends State<_HeroSubtitleLink> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final color = _hovered ? colorScheme.primary : colorScheme.onSurfaceVariant;
    return Tooltip(
      message: 'playerGoToArtist'.tr(),
      child: InkWell(
        onTap: widget.onTap,
        onHover: (hovered) => setState(() => _hovered = hovered),
        borderRadius: BorderRadius.circular(SolRadius.sm),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(
                  widget.text,
                  textAlign: widget.textAlign,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: color,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(width: 2),
              Icon(Symbols.chevron_right_rounded, size: 18, color: color),
            ],
          ),
        ),
      ),
    );
  }
}

/// Pill-shaped in-playlist search field with animated clear button and
/// filtered match count badge.
class PlaylistSearchBar extends StatelessWidget {
  final TextEditingController controller;
  final String query;
  final ValueChanged<String> onChanged;
  final int totalCount;
  final int matchedCount;

  /// The placeholder, when the list is not a playlist: an album says it
  /// searches the album rather than borrowing the playlist's wording.
  final String? hintText;

  const PlaylistSearchBar({
    super.key,
    required this.controller,
    required this.query,
    required this.onChanged,
    required this.totalCount,
    required this.matchedCount,
    this.hintText,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final wide = MediaQuery.sizeOf(context).width >= 700;
    final filtering = query.trim().isNotEmpty;

    final field = SizedBox(
      height: 38,
      child: TextField(
        controller: controller,
        onChanged: onChanged,
        textAlignVertical: TextAlignVertical.center,
        style: theme.textTheme.bodyMedium?.copyWith(fontSize: 13.5),
        decoration: InputDecoration(
          isDense: true,
          filled: true,
          fillColor: colorScheme.surfaceContainerHigh.withValues(alpha: 0.72),
          hintText: hintText ?? 'playlistSearchHint'.tr(),
          hintStyle: theme.textTheme.bodyMedium?.copyWith(
            fontSize: 13.5,
            color: colorScheme.onSurfaceVariant.withValues(alpha: 0.75),
          ),
          prefixIcon: Icon(
            Symbols.search_rounded,
            size: 18,
            color: colorScheme.onSurfaceVariant,
          ),
          prefixIconConstraints: const BoxConstraints(
            minWidth: 38,
            minHeight: 38,
          ),
          suffixIcon: AnimatedSwitcher(
            duration: const Duration(milliseconds: 160),
            transitionBuilder: (child, anim) => ScaleTransition(
              scale: anim,
              child: FadeTransition(opacity: anim, child: child),
            ),
            child: query.isEmpty
                ? const SizedBox.shrink(key: ValueKey('empty'))
                : IconButton(
                    key: const ValueKey('clear'),
                    tooltip: 'commonClear'.tr(),
                    padding: EdgeInsets.zero,
                    iconSize: 16,
                    onPressed: () {
                      controller.clear();
                      onChanged('');
                    },
                    icon: const Icon(Symbols.close_rounded),
                  ),
          ),
          suffixIconConstraints: const BoxConstraints(
            minWidth: 34,
            minHeight: 34,
          ),
          contentPadding: const EdgeInsets.symmetric(
            horizontal: SolSpace.md,
            vertical: 0,
          ),
          border: OutlineInputBorder(
            borderRadius: SolRadius.pillRadius,
            borderSide: BorderSide(
              color: colorScheme.outlineVariant.withValues(alpha: 0.3),
              width: 0.8,
            ),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: SolRadius.pillRadius,
            borderSide: BorderSide(
              color: colorScheme.outlineVariant.withValues(alpha: 0.3),
              width: 0.8,
            ),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: SolRadius.pillRadius,
            borderSide: BorderSide(color: colorScheme.primary, width: 1.2),
          ),
        ),
      ),
    );

    return FadeSlideEntrance(
      duration: const Duration(milliseconds: 360),
      delayFraction: 0.18,
      offsetY: 8,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          wide ? SolSpace.xxl : SolSpace.xl,
          0,
          wide ? SolSpace.xxl : SolSpace.xl,
          SolSpace.md,
        ),
        child: Row(
          children: [
            if (wide)
              SizedBox(width: 320, child: field)
            else
              Expanded(child: field),
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 200),
              switchInCurve: Curves.easeOutCubic,
              switchOutCurve: Curves.easeInCubic,
              transitionBuilder: (child, anim) => FadeTransition(
                opacity: anim,
                child: SlideTransition(
                  position: Tween<Offset>(
                    begin: const Offset(-0.15, 0),
                    end: Offset.zero,
                  ).animate(anim),
                  child: child,
                ),
              ),
              child: !filtering
                  ? const SizedBox.shrink(key: ValueKey('none'))
                  : Padding(
                      key: ValueKey('$matchedCount/$totalCount'),
                      padding: const EdgeInsets.only(left: SolSpace.md),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: SolSpace.sm + 2,
                          vertical: SolSpace.xs,
                        ),
                        decoration: BoxDecoration(
                          color: colorScheme.surfaceContainerHigh.withValues(
                            alpha: 0.72,
                          ),
                          borderRadius: SolRadius.pillRadius,
                        ),
                        child: Text(
                          'playlistSearchMatchCount'.tr(
                            args: ['$matchedCount', '$totalCount'],
                          ),
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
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

/// One track placed into its album's disc order.
typedef AlbumDiscEntry<T> = ({int disc, int indexInDisc, T item});

/// A resolved album tracklist, ordered by disc and track number when explicit
/// multi-disc metadata is present, or with discs inferred when track numbers
/// reset back to 1.
class AlbumDiscLayout<T> {
  const AlbumDiscLayout({
    required this.ordered,
    required this.entries,
    required this.isMultiDisc,
  });

  /// Tracks in canonical playback order (disc, then track).
  final List<T> ordered;

  /// Each track paired with its resolved 1-based disc number and 0-based
  /// position within that disc, parallel to [ordered].
  final List<AlbumDiscEntry<T>> entries;

  /// True when the album spans more than one disc, or carries a disc number
  /// greater than 1 (such as a partial Disc 2).
  final bool isMultiDisc;
}

/// Groups and orders an album's tracks into discs.
///
/// When explicit disc numbers identify multiple discs (or any disc > 1), tracks
/// are stably sorted by `(disc, track, originalIndex)`. When disc tags are
/// absent or all `1`, source order is preserved and disc boundaries are
/// inferred whenever track numbers reset to `1` after a higher track number.
AlbumDiscLayout<T> resolveAlbumDiscs<T>(
  List<T> items, {
  required int? Function(T item) discOf,
  required int? Function(T item) trackOf,
}) {
  if (items.isEmpty) {
    return AlbumDiscLayout<T>(
      ordered: const [],
      entries: const [],
      isMultiDisc: false,
    );
  }

  final explicitDiscs = <int>{};
  for (final item in items) {
    final d = discOf(item);
    if (d != null && d > 0) explicitDiscs.add(d);
  }
  final hasExplicitMultiDisc =
      explicitDiscs.length > 1 || explicitDiscs.any((d) => d > 1);

  final List<({int disc, T item})> resolved;
  if (hasExplicitMultiDisc) {
    final indexed = [
      for (var i = 0; i < items.length; i++)
        (
          index: i,
          disc: (discOf(items[i]) ?? 1) > 0 ? (discOf(items[i]) ?? 1) : 1,
          track: trackOf(items[i]),
          item: items[i],
        ),
    ];
    indexed.sort((a, b) {
      final discCmp = a.disc.compareTo(b.disc);
      if (discCmp != 0) return discCmp;
      final aTrack = a.track != null && a.track! > 0 ? a.track! : 1 << 30;
      final bTrack = b.track != null && b.track! > 0 ? b.track! : 1 << 30;
      final trackCmp = aTrack.compareTo(bTrack);
      if (trackCmp != 0) return trackCmp;
      return a.index.compareTo(b.index);
    });
    resolved = [for (final e in indexed) (disc: e.disc, item: e.item)];
  } else {
    var currentDisc = 1;
    int? prevTrack;
    resolved = [];
    for (final item in items) {
      final t = trackOf(item);
      if (t != null && t > 0) {
        if (prevTrack != null && prevTrack > 1 && t == 1) {
          currentDisc++;
        }
        prevTrack = t;
      }
      resolved.add((disc: currentDisc, item: item));
    }
  }

  final distinctDiscs = <int>{};
  final countsByDisc = <int, int>{};
  final entries = <AlbumDiscEntry<T>>[];
  final ordered = <T>[];
  for (final e in resolved) {
    distinctDiscs.add(e.disc);
    final idx = countsByDisc[e.disc] ?? 0;
    countsByDisc[e.disc] = idx + 1;
    entries.add((disc: e.disc, indexInDisc: idx, item: e.item));
    ordered.add(e.item);
  }

  final isMultiDisc =
      distinctDiscs.length > 1 || distinctDiscs.any((d) => d > 1);

  return AlbumDiscLayout<T>(
    ordered: ordered,
    entries: entries,
    isMultiDisc: isMultiDisc,
  );
}

/// Section header separating discs on a multi-disc album (`Disc 1`, `Disc 2`,
/// ...).
class AlbumDiscHeader extends StatelessWidget {
  final int disc;
  final bool isFirst;
  final EdgeInsetsGeometry? padding;

  const AlbumDiscHeader({
    super.key,
    required this.disc,
    this.isFirst = false,
    this.padding,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    return Padding(
      padding:
          padding ??
          EdgeInsets.fromLTRB(
            SolSpace.xxl,
            isFirst ? SolSpace.md : SolSpace.xl,
            SolSpace.xxl,
            SolSpace.xs,
          ),
      child: Row(
        children: [
          Icon(
            Symbols.album_rounded,
            size: 16,
            color: colorScheme.onSurfaceVariant,
          ),
          const SizedBox(width: SolSpace.sm),
          Text(
            'albumsDiscHeader'.tr(args: ['$disc']),
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w700,
              color: colorScheme.onSurface,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}
