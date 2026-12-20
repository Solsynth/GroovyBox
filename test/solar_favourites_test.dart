import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:groovy_box/core/app.dart';
import 'package:groovy_box/data/local/library_database.dart';
import 'package:groovy_box/library/catalog.dart';
import 'package:groovy_box/library/models.dart';
import 'package:groovy_box/library/providers.dart';
import 'package:groovy_box/library/source.dart';
import 'package:groovy_box/pulsar/client.dart';
import 'package:groovy_box/pulsar/favourites.dart';
import 'package:groovy_box/pulsar/providers.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A provider whose account already holds favourites: the import half of
/// [RatedSource].
class _Rated extends LibrarySource implements RatedSource {
  _Rated(this.favourites);

  final List<LibrarySong> favourites;
  int imports = 0;

  @override
  String get id => 'apple';

  @override
  SourceConfig get config => const SourceConfig(
    id: 'apple',
    kind: LibraryKind.appleMusic,
    baseUrl: '',
    displayName: 'Apple Music',
  );

  @override
  Future<List<LibrarySong>> favouriteSongs() async {
    imports++;
    return favourites;
  }

  @override
  Future<bool> isFavourite(LibrarySong song) async => false;

  @override
  Future<void> setFavourite(LibrarySong song, {required bool value}) async {}

  @override
  Uri? artworkUri(String? artId, {int size = 600}) => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

/// A store that records what the favourite heart added to its library.
class _Store extends _Plain implements ExtendableSource {
  final adds = <(CatalogKind, List<String>)>[];

  @override
  Future<int> addToLibrary(CatalogKind kind, List<String> ids) async {
    adds.add((kind, List.of(ids)));
    return ids.length;
  }
}

/// A connected library with no account of its own, only items to serve.
class _Plain extends LibrarySource {
  @override
  String get id => 'a';

  @override
  SourceConfig get config => const SourceConfig(
    id: 'a',
    kind: LibraryKind.subsonic,
    baseUrl: 'https://music.example.com',
    displayName: 'Home',
  );

  @override
  Uri? artworkUri(String? artId, {int size = 600}) => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

/// One catalog record the fake account holds: what the list shows, whether
/// or not this device can play it.
typedef _Record = ({String title, String? artist});

/// A stable, cross-device key for [_songA]'s library: the identity two
/// devices connected to the same server agree on, not either's connection id.
const _plainLibrary = 'subsonic:music.example.com';

/// A Solar Network API that records what was written to the account and
/// answers the favourites list from [account].
class _FakeSolar {
  _FakeSolar(
    this.account, {
    this.records = const {},
    this.omitCatalogId = false,
  });

  /// Stable library-scoped keys the account holds.
  final Set<String> account;

  /// What each key's catalog record says. A key with no entry answers with
  /// the placeholder the first version of this fake used.
  final Map<String, _Record> records;

  /// Whether the list omits `catalog_id`, as some fleet versions do. The
  /// catalog record's own `id` is then the only handle a removal can name.
  final bool omitCatalogId;

  /// What each key is: a track unless named here. The server stores it on
  /// the entry, not the catalog record.
  final Map<String, String> kinds = {};

  final List<Map<String, dynamic>> added = [];
  final List<String> removed = [];

  late final Dio dio;

  static ResponseBody _json(Object body, [int status = 200]) =>
      ResponseBody.fromString(
        jsonEncode(body),
        status,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        },
      );

