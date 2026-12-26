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
import 'dart:ui' as ui;

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../pulsar/metadata.dart';
import '../pulsar/models.dart';
import 'apple_adapter.dart';
import 'apple_metadata_cache.dart';

const kItunesSearchApiRoot = 'https://itunes.apple.com';

class AppleCatalogMetadataClient {
  AppleCatalogMetadataClient({
    Dio? dio,
    this.developerTokenProvider,
    this.storefrontProvider,
    this.cache,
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

  /// Persistent TTL cache; null when the app has no database (or in tests
  /// exercising the network path). In-flight de-duplication below still
  /// coalesces concurrent lookups when there is no cache.
  final AppleMetadataCache? cache;
  final String _apiRoot;
  final String _itunesApiRoot;

  /// Only in-flight futures are kept in memory. Completed answers live in
  /// [cache], so a cold start reuses them while a transient failure is never
  /// pinned for the process lifetime.
  final Map<String, Future<PulsarEntityMetadata?>> _artistInflight = {};
  final Map<String, Future<PulsarEntityMetadata?>> _albumInflight = {};
  final Map<String, Future<String?>> _trackArtInflight = {};

  /// Confidence thresholds below which a search candidate is rejected rather
  /// than attached to the wrong artist, album, or cover.
  static const double artistMinConfidence = 0.72;
  static const double albumMinConfidence = 0.72;
  static const double trackMinConfidence = 0.72;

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

  static String _deviceLanguageCode() {
    try {
      final code = ui.PlatformDispatcher.instance.locale.languageCode
          .trim()
          .toLowerCase();
      return code.isEmpty ? 'en' : code;
    } catch (_) {
      return 'en';
    }
  }

  static String _effectiveLanguage(String? language) {
    final trimmed = language?.trim();
    return (trimmed != null && trimmed.isNotEmpty)
        ? trimmed.toLowerCase()
        : _deviceLanguageCode();
  }

  Future<T?> _coalesce<T extends Object>(
    Map<String, Future<T?>> inflight,
    String key,
    Future<T?> Function() run,
  ) {
    final existing = inflight[key];
    if (existing != null) return existing;
    late final Future<T?> future;
    future = run().whenComplete(() {
      if (identical(inflight[key], future)) inflight.remove(key);
    });
    inflight[key] = future;
    return future;
  }

  Future<T?> _cachedLookup<T extends Object>(
    String key, {
    required Future<_LookupResult<T>> Function() fetch,
    required Object? Function(T value) encode,
    required T? Function(Object? json) decode,
  }) async {
    final cache = this.cache;
    if (cache != null) {
      final entry = await cache.read(key);
      if (entry.found) {
        if (entry.value == null) return null;
        try {
          final decoded = decode(entry.value);
          if (decoded != null) return decoded;
        } catch (error) {
          debugPrint('[AppleMetadata] Unreadable cache entry ($key): $error');
        }
      }
    }
    final result = await fetch();
    if (cache != null && result.cacheable) {
      final value = result.value;
      await cache.write(
        key,
        value == null ? null : encode(value),
        hit: value != null,
      );
    }
    return result.value;
  }

  /// Fetches artist metadata (portrait artwork, genres, editorial notes,
  /// discography, Apple Music link) by [name] or [catalogId].
  ///
  /// Concurrent calls for the same lookup share one request; completed
  /// answers (including confirmed misses) live in the persistent TTL cache.
  Future<PulsarEntityMetadata?> fetchArtist({
    required String name,
    String? catalogId,
    String? language,
  }) {
    final trimmed = name.trim();
    if (trimmed.isEmpty && (catalogId == null || catalogId.isEmpty)) {
      return Future.value(null);
    }
    final lang = _effectiveLanguage(language);
    final id = (catalogId != null && RegExp(r'^\d+$').hasMatch(catalogId))
        ? catalogId
        : null;
    final key = id != null
        ? 'artist|id:$id|lang:$lang'
        : 'artist|q:${_normalizeForMatch(trimmed)}|lang:$lang';
    return _coalesce(
      _artistInflight,
      key,
      () => _cachedLookup(
        key,
        fetch: () => _fetchArtistUncached(
          name: trimmed,
          catalogId: catalogId,
          language: lang,
        ),
        encode: (value) => value.toJson(),
        decode: (json) => json is Map
            ? PulsarEntityMetadata.fromJson(Map<String, dynamic>.from(json))
            : null,
      ),
    );
  }

  Future<_LookupResult<PulsarEntityMetadata>> _fetchArtistUncached({
    required String name,
    String? catalogId,
    String? language,
  }) async {
    final sf = await _storefront();
    var failed = false;
    final token = await _developerToken();
    if (token != null) {
      final result = await _fetchCatalogArtist(
        token: token,
        storefront: sf,
        name: name,
        catalogId: catalogId,
        language: language,
      );
      if (result.value != null) return result;
      if (!result.cacheable) failed = true;
    }
    if (name.isEmpty) return _LookupResult(null, cacheable: !failed);
    final fallback = await _fetchItunesArtistFallback(name, country: sf);
    if (fallback.value != null) return fallback;
    return _LookupResult(null, cacheable: !failed && fallback.cacheable);
  }

  Future<_LookupResult<PulsarEntityMetadata>> _fetchCatalogArtist({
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
      final search = await _getCatalog(
        token,
        '/v1/catalog/$storefront/search',
        query: {
          'term': name,
          'types': 'artists',
          'limit': 5,
          if (language != null && language.isNotEmpty) 'l': language,
        },
      );
      if (search.failed) return const _LookupResult(null, cacheable: false);
      final results = search.body?['results'];
      final section = results is Map ? results['artists'] : null;
      final candidates = _resources(
        section is Map ? Map<String, dynamic>.from(section) : const {},
      );
      searchStub = _pickBestArtist(candidates, name);
      resolvedId = searchStub?['id']?.toString();
    }
    if (resolvedId == null || resolvedId.isEmpty) {
      return const _LookupResult(null);
    }

    final detail = await _getCatalog(
      token,
      '/v1/catalog/$storefront/artists/${Uri.encodeComponent(resolvedId)}',
      query: {
        'views': 'full-albums,singles,latest-release',
        'extend': 'editorialNotes',
        if (language != null && language.isNotEmpty) 'l': language,
      },
    );
    if (detail.failed && searchStub == null) {
      return const _LookupResult(null, cacheable: false);
    }
    final resource =
        _resources(detail.body ?? const {}).firstOrNull ?? searchStub;
    if (resource == null) {
      return _LookupResult(null, cacheable: !detail.failed);
    }
    return _LookupResult(
      _parseCatalogArtist(resource, fallbackName: name),
      cacheable: !detail.failed,
    );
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
      final response = await _getCatalog(
        token,
        '/v1/catalog/$sf/artists',
        query: {'ids': batch.join(',')},
      );
      if (response.failed) continue;
      for (final item in _resources(response.body ?? const {})) {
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
    int? trackCount,
  }) {
    final trimmedTitle = title.trim();
    final trimmedArtist = artist?.trim();
    if (trimmedTitle.isEmpty && (catalogId == null || catalogId.isEmpty)) {
      return Future.value(null);
    }
    final lang = _effectiveLanguage(language);
    final id = (catalogId != null && RegExp(r'^\d+$').hasMatch(catalogId))
        ? catalogId
        : null;
    final key = id != null
        ? 'album|id:$id|lang:$lang'
        : 'album|q:${_normalizeForMatch(trimmedTitle)}|${_normalizeForMatch(trimmedArtist ?? '')}|lang:$lang';
    return _coalesce(
      _albumInflight,
      key,
      () => _cachedLookup(
        key,
        fetch: () => _fetchAlbumUncached(
          title: trimmedTitle,
          artist: trimmedArtist,
          catalogId: catalogId,
          language: lang,
          trackCount: trackCount,
        ),
        encode: (value) => value.toJson(),
        decode: (json) => json is Map
            ? PulsarEntityMetadata.fromJson(Map<String, dynamic>.from(json))
            : null,
      ),
    );
  }

  Future<_LookupResult<PulsarEntityMetadata>> _fetchAlbumUncached({
    required String title,
    String? artist,
    String? catalogId,
    String? language,
    int? trackCount,
  }) async {
    final sf = await _storefront();
    var failed = false;
    final token = await _developerToken();
    if (token != null) {
      final result = await _fetchCatalogAlbum(
        token: token,
        storefront: sf,
        title: title,
        artist: artist,
        catalogId: catalogId,
        language: language,
        trackCount: trackCount,
      );
      if (result.value != null) return result;
      if (!result.cacheable) failed = true;
    }
    if (title.isEmpty) return _LookupResult(null, cacheable: !failed);
    final fallback = await _fetchItunesAlbumFallback(
      title: title,
      artist: artist,
      country: sf,
      trackCount: trackCount,
    );
    if (fallback.value != null) return fallback;
    return _LookupResult(null, cacheable: !failed && fallback.cacheable);
  }

  Future<_LookupResult<PulsarEntityMetadata>> _fetchCatalogAlbum({
    required String token,
    required String storefront,
    required String title,
    String? artist,
    String? catalogId,
    String? language,
    int? trackCount,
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
      final search = await _getCatalog(
        token,
        '/v1/catalog/$storefront/search',
        query: {
          'term': term,
          'types': 'albums',
          'limit': 5,
          if (language != null && language.isNotEmpty) 'l': language,
        },
      );
      if (search.failed) return const _LookupResult(null, cacheable: false);
      final results = search.body?['results'];
      final section = results is Map ? results['albums'] : null;
      final candidates = _resources(
        section is Map ? Map<String, dynamic>.from(section) : const {},
      );
      searchStub = _pickBestAlbum(
        candidates,
        title: title,
        artist: artist,
        trackCount: trackCount,
      );
      resolvedId = searchStub?['id']?.toString();
    }
    if (resolvedId == null || resolvedId.isEmpty) {
      return const _LookupResult(null);
    }

    final detail = await _getCatalog(
      token,
      '/v1/catalog/$storefront/albums/${Uri.encodeComponent(resolvedId)}',
      query: {
        'include': 'tracks,artists',
        if (language != null && language.isNotEmpty) 'l': language,
      },
    );
    if (detail.failed && searchStub == null) {
      return const _LookupResult(null, cacheable: false);
    }
    final resource =
        _resources(detail.body ?? const {}).firstOrNull ?? searchStub;
    if (resource == null) {
      return _LookupResult(null, cacheable: !detail.failed);
    }
    return _LookupResult(
      _parseCatalogAlbum(resource, fallbackTitle: title),
      cacheable: !detail.failed,
    );
  }

  /// Fetches a song's cover artwork URL by [title] and optional [artist] via
  /// the Apple Music Catalog (`types=songs`), falling back to the
  /// unauthenticated iTunes Search API (`entity=song`).
  ///
  /// [duration] and the optional [language] improve candidate disambiguation;
  /// an ambiguous match returns null rather than a cover for a different
  /// recording.
  Future<String?> fetchTrackArtwork({
    required String title,
    String? artist,
    Duration? duration,
    String? language,
  }) {
    final trimmedTitle = title.trim();
    final trimmedArtist = artist?.trim();
    if (trimmedTitle.isEmpty) return Future.value(null);
    final lang = _effectiveLanguage(language);
    final key =
        'track|q:${_normalizeForMatch(trimmedTitle)}|${_normalizeForMatch(trimmedArtist ?? '')}|lang:$lang';
    return _coalesce(
      _trackArtInflight,
      key,
      () => _cachedLookup(
        key,
        fetch: () => _fetchTrackArtworkUncached(
          title: trimmedTitle,
          artist: trimmedArtist,
          duration: duration,
          language: lang,
        ),
        encode: (value) => value,
        decode: (json) => json is String && json.isNotEmpty ? json : null,
      ),
    );
  }

  Future<_LookupResult<String>> _fetchTrackArtworkUncached({
    required String title,
    String? artist,
    Duration? duration,
    String? language,
  }) async {
    final term = [
      if (artist != null && artist.isNotEmpty) artist,
      title,
    ].join(' ');
    final sf = await _storefront();
    var failed = false;
    final token = await _developerToken();
    if (token != null) {
      final search = await _getCatalog(
        token,
        '/v1/catalog/$sf/search',
        query: {
          'term': term,
          'types': 'songs',
          'limit': 5,
          if (language != null && language.isNotEmpty) 'l': language,
        },
      );
      if (search.failed) {
        failed = true;
      } else {
        final results = search.body?['results'];
        final section = results is Map ? results['songs'] : null;
        final candidates = _resources(
          section is Map ? Map<String, dynamic>.from(section) : const {},
        );
        final best = _pickBestTrack(
          candidates,
          title: title,
          artist: artist,
          duration: duration,
        );
        final url = resolveArtworkUrl(_attributes(best ?? const {})['artwork']);
        if (url != null) return _LookupResult(url);
      }
    }
    final fallback = await _fetchItunesTrackArtworkFallback(
      title: title,
      artist: artist,
      country: sf,
      duration: duration,
    );
    if (fallback.value != null) return fallback;
    return _LookupResult(null, cacheable: !failed && fallback.cacheable);
  }

  Future<_LookupResult<String>> _fetchItunesTrackArtworkFallback({
    required String title,
    String? artist,
    String? country,
    Duration? duration,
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
          if (country != null && country.isNotEmpty)
            'country': country.toUpperCase(),
        },
      );
      final results = _itunesResults(response.data);
      if (results.isEmpty) return const _LookupResult(null);

      Map<String, dynamic>? best;
      var bestScore = 0.0;
      for (final row in results) {
        final score = _scoreTrack(
          title: title,
          artist: artist,
          duration: duration,
          candidateTitle: row['trackName'] as String? ?? '',
          candidateArtist: row['artistName'] as String? ?? '',
          candidateDuration: switch (row['trackTimeMillis']) {
            final num ms when ms > 0 => Duration(milliseconds: ms.toInt()),
            _ => null,
          },
        );
        if (score > bestScore) {
          bestScore = score;
          best = row;
        }
      }
      if (best == null || bestScore < trackMinConfidence) {
        return const _LookupResult(null);
      }
      final url = upscaleItunesArtwork(best['artworkUrl100'] as String?);
      return _LookupResult(url);
    } on DioException catch (error) {
      return _LookupResult(null, cacheable: !_isTransient(error));
    }
  }

