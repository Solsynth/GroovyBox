/// What other listeners contributed for a song: the shared half of the lyric
/// picker.
///
/// The local library keeps one answer per track. This reads the fleet's ranked
/// suggestions for the recording the track resolves to, so a lyric somebody
/// else picked by hand is reachable without an LRCLIB search of one's own.
library;

import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../library/models.dart';
import '../library/providers.dart';
import '../library/source.dart';
import 'client.dart';
import 'fleet_lyrics.dart';
import 'lyrics.dart';
import 'models.dart';
import 'providers.dart';

/// What a suggestion lookup asks for: the recording's track key, so the
/// family key stays small and stable rather than dragging a whole song into
/// the cache key.
class LyricSuggestionRequest {
  const LyricSuggestionRequest({required this.trackKey, this.language});

  final String trackKey;
  final String? language;

  @override
  bool operator ==(Object other) =>
      other is LyricSuggestionRequest &&
      other.trackKey == trackKey &&
      other.language == language;

  @override
  int get hashCode => Object.hash(trackKey, language);
}

/// Other listeners' lyrics for one track key, best standing first.
///
/// Auto-disposed: the picker is the only reader, and a finished suggestion list
/// is not worth keeping past the sheet. An unreachable fleet is an empty list,
/// not an error card — the local chain still answers.
final lyricSuggestionsProvider =
    FutureProvider.autoDispose.family<List<LyricContribution>, LyricSuggestionRequest>(
  (ref, request) async {
    final client = ref.watch(pulsarClientProvider);
    final session = ref.read(pulsarSessionProvider).value;
    try {
      final item = await client.catalogForTrackKey(
        request.trackKey,
        session: session,
      );
      if (item == null) return const [];
      final ownLanguage = await client.lyricSuggestions(
        item.id,
        language: request.language,
        session: session,
      );
      if (ownLanguage.isNotEmpty || request.language == null) {
        return ownLanguage;
      }
      // Nobody contributed in the reader's language. Being in another one is
      // exactly what the translation pass is for, so the rows are still worth
      // offering rather than showing an empty strip.
      return await client.lyricSuggestions(item.id, session: session);
    } on PulsarException {
      return const [];
    }
  },
);

/// The track key a song is shared under, or null when its source is no longer
/// connected — a queue row from a removed server has no fleet identity.
String? lyricSuggestionKeyOf(
  LibrarySong song,
  Map<String, LibrarySource> sources,
) => pulsarTrackKey(song, sources);

/// The fleet as a lyrics source in the automatic chain.
///
/// The track key is resolved from the request's source and id — the same
/// identity [pulsarTrackKey] mints for every catalog write — so a lookup the
/// resolver started for a library row needs nothing a share link would not
/// already carry.
final fleetLyricsSourceProvider = Provider<FleetLyricsSource>((ref) => FleetLyricsSource(
  client: ref.watch(pulsarClientProvider),
  trackKeyFor: (song) {
    final sources = ref.read(librarySourceByIdProvider);
    final source = sources[song.sourceId];
    if (source == null) return null;
    return pulsarTrackKey(
      LibrarySong(
        sourceId: song.sourceId,
        id: song.id,
        title: song.title,
        artist: song.artist,
        album: song.album,
        duration: song.duration,
      ),
      sources,
    );
  },
  sessionFor: () => ref.read(pulsarSessionProvider).value,
));
