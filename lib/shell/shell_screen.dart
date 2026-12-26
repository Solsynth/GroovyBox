import 'package:auto_route/auto_route.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import 'package:groovy_box/core/pill_surface.dart';
import 'package:groovy_box/core/router.gr.dart';
import 'package:groovy_box/core/responsive.dart';
import 'package:groovy_box/core/tab_navigation.dart';
import 'package:groovy_box/core/theme.dart';
import 'package:groovy_box/library/catalog.dart';
import 'package:groovy_box/library/models.dart';
import 'package:groovy_box/library/providers.dart';
import 'package:groovy_box/player/player.dart';
import 'package:groovy_box/library_sync/providers.dart';
import 'package:groovy_box/shell/tab_destinations.dart';
import 'package:groovy_box/shell/window_frame.dart';
import 'package:groovy_box/solarpass/providers.dart';
import 'package:groovy_box/widgets/artwork.dart';
import 'package:groovy_box/widgets/brand_mark.dart';
import 'package:groovy_box/widgets/cached_image.dart';
import 'package:groovy_box/widgets/now_playing_dock.dart';
import 'package:groovy_box/widgets/scroll_edge_fade.dart';
import 'package:groovy_box/widgets/song_actions.dart';

/// Shell that hosts the root tabs: explore, search, the collection, the play
/// history, and settings.
///
/// Tab state lives in `AutoTabsRouter`, never in local widget state: the wide
/// rail and the compact bottom bar both drive the same router, and each tab
/// keeps its own navigation stack.
///
/// Compact layout: navigation and the now-playing dock *float* over the page
/// as capsules. The page scrolls underneath; pages reserve clearance
/// themselves via
/// `solBottomChromeInset`.
///
/// Wide layout: the rail is a solid column beside the page, exactly like
/// Solian's — no second navigation surface and no divider.
@RoutePage()
class ShellScreen extends StatelessWidget {
  const ShellScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Consumer(
      builder: (context, ref, _) {
        // The transport is created with the shell, not with the dock, so audio
        // starts the moment the window does and keeps running when the dock is
        // rebuilt.
        ref.read(playbackProvider);
        ref.read(solarpassScrobblerProvider);
        // Library sync travels between devices without being asked — carrying
        // play history, library metadata, and Solink favourites together.
        ref.read(librarySyncAutoProvider);

        return AutoTabsRouter(
          // Each tab is an `AutoRouter` with its own stack, so pushing an
          // album or playlist inside a tab keeps the shell — and the
          // now-playing capsule that floats in it — on screen.
          routes: const [
            ExploreTab(),
            SearchTab(),
            LibraryTab(),
            ProfileTab(),
            SettingsTab(),
          ],
          duration: const Duration(milliseconds: 320),
          builder: (context, child) => _ShellFrame(child: child),
        );
      },
    );
  }
}

class _ShellFrame extends ConsumerStatefulWidget {
  final Widget child;

  const _ShellFrame({required this.child});

  @override
  ConsumerState<_ShellFrame> createState() => _ShellFrameState();
}

class _ShellFrameState extends ConsumerState<_ShellFrame> {
  /// User-chosen sidebar expansion override; null follows window width
  /// ([kExpandedRailThreshold]).
  bool? _railExpandedOverride;

