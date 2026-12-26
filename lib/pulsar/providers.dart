/// Riverpod wiring for Pulsar.
library;

import 'dart:async';
import 'dart:ui' as ui;

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:music_kit/music_kit.dart';

import '../solarpass/models.dart';

import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../core/activity.dart';
import '../core/app.dart';
import '../core/connectivity.dart';
import '../library/aggregate.dart';
import '../library/apple_adapter.dart';
import '../library/manual_matches.dart';
import '../library/apple_catalog_metadata.dart';
import '../library/apple_kit.dart';
import '../library/apple_metadata_cache.dart';
import '../library/catalog.dart';
import '../library/lookup.dart';
import '../library/models.dart';
import '../library/providers.dart';
import '../library/source.dart';
import '../library/source_identity.dart';
import '../library/snapshot_cache.dart';
import '../library/track_identity.dart';
import '../solarpass/providers.dart';
import 'client.dart';
import 'favourites.dart';
import 'links.dart';
import 'metadata.dart';
import 'models.dart';

part 'providers.g.dart';

/// The HTTP client, pointed at the one server setting Solarpass already owns.
@Riverpod(keepAlive: true)
PulsarClient pulsarClient(Ref ref) {
  final config = ref.watch(solarpassConfigProvider);
  return PulsarClient(
    dio: Dio(
      BaseOptions(
        connectTimeout: const Duration(seconds: 15),
        receiveTimeout: const Duration(seconds: 15),
      ),
    ),
    baseUrl: config.serverUrl,
  );
}

/// The signed-in session or null, unwrapped once for every Pulsar call.
///
/// Watches the session's state, not its notifier: the notifier's own `build`
/// is a future, so a first read of it is `AsyncLoading` and [validSession]
/// answers null from that. Watched that way the answer was captured once by
/// this `keepAlive` provider and stayed "signed out" for the rest of the
/// process — including right after a successful login — which is why a
/// logged-in user was still told to log in.
@Riverpod(keepAlive: true)
Future<OAuthSession?> pulsarSession(Ref ref) async {
  final session = await ref.watch(solarpassSessionProvider.future);
  final resolved = (session == null || !session.needsRefresh)
      ? session
      : await ref.read(solarpassSessionProvider.notifier).validSession();
  if (resolved != null) {
    AppleMusicAdapter.cloudDeveloperTokenProvider = () =>
        ref.read(pulsarClientProvider).fetchAppleMusicDeveloperToken(resolved);
    // Signing into SolarPass enables cloud-backed Apple Music developer tokens,
    // so non-Apple platforms can connect without bundling a local JWT.
  } else {
    AppleMusicAdapter.cloudDeveloperTokenProvider = null;
  }
  return resolved;
}

/// The account's playlists, as Pulsar holds them. Empty without a session:
/// a signed-out window has no cloud playlists and that is not an error.
@Riverpod(keepAlive: true)
class PulsarPlaylists extends AsyncNotifier<List<PulsarPlaylist>> {
  OAuthSession? _session;

  @override
  Future<List<PulsarPlaylist>> build() {
    _session = ref.watch(pulsarSessionProvider).value;
    // A signed-out window has no cloud playlists; that is an answer, not a
    // reason to read a stored one from a previous session.
    if (_session == null) return Future.value(const []);
    return snapshotThenRefresh(
      ref,
      key: SnapshotKeys.cloudPlaylists,
      fetch: _fetch,
      parse: PulsarPlaylist.fromJson,
      encode: (playlist) => playlist.toJson(),
      publish: (value) => state = value,
    );
  }

  /// The account's playlists, with every link that names a playlist the
  /// account no longer holds dropped: a deletion made elsewhere is the cloud
  /// version, and the next upload must not sync into its id.
  Future<List<PulsarPlaylist>> _fetch() async {
    final session = _session;
    if (session == null) return const [];
    final playlists = await ref
        .read(pulsarClientProvider)
        .listPlaylists(session);
    await ref.read(pulsarPlaylistLinksProvider).retainCloudIds([
      for (final playlist in playlists) playlist.id,
    ]);
    return playlists;
  }

  /// Creates a playlist and refreshes the list, so the caller can navigate
  /// to what came back.
  Future<PulsarPlaylist?> create(String name) async {
    final session = ref.read(pulsarSessionProvider).value;
    if (session == null) return null;
    final playlist = await ref
        .read(pulsarClientProvider)
        .createPlaylist(session, name: name);
    ref.invalidateSelf();
    return playlist;
  }

  /// Uploads a whole playlist into Pulsar and returns it. The tracks are
  /// written in order, then the same list is pushed as the collection's
  /// contents, so one call is enough for a first upload.
  Future<PulsarPlaylist?> upload(
    String name,
    List<LibrarySong> songs, {
    String? description,
    bool isPublic = true,
  }) async {
    final session = ref.read(pulsarSessionProvider).value;
    if (session == null) return null;
    final created = await ref
        .read(pulsarClientProvider)
        .createPlaylist(
          session,
          name: name,
          description: description,
          isPublic: isPublic,
        );
    await replace(created, songs);
    return created;
  }

  /// Makes [playlist] hold exactly [songs], in order. This is the re-sync:
  /// run it again after the source playlist changes and Pulsar follows.
  Future<void> replace(PulsarPlaylist playlist, List<LibrarySong> songs) async {
    final session = ref.read(pulsarSessionProvider).value;
    if (session == null) return;
    final sources = ref.read(librarySourceByIdProvider);
    await ref
        .read(pulsarClientProvider)
        .replacePlaylistTracks(
          session,
          playlistId: playlist.id,
          tracks: [
            for (final song in songs)
              PulsarTrackPayload(
                title: song.title,
                artist: song.artist,
                album: song.album,
                artworkUrl: sources[song.sourceId]
                    ?.artworkUri(song.artId)
                    ?.toString(),
                durationSeconds: song.duration.inSeconds,
                providerKey: pulsarTrackKey(song, sources),
              ),
          ],
        );
    ref.invalidateSelf();
    ref.invalidate(pulsarPlaylistDetailProvider(playlist.id));
  }

  /// Renames a playlist and refreshes, so every list shows the new name.
  Future<void> rename(String id, String name) async {
    final session = ref.read(pulsarSessionProvider).value;
    if (session == null) return;
    await ref
        .read(pulsarClientProvider)
        .renamePlaylist(session, id, name: name);
    ref.invalidateSelf();
    ref.invalidate(pulsarPlaylistDetailProvider(id));
  }

  /// Adds [song] to a playlist and refreshes, so counts stay true.
  Future<void> addSong(PulsarPlaylist playlist, LibrarySong song) async {
    final session = ref.read(pulsarSessionProvider).value;
    if (session == null) return;
    final sources = ref.read(librarySourceByIdProvider);
    final artUri = sources[song.sourceId]?.artworkUri(song.artId);
    await ref
        .read(pulsarClientProvider)
        .addTrack(
          session,
          playlistId: playlist.id,
          title: song.title,
          artist: song.artist,
          artworkUrl: artUri?.toString(),
          durationSeconds: song.duration.inSeconds,
          trackKey: pulsarTrackKey(song, sources),
        );
    ref.invalidateSelf();
    // The detail page holds this playlist's items; a list refresh alone
    // would leave it showing the set it was built from.
    ref.invalidate(pulsarPlaylistDetailProvider(playlist.id));
  }

  /// Removes one item from a playlist and refreshes.
  Future<void> removeItem(PulsarPlaylist playlist, PlaylistItem item) async {
    final session = ref.read(pulsarSessionProvider).value;
    if (session == null) return;
    await ref
        .read(pulsarClientProvider)
        .removeTrack(session, playlistId: playlist.id, itemId: item.id);
    ref.invalidateSelf();
    ref.invalidate(pulsarPlaylistDetailProvider(playlist.id));
  }

