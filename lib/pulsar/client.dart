/// The Pulsar HTTP client, over the same Dio conventions as
/// [SolarpassClient] and the library sync client.
///
/// Blade maps `/pulsar/*` to Pulsar's `/api/*`, so every path here names the
/// gateway prefix and never the service's own. Lists come back as bare
/// arrays with the total in the `X-Total` header.
library;

import 'package:dio/dio.dart';

import '../core/identity.dart';
import '../library/models.dart';
import '../library/source_identity.dart';
import '../library/source.dart';
import '../solarpass/models.dart';
import 'metadata.dart';
import 'lyrics.dart';
import 'models.dart';

/// The stable identity GroovyBox sends for one track, scoped to its source.
///
/// A [LibrarySong.id] is only unique inside the library it came from; two
/// servers can hand out the same number. Every catalog write the fleet sees
/// — share links, playlist items, favourites, scrobbles — uses this as
/// `provider_key`, so the same recording dedupes to one entry and two
/// different ones never merge.
///
/// The scope is [libraryIdentityKey], not the connection's own
/// [SourceConfig.id]: that is minted per device, and two devices holding
/// the same library would otherwise file one song under two keys. The
/// [sources] map is what the caller already holds; a song whose library is
/// not in it (a queue row from a since-removed server) keeps its own
/// `sourceId`, the key that device alone can resolve.
String pulsarTrackKey(LibrarySong song, Map<String, LibrarySource> sources) =>
    '${resolvePulsarSourceId(song.sourceId, sources)}:${song.id}';

/// The fleet-side scope for the library [sourceId] names: its stable
/// identity when a connected source answers for it, the raw id otherwise.
String resolvePulsarSourceId(
  String sourceId,
  Map<String, LibrarySource> sources,
) {
  final source = sources[sourceId];
  return source == null ? sourceId : libraryIdentityKey(source.config);
}

/// The same stable identity for an album or a playlist.
///
/// `album:<library>:<id>`, each part percent-encoded: a library identity and
/// an item id may both contain a colon (a plugin's, a server's key), and a
/// key that cannot be split back apart would lose the page a favourite
/// opens. The kind is part of it because the id spaces are separate — one
/// service's album id and another's playlist id could coincide. A Solink
/// playlist names [kSolinkSourceId], since no library stands behind it.
String pulsarCollectionKeyOf(CollectionFavouriteKey key) =>
    '${key.kind.value}:${Uri.encodeComponent(key.sourceId)}:'
    '${Uri.encodeComponent(key.id)}';

/// [pulsarCollectionKeyOf] over a whole favourite.
String pulsarCollectionKey(CollectionFavourite favourite) =>
    pulsarCollectionKeyOf(favourite.key);

/// The inverse of [pulsarCollectionKeyOf], or null for a key that is not one:
/// a track's, or an id the fleet itself invented.
CollectionFavouriteKey? parsePulsarCollectionKey(String? key) {
  if (key == null || key.isEmpty) return null;
  final parts = key.split(':');
  if (parts.length != 3) return null;
  final kind = FavouriteKind.values
      .where((candidate) => candidate.value == parts[0])
      .firstOrNull;
  if (kind == null || !kind.isCollection) return null;
  try {
    return (
      kind: kind,
      sourceId: Uri.decodeComponent(parts[1]),
      id: Uri.decodeComponent(parts[2]),
    );
  } on ArgumentError {
    // A key written by hand without escaping is still readable as it stands;
    // taking it literally loses nothing that the row did not already lose.
    return (kind: kind, sourceId: parts[1], id: parts[2]);
  }
}

class PulsarClient {
  PulsarClient({required this.dio, required String baseUrl})
    : _basePath = '${baseUrl.replaceAll(RegExp(r'/+$'), '')}/pulsar',
      _siteBase = baseUrl.replaceAll(RegExp(r'/+$'), ''),
      // The share now handled by the FlaotLand
      _shareBase = "https://solian.app/share";

  final Dio dio;
  final String _basePath;

  /// The API root everything but the share page hangs off — Pulsar's routes
  /// and the Stargate endpoints this client reads.
  final String _siteBase;

  /// The public site the share page lives on, derived by [_shareBaseOf]:
  /// `mu.solian.app` where the API says `api.solian.app`. Blade routes
  /// `/m/:id` straight through to Pulsar with no auth.
  final String _shareBase;

  Map<String, String> _headers(OAuthSession session) => {
    'Accept': 'application/json',
    'Content-Type': 'application/json',
    'User-Agent': appUserAgent,
    'Authorization': '${session.tokenType} ${session.accessToken}',
  };

  // ── Playlists (Pulsar collections, kind playlist) ──────────────────────

