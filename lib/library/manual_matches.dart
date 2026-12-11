import 'dart:convert';

import 'package:groovy_box/core/app.dart';
import 'package:groovy_box/library/models.dart';
import 'package:groovy_box/library/snapshot_cache.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// SharedPreferences keys for user-chosen manual match overrides across
/// tracks, albums and artists.
const manualSongMatchOverridesKey = 'manual_song_match_overrides';
const manualAlbumMatchOverridesKey = 'manual_album_match_overrides';
const manualArtistMatchOverridesKey = 'manual_artist_match_overrides';

/// Immutable snapshot of all persisted manual match overrides.
///
/// Each map is keyed by a stable string (see [ManualMatches.songKey],
/// [ManualMatches.albumKey], [ManualMatches.artistKey], and
/// [ManualMatches.cloudItemKey]) so a track in a playlist, an album, or an
/// artist whose automatic lookup picked the wrong edition or source stays
/// pinned to the exact entry the user chose.
class ManualMatchState {
  final Map<String, LibrarySong> songs;
  final Map<String, LibraryAlbum> albums;
  final Map<String, LibraryArtist> artists;

  const ManualMatchState({
    this.songs = const {},
    this.albums = const {},
    this.artists = const {},
  });

  ManualMatchState copyWith({
    Map<String, LibrarySong>? songs,
    Map<String, LibraryAlbum>? albums,
    Map<String, LibraryArtist>? artists,
  }) => ManualMatchState(
    songs: songs ?? this.songs,
    albums: albums ?? this.albums,
    artists: artists ?? this.artists,
  );
}

/// Reads persisted manual song match overrides, skipping any corrupt entry.
Map<String, LibrarySong> readManualSongMatchOverrides(SharedPreferences prefs) {
  final raw = prefs.getString(manualSongMatchOverridesKey);
  if (raw == null || raw.isEmpty) return const {};
  try {
    final decoded = jsonDecode(raw);
    if (decoded is! Map) return const {};
    final result = <String, LibrarySong>{};
    for (final entry in decoded.entries) {
      final value = entry.value;
      if (entry.key is String && value is Map) {
        try {
          result[entry.key as String] = LibrarySong.fromJson(
            Map<String, dynamic>.from(value),
          );
        } catch (_) {}
      }
    }
    return result;
  } on FormatException {
    return const {};
  }
}

/// Persists [overrides] under [manualSongMatchOverridesKey].
Future<void> writeManualSongMatchOverrides(
  SharedPreferences prefs,
  Map<String, LibrarySong> overrides,
) => prefs.setString(
  manualSongMatchOverridesKey,
  jsonEncode({
    for (final entry in overrides.entries) entry.key: entry.value.toJson(),
  }),
);

/// Reads persisted manual album match overrides, skipping any corrupt entry.
Map<String, LibraryAlbum> readManualAlbumMatchOverrides(
  SharedPreferences prefs,
) {
  final raw = prefs.getString(manualAlbumMatchOverridesKey);
  if (raw == null || raw.isEmpty) return const {};
  try {
    final decoded = jsonDecode(raw);
    if (decoded is! Map) return const {};
    final result = <String, LibraryAlbum>{};
    for (final entry in decoded.entries) {
      final value = entry.value;
      if (entry.key is String && value is Map) {
        try {
          result[entry.key as String] = SnapshotAlbumJson.fromSnapshotJson(
            Map<String, dynamic>.from(value),
          );
        } catch (_) {}
      }
    }
    return result;
  } on FormatException {
    return const {};
  }
}

/// Persists [overrides] under [manualAlbumMatchOverridesKey].
Future<void> writeManualAlbumMatchOverrides(
  SharedPreferences prefs,
  Map<String, LibraryAlbum> overrides,
) => prefs.setString(
  manualAlbumMatchOverridesKey,
  jsonEncode({
    for (final entry in overrides.entries)
      entry.key: entry.value.toSnapshotJson(),
  }),
);

/// Reads persisted manual artist match overrides, skipping any corrupt entry.
Map<String, LibraryArtist> readManualArtistMatchOverrides(
  SharedPreferences prefs,
) {
  final raw = prefs.getString(manualArtistMatchOverridesKey);
  if (raw == null || raw.isEmpty) return const {};
  try {
    final decoded = jsonDecode(raw);
    if (decoded is! Map) return const {};
    final result = <String, LibraryArtist>{};
    for (final entry in decoded.entries) {
      final value = entry.value;
      if (entry.key is String && value is Map) {
        try {
          result[entry.key as String] = SnapshotArtistJson.fromSnapshotJson(
            Map<String, dynamic>.from(value),
          );
        } catch (_) {}
      }
    }
    return result;
  } on FormatException {
    return const {};
  }
}

