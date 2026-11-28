/// Official Apple Music Catalog REST API client for artist and album metadata
/// and artwork enrichment, with an unauthenticated iTunes Search API fallback.
///
/// Uses only documented catalog endpoints:
/// - `GET /v1/catalog/{storefront}/search`
/// - `GET /v1/catalog/{storefront}/artists/{id}` (with `views` & `extend`)
/// - `GET /v1/catalog/{storefront}/artists?ids=...` (up to 25 per batch)
/// - `GET /v1/catalog/{storefront}/albums/{id}` (with `include=tracks,artists`)
///
/// Requires only an ES256 Developer Token (`Authorization: Bearer <token>`),
/// never a Music User Token, so it works for every library source (Subsonic,
/// Jellyfin, local files, NetEase, YouTube Music) as long as a developer token
/// is available from MusicKit, Pulsar, or `--dart-define`. When no developer
/// token is available, lightweight unauthenticated lookups fall back to the
/// public iTunes Search API.
library;

import 'dart:math';

import 'package:dio/dio.dart';

import '../pulsar/metadata.dart';
import '../pulsar/models.dart';
import 'apple_adapter.dart';

const kItunesSearchApiRoot = 'https://itunes.apple.com';

class AppleCatalogMetadataClient {
  AppleCatalogMetadataClient({
    Dio? dio,
    this.developerTokenProvider,
    this.storefrontProvider,
    String? apiRoot,
    String? itunesApiRoot,
  }) : _dio =
           dio ??
           Dio(
             BaseOptions(
               connectTimeout: const Duration(seconds: 8),
               receiveTimeout: const Duration(seconds: 12),
               responseType: ResponseType.json,
             ),
           ),
       _apiRoot = (apiRoot ?? kAppleMusicApiRoot).replaceAll(
         RegExp(r'/+$'),
         '',
       ),
       _itunesApiRoot = (itunesApiRoot ?? kItunesSearchApiRoot).replaceAll(
         RegExp(r'/+$'),
         '',
       );

  final Dio _dio;
  final Future<String?> Function()? developerTokenProvider;
  final Future<String> Function()? storefrontProvider;
  final String _apiRoot;
  final String _itunesApiRoot;

  final Map<String, Future<PulsarEntityMetadata?>> _artistCache = {};
  final Map<String, Future<PulsarEntityMetadata?>> _albumCache = {};
  final Map<String, Future<String?>> _trackArtCache = {};

  /// Default artwork pixel dimension requested from Apple's `{w}x{h}` template.
  static const int defaultArtworkSize = 600;

  /// Resolves an Apple Music artwork URL template (`.../{w}x{h}bb.jpg`) into a
  /// concrete image URL.
  static String? resolveArtworkUrl(
    Object? artwork, {
    int size = defaultArtworkSize,
  }) {
    final raw = switch (artwork) {
      final Map map => map['url'] as String?,
      final String s => s,
      _ => null,
    };
    if (raw == null || raw.isEmpty || !raw.startsWith('http')) return null;
    return raw
        .replaceAll('{w}', '$size')
        .replaceAll('{h}', '$size')
        .replaceAll('{c}', 'bb')
        .replaceAll('{f}', 'jpg');
  }

  /// Upscales an iTunes Search API thumbnail URL (e.g. `100x100bb.jpg`) to
  /// [size]x[size]bb.jpg.
  static String? upscaleItunesArtwork(
    String? url, {
    int size = defaultArtworkSize,
  }) {
    if (url == null || url.isEmpty || !url.startsWith('http')) return null;
    return url.replaceFirstMapped(
      RegExp(r'/\d+x\d+bb(\.[a-z]+)$'),
      (match) => '/${size}x${size}bb${match.group(1)}',
    );
  }

  Future<String?> _developerToken() async {
    final provider = developerTokenProvider;
    if (provider == null) return null;
    try {
      final token = await provider();
      return (token != null && token.isNotEmpty) ? token : null;
    } catch (_) {
      return null;
    }
  }

  Future<String> _storefront() async {
    final provider = storefrontProvider;
    if (provider == null) return 'us';
    try {
      final sf = (await provider()).trim().toLowerCase();
      return sf.isNotEmpty ? sf : 'us';
    } catch (_) {
      return 'us';
    }
  }

