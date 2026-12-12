import 'package:easy_localization/easy_localization.dart';

import 'package:dio/dio.dart';

import 'http.dart';
import 'http_cache.dart';
import 'lyrics.dart';
import 'lyrics_match.dart';
import 'lyrics_query.dart';
import 'lyrics_store.dart';
import 'models.dart';
import 'source.dart';
import 'track_identity.dart';

/// NetEase Cloud Music, read through a self-hosted NeteaseCloudMusicApi server.
///
/// The server is the user's own deployment of the open-source API bridge
/// (typically one `docker run` of NeteaseCloudMusicApi); GroovyBox ships no
/// address and no bundled service. The bridge speaks plain JSON over HTTP and
/// carries the login state as a cookie, which the app stores in
/// [SourceConfig.auth] like any other session token.
///
/// Capabilities, chosen by what the service can do rather than by kind:
/// [RatedSource] (the red-heart list), [CuratedSource] (daily recommendations
/// and personalised playlists) and [ResolvedStreamSource], because the
/// playback URL is minted per request by `song/url/v1` instead of being
/// derivable from the item.
class NeteaseAdapter implements InteractiveLoginAdapter {
  @override
  LibraryKind get kind => LibraryKind.netease;

  /// Runs anywhere with a network.
  @override
  bool get isAvailable => true;

  /// NetEase's login is always the QR scan.
  @override
  bool get usesInteractiveLogin => true;

  /// The address is the only thing typed; the account signs in by scanning
  /// the QR the bridge mints, because NetEase's risk control rejects plain
  /// password logins from API bridges.
  @override
  bool get needsCredentials => false;

  /// Never called: the setup screen drives [loginSteps] and
  /// [completeLogin] for an [InteractiveLoginAdapter].
  @override
  Future<SourceConfig> connect({
    required String baseUrl,
    required String username,
    required String password,
  }) => completeLogin(baseUrl, const []);

  @override
  LibrarySource sourceFor(SourceConfig config, {ResponseCache? cache}) =>
      NeteaseSource(config, cache: cache);

  // ---- interactive login ---------------------------------------------------

  /// QR sign-in: the bridge mints a unikey, renders it as a base64 QR, and
  /// the poll stream reports the scan state (801 waiting, 802 scanned,
  /// 803 authorized, 800 expired). The cookie arrives with the 803.
  @override
  List<LoginStep> loginSteps(String baseUrl) {
    final normalized = normalizeBaseUrl(baseUrl);
    final http = _NeteaseHttp(normalized, cookie: null);
    String? key;
    return [
      QrLoginStep(
        id: 'qr',
        prompt: 'setupNeteaseScanQr'.tr(),
        prepare: () async {
          final keyBody = await http.get(
            '/login/qr/key',
            query: {'timestamp': DateTime.now().millisecondsSinceEpoch},
          );
          final keyData = keyBody['data'];
          final unikey = keyData is Map ? keyData['unikey'] : null;
          if (unikey is! String || unikey.isEmpty) {
            throw http.errorOf(keyBody);
          }
          key = unikey;
          final qrBody = await http.get(
            '/login/qr/create',
            query: {
              'key': unikey,
              'qrimg': true,
              'timestamp': DateTime.now().millisecondsSinceEpoch,
            },
          );
          final qrData = qrBody['data'];
          final qrimg = qrData is Map ? qrData['qrimg'] : null;
          if (qrimg is! String || qrimg.isEmpty) {
            throw http.errorOf(qrBody);
          }
          return qrimg;
        },
        poll: () async* {
          final pollingKey = key;
          if (pollingKey == null) {
            throw const LibraryException(
              'The QR code was not prepared. Start again.',
              messageKey: 'libraryNeteaseNoCookie',
            );
          }
          // 800 ends the stream rather than retrying: an expired code needs a
          // fresh key, which is a new login, not another poll.
          while (true) {
            await Future<void>.delayed(const Duration(seconds: 2));
            final check = await http.get(
              '/login/qr/check',
              query: {
                'key': pollingKey,
                'timestamp': DateTime.now().millisecondsSinceEpoch,
              },
            );
            final code = (check['code'] as num?)?.toInt();
            if (code == null) continue;
            // 803 is the answer that *carries* the session, so the cookie is
            // stored before the state is emitted: the screen reacts to 803 by
            // completing the login, and an event that arrived before the
            // cookie would complete it with nothing to store.
            if (code == 803) {
              _cookie = _cookieFrom(check, http.lastSetCookie);
              yield code;
              return;
            }
            yield code;
            if (code == 800) {
              throw LibraryException(
                'The QR code expired. Start again.',
                messageKey: 'libraryNeteaseQrExpired',
              );
            }
          }
        },
      ),
    ];
  }

  /// The session the 803 handed back.
  ///
  /// The bridge states it twice — `cookie` in the body, and as `Set-Cookie`
  /// headers — and different builds populate one, the other, or both. The body
  /// wins (it is the one the bridge documents); the headers are the fallback.
  static String? _cookieFrom(Map<String, dynamic> body, String? setCookie) {
    final bodyCookie = body['cookie'];
    if (bodyCookie is String && bodyCookie.trim().isNotEmpty) {
      return bodyCookie.trim();
    }
    final header = setCookie?.trim();
    return header == null || header.isEmpty ? null : header;
  }

  String? _cookie;

  @override
  Future<SourceConfig> completeLogin(
    String baseUrl,
    List<LoginStep> steps,
  ) async {
    final cookie = _cookie;
    if (cookie == null || cookie.isEmpty) {
      throw const LibraryException(
        'The sign-in did not complete. Try again.',
        messageKey: 'libraryNeteaseNoCookie',
      );
    }
    final normalized = normalizeBaseUrl(baseUrl);
    final source = NeteaseSource(
      SourceConfig(
        id: newSourceId(LibraryKind.netease),
        kind: LibraryKind.netease,
        baseUrl: normalized,
        displayName: '',
        auth: {'cookie': cookie},
      ),
    );
    // One read proves the session works and learns the account's name for
    // the settings row, in the same call.
    final account = await source.accountName();
    return SourceConfig(
      id: source.config.id,
      kind: LibraryKind.netease,
      baseUrl: normalized,
      displayName: account ?? 'NetEase Cloud Music',
      auth: {'cookie': cookie},
    );
  }
}

