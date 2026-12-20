import 'package:easy_localization/easy_localization.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../core/activity.dart';
import '../library/models.dart';
import '../library/providers.dart';
import '../pulsar/models.dart';
import '../pulsar/providers.dart';
import 'common.dart';
import 'playlist_detail_ui.dart';

/// Flips [favourite]'s heart: the device's own record first, the fleet's copy
/// after.
///
/// One write for every surface that can offer a collection heart — the hero
/// button and the card menus — so a heart set from either agrees with the
/// other. [context] is the anchor's (never a menu item's): a menu item is
/// already gone when its callback runs, and the writes may outlive the card
/// that opened the menu.
Future<void> toggleCollectionFavourite(
  BuildContext context,
  CollectionFavourite favourite,
) async {
  if (!context.mounted) return;
  final container = ProviderScope.containerOf(context, listen: false);
  final messenger = ScaffoldMessenger.maybeOf(context);
  final value =
      !(container.read(collectionFavouriteStateProvider(favourite.key)).value ??
          false);
  Object? deviceError;
  Object? sourceError;
  Object? fleetError;
  await container.read(globalActivityProvider.notifier).track(
    'activitySavingFavourite',
    () async {
      try {
        sourceError = await container
            .read(collectionFavouritesProvider)
            .set(favourite, value: value);
      } catch (error) {
        deviceError = error;
      }
      // Pushed here, not in the device's record: this is the layer allowed to
      // know about Pulsar. A fleet that is down must not undo the tap — the
      // device already agrees with the user. No session check here: the write
      // checks the session itself, so a session still loading cannot silently
      // drop the account's copy.
      try {
        await container
            .read(pulsarFavouritesProvider.notifier)
            .setCollection(favourite, value: value);
      } catch (error) {
        fleetError = error;
      }
    },
  );
  container
    ..invalidate(collectionFavouriteStateProvider(favourite.key))
    ..invalidate(deviceCollectionFavouriteStateProvider(favourite.key))
    ..invalidate(solarCollectionFavouritesProvider)
    ..invalidate(libraryFavouriteCollectionsProvider);
  final failure = deviceError ?? sourceError ?? fleetError;
  if (failure != null) {
    messenger?.showSnackBar(
      SnackBar(content: Text(describeServerError(failure))),
    );
  }
}

/// The heart on an album or a playlist page.
///
/// The same rule as a track's heart: the device writes first, so the button
/// never flickers and works with no account, and the fleet copy follows when
/// signed in. The two are read back through two providers — the account's
/// list when signed in, the device's row when signed out — because a heart set
/// on another device is the answer the user expects to see here.
///
/// It is a quick action in the hero's action pod rather than page chrome: what
/// it says is about the collection the hero names, so it belongs beside Play.
class CollectionFavouriteButton extends ConsumerStatefulWidget {
  /// The album or playlist this button hearts.
  final CollectionFavourite favourite;

  const CollectionFavouriteButton({super.key, required this.favourite});

  @override
  ConsumerState<CollectionFavouriteButton> createState() =>
      _CollectionFavouriteButtonState();
}

class _CollectionFavouriteButtonState
    extends ConsumerState<CollectionFavouriteButton> {
  bool _busy = false;

  CollectionFavourite get _favourite => widget.favourite;

  CollectionFavouriteKey get _key => _favourite.key;

  Future<void> _toggle() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await toggleCollectionFavourite(context, _favourite);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final favourited = ref.watch(collectionFavouriteStateProvider(_key)).value;
    final filled = favourited ?? false;
    return HeroIconButton(
      tooltip: filled
          ? 'collectionFavourited'.tr()
          : 'collectionFavourite'.tr(),
      active: filled,
      isSelected: filled,
      onPressed: _busy ? null : _toggle,
      // The account has not answered yet: drawing an outline says "not a
      // favourite", which may be wrong. A disabled button says "asking".
      icon: filled ? Symbols.favorite_rounded : Symbols.favorite_border_rounded,
    );
  }
}

/// The payload for a library album, as the button and the sync spell it.
CollectionFavourite albumFavourite(
  LibraryAlbum album, {
  String? artId,
  String? artworkUrl,
}) => CollectionFavourite(
  kind: FavouriteKind.album,
  sourceId: album.sourceId,
  id: album.id,
  name: album.name,
  subtitle: album.artist,
  artId: artId ?? album.artId,
  artworkUrl: artworkUrl,
  decidedAt: DateTime.now(),
);

/// The payload for a library artist, as the button and the sync spell it.
CollectionFavourite artistFavourite(
  LibraryArtist artist, {
  String? artId,
  String? artworkUrl,
}) => CollectionFavourite(
  kind: FavouriteKind.artist,
  sourceId: artist.sourceId,
  id: artist.id,
  name: artist.name,
  // A borrowed portrait handle belongs to another library; without its source
  // the row cannot resolve it, so only this source's own handle is kept.
  artId:
      artId ??
      (artist.artSourceId == null || artist.artSourceId == artist.sourceId
          ? artist.artId
          : null),
  artworkUrl: artworkUrl,
  decidedAt: DateTime.now(),
);

/// The payload for a server playlist.
CollectionFavourite serverPlaylistFavourite(
  LibraryPlaylist playlist, {
  String? artId,
}) => CollectionFavourite(
  kind: FavouriteKind.playlist,
  sourceId: playlist.sourceId,
  id: playlist.id,
  name: playlist.name,
  subtitle: playlist.owner,
  artId: artId ?? playlist.artId,
  decidedAt: DateTime.now(),
);

/// The payload for a Solink playlist: a list no library stands behind.
CollectionFavourite solinkPlaylistFavourite(
  PulsarPlaylist playlist, {
  String? cover,
}) => CollectionFavourite(
  kind: FavouriteKind.playlist,
  sourceId: kSolinkSourceId,
  id: playlist.id,
  name: playlist.name,
  subtitle: playlist.description,
  artworkUrl: cover ?? playlist.artworkUrl,
  decidedAt: DateTime.now(),
);
