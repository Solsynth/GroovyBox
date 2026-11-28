/// Where a song's lyrics come from, and how competing answers are ranked.
///
/// A stored answer wins outright; everything else competes. A timed lyric
/// always beats a plain one, because a pane can follow timed lines and can only
/// scroll a block. Within a tier the rank is `weight * accuracy`
/// ([LyricsWeights]): an accurate NetEase answer leads, an accurate LRCLIB or
/// Apple Music answer follows, and their inaccurate answers come after. That
/// is why a weak NetEase row still beats a weak LRCLIB one, while an accurate
/// LRCLIB answer beats an inaccurate NetEase one.
///
/// Sources are asked heaviest first and the chain stops as soon as the best
/// timed answer in hand cannot be beaten. A stored answer is remembered under
/// the source that actually won, including "nobody has it", so a replay never
/// walks the network again. Nothing here throws: a lyrics pane with no words is
/// a normal state, and a dead server must not turn it into an error card.
library;

import 'catalog.dart';
import 'lyrics.dart';
import 'lyrics_enricher.dart';
import 'lyrics_match.dart';
import 'lyrics_query.dart';
import 'lyrics_store.dart';
import 'source.dart';

/// Resolves one song's lyrics through the local library and then the network.
///
/// Storage is keyed by the canonical track, not by the `(source, id)` pair a
/// request carries: a second server with the same song, or the same server
/// after a re-tag, finds the words that were already fetched.
class LyricsResolver {
  LyricsResolver({
    required this.catalog,
    required this.store,
    required this.queries,
    this.queriesFor,
    this.sourceFor,
    LyricsEnricher? enricher,
    this.enricherFor,
  }) : _enricher = enricher; // ignore: prefer_initializing_formals

  /// A fixed enricher, for tests and for the guest engine. Null in the app,
  /// where [enricherFor] builds one per lookup.
  final LyricsEnricher? _enricher;

  /// Builds the enricher for one lookup — normally one that carries the
  /// account's Pulsar translator. Read per call rather than captured, so
  /// signing in mid-session joins the next lookup without the long-lived
  /// resolver being rebuilt.
  final Future<LyricsEnricher> Function()? enricherFor;

  /// The enricher this lookup uses.
  Future<LyricsEnricher> resolveEnricher() async =>
      _enricher ?? await enricherFor?.call() ?? LyricsEnricher();

  /// Null when the local database could not be opened. Lyrics still resolve;
  /// they are simply fetched again on every play.
  final LibraryCatalog? catalog;
  final LyricsStore? store;

  /// Services that can find words for a song they do not hold, asked in order
  /// after the library. LRCLIB is always first; a connected account that can
  /// answer the same question follows it, so a NetEase-only listener still
  /// gets lyrics for a local file.
  ///
  /// Called per lookup rather than captured: an account connected mid-session
  /// must join the chain without the long-lived resolver being rebuilt.
  final List<LyricsQuerySource> Function() queries;

  /// Optional per-song override that reorders [queries] for the currently
  /// playing source (e.g. preferring Pulsar right after Apple Music, or
  /// NetEase right after NetEase).
  final List<LyricsQuerySource> Function(LyricsRequest song)? queriesFor;
  final LibrarySource? Function(String sourceId)? sourceFor;

  /// The library's answer, or null when it has none or cannot be reached.
  Future<Lyrics?> _fromLibrary(LyricsRequest song) async {
    final source = sourceFor?.call(song.sourceId);
    if (source == null) return null;
    try {
      final lyrics = await source.lyrics(song.stub);
      return lyrics.isEmpty ? null : lyrics;
    } catch (_) {
      return null;
    }
  }

  /// The track the request is about, or null when nothing can be stored.
  Future<int?> _trackId(LyricsRequest song) async {
    final database = catalog;
    if (database == null) return null;
    try {
      return await database.requestTrackId(song);
    } catch (_) {
      // A database that refuses a write must not cost the user their lyrics.
      return null;
    }
  }

