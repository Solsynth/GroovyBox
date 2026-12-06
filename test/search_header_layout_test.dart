import 'package:flutter_test/flutter_test.dart';
import 'package:groovy_box/core/app.dart';
import 'package:groovy_box/core/theme.dart';
import 'package:groovy_box/library/models.dart';
import 'package:groovy_box/library/providers.dart';
import 'package:groovy_box/library/source.dart';
import 'package:groovy_box/player/player.dart';
import 'package:groovy_box/screens/search.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// One server, so the page is not in its "nothing to search" state.
class _Server extends LibrarySource {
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
  Uri? artworkUri(String? artId, {int size = 600}) => null;

  @override
  Future<List<LibrarySong>> search(String query, {int limit = 40}) async => [
    const LibrarySong(
      sourceId: 'a',
      id: 'sunset-a',
      title: 'Sunset A',
      duration: Duration(seconds: 212),
    ),
  ];

  @override
  Future<LibraryGroups> searchGroups(String query, {int limit = 20}) async =>
      const LibraryGroups();

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _Idle extends Playback {
  @override
  PlaybackState build() => const PlaybackState();
}

Future<void> _pump(WidgetTester tester, Size size) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        playbackProvider.overrideWith(_Idle.new),
        librarySourcesProvider.overrideWithValue([_Server()]),
      ],
      child: MaterialApp(
        theme: createAppThemeSet().light,
        home: const SearchScreen(),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

/// The scope switcher's centre, whether it shows labels or icons.
Offset _tabCentre(WidgetTester tester, Size size) {
  if (size.width < 420) {
    return tester.getCenter(find.byIcon(Symbols.library_music_rounded));
  }
  return tester.getCenter(find.text('Library'));
}

void main() {
  for (final size in const [
    Size(900, 800),
    Size(500, 800),
    Size(360, 800),
    Size(320, 800),
  ]) {
    testWidgets(
      'search field and scope tabs share a row at ${size.width.round()}px',
      (tester) async {
        await _pump(tester, size);

        expect(tester.takeException(), isNull);

        final field = tester.getRect(find.byType(SearchBar));
        final tab = _tabCentre(tester, size);

        expect(
          (tab.dy - field.center.dy).abs(),
          lessThan(4),
          reason: 'the tabs should line up with the field, not stack under it',
        );
        expect(
          tab.dx,
          greaterThan(field.right),
          reason: 'the tabs sit after the field, at the end of the row',
        );
      },
    );
  }

  testWidgets('the narrowest screens keep the tabs as icons', (tester) async {
    await _pump(tester, const Size(320, 800));

    expect(find.byIcon(Symbols.library_music_rounded), findsOneWidget);
    expect(find.byIcon(Symbols.travel_explore_rounded), findsOneWidget);
    expect(find.text('Library'), findsNothing);
    expect(find.text('Explore'), findsNothing);
  });

  testWidgets(
    'a source can be left out of search and the choice is remembered',
    (tester) async {
      await _pump(tester, const Size(900, 800));

      await tester.enterText(find.byType(SearchBar), 'sunset');
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(find.text('Sunset A'), findsOneWidget);

      await tester.tap(find.byTooltip('Search sources'));
      await tester.pumpAndSettle();
      expect(find.text('Home'), findsOneWidget);

      await tester.tap(find.text('Home'));
      await tester.pumpAndSettle();

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getStringList('app_search_excluded_sources'), [
        'a',
      ], reason: 'the exclusion is written through to prefs');

      // A fresh container reads the same choice back from prefs.
      final container = ProviderContainer(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
      );
      addTearDown(container.dispose);
      expect(container.read(searchExcludedSourcesProvider), {'a'});

      // Dismiss the sheet: the page now asks no source, so its hit is gone and
      // the empty state names the reason.
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      expect(find.text('Sunset A'), findsNothing);
      expect(find.text('Every source is hidden'), findsOneWidget);

      // The empty state's way back: include everything and the hit returns.
      await tester.tap(find.text('Include all'));
      await tester.pumpAndSettle();
      expect(find.text('Sunset A'), findsOneWidget);
      expect(prefs.getStringList('app_search_excluded_sources'), isNull);
    },
  );
}
