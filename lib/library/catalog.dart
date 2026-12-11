/// The app's view of the local library: songs it has seen, the lyrics they
/// carry and how they have been played.
///
/// This is the only place that talks to [LibraryDatabase] about songs. A
/// source adapter still answers *where* a song lives; this decides what the
/// app remembers about it, so a future local-files source can join the same
/// rows as the servers do today.
library;

import 'package:drift/drift.dart';

import '../data/local/library_database.dart';
import 'lyrics.dart';
import 'models.dart';
import 'track_identity.dart';

/// What a play-history row needs to be listed and replayed: the track, one
/// source that can still serve it, and when it was last played.
mixin _PlayableTrack {
  TrackRow get track;

  /// Null once every source that had this song is gone. The row still exists —
  /// the history is worth keeping — but there is nowhere to stream it from.
  TrackLinkRow? get link;

  /// The song as a source would hand it over, or null when no source can.
  LibrarySong? get song {
    final served = link;
    if (served == null) return null;
    return LibrarySong(
      sourceId: served.sourceId,
      id: served.externalId,
      title: track.title,
      artist: track.artist,
      album: track.album,
      albumId: served.albumExternalId,
      artistId: served.artistExternalId,
      artId: served.artId,
      duration: Duration(milliseconds: track.durationMs),
      track: track.trackNumber,
      discNumber: track.discNumber,
      year: track.year,
      genre: track.genre,
      mbid: track.mbid,
    );
  }
}

/// One song the library has played, and when it last was.
class RecentPlay with _PlayableTrack {
  @override
  final TrackRow track;
  final DateTime playedAt;

  /// A source that can still serve it, for its artwork. Null once every
  /// source that had it is gone; the row is kept either way.
  @override
  final TrackLinkRow? link;

  const RecentPlay({required this.track, required this.playedAt, this.link});
}

/// One of the library's most played tracks.
class TopTrack with _PlayableTrack {
  @override
  final TrackRow track;
  final int plays;
  final Duration listened;
  @override
  final TrackLinkRow? link;

  const TopTrack({
    required this.track,
    required this.plays,
    required this.listened,
    this.link,
  });
}

/// One of the library's most played artists.
class TopArtist {
  final String name;
  final int plays;
  final Duration listened;

  const TopArtist({
    required this.name,
    required this.plays,
    required this.listened,
  });
}

/// How often a track has been played, and when it last was.
class PlayStats {
  final int count;
  final DateTime? lastPlayedAt;

  const PlayStats({required this.count, this.lastPlayedAt});

  static const none = PlayStats(count: 0);
}

/// Everything the stats page shows, read from the play history in one go.
class ListeningStats {
  final int plays;
  final int completedPlays;
  final Duration listened;

  /// Songs played at least once. One song played ten times counts once.
  final int distinctTracks;
  final List<TopTrack> topTracks;
  final List<TopArtist> topArtists;
  final List<RecentPlay> recent;

  /// Songs the local library knows, and how many of those no connected source
  /// can play any more.
  final int libraryTracks;
  final int orphaned;

  const ListeningStats({
    required this.plays,
    required this.completedPlays,
    required this.listened,
    required this.distinctTracks,
    required this.topTracks,
    required this.topArtists,
    required this.recent,
    required this.libraryTracks,
    required this.orphaned,
  });

  /// Nothing has played, or this device keeps no history.
  static const none = ListeningStats(
    plays: 0,
    completedPlays: 0,
    listened: Duration.zero,
    distinctTracks: 0,
    topTracks: [],
    topArtists: [],
    recent: [],
    libraryTracks: 0,
    orphaned: 0,
  );

  bool get isEmpty => plays == 0;
}

/// Writes and reads everything the app remembers about songs.
class LibraryCatalog {
  LibraryCatalog(this._db, {this.onLinksForgotten});

  final LibraryDatabase _db;

