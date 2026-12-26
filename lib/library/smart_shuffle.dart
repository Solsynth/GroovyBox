/// The smart shuffle: what to play next, drawn from the tracks this device
/// loves, holds and is being recommended, arranged by genre and mood.
///
/// Pure planning, no Riverpod and no database: the caller hands over what it
/// knows, and this decides the queue and the groups. Keeping it a function
/// makes the interview rules (score, dedupe, artist spacing) testable without
/// a library or a fake adapter.
library;

import 'dart:math';

import 'models.dart';
import 'track_identity.dart';

/// The feel of a genre, for the grouping the page shows.
///
/// Five buckets rather than a taxonomy: the point is to mix a queue out of
/// different moods, and a listener recognises "chill" and "energetic" far
/// faster than a sub-genre they would have to read.
enum ShuffleMood { energetic, chill, melancholy, romantic, focus, festive }

/// A genre's mood. Matched on the genre's words, because services spell their
/// genres differently ("R&B/Soul", "Alternative Rock", "Lo-Fi Hip Hop").
///
/// Order matters: a compound genre takes the first bucket that names it, so
/// "Holiday Rock" is festive before it is energetic and "Rock Ballad" is
/// melancholy before it is rock.
ShuffleMood? moodForGenre(String? genre) {
  final words = (genre ?? '').toLowerCase();
  if (words.isEmpty) return null;
  bool has(String stem) => words.contains(stem);

  // Checked in this order so a compound genre lands where its character is:
  // "Holiday Rock" is festive, "Ambient Techno" is chill, "Jazz Funk" is
  // chill rather than energetic.
  if (has('holiday') || has('christmas') || has('festive')) {
    return ShuffleMood.festive;
  }
  if (has('ambient') ||
      has('chill') ||
      has('lofi') ||
      has('lo-fi') ||
      has('downtempo') ||
      has('lounge') ||
      has('acoustic') ||
      has('folk') ||
      has('bossa') ||
      has('jazz') ||
      has('easy')) {
    return ShuffleMood.chill;
  }
  if (has('classical') ||
      has('instrumental') ||
      has('soundtrack') ||
      has('piano') ||
      has('meditation') ||
      has('new age')) {
    return ShuffleMood.focus;
  }
  // Ballads before rock: "Rock Ballad" is a sad song with a guitar, and a
  // listener grouping by mood would file it there.
  if (has('ballad') ||
      has('blues') ||
      has('sad') ||
      has('indie') ||
      has('gospel')) {
    return ShuffleMood.melancholy;
  }
  if (has('r&b') ||
      has('rnb') ||
      has('soul') ||
      has('romance') ||
      has('romantic') ||
      has('love') ||
      has('vocal')) {
    return ShuffleMood.romantic;
  }
  if (has('rock') ||
      has('metal') ||
      has('punk') ||
      has('electronic') ||
      has('edm') ||
      has('dance') ||
      has('house') ||
      has('techno') ||
      has('drum') ||
      has('hip hop') ||
      has('hip-hop') ||
      has('rap') ||
      has('pop') ||
      has('funk') ||
      has('upbeat')) {
    return ShuffleMood.energetic;
  }
  return null;
}

/// One recording the shuffle may consider, with what the device knows about
/// it. [plays] is the play history's count; [recentlyPlayed] keeps a track
/// from landing twice in a row across shuffles.
class ShuffleSeed {
  final LibrarySong song;
  final bool favourite;
  final bool recommended;
  final int plays;
  final bool recentlyPlayed;

  const ShuffleSeed({
    required this.song,
    this.favourite = false,
    this.recommended = false,
    this.plays = 0,
    this.recentlyPlayed = false,
  });

  String get fingerprint =>
      trackBaseFingerprint(title: song.title, artist: song.artist);
}

/// Which question a group answers: "what do I have in this genre" or "what
/// do I have for this mood".
enum ShuffleGroupKind { genre, mood }

/// One row the page draws: a name and the tracks that answer it.
class ShuffleGroup {
  final String title;
  final ShuffleGroupKind kind;
  final List<LibrarySong> songs;

