import 'dart:async';

import 'package:auto_route/auto_route.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:groovy_box/core/router.gr.dart';
import 'package:groovy_box/library/downloads.dart';
import 'package:groovy_box/library/manual_matches.dart';
import 'package:groovy_box/library/models.dart';
import 'package:groovy_box/library/providers.dart';
import 'package:groovy_box/library/source.dart';
import 'package:groovy_box/player/player.dart';
import 'package:groovy_box/pulsar/providers.dart';
import 'package:groovy_box/widgets/artist_navigation.dart';
import 'package:groovy_box/widgets/entity_match_sheet.dart';
import 'package:groovy_box/widgets/reviews_sheet.dart';
import 'package:groovy_box/widgets/song_actions.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:super_context_menu/super_context_menu.dart';

/// One command in a track's menu.
///
/// The same list feeds the app's [MenuAnchor] (the visible more button) and
/// the native [ContextMenuWidget] (right-click on desktop, long-press on
/// touch), so the two surfaces can never drift apart. A null action means the
/// command is not offered for this track at all.
class SongMenuItem {
  final String label;
  final IconData icon;
  final bool destructive;
  final VoidCallback? onSelected;

  const SongMenuItem({
    required this.label,
    required this.icon,
    this.onSelected,
    this.destructive = false,
  });

  bool get enabled => onSelected != null;
}

/// Extra context a page can add to a row's menu.
///
/// A queue lets "Play now" continue the collection the row belongs to. The
/// custom removal is the page's own write — a playlist entry, a download —
/// and is placed last, where the destructive action belongs.
class SongMenuConfig {
  final List<LibrarySong>? queue;
  final int? queueIndex;
  final String? removeLabel;
  final VoidCallback? onRemove;

  /// Whether the track's own download action is offered.
  ///
  /// The downloads page supplies its own "Remove download" item so the removal
  /// can ask first; without this flag the same command would appear twice.
  final bool showDownload;

  /// Whether the generic "Adjust match" item is offered for this song.
  ///
  /// Pages that supply their own cloud-record-aware match action in
  /// [extraItems] (e.g. Solink Favourites, Pulsar playlists) set this to false.
  final bool showMatchAction;

  /// Extra page-specific actions offered above the destructive remove section
  /// (e.g. adjusting a cloud favourite's matched recording).
  final List<SongMenuItem> extraItems;

  const SongMenuConfig({
    this.queue,
    this.queueIndex,
    this.removeLabel,
    this.onRemove,
    this.showDownload = true,
    this.showMatchAction = true,
    this.extraItems = const [],
  });
}

