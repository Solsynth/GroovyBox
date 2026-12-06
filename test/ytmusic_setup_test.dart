import 'package:easy_localization/easy_localization.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:groovy_box/core/app.dart';
import 'package:groovy_box/core/theme.dart';
import 'package:groovy_box/library/providers.dart';
import 'package:groovy_box/library/source.dart';
import 'package:groovy_box/player/player.dart';
import 'package:groovy_box/screens/setup.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _pickKind(WidgetTester tester, LibraryKind kind) async {
  await tester.tap(find.byType(DropdownButtonFormField<SetupOption>));
  await tester.pumpAndSettle();
  await tester.tap(find.text(kind.label).last);
  await tester.pumpAndSettle();
}

class _IdlePlayback extends Playback {
  @override
  PlaybackState build() => const PlaybackState();
}

Future<void> _pump(WidgetTester tester) async {
  tester.view.physicalSize = const Size(900, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        librarySourcesProvider.overrideWithValue(const []),
        playbackProvider.overrideWith(_IdlePlayback.new),
      ],
      child: MaterialApp(
        theme: createAppThemeSet().light,
        home: const SetupScreen(),
      ),
    ),
  );
  await tester.pump();
}

void main() {
  testWidgets('YouTube Music sign-in opens the setup page by default', (
    tester,
  ) async {
    await _pump(tester);

    expect(find.text(LibraryKind.youtubeMusic.label), findsOneWidget);
    expect(find.text('setupYoutubeMusicNote'.tr()), findsOneWidget);
    expect(find.text('setupYoutubeMusicSignIn'.tr()), findsOneWidget);
    expect(find.text('setupServerAddress'.tr()), findsNothing);
  });

  testWidgets('picking YouTube Music shows optional cookie field and actions', (
    tester,
  ) async {
    await _pump(tester);

    await _pickKind(tester, LibraryKind.youtubeMusic);

    expect(find.text('setupYoutubeMusicNote'.tr()), findsOneWidget);
    expect(find.byType(TextFormField), findsOneWidget);
    expect(find.text('setupYoutubeMusicCookieLabel'.tr()), findsOneWidget);
    expect(find.text('setupConnect'.tr()), findsOneWidget);
    expect(find.text('setupTestConnection'.tr()), findsOneWidget);
  });
}
