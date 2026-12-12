import 'dart:async';

import '../http_cache.dart';
import '../lyrics.dart';
import '../lyrics_match.dart';
import '../lyrics_query.dart';
import '../lyrics_store.dart';
import '../models.dart';
import '../provider_options.dart';
import '../source.dart';
import '../track_identity.dart';
import 'plugin_host.dart';
import 'plugin_schema.dart';

/// A library implemented by an installed JS plugin.
///
/// Everything a provider knows arrives as JSON from [PluginHost.call] and is
/// mapped onto the neutral models here, so no screen ever learns a plugin's
/// vocabulary. The base capabilities are the ones every provider has: it
/// resolves playback URLs per request ([ResolvedStreamSource]), may carry
/// per-stream headers (Bilibili's CDN wants a `Referer`), curates shelves
/// ([CuratedSource]), and can search its catalogue ([CatalogueSource]).
/// Optional capabilities are added by [pluginSourceFor]: a provider that
/// declares the rating, store, similar or lyrics functions gets the matching
/// interface, so the UI never offers a heart or a store this plugin cannot
/// answer.
///
/// A read whose function the provider does not declare answers empty instead
/// of throwing: merged reads call every method, and a plugin that only streams
/// must not litter the landing page with failures. Only a declared function
/// that fails surfaces an error.
class PluginSource extends LibrarySource
    implements
        ResolvedStreamSource,
        VideoStreamSource,
        CuratedSource,
        CatalogueSource {
  PluginSource(this.config, {required this.host, this.missing = false});

  @override
  final SourceConfig config;

  /// Null on a platform without a plugin runtime; every read then reports the
  /// plugin as missing rather than crashing at resolve time.
  final PluginHost? host;

  /// The plugin this config names is not installed (a settings row that
  /// outlived it, or a backup restored onto a machine without it).
  final bool missing;

  /// Extra headers per song id, kept from [resolveStreamUri] until the stream
  /// is opened. Bounded: a queue position is resolved once and rarely again,
  /// so unbounded growth is the only real hazard.
  final Map<String, Map<String, String>> _streamHeaders = {};

  static const _kMaxHeaderEntries = 64;

  String get _providerId => config.auth['providerId'] ?? '';

  /// Overrides the stored `baseUrl`: that is the plugin's manifest id, which
  /// is not an address and must not be printed as one.
  @override
  String get addressLabel => '';

  /// The mark the provider declared in its manifest, read by the host.
  ///
  /// Read through [_provider] rather than stored on the config: an icon is a
  /// property of the installed plugin, so reinstalling it with a new mark
  /// updates every connection without touching the database.
  @override
  String? get iconSvg => _provider?.iconSvg;

  /// The settings this provider declared in its manifest.
  @override
  List<ProviderOption> get optionDefinitions => _provider?.options ?? const [];

  /// The provider this config was connected to, when its plugin still declares
  /// it. Null means the manifest changed under a stored config.
  PluginProvider? get _provider => host?.providers
      .where(
        (provider) =>
            provider.pluginId == config.baseUrl &&
            provider.providerId == _providerId,
      )
      .firstOrNull;

  /// Whether [fn] may be called. An unknown provider is asked anyway: the
  /// plugin's own answer is a better error than a silent empty one.
  bool _declares(String fn) => _provider?.declares(fn) ?? true;

  void _requireInstalled() {
    if (missing || host == null) {
      throw LibraryException(
        'This plugin is not installed.',
        messageKey: 'libraryPluginMissing',
      );
    }
  }

  /// The functions whose answers must never be replayed from the response
  /// cache: a draw that is meant to differ, a URL with an expiry, a login
  /// poll, and the account state a write has just changed.
  static const _uncached = {
    'randomSongs',
    'streamUri',
    'videoUri',
    'qrPrepare',
    'qrPoll',
    'isFavourite',
    'favouriteSongs',
    'editablePlaylists',
    'setFavourite',
    'addToPlaylist',
    'addToLibrary',
  };

  /// Calls [fn] on this connection's provider.
  Future<Map<String, dynamic>> _call(
    String fn, [
    Map<String, dynamic> args = const {},
    int maxRoundTrips = 8,
  ]) {
    _requireInstalled();
    return host!.call(
      pluginId: config.baseUrl,
      providerId: _providerId,
      fn: fn,
      args: args,
      auth: config.auth,
      baseUrl: config.baseUrl,
      options: config.options,
      // A provider's reads are listings; a random draw is the one function
      // whose answer is meant to differ on every call. Playback URLs are
      // minted with an expiry, so a cached HTTP answer can hand the player a
      // dead address.
      cachePolicy: _uncached.contains(fn)
          ? CachePolicy.none
          : CachePolicy.medium,
      maxRoundTrips: maxRoundTrips,
    );
  }

  /// An answer of `{ok: true, songs: [...]}`.
  Future<List<LibrarySong>> _songs(String fn, Map<String, dynamic> args) async {
    if (!_declares(fn)) return const [];
    final answer = await _call(fn, args);
    return _list(answer['songs']).map(_song).toList();
  }

  Future<List<LibraryAlbum>> _albums(
    String fn,
    Map<String, dynamic> args,
  ) async {
    if (!_declares(fn)) return const [];
    final answer = await _call(fn, args);
    return _list(answer['albums']).map(_album).toList();
  }

  // ---- reads ----------------------------------------------------------------

  @override
  Future<List<LibraryAlbum>> recentlyAdded({int limit = 50}) =>
      _albums('recentlyAdded', {'limit': limit});

  @override
  Future<List<LibraryAlbum>> albums({int limit = 60, int offset = 0}) =>
      _albums('albums', {'limit': limit, 'offset': offset});

  @override
  Future<LibraryAlbum?> album(String albumId) async {
    if (!_declares('album')) return null;
    final answer = await _call('album', {'albumId': albumId});
    final album = answer['album'];
    if (album is! Map) return null;
    return _album(album);
  }

  @override
  Future<List<LibrarySong>> albumSongs(String albumId) =>
      _songs('albumSongs', {'albumId': albumId});

  @override
  Future<List<LibraryArtist>> artists() async {
    if (!_declares('artists')) return const [];
    final answer = await _call('artists');
    return [
      for (final json in _list(answer['artists']))
        LibraryArtist(
          sourceId: id,
          id: _text(json['id']) ?? '',
          name: _text(json['name']) ?? '',
          artId: _text(json['artId']),
          albumCount: _int(json['albumCount']),
        ),
    ];
  }

  @override
  Future<List<LibraryAlbum>> artistAlbums(String artistId) =>
      _albums('artistAlbums', {'artistId': artistId});

  @override
  Future<List<LibraryPlaylist>> playlists() async {
    if (!_declares('playlists')) return const [];
    final answer = await _call('playlists');
    return [
      for (final json in _list(answer['playlists']))
        LibraryPlaylist(
          sourceId: id,
          id: _text(json['id']) ?? '',
          name: _text(json['name']) ?? '',
          owner: _text(json['owner']),
          songCount: _int(json['songCount']),
          duration: _duration(json['durationMs']),
          artId: _text(json['artId']),
        ),
    ];
  }

  @override
  Future<List<LibrarySong>> playlistSongs(String playlistId) =>
      _songs('playlistSongs', {'playlistId': playlistId});

  /// What this plugin holds that matches [query].
  ///
  /// A plugin that declares `search` answers its own library question; one
  /// that only declares `searchCatalogue` reaches the whole service, and the
  /// two questions then have one answer. The distinction matters for a cloud
  /// account (NetEase, YouTube Music): its catalogue search returns rows the
  /// account never added, which an "in your library" section must not show.
  @override
  Future<List<LibrarySong>> search(String query, {int limit = 40}) =>
      _declares('search')
      ? _songs('search', {'query': query, 'limit': limit})
      : searchCatalogue(query, limit: limit);

  /// The service's whole catalogue, held or not.
  @override
  Future<List<LibrarySong>> searchCatalogue(String query, {int limit = 40}) =>
      _songs(_declares('searchCatalogue') ? 'searchCatalogue' : 'search', {
        'query': query,
        'limit': limit,
      });

  @override
  Future<List<LibrarySong>> randomSongs({int size = 40}) =>
      _songs('randomSongs', {'size': size});

  @override
  Future<Lyrics> lyrics(LibrarySong song) async {
    if (!_declares('lyrics')) return Lyrics.empty;
    final answer = await _call('lyrics', {'song': song.toJson()});
    final lrc = _text(answer['lrc']);
    if (lrc == null || lrc.trim().isEmpty) return Lyrics.empty;
    final main = await parseLrcAsync(lrc);
    final translationRaw = _text(answer['translation']);
    if (translationRaw == null || translationRaw.trim().isEmpty) return main;
    final translation = await parseLrcAsync(translationRaw);
    return mergeLyricLayers(main: main, translation: translation);
  }

  // ---- playback -------------------------------------------------------------

  /// Never called: a plugin mints its URLs, so [`resolveStreamUri`] answers
  /// instead. Kept as a refusal rather than a guess, as NetEase's is.
  @override
  Uri streamUri(LibrarySong song) => throw const LibraryException(
    'Plugin tracks are streamed through a resolved URL.',
    messageKey: 'libraryPluginFailed',
  );

  @override
  Future<Uri> resolveStreamUri(LibrarySong song) async {
    if (!_declares('streamUri')) {
      throw const LibraryException(
        'This plugin does not stream tracks.',
        messageKey: 'libraryPluginFailed',
      );
    }
    final answer = await _call('streamUri', {'song': song.toJson()});

    // A provider that holds the track but will not licence it: the excerpt is
    // the answer, and the caller falls back through `findCopies` exactly as it
    // does for NetEase.
    final preview = _text(answer['previewUrl']);
    if (preview != null && preview.isNotEmpty) {
      throw PreviewOnlyException(
        Uri.parse(preview),
        'Only a preview is available.',
        messageKey: 'libraryPluginPreviewOnly',
      );
    }

    final url = _text(answer['url']);
    if (url == null || url.isEmpty) {
      throw const LibraryException(
        'The plugin did not return a stream.',
        messageKey: 'libraryPluginFailed',
      );
    }
    _rememberHeaders(song, answer['headers']);
    return Uri.parse(url);
  }

  void _rememberHeaders(LibrarySong song, Object? raw) {
    if (raw is! Map || raw.isEmpty) {
      _streamHeaders.remove(song.id);
      return;
    }
    if (_streamHeaders.length >= _kMaxHeaderEntries) _streamHeaders.clear();
    _streamHeaders[song.id] = {
      for (final entry in raw.entries)
        if (entry.value != null) '${entry.key}': '${entry.value}',
    };
  }

  @override
  Map<String, String> streamHeaders(LibrarySong song) =>
      _streamHeaders[song.id] ?? const {};

  /// A provider that declares `videoUri` can hand the player an audio+video
  /// URL. Providers without it simply have no video mode to offer.
  @override
  Future<ResolvedVideoStream?> resolveVideoStream(LibrarySong song) async {
    if (!_declares('videoUri')) return null;
    final answer = await _call('videoUri', {'song': song.toJson()});
    final url = _text(answer['url']);
    if (url == null || url.isEmpty) return null;
    final headers = answer['headers'];
    return ResolvedVideoStream(
      Uri.parse(url),
      headers: headers is Map
          ? {
              for (final entry in headers.entries)
                if (entry.value != null) '${entry.key}': '${entry.value}',
            }
          : const {},
      aspectRatio: _double(answer['aspectRatio']),
    );
  }

  @override
  Uri? artworkUri(String? artId, {int size = 600}) {
    if (artId == null || artId.isEmpty) return null;
    // The provider carries the cover URL it already knows, with an optional
    // `{size}` token: artwork has to answer synchronously, so it is data, never
    // a request.
    return Uri.tryParse(artId.replaceAll('{size}', '$size'));
  }

  // ---- curated --------------------------------------------------------------

  /// The shelves the provider curates, mapped from its own vocabulary.
  ///
  /// A plugin without `landingShelves` contributes none: the landing page is
  /// then the ordinary merged reads, exactly as before the capability existed.
  @override
  Future<List<LandingShelf>> landingShelves() async {
    if (!_declares('landingShelves')) return const [];
    try {
      final answer = await _call('landingShelves');
      return [
        for (final json in _list(answer['shelves']))
          LandingShelf(
            title: _text(json['title']) ?? '',
            sourceId: id,
            reason: _text(json['reason']),
            featured: json['featured'] == true,
            songs: _list(json['songs']).map(_song).toList(),
            albums: _list(json['albums']).map(_album).toList(),
            playlists: _list(json['playlists']).map(_playlist).toList(),
          ),
      ];
    } catch (error) {
      // A shelf is optional garnish; the row's own failure banner is the
      // place for a broken plugin, not every landing page.
      return const [];
    }
  }

  @override
  Future<LibraryDigest?> digest() async {
    if (!_declares('digest')) return null;
    try {
      final answer = await _call('digest');
      final tracks = _int(answer['tracks']);
      if (tracks == null) return null;
      return LibraryDigest(sourceId: id, libraryTracks: tracks);
    } catch (error) {
      // The row's failure banner is the place for a broken plugin; a digest is
      // optional garnish and must not add a second complaint.
      return null;
    }
  }

  // ---- favourites -----------------------------------------------------------

  Future<bool> isFavourite(LibrarySong song) async {
    if (!_declares('isFavourite')) return false;
    try {
      final answer = await _call('isFavourite', {'song': song.toJson()});
      return answer['value'] == true;
    } catch (error) {
      // A heart that cannot be read is not a refusal of the tap.
      return false;
    }
  }

  Future<void> setFavourite(LibrarySong song, {required bool value}) async {
    if (!_declares('setFavourite')) return;
    await _call('setFavourite', {'song': song.toJson(), 'value': value});
  }

  Future<List<LibrarySong>> favouriteSongs() => _declares('favouriteSongs')
      ? _call(
          'favouriteSongs',
          const {},
          64,
        ).then((answer) => _list(answer['songs']).map(_song).toList())
      : Future.value(const []);

  // ---- similar --------------------------------------------------------------

  Future<List<LibrarySong>> similarSongs(LibrarySong song, {int limit = 30}) =>
      _songs('similarSongs', {'song': song.toJson(), 'limit': limit});

  // ---- store ----------------------------------------------------------------

  Future<CatalogSearch> searchCatalog(String query, {int limit = 25}) async {
    if (!_declares('searchCatalog')) {
      return CatalogSearch(songs: await searchCatalogue(query, limit: limit));
    }
    final answer = await _call('searchCatalog', {
      'query': query,
      'limit': limit,
    });
    return CatalogSearch(
      songs: _list(answer['songs']).map(_song).toList(),
      albums: _list(answer['albums']).map(_album).toList(),
      playlists: _list(answer['playlists']).map(_playlist).toList(),
    );
  }

  Future<int> addToLibrary(CatalogKind kind, List<String> ids) async {
    if (ids.isEmpty || !_declares('addToLibrary')) return 0;
    final answer = await _call('addToLibrary', {'kind': kind.name, 'ids': ids});
    return _int(answer['added']) ?? 0;
  }

  Future<List<LibraryPlaylist>> editablePlaylists() async {
    if (!_declares('editablePlaylists')) return const [];
    final answer = await _call('editablePlaylists');
    return _list(answer['playlists']).map(_playlist).toList();
  }

  Future<void> addToPlaylist(LibraryPlaylist playlist, LibrarySong song) async {
    if (!_declares('addToPlaylist')) return;
    await _call('addToPlaylist', {
      'playlist': {'id': playlist.id, 'name': playlist.name},
      'song': song.toJson(),
    });
  }

  // ---- lyrics lookup --------------------------------------------------------

  double get weight => _provider?.lyricsWeight ?? LyricsWeights.other;

  /// Where a lyric this provider found is stored as having come from.
  ///
  /// The manifest names it (`netease` for the extracted NetEase provider);
  /// an unknown or absent name stays [LyricsOrigin.library], which is the
  /// honest label for a provider the app does not special-case.
  LyricsOrigin get _lyricsOrigin =>
      LyricsOrigin.values
          .where((origin) => origin.name == _provider?.lyricsOrigin)
          .firstOrNull ??
      LyricsOrigin.library;

  /// Finds words for a song this account does not necessarily hold.
  ///
  /// The provider answers catalogue rows (with the service's aliases and
  /// translated titles); the ranking is the app's own [matchLyrics], the same
  /// rule the built-in NetEase source uses. Keeping the ranking here means a
  /// plugin cannot make a different recording look like a match by ordering
  /// its own search results.
  Future<LyricsLookup> findLyrics(LyricsRequest song) async {
    if (!_declares('lyricCandidates')) return LyricsLookup.unknown;
    final title = song.title.trim();
    final credit = [song.artist, title]
        .whereType<String>()
        .map((part) => part.trim())
        .where((part) => part.isNotEmpty)
        .join(' ');
    if (credit.isEmpty) return LyricsLookup.missing;

    final identity = TrackIdentity.ofRequest(
      title: title,
      artist: song.artist,
      duration: song.duration,
    );
    final queries = [credit, if (title.isNotEmpty && title != credit) title];

    var ranked = const <({LibrarySong song, double confidence})>[];
    LibrarySong? lone;
    try {
      for (final query in queries) {
        final answer = await _call('lyricCandidates', {
          'query': query,
          'limit': 10,
        });
        final rows = <({LibrarySong song, List<String> titles})>[];
        for (final json in _list(answer['rows'])) {
          final raw = json['song'];
          if (raw is! Map) continue;
          rows.add((
            song: _song(raw),
            titles: [
              for (final title
                  in (json['titles'] is List
                      ? json['titles'] as List
                      : const []))
                if (title is String) title,
            ],
          ));
        }
        if (rows.length == 1) lone ??= rows.single.song;
        ranked = _rankLyrics(identity, rows);
        if (ranked.isNotEmpty) break;
      }
    } on LibraryException {
      // An expired session or a refusal is "could not ask", not "no such
      // lyric": caching it would blank every matching track.
      return LyricsLookup.unknown;
    }

    final single = lone;
    if (single != null && !ranked.any((row) => row.song.id == single.id)) {
      ranked = [...ranked, (song: single, confidence: 0.5)];
    }
    if (ranked.isEmpty) return LyricsLookup.missing;

    // A matched row can still carry no words; the next-best row is tried
    // before reporting a miss.
    for (final candidate in ranked.take(3)) {
      try {
        final found = await lyrics(candidate.song);
        if (found.isEmpty) continue;
        return LyricsLookup(
          result: LyricsHit(
            lyrics: found,
            origin: _lyricsOrigin,
            id: int.tryParse(candidate.song.id),
            accuracy: lyricsAccuracy(candidate.confidence),
          ),
          settled: true,
        );
      } on LibraryException {
        return LyricsLookup.unknown;
      }
    }
    return LyricsLookup.missing;
  }

  /// Free-text search for the manual lyrics picker.
  Future<List<LyricsCandidate>?> searchLyrics(String query) async {
    if (!_declares('lyricCandidates')) return null;
    final term = query.trim();
    if (term.isEmpty) return const [];
    final List<Map<dynamic, dynamic>> rows;
    try {
      final answer = await _call('lyricCandidates', {
        'query': term,
        'limit': 12,
      });
      rows = _list(answer['rows']);
    } on LibraryException {
      return null;
    }
    final candidates = <LyricsCandidate>[];
    for (final row in rows) {
      final raw = row['song'];
      if (raw is! Map) continue;
      final song = _song(raw);
      try {
        final found = await lyrics(song);
        if (found.isEmpty) continue;
        candidates.add(
          LyricsCandidate(
            id: int.tryParse(song.id),
            title: song.title,
            artistName: song.artist,
            albumName: song.album,
            origin: _lyricsOrigin,
            duration: song.duration == Duration.zero ? null : song.duration,
            lyrics: found,
          ),
        );
      } on LibraryException {
        return null;
      }
    }
    return candidates;
  }

  /// Rows that could be [wanted], best first, using the app's own identity
  /// rules so a plugin and a built-in source accept the same tag drift.
  List<({LibrarySong song, double confidence})> _rankLyrics(
    TrackIdentity wanted,
    List<({LibrarySong song, List<String> titles})> rows,
  ) {
    final scored = <({LibrarySong song, double score, double confidence})>[];
    for (final row in rows) {
      final match = matchLyrics(
        wanted,
        TrackIdentity.of(row.song),
        candidateTitles: row.titles,
        ignoreTitle: true,
      );
      if (match == null) continue;
      scored.add((
        song: row.song,
        score: match.score,
        confidence: match.confidence,
      ));
    }
    scored.sort((a, b) => b.score.compareTo(a.score));
    return [
      for (final row in scored) (song: row.song, confidence: row.confidence),
    ];
  }

  // ---- mapping --------------------------------------------------------------

  LibrarySong _song(Map<dynamic, dynamic> json) => LibrarySong(
    sourceId: id,
    id: _text(json['id']) ?? '',
    title: _text(json['title']) ?? '',
    artist: _text(json['artist']),
    artistId: _text(json['artistId']),
    album: _text(json['album']),
    albumId: _text(json['albumId']),
    artId: _text(json['artId']),
    artAspectRatio: _double(json['artAspectRatio']),
    videoAspectRatio: _double(json['videoAspectRatio']),
    duration: _duration(json['durationMs']),
    track: _int(json['track']),
    discNumber: _int(json['discNumber']),
    year: _int(json['year']),
    genre: _text(json['genre']),
  );

  LibraryAlbum _album(Map<dynamic, dynamic> json) => LibraryAlbum(
    sourceId: id,
    id: _text(json['id']) ?? '',
    name: _text(json['name']) ?? '',
    artist: _text(json['artist']),
    artistId: _text(json['artistId']),
    artId: _text(json['artId']),
    songCount: _int(json['songCount']),
    duration: _duration(json['durationMs']),
    year: _int(json['year']),
    genre: _text(json['genre']),
  );

  LibraryPlaylist _playlist(Map<dynamic, dynamic> json) => LibraryPlaylist(
    sourceId: id,
    id: _text(json['id']) ?? '',
    name: _text(json['name']) ?? '',
    owner: _text(json['owner']),
    songCount: _int(json['songCount']),
    duration: _duration(json['durationMs']),
    artId: _text(json['artId']),
  );
}