  /// Called with the external ids of every link a forgotten source dropped,
  /// so a sync can queue their tombstones. [syncId] is the identity the links
  /// travelled under, when the caller still knows it after the connection was
  /// removed. Null when nothing listens.
  final void Function(
    String sourceId,
    List<String> externalIds,
    String? syncId,
  )?
  onLinksForgotten;

  /// Adopts [song] as seen on its own source and returns its track id.
  Future<int> adopt(LibrarySong song) => _db.resolveTrack(
    TrackIdentity.of(song),
    sourceId: song.sourceId,
    externalId: song.id,
    albumExternalId: song.albumId,
    artistExternalId: song.artistId,
    artId: song.artId,
  );

  /// Adopts a page of songs in one transaction.
  ///
  /// Called after a library read, so the local library fills itself as the
  /// user browses rather than waiting for a full sync. Re-adopting is cheap:
  /// a song already linked is one update of metadata that is already there.
  Future<void> adoptAll(Iterable<LibrarySong> songs) async {
    if (songs.isEmpty) return;
    await _db.transaction(() async {
      for (final song in songs) {
        await adopt(song);
      }
    });
  }

  /// The track [song] already is, adopting it if this is the first sight.
  Future<int> trackIdOf(LibrarySong song) async =>
      await _db.trackIdForLink(song.sourceId, song.id) ?? await adopt(song);

  /// Every known playable link for [song]'s canonical track.
  Future<List<TrackLinkRow>> linksOfSong(LibrarySong song) async {
    final trackId = await trackIdOf(song);
    return _db.linksOf(trackId);
  }

  /// Every connected library's copy of [song]'s canonical track.
  ///
  /// This is the "other versions" answer: the same song as each source holds
  /// it, newest sighting first, so an album's own listing and a playlist's
  /// duplicate collapse into one entry per library. Copies whose source is
  /// no longer connected are returned too, marked unplayable, because the
  /// catalog still knows they exist and hiding them would make a lookup
  /// silently lie about how many copies there were.
  Future<List<TrackCopy>> copiesOfSong(
    LibrarySong song, {
    Set<String>? connectedSourceIds,
  }) async {
    final trackId = await trackIdOf(song);
    final links = await _db.linksOf(trackId);
    // One entry per library: an album's listing and a playlist's copy of the
    // same track are two links to one row, and the user wants one choice per
    // library, not one per sighting.
    final seen = <String>{};
    return [
      for (final link in links)
        if (seen.add(link.sourceId))
          TrackCopy(
            sourceId: link.sourceId,
            externalId: link.externalId,
            song: LibrarySong(
              sourceId: link.sourceId,
              id: link.externalId,
              title: song.title,
              artist: song.artist,
              album: song.album,
              albumId: link.albumExternalId,
              artistId: link.artistExternalId,
              artId: link.artId ?? song.artId,
              duration: song.duration,
              track: song.track,
              discNumber: song.discNumber,
              year: song.year,
              genre: song.genre,
              mbid: song.mbid,
            ),
            playable:
                connectedSourceIds == null ||
                connectedSourceIds.contains(link.sourceId),
          ),
    ];
  }

  /// Adopts the song a lyrics lookup is about. The request carries only what
  /// a lookup needs, so a row it creates has a title, maybe an artist, and no
  /// album id — the next full read fills the rest in.
  Future<int> adoptRequest(LyricsRequest song) => _db.resolveTrack(
    TrackIdentity.ofRequest(
      title: song.title,
      artist: song.artist,
      album: song.album,
      duration: song.duration,
    ),
    sourceId: song.sourceId,
    externalId: song.id,
  );

  /// The track [song] already is, adopting only what a lyrics request knows.
  Future<int> requestTrackId(LyricsRequest song) async =>
      await _db.trackIdForLink(song.sourceId, song.id) ??
      await adoptRequest(song);

