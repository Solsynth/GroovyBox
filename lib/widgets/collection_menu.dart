import 'dart:async';

import 'package:easy_localization/easy_localization.dart';
import 'package:groovy_box/core/app.dart';
import 'package:groovy_box/library/downloads.dart';
import 'package:groovy_box/library/models.dart';
import 'package:groovy_box/library/providers.dart';
import 'package:groovy_box/library/track_filter.dart';
import 'package:groovy_box/player/player.dart';
import 'package:groovy_box/pulsar/providers.dart';
import 'package:groovy_box/widgets/artist_navigation.dart';
import 'package:groovy_box/widgets/collection_favourite.dart';
import 'package:groovy_box/widgets/common.dart';
import 'package:groovy_box/widgets/entity_match_sheet.dart';
import 'package:groovy_box/widgets/playlist_picker.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:super_context_menu/super_context_menu.dart';

/// One command in an album's, an artist's or a playlist's menu.
///
/// The same shape as the track menu's item, and for the same reason: a card's
/// native menu and any visible menu must be built from one list or the two
/// surfaces drift. A null action means the command is not offered for this
/// collection.
class CollectionMenuItem {
  final String label;
  final IconData icon;
  final bool destructive;
  final VoidCallback? onSelected;

  const CollectionMenuItem({
    required this.label,
    required this.icon,
    this.onSelected,
    this.destructive = false,
  });

  bool get enabled => onSelected != null;
}

/// A card wrapped in the native context-menu gesture.
///
/// Right-click opens it on desktop and long-press on touch, exactly as the
/// track row's menu does. The child is the card the page already draws, so
/// adding the menu does not change the grid.
class CollectionContextMenu extends StatelessWidget {
  final List<List<CollectionMenuItem>> Function() sections;
  final Widget child;

