import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:groovy_box/core/app.dart';
import 'package:groovy_box/data/local/library_database.dart';
import 'package:groovy_box/library/catalog.dart';
import 'package:groovy_box/library/lookup.dart';
import 'package:groovy_box/library/models.dart';
import 'package:groovy_box/library/providers.dart';
import 'package:groovy_box/library/source.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// One source whose answer can be flipped between success and failure.
class _FlakySource extends LibrarySource {
  _FlakySource(
    this.id, {
    this.kind = LibraryKind.subsonic,
    this.streaming = false,
  });

  @override
  final String id;

  @override
  final LibraryKind kind;

  final bool streaming;
  bool failing = false;

  @override
  SourceConfig get config => SourceConfig(
    id: id,
    kind: kind,
    baseUrl: 'https://$id.example.com',
    displayName: id,
    streaming: streaming,
  );

  @override
  Future<List<LibraryAlbum>> recentlyAdded({int limit = 50}) async {
    if (failing) throw const LibraryException('server is down');
    return [
      LibraryAlbum(
        sourceId: id,
        id: '$id-album',
        name: 'Album from $id',
        duration: Duration.zero,
      ),
    ];
  }

  @override
  Future<List<LibrarySong>> albumSongs(String albumId) async => [
    LibrarySong(
      sourceId: id,
      id: '$albumId-song',
      title: 'Song from $id',
      duration: Duration.zero,
    ),
  ];

  /// What this library holds, as a search would answer.
  List<LibrarySong> catalogue = const [];

  @override
  Future<List<LibrarySong>> search(String query, {int limit = 40}) async {
    if (failing) throw const LibraryException('server is down');
    return [
      for (final song in catalogue)
        if ('${song.artist} ${song.title}'.toLowerCase().contains(
          query.toLowerCase().split(' ').first,
        ))
          song,
    ];
  }

  /// The account's own list, which is library content.
  @override
  Future<List<LibrarySong>> playlistSongs(String playlistId) async => [
    LibrarySong(
      sourceId: id,
      id: '$playlistId-song',
      title: 'Song in a playlist',
      duration: Duration.zero,
    ),
  ];

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

/// A playable copy of the lookup tests' "Yellow", filed under [sourceId].
LibrarySong _yellowIn(String sourceId) => LibrarySong(
  sourceId: sourceId,
  id: 'copy-1',
  title: 'Yellow',
  artist: 'Coldplay',
  duration: const Duration(milliseconds: 266000),
);

/// A source whose answer is held until the test lets it through, so a fan-out
/// can be kept in flight while the provider graph changes under it.
class _SlowSource extends _FlakySource {
  _SlowSource(super.id);

  final gate = Completer<void>();

  @override
  Future<List<LibraryAlbum>> recentlyAdded({int limit = 50}) async {
    await gate.future;
    return super.recentlyAdded(limit: limit);
  }
}

Future<ProviderContainer> _container(
  List<LibrarySource> sources, {
  LibraryDatabase? database,
}) async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final container = ProviderContainer(
    overrides: [
      sharedPreferencesProvider.overrideWithValue(prefs),
      libraryDatabaseProvider.overrideWithValue(database),
      librarySourcesProvider.overrideWithValue(sources),
    ],
  );
  addTearDown(container.dispose);
  return container;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('merges across the provider graph and records failures', () async {
    final good = _FlakySource('good');
    final bad = _FlakySource('bad')..failing = true;
    final container = await _container([good, bad]);

    final albums = await container.read(recentAlbumsProvider.future);

    expect(albums.map((album) => album.sourceId), ['good']);
    expect(container.read(sourceFailuresProvider).keys, ['bad']);

    // A source that recovers drops its stale failure instead of keeping the
    // banner forever.
    bad.failing = false;
    await container.read(recentAlbumsProvider.notifier).refresh();
    expect(container.read(sourceFailuresProvider), isEmpty);
    expect(container.read(recentAlbumsProvider).value, hasLength(2));
  });

  test('no sources means an empty library, not an error', () async {
    final container = await _container(const []);
    expect(await container.read(recentAlbumsProvider.future), isEmpty);
  });