/// A plugin source with exactly the optional capabilities its provider declares.
///
/// Dart's type system is what the UI asks for a heart or a store; a single
/// class cannot implement an interface conditionally. These thin subclasses
/// inherit the same [PluginSource] body and only add the interface, so a
/// plugin that does not declare `isFavourite` is not a [RatedSource] at all
/// and the player never offers a heart that would write nothing.
PluginSource pluginSourceFor(
  SourceConfig config, {
  required PluginHost? host,
  bool missing = false,
}) {
  if (missing) return PluginSource(config, host: host, missing: true);
  final providerId = config.auth['providerId'] ?? '';
  final provider = host?.providers
      .where(
        (provider) =>
            provider.pluginId == config.baseUrl &&
            provider.providerId == providerId,
      )
      .firstOrNull;
  if (provider == null) return PluginSource(config, host: host);

  bool declares(String fn) => provider.declares(fn);
  final rated =
      declares('isFavourite') ||
      declares('setFavourite') ||
      declares('favouriteSongs');
  final store =
      rated &&
      (declares('searchCatalog') ||
          declares('addToLibrary') ||
          declares('editablePlaylists') ||
          declares('addToPlaylist'));
  final similar = declares('similarSongs');
  final lyrics = declares('lyricCandidates');

  if (store && similar && lyrics) {
    return _StoreSimilarLyricsPluginSource(config, host: host);
  }
  if (store && similar) {
    return _StoreSimilarPluginSource(config, host: host);
  }
  if (store && lyrics) {
    return _StoreLyricsPluginSource(config, host: host);
  }
  if (store) return _StorePluginSource(config, host: host);
  if (rated && similar && lyrics) {
    return _RatedSimilarLyricsPluginSource(config, host: host);
  }
  if (rated && similar) {
    return _RatedSimilarPluginSource(config, host: host);
  }
  if (rated && lyrics) {
    return _RatedLyricsPluginSource(config, host: host);
  }
  if (rated) return _RatedPluginSource(config, host: host);
  if (similar && lyrics) {
    return _SimilarLyricsPluginSource(config, host: host);
  }
  if (similar) return _SimilarPluginSource(config, host: host);
  if (lyrics) return _LyricsPluginSource(config, host: host);
  return PluginSource(config, host: host);
}

