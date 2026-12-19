import 'package:auto_route/auto_route.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:groovy_box/core/app.dart';
import 'package:groovy_box/core/responsive.dart';
import 'package:groovy_box/core/theme.dart';
import 'package:groovy_box/library/apple_adapter.dart';
import 'package:groovy_box/library/downloads.dart';
import 'package:groovy_box/library/manual_matches.dart';
import 'package:groovy_box/library/models.dart';
import 'package:groovy_box/library/providers.dart';
import 'package:groovy_box/library/track_filter.dart';
import 'package:groovy_box/player/player.dart';
import 'package:groovy_box/pulsar/metadata.dart';
import 'package:groovy_box/pulsar/providers.dart';
import 'package:groovy_box/widgets/artist_navigation.dart';
import 'package:groovy_box/widgets/collection_favourite.dart';
import 'package:groovy_box/widgets/common.dart';
import 'package:groovy_box/widgets/download_actions.dart';
import 'package:groovy_box/widgets/entity_match_sheet.dart';
import 'package:groovy_box/widgets/entity_metadata.dart';
import 'package:groovy_box/widgets/format.dart';
import 'package:groovy_box/widgets/playlist_detail_ui.dart';
import 'package:groovy_box/widgets/reviews_sheet.dart';
import 'package:groovy_box/widgets/section.dart';
import 'package:groovy_box/widgets/selection_actions.dart';
import 'package:groovy_box/widgets/song_actions.dart';
import 'package:groovy_box/widgets/track_selection.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

/// The album tile is a shared widget now: the dashboard's album shelves draw
/// the same card, so it lives with the other shelves and this page re-exports
/// it for the collection screens that already import this file.
export 'package:groovy_box/widgets/album_card.dart';

/// One album's track list, with a play-all header.
///
/// On a wide window the cover and the actions sit side by side above the
/// tracks instead of stacking in the middle of the page.
@RoutePage()
class AlbumDetailScreen extends ConsumerStatefulWidget {
  /// Which library the album belongs to; albums are only unique per source.
  final String sourceId;
  final String albumId;
  final String? albumName;

  const AlbumDetailScreen({
    super.key,
    @PathParam('sourceId') required this.sourceId,
    @PathParam('albumId') required this.albumId,
    this.albumName,
  });

  @override
  ConsumerState<AlbumDetailScreen> createState() => _AlbumDetailScreenState();
}

class _AlbumDetailScreenState extends ConsumerState<AlbumDetailScreen> {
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