  /// Records one play of [trackId].
  ///
  /// A play is written once, when a track is opened, and updated in place as
  /// it is listened to: [listened] and [completed] describe the latest
  /// position, so a skip after ten seconds is a row that says exactly that.
  Future<int> recordPlay({
    required int trackId,
    required String sourceId,
    required DateTime startedAt,
    Duration listened = Duration.zero,
    Duration position = Duration.zero,
    bool completed = false,
  }) => _db
      .into(_db.playEvents)
      .insert(
        PlayEventsCompanion.insert(
          trackId: trackId,
          sourceId: sourceId,
          startedAt: startedAt,
          listenedMs: Value(listened.inMilliseconds),
          positionMs: Value(position.inMilliseconds),
          completed: Value(completed),
          touchedAt: Value(DateTime.now()),
        ),
      );

  /// Updates the play that is still running, so an interrupted session leaves
  /// an honest row instead of the zero it was written with.
  Future<void> updatePlay(
    int playId, {
    required Duration listened,
    required Duration position,
    required bool completed,
  }) => (_db.update(_db.playEvents)..where((event) => event.id.equals(playId)))
      .write(
        PlayEventsCompanion(
          listenedMs: Value(listened.inMilliseconds),
          positionMs: Value(position.inMilliseconds),
          completed: Value(completed),
          touchedAt: Value(DateTime.now()),
        ),
      );

  /// Removes a play row that never actually started (e.g. playback failed).
  Future<void> deletePlay(int playId) => (_db.delete(
    _db.playEvents,
  )..where((event) => event.id.equals(playId))).go();

  Future<PlayStats> statsOf(int trackId) async => PlayStats(
    count: await _db.playCountOf(trackId),
    lastPlayedAt: await _db.lastPlayedAt(trackId),
  );

  /// The most recent plays, newest first, with the tracks they were of.
  Future<List<RecentPlay>> recentlyPlayed({int limit = 50}) async {
    final latest = await _db.latestPlays(limit: limit);
    if (latest.isEmpty) return const [];
    final tracks = await _db.tracksById(latest.map((play) => play.trackId));
    final links = await _db.preferredLinksOf(tracks.keys);
    return [
      for (final play in latest)
        if (tracks[play.trackId] case final track?)
          RecentPlay(
            track: track,
            playedAt: play.playedAt,
            link: links[track.id],
          ),
    ];
  }

  /// Everything the stats page shows, in one read.
  ///
  /// The lists are capped rather than paged: a stats page is a summary, and
  /// the top ten of anything is what a summary is for.
  Future<ListeningStats> listeningStats({
    int topTracks = 10,
    int topArtists = 6,
    int recent = 12,
  }) async {
    final totals = await _db.playTotals();
    final counts = await _db.playCountsByTrack(limit: topTracks);
    final artists = await _db.playCountsByArtist(limit: topArtists);
    final latest = await _db.latestPlays(limit: recent);
    final tracks = await _db.tracksById([
      ...counts.map((entry) => entry.trackId),
      ...latest.map((play) => play.trackId),
    ]);
    final links = await _db.preferredLinksOf(tracks.keys);
    final stats = await libraryCounts();

    return ListeningStats(
      plays: totals.plays,
      completedPlays: totals.completed,
      listened: totals.listened,
      distinctTracks: totals.tracks,
      topTracks: [
        for (final entry in counts)
          if (tracks[entry.trackId] case final track?)
            TopTrack(
              track: track,
              plays: entry.plays,
              listened: entry.listened,
              link: links[track.id],
            ),
      ],
      topArtists: [
        for (final entry in artists)
          TopArtist(
            name: entry.name,
            plays: entry.plays,
            listened: entry.listened,
          ),
      ],
      recent: [
        for (final play in latest)
          if (tracks[play.trackId] case final track?)
            RecentPlay(
              track: track,
              playedAt: play.playedAt,
              link: links[track.id],
            ),
      ],
      libraryTracks: stats.tracks,
      orphaned: stats.orphaned,
    );
  }

  /// How many songs the library knows, and how many of those no connected
  /// source can still play.
  Future<({int tracks, int orphaned})> libraryCounts() async =>
      (tracks: await _db.trackCount(), orphaned: await _db.orphanCount());

