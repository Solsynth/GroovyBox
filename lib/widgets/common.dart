import 'package:easy_localization/easy_localization.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../core/responsive.dart';
import '../core/theme.dart';
import '../library/models.dart';
import '../player/player.dart';
import 'artwork.dart';
import 'cached_image.dart';
import 'format.dart';
import 'scroll_edge_fade.dart';
import 'song_menu.dart';

/// Centers a page's content in one column on wide windows.
///
/// Without this every row, cover and empty state stretches across a maximized
/// window. The column stops at [maxWidth]; the extra pixels become gutter, and
/// the page keeps its normal [SolSpace] insets inside the column.
class ContentFrame extends StatelessWidget {
  final Widget child;
  final double maxWidth;
  final Alignment alignment;

  const ContentFrame({
    super.key,
    required this.child,
    this.maxWidth = kContentMaxWidth,
    this.alignment = Alignment.topCenter,
  });

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: alignment,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: child,
      ),
    );
  }
}

/// A page's scroll view, with the floor the shell's floating chrome needs.
///
/// Every page under the shell ends its scroll with this instead of a bare
/// [CustomScrollView]. The shell measures what the now-playing dock and the
/// tab capsule cover — plus the device's home indicator — and publishes it
/// through [SolChromeInset]; the scroll view reserves exactly that, so the
/// last row always clears the pill.
///
/// Pages therefore never ask whether a song is playing to lay themselves
/// out. Answering that in thirteen places is how a page ends up with its last
/// row behind the dock, and it made the clearance a page-local decision the
/// shell could not change.
class PageScrollView extends StatelessWidget {
  final List<Widget> slivers;

  /// Clearance a page adds on top of the chrome's own — a selection bar it
  /// floats, say. It stacks under [slivers] like the chrome's does.
  final double extraBottom;

  const PageScrollView({
    super.key,
    required this.slivers,
    this.extraBottom = 0.0,
  });

  @override
  Widget build(BuildContext context) {
    final topInset = MediaQuery.paddingOf(context).top;
    // A bare [CustomScrollView] does not consume MediaQuery's top or bottom
    // padding (unlike [ListView]), so the leading clearance keeps the first
    // sliver below the status bar while letting page backdrops bleed behind
    // it, and the trailing clearance is the page's whole floor: the dock, the
    // tab capsule and the home indicator, once.
    return ScrollEdgeFade(
      builder: (context, controller) => CustomScrollView(
        controller: controller,
        slivers: [
          if (topInset > 0) SliverToBoxAdapter(child: SizedBox(height: topInset)),
          ...slivers,
          SliverToBoxAdapter(
            child: SizedBox(height: solBottomChromeInset(context) + extraBottom),
          ),
        ],
      ),
    );
  }
}

/// [PageScrollView] for a page built from a plain list of children.
///
/// [padding] is the page's own inset (its sides and its top); the chrome's
/// clearance is added below it, so a page never has to know the dock's height
/// to keep its last row reachable.
class PageListView extends StatelessWidget {
  final List<Widget> children;
  final EdgeInsets padding;
  final ScrollPhysics? physics;

  const PageListView({
    super.key,
    required this.children,
    this.padding = EdgeInsets.zero,
    this.physics,
  });

  @override
  Widget build(BuildContext context) {
    final topInset = MediaQuery.paddingOf(context).top;
    // The clearances above and below already carry the status bar and home
    // indicator. Zeroing the MediaQuery padding tells [ListView] not to add
    // either a second time.
    return MediaQuery(
      data: MediaQuery.of(context)
          .removePadding(removeTop: true, removeBottom: true),
      child: ScrollEdgeFade(
        builder: (context, controller) => ListView(
          controller: controller,
          padding: padding.copyWith(
            top: padding.top + topInset,
            bottom: padding.bottom + solBottomChromeInset(context),
          ),
          physics: physics,
          children: children,
        ),
      ),
    );
  }
}

/// The card primitive: a tonal island of the same paper, no border, no
/// blur. Same tone family as Solian's `ExploreCard`, so the two apps' cards
/// read as one system.
///
/// Cards sit *in* the scrolling plane, so they are deliberately opaque and
/// unblurred — a sampled material behind body text costs legibility and a
/// backdrop copy per frame, and a long list pays that per card. Separation
/// comes from tone and space, which is why no divider is ever drawn between
/// two of these.
///
/// The optional [onTap] adds a ripple clipped to the card's shape, so the
/// whole island reads as one target.
class IslandCard extends StatelessWidget {
  final Widget child;
  final EdgeInsets padding;
  final EdgeInsets margin;
  final double cornerRadius;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  /// Slightly deeper tone, for a card that is selected or emphasised.
  final bool emphasised;

