import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:groovy_box/core/app.dart';
import 'package:groovy_box/core/theme.dart';
import 'package:groovy_box/library/models.dart';
import 'package:groovy_box/library/providers.dart';
import 'package:groovy_box/library/source.dart';
import 'package:groovy_box/player/player.dart';
import 'package:groovy_box/player/sleep_timer.dart';
import 'package:groovy_box/screens/player_screen.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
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

  Future<ProviderContainer> pumpPlayer(WidgetTester tester) async {
    tester.view.physicalSize = const Size(430, 932);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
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
    await container.read(playbackProvider.notifier).playQueue([_song]);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: createAppThemeSet().light,
          home: const PlayerScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return container;
  }

  testWidgets(
    'active sleep timer shows a bottom-edge floating dock; tap twice cancels',
    (tester) async {
      final container = await pumpPlayer(tester);

      expect(find.byKey(const ValueKey('sleep-timer-dock')), findsNothing);

      await container.read(sleepTimerProvider.notifier).start(15);
      await tester.pumpAndSettle();

      final dockFinder = find.byKey(const ValueKey('sleep-timer-dock'));
      expect(dockFinder, findsOneWidget);
      expect(find.text('15:00'), findsOneWidget);

      // Seated near the bottom screen edge (well below the volume HUD at 144).
      final dockRect = tester.getRect(dockFinder);
      expect(932 - dockRect.bottom, lessThan(40));

      // First tap arms cancellation without cancelling.
      await tester.tap(find.text('15:00'));
      await tester.pump();
      expect(container.read(sleepTimerProvider), isNotNull);
      expect(find.text('Tap again to cancel'), findsOneWidget);

      // Letting the confirmation window expire returns to the countdown.
      await tester.pump(const Duration(seconds: 3));
      await tester.pump();
      expect(container.read(sleepTimerProvider), isNotNull);
      expect(find.text('Tap again to cancel'), findsNothing);

      // Tapping twice cancels the sleep timer and hides the dock.
      await tester.tap(dockFinder);
      await tester.pump();
      expect(find.text('Tap again to cancel'), findsOneWidget);
      await tester.tap(find.text('Tap again to cancel'));
      await tester.pumpAndSettle();

      expect(container.read(sleepTimerProvider), isNull);
      expect(dockFinder, findsNothing);
    },
    timeout: timeout,
  );

  testWidgets(
    'sleep timer sheet allows setting a custom duration',
    (tester) async {
      final container = await pumpPlayer(tester);

      await tester.tap(find.byTooltip('More'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sleep timer'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Custom'));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextFormField), '25');
      await tester.pump();
      await tester.tap(find.text('Set'));
      await tester.pumpAndSettle();

      final timer = container.read(sleepTimerProvider);
      expect(timer, isNotNull);
      expect(timer!.minutes, 25);
      expect(find.byKey(const ValueKey('sleep-timer-dock')), findsOneWidget);

      // Clean up the periodic ticker before exiting the test.
      await container.read(sleepTimerProvider.notifier).cancel();
      await tester.pumpAndSettle();
    },
    timeout: timeout,
  );
}
