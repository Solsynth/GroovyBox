import 'package:flutter_test/flutter_test.dart';
import 'package:groovy_box/core/app.dart';
import 'package:groovy_box/core/router.dart';
import 'package:groovy_box/core/router.gr.dart';
import 'package:groovy_box/core/theme.dart';
import 'package:groovy_box/library/models.dart';
import 'package:groovy_box/library/providers.dart';
import 'package:groovy_box/library/source.dart';
import 'package:groovy_box/player/player.dart';
import 'package:groovy_box/pulsar/metadata.dart';
import 'package:groovy_box/pulsar/providers.dart';
import 'package:groovy_box/screens/albums.dart';
import 'package:groovy_box/screens/artists.dart';
import 'package:groovy_box/widgets/playlist_detail_ui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Idle extends Playback {
  final queues = <List<LibrarySong>>[];

  @override
  PlaybackState build() => const PlaybackState();

  @override
  Future<void> playQueue(List<LibrarySong> songs, {int startIndex = 0}) async {
    queues.add(songs);
    state = state.copyWith(queue: songs, currentIndex: startIndex);
  }
}

class _StubAlbumSongs extends AlbumSongs {
  _StubAlbumSongs(this.songs);
  final List<LibrarySong> songs;
  @override
  Future<List<LibrarySong>> build(LibraryRef album) async => songs;
}

class _Source extends LibrarySource {
  @override
  final String id = 'apple';

  @override
  SourceConfig get config => const SourceConfig(
    id: 'apple',
    kind: LibraryKind.appleMusic,
    baseUrl: 'https://api.music.apple.com',
    displayName: 'Apple Music',
  );

  @override
  Uri? artworkUri(String? artId, {int size = 600}) => null;

  @override
  dynamic noSuchMethod(Invocation i) => throw UnimplementedError();
}

LibrarySong _track(String id, String title, {int? track, int? discNumber}) =>
    LibrarySong(
      sourceId: 'apple',
      id: id,
      title: title,
      artist: 'DECO*27',
      artistId: 'artist-deco',
      album: 'TRANSFORM',
      albumId: 'transform-1',
      duration: const Duration(minutes: 3),
      track: track,
      discNumber: discNumber,
      year: 2024,
    );

const _transformAlbum = LibraryAlbum(
  sourceId: 'apple',
  id: 'transform-1',
  name: 'TRANSFORM',
  artist: 'DECO*27',
  artistId: 'artist-deco',
  duration: Duration(minutes: 66),
  year: 2024,
);

