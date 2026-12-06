import 'package:auto_route/auto_route.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:groovy_box/core/connectivity.dart';
import 'package:groovy_box/core/responsive.dart';
import 'package:groovy_box/core/router.gr.dart';
import 'package:groovy_box/core/theme.dart';
import 'package:groovy_box/library/downloads.dart';
import 'package:groovy_box/library/models.dart';
import 'package:groovy_box/player/player.dart';
import 'package:groovy_box/widgets/common.dart';
import 'package:groovy_box/widgets/download_actions.dart';
import 'package:groovy_box/widgets/format.dart';
import 'package:groovy_box/widgets/playlist_detail_ui.dart';
import 'package:groovy_box/widgets/section.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

/// The home page when this device has no network path.
///
/// It deliberately reads only local records: downloaded albums and tracks,
/// their covers written beside them, and the player. Nothing here watches a
/// library source, a snapshot refresh or a remote cover, so the page opens at
/// the speed of SQLite and cannot put a request on a dead network.
class OfflineScreen extends ConsumerWidget {
  const OfflineScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final albums = ref.watch(downloadedAlbumsProvider);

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
            ...albums.when(
              data: (list) {
                final tracks = [for (final album in list) ...album.tracks];
                final songs = [for (final track in tracks) track.song];
                if (list.isEmpty) {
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
                return [
                  SliverToBoxAdapter(
                    child: SectionHeader(
                      title: 'offlineAlbums'.tr(),
                      subtitle: 'offlineAlbumCount'.plural(list.length),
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
                            childAspectRatio: 0.74,
                          ),
                      itemCount: list.length,
                      itemBuilder: (context, index) => _OfflineAlbumCard(
                        album: list[index],
                        onTap: () => _openAlbum(context, list[index]),
                      ),
                    ),
                  ),
                  SliverToBoxAdapter(
                    child: SectionHeader(
                      title: 'offlineTracks'.tr(),
                      subtitle: 'offlineTrackCount'.plural(tracks.length),
                    ),
                  ),
                  SliverList.builder(
                    itemCount: tracks.length,
                    itemBuilder: (context, index) => _OfflineTrackRow(
                      track: tracks[index],
                      songs: songs,
                      index: index,
                    ),
                  ),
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

  void _openAlbum(BuildContext context, DownloadedAlbum album) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      builder: (_) => _OfflineAlbumSheet(album: album),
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

/// One record in the offline grid.
class _OfflineAlbumCard extends StatelessWidget {
  final DownloadedAlbum album;
  final VoidCallback onTap;

  const _OfflineAlbumCard({required this.album, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return InkWell(
      onTap: onTap,
      borderRadius: SolRadius.cardRadius,
      child: Padding(
        padding: const EdgeInsets.all(SolSpace.xs),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AspectRatio(
              aspectRatio: 1,
              child: DownloadedArtwork(
                artPath: album.artPath,
                expand: true,
                radius: SolRadius.md,
                fallbackIcon: album.isAlbum
                    ? Symbols.album_rounded
                    : Symbols.music_note_rounded,
              ),
            ),
            const SizedBox(height: SolSpace.sm),
            Text(
              album.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            Text(
              [
                album.artist ?? 'commonUnknownArtist'.tr(),
                'offlineTrackCount'.plural(album.tracks.length),
              ].join('  ·  '),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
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

/// One record opened from the offline grid: its tracks and a way to play it.
class _OfflineAlbumSheet extends ConsumerWidget {
  final DownloadedAlbum album;

  const _OfflineAlbumSheet({required this.album});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final discLayout = resolveAlbumDiscs(
      album.tracks,
      discOf: (track) => track.song.discNumber,
      trackOf: (track) => track.song.track,
    );
    final orderedTracks = discLayout.entries;
    final songs = [for (final entry in orderedTracks) entry.item.song];
    final height = MediaQuery.sizeOf(context).height * 0.72;

    return SafeArea(
      child: SizedBox(
        height: height,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                SolSpace.lg,
                SolSpace.xs,
                SolSpace.lg,
                SolSpace.md,
              ),
              child: Row(
                children: [
                  DownloadedArtwork(
                    artPath: album.artPath,
                    size: 64,
                    radius: SolRadius.sm,
                    fallbackIcon: album.isAlbum
                        ? Symbols.album_rounded
                        : Symbols.music_note_rounded,
                  ),
                  const SizedBox(width: SolSpace.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          album.name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: SolSpace.xs),
                        Text(
                          [
                            album.artist ?? 'commonUnknownArtist'.tr(),
                            'offlineTrackCount'.plural(album.tracks.length),
                            formatDuration(album.duration),
                          ].join('  ·  '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: SolSpace.sm),
                  IconButton.filled(
                    tooltip: 'offlinePlayAll'.tr(),
                    onPressed: () {
                      ref.read(playbackProvider.notifier).playQueue(songs);
                      Navigator.of(context).maybePop();
                    },
                    icon: const Icon(Symbols.play_arrow_rounded),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView.builder(
                padding: EdgeInsets.only(
                  bottom:
                      SolSpace.md +
                      solSheetBottomInset(context, includeSafeArea: false),
                ),
                itemCount: orderedTracks.length,
                itemBuilder: (context, index) {
                  final entry = orderedTracks[index];
                  final track = entry.item;
                  final showDiscHeader =
                      discLayout.isMultiDisc &&
                      (index == 0 ||
                          orderedTracks[index - 1].disc != entry.disc);
                  return Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (showDiscHeader)
                        AlbumDiscHeader(
                          disc: entry.disc,
                          isFirst: index == 0,
                          padding: EdgeInsets.fromLTRB(
                            SolSpace.lg,
                            index == 0 ? SolSpace.xs : SolSpace.md,
                            SolSpace.lg,
                            SolSpace.xs,
                          ),
                        ),
                      SongTrackRow(
                        song: track.song,
                        subtitle: [
                          track.song.artist ?? 'commonUnknownArtist'.tr(),
                          downloadSizeLine(track),
                        ].join('  ·  '),
                        artwork: DownloadedArtwork(
                          artPath: track.artPath,
                          size: 40,
                        ),
                        trailing: formatDuration(track.song.duration),
                        queue: songs,
                        queueIndex: index,
                        onTap: () {
                          ref
                              .read(playbackProvider.notifier)
                              .playQueue(songs, startIndex: index);
                          Navigator.of(context).maybePop();
                        },
                      ),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
