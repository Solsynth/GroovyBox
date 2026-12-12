/// Romanizes CJK lyrics and generates translations when missing.
library;

import 'dart:async';
import 'dart:isolate';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:kana_kit/kana_kit.dart';
import 'package:kuromoji/kuromoji.dart';
// ignore: implementation_imports
import 'package:kuromoji/src/tokenizer.dart';
import 'package:romanize/romanize.dart';

import 'lyrics.dart';
import 'lyrics_translator.dart';

/// Detects CJK text, generates Romanization (Romaji for Japanese, Pinyin for
/// Chinese, Hangul Romanization for Korean), and translates lines.
///
/// Translation goes through the signed-in account's Pulsar server. Pulsar owns
/// the prompt, batching and AI call; the app never asks Google or an AI
/// provider directly.
class LyricsEnricher {
  LyricsEnricher({this.translator});

  /// The translation engine, or null when no account is signed in.
  final LineTranslator? translator;

  /// Which engine a translation written by this enricher is labelled with:
  /// what the stored layer is cached under and compared against later.
  String get engine => 'pulsar';

  static Tokenizer? _tokenizer;
  static bool _textRomanizerInitialized = false;
  static Timer? _tokenizerReleaseTimer;
  static const _tokenizerIdleTimeout = Duration(minutes: 2);
  static const _kanaKit = KanaKit();

  static final _latinRegex = RegExp(r'[a-zA-Z]');
  static final _kanaRegex = RegExp(r'[\u3040-\u309F\u30A0-\u30FF]');
  static final _hangulRegex = RegExp(r'[\uAC00-\uD7AF\u1100-\u11FF]');
  static final _hanziRegex = RegExp(r'[\u4E00-\u9FFF]');
  static final _cjkRegex = RegExp(
    r'[\u3040-\u309F\u30A0-\u30FF\u4E00-\u9FFF\uAC00-\uD7AF\u1100-\u11FF]',
  );

  /// A lyric line longer than this is a whole song's text that arrived
  /// without line breaks, not a line anyone sings. The romanizers are
  /// quadratic on long unbroken CJK strings — the pinyin dictionary lookup
  /// re-slices the remaining text per character, so a 4 000-character line
  /// costs about ninety seconds — and a reading under a blob of that size
  /// is unreadable anyway. Such lines get no pronunciation layer.
  static const _maxRomanizeLineLength = 500;

  /// Total text past which the romanization pass moves to a background
  /// isolate. Below it the work is dictionary hits measured in microseconds
  /// per line and stays inline; above it a page of lyrics could hold the UI
  /// isolate for frames it cannot spare. The dictionaries are rebuilt inside
  /// the spawned isolate — statics do not cross an isolate boundary.
  static const _isolateOffloadThreshold = 1200;

  /// Whether the romanization pass is heavy enough to leave the UI isolate:
  /// any single huge line, or more text than a page of short lines.
  static bool _needsIsolate(List<LyricLine> lines) {
    var total = 0;
    for (final line in lines) {
      if (line.text.length > 200) return true;
      total += line.text.length;
      if (total > _isolateOffloadThreshold) return true;
    }
    return false;
  }

  /// Initializes Kuromoji and TextRomanizer dictionaries once.
  ///
  /// Prefer the lazy helpers inside [addPronunciation] so the ~23 MB Kuromoji
  /// dictionary is only loaded when Japanese lyrics actually need romanization.
  static Future<void> ensureInitialized() async {
    await _ensureJapaneseTokenizer(scheduleRelease: true);
    await _ensureTextRomanizer();
  }

  static Future<void> _ensureJapaneseTokenizer({
    required bool scheduleRelease,
  }) async {
    if (_tokenizer == null) {
      try {
        _tokenizer = await TokenizerBuilder().build();
      } catch (_) {}
    }
    if (scheduleRelease && _tokenizer != null) {
      _bumpTokenizerReleaseTimer();
    }
  }

  static Future<void> _ensureTextRomanizer() async {
    if (_textRomanizerInitialized) return;
    try {
      await TextRomanizer.ensureInitialized();
    } catch (_) {}
    _textRomanizerInitialized = true;
  }