  test('a read in flight when the aggregator rebuilds outlives it', () async {
    // The reported crash: a background refresh was still fanning out when a
    // source change rebuilt the aggregator, and its callbacks then used the
    // Ref the rebuild had disposed.
    final source = _SlowSource('slow');
    final container = await _container([source]);

    final pending = container.read(libraryAggregatorProvider).recentlyAdded();
    // A source added while the fan-out is still waiting rebuilds the provider.
    container.invalidate(libraryAggregatorProvider);
    container.read(libraryAggregatorProvider);

    source.gate.complete();
    final albums = await pending;

    expect(albums.single.sourceId, 'slow');
    expect(container.read(sourceFailuresProvider), isEmpty);
  });

  group('lookup across libraries', () {
    const wanted = LibrarySong(
      sourceId: 'first',
      id: 'own-1',
      title: 'Yellow',
      artist: 'Coldplay',
      album: 'Parachutes',
      duration: Duration(milliseconds: 266000),
    );

    test('finds the copies other libraries hold', () async {
      final first = _FlakySource('first');
      final second = _FlakySource('second')
        ..catalogue = const [
          // The same recording, tagged differently: a bracketed remaster
          // credit and a rounded length.
          LibrarySong(
            sourceId: 'second',
            id: 'copy-1',
            title: 'Yellow (Remastered)',
            artist: 'Coldplay',
            duration: Duration(milliseconds: 267500),
          ),
          LibrarySong(
            sourceId: 'second',
            id: 'other',
            title: 'Clocks',
            artist: 'Coldplay',
            duration: Duration(milliseconds: 307000),
          ),
        ];
      final container = await _container([first, second]);

      final copies = await container.read(
        songCopiesProvider(const TrackLookup(wanted)).future,
      );

      expect(copies.map((copy) => copy.sourceId), ['first', 'second']);
      expect(copies.last.externalId, 'copy-1');
      expect(copies.every((copy) => copy.playable), isTrue);
      // One entry per library, not one per sighting.
      expect(copies, hasLength(2));
    });

    test('a library without the track contributes nothing', () async {
      final first = _FlakySource('first');
      final second = _FlakySource('second')
        ..catalogue = const [
          LibrarySong(
            sourceId: 'second',
            id: 'other',
            title: 'Clocks',
            artist: 'Coldplay',
            duration: Duration(milliseconds: 307000),
          ),
        ];
      final container = await _container([first, second]);

      final copies = await container.read(
        songCopiesProvider(const TrackLookup(wanted)).future,
      );

      expect(copies.map((copy) => copy.sourceId), ['first']);
    });

    test('a library that cannot be asked still answers the others', () async {
      final first = _FlakySource('first');
      final down = _FlakySource('down')..failing = true;
      final second = _FlakySource('second')
        ..catalogue = const [
          LibrarySong(
            sourceId: 'second',
            id: 'copy-1',
            title: 'Yellow',
            artist: 'Coldplay',
            duration: Duration(milliseconds: 266000),
          ),
        ];
      final container = await _container([first, down, second]);

      final copies = await container.read(
        songCopiesProvider(const TrackLookup(wanted)).future,
      );

      expect(copies.map((copy) => copy.sourceId), ['first', 'second']);
    });

    test('a copy tagged with a featured credit is still found', () async {
      // The reported bug: the track is on another service with a featured
      // artist spelled into both fields, and the strict fingerprint rejected
      // it, so "other versions" claimed nobody had it.
      final first = _FlakySource('first');
      final second = _FlakySource('second')
        ..catalogue = const [
          // The studio take, credited with a guest the row's own tags omit.
          LibrarySong(
            sourceId: 'second',
            id: 'studio',
            title: 'Yellow (feat. a Guest)',
            artist: 'Coldplay feat. a Guest',
            duration: Duration(milliseconds: 267000),
          ),
          // The live take: same title, a length that rules it out.
          LibrarySong(
            sourceId: 'second',
            id: 'live',
            title: 'Yellow - Live',
            artist: 'Coldplay',
            duration: Duration(minutes: 5),
          ),
        ];
      final container = await _container([first, second]);

      final copies = await container.read(
        songCopiesProvider(const TrackLookup(wanted)).future,
      );

      expect(copies.last.externalId, 'studio');
    });

    test(
      'a streaming song only looks up its own service automatically',
      () async {
        const streaming = LibrarySong(
          sourceId: 'appleMusic-1',
          id: 'apple-1',
          title: 'Yellow',
          artist: 'Coldplay',
          duration: Duration(milliseconds: 266000),
        );
        final apple = _FlakySource(
          'appleMusic-1',
          kind: LibraryKind.appleMusic,
        );
        final secondApple = _FlakySource(
          'appleMusic-2',
          kind: LibraryKind.appleMusic,
        )..catalogue = [_yellowIn('appleMusic-2')];
        final netease = _FlakySource('netease-1', kind: LibraryKind.netease)
          ..catalogue = [_yellowIn('netease-1')];
        final jellyfin = _FlakySource('jellyfin-1', kind: LibraryKind.jellyfin)
          ..catalogue = [_yellowIn('jellyfin-1')];
        final container = await _container([
          apple,
          secondApple,
          netease,
          jellyfin,
        ]);

        final copies = await container.read(
          songCopiesProvider(const TrackLookup(streaming)).future,
        );

        // Another account of the same service is the same catalogue; another
        // streaming service and a self-hosted server are not automatic copies.
        expect(copies.map((entry) => entry.sourceId), [
          'appleMusic-1',
          'appleMusic-2',
        ]);
      },
    );

    test('a server song may still look up every other library', () async {
      const serverSong = LibrarySong(
        sourceId: 'jellyfin-1',
        id: 'server-1',
        title: 'Yellow',
        artist: 'Coldplay',
        duration: Duration(milliseconds: 266000),
      );
      final server = _FlakySource('jellyfin-1', kind: LibraryKind.jellyfin);
      final apple = _FlakySource('appleMusic-1', kind: LibraryKind.appleMusic)
        ..catalogue = [_yellowIn('appleMusic-1')];
      final netease = _FlakySource('netease-1', kind: LibraryKind.netease)
        ..catalogue = [_yellowIn('netease-1')];
      final container = await _container([server, apple, netease]);

      final copies = await container.read(
        songCopiesProvider(const TrackLookup(serverSong)).future,
      );

      expect(copies.map((entry) => entry.sourceId), [
        'jellyfin-1',
        'appleMusic-1',
        'netease-1',
      ]);
    });

    test('a streaming plugin does not cross to another provider', () async {
      const pluginSong = LibrarySong(
        sourceId: 'plugin-1',
        id: 'plugin-track',
        title: 'Yellow',
        artist: 'Coldplay',
        duration: Duration(milliseconds: 266000),
      );
      final plugin = _FlakySource(
        'plugin-1',
        kind: LibraryKind.plugin,
        streaming: true,
      );
      final server = _FlakySource('jellyfin-1', kind: LibraryKind.jellyfin)
        ..catalogue = [_yellowIn('jellyfin-1')];
      final container = await _container([plugin, server]);

      final copies = await container.read(
        songCopiesProvider(const TrackLookup(pluginSong)).future,
      );

      expect(copies.map((entry) => entry.sourceId), ['plugin-1']);
    });

    test('a different recording of the same title is not a copy', () async {
      final first = _FlakySource('first');
      final second = _FlakySource('second')
        ..catalogue = const [
          LibrarySong(
            sourceId: 'second',
            id: 'long',
            title: 'Yellow',
            artist: 'Coldplay',
            // A concert recording that a search returns for the title.
            duration: Duration(minutes: 6),
          ),
        ];
      final container = await _container([first, second]);

      final copies = await container.read(
        songCopiesProvider(const TrackLookup(wanted)).future,
      );

      expect(copies.map((copy) => copy.sourceId), ['first']);
    });
  });

