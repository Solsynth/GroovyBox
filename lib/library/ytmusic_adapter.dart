import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:web_cookie_auth/web_cookie_auth.dart';

import 'http.dart';
import 'http_cache.dart';
import 'lyrics.dart';
import 'models.dart';
import 'source.dart';

/// The default InnerTube API root for YouTube Music.
const kYoutubeMusicApiRoot = 'https://music.youtube.com/youtubei/v1';

/// The origin used for `SAPISIDHASH` signatures and InnerTube web headers.
const _kYoutubeMusicOrigin = 'https://music.youtube.com';

/// YouTube Music, read directly through InnerTube's HTTP API.
///
/// Supports both modes:
/// - **Guest / anonymous** (no cookie): catalog search, Explore, album/artist
///   browsing, radio/Up Next (`SimilarSource`), lyrics, home shelves, and
///   audio streaming (`ResolvedStreamSource`).
/// - **Signed-in** (browser `Cookie` header containing `SAPISID` or
///   `__Secure-3PAPISID`): everything above plus personal playlists, saved
///   albums, library artists, liked songs (`RatedSource`), and library/playlist
///   writes (`ExtendableSource`).
class YoutubeMusicAdapter implements OptionalCookieAdapter {
  /// [apiRoot] is injectable so tests can point at a local fake server.
  /// [webSignIn] is injectable so tests can simulate WebView sign-in.
  YoutubeMusicAdapter({String? apiRoot, this.webSignIn})
    : _apiRoot = apiRoot ?? kYoutubeMusicApiRoot;

  final String _apiRoot;
  final Future<String?> Function()? webSignIn;

  /// Whether native WebView sign-in is available on this platform.
  bool get supportsWebSignIn => webSignIn != null || WebCookieAuth.isSupported;

  /// Opens a WebView to `music.youtube.com` so the user can sign in and
  /// returns a connected [SourceConfig], or `null` if the user cancelled.
  Future<SourceConfig?> connectViaWebView({String baseUrl = ''}) async {
    final cookie = webSignIn != null
        ? await webSignIn!()
        : await WebCookieAuth.signInAndGetCookies(
            url: _kYoutubeMusicOrigin,
            targetHost: 'music.youtube.com',
            requiredCookieNames: const ['SAPISID', '__Secure-3PAPISID'],
            title: 'setupYoutubeMusicWebViewTitle'.tr(),
          );
    if (cookie == null || cookie.trim().isEmpty) return null;
    return connect(baseUrl: baseUrl, username: '', password: cookie);
  }

  @override
  LibraryKind get kind => LibraryKind.youtubeMusic;

  @override
  bool get isAvailable => true;

  @override
  bool get needsCredentials => false;

  @override
  String get setupNote => 'setupYoutubeMusicNote'.tr();

  @override
  String get cookieFieldLabel => 'setupYoutubeMusicCookieLabel'.tr();

  @override
  String get cookieFieldHint => 'setupYoutubeMusicCookieHint'.tr();

  @override
  Future<SourceConfig> connect({
    required String baseUrl,
    required String username,
    required String password,
  }) async {
    final root = baseUrl.trim().isEmpty ? _apiRoot : normalizeBaseUrl(baseUrl);
    final cookie = _normalizeCookie(password);

    if (cookie != null) {
      if (extractSapisid(cookie) == null) {
        throw const LibraryException(
          'The cookie does not contain SAPISID. Copy the full Cookie header '
          'from a signed-in music.youtube.com request.',
          messageKey: 'libraryYtMusicInvalidCookie',
        );
      }
      final probe = YoutubeMusicSource(
        SourceConfig(
          id: newSourceId(LibraryKind.youtubeMusic),
          kind: LibraryKind.youtubeMusic,
          baseUrl: root,
          displayName: 'YouTube Music',
          auth: {'cookie': cookie},
        ),
      );
      final account = await probe.accountName();
      if (account == null) {
        throw const LibraryException(
          'YouTube Music did not accept that cookie. Sign in again and copy a '
          'fresh Cookie header.',
          messageKey: 'libraryYtMusicSignedOut',
        );
      }
      return SourceConfig(
        id: probe.config.id,
        kind: LibraryKind.youtubeMusic,
        baseUrl: root,
        displayName: account,
        auth: {'cookie': cookie},
      );
    }

    // Guest mode: verify that InnerTube is reachable before saving.
    final config = SourceConfig(
      id: newSourceId(LibraryKind.youtubeMusic),
      kind: LibraryKind.youtubeMusic,
      baseUrl: root,
      displayName: 'YouTube Music',
    );
    await YoutubeMusicSource(config).verifyGuest();
    return config;
  }

  @override
  LibrarySource sourceFor(SourceConfig config, {ResponseCache? cache}) =>
      YoutubeMusicSource(config, cache: cache);

  static String? _normalizeCookie(String raw) {
    var value = raw.trim();
    if (value.isEmpty) return null;
    if (value.toLowerCase().startsWith('cookie:')) {
      value = value.substring('cookie:'.length).trim();
    }
    return value.isEmpty ? null : value;
  }
}

/// Extracts `SAPISID` (or `__Secure-3PAPISID`) from a raw `Cookie` header.
String? extractSapisid(String cookie) {
  String? fallback;
  for (final part in cookie.split(';')) {
    final eq = part.indexOf('=');
    if (eq <= 0) continue;
    final name = part.substring(0, eq).trim();
    final value = part.substring(eq + 1).trim();
    if (value.isEmpty) continue;
    if (name == 'SAPISID') return value;
    if (name == '__Secure-3PAPISID') fallback = value;
  }
  return fallback;
}

/// Builds YouTube's `SAPISIDHASH` authorization header value.
String buildSapisidHash(
  String sapisid, {
  String origin = _kYoutubeMusicOrigin,
  DateTime? now,
}) {
  final ts = ((now ?? DateTime.now()).millisecondsSinceEpoch ~/ 1000);
  final digest = sha1.convert(utf8.encode('$ts $sapisid $origin')).toString();
  return 'SAPISIDHASH ${ts}_$digest';
}

/// InnerTube client profile used for web browsing or direct stream resolution.
class _InnertubeClient {
  final String name;

  /// The numeric client id YouTube expects in `X-YouTube-Client-Name`.
  ///
  /// InnerTube checks this header together with the version below; without
  /// them a player request is treated as an unknown client and frequently
  /// answers `LOGIN_REQUIRED` ("Sign in to confirm you're not a bot") even
  /// though the same context works from a browser or yt-dlp.
  final int id;
  final String version;
  final String userAgent;
  final Map<String, dynamic> extraContext;

  /// Whether the signed-in cookie may be sent with this client.
  ///
  /// VISIONOS does not support cookies and can answer with a signed-in
  /// session's data if they are attached, so it is kept guest-only.
  final bool includeAuth;

  const _InnertubeClient({
    required this.name,
    required this.id,
    required this.version,
    required this.userAgent,
    this.extraContext = const {},
    this.includeAuth = false,
  });

  Map<String, dynamic> context({
    String hl = 'en',
    String gl = 'US',
    String? visitorData,
  }) => {
    'client': {
      'clientName': name,
      'clientVersion': version,
      'hl': hl,
      'gl': gl,
      'visitorData': ?visitorData,
      ...extraContext,
    },
  };
}

const _kWebRemixClient = _InnertubeClient(
  name: 'WEB_REMIX',
  id: 67,
  version: '1.20260707.12.00',
  userAgent:
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/135.0.0.0 Safari/537.36',
);

