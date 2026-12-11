import 'package:easy_localization/easy_localization.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:groovy_box/core/app.dart';
import 'package:groovy_box/core/theme.dart';
import 'package:groovy_box/library/models.dart';
import 'package:groovy_box/library/providers.dart';
import 'package:groovy_box/player/player.dart';
import 'package:groovy_box/screens/playlists.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _IdlePlayback extends Playback {
  @override
  PlaybackState build() => const PlaybackState();
}

class _StubPlaylistSongs extends PlaylistSongs {
  @override
  Future<List<LibrarySong>> build(LibraryRef playlist) async => _songs;
}

const _songs = [
  LibrarySong(
    sourceId: 'srv',
    id: 's1',
    title: 'Shinjinrui (feat. Kagamine Rin)',
    artist: 'marasy',
    album: 'Amatsukitsune 10th Anniversary',
    duration: Duration(minutes: 2, seconds: 39),
  ),
  LibrarySong(
    sourceId: 'srv',
    id: 's2',
    title: 'Chimera',
    artist: 'Takanashi Kiara',
    album: 'Chimera - Single',
    duration: Duration(minutes: 3, seconds: 13),
  ),
  LibrarySong(
    sourceId: 'srv',
    id: 's3',
    title: 'Ghost Rule',
    artist: 'DECO*27',
    album: 'Ghost',
    duration: Duration(minutes: 3, seconds: 30),
  ),
];

Future<void> _pumpPlaylist(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1100, 1800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        localLibrariesProvider.overrideWithValue(const []),
        playbackProvider.overrideWith(_IdlePlayback.new),
        playlistSongsProvider((
          sourceId: 'srv',
          id: 'pl-1',
        )).overrideWith(_StubPlaylistSongs.new),
      ],
      child: MaterialApp(
        theme: createAppThemeSet().dark,
        home: const PlaylistDetailScreen(
          sourceId: 'srv',
          playlistId: 'pl-1',
          playlistName: 'J-Pop & VOCALOIDs',
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('in-playlist search filters by title, artist, and album', (
    tester,
  ) async {
    await _pumpPlaylist(tester);

    expect(find.text('J-Pop & VOCALOIDs'), findsOneWidget);
    expect(find.text('Shinjinrui (feat. Kagamine Rin)'), findsOneWidget);
    expect(find.text('Chimera'), findsOneWidget);
    expect(find.text('Ghost Rule'), findsOneWidget);

    // Search by artist name.
    await tester.enterText(find.byType(TextField), 'DECO*27');
    await tester.pumpAndSettle();

    expect(find.text('Ghost Rule'), findsOneWidget);
    expect(find.text('Chimera'), findsNothing);
    expect(find.text('Shinjinrui (feat. Kagamine Rin)'), findsNothing);

    // Search with no matches shows the empty state and clear button.
    await tester.enterText(find.byType(TextField), 'nonexistent-query');
    await tester.pumpAndSettle();

    expect(find.text('playlistSearchNoMatchesTitle'.tr()), findsOneWidget);
    expect(find.text('Ghost Rule'), findsNothing);

    // Clear restores all tracks.
    await tester.tap(find.text('commonClear'.tr()));
    await tester.pumpAndSettle();

    expect(find.text('Shinjinrui (feat. Kagamine Rin)'), findsOneWidget);
    expect(find.text('Chimera'), findsOneWidget);
    expect(find.text('Ghost Rule'), findsOneWidget);
  });
}
