import 'package:auto_route/auto_route.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:groovy_box/core/connectivity.dart';
import 'package:groovy_box/core/responsive.dart';
import 'package:groovy_box/core/theme.dart';
import 'package:groovy_box/library/downloads.dart';
import 'package:groovy_box/library/models.dart';
import 'package:groovy_box/player/player.dart';
import 'package:groovy_box/widgets/common.dart';
import 'package:groovy_box/widgets/download_actions.dart';
import 'package:groovy_box/widgets/format.dart';
import 'package:groovy_box/widgets/track_selection.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

/// Every track this device keeps, and the way to remove one.
///
/// A page rather than a sheet: downloads are a collection the user manages —
/// what is here, what it costs, what to delete — and a list that scrolls past
/// a phone window needs a page of its own. Removing one lives in the row's
/// menu, beside the other things a track can do.
@RoutePage()
class DownloadsScreen extends ConsumerStatefulWidget {
  const DownloadsScreen({super.key});

  @override
  ConsumerState<DownloadsScreen> createState() => _DownloadsScreenState();
}

class _DownloadsScreenState extends ConsumerState<DownloadsScreen> {
  final _selection = TrackSelection();
  bool _downloadingLyrics = false;
  int _lyricsDone = 0;
  int _lyricsTotal = 0;

  @override
  void initState() {
    super.initState();
    _selection.addListener(_onSelectionChanged);
  }

  @override
  void dispose() {
    _selection
      ..removeListener(_onSelectionChanged)
      ..dispose();
    super.dispose();
  }

  void _onSelectionChanged() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final downloads = ref.watch(downloadedTracksProvider);
    final list = downloads.value ?? const <DownloadedTrack>[];
    final keys = [
      for (final track in list) DownloadsController.keyOf(track.song),
    ];
    final barOffset = solFloatingBarOffset(context);
    final extraBottom = _selection.active
        ? kSelectionBarHeight + SolSpace.md
        : 0.0;