  /// The signed-in account's playlists. The response is a bare array; the
  /// count travels in `X-Total` and is not needed, the array is the truth.
  Future<List<PulsarPlaylist>> listPlaylists(OAuthSession session) async {
    final data = await _send<List<dynamic>>(
      () => dio.get<List<dynamic>>(
        '$_basePath/collections',
        queryParameters: {'domain': 'music', 'kind': 'playlist'},
        options: Options(headers: _headers(session)),
      ),
    );
    return [
      for (final entry in data ?? const [])
        if (entry is Map<String, dynamic>) PulsarPlaylist.fromJson(entry),
    ];
  }

  /// One playlist with its items, position order. Private playlists are
  /// gated to the owner, so the session must be the owner's for those.
  Future<PulsarPlaylist> getPlaylist(OAuthSession session, String id) async {
    final data = await _send<Map<String, dynamic>>(
      () => dio.get<Map<String, dynamic>>(
        '$_basePath/collections/$id',
        options: Options(headers: _headers(session)),
      ),
    );
    return PulsarPlaylist.fromJson(data ?? const {});
  }

  /// Creates a playlist and returns it with its server id.
  Future<PulsarPlaylist> createPlaylist(
    OAuthSession session, {
    required String name,
    bool isPublic = true,
    String? description,
  }) async {
    final data = await _send<Map<String, dynamic>>(
      () => dio.post<Map<String, dynamic>>(
        '$_basePath/collections',
        data: {
          'domain': 'music',
          'kind': 'playlist',
          'name': name,
          'description': ?description,
          'is_public': isPublic,
        },
        options: Options(headers: _headers(session)),
      ),
    );
    return PulsarPlaylist.fromJson(data ?? const {});
  }

  /// Renames a playlist. The server answers with the updated collection.
  Future<PulsarPlaylist> renamePlaylist(
    OAuthSession session,
    String id, {
    required String name,
  }) async {
    final data = await _send<Map<String, dynamic>>(
      () => dio.put<Map<String, dynamic>>(
        '$_basePath/collections/$id',
        data: {'name': name},
        options: Options(headers: _headers(session)),
      ),
    );
    return PulsarPlaylist.fromJson(data ?? const {});
  }

  /// Deletes a playlist. The server answers 204.
  Future<void> deletePlaylist(OAuthSession session, String id) async {
    await _send<Object?>(
      () => dio.delete<Object?>(
        '$_basePath/collections/$id',
        options: Options(headers: _headers(session)),
      ),
    );
  }

  /// Adds one track to a playlist. The inline title/subtitle/artwork payload
  /// makes the server find-or-create the catalog item, deduped on
  /// provider + provider_key, so the same track never duplicates.
  Future<void> addTrack(
    OAuthSession session, {
    required String playlistId,
    required String title,
    String? artist,
    String? artworkUrl,
    int? durationSeconds,
    String? trackKey,
  }) async {
    await _send<Map<String, dynamic>>(
      () => dio.post<Map<String, dynamic>>(
        '$_basePath/collections/$playlistId/items',
        data: {
          'domain': 'music',
          'provider': pulsarProviderKey,
          'provider_key': ?trackKey,
          'title': title,
          if (artist != null && artist.isNotEmpty) 'subtitle': artist,
          if (artworkUrl != null && artworkUrl.isNotEmpty)
            'artwork_url': artworkUrl,
          'duration_seconds': ?durationSeconds,
        },
        options: Options(headers: _headers(session)),
      ),
    );
  }

  /// Removes one item from a playlist.
  Future<void> removeTrack(
    OAuthSession session, {
    required String playlistId,
    required String itemId,
  }) async {
    await _send<Object?>(
      () => dio.delete<Object?>(
        '$_basePath/collections/$playlistId/items/$itemId',
        options: Options(headers: _headers(session)),
      ),
    );
  }

  /// Makes the playlist hold exactly [tracks], in order: the upload a user
  /// runs to push a device or server playlist into Pulsar, and the re-sync
  /// that runs again later. Tracks the playlist no longer names are removed
  /// server-side, so this is safe to repeat with the same list.
  Future<int> replacePlaylistTracks(
    OAuthSession session, {
    required String playlistId,
    required List<PulsarTrackPayload> tracks,
  }) async {
    final data = await _send<Map<String, dynamic>>(
      () => dio.put<Map<String, dynamic>>(
        '$_basePath/collections/$playlistId/items',
        data: {
          'items': [for (final track in tracks) track.toJson()],
        },
        options: Options(headers: _headers(session)),
      ),
    );
    return (data?['count'] as num?)?.toInt() ?? tracks.length;
  }