  /// Removes several items in one pass and refreshes once. Each removal is
  /// its own request — the server has no batch delete — so a failure part way
  /// through still leaves everything before it gone and the page honest about
  /// what remains.
  Future<void> removeItems(
    PulsarPlaylist playlist,
    Iterable<PlaylistItem> items,
  ) async {
    final session = ref.read(pulsarSessionProvider).value;
    if (session == null) return;
    final client = ref.read(pulsarClientProvider);
    for (final item in items) {
      await client.removeTrack(
        session,
        playlistId: playlist.id,
        itemId: item.id,
      );
    }
    ref.invalidateSelf();
    ref.invalidate(pulsarPlaylistDetailProvider(playlist.id));
  }

  /// Deletes a playlist and refreshes. Any local playlist that was syncing
  /// into it loses its link: the next push must not target a dead id.
  Future<void> delete(PulsarPlaylist playlist) async {
    final session = ref.read(pulsarSessionProvider).value;
    if (session == null) return;
    await ref.read(pulsarClientProvider).deletePlaylist(session, playlist.id);
    await ref.read(pulsarPlaylistLinksProvider).clearForCloud(playlist.id);
    ref.invalidateSelf();
  }

  Future<void> refresh() async {
    state = const AsyncLoading();
    state = await AsyncValue.guard(_fetch);
  }
}

/// One cloud playlist as the detail page reads it: the collection itself
/// with its items preloaded, from the one endpoint that returns both.
@riverpod
class PulsarPlaylistDetail extends _$PulsarPlaylistDetail {
  OAuthSession? _session;

  @override
  Future<PulsarPlaylist> build(String playlistId) {
    _session = ref.watch(pulsarSessionProvider).value;
    final session = _session;
    if (session == null) {
      throw PulsarException(
        statusCode: 0,
        code: 'NO_SESSION',
        message: 'Sign in to read cloud playlists.',
      );
    }
    // The list-shaped helper, wrapped around the one playlist it holds: the
    // detail page is a cold-start page (a dashboard pin, a share link) and its
    // stored copy is the difference between a page and a spinner.
    return snapshotThenRefresh<PulsarPlaylist>(
      ref,
      key: SnapshotKeys.cloudPlaylistDetail(playlistId),
      fetch: () async => [
        await ref.read(pulsarClientProvider).getPlaylist(_session!, playlistId),
      ],
      parse: PulsarPlaylist.fromJson,
      encode: (playlist) => playlist.toJson(),
      publish: (value) => state = AsyncData(value.value!.first),
    ).then((playlists) => playlists.first);
  }
}

/// One cover URL per cloud playlist, for lists that draw the item.
///
/// A collection record carries `artwork_url` only when someone set it, and a
/// playlist made by uploading tracks never did: the list response is a bare
/// array with no items, so the row had nothing to draw and every Solar
/// playlist read as a grey cloud. The cover a playlist actually shows is its
/// first track's artwork, which only the detail read knows — so the ones
/// missing a cover ask for it once, and a failure costs a cover, never the
/// list.
@Riverpod(keepAlive: true)
Future<Map<String, String>> pulsarPlaylistCovers(Ref ref) async {
  final session = ref.watch(pulsarSessionProvider).value;
  if (session == null) return const {};
  final playlists = await ref.watch(pulsarPlaylistsProvider.future);
  final client = ref.read(pulsarClientProvider);

  final covers = <String, String>{};
  final missing = <PulsarPlaylist>[];
  for (final playlist in playlists) {
    final art = playlist.artworkUrl;
    if (art != null && art.isNotEmpty) {
      covers[playlist.id] = art;
    } else {
      missing.add(playlist);
    }
  }
  if (missing.isEmpty) return covers;
  // A playlist's first-track cover is a network read; offline the list keeps
  // whatever covers the records themselves carried.
  if (!ref.watch(networkStatusProvider)) return covers;

  // A handful of playlists, one request each, in parallel: the page can draw
  // every row the moment this answers, and a row without a cover falls back
  // to its own monogram.
  final details = await Future.wait([
    for (final playlist in missing)
      client
          .getPlaylist(session, playlist.id)
          .then<CatalogItem?>((detail) => detail.items.firstOrNull?.catalogItem)
          .catchError((Object _) => null),
  ]);
  for (var i = 0; i < missing.length; i++) {
    final artwork = details[i]?.artworkUrl;
    if (artwork != null && artwork.isNotEmpty) covers[missing[i].id] = artwork;
  }
  return covers;
}

/// The songs of one Pulsar playlist, resolved against the connected library
/// sources. A catalog entry is a record of a track, not a playable stream:
/// matching is on title + artist, which is how the server dedupes too.
///
/// The result is index-aligned with [PulsarPlaylist.items], with null where
/// no library holds the track: the playlist's order is the server's, and a
/// dropped entry would shift every row after it onto the wrong track.
@riverpod
class PulsarPlaylistSongs extends _$PulsarPlaylistSongs {
  LibraryAggregator? _aggregator;

  @override
  Future<List<LibrarySong?>> build(PulsarPlaylist playlist) async {
    _aggregator = ref.watch(libraryAggregatorProvider);
    final songOverrides = ref.watch(
      manualMatchesProvider.select((state) => state.songs),
    );
    final connectedIds = ref.watch(
      librarySourceByIdProvider.select((sources) => sources.keys.toSet()),
    );
    final cache = ref.watch(snapshotCacheProvider);
    final key = SnapshotKeys.cloudPlaylistSongs(playlist.id);
    final cached = ref.isFirstBuild && cache != null
        ? await cache.restore(key, _parseRows)
        : null;
    if (cached == null) {
      final fresh = await _resolve(playlist, songOverrides, connectedIds);
      await _remember(cache, key, fresh);
      return fresh;
    }
    final overlaidCached = _applyOverrides(
      playlist,
      cached,
      songOverrides,
      connectedIds,
    );
    unawaited(() async {
      if (!ref.mounted) return;
      try {
        final fresh = await _resolve(playlist, songOverrides, connectedIds);
        if (!ref.mounted) return;
        state = AsyncData(fresh);
        await _remember(cache, key, fresh);
      } catch (error) {
        debugPrint('[Pulsar] Background resolve of $key: $error');
      }
    }());
    return overlaidCached;
  }

  LibrarySong? _manualMatchFor(
    PulsarPlaylist playlist,
    PlaylistItem item,
    Map<String, LibrarySong> overrides,
    Set<String> connectedIds,
  ) {
    final key = ManualMatches.cloudItemKey(
      playlist.id,
      item.id,
      item.catalogId,
    );
    final matched = overrides[key];
    if (matched != null &&
        (connectedIds.isEmpty || connectedIds.contains(matched.sourceId))) {
      return matched;
    }
    return null;
  }

  List<LibrarySong?> _applyOverrides(
    PulsarPlaylist playlist,
    List<LibrarySong?> rows,
    Map<String, LibrarySong> overrides,
    Set<String> connectedIds,
  ) {
    if (overrides.isEmpty || rows.length != playlist.items.length) return rows;
    return [
      for (var i = 0; i < playlist.items.length; i++)
        _manualMatchFor(playlist, playlist.items[i], overrides, connectedIds) ??
            rows[i],
    ];
  }

  /// The rows as JSON. A null entry is a hook the list must keep: every row
  /// after it would otherwise shift onto another track.
  static List<LibrarySong?> _parseRows(Object? json) => [
    for (final entry in (json as List?) ?? const [])
      if (entry is Map)
        LibrarySong.fromJson(Map<String, dynamic>.from(entry))
      else
        null,
  ];