  /// Drops the links of a source that is no longer connected. Its tracks,
  /// lyrics and play history stay, so re-adding the same server — or adding a
  /// different one with the same songs — picks them up again by fingerprint.
  Future<void> forgetSource(String sourceId, {String? syncId}) async {
    // The pairs are read before the delete: a tombstone needs the source id
    // and the external id, and the rows that held them are about to go.
    final externalIds = await _db.externalIdsOfSource(sourceId);
    await _db.unlinkSource(sourceId);
    if (externalIds.isNotEmpty) {
      onLinksForgotten?.call(sourceId, externalIds, syncId);
    }
  }

  /// Forgets a Local Files library: its file rows and its track links.
  ///
  /// The files stay on disk — a chosen folder may hold music the user put
  /// there — and the canonical tracks, lyrics and play history stay, so
  /// re-adding the same folder adopts the songs again by fingerprint. No
  /// tombstones are queued: a local link names a file that never synced.
  Future<void> forgetLocalLibrary(String sourceId) async {
    await _db.deleteLocalFiles(sourceId);
    await _db.unlinkSource(sourceId);
  }

  /// Drops links whose item a complete reindex of [sourceId] no longer saw,
  /// returning how many were forgotten.
  ///
  /// The caller owns the "complete" claim: a whole-library enumeration makes
  /// it safe, while an album walk does not.
  Future<int> pruneLinks(String sourceId, Set<String> keep) =>
      _db.pruneLinks(sourceId, keep);

  /// Forgets canonical tracks that no connected source can serve any more.
  ///
  /// Used by a reindex after its links are rebuilt: a row left without a link
  /// names a song every library has lost, so its lyrics, plays and playlist
  /// entries go with it.
  Future<int> pruneOrphanTracks() => _db.pruneOrphanTracks();

  /// Empties the song index so a reindex can rebuild it from the sources.
  ///
  /// Local Files rows are left in place: the folder is their catalogue, and
  /// adopting those rows again is what makes a reset instant for local music.
  Future<({int tracks, int links})> clearSongIndex() => _db.clearSongIndex();

  /// Songs the app knows about, whether or not a source still serves them.
  Future<int> trackCount() => _db.trackCount();

  /// The cover each artist's own recordings already carry, keyed by the
  /// lowercased name the tags spell.
  ///
  /// The fallback for an artist listing whose service has no portrait for the
  /// act. Reading it costs one query over links this device already stored, and
  /// covers the case a single album's worth of the artist is on the device.
  Future<Map<String, ({String sourceId, String artId})>> artistCoversByName() =>
      _db.artistCoversByName();

  /// Tracks no currently connected source can reach.
  Future<int> orphanCount() => _db.orphanCount();

  /// Loads the persisted playback session, if any.
  Future<PlaybackSessionRow?> loadPlaybackSession() =>
      _db.loadPlaybackSession();

  /// Persists the active playback session.
  Future<void> savePlaybackSession({
    required String queueJson,
    int? currentIndex,
    int positionMs = 0,
    int durationMs = 0,
    bool shuffle = false,
    String repeatMode = 'off',
  }) => _db.savePlaybackSession(
    queueJson: queueJson,
    currentIndex: currentIndex,
    positionMs: positionMs,
    durationMs: durationMs,
    shuffle: shuffle,
    repeatMode: repeatMode,
  );

  /// Random playable tracks known to the local database.
  Future<List<LibrarySong>> randomTracks({int limit = 30}) =>
      _db.randomTracks(limit: limit);
}

/// Whether this device likes one track, and the playlists it owns itself.
///
/// Both live on the device rather than on the library that happens to serve
/// the track: the heart is the user's opinion, not a server's, and a playlist
/// made here must survive every connected server being swapped. A connected
/// source is told about the favourite afterwards, as a forwarding target.
extension FavouritesAndPlaylists on LibraryCatalog {
  /// The device's own answer for [song], or null when it has never been set.
  ///
  /// Reading adopts the song first, so a track the user has never browsed is
  /// still addressable — the heart must not be missing for a song that is
  /// playing but that no list happened to include.
  Future<bool?> favouriteOf(LibrarySong song) async {
    final trackId = await trackIdOf(song);
    final row = await _db.favouriteOf(trackId);
    return row?.favourite;
  }