  /// The account's favourite tracks, newest first. One entry per recording.
  Future<List<PlaylistItem>> favourites(OAuthSession session) async {
    final data = await _send<Map<String, dynamic>>(
      () => dio.get<Map<String, dynamic>>(
        '$_basePath/collections/favourites',
        queryParameters: {'domain': 'music'},
        options: Options(headers: _headers(session)),
      ),
    );
    return [
      for (final entry in (data?['items'] as List?) ?? const [])
        if (entry is Map<String, dynamic>) PlaylistItem.fromJson(entry),
    ];
  }

  /// Marks one track a favourite. Idempotent, so a sync can re-send it.
  Future<void> addFavourite(
    OAuthSession session,
    PulsarTrackPayload track,
  ) async {
    await _send<Map<String, dynamic>>(
      () => dio.put<Map<String, dynamic>>(
        '$_basePath/collections/favourites',
        data: track.toJson(),
        options: Options(headers: _headers(session)),
      ),
    );
  }

  /// Overwrites an existing favourite's catalog record and metadata in place.
  /// Falls back to remove + add on older servers that do not expose
  /// `PUT /collections/favourites/:catalogId`.
  Future<PlaylistItem?> replaceFavourite(
    OAuthSession session,
    String oldCatalogId,
    PulsarTrackPayload track,
  ) async {
    try {
      final data = await _send<Map<String, dynamic>>(
        () => dio.put<Map<String, dynamic>>(
          '$_basePath/collections/favourites/$oldCatalogId',
          data: track.toJson(),
          options: Options(headers: _headers(session)),
        ),
      );
      if (data != null) return PlaylistItem.fromJson(data);
      return null;
    } on PulsarException catch (error) {
      if (error.statusCode != 404 && error.statusCode != 405) rethrow;
      await removeFavourite(session, oldCatalogId);
      await addFavourite(session, track);
      return null;
    }
  }

  /// Clears one track's favourite.
  Future<void> removeFavourite(OAuthSession session, String catalogId) async {
    await _send<Object?>(
      () => dio.delete<Object?>(
        '$_basePath/collections/favourites/$catalogId',
        options: Options(headers: _headers(session)),
      ),
    );
  }

  // ── Friends' listening ─────────────────────────────────────────────────

  /// The account's friends and their live listening presence.
  ///
  /// Reads the friend roster from Stargate (`/stargate/friends/overview`,
  /// falling back to `/api/friends/overview` for direct deployments) and
  /// overlays live Pulsar presence from `/pulsar/presence/friends/activities`.
  Future<List<FriendListening>> friendsListening(OAuthSession session) async {
    List<dynamic>? data;
    for (final path in [
      '/stargate/friends/overview',
      '/api/friends/overview',
    ]) {
      try {
        data = await _send<List<dynamic>>(
          () => dio.get<List<dynamic>>(
            '$_siteBase$path',
            queryParameters: {'includeOffline': true},
            options: Options(headers: _headers(session)),
          ),
        );
        break;
      } on PulsarException catch (error) {
        if (error.statusCode != 404 || path == '/api/friends/overview') rethrow;
      }
    }

    final friends = [
      for (final entry in data ?? const [])
        if (entry is Map<String, dynamic>)
          FriendListening.fromJson(entry, baseUrl: _siteBase),
    ];
    if (friends.isEmpty) return friends;

    // Overlay live Pulsar sessions (Stargate's overview leaves activities
    // empty on LightHouse deployments). Best-effort: older servers without
    // this route keep whatever Stargate returned.
    try {
      final rawActivities = await _send<List<dynamic>>(
        () => dio.get<List<dynamic>>(
          '$_basePath/presence/friends/activities',
          options: Options(headers: _headers(session)),
        ),
      );
      if (rawActivities != null) {
        final byAccount = <String, List<PresenceActivity>>{};
        for (final entry in rawActivities) {
          if (entry is! Map<String, dynamic>) continue;
          final activity = PresenceActivity.fromJson(entry);
          if (activity.accountId.isEmpty) continue;
          byAccount.putIfAbsent(activity.accountId, () => []).add(activity);
        }
        return [
          for (final friend in friends)
            FriendListening(
              account: friend.account,
              activities: byAccount[friend.account.id] ?? friend.activities,
            ),
        ];
      }
    } catch (_) {
      // Keep the Stargate snapshot when Pulsar presence is unavailable.
    }
    return friends;
  }

  /// Recent music scrobbles across the account's friends, newest first.
  Future<List<PulsarScrobble>> friendsRecentPlays(
    OAuthSession session, {
    int take = 20,
  }) async {
    final data = await _send<List<dynamic>>(
      () => dio.get<List<dynamic>>(
        '$_basePath/history/friends',
        queryParameters: {'domain': 'music', 'take': take},
        options: Options(headers: _headers(session)),
      ),
    );
    return [
      for (final entry in data ?? const [])
        if (entry is Map<String, dynamic>) PulsarScrobble.fromJson(entry),
    ];
  }