Future<void> _pumpAlbum(
  WidgetTester tester,
  List<LibrarySong> songs, {
  PulsarEntityMetadata? profile,
  Map<String, Object> prefsOverride = const {},
}) async {
  tester.view.physicalSize = const Size(1100, 2000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues(prefsOverride);
  final prefs = await SharedPreferences.getInstance();

  const ref0 = (sourceId: 'apple', id: 'transform-1');
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        localLibrariesProvider.overrideWithValue(const []),
        librarySourcesProvider.overrideWithValue([_Source()]),
        librarySourceByIdProvider.overrideWithValue({'apple': _Source()}),
        playbackProvider.overrideWith(_Idle.new),
        albumSongsProvider(ref0).overrideWith(() => _StubAlbumSongs(songs)),
        albumInfoProvider(ref0).overrideWith((ref) async => _transformAlbum),
        pulsarAlbumProfileProvider(
          title: 'TRANSFORM',
          artist: 'DECO*27',
          language: 'en',
        ).overrideWith((ref) async => profile),
      ],
      child: MaterialApp(
        theme: createAppThemeSet().light,
        home: const AlbumDetailScreen(
          sourceId: 'apple',
          albumId: 'transform-1',
          albumName: 'TRANSFORM',
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('album Play skips instrumental and off-vocal tracks', (
    tester,
  ) async {
    final songs = [
      _track('1', 'Kansas', track: 1),
      _track('2', 'Kansas (Instrumental)', track: 2),
      _track('3', 'Daytona Sand (Off Vocal)', track: 3),
      _track('4', '晴天 (伴奏)', track: 4),
      _track('5', 'Daytona Sand', track: 5),
    ];
    await _pumpAlbum(
      tester,
      songs,
      prefsOverride: const {'app_skip_instrumental_tracks': true},
    );

    final playback = ProviderScope.containerOf(
      tester.element(find.byType(AlbumDetailScreen)),
    ).read(playbackProvider.notifier) as _Idle;

    await tester.tap(find.text('Play'));
    await tester.pumpAndSettle();
    expect(playback.queues.last.map((song) => song.title), [
      'Kansas',
      'Daytona Sand',
    ]);
  });

  testWidgets(
    'album Play includes instrumental tracks when preference is off',
    (tester) async {
      final songs = [
        _track('1', 'Kansas', track: 1),
        _track('2', 'Kansas (Instrumental)', track: 2),
      ];
      await _pumpAlbum(
        tester,
        songs,
        prefsOverride: const {'app_skip_instrumental_tracks': false},
      );

      final playback = ProviderScope.containerOf(
        tester.element(find.byType(AlbumDetailScreen)),
      ).read(playbackProvider.notifier) as _Idle;

      await tester.tap(find.text('Play'));
      await tester.pumpAndSettle();
      expect(playback.queues.last.map((song) => song.title), [
        'Kansas',
        'Kansas (Instrumental)',
      ]);
    },
  );

  group('resolveAlbumDiscs', () {
    test('sorts interleaved multi-disc tracks into Disc 1 then Disc 2', () {
      final songs = [
        _track('d2-2', 'D2 Track 2', track: 2, discNumber: 2),
        _track('d1-2', 'D1 Track 2', track: 2, discNumber: 1),
        _track('d2-1', 'D2 Track 1', track: 1, discNumber: 2),
        _track('d1-1', 'D1 Track 1', track: 1, discNumber: 1),
      ];

      final layout = resolveAlbumDiscs(
        songs,
        discOf: (s) => s.discNumber,
        trackOf: (s) => s.track,
      );

      expect(layout.isMultiDisc, isTrue);
      expect(layout.ordered.map((s) => s.id), ['d1-1', 'd1-2', 'd2-1', 'd2-2']);
      expect(layout.entries.map((e) => e.disc), [1, 1, 2, 2]);
      expect(layout.entries.map((e) => e.indexInDisc), [0, 1, 0, 1]);
    });

    test(
      'infers Disc 1 and Disc 2 when discNumber is absent and tracks reset',
      () {
        final songs = [
          _track('1', 'Track 1', track: 1),
          _track('2', 'Track 2', track: 2),
          _track('3', 'Disc 2 Track 1', track: 1),
          _track('4', 'Disc 2 Track 2', track: 2),
        ];

        final layout = resolveAlbumDiscs(
          songs,
          discOf: (s) => s.discNumber,
          trackOf: (s) => s.track,
        );

        expect(layout.isMultiDisc, isTrue);
        expect(layout.ordered.map((s) => s.id), ['1', '2', '3', '4']);
        expect(layout.entries.map((e) => e.disc), [1, 1, 2, 2]);
      },
    );

    test('keeps single-disc album as non-multi-disc', () {
      final songs = [
        _track('1', 'Track 1', track: 1, discNumber: 1),
        _track('2', 'Track 2', track: 2, discNumber: 1),
      ];

      final layout = resolveAlbumDiscs(
        songs,
        discOf: (s) => s.discNumber,
        trackOf: (s) => s.track,
      );

      expect(layout.isMultiDisc, isFalse);
      expect(layout.entries.map((e) => e.disc), [1, 1]);
    });
  });

  test('LibrarySong JSON round-trip preserves track and discNumber', () {
    final original = _track('s1', 'Rookie', track: 3, discNumber: 2);
    final decoded = LibrarySong.fromJson(original.toJson());
    expect(decoded.track, 3);
    expect(decoded.discNumber, 2);
  });

  testWidgets(
    'AlbumDetailScreen shows Disc 1 and Disc 2 headers for multi-disc albums',
    (tester) async {
      await _pumpAlbum(tester, [
        _track('d1-1', 'Rookie', track: 1, discNumber: 1),
        _track('d1-2', 'Rabbit Hole', track: 2, discNumber: 1),
        _track('d2-1', 'Volt Tackle', track: 1, discNumber: 2),
        _track('d2-2', 'Sad Girl Sex', track: 2, discNumber: 2),
      ]);

      expect(find.byType(AlbumDiscHeader), findsNWidgets(2));
      final headers = tester
          .widgetList<AlbumDiscHeader>(find.byType(AlbumDiscHeader))
          .toList();
      expect(headers.map((h) => h.disc), [1, 2]);
      expect(find.text('Rookie'), findsOneWidget);
      expect(find.text('Volt Tackle'), findsOneWidget);
    },
  );

  testWidgets('AlbumDetailScreen omits disc headers for single-disc albums', (
    tester,
  ) async {
    await _pumpAlbum(tester, [
      _track('1', 'Rookie', track: 1, discNumber: 1),
      _track('2', 'Rabbit Hole', track: 2, discNumber: 1),
    ]);

    expect(find.byType(AlbumDiscHeader), findsNothing);
  });

  testWidgets('AlbumDetailScreen shows Disc headers on fleet tracklist too', (
    tester,
  ) async {
    await _pumpAlbum(
      tester,
      const [],
      profile: const PulsarEntityMetadata(
        title: 'TRANSFORM',
        subtitle: 'DECO*27',
        tracks: [
          PulsarAlbumTrack(title: 'Rookie', disc: 1, position: 1),
          PulsarAlbumTrack(title: 'Volt Tackle', disc: 2, position: 1),
        ],
      ),
    );

    expect(find.byType(AlbumDiscHeader), findsNWidgets(2));
    final headers = tester
        .widgetList<AlbumDiscHeader>(find.byType(AlbumDiscHeader))
        .toList();
    expect(headers.map((h) => h.disc), [1, 2]);
  });

  testWidgets('album hero keeps quick actions and folds the rest into More', (
    tester,
  ) async {
    await _pumpAlbum(tester, [_track('1', 'Rookie', track: 1)]);

    expect(find.byTooltip('Download all'), findsOneWidget);
    expect(find.byTooltip('Reviews'), findsNothing);

    await tester.tap(
      find.descendant(
        of: find.byType(PlaylistHero),
        matching: find.byTooltip('More'),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Select tracks'), findsOneWidget);
    expect(find.text('Reviews'), findsOneWidget);
    expect(find.text('Adjust match'), findsOneWidget);
  });

  testWidgets('the album artist credit opens the artist page', (tester) async {
    tester.view.physicalSize = const Size(1100, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    const ref0 = (sourceId: 'apple', id: 'transform-1');
    final router = AppRouter();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          localLibrariesProvider.overrideWithValue(const []),
          librarySourcesProvider.overrideWithValue([_Source()]),
          librarySourceByIdProvider.overrideWithValue({'apple': _Source()}),
          playbackProvider.overrideWith(_Idle.new),
          albumSongsProvider(ref0).overrideWith(
            () => _StubAlbumSongs([_track('1', 'Rookie', track: 1)]),
          ),
          albumInfoProvider(ref0).overrideWith((ref) async => _transformAlbum),
          pulsarAlbumProfileProvider(
            title: 'TRANSFORM',
            artist: 'DECO*27',
            language: 'en',
          ).overrideWith((ref) async => null),
          artistAlbumsProvider((sourceId: 'apple', id: 'artist-deco'))
              .overrideWith((ref) async => const <LibraryAlbum>[]),
          pulsarArtistProfileProvider(
            'DECO*27',
            language: 'en',
          ).overrideWith((ref) async => null),
        ],
        child: MaterialApp.router(
          theme: createAppThemeSet().light,
          routerConfig: router.config(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    router.push(
      AlbumDetailRoute(
        sourceId: 'apple',
        albumId: 'transform-1',
        albumName: 'TRANSFORM',
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(AlbumDetailScreen), findsOneWidget);
    await tester.tap(find.byTooltip('Go to artist'));
    await tester.pumpAndSettle();

    expect(find.byType(ArtistDetailScreen), findsOneWidget);
  });
}