/// The HTTP half of the bridge: every endpoint is a GET with query
/// parameters, the login cookie rides along as the `cookie` query parameter
/// the bridge documents, and errors come back as `{code, msg}` with HTTP 200
/// more often than not.
class _NeteaseHttp {
  _NeteaseHttp(
    this.baseUrl, {
    required this.cookie,
    ResponseCache? cache,
    String? scope,
  }) : _dio = Dio(
         BaseOptions(
           connectTimeout: const Duration(seconds: 12),
           receiveTimeout: const Duration(seconds: 25),
           responseType: ResponseType.json,
         ),
       ) {
    if (cache != null) {
      // The login flow builds this helper before an account exists, so a
      // connection without a source id falls back to the bridge's address.
      // Login endpoints are never cached (`CachePolicy.none` on every poll),
      // so no session state is replayed from disk.
      _dio.interceptors.add(cache.interceptorFor(scope ?? 'netease:$baseUrl'));
    }
  }

  final String baseUrl;
  final String? cookie;

  /// The `Set-Cookie` pairs the last answer carried, as one `Cookie` header
  /// value. Login hands the session back this way on builds whose module
  /// returns cookies as headers instead of a body field; every other call
  /// ignores it.
  String? lastSetCookie;
  final Dio _dio;

  void close() => _dio.close();

  /// One call to the bridge. Returns the body map, or throws
  /// [LibraryException] with the bridge's own words when it refuses.
  Future<Map<String, dynamic>> get(
    String path, {
    Map<String, dynamic>? query,
  }) => _send(path, query: query);

  /// The login endpoints are POSTs in the bridge's own examples, but the
  /// server accepts both; POST keeps passwords out of server access logs.
  Future<Map<String, dynamic>> post(
    String path, {
    Map<String, dynamic>? query,
    bool mutating = false,
  }) => _send(path, query: query, method: 'post', mutating: mutating);

  Future<Map<String, dynamic>> _send(
    String path, {
    Map<String, dynamic>? query,
    String method = 'get',
    bool mutating = false,
  }) async {
    final fullQuery = <String, dynamic>{...?query};
    // The bridge takes the session as a `cookie` parameter (URL-encoded) —
    // sending it on every call is what keeps a stateless client signed in.
    if (cookie != null) fullQuery['cookie'] = cookie;
    final Response<dynamic> response;
    // Login answers are the one thing that must never be replayed: the poll's
    // code is state, and a cached 803 would sign in twice. A write is not
    // stored either — its answer matters once — and dropping the scope keeps
    // a later read from replaying the account as it was before the write.
    final options = switch ((path.startsWith('/login/'), mutating)) {
      (true, _) => Options(extra: {kCachePolicyExtra: CachePolicy.none}),
      (_, true) => Options(
        extra: {kCachePolicyExtra: CachePolicy.none, kCacheMutationExtra: true},
      ),
      _ => null,
    };
    try {
      response = method == 'post'
          ? await _dio.post<dynamic>(
              '$baseUrl$path',
              queryParameters: fullQuery,
              options: options,
            )
          : await _dio.get<dynamic>(
              '$baseUrl$path',
              queryParameters: fullQuery,
              options: options,
            );
    } on DioException catch (error) {
      // A 404 means the request reached *something* but not the bridge's
      // route: the address carries a path prefix the bridge does not mount
      // under, or points at a host that is not an API at all. Saying "HTTP
      // 404" leaves the user with nowhere to go, so name the likely cause.
      if (error.response?.statusCode == 404) {
        throw const LibraryException(
          'The address answered 404. It must be the API server itself: no '
          'path after the host, and not its documentation page.',
          code: 404,
          messageKey: 'libraryNeteaseNotFound',
        );
      }
      throw describeDioError(error);
    }
    // A bridge answers JSON on every route. HTML means the address is a web
    // page — typically the project's docs site, which answers 200 to any
    // path — so the failure is the address, not a broken response.
    final contentType = response.headers.value('content-type') ?? '';
    if (contentType.contains('text/html')) {
      throw const LibraryException(
        'That address serves a web page, not the API. Use the address the '
        'API server itself listens on.',
        messageKey: 'libraryNeteaseNotApi',
      );
    }
    lastSetCookie = _cookieHeader(response.headers);
    final data = response.data;
    if (data is! Map) {
      throw const LibraryException(
        'Malformed NetEase response.',
        messageKey: 'libraryMalformedResponse',
      );
    }
    return Map<String, dynamic>.from(data);
  }

  /// The `Set-Cookie` headers of one answer, as the `Cookie` header a later
  /// request would send: name=value pairs, attributes dropped.
  static String? _cookieHeader(Headers headers) {
    final raw = headers.map['set-cookie'];
    if (raw == null || raw.isEmpty) return null;
    final pairs = <String>[];
    for (final entry in raw) {
      for (final cookie in entry.split(',')) {
        // Everything after the first `;` is an attribute (`Path`, `HttpOnly`,
        // `Expires`) and is not part of what a later request sends.
        final pair = cookie.split(';').first.trim();
        final eq = pair.indexOf('=');
        if (eq <= 0 || eq == pair.length - 1) continue;
        pairs.add(pair);
      }
    }
    return pairs.isEmpty ? null : pairs.join('; ');
  }

  /// The bridge answers `code: 200` for success and carries a `body` that is
  /// itself the payload; anything else is the failure the UI should show.
  LibraryException errorOf(Map<String, dynamic> body) => LibraryException(
    '${body['msg'] ?? body['message'] ?? 'NetEase refused the request.'}',
    code: (body['code'] as num?)?.toInt(),
    messageKey: 'libraryNeteaseRequestFailed',
  );
}

