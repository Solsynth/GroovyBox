import 'package:flutter_test/flutter_test.dart';
import 'package:groovy_box/library/aggregate.dart';
import 'package:groovy_box/library/models.dart';
import 'package:groovy_box/library/source.dart';

/// A source whose only answer is a similar-tracks list; every other read is
/// the base class's default or unimplemented.
class _SimilarSource extends LibrarySource implements SimilarSource {
  _SimilarSource(this.id, this.answers, {this.failure});

  @override
  final String id;
  final List<LibrarySong> answers;
  final Object? failure;

  @override
  SourceConfig get config => SourceConfig(
    id: id,
    kind: LibraryKind.subsonic,
    baseUrl: 'https://$id.example.com',
    displayName: id,
  );

  @override
  Future<List<LibrarySong>> similarSongs(
    LibrarySong song, {
    int limit = 30,
  }) async {
    if (failure != null) throw failure!;
    return answers;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

/// A source that can build a station, recording the seeds it was given.
class _StationSource extends LibrarySource implements StationSource {
  _StationSource(this.id);

  @override
  final String id;
  final asked = <List<LibrarySong>>[];

  @override
  SourceConfig get config => SourceConfig(
    id: id,
    kind: LibraryKind.appleMusic,
    baseUrl: 'https://$id.example.com',
    displayName: id,
  );

  @override
  Future<LibrarySong> createStation(List<LibrarySong> seeds) async {
    asked.add(seeds);
    return LibrarySong(
      sourceId: id,
      id: 'ra.$id',
      title: 'Station',
      duration: Duration.zero,
      isRadio: true,
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

LibrarySong _song(String id, {String title = 'Track', String sourceId = 'a'}) =>
    LibrarySong(
      sourceId: sourceId,
      id: id,
      title: title,
      duration: const Duration(seconds: 200),
    );

void main() {
  test('the seed is never in its own similar list', () async {
    final seed = _song('seed', title: 'Seed');
    final aggregator = LibraryAggregator([
      _SimilarSource('a', [
        _song('x', title: 'Neighbour X'),
        _song('y', title: 'Neighbour Y'),
      ]),
    ]);

    final songs = await aggregator.similarSongs(seed, limit: 10);

    expect(songs.map((song) => song.id), isNot(contains('seed')));
    expect(songs.map((song) => song.id), ['x', 'y']);
  });

  test('one source that cannot answer does not cost the others', () async {
    final aggregator = LibraryAggregator([
      _SimilarSource('dead', const [], failure: Exception('boom')),
      _SimilarSource('a', [_song('x', title: 'Neighbour X')]),
      _SimilarSource('b', [_song('y', title: 'Neighbour Y')]),
    ]);

    final songs = await aggregator.similarSongs(_song('seed'));

    expect(songs.map((song) => song.id), containsAll(['x', 'y']));
  });

  test('every source failing is an error, not an empty answer', () async {
    final aggregator = LibraryAggregator([
      _SimilarSource('a', const [], failure: Exception('boom')),
    ]);

    await expectLater(
      aggregator.similarSongs(_song('seed')),
      throwsA(isA<Exception>()),
    );
  });

  test('a library with no similar source answers nothing, quietly', () async {
    final aggregator = LibraryAggregator([_SimilarSource('a', const [])]);

    // A source that answers nothing is not a failure: the aggregator merges
    // the empty answer the same way it merges a list.
    final songs = await aggregator.similarSongs(_song('seed'));
    expect(songs, isEmpty);
  });

  test('a station is built by the library that served its seeds', () async {
    final apple = _StationSource('apple');
    final other = _StationSource('other');
    final aggregator = LibraryAggregator([apple, other]);

    final station = await aggregator.createStation([
      _song('a1', sourceId: 'apple'),
      _song('o1', sourceId: 'other'),
      _song('a2', sourceId: 'apple'),
    ]);

    expect(station?.sourceId, 'apple');
    expect(station?.isRadio, isTrue);
    // Mixed sources do not become one station: the seeds that belong to the
    // first library's run are the ones it is asked about.
    expect(apple.asked.single.map((song) => song.id), ['a1', 'a2']);
    expect(other.asked, isEmpty);
  });

  test('a library without station capability answers null', () async {
    final aggregator = LibraryAggregator([_SimilarSource('a', const [])]);

    expect(await aggregator.createStation([_song('seed')]), isNull);
  });
}