  static void _bumpTokenizerReleaseTimer() {
    // Only schedule the idle release timer on the root zone (real app runs);
    // test zones (FakeAsync / package:test) treat uncancelled background timers
    // as test failures.
    if (Zone.current != Zone.root) return;
    _tokenizerReleaseTimer?.cancel();
    _tokenizerReleaseTimer = Timer(_tokenizerIdleTimeout, releaseDictionaries);
  }

  /// Native macOS/iOS Japanese romanizer backed by OS `CFStringTokenizer`.
  /// Uses system-shared linguistic data (~0 MB app RAM) instead of loading
  /// Kuromoji's ~23 MB embedded dictionary into Dart heap.
  static const _nativeRomanizerChannel = MethodChannel(
    'dev.solsynth.groovybox/romanizer',
  );

  static bool get _supportsNativeJapaneseRomanizer =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.macOS ||
          defaultTargetPlatform == TargetPlatform.iOS);

  static Future<List<String>?> _romanizeJapaneseNative(
    List<String> lines,
  ) async {
    if (!_supportsNativeJapaneseRomanizer || lines.isEmpty) return null;
    try {
      final result = await _nativeRomanizerChannel.invokeListMethod<String>(
        'romanizeJapaneseBatch',
        lines,
      );
      if (result != null && result.length == lines.length) {
        return result;
      }
    } on MissingPluginException {
      // Widget/unit tests without a Darwin host runner fall back to Kuromoji.
    } on PlatformException {
      // Fall back to Kuromoji if the platform call fails.
    } catch (_) {
      // Binding not initialized (pure Dart unit test): fall back to Kuromoji.
    }
    return null;
  }

  /// Releases the in-memory Kuromoji dictionary so the Dart VM can reclaim its
  /// heap once Japanese romanization is idle or the OS signals memory pressure.
  static void releaseDictionaries() {
    _tokenizerReleaseTimer?.cancel();
    _tokenizerReleaseTimer = null;
    _tokenizer = null;
  }

  static bool hasCjk(String text) => _cjkRegex.hasMatch(text);

  /// Guesses the predominant language of the lyrics: 'ja', 'ko', 'zh', or 'en'.
  static String detectLanguage(List<LyricLine> lines) {
    var kana = 0;
    var hangul = 0;
    var hanzi = 0;
    var latin = 0;
    for (final line in lines) {
      final t = line.text.trim();
      if (t.isEmpty) continue;
      if (_kanaRegex.hasMatch(t)) kana++;
      if (_hangulRegex.hasMatch(t)) hangul++;
      if (_hanziRegex.hasMatch(t)) hanzi++;
      if (_latinRegex.hasMatch(t)) latin++;
    }

    if (kana > 0 && kana >= hanzi) return 'ja';
    if (hangul > 0) return 'ko';
    if (hanzi > 0 && hanzi >= latin) return 'zh';
    return 'en';
  }

  /// Whether the lyrics carry layers that are dirty or missing, so a full
  /// enrichment pass has work to do.
  bool needsEnrichment(Lyrics lyrics) =>
      needsLayers(lyrics) || needsTranslation(lyrics);

  /// Whether the readings pass has work: Romanization for CJK lines, or a
  /// duplicate layer left behind by an earlier store.
  ///
  /// Split from [needsTranslation] so a caller can show the words at once and
  /// let the translation arrive behind them: the readings are local work
  /// measured in milliseconds, the translation is a network round trip.
  bool needsLayers(Lyrics lyrics) {
    if (lyrics.isEmpty) return false;
    if (_hasDuplicateLayers(lyrics)) return true;
    return lyrics.lines.any((l) => l.pronunciation == null && hasCjk(l.text));
  }

  /// Whether a translation is missing, or stale because the engine that wrote
  /// the stored layer is not the one this device translates with now.
  ///
  /// [targetLanguage] is the language the reader wants. A layer in another
  /// language is stale too — and left alone by [needsLayers], which says
  /// nothing about the language it is layered over.
  bool needsTranslation(
    Lyrics lyrics, {
    String? targetLanguage,
    String? engine,
  }) {
    if (lyrics.isEmpty) return false;
    if (_hasDuplicateLayers(lyrics)) return true;
    if (translationIsStale(
      lyrics,
      targetLanguage: targetLanguage,
      engine: engine,
    )) {
      return true;
    }
    return lyrics.lines.any(
      (l) => l.translation == null && l.text.trim().isNotEmpty,
    );
  }

  /// Whether the stored layer is in another language, or was written by an
  /// engine this device no longer translates with.
  ///
  /// A stale layer is replaced, not filled in: [translate] leaves an existing
  /// line alone, so an older engine's sentence would survive a switch.
  /// A layer this app did not generate has no engine and is left to the
  /// translation pass to fill around, never to throw away.
  bool translationIsStale(
    Lyrics lyrics, {
    String? targetLanguage,
    String? engine,
  }) {
    if (lyrics.translationLanguage == null) return false;
    if (targetLanguage != null &&
        lyrics.translationLanguage != targetLanguage) {
      return true;
    }
    return engine != null &&
        lyrics.translationEngine != null &&
        lyrics.translationEngine != engine;
  }

  /// A layer that merely repeats the words (or the reading beside them) is
  /// leftover from a store that wrote duplicates, not a translation.
  static bool _hasDuplicateLayers(Lyrics lyrics) => lyrics.lines.any((l) {
    final t = l.text.trim().toLowerCase();
    if (t.isEmpty) return false;
    final p = l.pronunciation?.trim().toLowerCase();
    final x = l.translation?.trim().toLowerCase();
    return (p != null && p == t) || (x != null && (x == t || x == p));
  });

  /// One line without layers that only repeat its words.
  ///
  /// A reading identical to the words it reads is not a reading, and a
  /// "translation" identical to either is not a translation; both are what an
  /// earlier store wrote when it duplicated instead of annotating.
  static LyricLine _withoutDuplicates(LyricLine line) {
    final text = line.text.trim().toLowerCase();
    String? clean(String? layer, String? also) {
      final value = layer?.trim();
      if (value == null || value.isEmpty) return null;
      final lower = value.toLowerCase();
      return lower == text || lower == also ? null : value;
    }

    final pronunciation = clean(line.pronunciation, null);
    final translation = clean(line.translation, pronunciation?.toLowerCase());
    if (pronunciation == line.pronunciation &&
        translation == line.translation) {
      return line;
    }
    return LyricLine(
      line.at,
      line.text,
      pronunciation: pronunciation,
      translation: translation,
    );
  }

  /// Normalizes punctuation that Kuromoji treats as sentence separators.
  ///
  /// The tokenizer splits on '、' and '。'. An empty piece makes its Viterbi
  /// search link EOS to itself and loop until the heap dies — so a line ending
  /// in a Japanese comma (or doubled punctuation) froze the app. Replacing
  /// both delimiters before tokenizing keeps every piece non-empty, and the
  /// punctuation still reaches the reading as an ordinary symbol token.
  static String _forTokenizer(String input) =>
      input.replaceAll('。', '.').replaceAll('、', ',');

  /// Romanizes Japanese text into naturally spaced Romaji using Kuromoji
  /// tokenization + KanaKit.
  static String romanizeJapanese(String input) {
    if (input.trim().isEmpty) return input;
    final tokenizerInput = _forTokenizer(input);
    if (_tokenizer != null) {
      try {
        final tokens = _tokenizer!.tokenize(tokenizerInput);
        final buffer = StringBuffer();
        for (var i = 0; i < tokens.length; i++) {
          final t = tokens[i];
          final reading = (t['reading'] != null && t['reading'] != '*')
              ? t['reading'] as String
              : t['surface_form'] as String;
          final romaji = _kanaKit.toRomaji(reading);
          final pos = t['pos'] as String?;
          if (i > 0) {
            final prevPos = tokens[i - 1]['pos'] as String?;
            if (pos == '助動詞' ||
                pos == '接尾' ||
                (prevPos == '動詞' && pos == '助詞')) {
              // Attach auxiliary verbs and suffixes without space
            } else {
              buffer.write(' ');
            }
          }
          buffer.write(romaji);
        }
        final result = buffer.toString().trim();
        if (result.isNotEmpty) return result;
      } catch (_) {}
    }
    return JapaneseRomanizer().romanize(tokenizerInput);
  }

  /// Generates Romaji / Pinyin / Hangul romanization for one line.
  static String romanizeLine(String text, String language) {
    if (!hasCjk(text)) return text;
    try {
      if (language == 'ja' || _kanaRegex.hasMatch(text)) {
        return romanizeJapanese(text);
      }
      if (language == 'ko' || _hangulRegex.hasMatch(text)) {
        return HangulRomanizer().romanize(text);
      }
      if (language == 'zh' || _hanziRegex.hasMatch(text)) {
        return ChineseRomanizer().romanize(text);
      }
      return TextRomanizer.romanize(text);
    } catch (_) {
      return text;
    }
  }

  /// One line's romanization pass: keeps an existing reading, skips lines
  /// with no CJK text, refuses lines past the length cap, and adds a fresh
  /// reading when the romanizer produces something different.
  static LyricLine _romanize(LyricLine line, String songLang) {
    final trimmed = line.text.trim();
    final lowerText = trimmed.toLowerCase();

    // Clean existing pronunciation if it matches text exactly
    if (line.pronunciation != null) {
      if (line.pronunciation!.trim().toLowerCase() == lowerText) {
        return LyricLine(line.at, line.text, translation: line.translation);
      }
      return line;
    }

    // Do not romanize if line has no CJK characters (e.g. English lines)
    if (!hasCjk(trimmed)) return line;

    // A line past the cap is a mis-parsed text blob, not a sung line:
    // romanizing it would stall for minutes (the pinyin lookup is
    // quadratic) and the reading under a wall of text is unreadable.
    final roman = trimmed.length <= _maxRomanizeLineLength
        ? romanizeLine(trimmed, songLang)
        : '';
    final romanClean = roman.trim();
    if (romanClean.isEmpty || romanClean.toLowerCase() == lowerText) {
      return line;
    }
    return line.withLayers(pronunciation: romanClean);
  }

  /// The language lyric translations should be written in, for an app running
  /// in [languageCode].
  ///
  /// The *app's* locale, not the device's: a user who set the interface to
  /// Chinese on an English machine wants Chinese translations.
  static String targetLanguageFor(String? languageCode) {
    final code = (languageCode ?? '').toLowerCase();
    if (code.startsWith('zh')) return 'zh-CN';
    return code.isEmpty ? 'en' : code;
  }

  /// Best guess when no caller supplied a language: the device locale.
  ///
  /// Lyrics resolve on a background provider with no widget tree, so the
  /// app's own choice is only known when a caller passes it in.
  static String resolveTargetLanguage() =>
      targetLanguageFor(_deviceLanguageCode());

  static String _deviceLanguageCode() {
    try {
      return ui.PlatformDispatcher.instance.locale.languageCode.toLowerCase();
    } catch (_) {
      return '';
    }
  }

  /// Translates lyric lines through the account's Pulsar server.
  ///
  /// The engine that answered is returned with the lines: the layer is cached
  /// under it, so a song translated before the engine changed is re-translated
  /// instead of being served as the current engine's.
  Future<({String engine, List<String?> lines})> _translateBatch(
    List<String> lines,
    String targetLang,
  ) async {
    if (lines.isEmpty) {
      return (engine: engine, lines: const <String?>[]);
    }
    final llm = translator;
    if (llm != null) {
      try {
        final translated = await llm.translate(lines, targetLang);
        if (translated.length == lines.length &&
            translated.any((line) => line != null && line.trim().isNotEmpty)) {
          return (engine: engine, lines: translated);
        }
      } catch (_) {
        // Refused, unreachable or empty: the words stay readable without a
        // translation, and the next play asks again.
      }
    }
    return (engine: engine, lines: List<String?>.filled(lines.length, null));
  }

  /// Enriches [lyrics] by generating Romanization for CJK lines and translating
  /// lines into the user's preferred language.
  Future<Lyrics> enrich(Lyrics lyrics, {String? targetLanguage}) async {
    if (lyrics.isEmpty) return lyrics;
    final targetLang = targetLanguage ?? resolveTargetLanguage();
    final withPronunciation = await addPronunciation(lyrics);
    return translate(withPronunciation, targetLanguage: targetLang);
  }

  /// The words with their readings, and no translation pass.
  ///
  /// This is what a lyric pane can draw at once: Romanization runs off the
  /// local dictionaries, so it costs milliseconds where a translation costs a
  /// network round trip. A duplicate layer left by an earlier store is removed
  /// here, because it is a reading-side defect and not a translation.
  Future<Lyrics> addPronunciation(Lyrics lyrics) async {
    if (lyrics.isEmpty) return lyrics;

    final songLang = lyrics.language ?? detectLanguage(lyrics.lines);

    // Partition lines that actually need CJK romanization so English songs
    // and already-romanized lyrics never pay for any dictionary or isolate.
    final japaneseIndices = <int>[];
    final japaneseTexts = <String>[];
    final otherCjkIndices = <int>[];
    for (var i = 0; i < lyrics.lines.length; i++) {
      final line = lyrics.lines[i];
      if (line.pronunciation != null) continue;
      final trimmed = line.text.trim();
      if (trimmed.isEmpty ||
          trimmed.length > _maxRomanizeLineLength ||
          !hasCjk(trimmed)) {
        continue;
      }
      if (songLang == 'ja' || _kanaRegex.hasMatch(trimmed)) {
        japaneseIndices.add(i);
        japaneseTexts.add(trimmed);
      } else {
        otherCjkIndices.add(i);
      }
    }

    if (japaneseIndices.isEmpty && otherCjkIndices.isEmpty) {
      return Lyrics(
        lines: [for (final line in lyrics.lines) _withoutDuplicates(line)],
        synced: lyrics.synced,
        language: songLang,
        translationLanguage: lyrics.translationLanguage,
        translationEngine: lyrics.translationEngine,
      );
    }

    final updated = List<LyricLine>.from(lyrics.lines);

    // Japanese: prefer Apple's native CFStringTokenizer on macOS/iOS (~0 MB
    // app RAM). Elsewhere, always run Kuromoji in a short-lived worker isolate
    // so its ~23 MB top-level dictionary globals and ~150 MB heap are torn down
    // as soon as the song finishes instead of pinning memory on the main
    // isolate.
    if (japaneseIndices.isNotEmpty) {
      final nativeReadings = await _romanizeJapaneseNative(japaneseTexts);
      final List<String> readings;
      if (nativeReadings != null) {
        readings = nativeReadings;
      } else if (Zone.current == Zone.root || _needsIsolate(lyrics.lines)) {
        readings = await Isolate.run<List<String>>(() async {
          await _ensureJapaneseTokenizer(scheduleRelease: false);
          return [for (final text in japaneseTexts) romanizeJapanese(text)];
        });
      } else {
        await _ensureJapaneseTokenizer(scheduleRelease: false);
        readings = [for (final text in japaneseTexts) romanizeJapanese(text)];
      }
      for (var i = 0; i < japaneseIndices.length; i++) {
        final idx = japaneseIndices[i];
        final line = updated[idx];
        final romanClean = readings[i].trim();
        final lowerText = line.text.trim().toLowerCase();
        if (romanClean.isNotEmpty && romanClean.toLowerCase() != lowerText) {
          updated[idx] = line.withLayers(pronunciation: romanClean);
        }
      }
    }

    // Chinese / Korean: uses the lightweight TextRomanizer (~200 KB).
    if (otherCjkIndices.isNotEmpty) {
      Future<List<LyricLine>> romanizeOther() async {
        await _ensureTextRomanizer();
        final out = List<LyricLine>.from(updated);
        for (final idx in otherCjkIndices) {
          out[idx] = _romanize(out[idx], songLang);
        }
        return out;
      }

      final withOther = _needsIsolate(updated)
          ? await Isolate.run(romanizeOther)
          : await romanizeOther();
      for (final idx in otherCjkIndices) {
        updated[idx] = withOther[idx];
      }
    }

    return Lyrics(
      lines: [for (final line in updated) _withoutDuplicates(line)],
      synced: lyrics.synced,
      language: songLang,
      translationLanguage: lyrics.translationLanguage,
      translationEngine: lyrics.translationEngine,
    );
  }

  /// The translation pass over words that already carry their readings.
  ///
  /// Split from [enrich] so a pane can draw [addPronunciation]'s answer at once
  /// and fold this one in when it lands.
  Future<Lyrics> translate(Lyrics lyrics, {String? targetLanguage}) async {
    if (lyrics.isEmpty) return lyrics;
    final songLang = lyrics.language ?? detectLanguage(lyrics.lines);
    final targetLang = targetLanguage ?? resolveTargetLanguage();
    // Identify lines that actually need a translation
    final indicesToTranslate = <int>[];
    final textsToTranslate = <String>[];
    final lines = List<LyricLine>.from(lyrics.lines);
    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      final trimmed = line.text.trim();
      final lowerText = trimmed.toLowerCase();
      if (trimmed.isEmpty) continue;

      if (line.translation != null) {
        // Strip if duplicate of text or pronunciation
        final transLower = line.translation!.trim().toLowerCase();
        if (transLower == lowerText ||
            transLower == line.pronunciation?.trim().toLowerCase()) {
          lines[i] = LyricLine(
            line.at,
            line.text,
            pronunciation: line.pronunciation,
          );
        } else {
          continue;
        }
      }

      // If line is already in target language, do not translate:
      // - English line and target is English:
      if (targetLang.startsWith('en') && !hasCjk(trimmed)) {
        continue;
      }
      // - Chinese line and target is Chinese:
      if (targetLang.startsWith('zh') &&
          _hanziRegex.hasMatch(trimmed) &&
          !_kanaRegex.hasMatch(trimmed) &&
          !_hangulRegex.hasMatch(trimmed)) {
        continue;
      }

      indicesToTranslate.add(i);
      textsToTranslate.add(trimmed);
    }

    if (textsToTranslate.isEmpty) {
      return Lyrics(
        lines: lines,
        synced: lyrics.synced,
        language: songLang,
        // Nothing was generated, so the row keeps whatever translation it
        // already had (its language, and the engine that wrote it).
        translationLanguage: lyrics.translationLanguage,
        translationEngine: lyrics.translationEngine,
      );
    }

    // Batch translate
    final batch = await _translateBatch(textsToTranslate, targetLang);
    final finalLines = lines;
    var applied = 0;
    for (var i = 0; i < indicesToTranslate.length; i++) {
      final index = indicesToTranslate[i];
      final original = textsToTranslate[i].trim().toLowerCase();
      final translated = batch.lines[i]?.trim();
      if (translated != null &&
          translated.isNotEmpty &&
          translated.toLowerCase() != original &&
          translated.toLowerCase() !=
              finalLines[index].pronunciation?.trim().toLowerCase()) {
        finalLines[index] = finalLines[index].withLayers(
          translation: translated,
        );
        applied++;
      }
    }

    // A line that already carried a translation is not evidence this batch
    // worked: only a line this pass filled counts as a landing. Claiming the
    // engine off an old line would cache another engine's layer as this one's
    // and never ask again.
    final landed = applied > 0;
    return Lyrics(
      lines: finalLines,
      synced: lyrics.synced,
      language: songLang,
      // Only claim the language (and the engine) when a translation actually
      // landed: a batch that failed should not mark the row as translated.
      translationLanguage: landed ? targetLang : lyrics.translationLanguage,
      translationEngine: landed ? batch.engine : lyrics.translationEngine,
    );
  }

  /// Re-runs only the translation pass over [lyrics], replacing every layer
  /// this app generated with one in [targetLanguage] and the current engine's
  /// voice.
  ///
  /// Used when the stored layer came from another engine: the words and their
  /// readings are already there and are kept, so switching translators costs
  /// one translation request, not another lyric lookup.
  Future<Lyrics> retranslate(Lyrics lyrics, {String? targetLanguage}) async {
    if (lyrics.isEmpty) return lyrics;
    final retranslated = await translate(
      Lyrics(
        lines: [
          for (final line in lyrics.lines)
            line.translation == null
                ? line
                : LyricLine(
                    line.at,
                    line.text,
                    pronunciation: line.pronunciation,
                  ),
        ],
        synced: lyrics.synced,
        language: lyrics.language,
      ),
      targetLanguage: targetLanguage ?? resolveTargetLanguage(),
    );
    // Pulsar did not answer — offline, refused, expired token. The stored
    // layer is still readable, and losing it would make a bad connection cost
    // the reader their translation; the stale engine stays labelled, so the
    // re-translation is tried again on the next play.
    final landed = retranslated.lines.any((line) => line.translation != null);
    return landed ? retranslated : lyrics;
  }
}
