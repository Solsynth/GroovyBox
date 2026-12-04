import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:groovy_box/core/app.dart';
import 'package:groovy_box/library/models.dart';
import 'package:groovy_box/library/providers.dart';
import 'package:groovy_box/library/source.dart';
import 'package:groovy_box/player/player.dart';
import 'package:groovy_box/player/sleep_timer.dart';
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
  bool played = false;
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
  }

  @override
  Future<void> play() async {
    played = true;
  }

  @override
  Future<void> pause() async {
    played = false;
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
  Uri streamUri(LibrarySong song) =>
      Uri.parse('https://music.example.com/${song.id}');

  @override
  Map<String, String> streamHeaders(LibrarySong song) => const {};

  @override
  Uri? artworkUri(String? artId, {int size = 600}) => null;
}

const _song = LibrarySong(
  sourceId: 'a',
  id: '1',
  title: 'First',
  duration: Duration(seconds: 200),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const timeout = Timeout(Duration(seconds: 30));

  Future<(ProviderContainer, _FakePlayer)> pumpApp() async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final active = _FakePlayer();
    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        libraryDatabaseProvider.overrideWithValue(null),
        librarySourcesProvider.overrideWithValue([_Source()]),
        playbackProvider.overrideWith(() => Playback(active)),
      ],
    );
    addTearDown(container.dispose);
    return (container, active);
  }

  test(
    'the sleep timer fades the last stretch and pauses',
    () async {
      final (container, active) = await pumpApp();
      final playback = container.read(playbackProvider.notifier);
      await playback.playQueue([_song]);
      active.controllers.playingController.add(true);
      await pumpEventQueue();

      final sleep = container.read(sleepTimerProvider.notifier);
      var now = DateTime.now();

      // The countdown runs in a fake zone: ticks fire when the zone is told
      // time passed, and the clock override answers the same story, so a
      // minute of listening takes none. Everything that awaits happens in
      // the real zone above; inside the zone the callback stays synchronous,
      // because microtasks scheduled there only move when the zone flushes
      // them — which is what elapse does between ticks.
      fakeAsync((async) {
        sleep.clock = () => now;
        unawaited(sleep.start(1)); // One minute.

        // Forty seconds in, nothing has touched the level: the fade has not
        // begun.
        now = now.add(const Duration(seconds: 40));
        async.elapse(const Duration(seconds: 40));
        expect(
          container.read(sleepTimerProvider)!.remaining,
          const Duration(seconds: 20),
        );
        expect(active.volume, 100);

        // Fifty seconds in, the level is halfway through the fade.
        now = now.add(const Duration(seconds: 10));
        async.elapse(const Duration(seconds: 10));
        expect(active.volume, closeTo(50, 0.5));

        // Past the end: paused, and the master level handed back untouched.
        now = now.add(const Duration(seconds: 15));
        async.elapse(const Duration(seconds: 15));
        expect(container.read(sleepTimerProvider), isNull);
        expect(active.played, isFalse);
        expect(active.volumeLevels.last, 100);
      });
    },
    timeout: timeout,
  );

  test(
    'cancelling mid-fade gives the level back and keeps playing',
    () async {
      final (container, active) = await pumpApp();
      final playback = container.read(playbackProvider.notifier);
      await playback.playQueue([_song]);
      active.controllers.playingController.add(true);
      await pumpEventQueue();

      final sleep = container.read(sleepTimerProvider.notifier);
      var now = DateTime.now();

      fakeAsync((async) {
        sleep.clock = () => now;
        unawaited(sleep.start(1));

        now = now.add(const Duration(seconds: 50));
        async.elapse(const Duration(seconds: 50));
        expect(active.volume, lessThan(100));

        unawaited(sleep.cancel());
        async.flushMicrotasks();
        expect(container.read(sleepTimerProvider), isNull);
        expect(active.volume, 100);
        expect(container.read(playbackProvider).playing, isTrue);
      });
    },
    timeout: timeout,
  );
}
