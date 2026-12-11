import 'package:auto_route/auto_route.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:groovy_box/core/connectivity.dart';
import 'package:groovy_box/core/router.gr.dart';
import 'package:groovy_box/core/theme.dart';
import 'package:groovy_box/data/local/library_database.dart';
import 'package:groovy_box/library/catalog.dart';
import 'package:groovy_box/library/downloads.dart';
import 'package:groovy_box/library/models.dart';
import 'package:groovy_box/library/providers.dart' hide OwnedPlaylistEntry;
import 'package:groovy_box/library/track_identity.dart';
import 'package:groovy_box/player/player.dart';
import 'package:groovy_box/pulsar/models.dart';
import 'package:groovy_box/pulsar/providers.dart';
import 'package:groovy_box/screens/albums.dart';
import 'package:groovy_box/screens/library.dart';
import 'package:groovy_box/widgets/artist_card.dart';
import 'package:groovy_box/widgets/common.dart';
import 'package:groovy_box/widgets/download_actions.dart';
import 'package:groovy_box/widgets/format.dart';
import 'package:groovy_box/widgets/section.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

/// Local albums, artists and tracks resolved from downloaded files and cached
/// library links so the offline dashboard can open the same detail pages as
/// online mode.
class OfflineCollections {
  final List<LibraryAlbum> albums;
  final List<LibraryArtist> artists;
  final List<DownloadedTrack> tracks;

  const OfflineCollections({
    this.albums = const [],
    this.artists = const [],
    this.tracks = const [],
  });
}

/// Resolves downloaded records, artists and tracks into library models that
/// route straight to [AlbumDetailRoute] and [ArtistDetailRoute].
final offlineCollectionsProvider = FutureProvider<OfflineCollections>((
  ref,
) async {
  final downloaded = await ref.watch(downloadedAlbumsProvider.future);
  final tracks = [for (final album in downloaded) ...album.tracks];
  if (downloaded.isEmpty) {
    return const OfflineCollections();
  }

  final db = ref.watch(libraryDatabaseProvider);
  final sourceIds = {for (final track in tracks) track.song.sourceId};
  final links = db == null
      ? const <(String, String), TrackLinkRow>{}
      : await db.linksBySourceIds(sourceIds);

  final recentAlbums =
      ref.watch(recentAlbumsProvider).value ?? const <LibraryAlbum>[];
  final cachedArtists =
      ref.watch(libraryArtistsProvider).value ?? const <LibraryArtist>[];
  final cachedArtistByName = <String, LibraryArtist>{
    for (final artist in cachedArtists) artist.name.trim().toLowerCase(): artist,
  };

  final albums = <LibraryAlbum>[];
  final artistBuilders = <String, _OfflineArtistAccumulator>{};

  for (final entry in downloaded) {
    final first = entry.tracks.first;
    final linkedAlbum = entry.tracks
        .map((track) {
          final link = links[(track.song.sourceId, track.song.id)];
          if (link?.albumExternalId == null) return null;
          return (sourceId: track.song.sourceId, id: link!.albumExternalId!);
        })
        .whereType<({String sourceId, String id})>()
        .firstOrNull;
    final recentMatch = linkedAlbum != null
        ? null
        : _matchRecentAlbum(recentAlbums, entry);
    final sourceId =
        linkedAlbum?.sourceId ?? recentMatch?.sourceId ?? first.song.sourceId;
    final albumId =
        linkedAlbum?.id ?? recentMatch?.id ?? 'offline:${entry.key}';
    final artId = entry.tracks
        .map((track) => track.song.artId)
        .whereType<String>()
        .firstOrNull;

    albums.add(
      LibraryAlbum(
        sourceId: sourceId,
        id: albumId,
        name: entry.name,
        artist: entry.artist,
        artId: artId,
        songCount: entry.tracks.length,
        duration: entry.duration,
        year: entry.tracks
            .map((track) => track.song.year)
            .whereType<int>()
            .firstOrNull,
      ),
    );

    if (entry.isAlbum) {
      final credit = entry.artist;
      for (final name in splitArtistNames(credit)) {
        final key = name.trim().toLowerCase();
        if (key.isEmpty) continue;
        artistBuilders
            .putIfAbsent(
              key,
              () => _OfflineArtistAccumulator(
                name: name.trim(),
                fallbackSourceId: first.song.sourceId,
                fallbackArtId: artId,
              ),
            )
            .recordAlbum(entry.key);
      }
    }
  }

  for (final track in tracks) {
    final credit = track.song.albumArtist ?? track.song.artist;
    final names = splitArtistNames(credit);
    final link = links[(track.song.sourceId, track.song.id)];
    for (var i = 0; i < names.length; i++) {
      final name = names[i].trim();
      final key = name.toLowerCase();
      if (key.isEmpty) continue;
      final acc = artistBuilders.putIfAbsent(
        key,
        () => _OfflineArtistAccumulator(
          name: name,
          fallbackSourceId: track.song.sourceId,
          fallbackArtId: track.song.artId,
        ),
      );
      if (i == 0 && link?.artistExternalId != null) {
        acc.linkedSourceId ??= track.song.sourceId;
        acc.linkedArtistId ??= link!.artistExternalId;
      }
      acc.fallbackArtId ??= track.song.artId;
    }
  }

  final artists = [
    for (final entry in artistBuilders.entries)
      entry.value.build(cachedArtistByName[entry.key]),
  ]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));

  return OfflineCollections(albums: albums, artists: artists, tracks: tracks);
});