  static Future<void> _remember(
    SnapshotCache? cache,
    String key,
    List<LibrarySong?> rows,
  ) async {
    if (cache == null) return;
    await cache.store(
      key,
      rows,
      (raw) => [for (final row in raw! as List<LibrarySong?>) row?.toJson()],
    );
  }

  Future<List<LibrarySong?>> _resolve(
    PulsarPlaylist playlist,
    Map<String, LibrarySong> overrides,
    Set<String> connectedIds,
  ) async {
    final aggregator = _aggregator!;
    final sources = ref.read(librarySourceByIdProvider);
    final songs = <LibrarySong?>[];
    for (final item in playlist.items) {
      final manual = _manualMatchFor(playlist, item, overrides, connectedIds);
      if (manual != null) {
        songs.add(manual);
        continue;
      }
      final track = item.catalogItem;
      if (track == null) {
        songs.add(null);
        continue;
      }
      final artist = track.subtitle;
      // A cloud playlist names tracks by catalogue id, so the row is resolved
      // through the wide search: a track the account never added is still the
      // right answer if it is the one the playlist means.
      final matches = await aggregator.searchCatalogue(
        [
          track.title,
          if (artist != null && artist.isNotEmpty) artist,
        ].join(' '),
        limit: 5,
        streamingScope: streamingScopeOfProviderKey(track.providerKey, sources),
      );
      songs.add(matches.firstOrNull);
    }
    return songs;
  }
}

/// All of the account's friends and their live presence, from Stargate's
/// friends overview. Empty without a session.
@Riverpod(keepAlive: true)
class FriendsOverview extends AsyncNotifier<List<FriendListening>> {
  OAuthSession? _session;

  @override
  Future<List<FriendListening>> build() {
    _session = ref.watch(pulsarSessionProvider).value;
    if (_session == null) return Future.value(const []);
    return snapshotThenRefresh(
      ref,
      key: SnapshotKeys.friendListening,
      fetch: _fetch,
      parse: FriendListening.fromJson,
      encode: (friend) => friend.toJson(),
      publish: (value) => state = value,
    );
  }

  Future<List<FriendListening>> _fetch() async {
    final session = _session;
    if (session == null) return const [];
    return ref.read(pulsarClientProvider).friendsListening(session);
  }

  Future<void> refresh() async {
    state = const AsyncLoading();
    state = await AsyncValue.guard(() async {
      final session = ref.read(pulsarSessionProvider).value;
      if (session == null) return const <FriendListening>[];
      return ref.read(pulsarClientProvider).friendsListening(session);
    });
  }
}

/// What the account's friends are listening to right now. Derived from
/// [friendsOverviewProvider] by keeping only friends with a live activity.
@Riverpod(keepAlive: true)
class FriendListeningFeed extends AsyncNotifier<List<FriendListening>> {
  @override
  Future<List<FriendListening>> build() async {
    final all = await ref.watch(friendsOverviewProvider.future);
    return [
      for (final friend in all)
        if (friend.nowPlaying != null) friend,
    ];
  }

  Future<void> refresh() =>
      ref.read(friendsOverviewProvider.notifier).refresh();
}

/// What the account's friends played recently (Pulsar scrobble history across
/// friends, newest first). Empty without a session.
@Riverpod(keepAlive: true)
class FriendsRecentPlays extends AsyncNotifier<List<PulsarScrobble>> {
  OAuthSession? _session;

  @override
  Future<List<PulsarScrobble>> build() {
    _session = ref.watch(pulsarSessionProvider).value;
    if (_session == null) return Future.value(const []);
    return snapshotThenRefresh(
      ref,
      key: SnapshotKeys.friendRecentPlays,
      fetch: _fetch,
      parse: PulsarScrobble.fromJson,
      encode: (scrobble) => scrobble.toJson(),
      publish: (value) => state = value,
    );
  }

  Future<List<PulsarScrobble>> _fetch() async {
    final session = _session;
    if (session == null) return const [];
    return ref.read(pulsarClientProvider).friendsRecentPlays(session);
  }

  Future<void> refresh() async {
    state = const AsyncLoading();
    state = await AsyncValue.guard(() async {
      final session = ref.read(pulsarSessionProvider).value;
      if (session == null) return const <PulsarScrobble>[];
      return ref.read(pulsarClientProvider).friendsRecentPlays(session);
    });
  }
}

/// Friends' recent plays paired with their [FriendAccount] profile metadata.
@riverpod
List<FriendRecentPlay> friendsRecentPlaysFeed(Ref ref) {
  final scrobbles = ref.watch(friendsRecentPlaysProvider).value ?? const [];
  if (scrobbles.isEmpty) return const [];
  final friends = ref.watch(friendsOverviewProvider).value ?? const [];
  final byId = {for (final f in friends) f.account.id: f.account};
  return [
    for (final scrobble in scrobbles)
      FriendRecentPlay(scrobble: scrobble, account: byId[scrobble.accountId]),
  ];
}

/// A friend's public music playlists on Pulsar.
@riverpod
Future<List<PulsarPlaylist>> friendPlaylists(Ref ref, String accountId) async {
  final session = ref.watch(pulsarSessionProvider).value;
  if (session == null) return const [];
  return ref.read(pulsarClientProvider).userPlaylists(session, accountId);
}

/// A friend's music favourites on Pulsar.
@riverpod
Future<List<PlaylistItem>> friendFavourites(Ref ref, String accountId) async {
  final session = ref.watch(pulsarSessionProvider).value;
  if (session == null) return const [];
  return ref.read(pulsarClientProvider).userFavourites(session, accountId);
}

/// A friend's recent music scrobbles on Pulsar.
@riverpod
Future<List<PulsarScrobble>> friendRecentHistory(
  Ref ref,
  String accountId,
) async {
  final session = ref.watch(pulsarSessionProvider).value;
  if (session == null) return const [];
  return ref.read(pulsarClientProvider).userHistory(session, accountId);
}

/// Resolves the Pulsar catalog id for a track, if the fleet already holds one.
@riverpod
Future<String?> pulsarTrackCatalogId(Ref ref, LibrarySong song) async {
  if (!ref.watch(networkStatusProvider)) return null;
  final sources = ref.watch(librarySourceByIdProvider);
  final session = ref.watch(pulsarSessionProvider).value;
  final key = pulsarTrackKey(song, sources);
  final item = await ref
      .read(pulsarClientProvider)
      .catalogForTrackKey(key, session: session);
  return item?.id;
}

/// Reviews for one Pulsar catalog item, optionally filtered to friends only.
@riverpod
Future<List<PulsarReview>> pulsarReviews(
  Ref ref,
  String catalogId, {
  bool friendsOnly = false,
}) async {
  if (catalogId.isEmpty || !ref.watch(networkStatusProvider)) return const [];
  final session = ref.watch(pulsarSessionProvider).value;
  return ref
      .read(pulsarClientProvider)
      .reviews(catalogId, session: session, friendsOnly: friendsOnly);
}

/// Rating average and count for one Pulsar catalog item.
@riverpod
Future<PulsarReviewStats> pulsarReviewStats(Ref ref, String catalogId) async {
  if (catalogId.isEmpty || !ref.watch(networkStatusProvider)) {
    return const PulsarReviewStats(average: 0, count: 0);
  }
  return ref.read(pulsarClientProvider).reviewStats(catalogId);
}

