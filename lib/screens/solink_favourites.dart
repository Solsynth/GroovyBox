import 'package:auto_route/auto_route.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:groovy_box/core/activity.dart';
import 'package:groovy_box/core/responsive.dart';
import 'package:groovy_box/core/router.gr.dart';
import 'package:groovy_box/core/theme.dart';
import 'package:groovy_box/library/downloads.dart';
import 'package:groovy_box/library/models.dart';
import 'package:groovy_box/library/providers.dart';
import 'package:groovy_box/player/player.dart';
import 'package:groovy_box/pulsar/models.dart';
import 'package:groovy_box/pulsar/providers.dart';
import 'package:groovy_box/solarpass/providers.dart';
import 'package:groovy_box/widgets/artwork.dart';
import 'package:groovy_box/widgets/cached_image.dart';
import 'package:groovy_box/widgets/common.dart';
import 'package:groovy_box/widgets/favourite_match_sheet.dart';
import 'package:groovy_box/widgets/format.dart';
import 'package:groovy_box/widgets/playlist_detail_ui.dart';
import 'package:groovy_box/widgets/playlist_picker.dart';
import 'package:groovy_box/widgets/section.dart';
import 'package:groovy_box/widgets/song_menu.dart';
import 'package:groovy_box/widgets/track_selection.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:super_context_menu/super_context_menu.dart';

/// The account's favourites, as Solink holds them, as a playlist page.
///
/// Solink is the record: this is the list every device writes to and every
/// import lands in, so it is a collection like any other — it has a cover, a
/// count and a play button, and it opens into its tracks. Embedding the tracks
/// on the library page made one list render differently from every other list
/// there and cost the library a scroll of rows it could not fold.
///
/// A recording this device can play is matched to its own copy and played from
/// there; one it cannot play yet stays visible, because its presence is what
/// the next import or library connection fills in.
@RoutePage()
class SolinkFavouritesScreen extends ConsumerStatefulWidget {
  const SolinkFavouritesScreen({super.key});

  @override
  ConsumerState<SolinkFavouritesScreen> createState() =>
      _SolinkFavouritesScreenState();
}