  /// Fetches artist metadata (portrait artwork, genres, editorial notes,
  /// discography, Apple Music link) by [name] or [catalogId].
  ///
  /// Deduplicates concurrent and repeated calls per `(name, catalogId, language)`
  /// for the lifetime of this client.
  Future<PulsarEntityMetadata?> fetchArtist({
    required String name,
    String? catalogId,
    String? language,
  }) {
    final trimmed = name.trim();
    if (trimmed.isEmpty && (catalogId == null || catalogId.isEmpty)) {
      return Future.value(null);
    }
    final key = '${trimmed.toLowerCase()}|${catalogId ?? ''}|${language ?? ''}';
    return _artistCache.putIfAbsent(
      key,
      () => _fetchArtistUncached(
        name: trimmed,
        catalogId: catalogId,
        language: language,
      ),
    );
  }

  Future<PulsarEntityMetadata?> _fetchArtistUncached({
    required String name,
    String? catalogId,
    String? language,
  }) async {
    final token = await _developerToken();
    if (token != null) {
      final sf = await _storefront();
      final result = await _fetchCatalogArtist(
        token: token,
        storefront: sf,
        name: name,
        catalogId: catalogId,
        language: language,
      );
      if (result != null) return result;
    }
    if (name.isEmpty) return null;
    return _fetchItunesArtistFallback(name);
  }

  Future<PulsarEntityMetadata?> _fetchCatalogArtist({
    required String token,
    required String storefront,
    required String name,
    String? catalogId,
    String? language,
  }) async {
    String? resolvedId =
        (catalogId != null && RegExp(r'^\d+$').hasMatch(catalogId))
        ? catalogId
        : null;
    Map<String, dynamic>? searchStub;

    if (resolvedId == null) {
      final searchBody = await _getCatalog(
        token,
        '/v1/catalog/$storefront/search',
        query: {
          'term': name,
          'types': 'artists',
          'limit': 5,
          if (language != null && language.isNotEmpty) 'l': language,
        },
      );
      final results = searchBody?['results'];
      final section = results is Map ? results['artists'] : null;
      final candidates = _resources(
        section is Map ? Map<String, dynamic>.from(section) : const {},
      );
      searchStub = _pickBestArtist(candidates, name);
      resolvedId = searchStub?['id']?.toString();
    }
    if (resolvedId == null || resolvedId.isEmpty) return null;

    final detailBody = await _getCatalog(
      token,
      '/v1/catalog/$storefront/artists/${Uri.encodeComponent(resolvedId)}',
      query: {
        'views': 'full-albums,singles,latest-release',
        'extend': 'editorialNotes',
        if (language != null && language.isNotEmpty) 'l': language,
      },
    );
    final detail = _resources(detailBody ?? const {}).firstOrNull ?? searchStub;
    if (detail == null) return null;

    return _parseCatalogArtist(detail, fallbackName: name);
  }

  /// Batch-fetches catalog artist artwork templates (`{w}x{h}bb.jpg`) for up
  /// to any number of catalog artist [ids], chunked at Apple's 25-id limit.
  Future<Map<String, String>> fetchArtistArtworkTemplates(
    List<String> ids, {
    String? developerToken,
    String? storefront,
  }) async {
    final clean = [
      for (final id in ids.toSet())
        if (RegExp(r'^\d+$').hasMatch(id)) id,
    ];
    if (clean.isEmpty) return const {};
    final token = (developerToken != null && developerToken.isNotEmpty)
        ? developerToken
        : await _developerToken();
    if (token == null) return const {};
    final sf = (storefront != null && storefront.isNotEmpty)
        ? storefront
        : await _storefront();

    final map = <String, String>{};
    for (var i = 0; i < clean.length; i += 25) {
      final batch = clean.sublist(i, min(i + 25, clean.length));
      final body = await _getCatalog(
        token,
        '/v1/catalog/$sf/artists',
        query: {'ids': batch.join(',')},
      );
      for (final item in _resources(body ?? const {})) {
        final id = item['id']?.toString();
        final attrs = _attributes(item);
        final artwork = attrs['artwork'];
        final template = artwork is Map ? artwork['url'] as String? : null;
        if (id != null &&
            template != null &&
            template.isNotEmpty &&
            template.startsWith('http')) {
          map[id] = template;
        }
      }
    }
    return map;
  }