  const ShuffleGroup({
    required this.title,
    required this.kind,
    required this.songs,
  });
}

/// The planned mix: the queue to hand the transport, and the groups to show.
class SmartShuffle {
  final List<LibrarySong> queue;
  final List<ShuffleGroup> groups;

  const SmartShuffle({this.queue = const [], this.groups = const []});

  bool get isEmpty => queue.isEmpty;
}

/// Plans a mix from [seeds].
///
/// The rules, in order:
/// - One copy of a recording: two libraries' copies are one song, and its
///   signals add up rather than competing.
/// - Balanced weight: hearts and recommendations lift a track, fresh/unheard
///   tracks get a discovery boost, while heavily overplayed or recently played
///   tracks incur fatigue so the mix doesn't keep replaying the same top songs.
/// - Weighted sampling: uses Efraimidis–Spirakis weighted sampling so higher-
///   weighted tracks are more likely to be picked without locking out deep cuts
///   or producing the same top-N list every session.
/// - Queue order: no two tracks by the same artist back to back while another
///   artist remains, so the shuffle does not become an album.
/// - Groups: all genres and moods with at least [minimumGroupSize] songs, the
///   largest first, capped — a view of the same selection, not a second queue.
SmartShuffle planSmartShuffle(
  List<ShuffleSeed> seeds, {
  int size = 60,
  int seed = 0,
  int minimumGroupSize = 3,
  int maxGenreGroups = 6,
  int maxMoodGroups = 3,
}) {
  if (seeds.isEmpty || size <= 0) return const SmartShuffle();
  final random = Random(seed);

  // Merge copies: the same recording named by two libraries is one entry,
  // and its signals add rather than compete. The copy seen first keeps the
  // song fields — they describe the same recording — so a merged row does not
  // rename itself by whichever link happened to be scanned last.
  final merged = <String, ShuffleSeed>{};
  for (final entry in seeds) {
    final song = entry.song;
    if (song.isRadio) continue;
    final key = entry.fingerprint;
    final existing = merged[key];
    merged[key] = ShuffleSeed(
      song: existing?.song ?? song,
      favourite: entry.favourite || (existing?.favourite ?? false),
      recommended: entry.recommended || (existing?.recommended ?? false),
      plays: (existing?.plays ?? 0) + entry.plays,
      recentlyPlayed:
          entry.recentlyPlayed || (existing?.recentlyPlayed ?? false),
    );
  }

  // Score each unique track with weighted random sampling (Efraimidis–Spirakis:
  // key = ln(u) / weight). Higher weight yields a less negative (larger) key
  // in expectation, while still letting fresh and less-played tracks break
  // into the mix on every draw.
  final scored = <_Scored>[
    for (final entry in merged.values)
      () {
        final weight = _weight(entry);
        // Clamp u away from 0 so log(u) is always finite.
        final u = random.nextDouble().clamp(1e-9, 1.0 - 1e-9);
        return _Scored(
          seed: entry,
          weight: weight,
          sortKey: log(u) / weight,
        );
      }(),
  ]..sort((a, b) => b.sortKey.compareTo(a.sortKey));

  // Take [size] tracks while preventing any single artist from dominating the
  // mix when other artists are available.
  final maxPerArtist = max(2, size ~/ 8);
  final artistCounts = <String, int>{};
  final picked = <_Scored>[];
  final overflow = <_Scored>[];
  for (final candidate in scored) {
    if (picked.length >= size) break;
    final artist = candidate.artistKey;
    final count = artist.isEmpty ? 0 : (artistCounts[artist] ?? 0);
    if (artist.isNotEmpty && count >= maxPerArtist) {
      overflow.add(candidate);
      continue;
    }
    picked.add(candidate);
    if (artist.isNotEmpty) artistCounts[artist] = count + 1;
  }
  // If artist capping left us short of [size], fill from overflow.
  for (final candidate in overflow) {
    if (picked.length >= size) break;
    picked.add(candidate);
  }

  // Running order: no artist repeats back to back whenever a valid
  // interleaving exists. Picking from the eligible artist with the most
  // remaining tracks (breaking ties by sampled order) avoids stranding
  // duplicate artists at the tail of the queue.
  final remaining = List<_Scored>.of(picked);
  final remainingByArtist = <String, int>{};
  for (final item in remaining) {
    remainingByArtist[item.artistKey] =
        (remainingByArtist[item.artistKey] ?? 0) + 1;
  }
  final selection = <_Scored>[];
  String? lastArtist;
  while (remaining.isNotEmpty) {
    _Scored? best;
    var bestCount = -1;
    for (final candidate in remaining) {
      if (candidate.artistKey == lastArtist) continue;
      final count = remainingByArtist[candidate.artistKey] ?? 0;
      if (count > bestCount) {
        best = candidate;
        bestCount = count;
      }
    }
    final pick = best ?? remaining.first;
    remaining.remove(pick);
    remainingByArtist[pick.artistKey] =
        (remainingByArtist[pick.artistKey] ?? 1) - 1;
    selection.add(pick);
    lastArtist = pick.artistKey;
  }

  final songs = [for (final entry in selection) entry.seed.song];
  return SmartShuffle(
    queue: songs,
    groups: _groups(
      songs,
      minimumGroupSize: minimumGroupSize,
      maxGenreGroups: maxGenreGroups,
      maxMoodGroups: maxMoodGroups,
    ),
  );
}