  /// Writes the device's answer. The source is not consulted: it is told
  /// afterwards by whoever holds the capability.
  Future<void> setFavourite(LibrarySong song, {required bool value}) async {
    final trackId = await trackIdOf(song);
    await _db.setFavourite(trackId, favourite: value);
  }

  /// Every track this device likes, newest decision first.
  Future<List<FavouriteTrack>> favourites() async {
    final rows = await _db.allFavourites();
    return [for (final row in rows) await _favouriteOf(row)];
  }

  Future<FavouriteTrack> _favouriteOf(FavouriteTrackRow row) async {
    final track = await (_db.select(
      _db.tracks,
    )..where((t) => t.id.equals(row.trackId))).getSingle();
    final links = await _db.linksOf(row.trackId);
    return FavouriteTrack(
      track: track,
      link: links.isEmpty ? null : links.first,
      decidedAt: row.updatedAt,
    );
  }

  /// The device's own answer for one album or playlist, or null when it has
  /// never been set.
  Future<bool?> collectionFavouriteOf(CollectionFavouriteKey key) async {
    final row = await _db.collectionFavouriteOf(
      key.kind.value,
      key.sourceId,
      key.id,
    );
    return row == null ? null : true;
  }

  /// Writes the device's answer for one album or playlist.
  ///
  /// Clearing deletes the row; the fleet copy is forwarded by the caller,
  /// exactly as it is for a track. [decidedAt] lets a sync keep the account's
  /// own decision time instead of the moment this device happened to read it.
  Future<void> setCollectionFavourite(
    CollectionFavourite favourite, {
    required bool value,
    DateTime? decidedAt,
  }) => _db.setCollectionFavourite(
    CollectionFavouritesCompanion.insert(
      kind: favourite.kind.value,
      sourceId: favourite.sourceId,
      externalId: favourite.id,
      name: favourite.name,
      subtitle: Value.absentIfNull(favourite.subtitle),
      artId: Value.absentIfNull(favourite.artId),
      artworkUrl: Value.absentIfNull(favourite.artworkUrl),
      updatedAt: decidedAt ?? DateTime.now(),
    ),
    value: value,
  );

  /// Every album and playlist this device likes, newest decision first.
  Future<List<CollectionFavourite>> collectionFavourites() async => [
    for (final row in await _db.allCollectionFavourites())
      CollectionFavourite(
        kind: FavouriteKind.parse(row.kind),
        sourceId: row.sourceId,
        id: row.externalId,
        name: row.name,
        subtitle: row.subtitle,
        artId: row.artId,
        artworkUrl: row.artworkUrl,
        decidedAt: row.updatedAt,
      ),
  ];

  /// The song one source's item is, built from what the catalog already
  /// knows. Null when this device has never seen that item.
  ///
  /// The account's own favourites name a recording by a source-scoped key,
  /// not by a library row: this turns the key back into something the
  /// transport can play, without asking the source again.
  Future<LibrarySong?> songForLink(String sourceId, String externalId) async {
    final trackId = await _db.trackIdForLink(sourceId, externalId);
    if (trackId == null) return null;
    final track = await (_db.select(
      _db.tracks,
    )..where((row) => row.id.equals(trackId))).getSingleOrNull();
    if (track == null) return null;
    final link = (await _db.linksOf(trackId))
        .where(
          (row) => row.sourceId == sourceId && row.externalId == externalId,
        )
        .firstOrNull;
    return LibrarySong(
      sourceId: sourceId,
      id: externalId,
      title: track.title,
      artist: track.artist,
      album: track.album,
      albumId: link?.albumExternalId,
      artistId: link?.artistExternalId,
      artId: link?.artId,
      duration: Duration(milliseconds: track.durationMs),
      track: track.trackNumber,
      discNumber: track.discNumber,
      year: track.year,
      genre: track.genre,
      mbid: track.mbid,
    );
  }

