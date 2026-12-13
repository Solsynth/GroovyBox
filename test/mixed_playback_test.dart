import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:groovy_box/core/app.dart';
import 'package:groovy_box/data/local/library_database.dart';
import 'package:groovy_box/library/apple_kit.dart';
import 'package:groovy_box/library/models.dart';
import 'package:groovy_box/library/providers.dart';
import 'package:groovy_box/library/source.dart';
import 'package:groovy_box/player/apple_player.dart';
import 'package:groovy_box/player/player.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:media_kit/media_kit.dart';
import 'package:music_kit/music_kit.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A media-kit deck a test can make speak.
class _ScriptedStream extends Fake implements PlayerStream {
  final playingController = StreamController<bool>.broadcast();
  final bufferingController = StreamController<bool>.broadcast();
  final positionController = StreamController<Duration>.broadcast();
  final durationController = StreamController<Duration>.broadcast();
  final completedController = StreamController<bool>.broadcast();
  final volumeController = StreamController<double>.broadcast();
  final errorController = StreamController<String>.broadcast();

  @override
  Stream<bool> get playing => playingController.stream;
  @override
  Stream<bool> get buffering => bufferingController.stream;
  @override
  Stream<Duration> get position => positionController.stream;
  @override
  Stream<Duration> get duration => durationController.stream;
  @override
  Stream<bool> get completed => completedController.stream;
  @override
  Stream<double> get volume => volumeController.stream;
  @override
  Stream<String> get error => errorController.stream;
}

class _ScriptedPlayer extends Fake implements Player {
  final events = _ScriptedStream();
  final opened = <String>[];
  bool stopped = false;
  double volume = 100;
  Duration position = Duration.zero;
  Duration duration = Duration.zero;

  @override
  PlayerStream get stream => events;

  @override
  PlayerState get state => PlayerState(
    playing: false,
    position: position,
    duration: duration,
    volume: volume,
  );

  @override
  Future<void> open(Playable playable, {bool? play = true}) async {
    opened.add(playable is Media ? playable.uri.toString() : '$playable');
  }

  @override
  Future<void> play() async {}
  @override
  Future<void> pause() async {}
  @override
  Future<void> stop() async => stopped = true;
  @override
  Future<void> seek(Duration position) async => this.position = position;
  @override
  Future<void> setVolume(double volume) async => this.volume = volume;
  @override
  Future<void> setPlaylistMode(PlaylistMode mode) async {}
  @override
  Future<void> dispose() async {}
}

class _PlatformSource extends Fake
    implements LibrarySource, PlatformPlayedSource, SimilarSource {
  @override
  String get id => 'apple-1';

  @override
  SourceConfig get config => SourceConfig(
    id: id,
    kind: LibraryKind.appleMusic,
    baseUrl: '',
    displayName: 'Apple Music',
  );

  @override
  Map<String, dynamic> platformResource(LibrarySong song) => {
    'id': song.id,
    'type': 'songs',
    'attributes': {'name': song.title},
  };

  @override
  String platformItemType(LibrarySong song) => 'songs';
  @override
  Future<String?> platformStorefront() async => 'us';
  @override
  Future<String?> artworkTemplate(LibrarySong song) async => null;
  @override
  Future<LibrarySong?> describe(LibrarySong song) async => null;
  @override
  Uri? artworkUri(String? artId, {int size = 600}) => null;
  @override
  Uri streamUri(LibrarySong song) => throw StateError('no stream URL');

  /// What Apple answers with for "more like this": a genre station the system
  /// player runs itself.
  @override
  Future<List<LibrarySong>> similarSongs(
    LibrarySong song, {
    int limit = 30,
  }) async => const [
    LibrarySong(
      sourceId: 'apple-1',
      id: 'ra.1',
      title: 'Station',
      duration: Duration.zero,
      isRadio: true,
      radioUrl: 'https://music.apple.com/station/ra.1',
      radioPlayParams: {'id': 'ra.1', 'kind': 'radioStation'},
    ),
  ];
}

class _StationAppleSource extends _PlatformSource implements StationSource {
  final seeds = <List<LibrarySong>>[];

  @override
  Future<LibrarySong> createStation(List<LibrarySong> seeds) async {
    this.seeds.add(seeds);
    return const LibrarySong(
      sourceId: 'apple-1',
      id: 'ra.2',
      title: 'Station from the run',
      duration: Duration.zero,
      isRadio: true,
      radioPlayParams: {'id': 'ra.2', 'kind': 'radioStation'},
    );
  }
}

class _StreamSource extends Fake implements LibrarySource {
  _StreamSource({this.holds = const []});

  /// What a search answers; a test lets this library hold a copy of an Apple
  /// row to prove the preloader does not borrow it for the platform player.
  final List<LibrarySong> holds;