List<ShuffleGroup> _groups(
  List<LibrarySong> songs, {
  required int minimumGroupSize,
  required int maxGenreGroups,
  required int maxMoodGroups,
}) {
  final genres = <String, List<LibrarySong>>{};
  final moods = <ShuffleMood, List<LibrarySong>>{};
  for (final song in songs) {
    final genre = song.genre?.trim();
    if (genre != null && genre.isNotEmpty) {
      genres.putIfAbsent(genre, () => []).add(song);
    }
    final mood = moodForGenre(genre);
    if (mood != null) moods.putIfAbsent(mood, () => []).add(song);
  }

  final genreGroups = [
    for (final entry in genres.entries)
      if (entry.value.length >= minimumGroupSize)
        ShuffleGroup(
          title: entry.key,
          kind: ShuffleGroupKind.genre,
          songs: entry.value,
        ),
  ]..sort((a, b) => b.songs.length.compareTo(a.songs.length));

  final moodGroups = [
    for (final entry
        in (moods.entries.toList()
          ..sort((a, b) => b.value.length.compareTo(a.value.length))))
      if (entry.value.length >= minimumGroupSize)
        ShuffleGroup(
          // The page translates the mood; the group carries the bucket, not a
          // word, so the same plan works in any language.
          title: entry.key.name,
          kind: ShuffleGroupKind.mood,
          songs: entry.value,
        ),
  ];

  // Two caps, not one: a genre-rich library must not crowd the moods out, and
  // each list is already sorted by how much it has to say.
  return [
    ...genreGroups.take(maxGenreGroups),
    ...moodGroups.take(maxMoodGroups),
  ];
}

/// Desirability weight for weighted sampling.
///
/// Balances familiarity (hearts, recommendations) against freshness and
/// overplay fatigue: tracks played heavily lose weight instead of locking out
/// unplayed deep cuts and discoveries, and recently played tracks cool down
/// sharply.
double _weight(ShuffleSeed seed) {
  var weight = 10.0;
  if (seed.favourite) weight += 14.0;
  if (seed.recommended) weight += 12.0;
  if (seed.plays == 0) {
    // Freshness boost for unplayed tracks / deep cuts.
    weight += 6.0;
  } else if (seed.plays <= 3) {
    // Gentle familiarity lift without overplay bias.
    weight += 3.0;
  } else {
    // Overplay fatigue: heavily played tracks step aside so the mix rotates.
    weight -= min(seed.plays - 3, 15) * 1.4;
  }
  if (seed.recentlyPlayed) weight -= 18.0;
  return weight.clamp(1.0, 50.0);
}

class _Scored {
  final ShuffleSeed seed;
  final double weight;
  final double sortKey;

  const _Scored({
    required this.seed,
    required this.weight,
    required this.sortKey,
  });

  String get artistKey =>
      (seed.song.artist ?? seed.song.albumArtist ?? '').trim().toLowerCase();
}
