/// Choosing which catalogue row is the recording a lyrics lookup is about,
/// and how much each source is trusted when several have an answer.
///
/// A search answers by relevance, not identity: the service may spell the
/// title with an edition suffix the playing library drops, credit the act in
/// another script, or list a translated title. The rules here are looser than
/// the catalog's storage identity ([TrackIdentity.matches]) on purpose, but
/// still refuse a row whose title and length say it is a different recording.
library;

import 'track_identity.dart';

/// One row's match, both as a ranking score and as a 0..1 confidence.
class LyricsMatch {
  /// Within one source, the better row has the higher score.
  final double score;

  /// How strongly the evidence says this is the requested recording.
  ///
  /// Used across sources: a source's [LyricsWeights] value is multiplied by
  /// the accuracy this confidence earns ([lyricsAccuracy]).
  final double confidence;

  const LyricsMatch({required this.score, required this.confidence});
}

/// Base trust in a source when two answers are equally accurate.
///
/// The order is the app's policy, not a fact about the services:
///
///   NetEase accurate > LRCLIB accurate = Apple Music accurate
///   > NetEase inaccurate > LRCLIB inaccurate > ...
///
/// An answer's final rank is `weight * accuracy`, so a weak NetEase match
/// still beats a weak LRCLIB one, while an accurate LRCLIB answer beats an
/// inaccurate NetEase one.
abstract final class LyricsWeights {
  static const netease = 5.0;
  static const lrclib = 4.0;
  static const appleMusic = 4.0;
  static const fleet = 3.0;
  static const library = 2.0;
  static const other = 2.0;
}

/// A match at or above this confidence is *accurate*; below it is
/// *inaccurate*. The two tiers are what keep the source order meaningful.
const lyricsAccurateConfidence = 0.75;

/// The accuracy multiplier a confidence earns: 1.0 accurate, 0.5 inaccurate.
double lyricsAccuracy(double confidence) =>
    confidence >= lyricsAccurateConfidence ? 1.0 : 0.5;

/// Matches [candidate] against [wanted], or null when it cannot be the same
/// recording.
///
/// [candidateTitles] carries the service's own aliases and translated titles
/// for the row, which its primary title may not spell the way the playing
/// library tags it.
///
/// By default the title must agree, either exactly after normalization or by
/// containment (`"Song - From the Film"` against `"Song"`). When [ignoreTitle]
/// is set — the NetEase rule — a title mismatch is not a veto and only costs
/// the small preference an agreeing title earns; the act and the length decide
/// whether the row is the recording. That is what lets a song NetEase files
/// under a translated name still contribute its (usually better timed) words.
///
/// When the service credits the act differently — a romanization, a
/// translation, a featured credit — the length has to agree within
/// [matchingDurationTolerance]; when the credits agree, a cross-service length
/// drift up to [copyDurationTolerance] is tolerated. A row with no length is
/// still accepted when its credit agrees, because a library that cannot say how
/// long a track is has not thereby said it is a different one.
LyricsMatch? matchLyrics(
  TrackIdentity wanted,
  TrackIdentity candidate, {
  Iterable<String?> candidateTitles = const [],
  bool ignoreTitle = false,
}) {
  final wantedTitle = wanted.titleKey;
  if (wantedTitle.isEmpty) return null;

  final titles = <String>{
    candidate.titleKey,
    for (final title in candidateTitles)
      if (title != null && title.trim().isNotEmpty) trackTitleKey(title),
  }..remove('');

  final exactTitle = titles.contains(wantedTitle);
  final looseTitle =
      !exactTitle &&
      titles.any(
        (title) => title.contains(wantedTitle) || wantedTitle.contains(title),
      );
  if (!ignoreTitle && !exactTitle && !looseTitle) return null;

  final actAgrees = wanted.couldBeSameAct(candidate);
  final knownDuration =
      wanted.duration > Duration.zero && candidate.duration > Duration.zero;
  int? gapMs;
  var durationFraction = 0.0;
  if (knownDuration) {
    gapMs = (candidate.duration - wanted.duration).abs().inMilliseconds;
    final tolerance = actAgrees
        ? copyDurationTolerance
        : matchingDurationTolerance;
    if (gapMs > tolerance.inMilliseconds) return null;
    durationFraction = 1.0 - gapMs / tolerance.inMilliseconds;
  }

  // Without a title to lean on (or with the credit disagreeing) the length has
  // to be known. An agreeing credit can stand on its own.
  if (!actAgrees && gapMs == null) return null;

  final titleScore = exactTitle
      ? (ignoreTitle ? 1.0 : 3.0)
      : looseTitle
      ? (ignoreTitle ? 0.5 : 1.5)
      : 0.0;
  final actScore = actAgrees ? 2.0 : 0.0;
  final albumAgrees =
      wanted.album != null &&
      candidate.album != null &&
      trackTitleKey(wanted.album!) == trackTitleKey(candidate.album!);

  final score =
      titleScore + actScore + durationFraction + (albumAgrees ? 0.5 : 0.0);

  var confidence = 0.0;
  if (exactTitle) {
    confidence += 0.2;
  } else if (looseTitle) {
    confidence += 0.1;
  }
  if (actAgrees) confidence += 0.7;
  // A known length is the strongest evidence after the credit; an unknown one
  // still leaves the credit's word, but not enough to call the row accurate.
  confidence += knownDuration ? 0.25 * durationFraction : 0.05;
  if (albumAgrees) confidence += 0.05;

  return LyricsMatch(
    score: score,
    confidence: confidence.clamp(0.0, 1.0).toDouble(),
  );
}

/// [matchLyrics]' score alone, for callers that only rank within one source.
double? lyricsMatchScore(
  TrackIdentity wanted,
  TrackIdentity candidate, {
  Iterable<String?> candidateTitles = const [],
  bool ignoreTitle = false,
}) => matchLyrics(
  wanted,
  candidate,
  candidateTitles: candidateTitles,
  ignoreTitle: ignoreTitle,
)?.score;
