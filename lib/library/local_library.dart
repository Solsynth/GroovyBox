/// The library this device owns: audio files imported into one of its Local
/// Files folders.
///
/// It is a [LibrarySource] like any server, so browsing, search, albums and the
/// play history see local files through the same paths they see a Subsonic or
/// Jellyfin response — no screen knows the difference. Unlike a server it is a
/// stored connection the user creates, so its folder and its name are theirs;
/// a device can have several, one per folder.
library;

import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

import '../data/local/library_database.dart';
import 'lyrics.dart';
import 'models.dart';
import 'source.dart';
import 'track_identity.dart';

/// The directory the source joins: relative ids from the database resolve
/// against it.
class LocalLibrarySource extends LibrarySource implements SimilarSource {
  LocalLibrarySource({
    required this.database,
    String? directory,
    SourceConfig? config,
  }) : directory = config?.baseUrl ?? directory ?? '',
       _config =
           config ??
           SourceConfig(
             id: kLocalSourceId,
             kind: LibraryKind.local,
             baseUrl: directory ?? '',
             displayName: LibraryKind.local.label,
           );

  final LibraryDatabase database;

  /// Where imported files live. Absolute, so a `file:` URI can be built
  /// without an await; the ids stored in the database are relative to it, so
  /// the folder moving does not invalidate them.
  final String directory;

  final SourceConfig _config;

  @override
  SourceConfig get config => _config;

  /// A library the user never renamed follows the app's language; a chosen
  /// folder's name is its own.
  @override
  String get displayName {
    final name = config.displayName.trim();
    return name.isEmpty ? LibraryKind.local.label : name;
  }

  /// The absolute path of an imported file.
  File fileOf(LibrarySong song) => File(p.join(directory, song.id));

  LibrarySong _songOf(LocalFileRow row) => LibrarySong(
    sourceId: id,
    id: row.path,
    title: row.title,
    artist: row.artist,
    // The local source groups artists by their lowercase individual name, and
    // the artist page addresses that group with it — the name *is* the id here.
    artistId: splitArtistNames(row.artist).firstOrNull?.toLowerCase(),
    album: row.album,
    albumId: row.albumKey,
    artId: row.artPath,
    duration: Duration(milliseconds: row.durationMs),
    track: row.trackNumber,
    discNumber: row.discNumber,
    year: row.year,
    genre: row.genre,
  );

  Future<List<LocalFileRow>> _rows() => database.localFileRows(id);

  /// Every imported song in one read, used by a reindex to restore the local
  /// index from rows it did not have to parse tags for again.
  Future<List<LibrarySong>> allSongs() async => [
    for (final row in await _rows()) _songOf(row),
  ];

  @override
  Future<LibraryAlbum?> album(String albumId) async {
    final members = [
      for (final row in await _rows())
        if (row.albumKey == albumId) row,
    ];
    if (members.isEmpty) return null;
    return _albumOf(members);
  }

  @override
  Future<List<LibrarySong>> albumSongs(String albumId) async => [
    for (final row in await _rows())
      if (row.albumKey == albumId) _songOf(row),
  ];

  @override
  Future<List<LibraryAlbum>> albums({int limit = 60, int offset = 0}) async {
    final albums = _albumsOf(await _rows())
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return albums.skip(offset).take(limit).toList();
  }

  @override
  Future<List<LibraryAlbum>> recentlyAdded({int limit = 50}) async {
    final rows = [...await _rows()]
      ..sort((a, b) => b.addedAt.compareTo(a.addedAt));
    final seen = <String>{};
    final albums = <LibraryAlbum>[];
    for (final row in rows) {
      final key = row.albumKey;
      if (key == null || !seen.add(key)) continue;
      final album = await this.album(key);
      if (album != null) albums.add(album);
      if (albums.length >= limit) break;
    }
    return albums;
  }

  @override
  Future<List<LibraryArtist>> artists() async {
    final rows = await _rows();
    final grouped = <String, List<LocalFileRow>>{};
    final displayNames = <String, String>{};
    for (final row in rows) {
      for (final name in splitArtistNames(row.artist)) {
        final key = name.toLowerCase();
        displayNames.putIfAbsent(key, () => name);
        grouped.putIfAbsent(key, () => []).add(row);
      }
    }
    return [
      for (final entry in grouped.entries)
        LibraryArtist(
          sourceId: id,
          id: entry.key,
          name: displayNames[entry.key] ?? entry.key,
          artId: entry.value
              .map((row) => row.artPath)
              .whereType<String>()
              .firstOrNull,
          albumCount: {
            for (final row in entry.value)
              if (row.albumKey != null) row.albumKey!,
          }.length,
        ),
    ];
  }

  @override
  Future<List<LibraryAlbum>> artistAlbums(String artistId) async {
    final rows = [
      for (final row in await _rows())
        if (splitArtistNames(row.artist)
            .any((name) => name.toLowerCase() == artistId))
          row,
    ];
    return _albumsOf(rows);
  }

