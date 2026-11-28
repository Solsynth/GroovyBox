import 'dart:convert';
import 'dart:async';

import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:groovy_box/data/local/library_database.dart';
import 'package:groovy_box/library/lyrics.dart';
import 'package:groovy_box/library/lyrics_enricher.dart';
import 'package:groovy_box/library/lyrics_resolver.dart';
import 'package:groovy_box/library/lyrics_store.dart';
import 'package:groovy_box/library/lyrics_translator.dart';
import 'package:groovy_box/library/catalog.dart';
import 'package:groovy_box/library/models.dart';
import 'package:groovy_box/solarpass/models.dart';
import 'package:groovy_box/library/source.dart';

/// A library with nothing: every lookup here is about what the cache holds.
class _EmptyLibrary extends LibrarySource {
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

/// Records the request and answers from a handler.
class _RecordingAdapter implements HttpClientAdapter {
  _RecordingAdapter(this.handler);

  final Future<ResponseBody> Function(RequestOptions options) handler;

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) => handler(options);
}

/// Google's old response envelope is gone; the tests now answer from the
/// translation contract Pulsar exposes: a `lines` array, index-aligned.
List<String?> _parseNumbered(String content, int count) {
  final results = List<String?>.filled(count, null);
  final pattern = RegExp(r'^\s*(\d+)\s*[|:.)\]]\s?(.*)$');
  for (final rawLine in content.split('\n')) {
    final match = pattern.firstMatch(rawLine.trimRight());
    if (match == null) continue;
    final index = int.tryParse(match.group(1)!) ?? 0;
    if (index < 1 || index > count) continue;
    final text = match.group(2)?.trim() ?? '';
    if (text.isEmpty) continue;
    results[index - 1] = text;
  }
  return results;
}

/// A translation pass that never finishes, to prove the words are not gated
/// on it.
class _StalledTranslator implements LineTranslator {
  @override
  Future<List<String?>> translate(List<String> lines, String targetLanguage) =>
      Completer<List<String?>>().future;
}

/// Answers with a fixed, numbered translation and records what it was asked.
class _FakeModel implements LineTranslator {
  _FakeModel(this.answer);

  final String answer;
  final List<List<String>> calls = [];
  bool fail = false;

  @override
  Future<List<String?>> translate(
    List<String> lines,
    String targetLanguage,
  ) async {
    calls.add(List<String>.from(lines));
    if (fail) throw const LyricsTranslationException('refused');
    return _parseNumbered(answer, lines.length);
  }
}

const _song = LyricsRequest(
  sourceId: 'a',
  id: 's1',
  title: '静かに',
  artist: 'Someone',
);

({LibraryDatabase db, LyricsStore store}) _open() {
  final db = LibraryDatabase(NativeDatabase.memory());
  addTearDown(db.close);
  return (db: db, store: LyricsStore(db));
}

