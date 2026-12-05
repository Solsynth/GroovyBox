import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:groovy_box/core/app.dart';
import 'package:groovy_box/core/connectivity.dart';
import 'package:groovy_box/data/local/library_database.dart';
import 'package:groovy_box/library/catalog.dart';
import 'package:groovy_box/library/downloads.dart';
import 'package:groovy_box/library/lyrics.dart';
import 'package:groovy_box/library/lyrics_resolver.dart';
import 'package:groovy_box/library/lyrics_store.dart';
import 'package:groovy_box/library/models.dart';
import 'package:groovy_box/library/providers.dart';
import 'package:groovy_box/library/source.dart';
import 'package:groovy_box/library/subsonic_adapter.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A server that hands out one track and one cover, and can go away.
class _Server {
  _Server._(this._server);

  final HttpServer _server;

  /// Bytes served by the stream endpoint, so a test can check the copy is the
  /// answer and not a placeholder.
  static final audio = List<int>.generate(64 * 1024, (index) => index % 251);

  static Future<_Server> start() async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final fake = _Server._(server);
    server.listen(fake._handle);
    return fake;
  }

  String get baseUrl => 'http://127.0.0.1:${_server.port}';

  SourceConfig get config => SourceConfig(
    id: 'home',
    kind: LibraryKind.subsonic,
    baseUrl: baseUrl,
    displayName: 'Home',
    auth: {'username': 'u', 'token': 't', 'salt': 's'},
  );

  Future<void> _handle(HttpRequest request) async {
    final path = request.uri.path;
    if (path.endsWith('/rest/getAlbumList2')) {
      final offset =
          int.tryParse(request.uri.queryParameters['offset'] ?? '0') ?? 0;
      request.response.headers.contentType = ContentType.json;
      request.response.write(
        jsonEncode({
          'subsonic-response': {
            'status': 'ok',
            'albumList2': {
              'album': offset == 0
                  ? [
                      {
                        'id': 'a1',
                        'name': 'Parachutes',
                        'artist': 'Coldplay',
                        'songCount': 1,
                        'duration': 266,
                      },
                    ]
                  : <Object>[],
            },
          },
        }),
      );
      await request.response.close();
      return;
    }
    if (path.endsWith('/rest/getAlbum')) {
      request.response.headers.contentType = ContentType.json;
      request.response.write(
        jsonEncode({
          'subsonic-response': {
            'status': 'ok',
            'album': {
              'id': 'a1',
              'name': 'Parachutes',
              'artist': 'Coldplay',
              'song': [
                {
                  'id': 's1',
                  'title': 'Yellow',
                  'artist': 'Coldplay',
                  'album': 'Parachutes',
                  'albumId': 'a1',
                  'duration': 266,
                },
              ],
            },
          },
        }),
      );
      await request.response.close();
      return;
    }
    if (path.endsWith('/rest/stream')) {
      request.response.headers.contentType = ContentType('audio', 'mpeg');
      request.response.contentLength = audio.length;
      request.response.add(audio);
      await request.response.close();
      return;
    }
    if (path.endsWith('/rest/getCoverArt')) {
      // A one-pixel GIF: enough for the cover path to write a file.
      final bytes = base64Decode(
        'R0lGODlhAQABAIAAAAAAAP///yH5BAEAAAAALAAAAAABAAEAAAIBRAA7',
      );
      request.response.headers.contentType = ContentType('image', 'gif');
      request.response.add(bytes);
      await request.response.close();
      return;
    }
    if (path.endsWith('/rest/getLyricsBySongId')) {
      request.response.headers.contentType = ContentType.json;
      request.response.write(
        jsonEncode({
          'subsonic-response': {
            'status': 'ok',
            'lyricsList': {
              'structuredLyrics': [
                {
                  'synced': true,
                  'lang': 'eng',
                  'line': [
                    {'start': 1000, 'value': 'Look at the stars'},
                  ],
                },
              ],
            },
          },
        }),
      );
      await request.response.close();
      return;
    }
    request.response.statusCode = 404;
    await request.response.close();
  }

  Future<void> close() => _server.close(force: true);
}

const _song = LibrarySong(
  sourceId: 'home',
  id: 's1',
  title: 'Yellow',
  artist: 'Coldplay',
  album: 'Parachutes',
  artId: 'a1',
  duration: Duration(seconds: 266),
);