/// The signed-in account's own review for one Pulsar catalog item, or null.
@riverpod
Future<PulsarReview?> pulsarMyReview(Ref ref, String catalogId) async {
  if (catalogId.isEmpty || !ref.watch(networkStatusProvider)) return null;
  final session = ref.watch(pulsarSessionProvider).value;
  if (session == null) return null;
  return ref.read(pulsarClientProvider).myReview(session, catalogId);
}

/// How far back the taste summary reaches.
enum TasteWindow { all, year, month }

/// Where [window] starts, relative to [now].
///
/// Month and year are calendar shifts, not day counts: the 31st of March is
/// "a month ago" on the 30th of April even though that day does not exist in
/// the target month, so the day is clamped to the month's last. Building the
/// date arithmetically instead rolls March 31 → May 1 and the window quietly
/// stops covering a month.
DateTime? tasteWindowStart(TasteWindow window, DateTime now) =>
    switch (window) {
      TasteWindow.all => null,
      TasteWindow.year => _monthsBefore(now, 12),
      TasteWindow.month => _monthsBefore(now, 1),
    };

DateTime _monthsBefore(DateTime now, int months) {
  final total = now.year * 12 + (now.month - 1) - months;
  final year = total ~/ 12;
  final month = total % 12 + 1;
  final lastDay = DateTime.utc(year, month + 1, 0).day;
  return DateTime.utc(year, month, now.day > lastDay ? lastDay : now.day);
}

/// The account's taste, aggregated by Pulsar over every scrobble the fleet
/// has. Empty-without-session is silence, not an error: the profile page
/// still shows the local listening story when the account is signed out.
@riverpod
Future<PulsarMediaStats?> pulsarTaste(Ref ref, TasteWindow window) async {
  if (!ref.watch(networkStatusProvider)) return null;
  final session = ref.watch(pulsarSessionProvider).value;
  if (session == null) return null;
  final now = DateTime.now().toUtc();
  return ref
      .read(pulsarClientProvider)
      .getStats(session, from: tasteWindowStart(window, now), to: now);
}

/// The account's favourites, as Pulsar holds them: the same heart the device
/// keeps, in the fleet where a second device can read it.
@Riverpod(keepAlive: true)
class PulsarFavourites extends AsyncNotifier<List<PlaylistItem>> {
  @override
  Future<List<PlaylistItem>> build() async {
    if (!ref.watch(networkStatusProvider)) return const [];
    final session = ref.watch(pulsarSessionProvider).value;
    if (session == null) return const [];
    final items = await ref.watch(pulsarClientProvider).favourites(session);
    return deduplicateSolarFavourites(items);
  }

  /// Pushes one decision to the account. Best effort by design: the device's
  /// database is the record, and a fleet that is down must not undo a tap.
  Future<void> set(LibrarySong song, {required bool value}) async {
    if (!ref.read(networkStatusProvider)) return;
    final session = await _validSession();
    if (session == null) return;
    final sources = ref.read(librarySourceByIdProvider);
    final client = ref.read(pulsarClientProvider);
    final key = pulsarTrackKey(song, sources);
    await _tracked(() async {
      if (value) {
        await client.addFavourite(
          session,
          PulsarTrackPayload(
            title: song.title,
            artist: song.artist,
            album: song.album,
            artworkUrl: sources[song.sourceId]
                ?.artworkUri(song.artId)
                ?.toString(),
            durationSeconds: song.duration.inSeconds,
            providerKey: key,
          ),
        );
      } else {
        // Delete every entry that names this recording, not the first one:
        // the account can hold the same song under an old connection-scoped
        // key and the stable one the sync now writes. Leaving the second
        // behind makes the heart come straight back on the next pull.
        final ids = await _catalogIdsFor(
          session,
          providerKey: key,
          title: song.title,
          artist: song.artist,
          duration: song.duration,
        );
        for (final catalogId in ids) {
          await client.removeFavourite(session, catalogId);
        }
        _dropFromState(ids);
      }
      await _reloadWith(session);
    });
  }

  /// Pushes one album or playlist heart to the account.
  ///
  /// The entry's own library key is the provider key, so a second device
  /// reads the same album back and resolves it against its own copy of that
  /// library. A Solink playlist has no library behind it, which is why its
  /// key names [kSolinkSourceId] and its own id.
  Future<void> setCollection(
    CollectionFavourite favourite, {
    required bool value,
  }) async {
    final session = await _validSession();
    if (session == null) return;
    final client = ref.read(pulsarClientProvider);
    final sources = ref.read(librarySourceByIdProvider);
    // The device's row names this device's connection; the wire key names
    // the library every device agrees on.
    final key = pulsarCollectionKeyOf((
      kind: favourite.kind,
      sourceId: fleetCollectionSourceId(favourite.sourceId, sources),
      id: favourite.id,
    ));
    await _tracked(() async {
      if (value) {
        await client.addFavourite(
          session,
          PulsarTrackPayload(
            title: favourite.name,
            artist: favourite.subtitle,
            artworkUrl:
                favourite.artworkUrl ??
                sources[favourite.sourceId]
                    ?.artworkUri(favourite.artId)
                    ?.toString(),
            providerKey: key,
            kind: favourite.kind,
          ),
        );
      } else {
        final ids = await _catalogIdsFor(
          session,
          providerKey: key,
          kind: favourite.kind,
          title: favourite.name,
          artist: favourite.subtitle,
        );
        for (final catalogId in ids) {
          await client.removeFavourite(session, catalogId);
        }
        _dropFromState(ids);
      }
      await _reloadWith(session);
    });
  }

  /// Every catalog id the account spells as this entry.
  ///
  /// A key written by this device answers first. A device that has not
  /// synced since the stable keys shipped may have written the same thing
  /// under its own connection-scoped key, so [title] and [artist] fall back
  /// to the normalized match — the same rule the sync's push uses to skip
  /// what the account already holds. Both can answer at once, which is why
  /// this is a list.
  Future<List<String>> _catalogIdsFor(
    OAuthSession session, {
    required String providerKey,
    FavouriteKind? kind,
    String? title,
    String? artist,
    Duration duration = Duration.zero,
  }) async {
    var items = await _items();
    var ids = _matchCatalogIds(
      items,
      providerKey: providerKey,
      kind: kind,
      title: title,
      artist: artist,
      duration: duration,
    );
    if (ids.isNotEmpty) return ids;
    // The list this device holds may predate the write — a heart just set on
    // another device, or a provider that was never read. Ask the account once
    // before deciding there is nothing to clear.
    try {
      items = await ref.read(pulsarClientProvider).favourites(session);
    } catch (error) {
      // The list is the only way to name what to delete. A failed read must be
      // reported rather than treated as "nothing to remove": the latter was a
      // silent removal that left the heart on the account.
      debugPrint(
        '[Pulsar] Could not re-read favourites before removing: $error',
      );
      rethrow;
    }
    ids = _matchCatalogIds(
      items,
      providerKey: providerKey,
      kind: kind,
      title: title,
      artist: artist,
      duration: duration,
    );
    return ids;
  }