/// Player clients that return direct (non-ciphered) audio stream URLs from
/// `/player`, tried in order until one yields a playable audio format.
///
/// Mirrors yt-dlp's current unauth/signed-in defaults instead of the old
/// mobile clients: VISIONOS needs no JavaScript or PO token, and TVHTML5 /
/// ANDROID_MUSIC cover signed-in uploads. IOS and ANDROID_VR are deliberately
/// absent — YouTube now requires a GVS PO token for their media URLs, so the
/// player response can look fine while the following `googlevideo.com` open
/// returns 403.
const _kPlayerClients = [
  _InnertubeClient(
    name: 'VISIONOS',
    id: 101,
    version: '1.02',
    userAgent:
        'Mozilla/5.0 (Macintosh; Intel Mac OS X 15_7_3) AppleWebKit/605.1.15 '
        '(KHTML, like Gecko) Version/26.0 Safari/605.1.15',
    extraContext: {
      'deviceMake': 'Apple',
      'deviceModel': 'RealityDevice17,1',
      'userAgent':
          'Mozilla/5.0 (Macintosh; Intel Mac OS X 15_7_3) '
          'AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 '
          'Safari/605.1.15',
      'osName': 'visionOS',
      'osVersion': '26.5.23O471',
    },
  ),
  _InnertubeClient(
    name: 'TVHTML5',
    id: 7,
    version: '5.20260707',
    userAgent:
        'Mozilla/5.0 (SMART-TV; Linux; Tizen 2.4.0) AppleWebKit/538.1 '
        '(KHTML, like Gecko) Version/2.4.0 TV Safari/538.1',
    extraContext: {
      'deviceMake': 'Samsung',
      'deviceModel': 'UKS9800',
      'userAgent':
          'Mozilla/5.0 (SMART-TV; Linux; Tizen 2.4.0) AppleWebKit/538.1 '
          '(KHTML, like Gecko) Version/2.4.0 TV Safari/538.1',
      'osName': 'Tizen',
      'osVersion': '2.4.0',
    },
    includeAuth: true,
  ),
  _InnertubeClient(
    name: 'ANDROID_MUSIC',
    id: 21,
    version: '8.10.52',
    userAgent:
        'com.google.android.apps.youtube.music/8.10.52 '
        '(Linux; U; Android 14) gzip',
    extraContext: {
      'osName': 'Android',
      'osVersion': '14',
      'androidSdkVersion': 34,
    },
    includeAuth: true,
  ),
];

/// The one client that still answers regular videos with a muxed
/// audio+video format. VisionOS gives separate DASH tracks, which libmpv
/// cannot pair; the video mode needs one URL that carries both.
const _kVideoClient = _InnertubeClient(
  name: 'ANDROID',
  id: 3,
  version: '21.26.364',
  userAgent: 'com.google.android.youtube/21.26.364 (Linux; U; Android 11) gzip',
  extraContext: {
    'androidSdkVersion': 30,
    'userAgent':
        'com.google.android.youtube/21.26.364 (Linux; U; Android 11) gzip',
    'osName': 'Android',
    'osVersion': '11',
  },
);

/// InnerTube search `params` values for specific entity filters.
const _kSearchSongsParams = 'EgWKAQIIAWoKEAkQBRAKEAMQBA%3D%3D';
const _kSearchAlbumsParams = 'EgWKAQIYAWoKEAkQBRAKEAMQBA%3D%3D';
const _kSearchPlaylistsParams = 'EgeKAQQoAEABagoQAxAEEAkQChAF';
const _kSearchLibraryParams = 'agIYAw%3D%3D';