  HttpClientAdapter adapter() => _Adapter((options) async {
    final path = options.path;
    if (path.endsWith('/collections/favourites') && options.method == 'GET') {
      return _json({
        'items': [
          for (final key in account)
            {
              'id': 'item-$key',
              if (!omitCatalogId) 'catalog_id': 'cat-$key',
              if (kinds[key] != null) 'kind': kinds[key],
              'updated_at': '2026-01-02T03:04:05Z',
              'catalog_item': {
                'id': 'cat-$key',
                'domain': 'music',
                'provider': 'groovybox',
                'provider_key': key,
                'title': records[key]?.title ?? 'Track ${key.split(':').last}',
                'subtitle': records[key]?.artist,
                'duration_seconds': 200,
              },
            },
        ],
      });
    }
    if (path.endsWith('/collections/favourites') && options.method == 'PUT') {
      final body = (options.data as Map).cast<String, dynamic>();
      added.add(body);
      final key = body['provider_key'] as String;
      account.add(key);
      return _json({'id': 'cat-$key'}, 201);
    }
    if (path.contains('/collections/favourites/') &&
        options.method == 'DELETE') {
      removed.add(path.split('/').last);
      return _json({}, 204);
    }
    return _json({}, 404);
  });
}

class _Adapter implements HttpClientAdapter {
  _Adapter(this._handler);

  final Future<ResponseBody> Function(RequestOptions options) _handler;

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) => _handler(options);
}

const _songA = LibrarySong(
  sourceId: 'a',
  id: 's1',
  title: 'Brave Song',
  artist: 'Aoi Tada',
  duration: Duration(seconds: 200),
);

const _songB = LibrarySong(
  sourceId: 'a',
  id: 's2',
  title: 'Yellow',
  artist: 'Coldplay',
  duration: Duration(seconds: 266),
);

/// The same recording as [_songA], as the Apple Music source hands it over:
/// a source only ever describes its own items, so the id is its own.
const _appleSongA = LibrarySong(
  sourceId: 'apple',
  id: '1440833098',
  title: 'Brave Song',
  artist: 'Aoi Tada',
  duration: Duration(seconds: 200),
);

typedef _Harness = ({
  ProviderContainer container,
  LibraryDatabase db,
  _FakeSolar solar,
});

Future<_Harness> _harness({
  required Set<String> account,
  bool signedIn = true,
  List<LibrarySource> sources = const [],
  Map<String, _Record> records = const {},
  bool omitCatalogId = false,
}) async {
  SharedPreferences.setMockInitialValues({
    if (signedIn)
      'solarpass_oauth_session': jsonEncode({
        'access_token': 'access-token',
        'token_type': 'Bearer',
      }),
  });
  final prefs = await SharedPreferences.getInstance();
  final db = LibraryDatabase(NativeDatabase.memory());
  addTearDown(db.close);
  final solar = _FakeSolar(
    {...account},
    records: records,
    omitCatalogId: omitCatalogId,
  );
  solar.dio = Dio()..httpClientAdapter = solar.adapter();
  final container = ProviderContainer(
    overrides: [
      sharedPreferencesProvider.overrideWithValue(prefs),
      libraryDatabaseProvider.overrideWithValue(db),
      librarySourcesProvider.overrideWithValue(sources),
      pulsarClientProvider.overrideWithValue(
        PulsarClient(dio: solar.dio, baseUrl: 'https://solar.example'),
      ),
    ],
  );
  addTearDown(container.dispose);
  return (container: container, db: db, solar: solar);
}

/// Reads one auto-disposed family entry without letting it be disposed while
/// the future is in flight — `read` alone schedules the dispose immediately.
Future<bool> _heart(ProviderContainer container, LibrarySong song) async {
  final keep = container.listen(solarFavouriteStateProvider(song), (_, _) {});
  addTearDown(keep.close);
  return container.read(solarFavouriteStateProvider(song).future);
}