  const IslandCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.symmetric(vertical: SolSpace.sm),
    this.margin = EdgeInsets.zero,
    this.cornerRadius = SolRadius.card,
    this.onTap,
    this.onLongPress,
    this.emphasised = false,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    // A real `Material` rather than a decorated box: rows inside (ListTile
    // especially) paint their own ink on the nearest Material, so the card's
    // fill has to be that Material or the ripples land underneath it.
    return Padding(
      padding: margin,
      child: Material(
        color: emphasised
            ? colorScheme.surfaceContainer
            : colorScheme.surfaceContainerLow,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        shadowColor: Colors.transparent,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(cornerRadius),
        ),
        child: onTap == null && onLongPress == null
            ? Padding(padding: padding, child: child)
            : InkWell(
                onTap: onTap,
                onLongPress: onLongPress,
                child: Padding(padding: padding, child: child),
              ),
      ),
    );
  }
}

/// The one placeholder for every empty surface: dimmed icon, bold line, quiet
/// explanation, optional way out.
///
/// Pass [compact] inside sheets and panels, and [iconColor] for errors. Do not
/// build a second placeholder style next to this one.
class EmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? message;
  final Widget? action;
  final bool compact;
  final Color? iconColor;

  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    this.message,
    this.action,
    this.compact = false,
    this.iconColor,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    return Center(
      child: Padding(
        padding: EdgeInsets.all(compact ? SolSpace.xl : SolSpace.huge),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: compact ? 56 : 72,
              height: compact ? 56 : 72,
              decoration: BoxDecoration(
                color: colorScheme.surfaceContainerHigh.withValues(alpha: 0.7),
                shape: BoxShape.circle,
              ),
              child: Icon(
                icon,
                size: compact ? 26 : 32,
                color:
                    iconColor ??
                    colorScheme.onSurfaceVariant.withValues(alpha: 0.8),
              ),
            ),
            SizedBox(height: compact ? SolSpace.md : SolSpace.lg),
            Text(
              title,
              textAlign: TextAlign.center,
              style:
                  (compact
                          ? theme.textTheme.titleSmall
                          : theme.textTheme.titleMedium)
                      ?.copyWith(fontWeight: FontWeight.w700),
            ),
            if (message != null) ...[
              const SizedBox(height: SolSpace.xs),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 380),
                child: Text(
                  message!,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                    height: 1.5,
                  ),
                ),
              ),
            ],
            if (action != null) ...[
              SizedBox(height: compact ? SolSpace.md : SolSpace.lg),
              action!,
            ],
          ],
        ),
      ),
    );
  }
}

/// Back button for a pushed page's opening row.
class HeaderBackButton extends StatelessWidget {
  final VoidCallback onPressed;

  const HeaderBackButton({super.key, required this.onPressed});

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: 'commonBack'.tr(),
      onPressed: onPressed,
      icon: const Icon(Symbols.arrow_back_rounded),
    );
  }
}

/// Section label above a group of rows or cards.
class SectionLabel extends StatelessWidget {
  final String text;
  final Widget? trailing;

  const SectionLabel(this.text, {super.key, this.trailing});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        SolSpace.xxl,
        SolSpace.lg,
        SolSpace.xxl,
        SolSpace.sm,
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              text.toUpperCase(),
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                letterSpacing: 1.2,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

/// The page's name in the content, not a bar pinned over it.
///
/// Tab roots name themselves here and keep any page-level action beside the
/// headline; a pushed page opens with [BackButtonRow] and lets its hero say
/// the rest. The headline scrolls with the page, so it is part of the page
/// rather than chrome floating over it — a page whose name is already in its
/// hero never draws this at all.
class PageHeadline extends StatelessWidget {
  final String title;
  final Widget? trailing;

  /// A control before the title — the back affordance on a pushed page with
  /// no hero to carry it.
  final Widget? leading;