  /// Another account's public music playlists.
  Future<List<PulsarPlaylist>> userPlaylists(
    OAuthSession session,
    String identifier, {
    int take = 50,
  }) async {
    final data = await _send<List<dynamic>>(
      () => dio.get<List<dynamic>>(
        '$_basePath/users/$identifier/collections',
        queryParameters: {'domain': 'music', 'kind': 'playlist', 'take': take},
        options: Options(headers: _headers(session)),
      ),
    );
    return [
      for (final entry in data ?? const [])
        if (entry is Map<String, dynamic>) PulsarPlaylist.fromJson(entry),
    ];
  }

  /// Another account's music favourites (accessible when public or friends).
  Future<List<PlaylistItem>> userFavourites(
    OAuthSession session,
    String identifier,
  ) async {
    final data = await _send<Map<String, dynamic>>(
      () => dio.get<Map<String, dynamic>>(
        '$_basePath/users/$identifier/favourites',
        queryParameters: {'domain': 'music'},
        options: Options(headers: _headers(session)),
      ),
    );
    return [
      for (final entry in (data?['items'] as List?) ?? const [])
        if (entry is Map<String, dynamic>) PlaylistItem.fromJson(entry),
    ];
  }

  /// Another account's recent music scrobbles, newest first.
  Future<List<PulsarScrobble>> userHistory(
    OAuthSession session,
    String identifier, {
    int take = 20,
  }) async {
    final data = await _send<List<dynamic>>(
      () => dio.get<List<dynamic>>(
        '$_basePath/users/$identifier/history',
        queryParameters: {'domain': 'music', 'take': take},
        options: Options(headers: _headers(session)),
      ),
    );
    return [
      for (final entry in data ?? const [])
        if (entry is Map<String, dynamic>) PulsarScrobble.fromJson(entry),
    ];
  }

  // ── Taste (Pulsar rewind stats) ────────────────────────────────────────

  /// The account's aggregated listening stats. The window is optional:
  /// omitted it covers everything the account has ever scrobbled.
  Future<PulsarMediaStats> getStats(
    OAuthSession session, {
    DateTime? from,
    DateTime? to,
  }) async {
    final data = await _send<Map<String, dynamic>>(
      () => dio.get<Map<String, dynamic>>(
        '$_basePath/stats',
        queryParameters: {
          'domain': 'music',
          if (from != null) 'from': from.toUtc().toIso8601String(),
          if (to != null) 'to': to.toUtc().toIso8601String(),
        },
        options: Options(headers: _headers(session)),
      ),
    );
    return PulsarMediaStats.fromJson(data ?? const {});
  }

  // ── Sharing ────────────────────────────────────────────────────────────

  /// Shares one track: registers it as a catalog item (find-or-create, so
  /// repeat shares return the same id) and returns the public share URL.
  ///
  /// [trackKey] is the source-scoped identity from [pulsarTrackKey]: the
  /// song's own id is only unique inside its [LibrarySong.sourceId], and two
  /// servers reusing one id would otherwise share a page.
  Future<MusicShare> shareTrack(
    OAuthSession session, {
    required String title,
    String? artist,
    String? album,
    String? artworkUrl,
    int? durationSeconds,
    String? trackKey,
    List<PulsarCreatorCredit>? creators,
  }) async {
    final data = await _send<Map<String, dynamic>>(
      () => dio.post<Map<String, dynamic>>(
        '$_basePath/catalog',
        data: {
          'domain': 'music',
          'provider': pulsarProviderKey,
          'provider_key': ?trackKey,
          'title': title,
          if (artist != null && artist.isNotEmpty) 'subtitle': artist,
          if (album != null && album.isNotEmpty) 'caption': album,
          if (artworkUrl != null && artworkUrl.isNotEmpty)
            'artwork_url': artworkUrl,
          'duration_seconds': durationSeconds,
          if (creators != null && creators.isNotEmpty)
            'creators': [
              for (final credit in creators)
                {'name': credit.name, 'role': credit.role},
            ],
        },
        options: Options(headers: _headers(session)),
      ),
    );
    // The catalog record's id is the public page's id: GET /m/:id resolves
    // UUID, URN and slug alike.
    final item = CatalogItem.fromJson(data ?? const {});
    return MusicShare(item: item, shareUrl: '$_shareBase/m/${item.id}');
  }

  // ── Reviews ────────────────────────────────────────────────────────────

  /// Headers for the endpoints Pulsar serves without an account. When a
  /// session exists it is spread over these, adding `Authorization`.
  Map<String, String> get _publicHeaders => {
    'Accept': 'application/json',
    'Content-Type': 'application/json',
    'User-Agent': appUserAgent,
  };