LyricsResolver _resolver(
  LibraryDatabase db,
  LyricsStore store, {
  LyricsEnricher? enricher,
}) => LyricsResolver(
  catalog: LibraryCatalog(db),
  store: store,
  queries: () => const [],
  sourceFor: (_) => _EmptyLibrary(),
  enricher: enricher ?? LyricsEnricher(),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('numbered translation replies', () {
    test('places each line by its number, not its position', () {
      final parsed = _parseNumbered('2|second\n1|first', 2);
      expect(parsed, ['first', 'second']);
    });

    test('leaves a dropped line null instead of shifting the rest', () {
      final parsed = _parseNumbered('1|first\n3|third', 3);
      expect(parsed, ['first', null, 'third']);
    });
  });

  group('LyricsEnricher with a model', () {
    test('labels a Pulsar translation as pulsar', () async {
      final model = _FakeModel('1|quietly');
      final enricher = LyricsEnricher(translator: model);

      final enriched = await enricher.enrich(
        const Lyrics(lines: [LyricLine(Duration.zero, '静かに')], synced: true),
        targetLanguage: 'en',
      );

      expect(enriched.lines.single.translation, 'quietly');
      expect(enriched.translationLanguage, 'en');
      expect(enriched.translationEngine, 'pulsar');
      expect(model.calls.single, ['静かに']);
    });

    test('keeps the words unlayered when Pulsar refuses', () async {
      final model = _FakeModel('1|quietly')..fail = true;
      final enricher = LyricsEnricher(translator: model);

      final enriched = await enricher.enrich(
        const Lyrics(lines: [LyricLine(Duration.zero, '静かに')], synced: true),
        targetLanguage: 'en',
      );

      // There is no second engine: a refusal leaves the words readable and
      // the row unmarked, so the next play asks again.
      expect(model.calls, isNotEmpty);
      expect(enriched.lines.single.translation, isNull);
      expect(enriched.translationLanguage, isNull);
    });

    test('retranslate keeps the stored layer when nothing answers', () async {
      final model = _FakeModel('1|quietly')..fail = true;
      final enricher = LyricsEnricher(translator: model);

      final kept = await enricher.retranslate(
        const Lyrics(
          lines: [
            LyricLine(
              Duration.zero,
              '静かに',
              pronunciation: 'shizuka ni',
              translation: 'silently',
            ),
          ],
          synced: true,
          translationLanguage: 'en',
          translationEngine: 'google',
        ),
        targetLanguage: 'en',
      );

      expect(kept.lines.single.translation, 'silently');
      expect(kept.translationEngine, 'google');
    });

    test('a stalled translator still leaves the words readable', () async {
      final (:db, :store) = _open();
      final resolver = _resolver(
        db,
        store,
        enricher: LyricsEnricher(translator: _StalledTranslator()),
      );

      await store.write(
        await LibraryCatalog(db).requestTrackId(_song),
        const Lyrics(
          lines: [LyricLine(Duration.zero, '静かに')],
          synced: true,
          language: 'ja',
        ),
        origin: LyricsOrigin.lrclib,
      );

      // `resolve` is the words: it answers while the translation is still
      // outstanding, which is what lets the pane draw at once.
      final words = await resolver
          .resolve(_song)
          .timeout(const Duration(seconds: 2));
      expect(words.lines.single.text, '静かに');
      expect(words.lines.single.translation, isNull);
    });

    test('retranslate keeps readings and replaces only the layer', () async {
      final model = _FakeModel('1|quietly');
      final enricher = LyricsEnricher(translator: model);

      final retranslated = await enricher.retranslate(
        const Lyrics(
          lines: [
            LyricLine(
              Duration.zero,
              '静かに',
              pronunciation: 'shizuka ni',
              translation: 'silently',
            ),
          ],
          synced: true,
          translationLanguage: 'en',
          translationEngine: 'google',
        ),
        targetLanguage: 'en',
      );

      expect(retranslated.lines.single.pronunciation, 'shizuka ni');
      expect(retranslated.lines.single.translation, 'quietly');
      expect(retranslated.translationEngine, 'pulsar');
      // Only the words were sent: the reading is not a thing to translate.
      expect(model.calls.single, ['静かに']);
    });
  });

  group('PulsarLineTranslator', () {
    test('sends lines and a language, and reads the reply back', () async {
      RequestOptions? recorded;
      final dio = Dio();
      dio.httpClientAdapter = _RecordingAdapter((options) async {
        recorded = options;
        return ResponseBody.fromString(
          jsonEncode({
            'language': 'en',
            'lines': ['quietly', 'and'],
          }),
          200,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType],
          },
        );
      });

      final translator = PulsarLineTranslator(
        baseUrl: 'https://api.solian.app/',
        session: const OAuthSession(accessToken: 'token'),
        dio: dio,
      );

      final translated = await translator.translate(['静かに', 'そして'], 'en');

      expect(translated, ['quietly', 'and']);
      expect(recorded!.path, 'https://api.solian.app/pulsar/lyrics/translate');
      expect(recorded!.headers['Authorization'], 'Bearer token');
      final body = recorded!.data as Map<String, dynamic>;
      expect(body['language'], 'en');
      expect(body['lines'], ['静かに', 'そして']);
      // No model, no chat messages: the prompt and the AI call are Pulsar's.
      expect(body.containsKey('model'), isFalse);
      expect(body.containsKey('messages'), isFalse);
    });

    test(
      'sends a long page in one request and keeps every null slot',
      () async {
        var requests = 0;
        final dio = Dio();
        dio.httpClientAdapter = _RecordingAdapter((options) async {
          requests++;
          final lines = (options.data as Map)['lines'] as List;
          return ResponseBody.fromString(
            jsonEncode({
              'language': 'en',
              'lines': [
                for (var i = 0; i < lines.length; i++)
                  i == 10 ? null : 'line ${i + 1}',
              ],
            }),
            200,
            headers: {
              Headers.contentTypeHeader: [Headers.jsonContentType],
            },
          );
        });

        final translator = PulsarLineTranslator(
          baseUrl: 'https://api.solian.app',
          session: const OAuthSession(accessToken: 't'),
          dio: dio,
        );

        final translated = await translator.translate([
          for (var i = 1; i <= 130; i++) '原文$i',
        ], 'en');

        expect(requests, 1);
        expect(translated, hasLength(130));
        expect(translated[59], 'line 60');
        expect(translated[10], isNull);
        expect(translated[129], 'line 130');
      },
    );

    test(
      'throws an empty answer so the caller keeps its stored layer',
      () async {
        final dio = Dio();
        dio.httpClientAdapter = _RecordingAdapter(
          (options) async => ResponseBody.fromString(
            jsonEncode({
              'language': 'en',
              'lines': [null],
            }),
            200,
            headers: {
              Headers.contentTypeHeader: [Headers.jsonContentType],
            },
          ),
        );

        final translator = PulsarLineTranslator(
          baseUrl: 'https://api.solian.app',
          session: const OAuthSession(accessToken: 't'),
          dio: dio,
        );

        expect(
          () => translator.translate(['静かに'], 'en'),
          throwsA(isA<LyricsTranslationException>()),
        );
      },
    );
  });

  group('cached translation layers', () {
    test(
      'a layer from the other engine is re-translated, not re-fetched',
      () async {
        final (:db, :store) = _open();
        final model = _FakeModel('1|quietly');
        final resolver = _resolver(
          db,
          store,
          enricher: LyricsEnricher(translator: model),
        );

        // The first play stores a Google layer.
        await store.write(
          await LibraryCatalog(db).requestTrackId(_song),
          const Lyrics(
            lines: [LyricLine(Duration.zero, '静かに', translation: 'silently')],
            synced: true,
            language: 'ja',
            translationLanguage: 'en',
            translationEngine: 'google',
          ),
          origin: LyricsOrigin.lrclib,
        );

        final words = await resolver.resolve(_song);
        final lyrics = await resolver.translate(
          _song,
          words,
          languageCode: 'en',
        );

        expect(lyrics.lines.single.translation, 'quietly');
        expect(lyrics.translationEngine, 'pulsar');
        expect(model.calls, hasLength(1));
      },
    );

    test('a layer in another language is still a miss', () async {
      final (:db, :store) = _open();
      final model = _FakeModel('1|quietly');
      final resolver = _resolver(
        db,
        store,
        enricher: LyricsEnricher(translator: model),
      );

      await store.write(
        await LibraryCatalog(db).requestTrackId(_song),
        const Lyrics(
          lines: [LyricLine(Duration.zero, '静かに', translation: '静けさ')],
          synced: true,
          language: 'ja',
          translationLanguage: 'zh-CN',
          translationEngine: 'pulsar',
        ),
        origin: LyricsOrigin.lrclib,
      );

      final words = await resolver.resolve(_song);
      // The words are right, so the pane shows them; only their layer is in
      // the wrong language.
      expect(words.lines.single.text, '静かに');

      final lyrics = await resolver.translate(_song, words, languageCode: 'en');
      expect(lyrics.lines.single.translation, 'quietly');
      expect(lyrics.translationLanguage, 'en');
    });
  });
}
