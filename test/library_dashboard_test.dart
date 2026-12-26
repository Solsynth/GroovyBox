import 'package:easy_localization/easy_localization.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:groovy_box/core/app.dart';
import 'package:groovy_box/core/theme.dart';
import 'package:groovy_box/library/models.dart';
import 'package:groovy_box/library/providers.dart';
import 'package:groovy_box/library/source.dart';
import 'package:groovy_box/player/player.dart';
import 'package:groovy_box/screens/explore.dart';
import 'package:groovy_box/screens/settings.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:hooks_riverpod/misc.dart' show Override;
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// An Apple Music account: it curates its own shelves and reports its size.
class _AccountSource extends LibrarySource implements CuratedSource {
  _AccountSource(this.digestValue, this.shelves, {this.albumTracks = const {}});

  final LibraryDigest? digestValue;
  final List<LandingShelf> shelves;
  final Map<String, List<LibrarySong>> albumTracks;

  @override
  final String id = 'apple-1';

  @override
  SourceConfig get config => SourceConfig(
    id: id,
    kind: LibraryKind.appleMusic,
    baseUrl: '',
    displayName: 'Apple Music',
  );

  @override
  Future<List<LandingShelf>> landingShelves() async => shelves;

  @override
  Future<List<LibrarySong>> albumSongs(String albumId) async =>
      albumTracks[albumId] ?? const [];

  @override
  Future<LibraryDigest?> digest() async => digestValue;

  @override
  Uri? artworkUri(String? artId, {int size = 600}) => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _IdlePlayback extends Playback {
  final queues = <List<LibrarySong>>[];

  @override
  PlaybackState build() => const PlaybackState();

  @override
  Future<void> playQueue(List<LibrarySong> songs, {int startIndex = 0}) async {
    queues.add(songs);
    state = state.copyWith(queue: songs, currentIndex: startIndex);
  }
}

class _FakeRandomSongs extends RandomSongs {
  _FakeRandomSongs(this.songs);

  final List<LibrarySong> songs;

  @override
  Future<List<LibrarySong>> build() async => songs;
}

class _FakeRecentAlbums extends RecentAlbums {
  _FakeRecentAlbums(this.albums);

  final List<LibraryAlbum> albums;

  @override
  Future<List<LibraryAlbum>> build() async => albums;
}

Future<void> _pump(
  WidgetTester tester,
  _AccountSource source,
  Widget page, {
  List<Override> overrides = const [],
  Map<String, Object> initialPrefs = const {},
}) async {
  tester.view.physicalSize = const Size(1000, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues(initialPrefs);
  final prefs = await SharedPreferences.getInstance();

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        librarySourcesProvider.overrideWithValue([source]),
        playbackProvider.overrideWith(_IdlePlayback.new),
        ...overrides,
      ],
      child: MaterialApp(theme: createAppThemeSet().light, home: page),
    ),
  );
  // The page waits on its reads before it shows anything.
  await tester.pumpAndSettle();
}