/// Builds the menu for one track, from what the track and its source can do.
///
/// Reads are synchronous: the menu is opened by a gesture, so this is a
/// deliberate "describe the track now" moment rather than a background fetch.
List<List<SongMenuItem>> buildSongMenuSections(
  BuildContext context,
  LibrarySong song,
  SongMenuConfig config,
) {
  final container = ProviderScope.containerOf(context, listen: false);
  final source = container.read(librarySourceByIdProvider)[song.sourceId];
  final playback = container.read(playbackProvider.notifier);
  final actions = SongActions(
    source is RatedSource ? source : null,
    source is ExtendableSource ? source : null,
    song,
  );
  final favourited =
      container.read(solarFavouriteStateProvider(song)).value ?? false;
  final downloaded =
      !song.isRadio &&
      (container
              .read(
                isDownloadedProvider((sourceId: song.sourceId, id: song.id)),
              )
              .value ??
          false);

  final playable = source != null && song.sourceId.isNotEmpty;
  final track = song.playing;
  // A station is a run the source builds from a track, so only a source that
  // implements the capability offers it. A station row is already a run: it
  // cannot seed another one.
  final canCreateStation = playable && source is StationSource && !song.isRadio;

  void say(String key, [List<String> args = const []]) {
    ScaffoldMessenger.maybeOf(context)
        ?.showSnackBar(SnackBar(content: Text(key.tr(args: args))));
  }

  void playNow() {
    final queue = config.queue;
    final index = config.queueIndex;
    if (queue != null && index != null && index >= 0 && index < queue.length) {
      unawaited(playback.playQueue(queue, startIndex: index));
      return;
    }
    unawaited(playback.playQueue([song]));
  }

  void playNext() {
    unawaited(playback.playNext([song]));
    say('playerQueuedNext', [song.playing.title]);
  }

  void addToQueue() {
    unawaited(playback.addToQueue([song]));
    say('playerQueued', [song.playing.title]);
  }

  void createStation() {
    unawaited(SongActionsRunner.startStation(context, [song]));
  }

  void remember() {
    unawaited(SongActionsRunner.toggleFavourite(context, actions));
  }

  void addToPlaylist() {
    unawaited(SongActionsRunner.pickPlaylist(context, actions));
  }

  void share() {
    unawaited(SongActionsRunner.share(context, song));
  }

  void openReviews() {
    unawaited(showTrackReviewsSheet(context, song));
  }

  void openMatchSheet() {
    unawaited(
      EntityMatchSheet.showSong(
        context,
        matchKey: ManualMatches.songKey(song.sourceId, song.id),
        referenceTitle: song.title,
        referenceSubtitle: song.artist,
        referenceSourceId: song.sourceId,
        referenceArtId: song.artId,
        referenceDurationSeconds: song.duration > Duration.zero
            ? song.duration.inSeconds
            : null,
        currentSong: song,
      ),
    );
  }

  void download() {
    unawaited(_toggleDownload(context, container, song, downloaded));
  }

  final sections = <List<SongMenuItem>>[];

  void add(List<SongMenuItem> items) {
    final offered = [
      for (final item in items)
        if (item.enabled) item,
    ];
    if (offered.isNotEmpty) sections.add(offered);
  }

  add([
    SongMenuItem(
      label: 'playerPlayNow'.tr(),
      icon: Symbols.play_arrow_rounded,
      onSelected: playable ? playNow : null,
    ),
    SongMenuItem(
      label: 'playerPlayNext'.tr(),
      icon: Symbols.skip_next_rounded,
      onSelected: playable && !song.isRadio ? playNext : null,
    ),
    SongMenuItem(
      label: 'playerAddToQueue'.tr(),
      icon: Symbols.queue_music_rounded,
      onSelected: playable && !song.isRadio ? addToQueue : null,
    ),
    SongMenuItem(
      label: 'playerCreateStation'.tr(),
      icon: Symbols.radio_rounded,
      onSelected: canCreateStation ? createStation : null,
    ),
  ]);

  add([
    SongMenuItem(
      label: favourited ? 'playerUnfavourite'.tr() : 'playerFavourite'.tr(),
      icon: favourited
          ? Symbols.favorite_rounded
          : Symbols.favorite_border_rounded,
      onSelected: actions.canFavourite ? remember : null,
    ),
    SongMenuItem(
      label: 'playerAddToPlaylist'.tr(),
      icon: Symbols.playlist_add_rounded,
      onSelected: actions.canAddToPlaylist ? addToPlaylist : null,
    ),
  ]);

  add([
    SongMenuItem(
      label: 'playerGoToArtist'.tr(),
      icon: Symbols.person_rounded,
      onSelected: track.artistId == null || track.isRadio
          ? null
          : () => openArtistFromCredit(
              context,
              sourceId: song.sourceId,
              artistId: track.artistId,
              artistName: track.artist ?? track.subtitle,
            ),
    ),
    SongMenuItem(
      label: 'playerGoToAlbum'.tr(),
      icon: Symbols.album_rounded,
      onSelected: track.albumId == null || track.isRadio
          ? null
          : () => context.router.push(
              AlbumDetailRoute(
                sourceId: song.sourceId,
                albumId: track.albumId!,
                albumName: track.album,
              ),
            ),
    ),
  ]);

  add([
    SongMenuItem(
      label: downloaded
          ? 'downloadsRemoveTrack'.tr()
          : 'downloadsDownloadTrack'.tr(),
      icon: downloaded
          ? Symbols.download_done_rounded
          : Symbols.download_rounded,
      onSelected: song.isRadio || !config.showDownload ? null : download,
    ),
    SongMenuItem(
      label: 'playerShare'.tr(),
      icon: Symbols.ios_share_rounded,
      onSelected: share,
    ),
    SongMenuItem(
      label: 'reviewsTitle'.tr(),
      icon: Symbols.rate_review_rounded,
      onSelected: song.isRadio ? null : openReviews,
    ),
  ]);

  if (config.extraItems.isNotEmpty) {
    add(config.extraItems);
  } else if (config.showMatchAction &&
      !song.isRadio &&
      song.sourceId.isNotEmpty) {
    add([
      SongMenuItem(
        label: 'favouriteMatchTitle'.tr(),
        icon: Symbols.tune_rounded,
        onSelected: openMatchSheet,
      ),
    ]);
  }

  add([
    SongMenuItem(
      label: config.removeLabel ?? 'commonRemove'.tr(),
      icon: Symbols.delete_rounded,
      destructive: true,
      onSelected: config.onRemove,
    ),
  ]);

  return sections;
}

