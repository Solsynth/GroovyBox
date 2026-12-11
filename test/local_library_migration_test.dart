import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:groovy_box/data/local/library_database.dart';
import 'package:path/path.dart' as p;

/// Opens a database file without drift's own schema handling, so the test can
/// write the v12 shape by hand.
class _LegacySchema implements QueryExecutorUser {
  @override
  int get schemaVersion => 13;

  @override
  Future<void> beforeOpen(
    QueryExecutor executor,
    OpeningDetails details,
  ) async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('local files gain a library id and keep the old imports', () async {
    final directory = Directory.systemTemp.createTempSync('groovybox_migrate_');
    addTearDown(() => directory.deleteSync(recursive: true));
    final file = File(p.join(directory.path, 'library.sqlite'));

    final legacy = NativeDatabase(
      file,
      enableMigrations: false,
      setup: (db) {
        db.execute('''
          CREATE TABLE local_files (
            id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT,
            path TEXT NOT NULL UNIQUE,
            file_name TEXT NOT NULL,
            size_bytes INTEGER NOT NULL,
            title TEXT NOT NULL,
            artist TEXT NULL,
            album_artist TEXT NULL,
            album TEXT NULL,
            genre TEXT NULL,
            year INTEGER NULL,
            album_key TEXT NULL,
            track_number INTEGER NULL,
            disc_number INTEGER NULL,
            duration_ms INTEGER NOT NULL DEFAULT 0,
            art_path TEXT NULL,
            added_at INTEGER NOT NULL
          )
        ''');
        db.execute('CREATE INDEX local_files_album ON local_files (album)');
        db.execute(
          "INSERT INTO local_files (path, file_name, size_bytes, title, "
          "added_at) VALUES ('legacy.mp3', 'legacy.mp3', 123, 'Legacy', 0)",
        );
        db.userVersion = 12;
      },
    );
    await legacy.ensureOpen(_LegacySchema());
    await legacy.close();

    final db = LibraryDatabase(NativeDatabase(file));
    addTearDown(db.close);

    final rows = await db.localFileRows();
    expect(rows, hasLength(1));
    expect(rows.single.sourceId, 'local');
    expect(rows.single.path, 'legacy.mp3');
    expect(rows.single.title, 'Legacy');

    // The identity is now the pair: another library may own the same relative
    // name without colliding with the legacy row.
    await db.upsertLocalFile(
      LocalFilesCompanion.insert(
        sourceId: const Value('local-second'),
        path: 'legacy.mp3',
        fileName: 'legacy.mp3',
        sizeBytes: 123,
        title: 'Second',
        addedAt: DateTime.now(),
      ),
    );
    expect(await db.localFileRows('local'), hasLength(1));
    expect(await db.localFileRows('local-second'), hasLength(1));
    expect(await db.localFileRows(), hasLength(2));
  });
}
