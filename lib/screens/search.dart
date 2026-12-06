import 'dart:async';

import 'package:auto_route/auto_route.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:groovy_box/core/responsive.dart';
import 'package:groovy_box/core/router.gr.dart';
import 'package:groovy_box/core/theme.dart';
import 'package:groovy_box/library/models.dart';
import 'package:groovy_box/library/providers.dart';
import 'package:groovy_box/library/source.dart';
import 'package:groovy_box/library/track_identity.dart';
import 'package:groovy_box/player/player.dart';
import 'package:groovy_box/pulsar/providers.dart';
import 'package:groovy_box/screens/albums.dart';
import 'package:groovy_box/widgets/artwork.dart';
import 'package:groovy_box/widgets/cached_image.dart';
import 'package:groovy_box/widgets/collection_menu.dart';
import 'package:groovy_box/widgets/common.dart';
import 'package:groovy_box/widgets/format.dart';
import 'package:groovy_box/widgets/hover_horizontal_scroll_list.dart';
import 'package:groovy_box/widgets/library_icon.dart';
import 'package:groovy_box/widgets/playlist_detail_ui.dart';
import 'package:groovy_box/widgets/section.dart';
import 'package:groovy_box/widgets/song_menu.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

/// The two questions a search asks, kept apart because their answers differ
/// in kind: one is music the user already has, the other is music they could
/// get.
enum _SearchTab { library, explore }

/// One field, two tabs.
///
/// The field is shared and the tabs are the split. Library asks only what
/// the connected libraries **hold**; Explore asks their stores and drops
/// everything the library already answers with, so a track cannot appear on
/// both tabs and "Explore" never offers the user their own music.
@RoutePage()
class SearchScreen extends ConsumerStatefulWidget {
  const SearchScreen({super.key});

  @override
  ConsumerState<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends ConsumerState<SearchScreen> {
  final _controller = TextEditingController();

  /// What the field holds, and what the page has actually asked for.
  ///
  /// The field must never lag a keystroke; the query may, because every
  /// change is a provider key and a store request.
  String _draft = '';
  String _query = '';
  Timer? _debounce;

  _SearchTab _tab = _SearchTab.library;

  /// Long enough to swallow the gaps inside a typed word.
  static const _searchDelay = Duration(milliseconds: 260);

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _onChanged(String value) {
    setState(() => _draft = value);
    final term = value.trim();
    if (term.isEmpty) {
      _debounce?.cancel();
      if (_query.isNotEmpty) setState(() => _query = '');
      return;
    }
    _debounce?.cancel();
    _debounce = Timer(_searchDelay, () {
      if (!mounted || _query == term) return;
      setState(() => _query = term);
    });
  }

  @override
  Widget build(BuildContext context) {
    final excluded = ref.watch(searchExcludedSourcesProvider);
    final allSources = ref.watch(librarySourcesWithLocalProvider);
    final allStores = ref.watch(extendableSourcesProvider);
    final sources = [
      for (final source in allSources)
        if (!excluded.contains(source.id)) source,
    ];
    final stores = [
      for (final source in allStores)
        if (!excluded.contains(source.id)) source,
    ];

    return Scaffold(
      body: ContentFrame(
        child: PageScrollView(
          slivers: [
            SliverToBoxAdapter(
              child: _SearchTopHeader(
                controller: _controller,
                draft: _draft,
                tab: _tab,
                onChanged: _onChanged,
                onClear: () {
                  _controller.clear();
                  _onChanged('');
                },
                onTabChanged: (next) => setState(() => _tab = next),
              ),
            ),
            if (allSources.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: EmptyState(
                  icon: Symbols.library_music_rounded,
                  title: 'searchNoLibrariesTitle'.tr(),
                  message: 'searchNoLibraries'.tr(),
                  action: FilledButton.icon(
                    onPressed: () => context.router.push(const SetupRoute()),
                    icon: const Icon(Symbols.add_rounded, size: 18),
                    label: Text('searchConnect').tr(),
                  ),
                ),
              )
            else if (sources.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: EmptyState(
                  icon: Symbols.filter_alt_off_rounded,
                  title: 'searchAllExcludedTitle'.tr(),
                  message: 'searchAllExcluded'.tr(),
                  action: FilledButton.icon(
                    onPressed: () => ref
                        .read(searchExcludedSourcesProvider.notifier)
                        .includeAll(),
                    icon: const Icon(Symbols.filter_alt_rounded, size: 18),
                    label: Text('searchSourcesIncludeAll').tr(),
                  ),
                ),
              )
            else if (_query.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: FadeSlideEntrance(
                  key: ValueKey('idle:$_tab'),
                  duration: const Duration(milliseconds: 300),
                  offsetY: 10,
                  child: EmptyState(
                    icon: _tab == _SearchTab.library
                        ? Symbols.manage_search_rounded
                        : Symbols.travel_explore_rounded,
                    title: _tab == _SearchTab.library
                        ? 'searchIdleTitle'.tr()
                        : 'searchExploreIdleTitle'.tr(),
                    message: _tab == _SearchTab.library
                        ? 'searchIdleMessage'.tr()
                        : 'searchExploreIdleMessage'.tr(),
                  ),
                ),
              )
            else if (_tab == _SearchTab.library)
              _LibraryResults(query: _query)
            else ...[
              if (stores.isEmpty)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(
                      SolSpace.xxl,
                      SolSpace.sm,
                      SolSpace.xxl,
                      SolSpace.md,
                    ),
                    child: Text(
                      allStores.isEmpty
                          ? 'searchStoresUnavailable'.tr()
                          : 'searchStoresAllExcluded'.tr(),
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                )
              else
                _ExploreResults(query: _query),
            ],
          ],
        ),
      ),
    );
  }
}

/// Apple Music-inspired search header: a pill-shaped [SearchBar], the source
/// filter and a segmented scope switcher (`Library` | `Explore`) sharing one
/// row at every width. On the narrowest screens the switcher drops its labels
/// for icons so the field keeps room to breathe.
class _SearchTopHeader extends StatelessWidget {
  final TextEditingController controller;
  final String draft;
  final _SearchTab tab;
  final ValueChanged<String> onChanged;
  final VoidCallback onClear;
  final ValueChanged<_SearchTab> onTabChanged;

