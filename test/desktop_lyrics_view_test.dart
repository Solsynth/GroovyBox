import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:groovy_box/core/app.dart';
import 'package:groovy_box/core/theme.dart';
import 'package:groovy_box/desktop/lyrics/desktop_lyrics_app.dart';
import 'package:groovy_box/desktop/lyrics/settings.dart';
import 'package:groovy_box/library/lyrics.dart';
import 'package:groovy_box/library/models.dart';
import 'package:groovy_box/library/providers.dart';
import 'package:groovy_box/library/source.dart';
import 'package:groovy_box/player/player.dart';
import 'package:groovy_box/widgets/lyric_widgets.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Source extends LibrarySource {
  _Source(this._lyrics);

  final Lyrics _lyrics;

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
  Future<Lyrics> lyrics(LibrarySong song) async => _lyrics;

  @override
  Uri streamUri(LibrarySong song) => Uri.parse('https://x/${song.id}');

  @override
  Uri? artworkUri(String? artId, {int size = 600}) => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _RecordingPlayback extends Playback {
  _RecordingPlayback(this.initial);

  final PlaybackState initial;
  final commands = <String>[];

  @override
  PlaybackState build() => initial;

  @override
  Future<void> next() async => commands.add('next');

  @override
  Future<void> previous() async => commands.add('previous');

  @override
  Future<void> togglePlayPause() async => commands.add('toggle');
}

const _song = LibrarySong(
  sourceId: 'a',
  id: 's1',
  title: 'Sunset Overdrive',
  artist: 'The Paper Kites',
  duration: Duration(seconds: 240),
);

const _syncedLyrics = Lyrics(
  synced: true,
  lines: [
    LyricLine(
      Duration(seconds: 10),
      'First lyric line',
      translation: 'First translated line',
    ),
    LyricLine(
      Duration(seconds: 18),
      'Second lyric line',
      translation: 'Second translated line',
    ),
  ],
);