  /// Fetches album metadata (cover artwork, release date, genres, editorial
  /// notes, tracklist, Apple Music link) by [title]/[artist] or [catalogId].
  Future<PulsarEntityMetadata?> fetchAlbum({
    required String title,
    String? artist,
    String? catalogId,
    String? language,
  }) {
    final trimmedTitle = title.trim();
    final trimmedArtist = artist?.trim();
    if (trimmedTitle.isEmpty && (catalogId == null || catalogId.isEmpty)) {
      return Future.value(null);
    }
    final key =
        '${trimmedTitle.toLowerCase()}|${trimmedArtist?.toLowerCase() ?? ''}|${catalogId ?? ''}|${language ?? ''}';
    return _albumCache.putIfAbsent(
      key,
      () => _fetchAlbumUncached(
        title: trimmedTitle,
        artist: trimmedArtist,
        catalogId: catalogId,
        language: language,
      ),
    );
  }

  Future<PulsarEntityMetadata?> _fetchAlbumUncached({
    required String title,
    String? artist,
    String? catalogId,
    String? language,
  }) async {
    final token = await _developerToken();
    if (token != null) {
      final sf = await _storefront();
      final result = await _fetchCatalogAlbum(
        token: token,
        storefront: sf,
        title: title,
        artist: artist,
        catalogId: catalogId,
        language: language,
      );
      if (result != null) return result;
    }
    if (title.isEmpty) return null;
    return _fetchItunesAlbumFallback(title: title, artist: artist);
  }

  Future<PulsarEntityMetadata?> _fetchCatalogAlbum({
    required String token,
    required String storefront,
    required String title,
    String? artist,
    String? catalogId,
    String? language,
  }) async {
    String? resolvedId =
        (catalogId != null && RegExp(r'^\d+$').hasMatch(catalogId))
        ? catalogId
        : null;
    Map<String, dynamic>? searchStub;

    if (resolvedId == null) {
      final term = [
        if (artist != null && artist.isNotEmpty) artist,
        title,
      ].join(' ');
      final searchBody = await _getCatalog(
        token,
        '/v1/catalog/$storefront/search',
        query: {
          'term': term,
          'types': 'albums',
          'limit': 5,
          if (language != null && language.isNotEmpty) 'l': language,
        },
      );
      final results = searchBody?['results'];
      final section = results is Map ? results['albums'] : null;
      final candidates = _resources(
        section is Map ? Map<String, dynamic>.from(section) : const {},
      );
      searchStub = _pickBestAlbum(candidates, title: title, artist: artist);
      resolvedId = searchStub?['id']?.toString();
    }
    if (resolvedId == null || resolvedId.isEmpty) return null;

    final detailBody = await _getCatalog(
      token,
      '/v1/catalog/$storefront/albums/${Uri.encodeComponent(resolvedId)}',
      query: {
        'include': 'tracks,artists',
        if (language != null && language.isNotEmpty) 'l': language,
      },
    );
    final detail = _resources(detailBody ?? const {}).firstOrNull ?? searchStub;
    if (detail == null) return null;

    return _parseCatalogAlbum(detail, fallbackTitle: title);
  }

  /// Fetches a song's cover artwork URL by [title] and optional [artist] via
  /// the Apple Music Catalog (`types=songs`), falling back to the
  /// unauthenticated iTunes Search API (`entity=song`).
  Future<String?> fetchTrackArtwork({required String title, String? artist}) {
    final trimmedTitle = title.trim();
    final trimmedArtist = artist?.trim();
    if (trimmedTitle.isEmpty) return Future.value(null);
    final key =
        '${trimmedTitle.toLowerCase()}|${trimmedArtist?.toLowerCase() ?? ''}';
    return _trackArtCache.putIfAbsent(
      key,
      () => _fetchTrackArtworkUncached(
        title: trimmedTitle,
        artist: trimmedArtist,
      ),
    );
  }