  const _SearchTopHeader({
    required this.controller,
    required this.draft,
    required this.tab,
    required this.onChanged,
    required this.onClear,
    required this.onTabChanged,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final width = MediaQuery.sizeOf(context).width;
    final narrow = width < 600;
    final iconOnly = width < 420;

    final searchField = SearchBar(
      controller: controller,
      hintText: 'searchPlaceholder'.tr(),
      leading: Icon(
        Symbols.search_rounded,
        size: 20,
        color: colorScheme.onSurfaceVariant,
      ),
      constraints: const BoxConstraints(minHeight: 44, maxHeight: 44),
      elevation: const WidgetStatePropertyAll(0),
      backgroundColor: WidgetStatePropertyAll(
        colorScheme.surfaceContainerHigh.withValues(alpha: 0.78),
      ),
      side: WidgetStatePropertyAll(
        BorderSide(
          color: colorScheme.outlineVariant.withValues(alpha: 0.28),
          width: 0.8,
        ),
      ),
      shape: const WidgetStatePropertyAll(StadiumBorder()),
      padding: const WidgetStatePropertyAll(
        EdgeInsets.symmetric(horizontal: SolSpace.md),
      ),
      textStyle: WidgetStatePropertyAll(
        theme.textTheme.bodyMedium?.copyWith(fontSize: 14),
      ),
      hintStyle: WidgetStatePropertyAll(
        theme.textTheme.bodyMedium?.copyWith(
          fontSize: 14,
          color: colorScheme.onSurfaceVariant.withValues(alpha: 0.75),
        ),
      ),
      trailing: [
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 160),
          transitionBuilder: (child, anim) => ScaleTransition(
            scale: anim,
            child: FadeTransition(opacity: anim, child: child),
          ),
          child: draft.isEmpty
              ? const SizedBox.shrink(key: ValueKey('empty'))
              : IconButton(
                  key: const ValueKey('clear'),
                  tooltip: 'commonClear'.tr(),
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints.tightFor(
                    width: 30,
                    height: 30,
                  ),
                  iconSize: 18,
                  onPressed: onClear,
                  icon: const Icon(Symbols.close_rounded),
                ),
        ),
      ],
      onChanged: onChanged,
    );

    final switcher = _SearchScopePill(
      selected: tab,
      onChanged: onTabChanged,
      compact: narrow,
      iconOnly: iconOnly,
    );

    return Padding(
      padding: EdgeInsets.fromLTRB(
        narrow ? SolSpace.page : SolSpace.pageWide,
        SolSpace.lg,
        narrow ? SolSpace.page : SolSpace.pageWide,
        SolSpace.sm,
      ),
      child: Row(
        children: [
          Expanded(
            child: Align(
              alignment: Alignment.centerLeft,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 480),
                child: searchField,
              ),
            ),
          ),
          SizedBox(width: narrow ? SolSpace.sm : SolSpace.lg),
          const _SearchSourcesButton(),
          const SizedBox(width: SolSpace.sm),
          switcher,
        ],
      ),
    );
  }
}

/// Compact Apple Music-style pill switcher (`Library` | `Explore`).
///
/// [compact] tightens the segments for narrow screens; [iconOnly] trades the
/// labels for icons (with tooltips) when even that would crowd the field.
class _SearchScopePill extends StatelessWidget {
  final _SearchTab selected;
  final ValueChanged<_SearchTab> onChanged;
  final bool compact;
  final bool iconOnly;

  const _SearchScopePill({
    required this.selected,
    required this.onChanged,
    this.compact = false,
    this.iconOnly = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    Widget segment(_SearchTab value, String label, IconData icon) {
      final active = selected == value;
      final style = theme.textTheme.labelMedium?.copyWith(
        fontWeight: active ? FontWeight.w700 : FontWeight.w600,
        color: active ? colorScheme.onSurface : colorScheme.onSurfaceVariant,
      );
      final content = iconOnly
          ? Icon(icon, size: 18, color: style?.color)
          : Text(label, style: style);

      final tappable = Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: () => onChanged(value),
          borderRadius: SolRadius.pillRadius,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOutCubic,
            padding: EdgeInsets.symmetric(
              horizontal: iconOnly || compact ? SolSpace.md : SolSpace.lg,
              vertical: SolSpace.sm,
            ),
            decoration: BoxDecoration(
              color: active
                  ? colorScheme.surfaceContainerHighest
                  : Colors.transparent,
              borderRadius: SolRadius.pillRadius,
              boxShadow: active
                  ? [
                      BoxShadow(
                        color: colorScheme.shadow.withValues(alpha: 0.12),
                        blurRadius: 6,
                        offset: const Offset(0, 2),
                      ),
                    ]
                  : null,
            ),
            child: content,
          ),
        ),
      );

      // The icons carry the tooltip, and with it the only label a reader or a
      // screen reader gets in this mode.
      return iconOnly ? Tooltip(message: label, child: tappable) : tappable;
    }

    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerHigh.withValues(alpha: 0.72),
        borderRadius: SolRadius.pillRadius,
        border: Border.all(
          color: colorScheme.outlineVariant.withValues(alpha: 0.24),
          width: 0.6,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          segment(
            _SearchTab.library,
            'searchTabLibrary'.tr(),
            Symbols.library_music_rounded,
          ),
          segment(
            _SearchTab.explore,
            'searchTabExplore'.tr(),
            Symbols.travel_explore_rounded,
          ),
        ],
      ),
    );
  }
}