  List<String> _matchCatalogIds(
    List<PlaylistItem> items, {
    required String providerKey,
    FavouriteKind? kind,
    String? title,
    String? artist,
    Duration duration = Duration.zero,
  }) {
    final fingerprint = title == null || title.isEmpty
        ? null
        : solarFavouriteFingerprint(title, artist);
    final trackIdentity = (kind == null && title != null && title.isNotEmpty)
        ? TrackIdentity(title: title, artist: artist, duration: duration)
        : null;
    final ids = <String>{};
    for (final item in items) {
      // A track's heart and an album's heart are separate opinions even when
      // both are called the same thing: only entries of the requested kind
      // may answer this removal.
      if (kind == null ? item.kind.isCollection : item.kind != kind) continue;
      final entry = item.catalogItem;
      final byKey = entry?.providerKey == providerKey;
      final byFingerprint =
          fingerprint != null &&
          entry != null &&
          solarFavouriteFingerprint(entry.title, entry.subtitle) == fingerprint;
      final byRecording =
          trackIdentity != null &&
          entry != null &&
          trackIdentity.couldBeSameRecording(
            TrackIdentity(
              title: entry.title,
              artist: entry.subtitle,
              duration: Duration(seconds: entry.durationSeconds ?? 0),
            ),
          );
      if (!byKey && !byFingerprint && !byRecording) continue;
      // `catalog_id` is the usual handle, but some fleet versions only spell
      // the catalog record's own id. Either deletes the same entry; an empty
      // handle used to make the removal silently do nothing.
      final catalogId = item.catalogId;
      final id = catalogId != null && catalogId.isNotEmpty
          ? catalogId
          : entry?.id;
      if (id != null && id.isNotEmpty) ids.add(id);
    }
    return ids.toList(growable: false);
  }

  Future<List<PlaylistItem>> _items() async {
    final loaded = state.value;
    if (loaded != null) return loaded;
    try {
      return await future;
    } catch (_) {
      return const [];
    }
  }

  /// The session for one write, refreshed when it is about to expire.
  ///
  /// Reading [pulsarSessionProvider]'s value can answer an expired token or
  /// `null` while the sessions are still loading; both made a removal leave
  /// the account untouched with no error to report. A real failure to settle
  /// the session is not swallowed here either: the caller shows it instead of
  /// pretending the write landed.
  Future<OAuthSession?> _validSession() =>
      ref.read(solarpassSessionProvider.notifier).validSession();

  Future<void> _tracked(Future<void> Function() body) => ref
      .read(globalActivityProvider.notifier)
      .track('activitySavingFavourite', body);

  /// Replaces an existing remote favourite entry with [newSong]'s metadata and
  /// provider key, returning the resulting catalog id when available.
  ///
  /// Only invoked on explicit user actions (manual match adjustment or
  /// switching to another version of a favourited track) — never by automatic
  /// local lookups.
  Future<String?> replaceFavourite(
    String oldCatalogId,
    LibrarySong newSong,
  ) async {
    if (!ref.read(networkStatusProvider)) return null;
    final session = await _validSession();
    if (session == null) return null;
    final sources = ref.read(librarySourceByIdProvider);
    final client = ref.read(pulsarClientProvider);
    String? newCatalogId;
    await _tracked(() async {
      final updated = await client.replaceFavourite(
        session,
        oldCatalogId,
        SolarFavouriteResolver.payload(newSong, sources),
      );
      newCatalogId = updated?.catalogId ?? updated?.catalogItem?.id;
      await _reloadWith(session);
    });
    return newCatalogId ?? oldCatalogId;
  }

  /// Returns the remote catalog id matching [song] in the current favourites
  /// list, or null when [song] is not favourited on the account.
  Future<String?> catalogIdForSong(LibrarySong song) async {
    final sources = ref.read(librarySourceByIdProvider);
    final key = pulsarTrackKey(song, sources);
    final items = await _items();
    final ids = _matchCatalogIds(
      items,
      providerKey: key,
      title: song.title,
      artist: song.artist,
      duration: song.duration,
    );
    return ids.firstOrNull;
  }

  /// Takes one recording back out of the fleet's favourites, by the catalog
  /// id the server assigned it.
  Future<void> clear(String catalogId) async {
    final session = await _validSession();
    if (session == null) return;
    await _tracked(() async {
      await ref.read(pulsarClientProvider).removeFavourite(session, catalogId);
      _dropFromState([catalogId]);
      await _reloadWith(session);
    });
  }

  /// Removes [catalogIds] from the current in-memory list immediately after
  /// the server confirms deletion, so the UI updates without waiting for a
  /// follow-up reload.
  void _dropFromState(Iterable<String> catalogIds) {
    final current = state.value;
    if (current == null) return;
    final drop = catalogIds.toSet();
    if (drop.isEmpty) return;
    state = AsyncData([
      for (final item in current)
        if (!drop.contains(item.catalogId) &&
            !drop.contains(item.catalogItem?.id))
          item,
    ]);
  }

  /// Refreshes [state] directly using an already-validated [session], avoiding
  /// a fire-and-forget `invalidateSelf()` that leaves stale data on screen.
  Future<void> _reloadWith(OAuthSession session) async {
    try {
      final items = await ref.read(pulsarClientProvider).favourites(session);
      if (!ref.mounted) return;
      state = AsyncData(deduplicateSolarFavourites(items));
    } catch (error) {
      debugPrint(
        '[Pulsar] Could not refresh favourites after mutation: $error',
      );
    }
  }

  /// Re-reads the account's list.
  Future<void> refresh() async {
    state = const AsyncLoading();
    state = await AsyncValue.guard(() async {
      final session = ref.read(pulsarSessionProvider).value;
      if (session == null) return const <PlaylistItem>[];
      final items = await ref.read(pulsarClientProvider).favourites(session);
      return deduplicateSolarFavourites(items);
    });
  }
}

/// The account's favourite recordings, as the stable keys every Solar write
/// spells a track with. One key set is what the heart reads, so the question
/// costs no request per redraw.
@Riverpod(keepAlive: true)
Future<Set<String>> solarFavouriteKeys(Ref ref) async {
  final session = ref.watch(pulsarSessionProvider).value;
  if (session == null) return const {};
  final favourites = await ref.watch(pulsarFavouritesProvider.future);
  return {
    // A collection's key lives in its own namespace, but filtering here keeps
    // the set's name honest: these are the recordings, and only those.
    for (final item in favourites)
      if (!item.kind.isCollection) ?item.catalogItem?.providerKey,
  };
}

/// The account's favourite recordings, as normalized artist+title
/// fingerprints.
///
/// A key only matches when the writing device scoped the recording the way
/// this one does. Devices that wrote under an older connection-scoped key —
/// or a library whose items this device has never linked — are still the
/// same song, and the fingerprint is what says so. The heart checks both.
@Riverpod(keepAlive: true)
Future<Set<String>> solarFavouriteFingerprints(Ref ref) async {
  final session = ref.watch(pulsarSessionProvider).value;
  if (session == null) return const {};
  final favourites = await ref.watch(pulsarFavouritesProvider.future);
  return {
    // Recordings only: an album whose title and artist happen to match a
    // song is not that song's heart, and letting it in filled the track's
    // heart (and made an unfavourite try to delete the album).
    for (final item in favourites)
      if (!item.kind.isCollection)
        if (item.catalogItem case final track?)
          solarFavouriteFingerprint(track.title, track.subtitle),
  };
}

/// Whether the account holds [song] as a favourite.
///
/// Solar Network is the record when this device is signed in: a heart set on
/// any device, or imported from another provider, is the answer every surface
/// draws. Signed out there is no account to ask, so the device's own record
/// answers instead of the heart going blank.
@riverpod
Future<bool> solarFavouriteState(Ref ref, LibrarySong song) async {
  final session = ref.watch(pulsarSessionProvider).value;
  if (session == null) {
    return await ref.watch(favouriteStateProvider(song).future);
  }
  final sources = ref.watch(librarySourceByIdProvider);
  final keys = await ref.watch(solarFavouriteKeysProvider.future);
  if (keys.contains(pulsarTrackKey(song, sources))) return true;
  // The account may hold the recording under a key another device scoped
  // differently; the normalized title+artist match is the answer then.
  final fingerprints = await ref.watch(
    solarFavouriteFingerprintsProvider.future,
  );
  if (fingerprints.contains(
    solarFavouriteFingerprint(song.title, song.artist),
  )) {
    return true;
  }
  // Cross-provider fallback: the same recording may be stored under another
  // service's romanized or multi-artist spelling (e.g. Apple Music vs NetEase).
  final favourites = await ref.watch(pulsarFavouritesProvider.future);
  final identity = TrackIdentity.of(song);
  for (final item in favourites) {
    if (item.kind.isCollection) continue;
    final track = item.catalogItem;
    if (track == null) continue;
    if (identity.couldBeSameRecording(
      TrackIdentity(
        title: track.title,
        artist: track.subtitle,
        duration: Duration(seconds: track.durationSeconds ?? 0),
      ),
    )) {
      return true;
    }
  }
  return false;
}

