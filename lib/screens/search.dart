import 'dart:async';

import 'package:auto_route/auto_route.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:groovy_box/core/responsive.dart';
import 'package:groovy_box/core/router.gr.dart';
import 'package:groovy_box/core/tab_navigation.dart';
import 'package:groovy_box/core/theme.dart';
import 'package:groovy_box/library/models.dart';
import 'package:groovy_box/library/providers.dart';
import 'package:groovy_box/library/source.dart';
import 'package:groovy_box/library/track_identity.dart';
import 'package:groovy_box/player/player.dart';
import 'package:groovy_box/widgets/artwork.dart';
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

/// Remote catalog search: searches connected stores for music not already in
/// the user's library (in-library search lives directly on the Library page).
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

  /// Long enough to swallow the gaps inside a typed word.
  static const _searchDelay = Duration(milliseconds: 260);

  @override
  void initState() {
    super.initState();
    // Pick up a quick-search query submitted from the desktop sidebar before
    // this screen mounted.
    final pending = ref.read(pendingSearchQueryProvider);
    if (pending != null && pending.isNotEmpty) {
      _controller.text = pending;
      _draft = pending;
      _query = pending;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        ref.read(pendingSearchQueryProvider.notifier).clear();
      });
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _applyImmediateQuery(String term) {
    _debounce?.cancel();
    _controller.text = term;
    _controller.selection = TextSelection.collapsed(offset: term.length);
    setState(() {
      _draft = term;
      _query = term;
    });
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
    ref.listen<String?>(pendingSearchQueryProvider, (_, next) {
      if (next != null && next.isNotEmpty) {
        _applyImmediateQuery(next);
        ref.read(pendingSearchQueryProvider.notifier).clear();
      }
    });

    final excluded = ref.watch(searchExcludedSourcesProvider);
    final allSources = ref.watch(librarySourcesWithLocalProvider);
    final allStores = ref.watch(extendableSourcesProvider);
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
                onChanged: _onChanged,
                onClear: () {
                  _controller.clear();
                  _onChanged('');
                },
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
            else if (allStores.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: EmptyState(
                  icon: Symbols.travel_explore_rounded,
                  title: 'searchExploreIdleTitle'.tr(),
                  message: 'searchStoresUnavailable'.tr(),
                ),
              )
            else if (stores.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: EmptyState(
                  icon: Symbols.filter_alt_off_rounded,
                  title: 'searchAllExcludedTitle'.tr(),
                  message: 'searchStoresAllExcluded'.tr(),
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
                  key: const ValueKey('idle:explore'),
                  duration: const Duration(milliseconds: 300),
                  offsetY: 10,
                  child: EmptyState(
                    icon: Symbols.travel_explore_rounded,
                    title: 'searchExploreIdleTitle'.tr(),
                    message: 'searchExploreIdleMessage'.tr(),
                  ),
                ),
              )
            else
              _ExploreResults(query: _query),
          ],
        ),
      ),
    );
  }
}

/// Search header: a pill-shaped [SearchBar] for remote catalog discovery paired
/// with the store source filter button.
class _SearchTopHeader extends StatelessWidget {
  final TextEditingController controller;
  final String draft;
  final ValueChanged<String> onChanged;
  final VoidCallback onClear;

  const _SearchTopHeader({
    required this.controller,
    required this.draft,
    required this.onChanged,
    required this.onClear,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final width = MediaQuery.sizeOf(context).width;
    final narrow = width < 600;

    final searchField = SearchBar(
      controller: controller,
      hintText: 'searchRemotePlaceholder'.tr(),
      leading: Icon(
        Symbols.travel_explore_rounded,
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
                constraints: const BoxConstraints(maxWidth: 540),
                child: searchField,
              ),
            ),
          ),
          SizedBox(width: narrow ? SolSpace.sm : SolSpace.md),
          const _SearchSourcesButton(),
        ],
      ),
    );
  }
}

/// Opens the sheet that decides which connected stores search may ask.
///
/// The dot is the only persistent sign that results are filtered, so an empty
/// answer can be traced back to this choice instead of being read as an empty
/// store.
class _SearchSourcesButton extends ConsumerWidget {
  const _SearchSourcesButton();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sources = ref.watch(extendableSourcesProvider).cast<LibrarySource>().toList();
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
              // capsule; keep the last source above that dock.
              SizedBox(height: solSheetBottomInset(sheetContext)),
            ],
          );
        },
      ),
    ),
  );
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
                              fullQueue: songs,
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
                              child: _StoreRow(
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
                                queue: songs,
                                queueIndex: index,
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
                Flexible(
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
  final List<LibrarySong> fullQueue;
  final String? Function(String sourceId) storeNameOf;

  const _MultiColumnStoreSongsShelf({
    required this.songs,
    required this.fullQueue,
    required this.storeNameOf,
  });

  @override
  Widget build(BuildContext context) {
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
                for (var i = start; i < end; i++)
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
                    queue: fullQueue,
                    queueIndex: i,
                    compact: true,
                  ),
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

  /// The result list the row belongs to, so the menu can continue the store
  /// run the row was drawn in instead of replacing the queue with one track.
  final List<LibrarySong>? queue;
  final int? queueIndex;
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
    this.queue,
    this.queueIndex,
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
    final song = widget.playable;
    final config = SongMenuConfig(
      queue: widget.queue,
      queueIndex: widget.queueIndex,
    );
    final onTap = song == null ? null : _preview;
    final row = Padding(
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
                  if (song != null) ...[
                    IconButton(
                      tooltip: 'searchPlay'.tr(),
                      visualDensity: VisualDensity.compact,
                      onPressed: _preview,
                      icon: const Icon(Symbols.play_arrow_rounded, size: 20),
                    ),
                    SongMoreMenuButton(song: song, config: config),
                  ],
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
    if (song == null) return row;
    return SongContextMenu(song: song, config: config, child: row);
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