  /// The song this device already knows under [identity], with one of its
  /// links that a connected source can still serve.
  ///
  /// Used when an account names a recording without a key this device
  /// minted: the canonical row is the same match a pull would make, and its
  /// link is what makes the result playable instead of a label.
  Future<LibrarySong?> songForIdentity(
    TrackIdentity identity, {
    Set<String>? connectedSourceIds,
  }) async {
    final matched = await _db.findMatchingTrack(identity);
    if (matched == null) return null;
    final links = await _db.linksOf(matched.id);
    final link = links
        .where(
          (row) =>
              connectedSourceIds == null ||
              connectedSourceIds.contains(row.sourceId),
        )
        .firstOrNull;
    if (link == null) return null;
    return LibrarySong(
      sourceId: link.sourceId,
      id: link.externalId,
      title: matched.title,
      artist: matched.artist,
      album: matched.album,
      albumId: link.albumExternalId,
      artistId: link.artistExternalId,
      artId: link.artId,
      duration: Duration(milliseconds: matched.durationMs),
      track: matched.trackNumber,
      discNumber: matched.discNumber,
      year: matched.year,
      genre: matched.genre,
      mbid: matched.mbid,
    );
  }

  /// Creates a device-owned playlist and returns it.
  Future<OwnedPlaylist> createPlaylist(String name) async {
    final id = await _db.createPlaylist(name);
    final row = await (_db.select(
      _db.localPlaylists,
    )..where((p) => p.id.equals(id))).getSingle();
    return OwnedPlaylist(
      id: row.id,
      name: row.name,
      trackCount: 0,
      updatedAt: row.updatedAt,
    );
  }

  /// Every device-owned playlist, newest change first. The cover is the first
  /// entry's art: a device playlist has no artwork of its own, and the list
  /// row has to draw something better than a monogram.
  Future<List<OwnedPlaylist>> ownedPlaylists() async {
    final rows = await _db.localPlaylists_();
    return [for (final row in rows) await _ownedPlaylist(row)];
  }

  /// One row of [ownedPlaylists], with the count and cover its card draws.
  Future<OwnedPlaylist> _ownedPlaylist(LocalPlaylistRow row) async {
    final entries = await _db.playlistEntries(row.id);
    return OwnedPlaylist(
      id: row.id,
      name: row.name,
      trackCount: entries.length,
      updatedAt: row.updatedAt,
      artId: await _firstArtId(entries),
    );
  }

  /// The cover handle of a playlist's first entry that has one.
  ///
  /// The list row's cover is the first track's, because the playlist has no
  /// artwork of its own; the handle is the link's, so [LibraryArtwork] can
  /// resolve it through the source that serves the track.
  Future<({String sourceId, String artId})?> _firstArtId(
    List<LocalPlaylistEntryRow> entries,
  ) async {
    for (final entry in entries) {
      final links = await _db.linksOf(entry.trackId);
      for (final link in links) {
        final art = link.artId;
        if (art != null && art.isNotEmpty) {
          return (sourceId: link.sourceId, artId: art);
        }
      }
    }
    return null;
  }

  /// Appends [songs] to a device-owned playlist, in the order given.
  Future<void> addToOwnedPlaylist(
    int playlistId,
    List<LibrarySong> songs,
  ) async {
    final ids = <int>[];
    for (final song in songs) {
      ids.add(await trackIdOf(song));
    }
    await _db.appendToPlaylist(playlistId, ids);
  }

