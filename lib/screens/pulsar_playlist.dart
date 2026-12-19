import 'package:auto_route/auto_route.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:groovy_box/core/responsive.dart';
import 'package:groovy_box/core/theme.dart';
import 'package:groovy_box/library/manual_matches.dart';
import 'package:groovy_box/library/models.dart';
import 'package:groovy_box/player/player.dart';
import 'package:groovy_box/pulsar/models.dart';
import 'package:groovy_box/pulsar/providers.dart';
import 'package:groovy_box/solarpass/providers.dart';
import 'package:groovy_box/widgets/artwork.dart';
import 'package:groovy_box/widgets/collection_favourite.dart';
import 'package:groovy_box/widgets/common.dart';
import 'package:groovy_box/widgets/entity_match_sheet.dart';
import 'package:groovy_box/widgets/format.dart';
import 'package:groovy_box/widgets/playlist_detail_ui.dart';
import 'package:groovy_box/widgets/playlist_name_dialog.dart';
import 'package:groovy_box/widgets/selection_actions.dart';
import 'package:groovy_box/widgets/song_actions.dart';
import 'package:groovy_box/widgets/song_menu.dart';
import 'package:groovy_box/widgets/track_selection.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

/// One cloud playlist's tracks, with a play-all button.
///
/// The playlist lives on Pulsar; the tracks it names are matched against the
/// connected library sources, so what plays is the user's own copy of the
/// recording. A track no source holds is skipped rather than shown as a
/// blank: a playlist is not a graveyard, here either.
///
/// The page reads the detail endpoint, not the list: the list never preloads
/// items, so a page built from it showed every cloud playlist as empty.
/// Editing is here because this is the only surface that knows the item ids
/// a removal needs — adding happens where tracks are, through the player's
/// add-to-playlist action.
///
/// The creator of a Solink playlist is the account that made it: the list
/// endpoint only ever returns the signed-in account's own collections, so the
/// hero names that account rather than the first track's artist.
@RoutePage()
class PulsarPlaylistDetailScreen extends ConsumerStatefulWidget {
  final String playlistId;
  final String? playlistName;
  final String? ownerName;

  const PulsarPlaylistDetailScreen({
    super.key,
    @PathParam('playlistId') required this.playlistId,
    this.playlistName,
    this.ownerName,
  });

  @override
  ConsumerState<PulsarPlaylistDetailScreen> createState() =>
      _PulsarPlaylistDetailScreenState();
}