  Future<String?> _fetchTrackArtworkUncached({
    required String title,
    String? artist,
  }) async {
    final term = [
      if (artist != null && artist.isNotEmpty) artist,
      title,
    ].join(' ');
    final token = await _developerToken();
    if (token != null) {
      final sf = await _storefront();
      final searchBody = await _getCatalog(
        token,
        '/v1/catalog/$sf/search',
        query: {'term': term, 'types': 'songs', 'limit': 5},
      );
      final results = searchBody?['results'];
      final section = results is Map ? results['songs'] : null;
      final candidates = _resources(
        section is Map ? Map<String, dynamic>.from(section) : const {},
      );
      final best = _pickBestTrack(candidates, title: title, artist: artist);
      final url = resolveArtworkUrl(_attributes(best ?? const {})['artwork']);
      if (url != null) return url;
    }
    return _fetchItunesTrackArtworkFallback(title: title, artist: artist);
  }

  Future<String?> _fetchItunesTrackArtworkFallback({
    required String title,
    String? artist,
  }) async {
    try {
      final term = [
        if (artist != null && artist.isNotEmpty) artist,
        title,
      ].join(' ');
      final response = await _dio.get<dynamic>(
        '$_itunesApiRoot/search',
        queryParameters: {
          'term': term,
          'media': 'music',
          'entity': 'song',
          'limit': 5,
        },
      );
      final results = _itunesResults(response.data);
      if (results.isEmpty) return null;

      final lowerTitle = title.toLowerCase();
      final lowerArtist = artist?.toLowerCase();
      Map<String, dynamic>? best;
      for (final row in results) {
        final rowTitle = (row['trackName'] as String? ?? '')
            .trim()
            .toLowerCase();
        final rowArtist = (row['artistName'] as String? ?? '')
            .trim()
            .toLowerCase();
        final titleMatches =
            rowTitle == lowerTitle || rowTitle.contains(lowerTitle);
        final artistMatches =
            lowerArtist == null ||
            lowerArtist.isEmpty ||
            rowArtist == lowerArtist ||
            rowArtist.contains(lowerArtist);
        if (titleMatches && artistMatches) {
          best = row;
          break;
        }
      }
      best ??= results.first;
      return upscaleItunesArtwork(best['artworkUrl100'] as String?);
    } on DioException {
      return null;
    }
  }

  static Map<String, dynamic>? _pickBestTrack(
    List<Map<String, dynamic>> candidates, {
    required String title,
    String? artist,
  }) {
    if (candidates.isEmpty) return null;
    final lowerTitle = title.trim().toLowerCase();
    final lowerArtist = artist?.trim().toLowerCase();
    for (final candidate in candidates) {
      final attrs = _attributes(candidate);
      final name = (attrs['name'] as String? ?? '').trim().toLowerCase();
      final artistName = (attrs['artistName'] as String? ?? '')
          .trim()
          .toLowerCase();
      final titleOk = name == lowerTitle || name.contains(lowerTitle);
      final artistOk =
          lowerArtist == null ||
          lowerArtist.isEmpty ||
          artistName == lowerArtist ||
          artistName.contains(lowerArtist);
      if (titleOk && artistOk) return candidate;
    }
    return candidates.first;
  }

  Future<Map<String, dynamic>?> _getCatalog(
    String token,
    String path, {
    Map<String, dynamic>? query,
  }) async {
    try {
      final response = await _dio.get<dynamic>(
        '$_apiRoot$path',
        queryParameters: query,
        options: Options(
          headers: {
            'Authorization': 'Bearer $token',
            'Accept': 'application/json',
          },
        ),
      );
      final data = response.data;
      return data is Map ? Map<String, dynamic>.from(data) : null;
    } on DioException {
      return null;
    }
  }

  // ── Unauthenticated iTunes Search API fallback ─────────────────────────

