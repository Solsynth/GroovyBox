import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:groovy_box/core/app.dart';
import 'package:groovy_box/core/theme.dart';
import 'package:groovy_box/library/lyrics.dart';
import 'package:groovy_box/library/models.dart';
import 'package:groovy_box/library/providers.dart';
import 'package:groovy_box/library/source.dart';
import 'package:groovy_box/player/player.dart';
import 'package:groovy_box/screens/player_screen.dart';
import 'package:groovy_box/widgets/volume_button.dart';
import 'package:groovy_box/widgets/volume_hud.dart';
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
  Uri streamUri(LibrarySong song) => Uri.parse('https://x/${song.id}');

  @override
  Future<Lyrics> lyrics(LibrarySong song) async => Lyrics.empty;

  @override
  Uri? artworkUri(String? artId, {int size = 600}) => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

/// Records the level it is handed, so the controls can be exercised without a
/// media-kit player behind them.
class _Playback extends Playback {
  final volumes = <double>[];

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
    position: Duration(seconds: 10),
    volume: 50,
  );

  @override
  Future<void> setVolume(double volume) async {
    volumes.add(volume);
    state = state.copyWith(volume: volume);
  }

  @override
  Future<void> togglePlayPause() async {}

  @override
  Future<void> seek(Duration position) async {}

  @override
  Future<void> previous() async {}

  @override
  Future<void> next() async {}

  /// A MusicKit-style track: the platform owns the output level.
  void lockVolume() => state = state.copyWith(volumeIsSystemControlled: true);
}

late _Playback _playback;

Future<void> _pump(
  WidgetTester tester, {
  Size size = const Size(1000, 800),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        librarySourcesProvider.overrideWithValue([_Source()]),
        libraryDatabaseProvider.overrideWithValue(null),
        playbackProvider.overrideWith(() {
          _playback = _Playback();
          return _playback;
        }),
      ],
      child: MaterialApp(
        theme: createAppThemeSet().light,
        home: const Stack(
          children: [
            Positioned.fill(child: PlayerScreen()),
            GlobalVolumeHud(),
          ],
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

/// The volume panel's own slider, told apart from the page's seek bar by its
/// range: the level is out of a hundred, the track out of its own length.
final _volumeSlider = find.byWidgetPredicate(
  (widget) => widget is Slider && widget.max == 100,
);

void main() {
  testWidgets('the button is a control at rest, and the slider is away', (
    tester,
  ) async {
    await _pump(tester);

    expect(find.byType(VolumeButton), findsOneWidget);
    expect(find.byTooltip('Volume'), findsOneWidget);
    // Nothing of the panel is mounted until it is asked for: an idle slider
    // would be a second volume handle on a page that only shows one.
    expect(_volumeSlider, findsNothing);
  });

  testWidgets('hovering raises a slider, and leaving puts it away', (
    tester,
  ) async {
    await _pump(tester);

    final button = find.byType(VolumeButton);
    final pointer = TestPointer(1, PointerDeviceKind.mouse);
    final center = tester.getCenter(button);
    await tester.sendEventToBinding(pointer.hover(center));
    await tester.pumpAndSettle();
    expect(_volumeSlider, findsOneWidget);

    // Moving off the button and the panel closes it, after the grace period
    // that lets a hand cross from one to the other.
    await tester.sendEventToBinding(pointer.hover(Offset.zero));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(_volumeSlider, findsNothing);
  });

  testWidgets('a touch tap pins the panel open', (tester) async {
    await _pump(tester);

    await tester.tap(find.byType(VolumeButton));
    await tester.pumpAndSettle();
    expect(_volumeSlider, findsOneWidget);

    // A second tap puts it away rather than pinning it twice.
    await tester.tap(find.byType(VolumeButton));
    await tester.pumpAndSettle();
    expect(_volumeSlider, findsNothing);
  });

  testWidgets('the fader stays mounted while it fades out', (tester) async {
    await _pump(tester);

    await tester.tap(find.byType(VolumeButton));
    await tester.pumpAndSettle();
    expect(_volumeSlider, findsOneWidget);

    await tester.tap(find.byType(VolumeButton));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    // Mid-fall the panel is still there, shrinking back into the button;
    // only the end of the reverse removes it from the overlay.
    expect(_volumeSlider, findsOneWidget);

    await tester.pumpAndSettle();
    expect(_volumeSlider, findsNothing);
  });

  testWidgets('the wheel over the button steps the level by five', (
    tester,
  ) async {
    await _pump(tester);

    final center = tester.getCenter(find.byType(VolumeButton));
    final pointer = TestPointer(1, PointerDeviceKind.mouse);
    await tester.sendEventToBinding(pointer.hover(center));
    await tester.pump();

    await tester.sendEventToBinding(pointer.scroll(const Offset(0, -120)));
    await tester.pump();
    // A notch upward is louder, and the event is claimed rather than also
    // scrolling the page behind the control.
    expect(_playback.volumes.last, 55);

    await tester.sendEventToBinding(pointer.scroll(const Offset(0, 120)));
    await tester.pump();
    expect(_playback.volumes.last, 50);
  });

  testWidgets('the fader is vertical: up is louder', (tester) async {
    await _pump(tester);

    await tester.tap(find.byType(VolumeButton));
    await tester.pumpAndSettle();
    final slider = _volumeSlider;
    expect(slider, findsOneWidget);

    // Taller than it is wide: the rail runs up the panel rather than across
    // the page like the seek bar it sits over.
    final box = tester.getRect(slider);
    expect(box.height, greaterThan(box.width));

    final gesture = await tester.startGesture(
      Offset(box.center.dx, box.top + box.height * 0.75),
    );
    await gesture.moveTo(Offset(box.center.dx, box.top + box.height * 0.15));
    await gesture.up();
    await tester.pumpAndSettle();

    expect(_playback.volumes, isNotEmpty);
    expect(_playback.volumes.last, greaterThan(60));
  });

  testWidgets('a platform-played track hides the button', (tester) async {
    await _pump(tester);
    _playback.lockVolume();
    await tester.pumpAndSettle();

    // MusicKit has no volume API: the control leaves the row rather than
    // sitting there greyed out beside the transport.
    expect(
      find.descendant(
        of: find.byType(VolumeButton),
        matching: find.byType(IconButton),
      ),
      findsNothing,
    );
    expect(find.byTooltip('Volume'), findsNothing);
    expect(
      find.byTooltip('The system player owns the level of this track'),
      findsNothing,
    );
    expect(tester.getSize(find.byType(VolumeButton)), Size.zero);

    // There is no button left to hover, so no fader can be raised.
    final pointer = TestPointer(1, PointerDeviceKind.mouse);
    await tester.sendEventToBinding(
      pointer.hover(tester.getCenter(find.byType(VolumeButton))),
    );
    await tester.pumpAndSettle();
    expect(_volumeSlider, findsNothing);

    // The arrow keys are the same handle: they must not move it either.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pump();
    expect(_playback.volumes, isEmpty);
    expect(find.text('55%'), findsNothing);
  });

  testWidgets('arrow keys raise the level pill and move the level', (
    tester,
  ) async {
    await _pump(tester);

    expect(find.text('50%'), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pump();
    expect(_playback.volumes.last, 55);
    expect(find.text('55%'), findsOneWidget);
  });
}