  static Map<String, dynamic>? _pickBestTrack(
    List<Map<String, dynamic>> candidates, {
    required String title,
    String? artist,
    Duration? duration,
  }) {
    Map<String, dynamic>? best;
    var bestScore = 0.0;
    for (final candidate in candidates) {
      final attrs = _attributes(candidate);
      final score = _scoreTrack(
        title: title,
        artist: artist,
        duration: duration,
        candidateTitle: attrs['name'] as String? ?? '',
        candidateArtist: attrs['artistName'] as String? ?? '',
        candidateDuration: switch (attrs['durationInMillis']) {
          final num ms when ms > 0 => Duration(milliseconds: ms.toInt()),
          _ => null,
        },
      );
      if (score > bestScore) {
        bestScore = score;
        best = candidate;
      }
    }
    if (best == null || bestScore < trackMinConfidence) return null;
    return best;
  }

  Future<({Map<String, dynamic>? body, bool failed})> _getCatalog(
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
      if (data is Map) {
        return (body: Map<String, dynamic>.from(data), failed: false);
      }
      return (body: null, failed: true);
    } on DioException catch (error) {
      return (body: null, failed: _isTransient(error));
    }
  }

  /// A timeout or server/transport failure is not an empty catalog answer: it
  /// must not be written into the miss cache.
  static bool _isTransient(DioException error) {
    if (error.type != DioExceptionType.badResponse) return true;
    final status = error.response?.statusCode ?? 0;
    return status == 0 ||
        status == 401 ||
        status == 403 ||
        status == 408 ||
        status == 429 ||
        status >= 500;
  }

  // ── Unauthenticated iTunes Search API fallback ─────────────────────────

  Future<_LookupResult<PulsarEntityMetadata>> _fetchItunesArtistFallback(
    String name, {
    required String country,
  }) async {
    try {
      final response = await _dio.get<dynamic>(
        '$_itunesApiRoot/search',
        queryParameters: {
          'term': name,
          'media': 'music',
          'entity': 'album',
          'attribute': 'artistTerm',
          'limit': 10,
          if (country.isNotEmpty) 'country': country.toUpperCase(),
        },
      );
      final results = _itunesResults(response.data);
      if (results.isEmpty) return const _LookupResult(null);

      Map<String, dynamic>? bestRow;
      var bestScore = 0.0;
      for (final row in results) {
        final score = _artistConfidence(
          name,
          row['artistName'] as String? ?? '',
        );
        if (score > bestScore) {
          bestScore = score;
          bestRow = row;
        }
      }
      if (bestRow == null || bestScore < artistMinConfidence) {
        return const _LookupResult(null);
      }

      final artistName = (bestRow['artistName'] as String?)?.trim() ?? name;
      final chosenKey = _normalizeArtist(artistName);
      final matched = [
        for (final row in results)
          if (_normalizeArtist(row['artistName'] as String? ?? '') == chosenKey)
            row,
      ];
      final rows = matched.isEmpty ? [bestRow] : matched;
      final first = rows.first;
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

      return _LookupResult(
        PulsarEntityMetadata(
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
        ),
      );
    } on DioException catch (error) {
      return _LookupResult(null, cacheable: !_isTransient(error));
    }
  }

  Future<_LookupResult<PulsarEntityMetadata>> _fetchItunesAlbumFallback({
    required String title,
    String? artist,
    required String country,
    int? trackCount,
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
          if (country.isNotEmpty) 'country': country.toUpperCase(),
        },
      );
      final results = _itunesResults(response.data);
      if (results.isEmpty) return const _LookupResult(null);

      Map<String, dynamic>? best;
      var bestScore = 0.0;
      for (final row in results) {
        final score = _scoreAlbum(
          title: title,
          artist: artist,
          trackCount: trackCount,
          candidateTitle: row['collectionName'] as String? ?? '',
          candidateArtist: row['artistName'] as String?,
          candidateTrackCount: (row['trackCount'] as num?)?.toInt(),
        );
        if (score > bestScore) {
          bestScore = score;
          best = row;
        }
      }
      if (best == null || bestScore < albumMinConfidence) {
        return const _LookupResult(null);
      }

      final albumId = best['collectionId']?.toString();
      final albumTitle = (best['collectionName'] as String?)?.trim() ?? title;
      final albumArtist = (best['artistName'] as String?)?.trim() ?? artist;
      final releaseRaw = best['releaseDate'] as String?;
      final releaseDate = (releaseRaw != null && releaseRaw.length >= 10)
          ? releaseRaw.substring(0, 10)
          : releaseRaw;
      final genre = _cleanGenre(best['primaryGenreName'] as String?);
      final albumUrl = best['collectionViewUrl'] as String?;

      return _LookupResult(
        PulsarEntityMetadata(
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
        ),
      );
    } on DioException catch (error) {
      return _LookupResult(null, cacheable: !_isTransient(error));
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
    Map<String, dynamic>? best;
    var bestScore = 0.0;
    for (final candidate in candidates) {
      final name = _attributes(candidate)['name'] as String? ?? '';
      final score = _artistConfidence(targetName, name);
      if (score > bestScore) {
        bestScore = score;
        best = candidate;
      }
    }
    if (best == null || bestScore < artistMinConfidence) return null;
    return best;
  }

  static Map<String, dynamic>? _pickBestAlbum(
    List<Map<String, dynamic>> candidates, {
    required String title,
    String? artist,
    int? trackCount,
  }) {
    Map<String, dynamic>? best;
    var bestScore = 0.0;
    for (final candidate in candidates) {
      final attrs = _attributes(candidate);
      final score = _scoreAlbum(
        title: title,
        artist: artist,
        trackCount: trackCount,
        candidateTitle: attrs['name'] as String? ?? '',
        candidateArtist: attrs['artistName'] as String?,
        candidateTrackCount: (attrs['trackCount'] as num?)?.toInt(),
      );
      if (score > bestScore) {
        bestScore = score;
        best = candidate;
      }
    }
    if (best == null || bestScore < albumMinConfidence) return null;
    return best;
  }

  static double _scoreTrack({
    required String title,
    String? artist,
    Duration? duration,
    required String candidateTitle,
    required String candidateArtist,
    Duration? candidateDuration,
  }) {
    var weighted = 0.6 * _titleSimilarity(title, candidateTitle);
    var weights = 0.6;
    if (artist != null && artist.trim().isNotEmpty) {
      final artistScore = _artistConfidence(artist, candidateArtist);
      // An exact title by a different act is not the recording asked for.
      if (artistScore < artistMinConfidence) return 0;
      weighted += 0.3 * artistScore;
      weights += 0.3;
    }
    final expectedMs = duration?.inMilliseconds ?? 0;
    final candidateMs = candidateDuration?.inMilliseconds ?? 0;
    if (expectedMs > 0 && candidateMs > 0) {
      final delta = (expectedMs - candidateMs).abs();
      final tolerance = max(15000.0, expectedMs * 0.2);
      weighted += 0.1 * (1 - delta / tolerance).clamp(0.0, 1.0);
      weights += 0.1;
    }
    return weights == 0 ? 0 : weighted / weights;
  }

  static double _scoreAlbum({
    required String title,
    String? artist,
    int? trackCount,
    required String candidateTitle,
    String? candidateArtist,
    int? candidateTrackCount,
  }) {
    var weighted = 0.55 * _titleSimilarity(title, candidateTitle);
    var weights = 0.55;
    if (artist != null && artist.trim().isNotEmpty) {
      final artistScore = _artistConfidence(artist, candidateArtist ?? '');
      // The title alone is not enough: a tribute band or a different artist
      // with the same album name must not receive the artwork.
      if (artistScore < artistMinConfidence) return 0;
      weighted += 0.35 * artistScore;
      weights += 0.35;
    }
    if (trackCount != null &&
        trackCount > 0 &&
        candidateTrackCount != null &&
        candidateTrackCount > 0) {
      final diff = (trackCount - candidateTrackCount).abs();
      final tolerance = max(3, (trackCount * 0.35).round());
      weighted += 0.1 * (1 - diff / tolerance).clamp(0.0, 1.0);
      weights += 0.1;
    }
    return weights == 0 ? 0 : weighted / weights;
  }

  static double _artistConfidence(String target, String candidate) {
    final a = _normalizeArtist(target);
    final b = _normalizeArtist(candidate);
    if (a.isEmpty || b.isEmpty) return 0;
    return _similarityNormalized(a, b);
  }

  static const _variantTokens = {
    'remix',
    'cover',
    'live',
    'karaoke',
    'instrumental',
    'acoustic',
    'demo',
    'tribute',
    'slowed',
    'reverb',
    'nightcore',
    'mashup',
    'bootleg',
    'sped',
  };

  /// Although a remix/cover/live version shares the base title, it is not the
  /// recording the user asked about; demote candidates carrying extra variant
  /// qualifiers unless the query names the same version.
  static double _titleSimilarity(String target, String candidate) {
    final normalizedTarget = _normalizeForMatch(target);
    final normalizedCandidate = _normalizeForMatch(candidate);
    var score = _similarityNormalized(normalizedTarget, normalizedCandidate);
    if (score == 1) return score;
    final targetTokens = normalizedTarget.split(' ').toSet();
    final candidateTokens = normalizedCandidate.split(' ').toSet();
    final extraVariants = candidateTokens
        .difference(targetTokens)
        .intersection(_variantTokens);
    if (extraVariants.isNotEmpty) score *= 0.75;
    return score;
  }

  static double _similarityNormalized(String na, String nb) {
    if (na.isEmpty || nb.isEmpty) return 0;
    if (na == nb) return 1;
    final tokenScore = _dice(na.split(' ').toSet(), nb.split(' ').toSet());
    final charScore = _bigramDice(
      na.replaceAll(' ', ''),
      nb.replaceAll(' ', ''),
    );
    return (0.55 * tokenScore + 0.45 * charScore).clamp(0.0, 1.0);
  }

  static double _dice(Set<String> a, Set<String> b) {
    if (a.isEmpty || b.isEmpty) return 0;
    var overlap = 0;
    for (final token in a) {
      if (b.contains(token)) overlap++;
    }
    return 2 * overlap / (a.length + b.length);
  }

  static double _bigramDice(String a, String b) {
    if (a.isEmpty || b.isEmpty) return 0;
    if (a == b) return 1;
    if (a.length < 2 || b.length < 2) return 0;
    final counts = <String, int>{};
    for (var i = 0; i + 1 < a.length; i++) {
      final gram = a.substring(i, i + 2);
      counts[gram] = (counts[gram] ?? 0) + 1;
    }
    var overlap = 0;
    for (var i = 0; i + 1 < b.length; i++) {
      final gram = b.substring(i, i + 2);
      final remaining = counts[gram];
      if (remaining != null && remaining > 0) {
        overlap++;
        counts[gram] = remaining - 1;
      }
    }
    return 2 * overlap / ((a.length - 1) + (b.length - 1));
  }

  static const _artistCreditStop = {'feat', 'ft', 'featuring', 'with'};

  static String _normalizeArtist(String value) {
    final normalized = _normalizeForMatch(value);
    if (normalized.isEmpty) return normalized;
    final tokens = normalized.split(' ');
    final cut = tokens.indexWhere(_artistCreditStop.contains);
    if (cut > 0) return tokens.sublist(0, cut).join(' ');
    return normalized;
  }

  static const Map<String, String> _foldedLatin = {
    'à': 'a',
    'á': 'a',
    'â': 'a',
    'ã': 'a',
    'ä': 'a',
    'å': 'a',
    'ç': 'c',
    'è': 'e',
    'é': 'e',
    'ê': 'e',
    'ë': 'e',
    'ì': 'i',
    'í': 'i',
    'î': 'i',
    'ï': 'i',
    'ñ': 'n',
    'ò': 'o',
    'ó': 'o',
    'ô': 'o',
    'õ': 'o',
    'ö': 'o',
    'ø': 'o',
    'ù': 'u',
    'ú': 'u',
    'û': 'u',
    'ü': 'u',
    'ý': 'y',
    'ÿ': 'y',
    'ß': 'ss',
    'æ': 'ae',
    'œ': 'oe',
    'ł': 'l',
    'đ': 'd',
  };

  static String _normalizeForMatch(String value) {
    final lower = value.toLowerCase();
    final buffer = StringBuffer();
    var pendingSpace = false;
    for (final rune in lower.runes) {
      if ((rune >= 0x0300 && rune <= 0x036F) ||
          (rune >= 0x3099 && rune <= 0x309A)) {
        continue;
      }
      var r = rune;
      if (r >= 0xFF01 && r <= 0xFF5E) {
        r -= 0xFEE0;
      } else if (r == 0x3000) {
        r = 0x20;
      }
      if (r == 0x27 || r == 0x2018 || r == 0x2019) continue;
      if (r == 0x2D ||
          r == 0x2010 ||
          r == 0x2011 ||
          r == 0x2012 ||
          r == 0x2013 ||
          r == 0x2014) {
        pendingSpace = true;
        continue;
      }
      final folded = _foldedLatin[String.fromCharCode(r)];
      final text = folded ?? String.fromCharCode(r);
      var wroteWord = false;
      for (final char in text.runes) {
        if (!_isWordRune(char)) continue;
        if (pendingSpace && buffer.isNotEmpty) buffer.write(' ');
        buffer.writeCharCode(char);
        wroteWord = true;
      }
      if (wroteWord) {
        pendingSpace = false;
      } else {
        pendingSpace = true;
      }
    }
    return buffer.toString().trim();
  }

  static bool _isWordRune(int r) {
    if (r >= 0x30 && r <= 0x39) return true;
    if (r >= 0x61 && r <= 0x7A) return true;
    if (r >= 0x41 && r <= 0x5A) return true;
    if (r >= 0x00C0 && r <= 0x024F) return true;
    if (r >= 0x0370 && r <= 0x052F) return true;
    if (r >= 0x0590 && r <= 0x06FF) return true;
    if (r >= 0x0900 && r <= 0x0D7F) return true;
    if (r >= 0x3041 && r <= 0x3096) return true;
    if (r >= 0x30A1 && r <= 0x30FA) return true;
    if (r >= 0x3400 && r <= 0x4DBF) return true;
    if (r >= 0x4E00 && r <= 0x9FFF) return true;
    if (r >= 0xAC00 && r <= 0xD7A3) return true;
    return false;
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

/// One lookup's result plus whether it may be cached.
///
/// A transient network failure returns a null [value] with [cacheable] false,
/// so it is not written into the miss cache; a genuine empty answer is
/// cacheable for the miss TTL.
class _LookupResult<T> {
  const _LookupResult(this.value, {this.cacheable = true});

  final T? value;
  final bool cacheable;
}