  /// Playlists are the server's, not the app's; a local library has none.
  @override
  Future<List<LibraryPlaylist>> playlists() async => const [];

  @override
  Future<List<LibrarySong>> playlistSongs(String playlistId) async => const [];

  @override
  Future<List<LibrarySong>> search(String query, {int limit = 40}) async {
    final needle = query.trim().toLowerCase();
    if (needle.isEmpty) return const [];
    return [
      for (final row in await _rows())
        if (row.title.toLowerCase().contains(needle) ||
            (row.artist?.toLowerCase().contains(needle) ?? false) ||
            (row.album?.toLowerCase().contains(needle) ?? false))
          _songOf(row),
    ].take(limit).toList();
  }

  /// Imported files that share a genre, an artist or an album with [song].
  ///
  /// There is nobody to ask over the network, but the tags are right here:
  /// an imported track's neighbours are the files it was filed beside, which
  /// is the same question a server answers from its own analysis. Ranked by
  /// how much they share, so the same genre and artist wins over genre alone.
  @override
  Future<List<LibrarySong>> similarSongs(
    LibrarySong seed, {
    int limit = 30,
  }) async {
    final artist = seed.artist?.trim().toLowerCase();
    final album = seed.albumId;
    final genre = seed.genre?.trim().toLowerCase();
    final rows = [
      for (final row in await _rows())
        if (row.path != seed.id) row,
    ];
    int score(LocalFileRow row) {
      var shared = 0;
      if (genre != null &&
          genre.isNotEmpty &&
          row.genre?.trim().toLowerCase() == genre) {
        shared += 2;
      }
      if (artist != null &&
          artist.isNotEmpty &&
          row.artist?.trim().toLowerCase() == artist) {
        shared += 2;
      }
      if (album != null && album.isNotEmpty && row.albumKey == album) {
        shared += 3;
      }
      return shared;
    }

    final ranked = [
      for (final row in rows)
        if (score(row) > 0) (row: row, score: score(row)),
    ]..sort((a, b) => b.score.compareTo(a.score));
    return [for (final entry in ranked.take(limit)) _songOf(entry.row)];
  }

  @override
  Future<List<LibrarySong>> randomSongs({int size = 40}) async {
    final rows = [...await _rows()]..shuffle();
    return [for (final row in rows.take(size)) _songOf(row)];
  }

  /// Words in an imported file come from its tags, which the importer writes
  /// onto the canonical track; there is nobody to ask over the network.
  @override
  Future<Lyrics> lyrics(LibrarySong song) async => Lyrics.empty;

  @override
  Uri streamUri(LibrarySong song) => fileOf(song).uri;

  @override
  Uri? artworkUri(String? artId, {int size = 600}) {
    if (artId == null || artId.isEmpty) return null;
    return File(p.join(directory, artId)).uri;
  }

  /// Groups rows by the album key their tags produced.
  List<LibraryAlbum> _albumsOf(List<LocalFileRow> rows) {
    final grouped = <String, List<LocalFileRow>>{};
    for (final row in rows) {
      final key = row.albumKey;
      if (key == null) continue;
      grouped.putIfAbsent(key, () => []).add(row);
    }
    return [for (final members in grouped.values) _albumOf(members)];
  }

  LibraryAlbum _albumOf(List<LocalFileRow> members) {
    final first = members.first;
    final years = members.map((member) => member.year).whereType<int>();
    return LibraryAlbum(
      sourceId: id,
      id: first.albumKey ?? first.path,
      name: first.album ?? first.title,
      artist: first.albumArtist ?? first.artist,
      artId: members
          .map((member) => member.artPath)
          .whereType<String>()
          .firstOrNull,
      songCount: members.length,
      duration: members.fold(
        Duration.zero,
        (sum, member) => sum + Duration(milliseconds: member.durationMs),
      ),
      year: years.isEmpty ? null : years.reduce((a, b) => a < b ? a : b),
      genre: members
          .map((member) => member.genre)
          .whereType<String>()
          .firstOrNull,
    );
  }
}

/// A URL-safe key for the album a set of tags names.
///
/// The album detail route takes the id as a path segment, so the raw title
/// cannot be used. Album artist is part of the key because two records can
/// share a title.
String localAlbumKey({required String album, String? albumArtist}) =>
    _slug('${albumArtist ?? ''}\u0000$album');

String _slug(String value) {
  final normalized = value
      .trim()
      .toLowerCase()
      .replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), '-')
      .replaceAll(RegExp(r'^-+|-+$'), '');
  // `hashCode` is only stable within one process; the key is persisted, and a
  // key that changed on restart would split every album in two.
  final digest = md5.convert(utf8.encode(value)).toString().substring(0, 8);
  return normalized.isEmpty ? digest : '$normalized-$digest';
}