  Future<PulsarEntityMetadata?> _fetchItunesArtistFallback(String name) async {
    try {
      final response = await _dio.get<dynamic>(
        '$_itunesApiRoot/search',
        queryParameters: {
          'term': name,
          'media': 'music',
          'entity': 'album',
          'attribute': 'artistTerm',
          'limit': 10,
        },
      );
      final results = _itunesResults(response.data);
      final lower = name.toLowerCase();
      final matched = [
        for (final row in results)
          if ((row['artistName'] as String? ?? '').trim().toLowerCase() ==
              lower)
            row,
      ];
      final rows = matched.isNotEmpty ? matched : results;
      if (rows.isEmpty) return null;

      final first = rows.first;
      final artistName = (first['artistName'] as String?)?.trim() ?? name;
      final artistId = first['artistId']?.toString();
      final genre = _cleanGenre(first['primaryGenreName'] as String?);
      final artistUrl = first['artistViewUrl'] as String?;
      final artwork = upscaleItunesArtwork(first['artworkUrl100'] as String?);

      final albums = <PulsarAlbumSummary>[];
      final seen = <String>{};
      for (final row in rows) {
        final albumTitle = (row['collectionName'] as String?)?.trim();
        if (albumTitle == null || albumTitle.isEmpty) continue;
        if (!seen.add(albumTitle.toLowerCase())) continue;
        final release = row['releaseDate'] as String?;
        final year = release != null && release.length >= 4
            ? int.tryParse(release.substring(0, 4))
            : null;
        albums.add(
          PulsarAlbumSummary(
            mbid: row['collectionId']?.toString() ?? '',
            title: albumTitle,
            year: year,
            type: 'Album',
            artworkUrl: upscaleItunesArtwork(row['artworkUrl100'] as String?),
          ),
        );
      }

      return PulsarEntityMetadata(
        urn: artistId != null ? 'apple_music:artist:$artistId' : null,
        title: artistName,
        artworkUrl: artwork,
        genres: [?genre],
        albums: albums,
        releaseGroupCount: albums.length,
        externalLinks: [
          if (artistUrl != null && artistUrl.isNotEmpty)
            PulsarExternalLink(
              platform: 'apple_music',
              label: 'Apple Music',
              url: artistUrl,
            ),
        ],
      );
    } on DioException {
      return null;
    }
  }

  Future<PulsarEntityMetadata?> _fetchItunesAlbumFallback({
    required String title,
    String? artist,
  }) async {
    try {
      final term = [
        if (artist != null && artist.isNotEmpty) artist,
        title,
      ].join(' ');
      final response = await _dio.get<dynamic>(
        '$_itunesApiRoot/search',
        queryParameters: {
          'term': term,
          'media': 'music',
          'entity': 'album',
          'limit': 5,
        },
      );
      final results = _itunesResults(response.data);
      if (results.isEmpty) return null;

      final lowerTitle = title.toLowerCase();
      final lowerArtist = artist?.toLowerCase();
      Map<String, dynamic>? best;
      for (final row in results) {
        final rowTitle = (row['collectionName'] as String? ?? '')
            .trim()
            .toLowerCase();
        final rowArtist = (row['artistName'] as String? ?? '')
            .trim()
            .toLowerCase();
        final titleMatches =
            rowTitle == lowerTitle || rowTitle.contains(lowerTitle);
        final artistMatches =
            lowerArtist == null ||
            lowerArtist.isEmpty ||
            rowArtist == lowerArtist ||
            rowArtist.contains(lowerArtist);
        if (titleMatches && artistMatches) {
          best = row;
          break;
        }
      }
      best ??= results.first;

      final albumId = best['collectionId']?.toString();
      final albumTitle = (best['collectionName'] as String?)?.trim() ?? title;
      final albumArtist = (best['artistName'] as String?)?.trim() ?? artist;
      final releaseRaw = best['releaseDate'] as String?;
      final releaseDate = (releaseRaw != null && releaseRaw.length >= 10)
          ? releaseRaw.substring(0, 10)
          : releaseRaw;
      final genre = _cleanGenre(best['primaryGenreName'] as String?);
      final albumUrl = best['collectionViewUrl'] as String?;

      return PulsarEntityMetadata(
        urn: albumId != null ? 'apple_music:album:$albumId' : null,
        title: albumTitle,
        subtitle: albumArtist,
        caption: 'Album',
        artworkUrl: upscaleItunesArtwork(best['artworkUrl100'] as String?),
        releaseDate: releaseDate,
        genres: [?genre],
        creators: [
          if (albumArtist != null && albumArtist.isNotEmpty)
            PulsarCreatorCredit(name: albumArtist, role: 'artist'),
        ],
        externalLinks: [
          if (albumUrl != null && albumUrl.isNotEmpty)
            PulsarExternalLink(
              platform: 'apple_music',
              label: 'Apple Music',
              url: albumUrl,
            ),
        ],
      );
    } on DioException {
      return null;
    }
  }