/// One YouTube Music connection (either guest or signed-in).
class YoutubeMusicSource extends LibrarySource
    implements
        RatedSource,
        CuratedSource,
        ResolvedStreamSource,
        VideoStreamSource,
        ExtendableSource,
        SimilarSource {
  YoutubeMusicSource(this.config, {ResponseCache? cache})
    : _apiRoot = config.baseUrl.isEmpty ? kYoutubeMusicApiRoot : config.baseUrl,
      _cookie = _nonEmpty(config.auth['cookie']),
      _dio = Dio(
        BaseOptions(
          connectTimeout: const Duration(seconds: 12),
          receiveTimeout: const Duration(seconds: 25),
          responseType: ResponseType.json,
        ),
      ) {
    if (cache != null) {
      _dio.interceptors.add(cache.interceptorFor(config.id));
    }
  }

  @override
  final SourceConfig config;

  final String _apiRoot;
  final String? _cookie;
  final Dio _dio;

  /// Whether this connection carries a signed-in YouTube Music cookie.
  bool get isSignedIn => _cookie != null && extractSapisid(_cookie) != null;

  /// Direct API connection has no user-typed server address to display.
  @override
  String get addressLabel => '';

  /// Cached resolved stream URLs with expiry timestamps.
  final Map<String, ({Uri uri, Map<String, String> headers, DateTime expires})>
  _streamCache = {};

  /// Last headers for each song, read synchronously by [streamHeaders].
  final Map<String, Map<String, String>> _streamHeaders = {};

  static const _kMaxStreamCacheEntries = 64;

  /// Cached liked video IDs for fast [isFavourite] checks.
  Set<String>? _likedIds;
  DateTime _likedAt = DateTime.fromMillisecondsSinceEpoch(0);

  /// Anonymous visitor identity InnerTube hands out per session.
  ///
  /// Player requests without one are increasingly answered with
  /// `LOGIN_REQUIRED` ("Sign in to confirm you're not a bot"), even when the
  /// client headers and context are otherwise valid. yt-dlp attaches the
  /// visitor id from its webpage config to every API call; we mint one from
  /// `/visitor_id`, which is the same value in a much smaller response.
  String? _visitorData;
  Future<String?>? _visitorDataLoading;
  DateTime? _visitorDataFailedAt;

  // ---- HTTP layer -----------------------------------------------------------

  Map<String, String> _headersFor(
    _InnertubeClient client, {
    bool includeAuth = true,
    String? visitorData,
  }) {
    final headers = <String, String>{
      'Content-Type': 'application/json',
      'User-Agent': client.userAgent,
      'Origin': _kYoutubeMusicOrigin,
      'Referer': '$_kYoutubeMusicOrigin/',
      'X-Origin': _kYoutubeMusicOrigin,
      // InnerTube uses these to look up the client profile. Omitting them
      // makes `/player` answer `LOGIN_REQUIRED` for many tracks, while the
      // stream URL it did return is then refused by googlevideo.
      'X-YouTube-Client-Name': '${client.id}',
      'X-YouTube-Client-Version': client.version,
      'X-Goog-Visitor-Id': ?visitorData,
    };
    if (includeAuth && _cookie != null) {
      final sapisid = extractSapisid(_cookie);
      if (sapisid != null) {
        headers['Cookie'] = _cookie;
        headers['Authorization'] = buildSapisidHash(sapisid);
        headers['X-Goog-AuthUser'] = '0';
      }
    }
    return headers;
  }

  /// The visitor identity for this source, minted once (and after a failure
  /// not retried immediately, so an offline start does not add a doomed
  /// `/visitor_id` round trip to every later request).
  Future<String?> _ensureVisitorData() {
    final ready = _visitorData;
    if (ready != null) return Future.value(ready);
    final failedAt = _visitorDataFailedAt;
    if (failedAt != null &&
        DateTime.now().difference(failedAt) < const Duration(minutes: 5)) {
      return Future.value(null);
    }
    return _visitorDataLoading ??= _fetchVisitorData().whenComplete(
      () => _visitorDataLoading = null,
    );
  }

  Future<String?> _fetchVisitorData() async {
    try {
      final response = await _dio.post<dynamic>(
        '$_apiRoot/visitor_id',
        queryParameters: const {'prettyPrint': 'false'},
        data: {'context': _kWebRemixClient.context()},
        options: Options(
          headers: _headersFor(_kWebRemixClient, includeAuth: false),
          extra: {kCachePolicyExtra: CachePolicy.none},
        ),
      );
      final data = response.data;
      final visitor = data is Map
          ? _dig(data, ['responseContext', 'visitorData'])
          : null;
      if (visitor is String && visitor.isNotEmpty) {
        _visitorData = visitor;
        _visitorDataFailedAt = null;
        return visitor;
      }
    } catch (_) {
      // Not fatal: the request still goes out, and a later source request
      // retries after the cooldown above.
    }
    _visitorDataFailedAt = DateTime.now();
    return null;
  }

  Future<Map<String, dynamic>> _post(
    String endpoint,
    Map<String, dynamic> body, {
    _InnertubeClient client = _kWebRemixClient,
    bool includeAuth = true,
    bool cacheable = true,
    bool mutating = false,
  }) async {
    final visitorData = await _ensureVisitorData();
    final payload = <String, dynamic>{
      'context': client.context(visitorData: visitorData),
      ...body,
    };
    final options = Options(
      headers: _headersFor(
        client,
        includeAuth: includeAuth,
        visitorData: visitorData,
      ),
      extra: switch ((cacheable, mutating)) {
        (_, true) => {
          kCachePolicyExtra: CachePolicy.none,
          kCacheMutationExtra: true,
        },
        (false, _) => {kCachePolicyExtra: CachePolicy.none},
        _ => null,
      },
    );
    final Response<dynamic> response;
    try {
      response = await _dio.post<dynamic>(
        '$_apiRoot/$endpoint',
        queryParameters: const {'prettyPrint': 'false'},
        data: payload,
        options: options,
      );
    } on DioException catch (error) {
      if (error.response?.statusCode == 401 ||
          error.response?.statusCode == 403) {
        throw const LibraryException(
          'This YouTube Music account is not signed in. Connect it again from Settings.',
          code: 401,
          messageKey: 'libraryYtMusicSignedOut',
        );
      }
      throw describeDioError(error);
    }
    final data = response.data;
    if (data is! Map) {
      throw const LibraryException(
        'Malformed YouTube Music response.',
        messageKey: 'libraryMalformedResponse',
      );
    }
    return Map<String, dynamic>.from(data);
  }

  /// Verifies guest connectivity against InnerTube.
  Future<void> verifyGuest() async {
    await _post(
      'browse',
      const {'browseId': 'FEmusic_home'},
      includeAuth: false,
      cacheable: false,
    );
  }

  /// Returns the signed-in Google account display name, or null when the
  /// cookie is rejected or anonymous.
  Future<String?> accountName() async {
    if (!isSignedIn) return null;
    final body = await _post('account/account_menu', const {
      'deviceTheme': 'DEVICE_THEME_SELECTED',
    }, cacheable: false);
    final actions = body['actions'];
    if (actions is! List) return null;
    for (final action in actions) {
      if (action is! Map) continue;
      final renderer = _dig(action, [
        'openPopupAction',
        'popup',
        'multiPageMenuRenderer',
        'header',
        'activeAccountHeaderRenderer',
      ]);
      if (renderer is Map) {
        final name = _runsText(renderer['accountName']);
        if (name != null && name.isNotEmpty) return name;
      }
    }
    return null;
  }

  void _requireSignedIn() {
    if (!isSignedIn) {
      throw const LibraryException(
        'Sign in to YouTube Music with a cookie in Settings to use this feature.',
        messageKey: 'libraryYtMusicSignInRequired',
      );
    }
  }

  // ---- library reads --------------------------------------------------------

  @override
  Future<List<LibraryPlaylist>> playlists() async {
    if (!isSignedIn) return const [];
    final body = await _post('browse', const {
      'browseId': 'FEmusic_liked_playlists',
    });
    return _extractPlaylists(body);
  }

  @override
  Future<List<LibrarySong>> playlistSongs(String playlistId) async {
    final browseId = playlistId.startsWith('VL') ? playlistId : 'VL$playlistId';
    final body = await _post('browse', {'browseId': browseId});
    return _extractSongs(body);
  }

  @override
  Future<List<LibraryAlbum>> albums({int limit = 60, int offset = 0}) async {
    if (!isSignedIn) return const [];
    final body = await _post('browse', const {
      'browseId': 'FEmusic_liked_albums',
    });
    final all = _extractAlbums(body);
    if (offset >= all.length) return const [];
    return all.skip(offset).take(limit).toList();
  }

  @override
  Future<List<LibraryAlbum>> recentlyAdded({int limit = 50}) async {
    if (!isSignedIn) return const [];
    return albums(limit: limit);
  }

  @override
  Future<LibraryAlbum?> album(String albumId) async {
    final body = await _post('browse', {'browseId': albumId});
    final header =
        _dig(body, ['header', 'musicDetailHeaderRenderer']) ??
        _dig(body, ['header', 'musicResponsiveHeaderRenderer']) ??
        _findFirstMap(body, 'musicResponsiveHeaderRenderer') ??
        _findFirstMap(body, 'musicDetailHeaderRenderer');
    if (header is! Map) return null;
    final name = _runsText(header['title']);
    if (name == null || name.isEmpty) return null;
    final subtitleRuns = _runsList(header['subtitle']);
    final strapline = _runsText(header['straplineTextOne']);
    final artist = strapline ?? _subtitleArtist(subtitleRuns);
    final year = _extractYear(subtitleRuns);
    final artId = _bestThumbnailUrl(
      header['thumbnail'] ??
          _dig(header, ['thumbnail', 'croppedSquareThumbnailRenderer']),
    );
    return LibraryAlbum(
      sourceId: id,
      id: albumId,
      name: name,
      artist: artist,
      duration: Duration.zero,
      artId: artId,
      year: year,
    );
  }

  @override
  Future<List<LibrarySong>> albumSongs(String albumId) async {
    final body = await _post('browse', {'browseId': albumId});
    final header =
        _dig(body, ['header', 'musicDetailHeaderRenderer']) ??
        _dig(body, ['header', 'musicResponsiveHeaderRenderer']) ??
        _findFirstMap(body, 'musicResponsiveHeaderRenderer') ??
        _findFirstMap(body, 'musicDetailHeaderRenderer');
    final albumName = header is Map ? _runsText(header['title']) : null;
    final albumArtist = header is Map
        ? (_runsText(header['straplineTextOne']) ??
              _subtitleArtist(_runsList(header['subtitle'])))
        : null;
    final albumArt = header is Map
        ? _bestThumbnailUrl(header['thumbnail'])
        : null;
    final rawSongs = _extractSongs(body);
    return [
      for (var i = 0; i < rawSongs.length; i++)
        LibrarySong(
          sourceId: id,
          id: rawSongs[i].id,
          title: rawSongs[i].title,
          artist: rawSongs[i].artist ?? albumArtist,
          artistId: rawSongs[i].artistId,
          album: rawSongs[i].album ?? albumName,
          albumArtist: rawSongs[i].albumArtist ?? albumArtist,
          albumId: rawSongs[i].albumId ?? albumId,
          duration: rawSongs[i].duration,
          track: rawSongs[i].track ?? (i + 1),
          discNumber: rawSongs[i].discNumber,
          year: rawSongs[i].year,
          genre: rawSongs[i].genre,
          artId: rawSongs[i].artId ?? albumArt,
        ),
    ];
  }

  @override
  Future<List<LibraryArtist>> artists() async {
    if (!isSignedIn) return const [];
    final body = await _post('browse', const {
      'browseId': 'FEmusic_library_corpus_track_artists',
    });
    final found = _extractArtists(body);
    if (found.isNotEmpty) return found;
    final fallback = await _post('browse', const {
      'browseId': 'FEmusic_liked_artists',
    });
    return _extractArtists(fallback);
  }

  @override
  Future<List<LibraryAlbum>> artistAlbums(String artistId) async {
    final body = await _post('browse', {'browseId': artistId});
    return _extractAlbums(body);
  }

  /// Searches the user's library when signed in, or falls back to the catalog
  /// when connected as a guest (a guest connection has no personal library).
  @override
  Future<List<LibrarySong>> search(String query, {int limit = 40}) async {
    final term = query.trim();
    if (term.isEmpty) return const [];
    if (!isSignedIn) return searchCatalogue(term, limit: limit);
    final body = await _post('search', {
      'query': term,
      'params': _kSearchLibraryParams,
    });
    return _extractSongs(body).take(limit).toList();
  }

  @override
  Future<List<LibrarySong>> searchCatalogue(
    String query, {
    int limit = 40,
  }) async {
    final term = query.trim();
    if (term.isEmpty) return const [];
    final body = await _post('search', {
      'query': term,
      'params': _kSearchSongsParams,
    });
    return _extractSongs(body).take(limit).toList();
  }

  @override
  Future<List<LibrarySong>> randomSongs({int size = 40}) async {
    final body = await _post('browse', const {
      'browseId': 'FEmusic_home',
    }, cacheable: false);
    final songs = _extractSongs(body)..shuffle();
    return songs.take(size).toList();
  }

  // ---- lyrics ---------------------------------------------------------------

  @override
  Future<Lyrics> lyrics(LibrarySong song) async {
    // The uploader's own captions (subtitles) are the song's lyrics with the
    // timings a synced view needs. They are usually the best answer when the
    // video has them; the YT Music lyrics page is plain text and has no clock.
    final subtitles = await _subtitleLyrics(song);
    final manual = subtitles.manual;
    if (manual != null) return manual;

    final browsed = await _browsedLyrics(song);
    if (!browsed.isEmpty) return browsed;

    // Auto-generated captions are the last resort: less accurate than the
    // lyrics page, but timed, and better than nothing when the page has none.
    return subtitles.auto ?? Lyrics.empty;
  }

  Future<Lyrics> _browsedLyrics(LibrarySong song) async {
    final next = await _post('next', {'videoId': song.id, 'isAudioOnly': true});
    final lyricsBrowseId = _findLyricsBrowseId(next);
    if (lyricsBrowseId == null) return Lyrics.empty;
    final body = await _post('browse', {'browseId': lyricsBrowseId});
    final text = _extractLyricsText(body);
    if (text == null || text.trim().isEmpty) return Lyrics.empty;
    final lines = [
      for (final line in text.split('\n'))
        if (line.trim().isNotEmpty) LyricLine(Duration.zero, line.trim()),
    ];
    return lines.isEmpty ? Lyrics.empty : Lyrics(lines: lines, synced: false);
  }

  /// Lyrics read from the video's caption tracks, split by whether they are the
  /// uploader's own (manual) or machine-generated (`asr`).
  ///
  /// One `/player` answer per source is enough: the caption list lives beside
  /// `streamingData`, and a client that cannot answer the next one is tried,
  /// because the caption list is only there when playback resolves at all.
  Future<({Lyrics? manual, Lyrics? auto})> _subtitleLyrics(
    LibrarySong song,
  ) async {
    for (final client in _kPlayerClients) {
      final Map<String, dynamic> body;
      try {
        body = await _post(
          'player',
          {'videoId': song.id, 'contentCheckOk': true, 'racyCheckOk': true},
          client: client,
          includeAuth: false,
          cacheable: false,
        );
      } catch (_) {
        continue;
      }
      final tracks = _captionTracks(body);
      if (tracks.isEmpty) {
        // A playable video without captions has none on any client; only an
        // unplayable answer is worth asking the next client about.
        if (_dig(body, ['playabilityStatus', 'status']) == 'OK') {
          return (manual: null, auto: null);
        }
        continue;
      }

      Map<String, dynamic>? manualTrack;
      Map<String, dynamic>? autoTrack;
      for (final track in tracks) {
        if (track['kind'] == 'asr') {
          autoTrack ??= track;
        } else {
          // The list is ordered by the uploader's preference, so the first
          // manual track is the one the video itself offers first.
          manualTrack ??= track;
        }
      }

      final manual = manualTrack == null
          ? null
          : await _captionLyrics(manualTrack);
      if (manual != null) return (manual: manual, auto: null);
      final auto = autoTrack == null ? null : await _captionLyrics(autoTrack);
      return (manual: null, auto: auto);
    }
    return (manual: null, auto: null);
  }

  static List<Map<String, dynamic>> _captionTracks(Map<String, dynamic> body) {
    final renderer = _dig(body, [
      'captions',
      'playerCaptionsTracklistRenderer',
    ]);
    if (renderer is! Map) return const [];
    final tracks = renderer['captionTracks'];
    if (tracks is! List) return const [];
    return [
      for (final track in tracks)
        if (track is Map &&
            track['baseUrl'] is String &&
            (track['baseUrl'] as String).isNotEmpty)
          Map<String, dynamic>.from(track),
    ];
  }

  Future<Lyrics?> _captionLyrics(Map<String, dynamic> track) async {
    final uri = Uri.tryParse(track['baseUrl'] as String);
    if (uri == null) return null;
    final lines = await _fetchCaptionLines(uri);
    if (lines.length < 2) return null;
    return Lyrics(
      lines: lines,
      synced: true,
      language: track['languageCode'] as String?,
    );
  }

  Future<List<LyricLine>> _fetchCaptionLines(Uri uri) async {
    try {
      final response = await _dio.get<String>(
        uri.toString(),
        options: Options(
          responseType: ResponseType.plain,
          // The URL carries its own signature and expiry; a library-wide
          // cache entry would outlive it.
          extra: const {kCachePolicyExtra: CachePolicy.none},
        ),
      );
      final body = response.data;
      if (body == null || body.isEmpty) return const [];
      return _parseTimedText(body);
    } catch (_) {
      // A caption track that will not load is a missing lyric, not a failed
      // playback: the caller falls back to the lyrics page.
      return const [];
    }
  }

  /// Reads a `timedtext` answer — format 3 XML, WebVTT or JSON3 — into lines.
  ///
  /// The same endpoint returns whichever format the URL asked for, so all
  /// three are accepted rather than betting on one.
  static List<LyricLine> _parseTimedText(String body) {
    final trimmed = body.trimLeft();
    if (trimmed.startsWith('{')) {
      try {
        final json = jsonDecode(body);
        if (json is Map<String, dynamic>) return _parseJson3Captions(json);
      } catch (_) {
        // Not JSON after all: fall through to the text parsers below.
      }
    }

    final lines = <LyricLine>[];
    final pattern = RegExp(r'<p\b([^>]*)>([\s\S]*?)</p>');
    for (final match in pattern.allMatches(body)) {
      final start = int.tryParse(
        RegExp(r'\bt="(\d+)"').firstMatch(match.group(1) ?? '')?.group(1) ?? '',
      );
      if (start == null) continue;
      _addCaptionLine(
        lines,
        Duration(milliseconds: start),
        match.group(2) ?? '',
      );
    }
    if (lines.isNotEmpty) return lines;

    return _parseVttCaptions(body);
  }

  static List<LyricLine> _parseJson3Captions(Map<String, dynamic> json) {
    final lines = <LyricLine>[];
    final events = json['events'];
    if (events is! List) return lines;
    for (final event in events) {
      if (event is! Map) continue;
      final start = (event['tStartMs'] as num?)?.toInt();
      final segments = event['segs'];
      if (start == null || segments is! List) continue;
      final text = segments
          .whereType<Map>()
          .map((segment) => segment['utf8'] as String? ?? '')
          .join();
      _addCaptionLine(lines, Duration(milliseconds: start), text);
    }
    return lines;
  }

  static List<LyricLine> _parseVttCaptions(String body) {
    final lines = <LyricLine>[];
    final time = RegExp(r'(?:(\d+):)?(\d{1,2}):(\d{2})[.,](\d{3})\s*-->');
    for (final block in body.split(RegExp(r'\r?\n\s*\r?\n'))) {
      final match = time.firstMatch(block);
      if (match == null) continue;
      final hours = int.tryParse(match.group(1) ?? '0') ?? 0;
      final minutes = int.tryParse(match.group(2) ?? '') ?? 0;
      final seconds = int.tryParse(match.group(3) ?? '') ?? 0;
      final millis = int.tryParse(match.group(4) ?? '') ?? 0;
      final text = block.substring(match.end).trim();
      _addCaptionLine(
        lines,
        Duration(
          hours: hours,
          minutes: minutes,
          seconds: seconds,
          milliseconds: millis,
        ),
        text,
      );
    }
    return lines;
  }

  static void _addCaptionLine(List<LyricLine> lines, Duration at, String raw) {
    var text = raw.replaceAll(RegExp(r'<[^>]+>'), '');
    text = _decodeHtmlEntities(text);
    // Captions decorate sung lines with ♪ and a rolling window of words with
    // line breaks; neither belongs in a lyric line.
    text = text.replaceAll('♪', '').replaceAll(RegExp(r'\s+'), ' ').trim();
    if (text.isEmpty) return;
    // A cue that is only punctuation/brackets ("[♪♪♪]", "(Applause)") is not
    // a lyric and has nothing to highlight.
    if (RegExp(r'^[\s\[\](){}<>.,;:\-–—!?*]*$').hasMatch(text)) return;
    if (lines.isNotEmpty && lines.last.text == text) return;
    lines.add(LyricLine(at, text));
  }

  static String _decodeHtmlEntities(String text) {
    var decoded = text
        .replaceAll('&amp;', '&')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'")
        .replaceAll('&apos;', "'")
        .replaceAll('&nbsp;', ' ');
    decoded = decoded.replaceAllMapped(RegExp(r'&#(\d+);'), (match) {
      final code = int.tryParse(match.group(1) ?? '');
      return code == null ? match.group(0)! : String.fromCharCode(code);
    });
    return decoded;
  }

  // ---- playback -------------------------------------------------------------

  @override
  Uri streamUri(LibrarySong song) => throw const LibraryException(
    'YouTube Music tracks are streamed through a resolved URL.',
    messageKey: 'libraryYtMusicStreamFailed',
  );

  @override
  Future<Uri> resolveStreamUri(LibrarySong song) async {
    final cached = _streamCache[song.id];
    if (cached != null && DateTime.now().isBefore(cached.expires)) {
      _rememberHeaders(song, cached.headers);
      return cached.uri;
    }

    LibraryException? lastError;
    for (final client in _kPlayerClients) {
      try {
        final body = await _post(
          'player',
          {'videoId': song.id, 'contentCheckOk': true, 'racyCheckOk': true},
          client: client,
          // VISIONOS is guest-only; the fallbacks carry the cookie for
          // Premium / personal uploads that a guest cannot play.
          includeAuth: client.includeAuth,
          cacheable: false,
        );
        final status = _dig(body, ['playabilityStatus', 'status']);
        if (status is String && status != 'OK') {
          final reason = _dig(body, ['playabilityStatus', 'reason']);
          lastError = LibraryException(
            reason is String && reason.isNotEmpty
                ? reason
                : 'YouTube Music refused playback ($status).',
            messageKey: 'libraryYtMusicUnplayable',
          );
          continue;
        }
        final resolved = _pickAudioStreamUrl(body);
        if (resolved == null) {
          lastError = const LibraryException(
            'YouTube Music did not return a direct audio stream.',
            messageKey: 'libraryYtMusicStreamFailed',
          );
          continue;
        }
        final headers = <String, String>{
          'User-Agent': client.userAgent,
          'Referer': '$_kYoutubeMusicOrigin/',
          'Accept': '*/*',
        };
        final expires = _streamExpiry(resolved);
        if (_streamCache.length >= _kMaxStreamCacheEntries) {
          _streamCache.clear();
        }
        _streamCache[song.id] = (
          uri: resolved,
          headers: headers,
          expires: expires,
        );
        _rememberHeaders(song, headers);
        return resolved;
      } on LibraryException catch (error) {
        lastError = error;
      }
    }

    throw lastError ??
        const LibraryException(
          'Could not resolve a YouTube Music stream.',
          messageKey: 'libraryYtMusicStreamFailed',
        );
  }

  /// A muxed audio+video URL for the item, when YouTube calls it a video.
  ///
  /// The audio response and the video response are different clients: the
  /// audio path deliberately uses VISIONOS, while only ANDROID still returns
  /// a single muxed MP4 for regular videos. No muxed format means no video
  /// mode for this item, not a silent picture.
  @override
  Future<ResolvedVideoStream?> resolveVideoStream(LibrarySong song) async {
    if (song.videoAspectRatio == null) return null;
    final body = await _post(
      'player',
      {'videoId': song.id, 'contentCheckOk': true, 'racyCheckOk': true},
      client: _kVideoClient,
      includeAuth: false,
      cacheable: false,
    );
    final status = _dig(body, ['playabilityStatus', 'status']);
    if (status is String && status != 'OK') {
      final reason = _dig(body, ['playabilityStatus', 'reason']);
      throw LibraryException(
        reason is String && reason.isNotEmpty
            ? reason
            : 'YouTube refused video playback ($status).',
        messageKey: 'libraryYtMusicUnplayable',
      );
    }
    final picked = _pickMuxedVideo(body);
    if (picked == null) return null;
    return ResolvedVideoStream(
      picked.uri,
      headers: {
        'User-Agent': _kVideoClient.userAgent,
        'Referer': '$_kYoutubeMusicOrigin/',
        'Accept': '*/*',
      },
      aspectRatio: picked.aspectRatio,
    );
  }

  @override
  Map<String, String> streamHeaders(LibrarySong song) =>
      _streamHeaders[song.id] ?? const {};

  void _rememberHeaders(LibrarySong song, Map<String, String> headers) {
    if (_streamHeaders.length >= _kMaxStreamCacheEntries) {
      _streamHeaders.clear();
    }
    _streamHeaders[song.id] = headers;
  }

  /// Picks the highest-bitrate direct audio stream URL from `streamingData`.
  static Uri? _pickAudioStreamUrl(Map<String, dynamic> body) {
    final streaming = body['streamingData'];
    if (streaming is! Map) return null;

    final candidates = <({Uri uri, int bitrate})>[];
    final adaptive = streaming['adaptiveFormats'];
    if (adaptive is List) {
      for (final item in adaptive) {
        if (item is! Map) continue;
        final mime = item['mimeType'];
        final url = item['url'];
        if (mime is! String || !mime.startsWith('audio/')) continue;
        if (url is! String || url.isEmpty) continue;
        final uri = Uri.tryParse(url);
        if (uri == null) continue;
        final bitrate =
            (item['averageBitrate'] as num?)?.toInt() ??
            (item['bitrate'] as num?)?.toInt() ??
            0;
        candidates.add((uri: uri, bitrate: bitrate));
      }
    }
    if (candidates.isNotEmpty) {
      candidates.sort((a, b) => b.bitrate.compareTo(a.bitrate));
      return candidates.first.uri;
    }

    // Fallback to muxed formats if adaptive audio had no direct URL.
    final formats = streaming['formats'];
    if (formats is List) {
      for (final item in formats) {
        if (item is! Map) continue;
        final url = item['url'];
        if (url is String && url.isNotEmpty) {
          final uri = Uri.tryParse(url);
          if (uri != null) return uri;
        }
      }
    }

    final hls = streaming['hlsManifestUrl'];
    if (hls is String && hls.isNotEmpty) {
      return Uri.tryParse(hls);
    }
    return null;
  }

  /// Picks the richest muxed video format, the only shape a single-URL
  /// video player can play. Adaptive video alone has no sound.
  static ({Uri uri, double? aspectRatio})? _pickMuxedVideo(
    Map<String, dynamic> body,
  ) {
    final streaming = body['streamingData'];
    if (streaming is! Map) return null;
    final formats = streaming['formats'];
    if (formats is! List) return null;

    ({Uri uri, int height, int bitrate, double? aspectRatio})? best;
    for (final item in formats) {
      if (item is! Map) continue;
      final mime = item['mimeType'];
      final url = item['url'];
      if (mime is! String || !mime.startsWith('video/')) continue;
      if (url is! String || url.isEmpty) continue;
      final uri = Uri.tryParse(url);
      if (uri == null) continue;
      final width = (item['width'] as num?)?.toInt() ?? 0;
      final height = (item['height'] as num?)?.toInt() ?? 0;
      final bitrate =
          (item['averageBitrate'] as num?)?.toInt() ??
          (item['bitrate'] as num?)?.toInt() ??
          0;
      final aspect = width > 0 && height > 0 ? width / height : null;
      if (best == null ||
          height > best.height ||
          (height == best.height && bitrate > best.bitrate)) {
        best = (
          uri: uri,
          height: height,
          bitrate: bitrate,
          aspectRatio: aspect,
        );
      }
    }
    return best == null ? null : (uri: best.uri, aspectRatio: best.aspectRatio);
  }

  static DateTime _streamExpiry(Uri uri) {
    final now = DateTime.now();
    final fallback = now.add(const Duration(minutes: 45));
    final rawExpire = uri.queryParameters['expire'];
    if (rawExpire == null) return fallback;
    final seconds = int.tryParse(rawExpire);
    if (seconds == null) return fallback;
    final expires = DateTime.fromMillisecondsSinceEpoch(seconds * 1000)
        .subtract(const Duration(minutes: 10));
    if (expires.isBefore(now)) return now.add(const Duration(minutes: 5));
    return expires.isBefore(fallback) ? expires : fallback;
  }

  @override
  Uri? artworkUri(String? artId, {int size = 600}) {
    if (artId == null || artId.isEmpty) return null;
    // Google usercontent thumbnails encode size as `=w120-h120-...`. Pin the
    // width only: a YouTube Music cover is square already, while a regular
    // video's thumbnail must keep its native 16:9 frame rather than being
    // cropped to a square by the old `-h` half of this rewrite.
    final resized = artId.replaceFirst(RegExp(r'=w\d+[^&]*'), '=w$size-l90-rj');
    return Uri.tryParse(resized);
  }

  // ---- similar / radio ------------------------------------------------------

  @override
  Future<List<LibrarySong>> similarSongs(
    LibrarySong song, {
    int limit = 30,
  }) async {
    final body = await _post('next', {
      'videoId': song.id,
      'playlistId': 'RDAMVM${song.id}',
      'isAudioOnly': true,
    });
    return _extractWatchNextSongs(body).take(limit).toList();
  }

  // ---- curated --------------------------------------------------------------

  @override
  Future<List<LandingShelf>> landingShelves() async {
    try {
      final body = await _post('browse', const {'browseId': 'FEmusic_home'});
      return _extractHomeShelves(body);
    } on LibraryException {
      return const [];
    }
  }

  @override
  Future<LibraryDigest?> digest() async {
    if (!isSignedIn) return null;
    try {
      final liked = await _likes();
      return LibraryDigest(
        sourceId: id,
        libraryTracks: liked.isEmpty ? null : liked.length,
      );
    } on LibraryException {
      return null;
    }
  }

  // ---- favourites -----------------------------------------------------------

  Future<Set<String>> _likes() async {
    if (!isSignedIn) return const {};
    final cached = _likedIds;
    if (cached != null &&
        DateTime.now().difference(_likedAt) < const Duration(seconds: 30)) {
      return cached;
    }
    final songs = await playlistSongs('LM');
    final ids = {for (final song in songs) song.id};
    _likedIds = ids;
    _likedAt = DateTime.now();
    return ids;
  }

  @override
  Future<bool> isFavourite(LibrarySong song) async {
    if (!isSignedIn) return false;
    try {
      return (await _likes()).contains(song.id);
    } on LibraryException {
      return false;
    }
  }

  @override
  Future<void> setFavourite(LibrarySong song, {required bool value}) async {
    _requireSignedIn();
    await _post(value ? 'like/like' : 'like/removelike', {
      'target': {'videoId': song.id},
    }, mutating: true);
    _likedIds = null;
  }

  @override
  Future<List<LibrarySong>> favouriteSongs() async {
    if (!isSignedIn) return const [];
    return playlistSongs('LM');
  }

  // ---- store / extendable ---------------------------------------------------

  @override
  Future<CatalogSearch> searchCatalog(String query, {int limit = 25}) async {
    final term = query.trim();
    if (term.isEmpty) return const CatalogSearch();

    final results = await Future.wait([
      _post('search', {'query': term, 'params': _kSearchSongsParams})
          .then((body) => _extractSongs(body).take(limit).toList())
          .catchError((_) => const <LibrarySong>[]),
      _post('search', {'query': term, 'params': _kSearchAlbumsParams})
          .then((body) => _extractAlbums(body).take(limit).toList())
          .catchError((_) => const <LibraryAlbum>[]),
      _post('search', {'query': term, 'params': _kSearchPlaylistsParams})
          .then((body) => _extractPlaylists(body).take(limit).toList())
          .catchError((_) => const <LibraryPlaylist>[]),
    ]);

    return CatalogSearch(
      songs: results[0] as List<LibrarySong>,
      albums: results[1] as List<LibraryAlbum>,
      playlists: results[2] as List<LibraryPlaylist>,
    );
  }

  @override
  Future<int> addToLibrary(CatalogKind kind, List<String> ids) async {
    _requireSignedIn();
    var added = 0;
    for (final itemId in ids) {
      switch (kind) {
        case CatalogKind.songs:
          await _post('like/like', {
            'target': {'videoId': itemId},
          }, mutating: true);
          added++;
        case CatalogKind.playlists:
          final playlistId = itemId.startsWith('VL')
              ? itemId.substring(2)
              : itemId;
          await _post('like/like', {
            'target': {'playlistId': playlistId},
          }, mutating: true);
          added++;
        case CatalogKind.albums:
          // Albums in YT Music are saved via their audioPlaylistId when
          // available; resolve it from the album browse page first.
          final body = await _post('browse', {'browseId': itemId});
          final playlistId = _findFirstString(body, 'playlistId');
          if (playlistId != null && playlistId.isNotEmpty) {
            await _post('like/like', {
              'target': {'playlistId': playlistId},
            }, mutating: true);
            added++;
          }
      }
    }
    _likedIds = null;
    return added;
  }

  @override
  Future<void> addToPlaylist(LibraryPlaylist playlist, LibrarySong song) async {
    _requireSignedIn();
    final playlistId = playlist.id.startsWith('VL')
        ? playlist.id.substring(2)
        : playlist.id;
    await _post('browse/edit_playlist', {
      'playlistId': playlistId,
      'actions': [
        {'action': 'ACTION_ADD_VIDEO', 'addedVideoId': song.id},
      ],
    }, mutating: true);
  }

  @override
  Future<List<LibraryPlaylist>> editablePlaylists() async {
    if (!isSignedIn) return const [];
    final all = await playlists();
    return [
      for (final playlist in all)
        if (playlist.id != 'LM' && playlist.id != 'VLLM') playlist,
    ];
  }

  // ---- InnerTube JSON parsing -----------------------------------------------

  List<LibrarySong> _extractSongs(Map<String, dynamic> root) {
    final songs = <LibrarySong>[];
    final seen = <String>{};
    for (final item in _findAllMaps(root, 'musicResponsiveListItemRenderer')) {
      final song = _parseResponsiveSong(item);
      if (song != null && seen.add(song.id)) {
        songs.add(song);
      }
    }
    return songs;
  }

  List<LibrarySong> _extractWatchNextSongs(Map<String, dynamic> root) {
    final songs = <LibrarySong>[];
    final seen = <String>{};
    for (final item in _findAllMaps(root, 'playlistPanelVideoRenderer')) {
      final videoId = item['videoId'];
      if (videoId is! String || videoId.isEmpty || !seen.add(videoId)) continue;
      final title = _runsText(item['title']);
      if (title == null || title.isEmpty) continue;
      final bylineRuns = _runsList(
        item['longBylineText'] ?? item['shortBylineText'],
      );
      String? artist;
      String? artistId;
      String? album;
      String? albumId;
      for (final run in bylineRuns) {
        final text = run['text'];
        if (text is! String || _isSeparator(text)) continue;
        final browseId = _browseIdOf(run);
        if (browseId != null && browseId.startsWith('MPREb_')) {
          album ??= text;
          albumId ??= browseId;
        } else if (browseId != null && browseId.startsWith('UC')) {
          artist ??= text;
          artistId ??= browseId;
        } else {
          artist ??= text;
        }
      }
      final videoAspect = _videoAspectOf(item);
      songs.add(
        LibrarySong(
          sourceId: id,
          id: videoId,
          title: title,
          artist: artist,
          artistId: artistId,
          album: album,
          albumId: albumId,
          duration: _parseDuration(_runsText(item['lengthText'])),
          artId: _bestThumbnailUrl(item['thumbnail']),
          artAspectRatio: videoAspect,
          videoAspectRatio: videoAspect,
        ),
      );
    }
    return songs;
  }

  LibrarySong? _parseResponsiveSong(Map<String, dynamic> item) {
    final videoId = _extractVideoId(item);
    if (videoId == null || videoId.isEmpty) return null;

    final flexColumns = item['flexColumns'];
    if (flexColumns is! List || flexColumns.isEmpty) return null;

    final title = _flexColumnText(flexColumns[0]);
    if (title == null || title.isEmpty) return null;

    String? artist;
    String? artistId;
    String? album;
    String? albumId;
    Duration duration = Duration.zero;

    for (var i = 1; i < flexColumns.length; i++) {
      final runs = _flexColumnRuns(flexColumns[i]);
      for (final run in runs) {
        final text = run['text'];
        if (text is! String || _isSeparator(text)) continue;
        final browseId = _browseIdOf(run);
        if (browseId != null && browseId.startsWith('MPREb_')) {
          album ??= text;
          albumId ??= browseId;
        } else if (browseId != null &&
            (browseId.startsWith('UC') || browseId.startsWith('FEmusic_'))) {
          artist ??= text;
          artistId ??= browseId;
        } else if (_looksLikeDuration(text)) {
          duration = _parseDuration(text);
        } else if (!_isMetadataLabel(text)) {
          artist ??= text;
        }
      }
    }

    final fixedColumns = item['fixedColumns'];
    if (duration == Duration.zero && fixedColumns is List) {
      for (final col in fixedColumns) {
        final text = _runsText(
          _dig(col, ['musicResponsiveListItemFixedColumnRenderer', 'text']),
        );
        if (text != null && _looksLikeDuration(text)) {
          duration = _parseDuration(text);
          break;
        }
      }
    }

    final videoAspect = _videoAspectOf(item);
    return LibrarySong(
      sourceId: id,
      id: videoId,
      title: title,
      artist: artist,
      artistId: artistId,
      album: album,
      albumId: albumId,
      duration: duration,
      artId: _bestThumbnailUrl(item['thumbnail']),
      artAspectRatio: videoAspect,
      videoAspectRatio: videoAspect,
    );
  }

  List<LibraryAlbum> _extractAlbums(Map<String, dynamic> root) {
    final albums = <LibraryAlbum>[];
    final seen = <String>{};

    for (final item in _findAllMaps(root, 'musicTwoRowItemRenderer')) {
      final browseId = _dig(item, [
        'navigationEndpoint',
        'browseEndpoint',
        'browseId',
      ]);
      if (browseId is! String || !browseId.startsWith('MPREb_')) continue;
      if (!seen.add(browseId)) continue;
      final name = _runsText(item['title']);
      if (name == null || name.isEmpty) continue;
      final subtitleRuns = _runsList(item['subtitle']);
      albums.add(
        LibraryAlbum(
          sourceId: id,
          id: browseId,
          name: name,
          artist: _subtitleArtist(subtitleRuns),
          duration: Duration.zero,
          artId: _bestThumbnailUrl(item['thumbnailRenderer']),
          year: _extractYear(subtitleRuns),
        ),
      );
    }

    for (final item in _findAllMaps(root, 'musicResponsiveListItemRenderer')) {
      final browseId = _dig(item, [
        'navigationEndpoint',
        'browseEndpoint',
        'browseId',
      ]);
      if (browseId is! String || !browseId.startsWith('MPREb_')) continue;
      if (!seen.add(browseId)) continue;
      final flexColumns = item['flexColumns'];
      if (flexColumns is! List || flexColumns.isEmpty) continue;
      final name = _flexColumnText(flexColumns[0]);
      if (name == null || name.isEmpty) continue;
      final subtitleRuns = flexColumns.length > 1
          ? _flexColumnRuns(flexColumns[1])
          : const <Map<String, dynamic>>[];
      albums.add(
        LibraryAlbum(
          sourceId: id,
          id: browseId,
          name: name,
          artist: _subtitleArtist(subtitleRuns),
          duration: Duration.zero,
          artId: _bestThumbnailUrl(item['thumbnail']),
          year: _extractYear(subtitleRuns),
        ),
      );
    }

    return albums;
  }

  List<LibraryPlaylist> _extractPlaylists(Map<String, dynamic> root) {
    final playlists = <LibraryPlaylist>[];
    final seen = <String>{};

    for (final item in _findAllMaps(root, 'musicTwoRowItemRenderer')) {
      final browseId = _dig(item, [
        'navigationEndpoint',
        'browseEndpoint',
        'browseId',
      ]);
      if (browseId is! String || !browseId.startsWith('VL')) continue;
      final playlistId = browseId.substring(2);
      if (playlistId.isEmpty || !seen.add(playlistId)) continue;
      final name = _runsText(item['title']);
      if (name == null || name.isEmpty) continue;
      final subtitleRuns = _runsList(item['subtitle']);
      playlists.add(
        LibraryPlaylist(
          sourceId: id,
          id: playlistId,
          name: name,
          duration: Duration.zero,
          owner: _subtitleArtist(subtitleRuns),
          artId: _bestThumbnailUrl(item['thumbnailRenderer']),
        ),
      );
    }

    for (final item in _findAllMaps(root, 'musicResponsiveListItemRenderer')) {
      final browseId = _dig(item, [
        'navigationEndpoint',
        'browseEndpoint',
        'browseId',
      ]);
      if (browseId is! String || !browseId.startsWith('VL')) continue;
      final playlistId = browseId.substring(2);
      if (playlistId.isEmpty || !seen.add(playlistId)) continue;
      final flexColumns = item['flexColumns'];
      if (flexColumns is! List || flexColumns.isEmpty) continue;
      final name = _flexColumnText(flexColumns[0]);
      if (name == null || name.isEmpty) continue;
      final subtitleRuns = flexColumns.length > 1
          ? _flexColumnRuns(flexColumns[1])
          : const <Map<String, dynamic>>[];
      playlists.add(
        LibraryPlaylist(
          sourceId: id,
          id: playlistId,
          name: name,
          duration: Duration.zero,
          owner: _subtitleArtist(subtitleRuns),
          artId: _bestThumbnailUrl(item['thumbnail']),
        ),
      );
    }

    return playlists;
  }

  List<LibraryArtist> _extractArtists(Map<String, dynamic> root) {
    final artists = <LibraryArtist>[];
    final seen = <String>{};
    for (final item in _findAllMaps(root, 'musicResponsiveListItemRenderer')) {
      final browseId = _dig(item, [
        'navigationEndpoint',
        'browseEndpoint',
        'browseId',
      ]);
      if (browseId is! String ||
          (!browseId.startsWith('UC') && !browseId.startsWith('MPLA'))) {
        continue;
      }
      if (!seen.add(browseId)) continue;
      final flexColumns = item['flexColumns'];
      if (flexColumns is! List || flexColumns.isEmpty) continue;
      final name = _flexColumnText(flexColumns[0]);
      if (name == null || name.isEmpty) continue;
      artists.add(
        LibraryArtist(
          sourceId: id,
          id: browseId,
          name: name,
          artId: _bestThumbnailUrl(item['thumbnail']),
        ),
      );
    }
    return artists;
  }

  List<LandingShelf> _extractHomeShelves(Map<String, dynamic> root) {
    final shelves = <LandingShelf>[];
    for (final shelf in _findAllMaps(root, 'musicCarouselShelfRenderer')) {
      final title = _runsText(
        _dig(shelf, [
          'header',
          'musicCarouselShelfBasicHeaderRenderer',
          'title',
        ]),
      );
      if (title == null || title.isEmpty) continue;
      final songs = _extractSongs(shelf);
      if (songs.isEmpty) continue;
      shelves.add(LandingShelf(title: title, sourceId: id, songs: songs));
      if (shelves.length >= 6) break;
    }
    return shelves;
  }

  static String? _findLyricsBrowseId(Map<String, dynamic> nextBody) {
    for (final tab in _findAllMaps(nextBody, 'tabRenderer')) {
      final browseId = _dig(tab, ['endpoint', 'browseEndpoint', 'browseId']);
      if (browseId is String && browseId.startsWith('MPLYt_')) {
        return browseId;
      }
    }
    return null;
  }

  static String? _extractLyricsText(Map<String, dynamic> browseBody) {
    final renderer = _findFirstMap(browseBody, 'musicDescriptionShelfRenderer');
    if (renderer == null) return null;
    return _runsText(renderer['description']);
  }

  static String? _extractVideoId(Map<String, dynamic> item) {
    final playlistItem = _dig(item, ['playlistItemData', 'videoId']);
    if (playlistItem is String && playlistItem.isNotEmpty) return playlistItem;
    final overlay = _dig(item, [
      'overlay',
      'musicItemThumbnailOverlayRenderer',
      'content',
      'musicPlayButtonRenderer',
      'playNavigationEndpoint',
      'watchEndpoint',
      'videoId',
    ]);
    if (overlay is String && overlay.isNotEmpty) return overlay;
    final flex = item['flexColumns'];
    if (flex is List && flex.isNotEmpty) {
      final runs = _flexColumnRuns(flex[0]);
      for (final run in runs) {
        final id = _dig(run, [
          'navigationEndpoint',
          'watchEndpoint',
          'videoId',
        ]);
        if (id is String && id.isNotEmpty) return id;
      }
    }
    return null;
  }

  static String? _flexColumnText(Object? column) => _runsText(
    _dig(column, ['musicResponsiveListItemFlexColumnRenderer', 'text']),
  );

  static List<Map<String, dynamic>> _flexColumnRuns(Object? column) =>
      _runsList(
        _dig(column, ['musicResponsiveListItemFlexColumnRenderer', 'text']),
      );

  static String? _runsText(Object? node) {
    if (node is! Map) return null;
    final simple = node['simpleText'];
    if (simple is String) return simple;
    final runs = node['runs'];
    if (runs is! List) return null;
    final buffer = StringBuffer();
    for (final run in runs) {
      if (run is Map && run['text'] is String) {
        buffer.write(run['text']);
      }
    }
    final text = buffer.toString().trim();
    return text.isEmpty ? null : text;
  }

  static List<Map<String, dynamic>> _runsList(Object? node) {
    if (node is! Map) return const [];
    final runs = node['runs'];
    if (runs is! List) return const [];
    return [
      for (final run in runs)
        if (run is Map) Map<String, dynamic>.from(run),
    ];
  }

  static String? _browseIdOf(Map<String, dynamic> run) {
    final id = _dig(run, ['navigationEndpoint', 'browseEndpoint', 'browseId']);
    return id is String && id.isNotEmpty ? id : null;
  }

  static String? _bestThumbnailUrl(Object? node) {
    if (node == null) return null;
    final thumbnails =
        _dig(node, ['musicThumbnailRenderer', 'thumbnail', 'thumbnails']) ??
        _dig(node, ['thumbnail', 'thumbnails']) ??
        (node is Map ? node['thumbnails'] : null);
    if (thumbnails is! List || thumbnails.isEmpty) return null;
    String? bestUrl;
    var bestWidth = -1;
    for (final entry in thumbnails) {
      if (entry is! Map) continue;
      final url = entry['url'];
      if (url is! String || url.isEmpty) continue;
      final width = (entry['width'] as num?)?.toInt() ?? 0;
      if (width >= bestWidth) {
        bestWidth = width;
        bestUrl = url;
      }
    }
    return bestUrl;
  }

  static String? _subtitleArtist(List<Map<String, dynamic>> runs) {
    for (final run in runs) {
      final text = run['text'];
      if (text is! String) continue;
      final trimmed = text.trim();
      if (trimmed.isEmpty || _isSeparator(trimmed)) continue;
      if (_isMetadataLabel(trimmed)) continue;
      if (RegExp(r'^\d{4}$').hasMatch(trimmed)) continue;
      return trimmed;
    }
    return null;
  }

  static int? _extractYear(List<Map<String, dynamic>> runs) {
    for (final run in runs) {
      final text = run['text'];
      if (text is String) {
        final match = RegExp(r'\b(19|20)\d{2}\b').firstMatch(text);
        if (match != null) return int.tryParse(match.group(0)!);
      }
    }
    return null;
  }

  /// A video item's frame ratio, or null for an audio track.
  ///
  /// YouTube Music tags art tracks as `MUSIC_VIDEO_TYPE_ATV`; those keep the
  /// square cover. Every other type (an official music video, a user upload)
  /// is a regular video and its thumbnail is 16:9. The distinction is inside
  /// the title's watch endpoint rather than a field of its own.
  static double? _videoAspectOf(Object? item) {
    final type = _findFirstString(item, 'musicVideoType');
    if (type == null || type == 'MUSIC_VIDEO_TYPE_ATV') return null;
    return 16 / 9;
  }

  static bool _isSeparator(String text) {
    final trimmed = text.trim();
    return trimmed.isEmpty ||
        trimmed == '•' ||
        trimmed == '·' ||
        trimmed == ',' ||
        trimmed == '&';
  }

  static bool _isMetadataLabel(String text) {
    final lower = text.trim().toLowerCase();
    return lower == 'song' ||
        lower == 'video' ||
        lower == 'album' ||
        lower == 'single' ||
        lower == 'ep' ||
        lower == 'playlist' ||
        lower.endsWith(' plays') ||
        lower.endsWith(' views') ||
        lower.endsWith(' songs');
  }

  static bool _looksLikeDuration(String text) =>
      RegExp(r'^\d{1,2}:\d{2}(:\d{2})?$').hasMatch(text.trim());

  static Duration _parseDuration(String? raw) {
    if (raw == null || raw.isEmpty) return Duration.zero;
    final parts = raw.trim().split(':').map(int.tryParse).toList();
    if (parts.any((p) => p == null)) return Duration.zero;
    if (parts.length == 2) {
      return Duration(minutes: parts[0]!, seconds: parts[1]!);
    }
    if (parts.length == 3) {
      return Duration(hours: parts[0]!, minutes: parts[1]!, seconds: parts[2]!);
    }
    return Duration.zero;
  }

  static Object? _dig(Object? root, List<String> path) {
    Object? current = root;
    for (final key in path) {
      if (current is! Map) return null;
      current = current[key];
    }
    return current;
  }

  static List<Map<String, dynamic>> _findAllMaps(
    Object? root,
    String targetKey,
  ) {
    final found = <Map<String, dynamic>>[];
    void walk(Object? node) {
      if (node is Map) {
        final direct = node[targetKey];
        if (direct is Map) {
          found.add(Map<String, dynamic>.from(direct));
        }
        for (final value in node.values) {
          walk(value);
        }
      } else if (node is List) {
        for (final item in node) {
          walk(item);
        }
      }
    }

    walk(root);
    return found;
  }

  static Map<String, dynamic>? _findFirstMap(Object? root, String targetKey) {
    if (root is Map) {
      final direct = root[targetKey];
      if (direct is Map) return Map<String, dynamic>.from(direct);
      for (final value in root.values) {
        final nested = _findFirstMap(value, targetKey);
        if (nested != null) return nested;
      }
    } else if (root is List) {
      for (final item in root) {
        final nested = _findFirstMap(item, targetKey);
        if (nested != null) return nested;
      }
    }
    return null;
  }

  static String? _findFirstString(Object? root, String targetKey) {
    if (root is Map) {
      final direct = root[targetKey];
      if (direct is String && direct.isNotEmpty) return direct;
      for (final value in root.values) {
        final nested = _findFirstString(value, targetKey);
        if (nested != null) return nested;
      }
    } else if (root is List) {
      for (final item in root) {
        final nested = _findFirstString(item, targetKey);
        if (nested != null) return nested;
      }
    }
    return null;
  }

  static String? _nonEmpty(String? value) {
    final trimmed = value?.trim();
    return trimmed == null || trimmed.isEmpty ? null : trimmed;
  }
}
