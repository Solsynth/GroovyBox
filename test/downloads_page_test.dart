import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:groovy_box/core/app.dart';
import 'package:groovy_box/library/downloads.dart';
import 'package:groovy_box/library/lyrics.dart';
import 'package:groovy_box/library/lyrics_query.dart';
import 'package:groovy_box/library/lyrics_resolver.dart';
import 'package:groovy_box/library/lyrics_store.dart';
import 'package:groovy_box/library/models.dart';
import 'package:groovy_box/library/providers.dart';
import 'package:groovy_box/core/theme.dart';
import 'package:groovy_box/data/local/library_database.dart';
import 'package:groovy_box/player/player.dart';
import 'package:groovy_box/screens/downloads.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Idle extends Playback {
  @override
  PlaybackState build() => const PlaybackState();
}

class _FixedLyricsQuery implements LyricsQuerySource {
  @override
  double get weight => 1.0;

  @override
  Future<LyricsLookup> findLyrics(LyricsRequest song) async => const LyricsLookup(
    result: LyricsHit(
      lyrics: Lyrics(
        lines: [LyricLine(Duration(seconds: 1), 'Look at the stars')],
        synced: true,
      ),
      origin: LyricsOrigin.lrclib,
    ),
    settled: true,
  );

  @override
  Future<List<LyricsCandidate>?> searchLyrics(String query) async => const [];
}

void main() {
  testWidgets('the downloads page lists what is kept and what it costs', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final db = LibraryDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    // Synchronous on purpose: a widget test runs in fake async, and awaiting
    // real file IO there never completes.
    final directory = Directory.systemTemp.createTempSync('groovybox-page');
    addTearDown(() {
      if (directory.existsSync()) directory.deleteSync(recursive: true);
    });

    await db.upsertDownload(
      DownloadsCompanion.insert(
        sourceId: 'home',
        externalId: 's1',
        path: 'yellow.mp3',
        sizeBytes: 3 * 1024 * 1024,
        title: 'Yellow',
        artist: const Value('Coldplay'),
        durationMs: const Value(266000),
        downloadedAt: DateTime.now(),
      ),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          libraryDatabaseProvider.overrideWithValue(db),
          librarySourcesProvider.overrideWithValue(const []),
          downloadDirectoryProvider.overrideWithValue(directory.path),
          playbackProvider.overrideWith(_Idle.new),
        ],
        child: MaterialApp(
          theme: createAppThemeSet().light,
          home: const DownloadsScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Downloads'), findsWidgets);
    expect(find.text('Yellow'), findsOneWidget);
    // Twice: the header's total and the row's own size, which is the point.
    expect(find.textContaining('3.0 MB'), findsNWidgets(2));
    expect(find.textContaining('Coldplay'), findsOneWidget);

    // The page's own removal is the only one in the menu; the track's generic
    // download action would otherwise say the same thing a second time.
    await tester.tap(find.byTooltip('More'));
    await tester.pumpAndSettle();
    expect(find.text('Remove download'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the page shows what is still arriving, with its progress', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final db = LibraryDatabase(NativeDatabase.memory());
    addTearDown(db.close);

    const song = LibrarySong(
      sourceId: 'home',
      id: 's1',
      title: 'Yellow',
      artist: 'Coldplay',
      duration: Duration(seconds: 266),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          libraryDatabaseProvider.overrideWithValue(db),
          librarySourcesProvider.overrideWithValue(const []),
          playbackProvider.overrideWith(_Idle.new),
          downloadsControllerProvider.overrideWithValue({
            DownloadsController.keyOf(song): const DownloadTask(
              song: song,
              progress: DownloadProgress(DownloadPhase.running, fraction: 0.4),
            ),
          }),
        ],
        child: MaterialApp(
          theme: createAppThemeSet().light,
          home: const DownloadsScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Download queue'), findsOneWidget);
    expect(find.text('Yellow'), findsOneWidget);
    expect(find.textContaining('Downloading 40%'), findsOneWidget);
    expect(find.text('0 of 1 saved'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('an empty page says so instead of showing nothing', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final db = LibraryDatabase(NativeDatabase.memory());
    addTearDown(db.close);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          libraryDatabaseProvider.overrideWithValue(db),
          librarySourcesProvider.overrideWithValue(const []),
          playbackProvider.overrideWith(_Idle.new),
        ],
        child: MaterialApp(
          theme: createAppThemeSet().light,
          home: const DownloadsScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Nothing downloaded'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('tapping download lyrics fetches missing lyrics for kept tracks', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final db = LibraryDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final directory = Directory.systemTemp.createTempSync('groovybox-page-lrc');
    addTearDown(() {
      if (directory.existsSync()) directory.deleteSync(recursive: true);
    });

    await db.upsertDownload(
      DownloadsCompanion.insert(
        sourceId: 'home',
        externalId: 's1',
        path: 'yellow.mp3',
        sizeBytes: 3 * 1024 * 1024,
        title: 'Yellow',
        artist: const Value('Coldplay'),
        durationMs: const Value(266000),
        downloadedAt: DateTime.now(),
      ),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          libraryDatabaseProvider.overrideWithValue(db),
          librarySourcesProvider.overrideWithValue(const []),
          downloadDirectoryProvider.overrideWithValue(directory.path),
          playbackProvider.overrideWith(_Idle.new),
          lyricsResolverProvider.overrideWith(
            (ref) async => LyricsResolver(
              catalog: ref.watch(libraryCatalogProvider),
              store: ref.watch(lyricsStoreProvider),
              queries: () => [_FixedLyricsQuery()],
            ),
          ),
        ],
        child: MaterialApp(
          theme: createAppThemeSet().light,
          home: const DownloadsScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Download lyrics'));
    await tester.pumpAndSettle();

    expect(find.text('Downloaded lyrics for 1 track.'), findsOneWidget);
    expect(await LyricsStore(db).count(), 1);
    expect(tester.takeException(), isNull);
  });
}