  /// The reviews on one catalog item, newest first. Public: no session
  /// needed. The response is a bare array with the total in `X-Total`.
  Future<List<PulsarReview>> reviews(
    String catalogId, {
    OAuthSession? session,
    bool friendsOnly = false,
  }) async {
    final data = await _send<List<dynamic>>(
      () => dio.get<List<dynamic>>(
        '$_basePath/reviews',
        queryParameters: {
          'catalog_id': catalogId,
          if (friendsOnly) 'friends_only': 'true',
        },
        options: Options(
          headers: {
            ..._publicHeaders,
            if (session != null) ..._headers(session),
          },
        ),
      ),
    );
    return [
      for (final entry in data ?? const [])
        if (entry is Map<String, dynamic>) PulsarReview.fromJson(entry),
    ];
  }

  /// The rating average and count for one item. Public. Comment-only
  /// reviews are not counted — they have nothing to average.
  Future<PulsarReviewStats> reviewStats(String catalogId) async {
    final data = await _send<Map<String, dynamic>>(
      () => dio.get<Map<String, dynamic>>(
        '$_basePath/reviews/stats',
        queryParameters: {'catalog_id': catalogId},
        options: Options(headers: _publicHeaders),
      ),
    );
    return PulsarReviewStats.fromJson(data ?? const {});
  }

  /// The signed-in account's own review on one item, or null when the
  /// account has not reviewed it (the server answers 404).
  Future<PulsarReview?> myReview(OAuthSession session, String catalogId) async {
    try {
      final data = await _send<Map<String, dynamic>>(
        () => dio.get<Map<String, dynamic>>(
          '$_basePath/reviews/me',
          queryParameters: {'catalog_id': catalogId},
          options: Options(headers: _headers(session)),
        ),
      );
      return data == null ? null : PulsarReview.fromJson(data);
    } on PulsarException catch (error) {
      if (error.statusCode == 404) return null;
      rethrow;
    }
  }

  /// Writes the account's review on one item. 201 the first time, 200 on
  /// update — one review per account per item, so re-sending edits in place.
  /// Returns true when the review was created, false when it was updated.
  Future<bool> putReview(OAuthSession session, PulsarReviewPayload payload) {
    assert(payload.isValid, 'A review needs a 1-10 rating, a body, or both.');
    return _sendWithStatus<Map<String, dynamic>>(
      () => dio.put<Map<String, dynamic>>(
        '$_basePath/reviews',
        data: payload.toJson(),
        options: Options(headers: _headers(session)),
      ),
    ).then((response) => response.statusCode == 201);
  }

  /// Deletes the account's review. Owner only; the server answers 204.
  Future<void> deleteReview(OAuthSession session, String reviewId) async {
    await _send<Object?>(
      () => dio.delete<Object?>(
        '$_basePath/reviews/$reviewId',
        options: Options(headers: _headers(session)),
      ),
    );
  }

  // ── Status marking ─────────────────────────────────────────────────────

  /// Moves one collection item's status, rating or note in place. Only the
  /// fields [patch] names change; the rest keep their server values, so no
  /// whole-list `PUT` is needed.
  Future<void> patchCollectionItem(
    OAuthSession session, {
    required String collectionId,
    required String itemId,
    required PulsarItemPatch patch,
  }) async {
    assert(patch.validStatus, 'Unknown status: ${patch.status}');
    assert(!patch.isEmpty, 'A patch must name at least one field.');
    await _send<Map<String, dynamic>>(
      () => dio.patch<Map<String, dynamic>>(
        '$_basePath/collections/$collectionId/items/$itemId',
        data: patch.toJson(),
        options: Options(headers: _headers(session)),
      ),
    );
  }

  // ── Entity metadata ────────────────────────────────────────────────────

  /// The fleet's record for one artist, resolved from MusicBrainz and cached
  /// server-side. A name is the only handle the app's libraries share, so
  /// the query is the name; [language] asks for the biography in the reader's
  /// language when Wikipedia has it.
  ///
  /// Public: a page shows what the act is whether or not anyone is signed in,
  /// and the record is a shared artefact rather than an account's data.
  Future<PulsarEntityMetadata> artistMetadata(
    String name, {
    String? language,
    OAuthSession? session,
  }) async {
    final data = await _send<Map<String, dynamic>>(
      () => dio.get<Map<String, dynamic>>(
        '$_basePath/metadata/artist',
        queryParameters: {
          'name': name,
          if (language != null && language.isNotEmpty) 'lang': language,
        },
        options: Options(
          headers: {
            ..._publicHeaders,
            if (session != null) ..._headers(session),
          },
        ),
      ),
    );
    return PulsarEntityMetadata.fromJson(data ?? const {});
  }