LibraryAlbum? _matchRecentAlbum(
  List<LibraryAlbum> recentAlbums,
  DownloadedAlbum entry,
) {
  final needle = entry.name.trim().toLowerCase();
  final sourceIds = {for (final track in entry.tracks) track.song.sourceId};
  for (final album in recentAlbums) {
    if (!sourceIds.contains(album.sourceId)) continue;
    if (album.name.trim().toLowerCase() == needle) return album;
  }
  return null;
}

class _OfflineArtistAccumulator {
  final String name;
  final String fallbackSourceId;
  String? fallbackArtId;
  String? linkedSourceId;
  String? linkedArtistId;
  final Set<String> _albumKeys = {};

  _OfflineArtistAccumulator({
    required this.name,
    required this.fallbackSourceId,
    this.fallbackArtId,
  });

  void recordAlbum(String albumKey) => _albumKeys.add(albumKey);

  LibraryArtist build(LibraryArtist? cached) {
    final sourceId =
        cached?.sourceId ?? linkedSourceId ?? fallbackSourceId;
    final id =
        cached?.id ?? linkedArtistId ?? 'offline-artist:${name.toLowerCase()}';
    final artId = cached?.artId ?? fallbackArtId;
    final artSourceId = cached?.artId != null
        ? cached!.coverSourceId
        : fallbackSourceId;
    return LibraryArtist(
      sourceId: sourceId,
      id: id,
      name: cached?.name ?? name,
      artId: artId,
      artSourceId: artSourceId,
      albumCount: _albumKeys.isEmpty ? cached?.albumCount : _albumKeys.length,
    );
  }
}

/// The home page when this device has no network path.
///
/// It reads local records and cached snapshots, and reuses the online mode's
/// album, artist and playlist detail routes rather than maintaining separate
/// offline sheets.
class OfflineScreen extends ConsumerWidget {
  const OfflineScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final collections = ref.watch(offlineCollectionsProvider);
    final playlists = _buildPlaylistEntries(ref);

