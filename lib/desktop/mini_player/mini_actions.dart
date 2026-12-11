import 'package:easy_localization/easy_localization.dart';
import 'package:groovy_box/core/activity.dart';
import 'package:groovy_box/library/models.dart';
import 'package:groovy_box/library/providers.dart';
import 'package:groovy_box/library/source.dart';
import 'package:groovy_box/pulsar/client.dart';
import 'package:groovy_box/pulsar/providers.dart';
import 'package:groovy_box/widgets/common.dart';
import 'package:groovy_box/widgets/song_actions.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:share_plus/share_plus.dart';

/// The two owners the mini player names rather than ids: this device's own
/// playlists, and the account's cloud ones.
const _kDeviceOwner = 'device';
const _kCloudOwner = 'cloud';

/// A destination a track can be added to, as the mini player draws it.
///
/// The window shares the main isolate now, so the list comes straight from the
/// app's providers; the target is still a plain value because a row outlives
/// the provider invalidation that follows a write.
class MiniPlaylistTarget {
  /// Which owner the destination belongs to: `'device'`, `'cloud'`, or the
  /// id of a connected library.
  final String owner;

  /// The destination's id inside its owner.
  final String id;
  final String name;
  final int trackCount;

  const MiniPlaylistTarget({
    required this.owner,
    required this.id,
    required this.name,
    required this.trackCount,
  });
}

/// The track-level reads and writes the mini window offers.
///
/// All windows share one provider container, so these are the same providers
/// the player page uses: the device's database, the library credentials and
/// the account session are right here. Nothing is cached in the window; each
/// call reads the record, and the invalidations make every surface — this one
/// and the main window's — redraw from the same source of truth.
class MiniActions {
  final Ref _ref;

  const MiniActions(this._ref);

  /// Whether the record says this track is a favourite.
  ///
  /// A read that cannot answer — no source, no network, a cold provider —
  /// draws as "not a favourite" rather than erroring a mini panel.
  Future<bool> favourite(LibrarySong song) async {
    try {
      return await _ref.read(solarFavouriteStateProvider(song).future);
    } catch (_) {
      return false;
    }
  }

  /// Flips the favourite.
  ///
  /// [error] is the account's words when a write half-landed — the device kept
  /// the heart, the account never heard about it — and null when all agreed.
  Future<({bool value, String? error})?> toggleFavourite(
    LibrarySong song,
  ) async {
    if (!_actionsFor(song).canFavourite) return null;
    // One task from the tap to the fleet's answer: the heart has no local
    // state to spin, and the activity pill is what says the press landed.
    return _ref.read(globalActivityProvider.notifier).track<
      ({bool value, String? error})
    >('activitySavingFavourite', () async {
      final favourite = await _ref.read(
        solarFavouriteStateProvider(song).future,
      );
      final next = !favourite;
      // The device's record first, then the account's, exactly as the
      // player page's bar writes it: one order, one meaning of the heart.
      final error = await _ref.read(favouritesProvider).set(song, value: next);
      Object? fleetError;
      if (!song.isRadio) {
        try {
          await _ref
              .read(pulsarFavouritesProvider.notifier)
              .set(song, value: next);
        } catch (error) {
          fleetError = error;
        }
      }
      // Dropping the family entries is what turns every surface showing
      // this track — the main window's pages included — with one write.
      _ref.invalidate(favouriteStateProvider(song));
      _ref.invalidate(solarFavouriteStateProvider(song));
      final failure = error ?? fleetError;
      return (
        value: next,
        error: failure == null ? null : describeServerError(failure),
      );
    });
  }

  /// Where this device and its accounts can put the track.
  ///
  /// The same three lists the full picker shows — this device's own playlists,
  /// the account's cloud ones, and the connected libraries' editable ones. A
  /// source that only reads is absent, because offering a write it will refuse
  /// is worse than a shorter menu.
  Future<List<MiniPlaylistTarget>> playlistTargets(LibrarySong song) async {
    final owned = await _ref.read(ownedPlaylistsProvider.future);
    final cloud = _ref.read(pulsarPlaylistsProvider).value ?? const [];
    final signedIn = _ref.read(pulsarSessionProvider).value != null;
    final actions = _actionsFor(song);
    final targets = <MiniPlaylistTarget>[
      for (final playlist in owned)
        MiniPlaylistTarget(
          owner: _kDeviceOwner,
          id: '${playlist.id}',
          name: playlist.name,
          trackCount: playlist.trackCount,
        ),
      if (signedIn)
        for (final playlist in cloud)
          MiniPlaylistTarget(
            owner: _kCloudOwner,
            id: playlist.id,
            name: playlist.name,
            trackCount: playlist.items.length,
          ),
    ];
    if (actions.canAddToPlaylist) {
      try {
        for (final playlist in await actions.editablePlaylists()) {
          targets.add(
            MiniPlaylistTarget(
              owner: playlist.sourceId,
              id: playlist.id,
              name: playlist.name,
              trackCount: playlist.songCount ?? 0,
            ),
          );
        }
      } catch (_) {
        // A store that will not list its playlists is one that cannot take
        // this write: the device's own lists are still offered above.
      }
    }
    return targets;
  }