  @override
  String get id => 'sub-1';

  @override
  SourceConfig get config => SourceConfig(
    id: id,
    kind: LibraryKind.subsonic,
    baseUrl: 'https://sub.example.com',
    displayName: 'Sub',
  );

  @override
  Future<List<LibrarySong>> search(String query, {int limit = 40}) async =>
      holds;

  @override
  Uri streamUri(LibrarySong song) =>
      Uri.parse('https://sub.example.com/${song.id}.mp3');

  @override
  Map<String, String> streamHeaders(LibrarySong song) => const {};
  @override
  Uri? artworkUri(String? artId, {int size = 600}) => null;
}

class _Kit extends Fake implements MusicKitClient {
  final queues = <List<Map<String, dynamic>>>[];
  final calls = <String>[];
  Duration position = Duration.zero;

  @override
  Future<void> setQueue(
    List<Map<String, dynamic>> items, {
    int startingAt = 0,
    String itemType = 'songs',
  }) async {
    queues.add(items);
    calls.add('queue');
  }

  @override
  Future<void> play() async => calls.add('play');
  @override
  Future<void> pause() async => calls.add('pause');
  @override
  Future<void> stop() async => calls.add('stop');
  @override
  Future<void> clearQueue() async => calls.add('clearQueue');

  @override
  Future<void> seek(Duration target) async {
    position = target;
    calls.add('seek');
  }

  @override
  Future<Duration> playbackTime() async => position;

  @override
  Future<void> configure({
    String? developerToken,
    String? musicUserToken,
    String? authMode,
    String? storefrontId,
  }) async {}

  @override
  Future<String?> fetchLyrics(String songId, {String? storefront}) async =>
      null;

  final indices = StreamController<int>.broadcast();
  @override
  Stream<int> get queueIndex => indices.stream;

  final tracks = StreamController<AppleQueueEntry>.broadcast();
  @override
  Stream<AppleQueueEntry> get currentTrack => tracks.stream;

  final playedQueues = StreamController<AppleQueue>.broadcast();
  @override
  Stream<AppleQueue> get queue => playedQueues.stream;

  final statuses = StreamController<ApplePlayerStatus>.broadcast();
  @override
  Stream<ApplePlayerStatus> get status => statuses.stream;

  @override
  Stream<MusicKitError> get errors => const Stream.empty();
  @override
  Future<void> skipNext() async => calls.add('skipNext');
  @override
  Future<void> skipPrevious() async => calls.add('skipPrevious');
}

const _apple = LibrarySong(
  sourceId: 'apple-1',
  id: 'i.1',
  title: 'Apple Song',
  artist: 'The Artist',
  duration: Duration(minutes: 3),
);

const _apple2 = LibrarySong(
  sourceId: 'apple-1',
  id: 'i.2',
  title: 'Apple Song Two',
  artist: 'The Artist',
  duration: Duration(minutes: 3),
);