Future<void> _toggleDownload(
  BuildContext context,
  ProviderContainer container,
  LibrarySong song,
  bool downloaded,
) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  final controller = container.read(downloadsControllerProvider.notifier);
  if (downloaded) {
    await controller.remove(song);
    return;
  }
  await controller.downloadAll([song]);
  final failure = container.read(
    downloadsControllerProvider,
  )[DownloadsController.keyOf(song)];
  if (failure?.phase == DownloadPhase.failed) {
    messenger?.showSnackBar(
      SnackBar(content: Text(failure?.error ?? 'downloadsFailed'.tr())),
    );
  }
}

/// A row wrapped in the native context-menu gesture.
///
/// Desktop opens it on right-click (or Control-click on macOS); touch opens
/// it on long-press. The child stays the row the page already draws, so the
/// menu is an addition rather than a new row shape.
class SongContextMenu extends StatelessWidget {
  final LibrarySong song;
  final SongMenuConfig config;
  final Widget child;

  const SongContextMenu({
    super.key,
    required this.song,
    required this.config,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return ContextMenuWidget(
      previewBuilder: (context, child) =>
          Material(color: Theme.of(context).colorScheme.surface, child: child),
      menuProvider: (_) {
        final sections = buildSongMenuSections(context, song, config);
        return Menu(
          children: [
            for (var i = 0; i < sections.length; i++) ...[
              if (i > 0) MenuSeparator(),
              for (final item in sections[i])
                MenuAction(
                  title: item.label,
                  image: MenuImage.icon(item.icon),
                  attributes: MenuActionAttributes(
                    destructive: item.destructive,
                  ),
                  callback: item.onSelected!,
                ),
            ],
          ],
        );
      },
      child: child,
    );
  }
}

/// The visible way into [SongContextMenu].
///
/// Long-press is not discoverable on a list that is mostly read, so every row
/// also ends with the same menu behind a compact more button. The item list is
/// built only when the menu opens: watching every track's favourite and
/// download state while the rows are at rest would turn a scrolling list into
/// a subscription.
class SongMoreMenuButton extends StatelessWidget {
  final LibrarySong song;
  final SongMenuConfig config;

  const SongMoreMenuButton({
    super.key,
    required this.song,
    required this.config,
  });

  @override
  Widget build(BuildContext context) {
    // The anchor, not a menu item: material_ui deactivates the item's element
    // before it runs the handler, so writes and navigation must use this.
    final hostContext = context;
    return MenuAnchor(
      animated: true,
      menuChildren: [
        Consumer(
          builder: (_, ref, _) {
            // The menu is short-lived, so it can afford to wait for these two
            // answers: without the watches a track could read "Favourite" the
            // first time its menu opens, before the account has answered.
            ref.watch(solarFavouriteStateProvider(song));
            if (!song.isRadio) {
              ref.watch(
                isDownloadedProvider((sourceId: song.sourceId, id: song.id)),
              );
            }
            final sections = buildSongMenuSections(hostContext, song, config);
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (var i = 0; i < sections.length; i++) ...[
                  if (i > 0) const Divider(height: 1),
                  for (final item in sections[i])
                    MenuItemButton(
                      leadingIcon: Icon(
                        item.icon,
                        color: item.destructive
                            ? Theme.of(context).colorScheme.error
                            : null,
                      ),
                      onPressed: item.onSelected,
                      child: Text(
                        item.label,
                        style: item.destructive
                            ? TextStyle(
                                color: Theme.of(context).colorScheme.error,
                              )
                            : null,
                      ),
                    ),
                ],
              ],
            );
          },
        ),
      ],
      builder: (context, controller, child) => IconButton(
        tooltip: 'playerMore'.tr(),
        visualDensity: VisualDensity.compact,
        iconSize: 20,
        padding: EdgeInsets.zero,
        constraints: const BoxConstraints.tightFor(width: 40, height: 40),
        onPressed: () =>
            controller.isOpen ? controller.close() : controller.open(),
        icon: const Icon(Symbols.more_horiz_rounded),
      ),
    );
  }
}
