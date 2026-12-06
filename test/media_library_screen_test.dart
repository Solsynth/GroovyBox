import 'package:flutter_test/flutter_test.dart';
import 'package:groovy_box/core/app.dart';
import 'package:groovy_box/core/theme.dart';
import 'package:groovy_box/library/lyrics.dart';
import 'package:groovy_box/library/models.dart';
import 'package:groovy_box/library/provider_options.dart';
import 'package:groovy_box/library/providers.dart';
import 'package:groovy_box/library/source.dart';
import 'package:groovy_box/screens/media_library.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A connected server with no network: this test is about what the page shows
/// and what it lets the user edit, not about a Subsonic round trip.
class _FakeSource extends LibrarySource {
  _FakeSource(this.config);

  @override
  final SourceConfig config;

  @override
  List<ProviderOption> get optionDefinitions => const [
    ProviderOption(
      key: 'quality',
      label: 'Stream quality',
      defaultValue: '320',
      choices: [
        ProviderOptionChoice('128', '128 kbps'),
        ProviderOptionChoice('320', '320 kbps'),
      ],
    ),
  ];

  @override
  Future<List<LibraryAlbum>> recentlyAdded({int limit = 50}) async => const [];

  @override
  Future<List<LibraryAlbum>> albums({int limit = 50, int offset = 0}) async =>
      const [];

  @override
  Future<LibraryAlbum?> album(String albumId) async => null;

  @override
  Future<List<LibrarySong>> albumSongs(String albumId) async => const [];

  @override
  Future<List<LibraryArtist>> artists() async => const [];

  @override
  Future<List<LibraryAlbum>> artistAlbums(String artistId) async => const [];

  @override
  Future<List<LibraryPlaylist>> playlists() async => const [];

  @override
  Future<List<LibrarySong>> playlistSongs(String playlistId) async => const [];

  @override
  Future<List<LibrarySong>> search(String query, {int limit = 20}) async =>
      const [];

  @override
  Future<List<LibrarySong>> randomSongs({int size = 20}) async => const [];

  @override
  Future<Lyrics> lyrics(LibrarySong song) async => Lyrics.empty;

  @override
  Uri streamUri(LibrarySong song) => Uri.parse('https://music.example.com/a');

  @override
  Uri? artworkUri(String? artId, {int size = 200}) => null;
}

void main() {
  testWidgets('a library row opens its own page with settings and sign-in', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(700, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final source = _FakeSource(
      const SourceConfig(
        id: 'server-1',
        kind: LibraryKind.subsonic,
        baseUrl: 'https://music.example.com',
        displayName: 'Home library',
        auth: {'username': 'me'},
      ),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          librarySourcesProvider.overrideWithValue(const []),
          libraryDatabaseProvider.overrideWithValue(null),
          librarySourceByIdProvider.overrideWithValue({'server-1': source}),
        ],
        child: MaterialApp(
          theme: createAppThemeSet().light,
          home: const MediaLibraryScreen(sourceId: 'server-1'),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Home library'), findsWidgets);
    expect(find.text('https://music.example.com'), findsOneWidget);
    // The provider's own options are here, not behind a row of icons.
    expect(find.text('PROVIDER SETTINGS'), findsOneWidget);
    expect(find.text('Stream quality'), findsOneWidget);
    expect(find.text('Save settings'), findsOneWidget);
    // A credentials connection can be renewed from the same page.
    expect(find.text('SIGN-IN'), findsOneWidget);
    expect(find.text('Save sign-in'), findsOneWidget);
    expect(find.text('MANAGE'), findsOneWidget);
    expect(find.text('Remove'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
