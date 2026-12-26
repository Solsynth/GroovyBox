import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:groovy_box/library/apple_adapter.dart';
import 'package:groovy_box/library/apple_kit.dart';
import 'package:groovy_box/library/models.dart';
import 'package:groovy_box/library/snapshot_cache.dart';
import 'package:groovy_box/library/source.dart';
import 'package:groovy_box/player/apple_player.dart';
import 'package:music_kit/music_kit.dart';

/// A MusicKit that answers what a signed-in account would.
class _FakeMusicKit implements MusicKitClient {
  bool authorized = true;
  String token = 'dev-token';
  String userTokenValue = 'user-token';
  final queued = <List<Map<String, dynamic>>>[];
  final queuedAs = <String>[];
  final sought = <Duration>[];
  Duration clock = Duration.zero;
  bool playing = false;

  /// Emits an auth failure while a queue is being pushed, the way a MusicKit JS
  /// host reports an instance that did not accept the stored session.
  bool rejectSession = false;
  final _errors = StreamController<MusicKitError>.broadcast();

  @override
  Future<void> configure({
    String? developerToken,
    String? musicUserToken,
    String? authMode,
    String? storefrontId,
  }) async {}

  @override
  Future<void> unauthorize() async {}

  @override
  Future<String?> fetchLyrics(String songId, {String? storefront}) async =>
      null;

  @override
  Future<String?> authorizeViaWeb({required String developerToken}) async =>
      userTokenValue;

  @override
  Future<bool> requestAuthorization() async => authorized;

  @override
  Future<String> developerToken() async => token;

  @override
  Future<String> userToken(String developerToken) async => userTokenValue;

  @override
  Future<void> setQueue(
    List<Map<String, dynamic>> items, {
    int startingAt = 0,
    String itemType = 'songs',
  }) async {
    queued.add(items);
    queuedAs.add(itemType);
    if (rejectSession) {
      // The host answers READY before the SET_QUEUE reply: the bridge sees the
      // refusal while the queue push is still in flight.
      _errors.add(
        const MusicKitError(
          code: 'ERR_AUTH_REQUIRED',
          message: 'The Apple Music web player is not signed in.',
        ),
      );
      await Future<void>.delayed(Duration.zero);
    }
  }

  @override
  Future<void> play() async {
    playing = true;
  }

  @override
  Future<void> pause() async {
    playing = false;
  }

  @override
  Future<void> stop() async {
    playing = false;
  }

  @override
  Future<void> clearQueue() async {
    playing = false;
  }

  @override
  Future<void> seek(Duration position) async {
    sought.add(position);
    clock = position;
  }

  @override
  Future<void> setVolume(double volume) async {}

  @override
  Stream<MusicKitError> get errors => _errors.stream;

  @override
  Future<Duration> playbackTime() async => clock;

  @override
  Stream<ApplePlayerStatus> get status => const Stream.empty();

  @override
  Stream<int> get queueIndex => const Stream.empty();

  @override
  Stream<AppleQueueEntry> get currentTrack => const Stream.empty();

  @override
  Future<void> skipNext() async {}

  @override
  Future<void> skipPrevious() async {}

  @override
  Stream<AppleQueue> get queue => const Stream.empty();
}

/// A minimal Apple Music API: the endpoints the adapter calls, with the field
/// names the service sends.
class _FakeApple {
  _FakeApple(this._server);

  final HttpServer _server;

  /// Reject every read the way an account without a subscription does.
  bool forbid = false;
  final Map<String, String> lastAuthorization = {};
  final Map<String, String> lastAcceptLanguage = {};

  /// Every add-to-library query the adapter sent, in order.
  final libraryAdds = <Map<String, String>>[];

  /// The query of the most recent catalog search, which the limit assertion
  /// reads.
  Map<String, String> lastCatalogQuery = const {};

  /// Every query the recently-added endpoint was asked with, in order: the
  /// adapter must not send `include` (Apple documents none for the endpoint
  /// and can refuse the whole request), and must follow the page's `next`.
  final recentlyAddedQueries = <Map<String, String>>[];

  /// The body of the most recent continuous-station request.
  Map<String, dynamic>? lastContinuousBody;

  /// Its query: the AMP endpoint expects the web platform marker.
  Map<String, String> lastContinuousQuery = const {};

  /// Answer the continuous-station endpoint with a refusal, so the fallback
  /// path can be exercised.
  bool failContinuous = false;