  /// The song's words and their readings, never failing and never null.
  ///
  /// Deliberately no translation: the words come from a stored row or one
  /// network lookup, while a translation is a second round trip (or an LLM
  /// completion) that can take seconds. A pane draws this at once and folds
  /// [translate]'s answer in when it lands.
  ///
  /// [refresh] skips the stored answer for this call: the user asked for the
  /// lyrics again because the ones on screen are wrong.
  Future<Lyrics> resolve(LyricsRequest song, {bool refresh = false}) async {
    final enricher = await resolveEnricher();
    final trackId = await _trackId(song);

    if (!refresh && trackId != null) {
      // Read without a language: which language the layers are in is the
      // translation pass's business, and a row whose translation is missing
      // or stale still holds the right words.
      final stored = await store?.read(trackId);
      if (stored != null) {
        if (enricher.needsLayers(stored.lyrics)) {
          final withReadings = await enricher.addPronunciation(stored.lyrics);
          await store?.write(
            trackId,
            withReadings,
            origin: stored.origin,
            remoteId: stored.remoteId,
          );
          return withReadings;
        }
        return stored.lyrics;
      }
    }

    Future<void> remember(
      Lyrics lyrics,
      LyricsOrigin origin, {
      int? remoteId,
    }) async {
      if (trackId == null) return;
      await store?.write(trackId, lyrics, origin: origin, remoteId: remoteId);
    }

    final library = await _fromLibrary(song);
    final candidates = <_LyricsCandidate>[];
    if (library != null) {
      candidates.add(
        _LyricsCandidate(
          hit: LyricsHit(lyrics: library, origin: LyricsOrigin.library),
          weight: _libraryWeight(song),
          order: -1,
        ),
      );
    }

    // Sources are asked heaviest first, so the answer most likely to win is in
    // hand before the rest of the chain costs a round trip. The order is a
    // preference only: `weight * accuracy` still compares every answer.
    final sources = _byWeightDescending(queriesFor?.call(song) ?? queries());
    var allSettled = true;
    for (var index = 0; index < sources.length; index++) {
      final query = sources[index];
      final found = await query.findLyrics(song);
      if (!found.settled) allSettled = false;
      final hit = found.result;
      if (hit != null) {
        candidates.add(
          _LyricsCandidate(hit: hit, weight: query.weight, order: index),
        );
      }

      // A timed answer is the one the pane can follow. Once it is better than
      // anything a remaining source could reach, the chain can stop.
      final timed = _bestCandidate(candidates, synced: true);
      if (timed == null) continue;
      var remainingMax = 0.0;
      for (var rest = index + 1; rest < sources.length; rest++) {
        if (sources[rest].weight > remainingMax) {
          remainingMax = sources[rest].weight;
        }
      }
      if (timed.score >= remainingMax) break;
    }

    // A timed answer always leads. When nothing timed exists, the library's
    // own plain block still wins over another service's plain one: it belongs
    // to the track that is playing, while a remote block may be another
    // version's words. Only then does the weighted rank choose among plains.
    final best =
        _bestCandidate(candidates, synced: true) ??
        _libraryPlainCandidate(candidates) ??
        _bestCandidate(candidates, synced: false);
    if (best != null) {
      final withReadings = await enricher.addPronunciation(best.hit.lyrics);
      await remember(withReadings, best.hit.origin, remoteId: best.hit.id);
      return withReadings;
    }

    // Only a miss every service confirmed is worth remembering; one that could
    // not be reached must be asked again on the next play.
    if (allSettled && sources.isNotEmpty) {
      await remember(Lyrics.empty, LyricsOrigin.none);
    }
    return Lyrics.empty;
  }

  /// The winning answer among [candidates] in one sync tier.
  ///
  /// A timed answer always beats a plain one, whatever their scores: a pane
  /// can follow timed lines and can only scroll a block. Inside a tier the
  /// rank is [LyricsWeights] times [LyricsHit.accuracy]. Ties go to the more
  /// accurate answer, then to the earlier source in the chain (and the
  /// playing library before any of them).
  static _LyricsCandidate? _bestCandidate(
    List<_LyricsCandidate> candidates, {
    required bool synced,
  }) {
    _LyricsCandidate? best;
    for (final candidate in candidates) {
      if (candidate.hit.lyrics.synced != synced) continue;
      if (best == null || candidate.beats(best)) best = candidate;
    }
    return best;
  }

  /// The playing library's own plain block, when it has one.
  static _LyricsCandidate? _libraryPlainCandidate(
    List<_LyricsCandidate> candidates,
  ) {
    for (final candidate in candidates) {
      if (candidate.hit.origin == LyricsOrigin.library &&
          !candidate.hit.lyrics.synced) {
        return candidate;
      }
    }
    return null;
  }