    return Scaffold(
      body: SelectionBarOverlay(
        selection: _selection,
        bottom: barOffset,
        bar: SelectionToolbar(
          selection: _selection,
          keys: keys,
          onPlay: () => _playSelected(list),
          onRemove: () => _removeSelected(list),
          removeTooltip: 'downloadsSelectionRemove'.tr(),
        ),
        child: ContentFrame(
          child: PageScrollView(
            extraBottom: extraBottom,
            slivers: [
              SliverToBoxAdapter(
                child: BackButtonRow(onBack: () => context.router.maybePop()),
              ),
              const SliverToBoxAdapter(child: _DownloadQueuePanel()),
              ...downloads.when(
                data: (rows) => rows.isEmpty
                    ? [
                        SliverToBoxAdapter(
                          child: EmptyState(
                            icon: Symbols.download_rounded,
                            title: 'downloadsEmptyTitle'.tr(),
                            message: 'downloadsEmptyMessage'.tr(),
                          ),
                        ),
                      ]
                    : [
                        SliverToBoxAdapter(
                          child: _DownloadsHeader(
                            tracks: rows,
                            selection: _selection,
                            downloadingLyrics: _downloadingLyrics,
                            lyricsDone: _lyricsDone,
                            lyricsTotal: _lyricsTotal,
                            onDownloadLyrics: () => _downloadLyrics(rows),
                          ),
                        ),
                        SliverList.builder(
                          itemCount: rows.length,
                          itemBuilder: (context, index) {
                            final track = rows[index];
                            final key = DownloadsController.keyOf(track.song);
                            final queue = [for (final row in rows) row.song];
                            return SongTrackRow(
                              song: track.song,
                              title: track.song.title,
                              subtitle: [
                                track.song.artist ?? 'commonUnknownArtist'.tr(),
                                downloadSizeLine(track),
                              ].join('  ·  '),
                              artwork: SelectionCover(
                                selection: _selection,
                                rowKey: key,
                                child: DownloadedArtwork(
                                  artPath: track.artPath,
                                ),
                              ),
                              trailing: formatDuration(
                                Duration(milliseconds: track.row.durationMs),
                              ),
                              queue: queue,
                              queueIndex: index,
                              showMenu: !_selection.active,
                              // The page owns removal so it can ask first;
                              // offering the track's own download action too
                              // would put "Remove download" in the menu twice.
                              showDownload: false,
                              removeLabel: 'downloadsRemoveTrack'.tr(),
                              onRemove: () => _confirmRemove(track.song),
                              onTap: () {
                                if (_selection.active) {
                                  _selection.toggle(key);
                                  return;
                                }
                                ref
                                    .read(playbackProvider.notifier)
                                    .playQueue(queue, startIndex: index);
                              },
                            );
                          },
                        ),
                      ],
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
      ),
    );
  }

  void _playSelected(List<DownloadedTrack> list) {
    final songs = [
      for (final track in list)
        if (_selection.contains(DownloadsController.keyOf(track.song)))
          track.song,
    ];
    if (songs.isEmpty) return;
    ref.read(playbackProvider.notifier).playQueue(songs);
  }

  Future<void> _removeSelected(List<DownloadedTrack> list) async {
    final songs = [
      for (final track in list)
        if (_selection.contains(DownloadsController.keyOf(track.song)))
          track.song,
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

  Future<void> _downloadLyrics(List<DownloadedTrack> tracks) async {
    if (_downloadingLyrics || tracks.isEmpty) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (!ref.read(networkStatusProvider)) {
      messenger?.showSnackBar(SnackBar(content: Text('downloadsOffline'.tr())));
      return;
    }
    setState(() {
      _downloadingLyrics = true;
      _lyricsDone = 0;
      _lyricsTotal = tracks.length;
    });
    try {
      final result = await ref
          .read(downloadsControllerProvider.notifier)
          .downloadLyricsFor(
            [for (final track in tracks) track.song],
            onProgress: (completed, total) {
              if (!mounted) return;
              setState(() {
                _lyricsDone = completed;
                _lyricsTotal = total;
              });
            },
          );
      if (!mounted) return;
      final message = result.fetched > 0
          ? 'downloadsLyricsFetched'.plural(result.fetched)
          : result.alreadyStored == tracks.length
          ? 'downloadsLyricsAlreadyStored'.tr()
          : 'downloadsLyricsNoneFound'.tr();
      messenger?.showSnackBar(SnackBar(content: Text(message)));
    } finally {
      if (mounted) {
        setState(() {
          _downloadingLyrics = false;
          _lyricsDone = 0;
          _lyricsTotal = 0;
        });
      }
    }
  }

  Future<void> _confirmRemove(LibrarySong song) async {
    final agreed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('downloadsRemoveTitle'.tr()),
        content: Text('downloadsRemoveMessage'.tr(args: [song.title])),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text('commonCancel'.tr()),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text('commonRemove'.tr()),
          ),
        ],
      ),
    );
    if (agreed != true) return;
    await ref.read(downloadsControllerProvider.notifier).remove(song);
  }
}

/// Tracks still arriving, above the ones already kept.
///
/// The page is the one place the whole queue is visible: a menu reports the
/// one track it belongs to, and a collection's button says only how many are
/// running. A failed entry stays here until it is retried or dismissed,
/// because a track that did not arrive is not in the list below.
class _DownloadQueuePanel extends ConsumerWidget {
  const _DownloadQueuePanel();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final queue = ref.watch(downloadQueueProvider);
    final tasks = queue.unfinished;
    if (tasks.isEmpty) return const SizedBox.shrink();

    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final stopped = queue.failed > 0 && !queue.isActive;

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        SolSpace.xxl,
        0,
        SolSpace.xxl,
        SolSpace.lg,
      ),
      child: IslandCard(
        margin: EdgeInsets.zero,
        padding: const EdgeInsets.fromLTRB(
          SolSpace.lg,
          SolSpace.md,
          SolSpace.lg,
          SolSpace.md,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(
                  stopped ? Symbols.error_rounded : Symbols.downloading_rounded,
                  size: 20,
                  color: stopped ? scheme.error : scheme.primary,
                ),
                const SizedBox(width: SolSpace.sm),
                Expanded(
                  child: Text(
                    'downloadsQueue'.tr(),
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                Text(
                  'downloadsQueueCount'.tr(
                    args: ['${queue.done}', '${queue.total}'],
                  ),
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
            const SizedBox(height: SolSpace.sm),
            ClipRRect(
              borderRadius: BorderRadius.circular(SolRadius.pill),
              child: LinearProgressIndicator(
                value: queue.fraction,
                minHeight: 4,
                backgroundColor: scheme.surfaceContainerHighest,
                color: stopped ? scheme.error : null,
              ),
            ),
            for (final task in tasks) _DownloadQueueRow(task: task),
          ],
        ),
      ),
    );
  }
}

