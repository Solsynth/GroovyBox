import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:groovy_box/library/lrclib.dart';
import 'package:groovy_box/library/lyrics.dart';
import 'package:groovy_box/library/lyrics_store.dart';
import 'package:groovy_box/library/netease_adapter.dart';
import 'package:groovy_box/library/netease_lyrics.dart';
import 'package:groovy_box/library/providers.dart';
import 'package:groovy_box/library/source.dart';
import 'package:groovy_box/pulsar/providers.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// A local HTTP stand-in for `music.163.com`'s unauthenticated search and
/// lyric endpoints.
class _FakeNeteaseApi {
  _FakeNeteaseApi(this._server);

  final HttpServer _server;

  int? rateLimitSeconds;
  int? jsonErrorCode;
  bool offline = false;
  bool plainTextContentType = false;

  final List<Uri> requests = [];
  List<Map<String, Object?>> searchSongs = [];

  /// Answers one search by its `s` parameter, for tests that need the credit
  /// and title-only passes to differ.
  List<Map<String, Object?>> Function(String query)? onSearch;

  Map<int, Map<String, Object?>> lyricsById = {};

  static Future<_FakeNeteaseApi> start() async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final fake = _FakeNeteaseApi(server);
    server.listen(fake._handle);
    return fake;
  }

  String get baseUrl => 'http://127.0.0.1:${_server.port}';

  Future<void> close() => _server.close(force: true);

  Future<void> _handle(HttpRequest request) async {
    requests.add(request.uri);
    final response = request.response;

    if (offline) {
      await response.close();
      return;
    }
    if (rateLimitSeconds case final seconds?) {
      response.statusCode = HttpStatus.tooManyRequests;
      response.headers.set('retry-after', '$seconds');
      response.write(jsonEncode({'code': 429}));
      await response.close();
      return;
    }

    response.headers.contentType = plainTextContentType
        ? ContentType.text
        : ContentType.json;

    if (jsonErrorCode case final code?) {
      response.write(jsonEncode({'code': code, 'msg': 'Cheating'}));
      await response.close();
      return;
    }

    switch (request.uri.path) {
      case '/api/search/get':
        final query = request.uri.queryParameters['s'] ?? '';
        final songs = onSearch?.call(query) ?? searchSongs;
        response.write(
          jsonEncode({
            'code': 200,
            'result': {'songs': songs, 'songCount': songs.length},
          }),
        );
      case '/api/song/lyric':
        final id = int.tryParse(request.uri.queryParameters['id'] ?? '');
        final payload =
            (id != null ? lyricsById[id] : null) ??
            {'code': 200, 'nolyric': true};
        response.write(jsonEncode(payload));
      default:
        response.statusCode = HttpStatus.notFound;
        response.write('{}');
    }
    await response.close();
  }
}

Map<String, Object?> _songRow({
  required int id,
  required String name,
  String artist = 'YOASOBI',
  String album = 'THE BOOK',
  int durationMs = 261000,
  List<String> aliases = const [],
  List<String> translatedNames = const [],
}) => {
  'id': id,
  'name': name,
  'artists': [
    {'id': 1, 'name': artist},
  ],
  'album': {'id': 10, 'name': album},
  'duration': durationMs,
  if (aliases.isNotEmpty) 'alias': aliases,
  if (translatedNames.isNotEmpty) 'transNames': translatedNames,
};

const _track = LyricsRequest(
  sourceId: 'apple',
  id: 'am-1',
  title: '夜に駆ける',
  artist: 'YOASOBI',
  album: 'THE BOOK',
  duration: Duration(milliseconds: 261000),
);

NeteaseLyrics _client(_FakeNeteaseApi fake) =>
    NeteaseLyrics(baseUrl: fake.baseUrl, requestGap: Duration.zero);

