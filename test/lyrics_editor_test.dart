import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:groovy_box/core/app.dart';
import 'package:groovy_box/core/theme.dart';
import 'package:groovy_box/library/lyrics.dart';
import 'package:groovy_box/library/lyrics_enricher.dart';
import 'package:groovy_box/library/lyrics_resolver.dart';
import 'package:groovy_box/library/models.dart';
import 'package:groovy_box/library/providers.dart';
import 'package:groovy_box/library/source.dart';
import 'package:groovy_box/player/player.dart';
import 'package:groovy_box/pulsar/client.dart';
import 'package:groovy_box/pulsar/lyrics.dart';
import 'package:groovy_box/pulsar/models.dart';
import 'package:groovy_box/pulsar/providers.dart';
import 'package:groovy_box/solarpass/models.dart';
import 'package:groovy_box/widgets/lyrics_editor.dart';
import 'package:groovy_box/widgets/queue_panel.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _testSong = LibrarySong(
  sourceId: 'a',
  id: 's1',
  title: 'Midnight City',
  artist: 'M83',
  album: 'Hurry Up',
  duration: Duration(seconds: 243),
);

class _FakeSource extends LibrarySource {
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

class _FakePlayback extends Playback {
  _FakePlayback({this.initialPosition = const Duration(seconds: 12)});

  final Duration initialPosition;
  Duration? lastSeek;

  @override
  PlaybackState build() => PlaybackState(
    queue: const [_testSong],
    currentIndex: 0,
    duration: const Duration(seconds: 243),
    position: initialPosition,
  );

  @override
  Future<void> seek(Duration position) async {
    lastSeek = position;
    state = state.copyWith(position: position);
  }
}

class _RecordingResolver extends LyricsResolver {
  _RecordingResolver({this.initial = Lyrics.empty})
    : super(
        catalog: null,
        store: null,
        queries: () => const [],
        enricher: LyricsEnricher(),
      );

  final Lyrics initial;
  Lyrics? adopted;

  @override
  Future<Lyrics> resolve(LyricsRequest song, {bool refresh = false}) async =>
      adopted ?? initial;

  @override
  Future<Lyrics> adopt(
    LyricsRequest song,
    Lyrics lyrics, {
    String? languageCode,
  }) async {
    adopted = lyrics;
    return lyrics;
  }
}

class _FakePulsarClient extends PulsarClient {
  _FakePulsarClient()
    : super(dio: Dio(), baseUrl: 'https://pulsar.example.com');

  String? contributedCatalogId;
  String? contributedLines;
  bool? contributedSynced;
  ContributionOrigin? contributedOrigin;

  @override
  Future<CatalogItem?> catalogForTrackKey(
    String trackKey, {
    String provider = pulsarProviderKey,
    OAuthSession? session,
  }) async => const CatalogItem(
    id: 'cat-1',
    domain: 'music',
    provider: pulsarProviderKey,
    title: 'Midnight City',
  );