/// One track in the queue: its title, what is happening, and its own bar.
class _DownloadQueueRow extends ConsumerWidget {
  final DownloadTask task;

  const _DownloadQueueRow({required this.task});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final failed = task.phase == DownloadPhase.failed;
    final artist = task.song.artist?.trim();
    final status = switch (task.phase) {
      DownloadPhase.queued => 'downloadsQueueWaiting'.tr(),
      DownloadPhase.running =>
        task.fraction > 0
            ? 'downloadsProgress'.tr(args: ['${(task.fraction * 100).round()}'])
            : 'downloadsStarting'.tr(),
      DownloadPhase.failed => task.error ?? 'downloadsFailed'.tr(),
      DownloadPhase.done => 'downloadsQueueReady'.tr(),
    };
    final subtitle = artist == null || artist.isEmpty
        ? status
        : '$artist  ·  $status';

    return Padding(
      padding: const EdgeInsets.only(top: SolSpace.sm),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  task.song.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: SolSpace.xxs),
                Text(
                  subtitle,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: failed ? scheme.error : scheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: SolSpace.xs),
                ClipRRect(
                  borderRadius: BorderRadius.circular(SolRadius.pill),
                  child: LinearProgressIndicator(
                    value: switch (task.phase) {
                      DownloadPhase.queued => 0.0,
                      DownloadPhase.running => task.fraction,
                      DownloadPhase.done => 1.0,
                      DownloadPhase.failed => 1.0,
                    },
                    minHeight: 3,
                    backgroundColor: scheme.surfaceContainerHighest,
                    color: failed ? scheme.error : null,
                  ),
                ),
              ],
            ),
          ),
          if (failed) ...[
            const SizedBox(width: SolSpace.sm),
            IconButton(
              visualDensity: VisualDensity.compact,
              tooltip: 'commonRetry'.tr(),
              onPressed: () => ref
                  .read(downloadsControllerProvider.notifier)
                  .retry(task.key),
              icon: const Icon(Symbols.refresh_rounded),
            ),
            IconButton(
              visualDensity: VisualDensity.compact,
              tooltip: 'commonClose'.tr(),
              onPressed: () => ref
                  .read(downloadsControllerProvider.notifier)
                  .dismiss(task.key),
              icon: const Icon(Symbols.close_rounded),
            ),
          ],
        ],
      ),
    );
  }
}

/// The page's own headline: what is kept and what it costs.
class _DownloadsHeader extends StatelessWidget {
  final List<DownloadedTrack> tracks;
  final TrackSelection selection;
  final bool downloadingLyrics;
  final int lyricsDone;
  final int lyricsTotal;
  final VoidCallback onDownloadLyrics;

  const _DownloadsHeader({
    required this.tracks,
    required this.selection,
    required this.downloadingLyrics,
    required this.lyricsDone,
    required this.lyricsTotal,
    required this.onDownloadLyrics,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final bytes = tracks.fold<int>(
      0,
      (sum, track) => sum + track.row.sizeBytes,
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        SolSpace.xxl,
        SolSpace.sm,
        SolSpace.xxl,
        SolSpace.lg,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'downloadsTitle'.tr(),
                  style: theme.textTheme.headlineMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              if (!selection.active) ...[
                IconButton(
                  tooltip: 'downloadsLyricsAction'.tr(),
                  onPressed: downloadingLyrics ? null : onDownloadLyrics,
                  icon: downloadingLyrics
                      ? const SizedBox.square(
                          dimension: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Symbols.lyrics_rounded),
                ),
                SelectionToggleButton(selection: selection),
              ],
            ],
          ),
          const SizedBox(height: SolSpace.xs),
          Text(
            downloadingLyrics
                ? 'downloadsLyricsProgress'.tr(
                    args: ['$lyricsDone', '$lyricsTotal'],
                  )
                : [
                    'downloadsCount'.plural(tracks.length),
                    formatBytes(bytes),
                  ].join('  ·  '),
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}