  const PageHeadline({
    super.key,
    required this.title,
    this.trailing,
    this.leading,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        SolSpace.xxl,
        SolSpace.xl,
        SolSpace.xxl,
        SolSpace.sm,
      ),
      child: Row(
        children: [
          ?leading,
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

/// The one control a pushed page keeps from its old header: the way back.
///
/// A full capsule repeating the hero's name was chrome the page already
/// answers — the hero's eyebrow and meta say what this is — and only the way
/// out was missing. One button, in the page's own padding, scrolls with the
/// content like everything else on it.
class BackButtonRow extends StatelessWidget {
  final VoidCallback onBack;

  const BackButtonRow({super.key, required this.onBack});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        SolSpace.md,
        SolSpace.md,
        SolSpace.md,
        0,
      ),
      child: Align(
        alignment: Alignment.centerLeft,
        child: HeaderBackButton(onPressed: onBack),
      ),
    );
  }
}

/// Album/track list rows share one shape: an optional leading slot, cover,
/// two lines, trailing text.
///
/// Rows are separated by space and hover tone, never by a divider: a list of
/// hairlines reads as a table, and this is a playlist. The hover and selected
/// fills are rounded so a row reads as one object.
class TrackRow extends StatelessWidget {
  final String title;
  final String subtitle;

  /// A fixed slot before the artwork: a track number in an album, where the
  /// position in the record is information the title does not carry.
  ///
  /// [leadingWidth] is the width reserved, in logical pixels; the leading
  /// content is centred in it so single and double digits sit evenly.
  final Widget? leading;
  final double leadingWidth;
  final Widget? artwork;
  final String? trailing;