/// The account's favourites, resolved to the copies this device can play.
///
/// Index-aligned with [pulsarFavouritesProvider]: null where no connected
/// library holds the recording. Dropping the entry instead would shift every
/// row after it onto the wrong track, and the account's order is the truth.
///
/// The list is published as soon as the local lookups answer. The wide search
/// for entries no link or known track could name runs afterwards, one at a
/// time, and updates the list as each answer arrives: a page that waited for
/// every search before drawing its first playable row made a long favourites
/// list look empty until the user had scrolled through it.
@Riverpod(keepAlive: true)
class SolarFavouriteSongs extends _$SolarFavouriteSongs {
  /// Monotonic counter so a superseded background search never writes over a
  /// newer build's resolved list.
  int _generation = 0;

  /// Process-lifetime cache of verified resolutions by catalog id, invalidated
  /// only when the set of connected sources changes.
  final Map<String, LibrarySong> _resolvedCache = {};
  String _cachedSourcesKey = '';

  /// Returns the cached playable song for [catalogId], if already resolved.
  LibrarySong? cachedSong(String? catalogId) =>
      catalogId == null ? null : _resolvedCache[catalogId];

  Map<String, LibrarySong> _readOverrides() {
    try {
      final prefs = ref.read(sharedPreferencesProvider);
      return readSolarFavouriteMatchOverrides(prefs);
    } catch (_) {
      return const {};
    }
  }

  /// Whether [catalogId] currently uses a user-chosen manual match override.
  bool hasManualMatch(String catalogId) =>
      _readOverrides().containsKey(catalogId);

  /// Pins [catalogId] to [song], updates local favourite links, and (when
  /// [uploadToRemote] is true) uploads the new metadata to overwrite the remote
  /// Solink favourite record.
  Future<void> setManualMatch(
    String catalogId,
    LibrarySong song, {
    LibrarySong? previousSong,
    bool uploadToRemote = true,
  }) async {
    final catalog = ref.read(libraryCatalogProvider);
    if (catalog != null) {
      final newTrackId = await catalog.adopt(song).catchError((Object _) => 0);
      if (newTrackId != 0) {
        await catalog.setFavourite(song, value: true).catchError((Object _) {});
        if (previousSong != null &&
            (previousSong.sourceId != song.sourceId ||
                previousSong.id != song.id)) {
          final oldTrackId = await catalog
              .trackIdOf(previousSong)
              .catchError((Object _) => 0);
          if (oldTrackId != 0 && oldTrackId != newTrackId) {
            await catalog
                .setFavourite(previousSong, value: false)
                .catchError((Object _) {});
          }
        }
      }
    }

    var effectiveCatalogId = catalogId;
    if (uploadToRemote) {
      try {
        final replacedId = await ref
            .read(pulsarFavouritesProvider.notifier)
            .replaceFavourite(catalogId, song);
        if (replacedId != null && replacedId.isNotEmpty) {
          effectiveCatalogId = replacedId;
        }
      } catch (error) {
        debugPrint('[Solar] Could not upload manual favourite update: $error');
      }
    }

    try {
      final prefs = ref.read(sharedPreferencesProvider);
      final overrides = Map<String, LibrarySong>.of(
        readSolarFavouriteMatchOverrides(prefs),
      );
      if (effectiveCatalogId != catalogId) {
        overrides.remove(catalogId);
      }
      overrides[effectiveCatalogId] = song;
      await writeSolarFavouriteMatchOverrides(prefs, overrides);
    } catch (_) {}

    if (effectiveCatalogId != catalogId) {
      _resolvedCache.remove(catalogId);
    }
    _resolvedCache[effectiveCatalogId] = song;
    final items = ref.read(pulsarFavouritesProvider).value;
    final current = state.value;
    if (items != null && current != null && items.length == current.length) {
      final next = [...current];
      var changed = false;
      for (var i = 0; i < items.length; i++) {
        if (items[i].catalogId == effectiveCatalogId ||
            items[i].catalogId == catalogId) {
          next[i] = song;
          changed = true;
        }
      }
      if (changed && ref.mounted) {
        state = AsyncData(next);
        return;
      }
    }
    ref.invalidateSelf();
  }

  /// Removes any manual match override for [catalogId] and re-resolves it.
  Future<void> clearManualMatch(String catalogId) async {
    try {
      final prefs = ref.read(sharedPreferencesProvider);
      final overrides = Map<String, LibrarySong>.of(
        readSolarFavouriteMatchOverrides(prefs),
      );
      if (overrides.remove(catalogId) != null) {
        await writeSolarFavouriteMatchOverrides(prefs, overrides);
      }
    } catch (_) {}
    _resolvedCache.remove(catalogId);
    ref.invalidateSelf();
  }

  @override
  Future<List<LibrarySong?>> build() async {
    final generation = ++_generation;
    final items = await ref.watch(pulsarFavouritesProvider.future);
    final resolver = ref.watch(solarFavouriteResolverProvider);
    Set<String> connectedIds = const {};
    String sourcesKey = '';
    try {
      connectedIds = ref.watch(
        librarySourceByIdProvider.select((sources) => sources.keys.toSet()),
      );
      final sortedIds = connectedIds.toList()..sort();
      sourcesKey = sortedIds.join('\u0000');
    } catch (_) {
      // Minimal test containers may override the resolver without wiring
      // SharedPreferences / SourceStore.
    }
    if (sourcesKey != _cachedSourcesKey) {
      _resolvedCache.clear();
      _cachedSourcesKey = sourcesKey;
    }

    final overrides = _readOverrides();
    final songs = await Future.wait([
      for (final item in items)
        _resolveLocal(resolver, item, overrides, connectedIds),
    ]);
    // A timer, not a microtask: the value this build returns has to be
    // published before a search may write over it.
    Timer.run(() {
      if (!ref.mounted || generation != _generation) return;
      unawaited(_searchMissing(generation, items, songs));
    });
    return songs;
  }

  Future<LibrarySong?> _resolveLocal(
    SolarFavouriteResolver resolver,
    PlaylistItem item,
    Map<String, LibrarySong> overrides,
    Set<String> connectedIds,
  ) async {
    final track = item.catalogItem;
    // An album or a playlist is not a recording: there is nothing to resolve,
    // and asking for one as a track would put an unrelated song on its row.
    // The null keeps the list index-aligned with the account's order.
    if (track == null || item.kind.isCollection) return null;
    final catalogId = item.catalogId;
    if (catalogId != null) {
      final manual = overrides[catalogId];
      if (manual != null &&
          (connectedIds.isEmpty || connectedIds.contains(manual.sourceId))) {
        _resolvedCache[catalogId] = manual;
        return manual;
      }
      final cached = _resolvedCache[catalogId];
      if (cached != null) return cached;
    }
    final song = await resolver.resolve(track);
    if (song != null && catalogId != null) {
      _resolvedCache[catalogId] = song;
    }
    return song;
  }

