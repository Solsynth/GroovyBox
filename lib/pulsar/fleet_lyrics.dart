/// The fleet as a lyrics source: what other listeners contributed for the
/// recording a track resolves to.
///
/// This is the fourth rung of the chain, and the only one whose answers get
/// better over time — LRCLIB and NetEase answer with what they have, while this
/// answers with what listeners actually kept. A song no service carries can
/// still have words because somebody typed them, and the ranking is what makes
/// that copy belong to the recording instead of to one device.
library;

import 'package:dio/dio.dart';

import '../library/lyrics_match.dart';
import '../library/lyrics_query.dart';
import '../library/lyrics.dart';
import '../library/lyrics_store.dart';
import '../solarpass/models.dart';
import 'client.dart';
import 'models.dart';

/// Answers a lyrics lookup from the fleet's ranked contributions.
///
/// [trackKeyFor] maps the request to the identity the fleet files tracks
/// under: a [LyricsRequest] carries its source's own id, which is not what a
/// catalog row is keyed by.
class FleetLyricsSource implements LyricsQuerySource {
  FleetLyricsSource({
    required this._client,
    required this.trackKeyFor,
    this.sessionFor,
    this.language,
  });

  final PulsarClient _client;

  /// Maps a request to the identity the fleet files tracks under.
  final String? Function(LyricsRequest song) trackKeyFor;

  /// The signed-in session, read per lookup so a login mid-session joins.
  final OAuthSession? Function()? sessionFor;

  /// The reader's language, so a contribution in it is preferred. Null asks
  /// for the best standing in any language.
  final String? language;

  @override
  double get weight => LyricsWeights.fleet;

  @override
  Future<LyricsLookup> findLyrics(LyricsRequest song) async {
    final trackKey = trackKeyFor(song);
    if (trackKey == null) return LyricsLookup.missing;
    final session = sessionFor?.call();
    try {
      final item = await _client.catalogForTrackKey(trackKey, session: session);
      // No catalog record means nobody has contributed this recording yet.
      // That is an answer, not a failure: asking again on the next play would
      // walk the network for the same silence.
      if (item == null) return LyricsLookup.missing;
      final rows = await _client.lyricSuggestions(
        item.id,
        language: language,
        session: session,
      );
      // A ranked list with no rows is the same settled silence.
      if (rows.isEmpty) return LyricsLookup.missing;
      // The list arrives best-standing first, and timed rows outrank plain
      // ones inside that order. A timed contribution is the one to take; a
      // plain one is still better than nothing and is left as the fallback.
      final best = rows.firstWhere(
        (row) => row.synced,
        orElse: () => rows.first,
      );
      final lyrics = Lyrics(
        lines: decodeLyricLines(best.lines),
        synced: best.synced,
        language: best.language.isEmpty ? null : best.language,
        translationLanguage: best.translationLanguage,
        translationEngine: best.translationEngine,
      );
      if (lyrics.isEmpty) return LyricsLookup.missing;
      return LyricsLookup(
        // No `id`: the fleet numbers contributions with a UUID, and a stored
        // row's `remoteId` names the *service's* record — an LRCLIB row the
        // contributor happened to use is not this device's handle on it.
        result: LyricsHit(lyrics: lyrics, origin: LyricsOrigin.fleet),
        settled: true,
      );
    } on PulsarException {
      // Unreachable is not "no such lyric": caching it would blank the track
      // for a day on a bad connection.
      return LyricsLookup.unknown;
    } on DioException {
      return LyricsLookup.unknown;
    }
  }

  /// The manual picker's search over the fleet.
  ///
  /// The fleet indexes contributions by recording, not by text, so there is no
  /// free-text search to offer: returning null would read as "unreachable" and
  /// show a retry that can never succeed, so an honest empty list is the
  /// answer. The recording's own suggestions are still drawn by the sheet.
  @override
  Future<List<LyricsCandidate>?> searchLyrics(String query) async => const [];
}