const _native = LibrarySong(
  sourceId: 'sub-1',
  id: 's.1',
  title: 'Native Song',
  duration: Duration(minutes: 2),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _Kit kit;
  late _ScriptedPlayer player;
  late _ScriptedPlayer spare;
  late ProviderContainer container;
  late LibraryDatabase db;

  Future<ProviderContainer> boot({
    List<LibrarySong> held = const [],
    bool infinite = false,
    LibrarySource? platform,
  }) async {
    SharedPreferences.setMockInitialValues({
      'app_infinite_playback': infinite,
      'app_seamless_playback': true,
      'app_crossfade_seconds': 0.0,
    });
    final prefs = await SharedPreferences.getInstance();
    db = LibraryDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    kit = _Kit();
    player = _ScriptedPlayer();
    spare = _ScriptedPlayer();
    final created = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        libraryDatabaseProvider.overrideWithValue(db),
        librarySourcesProvider.overrideWithValue([
          platform ?? _PlatformSource(),
          _StreamSource(holds: held),
        ]),
        musicKitClientProvider.overrideWithValue(kit),
        playbackProvider.overrideWith(() => Playback(player, () => spare)),
      ],
    );
    addTearDown(created.dispose);
    addTearDown(kit.indices.close);
    addTearDown(kit.tracks.close);
    addTearDown(kit.playedQueues.close);
    addTearDown(kit.statuses.close);
    addTearDown(player.events.playingController.close);
    addTearDown(player.events.bufferingController.close);
    addTearDown(player.events.positionController.close);
    addTearDown(player.events.durationController.close);
    addTearDown(player.events.completedController.close);
    addTearDown(player.events.volumeController.close);
    addTearDown(player.events.errorController.close);
    addTearDown(spare.events.playingController.close);
    addTearDown(spare.events.bufferingController.close);
    addTearDown(spare.events.positionController.close);
    addTearDown(spare.events.durationController.close);
    addTearDown(spare.events.completedController.close);
    addTearDown(spare.events.volumeController.close);
    addTearDown(spare.events.errorController.close);
    return created;
  }

  test('MusicKit hands back to the native player at the end of its run', () async {
    container = await boot();
    final transport = container.read(playbackProvider.notifier);
    await transport.playQueue([_apple, _native]);
    await pumpEventQueue();

    kit.statuses.add(ApplePlayerStatus.playing);
    await pumpEventQueue();

    // The system stops at the end of the one entry it was given. The polled
    // clock may be a second short of the duration; the stop itself is the
    // only reliable end-of-run word.
    kit.statuses.add(ApplePlayerStatus.stopped);
    await pumpEventQueue();
    await pumpEventQueue();

    final state = container.read(playbackProvider);
    expect(state.currentIndex, 1);
    expect(state.current?.title, 'Native Song');
    expect(player.opened, ['https://sub.example.com/s.1.mp3']);
    expect(kit.calls, contains('stop'), reason: 'MusicKit is retired');
  });

  test('an Apple Music queue that ends goes on with a similar-track run', () async {
    container = await boot(infinite: true);
    final transport = container.read(playbackProvider.notifier);
    await transport.playQueue([_apple]);
    await pumpEventQueue();

    kit.statuses.add(ApplePlayerStatus.playing);
    await pumpEventQueue();
    kit.statuses.add(ApplePlayerStatus.stopped);
    // The run lookup is a library read; give it room to land.
    for (var i = 0; i < 20; i++) {
      await pumpEventQueue();
    }

    final state = container.read(playbackProvider);
    expect(state.queue, hasLength(2));
    expect(state.queueRow?.isRadio, isTrue);
    expect(kit.queues.last.single['id'], 'ra.1');
  });

  test('an Apple run seeds its station from the tracks it followed', () async {
    final apple = _StationAppleSource();
    container = await boot(infinite: true, platform: apple);
    final transport = container.read(playbackProvider.notifier);
    await transport.playQueue([_apple, _apple2]);
    await pumpEventQueue();

    // The system advances to the second entry, then finishes the run.
    kit.indices.add(1);
    await pumpEventQueue();
    kit.statuses.add(ApplePlayerStatus.playing);
    await pumpEventQueue();
    kit.statuses.add(ApplePlayerStatus.stopped);
    for (var i = 0; i < 20; i++) {
      await pumpEventQueue();
    }

    // The station is seeded by the run that led to it, newest first, rather
    // than by the last track alone.
    expect(apple.seeds, hasLength(1));
    expect(apple.seeds.single.map((song) => song.id), ['i.2', 'i.1']);
    expect(container.read(playbackProvider).queueRow?.isRadio, isTrue);
    expect(kit.queues.last.single['id'], 'ra.2');
  });

  test('a paused MusicKit track is not completed by a later stop', () async {
    container = await boot();
    final transport = container.read(playbackProvider.notifier);
    await transport.playQueue([_apple, _native]);
    await pumpEventQueue();

    kit.statuses.add(ApplePlayerStatus.playing);
    await pumpEventQueue();
    kit.statuses.add(ApplePlayerStatus.paused);
    await pumpEventQueue();
    kit.statuses.add(ApplePlayerStatus.stopped);
    await pumpEventQueue();
    await pumpEventQueue();

    final state = container.read(playbackProvider);
    expect(state.currentIndex, 0);
    expect(state.playing, isFalse);
    expect(player.opened, isEmpty);
  });

  test('a MusicKit run that pauses at its end hands back to the native player', () async {
    container = await boot();
    final transport = container.read(playbackProvider.notifier);
    await transport.playQueue([_apple, _native]);
    await pumpEventQueue();

    kit.statuses.add(ApplePlayerStatus.playing);
    await pumpEventQueue();

    // Native MusicKit ends the queue by returning to `.paused` with the
    // playhead on the final frame, not by reporting `.stopped`. Without the
    // final position the transport used to sit there, silently stopped, with
    // the native row never opened.
    kit.position = const Duration(minutes: 3);
    kit.statuses.add(ApplePlayerStatus.paused);
    for (var i = 0; i < 20; i++) {
      await pumpEventQueue();
    }

    final state = container.read(playbackProvider);
    expect(state.currentIndex, 1);
    expect(state.current?.title, 'Native Song');
    expect(player.opened, ['https://sub.example.com/s.1.mp3']);
    expect(kit.calls, contains('stop'), reason: 'MusicKit is retired');
  });

  test('pausing the last MusicKit entry mid-track keeps playback there', () async {
    container = await boot();
    final transport = container.read(playbackProvider.notifier);
    await transport.playQueue([_apple, _native]);
    await pumpEventQueue();

    kit.statuses.add(ApplePlayerStatus.playing);
    await pumpEventQueue();

    // A user pause on the last entry is just a pause: the playhead is nowhere
    // near the end, so the final-position read must not advance the queue.
    kit.position = const Duration(minutes: 1);
    kit.statuses.add(ApplePlayerStatus.paused);
    for (var i = 0; i < 20; i++) {
      await pumpEventQueue();
    }

    final state = container.read(playbackProvider);
    expect(state.currentIndex, 0);
    expect(state.playing, isFalse);
    expect(player.opened, isEmpty);
  });

  testWidgets(
    'a run the app lost track of still hands off to the row after it',
    (tester) async {
      // MusicKit advances through its run on its own, and its notifications
      // can fail to reach the app. The queue index then lags the system: the
      // UI sits on the previous song while the next one is already playing.
      // The playhead is the one thing still reporting — its reset is read as
      // an advance — and the hand-off reads the system's own position, syncs
      // the app to the row that actually finished, and starts the row after
      // the run.
      container = await boot();
      final transport = container.read(playbackProvider.notifier);
      await transport.playQueue([_apple, _apple2, _native]);
      await tester.pump();

      kit.statuses.add(ApplePlayerStatus.playing);
      await tester.pump();
      expect(container.read(playbackProvider).currentIndex, 0);

      // The clock sees the first entry approaching its end…
      kit.position = const Duration(minutes: 2, seconds: 50);
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      // …then the system moves to the second entry without a word to the app:
      // the playhead resets, and the polled clock reads the drop.
      kit.position = Duration.zero;
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      expect(container.read(playbackProvider).currentIndex, 0);

      // The run finishes on the second entry, which MusicKit ends by pausing.
      kit.position = const Duration(minutes: 3);
      kit.statuses.add(ApplePlayerStatus.paused);
      for (var i = 0; i < 20; i++) {
        await tester.pump();
      }

      final state = container.read(playbackProvider);
      expect(state.currentIndex, 2);
      expect(state.current?.title, 'Native Song');
      expect(player.opened, ['https://sub.example.com/s.1.mp3']);
    },
  );

  test(
    'the track the system reports catches the app up with a dropped advance',
    () async {
      container = await boot();
      final transport = container.read(playbackProvider.notifier);
      await transport.playQueue([_apple, _apple2, _native]);
      await pumpEventQueue();

      kit.statuses.add(ApplePlayerStatus.playing);
      await pumpEventQueue();
      // The system names the entry it moved to, even though the index event
      // was lost: the app follows it onto the second row.
      kit.tracks.add(
        const AppleQueueEntry(
          id: 'i.2',
          title: 'Apple Song Two',
          duration: Duration(minutes: 3),
        ),
      );
      await pumpEventQueue();
      expect(container.read(playbackProvider).currentIndex, 1);
      expect(container.read(playbackProvider).current?.title, 'Apple Song Two');

      kit.position = const Duration(minutes: 3);
      kit.statuses.add(ApplePlayerStatus.paused);
      for (var i = 0; i < 20; i++) {
        await pumpEventQueue();
      }

      final state = container.read(playbackProvider);
      expect(state.currentIndex, 2);
      expect(state.current?.title, 'Native Song');
    },
  );

  test(
    'a platform row is never preloaded from another library',
    () async {
      // The neighbour holds the same recording, so the preloader could stream
      // Apple's row from it — replacing MusicKit's playback with the app's own
      // player on the automatic hand-over. A direct open of the row would have
      // handed it to MusicKit, and the hand-over must agree.
      container = await boot(
        held: const [
          LibrarySong(
            sourceId: 'sub-1',
            id: 's.99',
            title: 'Apple Song',
            artist: 'The Artist',
            duration: Duration(minutes: 3),
          ),
        ],
      );
      final transport = container.read(playbackProvider.notifier);
      await transport.playQueue([_native, _apple]);
      await pumpEventQueue();

      player.events.playingController.add(true);
      player.events.durationController.add(const Duration(minutes: 2));
      await pumpEventQueue();
      // Close enough to the end that the next row is preloaded.
      player.events.positionController.add(const Duration(minutes: 1, seconds: 50));
      for (var i = 0; i < 20; i++) {
        await pumpEventQueue();
      }
      player.events.completedController.add(true);
      await pumpEventQueue();
      await pumpEventQueue();

      final state = container.read(playbackProvider);
      expect(state.currentIndex, 1);
      expect(
        kit.queues.map((queue) => queue.single['id']),
        contains('i.1'),
        reason: 'MusicKit took the platform row',
      );
      expect(
        player.opened,
        ['https://sub.example.com/s.1.mp3'],
        reason: 'the neighbour copy never reaches the app player',
      );
      expect(spare.opened, isEmpty, reason: 'no preload was made at all');
    },
  );
}