  /// The fleet's record for one album, identified the way every library
  /// spells it: a title and the artist credited on it.
  Future<PulsarEntityMetadata> albumMetadata({
    required String title,
    String? artist,
    String? language,
    OAuthSession? session,
  }) async {
    final data = await _send<Map<String, dynamic>>(
      () => dio.get<Map<String, dynamic>>(
        '$_basePath/metadata/album',
        queryParameters: {
          'title': title,
          if (artist != null && artist.isNotEmpty) 'artist': artist,
          if (language != null && language.isNotEmpty) 'lang': language,
        },
        options: Options(
          headers: {
            ..._publicHeaders,
            if (session != null) ..._headers(session),
          },
        ),
      ),
    );
    return PulsarEntityMetadata.fromJson(data ?? const {});
  }

  /// Submits enriched artist or album metadata (e.g. from Apple Music) to
  /// Pulsar's catalog (`POST /pulsar/catalog`, find-or-create on
  /// `provider` + `provider_key`) so web previews (`/m/:id`) and other devices
  /// can display its artwork and metadata.
  Future<CatalogItem> submitCatalogMetadata(
    OAuthSession session,
    PulsarEntityMetadata metadata, {
    String provider = 'apple_music',
    String? providerKey,
  }) async {
    final key = providerKey ?? metadata.urn;
    final data = await _send<Map<String, dynamic>>(
      () => dio.post<Map<String, dynamic>>(
        '$_basePath/catalog',
        data: {
          'domain': metadata.domain,
          'provider': provider,
          if (key != null && key.isNotEmpty) 'provider_key': key,
          'title': metadata.title,
          if (metadata.subtitle != null && metadata.subtitle!.isNotEmpty)
            'subtitle': metadata.subtitle,
          if (metadata.caption != null && metadata.caption!.isNotEmpty)
            'caption': metadata.caption,
          if (metadata.prose != null && metadata.prose!.isNotEmpty)
            'description': metadata.prose,
          if (metadata.artworkUrl != null && metadata.artworkUrl!.isNotEmpty)
            'artwork_url': metadata.artworkUrl,
          if (metadata.releaseDate != null && metadata.releaseDate!.isNotEmpty)
            'release_date': metadata.releaseDate,
          if (metadata.genres.isNotEmpty) 'genres': metadata.genres,
          if (metadata.durationSeconds != null)
            'duration_seconds': metadata.durationSeconds,
          if (metadata.creators.isNotEmpty)
            'creators': [
              for (final credit in metadata.creators)
                {'name': credit.name, 'role': credit.role},
            ],
          if (metadata.externalLinks.isNotEmpty)
            'external_links': [
              for (final link in metadata.externalLinks)
                {
                  'platform': link.platform,
                  'label': link.label,
                  'url': link.url,
                },
            ],
        },
        options: Options(headers: _headers(session)),
      ),
    );
    return CatalogItem.fromJson(data ?? const {});
  }

  // ── Shared lyrics and metadata suggestions ─────────────────────────────

  /// The catalog record a track key names, or null when the recording has
  /// never been shared. The key is the one [pulsarTrackKey] mints, so a caller
  /// holding a [LibrarySong] can reach its suggestions without a share first
  /// in the common case.
  Future<CatalogItem?> catalogForTrackKey(
    String trackKey, {
    OAuthSession? session,
    String provider = pulsarProviderKey,
  }) async {
    try {
      final data = await _send<Map<String, dynamic>>(
        () => dio.get<Map<String, dynamic>>(
          '$_basePath/lyrics/catalog',
          queryParameters: {'provider': provider, 'provider_key': trackKey},
          options: Options(
            headers: {
              ..._publicHeaders,
              if (session != null) ..._headers(session),
            },
          ),
        ),
      );
      return data == null ? null : CatalogItem.fromJson(data);
    } on PulsarException catch (error) {
      if (error.statusCode == 404) return null;
      rethrow;
    }
  }

  /// The lyrics other listeners contributed for one catalogue record, ranked
  /// by what they kept. Public: a signed-out window still reads them.
  Future<List<LyricContribution>> lyricSuggestions(
    String catalogId, {
    String? language,
    bool syncedOnly = false,
    bool excludeMine = false,
    OAuthSession? session,
    int offset = 0,
    int take = 20,
  }) async {
    final data = await _send<List<dynamic>>(
      () => dio.get<List<dynamic>>(
        '$_basePath/lyrics/suggestions',
        queryParameters: {
          'catalog_id': catalogId,
          if (language != null && language.isNotEmpty) 'language': language,
          if (syncedOnly) 'synced': 'true',
          if (excludeMine) 'exclude_me': 'true',
          'offset': offset,
          'take': take,
        },
        options: Options(
          headers: {
            ..._publicHeaders,
            if (session != null) ..._headers(session),
          },
        ),
      ),
    );
    return LyricContribution.listOf(data);
  }

