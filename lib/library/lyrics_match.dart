/// Choosing which catalogue row is the recording a lyrics lookup is about.
///
/// A search answers by relevance, not identity: the service may spell the
/// title with an edition suffix the playing library drops, credit the act in
/// another script, or list a translated title. The rules here are looser than
/// the catalog's storage identity ([TrackIdentity.matches]) on purpose, but
/// still refuse a row whose title and length say it is a different recording.
library;

import 'track_identity.dart';

/// A score for [candidate] as the row [wanted] describes, or null when it
/// cannot be that recording. Higher is better.
///
/// [candidateTitles] carries the service's own aliases and translated titles
/// for the row, which its primary title may not spell the way the playing
/// library tags it.
///
/// The title must agree, either exactly after normalization or by containment
/// (`"Song - From the Film"` against `"Song"`). When the service credits the
/// act differently — a romanization, a translation, a featured credit — the
/// length has to agree within [matchingDurationTolerance]; when the credits
/// agree, a cross-service length drift up to [copyDurationTolerance] is
/// tolerated. A row with no length is still accepted when its credit agrees,
/// because a library that cannot say how long a track is has not thereby said
/// it is a different one.
double? lyricsMatchScore(
  TrackIdentity wanted,
  TrackIdentity candidate, {
  Iterable<String?> candidateTitles = const [],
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
  if (!exactTitle && !looseTitle) return null;

  final actAgrees = wanted.couldBeSameAct(candidate);
  final knownDuration =
      wanted.duration > Duration.zero && candidate.duration > Duration.zero;
  int? gapMs;
  var durationScore = 0.0;
  if (knownDuration) {
    gapMs = (candidate.duration - wanted.duration).abs().inMilliseconds;
    final tolerance = actAgrees
        ? copyDurationTolerance
        : matchingDurationTolerance;
    if (gapMs > tolerance.inMilliseconds) return null;
    durationScore = 1.0 - gapMs / tolerance.inMilliseconds;
  }

  final double actScore;
  if (actAgrees) {
    actScore = 2.0;
  } else if (gapMs != null &&
      gapMs <= matchingDurationTolerance.inMilliseconds) {
    // Another script's spelling of the same act, with the title and length
    // already agreeing. The title keeps a cover from being taken for it when
    // the lengths happen to collide.
    actScore = 0.0;
  } else {
    return null;
  }

  final wantedAlbum = wanted.album == null ? '' : trackTitleKey(wanted.album!);
  final candidateAlbum = candidate.album == null
      ? ''
      : trackTitleKey(candidate.album!);
  final albumScore = wantedAlbum.isNotEmpty && candidateAlbum == wantedAlbum
      ? 0.5
      : 0.0;

  return (exactTitle ? 3.0 : 1.5) + actScore + durationScore + albumScore;
}