    return Scaffold(
      body: ContentFrame(
        child: PageScrollView(
          slivers: [
            SliverToBoxAdapter(
              child: PageHeadline(
                title: 'offlineTitle'.tr(),
                trailing: IconButton(
                  tooltip: 'commonRefresh'.tr(),
                  onPressed: () =>
                      ref.read(networkStatusProvider.notifier).refresh(),
                  icon: const Icon(Symbols.refresh_rounded),
                ),
              ),
            ),
            const SliverToBoxAdapter(child: _OfflineNotice()),
            ...collections.when(
              data: (data) {
                final hasAnyMusic =
                    data.albums.isNotEmpty ||
                    data.tracks.isNotEmpty ||
                    playlists.isNotEmpty;
                if (!hasAnyMusic) {
                  return [
                    SliverToBoxAdapter(
                      child: EmptyState(
                        icon: Symbols.cloud_off_rounded,
                        title: 'offlineEmptyTitle'.tr(),
                        message: 'offlineEmptyMessage'.tr(),
                        action: FilledButton.icon(
                          onPressed: () => ref
                              .read(networkStatusProvider.notifier)
                              .refresh(),
                          icon: const Icon(Symbols.refresh_rounded, size: 18),
                          label: Text('offlineTryAgain'.tr()),
                        ),
                      ),
                    ),
                  ];
                }
                final songs = [for (final track in data.tracks) track.song];
                return [
                  if (data.albums.isNotEmpty) ...[
                    SliverToBoxAdapter(
                      child: SectionHeader(
                        title: 'offlineAlbums'.tr(),
                        subtitle: 'offlineAlbumCount'.plural(
                          data.albums.length,
                        ),
                        trailing: TextButton(
                          onPressed: () =>
                              context.router.push(const DownloadsRoute()),
                          child: Text('offlineManage'.tr()),
                        ),
                      ),
                    ),
                    SliverPadding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: SolSpace.xl,
                      ),
                      sliver: SliverGrid.builder(
                        gridDelegate:
                            const SliverGridDelegateWithMaxCrossAxisExtent(
                              maxCrossAxisExtent: 200,
                              mainAxisSpacing: SolSpace.md,
                              crossAxisSpacing: SolSpace.md,
                              childAspectRatio: 0.72,
                            ),
                        itemCount: data.albums.length,
                        itemBuilder: (context, index) => AlbumCard(
                          album: data.albums[index],
                          onTap: () => _openAlbum(context, data.albums[index]),
                        ),
                      ),
                    ),
                  ],
                  if (data.artists.isNotEmpty) ...[
                    SliverToBoxAdapter(
                      child: SectionHeader(
                        title: 'libraryArtists'.tr(),
                        subtitle: 'offlineArtistCount'.plural(
                          data.artists.length,
                        ),
                      ),
                    ),
                    SliverPadding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: SolSpace.xl,
                      ),
                      sliver: SliverGrid.builder(
                        gridDelegate:
                            const SliverGridDelegateWithMaxCrossAxisExtent(
                              maxCrossAxisExtent: 180,
                              mainAxisSpacing: SolSpace.lg,
                              crossAxisSpacing: SolSpace.md,
                              childAspectRatio: 0.78,
                            ),
                        itemCount: data.artists.length,
                        itemBuilder: (context, index) => ArtistCard(
                          artist: data.artists[index],
                          onTap: () =>
                              _openArtist(context, data.artists[index]),
                        ),
                      ),
                    ),
                  ],
                  if (playlists.isNotEmpty) ...[
                    SliverToBoxAdapter(
                      child: SectionHeader(
                        title: 'libraryPlaylists'.tr(),
                        subtitle: 'offlinePlaylistCount'.plural(
                          playlists.length,
                        ),
                        trailing: data.albums.isEmpty
                            ? TextButton(
                                onPressed: () =>
                                    context.router.push(const DownloadsRoute()),
                                child: Text('offlineManage'.tr()),
                              )
                            : null,
                      ),
                    ),
                    SliverList.builder(
                      itemCount: playlists.length,
                      itemBuilder: (context, index) =>
                          PlaylistCard(entry: playlists[index]),
                    ),
                  ],
                  if (data.tracks.isNotEmpty) ...[
                    SliverToBoxAdapter(
                      child: SectionHeader(
                        title: 'offlineTracks'.tr(),
                        subtitle: 'offlineTrackCount'.plural(
                          data.tracks.length,
                        ),
                      ),
                    ),
                    SliverList.builder(
                      itemCount: data.tracks.length,
                      itemBuilder: (context, index) => _OfflineTrackRow(
                        track: data.tracks[index],
                        songs: songs,
                        index: index,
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
                    title: 'downloadsLoadError'.tr(),
                    message: describeServerError(error),
                    iconColor: Theme.of(context).colorScheme.error,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  List<PlaylistEntry> _buildPlaylistEntries(WidgetRef ref) {
    final ownedList =
        ref.watch(ownedPlaylistsProvider).value ?? const <OwnedPlaylist>[];
    final serverList =
        ref.watch(playlistsProvider).value ?? const <LibraryPlaylist>[];
    final cloudList =
        ref.watch(pulsarPlaylistsProvider).value ?? const <PulsarPlaylist>[];
    final covers = ref.watch(pulsarPlaylistCoversProvider).value ?? const {};
    final favourites = ref.watch(pulsarFavouritesProvider).value;
    final sources = ref.watch(librarySourceByIdProvider);

    return [
      for (final playlist in ownedList) OwnedPlaylistEntry(playlist),
      for (final playlist in serverList)
        ServerPlaylistEntry(
          playlist,
          origin: sources[playlist.sourceId]?.displayName,
        ),
      for (final playlist in cloudList)
        CloudPlaylistEntry(playlist, cover: covers[playlist.id]),
      if (favourites != null &&
          favourites.any((item) => !item.kind.isCollection))
        CloudFavouritesEntry(
          count: favourites.where((item) => !item.kind.isCollection).length,
          cover: favourites
              .map((item) => item.catalogItem?.artworkUrl)
              .whereType<String>()
              .where((url) => url.isNotEmpty)
              .firstOrNull,
        ),
    ];
  }

  void _openAlbum(BuildContext context, LibraryAlbum album) {
    context.router.push(
      AlbumDetailRoute(
        sourceId: album.sourceId,
        albumId: album.id,
        albumName: album.name,
      ),
    );
  }

  void _openArtist(BuildContext context, LibraryArtist artist) {
    context.router.push(
      ArtistDetailRoute(
        sourceId: artist.sourceId,
        artistId: artist.id,
        artistName: artist.name,
      ),
    );
  }
}

/// The one line of explanation above the collection.
class _OfflineNotice extends StatelessWidget {
  const _OfflineNotice();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        SolSpace.xl,
        SolSpace.xs,
        SolSpace.xl,
        SolSpace.sm,
      ),
      child: IslandCard(
        padding: const EdgeInsets.all(SolSpace.lg),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Symbols.cloud_off_rounded, color: theme.colorScheme.primary),
            const SizedBox(width: SolSpace.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'offlineNoticeTitle'.tr(),
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: SolSpace.xs),
                  Text(
                    'offlineNoticeMessage'.tr(),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                      height: 1.45,
                    ),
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

/// Every kept track, in the order the albums above were grouped.
class _OfflineTrackRow extends ConsumerWidget {
  final DownloadedTrack track;
  final List<LibrarySong> songs;
  final int index;

  const _OfflineTrackRow({
    required this.track,
    required this.songs,
    required this.index,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return SongTrackRow(
      song: track.song,
      subtitle: [
        track.song.artist ?? 'commonUnknownArtist'.tr(),
        downloadSizeLine(track),
      ].join('  ·  '),
      artwork: DownloadedArtwork(artPath: track.artPath, size: 40),
      trailing: formatDuration(track.song.duration),
      queue: songs,
      queueIndex: index,
      onTap: () => ref
          .read(playbackProvider.notifier)
          .playQueue(songs, startIndex: index),
    );
  }
}