  const CollectionContextMenu({
    super.key,
    required this.sections,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return ContextMenuWidget(
      previewBuilder: (context, child) =>
          Material(color: Theme.of(context).colorScheme.surface, child: child),
      menuProvider: (_) {
        final built = [
          for (final section in sections())
            [
              for (final item in section)
                if (item.enabled) item,
            ],
        ].where((section) => section.isNotEmpty).toList();
        return Menu(
          children: [
            for (var i = 0; i < built.length; i++) ...[
              if (i > 0) MenuSeparator(),
              for (final item in built[i])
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

/// Runs a menu command and reports a failure in the page's own words.
///
/// A menu closes the moment an item is tapped, so the callback cannot rely on
/// the menu staying alive while a network read finishes. The card's context is
/// the anchor, and the snackbar goes to the messenger captured from it.
Future<void> runCollectionMenuAction(
  BuildContext context,
  Future<void> Function() action,
) async {
  try {
    await action();
  } catch (error) {
    if (!context.mounted) return;
    ScaffoldMessenger.maybeOf(context)
        ?.showSnackBar(SnackBar(content: Text(describeServerError(error))));
  }
}

/// Puts a collection's tracks into a playlist, reporting what actually landed.
///
/// A store's playlist only accepts its own library's tracks, so a mixed
/// collection lands part of itself; the count is the store's answer, not a
/// promise the menu made.
Future<void> addCollectionToPlaylist(
  BuildContext context,
  List<LibrarySong> songs,
) async {
  if (songs.isEmpty || !context.mounted) return;
  final messenger = ScaffoldMessenger.maybeOf(context);
  final result = await addTracksToPlaylist(context, songs: songs);
  if (result == null || !context.mounted) return;
  messenger?.showSnackBar(
    SnackBar(
      content: Text(
        'playlistSelectionAdded'.plural(result.added, args: [result.name]),
      ),
    ),
  );
}

/// Reads [album]'s tracks and starts them, applying the user's skip
/// preference for instrumental and off-vocal titles. Returns false when the
/// album has no tracks to play.
Future<bool> playAlbumNow(
  LibraryAlbum album,
  ProviderContainer container,
) async {
  final provider = albumTracksProvider((
    album: (sourceId: album.sourceId, id: album.id),
    title: album.name,
  ));
  // The provider is auto-disposed; keep it alive until its answer arrives.
  final held = container.listen(provider, (_, _) {});
  try {
    final songs = await container.read(provider.future);
    if (songs.isEmpty) return false;
    await container
        .read(playbackProvider.notifier)
        .playQueue(
          playableTracks(
            songs,
            skip: container.read(skipInstrumentalTracksEnabledProvider),
          ),
        );
    return true;
  } finally {
    held.close();
  }
}

/// The menu for one album card.
///
/// An album is a sequence, so every play command loads its tracks first. The
/// album page's own reader is reused: a store album the account never added
/// still has a playable copy in another library, and the menu should find the
/// same one the page would.
List<List<CollectionMenuItem>> buildAlbumMenuSections(
  BuildContext context,
  LibraryAlbum album,
) {
  final container = ProviderScope.containerOf(context, listen: false);
  final playback = container.read(playbackProvider.notifier);
  final favourite = albumFavourite(album);
  final favourited =
      container.read(collectionFavouriteStateProvider(favourite.key)).value ??
      false;
  final artistId = album.artistId?.trim();
  final canGoToArtist = artistId != null && artistId.isNotEmpty;

  Future<List<LibrarySong>> tracks() => container.read(
    albumTracksProvider((
      album: (sourceId: album.sourceId, id: album.id),
      title: album.name,
    )).future,
  );

  void run(Future<void> Function() action) {
    unawaited(runCollectionMenuAction(context, action));
  }

  Future<void> play({bool shuffle = false}) async {
    final started = await playAlbumNow(album, container);
    if (!started) return;
    if (shuffle) await playback.setShuffle(true);
  }

  Future<void> playNext() async {
    final songs = await tracks();
    if (songs.isEmpty) return;
    await playback.playNext(
      playableTracks(
        songs,
        skip: container.read(skipInstrumentalTracksEnabledProvider),
      ),
    );
  }

  Future<void> addToQueue() async {
    final songs = await tracks();
    if (songs.isEmpty) return;
    await playback.addToQueue(songs);
  }

  Future<void> addToPlaylist() async {
    final songs = await tracks();
    if (!context.mounted) return;
    await addCollectionToPlaylist(context, songs);
  }

  Future<void> download() async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    final songs = [
      for (final song in await tracks())
        if (!song.isRadio) song,
    ];
    if (songs.isEmpty) return;
    final added = await container
        .read(downloadsControllerProvider.notifier)
        .downloadAll(songs);
    if (!context.mounted) return;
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

  return [
    [
      CollectionMenuItem(
        label: 'commonPlay'.tr(),
        icon: Symbols.play_arrow_rounded,
        onSelected: () => run(play),
      ),
      CollectionMenuItem(
        label: 'libraryShuffle'.tr(),
        icon: Symbols.shuffle_rounded,
        onSelected: () => run(() => play(shuffle: true)),
      ),
      CollectionMenuItem(
        label: 'playerPlayNext'.tr(),
        icon: Symbols.skip_next_rounded,
        onSelected: () => run(playNext),
      ),
      CollectionMenuItem(
        label: 'playerAddToQueue'.tr(),
        icon: Symbols.queue_music_rounded,
        onSelected: () => run(addToQueue),
      ),
    ],
    [
      CollectionMenuItem(
        label: 'playerAddToPlaylist'.tr(),
        icon: Symbols.playlist_add_rounded,
        onSelected: () => run(addToPlaylist),
      ),
      CollectionMenuItem(
        label: favourited
            ? 'collectionFavourited'.tr()
            : 'collectionFavourite'.tr(),
        icon: favourited
            ? Symbols.favorite_rounded
            : Symbols.favorite_border_rounded,
        onSelected: () =>
            run(() => toggleCollectionFavourite(context, favourite)),
      ),
      CollectionMenuItem(
        label: 'downloadsDownloadAll'.tr(),
        icon: Symbols.download_rounded,
        onSelected: () => run(download),
      ),
    ],
    [
      CollectionMenuItem(
        label: 'playerGoToArtist'.tr(),
        icon: Symbols.person_rounded,
        onSelected: canGoToArtist
            ? () => openArtistFromCredit(
                context,
                sourceId: album.sourceId,
                artistId: artistId,
                artistName: album.artist,
              )
            : null,
      ),
      CollectionMenuItem(
        label: 'favouriteMatchTitle'.tr(),
        icon: Symbols.tune_rounded,
        onSelected: () => unawaited(
          EntityMatchSheet.showAlbum(
            context,
            target: (sourceId: album.sourceId, id: album.id),
            albumTitle: album.name,
            artistName: album.artist,
            artId: album.artId,
            year: album.year,
          ),
        ),
      ),
    ],
  ];
}

/// The menu for one artist card.
///
/// The artist page draws its top tracks from the first album the source
/// answers, capped at five. The menu asks the same two questions so "play the
/// artist" means the same run from either surface.
List<List<CollectionMenuItem>> buildArtistMenuSections(
  BuildContext context,
  LibraryArtist artist,
) {
  final container = ProviderScope.containerOf(context, listen: false);
  final playback = container.read(playbackProvider.notifier);
  final favourite = artistFavourite(artist);
  final favourited =
      container.read(collectionFavouriteStateProvider(favourite.key)).value ??
      false;

  Future<List<LibrarySong>> topTracks() async {
    final albums = await container.read(
      artistAlbumsProvider((sourceId: artist.sourceId, id: artist.id)).future,
    );
    if (albums.isEmpty) return const [];
    final first = albums.first;
    final songs = await container.read(
      albumTracksProvider((
        album: (sourceId: first.sourceId, id: first.id),
        title: first.name,
      )).future,
    );
    return songs.take(5).toList();
  }

  void run(Future<void> Function() action) {
    unawaited(runCollectionMenuAction(context, action));
  }

  Future<void> play({bool shuffle = false}) async {
    final songs = await topTracks();
    if (songs.isEmpty) return;
    await playback.playQueue(songs);
    if (shuffle) await playback.setShuffle(true);
  }

  Future<void> playNext() async {
    final songs = await topTracks();
    if (songs.isEmpty) return;
    await playback.playNext(songs);
  }

  Future<void> addToQueue() async {
    final songs = await topTracks();
    if (songs.isEmpty) return;
    await playback.addToQueue(songs);
  }

  Future<void> addToPlaylist() async {
    final songs = await topTracks();
    if (!context.mounted) return;
    await addCollectionToPlaylist(context, songs);
  }

  return [
    [
      CollectionMenuItem(
        label: 'artistsPlayTop'.tr(),
        icon: Symbols.play_arrow_rounded,
        onSelected: () => run(play),
      ),
      CollectionMenuItem(
        label: 'libraryShuffle'.tr(),
        icon: Symbols.shuffle_rounded,
        onSelected: () => run(() => play(shuffle: true)),
      ),
      CollectionMenuItem(
        label: 'playerPlayNext'.tr(),
        icon: Symbols.skip_next_rounded,
        onSelected: () => run(playNext),
      ),
      CollectionMenuItem(
        label: 'playerAddToQueue'.tr(),
        icon: Symbols.queue_music_rounded,
        onSelected: () => run(addToQueue),
      ),
    ],
    [
      CollectionMenuItem(
        label: 'playerAddToPlaylist'.tr(),
        icon: Symbols.playlist_add_rounded,
        onSelected: () => run(addToPlaylist),
      ),
      CollectionMenuItem(
        label: favourited
            ? 'collectionFavourited'.tr()
            : 'collectionFavourite'.tr(),
        icon: favourited
            ? Symbols.favorite_rounded
            : Symbols.favorite_border_rounded,
        onSelected: () =>
            run(() => toggleCollectionFavourite(context, favourite)),
      ),
      CollectionMenuItem(
        label: 'favouriteMatchTitle'.tr(),
        icon: Symbols.tune_rounded,
        onSelected: () => unawaited(
          EntityMatchSheet.showArtist(
            context,
            target: (sourceId: artist.sourceId, id: artist.id),
            artistName: artist.name,
            artId: artist.artId,
          ),
        ),
      ),
    ],
  ];
}