  /// The query sources ordered by weight, keeping their relative order on a
  /// tie.
  static List<LyricsQuerySource> _byWeightDescending(
    List<LyricsQuerySource> sources,
  ) {
    final indexed = sources.indexed.toList();
    indexed.sort((a, b) {
      final byWeight = b.$2.weight.compareTo(a.$2.weight);
      return byWeight != 0 ? byWeight : a.$1.compareTo(b.$1);
    });
    return [for (final entry in indexed) entry.$2];
  }

  /// The base trust of the playing library's own answer.
  ///
  /// A NetEase track's `/lyric` is the same service a lookup would ask, and
  /// Apple Music's TTML is the store's own text; everything else is a
  /// library's plain copy and ranks below the lookup services.
  double _libraryWeight(LyricsRequest song) {
    final kind = sourceFor?.call(song.sourceId)?.config.kind;
    return switch (kind) {
      LibraryKind.netease => LyricsWeights.netease,
      LibraryKind.appleMusic => LyricsWeights.appleMusic,
      _ => LyricsWeights.library,
    };
  }

  /// The translation layer for what [resolve] put on screen.
  ///
  /// A stored layer in [languageCode] from this device's engine is served as
  /// is; anything else costs one translation pass, written back to the row so
  /// the next play is answered from the cache. Returns [lyrics] untouched when
  /// there was nothing to do, and declines to drop an existing layer when
  /// neither engine answers.
  Future<Lyrics> translate(
    LyricsRequest song,
    Lyrics lyrics, {
    String? languageCode,
  }) async {
    if (lyrics.isEmpty) return lyrics;
    final enricher = await resolveEnricher();
    final targetLang = languageCode == null
        ? null
        : LyricsEnricher.targetLanguageFor(languageCode);
    if (!enricher.needsTranslation(
      lyrics,
      targetLanguage: targetLang,
      engine: enricher.engine,
    )) {
      return lyrics;
    }
    // A layer from another language or another engine is replaced, not filled
    // in: `translate` leaves a translated line alone, which would let the old
    // engine's sentence survive the switch.
    final stale = enricher.translationIsStale(
      lyrics,
      targetLanguage: targetLang,
      engine: enricher.engine,
    );
    final translated = stale
        ? await enricher.retranslate(lyrics, targetLanguage: targetLang)
        : await enricher.translate(lyrics, targetLanguage: targetLang);
    final trackId = await _trackId(song);
    if (trackId == null) return translated;
    // The stored row decides the origin: a translation must never turn a
    // hand-picked lyric into an automatic one.
    final stored = await store?.read(trackId);
    if (stored == null) return translated;
    await store?.write(
      trackId,
      translated,
      origin: stored.origin,
      remoteId: stored.remoteId,
    );
    return translated;
  }

  /// Forgets one song so the next play asks the network again.
  Future<void> forget(LyricsRequest song) async {
    final trackId = await _trackId(song);
    if (trackId != null) await store?.remove(trackId);
  }

  /// Stores the lyrics the user chose by hand for [song], displacing whatever
  /// was there: an automatic fetch must never overwrite a deliberate choice.
  ///
  /// [languageCode] feeds the translation pass, so picking a lyric writes the
  /// same enriched rows a play-time fetch would have.
  Future<Lyrics> adopt(
    LyricsRequest song,
    Lyrics lyrics, {
    String? languageCode,
  }) async {
    final enricher = await resolveEnricher();
    final trackId = await _trackId(song);
    final targetLang = languageCode == null
        ? null
        : LyricsEnricher.targetLanguageFor(languageCode);
    final enriched = await enricher.enrich(lyrics, targetLanguage: targetLang);
    if (trackId != null) {
      await store?.write(trackId, enriched, origin: LyricsOrigin.manual);
    }
    return enriched;
  }
}

/// One answer in the resolver's rank: what it says, which source said it, and
/// how much that source and its match are worth.
class _LyricsCandidate {
  final LyricsHit hit;
  final double weight;
  final int order;

  const _LyricsCandidate({
    required this.hit,
    required this.weight,
    required this.order,
  });

  double get score => weight * hit.accuracy;

  bool beats(_LyricsCandidate other) {
    if (score != other.score) return score > other.score;
    if (hit.accuracy != other.hit.accuracy) {
      return hit.accuracy > other.hit.accuracy;
    }
    return order < other.order;
  }
}