  /// Contributes this account's words for one catalogue record, replacing its
  /// earlier contribution in the same language. Returns the stored row.
  Future<LyricContribution> contributeLyrics(
    OAuthSession session, {
    required String catalogId,
    required String lines,
    required bool synced,
    String? language,
    String? translationLanguage,
    String? translationEngine,
    int? remoteId,
    ContributionOrigin origin = ContributionOrigin.manual,
  }) async {
    final data = await _send<Map<String, dynamic>>(
      () => dio.put<Map<String, dynamic>>(
        '$_basePath/lyrics',
        data: {
          'catalog_id': catalogId,
          'language': ?language,
          'lines': lines,
          'synced': synced,
          'translation_language': ?translationLanguage,
          'translation_engine': ?translationEngine,
          'remote_id': ?remoteId,
          'origin': origin.name,
        },
        options: Options(headers: _headers(session)),
      ),
    );
    return LyricContribution.fromJson(data ?? const {});
  }

  /// Withdraws this account's contribution.
  Future<void> deleteLyricContribution(OAuthSession session, String id) async {
    await _send<Object?>(
      () => dio.delete<Object?>(
        '$_basePath/lyrics/$id',
        options: Options(headers: _headers(session)),
      ),
    );
  }

  /// Records that this account keeps [id]'s words. Idempotent: a second device
  /// adopting the same lyric is still one listener.
  Future<LyricContribution> adoptLyricContribution(
    OAuthSession session,
    String id,
  ) async {
    final data = await _send<Map<String, dynamic>>(
      () => dio.post<Map<String, dynamic>>(
        '$_basePath/lyrics/$id/adopt',
        options: Options(headers: _headers(session)),
      ),
    );
    return LyricContribution.fromJson(data ?? const {});
  }

  /// Thumbs a contribution up or down. [value] is 1 or -1. The server refuses
  /// a vote on the caller's own contribution with 403.
  Future<LyricContribution> voteLyricContribution(
    OAuthSession session,
    String id, {
    required int value,
  }) async {
    assert(value == 1 || value == -1, 'A vote is 1 or -1.');
    final data = await _send<Map<String, dynamic>>(
      () => dio.post<Map<String, dynamic>>(
        '$_basePath/lyrics/$id/vote',
        data: {'value': value},
        options: Options(headers: _headers(session)),
      ),
    );
    return LyricContribution.fromJson(data ?? const {});
  }

  /// The metadata corrections other listeners proposed for one record,
  /// grouped by value with agreement folded in.
  Future<List<MetadataSuggestion>> metadataSuggestions(
    String catalogId, {
    String? field,
    OAuthSession? session,
    int offset = 0,
    int take = 20,
  }) async {
    final data = await _send<List<dynamic>>(
      () => dio.get<List<dynamic>>(
        '$_basePath/metadata/suggestions',
        queryParameters: {
          'catalog_id': catalogId,
          if (field != null && field.isNotEmpty) 'field': field,
          'offset': offset,
          'take': take,
        },
        options: Options(
          headers: {
            ..._publicHeaders,
            if (session != null) ..._headers(session),
          },
        ),
      ),
    );
    return MetadataSuggestion.listOf(data);
  }

  /// The values several accounts agreed on, per field. Only agreement of two
  /// or more is reported, so one account cannot rewrite a shared record.
  Future<List<MetadataLeader>> metadataLeaders(String catalogId) async {
    final data = await _send<List<dynamic>>(
      () => dio.get<List<dynamic>>(
        '$_basePath/metadata/suggestions/leaders',
        queryParameters: {'catalog_id': catalogId},
        options: Options(headers: _publicHeaders),
      ),
    );
    return MetadataLeader.listOf(data);
  }

  /// Proposes a metadata correction. [field] is one the server accepts:
  /// `title`, `subtitle`, `caption`, `release_date`, `artwork_url`, `genre`.
  Future<MetadataSuggestion> suggestMetadata(
    OAuthSession session, {
    required String catalogId,
    required String field,
    required String value,
  }) async {
    final data = await _send<Map<String, dynamic>>(
      () => dio.put<Map<String, dynamic>>(
        '$_basePath/metadata/suggestions',
        data: {'catalog_id': catalogId, 'field': field, 'value': value},
        options: Options(headers: _headers(session)),
      ),
    );
    return MetadataSuggestion.fromJson(data ?? const {});
  }

