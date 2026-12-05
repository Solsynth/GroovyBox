import 'package:auto_route/auto_route.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:groovy_box/core/theme.dart';
import 'package:groovy_box/library/models.dart';
import 'package:groovy_box/library/providers.dart';
import 'package:groovy_box/player/player.dart';
import 'package:groovy_box/pulsar/links.dart';
import 'package:groovy_box/widgets/artwork.dart';
import 'package:groovy_box/widgets/collection_favourite.dart';
import 'package:groovy_box/widgets/common.dart';
import 'package:groovy_box/widgets/download_actions.dart';
import 'package:groovy_box/widgets/format.dart';
import 'package:groovy_box/widgets/playlist_detail_ui.dart';
import 'package:groovy_box/widgets/pulsar_upload.dart';
import 'package:groovy_box/widgets/section.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

/// One playlist's tracks, with a play-all header and in-playlist search.
///
/// The playlist belongs to a server, so it is read-only here: adding to it
/// happens through the player's add-to-playlist action, which knows which
/// playlists the account can still write to.
@RoutePage()
class PlaylistDetailScreen extends ConsumerStatefulWidget {
  /// Which library the playlist belongs to.
  final String sourceId;
  final String playlistId;
  final String? playlistName;

  const PlaylistDetailScreen({
    super.key,
    @PathParam('sourceId') required this.sourceId,
    @PathParam('playlistId') required this.playlistId,
    this.playlistName,
  });

  @override
  ConsumerState<PlaylistDetailScreen> createState() =>
      _PlaylistDetailScreenState();
}

class _PlaylistDetailScreenState extends ConsumerState<PlaylistDetailScreen> {
  final _searchController = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _clearSearch() {
    _searchController.clear();
    setState(() => _query = '');
  }

  @override
  Widget build(BuildContext context) {
    final sourceId = widget.sourceId;
    final playlistId = widget.playlistId;
    final songs = ref.watch(
      playlistSongsProvider((sourceId: sourceId, id: playlistId)),
    );
    final playlist = ref.watch(
      playlistsProvider.select(
        (state) => state.value
            ?.where((p) => p.sourceId == sourceId && p.id == playlistId)
            .firstOrNull,
      ),
    );
    final title =
        widget.playlistName ??
        playlist?.name ??
        'playlistsDetailTitleFallback'.tr();

    return Scaffold(
      body: ContentFrame(
        child: PageScrollView(
          slivers: [
            SliverToBoxAdapter(
              child: BackButtonRow(onBack: () => context.router.maybePop()),
            ),
            ...songs.when(
              data: (list) {
                if (list.isEmpty) {
                  return [
                    SliverToBoxAdapter(
                      child: EmptyState(
                        icon: Symbols.playlist_play,
                        title: 'playlistsDetailEmptyTitle'.tr(),
                        message: 'playlistsDetailEmptyMessage'.tr(),
                      ),
                    ),
                  ];
                }
                final filtered = [
                  for (var i = 0; i < list.length; i++)
                    if (matchesPlaylistQuery(list[i], _query)) (i, list[i]),
                ];
                final totalDuration = totalPlaylistDuration(list);
                final sourceName = playlistSourceName(sourceId, ref);
                return [
                  SliverToBoxAdapter(
                    child: PlaylistHero(
                      sourceId: list.first.sourceId,
                      artId: list.first.artId,
                      title: title,
                      subtitle: [
                        if (playlist?.owner != null &&
                            playlist!.owner!.isNotEmpty)
                          playlist.owner!,
                        sourceName,
                      ].join('  ·  '),
                      meta: [
                        'playlistsTrackCount'.plural(list.length),
                        if (totalDuration > Duration.zero)
                          formatListeningTime(totalDuration),
                      ].join('  ·  '),
                      fallbackIcon: Symbols.playlist_play,
                      onPlay: () =>
                          ref.read(playbackProvider.notifier).playQueue(list),
                      onShuffle: () {
                        final notifier = ref.read(playbackProvider.notifier);
                        notifier.playQueue(list);
                        notifier.setShuffle(true);
                      },
                      secondaryActions: [
                        CollectionDownloadButton(songs: list),
                        PulsarUploadButton(
                          localKey: PulsarPlaylistLinks.sourceKey(
                            sourceId,
                            playlistId,
                          ),
                          suggestedName:
                              widget.playlistName ?? 'playlistsKind'.tr(),
                          songs: (_) async => list,
                        ),
                        // The heart is the list's own, not its tracks':
                        // a playlist is the thing the account keeps.
                        CollectionFavouriteButton(
                          favourite: serverPlaylistFavourite(
                            playlist ??
                                LibraryPlaylist(
                                  sourceId: sourceId,
                                  id: playlistId,
                                  name: title,
                                  duration: Duration.zero,
                                  artId: list.first.artId,
                                ),
                            artId: list.first.artId,
                          ),
                        ),
                      ],
                    ),
                  ),
                  SliverToBoxAdapter(
                    child: PlaylistSearchBar(
                      controller: _searchController,
                      query: _query,
                      onChanged: (value) => setState(() => _query = value),
                      totalCount: list.length,
                      matchedCount: filtered.length,
                    ),
                  ),
                  if (filtered.isEmpty)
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
                      itemCount: filtered.length,
                      itemBuilder: (context, index) {
                        final (originalIndex, song) = filtered[index];
                        return PlaylistAnimatedRow(
                          index: index,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              SongTrackRow(
                                song: song,
                                subtitle: playlistTrackSubtitle(ref, song),
                                trailing: formatDuration(song.duration),
                                artwork: LibraryArtwork(
                                  sourceId: song.sourceId,
                                  artId: song.artId,
                                  size: 46,
                                  radius: SolRadius.xs,
                                ),
                                queue: list,
                                queueIndex: originalIndex,
                                onTap: () => ref
                                    .read(playbackProvider.notifier)
                                    .playQueue(list, startIndex: originalIndex),
                              ),
                              if (index < filtered.length - 1)
                                const PlaylistTrackDivider(),
                            ],
                          ),
                        );
                      },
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
                      onPressed: () => ref.invalidate(
                        playlistSongsProvider((
                          sourceId: sourceId,
                          id: playlistId,
                        )),
                      ),
                      child: Text('commonTryAgain'.tr()),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