void main() {
  test('a heart the account holds is the heart every surface draws', () async {
    final harness = await _harness(
      account: {'$_plainLibrary:s1'},
      sources: [_Plain()],
    );
    final container = harness.container;

    // Signed in, Solar answers — even for a track this device has never
    // recorded a heart for.
    expect(await _heart(container, _songA), isTrue);
    expect(await _heart(container, _songB), isFalse);
  });

  test('a key another device scoped still draws the heart', () async {
    // The writing device spelled the library with its own connection id.
    // That key is still the title and artist of the song this device holds,
    // so the heart must be filled here too — the whole cross-device point.
    final harness = await _harness(
      account: {'subsonic-9zz8qq:s1'},
      sources: [_Plain()],
      records: {
        'subsonic-9zz8qq:s1': (title: 'Brave Song', artist: 'Aoi Tada'),
      },
    );

    expect(await _heart(harness.container, _songA), isTrue);
  });

  test('signed out, the device record still answers', () async {
    final harness = await _harness(account: const {}, signedIn: false);
    await LibraryCatalog(harness.db).setFavourite(_songB, value: true);

    expect(await _heart(harness.container, _songB), isTrue);
  });

  test('a sync pulls the account favourites onto this device', () async {
    final harness = await _harness(
      account: {'$_plainLibrary:s1'},
      sources: [_Plain()],
      records: {'$_plainLibrary:s1': (title: 'Brave Song', artist: 'Aoi Tada')},
    );
    final catalog = LibraryCatalog(harness.db);
    // The device knows the track, just not that it is liked.
    await catalog.adopt(_songA);

    final result = await harness.container
        .read(solarFavouritesSyncProvider)
        .sync();

    expect(result.error, isNull);
    expect(result.pulled, 1);
    expect(await catalog.favouriteOf(_songA), isTrue);
  });

  test('a heart the account removed is cleared from this device', () async {
    final harness = await _harness(
      account: {'$_plainLibrary:s1'},
      sources: [_Plain()],
      records: {'$_plainLibrary:s1': (title: 'Brave Song', artist: 'Aoi Tada')},
    );
    final catalog = LibraryCatalog(harness.db);
    await catalog.adopt(_songA);
    final sync = harness.container.read(solarFavouritesSyncProvider);

    // The first run learns the account's list.
    await sync.sync();
    expect(await catalog.favouriteOf(_songA), isTrue);

    // Another device cleared it, so the account is the version to use.
    harness.solar.account.remove('$_plainLibrary:s1');
    final result = await sync.sync();

    expect(result.error, isNull);
    expect(result.removed, 1);
    expect(await catalog.favouriteOf(_songA), isFalse);
    // The removal must not be undone by the push in the same run.
    expect(harness.solar.added, isEmpty);
  });

  test('a heart added here since the last sync still travels', () async {
    final harness = await _harness(
      account: {'$_plainLibrary:s1'},
      sources: [_Plain()],
      records: {'$_plainLibrary:s1': (title: 'Brave Song', artist: 'Aoi Tada')},
    );
    final catalog = LibraryCatalog(harness.db);
    await catalog.adopt(_songA);
    final sync = harness.container.read(solarFavouritesSyncProvider);
    await sync.sync();

    // A new local heart was never in the account. It is an addition, not a
    // deletion, so the run after the baseline must still push it.
    await catalog.adopt(_songB);
    await catalog.setFavourite(_songB, value: true);
    final result = await sync.sync();

    expect(result.removed, 0);
    expect(result.pushed, 1);
    expect(harness.solar.added.single['provider_key'], '$_plainLibrary:s2');
    expect(await catalog.favouriteOf(_songA), isTrue);
  });

  test('an album heart the account removed is cleared here', () async {
    const key = 'album:subsonic%3Amusic.example.com:al-9';
    final harness = await _harness(
      account: {key},
      sources: [_Plain()],
      records: {key: (title: 'Rewrite', artist: 'Aoi Tada')},
    );
    harness.solar.kinds[key] = 'album';
    final catalog = LibraryCatalog(harness.db);
    final sync = harness.container.read(solarFavouritesSyncProvider);
    const album = (kind: FavouriteKind.album, sourceId: 'a', id: 'al-9');

    await sync.sync();
    expect(await catalog.collectionFavouriteOf(album), isTrue);

    harness.solar.account.remove(key);
    final result = await sync.sync();

    expect(result.removed, 1);
    // Clearing deletes the row; "never set" is the same no-heart answer.
    expect(await catalog.collectionFavouriteOf(album), isNull);
    expect(harness.solar.added, isEmpty);
  });

  test('a sync pushes the hearts the account is missing', () async {
    final harness = await _harness(account: const {}, sources: [_Plain()]);
    final catalog = LibraryCatalog(harness.db);
    await catalog.adopt(_songB);
    await catalog.setFavourite(_songB, value: true);

    final result = await harness.container
        .read(solarFavouritesSyncProvider)
        .sync();

    expect(result.pushed, 1);
    // The library's stable identity, not this device's connection id: the
    // other device must mint the same key from its own connection.
    expect(harness.solar.added.single['provider_key'], '$_plainLibrary:s2');
    expect(harness.solar.added.single['title'], 'Yellow');
  });

  test('a sync does not re-push a heart the account holds under '
      'another key', () async {
    final harness = await _harness(
      account: {'subsonic-9zz8qq:s2'},
      sources: [_Plain()],
      records: {'subsonic-9zz8qq:s2': (title: 'Yellow', artist: 'Coldplay')},
    );
    final catalog = LibraryCatalog(harness.db);
    await catalog.adopt(_songB);
    await catalog.setFavourite(_songB, value: true);

    final result = await harness.container
        .read(solarFavouritesSyncProvider)
        .sync();

    expect(result.pushed, 0);
    expect(harness.solar.added, isEmpty);
  });

  test('importing a provider lands its favourites in both records', () async {
    final source = _Rated(const [_appleSongA]);
    final harness = await _harness(account: const {}, sources: [source]);

    final result = await harness.container
        .read(solarFavouritesSyncProvider)
        .importFrom('apple');

    expect(result.error, isNull);
    expect(result.found, 1);
    expect(result.pushed, 1);
    expect(source.imports, 1);
    // An Apple Music account is one id space, so the kind alone is its
    // identity: every device mints this same key.
    expect(harness.solar.added.single['provider_key'], 'apple:1440833098');
    expect(await LibraryCatalog(harness.db).favouriteOf(_appleSongA), isTrue);
  });

  test('an album heart travels under the library identity', () async {
    final harness = await _harness(account: const {}, sources: [_Plain()]);
    // The device's own row names this device's connection.
    await harness.container
        .read(collectionFavouritesProvider)
        .set(
          CollectionFavourite(
            kind: FavouriteKind.album,
            sourceId: 'a',
            id: 'al-9',
            name: 'Rewrite',
            subtitle: 'Aoi Tada',
            decidedAt: DateTime.now(),
          ),
          value: true,
        );

    final result = await harness.container
        .read(solarFavouritesSyncProvider)
        .sync();

    expect(result.pushed, 1);
    final key = harness.solar.added.single['provider_key'] as String;
    // The other device has no connection called `a`; it resolves the album
    // against its own connection to the same server.
    expect(key, 'album:subsonic%3Amusic.example.com:al-9');
    expect(harness.solar.added.single['kind'], 'album');
  });

  test('an album heart adds the album to its source library', () async {
    final store = _Store();
    final harness = await _harness(account: const {}, sources: [store]);
    final album = CollectionFavourite(
      kind: FavouriteKind.album,
      sourceId: 'a',
      id: '1730000001',
      name: 'Bronco',
      subtitle: 'Orville Peck',
      decidedAt: DateTime.now(),
    );

    final result = await harness.container
        .read(collectionFavouritesProvider)
        .set(album, value: true);

    expect(result, isNull);
    expect(store.adds.single.$1, CatalogKind.albums);
    expect(store.adds.single.$2, ['1730000001']);
    expect(
      await LibraryCatalog(harness.db).collectionFavouriteOf(album.key),
      isTrue,
    );
  });

  test('an artist heart is an entry, not a library add', () async {
    final store = _Store();
    final harness = await _harness(account: const {}, sources: [store]);
    final artist = CollectionFavourite(
      kind: FavouriteKind.artist,
      sourceId: 'a',
      id: 'r.5',
      name: 'Orville Peck',
      decidedAt: DateTime.now(),
    );

    final result = await harness.container
        .read(collectionFavouritesProvider)
        .set(artist, value: true);

    expect(result, isNull);
    expect(store.adds, isEmpty);
    expect(
      await LibraryCatalog(harness.db).collectionFavouriteOf(artist.key),
      isTrue,
    );
  });

  test('an album heart the account holds under another device is read '
      'back here', () async {
    final harness = await _harness(
      account: {'album:subsonic%3Amusic.example.com:al-9'},
      sources: [_Plain()],
      records: {
        'album:subsonic%3Amusic.example.com:al-9': (
          title: 'Rewrite',
          artist: 'Aoi Tada',
        ),
      },
    );
    // The fake answers every entry as a track; this one is an album.
    harness.solar.kinds['album:subsonic%3Amusic.example.com:al-9'] = 'album';

    // The session future has to settle before the list provider builds;
    // otherwise it sees "signed out" and answers empty.
    await harness.container.read(pulsarSessionProvider.future);
    final collections = await harness.container.read(
      solarCollectionFavouritesProvider.future,
    );

    expect(collections, hasLength(1));
    // Rewritten to the connection this device actually has.
    expect(collections.single.sourceId, 'a');
    expect(collections.single.id, 'al-9');
    expect(collections.single.kind, FavouriteKind.album);
  });

  test('the account\'s decision time replaces the device\'s', () async {
    final harness = await _harness(
      account: {'album:subsonic%3Amusic.example.com:al-9'},
      sources: [_Plain()],
      records: {
        'album:subsonic%3Amusic.example.com:al-9': (
          title: 'Rewrite',
          artist: 'Aoi Tada',
        ),
      },
    );
    harness.solar.kinds['album:subsonic%3Amusic.example.com:al-9'] = 'album';
    final catalog = LibraryCatalog(harness.db);
    // This device hearted it earlier, under its own spelling of the name.
    await catalog.setCollectionFavourite(
      CollectionFavourite(
        kind: FavouriteKind.album,
        sourceId: 'a',
        id: 'al-9',
        name: 'Rewrite (2016 Remaster)',
        subtitle: 'Aoi Tada',
        decidedAt: DateTime.utc(2025, 6, 1),
      ),
      value: true,
    );

    await harness.container.read(solarFavouritesSyncProvider).sync();

    // The account is the record: its name and its decision time win over
    // what this device happened to hold, and the row is not pushed back.
    final row = (await catalog.collectionFavourites()).single;
    expect(row.name, 'Rewrite');
    expect(row.decidedAt.toUtc(), DateTime.parse('2026-01-02T03:04:05Z'));
    expect(harness.solar.added, isEmpty);
  });

  test('unfavouriting clears every account entry for one recording', () async {
    // The same recording twice: once under this device's stable key, once
    // under the connection-scoped key an older build wrote. The list also
    // omits `catalog_id`, so only the catalog record's own id can name the
    // entries — the case that used to remove nothing at all.
    final harness = await _harness(
      account: {'$_plainLibrary:s1', 'subsonic-9zz8qq:s1'},
      sources: [_Plain()],
      records: {
        '$_plainLibrary:s1': (title: 'Brave Song', artist: 'Aoi Tada'),
        'subsonic-9zz8qq:s1': (title: 'Brave Song', artist: 'Aoi Tada'),
      },
      omitCatalogId: true,
    );
    // Build the list first, as the player page's heart does.
    await harness.container.read(pulsarFavouritesProvider.future);

    await harness.container
        .read(pulsarFavouritesProvider.notifier)
        .set(_songA, value: false);

    expect(
      harness.solar.removed,
      unorderedEquals(['cat-$_plainLibrary:s1', 'cat-subsonic-9zz8qq:s1']),
    );
  });

  test('an album is not the track it shares a name with', () async {
    const album = 'album:subsonic%3Amusic.example.com:al-9';
    final harness = await _harness(
      account: {album},
      sources: [_Plain()],
      records: {album: (title: 'Brave Song', artist: 'Aoi Tada')},
    );
    harness.solar.kinds[album] = 'album';

    // The album's name and artist match the song, but a heart on the album
    // is not a heart on the recording.
    expect(await _heart(harness.container, _songA), isFalse);

    await harness.container.read(pulsarFavouritesProvider.future);
    await harness.container
        .read(pulsarFavouritesProvider.notifier)
        .set(_songA, value: false);

    // Unfavouriting the track must not delete the album on the account.
    expect(harness.solar.removed, isEmpty);
  });
}