  /// The songs of a device-owned playlist, in the order the user put them.
  ///
  /// Rows whose track no longer exists are skipped rather than shown as
  /// blanks: they were deleted, and a playlist is not a graveyard.
  Future<List<LibrarySong>> ownedPlaylistSongs(int playlistId) async {
    final entries = await _db.playlistEntries(playlistId);
    final songs = <LibrarySong>[];
    for (final entry in entries) {
      final track = await (_db.select(
        _db.tracks,
      )..where((t) => t.id.equals(entry.trackId))).getSingleOrNull();
      if (track == null) continue;
      final links = await _db.linksOf(entry.trackId);
      if (links.isEmpty) continue;
      final link = links.first;
      songs.add(
        LibrarySong(
          sourceId: link.sourceId,
          id: link.externalId,
          title: track.title,
          artist: track.artist,
          album: track.album,
          albumId: link.albumExternalId,
          artistId: link.artistExternalId,
          artId: link.artId,
          duration: Duration(milliseconds: track.durationMs),
          track: track.trackNumber,
          discNumber: track.discNumber,
          year: track.year,
          genre: track.genre,
          mbid: track.mbid,
        ),
      );
    }
    return songs;
  }

  /// Removes one track from a device-owned playlist. The entry id, not the
  /// position, is what the UI holds when it asks: positions shift, entry ids
  /// do not.
  Future<void> removeFromOwnedPlaylist(int playlistId, int entryId) =>
      _db.removePlaylistEntry(playlistId, entryId);

  /// Removes several entries at once, in one transaction. The ids are entry
  /// ids for the same reason one removal takes one: positions shift, ids do
  /// not.
  Future<void> removeFromOwnedPlaylistBatch(
    int playlistId,
    Iterable<int> entryIds,
  ) => _db.removePlaylistEntries(playlistId, entryIds.toList());

  /// Renames a device-owned playlist.
  Future<void> renameOwnedPlaylist(int playlistId, String name) =>
      _db.renamePlaylist(playlistId, name);

  /// Removes a device-owned playlist and its entries.
  Future<void> deleteOwnedPlaylist(int playlistId) =>
      _db.deletePlaylist(playlistId);

  /// The entries of a device-owned playlist as (entry id, song) pairs, in
  /// position order. The id is what removal names: positions shift with every
  /// edit, entry ids do not.
  Future<List<(int, LibrarySong)>> ownedPlaylistEntryRows(
    int playlistId,
  ) async {
    final entries = await _db.playlistEntries(playlistId);
    final rows = <(int, LibrarySong)>[];
    for (final entry in entries) {
      final track = await (_db.select(
        _db.tracks,
      )..where((t) => t.id.equals(entry.trackId))).getSingleOrNull();
      if (track == null) continue;
      final links = await _db.linksOf(entry.trackId);
      if (links.isEmpty) continue;
      final link = links.first;
      rows.add((
        entry.id,
        LibrarySong(
          sourceId: link.sourceId,
          id: link.externalId,
          title: track.title,
          artist: track.artist,
          album: track.album,
          albumId: link.albumExternalId,
          artistId: link.artistExternalId,
          artId: link.artId,
          duration: Duration(milliseconds: track.durationMs),
          track: track.trackNumber,
          discNumber: track.discNumber,
          year: track.year,
          genre: track.genre,
          mbid: track.mbid,
        ),
      ));
    }
    return rows;
  }
}

/// One favourite, as the library page lists it.
class FavouriteTrack with _PlayableTrack {
  @override
  final TrackRow track;
  @override
  final TrackLinkRow? link;
  final DateTime decidedAt;

  const FavouriteTrack({
    required this.track,
    required this.link,
    required this.decidedAt,
  });
}

/// One playlist this device owns.
class OwnedPlaylist {
  final int id;
  final String name;
  final int trackCount;
  final DateTime updatedAt;

  /// The first entry's cover, as its own source spells the handle, and which
  /// source that is. Null when the playlist is empty or none of its tracks
  /// has a cover: a device playlist has no artwork of its own.
  final ({String sourceId, String artId})? artId;

  const OwnedPlaylist({
    required this.id,
    required this.name,
    required this.trackCount,
    required this.updatedAt,
    this.artId,
  });
}
