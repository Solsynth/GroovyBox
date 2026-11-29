import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:groovy_box/core/app.dart';
import 'package:groovy_box/core/connectivity.dart';
import 'package:groovy_box/core/theme.dart';
import 'package:groovy_box/data/local/library_database.dart';
import 'package:groovy_box/library/downloads.dart';
import 'package:groovy_box/library/models.dart';
import 'package:groovy_box/library/providers.dart';
import 'package:groovy_box/player/player.dart';
import 'package:groovy_box/screens/offline.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _RecordingPlayback extends Playback {
  List<LibrarySong>? played;
  int startIndex = -1;

  @override
  PlaybackState build() => const PlaybackState();

  @override
  Future<void> playQueue(List<LibrarySong> songs, {int startIndex = 0}) async {
    played = songs;
    this.startIndex = startIndex;
  }
}

void main() {
  testWidgets('offline mode lists downloaded albums and plays them', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final db = LibraryDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final directory = Directory.systemTemp.createTempSync(
      'groovybox-offline-page',
    );
    addTearDown(() {
      if (directory.existsSync()) directory.deleteSync(recursive: true);
    });

    await db.upsertDownload(
      DownloadsCompanion.insert(
        sourceId: 'home',
        externalId: 's1',
        path: 'one.mp3',
        sizeBytes: 1024,
        title: 'Song One',
        artist: const Value('The Artist'),
        album: const Value('Album A'),
        trackNumber: const Value(1),
        durationMs: const Value(180000),
        downloadedAt: DateTime.now(),
      ),
    );
    await db.upsertDownload(
      DownloadsCompanion.insert(
        sourceId: 'home',
        externalId: 's2',
        path: 'two.mp3',
        sizeBytes: 2048,
        title: 'Song Two',
        artist: const Value('The Artist'),
        album: const Value('Album A'),
        trackNumber: const Value(2),
        durationMs: const Value(240000),
        downloadedAt: DateTime.now(),
      ),
    );

    final playback = _RecordingPlayback();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          libraryDatabaseProvider.overrideWithValue(db),
          librarySourcesProvider.overrideWithValue(const []),
          downloadDirectoryProvider.overrideWithValue(directory.path),
          networkStatusProvider.overrideWith(
            () => NetworkStatus(initial: false, checkOnBuild: false),
          ),
          playbackProvider.overrideWith(() => playback),
        ],
        child: MaterialApp(
          theme: createAppThemeSet().light,
          home: const OfflineScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Offline mode'), findsOneWidget);
    expect(find.text('Album A'), findsOneWidget);
    expect(find.text('Downloaded tracks'), findsOneWidget);
    expect(find.text('Song One'), findsWidgets);
    expect(tester.takeException(), isNull);

    // The album opens as a record, and its own play control queues every
    // track in the order the tags placed them.
    await tester.tap(find.text('Album A'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Play album'), findsOneWidget);

    await tester.tap(find.byIcon(Symbols.play_arrow_rounded).last);
    await tester.pumpAndSettle();

    expect(playback.played, isNotNull);
    expect(
      [for (final song in playback.played!) song.title],
      ['Song One', 'Song Two'],
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('offline mode says what to do when nothing is downloaded', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final db = LibraryDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final directory = Directory.systemTemp.createTempSync(
      'groovybox-offline-empty',
    );
    addTearDown(() {
      if (directory.existsSync()) directory.deleteSync(recursive: true);
    });

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          libraryDatabaseProvider.overrideWithValue(db),
          librarySourcesProvider.overrideWithValue(const []),
          downloadDirectoryProvider.overrideWithValue(directory.path),
          networkStatusProvider.overrideWith(
            () => NetworkStatus(initial: false, checkOnBuild: false),
          ),
          playbackProvider.overrideWith(() => _RecordingPlayback()),
        ],
        child: MaterialApp(
          theme: createAppThemeSet().light,
          home: const OfflineScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('No music on this device yet'), findsOneWidget);
    expect(find.text('Check connection'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