  static Future<_FakeApple> start() async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final fake = _FakeApple(server);
    server.listen(fake._handle);
    return fake;
  }

  String get baseUrl => 'http://127.0.0.1:${_server.port}';

  Future<void> close() => _server.close(force: true);

  Future<void> _handle(HttpRequest request) async {
    lastAuthorization[request.uri.path] =
        request.headers.value(HttpHeaders.authorizationHeader) ?? '';
    lastAcceptLanguage[request.uri.path] =
        request.headers.value('accept-language') ?? '';
    request.response.headers.contentType = ContentType.json;

    if (forbid) {
      request.response.statusCode = HttpStatus.forbidden;
      request.response.write('{"errors":[{"status":"403"}]}');
      await request.response.close();
      return;
    }

    final path = request.uri.path;
    if (request.method == 'POST' && path == '/v1/me/library') {
      libraryAdds.add(request.uri.queryParameters);
      request.response.statusCode = HttpStatus.accepted;
      await request.response.close();
      return;
    }
    if (request.method == 'POST' && path == '/v1/me/stations/continuous') {
      lastContinuousQuery = request.uri.queryParameters;
      final raw = await utf8.decoder.bind(request).join();
      lastContinuousBody = Map<String, dynamic>.from(jsonDecode(raw) as Map);
      if (failContinuous) {
        request.response.statusCode = HttpStatus.internalServerError;
        request.response.write('{"errors":[{"status":"500"}]}');
      } else {
        request.response.write(jsonEncode(_continuousStation()));
      }
      await request.response.close();
      return;
    }
    final body = switch (path) {
      '/v1/me/library/artists' => _artists(),
      '/v1/me/library/recently-added' => _recentlyAddedPage(request),
      '/v1/me/library/albums' => _albums(),
      final p
          when p.startsWith('/v1/me/library/albums/') &&
              p.endsWith('/tracks') =>
        _albumTracks(),
      '/v1/me/library/songs' => _songs(),
      '/v1/me/library/search' => _search(),
      '/v1/me/library/playlists' => _playlists(),
      '/v1/me/recommendations' => _recommendations(),
      '/v1/me/recommendations/mix-1/contents' => _mixContents(),
      '/v1/me/recommendations/mix-2/contents' => _albumMixContents(),
      '/v1/me/storefront' => _storefront(),
      '/v1/me/history/heavy-rotation' => _heavyRotation(),
      '/v1/catalog/us/playlists/pl.1/tracks' => _playlistTracks(),
      '/v1/me/library/playlists/p.2/tracks' => _playlistTracks(),
      final p when p.startsWith('/v1/catalog/') && p.endsWith('/search') =>
        _catalogSearch(request),
      final p
          when p.startsWith('/v1/catalog/') &&
              RegExp(r'/songs/\d+$').hasMatch(p) =>
        _catalogSong(p),
      _ => null,
    };
    if (body == null) {
      request.response.statusCode = HttpStatus.notFound;
      request.response.write('{"errors":[{"status":"404"}]}');
    } else {
      request.response.write(jsonEncode(body));
    }
    await request.response.close();
  }

  Map<String, dynamic> _artists() => {
    'data': [
      {
        'id': 'r.1',
        'type': 'library-artists',
        'attributes': {'name': 'Orville Peck'},
      },
    ],
    'meta': {'total': 1},
  };

  /// Two pages: the first is ten entries of which two are albums, the second
  /// carries one more album and no `next`. The adapter must follow the
  /// response's own subpath, which is where Apple puts the offset.
  Map<String, dynamic> _recentlyAddedPage(HttpRequest request) {
    final query = request.uri.queryParameters;
    recentlyAddedQueries.add(query);
    if (query['offset'] == '10') {
      return {
        'data': [_albumResource('l.3', 'Pony', added: '2022-08-01T00:00:00Z')],
      };
    }
    return {
      'next': '/v1/me/library/recently-added?offset=10',
      'data': [
        _albumResource('l.1', 'Bronco', added: '2022-08-06T02:18:57Z'),
        // Recently-added mixes playlists in; the adapter must drop them.
        {
          'id': 'p.1',
          'type': 'library-playlists',
          'attributes': {
            'name': 'A-team',
            'playParams': {'id': 'p.1', 'kind': 'playlist', 'isLibrary': true},
          },
        },
        _albumResource('l.2', 'Show Pony', added: '2022-08-02T00:00:00Z'),
      ],
    };
  }

  Map<String, dynamic> _albums() => {
    'data': [_albumResource('l.1', 'Bronco')],
    'meta': {'total': 1},
  };

  Map<String, dynamic> _albumTracks() => {
    'data': [
      _songResource('i.1', 'Daytona Sand'),
      _songResource('i.2', 'The Curse of the Blackened Eye'),
    ],
  };

  Map<String, dynamic> _songs() => {
    'data': [_songResource('i.1', 'Daytona Sand')],
    // Apple pages every collection and reports its size: the digest reads
    // that instead of paging the library to count it.
    'meta': {'total': 842},
  };

  /// One container whose contents are stations, and one whose title is a
  /// `{stringForDisplay}` map — both shapes this account actually gets.
  Map<String, dynamic> _recommendations() => {
    'data': [
      {
        'id': 'mix-1',
        'type': 'personal-recommendation',
        'attributes': {
          'title': {'stringForDisplay': 'Stations for you'},
          'resourceTypes': ['stations'],
        },
        'relationships': {
          'contents': {'href': '/v1/me/recommendations/mix-1/contents'},
        },
      },
      {
        'id': 'mix-2',
        'type': 'personal-recommendation',
        'attributes': {
          'title': 'Recent',
          'resourceTypes': ['albums'],
        },
        'relationships': {
          'contents': {'href': '/v1/me/recommendations/mix-2/contents'},
        },
      },
    ],
    'meta': {'total': 2},
  };

  Map<String, dynamic> _mixContents() => {
    'data': [
      {
        'id': 'ra.1',
        'type': 'stations',
        'attributes': {
          'name': 'Mirror Mirror Radio',
          'isLive': false,
          'mediaKind': 'audio',
          'url': 'https://music.apple.com/cn/station/x/ra.1',
          'playParams': {
            'format': 'tracks',
            'id': 'ra.1',
            'kind': 'radioStation',
          },
        },
      },
    ],
  };

  /// The station the continuous endpoint answers with, in the shape the
  /// adapter maps back into a radio row.
  Map<String, dynamic> _continuousStation() => {
    'results': {
      'station': {
        'id': 'ra.cp-1',
        'type': 'stations',
        'attributes': {
          'name': 'Station from seeds',
          'isLive': false,
          'mediaKind': 'audio',
          'url': 'https://music.apple.com/us/station/x/ra.cp-1',
          'playParams': {
            'id': 'ra.cp-1',
            'kind': 'radioStation',
            'format': 'tracks',
          },
        },
      },
    },
  };

  /// A "recently played" container mixes the kinds: albums, tracks, and the
  /// personal mixes Apple delivers as library/catalog playlists.
  Map<String, dynamic> _albumMixContents() => {
    'data': [
      _albumResource('l.1', 'Bronco'),
      _songResource('i.1', 'Daytona Sand'),
      {
        'id': 'pl.1',
        'type': 'playlists',
        'attributes': {
          'name': 'New Music Mix',
          'curatorName': 'Apple Music',
          'trackCount': 5,
          'artwork': {
            'url': 'https://is1-ssl.mzstatic.com/image/thumb/Music116/v4/x.jpg/{w}x{h}bb.jpg',
          },
        },
      },
      {
        'id': 'p.2',
        'type': 'library-playlists',
        'attributes': {
          'name': 'Chill Mix',
          'trackCount': 4,
          'artwork': {
            'url': 'https://is1-ssl.mzstatic.com/image/thumb/Music116/v4/x.jpg/{w}x{h}bb.jpg',
          },
        },
      },
    ],
  };

  Map<String, dynamic> _playlistTracks() => {
    'data': [_songResource('i.1', 'Daytona Sand')],
  };

  Map<String, dynamic> _heavyRotation() => {
    'data': [
      {
        'id': 'l.album-1',
        'type': 'library-albums',
        'attributes': {'name': 'An album'},
      },
      {
        'id': 'ra.2',
        'type': 'stations',
        'attributes': {
          'name': 'A station',
          'url': 'https://music.apple.com/cn/station/y/ra.2',
          'playParams': {'id': 'ra.2', 'kind': 'radioStation'},
        },
      },
    ],
  };

  Map<String, dynamic> _search() => {
    'results': {
      'library-songs': {
        'data': [_songResource('i.1', 'Daytona Sand')],
      },
    },
  };

  Map<String, dynamic> _playlists() => {
    'data': [
      {
        'id': 'p.1',
        'type': 'library-playlists',
        'attributes': {
          'name': 'A-team',
          'playParams': {'id': 'p.1', 'kind': 'playlist', 'isLibrary': true},
        },
      },
    ],
  };

  static Map<String, dynamic> _albumResource(
    String id,
    String name, {
    String? added,
  }) => {
    'id': id,
    'type': 'library-albums',
    'attributes': {
      'name': name,
      'artistName': 'Orville Peck',
      'trackCount': 2,
      'releaseDate': '2022-02-11',
      'genreNames': ['Country', 'Music'],
      'artwork': {
        'width': 1200,
        'height': 1200,
        'url': 'https://is1-ssl.mzstatic.com/image/thumb/Music116/v4/x.jpg/{w}x{h}bb.jpg',
      },
      'playParams': {'id': id, 'kind': 'album', 'isLibrary': true},
      'dateAdded': ?added,
    },
  };

  static Map<String, dynamic> _songResource(String id, String name) => {
    'id': id,
    'type': 'library-songs',
    'attributes': {
      'name': name,
      'artistName': 'Orville Peck',
      'albumName': 'Bronco',
      'discNumber': 1,
      'trackNumber': id == 'i.1' ? 1 : 2,
      'durationInMillis': 195160,
      'releaseDate': '2022-02-11',
      'genreNames': ['Country', 'Music'],
      'artwork': {
        'width': 1200,
        'height': 1200,
        'url': 'https://is1-ssl.mzstatic.com/image/thumb/Music116/v4/x.jpg/{w}x{h}bb.jpg',
      },
      'playParams': {
        'id': id,
        'kind': 'song',
        'isLibrary': true,
        'catalogId': '1607593874',
      },
    },
  };

  Map<String, dynamic> _storefront() => {
    'data': [
      {'id': 'us', 'type': 'storefronts'},
    ],
  };

  /// A catalog search: resources typed `songs`, whose ids are store ids.
  Map<String, dynamic> _catalogSearch(HttpRequest request) {
    lastCatalogQuery = request.uri.queryParameters;
    // "More like this" asks the same endpoint for a station; answer the
    // genre fallback distinctly from the store's song results.
    if (lastCatalogQuery['types'] == 'stations') {
      return {
        'results': {
          'stations': {
            'data': [
              {
                'id': 'ra.genre',
                'type': 'stations',
                'attributes': {
                  'name': 'Country Radio',
                  'url': 'https://music.apple.com/us/station/x/ra.genre',
                  'playParams': {'id': 'ra.genre', 'kind': 'radioStation'},
                },
              },
            ],
          },
        },
      };
    }
    return _catalogBody();
  }

  Map<String, dynamic> _catalogBody() => {
    'results': {
      'songs': {
        'data': [
          {
            'id': '1607593874',
            'type': 'songs',
            'attributes': {
              'name': 'Daytona Sand',
              'artistName': 'Orville Peck',
              'albumName': 'Bronco',
              'durationInMillis': 195160,
              'playParams': {'id': '1607593874', 'kind': 'song'},
            },
          },
        ],
      },
    },
  };

  /// One store song, as `/v1/catalog/{storefront}/songs/{id}` answers with the
  /// `include` the adapter asks for: names in the attributes, and the ids the
  /// credits open in the relationships.
  Map<String, dynamic> _catalogSong(String path) => {
    'data': [
      {
        'id': RegExp(r'/songs/(\d+)$').firstMatch(path)!.group(1),
        'type': 'songs',
        'attributes': {
          'name': 'Mesmerizer',
          'artistName': 'サツキ',
          'albumName': 'Mesmerizer',
          'durationInMillis': 156000,
          'artwork': {
            'width': 1200,
            'height': 1200,
            'url':
                'https://is1-ssl.mzstatic.com/image/thumb/store/{w}x{h}bb.jpg',
          },
          'playParams': {'id': '1745015575', 'kind': 'song'},
        },
        'relationships': {
          'artists': {
            'data': [
              {'id': '1563515380', 'type': 'artists'},
            ],
          },
          'albums': {
            'data': [
              {'id': '1745015574', 'type': 'albums'},
            ],
          },
        },
      },
    ],
  };
}

