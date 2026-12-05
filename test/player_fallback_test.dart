import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:groovy_box/core/app.dart';
import 'package:groovy_box/data/local/library_database.dart';
import 'package:groovy_box/library/lookup.dart';
import 'package:groovy_box/library/models.dart';
import 'package:groovy_box/library/providers.dart';
import 'package:groovy_box/library/source.dart';
import 'package:groovy_box/player/player.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:media_kit/media_kit.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _SilentPlayerStream extends Fake implements PlayerStream {
  final positionController = StreamController<Duration>.broadcast();
  final errorController = StreamController<String>.broadcast();

  @override
  Stream<bool> get playing => const Stream.empty();
  @override
  Stream<bool> get buffering => const Stream.empty();
  @override
  Stream<Duration> get position => positionController.stream;
  @override
  Stream<Duration> get duration => const Stream.empty();
  @override
  Stream<bool> get completed => const Stream.empty();
  @override
  Stream<double> get volume => const Stream.empty();
  @override
  Stream<String> get error => errorController.stream;

  void close() {
    unawaited(positionController.close());
    unawaited(errorController.close());
  }
}

class _FakePlayer extends Fake implements Player {
  /// Every URL this player was asked to open.
  final opened = <String>[];

  /// The HTTP headers each open carried, in the same order.
  final openedHeaders = <Map<String, String>?>[];

  int stopCalls = 0;
  final _stream = _SilentPlayerStream();

  @override
  PlayerStream get stream => _stream;

  @override
  Future<void> open(Playable playable, {bool? play = true}) async {
    final media = playable as Media;
    opened.add(media.uri);
    openedHeaders.add(media.httpHeaders);
  }

  @override
  Future<void> play() async {}
  @override
  Future<void> pause() async {}
  @override
  Future<void> stop() async {
    stopCalls++;
  }
  @override
  Future<void> seek(Duration position) async {}
  @override
  Future<void> setVolume(double volume) async {}
  @override
  Future<void> setPlaylistMode(PlaylistMode mode) async {}
  @override
  Future<void> dispose() async {
    _stream.close();
  }
}

/// A library that mints its URLs, as NetEase's bridge does: the paywall
/// answer is a trial URL handed back with [PreviewOnlyException] instead of a
/// playable one.
class _MintingSource extends LibrarySource implements ResolvedStreamSource {
  _MintingSource(
    this.id, {
    this.preview = false,
    this.catalogue = const [],
    this.headers = const {},
  });

  @override
  final String id;
  final bool preview;

  /// What this library answers when another library searches it.
  final List<LibrarySong> catalogue;

  /// Headers this library's stream server requires, as a plugin's CDN may.
  final Map<String, String> headers;

  @override
  SourceConfig get config => SourceConfig(
    id: id,
    kind: LibraryKind.netease,
    baseUrl: 'https://$id.example.com',
    displayName: id,
  );

  @override
  Future<Uri> resolveStreamUri(LibrarySong song) async {
    if (preview) {
      throw PreviewOnlyException(
        Uri.parse('https://preview.example/${song.id}.aac'),
        'only a preview is available',
        messageKey: 'libraryNeteasePreviewOnly',
      );
    }
    return Uri.parse('https://$id.example.com/${song.id}.mp3');
  }

  @override
  Future<List<LibrarySong>> search(String query, {int limit = 40}) async =>
      catalogue;

  @override
  Uri streamUri(LibrarySong song) =>
      throw StateError('this library mints its URLs');

  /// A minted URL is the one place a provider learns what its CDN wants, so
  /// this answers from what this source was constructed with.
  @override
  Map<String, String> streamHeaders(LibrarySong song) => headers;