  test('a fleet provider key scopes an automatic lookup to its service', () {
    final apple = _FlakySource('appleMusic-1', kind: LibraryKind.appleMusic);
    final netease = _FlakySource('netease-1', kind: LibraryKind.netease);
    final sources = {
      for (final source in [apple, netease]) source.id: source,
    };

    final scope = streamingScopeOfProviderKey('apple:123', sources);
    expect(scope, 'appleMusic');
    expect(lookupAllowsSource(apple, scope: scope), isTrue);
    expect(lookupAllowsSource(netease, scope: scope), isFalse);

    // A self-hosted key is not a streaming service, so it stays open.
    expect(
      streamingScopeOfProviderKey('subsonic:music.example.com:42', sources),
      isNull,
    );
    // A disconnected Apple library still spells its service in the key.
    expect(streamingScopeOfProviderKey('apple:123', const {}), 'appleMusic');
  });

  test('an album is read from its own source only', () async {
    final first = _FlakySource('first');
    final second = _FlakySource('second');
    final container = await _container([first, second]);

    final songs = await container.read(
      albumSongsProvider((sourceId: 'second', id: 'second-album')).future,
    );

    // Only the owning source is asked: no fan-out, so one album never pulls
    // the same id from every other library.
    expect(songs.single.sourceId, 'second');
    expect(songs.single.id, 'second-album-song');
  });