void main() {
  late _FakeApple server;
  late _FakeMusicKit kit;

  setUp(() async {
    server = await _FakeApple.start();
    kit = _FakeMusicKit();
  });
  tearDown(() async => server.close());

  SourceConfig connected() => SourceConfig(
    id: 'apple-1',
    kind: LibraryKind.appleMusic,
    baseUrl: server.baseUrl,
    displayName: 'Apple Music',
    auth: {'developerToken': 'dev-token', 'userToken': 'user-token'},
  );

  test('connect stores both tokens and proves the account reads', () async {
    final config = await AppleMusicAdapter(
      musicKit: kit,
      apiRoot: server.baseUrl,
    ).connect(baseUrl: '', username: '', password: '');

    expect(config.kind, LibraryKind.appleMusic);
    expect(config.auth['developerToken'], 'dev-token');
    expect(config.auth['userToken'], 'user-token');
    expect(config.displayName, 'Apple Music');
    expect(config.id, startsWith('appleMusic-'));
    // The one read connect performs went out with the developer token.
    expect(
      server.lastAuthorization['/v1/me/library/artists'],
      'Bearer dev-token',
    );
  });

  test('refuses to connect when authorization is denied', () async {
    kit.authorized = false;

    await expectLater(
      AppleMusicAdapter(musicKit: kit)
          .connect(baseUrl: '', username: '', password: ''),
      throwsA(
        isA<LibraryException>().having(
          (e) => e.messageKey,
          'messageKey',
          'libraryAppleMusicDenied',
        ),
      ),
    );
  });

  test('maps library songs, albums and their art', () async {
    final source = AppleMusicSource(connected());

    final songs = await source.albumSongs('l.1');
    expect(songs, hasLength(2));
    expect(songs.first.title, 'Daytona Sand');
    expect(songs.first.artist, 'Orville Peck');
    expect(songs.first.album, 'Bronco');
    expect(songs.first.duration, const Duration(milliseconds: 195160));
    expect(songs.first.track, 1);
    expect(songs.first.year, 2022);
    // Apple's genre list ends with "Music", which is not a genre.
    expect(songs.first.genre, 'Country');

    final albums = await source.albums();
    expect(albums.single.name, 'Bronco');
    expect(albums.single.songCount, 2);

    // Recently added drops the playlists mixed into the same list, follows
    // the page's own `next`, and asks for nothing the endpoint does not
    // document — an unsupported `include` is a 400, and an empty shelf.
    final recent = await source.recentlyAdded(limit: 10);
    expect(recent.map((album) => album.id), ['l.1', 'l.2', 'l.3']);
    expect(server.recentlyAddedQueries, hasLength(2));
    for (final query in server.recentlyAddedQueries) {
      expect(query.containsKey('include'), isFalse);
      expect(query.containsKey('limit'), isFalse);
    }
    expect(server.recentlyAddedQueries.last['offset'], '10');
  });

  test('resizes a cover by substituting its size template', () async {
    final source = AppleMusicSource(connected());
    final uri = source.artworkUri(
      'https://is1-ssl.mzstatic.com/image/thumb/Music116/v4/x.jpg/{w}x{h}bb.jpg',
      size: 480,
    );

    expect(uri.toString(), contains('/480x480bb.jpg'));
    expect(uri.toString(), isNot(contains('{w}')));
    expect(
      // A station's track reports this handle; it parses, but only the
      // system player can load it, so no fetchable cover may come of it.
      source.artworkUri('musickit://artwork/transient/600x600?id=abc'),
      isNull,
    );
  });

  test(
    'adding an album sends only a store id, never one already held',
    () async {
      final source = AppleMusicSource(connected());

      expect(await source.addToLibrary(CatalogKind.albums, ['1607593874']), 1);
      expect(server.libraryAdds, [
        {'ids[albums]': '1607593874'},
      ]);

      // A library album is already in the account; posting its library id would
      // be a write Apple refuses or ignores.
      expect(await source.addToLibrary(CatalogKind.albums, ['l.1']), 0);
      expect(server.libraryAdds, hasLength(1));
    },
  );

  test('search reads the library search endpoint', () async {
    final source = AppleMusicSource(connected());
    final songs = await source.search('Daytona');

    expect(songs.single.id, 'i.1');
    expect(
      server.lastAuthorization['/v1/me/library/search'],
      'Bearer dev-token',
    );
  });

  test('the store search asks for songs at a page the store accepts', () async {
    final source = AppleMusicSource(connected());
    final songs = await source.searchCatalogue('Daytona', limit: 40);

    expect(songs.single.id, '1607593874');
    expect(server.lastCatalogQuery['types'], 'songs');
    // The store refuses a page larger than 25 outright, so the ceiling is the
    // adapter's, not the caller's.
    expect(server.lastCatalogQuery['limit'], '25');
  });

  test('forwards the app locale on catalog requests', () async {
    final source = AppleMusicSource(connected(), language: 'ja-JP');
    final songs = await source.searchCatalogue('Daytona');

    expect(songs.single.id, '1607593874');
    expect(server.lastCatalogQuery['l'], 'ja-JP');
    expect(server.lastAcceptLanguage['/v1/catalog/us/search'], 'ja-JP');
  });

  test('a station is built from the tracks the user chose', () async {
    final source = AppleMusicSource(connected(), ampApiRoot: server.baseUrl);

    final station = await source.createStation([
      const LibrarySong(
        sourceId: 'apple-1',
        id: 'i.1',
        title: 'A library track',
        duration: Duration(minutes: 3),
        catalogId: '1607593874',
      ),
      const LibrarySong(
        sourceId: 'apple-1',
        id: '1745015575',
        title: 'A store track',
        duration: Duration(minutes: 3),
      ),
      // The same store recording again: one seed, not two.
      const LibrarySong(
        sourceId: 'apple-1',
        id: '1607593874',
        title: 'A store track',
        duration: Duration(minutes: 3),
      ),
    ]);

    expect(station.isRadio, isTrue);
    expect(station.sourceId, 'apple-1');
    expect(station.id, 'ra.cp-1');
    expect(station.title, 'Station from seeds');
    expect(station.radioPlayParams, containsPair('kind', 'radioStation'));
    expect(server.lastContinuousBody?['data'], [
      {'id': '1607593874', 'type': 'songs'},
      {'id': '1745015575', 'type': 'songs'},
    ]);
    expect(server.lastContinuousQuery['platform'], 'web');
  });

  test('an account-only seed keeps the library id a station accepts', () async {
    final source = AppleMusicSource(connected(), ampApiRoot: server.baseUrl);

    await source.createStation([
      const LibrarySong(
        sourceId: 'apple-1',
        id: 'i.9',
        title: 'Only in the account',
        duration: Duration(minutes: 3),
      ),
    ]);

    expect(server.lastContinuousBody?['data'], [
      {'id': 'i.9', 'type': 'library-songs'},
    ]);
  });

  test('more-like-this asks for a station seeded by the track', () async {
    final source = AppleMusicSource(connected(), ampApiRoot: server.baseUrl);

    final stations = await source.similarSongs(
      const LibrarySong(
        sourceId: 'apple-1',
        id: '1745015575',
        title: 'A store track',
        duration: Duration(minutes: 3),
        genre: 'Country',
        catalogId: '1745015575',
      ),
    );

    expect(stations.single.isRadio, isTrue);
    expect(stations.single.id, 'ra.cp-1');
    expect(server.lastContinuousBody?['data'], [
      {'id': '1745015575', 'type': 'songs'},
    ]);
  });

  test('a refused station falls back to the genre station', () async {
    server.failContinuous = true;
    final source = AppleMusicSource(connected(), ampApiRoot: server.baseUrl);

    final stations = await source.similarSongs(
      const LibrarySong(
        sourceId: 'apple-1',
        id: '1745015575',
        title: 'A store track',
        duration: Duration(minutes: 3),
        genre: 'Country',
        catalogId: '1745015575',
      ),
    );

    expect(stations.single.id, 'ra.genre');
    expect(server.lastCatalogQuery['types'], 'stations');
  });

  test('a forbidden account reports the subscription, not a crash', () async {
    server.forbid = true;
    final source = AppleMusicSource(connected());

    await expectLater(
      source.albums(),
      throwsA(
        isA<LibraryException>()
            .having((e) => e.code, 'code', 403)
            .having(
              (e) => e.messageKey,
              'messageKey',
              'libraryAppleMusicSubscription',
            ),
      ),
    );
  });

  test(
    'queue items carry the resource shape the system player decodes',
    () async {
      final song = LibrarySong(
        sourceId: 'apple-1',
        id: 'i.1',
        title: 'Daytona Sand',
        artist: 'Orville Peck',
        album: 'Bronco',
        duration: const Duration(milliseconds: 195160),
      );

      final item = AppleMusicSource(connected()).platformResource(song);
      expect(item['id'], 'i.1');
      expect(item['type'], 'songs');
      final attributes = item['attributes'] as Map<String, dynamic>;
      expect(attributes['name'], 'Daytona Sand');
      expect(attributes['durationInMillis'], 195160);
      expect((attributes['playParams'] as Map)['isLibrary'], isTrue);
    },
  );
  test('a catalog search result is not queued as a library item', () async {
    final source = AppleMusicSource(connected());
    final catalog = await source.searchCatalog('Daytona');
    final song = catalog.songs.single;

    // The store's id is not in the account's library; playParams claiming
    // isLibrary on it makes the system player fail with
    // MPMusicPlayerControllerErrorDomain 6.
    expect(song.catalogId, '1607593874');
    final playParams =
        (source.platformResource(song)['attributes'] as Map)['playParams']
            as Map;
    expect(playParams['isLibrary'], isNull);
  });

  test('a replayed copy keeps saying store, whoever built the song', () async {
    final source = AppleMusicSource(connected());
    // What the catalog hands back for a favourite: a song rebuilt from the
    // stored link, which carries the store id but no `catalogId` field.
    final replayed = const LibrarySong(
      sourceId: 'apple-1',
      id: '1745015575',
      title: 'Daytona Sand',
      duration: Duration(minutes: 3),
    );
    final playParams =
        (source.platformResource(replayed)['attributes'] as Map)['playParams']
            as Map;
    // Claiming isLibrary on a store id is what made a replayed favourite
    // fail with MPMusicPlayerControllerErrorDomain 6.
    expect(playParams['isLibrary'], isNull);
  });

  test('the player bridge hands the run to the system player', () async {
    final songs = [
      for (var i = 0; i < 3; i++)
        LibrarySong(
          sourceId: 'apple-1',
          id: 'i.$i',
          title: 'Daytona Sand $i',
          duration: const Duration(minutes: 3),
        ),
    ];
    var positions = <Duration>[];
    final bridge = ApplePlayer(
      kit,
      onStatus: (_) {},
      onPosition: positions.add,
      onAdvance: (_) {},
      onTrack: (_) {},
      sourceFor: (_) => AppleMusicSource(connected()),
    );

    // Everything from the current track on, so the system has somewhere to
    // advance to instead of stopping at the end of a one-item queue.
    await bridge.open(songs, 1);
    expect(kit.queued.single.map((item) => item['id']), ['i.1', 'i.2']);

    await bridge.seek(const Duration(seconds: 42));
    expect(kit.sought.single, const Duration(seconds: 42));
    expect(positions.last, const Duration(seconds: 42));
    bridge.dispose();
  });

  test('a host without a session is never started', () async {
    final song = LibrarySong(
      sourceId: 'apple-1',
      id: 'i.1',
      title: 'Daytona Sand',
      duration: const Duration(minutes: 3),
    );
    kit.rejectSession = true;
    final failures = <MusicKitError>[];
    final bridge = ApplePlayer(
      kit,
      onStatus: (_) {},
      onPosition: (_) {},
      onAdvance: (_) {},
      onTrack: (_) {},
      onError: failures.add,
      sourceFor: (_) => AppleMusicSource(connected()),
    );

    // MusicKit JS refuses the token the way a real host does, while the queue
    // is being pushed. Starting it anyway would stream a 30-second preview and
    // enter a clip in the play history.
    await bridge.open([song], 0);
    expect(kit.playing, isFalse);
    expect(bridge.isLoaded, isFalse);
    expect(failures.single.code, 'ERR_AUTH_REQUIRED');
    bridge.dispose();
  });

  test('a seek keeps a running track playing', () async {
    final song = LibrarySong(
      sourceId: 'apple-1',
      id: 'i.1',
      title: 'Daytona Sand',
      duration: const Duration(minutes: 3),
    );
    final bridge = ApplePlayer(
      kit,
      onStatus: (_) {},
      onPosition: (_) {},
      onAdvance: (_) {},
      onTrack: (_) {},
      sourceFor: (_) => AppleMusicSource(connected()),
    );
    await bridge.open([song], 0);
    expect(kit.playing, isTrue);

    // Seeking pauses the system player; a drag of the scrubber must not stop
    // the music.
    await bridge.seek(const Duration(seconds: 30));
    expect(kit.playing, isTrue);
    bridge.dispose();
  });

  test(
    'recommendations become shelves, with albums and stations both kept',
    () async {
      final source = AppleMusicSource(connected());
      final shelves = await source.landingShelves();

      // Both containers answer: one is stations, the other mixes an album
      // with a track.
      expect(shelves, hasLength(2));
      final stations = shelves.firstWhere((s) => s.title == 'Stations for you');
      expect(stations.songs.single.isRadio, isTrue);
      expect(stations.albums, isEmpty);

      final recent = shelves.firstWhere((s) => s.title == 'Recent');
      expect(recent.songs.single.title, 'Daytona Sand');
      expect(recent.albums.single.name, 'Bronco');
      expect(recent.albums.single.artist, 'Orville Peck');
      expect(
        recent.playlists.map((playlist) => playlist.name),
        containsAll(['New Music Mix', 'Chill Mix']),
      );
      final mix = recent.playlists.firstWhere((p) => p.id == 'pl.1');
      expect(mix.owner, 'Apple Music');
      expect(mix.songCount, 5);
      expect(mix.artId, contains('{w}x{h}'));
      expect((await source.playlistSongs('pl.1')).single.title, 'Daytona Sand');
      expect((await source.playlistSongs('p.2')).single.title, 'Daytona Sand');

      // A station is written to the saved session and read back, so everything
      // the platform player needs has to survive JSON.
      final restored = LibrarySong.fromJson(stations.songs.single.toJson());
      expect(restored.isRadio, isTrue);
      expect(restored.radioUrl, 'https://music.apple.com/cn/station/x/ra.1');
      final resource = source.platformResource(restored);
      expect(resource['type'], 'stations');
      expect(
        (resource['attributes'] as Map)['playParams'],
        containsPair('kind', 'radioStation'),
      );

      // The shelf snapshot carries the album covers too, so the dashboard can
      // paint them before the account answers again.
      final snapshot = SnapshotShelfJson.fromSnapshotJson(
        recent.toSnapshotJson(),
      );
      expect(snapshot.albums.single.name, 'Bronco');
      expect(snapshot.songs.single.title, 'Daytona Sand');
    },
  );

  test('the digest reports the library size', () async {
    final digest = await AppleMusicSource(connected()).digest();

    expect(digest?.libraryTracks, 842);
  });

  test('a station is queued as a station, alone', () async {
    final station = LibrarySong(
      sourceId: 'apple-1',
      id: 'ra.1',
      title: 'Mirror Mirror Radio',
      duration: Duration.zero,
      isRadio: true,
      radioUrl: 'https://music.apple.com/cn/station/x/ra.1',
      radioPlayParams: const {'kind': 'radioStation', 'id': 'ra.1'},
    );
    final bridge = ApplePlayer(
      kit,
      onStatus: (_) {},
      onPosition: (_) {},
      onAdvance: (_) {},
      onTrack: (_) {},
      sourceFor: (_) => AppleMusicSource(connected()),
    );
    await bridge.open([station], 0);
    expect(kit.queuedAs.single, 'stations');
    expect(kit.queued.single.single['id'], 'ra.1');
    bridge.dispose();
  });

  test(
    'a library song names the store id its row can be asked about',
    () async {
      final source = AppleMusicSource(connected());
      final songs = await source.albumSongs('l.1');

      // The library id is the row's own; the store id behind it is what the
      // store, the ratings and every write are keyed by. `playParams` is the
      // only place the library resource states the correspondence.
      expect(songs.first.id, 'i.1');
      expect(songs.first.catalogId, '1607593874');
      // ...and it does not change which kind of id the system player is given.
      final playParams =
          (source.platformResource(songs.first)['attributes']
                  as Map)['playParams']
              as Map;
      expect(playParams['isLibrary'], isTrue);
    },
  );

  test('a store song is described with the ids its credits open', () async {
    final source = AppleMusicSource(connected());
    final described = await source.describe(
      const LibrarySong(
        sourceId: 'apple-1',
        id: '1745015575',
        title: 'Mesmerizer',
        duration: Duration(milliseconds: 156000),
        catalogId: '1745015575',
      ),
    );

    // A station's track arrives as a title and an id: "Go to artist" and "Go
    // to album" are only live if the relationships come back with the names.
    expect(described?.artist, 'サツキ');
    expect(described?.artistId, '1563515380');
    expect(described?.album, 'Mesmerizer');
    expect(described?.albumId, '1745015574');
    expect(described?.artId, contains('{w}x{h}'));
  });

  test('a described song is what the cover resolution reads', () async {
    final source = AppleMusicSource(connected());
    final song = const LibrarySong(
      sourceId: 'apple-1',
      id: '1745015575',
      title: 'Mesmerizer',
      duration: Duration(milliseconds: 156000),
      catalogId: '1745015575',
      // What the system player reports for a generated track.
      artId: 'musicKit://artwork/transient/600x600?id=abc',
    );

    expect(
      await source.artworkTemplate(song),
      contains('{w}x{h}bb.jpg'),
      reason: 'the store template replaces the unloadable handle',
    );
  });
}