/// Opens the sheet that decides which connected libraries search may ask.
///
/// The dot is the only persistent sign that results are filtered, so an empty
/// answer can be traced back to this choice instead of being read as an empty
/// library.
class _SearchSourcesButton extends ConsumerWidget {
  const _SearchSourcesButton();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sources = ref.watch(librarySourceByIdProvider).values.toList();
    if (sources.isEmpty) return const SizedBox.shrink();
    final excluded = ref.watch(searchExcludedSourcesProvider);
    final hidden = [
      for (final source in sources)
        if (excluded.contains(source.id)) source,
    ];
    final colorScheme = Theme.of(context).colorScheme;
    final filtered = hidden.isNotEmpty;

    return Tooltip(
      message: filtered
          ? 'searchSourcesFiltered'.tr(args: ['${hidden.length}'])
          : 'searchSources'.tr(),
      child: Material(
        color: colorScheme.surfaceContainerHigh.withValues(alpha: 0.72),
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => _showSourcesSheet(context, sources),
          customBorder: const CircleBorder(),
          child: SizedBox(
            width: 36,
            height: 36,
            child: Stack(
              alignment: Alignment.center,
              children: [
                Icon(
                  Symbols.filter_alt_rounded,
                  size: 18,
                  color: filtered
                      ? colorScheme.primary
                      : colorScheme.onSurfaceVariant,
                ),
                if (filtered)
                  Positioned(
                    top: 7,
                    right: 7,
                    child: Container(
                      width: 6,
                      height: 6,
                      decoration: BoxDecoration(
                        color: colorScheme.primary,
                        shape: BoxShape.circle,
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

/// The source checklist shown over search.
///
/// Toggling writes through [SearchExcludedSources] immediately, so the sheet
/// stays open while several libraries are adjusted and the page behind it is
/// already asking the right ones when it closes.
Future<void> _showSourcesSheet(
  BuildContext context,
  List<LibrarySource> sources,
) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    useSafeArea: true,
    isScrollControlled: true,
    builder: (sheetContext) => ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.72,
      ),
      child: Consumer(
        builder: (context, ref, _) {
          final theme = Theme.of(context);
          final excluded = ref.watch(searchExcludedSourcesProvider);
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  SolSpace.lg,
                  SolSpace.xs,
                  SolSpace.lg,
                  SolSpace.xxs,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'searchSources'.tr(),
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    if (excluded.isNotEmpty)
                      TextButton(
                        onPressed: () => ref
                            .read(searchExcludedSourcesProvider.notifier)
                            .includeAll(),
                        child: Text('searchSourcesIncludeAll'.tr()),
                      ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  SolSpace.lg,
                  0,
                  SolSpace.lg,
                  SolSpace.sm,
                ),
                child: Text(
                  'searchSourcesHint'.tr(),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final source in sources)
                      CheckboxListTile(
                        value: !excluded.contains(source.id),
                        onChanged: (included) {
                          if (included == null) return;
                          ref
                              .read(searchExcludedSourcesProvider.notifier)
                              .setExcluded(source.id, !included);
                        },
                        controlAffinity: ListTileControlAffinity.trailing,
                        secondary: LibraryIcon(
                          asset: source.iconAsset,
                          svg: source.iconSvg,
                          fallback: source.kind.mark ?? Symbols.cloud_rounded,
                        ),
                        title: Text(
                          source.displayName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text(
                          [
                            source.kind.label,
                            if (source.addressLabel.isNotEmpty)
                              source.addressLabel,
                          ].join(' · '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: SolSpace.lg,
                        ),
                      ),
                    const SizedBox(height: SolSpace.sm),
                  ],
                ),
              ),
              // The sheet runs under the shell's floating dock and tab
              // capsule; keep the last source above that glass.
              SizedBox(height: solSheetBottomInset(sheetContext)),
            ],
          );
        },
      ),
    ),
  );
}

/// What the libraries hold, as three Apple Music-style shelves: circular
/// artists, horizontal albums carousel, and multi-column songs grid.
class _LibraryResults extends ConsumerStatefulWidget {
  final String query;

  const _LibraryResults({required this.query});

  @override
  ConsumerState<_LibraryResults> createState() => _LibraryResultsState();
}

class _LibraryResultsState extends ConsumerState<_LibraryResults> {
  static const _initialArtists = 8;
  static const _initialAlbums = 8;
  static const _initialTracks = 9;
  static const _widened = 40;

  int _artists = _initialArtists;
  int _albums = _initialAlbums;
  int _tracks = _initialTracks;

  static const _page = 'search';
  static const _artistsId = 'artists';
  static const _albumsId = 'albums';
  static const _tracksId = 'tracks';

  @override
  void didUpdateWidget(_LibraryResults oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.query != widget.query) {
      _artists = _initialArtists;
      _albums = _initialAlbums;
      _tracks = _initialTracks;
    }
  }

  @override
  Widget build(BuildContext context) {
    final groups = ref.watch(searchGroupsProvider(widget.query));
    final songs = ref.watch(searchSongsProvider(widget.query));
    final artists = groups.value?.artists ?? const <LibraryArtist>[];
    final albums = groups.value?.albums ?? const <LibraryAlbum>[];
    final tracks = songs.value ?? const <LibrarySong>[];
    final wide = MediaQuery.sizeOf(context).width >= 700;

    warmAlbumCovers(ref, albums);

    final everythingEmpty =
        !groups.isLoading &&
        !songs.isLoading &&
        artists.isEmpty &&
        albums.isEmpty &&
        tracks.isEmpty;
    if (everythingEmpty) {
      final failure = groups.error ?? songs.error;
      return SliverToBoxAdapter(
        child: FadeSlideEntrance(
          duration: const Duration(milliseconds: 280),
          offsetY: 8,
          child: _SectionNote(
            text: failure == null
                ? 'searchInLibrariesEmpty'.tr(args: [widget.query])
                : describeServerError(failure),
          ),
        ),
      );
    }

    final visibleArtists = artists.take(_artists).toList();
    final visibleAlbums = albums.take(_albums).toList();
    final visibleTracks = tracks.take(_tracks).toList();

    return SliverMainAxisGroup(
      slivers: [
        if (groups.isLoading || songs.isLoading)
          const SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.symmetric(vertical: SolSpace.lg),
              child: Center(child: CircularProgressIndicator.adaptive()),
            ),
          ),
        if (artists.isNotEmpty)
          FoldableSection(
            page: _page,
            id: _artistsId,
            title: 'libraryArtists'.tr(),
            trailing: _SeeAll(
              shown: _artists,
              total: artists.length,
              onTap: () => setState(() => _artists = _widened),
            ),
            builder: () => [
              SliverToBoxAdapter(
                child: FadeSlideEntrance(
                  duration: const Duration(milliseconds: 360),
                  offsetY: 12,
                  child: SizedBox(
                    height: 162,
                    child: HoverHorizontalScrollList(
                      padding: const EdgeInsets.symmetric(
                        horizontal: SolSpace.xxl,
                      ),
                      separatorWidth: SolSpace.lg,
                      itemCount: visibleArtists.length,
                      itemBuilder: (context, index) => _SearchArtistCircleCard(
                        artist: visibleArtists[index],
                        onTap: () => context.router.push(
                          ArtistDetailRoute(
                            sourceId: visibleArtists[index].sourceId,
                            artistId: visibleArtists[index].id,
                            artistName: visibleArtists[index].name,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        if (albums.isNotEmpty)
          FoldableSection(
            page: _page,
            id: _albumsId,
            title: 'libraryAlbums'.tr(),
            trailing: _SeeAll(
              shown: _albums,
              total: albums.length,
              onTap: () => setState(() => _albums = _widened),
            ),
            builder: () => [
              SliverToBoxAdapter(
                child: FadeSlideEntrance(
                  duration: const Duration(milliseconds: 400),
                  delayFraction: 0.1,
                  offsetY: 14,
                  child: SizedBox(
                    height: 244,
                    child: HoverHorizontalScrollList(
                      padding: const EdgeInsets.symmetric(
                        horizontal: SolSpace.xxl,
                      ),
                      separatorWidth: SolSpace.md,
                      itemCount: visibleAlbums.length,
                      itemBuilder: (context, index) => SizedBox(
                        width: 172,
                        child: AlbumCard(
                          album: visibleAlbums[index],
                          onTap: () => context.router.push(
                            AlbumDetailRoute(
                              sourceId: visibleAlbums[index].sourceId,
                              albumId: visibleAlbums[index].id,
                              albumName: visibleAlbums[index].name,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        if (tracks.isNotEmpty)
          FoldableSection(
            page: _page,
            id: _tracksId,
            title: 'libraryTracks'.tr(),
            trailing: _SeeAll(
              shown: _tracks,
              total: tracks.length,
              onTap: () => setState(() => _tracks = _widened),
            ),
            builder: () => wide
                ? [
                    SliverToBoxAdapter(
                      child: FadeSlideEntrance(
                        duration: const Duration(milliseconds: 420),
                        delayFraction: 0.14,
                        offsetY: 14,
                        child: _MultiColumnSongsShelf(
                          songs: visibleTracks,
                          fullQueue: tracks,
                        ),
                      ),
                    ),
                  ]
                : [
                    SliverList.builder(
                      itemCount: visibleTracks.length,
                      itemBuilder: (context, index) {
                        final song = visibleTracks[index];
                        return PlaylistAnimatedRow(
                          index: index,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              SongTrackRow(
                                song: song,
                                subtitle: songRowSubtitle(ref, song),
                                trailing: formatDuration(song.duration),
                                artwork: LibraryArtwork(
                                  sourceId: song.sourceId,
                                  artId: song.artId,
                                  size: 44,
                                  radius: SolRadius.xs,
                                ),
                                queue: tracks,
                                queueIndex: index,
                                onTap: () => ref
                                    .read(playbackProvider.notifier)
                                    .playQueue(tracks, startIndex: index),
                              ),
                              if (index < visibleTracks.length - 1)
                                const PlaylistTrackDivider(),
                            ],
                          ),
                        );
                      },
                    ),
                  ],
          ),
      ],
    );
  }
}

/// Apple Music-style circular artist tile for Search results.
class _SearchArtistCircleCard extends ConsumerStatefulWidget {
  final LibraryArtist artist;
  final VoidCallback onTap;

  const _SearchArtistCircleCard({required this.artist, required this.onTap});

  @override
  ConsumerState<_SearchArtistCircleCard> createState() =>
      _SearchArtistCircleCardState();
}

class _SearchArtistCircleCardState
    extends ConsumerState<_SearchArtistCircleCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final hasOwnArt =
        widget.artist.artId != null && widget.artist.artId!.isNotEmpty;
    final fallbackUrl = hasOwnArt
        ? null
        : ref.watch(artistFallbackArtworkProvider(widget.artist.name)).value;

    return CollectionContextMenu(
      sections: () => buildArtistMenuSections(context, widget.artist),
      child: MouseRegion(
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: InkWell(
          onTap: widget.onTap,
          borderRadius: BorderRadius.circular(SolRadius.md),
          hoverColor: Colors.transparent,
          child: SizedBox(
            width: 124,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                AnimatedScale(
                  scale: _hovered ? 1.04 : 1.0,
                  duration: const Duration(milliseconds: 180),
                  curve: Curves.easeOutCubic,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    curve: Curves.easeOutCubic,
                    width: 116,
                    height: 116,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: colorScheme.outlineVariant.withValues(
                          alpha: 0.25,
                        ),
                        width: 0.6,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: colorScheme.shadow.withValues(
                            alpha: _hovered ? 0.28 : 0.14,
                          ),
                          blurRadius: _hovered ? 20 : 12,
                          offset: Offset(0, _hovered ? 8 : 4),
                        ),
                      ],
                    ),
                    child: ClipOval(
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          ColoredBox(
                            color: colorScheme.surfaceContainerHighest,
                            child: Icon(
                              Symbols.person_rounded,
                              size: 44,
                              color: colorScheme.onSurfaceVariant,
                            ),
                          ),
                          if (hasOwnArt)
                            LibraryArtwork(
                              sourceId: widget.artist.coverSourceId,
                              artId: widget.artist.artId,
                              size: 116,
                              radius: 58,
                              fallbackIcon: Symbols.person_rounded,
                            )
                          else if (fallbackUrl != null &&
                              fallbackUrl.isNotEmpty)
                            CachedNetworkImage(
                              url: fallbackUrl,
                              size: 116,
                              fit: BoxFit.cover,
                              errorBuilder: (_, _, _) =>
                                  const SizedBox.shrink(),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: SolSpace.sm),
                Text(
                  widget.artist.name,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontWeight: FontWeight.w700,
                    height: 1.25,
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

/// Apple Music-style 3-row multi-column horizontal songs grid for Search.
class _MultiColumnSongsShelf extends StatelessWidget {
  final List<LibrarySong> songs;
  final List<LibrarySong> fullQueue;

  const _MultiColumnSongsShelf({required this.songs, required this.fullQueue});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    const rowsPerColumn = 3;
    final columnCount = (songs.length + rowsPerColumn - 1) ~/ rowsPerColumn;
    final visibleRows = songs.length < rowsPerColumn
        ? songs.length
        : rowsPerColumn;
    final height = visibleRows * 62.0;

    return SizedBox(
      height: height,
      child: HoverHorizontalScrollList(
        padding: const EdgeInsets.symmetric(horizontal: SolSpace.xxl),
        separatorWidth: SolSpace.xl,
        itemCount: columnCount,
        itemBuilder: (context, colIndex) {
          final start = colIndex * rowsPerColumn;
          final end = (start + rowsPerColumn).clamp(0, songs.length);
          return SizedBox(
            width: 304,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (var i = start; i < end; i++) ...[
                  _CompactSearchSongRow(
                    song: songs[i],
                    queue: fullQueue,
                    queueIndex: i,
                  ),
                  if (i < end - 1)
                    Padding(
                      padding: const EdgeInsets.only(left: 56),
                      child: Container(
                        height: 0.5,
                        color: colorScheme.outlineVariant.withValues(
                          alpha: 0.2,
                        ),
                      ),
                    ),
                ],
              ],
            ),
          );
        },
      ),
    );
  }
}

/// Compact song tile inside the multi-column Search songs shelf.
class _CompactSearchSongRow extends ConsumerStatefulWidget {
  final LibrarySong song;
  final List<LibrarySong> queue;
  final int queueIndex;

  const _CompactSearchSongRow({
    required this.song,
    required this.queue,
    required this.queueIndex,
  });

  @override
  ConsumerState<_CompactSearchSongRow> createState() =>
      _CompactSearchSongRowState();
}

class _CompactSearchSongRowState extends ConsumerState<_CompactSearchSongRow> {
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
                        songRowSubtitle(ref, song),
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

/// "See all (12)": widens one section to the rest of its answer.
class _SeeAll extends StatelessWidget {
  final int shown;
  final int total;
  final VoidCallback onTap;

  const _SeeAll({
    required this.shown,
    required this.total,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    if (shown >= total) return const SizedBox.shrink();
    return TextButton(
      onPressed: onTap,
      style: TextButton.styleFrom(
        visualDensity: VisualDensity.compact,
        padding: const EdgeInsets.symmetric(horizontal: SolSpace.sm),
        minimumSize: Size.zero,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      child: Text('searchSeeAll'.tr(args: ['$total'])),
    );
  }
}

/// What the stores have that the user does not, laid out as Apple Music-style
/// horizontal shelves for albums and playlists, and a multi-column grid for
/// tracks.
class _ExploreResults extends ConsumerStatefulWidget {
  final String query;

  const _ExploreResults({required this.query});

  @override
  ConsumerState<_ExploreResults> createState() => _ExploreResultsState();
}

class _ExploreResultsState extends ConsumerState<_ExploreResults> {
  static const _initialTracks = 9;
  static const _initialCollections = 8;
  static const _widened = 40;

  int _tracks = _initialTracks;
  int _albums = _initialCollections;
  int _playlists = _initialCollections;

  static const _page = 'search';
  static const _tracksId = 'explore-tracks';
  static const _albumsId = 'explore-albums';
  static const _playlistsId = 'explore-playlists';

  @override
  void didUpdateWidget(_ExploreResults oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.query != widget.query) {
      _tracks = _initialTracks;
      _albums = _initialCollections;
      _playlists = _initialCollections;
    }
  }

  @override
  Widget build(BuildContext context) {
    final query = widget.query;
    final wide = MediaQuery.sizeOf(context).width >= 700;
    final held =
        ref.watch(searchSongsProvider(query)).value ?? const <LibrarySong>[];
    final heldFingerprints = {
      for (final song in held) TrackIdentity.of(song).fingerprint,
    };
    final heldAlbums = {
      for (final album
          in ref.watch(searchGroupsProvider(query)).value?.albums ??
              const <LibraryAlbum>[])
        album.name.trim().toLowerCase(),
      for (final song in held)
        if (song.album != null) song.album!.trim().toLowerCase(),
    };
    final heldPlaylists = {
      for (final playlist
          in ref.watch(playlistsProvider).value ?? const <LibraryPlaylist>[])
        '${playlist.sourceId}:${playlist.id}',
    };

    final catalog = ref.watch(catalogSearchProvider(query));
    return catalog.when(
      skipLoadingOnRefresh: true,
      data: (found) {
        final songs = <LibrarySong>[];
        final seenSongs = <String>{};
        for (final song in found.songs) {
          if (heldFingerprints.contains(TrackIdentity.of(song).fingerprint)) {
            continue;
          }
          final album = song.album?.trim().toLowerCase();
          if (album != null && heldAlbums.contains(album)) continue;
          if (!seenSongs.add('${song.sourceId}:${song.id}')) continue;
          songs.add(song);
        }
        final albums = <LibraryAlbum>[];
        final seenAlbums = <String>{};
        for (final album in found.albums) {
          if (heldAlbums.contains(album.name.trim().toLowerCase())) continue;
          if (!seenAlbums.add('${album.sourceId}:${album.id}')) continue;
          albums.add(album);
        }
        final playlists = <LibraryPlaylist>[];
        final seenPlaylists = <String>{};
        for (final playlist in found.playlists) {
          final key = '${playlist.sourceId}:${playlist.id}';
          if (heldPlaylists.contains(key)) continue;
          if (!seenPlaylists.add(key)) continue;
          playlists.add(playlist);
        }

        if (songs.isEmpty && albums.isEmpty && playlists.isEmpty) {
          return SliverToBoxAdapter(
            child: FadeSlideEntrance(
              duration: const Duration(milliseconds: 280),
              offsetY: 8,
              child: _SectionNote(
                text: found.isEmpty
                    ? 'searchInStoresEmpty'.tr(args: [query])
                    : 'searchExploreAllHeld'.tr(),
              ),
            ),
          );
        }

        final visibleAlbums = albums.take(_albums).toList();
        final visiblePlaylists = playlists.take(_playlists).toList();
        final visibleSongs = songs.take(_tracks).toList();

        return SliverMainAxisGroup(
          slivers: [
            if (albums.isNotEmpty)
              FoldableSection(
                page: _page,
                id: _albumsId,
                title: 'libraryAlbums'.tr(),
                trailing: _SeeAll(
                  shown: _albums,
                  total: albums.length,
                  onTap: () => setState(() => _albums = _widened),
                ),
                builder: () => [
                  SliverToBoxAdapter(
                    child: FadeSlideEntrance(
                      duration: const Duration(milliseconds: 360),
                      offsetY: 12,
                      child: SizedBox(
                        height: 248,
                        child: HoverHorizontalScrollList(
                          padding: const EdgeInsets.symmetric(
                            horizontal: SolSpace.xxl,
                          ),
                          separatorWidth: SolSpace.md,
                          itemCount: visibleAlbums.length,
                          itemBuilder: (context, index) {
                            final album = visibleAlbums[index];
                            return _StoreCollectionCard(
                              key: ValueKey(
                                'album:${album.sourceId}:${album.id}',
                              ),
                              title: album.name,
                              subtitle: album.artist ?? '',
                              store: _storeName(album.sourceId),
                              artId: album.artId,
                              sourceId: album.sourceId,
                              kind: CatalogKind.albums,
                              id: album.id,
                              fallbackIcon: Symbols.album,
                              onOpen: () => context.router.push(
                                AlbumDetailRoute(
                                  sourceId: album.sourceId,
                                  albumId: album.id,
                                  albumName: album.name,
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            if (playlists.isNotEmpty)
              FoldableSection(
                page: _page,
                id: _playlistsId,
                title: 'libraryPlaylists'.tr(),
                trailing: _SeeAll(
                  shown: _playlists,
                  total: playlists.length,
                  onTap: () => setState(() => _playlists = _widened),
                ),
                builder: () => [
                  SliverToBoxAdapter(
                    child: FadeSlideEntrance(
                      duration: const Duration(milliseconds: 400),
                      delayFraction: 0.1,
                      offsetY: 12,
                      child: SizedBox(
                        height: 248,
                        child: HoverHorizontalScrollList(
                          padding: const EdgeInsets.symmetric(
                            horizontal: SolSpace.xxl,
                          ),
                          separatorWidth: SolSpace.md,
                          itemCount: visiblePlaylists.length,
                          itemBuilder: (context, index) {
                            final playlist = visiblePlaylists[index];
                            return _StoreCollectionCard(
                              key: ValueKey(
                                'playlist:${playlist.sourceId}:${playlist.id}',
                              ),
                              title: playlist.name,
                              subtitle: [
                                if (playlist.owner != null) playlist.owner!,
                                if (playlist.songCount != null)
                                  queueSummary(playlist.songCount!, false),
                              ].join('  ·  '),
                              store: _storeName(playlist.sourceId),
                              artId: playlist.artId,
                              sourceId: playlist.sourceId,
                              kind: CatalogKind.playlists,
                              id: playlist.id,
                              fallbackIcon: Symbols.playlist_play,
                              onOpen: () => context.router.push(
                                PlaylistDetailRoute(
                                  sourceId: playlist.sourceId,
                                  playlistId: playlist.id,
                                  playlistName: playlist.name,
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            if (songs.isNotEmpty)
              FoldableSection(
                page: _page,
                id: _tracksId,
                title: 'libraryTracks'.tr(),
                trailing: _SeeAll(
                  shown: _tracks,
                  total: songs.length,
                  onTap: () => setState(() => _tracks = _widened),
                ),
                builder: () => wide
                    ? [
                        SliverToBoxAdapter(
                          child: FadeSlideEntrance(
                            duration: const Duration(milliseconds: 420),
                            delayFraction: 0.14,
                            offsetY: 14,
                            child: _MultiColumnStoreSongsShelf(
                              songs: visibleSongs,
                              storeNameOf: _storeName,
                            ),
                          ),
                        ),
                      ]
                    : [
                        SliverList.builder(
                          itemCount: visibleSongs.length,
                          itemBuilder: (context, index) {
                            final song = visibleSongs[index];
                            return PlaylistAnimatedRow(
                              index: index,
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  _StoreRow(
                                    key: ValueKey(
                                      'song:${song.sourceId}:${song.id}',
                                    ),
                                    title: song.title,
                                    subtitle: song.subtitle,
                                    store: _storeName(song.sourceId),
                                    artId: song.artId,
                                    sourceId: song.sourceId,
                                    kind: CatalogKind.songs,
                                    id: song.id,
                                    playable: song,
                                  ),
                                  if (index < visibleSongs.length - 1)
                                    const PlaylistTrackDivider(),
                                ],
                              ),
                            );
                          },
                        ),
                      ],
              ),
          ],
        );
      },
      loading: () => const SliverToBoxAdapter(
        child: Padding(
          padding: EdgeInsets.symmetric(vertical: SolSpace.lg),
          child: Center(child: CircularProgressIndicator.adaptive()),
        ),
      ),
      error: (error, _) => SliverToBoxAdapter(
        child: _SectionNote(text: describeServerError(error)),
      ),
    );
  }

  /// The connected library that owns [sourceId], or null when it is gone.
  String? _storeName(String sourceId) {
    final name = ref.watch(librarySourceByIdProvider)[sourceId]?.displayName;
    final trimmed = name?.trim();
    return trimmed == null || trimmed.isEmpty ? null : trimmed;
  }
}

/// Apple Music-style square card for store albums and playlists in Explore
/// search results, with hover lift and an inline add-to-library button.
class _StoreCollectionCard extends ConsumerStatefulWidget {
  final String title;
  final String subtitle;
  final String? store;
  final String? artId;
  final String sourceId;
  final CatalogKind kind;
  final String id;
  final IconData fallbackIcon;
  final VoidCallback onOpen;

  const _StoreCollectionCard({
    super.key,
    required this.title,
    required this.subtitle,
    required this.artId,
    required this.sourceId,
    required this.kind,
    required this.id,
    required this.fallbackIcon,
    required this.onOpen,
    this.store,
  });

  @override
  ConsumerState<_StoreCollectionCard> createState() =>
      _StoreCollectionCardState();
}

class _StoreCollectionCardState extends ConsumerState<_StoreCollectionCard> {
  bool _hovered = false;
  bool _adding = false;
  bool _added = false;

  Future<void> _add() async {
    if (_adding || _added) return;
    setState(() => _adding = true);
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      final added = await ref
          .read(libraryEditorProvider.notifier)
          .add(
            widget.kind,
            (sourceId: widget.sourceId, id: widget.id),
            [widget.id],
          );
      if (!mounted) return;
      setState(() => _added = added > 0);
    } catch (error) {
      messenger?.showSnackBar(
        SnackBar(content: Text(describeServerError(error))),
      );
    } finally {
      if (mounted) setState(() => _adding = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final caption = [
      if (widget.subtitle.isNotEmpty) widget.subtitle,
      if (widget.store != null) widget.store!,
    ].join('  ·  ');

    return SizedBox(
      width: 172,
      child: MouseRegion(
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: InkWell(
          onTap: widget.onOpen,
          borderRadius: BorderRadius.circular(SolRadius.sm),
          hoverColor: Colors.transparent,
          child: Padding(
            padding: const EdgeInsets.all(SolSpace.xs),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: AspectRatio(
                    aspectRatio: 1,
                    child: AnimatedScale(
                      scale: _hovered ? 1.02 : 1.0,
                      duration: const Duration(milliseconds: 180),
                      curve: Curves.easeOutCubic,
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 180),
                        curve: Curves.easeOutCubic,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(SolRadius.sm),
                          border: Border.all(
                            color: colorScheme.outlineVariant.withValues(
                              alpha: 0.28,
                            ),
                            width: 0.5,
                          ),
                          boxShadow: _hovered
                              ? [
                                  BoxShadow(
                                    color: colorScheme.shadow.withValues(
                                      alpha: 0.24,
                                    ),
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
                              LibraryArtwork(
                                sourceId: widget.sourceId,
                                artId: widget.artId,
                                radius: 0,
                                fallbackIcon: widget.fallbackIcon,
                              ),
                              Positioned(
                                right: SolSpace.sm,
                                bottom: SolSpace.sm,
                                child: Material(
                                  color: Colors.black.withValues(alpha: 0.58),
                                  shape: const CircleBorder(),
                                  clipBehavior: Clip.antiAlias,
                                  child: AnimatedSwitcher(
                                    duration: const Duration(milliseconds: 180),
                                    transitionBuilder: (child, anim) =>
                                        ScaleTransition(
                                          scale: anim,
                                          child: child,
                                        ),
                                    child: _added
                                        ? const Padding(
                                            key: ValueKey('added'),
                                            padding: EdgeInsets.all(6),
                                            child: Icon(
                                              Symbols.check_circle_rounded,
                                              size: 18,
                                              color: Colors.white,
                                            ),
                                          )
                                        : IconButton(
                                            key: const ValueKey('add'),
                                            tooltip: 'catalogAdd'.tr(),
                                            padding: EdgeInsets.zero,
                                            constraints:
                                                const BoxConstraints.tightFor(
                                                  width: 30,
                                                  height: 30,
                                                ),
                                            iconSize: 18,
                                            color: Colors.white,
                                            onPressed: _adding ? null : _add,
                                            icon: const Icon(
                                              Symbols.library_add_rounded,
                                            ),
                                          ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: SolSpace.sm),
                Text(
                  widget.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                    height: 1.25,
                  ),
                ),
                if (caption.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    caption,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                      height: 1.25,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Multi-column horizontal scrolling shelf for Explore tracks on wide screens.
class _MultiColumnStoreSongsShelf extends StatelessWidget {
  final List<LibrarySong> songs;
  final String? Function(String sourceId) storeNameOf;

  const _MultiColumnStoreSongsShelf({
    required this.songs,
    required this.storeNameOf,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    const rowsPerColumn = 3;
    final columnCount = (songs.length + rowsPerColumn - 1) ~/ rowsPerColumn;
    final visibleRows = songs.length < rowsPerColumn
        ? songs.length
        : rowsPerColumn;
    final height = visibleRows * 66.0;

    return SizedBox(
      height: height,
      child: HoverHorizontalScrollList(
        padding: const EdgeInsets.symmetric(horizontal: SolSpace.xxl),
        separatorWidth: SolSpace.xl,
        itemCount: columnCount,
        itemBuilder: (context, colIndex) {
          final start = colIndex * rowsPerColumn;
          final end = (start + rowsPerColumn).clamp(0, songs.length);
          return SizedBox(
            width: 340,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (var i = start; i < end; i++) ...[
                  _StoreRow(
                    key: ValueKey('song:${songs[i].sourceId}:${songs[i].id}'),
                    title: songs[i].title,
                    subtitle: songs[i].subtitle,
                    store: storeNameOf(songs[i].sourceId),
                    artId: songs[i].artId,
                    sourceId: songs[i].sourceId,
                    kind: CatalogKind.songs,
                    id: songs[i].id,
                    playable: songs[i],
                    compact: true,
                  ),
                  if (i < end - 1)
                    Padding(
                      padding: const EdgeInsets.only(left: 56),
                      child: Container(
                        height: 0.5,
                        color: colorScheme.outlineVariant.withValues(
                          alpha: 0.2,
                        ),
                      ),
                    ),
                ],
              ],
            ),
          );
        },
      ),
    );
  }
}

/// A store result row: what it is, which store it would come from, and the
/// button that puts it in the library.
class _StoreRow extends ConsumerStatefulWidget {
  final String title;
  final String subtitle;
  final String? store;
  final String? artId;
  final String sourceId;
  final CatalogKind kind;
  final String id;
  final LibrarySong? playable;
  final bool compact;

  const _StoreRow({
    super.key,
    required this.title,
    required this.subtitle,
    required this.artId,
    required this.sourceId,
    required this.kind,
    required this.id,
    this.store,
    this.playable,
    this.compact = false,
  });

  @override
  ConsumerState<_StoreRow> createState() => _StoreRowState();
}

class _StoreRowState extends ConsumerState<_StoreRow> {
  bool _hovered = false;
  bool _adding = false;
  bool _added = false;

  Future<void> _add() async {
    if (_adding || _added) return;
    setState(() => _adding = true);
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      final added = await ref
          .read(libraryEditorProvider.notifier)
          .add(
            widget.kind,
            (sourceId: widget.sourceId, id: widget.id),
            [widget.id],
          );
      if (!mounted) return;
      setState(() => _added = added > 0);
    } catch (error) {
      messenger?.showSnackBar(
        SnackBar(content: Text(describeServerError(error))),
      );
    } finally {
      if (mounted) setState(() => _adding = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final onTap = widget.playable == null ? null : _preview;
    return Padding(
      padding: widget.compact
          ? EdgeInsets.zero
          : const EdgeInsets.symmetric(horizontal: SolSpace.md, vertical: 2),
      child: MouseRegion(
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(SolRadius.sm),
            hoverColor: Colors.transparent,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 160),
              curve: Curves.easeOutCubic,
              height: widget.compact ? 64 : null,
              padding: EdgeInsets.symmetric(
                horizontal: widget.compact ? SolSpace.xs : SolSpace.md,
                vertical: widget.compact ? SolSpace.xs : SolSpace.sm,
              ),
              decoration: BoxDecoration(
                color: _hovered
                    ? colorScheme.surfaceContainerHigh.withValues(alpha: 0.45)
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(SolRadius.sm),
              ),
              child: Row(
                children: [
                  LibraryArtwork(
                    sourceId: widget.sourceId,
                    artId: widget.artId,
                    size: 44,
                    radius: SolRadius.xs,
                    fallbackIcon: Symbols.music_note_rounded,
                  ),
                  const SizedBox(width: SolSpace.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          widget.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        if (widget.store case final store?)
                          Text(
                            widget.subtitle.isEmpty
                                ? store
                                : '${widget.subtitle}  ·  $store',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: colorScheme.onSurfaceVariant,
                            ),
                          )
                        else if (widget.subtitle.isNotEmpty)
                          Text(
                            widget.subtitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: colorScheme.onSurfaceVariant,
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: SolSpace.xs),
                  if (widget.playable != null)
                    IconButton(
                      tooltip: 'searchPlay'.tr(),
                      visualDensity: VisualDensity.compact,
                      onPressed: _preview,
                      icon: const Icon(Symbols.play_arrow_rounded, size: 20),
                    ),
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 180),
                    transitionBuilder: (child, anim) =>
                        ScaleTransition(scale: anim, child: child),
                    child: _added
                        ? Padding(
                            key: const ValueKey('added'),
                            padding: const EdgeInsets.symmetric(
                              horizontal: SolSpace.sm,
                            ),
                            child: Icon(
                              Symbols.check_circle_rounded,
                              size: 20,
                              color: colorScheme.primary,
                            ),
                          )
                        : IconButton(
                            key: const ValueKey('add'),
                            tooltip: 'catalogAdd'.tr(),
                            visualDensity: VisualDensity.compact,
                            onPressed: _adding ? null : _add,
                            icon: const Icon(
                              Symbols.library_add_rounded,
                              size: 20,
                            ),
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

  void _preview() {
    final song = widget.playable;
    if (song == null) return;
    ref.read(playbackProvider.notifier).playQueue([song]);
  }
}

/// One quiet line where a tab has nothing to show.
class _SectionNote extends StatelessWidget {
  final String text;

  const _SectionNote({required this.text});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        SolSpace.xxl,
        SolSpace.sm,
        SolSpace.xxl,
        SolSpace.md,
      ),
      child: Text(
        text,
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
          height: 1.5,
        ),
      ),
    );
  }
}