class _SolinkFavouritesScreenState
    extends ConsumerState<SolinkFavouritesScreen> {
  final _selection = TrackSelection();
  final _searchController = TextEditingController();
  String _query = '';

  @override
  void initState() {
    super.initState();
    _selection.addListener(_onSelectionChanged);
  }

  @override
  void dispose() {
    _searchController.dispose();
    _selection
      ..removeListener(_onSelectionChanged)
      ..dispose();
    super.dispose();
  }

  void _clearSearch() {
    _searchController.clear();
    setState(() => _query = '');
  }

  void _onSelectionChanged() {
    if (mounted) setState(() {});
  }

  /// Matches a favourite against the in-page search, using the device's own
  /// copy when it has one and the account's description when it does not: a
  /// recording no library holds still has a title and an artist to find.
  bool _matchesRow(PlaylistItem item, LibrarySong? song, String rawQuery) {
    final q = rawQuery.trim().toLowerCase();
    if (q.isEmpty) return true;
    if (song != null && matchesPlaylistQuery(song, q)) return true;
    final track = item.catalogItem;
    if (track == null) return false;
    if (track.title.toLowerCase().contains(q)) return true;
    final subtitle = track.subtitle?.toLowerCase();
    return subtitle != null && subtitle.contains(q);
  }

  /// The ticked rows' playable copies, in the account's order.
  List<LibrarySong> _selectedSongs(
    List<PlaylistItem> list,
    List<LibrarySong?> resolved,
  ) => [
    for (var i = 0; i < list.length; i++)
      if (!list[i].kind.isCollection)
        if (list[i].catalogId case final id? when _selection.contains(id))
          if (i < resolved.length) ?resolved[i],
  ];

  /// Puts the ticked recordings into another playlist. Only the ones this
  /// device can name are offered: a row without a copy has nothing to write.
  Future<void> _addSelected(
    List<PlaylistItem> list,
    List<LibrarySong?> resolved,
  ) async {
    final songs = _selectedSongs(list, resolved);
    if (songs.isEmpty) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      final result = await addTracksToPlaylist(context, songs: songs);
      if (result == null) return;
      _selection.end();
      messenger?.showSnackBar(
        SnackBar(
          content: Text(
            'playlistSelectionAdded'.plural(result.added, args: [result.name]),
          ),
        ),
      );
    } catch (error) {
      messenger?.showSnackBar(
        SnackBar(content: Text(describeServerError(error))),
      );
    }
  }

  /// Keeps the ticked recordings on this device.
  Future<void> _downloadSelected(
    List<PlaylistItem> list,
    List<LibrarySong?> resolved,
  ) async {
    final songs = [
      for (final song in _selectedSongs(list, resolved))
        if (!song.isRadio) song,
    ];
    if (songs.isEmpty) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    final added = await ref
        .read(downloadsControllerProvider.notifier)
        .downloadAll(songs);
    if (!mounted) return;
    messenger?.showSnackBar(
      SnackBar(
        content: Text(
          added == 0
              ? 'downloadsNothingNew'.tr()
              : 'downloadsAdded'.plural(added),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final favourites = ref.watch(pulsarFavouritesProvider);
    final songs = ref.watch(solarFavouriteSongsProvider);
    final collections = ref.watch(solarCollectionFavouritesProvider);
    // The bar floats above the page, so the list reserves its height too:
    // the last row must be able to scroll out from under it.
    final barOffset = solFloatingBarOffset(context);
    final extraBottom = _selection.active
        ? kSelectionBarHeight + SolSpace.md
        : 0.0;
    final creator = ref.watch(solarpassAccountProvider).value?.displayName;

    // Index-aligned with the account's order: a null is a track no connected
    // library holds, and dropping it would shift every row after it onto the
    // wrong recording. The bar reads the same pairing the rows do.
    final list = favourites.value ?? const <PlaylistItem>[];
    final resolved = songs.value ?? const <LibrarySong?>[];
    final songsNotifier = ref.read(solarFavouriteSongsProvider.notifier);
    LibrarySong? songAt(int index, PlaylistItem item) {
      if (resolved.length == list.length && index < resolved.length) {
        return resolved[index];
      }
      return songsNotifier.cachedSong(item.catalogId);
    }
    // The catalog id is a recording's identity here: it is what a removal
    // names, and it exists whether or not this device holds a copy. An album
    // or playlist row opens its page and is never part of a batch.
    final keys = [
      for (final item in list)
        if (!item.kind.isCollection)
          if (item.catalogId != null) item.catalogId!,
    ];

    return Scaffold(
      body: SelectionBarOverlay(
        selection: _selection,
        bottom: barOffset,
        bar: SelectionToolbar(
          selection: _selection,
          keys: keys,
          onPlay: () => ref
              .read(playbackProvider.notifier)
              .playQueue(_selectedSongs(list, resolved)),
          onAddToPlaylist: () => _addSelected(list, resolved),
          onDownload: () => _downloadSelected(list, resolved),
          onRemove: () => _removeSelected(list),
        ),
        child: ContentFrame(
          child: PageScrollView(
            extraBottom: extraBottom,
            slivers: [
              SliverToBoxAdapter(
                child: BackButtonRow(onBack: () => context.router.maybePop()),
              ),
              ...favourites.when(
                data: (rows) {
                  // The account's list holds tracks, albums and playlists. A
                  // recording is resolved to this device's copy and listed
                  // here; an album or a playlist gets its own heading, because
                  // it is a page to open rather than a track to play. The
                  // index into [resolved] has to survive that split, or a row
                  // would wear the wrong recording's cover.
                  final tracks = [
                    for (var i = 0; i < rows.length; i++)
                      if (!rows[i].kind.isCollection) (i, rows[i]),
                  ];
                  final playable = [
                    for (final (index, item) in tracks) ?songAt(index, item),
                  ];
                  // Kept paired with its index in [resolved]: the search
                  // narrows the rows, but a row still reads the copy aligned
                  // with its place in the account's list.
                  final filteredTracks = [
                    for (final (index, item) in tracks)
                      if (_matchesRow(item, songAt(index, item), _query))
                        (index, item),
                  ];
                  final totalDuration = totalPlaylistDuration(playable);
                  final collectionsList =
                      collections.value ?? const <CollectionFavourite>[];
                  if (rows.isEmpty && collectionsList.isEmpty) {
                    return [
                      SliverToBoxAdapter(
                        child: EmptyState(
                          icon: Symbols.favorite_rounded,
                          title: 'libraryCloudFavouritesEmptyTitle'.tr(),
                          message: 'libraryCloudFavouritesEmptyMessage'.tr(),
                        ),
                      ),
                    ];
                  }
                  final cover = rows
                      .map((item) => item.catalogItem?.artworkUrl)
                      .whereType<String>()
                      .where((url) => url.isNotEmpty)
                      .firstOrNull;
                  final dpr = MediaQuery.devicePixelRatioOf(context);
                  warmArtwork(
                    ref,
                    [
                      for (final song in playable)
                        (sourceId: song.sourceId, artId: song.artId),
                    ],
                    size: LibraryArtwork.pixelsFor(48, dpr),
                  );
                  warmCachedImages(ref, [
                    for (final item in rows) item.catalogItem?.artworkUrl,
                  ]);
                  return [
                    if (rows.isNotEmpty)
                      SliverToBoxAdapter(
                        child: PlaylistHero(
                          artworkUrl: cover,
                          title: 'libraryCloudFavourites'.tr(),
                          subtitle: creator,
                          meta: [
                            'settingsSectionSolarNetwork'.tr(),
                            'playlistsTrackCount'.plural(rows.length),
                            if (totalDuration > Duration.zero)
                              formatListeningTime(totalDuration),
                          ].join('  ·  '),
                          fallbackIcon: Symbols.favorite_rounded,
                          onPlay: playable.isEmpty
                              ? null
                              : () => ref
                                    .read(playbackProvider.notifier)
                                    .playQueue(playable),
                          onShuffle: playable.isEmpty
                              ? null
                              : () {
                                  final notifier = ref.read(
                                    playbackProvider.notifier,
                                  );
                                  notifier.playQueue(playable);
                                  notifier.setShuffle(true);
                                },
                          secondaryActions: [
                            SelectionToggleButton(selection: _selection),
                          ],
                        ),
                      ),
                    if (tracks.isNotEmpty) ...[
                      SliverToBoxAdapter(
                        child: PlaylistSearchBar(
                          controller: _searchController,
                          query: _query,
                          onChanged: (value) => setState(() => _query = value),
                          totalCount: tracks.length,
                          matchedCount: filteredTracks.length,
                        ),
                      ),
                      if (filteredTracks.isEmpty)
                        SliverToBoxAdapter(
                          child: EmptyState(
                            compact: true,
                            icon: Symbols.search_off_rounded,
                            title: 'playlistSearchNoMatchesTitle'.tr(),
                            message: 'playlistSearchNoMatchesMessage'.tr(),
                            action: TextButton(
                              onPressed: _clearSearch,
                              child: Text('commonClear'.tr()),
                            ),
                          ),
                        )
                      else ...[
                        const SliverToBoxAdapter(
                          child: PlaylistTrackTableHeader(),
                        ),
                        SliverList.builder(
                          itemCount: filteredTracks.length,
                          itemBuilder: (context, position) {
                            final (index, item) = filteredTracks[position];
                            final track = item.catalogItem;
                            final catalogId = item.catalogId;
                            if (track == null || catalogId == null) {
                              return const SizedBox.shrink();
                            }
                            final song = songAt(index, item);
                            void openMatchSheet() => FavouriteMatchSheet.show(
                              context,
                              catalogId: catalogId,
                              track: track,
                              currentSong: song,
                            );
                            void onTap() {
                              if (_selection.active) {
                                _selection.toggle(catalogId);
                                return;
                              }
                              if (song == null) {
                                openMatchSheet();
                                return;
                              }
                              if (playable.isEmpty) return;
                              ref
                                  .read(playbackProvider.notifier)
                                  .playQueue(
                                    playable,
                                    startIndex: playable.indexOf(song),
                                  );
                            }

                            return KeyedSubtree(
                              key: ValueKey(catalogId),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  _CloudFavouriteRow(
                                    track: track,
                                    song: song,
                                    onPlay: onTap,
                                    onAdjustMatch: _selection.active
                                        ? null
                                        : openMatchSheet,
                                    artwork: SelectionCover(
                                      selection: _selection,
                                      rowKey: catalogId,
                                      child: _CloudFavouriteCover(
                                        track: track,
                                        song: song,
                                      ),
                                    ),
                                    onLongPress: _selection.active
                                        ? null
                                        : () => _remove(catalogId, track, song),
                                  ),
                                  if (position < filteredTracks.length - 1)
                                    const PlaylistTrackDivider(),
                                ],
                              ),
                            );
                          },
                        ),
                      ],
                    ],
                    // Collections are not tracks: a search is about finding a
                    // recording, so the section steps aside while one is open
                    // rather than sitting there unfiltered.
                    if (_query.trim().isEmpty &&
                        collectionsList.isNotEmpty) ...[
                      SliverToBoxAdapter(
                        child: SectionHeader(
                          title: 'libraryCloudFavouriteCollections'.tr(),
                        ),
                      ),
                      SliverList.builder(
                        itemCount: collectionsList.length,
                        itemBuilder: (context, index) =>
                            _FavouriteCollectionRow(
                              favourite: collectionsList[index],
                            ),
                      ),
                    ],
                  ];
                },
                loading: () => const [
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: EdgeInsets.all(SolSpace.huge),
                      child: Center(child: CircularProgressIndicator()),
                    ),
                  ),
                ],
                error: (error, _) => [
                  SliverToBoxAdapter(
                    child: EmptyState(
                      icon: Symbols.error_rounded,
                      title: 'playlistsDetailLoadError'.tr(),
                      message: describeServerError(error),
                      iconColor: Theme.of(context).colorScheme.error,
                      action: FilledButton(
                        onPressed: () =>
                            ref.invalidate(pulsarFavouritesProvider),
                        child: Text('commonTryAgain'.tr()),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Takes several recordings out of the account's favourites in one pass,
  /// and the device's own hearts with them: the next sync pushes every local
  /// heart the account is missing, so leaving them would put them all back.
  Future<void> _removeSelected(List<PlaylistItem> list) async {
    // Only recordings are removable here: an album or a playlist leaves the
    // list from its own page's heart, where the whole opinion is written.
    final picked = [
      for (final item in list)
        if (!item.kind.isCollection)
          if (item.catalogId case final id? when _selection.contains(id)) item,
    ];
    if (picked.isEmpty) return;
    final agreed = await confirmBatchRemove(context, count: picked.length);
    if (!agreed || !mounted) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    final songs = ref.read(solarFavouriteSongsProvider).value;
    // The whole batch is one visible task: a set of removals is one decision
    // to the user, and the indicator must not blink between rows.
    final activity = ref.read(globalActivityProvider.notifier);
    final token = activity.begin('activitySavingFavourite');
    try {
      for (final item in picked) {
        final catalogId = item.catalogId!;
        await ref.read(pulsarFavouritesProvider.notifier).clear(catalogId);
        final index = list.indexOf(item);
        final song = songs != null && index < songs.length
            ? songs[index]
            : null;
        if (song != null) {
          await ref.read(favouritesProvider).set(song, value: false);
          ref.invalidate(favouriteStateProvider(song));
        }
      }
      // Both the account's key set and its fingerprint set are what the
      // hearts read, so one removal turns every surface that asked.
      ref.invalidate(solarFavouriteKeysProvider);
      ref.invalidate(solarFavouriteFingerprintsProvider);
      messenger?.showSnackBar(
        SnackBar(
          content: Text('playlistSelectionRemoved'.plural(picked.length)),
        ),
      );
    } catch (error) {
      messenger?.showSnackBar(
        SnackBar(content: Text(describeServerError(error))),
      );
    } finally {
      activity.end(token);
      _selection.end();
    }
  }

  Future<void> _remove(
    String catalogId,
    CatalogItem track,
    LibrarySong? song,
  ) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    final activity = ref.read(globalActivityProvider.notifier);
    final token = activity.begin('activitySavingFavourite');
    try {
      await ref.read(pulsarFavouritesProvider.notifier).clear(catalogId);
      // The device's own heart goes with it: the sync pushes every local heart
      // the account is missing, so leaving it behind would put this one back
      // on the next run.
      if (song != null) {
        await ref.read(favouritesProvider).set(song, value: false);
        ref.invalidate(favouriteStateProvider(song));
      }
      // Both the account's key set and its fingerprint set are what the
      // hearts read, so one removal turns every surface that asked.
      ref.invalidate(solarFavouriteKeysProvider);
      ref.invalidate(solarFavouriteFingerprintsProvider);
      messenger?.showSnackBar(
        SnackBar(
          content: Text('libraryCloudFavouriteRemoved'.tr(args: [track.title])),
        ),
      );
    } catch (error) {
      messenger?.showSnackBar(
        SnackBar(content: Text(describeServerError(error))),
      );
    } finally {
      activity.end(token);
    }
  }
}

/// The cover of one favourite: the device's own art when it holds a copy,
/// the account's `artwork_url` otherwise, and the heart when neither exists.
class _CloudFavouriteCover extends StatelessWidget {
  final CatalogItem track;
  final LibrarySong? song;

  const _CloudFavouriteCover({required this.track, required this.song});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final local = song;
    final art = track.artworkUrl;
    if (local != null) {
      return LibraryArtwork(
        sourceId: local.sourceId,
        artId: local.artId,
        size: 48,
        radius: SolRadius.xs,
      );
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(SolRadius.xs),
      child: SizedBox.square(
        dimension: 48,
        child: art == null || art.isEmpty
            ? ColoredBox(
                color: scheme.surfaceContainerHigh,
                child: Icon(
                  Symbols.favorite_rounded,
                  color: scheme.onSurfaceVariant,
                ),
              )
            : CachedNetworkImage(
                url: art,
                size: 48,
                fit: BoxFit.cover,
                placeholder: ColoredBox(
                  color: scheme.surfaceContainerHigh,
                  child: Icon(
                    Symbols.favorite_rounded,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                errorBuilder: (_, _, _) => ColoredBox(
                  color: scheme.surfaceContainerHigh,
                  child: Icon(
                    Symbols.favorite_rounded,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
      ),
    );
  }
}

/// One row of the account's favourites: the track, playable when this device
/// holds it, and the heart that takes it back out of the account.
///
/// A favourite no library holds has no song to draw a row from, so it keeps
/// its own two-line layout. It is written at the same metrics as [TrackRow]
/// so the list does not change rhythm at the one row the device cannot play.
class _CloudFavouriteRow extends ConsumerWidget {
  final CatalogItem track;
  final LibrarySong? song;
  final Widget artwork;
  final VoidCallback? onPlay;
  final VoidCallback? onAdjustMatch;
  final VoidCallback? onLongPress;

  const _CloudFavouriteRow({
    required this.track,
    required this.song,
    required this.artwork,
    required this.onPlay,
    this.onAdjustMatch,
    this.onLongPress,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final local = song;
    if (local != null) {
      return SongTrackRow(
        song: local,
        subtitle: songRowSubtitle(ref, local),
        trailing: local.duration == Duration.zero
            ? null
            : formatDuration(local.duration),
        artwork: artwork,
        onTap: onPlay,
        // The context menu owns long-press. A row-level onLongPress would race
        // it on touch and win on some platforms, leaving the menu unreachable;
        // the removal it used to run is the menu's last item instead.
        showMenu: onLongPress != null,
        removeLabel: onLongPress == null
            ? null
            : 'libraryCloudFavouriteRemove'.tr(),
        onRemove: onLongPress,
        extraMenuItems: [
          if (onAdjustMatch != null)
            SongMenuItem(
              label: 'favouriteMatchTitle'.tr(),
              icon: Symbols.tune_rounded,
              onSelected: onAdjustMatch,
            ),
        ],
      );
    }
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final row = Padding(
      padding: const EdgeInsets.symmetric(horizontal: SolSpace.md, vertical: 2),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onPlay,
          borderRadius: BorderRadius.circular(SolRadius.md),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: SolSpace.md,
              vertical: SolSpace.sm,
            ),
            child: Row(
              children: [
                artwork,
                const SizedBox(width: SolSpace.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        track.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        track.subtitle ?? 'pulsarPlaylistUnmatched'.tr(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: SolSpace.sm),
                IconButton(
                  tooltip: 'favouriteMatchFailedTooltip'.tr(),
                  onPressed: onAdjustMatch,
                  icon: Icon(
                    Symbols.warning_rounded,
                    size: 20,
                    color: scheme.error,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    final remove = onLongPress;
    if (remove == null && onAdjustMatch == null) return row;
    return ContextMenuWidget(
      previewBuilder: (context, child) =>
          Material(color: theme.colorScheme.surface, child: child),
      menuProvider: (_) => Menu(
        children: [
          if (onAdjustMatch case final adjust?)
            MenuAction(
              title: 'favouriteMatchTitle'.tr(),
              image: MenuImage.icon(Symbols.tune_rounded),
              callback: adjust,
            ),
          if (remove != null)
            MenuAction(
              title: 'libraryCloudFavouriteRemove'.tr(),
              image: MenuImage.icon(Symbols.delete_rounded),
              attributes: MenuActionAttributes(destructive: true),
              callback: remove,
            ),
        ],
      ),
      child: row,
    );
  }
}

/// One favourited album or playlist, as a row that opens its page.
///
/// A heart on a collection is not a track: there is nothing to play from the
/// row itself, so it opens what it names instead — the record page for an
/// album, the playlist page for a list. Its own source decides which, so a
/// Solink playlist (no library behind it) opens the cloud page and an album
/// opens the library's.
class _FavouriteCollectionRow extends ConsumerWidget {
  final CollectionFavourite favourite;

  const _FavouriteCollectionRow({required this.favourite});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final artId = favourite.artId;
    final outfit = favourite.artworkUrl;
    final isSolink = favourite.sourceId == kSolinkSourceId;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: SolSpace.md, vertical: 2),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: BorderRadius.circular(SolRadius.md),
          onTap: () => switch (favourite.kind) {
            FavouriteKind.album => context.router.push(
              AlbumDetailRoute(
                sourceId: favourite.sourceId,
                albumId: favourite.id,
                albumName: favourite.name,
              ),
            ),
            FavouriteKind.playlist ||
            FavouriteKind.track when isSolink => context.router.push(
              PulsarPlaylistDetailRoute(
                playlistId: favourite.id,
                playlistName: favourite.name,
              ),
            ),
            _ => context.router.push(
              PlaylistDetailRoute(
                sourceId: favourite.sourceId,
                playlistId: favourite.id,
                playlistName: favourite.name,
              ),
            ),
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: SolSpace.md,
              vertical: SolSpace.sm,
            ),
            child: Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(SolRadius.xs),
                  child: SizedBox.square(
                    dimension: 48,
                    child: switch (favourite) {
                      _ when artId != null => LibraryArtwork(
                        sourceId: favourite.sourceId,
                        artId: artId,
                        size: 48,
                        radius: SolRadius.xs,
                        fallbackIcon: _icon,
                      ),
                      _ when outfit != null && outfit.isNotEmpty =>
                        CachedNetworkImage(
                          url: outfit,
                          size: 48,
                          fit: BoxFit.cover,
                          placeholder: ColoredBox(
                            color: scheme.surfaceContainerHigh,
                            child: Icon(_icon, color: scheme.onSurfaceVariant),
                          ),
                          errorBuilder: (_, _, _) => ColoredBox(
                            color: scheme.surfaceContainerHigh,
                            child: Icon(_icon, color: scheme.onSurfaceVariant),
                          ),
                        ),
                      _ => ColoredBox(
                        color: scheme.surfaceContainerHigh,
                        child: Icon(_icon, color: scheme.onSurfaceVariant),
                      ),
                    },
                  ),
                ),
                const SizedBox(width: SolSpace.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        favourite.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        [_kindLabel, ?favourite.subtitle].join('  ·  '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(
                  Symbols.chevron_right_rounded,
                  color: scheme.onSurfaceVariant,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  IconData get _icon => switch (favourite.kind) {
    FavouriteKind.album => Symbols.album,
    FavouriteKind.playlist => Symbols.playlist_play,
    FavouriteKind.track => Symbols.music_note_rounded,
  };

  String get _kindLabel => switch (favourite.kind) {
    FavouriteKind.album => 'albumsEyebrow'.tr(),
    FavouriteKind.playlist =>
      favourite.sourceId == kSolinkSourceId
          ? 'pulsarPlaylistKind'.tr()
          : 'playlistsKind'.tr(),
    FavouriteKind.track => 'libraryCloudFavouriteTrack'.tr(),
  };
}