  /// Fills in the entries no link or known track could name.
  ///
  /// Only as many searches as the budget allows, and updates are batched so a
  /// long list does not rebuild and flash on every single search response.
  Future<void> _searchMissing(
    int generation,
    List<PlaylistItem> items,
    List<LibrarySong?> songs,
  ) async {
    const batchSize = 6;
    var searches = 0;
    var pendingChanges = 0;
    for (var i = 0; i < items.length; i++) {
      if (!ref.mounted || generation != _generation) return;
      if (searches >= solarFavouriteSearchBudget) break;
      final item = items[i];
      final track = item.catalogItem;
      if (track == null || item.kind.isCollection || songs[i] != null) {
        continue;
      }
      final song = await ref.read(solarFavouriteResolverProvider).search(track);
      searches++;
      if (!ref.mounted || generation != _generation) return;
      if (song == null) continue;
      songs[i] = song;
      if (item.catalogId case final catalogId?) {
        _resolvedCache[catalogId] = song;
      }
      pendingChanges++;
      if (pendingChanges >= batchSize) {
        state = AsyncData([...songs]);
        pendingChanges = 0;
      }
    }
    if (pendingChanges > 0 && ref.mounted && generation == _generation) {
      state = AsyncData([...songs]);
    }
  }
}

/// The fleet-side library scope for a collection favourite's key.
///
/// A heart on an album names the library it lives in. The writer spelled
/// that scope in its own id, which only resolves where that connection
/// exists — so every connected source whose stable identity matches the
/// scope answers for it, and the reading device keeps a row it can open
/// with its own copy of that library. No connected source matches (a Solink
/// playlist, a library since removed): the scope stands as written.
String resolveCollectionSourceId(
  CollectionFavouriteKey key,
  Map<String, LibrarySource> sources,
) {
  for (final entry in sources.entries) {
    if (libraryIdentityKey(entry.value.config) == key.sourceId) {
      return entry.key;
    }
  }
  return key.sourceId;
}

/// The fleet-side spelling of a collection heart's scope: the library's
/// stable identity where a connected source answers for it, the id as
/// written otherwise.
///
/// The device records the heart under [CollectionFavourite.sourceId], which
/// is this device's connection id, so the page it opens is the local copy.
/// The key every device must agree on is the identity, and that is what goes
/// on the wire.
String fleetCollectionSourceId(
  String sourceId,
  Map<String, LibrarySource> sources,
) {
  final source = sources[sourceId];
  return source == null ? sourceId : libraryIdentityKey(source.config);
}

/// The account's favourite albums, artists and playlists, newest decision first.
///
/// The same list [pulsarFavouritesProvider] holds, narrowed to the entries
/// whose kind is a collection: one read is the truth for every heart in the
/// app, and which of them a page shows is a filter, not a second request.
/// Each key is rewritten to the connected source that answers for its
/// library, so the heart is drawn and the page opens against this device's
/// own copy.
@Riverpod(keepAlive: true)
Future<List<CollectionFavourite>> solarCollectionFavourites(Ref ref) async {
  final items = await ref.watch(pulsarFavouritesProvider.future);
  final sources = ref.watch(librarySourceByIdProvider);
  return [
    for (final item in items)
      if (item.kind.isCollection)
        if (item.catalogItem case final track?)
          if (parsePulsarCollectionKey(track.providerKey) case final key?)
            CollectionFavourite(
              kind: key.kind,
              sourceId: resolveCollectionSourceId(key, sources),
              id: key.id,
              name: track.title,
              subtitle: track.subtitle,
              artworkUrl: track.artworkUrl,
              // The account is the record, so its decision time is the one
              // every device keeps rather than the moment of this read.
              decidedAt: item.decidedAt ?? DateTime.now(),
            ),
  ];
}

/// Whether this album, artist or playlist is a favourite.
///
/// The account is the record when signed in, exactly as it is for a track: a
/// heart set on another device is what every surface draws. Signed out the
/// device's own row answers, so the heart still works with no account.
@riverpod
Future<bool> collectionFavouriteState(
  Ref ref,
  CollectionFavouriteKey key,
) async {
  final session = ref.watch(pulsarSessionProvider).value;
  if (session == null) {
    return await ref.watch(deviceCollectionFavouriteStateProvider(key).future);
  }
  final favourites = await ref.watch(solarCollectionFavouritesProvider.future);
  return favourites.any(
    (favourite) =>
        favourite.kind == key.kind &&
        favourite.sourceId == key.sourceId &&
        favourite.id == key.id,
  );
}

/// The device's own heart for one album or playlist.
@riverpod
Future<bool> deviceCollectionFavouriteState(
  Ref ref,
  CollectionFavouriteKey key,
) async =>
    await ref.watch(libraryCatalogProvider)?.collectionFavouriteOf(key) ??
    false;

/// What the fleet knows about one artist, as the artist page draws it.
///
/// Matched by name, in the artist's own domain (`music`): Pulsar's creators
/// are per-domain, and the fleet has no id the device's libraries share. A
/// miss is silence, not an error — the page is built from the device's own
/// libraries first, and the fleet section only ever adds.
class PulsarArtistMetadata {
  const PulsarArtistMetadata({required this.creator, required this.catalog});

  final PulsarCreator creator;

  /// Every catalog item the fleet credits to them, newest first as the server
  /// returns them. Mixed by design: the fleet's own resolved entities sit in
  /// the same list as the tracks devices pushed, and the reader picks.
  final List<CatalogItem> catalog;
}

/// The fleet's view of [name]. Null when signed out, when nothing matches,
/// or when the fleet is unreachable — each a reason the section stays quiet,
/// never a failure of the page.
@riverpod
Future<PulsarArtistMetadata?> pulsarArtistMetadata(Ref ref, String name) async {
  final session = ref.watch(pulsarSessionProvider).value;
  if (session == null || name.trim().isEmpty) return null;
  final client = ref.watch(pulsarClientProvider);

  final creators = await client.creators(
    query: name,
    domain: 'music',
    session: session,
  );
  // The list is alphabetical; an exact, case-insensitive name match is the
  // one this page means — a prefix hit for a different artist is not.
  final creator = creators
      .where((candidate) => candidate.name.toLowerCase() == name.toLowerCase())
      .firstOrNull;
  if (creator == null) return null;

  final catalog = await client.creatorCatalog(
    creator.id,
    domain: 'music',
    session: session,
  );

  return PulsarArtistMetadata(creator: creator, catalog: catalog);
}

/// Apple Music Catalog metadata client, wired with the best available
/// Developer Token (connected Apple Music source, compile-time token, Pulsar
/// cloud-minted token, or native MusicKit) and falling back to the public
/// iTunes Search API when unauthenticated.
@Riverpod(keepAlive: true)
AppleCatalogMetadataClient appleCatalogMetadata(Ref ref) {
  final database = ref.watch(libraryDatabaseProvider);
  return AppleCatalogMetadataClient(
    cache: database == null ? null : AppleMetadataCache(database),
    developerTokenProvider: () async {
      for (final source in ref.read(librarySourcesProvider)) {
        if (source is AppleMusicSource) {
          final token = source.config.auth['developerToken'];
          if (token != null && token.isNotEmpty) return token;
        }
      }
      if (kAppleMusicDeveloperToken.isNotEmpty) {
        return kAppleMusicDeveloperToken;
      }
      final cloud = AppleMusicAdapter.cloudDeveloperTokenProvider;
      if (cloud != null) {
        try {
          final minted = await cloud();
          if (minted != null && minted.isNotEmpty) return minted;
        } catch (_) {}
      }
      if (AppleMusicSource.isSupported) {
        try {
          final native = await MusicKitClient().developerToken();
          if (native.isNotEmpty) return native;
        } catch (_) {}
      }
      return null;
    },
    storefrontProvider: () async {
      for (final source in ref.read(librarySourcesProvider)) {
        if (source is AppleMusicSource) {
          try {
            return await source.storefront();
          } catch (_) {}
        }
      }
      return _deviceStorefrontFallback();
    },
  );
}