  @override
  Widget build(BuildContext context) {
    final ref = this.ref;
    final sourceId = widget.sourceId;
    final albumId = widget.albumId;
    final albumName = widget.albumName;
    final ref0 = (sourceId: sourceId, id: albumId);
    final matchedAlbum = ref.watch(
      manualMatchesProvider.select(
        (state) => state.albums[ManualMatches.albumKey(sourceId, albumId)],
      ),
    );
    final effectiveSourceId = matchedAlbum?.sourceId ?? sourceId;
    // The page's tracklist, from wherever it can be played: this album's own
    // source first, then any other connected library that holds the same
    // record. A cloud account that answers with a store album the user never
    // added is the case the second half exists for — the page then lists the
    // copy the device can actually play instead of saying "empty".
    final tracks = ref.watch(
      albumTracksProvider((album: ref0, title: albumName)),
    );
    // The album itself, apart from its tracks: a store album still has a
    // name, a year and a cover, and the hero needs them even when nothing in
    // the list can be played.
    final info = ref.watch(albumInfoProvider(ref0)).value;
    final firstSong = tracks.value?.firstOrNull;
    final artist = firstSong?.artist ?? info?.artist;
    final title = info?.name ?? albumName ?? firstSong?.album;
    // The artist page is addressed per source; the credit comes from whichever
    // copy of the record is playing, falling back to the album itself. The id
    // and its source stay paired: an id minted by the album's own source is
    // not valid for a fallback copy from another library.
    final trackArtistId = firstSong?.artistId;
    final artistSourceId = trackArtistId != null
        ? firstSong!.sourceId
        : effectiveSourceId;
    final artistId = trackArtistId ?? info?.artistId;
    final source = ref.watch(librarySourceByIdProvider)[sourceId];
    final catalogId =
        source is AppleMusicSource && RegExp(r'^\d+$').hasMatch(albumId)
        ? albumId
        : null;
    final metadata = title == null
        ? const AsyncValue<PulsarEntityMetadata?>.data(null)
        : ref.watch(
            pulsarAlbumProfileProvider(
              title: title,
              artist: artist,
              language: Localizations.localeOf(context).languageCode,
              catalogId: catalogId,
            ),
          );
    final profile = metadata.value;
    final discLayout = resolveAlbumDiscs(
      tracks.value ?? const <LibrarySong>[],
      discOf: (song) => song.discNumber,
      trackOf: (song) => song.track,
    );
    final list = discLayout.ordered;
    // The fleet's tracklist describes the record; it is not a set of files.
    // It stands in only when this device holds none of the album, because
    // mixing rows that cannot play into a playable list would make "play
    // all" silently skip half the record.
    final fleetDiscLayout = resolveAlbumDiscs(
      list.isEmpty
          ? profile?.tracks ?? const <PulsarAlbumTrack>[]
          : const <PulsarAlbumTrack>[],
      discOf: (track) => track.disc,
      trackOf: (track) => track.position > 0 ? track.position : null,
    );
    final fleetTracks = fleetDiscLayout.entries;
    // Kept paired with its position in the record: the search narrows the
    // rows, but the number and the queue still name the track's place in the
    // album rather than its place in the filtered view.
    final filtered = [
      for (var i = 0; i < discLayout.entries.length; i++)
        if (matchesPlaylistQuery(discLayout.entries[i].item, _query))
          (index: i, entry: discLayout.entries[i]),
    ];
    final keys = [for (final song in list) DownloadsController.keyOf(song)];
    final selected = [
      for (final song in list)
        if (_selection.contains(DownloadsController.keyOf(song))) song,
    ];
    final barOffset = solFloatingBarOffset(context);
    final extraBottom = _selection.active
        ? kSelectionBarHeight + SolSpace.md
        : 0.0;

    final displayTitle =
        albumName ?? title ?? info?.name ?? 'albumsDetailTitleFallback'.tr();
    final heroYear = firstSong?.year ?? info?.year;

    void openAlbumMatch() {
      EntityMatchSheet.showAlbum(
        context,
        target: ref0,
        albumTitle: displayTitle,
        artistName: artist,
        artId: firstSong?.artId ?? info?.artId,
        artworkUrl: (firstSong?.artId ?? info?.artId) == null
            ? profile?.artworkUrl
            : null,
        year: heroYear,
      );
    }

    return Scaffold(
      body: SelectionBarOverlay(
        selection: _selection,
        bottom: barOffset,
        bar: SelectionToolbar(
          selection: _selection,
          keys: keys,
          onPlay: () => _playSelected(list),
          onCreateStation: SongActionsRunner.canCreateStation(ref, selected)
              ? () => SongActionsRunner.startStation(context, selected)
              : null,
          onDownload: () => _downloadSelected(list),
          onRemove: () => _removeSelectedDownloads(list),
          removeTooltip: 'downloadsSelectionRemove'.tr(),
        ),
        child: ContentFrame(
          child: PageScrollView(
            extraBottom: extraBottom,
            slivers: [
              // The way back is the only chrome an album keeps: the hero below
              // names the record, its artist and its year, so a bar repeating
              // one of those three was the page's own name drawn twice.
              SliverToBoxAdapter(
                child: BackButtonRow(onBack: () => context.router.maybePop()),
              ),
              // One hero whether or not the source returned tracks. A record
              // the fleet knows and the library does not is still a record,
              // and a page that opened on "this album is empty" over a title
              // it already knew was saying less than it could.
              SliverToBoxAdapter(
                child: PlaylistHero(
                  sourceId: firstSong?.sourceId ?? effectiveSourceId,
                  artId: firstSong?.artId ?? info?.artId,
                  // The server's own cover wins when it has one; with neither,
                  // the fleet's cover, then the hero's fallback icon.
                  artworkUrl: (firstSong?.artId ?? info?.artId) == null
                      ? profile?.artworkUrl
                      : null,
                  title: displayTitle,
                  subtitle: artist ?? 'commonUnknownArtist'.tr(),
                  onSubtitleTap: artistId == null || artist == null
                      ? null
                      : () => openArtistFromCredit(
                          context,
                          sourceId: artistSourceId,
                          artistId: artistId,
                          artistName: artist,
                        ),
                  meta: [
                    // The fleet knows the release date even when the library's
                    // tags carry no year.
                    if (firstSong?.year != null)
                      '${firstSong!.year}'
                    else if (info?.year != null)
                      '${info!.year}'
                    else if (profile?.releaseDate != null)
                      profile!.releaseDate!.split('-').first,
                    if (profile?.caption != null &&
                        profile!.caption!.isNotEmpty)
                      profile.caption!,
                    if (firstSong?.albumArtist != null &&
                        firstSong!.albumArtist != firstSong.artist)
                      firstSong.albumArtist!,
                  ].join('  ·  '),
                  fallbackIcon: Symbols.album,
                  onPlay: list.isEmpty
                      ? null
                      : () => ref
                            .read(playbackProvider.notifier)
                            .playQueue(
                              playableTracks(
                                list,
                                skip: ref.read(
                                  skipInstrumentalTracksEnabledProvider,
                                ),
                              ),
                            ),
                  onShuffle: list.isEmpty
                      ? null
                      : () {
                          final notifier = ref.read(playbackProvider.notifier);
                          notifier.playQueue(
                            playableTracks(
                              list,
                              skip: ref.read(
                                skipInstrumentalTracksEnabledProvider,
                              ),
                            ),
                          );
                          notifier.setShuffle(true);
                        },
                  quickActions: [
                    // The heart is outside the playable guard: a record the
                    // device cannot stream is still one the user may like, and
                    // the account is where that opinion lives.
                    CollectionFavouriteButton(
                      favourite: albumFavourite(
                        info ??
                            LibraryAlbum(
                              sourceId: sourceId,
                              id: albumId,
                              name:
                                  albumName ??
                                  title ??
                                  'albumsDetailTitleFallback'.tr(),
                              duration: Duration.zero,
                              artist: artist,
                              artId: firstSong?.artId,
                              year: firstSong?.year ?? info?.year,
                            ),
                        artworkUrl: (firstSong?.artId ?? info?.artId) == null
                            ? profile?.artworkUrl
                            : null,
                      ),
                    ),
                    if (list.isNotEmpty) CollectionDownloadButton(songs: list),
                  ],
                  menuActions: [
                    if (SongActionsRunner.canCreateStation(ref, list))
                      HeroMenuAction(
                        label: 'playerCreateStation'.tr(),
                        icon: Symbols.radio_rounded,
                        onPressed: () =>
                            SongActionsRunner.startStation(context, list),
                      ),
                    if (list.isNotEmpty && !_selection.active)
                      HeroMenuAction(
                        label: 'playlistsSelectMode'.tr(),
                        icon: Symbols.checklist_rounded,
                        onPressed: _selection.begin,
                      ),
                    HeroMenuAction(
                      label: 'reviewsTitle'.tr(),
                      icon: Symbols.rate_review_rounded,
                      onPressed: () => showAlbumReviewsSheet(
                        context,
                        title: displayTitle,
                        artist: artist,
                        catalogId: profile?.id,
                        artworkUrl: profile?.artworkUrl,
                        sourceId: sourceId,
                        albumId: albumId,
                      ),
                    ),
                    HeroMenuAction(
                      label: 'favouriteMatchTitle'.tr(),
                      icon: Symbols.tune_rounded,
                      active: matchedAlbum != null,
                      onPressed: openAlbumMatch,
                    ),
                  ],
                ),
              ),
              ...tracks.when(
                // Nothing to list and nothing to describe it: the record really
                // is unavailable. When the fleet has the tracklist, that block
                // below says so instead of two contradicting messages.
                data: (_) {
                  if (list.isEmpty && fleetTracks.isEmpty && profile == null) {
                    return [
                      SliverToBoxAdapter(
                        child: EmptyState(
                          compact: true,
                          icon: Symbols.album,
                          title: 'albumsDetailEmptyTitle'.tr(),
                          message: 'albumsDetailEmptyMessage'.tr(),
                          action: FilledButton.tonalIcon(
                            onPressed: openAlbumMatch,
                            icon: const Icon(Symbols.tune_rounded, size: 18),
                            label: Text('favouriteMatchTitle'.tr()),
                          ),
                        ),
                      ),
                    ];
                  }
                  // A record the device cannot play has no tracklist to
                  // search; the fleet's description stands in below instead.
                  if (list.isEmpty) return const [];
                  return [
                    SliverToBoxAdapter(
                      child: PlaylistSearchBar(
                        controller: _searchController,
                        query: _query,
                        onChanged: (value) => setState(() => _query = value),
                        totalCount: list.length,
                        matchedCount: filtered.length,
                        hintText: 'albumsSearchHint'.tr(),
                      ),
                    ),
                    if (filtered.isEmpty)
                      SliverToBoxAdapter(
                        child: playlistSearchNoMatches(onClear: _clearSearch),
                      )
                    else
                      SliverList.builder(
                        itemCount: filtered.length,
                        itemBuilder: (context, position) {
                          final row = filtered[position];
                          final index = row.index;
                          final entry = row.entry;
                          final song = entry.item;
                          final key = DownloadsController.keyOf(song);
                          final showDiscHeader =
                              discLayout.isMultiDisc &&
                              (position == 0 ||
                                  filtered[position - 1].entry.disc !=
                                      entry.disc);
                          final trackRow = SongTrackRow(
                            song: song,
                            // An album is a sequence: the number is the
                            // position in the record, which the title does not
                            // carry. In selection mode the same slot carries
                            // the tick so rows stay compact without redundant
                            // per-track album covers.
                            leading: SelectionLeading(
                              selection: _selection,
                              rowKey: key,
                              child: Text(
                                '${song.track ?? entry.indexInDisc + 1}',
                                style: Theme.of(context).textTheme.labelMedium
                                    ?.copyWith(
                                      color: Theme.of(context)
                                          .colorScheme
                                          .onSurfaceVariant,
                                      fontFeatures: const [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                              ),
                            ),
                            subtitle: song.artist ?? 'commonUnknownArtist'.tr(),
                            trailing: formatDuration(song.duration),
                            queue: list,
                            queueIndex: index,
                            showMenu: !_selection.active,
                            onTap: () {
                              if (_selection.active) {
                                _selection.toggle(key);
                                return;
                              }
                              ref
                                  .read(playbackProvider.notifier)
                                  .playQueue(list, startIndex: index);
                            },
                          );
                          return PlaylistAnimatedRow(
                            index: position,
                            child: showDiscHeader
                                ? Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      AlbumDiscHeader(
                                        disc: entry.disc,
                                        isFirst: position == 0,
                                      ),
                                      trackRow,
                                    ],
                                  )
                                : trackRow,
                          );
                        },
                      ),
                  ];
                },
                loading: () => [playlistLoadingSliver()],
                error: (error, _) => [
                  playlistLoadErrorSliver(
                    context: context,
                    titleKey: 'albumsDetailLoadError',
                    error: error,
                    onRetry: () {
                      ref.invalidate(albumSongsProvider(ref0));
                      ref.invalidate(
                        albumTracksProvider((album: ref0, title: albumName)),
                      );
                    },
                  ),
                ],
              ),
              // What the record holds, from the fleet, when this device can
              // play none of it. Rows are not tappable: nothing here resolves
              // to a stream, and a row that does nothing is worse than one
              // that plainly says "not here".
              if (fleetTracks.isNotEmpty) ...[
                SliverToBoxAdapter(
                  child: SectionHeader(title: 'albumsTracklist'.tr()),
                ),
                SliverList.builder(
                  itemCount: fleetTracks.length,
                  itemBuilder: (context, index) {
                    final entry = fleetTracks[index];
                    final track = entry.item;
                    final showDiscHeader =
                        fleetDiscLayout.isMultiDisc &&
                        (index == 0 ||
                            fleetTracks[index - 1].disc != entry.disc);
                    final row = TrackRow(
                      leading: Text(
                        '${track.position == 0 ? entry.indexInDisc + 1 : track.position}',
                        style: Theme.of(context).textTheme.labelMedium
                            ?.copyWith(
                              color: Theme.of(context)
                                  .colorScheme
                                  .onSurfaceVariant,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                      ),
                      title: track.title,
                      subtitle: track.artist ?? artist ?? '',
                      trailing: track.length > Duration.zero
                          ? formatDuration(track.length)
                          : null,
                    );
                    if (!showDiscHeader) return row;
                    return Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        AlbumDiscHeader(disc: entry.disc, isFirst: index == 0),
                        row,
                      ],
                    );
                  },
                ),
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(
                      SolSpace.xxl,
                      SolSpace.sm,
                      SolSpace.xxl,
                      SolSpace.md,
                    ),
                    child: Text(
                      'albumsTracklistNotHeld'.tr(),
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ),
              ],
              // The record's own note sits after its tracklist: the tracks are
              // what the page is for, and a long summary above them would push
              // the first song off the opening screen. A record with nothing
              // playable still gets its note here, where the page would
              // otherwise end on "not held" and say nothing about the album.
              if (profile != null)
                SliverToBoxAdapter(
                  child: EntityOverview(
                    metadata: profile,
                    title: 'albumsAbout'.tr(),
                    // The hero above already states the year when the fleet
                    // knows it; the note should not say it twice.
                    showReleaseYear: false,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  void _playSelected(List<LibrarySong> list) {
    final songs = [
      for (final song in list)
        if (_selection.contains(DownloadsController.keyOf(song))) song,
    ];
    if (songs.isEmpty) return;
    ref.read(playbackProvider.notifier).playQueue(songs);
  }

  Future<void> _downloadSelected(List<LibrarySong> list) {
    final songs = [
      for (final song in list)
        if (_selection.contains(DownloadsController.keyOf(song))) song,
    ];
    return downloadSongsWithFeedback(context, ref, songs);
  }

  Future<void> _removeSelectedDownloads(List<LibrarySong> list) async {
    final songs = [
      for (final song in list)
        if (_selection.contains(DownloadsController.keyOf(song))) song,
    ];
    if (songs.isEmpty) return;
    final agreed = await confirmDownloadRemoval(context, count: songs.length);
    if (!agreed || !mounted) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    await ref.read(downloadsControllerProvider.notifier).removeMany(songs);
    _selection.end();
    messenger?.showSnackBar(
      SnackBar(content: Text('downloadsSelectionRemoved'.plural(songs.length))),
    );
  }
}