  // ── Parsers ────────────────────────────────────────────────────────────

  static PulsarEntityMetadata _parseCatalogArtist(
    Map<String, dynamic> resource, {
    required String fallbackName,
  }) {
    final id = resource['id']?.toString();
    final attrs = _attributes(resource);
    final name = (attrs['name'] as String?)?.trim();
    final artwork = resolveArtworkUrl(attrs['artwork']);
    final genres = _genreList(attrs['genreNames']);
    final bio = _editorialNote(attrs['editorialNotes']);
    final url = attrs['url'] as String?;

    final albums = <PulsarAlbumSummary>[];
    final seen = <String>{};
    final views = resource['views'];
    if (views is Map) {
      for (final entry in [
        ('full-albums', 'Album'),
        ('latest-release', 'Release'),
        ('singles', 'Single'),
      ]) {
        final section = views[entry.$1];
        if (section is! Map) continue;
        for (final album in _resources(Map<String, dynamic>.from(section))) {
          final aAttrs = _attributes(album);
          final aTitle = (aAttrs['name'] as String?)?.trim();
          if (aTitle == null || aTitle.isEmpty) continue;
          if (!seen.add(aTitle.toLowerCase())) continue;
          final release = aAttrs['releaseDate'] as String?;
          final year = release != null && release.length >= 4
              ? int.tryParse(release.substring(0, 4))
              : null;
          final isSingle = aAttrs['isSingle'] == true;
          albums.add(
            PulsarAlbumSummary(
              mbid: album['id']?.toString() ?? '',
              title: aTitle,
              year: year,
              type: isSingle ? 'Single' : entry.$2,
              artworkUrl: resolveArtworkUrl(aAttrs['artwork'], size: 400),
            ),
          );
        }
      }
    }

    return PulsarEntityMetadata(
      urn: id != null ? 'apple_music:artist:$id' : null,
      title: (name != null && name.isNotEmpty) ? name : fallbackName,
      artworkUrl: artwork,
      genres: genres,
      albums: albums,
      releaseGroupCount: albums.length,
      bio: bio,
      bioSource: bio != null ? 'Apple Music' : null,
      externalLinks: [
        if (url != null && url.isNotEmpty)
          PulsarExternalLink(
            platform: 'apple_music',
            label: 'Apple Music',
            url: url,
          ),
      ],
    );
  }

  static PulsarEntityMetadata _parseCatalogAlbum(
    Map<String, dynamic> resource, {
    required String fallbackTitle,
  }) {
    final id = resource['id']?.toString();
    final attrs = _attributes(resource);
    final name = (attrs['name'] as String?)?.trim();
    final artistName = (attrs['artistName'] as String?)?.trim();
    final recordLabel = (attrs['recordLabel'] as String?)?.trim();
    final isSingle = attrs['isSingle'] == true;
    final artwork = resolveArtworkUrl(attrs['artwork']);
    final releaseDate = attrs['releaseDate'] as String?;
    final genres = _genreList(attrs['genreNames']);
    final note = _editorialNote(attrs['editorialNotes']);
    final url = attrs['url'] as String?;

    final tracks = <PulsarAlbumTrack>[];
    final relationships = resource['relationships'];
    final tracksSection = relationships is Map ? relationships['tracks'] : null;
    if (tracksSection is Map) {
      for (final track in _resources(
        Map<String, dynamic>.from(tracksSection),
      )) {
        final tAttrs = _attributes(track);
        final tTitle = (tAttrs['name'] as String?)?.trim();
        if (tTitle == null || tTitle.isEmpty) continue;
        tracks.add(
          PulsarAlbumTrack(
            title: tTitle,
            artist: (tAttrs['artistName'] as String?)?.trim(),
            disc: (tAttrs['discNumber'] as num?)?.toInt() ?? 1,
            position: (tAttrs['trackNumber'] as num?)?.toInt() ?? 0,
            lengthMs: (tAttrs['durationInMillis'] as num?)?.toInt() ?? 0,
          ),
        );
      }
    }

    return PulsarEntityMetadata(
      urn: id != null ? 'apple_music:album:$id' : null,
      title: (name != null && name.isNotEmpty) ? name : fallbackTitle,
      subtitle: artistName,
      caption: (recordLabel != null && recordLabel.isNotEmpty)
          ? recordLabel
          : (isSingle ? 'Single' : 'Album'),
      description: note,
      bio: note,
      bioSource: note != null ? 'Apple Music' : null,
      artworkUrl: artwork,
      releaseDate: releaseDate,
      genres: genres,
      creators: [
        if (artistName != null && artistName.isNotEmpty)
          PulsarCreatorCredit(name: artistName, role: 'artist'),
      ],
      tracks: tracks,
      externalLinks: [
        if (url != null && url.isNotEmpty)
          PulsarExternalLink(
            platform: 'apple_music',
            label: 'Apple Music',
            url: url,
          ),
      ],
    );
  }