  /// Thumbs a metadata suggestion up or down.
  Future<MetadataSuggestion> voteMetadataSuggestion(
    OAuthSession session,
    String id, {
    required int value,
  }) async {
    assert(value == 1 || value == -1, 'A vote is 1 or -1.');
    final data = await _send<Map<String, dynamic>>(
      () => dio.post<Map<String, dynamic>>(
        '$_basePath/metadata/suggestions/$id/vote',
        data: {'value': value},
        options: Options(headers: _headers(session)),
      ),
    );
    return MetadataSuggestion.fromJson(data ?? const {});
  }

  // ── Creators ───────────────────────────────────────────────────────────

  /// The creators matching an optional name filter and domain, alphabetical.
  /// The same name in two domains is two creators; [domain] narrows to one.
  Future<List<PulsarCreator>> creators({
    String? query,
    String? domain,
    OAuthSession? session,
  }) async {
    final data = await _send<List<dynamic>>(
      () => dio.get<List<dynamic>>(
        '$_basePath/creators',
        queryParameters: {
          if (query != null && query.isNotEmpty) 'q': query,
          if (domain != null && domain.isNotEmpty) 'domain': domain,
        },
        options: Options(
          headers: {
            ..._publicHeaders,
            if (session != null) ..._headers(session),
          },
        ),
      ),
    );
    return [
      for (final entry in data ?? const [])
        if (entry is Map<String, dynamic>) PulsarCreator.fromJson(entry),
    ];
  }

  /// One creator with its item count. Throws [PulsarException] 404 when the
  /// id is unknown.
  Future<PulsarCreator> creator(String id, {OAuthSession? session}) async {
    final data = await _send<Map<String, dynamic>>(
      () => dio.get<Map<String, dynamic>>(
        '$_basePath/creators/$id',
        options: Options(
          headers: {
            ..._publicHeaders,
            if (session != null) ..._headers(session),
          },
        ),
      ),
    );
    return PulsarCreator.fromJson(data ?? const {});
  }

  /// The catalog items one creator is credited on — "everything by X".
  /// Bare array, newest-not-guaranteed; [domain] narrows the filter.
  Future<List<CatalogItem>> creatorCatalog(
    String creatorId, {
    String? domain,
    OAuthSession? session,
  }) async {
    final data = await _send<List<dynamic>>(
      () => dio.get<List<dynamic>>(
        '$_basePath/catalog',
        queryParameters: {
          'creator_id': creatorId,
          if (domain != null && domain.isNotEmpty) 'domain': domain,
        },
        options: Options(
          headers: {
            ..._publicHeaders,
            if (session != null) ..._headers(session),
          },
        ),
      ),
    );
    return [
      for (final entry in data ?? const [])
        if (entry is Map<String, dynamic>) CatalogItem.fromJson(entry),
    ];
  }

  /// Requests a short-lived, server-minted Apple MusicKit ES256 Developer Token
  /// from Pulsar (`GET /pulsar/apple-music/developer-token`) so non-Apple
  /// clients never bundle the `.p8` private key.
  Future<String?> fetchAppleMusicDeveloperToken(OAuthSession session) async {
    final data = await _send<Map<String, dynamic>>(
      () => dio.get<Map<String, dynamic>>(
        '$_basePath/apple-music/developer-token',
        options: Options(headers: _headers(session)),
      ),
    );
    final token = data?['token'];
    return token is String && token.isNotEmpty ? token : null;
  }

  /// Runs one request and maps a fleet ApiError onto a typed exception.
  Future<T?> _send<T>(Future<Response<T>> Function() request) async {
    try {
      final response = await request();
      return response.data;
    } on DioException catch (error) {
      throw _exceptionOf(error);
    }
  }

  /// [_send] plus the status code, for the one endpoint where 201 vs 200 is
  /// the answer: `PUT /reviews` creates the first time and updates after.
  Future<Response<T>> _sendWithStatus<T>(
    Future<Response<T>> Function() request,
  ) async {
    try {
      return await request();
    } on DioException catch (error) {
      throw _exceptionOf(error);
    }
  }

  PulsarException _exceptionOf(DioException error) {
    final status = error.response?.statusCode ?? 0;
    final body = error.response?.data;
    var code = 'PULSAR_REQUEST_FAILED';
    var message = error.message ?? 'The request failed.';
    String? detail;
    String? traceId;
    if (body is Map) {
      code = body['code'] as String? ?? code;
      message = body['message'] as String? ?? message;
      detail = body['detail'] as String?;
      traceId = body['traceId'] as String?;
    }
    if (status == 401) {
      return PulsarUnauthorized(
        code: code,
        message: message,
        detail: detail,
        traceId: traceId,
      );
    }
    return PulsarException(
      statusCode: status,
      code: code,
      message: message,
      detail: detail,
      traceId: traceId,
    );
  }
}
