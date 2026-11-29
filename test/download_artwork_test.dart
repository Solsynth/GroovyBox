import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:groovy_box/data/local/library_database.dart';
import 'package:groovy_box/library/downloads.dart';
import 'package:groovy_box/widgets/artwork_pixels.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

void main() {
  late Directory directory;
  late LibraryDatabase database;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('groovybox-download-art');
    database = LibraryDatabase(NativeDatabase.memory());
  });

  tearDown(() async {
    await database.close();
    if (await directory.exists()) await directory.delete(recursive: true);
  });

  test(
    'a downloaded song carries the cover written beside its audio',
    () async {
      final cover = File('${directory.path}/art/cover.jpg');
      await cover.parent.create(recursive: true);
      await cover.writeAsBytes([1, 2, 3]);

      await database.upsertDownload(
        DownloadsCompanion.insert(
          sourceId: 'home',
          externalId: 's1',
          path: 'yellow.mp3',
          sizeBytes: 3,
          title: 'Yellow',
          artPath: const Value('art/cover.jpg'),
          downloadedAt: DateTime.now(),
        ),
      );

      final service = DownloadService(
        database: database,
        directory: directory.path,
        sources: () => const {},
      );
      final song = (await service.all()).single.song;

      expect(song.artId, '${kDownloadArtPrefix}art/cover.jpg');
    },
  );

  test('a downloaded cover resolves with no connected library', () async {
    final cover = File('${directory.path}/art/cover.jpg');
    await cover.parent.create(recursive: true);
    await cover.writeAsBytes([1, 2, 3]);

    final container = ProviderContainer(
      overrides: [downloadDirectoryProvider.overrideWithValue(directory.path)],
    );
    addTearDown(container.dispose);

    final pixels = await container.read(
      artworkPixelsProvider(
        const ArtworkHandle(
          sourceId: 'home',
          artId: '${kDownloadArtPrefix}art/cover.jpg',
          size: 640,
        ),
      ).future,
    );

    expect(pixels, isA<ArtworkFile>());
    expect((pixels! as ArtworkFile).file.path, cover.path);
  });
}