/// The device region's catalogue when no Apple Music account supplies one.
/// Apple's `us` default hides regional releases for non-US listeners.
String _deviceStorefrontFallback() {
  try {
    final country = ui.PlatformDispatcher.instance.locale.countryCode
        ?.trim()
        .toLowerCase();
    if (country != null && country.isNotEmpty) return country;
  } catch (_) {}
  return 'us';
}

/// Entities already submitted to Pulsar during this app process, so repeated
/// page opens never re-POST the same catalog metadata.
final Set<String> _submittedMetadataKeys = {};

/// Submits Apple Music-resolved metadata to Pulsar (fire-and-forget) when the
/// user is signed in, so web preview pages (`/m/:id`) and other devices get
/// artwork and metadata. Also proposes missing fields on an existing Pulsar
/// entity record when [pulsar] carries a catalog id.
void _submitEnrichedMetadataToPulsar(
  Ref ref, {
  required PulsarEntityMetadata apple,
  PulsarEntityMetadata? pulsar,
}) {
  final session = ref.read(pulsarSessionProvider).value;
  if (session == null) return;
  final key =
      apple.urn ??
      '${apple.title.trim().toLowerCase()}|${apple.subtitle?.trim().toLowerCase() ?? ''}';
  if (key.isEmpty || !_submittedMetadataKeys.add(key)) return;

  final client = ref.read(pulsarClientProvider);
  unawaited(() async {
    try {
      await client.submitCatalogMetadata(session, apple);
      final catalogId = pulsar?.id;
      if (catalogId != null && catalogId.isNotEmpty) {
        if ((pulsar?.artworkUrl == null || pulsar!.artworkUrl!.isEmpty) &&
            apple.artworkUrl != null &&
            apple.artworkUrl!.isNotEmpty) {
          await client.suggestMetadata(
            session,
            catalogId: catalogId,
            field: 'artwork_url',
            value: apple.artworkUrl!,
          );
        }
        if ((pulsar?.releaseDate == null || pulsar!.releaseDate!.isEmpty) &&
            apple.releaseDate != null &&
            apple.releaseDate!.isNotEmpty) {
          await client.suggestMetadata(
            session,
            catalogId: catalogId,
            field: 'release_date',
            value: apple.releaseDate!,
          );
        }
        if ((pulsar?.genres.isEmpty ?? true) && apple.genres.isNotEmpty) {
          await client.suggestMetadata(
            session,
            catalogId: catalogId,
            field: 'genre',
            value: apple.genres.first,
          );
        }
      }
    } catch (error) {
      debugPrint('[Pulsar] Metadata submission failed for $key: $error');
    }
  }());
}

/// The resolved record for one artist, as the artist page and library cards
/// read it: Apple Music Catalog first (portraits, genres, editorial notes,
/// discography), merged with Pulsar's MusicBrainz record (biography, origin,
/// lifespan, Wikipedia links) as fallback and enrichment.
///
/// Any Apple Music metadata resolved here is also submitted to Pulsar for web
/// previewing when signed in.
@riverpod
Future<PulsarEntityMetadata?> pulsarArtistProfile(
  Ref ref,
  String name, {
  String? language,
  String? catalogId,
}) async {
  final trimmed = name.trim();
  if (trimmed.isEmpty) return null;
  if (!ref.watch(networkStatusProvider)) return null;
  final appleClient = ref.watch(appleCatalogMetadataProvider);
  final pulsarClient = ref.watch(pulsarClientProvider);
  final session = ref.read(pulsarSessionProvider).value;

  final results = await Future.wait<PulsarEntityMetadata?>([
    appleClient
        .fetchArtist(name: trimmed, catalogId: catalogId, language: language)
        .catchError((Object _) => null),
    pulsarClient
        .artistMetadata(trimmed, language: language, session: session)
        .then<PulsarEntityMetadata?>((value) => value)
        .catchError((Object _) => null),
  ]);

  final apple = results[0];
  final pulsar = results[1];

  if (apple != null) {
    _submitEnrichedMetadataToPulsar(ref, apple: apple, pulsar: pulsar);
    return pulsar == null ? apple : apple.mergeWith(pulsar);
  }
  return pulsar;
}

/// The resolved record for one album, asked by title and artist: Apple Music
/// Catalog first, merged with Pulsar's MusicBrainz record as fallback and
/// enrichment.
@riverpod
Future<PulsarEntityMetadata?> pulsarAlbumProfile(
  Ref ref, {
  required String title,
  String? artist,
  String? language,
  String? catalogId,
}) async {
  final trimmed = title.trim();
  if (trimmed.isEmpty) return null;
  if (!ref.watch(networkStatusProvider)) return null;
  final appleClient = ref.watch(appleCatalogMetadataProvider);
  final pulsarClient = ref.watch(pulsarClientProvider);
  final session = ref.read(pulsarSessionProvider).value;

  final results = await Future.wait<PulsarEntityMetadata?>([
    appleClient
        .fetchAlbum(
          title: trimmed,
          artist: artist,
          catalogId: catalogId,
          language: language,
        )
        .catchError((Object _) => null),
    pulsarClient
        .albumMetadata(
          title: trimmed,
          artist: artist,
          language: language,
          session: session,
        )
        .then<PulsarEntityMetadata?>((value) => value)
        .catchError((Object _) => null),
  ]);

  final apple = results[0];
  final pulsar = results[1];

  if (apple != null) {
    _submitEnrichedMetadataToPulsar(ref, apple: apple, pulsar: pulsar);
    return pulsar == null ? apple : apple.mergeWith(pulsar);
  }
  return pulsar;
}

/// Fallback portrait URL for a library artist card that has no `artId` from
/// its own source (Apple Music -> Pulsar/MusicBrainz).
@riverpod
Future<String?> artistFallbackArtwork(Ref ref, String name) async {
  final meta = await ref.watch(pulsarArtistProfileProvider(name).future);
  final url = meta?.artworkUrl ?? meta?.imageUrl;
  return (url != null && url.isNotEmpty) ? url : null;
}

/// Fallback cover URL for a library album card that has no `artId` from its
/// own source (Apple Music -> Pulsar/MusicBrainz).
@riverpod
Future<String?> albumFallbackArtwork(
  Ref ref, {
  required String title,
  String? artist,
}) async {
  final meta = await ref.watch(
    pulsarAlbumProfileProvider(title: title, artist: artist).future,
  );
  final url = meta?.artworkUrl ?? meta?.imageUrl;
  return (url != null && url.isNotEmpty) ? url : null;
}

/// Fallback cover URL for a track row (such as Pulsar's Taste top tracks)
/// when the aggregated scrobble row carried no `artwork_url`.
@riverpod
Future<String?> trackFallbackArtwork(
  Ref ref, {
  required String title,
  String? artist,
}) async {
  final trimmed = title.trim();
  if (trimmed.isEmpty) return null;
  if (!ref.watch(networkStatusProvider)) return null;
  try {
    return await ref
        .watch(appleCatalogMetadataProvider)
        .fetchTrackArtwork(title: trimmed, artist: artist);
  } catch (_) {
    return null;
  }
}