  /// A control after [trailing], where a row's own menu lives.
  final Widget? trailingAction;
  final bool selected;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  const TrackRow({
    super.key,
    required this.title,
    required this.subtitle,
    this.leading,
    this.leadingWidth = 28,
    this.artwork,
    this.trailing,
    this.trailingAction,
    this.selected = false,
    this.onTap,
    this.onLongPress,
  });
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: SolSpace.md, vertical: 2),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onTap,
          onLongPress: onLongPress,
          borderRadius: BorderRadius.circular(SolRadius.md),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            curve: Curves.easeOutCubic,
            padding: const EdgeInsets.symmetric(
              horizontal: SolSpace.md,
              vertical: SolSpace.sm,
            ),
            decoration: BoxDecoration(
              color: selected
                  ? colorScheme.secondaryContainer.withValues(alpha: 0.6)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(SolRadius.md),
            ),
            child: Row(
              children: [
                if (leading != null) ...[
                  SizedBox(
                    width: leadingWidth,
                    // Centred horizontally in its slot and vertically against
                    // the row's two lines so numbers never hug the next column
                    // or float above the title.
                    child: Center(child: leading),
                  ),
                  SizedBox(width: artwork != null ? SolSpace.sm : SolSpace.md),
                ],
                if (artwork != null) ...[
                  artwork!,
                  const SizedBox(width: SolSpace.md),
                ],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                          color: selected
                              ? colorScheme.onSecondaryContainer
                              : colorScheme.onSurface,
                        ),
                      ),
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: selected
                              ? colorScheme.onSecondaryContainer.withValues(
                                  alpha: 0.8,
                                )
                              : colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                if (trailing != null || trailingAction != null)
                  Padding(
                    padding: const EdgeInsets.only(left: SolSpace.sm),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (trailing != null)
                          Text(
                            trailing!,
                            style: theme.textTheme.labelMedium?.copyWith(
                              color: selected
                                  ? colorScheme.onSecondaryContainer
                                  : colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ?trailingAction,
                      ],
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

/// A [TrackRow] for one library song, selected while that song is playing.
///
/// The selection is the only part of a list that changes on a transport tick,
/// and it is decided by a `select` on the song's identity: a list of fifty
/// rows no longer repaints because the player's position moved, and a row no
/// longer has to watch the whole [PlaybackState] to know it is the one on
/// the air.
///
/// Every song row also carries its own menu — play next, add to the queue,
/// favourite, playlists, credits, download and share — through a more button
/// and the platform's right-click / long-press gesture.
///
/// Rows that are not songs (an album's rank, a search hit the library cannot
/// play) still use [TrackRow] directly.
class SongTrackRow extends ConsumerWidget {
  final LibrarySong song;

  /// What the row says, when it differs from the track's own title and
  /// subtitle: a playlist row names the album, an album row names the artist.
  final String? title;
  final String? subtitle;
  final Widget? leading;
  final double leadingWidth;
  final Widget? artwork;
  final String? trailing;
  final VoidCallback? onTap;

  /// The collection the row is part of, so the menu's "Play now" starts the
  /// track in its own sequence rather than replacing the queue with one song.
  final List<LibrarySong>? queue;
  final int? queueIndex;

  /// A page's own destructive action, offered last in the menu. Playlist
  /// pages use it to remove the entry; the downloads page to delete bytes.
  final String? removeLabel;
  final VoidCallback? onRemove;

  /// Whether the row offers a menu at all. A page in selection mode keeps the
  /// rows as targets rather than menus.
  final bool showMenu;

  /// Whether that menu includes the track's own download action. A page that
  /// supplies its own removal (the downloads page) turns it off so the same
  /// command is not offered twice.
  final bool showDownload;

  /// Whether the generic "Adjust match" item is offered in the row's menu.
  final bool showMatchAction;

  /// Extra page-specific menu items offered alongside the standard track menu.
  final List<SongMenuItem> extraMenuItems;

  const SongTrackRow({
    super.key,
    required this.song,
    this.title,
    this.subtitle,
    this.leading,
    this.leadingWidth = 28,
    this.artwork,
    this.trailing,
    this.onTap,
    this.queue,
    this.queueIndex,
    this.removeLabel,
    this.onRemove,
    this.showMenu = true,
    this.showDownload = true,
    this.showMatchAction = true,
    this.extraMenuItems = const [],
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // The song's identity, not the transport: `isCurrentSong` also matches a
    // copy of the same track from another library, which is exactly what a
    // merged list shows.
    final selected = ref.watch(
      playbackProvider.select((state) => state.isCurrentSong(song)),
    );
    final config = SongMenuConfig(
      queue: queue,
      queueIndex: queueIndex,
      removeLabel: removeLabel,
      onRemove: onRemove,
      showDownload: showDownload,
      showMatchAction: showMatchAction,
      extraItems: extraMenuItems,
    );
    final row = TrackRow(
      title: title ?? song.playing.title,
      subtitle: subtitle ?? songRowSubtitle(ref, song),
      leading: leading,
      leadingWidth: leadingWidth,
      artwork: artwork,
      trailing: trailing,
      trailingAction: showMenu
          ? SongMoreMenuButton(song: song, config: config)
          : null,
      selected: selected,
      onTap: onTap,
    );
    if (!showMenu) return row;
    return SongContextMenu(song: song, config: config, child: row);
  }
}

/// A compact icon + label chip used in detail headers.
class MetaChip extends StatelessWidget {
  const MetaChip({super.key, required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: SolSpace.sm + 2,
        vertical: SolSpace.xs + 1,
      ),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(SolRadius.xs),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: scheme.onSurfaceVariant),
          const SizedBox(width: SolSpace.xs + 2),
          Text(
            label,
            style: theme.textTheme.labelSmall?.copyWith(
              color: scheme.onSurfaceVariant,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

/// The shared shelf-card cover: lifts on hover, draws the hairline and shadow
/// while lifted, and fades in the play badge. The caller supplies the artwork.
class HoverCover extends StatelessWidget {
  const HoverCover({
    super.key,
    required this.hovered,
    required this.child,
    this.showPlayOverlay = true,
  });

  final bool hovered;
  final Widget child;
  final bool showPlayOverlay;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AnimatedScale(
      scale: hovered ? 1.018 : 1,
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOutCubic,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(SolRadius.sm),
          border: Border.all(
            color: scheme.outlineVariant.withValues(alpha: 0.28),
            width: 0.5,
          ),
          boxShadow: hovered
              ? [
                  BoxShadow(
                    color: scheme.shadow.withValues(alpha: 0.22),
                    blurRadius: 18,
                    offset: const Offset(0, 8),
                  ),
                ]
              : null,
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(SolRadius.sm),
          child: Stack(
            fit: StackFit.expand,
            children: [
              child,
              if (showPlayOverlay)
                AnimatedOpacity(
                  opacity: hovered ? 1 : 0,
                  duration: const Duration(milliseconds: 150),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Colors.transparent,
                          Colors.black.withValues(alpha: 0.26),
                        ],
                      ),
                    ),
                    child: Align(
                      alignment: Alignment.bottomLeft,
                      child: Padding(
                        padding: const EdgeInsets.all(SolSpace.sm),
                        child: Container(
                          width: 30,
                          height: 30,
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.58),
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(
                            Symbols.play_arrow_rounded,
                            size: 18,
                            fill: 1,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One compact song row for multi-column shelves, with hover/selection
/// highlighting and the track's context menu.
class CompactSongRow extends ConsumerStatefulWidget {
  final LibrarySong song;
  final List<LibrarySong> queue;
  final int queueIndex;
  final String Function(WidgetRef ref, LibrarySong song) subtitleBuilder;

  const CompactSongRow({
    super.key,
    required this.song,
    required this.queue,
    required this.queueIndex,
    required this.subtitleBuilder,
  });

  @override
  ConsumerState<CompactSongRow> createState() => _CompactSongRowState();
}

class _CompactSongRowState extends ConsumerState<CompactSongRow> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final song = widget.song;
    final selected = ref.watch(
      playbackProvider.select((state) => state.isCurrentSong(song)),
    );
    final config = SongMenuConfig(
      queue: widget.queue,
      queueIndex: widget.queueIndex,
    );

    final row = MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: () => ref
              .read(playbackProvider.notifier)
              .playQueue(widget.queue, startIndex: widget.queueIndex),
          borderRadius: BorderRadius.circular(SolRadius.sm),
          hoverColor: Colors.transparent,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            curve: Curves.easeOutCubic,
            height: 60,
            padding: const EdgeInsets.symmetric(horizontal: SolSpace.xs),
            decoration: BoxDecoration(
              color: selected
                  ? colorScheme.secondaryContainer.withValues(alpha: 0.55)
                  : _hovered
                  ? colorScheme.surfaceContainerHigh.withValues(alpha: 0.45)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(SolRadius.sm),
            ),
            child: Row(
              children: [
                LibraryArtwork(
                  sourceId: song.sourceId,
                  artId: song.artId,
                  size: 44,
                  radius: SolRadius.xs,
                ),
                const SizedBox(width: SolSpace.md),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        song.playing.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                          color: selected
                              ? colorScheme.onSecondaryContainer
                              : colorScheme.onSurface,
                        ),
                      ),
                      Text(
                        widget.subtitleBuilder(ref, song),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: selected
                              ? colorScheme.onSecondaryContainer.withValues(
                                  alpha: 0.8,
                                )
                              : colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                SongMoreMenuButton(song: song, config: config),
              ],
            ),
          ),
        ),
      ),
    );
    return SongContextMenu(song: song, config: config, child: row);
  }
}

/// A circular user avatar with the account's initial as placeholder/fallback.
class UserAvatar extends StatelessWidget {
  const UserAvatar({
    super.key,
    required this.name,
    this.url,
    this.size = 32,
    this.fontSize,
    this.fontWeight = FontWeight.w700,
  });

  final String name;
  final String? url;
  final double size;
  final double? fontSize;
  final FontWeight fontWeight;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final initial = name.isNotEmpty ? name.characters.first.toUpperCase() : '?';
    final fallback = Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      color: scheme.primaryContainer,
      child: Text(
        initial,
        style: TextStyle(
          color: scheme.onPrimaryContainer,
          fontWeight: fontWeight,
          fontSize: fontSize ?? size * 0.42,
        ),
      ),
    );
    if (url == null || url!.isEmpty) return ClipOval(child: fallback);
    return ClipOval(
      child: SizedBox.square(
        dimension: size,
        child: CachedNetworkImage(
          url: url,
          size: size,
          fit: BoxFit.cover,
          placeholder: fallback,
          errorBuilder: (_, _, _) => fallback,
        ),
      ),
    );
  }
}

/// Turns any thrown value into a line the UI can show.
///
/// Server failures carry their own message, and a key when the app diagnosed
/// the failure itself: the key is resolved against the current locale here, so
/// adapters stay free of UI concerns. Anything else is reported without
/// claiming more than we know.
String describeServerError(Object error) {
  if (error is LibraryException) {
    final key = error.messageKey;
    return key == null ? error.message : key.tr(args: error.messageArgs);
  }
  return 'commonLibraryUnreachable'.tr();
}

/// Asks before deleting a playlist the app owns.
Future<bool> confirmDeletePlaylist(
  BuildContext context, {
  required String titleKey,
  required String messageKey,
}) async {
  final agreed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(titleKey.tr()),
      content: Text(messageKey.tr()),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: Text('commonCancel'.tr()),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            foregroundColor: Theme.of(dialogContext).colorScheme.onError,
            backgroundColor: Theme.of(dialogContext).colorScheme.error,
          ),
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: Text('commonDelete'.tr()),
        ),
      ],
    ),
  );
  return agreed == true;
}