void main() {
  // The account's numbers are a property of the connection, so they sit on the
  // row that manages it rather than above the shelves that page plays from.
  testWidgets('settings reports the account inside its library row', (
    tester,
  ) async {
    await _pump(
      tester,
      _AccountSource(
        const LibraryDigest(sourceId: 'apple-1', libraryTracks: 604),
        const [],
      ),
      const SettingsScreen(),
    );

    await tester.scrollUntilVisible(
      find.textContaining('604 tracks'),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('604 tracks'), findsOneWidget);
    expect(find.textContaining('Signed in on this device'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('an account with nothing to report adds no line', (tester) async {
    await _pump(tester, _AccountSource(null, const []), const SettingsScreen());

    await tester.scrollUntilVisible(
      find.text('Add library'),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('Signed in on this device'), findsNothing);
  });

  testWidgets('the explore page keeps the account shelves, not its numbers', (
    tester,
  ) async {
    await _pump(
      tester,
      _AccountSource(
        const LibraryDigest(sourceId: 'apple-1', libraryTracks: 604),
        [
          LandingShelf(
            title: 'Stations for you',
            sourceId: 'apple-1',
            songs: [
              LibrarySong(
                sourceId: 'apple-1',
                id: 'ra.1',
                title: 'Mirror Mirror Radio',
                duration: Duration.zero,
                isRadio: true,
                radioUrl: 'https://music.apple.com/cn/station/x/ra.1',
                radioPlayParams: const {'id': 'ra.1', 'kind': 'radioStation'},
              ),
            ],
          ),
        ],
      ),
      const ExploreScreen(),
    );

    expect(find.text('Stations for you'), findsOneWidget);
    expect(find.text('Mirror Mirror Radio'), findsOneWidget);
    // No digest card: the landing page is for playing, the library row is for
    // the connection's own numbers.
    expect(find.textContaining('604'), findsNothing);
    expect(find.textContaining('libraryAccountLabel'.tr()), findsNothing);
  });

  testWidgets('an account album recommendation becomes its own shelf', (
    tester,
  ) async {
    await _pump(
      tester,
      _AccountSource(null, [
        LandingShelf(
          title: 'Recommended albums',
          sourceId: 'apple-1',
          albums: [
            LibraryAlbum(
              sourceId: 'apple-1',
              id: 'l.1',
              name: 'Bronco',
              artist: 'Orville Peck',
              artId: 'art.1',
              duration: Duration.zero,
            ),
          ],
        ),
      ]),
      const ExploreScreen(),
    );

    // The record is a cover that opens its page, not a card that starts a
    // queue: the shelf header names it and the tile carries the album.
    expect(find.text('Recommended albums'), findsOneWidget);
    expect(find.text('Bronco'), findsOneWidget);
    expect(find.text('Orville Peck'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a shelf of album recommendations plays every record in order', (
    tester,
  ) async {
    const first = LibrarySong(
      sourceId: 'apple-1',
      id: 'song-1',
      title: 'Kansas',
      duration: Duration(minutes: 3),
    );
    const second = LibrarySong(
      sourceId: 'apple-1',
      id: 'song-2',
      title: 'Daytona Sand',
      duration: Duration(minutes: 3),
    );
    await _pump(
      tester,
      _AccountSource(
        null,
        [
          LandingShelf(
            title: 'Recommended albums',
            sourceId: 'apple-1',
            albums: const [
              LibraryAlbum(
                sourceId: 'apple-1',
                id: 'album-1',
                name: 'Bronco',
                duration: Duration.zero,
              ),
              LibraryAlbum(
                sourceId: 'apple-1',
                id: 'album-2',
                name: 'Stampede',
                duration: Duration.zero,
              ),
            ],
          ),
        ],
        albumTracks: const {
          'album-1': [first],
          'album-2': [second],
        },
      ),
      const ExploreScreen(),
    );

    // The covers alone are not a queue: the header action reads the records
    // and hands the transport every track, in the shelf's own order.
    await tester.tap(find.text('Play all'));
    await tester.pumpAndSettle();

    final playback = ProviderScope.containerOf(
      tester.element(find.byType(ExploreScreen)),
    ).read(playbackProvider.notifier) as _IdlePlayback;
    expect(playback.queues.last.map((song) => song.title), [
      'Kansas',
      'Daytona Sand',
    ]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('an album card play button starts the album skipping extras', (
    tester,
  ) async {
    const playable = LibrarySong(
      sourceId: 'apple-1',
      id: 'song-vocal',
      title: 'Kansas',
      duration: Duration(minutes: 3),
    );
    const instrumental = LibrarySong(
      sourceId: 'apple-1',
      id: 'song-instrumental',
      title: 'Kansas (Instrumental)',
      duration: Duration(minutes: 3),
    );
    await _pump(
      tester,
      _AccountSource(
        null,
        [
          LandingShelf(
            title: 'Recommended albums',
            sourceId: 'apple-1',
            albums: const [
              LibraryAlbum(
                sourceId: 'apple-1',
                id: 'album-1',
                name: 'Bronco',
                duration: Duration.zero,
              ),
            ],
          ),
        ],
        albumTracks: const {
          'album-1': [playable, instrumental],
        },
      ),
      const ExploreScreen(),
    );

    await tester.tap(find.byTooltip('Play').first);
    await tester.pumpAndSettle();

    final playback = ProviderScope.containerOf(
      tester.element(find.byType(ExploreScreen)),
    ).read(playbackProvider.notifier) as _IdlePlayback;
    expect(playback.queues.last.map((song) => song.title), ['Kansas']);
    expect(tester.takeException(), isNull);
  });

  testWidgets('play all skips instrumental and off-vocal titles', (
    tester,
  ) async {
    const karaoke = LibrarySong(
      sourceId: 'apple-1',
      id: 'song-instrumental',
      title: 'Kansas (Instrumental)',
      duration: Duration(minutes: 3),
    );
    const offVocal = LibrarySong(
      sourceId: 'apple-1',
      id: 'song-off-vocal',
      title: 'Daytona Sand (Off Vocal)',
      duration: Duration(minutes: 3),
    );
    const accompaniment = LibrarySong(
      sourceId: 'apple-1',
      id: 'song-accompaniment',
      title: '晴天 (伴奏)',
      duration: Duration(minutes: 3),
    );
    const playable = LibrarySong(
      sourceId: 'apple-1',
      id: 'song-vocal',
      title: 'Daytona Sand',
      duration: Duration(minutes: 3),
    );
    await _pump(
      tester,
      _AccountSource(
        null,
        const [],
        albumTracks: const {
          'album-1': [karaoke, playable, offVocal, accompaniment],
        },
      ),
      const ExploreScreen(),
      overrides: [
        recentAlbumsProvider.overrideWith(
          () => _FakeRecentAlbums(const [
            LibraryAlbum(
              sourceId: 'apple-1',
              id: 'album-1',
              name: 'Bronco',
              duration: Duration.zero,
            ),
          ]),
        ),
      ],
    );

    await tester.tap(find.text('Play all').last);
    await tester.pumpAndSettle();

    final playback = ProviderScope.containerOf(
      tester.element(find.byType(ExploreScreen)),
    ).read(playbackProvider.notifier) as _IdlePlayback;
    expect(playback.queues.last.map((song) => song.title), ['Daytona Sand']);
  });

  testWidgets('turning off the skip preference plays every shelf track', (
    tester,
  ) async {
    const instrumental = LibrarySong(
      sourceId: 'apple-1',
      id: 'song-instrumental',
      title: 'Kansas (Instrumental)',
      duration: Duration(minutes: 3),
    );
    const playable = LibrarySong(
      sourceId: 'apple-1',
      id: 'song-vocal',
      title: 'Daytona Sand',
      duration: Duration(minutes: 3),
    );
    await _pump(
      tester,
      _AccountSource(
        null,
        const [],
        albumTracks: const {
          'album-1': [instrumental, playable],
        },
      ),
      const ExploreScreen(),
      initialPrefs: const {'app_skip_instrumental_tracks': false},
      overrides: [
        recentAlbumsProvider.overrideWith(
          () => _FakeRecentAlbums(const [
            LibraryAlbum(
              sourceId: 'apple-1',
              id: 'album-1',
              name: 'Bronco',
              duration: Duration.zero,
            ),
          ]),
        ),
      ],
    );

    await tester.tap(find.text('Play all').last);
    await tester.pumpAndSettle();

    final playback = ProviderScope.containerOf(
      tester.element(find.byType(ExploreScreen)),
    ).read(playbackProvider.notifier) as _IdlePlayback;
    expect(playback.queues.last.map((song) => song.title), [
      'Kansas (Instrumental)',
      'Daytona Sand',
    ]);
  });

  testWidgets('the made-for-you shelf plays its whole draw', (tester) async {
    const first = LibrarySong(
      sourceId: 'apple-1',
      id: 'draw-1',
      title: 'Kansas',
      duration: Duration(minutes: 3),
    );
    const second = LibrarySong(
      sourceId: 'apple-1',
      id: 'draw-2',
      title: 'Daytona Sand',
      duration: Duration(minutes: 3),
    );
    await _pump(
      tester,
      _AccountSource(null, const []),
      const ExploreScreen(),
      overrides: [
        randomSongsProvider.overrideWith(
          () => _FakeRandomSongs(const [first, second]),
        ),
      ],
    );

    await tester.tap(find.text('Play all'));
    await tester.pumpAndSettle();

    final playback = ProviderScope.containerOf(
      tester.element(find.byType(ExploreScreen)),
    ).read(playbackProvider.notifier) as _IdlePlayback;
    expect(playback.queues.last.map((song) => song.title), [
      'Kansas',
      'Daytona Sand',
    ]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the recently added shelf plays every record it lists', (
    tester,
  ) async {
    const track = LibrarySong(
      sourceId: 'apple-1',
      id: 'recent-track',
      title: 'Kansas',
      duration: Duration(minutes: 3),
    );
    await _pump(
      tester,
      _AccountSource(
        null,
        const [],
        albumTracks: const {
          'album-1': [track],
        },
      ),
      const ExploreScreen(),
      overrides: [
        recentAlbumsProvider.overrideWith(
          () => _FakeRecentAlbums(const [
            LibraryAlbum(
              sourceId: 'apple-1',
              id: 'album-1',
              name: 'Bronco',
              duration: Duration.zero,
            ),
          ]),
        ),
      ],
    );

    // The action reads the records the grid lists rather than opening them.
    await tester.tap(find.text('Play all').last);
    await tester.pumpAndSettle();

    final playback = ProviderScope.containerOf(
      tester.element(find.byType(ExploreScreen)),
    ).read(playbackProvider.notifier) as _IdlePlayback;
    expect(playback.queues.last.single.title, 'Kansas');
    expect(tester.takeException(), isNull);
  });

  testWidgets('a curated playlist shelf renders on the explore dashboard', (
    tester,
  ) async {
    await _pump(
      tester,
      _AccountSource(null, [
        LandingShelf(
          title: 'Personal mixes',
          sourceId: 'apple-1',
          playlists: const [
            LibraryPlaylist(
              sourceId: 'apple-1',
              id: '19723756',
              name: 'Chill Mix',
              owner: 'Apple Music',
              songCount: 25,
              duration: Duration.zero,
            ),
          ],
        ),
        LandingShelf(
          title: '榜单',
          sourceId: 'apple-1',
          playlists: const [
            LibraryPlaylist(
              sourceId: 'apple-1',
              id: 'chart-1',
              name: 'Top 100',
              duration: Duration.zero,
            ),
          ],
        ),
      ]),
      const ExploreScreen(),
    );

    expect(find.text('Personal mixes'), findsOneWidget);
    expect(find.text('Chill Mix'), findsOneWidget);
    expect(find.text('榜单'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