  @override
  Widget build(BuildContext context) {
    final tabs = AutoTabsRouter.of(context);
    final isDesktop = DesktopWindowFrame.isPlatformDesktop;
    final windowWidth = MediaQuery.sizeOf(context).width;
    final railExpanded =
        _railExpandedOverride ?? (windowWidth >= kExpandedRailThreshold);
    // One measurement for every page under the shell: the dock and the tab
    // capsule float over them, so each page only has to reserve this at the
    // end of its scroll. Watched here rather than per page — the number
    // changes when a song starts or ends, and no page should have to know
    // that the dock exists to get its last row back above it.
    final hasSong = ref.watch(
      playbackProvider.select((state) => state.current != null),
    );
    final chrome = solChromeGeometry(context, dockVisible: hasSong);
    final page = SolChromeInset(
      inset: chrome.inset,
      barOffset: chrome.barOffset,
      child: Stack(
        children: [
          widget.child,
          // Mounted for keeps: the dock folds itself away when nothing
          // is playing, so the frame never swaps it out from under that
          // animation.
          const Positioned(
            bottom: SolSpace.sm,
            left: SolSpace.sm,
            right: SolSpace.sm,
            child: NowPlayingDock(),
          ),
        ],
      ),
    );

    // The compact layout's dock and tab capsule live in one bottom column
    // rather than in `page`, so its page gets the same published measurement
    // without the wide layout's floating stack.
    final compactPage = SolChromeInset(
      inset: chrome.inset,
      barOffset: chrome.barOffset,
      child: widget.child,
    );

    if (isWideScreen(context)) {
      final colorScheme = Theme.of(context).colorScheme;
      return Scaffold(
        // The strip above [SafeArea] — an iPad's status bar, a tablet's
        // camera cutout — is the rail's own card, not the page's paper: it
        // sits above the navigation column, and the desktop title band is
        // the same tone. Painted by the Scaffold so the inset is filled
        // edge to edge, rail included.
        backgroundColor: colorScheme.surfaceContainer,
        body: SafeArea(
          // Desktop windows have no notch and already sit inside the title
          // bar.
          top: !isDesktop,
          bottom: false,
          child: Row(
            children: [
              _WideRail(
                selectedIndex: tabs.activeIndex,
                expanded: railExpanded,
                onToggleExpanded: () => setState(() {
                  _railExpandedOverride = !railExpanded;
                }),
                onSelected: tabs.setActiveIndex,
                onQuickSearch: (query) {
                  ref.read(pendingSearchQueryProvider.notifier).submit(query);
                  final searchIdx = allTabDestinations.indexWhere(
                    (d) => d.id == 'search',
                  );
                  if (searchIdx >= 0) {
                    tabs.setActiveIndex(
                      allTabDestinations[searchIdx].routeIndex,
                    );
                  }
                },
                onOpenFavourite: (fav) => _openFavourite(tabs, fav),
                onPushRoute: (route) =>
                    (tabs.stackRouterOfIndex(tabs.activeIndex) ??
                            context.router)
                        .push(route),
              ),
              Expanded(
                child: ColoredBox(
                  color: colorScheme.surfaceContainer,
                  child: ClipRRect(
                    borderRadius: const BorderRadius.all(Radius.circular(12)),
                    child: ColoredBox(color: colorScheme.surface, child: page),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Scaffold(
      body: SafeArea(
        // Let pages paint edge-to-edge behind the status bar (for full-bleed
        // ambient headers like the artist backdrop); [PageScrollView] and
        // [PageListView] reserve the top inset for their scrolling content.
        top: false,
        bottom: false,
        child: Stack(
          children: [
            Positioned.fill(child: compactPage),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              // The dock and the tab capsule float over the same page plane,
              // so they share one backdrop capture instead of paying for a
              // full-screen readback each.
              child: BackdropGroup(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const NowPlayingDock(),
                    _PillBottomNav(
                      selectedIndex: _bottomIndexFor(tabs.activeIndex),
                      onSelected: (index) {
                        final destination = bottomBarDestinations[index];
                        tabs.setActiveIndex(destination.routeIndex);
                      },
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// The bottom bar carries a subset of destinations, so the router's active
  /// index has to be mapped onto the bar's own index.
  int _bottomIndexFor(int routeIndex) {
    final index = bottomBarDestinations.indexWhere(
      (destination) => destination.routeIndex == routeIndex,
    );
    return index < 0 ? 0 : index;
  }

  /// Opens a favourite collection inside the active tab's navigation stack so
  /// the shell and now-playing dock stay on screen.
  void _openFavourite(TabsRouter tabs, CollectionFavourite fav) {
    final router = tabs.stackRouterOfIndex(tabs.activeIndex) ?? context.router;
    switch (fav.kind) {
      case FavouriteKind.album:
        router.push(
          AlbumDetailRoute(
            sourceId: fav.sourceId,
            albumId: fav.id,
            albumName: fav.name,
          ),
        );
      case FavouriteKind.artist:
        router.push(
          ArtistDetailRoute(
            sourceId: fav.sourceId,
            artistId: fav.id,
            artistName: fav.name,
          ),
        );
      case FavouriteKind.playlist:
        if (fav.sourceId == kSolinkSourceId) {
          router.push(
            PulsarPlaylistDetailRoute(
              playlistId: fav.id,
              playlistName: fav.name,
            ),
          );
        } else {
          router.push(
            PlaylistDetailRoute(
              sourceId: fav.sourceId,
              playlistId: fav.id,
              playlistName: fav.name,
            ),
          );
        }
      case FavouriteKind.track:
        break;
    }
  }
}

/// The wide layout's navigation sidebar: collapses to a compact icon rail
/// ([kWideRailWidth]) or expands into a desktop sidebar ([kExpandedRailWidth])
/// with labels, a quick search bar, and the user's favourites.
class _WideRail extends ConsumerStatefulWidget {
  final int selectedIndex;
  final bool expanded;
  final VoidCallback onToggleExpanded;
  final ValueChanged<int> onSelected;
  final ValueChanged<String> onQuickSearch;
  final ValueChanged<CollectionFavourite> onOpenFavourite;
  final ValueChanged<PageRouteInfo> onPushRoute;

  const _WideRail({
    required this.selectedIndex,
    required this.expanded,
    required this.onToggleExpanded,
    required this.onSelected,
    required this.onQuickSearch,
    required this.onOpenFavourite,
    required this.onPushRoute,
  });

  @override
  ConsumerState<_WideRail> createState() => _WideRailState();
}

class _WideRailState extends ConsumerState<_WideRail> {
  final _searchController = TextEditingController();
  String _draft = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _submitSearch(String value) {
    final term = value.trim();
    if (term.isEmpty) return;
    widget.onQuickSearch(term);
    _searchController.clear();
    setState(() => _draft = '');
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final destinations = allTabDestinations;
    final railIndex = destinations.indexWhere(
      (destination) => destination.routeIndex == widget.selectedIndex,
    );
    final expanded = widget.expanded;

    return AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      width: expanded ? kExpandedRailWidth : kWideRailWidth,
      // Flush to the page: the same paper, one step deeper, and no divider.
      decoration: BoxDecoration(color: colorScheme.surfaceContainer),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        // In collapsed mode, tapping any empty space on the rail expands it;
        // destination pills and buttons still win their own taps.
        onTap: !expanded ? widget.onToggleExpanded : null,
        child: MouseRegion(
          cursor: !expanded ? SystemMouseCursors.click : MouseCursor.defer,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final showExpanded = expanded && constraints.maxWidth >= 180;
              return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Header: brand mark, optional app title, and sidebar toggle.
              SizedBox(
                height: 56,
                child: Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: showExpanded ? SolSpace.md : SolSpace.sm,
                  ),
                  child: showExpanded
                      ? Row(
                          children: [
                            const SizedBox(width: SolSpace.xs),
                            const _RailWordmark(),
                            const SizedBox(width: SolSpace.sm),
                            Expanded(
                              child: Text(
                                'GroovyBox',
                                maxLines: 1,
                                overflow: TextOverflow.clip,
                                style: theme.textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: -0.3,
                                ),
                              ),
                            ),
                            IconButton(
                              tooltip: 'railCollapse'.tr(),
                              visualDensity: VisualDensity.compact,
                              iconSize: 20,
                              onPressed: widget.onToggleExpanded,
                              icon: Icon(
                                Symbols.left_panel_close_rounded,
                                color: colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        )
                      : Center(
                          child: Tooltip(
                            message: 'railExpand'.tr(),
                            child: InkWell(
                              onTap: widget.onToggleExpanded,
                              borderRadius: BorderRadius.circular(SolRadius.sm),
                              child: const Padding(
                                padding: EdgeInsets.all(SolSpace.xs),
                                child: _RailWordmark(),
                              ),
                            ),
                          ),
                        ),
                ),
              ),
              // Quick search bar in expanded mode.
              if (showExpanded)
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    SolSpace.md,
                    0,
                    SolSpace.md,
                    SolSpace.sm,
                  ),
                  child: _RailQuickSearch(
                    controller: _searchController,
                    draft: _draft,
                    onChanged: (v) => setState(() => _draft = v),
                    onSubmitted: _submitSearch,
                    onClear: () {
                      _searchController.clear();
                      setState(() => _draft = '');
                    },
                  ),
                ),
              Expanded(
                child: ScrollEdgeFade(
                  extent: 24,
                  builder: (context, scrollController) => ListView(
                    controller: scrollController,
                    padding: EdgeInsets.symmetric(
                      horizontal: showExpanded ? SolSpace.md : SolSpace.sm,
                      vertical: SolSpace.xs,
                    ),
                    children: [
                      for (var i = 0; i < destinations.length; i++) ...[
                        _RailDestination(
                          destination: destinations[i],
                          selected: i == (railIndex < 0 ? 0 : railIndex),
                          expanded: showExpanded,
                          onTap: () =>
                              widget.onSelected(destinations[i].routeIndex),
                        ),
                        const SizedBox(height: SolSpace.xs),
                      ],
                      if (showExpanded) ...[
                        _RailActionRow(
                          icon: Symbols.download_done_rounded,
                          label: 'downloadsTitle'.tr(),
                          onTap: () => widget.onPushRoute(
                            const DownloadsRoute(),
                          ),
                        ),
                        const SizedBox(height: SolSpace.md),
                        const _RailQuickPlaySection(),
                        const SizedBox(height: SolSpace.md),
                        _RailPlaylistsSection(onPushRoute: widget.onPushRoute),
                        const SizedBox(height: SolSpace.md),
                        _RailFavouritesSection(
                          onOpenFavourite: widget.onOpenFavourite,
                          onPushRoute: widget.onPushRoute,
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              if (!showExpanded)
                Padding(
                  padding: const EdgeInsets.only(bottom: SolSpace.md),
                  child: Center(
                    child: IconButton(
                      tooltip: 'railExpand'.tr(),
                      visualDensity: VisualDensity.compact,
                      iconSize: 20,
                      onPressed: widget.onToggleExpanded,
                      icon: Icon(
                        Symbols.left_panel_open_rounded,
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
        ),
      ),
    );
  }
}

/// Compact quick-search field embedded at the top of the expanded sidebar.
class _RailQuickSearch extends StatelessWidget {
  final TextEditingController controller;
  final String draft;
  final ValueChanged<String> onChanged;
  final ValueChanged<String> onSubmitted;
  final VoidCallback onClear;

  const _RailQuickSearch({
    required this.controller,
    required this.draft,
    required this.onChanged,
    required this.onSubmitted,
    required this.onClear,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return SizedBox(
      height: 36,
      child: TextField(
        controller: controller,
        onChanged: onChanged,
        onSubmitted: onSubmitted,
        textInputAction: TextInputAction.search,
        style: theme.textTheme.bodySmall?.copyWith(
          color: colorScheme.onSurface,
          fontSize: 13,
        ),
        decoration: InputDecoration(
          hintText: 'railQuickSearchHint'.tr(),
          hintStyle: theme.textTheme.bodySmall?.copyWith(
            color: colorScheme.onSurfaceVariant.withValues(alpha: 0.72),
            fontSize: 13,
          ),
          filled: true,
          fillColor: colorScheme.surfaceContainerHigh.withValues(alpha: 0.75),
          isDense: true,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: SolSpace.sm,
            vertical: 8,
          ),
          prefixIcon: Icon(
            Symbols.search_rounded,
            size: 17,
            color: colorScheme.onSurfaceVariant,
          ),
          prefixIconConstraints: const BoxConstraints(
            minWidth: 34,
            minHeight: 36,
          ),
          suffixIcon: draft.isEmpty
              ? null
              : IconButton(
                  tooltip: 'commonClear'.tr(),
                  padding: EdgeInsets.zero,
                  iconSize: 15,
                  onPressed: onClear,
                  icon: const Icon(Symbols.close_rounded),
                ),
          suffixIconConstraints: const BoxConstraints(
            minWidth: 30,
            minHeight: 36,
          ),
          border: OutlineInputBorder(
            borderRadius: SolRadius.pillRadius,
            borderSide: BorderSide(
              color: colorScheme.outlineVariant.withValues(alpha: 0.25),
              width: 0.7,
            ),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: SolRadius.pillRadius,
            borderSide: BorderSide(
              color: colorScheme.outlineVariant.withValues(alpha: 0.25),
              width: 0.7,
            ),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: SolRadius.pillRadius,
            borderSide: BorderSide(
              color: colorScheme.primary.withValues(alpha: 0.7),
              width: 1.2,
            ),
          ),
        ),
      ),
    );
  }
}

/// A single quiet sidebar row styled identically to [_RailDestination] in
/// expanded mode so icons and labels share one vertical alignment axis.
class _RailActionRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  const _RailActionRow({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(SolRadius.sm),
        child: Container(
          height: 40,
          padding: const EdgeInsets.symmetric(horizontal: SolSpace.md),
          child: Row(
            children: [
              Icon(icon, size: 20, color: colorScheme.onSurfaceVariant),
              const SizedBox(width: SolSpace.md),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: colorScheme.onSurfaceVariant,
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

/// Quick-play actions inside the expanded desktop sidebar, styled with the
/// same calm row rhythm and icon alignment as the primary navigation entries.
class _RailQuickPlaySection extends StatelessWidget {
  const _RailQuickPlaySection();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            SolSpace.md,
            0,
            SolSpace.md,
            SolSpace.xs,
          ),
          child: Text(
            'railQuickPlayTitle'.tr(),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.labelSmall?.copyWith(
              color: colorScheme.onSurfaceVariant.withValues(alpha: 0.72),
              fontWeight: FontWeight.w700,
              letterSpacing: 0.4,
            ),
          ),
        ),
        _RailActionRow(
          icon: Symbols.shuffle_rounded,
          label: 'libraryShuffleAll'.tr(),
          onTap: () => SongActionsRunner.shuffleLibrary(context),
        ),
        const SizedBox(height: SolSpace.xxs),
        _RailActionRow(
          icon: Symbols.auto_awesome_rounded,
          label: 'railSmartMix'.tr(),
          onTap: () => SongActionsRunner.playSmartMix(context),
        ),
      ],
    );
  }
}

/// Compact list of the user's playlists (device + server) inside the expanded
/// desktop sidebar for one-click access from any tab.
class _RailPlaylistsSection extends ConsumerWidget {
  final ValueChanged<PageRouteInfo> onPushRoute;

  const _RailPlaylistsSection({required this.onPushRoute});

  static const _maxPlaylists = 8;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final owned =
        ref.watch(ownedPlaylistsProvider).value ?? const <OwnedPlaylist>[];
    final server =
        ref.watch(playlistsProvider).value ?? const <LibraryPlaylist>[];

    if (owned.isEmpty && server.isEmpty) return const SizedBox.shrink();

    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final shownOwned = owned.take(_maxPlaylists).toList();
    final remaining = (_maxPlaylists - shownOwned.length).clamp(
      0,
      _maxPlaylists,
    );
    final shownServer = server.take(remaining).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            SolSpace.md,
            SolSpace.xs,
            SolSpace.md,
            SolSpace.xs,
          ),
          child: Row(
            children: [
              Icon(
                Symbols.queue_music_rounded,
                size: 14,
                color: colorScheme.onSurfaceVariant.withValues(alpha: 0.72),
              ),
              const SizedBox(width: SolSpace.xs),
              Expanded(
                child: Text(
                  'railPlaylistsTitle'.tr(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: colorScheme.onSurfaceVariant.withValues(alpha: 0.72),
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.4,
                  ),
                ),
              ),
            ],
          ),
        ),
        for (final playlist in shownOwned)
          _RailPlaylistTile(
            title: playlist.name,
            subtitle: playlist.trackCount > 0
                ? 'playlistsTrackCount'.plural(playlist.trackCount)
                : null,
            leading: playlist.artId != null
                ? LibraryArtwork(
                    sourceId: playlist.artId!.sourceId,
                    artId: playlist.artId!.artId,
                    size: 28,
                    radius: 6,
                    fallbackIcon: Symbols.queue_music_rounded,
                  )
                : Container(
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(
                      color: colorScheme.surfaceContainerHigh,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Icon(
                      Symbols.queue_music_rounded,
                      size: 16,
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
            onTap: () => onPushRoute(
              OwnedPlaylistDetailRoute(
                playlistId: playlist.id,
                playlistName: playlist.name,
              ),
            ),
          ),
        for (final playlist in shownServer)
          _RailPlaylistTile(
            title: playlist.name,
            subtitle: playlist.owner,
            leading: LibraryArtwork(
              sourceId: playlist.sourceId,
              artId: playlist.artId,
              size: 28,
              radius: 6,
              fallbackIcon: Symbols.queue_music_rounded,
            ),
            onTap: () => onPushRoute(
              PlaylistDetailRoute(
                sourceId: playlist.sourceId,
                playlistId: playlist.id,
                playlistName: playlist.name,
              ),
            ),
          ),
      ],
    );
  }
}

class _RailPlaylistTile extends StatelessWidget {
  final String title;
  final String? subtitle;
  final Widget leading;
  final VoidCallback onTap;

  const _RailPlaylistTile({
    required this.title,
    this.subtitle,
    required this.leading,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(SolRadius.sm),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: SolSpace.md,
            vertical: 6,
          ),
          child: Row(
            children: [
              leading,
              const SizedBox(width: SolSpace.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontWeight: FontWeight.w600,
                        color: colorScheme.onSurface,
                        height: 1.2,
                      ),
                    ),
                    if (subtitle != null && subtitle!.isNotEmpty)
                      Text(
                        subtitle!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                          fontSize: 11,
                          height: 1.2,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Curated slice of the user's favourite albums, artists, playlists, and tracks
/// shown inside the expanded desktop sidebar.
class _RailFavouritesSection extends ConsumerWidget {
  final ValueChanged<CollectionFavourite> onOpenFavourite;
  final ValueChanged<PageRouteInfo> onPushRoute;

  const _RailFavouritesSection({
    required this.onOpenFavourite,
    required this.onPushRoute,
  });

  static const _maxCollections = 16;
  static const _maxTracks = 12;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final signedIn = ref.watch(solarpassSessionProvider).value != null;
    final collections =
        ref.watch(libraryFavouriteCollectionsProvider).value ??
        const <CollectionFavourite>[];
    final favSongs =
        ref.watch(recentFavouriteSongsProvider).value ?? const <LibrarySong>[];

    final shownCollections = collections.take(_maxCollections).toList();
    final shownTracks = favSongs.take(_maxTracks).toList();

    if (shownCollections.isEmpty && shownTracks.isEmpty && !signedIn) {
      return const SizedBox.shrink();
    }

    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final totalCount = collections.length + favSongs.length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: signedIn
                ? () => onPushRoute(const SolinkFavouritesRoute())
                : null,
            borderRadius: BorderRadius.circular(SolRadius.sm),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                SolSpace.md,
                SolSpace.xs,
                SolSpace.md,
                SolSpace.xs,
              ),
              child: Row(
                children: [
                  Icon(
                    Symbols.favorite_rounded,
                    size: 14,
                    fill: 1,
                    color: colorScheme.onSurfaceVariant.withValues(alpha: 0.72),
                  ),
                  const SizedBox(width: SolSpace.xs),
                  Expanded(
                    child: Text(
                      'railFavouritesTitle'.tr(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: colorScheme.onSurfaceVariant.withValues(
                          alpha: 0.72,
                        ),
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.4,
                      ),
                    ),
                  ),
                  if (totalCount > 0)
                    Text(
                      '$totalCount',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: colorScheme.onSurfaceVariant.withValues(
                          alpha: 0.65,
                        ),
                        fontSize: 11,
                      ),
                    ),
                  if (signedIn) ...[
                    const SizedBox(width: 2),
                    Icon(
                      Symbols.chevron_right_rounded,
                      size: 15,
                      color: colorScheme.onSurfaceVariant.withValues(
                        alpha: 0.65,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
        for (final fav in shownCollections)
          _RailFavouriteCollectionTile(
            favourite: fav,
            onTap: () => onOpenFavourite(fav),
          ),
        for (var i = 0; i < shownTracks.length; i++)
          _RailFavouriteTrackTile(
            song: shownTracks[i],
            onTap: () => ref
                .read(playbackProvider.notifier)
                .playQueue(favSongs, startIndex: i),
          ),
      ],
    );
  }
}

class _RailFavouriteCollectionTile extends StatelessWidget {
  final CollectionFavourite favourite;
  final VoidCallback onTap;

  const _RailFavouriteCollectionTile({
    required this.favourite,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isArtist = favourite.kind == FavouriteKind.artist;
    final fallbackIcon = switch (favourite.kind) {
      FavouriteKind.album => Symbols.album_rounded,
      FavouriteKind.artist => Symbols.person_rounded,
      FavouriteKind.playlist => Symbols.queue_music_rounded,
      FavouriteKind.track => Symbols.music_note_rounded,
    };

    Widget cover;
    if (favourite.artworkUrl != null && favourite.artworkUrl!.isNotEmpty) {
      cover = ClipRRect(
        borderRadius: BorderRadius.circular(isArtist ? 14 : 6),
        child: CachedNetworkImage(
          url: favourite.artworkUrl!,
          size: 28,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => LibraryArtwork(
            sourceId: favourite.sourceId,
            artId: favourite.artId,
            size: 28,
            radius: isArtist ? 14 : 6,
            fallbackIcon: fallbackIcon,
          ),
        ),
      );
    } else {
      cover = LibraryArtwork(
        sourceId: favourite.sourceId,
        artId: favourite.artId,
        size: 28,
        radius: isArtist ? 14 : 6,
        fallbackIcon: fallbackIcon,
      );
    }

    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(SolRadius.sm),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: SolSpace.md,
            vertical: 6,
          ),
          child: Row(
            children: [
              cover,
              const SizedBox(width: SolSpace.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      favourite.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontWeight: FontWeight.w600,
                        color: colorScheme.onSurface,
                        height: 1.2,
                      ),
                    ),
                    if (favourite.subtitle != null &&
                        favourite.subtitle!.isNotEmpty)
                      Text(
                        favourite.subtitle!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                          fontSize: 11,
                          height: 1.2,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RailFavouriteTrackTile extends StatelessWidget {
  final LibrarySong song;
  final VoidCallback onTap;

  const _RailFavouriteTrackTile({required this.song, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(SolRadius.sm),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: SolSpace.md,
            vertical: 6,
          ),
          child: Row(
            children: [
              LibraryArtwork(
                sourceId: song.sourceId,
                artId: song.artId,
                size: 28,
                radius: 6,
              ),
              const SizedBox(width: SolSpace.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      song.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontWeight: FontWeight.w600,
                        color: colorScheme.onSurface,
                        height: 1.2,
                      ),
                    ),
                    if (song.artist != null && song.artist!.isNotEmpty)
                      Text(
                        song.artist!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                          fontSize: 11,
                          height: 1.2,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The app's mark at the top of the rail: the icon itself, at the size a
/// column can carry. It is the only place the brand is drawn in the shell, so
/// the icon — not a glyph from an icon font — has to be what says it.
class _RailWordmark extends StatelessWidget {
  const _RailWordmark();

  @override
  Widget build(BuildContext context) {
    return const BrandMark(size: 28);
  }
}

/// One destination in the rail. Selection is a tonal pill behind the row, so
/// the rail needs no indicator bar and no divider to say where you are.
class _RailDestination extends StatelessWidget {
  final TabDestination destination;
  final bool selected;
  final bool expanded;
  final VoidCallback onTap;

  const _RailDestination({
    required this.destination,
    required this.selected,
    required this.expanded,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    final iconWidget = Icon(
      selected ? destination.selectedIcon : destination.icon,
      size: expanded ? 20 : 22,
      fill: selected ? 1 : 0,
      color: selected
          ? colorScheme.onSecondaryContainer
          : colorScheme.onSurfaceVariant,
    );

    final row = Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(
          expanded ? SolRadius.sm : SolRadius.md,
        ),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          height: expanded ? 40 : 48,
          padding: expanded
              ? const EdgeInsets.symmetric(horizontal: SolSpace.md)
              : EdgeInsets.zero,
          decoration: BoxDecoration(
            color: selected
                ? colorScheme.secondaryContainer.withValues(alpha: 0.72)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(
              expanded ? SolRadius.sm : SolRadius.md,
            ),
          ),
          child: expanded
              ? Row(
                  children: [
                    iconWidget,
                    const SizedBox(width: SolSpace.md),
                    Expanded(
                      child: Text(
                        destination.label,
                        maxLines: 1,
                        overflow: TextOverflow.clip,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: selected
                              ? FontWeight.w700
                              : FontWeight.w600,
                          color: selected
                              ? colorScheme.onSecondaryContainer
                              : colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ],
                )
              : Center(child: iconWidget),
        ),
      ),
    );

    if (expanded) return row;
    return Tooltip(
      message: destination.label,
      waitDuration: const Duration(milliseconds: 500),
      child: row,
    );
  }
}

/// Floating capsule bar for the compact layout.
///
/// Each side is inset from the viewport, and the home-indicator inset is spent
/// below the capsule instead of inside it, so the bar floats clear of the
/// system chrome and the page keeps scrolling underneath the dock.
///
/// It holds the tabs and nothing else. Settings is reached from the Browse
/// header's gear, which is also where the wide layout offers it in the rail —
/// a second gear a few pixels lower was the same button twice.
class _PillBottomNav extends StatelessWidget {
  final int selectedIndex;
  final ValueChanged<int> onSelected;

  const _PillBottomNav({required this.selectedIndex, required this.onSelected});

  @override
  Widget build(BuildContext context) {
    final safeBottom = MediaQuery.viewPaddingOf(context).bottom;

    return Padding(
      padding: EdgeInsets.fromLTRB(
        kChromeGutter,
        SolSpace.sm,
        kChromeGutter,
        kChromeGutter + safeBottom,
      ),
      child: PillSurface(
        radius: SolRadius.pillRadius,
        contentPadding: const EdgeInsets.symmetric(horizontal: SolSpace.sm),
        child: SizedBox(
          height: kBottomNavHeight,
          child: Row(
            children: [
              for (var i = 0; i < bottomBarDestinations.length; i++)
                Expanded(
                  child: _NavCapsuleButton(
                    destination: bottomBarDestinations[i],
                    selected: selectedIndex == i,
                    onTap: () => onSelected(i),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One tab in the floating bar: the selected tab paints a full-height stadium
/// that fills almost the whole slot, so the selection reads as a pill of its
/// own rather than a small dot behind the icon.
class _NavCapsuleButton extends StatelessWidget {
  final TabDestination destination;
  final bool selected;
  final VoidCallback onTap;

  const _NavCapsuleButton({
    required this.destination,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      selected: selected,
      label: destination.label,
      child: Tooltip(
        message: destination.label,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 3),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOutCubic,
            decoration: BoxDecoration(
              color: selected
                  ? colorScheme.secondaryContainer
                  : Colors.transparent,
              borderRadius: SolRadius.pillRadius,
            ),
            child: Material(
              type: MaterialType.transparency,
              child: InkWell(
                borderRadius: SolRadius.pillRadius,
                onTap: onTap,
                child: Center(
                  child: Icon(
                    selected ? destination.selectedIcon : destination.icon,
                    size: 22,
                    fill: selected ? 1 : 0,
                    color: selected
                        ? colorScheme.onSecondaryContainer
                        : colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