  test('a search does not add its hits to the local library', () async {
    // The reported bug: a NetEase search answers the whole cloud catalogue,
    // and adopting it filled "on this device" with tracks the user never
    // added. Only reads of what the account holds may adopt.
    final db = LibraryDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final catalogue = _FlakySource('ne')
      ..catalogue = const [
        LibrarySong(
          sourceId: 'ne',
          id: 'hit-1',
          title: 'Someone Else’s Song',
          artist: 'Artist',
          duration: Duration(seconds: 200),
        ),
      ];
    final container = await _container([catalogue], database: db);
    // The provider is auto-disposed: a bare read would let it go before its
    // stream had a chance to answer, so keep a listener on it for the read.
    final watching = container.listen(
      searchSongsProvider('Someone'),
      (_, _) {},
      fireImmediately: true,
    );
    addTearDown(watching.close);

    await container.read(searchSongsProvider('Someone').future);
    // Adoption is fire-and-forget; a turn of the event loop lets it land, so
    // the assertion below is about the policy, not about timing.
    await Future<void>.delayed(const Duration(milliseconds: 50));

    expect(await db.trackCount(), 0);
    expect(
      (await LibraryCatalog(db).libraryCounts()).tracks,
      0,
      reason: 'the settings row counts what this device holds',
    );

    // A playlist read is the account's own content, and does adopt.
    await container.read(libraryAggregatorProvider).playlistSongs('p');
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(await db.trackCount(), greaterThan(0));
  });

  test('an artist with no portrait borrows its own recordings cover', () async {
    final db = LibraryDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    // The server lists the act with no image of its own — the ordinary case
    // for a Jellyfin library nobody filled portraits into — while the
    // recordings it served carry a cover.
    final source = _ArtistsSource('jf', const [
      LibraryArtist(sourceId: 'jf', id: 'ar-1', name: 'ChiliChill'),
      LibraryArtist(sourceId: 'jf', id: 'ar-2', name: 'Nobody At All'),
    ]);
    final catalog = LibraryCatalog(db);
    await catalog.adopt(
      const LibrarySong(
        sourceId: 'jf',
        id: 't-1',
        title: 'A Song',
        artist: 'ChiliChill',
        artId: 'album-cover',
        duration: Duration(minutes: 3),
      ),
    );
    final container = await _container([source], database: db);

    final artists = await container.read(libraryArtistsProvider.future);

    final covered = artists.firstWhere((artist) => artist.name == 'ChiliChill');
    expect(covered.artId, 'album-cover');
    expect(covered.artSourceId, 'jf');
    // The page still opens through the library that listed the act, not the
    // one whose cover happened to be borrowed.
    expect(covered.sourceId, 'jf');
    expect(covered.id, 'ar-1');

    // A name nothing was filed under stays bare rather than borrowing
    // somebody else's picture.
    final bare = artists.firstWhere((artist) => artist.name == 'Nobody At All');
    expect(bare.artId, isNull);
  });

  test('an artist that has its own portrait keeps it', () async {
    final db = LibraryDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final source = _ArtistsSource('jf', const [
      LibraryArtist(
        sourceId: 'jf',
        id: 'ar-1',
        name: 'ChiliChill',
        artId: 'portrait',
      ),
    ]);
    await LibraryCatalog(db).adopt(
      const LibrarySong(
        sourceId: 'jf',
        id: 't-1',
        title: 'A Song',
        artist: 'ChiliChill',
        artId: 'album-cover',
        duration: Duration(minutes: 3),
      ),
    );
    final container = await _container([source], database: db);

    final artist = (await container.read(libraryArtistsProvider.future)).single;

    expect(artist.artId, 'portrait');
    expect(artist.artSourceId, isNull, reason: 'no borrow happened');
  });
}

/// A server that answers the artist list and nothing else.
class _ArtistsSource extends LibrarySource {
  _ArtistsSource(this.id, this._artists);

  @override
  final String id;
  final List<LibraryArtist> _artists;

  @override
  SourceConfig get config => SourceConfig(
    id: id,
    kind: LibraryKind.jellyfin,
    baseUrl: 'https://$id.example.com',
    displayName: id,
  );

  @override
  Future<List<LibraryArtist>> artists() async => _artists;

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}