void main() {
  late _FakeNeteaseApi fake;
  setUp(() async => fake = await _FakeNeteaseApi.start());
  tearDown(() => fake.close());

  test('searches, matches, and merges lrc, tlyric, and romalrc', () async {
    fake.plainTextContentType = true;
    fake.searchSongs = [
      _songRow(id: 1409311773, name: '夜に駆ける', durationMs: 261000),
    ];
    fake.lyricsById[1409311773] = {
      'code': 200,
      'lrc': {'lyric': '[00:01.00] 沈むように溶けてゆくように\n[00:05.50] 二人だけの空が広がる夜に'},
      'tlyric': {'lyric': '[00:01.00] 仿佛下沉般融化般\n[00:05.50] 在只有两人的天空延展的夜晚'},
      'romalrc': {
        'lyric': '[00:01.00] shizumu you ni tokete yuku you ni\n[00:05.50] futari dake no sora ga hirogaru yoru ni',
      },
    };

    final lookup = await _client(fake).findLyrics(_track);

    expect(lookup.settled, isTrue);
    expect(lookup.result, isNotNull);
    expect(lookup.result!.origin, LyricsOrigin.netease);
    expect(lookup.result!.id, 1409311773);
    expect(lookup.result!.accuracy, 1.0);
    expect(lookup.result!.lyrics.synced, isTrue);
    expect(lookup.result!.lyrics.lines, hasLength(2));
    expect(lookup.result!.lyrics.lines.first.text, '沈むように溶けてゆくように');
    expect(lookup.result!.lyrics.lines.first.translation, '仿佛下沉般融化般');
    expect(
      lookup.result!.lyrics.lines.first.pronunciation,
      'shizumu you ni tokete yuku you ni',
    );
    expect(fake.requests.map((u) => u.path), [
      '/api/search/get',
      '/api/song/lyric',
    ]);
    expect(fake.requests[1].queryParameters['lv'], '1');
    expect(fake.requests[1].queryParameters['tv'], '1');
    expect(fake.requests[1].queryParameters['rv'], '1');
    expect(fake.requests[1].queryParameters['yv'], '1');
  });

  test(
    'picks candidate within duration tolerance and rejects live takes',
    () async {
      fake.searchSongs = [
        _songRow(id: 1, name: '夜に駆ける', durationMs: 310000),
        _songRow(id: 2, name: '夜に駆ける', durationMs: 262500),
      ];
      fake.lyricsById[2] = {
        'code': 200,
        'lrc': {'lyric': '[00:01.00] matched studio take'},
      };

      final lookup = await _client(fake).findLyrics(_track);

      expect(lookup.settled, isTrue);
      expect(lookup.result!.id, 2);
      expect(lookup.result!.lyrics.lines.first.text, 'matched studio take');
    },
  );

  test(
    'rejects all candidates outside duration tolerance as settled miss',
    () async {
      fake.searchSongs = [_songRow(id: 1, name: '夜に駆ける', durationMs: 200000)];

      final lookup = await _client(fake).findLyrics(_track);

      expect(lookup.settled, isTrue);
      expect(lookup.result, isNull);
      // The credit query and the title-only pass both find nothing; neither
      // costs a lyric fetch, and the miss is settled.
      expect(fake.requests.map((u) => u.path), [
        '/api/search/get',
        '/api/search/get',
      ]);
    },
  );

  test('accepts romanized/localized artist mismatch when title & runtime match tightly', () async {
    fake.searchSongs = [
      _songRow(id: 42, name: '晴天', artist: '周杰伦', durationMs: 269500),
    ];
    fake.lyricsById[42] = {
      'code': 200,
      'lrc': {'lyric': '[00:28.00] 故事的小黄花'},
    };

    const request = LyricsRequest(
      sourceId: 'apple',
      id: 'am-2',
      title: '晴天',
      artist: 'Jay Chou',
      duration: Duration(milliseconds: 269000),
    );
    final lookup = await _client(fake).findLyrics(request);

    expect(lookup.settled, isTrue);
    expect(lookup.result!.id, 42);
  });

  test('accepts a different title when act and length agree', () async {
    fake.searchSongs = [_songRow(id: 74, name: '向夜晚奔去', durationMs: 261000)];
    fake.lyricsById[74] = {
      'code': 200,
      'lrc': {'lyric': '[00:01.00] 沈むように'},
    };

    const request = LyricsRequest(
      sourceId: 'apple',
      id: 'am-5',
      title: '夜に駆ける',
      artist: 'YOASOBI',
      duration: Duration(milliseconds: 261000),
    );
    final lookup = await _client(fake).findLyrics(request);

    expect(lookup.result, isNotNull);
    expect(lookup.result!.id, 74);
    expect(lookup.result!.accuracy, 1.0);
  });

  test(
    'accepts a translated title the service lists as another name',
    () async {
      fake.searchSongs = [
        _songRow(
          id: 73,
          name: '夜に駆ける',
          translatedNames: const ['向夜晚奔去'],
          durationMs: 261000,
        ),
      ];
      fake.lyricsById[73] = {
        'code': 200,
        'lrc': {'lyric': '[00:01.00] 沈むように'},
      };

      const request = LyricsRequest(
        sourceId: 'apple',
        id: 'am-3',
        title: '向夜晚奔去',
        artist: 'YOASOBI',
        duration: Duration(milliseconds: 261000),
      );
      final lookup = await _client(fake).findLyrics(request);

      expect(lookup.settled, isTrue);
      expect(lookup.result!.id, 73);
    },
  );

  test(
    'retries with the title alone when the credit query finds nothing',
    () async {
      // The fake answers the same rows for either query, so the first pass has
      // to be a different recording for the fallback to be observable.
      var searches = 0;
      fake.searchSongs = [
        _songRow(id: 1, name: 'Unrelated Song', durationMs: 261000),
      ];
      fake.lyricsById[1] = {
        'code': 200,
        'lrc': {'lyric': '[00:01.00] wrong words'},
      };
      fake.onSearch = (query) {
        searches++;
        if (query == '夜に駆ける YOASOBI') {
          // A different act and length: with the title ignored this is still
          // not this recording, so the title-only pass has to run.
          return [
            _songRow(
              id: 1,
              name: 'Unrelated Song',
              artist: 'Somebody Else',
              durationMs: 200000,
            ),
          ];
        }
        return [_songRow(id: 2, name: '夜に駆ける', durationMs: 261000)];
      };
      fake.lyricsById[2] = {
        'code': 200,
        'lrc': {'lyric': '[00:01.00] right words'},
      };

      final lookup = await _client(fake).findLyrics(_track);

      expect(lookup.result!.id, 2);
      expect(lookup.result!.lyrics.lines.first.text, 'right words');
      expect(searches, 2);
      expect(
        fake.requests
            .where((u) => u.path == '/api/search/get')
            .map((u) => u.queryParameters['s']),
        ['夜に駆ける YOASOBI', '夜に駆ける'],
      );
    },
  );

  test(
    'caches matched songId in memory and skips search on repeat lookup',
    () async {
      fake.searchSongs = [_songRow(id: 99, name: '夜に駆ける', durationMs: 261000)];
      fake.lyricsById[99] = {
        'code': 200,
        'lrc': {'lyric': '[00:01.00] line one'},
      };

      final client = _client(fake);
      final first = await client.findLyrics(_track);
      final second = await client.findLyrics(_track);

      expect(first.result!.id, 99);
      expect(second.result!.id, 99);
      expect(fake.requests.map((u) => u.path), [
        '/api/search/get',
        '/api/song/lyric',
        '/api/song/lyric',
      ]);
    },
  );

  test('falls back to yrc when lrc is absent', () async {
    fake.searchSongs = [_songRow(id: 77, name: '夜に駆ける', durationMs: 261000)];
    fake.lyricsById[77] = {
      'code': 200,
      'lrc': {'lyric': ''},
      'yrc': {
        'lyric':
            '{"t":0,"c":[{"tx":"作词: Ayase"}]}\n'
            '[1200,2000](1200,500,0)沈む(1700,500,0)ように\n'
            '[4500,1500](4500,1500,0)溶けてゆく',
      },
    };

    final lookup = await _client(fake).findLyrics(_track);

    expect(lookup.settled, isTrue);
    expect(lookup.result!.lyrics.synced, isTrue);
    expect(lookup.result!.lyrics.lines, hasLength(2));
    expect(
      lookup.result!.lyrics.lines[0].at,
      const Duration(milliseconds: 1200),
    );
    expect(lookup.result!.lyrics.lines[0].text, '沈むように');
    expect(lookup.result!.lyrics.lines[1].text, '溶けてゆく');
  });

  test('treats nolyric response as a settled miss', () async {
    fake.searchSongs = [_songRow(id: 55, name: '夜に駆ける', durationMs: 261000)];
    fake.lyricsById[55] = {'code': 200, 'nolyric': true};

    final lookup = await _client(fake).findLyrics(_track);

    expect(lookup.settled, isTrue);
    expect(lookup.result, isNull);
  });

  test(
    'HTTP 429 returns unsettled unknown and blocks subsequent requests',
    () async {
      fake.rateLimitSeconds = 60;
      final client = _client(fake);

      final first = await client.findLyrics(_track);
      final second = await client.findLyrics(_track);

      expect(first.settled, isFalse);
      expect(first.result, isNull);
      expect(second.settled, isFalse);
      expect(fake.requests, hasLength(1));
    },
  );

  test(
    'NetEase -460 risk-control code returns unsettled unknown and backs off',
    () async {
      fake.jsonErrorCode = -460;
      final client = _client(fake);

      final first = await client.findLyrics(_track);
      final second = await client.findLyrics(_track);

      expect(first.settled, isFalse);
      expect(second.settled, isFalse);
      expect(fake.requests, hasLength(1));
    },
  );

  test('offline failure returns unsettled unknown without throwing', () async {
    fake.offline = true;
    final lookup = await _client(fake).findLyrics(_track);

    expect(lookup.settled, isFalse);
    expect(lookup.result, isNull);
  });

  test('searchLyrics returns parsed candidates for manual picker and skips empty ones', () async {
    fake.searchSongs = [
      _songRow(id: 10, name: '夜に駆ける', durationMs: 261000),
      _songRow(id: 11, name: '夜に駆ける (Instrumental)', durationMs: 261000),
    ];
    fake.lyricsById[10] = {
      'code': 200,
      'lrc': {'lyric': '[00:01.00] 沈むように'},
      'tlyric': {'lyric': '[00:01.00] 仿佛下沉般'},
    };
    fake.lyricsById[11] = {'code': 200, 'nolyric': true};

    final results = await _client(fake).searchLyrics('YOASOBI 夜に駆ける');

    expect(results, isNotNull);
    expect(results, hasLength(1));
    expect(results!.single.id, 10);
    expect(results.single.origin, LyricsOrigin.netease);
    expect(results.single.lyrics.lines.first.translation, '仿佛下沉般');
  });

  group('lyricsQuerySourcesProvider wiring', () {
    ProviderContainer makeContainer(List<LibrarySource> sources) {
      return ProviderContainer(
        overrides: [
          librarySourcesProvider.overrideWithValue(sources),
          lrclibProvider.overrideWithValue(
            Lrclib(baseUrl: 'https://lrclib.example'),
          ),
          pulsarSessionProvider.overrideWithValue(const AsyncData(null)),
        ],
      );
    }

    test('includes direct NeteaseLyrics before Lrclib when no NetEase library is connected', () {
      final container = makeContainer(const []);
      addTearDown(container.dispose);

      final sources = container.read(lyricsQuerySourcesProvider);

      expect(sources, hasLength(2));
      expect(sources[0], isA<NeteaseLyrics>());
      expect(sources[1], isA<Lrclib>());
    });

    test(
      'uses connected signed-in NeteaseSource instead of direct NeteaseLyrics',
      () {
        final netease = NeteaseSource(
          const SourceConfig(
            id: 'netease-1',
            kind: LibraryKind.netease,
            baseUrl: 'https://netease-bridge.example',
            displayName: 'My NetEase',
            auth: {'cookie': 'MUSIC_U=abc123'},
          ),
        );
        final container = makeContainer([netease]);
        addTearDown(container.dispose);

        final sources = container.read(lyricsQuerySourcesProvider);

        expect(sources, hasLength(2));
        expect(sources[0], same(netease));
        expect(sources[1], isA<Lrclib>());
        expect(sources.whereType<NeteaseLyrics>(), isEmpty);
      },
    );

    test(
      'falls back to direct NeteaseLyrics when NeteaseSource has no cookie',
      () {
        final signedOut = NeteaseSource(
          const SourceConfig(
            id: 'netease-2',
            kind: LibraryKind.netease,
            baseUrl: 'https://netease-bridge.example',
            displayName: 'Signed Out NetEase',
            auth: {},
          ),
        );
        final container = makeContainer([signedOut]);
        addTearDown(container.dispose);

        final sources = container.read(lyricsQuerySourcesProvider);

        expect(sources, hasLength(2));
        expect(sources[0], isA<NeteaseLyrics>());
        expect(sources[1], isA<Lrclib>());
      },
    );
  });
}