class _PulsarPlaylistDetailScreenState
    extends ConsumerState<PulsarPlaylistDetailScreen> {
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

  bool _matchesRow(PlaylistItem item, LibrarySong? song, String rawQuery) {
    if (song != null && matchesPlaylistQuery(song, rawQuery)) return true;
    final track = item.catalogItem;
    return matchesPlaylistText(track?.title, track?.subtitle, rawQuery);
  }

  void _onSelectionChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _rename(String current) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    final name = await askPlaylistName(
      context,
      title: 'ownedPlaylistRenameTitle'.tr(),
      initial: current,
      confirmLabelKey: 'commonSave',
    );
    if (name == null || name == current) return;
    try {
      await ref
          .read(pulsarPlaylistsProvider.notifier)
          .rename(widget.playlistId, name);
    } catch (error) {
      messenger?.showSnackBar(
        SnackBar(content: Text(describeServerError(error))),
      );
    }
  }

  Future<void> _confirmDelete() async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    final agreed = await confirmDeletePlaylist(
      context,
      titleKey: 'pulsarPlaylistDeleteTitle',
      messageKey: 'pulsarPlaylistDeleteMessage',
    );
    if (!agreed) return;
    final playlist = ref
        .read(pulsarPlaylistsProvider)
        .value
        ?.where((p) => p.id == widget.playlistId)
        .firstOrNull;
    if (playlist == null) return;
    try {
      await ref.read(pulsarPlaylistsProvider.notifier).delete(playlist);
      if (mounted) context.router.maybePop();
    } catch (error) {
      messenger?.showSnackBar(
        SnackBar(content: Text(describeServerError(error))),
      );
    }
  }

  /// Removes one track, with an undo window rather than a confirm: the
  /// removal is one tap to redo, and a confirm would be asked on every
  /// tidying pass through a playlist.
  Future<void> _removeItem(
    PulsarPlaylist playlist,
    PlaylistItem item,
    LibrarySong song,
  ) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      await ref
          .read(pulsarPlaylistsProvider.notifier)
          .removeItem(playlist, item);
      ref.invalidate(pulsarPlaylistDetailProvider(widget.playlistId));
      messenger?.showSnackBar(
        SnackBar(
          content: Text('ownedPlaylistRemoved'.tr(args: [song.playing.title])),
          action: SnackBarAction(
            label: 'commonUndo'.tr(),
            onPressed: () async {
              await ref
                  .read(pulsarPlaylistsProvider.notifier)
                  .addSong(playlist, song);
              ref.invalidate(pulsarPlaylistDetailProvider(widget.playlistId));
            },
          ),
        ),
      );
    } catch (error) {
      messenger?.showSnackBar(
        SnackBar(content: Text(describeServerError(error))),
      );
    }
  }

  /// Removes every ticked item in one pass. The server has no batch delete,
  /// so this is several requests; a failure is reported and the page is
  /// re-read either way, because what remains is the truth.
  Future<void> _removeSelected(
    PulsarPlaylist playlist,
    List<PlaylistItem> items,
  ) async {
    if (items.isEmpty) return;
    final agreed = await confirmBatchRemove(context, count: items.length);
    if (!agreed || !mounted) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      await ref
          .read(pulsarPlaylistsProvider.notifier)
          .removeItems(playlist, items);
      messenger?.showSnackBar(
        SnackBar(
          content: Text('playlistSelectionRemoved'.plural(items.length)),
        ),
      );
    } catch (error) {
      messenger?.showSnackBar(
        SnackBar(content: Text(describeServerError(error))),
      );
    } finally {
      ref.invalidate(pulsarPlaylistDetailProvider(widget.playlistId));
      _selection.end();
    }
  }

  /// The ticked rows' playable copies, in playlist order.
  List<LibrarySong> _selectedSongs(List<(PlaylistItem, LibrarySong?)> pairs) =>
      [
        for (final (item, song) in pairs)
          if (_selection.contains(item.id)) ?song,
      ];

  /// Puts the ticked tracks into another playlist. Rows the libraries cannot
  /// name carry no song, so they are not offered: there is nothing to write.
  Future<void> _addSelected(List<(PlaylistItem, LibrarySong?)> pairs) =>
      addSelectedSongsToPlaylist(context, _selection, _selectedSongs(pairs));

  /// Keeps the ticked tracks on this device.
  Future<void> _downloadSelected(List<(PlaylistItem, LibrarySong?)> pairs) =>
      downloadSongsWithFeedback(context, ref, _selectedSongs(pairs));

  @override
  Widget build(BuildContext context) {
    final detail = ref.watch(pulsarPlaylistDetailProvider(widget.playlistId));
    // The bar floats above the page, so the list reserves its height too:
    // the last row must be able to scroll out from under it.
    final barOffset = solFloatingBarOffset(context);
    final extraBottom = _selection.active
        ? kSelectionBarHeight + SolSpace.md
        : 0.0;
    final myAccount = ref.watch(solarpassAccountProvider).value;
    final playlist = detail.value;
    final isOwner =
        playlist == null ||
        playlist.accountId == null ||
        playlist.accountId == myAccount?.id;
    final creator =
        widget.ownerName ?? (isOwner ? myAccount?.displayName : null);

    // The bar floats outside the scroll view, so it reads the same resolved
    // list the rows do. Both are derived from the same two providers; a null
    // playlist or an unresolved list simply means nothing is tickable yet.
    final resolved = playlist == null
        ? null
        : ref.watch(pulsarPlaylistSongsProvider(playlist)).value;
    // The resolver is index-aligned with the items, so a track the libraries
    // cannot name keeps its row instead of shifting the ones after it.
    final pairs = playlist == null || resolved == null
        ? const <(PlaylistItem, LibrarySong?)>[]
        : [
            for (var i = 0; i < playlist.items.length; i++)
              (playlist.items[i], resolved[i]),
          ];
    final selected = _selectedSongs(pairs);

    return Scaffold(
      body: SelectionBarOverlay(
        selection: _selection,
        bottom: barOffset,
        bar: SelectionToolbar(
          selection: _selection,
          keys: [for (final (item, _) in pairs) item.id],
          onPlay: () => ref
              .read(playbackProvider.notifier)
              .playQueue(_selectedSongs(pairs)),
          onAddToPlaylist: () => _addSelected(pairs),
          onCreateStation: SongActionsRunner.canCreateStation(ref, selected)
              ? () => SongActionsRunner.startStation(context, selected)
              : null,
          onDownload: () => _downloadSelected(pairs),
          onRemove: !isOwner
              ? null
              : () => switch (playlist) {
                  final playlist? => _removeSelected(playlist, [
                    for (final (item, _) in pairs)
                      if (_selection.contains(item.id)) item,
                  ]),
                  null => null,
                },
        ),
        child: ContentFrame(
          child: PageScrollView(
            extraBottom: extraBottom,
            slivers: [
              SliverToBoxAdapter(
                child: BackButtonRow(onBack: () => context.router.maybePop()),
              ),
              ...detail.when(
                data: (playlist) {
                  final list = ref.watch(pulsarPlaylistSongsProvider(playlist));
                  return list.when(
                    data: (list) {
                      if (playlist.items.isEmpty) {
                        return [
                          SliverToBoxAdapter(
                            child: EmptyState(
                              icon: Symbols.cloud_rounded,
                              title: 'pulsarPlaylistEmptyTitle'.tr(),
                              message: 'pulsarPlaylistEmptyMessage'.tr(),
                            ),
                          ),
                        ];
                      }
                      final rows = [
                        for (var i = 0; i < playlist.items.length; i++)
                          (playlist.items[i], list[i]),
                      ];
                      final filteredRows = [
                        for (final pair in rows)
                          if (_matchesRow(pair.$1, pair.$2, _query)) pair,
                      ];
                      final playable = [for (final (_, song) in rows) ?song];
                      final totalDuration = totalPlaylistDuration(playable);
                      // The collection's own cover, or its first named track's
                      // when the cloud record has none: a playlist filled by
                      // uploading tracks never had an artwork_url of its own.
                      final cover =
                          playlist.artworkUrl ??
                          rows
                              .map((pair) => pair.$1.catalogItem?.artworkUrl)
                              .whereType<String>()
                              .where((url) => url.isNotEmpty)
                              .firstOrNull;
                      return [
                        SliverToBoxAdapter(
                          child: PlaylistHero(
                            artworkUrl: cover,
                            title: playlist.name.isEmpty
                                ? 'pulsarPlaylistKind'.tr()
                                : playlist.name,
                            subtitle: [
                              if (creator != null && creator.isNotEmpty)
                                creator,
                              if (playlist.description != null &&
                                  playlist.description!.isNotEmpty)
                                playlist.description!,
                            ].join('  ·  '),
                            meta: [
                              'settingsSectionSolarNetwork'.tr(),
                              'playlistsTrackCount'.plural(
                                playlist.items.length,
                              ),
                              if (totalDuration > Duration.zero)
                                formatListeningTime(totalDuration),
                            ].join('  ·  '),
                            fallbackIcon: Symbols.cloud_rounded,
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
                            quickActions: [
                              // A Solink playlist is a favourite in its own
                              // right: its source is [kSolinkSourceId], since
                              // no library behind it can be asked.
                              CollectionFavouriteButton(
                                favourite: solinkPlaylistFavourite(
                                  playlist,
                                  cover: cover,
                                ),
                              ),
                            ],
                            menuActions: [
                              if (isOwner)
                                HeroMenuAction(
                                  label: 'ownedPlaylistRename'.tr(),
                                  icon: Symbols.edit_rounded,
                                  onPressed: () => _rename(playlist.name),
                                ),
                              if (SongActionsRunner.canCreateStation(
                                ref,
                                playable,
                              ))
                                HeroMenuAction(
                                  label: 'playerCreateStation'.tr(),
                                  icon: Symbols.radio_rounded,
                                  onPressed: () =>
                                      SongActionsRunner.startStation(
                                        context,
                                        playable,
                                      ),
                                ),
                              HeroMenuAction(
                                label: 'playlistsSelectMode'.tr(),
                                icon: Symbols.checklist_rounded,
                                onPressed: _selection.begin,
                              ),
                              if (isOwner)
                                HeroMenuAction(
                                  label: 'commonDelete'.tr(),
                                  icon: Symbols.delete_rounded,
                                  destructive: true,
                                  onPressed: _confirmDelete,
                                ),
                            ],
                          ),
                        ),
                        SliverToBoxAdapter(
                          child: PlaylistSearchBar(
                            controller: _searchController,
                            query: _query,
                            onChanged: (value) =>
                                setState(() => _query = value),
                            totalCount: rows.length,
                            matchedCount: filteredRows.length,
                          ),
                        ),
                        if (filteredRows.isEmpty)
                          SliverToBoxAdapter(
                            child: playlistSearchNoMatches(
                              onClear: _clearSearch,
                            ),
                          )
                        else
                          SliverList.builder(
                            itemCount: filteredRows.length,
                            itemBuilder: (context, index) {
                              final (item, song) = filteredRows[index];
                              final track = item.catalogItem;
                              void openMatchSheet() =>
                                  EntityMatchSheet.showSong(
                                    context,
                                    matchKey: ManualMatches.cloudItemKey(
                                      playlist.id,
                                      item.id,
                                      item.catalogId,
                                    ),
                                    referenceTitle:
                                        track?.title ?? song?.title ?? '',
                                    referenceSubtitle:
                                        track?.subtitle ?? song?.artist,
                                    referenceArtworkUrl: track?.artworkUrl,
                                    referenceDurationSeconds:
                                        track?.durationSeconds,
                                    referenceLabel: 'favouriteMatchRemote'.tr(),
                                    currentSong: song,
                                  );
                              void onTap() {
                                if (_selection.active) {
                                  _selection.toggle(item.id);
                                  return;
                                }
                                if (song == null) {
                                  openMatchSheet();
                                  return;
                                }
                                ref
                                    .read(playbackProvider.notifier)
                                    .playQueue(
                                      playable,
                                      startIndex: playable.indexOf(song),
                                    );
                              }

                              final artwork = SelectionCover(
                                selection: _selection,
                                rowKey: item.id,
                                child: LibraryArtwork(
                                  sourceId: song?.sourceId,
                                  artId: song?.artId,
                                  size: 46,
                                  radius: SolRadius.xs,
                                  fallbackIcon: Symbols.cloud_rounded,
                                ),
                              );
                              final row = song == null || track == null
                                  ? TrackRow(
                                      title: track?.title ?? '',
                                      subtitle: 'pulsarPlaylistUnmatched'.tr(),
                                      artwork: artwork,
                                      trailing: track?.durationSeconds == null
                                          ? null
                                          : formatDuration(
                                              Duration(
                                                seconds:
                                                    track!.durationSeconds!,
                                              ),
                                            ),
                                      trailingAction: _selection.active
                                          ? null
                                          : IconButton(
                                              tooltip:
                                                  'favouriteMatchFailedTooltip'
                                                      .tr(),
                                              onPressed: openMatchSheet,
                                              icon: const Icon(
                                                Symbols.tune_rounded,
                                                size: 18,
                                              ),
                                            ),
                                      onTap: onTap,
                                    )
                                  : SongTrackRow(
                                      song: song,
                                      subtitle: playlistTrackSubtitle(
                                        ref,
                                        song,
                                      ),
                                      trailing: formatDuration(song.duration),
                                      artwork: artwork,
                                      queue: playable,
                                      queueIndex: playable.indexOf(song),
                                      showMenu: !_selection.active,
                                      showMatchAction: false,
                                      extraMenuItems: [
                                        SongMenuItem(
                                          label: 'favouriteMatchTitle'.tr(),
                                          icon: Symbols.tune_rounded,
                                          onSelected: openMatchSheet,
                                        ),
                                      ],
                                      removeLabel: isOwner
                                          ? 'playlistRemoveTrack'.tr()
                                          : null,
                                      onRemove: isOwner
                                          ? () => _removeItem(
                                              playlist,
                                              item,
                                              song,
                                            )
                                          : null,
                                      onTap: onTap,
                                    );
                              return PlaylistAnimatedRow(
                                index: index,
                                child: row,
                              );
                            },
                          ),
                      ];
                    },
                    loading: () => [playlistLoadingSliver()],
                    error: (error, _) => [
                      playlistLoadErrorSliver(
                        context: context,
                        error: error,
                        onRetry: () => ref.invalidate(
                          pulsarPlaylistDetailProvider(widget.playlistId),
                        ),
                      ),
                    ],
                  );
                },
                loading: () => [playlistLoadingSliver()],
                error: (error, _) => [
                  playlistLoadErrorSliver(
                    context: context,
                    error: error,
                    onRetry: () => ref.invalidate(
                      pulsarPlaylistDetailProvider(widget.playlistId),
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
}
