import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:groovy_box/core/app.dart';
import 'package:groovy_box/library/models.dart';
import 'package:groovy_box/library/providers.dart';
import 'package:groovy_box/library/source.dart';
import 'package:groovy_box/player/player.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:media_kit/media_kit.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakePlayerStream extends Fake implements PlayerStream {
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

/// A media-kit deck with no libmpv behind it.
class _FakePlayer extends Fake implements Player {
  final controllers = _FakePlayerStream();
  final opened = <String>[];
  final volumeLevels = <double>[];
  bool? openedWithPlay;
  bool played = false;
  bool paused = false;
  bool stopped = false;
  double volume = 100;
  Duration position = Duration.zero;
  Duration duration = Duration.zero;

  @override
  PlayerStream get stream => controllers;

  @override
  PlayerState get state => PlayerState(
    playing: played,
    position: position,
    duration: duration,
    volume: volume,
  );

  @override
  Future<void> open(Playable playable, {bool? play = true}) async {
    opened.add(playable is Media ? playable.uri.toString() : '$playable');
    openedWithPlay = play;
  }

  @override
  Future<void> play() async {
    played = true;
    paused = false;
  }

  @override
  Future<void> pause() async {
    played = false;
    paused = true;
  }

  @override
  Future<void> stop() async {
    stopped = true;
    played = false;
  }

  @override
  Future<void> seek(Duration position) async {
    this.position = position;
  }

  @override
  Future<void> setVolume(double volume) async {
    this.volume = volume;
    volumeLevels.add(volume);
  }

  @override
  Future<void> setPlaylistMode(PlaylistMode mode) async {}

  @override
  Future<void> dispose() async {}
}

class _Source extends Fake implements LibrarySource {
  @override
  String get id => 'a';

  @override
  LibraryKind get kind => LibraryKind.subsonic;

  @override
  String get displayName => 'Home';

  @override
  SourceConfig get config => SourceConfig(
    id: id,
    kind: kind,
    baseUrl: 'https://music.example.com',
    displayName: displayName,
  );

  @override
  Uri streamUri(LibrarySong song) =>
      Uri.parse('https://music.example.com/${song.id}');

  @override
  Map<String, String> streamHeaders(LibrarySong song) => const {};

  @override
  Uri? artworkUri(String? artId, {int size = 600}) => null;
}

const _first = LibrarySong(
  sourceId: 'a',
  id: '1',
  title: 'First',
  duration: Duration(seconds: 200),
);