class _RatedPluginSource extends PluginSource implements RatedSource {
  _RatedPluginSource(super.config, {required super.host});
}

class _SimilarPluginSource extends PluginSource implements SimilarSource {
  _SimilarPluginSource(super.config, {required super.host});
}

class _LyricsPluginSource extends PluginSource implements LyricsQuerySource {
  _LyricsPluginSource(super.config, {required super.host});
}

class _StorePluginSource extends PluginSource implements ExtendableSource {
  _StorePluginSource(super.config, {required super.host});
}

class _RatedSimilarPluginSource extends PluginSource
    implements RatedSource, SimilarSource {
  _RatedSimilarPluginSource(super.config, {required super.host});
}

class _RatedLyricsPluginSource extends PluginSource
    implements RatedSource, LyricsQuerySource {
  _RatedLyricsPluginSource(super.config, {required super.host});
}

class _SimilarLyricsPluginSource extends PluginSource
    implements SimilarSource, LyricsQuerySource {
  _SimilarLyricsPluginSource(super.config, {required super.host});
}

class _RatedSimilarLyricsPluginSource extends PluginSource
    implements RatedSource, SimilarSource, LyricsQuerySource {
  _RatedSimilarLyricsPluginSource(super.config, {required super.host});
}

class _StoreSimilarPluginSource extends PluginSource
    implements ExtendableSource, SimilarSource {
  _StoreSimilarPluginSource(super.config, {required super.host});
}

class _StoreLyricsPluginSource extends PluginSource
    implements ExtendableSource, LyricsQuerySource {
  _StoreLyricsPluginSource(super.config, {required super.host});
}

class _StoreSimilarLyricsPluginSource extends PluginSource
    implements ExtendableSource, SimilarSource, LyricsQuerySource {
  _StoreSimilarLyricsPluginSource(super.config, {required super.host});
}

List<Map<dynamic, dynamic>> _list(Object? raw) => [
  for (final entry in raw is List ? raw : const [])
    if (entry is Map) entry,
];

String? _text(Object? raw) => switch (raw) {
  final String value => value,
  final num value => '$value',
  _ => null,
};

int? _int(Object? raw) => switch (raw) {
  final int value => value,
  final num value => value.round(),
  final String value => int.tryParse(value) ?? double.tryParse(value)?.round(),
  _ => null,
};

double? _double(Object? raw) => switch (raw) {
  final num value => value.toDouble(),
  final String value => double.tryParse(value),
  _ => null,
};

/// A missing length stays zero rather than null: [LibrarySong.duration] is not
/// optional, and a provider that does not know is better served by "unknown"
/// than by a number it made up.
Duration _duration(Object? raw) => Duration(milliseconds: _int(raw) ?? 0);