Future<_RecordingPlayback> _pump(
  WidgetTester tester, {
  PlaybackState state = const PlaybackState(
    queue: [_song],
    currentIndex: 0,
    position: Duration(seconds: 12),
    duration: Duration(seconds: 240),
  ),
  Lyrics lyrics = _syncedLyrics,
  VoidCallback? onClose,
}) async {
  tester.view.physicalSize = const Size(kDesktopLyricsWidth, kDesktopLyricsHeight);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();

  late _RecordingPlayback playback;
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        librarySourcesProvider.overrideWithValue([_Source(lyrics)]),
        libraryDatabaseProvider.overrideWithValue(null),
        playbackProvider.overrideWith(() {
          playback = _RecordingPlayback(state);
          return playback;
        }),
      ],
      child: MaterialApp(
        theme: createAppThemeSet().dark,
        home: Material(
          type: MaterialType.transparency,
          child: DesktopLyricsView(onClose: onClose),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return playback;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('resting state is transparent and shows current lyric line', (
    tester,
  ) async {
    await _pump(tester);

    expect(find.text('First translated line'), findsOneWidget);

    final sweep = tester.widget<KaraokeSweepText>(
      find.byType(KaraokeSweepText),
    );
    expect(sweep.text, 'First lyric line');
    expect(sweep.isActive, isTrue);
    expect(sweep.progress, closeTo(0.25, 0.01));
    expect(sweep.style.fontFamily, 'Nunito');

    final container = tester.widget<AnimatedContainer>(
      find.byType(AnimatedContainer),
    );
    final decoration = container.decoration as BoxDecoration?;
    expect(decoration?.color, Colors.transparent);

    final opacity = tester.widget<AnimatedOpacity>(
      find.byType(AnimatedOpacity),
    );
    expect(opacity.opacity, 0);
  });

  testWidgets('hover reveals backdrop, track info, progress, and controls', (
    tester,
  ) async {
    var closed = false;
    final playback = await _pump(tester, onClose: () => closed = true);

    final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await gesture.addPointer(location: Offset.zero);
    addTearDown(gesture.removePointer);

    await gesture.moveTo(tester.getCenter(find.byType(DesktopLyricsView)));
    await tester.pumpAndSettle();

    final container = tester.widget<AnimatedContainer>(
      find.byType(AnimatedContainer),
    );
    final decoration = container.decoration as BoxDecoration?;
    expect(decoration?.color, isNot(Colors.transparent));

    final opacity = tester.widget<AnimatedOpacity>(
      find.byType(AnimatedOpacity),
    );
    expect(opacity.opacity, 1);

    expect(find.text('Sunset Overdrive'), findsOneWidget);
    expect(find.text('The Paper Kites'), findsOneWidget);
    expect(find.text('0:12 / 4:00'), findsOneWidget);

    await tester.tap(find.byIcon(Symbols.skip_next_rounded));
    await tester.pump(kDoubleTapTimeout);
    await tester.pumpAndSettle();
    expect(playback.commands, contains('next'));

    await tester.tap(find.byIcon(Symbols.skip_previous_rounded));
    await tester.pump(kDoubleTapTimeout);
    await tester.pumpAndSettle();
    expect(playback.commands, contains('previous'));

    await tester.tap(find.byIcon(Symbols.translate_rounded));
    await tester.pump(kDoubleTapTimeout);
    await tester.pumpAndSettle();
    expect(find.text('First translated line'), findsNothing);

    await tester.tap(find.byIcon(Symbols.close_rounded));
    await tester.pump(kDoubleTapTimeout);
    await tester.pumpAndSettle();
    expect(closed, isTrue);
  });

  testWidgets('applies custom desktop lyrics style from provider', (
    tester,
  ) async {
    await _pump(tester);
    final element = tester.element(find.byType(DesktopLyricsView));
    final container = ProviderScope.containerOf(element);

    await container
        .read(desktopLyricsStyleProvider.notifier)
        .update(
          const DesktopLyricsStyle(
            fontSize: 30,
            font: DesktopLyricsFont.serif,
            weight: DesktopLyricsWeight.regular,
            align: DesktopLyricsAlign.left,
            color: DesktopLyricsColor.sky,
            shadow: DesktopLyricsShadow.none,
          ),
        );
    await tester.pumpAndSettle();

    final sweep = tester.widget<KaraokeSweepText>(
      find.byType(KaraokeSweepText),
    );
    expect(sweep.style.fontSize, 30);
    expect(sweep.style.fontFamily, 'Georgia');
    expect(sweep.style.fontWeight, FontWeight.w400);
    expect(sweep.style.color, DesktopLyricsColor.sky.fixedColor);
    expect(sweep.style.shadows, isEmpty);
    expect(sweep.textAlign, TextAlign.left);
  });

  testWidgets('locking the window hides hover chrome and blocks the hover bar', (
    tester,
  ) async {
    await _pump(tester);
    final element = tester.element(find.byType(DesktopLyricsView));
    final container = ProviderScope.containerOf(element);

    final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await gesture.addPointer(location: Offset.zero);
    addTearDown(gesture.removePointer);
    await gesture.moveTo(tester.getCenter(find.byType(DesktopLyricsView)));
    await tester.pumpAndSettle();

    // The lock lives in the hover bar; tapping it makes the window
    // click-through from the user's point of view too.
    expect(find.byIcon(Symbols.lock_rounded), findsOneWidget);
    expect(
      tester.widget<AnimatedOpacity>(find.byType(AnimatedOpacity)).opacity,
      1,
    );
    await tester.tap(find.byIcon(Symbols.lock_rounded));
    // The drag area's double-tap recogniser holds the tap until its timeout,
    // exactly as the other hover-bar buttons are tested.
    await tester.pump(kDoubleTapTimeout);
    await tester.pumpAndSettle();

    expect(container.read(desktopLyricsLockedProvider), isTrue);
    expect(
      tester.widget<AnimatedOpacity>(find.byType(AnimatedOpacity)).opacity,
      0,
    );

    // Hovering cannot bring the controls back while the window is locked.
    await gesture.moveBy(const Offset(20, 0));
    await tester.pumpAndSettle();
    expect(
      tester.widget<AnimatedOpacity>(find.byType(AnimatedOpacity)).opacity,
      0,
    );

    // Only the main app's settings unlock it again.
    await container.read(desktopLyricsLockedProvider.notifier).set(false);
    await tester.pumpAndSettle();
    expect(container.read(desktopLyricsLockedProvider), isFalse);
  });

  test('lock and placement choices persist in preferences', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final container = ProviderContainer(
      overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
    );
    addTearDown(container.dispose);

    expect(
      container.read(desktopLyricsPlacementProvider),
      DesktopLyricsPlacement.bottom,
    );
    expect(container.read(desktopLyricsLockedProvider), isFalse);

    await container
        .read(desktopLyricsPlacementProvider.notifier)
        .set(DesktopLyricsPlacement.top);
    await container.read(desktopLyricsLockedProvider.notifier).set(true);

    final reloaded = ProviderContainer(
      overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
    );
    addTearDown(reloaded.dispose);
    expect(
      reloaded.read(desktopLyricsPlacementProvider),
      DesktopLyricsPlacement.top,
    );
    expect(reloaded.read(desktopLyricsLockedProvider), isTrue);
  });

  testWidgets('falls back to track title when no synced lyrics are available', (
    tester,
  ) async {
    await _pump(tester, lyrics: Lyrics.empty);

    expect(find.text('Sunset Overdrive'), findsWidgets);
  });

  testWidgets('interlude dots match alignment and update progress', (
    tester,
  ) async {
    final playback = await _pump(
      tester,
      state: const PlaybackState(
        queue: [_song],
        currentIndex: 0,
        position: Duration(seconds: 2),
        duration: Duration(seconds: 240),
      ),
    );

    final dotsAt2s = tester.widget<InterludeDotsItem>(
      find.byType(InterludeDotsItem),
    );
    expect(dotsAt2s.alignment, Alignment.center);
    expect(dotsAt2s.progress, closeTo(0.2, 0.01));
    // Dots carry the same shadow as the lyric text so they stay legible over
    // arbitrary desktop content.
    expect(
      dotsAt2s.shadows,
      const DesktopLyricsStyle().shadow.secondaryBoxShadows,
    );

    playback.state = playback.state.copyWith(position: const Duration(seconds: 7));
    await tester.pumpAndSettle();

    final dotsAt7s = tester.widget<InterludeDotsItem>(
      find.byType(InterludeDotsItem),
    );
    expect(dotsAt7s.progress, closeTo(0.7, 0.01));
  });

  testWidgets('long wrapped lyric with translation does not overflow', (
    tester,
  ) async {
    const longLyrics = Lyrics(
      synced: true,
      lines: [
        LyricLine(
          Duration(seconds: 10),
          'Tik-Tak-Tok巻いて Bring&Bang&Born Tik-Tak-Tok 待って',
          translation: '滴答滴答卷起来 等等我',
        ),
        LyricLine(Duration(seconds: 18), 'Next line'),
      ],
    );

    await _pump(tester, lyrics: longLyrics);
    expect(tester.takeException(), isNull);
  });
}
