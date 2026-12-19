/// Title-based playback filters for tracks that are not the song itself.
///
/// Instrumental and off-vocal versions are real recordings and stay in the
/// album list, but a queue meant for listening should not stumble into a
/// karaoke or accompaniment take between the vocal tracks. Detection reads
/// the title only: metadata registries spell these versions inconsistently,
/// and the title is what the library shows beside the track.
library;

import 'models.dart';

final _latinMarker = RegExp(
  r'\b(?:instrumentals?|karaoke|inst|backing\s+tracks?|minus[\s-]+one|no\s+vocals?|without\s+vocals?)\b'
  r'|\boff[\s\-_.]*vocals?\b'
  r'|\bvocals?\s+off\b',
  caseSensitive: false,
);

// "无伴奏" (a cappella) is vocal, so an accompaniment marker right after it
// does not make the title an off-vocal take.
final _cjkMarkers = RegExp(
  r'(?<!无)伴奏'
  r'|纯音乐|純音樂|无人声|無人聲|消音|伴唱'
  r'|オフ[\s・]?ボーカル|インスト|カラオケ|ボーカルなし|ボーカル無し'
  r'|인스트루멘탈|오프보컬|반주|노래방',
);

/// Whether [title] names an instrumental, karaoke, accompaniment, or
/// off-vocal version of a track.
bool isInstrumentalOrOffVocalTitle(String title) {
  final trimmed = title.trim();
  if (trimmed.isEmpty) return false;
  if (_latinMarker.hasMatch(trimmed)) return true;
  return _cjkMarkers.hasMatch(trimmed);
}

/// [songs] without any track whose title marks it as instrumental or
/// off-vocal. Order is preserved.
List<LibrarySong> withoutInstrumentalTracks(Iterable<LibrarySong> songs) => [
  for (final song in songs)
    if (!isInstrumentalOrOffVocalTitle(song.title)) song,
];

/// [songs] with instrumental and off-vocal titles removed when [skip] is on.
/// When every track is one of those, the original list is returned so a
/// deliberate play command never becomes a silent no-op.
List<LibrarySong> playableTracks(
  Iterable<LibrarySong> songs, {
  required bool skip,
}) {
  final list = songs is List<LibrarySong> ? songs : songs.toList();
  if (!skip || list.isEmpty) return list;
  final filtered = withoutInstrumentalTracks(list);
  return filtered.isEmpty ? list : filtered;
}