  static Map<String, dynamic>? _pickBestArtist(
    List<Map<String, dynamic>> candidates,
    String targetName,
  ) {
    if (candidates.isEmpty) return null;
    final lower = targetName.trim().toLowerCase();
    for (final candidate in candidates) {
      final name = (_attributes(candidate)['name'] as String? ?? '')
          .trim()
          .toLowerCase();
      if (name == lower) return candidate;
    }
    return candidates.first;
  }

  static Map<String, dynamic>? _pickBestAlbum(
    List<Map<String, dynamic>> candidates, {
    required String title,
    String? artist,
  }) {
    if (candidates.isEmpty) return null;
    final lowerTitle = title.trim().toLowerCase();
    final lowerArtist = artist?.trim().toLowerCase();
    for (final candidate in candidates) {
      final attrs = _attributes(candidate);
      final name = (attrs['name'] as String? ?? '').trim().toLowerCase();
      final artistName = (attrs['artistName'] as String? ?? '')
          .trim()
          .toLowerCase();
      final titleOk = name == lowerTitle || name.contains(lowerTitle);
      final artistOk =
          lowerArtist == null ||
          lowerArtist.isEmpty ||
          artistName == lowerArtist ||
          artistName.contains(lowerArtist);
      if (titleOk && artistOk) return candidate;
    }
    return candidates.first;
  }

  static List<Map<String, dynamic>> _resources(Map<String, dynamic> body) {
    final data = body['data'];
    if (data is! List) return const [];
    return [
      for (final item in data)
        if (item is Map) Map<String, dynamic>.from(item),
    ];
  }

  static List<Map<String, dynamic>> _itunesResults(Object? data) {
    if (data is! Map) return const [];
    final results = data['results'];
    if (results is! List) return const [];
    return [
      for (final item in results)
        if (item is Map) Map<String, dynamic>.from(item),
    ];
  }

  static Map<String, dynamic> _attributes(Map<String, dynamic> resource) {
    final attrs = resource['attributes'];
    return attrs is Map ? Map<String, dynamic>.from(attrs) : const {};
  }

  static List<String> _genreList(Object? raw) {
    if (raw is! List) return const [];
    return [
      for (final g in raw)
        if (g is String) ?_cleanGenre(g),
    ];
  }

  static String? _cleanGenre(String? raw) {
    final trimmed = raw?.trim();
    if (trimmed == null || trimmed.isEmpty || trimmed == 'Music') return null;
    return trimmed;
  }

  static String? _editorialNote(Object? raw) {
    if (raw is! Map) return null;
    final text = (raw['standard'] ?? raw['short']) as String?;
    if (text == null || text.trim().isEmpty) return null;
    // Apple editorial notes occasionally include light HTML tags (`<i>`, `<br>`).
    return text
        .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
        .replaceAll(RegExp(r'<[^>]+>'), '')
        .trim();
  }
}