  /// Makes a device playlist and returns the destination to add to.
  Future<MiniPlaylistTarget?> createPlaylist(String name) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return null;
    final playlist = await _ref
        .read(ownedPlaylistsProvider.notifier)
        .create(trimmed);
    if (playlist == null) return null;
    return MiniPlaylistTarget(
      owner: _kDeviceOwner,
      id: '${playlist.id}',
      name: playlist.name,
      trackCount: playlist.trackCount,
    );
  }

  /// Writes the track into [target]. Null on success, or the account's words
  /// on failure — its own message reads better than anything invented here.
  Future<String?> addToPlaylist(
    MiniPlaylistTarget target,
    LibrarySong song,
  ) async {
    try {
      await _writeTo((owner: target.owner, id: target.id), song);
      return null;
    } catch (error) {
      return describeServerError(error);
    }
  }

  /// Shares the track from this isolate, which holds the account session and
  /// the library that resolves the artwork URL. Null on success, otherwise
  /// what to tell the user.
  Future<String?> share(LibrarySong song) async {
    try {
      final session = await _ref.read(pulsarSessionProvider.future);
      if (session == null) {
        return 'playerShareNeedsAccount'.tr();
      }
      final sources = _ref.read(librarySourceByIdProvider);
      final artUri = sources[song.sourceId]?.artworkUri(song.artId);
      final share = await _ref
          .read(pulsarClientProvider)
          .shareTrack(
            session,
            title: song.title,
            artist: song.artist,
            album: song.album,
            artworkUrl: artUri?.toString(),
            durationSeconds: song.duration.inSeconds,
            trackKey: pulsarTrackKey(song, sources),
          );
      await SharePlus.instance.share(
        ShareParams(text: share.shareUrl, subject: song.title),
      );
      return null;
    } catch (error) {
      return describeServerError(error);
    }
  }

  /// What the track's source can do with it, asked per write rather than
  /// cached: a reconnect changes the answer without changing the song.
  SongActions _actionsFor(LibrarySong song) {
    final source = _ref.read(librarySourceByIdProvider)[song.sourceId];
    return SongActions(
      source is RatedSource ? source : null,
      source is ExtendableSource ? source : null,
      song,
    );
  }

  /// Performs the write a [MiniPlaylistTarget] names.
  ///
  /// Each owner writes through its own notifier, exactly as the full picker
  /// does, so the mini window's tap and the main window's tap land in the
  /// same place.
  Future<void> _writeTo(
    ({String owner, String id}) target,
    LibrarySong song,
  ) async {
    switch (target.owner) {
      case _kDeviceOwner:
        await _ref.read(ownedPlaylistsProvider.notifier).add(
          int.parse(target.id),
          [song],
        );
      case _kCloudOwner:
        final playlists = _ref.read(pulsarPlaylistsProvider).value ?? const [];
        final playlist = playlists
            .where((playlist) => playlist.id == target.id)
            .firstOrNull;
        if (playlist == null) return;
        await _ref
            .read(pulsarPlaylistsProvider.notifier)
            .addSong(playlist, song);
      default:
        final actions = _actionsFor(song);
        final playlists = await actions.editablePlaylists();
        final playlist = playlists
            .where((playlist) => playlist.id == target.id)
            .firstOrNull;
        if (playlist == null) return;
        await actions.addToPlaylist(playlist);
    }
  }
}

/// The shared-container actions. A widget test that pumps the mini view gets
/// the real providers; with no database or account they answer "nothing to
/// write" rather than crashing the panel.
final miniActionsProvider = Provider<MiniActions>((ref) {
  // The object holds the container's Ref for async writes that can outlive the
  // widget that tapped. Keeping it alive means a write started here never runs
  // against a disposed Ref.
  ref.keepAlive();
  return MiniActions(ref);
});

/// The favourite state of one track.
///
/// Family keyed by [TrackLookup], which has value equality on the source and
/// id — [LibrarySong] itself does not, and a family without it would mint a
/// new provider on every rebuild.
final miniFavouriteProvider = FutureProvider.family<bool, TrackLookup>(
  (ref, track) => ref.watch(miniActionsProvider).favourite(track.song),
);
