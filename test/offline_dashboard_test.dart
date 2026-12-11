import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:groovy_box/core/app.dart';
import 'package:groovy_box/core/connectivity.dart';
import 'package:groovy_box/core/router.dart';
import 'package:groovy_box/core/theme.dart';
import 'package:groovy_box/data/local/library_database.dart';
import 'package:groovy_box/library/downloads.dart';
import 'package:groovy_box/library/models.dart';
import 'package:groovy_box/library/providers.dart';
import 'package:groovy_box/player/player.dart';
import 'package:groovy_box/screens/albums.dart';
import 'package:groovy_box/screens/artists.dart';
import 'package:groovy_box/screens/offline.dart';
import 'package:groovy_box/screens/owned_playlist.dart';
import 'package:groovy_box/widgets/artist_card.dart';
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
  testWidgets(
    'offline mode lists albums, artists, playlists and reuses online pages',
    (tester) async {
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
      await db.createPlaylist('Road Trip');

      final playback = _RecordingPlayback();
      final router = AppRouter();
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
          child: MaterialApp.router(
            theme: createAppThemeSet().light,
            routerConfig: router.config(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(OfflineScreen), findsOneWidget);
      expect(find.text('Offline mode'), findsOneWidget);
      expect(find.text('Album A'), findsOneWidget);
      expect(find.text('Artists'), findsOneWidget);
      expect(find.text('The Artist'), findsWidgets);
      expect(find.text('Playlists'), findsOneWidget);
      expect(find.text('Road Trip'), findsOneWidget);
      expect(find.text('Downloaded tracks'), findsOneWidget);
      expect(find.text('Song One'), findsWidgets);
      expect(tester.takeException(), isNull);

      // Tapping an album opens the shared AlbumDetailScreen rather than a sheet.
      await tester.tap(find.text('Album A'));
      await tester.pumpAndSettle();
      expect(find.byType(AlbumDetailScreen), findsOneWidget);
      expect(find.text('Song One'), findsWidgets);

      await tester.tap(find.byIcon(Symbols.play_arrow_rounded).first);
      await tester.pumpAndSettle();
      expect(playback.played, isNotNull);
      expect(
        [for (final song in playback.played!) song.title],
        ['Song One', 'Song Two'],
      );

      // Back to the offline dashboard, then open the artist page.
      await tester.tap(find.byTooltip('Back').first);
      await tester.pumpAndSettle();
      expect(find.byType(OfflineScreen), findsOneWidget);

      final artistCard = find.byType(ArtistCard);
      await tester.ensureVisible(artistCard);
      await tester.tap(artistCard);
      await tester.pumpAndSettle();
      expect(find.byType(ArtistDetailScreen), findsOneWidget);
      expect(find.text('Album A'), findsWidgets);

      // Back to the offline dashboard, then open the playlist page.
      await tester.tap(find.byTooltip('Back').first);
      await tester.pumpAndSettle();
      expect(find.byType(OfflineScreen), findsOneWidget);

      final playlistTile = find.text('Road Trip');
      await tester.ensureVisible(playlistTile);
      await tester.tap(playlistTile);
      await tester.pumpAndSettle();
      expect(find.byType(OwnedPlaylistDetailScreen), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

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