const _second = LibrarySong(
  sourceId: 'a',
  id: '2',
  title: 'Second',
  duration: Duration(seconds: 180),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a crossfade starts the next deck before the old one ends', () async {
    SharedPreferences.setMockInitialValues({
      'app_seamless_playback': false,
      'app_crossfade_seconds': 0.5,
    });
    final prefs = await SharedPreferences.getInstance();
    final active = _FakePlayer();
    final spare = _FakePlayer();

    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        libraryDatabaseProvider.overrideWithValue(null),
        librarySourcesProvider.overrideWithValue([_Source()]),
        playbackProvider.overrideWith(() => Playback(active, () => spare)),
      ],
    );
    addTearDown(container.dispose);

    final playback = container.read(playbackProvider.notifier);
    await playback.playQueue([_first, _second]);
    active.controllers.playingController.add(true);
    await pumpEventQueue();
    active.controllers.durationController.add(const Duration(seconds: 200));
    await pumpEventQueue();
    active.controllers.positionController.add(const Duration(seconds: 199));
    await pumpEventQueue();
    // The first tick loaded the next deck; the second is inside the half
    // second the tracks are meant to overlap.
    active.controllers.positionController.add(
      const Duration(milliseconds: 199700),
    );
    await pumpEventQueue();

    expect(spare.played, isTrue);
    expect(container.read(playbackProvider).currentIndex, 0);

    await Future<void>.delayed(const Duration(milliseconds: 650));
    await pumpEventQueue();
    final state = container.read(playbackProvider);
    expect(state.currentIndex, 1);
    expect(active.stopped, isTrue);
    expect(spare.opened, ['https://music.example.com/2']);
  });

  test('seamless playback starts the preloaded deck without a gap', () async {
    SharedPreferences.setMockInitialValues({
      'app_seamless_playback': true,
      'app_crossfade_seconds': 0.0,
    });
    final prefs = await SharedPreferences.getInstance();
    final active = _FakePlayer();
    final spare = _FakePlayer();

    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        libraryDatabaseProvider.overrideWithValue(null),
        librarySourcesProvider.overrideWithValue([_Source()]),
        playbackProvider.overrideWith(() => Playback(active, () => spare)),
      ],
    );
    addTearDown(container.dispose);

    final playback = container.read(playbackProvider.notifier);
    await playback.playQueue([_first, _second]);

    // The audible deck opened only the first track.
    expect(active.opened, ['https://music.example.com/1']);
    expect(spare.opened, isEmpty);

    active.controllers.playingController.add(true);
    await pumpEventQueue();
    active.controllers.durationController.add(const Duration(seconds: 200));
    await pumpEventQueue();
    // Five seconds from the end is inside the preload window.
    active.controllers.positionController.add(const Duration(seconds: 195));
    await pumpEventQueue();

    // The next track was loaded into the silent deck, paused.
    expect(spare.opened, ['https://music.example.com/2']);
    expect(spare.openedWithPlay, isFalse);
    expect(active.stopped, isFalse);

    active.controllers.completedController.add(true);
    await pumpEventQueue();
    await pumpEventQueue();

    final state = container.read(playbackProvider);
    expect(state.currentIndex, 1);
    expect(state.playing, isTrue);
    // The hand-over reused the already loaded stream and retired the old deck.
    expect(spare.played, isTrue);
    expect(active.stopped, isTrue);
    expect(spare.opened, ['https://music.example.com/2']);
  });

  test('with both controls off, a fixed pause is kept between tracks', () async {
    SharedPreferences.setMockInitialValues({
      'app_seamless_playback': false,
      'app_crossfade_seconds': 0.0,
    });
    final prefs = await SharedPreferences.getInstance();
    final active = _FakePlayer();
    final spare = _FakePlayer();

    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        libraryDatabaseProvider.overrideWithValue(null),
        librarySourcesProvider.overrideWithValue([_Source()]),
        playbackProvider.overrideWith(() => Playback(active, () => spare)),
      ],
    );
    addTearDown(container.dispose);

    final playback = container.read(playbackProvider.notifier);
    await playback.playQueue([_first, _second]);
    active.controllers.playingController.add(true);
    await pumpEventQueue();
    active.controllers.durationController.add(const Duration(seconds: 200));
    await pumpEventQueue();
    active.controllers.positionController.add(const Duration(seconds: 195));
    await pumpEventQueue();
    expect(spare.opened, ['https://music.example.com/2']);

    active.controllers.completedController.add(true);
    await pumpEventQueue();
    await pumpEventQueue();

    // The track is over, but the next one has not started: the gap the user
    // asked for by turning the run-together behaviour off.
    final midGap = container.read(playbackProvider);
    expect(midGap.currentIndex, 0);
    expect(midGap.playing, isFalse);

    await Future<void>.delayed(const Duration(milliseconds: 1100));
    await pumpEventQueue();

    // The preloaded deck took over after the pause, not instead of it.
    final state = container.read(playbackProvider);
    expect(state.currentIndex, 1);
    expect(state.playing, isTrue);
    expect(spare.played, isTrue);
    expect(active.stopped, isTrue);
    expect(spare.opened, ['https://music.example.com/2']);
  });

  test('pausing during the between-tracks gap stops the queue there', () async {
    SharedPreferences.setMockInitialValues({
      'app_seamless_playback': false,
      'app_crossfade_seconds': 0.0,
    });
    final prefs = await SharedPreferences.getInstance();
    final active = _FakePlayer();
    final spare = _FakePlayer();

    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        libraryDatabaseProvider.overrideWithValue(null),
        librarySourcesProvider.overrideWithValue([_Source()]),
        playbackProvider.overrideWith(() => Playback(active, () => spare)),
      ],
    );
    addTearDown(container.dispose);

    final playback = container.read(playbackProvider.notifier);
    await playback.playQueue([_first, _second]);
    active.controllers.playingController.add(true);
    await pumpEventQueue();
    active.controllers.durationController.add(const Duration(seconds: 200));
    await pumpEventQueue();
    active.controllers.positionController.add(const Duration(seconds: 195));
    await pumpEventQueue();

    active.controllers.completedController.add(true);
    await pumpEventQueue();
    await pumpEventQueue();

    // The user asked for silence inside the gap: the hand-over is retired and
    // the queue stays where it is.
    await playback.pause();
    await Future<void>.delayed(const Duration(milliseconds: 1100));
    await pumpEventQueue();

    final state = container.read(playbackProvider);
    expect(state.currentIndex, 0);
    expect(state.playing, isFalse);
    expect(spare.played, isFalse);
    expect(spare.opened, ['https://music.example.com/2']);
  });
}