/// One signed-in NetEase Cloud Music account, via the user's own bridge.
///
/// Every read the merged library performs is answered in the app's neutral
/// models; nothing in the app knows this source came from NetEase except the
/// setup row that names it.
///
/// This is the widest capability set of any source: the red-heart list
/// ([RatedSource]), the daily mix ([CuratedSource]), per-request playback
/// URLs ([ResolvedStreamSource]), lyrics lookups, and — because the account
/// can subscribe to albums and playlists and add tracks to its own lists —
/// a store ([ExtendableSource]). That last one is also what makes the
/// catalogue search explicit: [search] answers what the account holds and
/// [searchCatalogue] answers the whole service, which are different sets
/// here and the same set everywhere else.
class NeteaseSource extends LibrarySource
    implements
        RatedSource,
        CuratedSource,
        ResolvedStreamSource,
        LyricsQuerySource,
        ExtendableSource,
        SimilarSource {
  NeteaseSource(this.config, {ResponseCache? cache})
    : _http = _NeteaseHttp(
        config.baseUrl,
        cookie: config.auth['cookie'],
        cache: cache,
        // Scoped by the source, so a stale answer is reported against the
        // connection Settings names rather than against its address.
        scope: config.id,
      );

  @override
  final SourceConfig config;

  final _NeteaseHttp _http;

  /// The user id the session belongs to. Most reads take `uid`; the account
  /// endpoint states it once and the source keeps it.
  int? _userId;

  /// What the account holds, for the holdings search.
  ///
  /// `/cloudsearch` only answers the catalogue; the bridge has no endpoint
  /// that searches *this account's* lists. So "in your library" is the
  /// catalogue rows filtered against this set, which is the union of the
  /// three things a library page shows: the red-heart list, every playlist's
  /// `trackIds`, and the track ids of every subscribed album. It costs a
  /// handful of reads the first time and is kept for [holdsTtl]; every write
  /// the source performs drops it, so an add is visible on the next search.
  ({
    Set<String> songs,
    Set<String> albums,
    Set<String> playlists,
    Set<String> ownPlaylists,
  })?
  _held;
  DateTime _heldAt = DateTime.fromMillisecondsSinceEpoch(0);
  static const holdsTtl = Duration(minutes: 10);

  static const _malformed = LibraryException(
    'Malformed NetEase response.',
    messageKey: 'libraryMalformedResponse',
  );

  /// Guards every read: a session the bridge no longer recognises must not
  /// surface as a generic HTTP failure, but as "sign in again".
  Future<Map<String, dynamic>> _call(
    String path, {
    Map<String, dynamic>? query,
  }) async {
    final body = await _http.get(path, query: query);
    final code = (body['code'] as num?)?.toInt();
    if (code == 301) {
      throw const LibraryException(
        'This NetEase account is not signed in. Connect it again from Settings.',
        messageKey: 'libraryNeteaseSignedOut',
      );
    }
    return body;
  }

  Future<int> _uid() async {
    final known = _userId;
    if (known != null) return known;
    final body = await _call('/user/account');
    final account = body['profile'] ?? body['account'];
    if (account is! Map) throw _malformed;
    final id = (account['userId'] as num?)?.toInt();
    if (id == null) throw _malformed;
    return _userId = id;
  }

  /// The signed-in account's nickname, or null when the bridge does not say.
  /// Used by [NeteaseAdapter.completeLogin] to name the settings row.
  Future<String?> accountName() async {
    final body = await _call('/user/account');
    final profile = body['profile'];
    final nickname = profile is Map ? profile['nickname'] : null;
    return nickname is String && nickname.isNotEmpty ? nickname : null;
  }

  // ---- library reads -------------------------------------------------------

  /// The account's playlists, the ones it owns first.
  ///
  /// `/user/playlist` lists every playlist the account can see, created and
  /// collected alike; the own ones are the rows whose creator is this user,
  /// and they come first in the answer.
  @override
  Future<List<LibraryPlaylist>> playlists() async {
    final uid = await _uid();
    final body = await _call('/user/playlist', query: {'uid': uid});
    final list = body['playlist'];
    if (list is! List) return const [];
    return [
      for (final item in list)
        if (item is Map) _playlist(Map<String, dynamic>.from(item)),
    ];
  }

  @override
  Future<List<LibrarySong>> playlistSongs(String playlistId) async {
    final body = await _call(
      '/playlist/track/all',
      query: {'id': playlistId, 'limit': 1000},
    );
    return _songs(body['songs']);
  }

  /// The album list is the collected-album endpoint: NetEase has no "my
  /// albums" other than the ones the account subscribed to, and that is what
  /// a library page shows.
  @override
  Future<List<LibraryAlbum>> albums({int limit = 60, int offset = 0}) async {
    final body = await _call(
      '/album/sublist',
      query: {'limit': limit, 'offset': offset},
    );
    return _albums(body['data']);
  }

  @override
  Future<LibraryAlbum?> album(String albumId) async {
    final body = await _call('/album', query: {'id': albumId});
    final album = body['album'];
    return album is Map ? _album(Map<String, dynamic>.from(album)) : null;
  }

  @override
  Future<List<LibrarySong>> albumSongs(String albumId) async {
    final body = await _call('/album', query: {'id': albumId});
    final album = body['album'];
    // /album answers the track list at the top level; album.songs exists but
    // is always empty. Fall back to it in case a bridge fills it instead.
    final top = body['songs'];
    final songs = top is List && top.isNotEmpty
        ? top
        : (album is Map ? album['songs'] : null);
    return _songs(songs);
  }

  @override
  Future<List<LibraryAlbum>> recentlyAdded({int limit = 50}) async {
    // The subscription list has no "added at"; the newest row the service
    // offers is what the merged library's newest shelf wants, in its order.
    return albums(limit: limit);
  }

  /// The artists the account follows. NetEase does not keep a "my artists"
  /// beyond follows, so this is the honest answer.
  @override
  Future<List<LibraryArtist>> artists() async {
    final body = await _call('/artist/sublist', query: {'limit': 200});
    return _artists(body['data']);
  }

  @override
  Future<List<LibraryAlbum>> artistAlbums(String artistId) async {
    final body = await _call(
      '/artist/album',
      query: {'id': artistId, 'limit': 100},
    );
    return _albums(body['hotAlbums']);
  }

  /// What this account holds that matches [query].
  ///
  /// The bridge has no endpoint that searches an account's own lists, and
  /// its only search answers the whole service. So the catalogue is asked
  /// once and the answer is filtered against what the account actually has:
  /// a track on a heart or a playlist, or any track of a subscribed album.
  /// A row that merely "exists" on NetEase is exactly what this question
  /// must not answer — the user never added it, and a search page headed
  /// "in your library" listing it is wrong in the one way that matters.
  @override
  Future<List<LibrarySong>> search(String query, {int limit = 40}) async {
    // A held track can rank well below the first page of the catalogue's own
    // relevance order, so the pool it is filtered from is wider than the
    // answer. Four times is a guess, but a cheap one: it is one request
    // either way, and the alternative is a row the account owns quietly
    // missing from its own library search.
    final found = await searchCatalogue(query, limit: limit * 4);
    if (found.isEmpty) return const [];
    final held = await _holds();
    return [
      for (final song in found)
        if (held.songs.contains(song.id) ||
            (song.albumId != null && held.albums.contains(song.albumId)))
          song,
    ].take(limit).toList();
  }

  /// The service's whole catalogue, held or not.
  ///
  /// The wide question, asked by playback's "does anyone have this recording"
  /// fallback and by the Explore tab. It is also the base of [search]: the
  /// only search the bridge offers is this one.
  @override
  Future<List<LibrarySong>> searchCatalogue(
    String query, {
    int limit = 40,
  }) async => (await _cloudSearch(query, limit: limit)).songs;

  /// `/cloudsearch` with each row's alternative names kept beside it.
  ///
  /// The neutral [LibrarySong] has nowhere to put an alias or a translated
  /// title, and a lyrics lookup is the one caller that needs them: the playing
  /// library may tag a track in a language the service files under its own.
  Future<({List<LibrarySong> songs, Map<String, List<String>> titles})>
  _cloudSearch(String query, {int limit = 40}) async {
    final term = query.trim();
    if (term.isEmpty) {
      return (songs: <LibrarySong>[], titles: <String, List<String>>{});
    }
    final body = await _call(
      '/cloudsearch',
      query: {'keywords': term, 'type': 1, 'limit': limit},
    );
    final result = body['result'];
    final raw = result is Map ? result['songs'] : null;
    final titles = <String, List<String>>{};
    if (raw is List) {
      for (final entry in raw) {
        if (entry is! Map || entry['id'] == null) continue;
        final names = _alternateTitles(entry);
        if (names.isNotEmpty) titles['${entry['id']}'] = names;
      }
    }
    return (songs: _songs(raw), titles: titles);
  }

  /// The service's other names for one catalogue row.
  ///
  /// `/cloudsearch` sends translated titles as `tns` and aliases as `alia`;
  /// older builds and the public search use `transNames`/`alias`. They are
  /// matched together with the primary title by a lyrics lookup.
  static List<String> _alternateTitles(Map<dynamic, dynamic> json) {
    final names = <String>[];
    for (final key in const ['alia', 'alias', 'tns', 'transNames']) {
      final raw = json[key];
      if (raw is! List) continue;
      for (final entry in raw) {
        if (entry is String && entry.trim().isNotEmpty) {
          names.add(entry.trim());
        }
      }
    }
    return names;
  }

  /// The held set, read once and kept for [holdsTtl].
  ///
  /// Three reads make it, and each is the account's own answer to "what do I
  /// have": `/likelist` (ids), `/user/playlist` (every playlist the account
  /// can see, each carrying its id-only `trackIds`), and `/album/sublist` for
  /// the subscribed albums. Only ids are kept — a held song needs no shape,
  /// because the catalogue row that matched it is what gets shown — so this
  /// costs three requests, not one per album.
  Future<
    ({
      Set<String> songs,
      Set<String> albums,
      Set<String> playlists,
      Set<String> ownPlaylists,
    })
  >
  _holds() async {
    final cached = _held;
    if (cached != null && DateTime.now().difference(_heldAt) < holdsTtl) {
      return cached;
    }
    final uid = await _uid();
    final songs = {...await _likes()};
    final playlistsBody = await _call('/user/playlist', query: {'uid': uid});
    final list = playlistsBody['playlist'];
    final playlists = <String>{};
    final own = <String>{};
    if (list is List) {
      for (final item in list) {
        if (item is! Map || item['id'] == null) continue;
        playlists.add('${item['id']}');
        // Only a playlist the account created can take a track; a collected
        // one belongs to somebody else, and NetEase refuses the write.
        if (item['userId'] == uid) own.add('${item['id']}');
        final trackIds = item['trackIds'];
        if (trackIds is! List) continue;
        for (final track in trackIds) {
          // Newer answers send `{id, v}`; older ones send the bare id.
          final id = track is Map ? track['id'] : track;
          if (id != null) songs.add('$id');
        }
      }
    }
    final albumsBody = await _call('/album/sublist', query: {'limit': 60});
    final data = albumsBody['data'];
    final albums = <String>{};
    if (data is List) {
      for (final item in data) {
        if (item is Map && item['id'] != null) albums.add('${item['id']}');
      }
    }
    final held = (
      songs: songs,
      albums: albums,
      playlists: playlists,
      ownPlaylists: own,
    );
    _held = held;
    _heldAt = DateTime.now();
    return held;
  }

  /// `/simi/song`: NetEase's own "similar songs" list for a track.
  ///
  /// The bridge answers with the whole song objects, so no second
  /// `/song/detail` request is needed. NetEase's neighbours are a
  /// recommendation, not a holdings check: a similar row may be a track the
  /// account has not added, which is fine here because it plays from the
  /// cloud account itself.
  @override
  Future<List<LibrarySong>> similarSongs(
    LibrarySong seed, {
    int limit = 30,
  }) async {
    final body = await _call(
      '/simi/song',
      query: {'id': seed.id, 'limit': limit},
    );
    return _songs(body['songs']);
  }

  @override
  Future<List<LibrarySong>> randomSongs({int size = 40}) async {
    // No random endpoint; the personalised new-song feed is the closest
    // thing the service curates itself.
    final body = await _call('/personalized/newsong', query: {'limit': size});
    final result = body['result'];
    final songs = _personalizedNewSongs(result);
    return songs..shuffle();
  }

  /// Unwraps `/personalized/newsong`, where `result` is a list of wrapper
  /// objects `{id, name, picUrl, song: {...}}` (while keeping support for the
  /// older `{songs: [...]}` shape).
  List<LibrarySong> _personalizedNewSongs(Object? result) {
    if (result is Map) return _songs(result['songs']);
    if (result is! List) return const [];
    final out = <LibrarySong>[];
    for (final entry in result) {
      if (entry is! Map) continue;
      final map = Map<String, dynamic>.from(entry);
      final rawSong = map['song'];
      if (rawSong is Map) {
        final songMap = Map<String, dynamic>.from(rawSong);
        final parsed = _song(songMap);
        final fallbackPic = _picUrl(map);
        out.add(
          parsed.artId == null && fallbackPic != null
              ? LibrarySong(
                  sourceId: parsed.sourceId,
                  id: parsed.id,
                  title: parsed.title,
                  artist: parsed.artist,
                  artistId: parsed.artistId,
                  album: parsed.album,
                  albumId: parsed.albumId,
                  artId: fallbackPic,
                  duration: parsed.duration,
                  track: parsed.track,
                  discNumber: parsed.discNumber,
                  year: parsed.year,
                )
              : parsed,
        );
      } else if (map['id'] != null) {
        out.add(_song(map));
      }
    }
    return out;
  }

  /// Curated shelves from NetEase Cloud Music:
  /// 1. Daily recommendations (`/recommend/songs`) as featured poster cards
  /// 2. Personalised playlists (`/recommend/resource`, falling back to
  ///    `/personalized`)
  /// 3. Personal FM (`/personal_fm`)
  /// 4. New album releases (`/album/newest`)
  /// 5. Official charts / toplists (`/toplist`)
  ///
  /// Each shelf is fetched in parallel and fails independently so a signed-out
  /// or rate-limited endpoint never blanks the rest of the dashboard.
  @override
  Future<List<LandingShelf>> landingShelves() async {
    final results = await Future.wait<LandingShelf?>([
      _dailyRecommendationsShelf(),
      _recommendedPlaylistsShelf(),
      _personalFmShelf(),
      _newAlbumsShelf(),
      _topChartsShelf(),
    ]);
    return [
      for (final shelf in results)
        if (shelf != null && !shelf.isEmpty) shelf,
    ];
  }

  Future<LandingShelf?> _dailyRecommendationsShelf() async {
    try {
      final daily = await _call('/recommend/songs');
      final data = daily['data'];
      final songs = _songs(data is Map ? data['dailySongs'] : null);
      if (songs.isEmpty) return null;
      return LandingShelf(
        title: 'shelfNeteaseDaily'.tr(),
        sourceId: id,
        featured: true,
        songs: songs,
      );
    } on LibraryException {
      return null;
    }
  }

  Future<LandingShelf?> _recommendedPlaylistsShelf() async {
    try {
      final body = await _call('/recommend/resource');
      final playlists = _playlists(body['recommend']);
      if (playlists.isNotEmpty) {
        return LandingShelf(
          title: 'shelfNeteasePlaylists'.tr(),
          sourceId: id,
          playlists: playlists.take(16).toList(),
        );
      }
    } on LibraryException {
      // Fall back to the unauthenticated personalised playlists feed below.
    }
    try {
      final body = await _call('/personalized', query: {'limit': 16});
      final playlists = _playlists(body['result']);
      if (playlists.isEmpty) return null;
      return LandingShelf(
        title: 'shelfNeteasePlaylists'.tr(),
        sourceId: id,
        playlists: playlists,
      );
    } on LibraryException {
      return null;
    }
  }

  Future<LandingShelf?> _personalFmShelf() async {
    try {
      final body = await _call('/personal_fm');
      final songs = _songs(body['data']);
      if (songs.isEmpty) return null;
      return LandingShelf(
        title: 'shelfNeteasePersonalFm'.tr(),
        sourceId: id,
        songs: songs,
      );
    } on LibraryException {
      return null;
    }
  }

  Future<LandingShelf?> _newAlbumsShelf() async {
    try {
      final body = await _call('/album/newest');
      final albums = _albums(body['albums']);
      if (albums.isEmpty) return null;
      return LandingShelf(
        title: 'shelfNeteaseNewAlbums'.tr(),
        sourceId: id,
        albums: albums.take(16).toList(),
      );
    } on LibraryException {
      return null;
    }
  }

  Future<LandingShelf?> _topChartsShelf() async {
    try {
      final body = await _call('/toplist');
      final charts = _playlists(body['list']);
      if (charts.isEmpty) return null;
      return LandingShelf(
        title: 'shelfNeteaseCharts'.tr(),
        sourceId: id,
        playlists: charts.take(16).toList(),
      );
    } on LibraryException {
      return null;
    }
  }

  /// What the account has, for the row that manages this connection.
  @override
  Future<LibraryDigest?> digest() async {
    try {
      final uid = await _uid();
      final body = await _call('/user/playlist', query: {'uid': uid});
      final list = body['playlist'];
      final own = list is List
          ? list
                .whereType<Map>()
                .where((item) => item['userId'] == uid)
                .toList()
          : const <Map>[];
      return LibraryDigest(
        sourceId: id,
        libraryTracks: own.isEmpty
            ? null
            : own.fold<int>(
                0,
                (total, item) =>
                    total + ((item['trackCount'] as num?)?.toInt() ?? 0),
              ),
      );
    } on LibraryException {
      return null;
    }
  }

  // ---- favourites ----------------------------------------------------------

  /// The red-heart list, answered as a set of ids.
  ///
  /// `/likelist` returns ids only, so whether one song is in it costs one
  /// read of the whole list. It is cached for a short window of its own —
  /// shorter than the held set's — because a heart write is the most common
  /// write and the next redraw asks again.
  Set<String>? _likedIds;
  DateTime _likedAt = DateTime.fromMillisecondsSinceEpoch(0);

  Future<Set<String>> _likes() async {
    final cached = _likedIds;
    if (cached != null &&
        DateTime.now().difference(_likedAt) < const Duration(seconds: 30)) {
      return cached;
    }
    final uid = await _uid();
    final body = await _call('/likelist', query: {'uid': uid});
    final ids = body['ids'];
    final liked = ids is List
        ? {for (final id in ids) '$id'}
        : const <String>{};
    _likedIds = liked;
    _likedAt = DateTime.now();
    return liked;
  }

  @override
  Future<bool> isFavourite(LibrarySong song) async {
    try {
      return (await _likes()).contains(song.id);
    } on LibraryException {
      return false;
    }
  }

  @override
  Future<void> setFavourite(LibrarySong song, {required bool value}) async {
    final body = await _http.post(
      '/like',
      query: {'id': song.id, 'like': value},
      mutating: true,
    );
    final code = (body['code'] as num?)?.toInt();
    if (code != 200) {
      throw _http.errorOf(body);
    }
    // Both sets are now wrong by one entry: the heart's own list and the
    // held set that a search filters by.
    _likedIds = null;
    _held = null;
  }

  /// The red-heart list, resolved to songs in one `/song/detail` read.
  ///
  /// `/likelist` answers ids only, so the ids are handed to the detail
  /// endpoint in batches: a per-id read would be one request per heart.
  @override
  Future<List<LibrarySong>> favouriteSongs() async {
    final ids = (await _likes()).toList();
    if (ids.isEmpty) return const [];
    final songs = <LibrarySong>[];
    for (var start = 0; start < ids.length; start += 100) {
      final batch = ids.sublist(
        start,
        start + 100 > ids.length ? ids.length : start + 100,
      );
      final body = await _call('/song/detail', query: {'ids': batch.join(',')});
      songs.addAll(_songs(body['songs']));
    }
    return songs;
  }

  // ---- store ---------------------------------------------------------------

  /// The store search behind Explore: songs, albums and playlists the
  /// service sells, whether or not the account has them.
  ///
  /// One `/cloudsearch` per kind, because the bridge takes a single `type`
  /// per call: pooling them would make the per-kind limit meaningless (a
  /// query with fifty matching albums and two tracks would return two
  /// tracks).
  ///
  /// A playlist row is a collection, not a track: the store's playlists are
  /// other people's lists, and the write for one is collecting it
  /// (`/playlist/subscribe`), which is why the row's button still adds.
  @override
  Future<CatalogSearch> searchCatalog(String query, {int limit = 25}) async {
    final term = query.trim();
    if (term.isEmpty) return const CatalogSearch();
    final bodies = await Future.wait([
      for (final type in const [1, 10, 1000])
        _call(
          '/cloudsearch',
          query: {'keywords': term, 'type': type, 'limit': limit},
        ),
    ]);
    Object? section(Map<String, dynamic> body, String key) {
      final result = body['result'];
      return result is Map ? result[key] : null;
    }

    return CatalogSearch(
      songs: _songs(section(bodies[0], 'songs')),
      albums: _albums(section(bodies[1], 'albums')),
      playlists: _playlists(section(bodies[2], 'playlists')),
    );
  }

  /// Puts a store result into the account.
  ///
  /// NetEase has no "add a track to my library" of its own: a song becomes
  /// held by being hearted or put in a playlist. The store maps each kind
  /// onto the write the service actually has — a liked song, a subscribed
  /// album, a collected playlist — and reports how many it accepted.
  @override
  Future<int> addToLibrary(CatalogKind kind, List<String> ids) async {
    if (ids.isEmpty) return 0;
    var added = 0;
    for (final id in ids) {
      final body = await _http.post(
        switch (kind) {
          CatalogKind.songs => '/like',
          CatalogKind.albums => '/album/sub',
          CatalogKind.playlists => '/playlist/subscribe',
        },
        query: switch (kind) {
          CatalogKind.songs => {'id': id, 'like': true},
          CatalogKind.albums || CatalogKind.playlists => {'id': id, 't': 1},
        },
        mutating: true,
      );
      final code = (body['code'] as num?)?.toInt();
      if (code == 200) {
        added++;
        continue;
      }
      // A song the account cannot heart is a refusal worth showing; an album
      // or playlist the service already had answers a non-200 as well, and
      // the row's own state says it was collected.
      if (kind == CatalogKind.songs) throw _http.errorOf(body);
    }
    // The account grew, so the set the library search filters by did.
    _held = null;
    return added;
  }

  /// The playlists the account can still add to: its own.
  ///
  /// A collected playlist is somebody else's list; `/playlist/tracks` refuses
  /// a write to it, so the picker must not offer one.
  @override
  Future<List<LibraryPlaylist>> editablePlaylists() async {
    final own = (await _holds()).ownPlaylists;
    if (own.isEmpty) return const [];
    return [
      for (final playlist in await playlists())
        if (own.contains(playlist.id)) playlist,
    ];
  }

  /// Appends [song] to one of the account's own [playlist]s.
  @override
  Future<void> addToPlaylist(LibraryPlaylist playlist, LibrarySong song) async {
    final body = await _http.post(
      '/playlist/tracks',
      query: {'op': 'add', 'pid': playlist.id, 'tracks': song.id},
      mutating: true,
    );
    final code = (body['code'] as num?)?.toInt();
    if (code != null && code != 200) throw _http.errorOf(body);
    _held = null;
  }

  // ---- playback ------------------------------------------------------------

  /// The playback URL, minted per request by the bridge.
  ///
  /// `/song/url/v1` answers `{data: [{url, freeTrialInfo, time, level}]}`. A
  /// track the account has no entitlement to still comes back with a URL — an
  /// excerpt, flagged by `freeTrialInfo` — and that is a refusal, not a
  /// playable answer: the caller is told with [PreviewOnlyException] so it can
  /// look for the full recording in another library and fall back to the
  /// excerpt only when nobody has it. A `null` url is the plain refusal (no
  /// licence in the region, or the track is gone).
  ///
  /// Two things make the answer less clear-cut than that, and both were
  /// reported as "the paywall check is wrong":
  ///
  /// * The quality asked for is part of the answer. An account without a
  ///   subscription gets a trial for a VIP-*quality* track even when the same
  ///   recording plays in full at a lower level, so asking only for `exhigh`
  ///   turned ordinary tracks into paywall hits. The levels are therefore
  ///   tried in order and the first full mint wins — at most one extra
  ///   request, and only on the answer that would otherwise have been a
  ///   refusal.
  /// * `freeTrialInfo` is a flag, not the file. When the mint reports a length
  ///   at least as long as the track, the URL is the whole recording and the
  ///   flag says something about the *privilege* the account has rather than
  ///   about what was handed over.
  final Map<String, (Uri, DateTime)> _streamCache = {};

  /// The levels to ask for, best first.
  ///
  /// `standard` is last because it is the one a free account is entitled to:
  /// it is what turns a false paywall into a playable track. A track shorter
  /// than any excerpt check still goes through the same two answers.
  static const _levels = ['exhigh', 'standard'];

  @override
  Future<Uri> resolveStreamUri(LibrarySong song) async {
    final cached = _streamCache[song.id];
    if (cached != null && DateTime.now().isBefore(cached.$2)) {
      return cached.$1;
    }
    Uri? excerpt;
    for (final level in _levels) {
      final body = await _call(
        '/song/url/v1',
        query: {'id': song.id, 'level': level},
      );
      final data = body['data'];
      final first = data is List && data.isNotEmpty ? data.first : null;
      final url = first is Map ? first['url'] : null;
      if (url is! String || url.isEmpty) continue;
      final uri = Uri.parse(url);
      if (first is Map && _isExcerpt(first, song)) {
        excerpt ??= uri;
        continue;
      }
      // The minted URL is short-lived; ten minutes keeps one queue position
      // from re-asking during a long listen without outliving the token.
      _streamCache[song.id] = (
        uri,
        DateTime.now().add(const Duration(minutes: 10)),
      );
      return uri;
    }
    if (excerpt != null) {
      throw PreviewOnlyException(
        excerpt,
        'This track is behind the NetEase paywall; only a preview is '
        'available.',
        messageKey: 'libraryNeteasePreviewOnly',
      );
    }
    throw const LibraryException(
      'This track cannot be played with the current account.',
      messageKey: 'libraryNeteaseUnavailable',
    );
  }

  /// Whether one minted `data` row is an excerpt rather than the track.
  ///
  /// The trial flag alone is not the answer: it is what the bridge reports
  /// about the account's entitlement, and a full file has been seen carrying
  /// it. The file's own length settles it when the track's length is known —
  /// an excerpt is far shorter — and the flag decides the rest.
  static bool _isExcerpt(Map<dynamic, dynamic> minted, LibrarySong song) {
    final trial = minted['freeTrialInfo'];
    if (trial == null) return false;
    final length = (minted['time'] as num?)?.toInt();
    final expected = song.duration.inMilliseconds;
    if (length == null || expected <= 0) return true;
    // A couple of seconds of slack: the file and the metadata are timed by
    // two different services and neither is exact.
    return length < expected - 2000;
  }

  /// Never called on this source: [Playback] asks [resolveStreamUri] first
  /// because the source has the capability.
  @override
  Uri streamUri(LibrarySong song) => throw const LibraryException(
    'NetEase tracks are streamed through a resolved URL.',
    messageKey: 'libraryNeteaseNoStream',
  );

  // ---- lyrics --------------------------------------------------------------

  /// The service's own lyrics, plain or synced.
  ///
  /// `/lyric` answers `lrc` (synced) and `tlyric` (translation) as LRC text;
  /// an empty answer means the song has none, which is not an error.
  @override
  Future<Lyrics> lyrics(LibrarySong song) async {
    final body = await _call('/lyric', query: {'id': song.id});
    final lrc = body['lrc'];
    final raw = lrc is Map ? lrc['lyric'] : null;
    if (raw is! String || raw.isEmpty) return Lyrics.empty;
    final main = await parseLrcAsync(raw);
    final tlyric = body['tlyric'];
    final translationRaw = tlyric is Map ? tlyric['lyric'] : null;
    if (translationRaw is! String || translationRaw.isEmpty) return main;
    final translation = await parseLrcAsync(translationRaw);
    return mergeLyricLayers(main: main, translation: translation);
  }

  // ---- lyrics lookup -------------------------------------------------------

  /// Whether this source can answer lyrics questions at all.
  ///
  /// A signed-out bridge still answers `/lyric` for any id, but searching a
  /// catalogue without a session is what NetEase rate-limits and eventually
  /// refuses, so an account that is not signed in does not offer the
  /// capability: the resolver falls through to the services that still can.
  bool get canQueryLyrics => (config.auth['cookie'] ?? '').isNotEmpty;

  @override
  double get weight => LyricsWeights.netease;

  /// Finds words for a song this account does not necessarily hold.
  ///
  /// The catalogue is searched by title and artist (the bridge's
  /// `/cloudsearch`), the matching rows are ranked with the same identity
  /// rules the rest of the app uses, and their `/lyric`s are read until one
  /// has words. A miss the service confirmed is [LyricsLookup.missing]; a
  /// session that has expired is *not* settled, because the same song would
  /// be found next time.
  @override
  Future<LyricsLookup> findLyrics(LyricsRequest song) async {
    if (!canQueryLyrics) return LyricsLookup.unknown;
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
    // The credit query is precise; the title alone follows only when it found
    // nothing, because a row credited with a featured artist or filed under
    // another spelling can be buried below the first query's answers.
    final queries = [credit, if (title.isNotEmpty && title != credit) title];

    var ranked = const <({LibrarySong song, double confidence})>[];
    // A lone answer is the search's own guess. It is kept as a last resort for
    // the case the tags cannot meet — a translated title, for instance — but
    // never displaces a row whose title and length agree.
    LibrarySong? loneCandidate;
    try {
      for (final query in queries) {
        // The catalogue, not the account: a local file or a Subsonic track
        // whose words only NetEase knows is exactly what this is for.
        final found = await _cloudSearch(query, limit: 10);
        if (found.songs.length == 1) {
          loneCandidate ??= found.songs.single;
        }
        ranked = _rankedLyricCandidates(identity, found.songs, found.titles);
        if (ranked.isNotEmpty) break;
      }
    } on LibraryException {
      // An expired session or a refusal is "could not ask", not "no such
      // lyric": caching it would blank every matching track.
      return LyricsLookup.unknown;
    }
    final lone = loneCandidate;
    if (lone != null && !ranked.any((row) => row.song.id == lone.id)) {
      ranked = [...ranked, (song: lone, confidence: 0.5)];
    }
    if (ranked.isEmpty) return LyricsLookup.missing;

    // A row that matched can still carry no words — an instrumental duplicate
    // of the same recording, for instance. The next-best row is tried before
    // reporting a miss, because the service does have a lyric for this song.
    for (final candidate in ranked.take(_lyricFetchAttempts)) {
      try {
        final found = await lyrics(candidate.song);
        if (found.isEmpty) continue;
        return LyricsLookup(
          result: LyricsHit(
            lyrics: found,
            origin: LyricsOrigin.netease,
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

  /// How many matched rows are asked for words before a miss is reported.
  static const _lyricFetchAttempts = 3;

  /// The catalogue rows that could be [wanted], best first.
  ///
  /// Same match as the unauthenticated client's lookup ([matchLyrics]), so an
  /// account and a guest accept the same tag drift. NetEase's title is the
  /// least reliable field it sends, so it is a preference and never a veto;
  /// the act and length decide whether the row is the recording. The ranking
  /// keeps a cover or an instrumental duplicate from crowding out the row the
  /// service actually has words for.
  static List<({LibrarySong song, double confidence})> _rankedLyricCandidates(
    TrackIdentity wanted,
    List<LibrarySong> candidates,
    Map<String, List<String>> titles,
  ) {
    final scored = <({LibrarySong song, double score, double confidence})>[];
    for (final candidate in candidates) {
      final match = matchLyrics(
        wanted,
        TrackIdentity.of(candidate),
        candidateTitles: titles[candidate.id] ?? const [],
        ignoreTitle: true,
      );
      if (match == null) continue;
      scored.add((
        song: candidate,
        score: match.score,
        confidence: match.confidence,
      ));
    }
    scored.sort((a, b) => b.score.compareTo(a.score));
    return [
      for (final row in scored) (song: row.song, confidence: row.confidence),
    ];
  }

  /// Free-text search over the catalogue, for the manual picker.
  ///
  /// The bridge has no lyric-full-text endpoint, so the search is over songs
  /// and each hit's words are fetched: a picker row is a song whose lyrics
  /// the user is about to adopt, and offering one that cannot be fetched would
  /// be a dead row.
  @override
  Future<List<LyricsCandidate>?> searchLyrics(String query) async {
    if (!canQueryLyrics) return null;
    final term = query.trim();
    if (term.isEmpty) return const [];
    final List<LibrarySong> songs;
    try {
      songs = await searchCatalogue(term, limit: 12);
    } on LibraryException {
      return null;
    }
    final candidates = <LyricsCandidate>[];
    for (final song in songs) {
      try {
        final found = await lyrics(song);
        if (found.isEmpty) continue;
        candidates.add(
          LyricsCandidate(
            id: int.tryParse(song.id),
            title: song.title,
            artistName: song.artist,
            albumName: song.album,
            origin: LyricsOrigin.netease,
            duration: song.duration == Duration.zero ? null : song.duration,
            lyrics: found,
          ),
        );
      } on LibraryException {
        // One unreadable row must not sink the whole search.
        continue;
      }
    }
    return candidates;
  }

  // ---- artwork ---------------------------------------------------------------

  @override
  Uri? artworkUri(String? artId, {int size = 600}) {
    if (artId == null || artId.isEmpty) return null;
    if (!artId.startsWith('http')) return null;
    // NetEase covers are served at a fixed size; `?param=WxH` asks the CDN
    // for a resize instead of downloading the original every time.
    return Uri.parse('$artId?param=${size}y$size');
  }

  // ---- mapping -------------------------------------------------------------

  LibrarySong _song(Map<String, dynamic> json) {
    final artists = json['ar'] ?? json['artists'];
    final first = artists is List && artists.isNotEmpty
        ? Map<String, dynamic>.from(artists.first as Map)
        : null;
    final album = json['al'] ?? json['album'];
    final albumMap = album is Map ? Map<String, dynamic>.from(album) : null;
    return LibrarySong(
      sourceId: id,
      id: '${json['id']}',
      title: json['name'] as String? ?? 'Untitled',
      artist: first?['name'] as String?,
      artistId: first?['id']?.toString(),
      album: albumMap?['name'] as String?,
      albumId: albumMap?['id']?.toString(),
      artId: albumMap != null ? _picUrl(albumMap) : null,
      duration: Duration(
        milliseconds: (json['dt'] ?? json['duration'] as num?)?.toInt() ?? 0,
      ),
      track: (json['no'] as num?)?.toInt(),
      discNumber: _discNumber(json['cd']),
      year: _year(json),
      // Fee 1 is VIP-only, 4 is a paid album, 8 is a low-quality free trial;
      // none of these change what the row shows, so they are not kept.
    );
  }

  List<LibrarySong> _songs(Object? raw) => raw is List
      ? [
          for (final item in raw)
            if (item is Map) _song(Map<String, dynamic>.from(item)),
        ]
      : const [];

  LibraryAlbum _album(Map<String, dynamic> json) {
    final artist = json['artist'] ?? json['ar'];
    final artistMap = artist is Map ? Map<String, dynamic>.from(artist) : null;
    return LibraryAlbum(
      sourceId: id,
      id: '${json['id']}',
      name: json['name'] as String? ?? 'Untitled',
      artist: artistMap?['name'] as String?,
      artistId: artistMap?['id']?.toString(),
      artId: _picUrl(json),
      songCount: (json['size'] as num?)?.toInt(),
      duration: Duration.zero,
      year: _publishTime(json),
      genre: null,
    );
  }

  List<LibraryAlbum> _albums(Object? raw) => raw is List
      ? [
          for (final item in raw)
            if (item is Map) _album(Map<String, dynamic>.from(item)),
        ]
      : const [];

  LibraryArtist _artist(Map<String, dynamic> json) => LibraryArtist(
    sourceId: id,
    id: '${json['id']}',
    name: json['name'] as String? ?? 'Unknown artist',
    artId: _picUrl(json),
  );

  List<LibraryArtist> _artists(Object? raw) => raw is List
      ? [
          for (final item in raw)
            if (item is Map) _artist(Map<String, dynamic>.from(item)),
        ]
      : const [];

  LibraryPlaylist _playlist(Map<String, dynamic> json) {
    final creator = json['creator'];
    final nickname = creator is Map ? (creator['nickname'] as String?) : null;
    final updateFreq = json['updateFrequency'] as String?;
    final copywriter = json['copywriter'] as String?;
    final subtitle = (nickname != null && nickname.isNotEmpty)
        ? nickname
        : (updateFreq != null && updateFreq.isNotEmpty)
        ? updateFreq
        : (copywriter != null && copywriter.isNotEmpty)
        ? copywriter
        : null;
    return LibraryPlaylist(
      sourceId: id,
      id: '${json['id']}',
      name: json['name'] as String? ?? 'Untitled playlist',
      owner: subtitle,
      songCount: (json['trackCount'] as num?)?.toInt(),
      duration: Duration.zero,
      artId: _picUrl(json),
    );
  }

  List<LibraryPlaylist> _playlists(Object? raw) => raw is List
      ? [
          for (final item in raw)
            if (item is Map) _playlist(Map<String, dynamic>.from(item)),
        ]
      : const [];

  /// The cover URL, whichever of the shapes the endpoints answer with.
  ///
  /// NetEase still returns protocol-relative (`//p1.music.126.net/…`) and plain
  /// `http://` covers. Both are served over TLS at the same path, and leaving
  /// them as they come means [artworkUri] refuses the handle or the platform
  /// blocks the load — an invisible cover either way.
  static String? _picUrl(Map<String, dynamic> json) {
    final url =
        json['picUrl'] ??
        json['coverImgUrl'] ??
        json['pic_str'] ??
        json['picUrl_str'];
    if (url is! String || url.isEmpty) return null;
    if (url.startsWith('//')) return 'https:$url';
    if (url.startsWith('http://')) return 'https://${url.substring(7)}';
    return url;
  }

  /// NetEase encodes disc numbers in `cd` as zero-padded strings (`"01"`,
  /// `"02"`), plain integers, or occasionally `"1/2"`.
  static int? _discNumber(Object? raw) {
    if (raw is num) {
      final value = raw.toInt();
      return value > 0 ? value : null;
    }
    if (raw is String) {
      final head = raw.trim().split('/').first.trim();
      final value = int.tryParse(head);
      return value != null && value > 0 ? value : null;
    }
    return null;
  }

  static int? _year(Map<String, dynamic> json) {
    final publish = json['publishTime'];
    if (publish is num && publish > 0) {
      return DateTime.fromMillisecondsSinceEpoch(publish.toInt()).year;
    }
    return null;
  }

  static int? _publishTime(Map<String, dynamic> json) => _year(json);
}
