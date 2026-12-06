import 'package:auto_route/auto_route.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:groovy_box/core/app.dart';
import 'package:groovy_box/core/router.dart';
import 'package:groovy_box/core/router.gr.dart';
import 'package:groovy_box/core/theme.dart';
import 'package:groovy_box/library/lyrics.dart';
import 'package:groovy_box/library/models.dart';
import 'package:groovy_box/library/providers.dart';
import 'package:groovy_box/library/source.dart';
import 'package:groovy_box/player/player.dart';
import 'package:groovy_box/screens/player_screen.dart';
import 'package:groovy_box/shell/dock_morph.dart';
import 'package:groovy_box/widgets/now_playing_dock.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Source extends LibrarySource {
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
  Future<Lyrics> lyrics(LibrarySong song) async => Lyrics.empty;

  @override
  Uri streamUri(LibrarySong song) => Uri.parse('https://x/${song.id}');

  @override
  Uri? artworkUri(String? artId, {int size = 600}) => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _Playback extends Playback {
  @override
  PlaybackState build() => const PlaybackState(
    queue: [
      LibrarySong(
        sourceId: 'a',
        id: 's1',
        title: 'Sunset Overdrive',
        artist: 'The Paper Kites',
        duration: Duration(seconds: 254),
      ),
    ],
    currentIndex: 0,
    duration: Duration(seconds: 254),
    position: Duration(seconds: 97),
  );
}

/// A phone-sized window with the player open, as if it grew out of the dock.
///
/// The route is the real [PlayerPageRoute], not a test-only stand-in: the
/// swipe drives that route's transition clock, so a plain `MaterialPageRoute`
/// would test the gesture against a page that cannot be scrubbed.
Future<void> _pumpPlayer(WidgetTester tester) async {
  // Android is a phone without the wide window's keyboard path and keeps the
  // shell on Material routes, which is what this app does on that platform.
  debugDefaultTargetPlatformOverride = TargetPlatform.android;
  addTearDown(() {
    DockMorphOrigin.clear();
    DockMorphOrigin.endScrub();
  });
  tester.view.physicalSize = const Size(430, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final router = AppRouter();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        librarySourcesProvider.overrideWithValue([_Source()]),
        playbackProvider.overrideWith(_Playback.new),
      ],
      child: MaterialApp.router(
        theme: createAppThemeSet().light,
        routerConfig: router.config(),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));

  final context = tester.element(find.byType(NowPlayingDock));
  context.router.push(const PlayerRoute());
  await tester.pumpAndSettle();
  expect(find.byType(PlayerScreen), findsOneWidget);
}

void main() {
  testWidgets('a downward swipe leaves the player on a phone', (tester) async {
    await _pumpPlayer(tester);

    // Down the middle of the cover: no control, list or pane owns this
    // gesture, so the page itself is what the finger pulls. Slow enough that
    // the distance, not the release speed, is what decides to leave.
    await tester.timedDragFrom(
      const Offset(215, 220),
      const Offset(0, 300),
      const Duration(seconds: 1),
    );
    await tester.pumpAndSettle();
    debugDefaultTargetPlatformOverride = null;

    expect(find.byType(PlayerScreen), findsNothing);
    expect(DockMorphOrigin.scrubbing, isFalse);
  });

  testWidgets('a quick flick leaves even without the distance', (tester) async {
    await _pumpPlayer(tester);

    // Too short to reach the distance threshold, but fast enough that the
    // release reads as a decision rather than a brush.
    await tester.flingFrom(const Offset(215, 220), const Offset(0, 80), 1200);
    await tester.pumpAndSettle();
    debugDefaultTargetPlatformOverride = null;

    expect(find.byType(PlayerScreen), findsNothing);
  });

  testWidgets('a short slow pull settles back instead of leaving', (
    tester,
  ) async {
    await _pumpPlayer(tester);

    await tester.timedDragFrom(
      const Offset(215, 220),
      const Offset(0, 80),
      const Duration(seconds: 1),
    );
    await tester.pumpAndSettle();
    debugDefaultTargetPlatformOverride = null;

    expect(find.byType(PlayerScreen), findsOneWidget);
    expect(DockMorphOrigin.scrubbing, isFalse);
  });
}
