import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:groovy_box/core/app.dart';
import 'package:groovy_box/core/connectivity.dart';
import 'package:groovy_box/data/local/library_database.dart';
import 'package:groovy_box/library/catalog.dart';
import 'package:groovy_box/library/local_library.dart';
import 'package:groovy_box/library/models.dart';
import 'package:groovy_box/library/providers.dart';
import 'package:groovy_box/library/reindex.dart';
import 'package:groovy_box/library/source.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _WholeSource extends LibrarySource implements WholeLibrarySource {
  _WholeSource(this.config, this.songs);

  @override
  final SourceConfig config;

  final List<LibrarySong> songs;

  @override
  Stream<List<LibrarySong>> allSongBatches() async* {
    yield songs;
  }

  @override
  Uri? artworkUri(String? artId, {int size = 600}) => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

const _config = SourceConfig(
  id: 'a',
  kind: LibraryKind.subsonic,
  baseUrl: 'https://example.test',
  displayName: 'Alpha',
);

void main() {
  test('a reindex clears the old index and rebuilds a whole library', () async {
    final db = LibraryDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final catalog = LibraryCatalog(db);

    // Two links from an older index: one the source still has, one it no
    // longer does.
    await catalog.adopt(
      const LibrarySong(
        sourceId: 'a',
        id: 'kept',
        title: 'Kept',
        artist: 'Artist',
        duration: Duration(minutes: 3),
      ),
    );
    final goneTrackId = await catalog.adopt(
      const LibrarySong(
        sourceId: 'a',
        id: 'gone',
        title: 'Gone',
        artist: 'Artist',
        duration: Duration(minutes: 3),
      ),
    );
    await catalog.recordPlay(
      trackId: goneTrackId,
      sourceId: 'a',
      startedAt: DateTime.now(),
    );

    final source = _WholeSource(_config, const [
      LibrarySong(
        sourceId: 'a',
        id: 'kept',
        title: 'Kept',
        artist: 'Artist',
        duration: Duration(minutes: 3),
      ),
      LibrarySong(
        sourceId: 'a',
        id: 'new',
        title: 'New',
        artist: 'Artist',
        duration: Duration(minutes: 4),
      ),
    ]);

    SharedPreferences.setMockInitialValues({
      'app_sources': jsonEncode([_config.toJson()]),
    });
    final prefs = await SharedPreferences.getInstance();
    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        libraryDatabaseProvider.overrideWithValue(db),
        librarySourceByIdProvider.overrideWithValue({'a': source}),
        networkStatusProvider.overrideWith(
          () => NetworkStatus(initial: true, checkOnBuild: false),
        ),
      ],
    );
    addTearDown(container.dispose);

    final result = await container.read(libraryReindexProvider.notifier).run();

    expect(result.libraries, 1);
    expect(result.tracks, 2);
    expect(result.removedLinks, 2);
    expect(result.removedTracks, 2);
    expect(result.failures, isEmpty);
    expect(await db.trackIdForLink('a', 'kept'), isNotNull);
    expect(await db.trackIdForLink('a', 'new'), isNotNull);
    expect(await db.trackIdForLink('a', 'gone'), isNull);

    // The reset wiped both old rows before the source was read back, so the
    // index is exactly what the library describes now.
    expect(await db.trackCount(), 2);
    // The play went with the row, not into a table pointing at nothing.
    expect(await db.playCountOf(goneTrackId), 0);
  });

  test(
    'a reindex restores Local Files rows without reading tags again',
    () async {
      final db = LibraryDatabase(NativeDatabase.memory());
      addTearDown(db.close);

      const config = SourceConfig(
        id: 'local-one',
        kind: LibraryKind.local,
        baseUrl: '/tmp/groovy-box-reindex',
        displayName: 'Local files',
      );
      await db.upsertLocalFile(
        LocalFilesCompanion.insert(
          sourceId: const Value('local-one'),
          path: 'song.wav',
          fileName: 'song.wav',
          sizeBytes: 123,
          title: 'Local song',
          artist: const Value('Artist'),
          album: const Value('Album'),
          albumKey: const Value('album-key'),
          durationMs: const Value(1000),
          addedAt: DateTime.now(),
        ),
      );

      SharedPreferences.setMockInitialValues({
        'app_sources': jsonEncode([config.toJson()]),
      });
      final prefs = await SharedPreferences.getInstance();
      final container = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          libraryDatabaseProvider.overrideWithValue(db),
          librarySourceByIdProvider.overrideWithValue({
            'local-one': LocalLibrarySource(database: db, config: config),
          }),
          networkStatusProvider.overrideWith(
            () => NetworkStatus(initial: true, checkOnBuild: false),
          ),
        ],
      );
      addTearDown(container.dispose);

      final result = await container
          .read(libraryReindexProvider.notifier)
          .run();

      expect(result.libraries, 1);
      expect(result.tracks, 1);
      expect(result.removedTracks, 0);
      expect(result.removedLinks, 0);
      expect(result.failures, isEmpty);
      expect(await db.trackIdForLink('local-one', 'song.wav'), isNotNull);
      expect(await db.trackCount(), 1);
    },
  );
}