void main() {
  late _Server server;
  late LibraryDatabase db;
  late Directory directory;
  late DownloadService service;

  setUp(() async {
    server = await _Server.start();
    db = LibraryDatabase(NativeDatabase.memory());
    directory = await Directory.systemTemp.createTemp('groovybox-downloads');
    service = DownloadService(
      database: db,
      directory: directory.path,
      sources: () => {'home': SubsonicSource(server.config)},
    );
  });

  tearDown(() async {
    await server.close();
    await db.close();
    if (await directory.exists()) await directory.delete(recursive: true);
  });

  test('the queue counts what is ahead and weighs the track in flight', () {
    const queued = LibrarySong(
      sourceId: 'home',
      id: 's2',
      title: 'Sparks',
      duration: Duration(minutes: 3),
    );
    const running = LibrarySong(
      sourceId: 'home',
      id: 's3',
      title: 'Trouble',
      duration: Duration(minutes: 3),
    );
    const failed = LibrarySong(
      sourceId: 'home',
      id: 's4',
      title: 'Parachutes',
      duration: Duration(minutes: 3),
    );
    final queue = DownloadQueue([
      DownloadTask(
        song: _song,
        progress: const DownloadProgress(DownloadPhase.done),
      ),
      DownloadTask(
        song: running,
        progress: const DownloadProgress(DownloadPhase.running, fraction: 0.5),
      ),
      DownloadTask(
        song: queued,
        progress: const DownloadProgress(DownloadPhase.queued),
      ),
      DownloadTask(
        song: failed,
        progress: const DownloadProgress(
          DownloadPhase.failed,
          error: 'No answer',
        ),
      ),
    ]);

    expect(queue.total, 4);
    expect(queue.done, 1);
    expect(queue.running, 1);
    expect(queue.queued, 1);
    expect(queue.failed, 1);
    expect(queue.remaining, 2);
    expect(queue.isActive, isTrue);
    expect(queue.current?.song.id, 's3');
    // One finished track plus half of the one arriving, out of four.
    expect(queue.fraction, closeTo(1.5 / 4, 1e-9));
    // A finished track is in the downloads list below, not in the queue.
    expect(queue.unfinished.map((task) => task.song.id), ['s3', 's2', 's4']);
  });

  test('a server library can be walked album by album', () async {
    final source = SubsonicSource(server.config);

    expect(source, isA<WholeLibrarySource>());
    final batches = await (source as WholeLibrarySource)
        .allSongBatches()
        .toList();
    expect(batches, hasLength(1));
    expect(batches.single.single.title, 'Yellow');
    expect(batches.single.single.album, 'Parachutes');
  });

  test('a downloaded track is the bytes the server served', () async {
    final fractions = <double>[];
    await service.download(_song, onProgress: fractions.add);

    final path = await service.downloadedFile(_song);
    expect(path, isNotNull);
    expect(await File(path!).readAsBytes(), _Server.audio);
    // The size is reported as the copy grows, not only at the end.
    expect(fractions, isNotEmpty);

    final row = await db.downloadOf('home', 's1');
    expect(row, isNotNull);
    expect(row!.title, 'Yellow');
    expect(row.artist, 'Coldplay');
    expect(row.sizeBytes, _Server.audio.length);
    expect(row.artPath, isNotNull);
    expect(await File('${directory.path}/${row.artPath}').exists(), isTrue);
  });

  test('the copy plays after the library is gone', () async {
    await service.download(_song);
    await server.close();

    final path = await service.downloadedFile(_song);
    expect(path, isNotNull);
    expect(await File(path!).length(), _Server.audio.length);
  });

  test('downloading twice keeps one copy', () async {
    await service.download(_song);
    await service.download(_song);

    expect((await db.downloadTotals()).count, 1);
    final files = await directory
        .list()
        .where((entry) => entry is File)
        .toList();
    expect(files.where((file) => file.path.endsWith('.mp3')), hasLength(1));
  });

  test('removing a download deletes the bytes and the row', () async {
    await service.download(_song);
    final path = await service.downloadedFile(_song);

    await service.remove(_song);

    expect(await db.downloadOf('home', 's1'), isNull);
    expect(await File(path!).exists(), isFalse);
    expect(await service.downloadedFile(_song), isNull);
  });

  test('a removed row is not a download, even if bytes survive', () async {
    await service.download(_song);
    final path = await service.downloadedFile(_song);
    await db.removeDownload('home', 's1');

    // The file on disk is orphaned, not playable: the row is the record.
    expect(await service.downloadedFile(_song), isNull);
    expect(await File(path!).exists(), isTrue);
  });

  test('sweeping deletes files no row claims', () async {
    await service.download(_song);
    final orphan = File('${directory.path}/leftover.mp3');
    await orphan.writeAsBytes([1, 2, 3]);

    await service.sweep();

    expect(await orphan.exists(), isFalse);
    expect(await service.downloadedFile(_song), isNotNull);
  });

  test('everything downloaded can be emptied at once', () async {
    await service.download(_song);
    await service.removeAll();

    expect((await db.downloadTotals()).count, 0);
    expect((await service.all()), isEmpty);
  });

  test('a radio station is refused before any request', () async {
    await expectLater(
      service.download(
        const LibrarySong(
          sourceId: 'home',
          id: 'station',
          title: 'Radio',
          duration: Duration.zero,
          isRadio: true,
        ),
      ),
      throwsA(isA<LibraryException>()),
    );
  });

  test('downloading a track also fetches and caches its lyrics for offline play', () async {
    final catalog = LibraryCatalog(db);
    final store = LyricsStore(db);
    final source = SubsonicSource(server.config);
    final resolver = LyricsResolver(
      catalog: catalog,
      store: store,
      queries: () => const [],
      sourceFor: (id) => id == 'home' ? source : null,
    );
    final withLyrics = DownloadService(
      database: db,
      directory: directory.path,
      sources: () => {'home': source},
      fetchLyrics: (song) => resolver.resolve(LyricsRequest.of(song)),
    );

    await withLyrics.download(_song);
    await server.close();

    final downloaded = (await withLyrics.all()).single.song;
    final offlineResolver = LyricsResolver(
      catalog: catalog,
      store: store,
      queries: () => const [],
    );
    final lyrics = await offlineResolver.resolve(LyricsRequest.of(downloaded));
    expect(lyrics.synced, isTrue);
    expect(lyrics.lines.map((line) => line.text), ['Look at the stars']);
  });

  test('a failing lyrics lookup still leaves a playable download', () async {
    final withFailingLyrics = DownloadService(
      database: db,
      directory: directory.path,
      sources: () => {'home': SubsonicSource(server.config)},
      fetchLyrics: (_) async => throw Exception('lyrics service down'),
    );

    await withFailingLyrics.download(_song);

    final path = await withFailingLyrics.downloadedFile(_song);
    expect(path, isNotNull);
    expect(await File(path!).readAsBytes(), _Server.audio);
  });

  test('syncDownloadedLyrics checks existing downloads and caches missing lyrics', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    // Download the track first without lyrics.
    await service.download(_song);
    expect(await LyricsStore(db).count(), 0);

    final source = SubsonicSource(server.config);
    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        networkStatusProvider.overrideWith(
          () => NetworkStatus(initial: true, checkOnBuild: false),
        ),
        libraryDatabaseProvider.overrideWithValue(db),
        defaultDownloadDirectoryProvider.overrideWithValue(directory.path),
        librarySourcesProvider.overrideWithValue([source]),
        lyricsResolverProvider.overrideWith(
          (ref) async => LyricsResolver(
            catalog: ref.watch(libraryCatalogProvider),
            store: ref.watch(lyricsStoreProvider),
            queries: () => const [],
            sourceFor: (id) => id == 'home' ? source : null,
          ),
        ),
      ],
    );
    addTearDown(container.dispose);

    final first = await container
        .read(downloadsControllerProvider.notifier)
        .syncDownloadedLyrics();
    expect(first.fetched, 1);
    expect(first.alreadyStored, 0);
    expect(await LyricsStore(db).count(), 1);

    // Second pass skips tracks that already have stored lyrics.
    final second = await container
        .read(downloadsControllerProvider.notifier)
        .syncDownloadedLyrics();
    expect(second.fetched, 0);
    expect(second.alreadyStored, 1);
  });

  test('changing the download directory moves audio and artwork and can reset', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    await service.download(_song);
    final oldAudio = await service.downloadedFile(_song);
    final oldArtRel = (await db.downloadOf('home', 's1'))!.artPath!;
    final oldArt = File('${directory.path}/$oldArtRel');
    expect(await File(oldAudio!).exists(), isTrue);
    expect(await oldArt.exists(), isTrue);

    final customDir = await Directory.systemTemp.createTemp(
      'groovybox-custom-dl',
    );
    addTearDown(() async {
      if (await customDir.exists()) await customDir.delete(recursive: true);
    });

    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        networkStatusProvider.overrideWith(
          () => NetworkStatus(initial: true, checkOnBuild: false),
        ),
        libraryDatabaseProvider.overrideWithValue(db),
        defaultDownloadDirectoryProvider.overrideWithValue(directory.path),
      ],
    );
    addTearDown(container.dispose);

    await container
        .read(downloadsControllerProvider.notifier)
        .changeDownloadDirectory(customDir.path);

    expect(container.read(downloadDirectoryProvider), customDir.path);
    expect(prefs.getString(kDownloadDirectoryPrefKey), customDir.path);
    expect(await File(oldAudio).exists(), isFalse);
    expect(await oldArt.exists(), isFalse);

    final movedService = await container.read(downloadServiceProvider.future);
    final movedAudio = await movedService!.downloadedFile(_song);
    expect(movedAudio, startsWith(customDir.path));
    expect(await File(movedAudio!).readAsBytes(), _Server.audio);
    expect(await File('${customDir.path}/$oldArtRel').exists(), isTrue);

    // Resetting moves files back to the default directory.
    await container
        .read(downloadsControllerProvider.notifier)
        .changeDownloadDirectory(null);
    expect(container.read(downloadDirectoryProvider), directory.path);
    expect(prefs.getString(kDownloadDirectoryPrefKey), isNull);
    expect(await File(oldAudio).exists(), isTrue);
    expect(await oldArt.exists(), isTrue);
  });
}