  @override
  Future<LyricContribution> contributeLyrics(
    OAuthSession session, {
    required String catalogId,
    required String lines,
    required bool synced,
    String? language,
    String? translationLanguage,
    String? translationEngine,
    int? remoteId,
    ContributionOrigin origin = ContributionOrigin.manual,
  }) async {
    contributedCatalogId = catalogId;
    contributedLines = lines;
    contributedSynced = synced;
    contributedOrigin = origin;
    return LyricContribution(
      id: 'contrib-1',
      catalogId: catalogId,
      language: language ?? '',
      lines: lines,
      synced: synced,
      origin: origin,
      score: 1,
      adoptionCount: 1,
      upvotes: 0,
      downvotes: 0,
      mine: true,
    );
  }
}

final _fakeSession = OAuthSession(
  accessToken: 'tok',
  tokenType: 'Bearer',
  expiresAt: DateTime(2030),
);

void main() {
  testWidgets('PlaybackInfoSheet offers Edit lyrics alongside Find lyrics', (
    tester,
  ) async {
    final resolver = _RecordingResolver();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          libraryDatabaseProvider.overrideWithValue(null),
          librarySourcesProvider.overrideWithValue([_FakeSource()]),
          lyricsResolverProvider.overrideWith((_) async => resolver),
          playbackProvider.overrideWith(_FakePlayback.new),
          pulsarSessionProvider.overrideWith((_) async => null),
        ],
        child: MaterialApp(
          theme: createAppThemeSet().light,
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () => PlaybackInfoSheet.show(context, _testSong),
                child: const Text('Open info'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open info'));
    await tester.pumpAndSettle();

    expect(find.text('Find lyrics…'), findsOneWidget);
    expect(find.text('Edit lyrics…'), findsOneWidget);

    await tester.tap(find.text('Edit lyrics…'));
    await tester.pumpAndSettle();

    expect(find.byType(LyricsEditorSheet), findsOneWidget);
  });

  testWidgets('adjusts timing offset and preserves layers on save', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final resolver = _RecordingResolver(
      initial: const Lyrics(
        synced: true,
        language: 'ja',
        lines: [
          LyricLine(
            Duration(seconds: 5),
            '最初',
            pronunciation: 'saisho',
            translation: 'first',
          ),
          LyricLine(Duration(seconds: 10), '次'),
        ],
      ),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          libraryDatabaseProvider.overrideWithValue(null),
          librarySourcesProvider.overrideWithValue([_FakeSource()]),
          lyricsResolverProvider.overrideWith((_) async => resolver),
          playbackProvider.overrideWith(_FakePlayback.new),
          pulsarSessionProvider.overrideWith((_) async => null),
          pulsarClientProvider.overrideWithValue(_FakePulsarClient()),
        ],
        child: MaterialApp(
          theme: createAppThemeSet().light,
          home: const Scaffold(body: LyricsEditorSheet(song: _testSong)),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Starts in Timing mode because existing lyrics are loaded.
    expect(find.text('[00:05.00]'), findsOneWidget);

    await tester.tap(find.text('+0.5s'));
    await tester.pumpAndSettle();
    expect(find.text('[00:05.50]'), findsOneWidget);
    expect(find.text('+0.50s'), findsOneWidget);

    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(resolver.adopted, isNotNull);
    expect(resolver.adopted!.lines[0].at, const Duration(milliseconds: 5500));
    expect(resolver.adopted!.lines[0].pronunciation, 'saisho');
    expect(resolver.adopted!.lines[0].translation, 'first');
    expect(resolver.adopted!.lines[1].at, const Duration(milliseconds: 10500));
  });

  testWidgets('stamps line to current playback position and advances', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final resolver = _RecordingResolver(
      initial: const Lyrics(
        synced: false,
        lines: [
          LyricLine(Duration.zero, 'Line one'),
          LyricLine(Duration.zero, 'Line two'),
        ],
      ),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          libraryDatabaseProvider.overrideWithValue(null),
          librarySourcesProvider.overrideWithValue([_FakeSource()]),
          lyricsResolverProvider.overrideWith((_) async => resolver),
          playbackProvider.overrideWith(
            () => _FakePlayback(
              initialPosition: const Duration(seconds: 15, milliseconds: 250),
            ),
          ),
          pulsarSessionProvider.overrideWith((_) async => null),
          pulsarClientProvider.overrideWithValue(_FakePulsarClient()),
        ],
        child: MaterialApp(
          theme: createAppThemeSet().light,
          home: const Scaffold(body: LyricsEditorSheet(song: _testSong)),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Stamp & next'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(resolver.adopted, isNotNull);
    expect(resolver.adopted!.synced, isTrue);
    expect(
      resolver.adopted!.lines.any(
        (l) =>
            l.text == 'Line one' &&
            l.at == const Duration(seconds: 15, milliseconds: 250),
      ),
      isTrue,
    );
  });

  testWidgets('creates new lyrics from scratch and submits to Pulsar', (
    tester,
  ) async {
    final resolver = _RecordingResolver(initial: Lyrics.empty);
    final pulsarClient = _FakePulsarClient();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          libraryDatabaseProvider.overrideWithValue(null),
          librarySourcesProvider.overrideWithValue([_FakeSource()]),
          lyricsResolverProvider.overrideWith((_) async => resolver),
          playbackProvider.overrideWith(_FakePlayback.new),
          pulsarSessionProvider.overrideWith((_) async => _fakeSession),
          pulsarClientProvider.overrideWithValue(pulsarClient),
        ],
        child: MaterialApp(
          theme: createAppThemeSet().light,
          home: const Scaffold(body: LyricsEditorSheet(song: _testSong)),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Starts in Text / LRC mode when there are no existing lyrics.
    await tester.enterText(
      find.byType(TextField),
      '[00:08.00] Waiting in a car\n[00:12.50] Waiting for a ride in the dark',
    );
    await tester.pumpAndSettle();

    // Enable Share to Pulsar.
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();

    expect(find.text('Save & share'), findsOneWidget);
    await tester.tap(find.text('Save & share'));
    await tester.pumpAndSettle();

    expect(resolver.adopted, isNotNull);
    expect(resolver.adopted!.synced, isTrue);
    expect(resolver.adopted!.lines.length, 2);
    expect(resolver.adopted!.lines.first.text, 'Waiting in a car');

    expect(pulsarClient.contributedCatalogId, 'cat-1');
    expect(pulsarClient.contributedSynced, isTrue);
    expect(pulsarClient.contributedOrigin, ContributionOrigin.manual);
    expect(pulsarClient.contributedLines, contains('Waiting in a car'));
  });
}