  @override
  Uri? artworkUri(String? artId, {int size = 600}) => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

const _wanted = LibrarySong(
  sourceId: 'ne',
  id: '101',
  title: 'Yellow',
  artist: 'Coldplay',
  album: 'Parachutes',
  duration: Duration(milliseconds: 266773),
);

void main() {
  late _FakePlayer player;
  late LibraryDatabase db;

  Future<ProviderContainer> containerFor(
    List<LibrarySource> sources, {
    String? preferred,
  }) async {
    SharedPreferences.setMockInitialValues({
      'app_infinite_playback': false,
      'app_preferred_playback_source': ?preferred,
    });
    final prefs = await SharedPreferences.getInstance();
    db = LibraryDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    player = _FakePlayer();
    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        libraryDatabaseProvider.overrideWithValue(db),
        librarySourcesProvider.overrideWithValue(sources),
        playbackProvider.overrideWith(() => Playback(player)),
      ],
    );
    addTearDown(container.dispose);
    return container;
  }

  test('a paywalled track plays the copy another library has', () async {
    // The neighbour tags its copy differently (a remaster credit, a rounded
    // length), which is what the identity rules exist to see through.
    final neighbour = _MintingSource(
      'jam',
      catalogue: const [
        LibrarySong(
          sourceId: 'jam',
          id: 's-1',
          title: 'Yellow (Remastered)',
          artist: 'Coldplay',
          duration: Duration(milliseconds: 267500),
        ),
      ],
    );
    final container = await containerFor([
      _MintingSource('ne', preview: true),
      neighbour,
    ]);

    await container.read(playbackProvider.notifier).playQueue([_wanted]);

    // The trial URL is never opened: the row's own library said it only has
    // an excerpt, and another library streams the whole recording.
    expect(player.opened, ['https://jam.example.com/s-1.mp3']);
  });

  test('the row follows the copy that actually plays', () async {
    final container = await containerFor([
      _MintingSource('ne', preview: true),
      _MintingSource(
        'jam',
        catalogue: const [
          LibrarySong(
            sourceId: 'jam',
            id: 's-1',
            title: 'Yellow',
            artist: 'Coldplay',
            duration: Duration(milliseconds: 266773),
          ),
        ],
      ),
    ]);

    await container.read(playbackProvider.notifier).playQueue([_wanted]);

    // What sounds is the neighbour's copy, so the dock, lyrics and the next
    // open of this slot must name it rather than the library that refused.
    final row = container.read(playbackProvider).queueRow!;
    expect(row.sourceId, 'jam');
    expect(row.id, 's-1');
    expect(container.read(playbackProvider).position, Duration.zero);
  });

  test('the excerpt is played when nobody has the full track', () async {
    final container = await containerFor([_MintingSource('ne', preview: true)]);

    await container.read(playbackProvider.notifier).playQueue([_wanted]);

    // Silence would be worse than thirty seconds of the right recording; the
    // trial URL is held until every connected library has been asked.
    expect(player.opened, ['https://preview.example/101.aac']);
  });

  test(
    'a neighbour asked for the track answers with its own refusal',
    () async {
      final container = await containerFor([
        _MintingSource('ne', preview: true),
        _MintingSource(
          'jam',
          preview: true,
          catalogue: const [
            LibrarySong(
              sourceId: 'jam',
              id: 's-1',
              title: 'Yellow',
              artist: 'Coldplay',
              duration: Duration(milliseconds: 266773),
            ),
          ],
        ),
      ]);

      await container.read(playbackProvider.notifier).playQueue([_wanted]);

      expect(player.opened, ['https://preview.example/101.aac']);
    },
  );

  test('a row whose library is gone is served from another library', () async {
    // A restored session keeps the row after its library was disconnected:
    // the track is still in the catalog, and a neighbour's search finds it
    // even though this session has never seen that copy.
    final neighbour = _MintingSource(
      'jam',
      catalogue: const [
        LibrarySong(
          sourceId: 'jam',
          id: 's-1',
          title: 'Yellow',
          artist: 'Coldplay',
          duration: Duration(milliseconds: 266773),
        ),
      ],
    );
    final container = await containerFor([neighbour]);

    await container.read(playbackProvider.notifier).playQueue([_wanted]);

    expect(player.opened, ['https://jam.example.com/s-1.mp3']);
  });

  test('a plugin source plays the copy NetEase only previews', () async {
    // The plugin contract is not special: a plugin-backed source is an
    // ordinary `LibrarySource`, so the paywall fallback reaches it the same
    // way it reaches a Subsonic server.
    final plugin = _MintingSource(
      'kugou',
      headers: const {'Referer': 'https://www.kugou.com/'},
      catalogue: const [
        LibrarySong(
          sourceId: 'kugou',
          id: 'hash-1',
          title: 'Yellow',
          artist: 'Coldplay',
          duration: Duration(milliseconds: 266000),
        ),
      ],
    );
    final container = await containerFor([
      _MintingSource('ne', preview: true),
      plugin,
    ]);

    await container.read(playbackProvider.notifier).playQueue([_wanted]);

    expect(player.opened, ['https://kugou.example.com/hash-1.mp3']);
    // The header the plugin asked for reached media_kit: a CDN that gates on
    // a `Referer` refuses a bare `open`.
    expect(player.openedHeaders.single, {'Referer': 'https://www.kugou.com/'});
    // The row names what is actually sounding, so the dock, the lyrics lookup
    // and the next open of this slot follow the plugin.
    final row = container.read(playbackProvider).queueRow!;
    expect(row.sourceId, 'kugou');
    expect(row.id, 'hash-1');
  });

  test('a source with no headers opens bare', () async {
    final container = await containerFor([_MintingSource('ne')]);

    await container.read(playbackProvider.notifier).playQueue([_wanted]);

    expect(player.opened, ['https://ne.example.com/101.mp3']);
    // `null`, not an empty map: libmpv then sends its own defaults.
    expect(player.openedHeaders.single, isNull);
  });

  test('the preferred library plays every track it holds', () async {
    final container = await containerFor([
      _MintingSource('ne'),
      _MintingSource(
        'jam',
        catalogue: const [
          LibrarySong(
            sourceId: 'jam',
            id: 's-1',
            title: 'Yellow',
            artist: 'Coldplay',
            duration: Duration(milliseconds: 266773),
          ),
        ],
      ),
    ], preferred: 'jam');

    await container.read(playbackProvider.notifier).playQueue([_wanted]);

    // The row's own library streams it too, but the preference wins: every
    // track sounds from the library the user picked.
    expect(player.opened, ['https://jam.example.com/s-1.mp3']);
    final row = container.read(playbackProvider).queueRow!;
    expect(row.sourceId, 'jam');
    expect(row.id, 's-1');
  });

  test('a preferred library without the track is not a wall', () async {
    final container = await containerFor([
      _MintingSource('ne'),
      _MintingSource('jam'),
    ], preferred: 'jam');

    await container.read(playbackProvider.notifier).playQueue([_wanted]);

    expect(player.opened, ['https://ne.example.com/101.mp3']);
  });

  test('a differently spelled credit still counts as the same act', () async {
    // Two services spell one band differently; the lengths agree, so this is
    // the recording and not a cover.
    final container = await containerFor([
      _MintingSource('ne'),
      _MintingSource(
        'jam',
        catalogue: const [
          LibrarySong(
            sourceId: 'jam',
            id: 's-1',
            title: 'Yellow',
            artist: 'Cold Play',
            album: 'Parachutes (2011 Reissue)',
            duration: Duration(milliseconds: 267500),
          ),
        ],
      ),
    ], preferred: 'jam');

    await container.read(playbackProvider.notifier).playQueue([_wanted]);

    expect(player.opened, ['https://jam.example.com/s-1.mp3']);
  });

  test('the same act beats a stranger that times the same', () async {
    final container = await containerFor([
      _MintingSource('ne', preview: true),
      _MintingSource(
        'jam',
        catalogue: const [
          LibrarySong(
            sourceId: 'jam',
            id: 'cover',
            title: 'Yellow',
            artist: 'Somebody Else',
            duration: Duration(milliseconds: 266773),
          ),
        ],
      ),
      _MintingSource(
        'tidal',
        catalogue: const [
          LibrarySong(
            sourceId: 'tidal',
            id: 'real',
            title: 'Yellow',
            artist: 'Coldplay',
            duration: Duration(milliseconds: 268000),
          ),
        ],
      ),
    ]);

    await container.read(playbackProvider.notifier).playQueue([_wanted]);

    // The cover is the same length, and would be reached first if only the
    // length decided; the credit is what keeps it from being played.
    expect(player.opened, ['https://tidal.example.com/real.mp3']);
  });

  test('a different act and length is not the recording', () async {
    final container = await containerFor([
      _MintingSource('ne', preview: true),
      _MintingSource(
        'jam',
        catalogue: const [
          LibrarySong(
            sourceId: 'jam',
            id: 'live',
            title: 'Yellow',
            artist: 'Somebody Else',
            duration: Duration(seconds: 310),
          ),
        ],
      ),
    ]);

    await container.read(playbackProvider.notifier).playQueue([_wanted]);

    expect(player.opened, ['https://preview.example/101.aac']);
  });

  test('the preferred copy is found through the catalog first', () async {
    // Once the app has seen a track in the preferred library it is a link
    // there, so a later play needs no search at all.
    final container = await containerFor([
      _MintingSource('ne'),
    ], preferred: 'jam');
    final catalog = container.read(libraryCatalogProvider)!;
    await catalog.adopt(
      const LibrarySong(
        sourceId: 'jam',
        id: 's-1',
        title: 'Yellow (Remastered)',
        artist: 'Coldplay',
        duration: Duration(milliseconds: 266773),
      ),
    );
    final found = await findCopyIn(
      _wanted,
      source: _MintingSource('jam'),
      catalog: catalog,
    );

    // The catalog's row is returned as the preferred library's own copy,
    // which is what playback opens and what the row then names.
    expect(found, isNotNull);
    expect(found!.sourceId, 'jam');
    expect(found.id, 's-1');
  });

  test('playNext slots a track behind the one playing', () async {
    const current = LibrarySong(
      sourceId: 'ne',
      id: 'current',
      title: 'Current',
      duration: Duration(seconds: 100),
    );
    const later = LibrarySong(
      sourceId: 'ne',
      id: 'later',
      title: 'Later',
      duration: Duration(seconds: 100),
    );
    const next = LibrarySong(
      sourceId: 'ne',
      id: 'next',
      title: 'Next',
      duration: Duration(seconds: 100),
    );
    final container = await containerFor([_MintingSource('ne')]);
    final playback = container.read(playbackProvider.notifier);

    await playback.playQueue([current, later]);
    await playback.playNext([next]);

    final state = container.read(playbackProvider);
    expect(state.queue.map((song) => song.id), ['current', 'next', 'later']);
    expect(state.currentIndex, 0);
  });

  test('addToQueue appends after everything already queued', () async {
    const current = LibrarySong(
      sourceId: 'ne',
      id: 'current',
      title: 'Current',
      duration: Duration(seconds: 100),
    );
    const later = LibrarySong(
      sourceId: 'ne',
      id: 'later',
      title: 'Later',
      duration: Duration(seconds: 100),
    );
    final container = await containerFor([_MintingSource('ne')]);
    final playback = container.read(playbackProvider.notifier);

    await playback.playQueue([current, later]);
    await playback.addToQueue(const [
      LibrarySong(
        sourceId: 'ne',
        id: 'last',
        title: 'Last',
        duration: Duration(seconds: 100),
      ),
    ]);

    expect(container.read(playbackProvider).queue.map((song) => song.id), [
      'current',
      'later',
      'last',
    ]);
  });

  test('queueing with nothing playing starts what was queued', () async {
    const next = LibrarySong(
      sourceId: 'ne',
      id: 'next',
      title: 'Next',
      duration: Duration(seconds: 100),
    );
    final container = await containerFor([_MintingSource('ne')]);

    await container.read(playbackProvider.notifier).playNext([next]);

    final state = container.read(playbackProvider);
    expect(state.queue.single.id, 'next');
    expect(state.current?.id, 'next');
  });

  test('fatal media error stops the player and ignores trailing position ticks', () async {
    final container = await containerFor([_MintingSource('ne')]);
    await container.read(playbackProvider.notifier).playQueue([_wanted]);

    player._stream.positionController.add(const Duration(seconds: 5));
    await Future<void>.delayed(Duration.zero);
    expect(container.read(playbackProvider).position, const Duration(seconds: 5));

    final stopsBefore = player.stopCalls;
    player._stream.errorController.add(
      'Failed to open https://ne.example.com/101.mp3.',
    );
    await Future<void>.delayed(Duration.zero);

    expect(container.read(playbackProvider).playbackFailed, isTrue);
    expect(container.read(playbackProvider).playing, isFalse);
    expect(player.stopCalls, stopsBefore + 1);

    // Trailing position ticks after a track fails must not mutate state.
    var emissions = 0;
    container.listen(playbackProvider, (_, _) => emissions++);
    player._stream.positionController.add(const Duration(seconds: 6));
    player._stream.positionController.add(const Duration(seconds: 7));
    await Future<void>.delayed(Duration.zero);

    expect(emissions, 0);
    expect(container.read(playbackProvider).position, const Duration(seconds: 5));
  });

  test('recoverable per-frame decode error does not fail playback', () async {
    final container = await containerFor([_MintingSource('ne')]);
    await container.read(playbackProvider.notifier).playQueue([_wanted]);

    final stopsBefore = player.stopCalls;
    player._stream.errorController.add('Error decoding audio.');
    await Future<void>.delayed(Duration.zero);

    expect(container.read(playbackProvider).playbackFailed, isFalse);
    expect(player.stopCalls, stopsBefore);

    // Playback continues normally after mpv skips the bad packet.
    player._stream.positionController.add(const Duration(seconds: 3));
    await Future<void>.delayed(Duration.zero);
    expect(container.read(playbackProvider).position, const Duration(seconds: 3));
  });
}