/// Persists [overrides] under [manualArtistMatchOverridesKey].
Future<void> writeManualArtistMatchOverrides(
  SharedPreferences prefs,
  Map<String, LibraryArtist> overrides,
) => prefs.setString(
  manualArtistMatchOverridesKey,
  jsonEncode({
    for (final entry in overrides.entries)
      entry.key: entry.value.toSnapshotJson(),
  }),
);

/// Manages user-chosen manual matches for songs, albums and artists across
/// connected libraries.
class ManualMatches extends Notifier<ManualMatchState> {
  static String songKey(String sourceId, String id) => 'song:$sourceId:$id';

  static String albumKey(String sourceId, String id) => 'album:$sourceId:$id';

  static String artistKey(String sourceId, String id) => 'artist:$sourceId:$id';

  /// Key for a cloud playlist item: prefers its catalog id so fixing one
  /// track fixes the same catalog item across playlists, falling back to the
  /// playlist item id when no catalog id is attached.
  static String cloudItemKey(
    String playlistId,
    String itemId,
    String? catalogId,
  ) => (catalogId != null && catalogId.isNotEmpty)
      ? 'catalog:$catalogId'
      : 'playlistItem:$playlistId:$itemId';

  SharedPreferences? _prefs() {
    try {
      return ref.read(sharedPreferencesProvider);
    } catch (_) {
      return null;
    }
  }

  @override
  ManualMatchState build() {
    final prefs = _prefs();
    if (prefs == null) return const ManualMatchState();
    return ManualMatchState(
      songs: Map.unmodifiable(readManualSongMatchOverrides(prefs)),
      albums: Map.unmodifiable(readManualAlbumMatchOverrides(prefs)),
      artists: Map.unmodifiable(readManualArtistMatchOverrides(prefs)),
    );
  }

  Future<void> setSongMatch(String key, LibrarySong song) async {
    final next = Map<String, LibrarySong>.of(state.songs)..[key] = song;
    state = state.copyWith(songs: Map.unmodifiable(next));
    final prefs = _prefs();
    if (prefs != null) {
      await writeManualSongMatchOverrides(prefs, next);
    }
  }

  Future<void> clearSongMatch(String key) async {
    if (!state.songs.containsKey(key)) return;
    final next = Map<String, LibrarySong>.of(state.songs)..remove(key);
    state = state.copyWith(songs: Map.unmodifiable(next));
    final prefs = _prefs();
    if (prefs != null) {
      await writeManualSongMatchOverrides(prefs, next);
    }
  }

  Future<void> setAlbumMatch(LibraryRef target, LibraryAlbum matched) async {
    final key = albumKey(target.sourceId, target.id);
    final next = Map<String, LibraryAlbum>.of(state.albums)..[key] = matched;
    state = state.copyWith(albums: Map.unmodifiable(next));
    final prefs = _prefs();
    if (prefs != null) {
      await writeManualAlbumMatchOverrides(prefs, next);
    }
  }

  Future<void> clearAlbumMatch(LibraryRef target) async {
    final key = albumKey(target.sourceId, target.id);
    if (!state.albums.containsKey(key)) return;
    final next = Map<String, LibraryAlbum>.of(state.albums)..remove(key);
    state = state.copyWith(albums: Map.unmodifiable(next));
    final prefs = _prefs();
    if (prefs != null) {
      await writeManualAlbumMatchOverrides(prefs, next);
    }
  }

  Future<void> setArtistMatch(LibraryRef target, LibraryArtist matched) async {
    final key = artistKey(target.sourceId, target.id);
    final next = Map<String, LibraryArtist>.of(state.artists)..[key] = matched;
    state = state.copyWith(artists: Map.unmodifiable(next));
    final prefs = _prefs();
    if (prefs != null) {
      await writeManualArtistMatchOverrides(prefs, next);
    }
  }

  Future<void> clearArtistMatch(LibraryRef target) async {
    final key = artistKey(target.sourceId, target.id);
    if (!state.artists.containsKey(key)) return;
    final next = Map<String, LibraryArtist>.of(state.artists)..remove(key);
    state = state.copyWith(artists: Map.unmodifiable(next));
    final prefs = _prefs();
    if (prefs != null) {
      await writeManualArtistMatchOverrides(prefs, next);
    }
  }
}

final manualMatchesProvider = NotifierProvider<ManualMatches, ManualMatchState>(
  ManualMatches.new,
);

/// Resolves [song] through any active manual song match override whose target
/// source is still in [connectedSourceIds] (or unconditionally when
/// [connectedSourceIds] is empty).
LibrarySong applyManualSongMatch(
  LibrarySong song,
  Map<String, LibrarySong> overrides, {
  Set<String> connectedSourceIds = const {},
}) {
  if (overrides.isEmpty || song.sourceId.isEmpty) return song;
  final matched = overrides[ManualMatches.songKey(song.sourceId, song.id)];
  if (matched == null) return song;
  if (connectedSourceIds.isNotEmpty &&
      !connectedSourceIds.contains(matched.sourceId)) {
    return song;
  }
  return matched;
}
