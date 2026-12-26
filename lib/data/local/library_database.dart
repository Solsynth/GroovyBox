/// The local library: what the app knows about songs, independently of the
/// server that happens to serve them.
///
/// Everything here is keyed by a canonical track — one row per song, whoever
/// streams it. A track's native id on a particular library lives in
/// [TrackLinks], so changing source (a different Jellyfin, a re-installed
/// server, eventually local files) re-links the same row instead of orphaning
/// its lyrics and its play history.
library;

import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../library/models.dart';
import '../../library/track_identity.dart';

part 'library_database.g.dart';

/// One song, as this device knows it.
///
/// Metadata is whatever the last source that described it said. Columns are
/// nullable because a play can be recorded from a song the library's list
/// endpoint never returned — lyrics lookup carries only a title and artist.
@DataClassName('TrackRow')
class Tracks extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get title => text()();
  TextColumn get artist => text().nullable()();
  TextColumn get albumArtist => text().nullable()();
  TextColumn get album => text().nullable()();
  TextColumn get genre => text().nullable()();
  IntColumn get year => integer().nullable()();
  IntColumn get trackNumber => integer().nullable()();
  IntColumn get discNumber => integer().nullable()();
  IntColumn get durationMs => integer().withDefault(const Constant(0))();

  /// Optional MusicBrainz Recording ID or Track ID.
  TextColumn get mbid => text().nullable()();

  /// [trackFingerprint] at first sight. It is the key a second source is
  /// matched on, and it is deliberately not recomputed when metadata is
  /// re-tagged: the row's identity is what it was when it was first adopted.
  TextColumn get fingerprint => text().unique()();

  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
}

/// The row a source just described, without its identity columns: those
/// belong to the track, not to the description.
extension TrackIdentityRow on TrackIdentity {
  TracksCompanion toCompanion(DateTime at) => TracksCompanion.insert(
    title: title,
    fingerprint: fingerprint,
    createdAt: at,
    updatedAt: at,
    artist: Value.absentIfNull(artist),
    albumArtist: Value.absentIfNull(albumArtist),
    album: Value.absentIfNull(album),
    genre: Value.absentIfNull(genre),
    year: Value.absentIfNull(year),
    trackNumber: Value.absentIfNull(trackNumber),
    discNumber: Value.absentIfNull(discNumber),
    durationMs: Value(duration.inMilliseconds),
    mbid: Value.absentIfNull(mbid),
  );
}

/// Where one track can be played from: a source id (the connected library's
/// id, which lives with its credentials in prefs) and that source's own id
/// for the item.
///
/// No foreign key to the source table, because there is none: connections and
/// their secrets stay in `SourceStore`, and this table must not become a
/// second place they can drift out of date. Removing a source deletes its
/// links; the canonical track, its lyrics and its history stay.
@DataClassName('TrackLinkRow')
@TableIndex(name: 'track_links_track', columns: {#trackId})
class TrackLinks extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get trackId =>
      integer().references(Tracks, #id, onDelete: KeyAction.cascade)();
  TextColumn get sourceId => text()();
  TextColumn get externalId => text()();
  TextColumn get albumExternalId => text().nullable()();
  TextColumn get artistExternalId => text().nullable()();
  TextColumn get artId => text().nullable()();
  DateTimeColumn get linkedAt => dateTime()();
  DateTimeColumn get lastSeenAt => dateTime()();

  /// A source id is only unique inside itself, so identity needs both halves.
  @override
  List<Set<Column>> get uniqueKeys => [
    {sourceId, externalId},
  ];
}

/// Whether this device likes one track.
///
/// The device owns this answer: it is written the moment the heart is tapped,
/// without waiting for a server, so the button never flickers and a library
/// that is offline or rate-limited still remembers what the user said. The
/// connected source is a *forwarding* target, not the record — a favourite
/// survives a server being swapped, removed or unreachable, which is why the
/// canonical track is the key rather than the source's own id.
@DataClassName('FavouriteTrackRow')
class FavouriteTracks extends Table {
  IntColumn get trackId =>
      integer().references(Tracks, #id, onDelete: KeyAction.cascade)();
  BoolColumn get favourite => boolean()();
  DateTimeColumn get updatedAt => dateTime()();

  /// One answer per track: the row is the answer, not a log of answers.
  @override
  Set<Column> get primaryKey => {trackId};
}

/// Whether this device likes one album or playlist.
///
/// The same record as [FavouriteTracks] for the other two kinds, kept apart
/// because the row is not a track: there is no canonical song to hang it on,
/// and no library has to still exist for the answer to mean something. [kind]
/// and [sourceId] are the identity — an album id is native to its library,
/// and a Solink playlist has no library at all.
@DataClassName('CollectionFavouriteRow')
class CollectionFavourites extends Table {
  TextColumn get kind => text()();
  TextColumn get sourceId => text()();
  TextColumn get externalId => text()();
  TextColumn get name => text()();
  TextColumn get subtitle => text().nullable()();
  TextColumn get artId => text().nullable()();
  TextColumn get artworkUrl => text().nullable()();
  DateTimeColumn get updatedAt => dateTime()();

  /// One answer per thing: the row is the answer, not a log of answers.
  @override
  Set<Column> get primaryKey => {kind, sourceId, externalId};
}

/// A playlist this device owns.
///
/// Device-owned rather than a server's: a playlist made here exists before any
/// library is connected and survives every one of them being swapped. The
/// source's own playlists stay the source's, and are listed beside these.
@DataClassName('LocalPlaylistRow')
class LocalPlaylists extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get name => text()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
}

/// One track in a device-owned playlist.
///
/// [position] is the order the user put them in, spaced by one; reordering
/// rewrites the positions rather than relying on insert order.
@DataClassName('LocalPlaylistEntryRow')
@TableIndex(name: 'local_playlist_entries_playlist', columns: {#playlistId})
class LocalPlaylistEntries extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get playlistId =>
      integer().references(LocalPlaylists, #id, onDelete: KeyAction.cascade)();
  IntColumn get trackId =>
      integer().references(Tracks, #id, onDelete: KeyAction.cascade)();
  IntColumn get position => integer()();
  DateTimeColumn get addedAt => dateTime()();
}

/// The stored answer for one track's lyrics, whatever asked for them.
///
/// One row per track: a better answer replaces the old one, and a confirmed
/// miss is a row too (origin `none`), so a replay does not walk the network
/// again. Lines are JSON because the library's structured response carries
/// romanization and translation layers that LRC cannot express.
@DataClassName('LyricsRow')
class LyricsEntries extends Table {
  IntColumn get trackId =>
      integer().references(Tracks, #id, onDelete: KeyAction.cascade)();
  TextColumn get lines => text()();
  BoolColumn get synced => boolean()();
  TextColumn get language => text().nullable()();
  TextColumn get origin => text()();
  IntColumn get remoteId => integer().nullable()();
  DateTimeColumn get fetchedAt => dateTime()();

  /// The language the translation layer was generated in, or null when the
  /// lyrics carry no generated translation. Translations are cached *with*
  /// their target language so a row written for English is not served to a
  /// reader who has since switched to Chinese.
  TextColumn get translationLanguage => text().nullable()();

  /// Which engine wrote it: `'pulsar'` for the app's translation pass. Kept
  /// with the layer so a change of translation service re-translates from the
  /// stored words instead of serving the old engine's voice until the row
  /// expires.
  TextColumn get translationEngine => text().nullable()();

  @override
  Set<Column> get primaryKey => {trackId};
}

/// One play: when, from which source, how long, and whether it reached the
/// end. Play counts and "you have not played this in a while" are aggregate
/// queries over this table, so no counter column can fall out of step.
@DataClassName('PlayEventRow')
@TableIndex(name: 'play_events_track', columns: {#trackId})
@TableIndex(name: 'play_events_started', columns: {#startedAt})
class PlayEvents extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get trackId =>
      integer().references(Tracks, #id, onDelete: KeyAction.cascade)();
  TextColumn get sourceId => text()();
  DateTimeColumn get startedAt => dateTime()();
  IntColumn get listenedMs => integer().withDefault(const Constant(0))();
  IntColumn get positionMs => integer().withDefault(const Constant(0))();
  BoolColumn get completed => boolean().withDefault(const Constant(false))();

  /// When this row last changed in place. The row itself carries no other
  /// clock: [PlayTracker] rewrites progress as the track plays, so without this
  /// an advance would be invisible to any sync that compares timestamps.
  DateTimeColumn get touchedAt => dateTime().nullable()();
}

/// The last active playback session: the full queue in play order, the active
/// index, and the scrubber position.
///
/// Recovered on startup so relaunching the app leaves the user's queue and
/// dock ready right where they left off.
@DataClassName('PlaybackSessionRow')
class PlaybackSessions extends Table {
  IntColumn get id => integer().withDefault(const Constant(1))();
  TextColumn get queueJson => text()();
  IntColumn get currentIndex => integer().nullable()();
  IntColumn get positionMs => integer().withDefault(const Constant(0))();
  IntColumn get durationMs => integer().withDefault(const Constant(0))();
  BoolColumn get shuffle => boolean().withDefault(const Constant(false))();
  TextColumn get repeatMode => text().withDefault(const Constant('off'))();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}

/// One audio file a Local Files library owns: copied into that library's
/// folder on import, so it keeps playing after the picker's source folder is
/// moved, unplugged or deleted.
///
/// [sourceId] is the Local Files library the file belongs to. A device can
/// have more than one such library (one per chosen folder, plus an app-storage
/// one), so [path] is only unique inside its library.
///
/// [path] is both the row's identity within its library and the song's id on
/// that local source, which is what lets the transport build a `file:` URI
/// without a lookup.
@DataClassName('LocalFileRow')
@TableIndex(name: 'local_files_album', columns: {#album})
class LocalFiles extends Table {
  IntColumn get id => integer().autoIncrement()();

  /// The [SourceConfig.id] of the Local Files library this row belongs to.
  /// Older rows were written before local libraries were stored and belong to
  /// the single implicit `local` library.
  TextColumn get sourceId =>
      text().withDefault(const Constant(kLocalSourceId))();

  TextColumn get path => text()();
  TextColumn get fileName => text()();
  IntColumn get sizeBytes => integer()();
  TextColumn get title => text()();
  TextColumn get artist => text().nullable()();
  TextColumn get albumArtist => text().nullable()();
  TextColumn get album => text().nullable()();
  TextColumn get genre => text().nullable()();
  IntColumn get year => integer().nullable()();

  /// Stable, URL-safe id for the album these tags name, derived from the
  /// album title and album artist. The album detail page takes it as a route
  /// segment, so it cannot be the raw title.
  TextColumn get albumKey => text().nullable()();
  IntColumn get trackNumber => integer().nullable()();
  IntColumn get discNumber => integer().nullable()();
  IntColumn get durationMs => integer().withDefault(const Constant(0))();

  /// Cover extracted from the file's own tags, or null when it had none.
  TextColumn get artPath => text().nullable()();
  DateTimeColumn get addedAt => dateTime()();

  /// Two libraries may import files with the same relative name; the pair is
  /// the identity, and re-importing into the same library updates its row.
  @override
  List<Set<Column>> get uniqueKeys => [
    {sourceId, path},
  ];
}

/// One track kept on this device for offline play: a stream copied out of a
/// connected library into the app's own storage.
///
/// Separate from [LocalFiles] on purpose. An import is the user's own music
/// and is adopted as a `local` link, so it is browsable as "on this device".
/// A download is a *copy of a streamed track*: the canonical row and the link
/// to the library that served it stay exactly as they were, and this table
/// only says where the bytes are. Removing a download therefore cannot lose
/// the track, its lyrics or its history, and re-adding the same server still
/// finds everything by fingerprint.
///
/// [sourceId] and [externalId] are the link the copy was made from, not the
/// canonical track: two libraries holding the same song are two different
/// files, and downloading one must not claim to have the other.
@DataClassName('DownloadRow')
@TableIndex(name: 'downloads_link', columns: {#sourceId, #externalId})
class Downloads extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get sourceId => text()();
  TextColumn get externalId => text()();

  /// Path of the audio file, relative to the download directory. Relative for
  /// the same reason [LocalFiles.path] is: the app's container moving must not
  /// invalidate what is already on disk.
  TextColumn get path => text().unique()();
  IntColumn get sizeBytes => integer()();

  /// The track's tags as the source described them at download time, so the
  /// downloads page can name a track whose library is not connected.
  TextColumn get title => text()();
  TextColumn get artist => text().nullable()();
  TextColumn get albumArtist => text().nullable()();
  TextColumn get album => text().nullable()();
  IntColumn get durationMs => integer().withDefault(const Constant(0))();

  /// The position the record gave the track, so an album played from disk
  /// keeps the order it was recorded in rather than the order it was copied.
  IntColumn get trackNumber => integer().nullable()();
  IntColumn get discNumber => integer().nullable()();

  /// Cover written beside the download, or null when the library had none.
  TextColumn get artPath => text().nullable()();
  DateTimeColumn get downloadedAt => dateTime()();

  /// A source id and an item id are unique inside themselves, so the pair is
  /// the identity: downloading one track twice replaces rather than duplicates.
  @override
  List<Set<Column>> get uniqueKeys => [
    {sourceId, externalId},
  ];
}

/// One cached HTTP response, for the app's own reads.
///
/// Only JSON API answers live here — never audio, never a page: the bytes of a
/// track are a download (see [Downloads]) and a cover is an image the widget
/// layer caches separately. [key] is the normalised request the response
/// answered, with the source id in front so two libraries sharing a path
/// cannot collide.
@DataClassName('HttpCacheRow')
@TableIndex(name: 'http_cache_expiry', columns: {#expiresAt})
class HttpCache extends Table {
  TextColumn get key => text()();
  TextColumn get body => text()();
  DateTimeColumn get storedAt => dateTime()();
  DateTimeColumn get expiresAt => dateTime()();

  /// Whether the answer has been served from disk at least once, so an entry
  /// that outlives [expiresAt] is still known to be good enough to show while
  /// the network is asked again.
  BoolColumn get stale => boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {key};
}

/// The last answer of one list read — the dashboard's shelves, a library's
/// playlists, a playlist's tracks — kept as the JSON the screen rendered.
///
/// Separate from [HttpCache] because the two answer different questions. The
/// HTTP cache replays one request's body at the adapter's wire level, under a
/// TTL; a snapshot is the *merged* answer the page actually showed, across
/// every source, and it is served before any request is made. That makes a
/// cold start draw the last page immediately instead of a row of spinners,
/// which is why the key is a read's own name rather than a URL.
///
/// Never the record: a snapshot is replaced by the refresh that follows it,
/// and a failed refresh leaves the older rows in place rather than blanking
/// the page.
@DataClassName('LibrarySnapshotRow')
@TableIndex(name: 'library_snapshots_stored', columns: {#storedAt})
class LibrarySnapshots extends Table {
  /// The read this answered, e.g. `recentAlbums`, `playlistSongs:home:p1`.
  TextColumn get key => text()();

  /// The merged answer as JSON. A list of models, never a wire body.
  TextColumn get body => text()();

  DateTimeColumn get storedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {key};
}

/// Cached Apple Music catalog metadata, keyed by resource lookup.
///
/// A hit is good for two weeks and a confirmed miss for one hour; transient
/// network failures are never written. The key names the entity, its catalog
/// id or normalized query, and the requested locale, so localized answers do
/// not overwrite each other.
@DataClassName('AppleMetadataCacheRow')
@TableIndex(name: 'apple_metadata_cache_expiry', columns: {#expiresAt})
class AppleMetadataCacheEntries extends Table {
  TextColumn get key => text()();
  TextColumn get body => text()();
  DateTimeColumn get storedAt => dateTime()();
  DateTimeColumn get expiresAt => dateTime()();

  @override
  Set<Column> get primaryKey => {key};
}

/// Everything the app remembers about songs, in one SQLite file.
///
/// [executor] exists for tests, which open `NativeDatabase.memory()` on a
/// plain Dart VM. The app passes nothing and gets the file under the app's
/// support directory (or IndexedDB on the web, with the wasm assets in `web/`).
@DriftDatabase(
  tables: [
    Tracks,
    TrackLinks,
    LyricsEntries,
    PlayEvents,
    PlaybackSessions,
    LocalFiles,
    FavouriteTracks,
    CollectionFavourites,
    LocalPlaylists,
    LocalPlaylistEntries,
    Downloads,
    HttpCache,
    LibrarySnapshots,
    AppleMetadataCacheEntries,
  ],
)
class LibraryDatabase extends _$LibraryDatabase {
  LibraryDatabase([QueryExecutor? executor]) : super(executor ?? _open());

  /// Name of the file (`library.sqlite` on native) and of the IndexedDB
  /// database on the web.
  static const databaseName = 'library';

  /// The absolute path to the SQLite file on native platforms, or null if on web.
  static Future<String?> databaseFilePath() async {
    try {
      final directory = await getApplicationSupportDirectory();
      return p.join(directory.path, '$databaseName.sqlite');
    } catch (_) {
      return null;
    }
  }

  @override
  int get schemaVersion => 14;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) async {
      await m.createAll();
    },
    onUpgrade: (m, from, to) async {
      if (from < 2) {
        await m.addColumn(tracks, tracks.mbid);
      }
      if (from < 3) {
        await m.createTable(playbackSessions);
      }
      if (from < 4) {
        await m.addColumn(lyricsEntries, lyricsEntries.translationLanguage);
      }
      if (from < 5) {
        await m.createTable(localFiles);
      }
      if (from < 6) {
        await m.addColumn(playEvents, playEvents.touchedAt);
      }
      if (from < 7) {
        await m.createTable(favouriteTracks);
        await m.createTable(localPlaylists);
        await m.createTable(localPlaylistEntries);
      }
      if (from < 8) {
        await m.createTable(downloads);
        await m.createTable(httpCache);
      }
      if (from < 9) {
        await m.addColumn(lyricsEntries, lyricsEntries.translationEngine);
      }
      if (from < 10) {
        await m.createTable(collectionFavourites);
      }
      if (from < 11) {
        await m.createTable(librarySnapshots);
      }
      if (from < 12) {
        await m.addColumn(downloads, downloads.albumArtist);
        await m.addColumn(downloads, downloads.trackNumber);
        await m.addColumn(downloads, downloads.discNumber);
      }
      if (from < 13) {
        // The path used to be globally unique because there was one implicit
        // local library. Files now belong to a stored Local Files library, so
        // the pair is the identity and two libraries can import the same
        // relative name. `alterTable` rebuilds the table, which is the only
        // way SQLite can replace an inline UNIQUE constraint.
        await m.alterTable(
          TableMigration(
            localFiles,
            newColumns: [localFiles.sourceId],
            columnTransformer: {
              localFiles.sourceId: const Constant(kLocalSourceId),
            },
          ),
        );
      }
      if (from < 14) {
        await m.createTable(appleMetadataCacheEntries);
      }
    },
    beforeOpen: (details) async {
      // Links, lyrics and plays are owned by their track; deleting a track
      // must never leave rows pointing at nothing.
      await customStatement('PRAGMA foreign_keys = ON');
    },
  );

  /// The support directory rather than documents: this is app state, not a
  /// file the user opens.
  static QueryExecutor _open() => driftDatabase(
    name: databaseName,
    native: DriftNativeOptions(
      databasePath: () async {
        final directory = await getApplicationSupportDirectory();
        await directory.create(recursive: true);
        return p.join(directory.path, '$databaseName.sqlite');
      },
      // The mini player's engine opens this same file while the main window
      // is writing to it. WAL lets one writer and any number of readers share
      // the database; without it, the second engine's open raced the first's
      // writes and corrupted the shared page cache on macOS.
      setup: (db) => db.execute('PRAGMA journal_mode=WAL'),
    ),
    web: DriftWebOptions(
      sqlite3Wasm: Uri.parse('sqlite3.wasm'),
      driftWorker: Uri.parse('drift_worker.js'),
    ),
  );

  /// The track this source's item is already linked to, if any.
  Future<int?> trackIdForLink(String sourceId, String externalId) async {
    final row =
        await (select(trackLinks)..where(
              (link) =>
                  link.sourceId.equals(sourceId) &
                  link.externalId.equals(externalId),
            ))
            .getSingleOrNull();
    return row?.trackId;
  }

  /// Every link of one track, i.e. every source that can play it.
  Future<List<TrackLinkRow>> linksOf(int trackId) =>
      (select(trackLinks)..where((link) => link.trackId.equals(trackId))).get();

  /// Track links for [sourceIds], keyed by `(sourceId, externalId)`.
  Future<Map<(String, String), TrackLinkRow>> linksBySourceIds(
    Iterable<String> sourceIds,
  ) async {
    final ids = sourceIds.toSet().toList();
    if (ids.isEmpty) return const {};
    final rows = await (select(
      trackLinks,
    )..where((link) => link.sourceId.isIn(ids))).get();
    return {for (final row in rows) (row.sourceId, row.externalId): row};
  }

  /// Adopts one item seen on one source and returns the canonical track.
  ///
  /// Three cases, in order: the item is already linked (its metadata is
  /// refreshed), a track with the same [TrackIdentity.fingerprint] exists (it
  /// is linked, so a second source joins the same row), or a track is created.
  Future<int> resolveTrack(
    TrackIdentity identity, {
    required String sourceId,
    required String externalId,
    String? albumExternalId,
    String? artistExternalId,
    String? artId,
    DateTime? now,
  }) {
    final at = now ?? DateTime.now();
    final companion = identity.toCompanion(at);
    return transaction(() async {
      final existing = await trackIdForLink(sourceId, externalId);
      if (existing != null) {
        await _updateTrack(existing, companion);
        await _touchLink(
          sourceId: sourceId,
          externalId: externalId,
          trackId: existing,
          albumExternalId: albumExternalId,
          artistExternalId: artistExternalId,
          artId: artId,
          at: at,
        );
        return existing;
      }

      final matched = await findMatchingTrack(identity);
      final trackId = matched?.id ?? await into(tracks).insert(companion);
      if (matched != null) await _updateTrack(matched.id, companion);

      await _touchLink(
        sourceId: sourceId,
        externalId: externalId,
        trackId: trackId,
        albumExternalId: albumExternalId,
        artistExternalId: artistExternalId,
        artId: artId,
        at: at,
      );
      return trackId;
    });
  }

  /// Metadata from the source that just described the track. Only fields the
  /// source actually has overwrite; a lyrics lookup's title-and-artist must
  /// not blank an album a full listing already supplied.
  Future<void> _updateTrack(int trackId, TracksCompanion companion) =>
      (update(tracks)..where((track) => track.id.equals(trackId))).write(
        companion.copyWith(
          id: const Value.absent(),
          fingerprint: const Value.absent(),
          createdAt: const Value.absent(),
          updatedAt: Value(DateTime.now()),
        ),
      );

  /// Links [trackId] to one source's item, or refreshes the link it already
  /// has. Identity columns are left alone on a conflict: an existing link owns
  /// them, and this call only has fresher metadata.
  Future<void> _touchLink({
    required String sourceId,
    required String externalId,
    required int trackId,
    required String? albumExternalId,
    required String? artistExternalId,
    required String? artId,
    required DateTime at,
  }) => into(trackLinks).insert(
    TrackLinksCompanion.insert(
      trackId: trackId,
      sourceId: sourceId,
      externalId: externalId,
      albumExternalId: Value.absentIfNull(albumExternalId),
      artistExternalId: Value.absentIfNull(artistExternalId),
      artId: Value.absentIfNull(artId),
      linkedAt: at,
      lastSeenAt: at,
    ),
    onConflict: DoUpdate(
      (old) => TrackLinksCompanion(
        lastSeenAt: Value(at),
        albumExternalId: Value.absentIfNull(albumExternalId),
        artistExternalId: Value.absentIfNull(artistExternalId),
        artId: Value.absentIfNull(artId),
      ),
      target: [trackLinks.sourceId, trackLinks.externalId],
    ),
  );

  /// Forgets that one source can serve anything, e.g. when it is removed.
  ///
  /// Tracks, their lyrics and their play history outlive the link: the same
  /// server re-added, or a different one, re-adopts them by fingerprint.
  Future<void> unlinkSource(String sourceId) => (delete(
    trackLinks,
  )..where((link) => link.sourceId.equals(sourceId))).go();

  /// Every external id one source is linked under, read before
  /// [unlinkSource] deletes them: a synced tombstone needs the pair.
  Future<List<String>> externalIdsOfSource(String sourceId) async {
    final rows = await (select(
      trackLinks,
    )..where((link) => link.sourceId.equals(sourceId))).get();
    return [for (final row in rows) row.externalId];
  }

  /// Drops the links of one source whose item did not appear in a complete
  /// enumeration of that source, returning how many were forgotten.
  ///
  /// Only safe when [keep] is the whole catalogue: a non-whole source can
  /// legitimately hold a track no album or playlist list mentions, and pruning
  /// there would turn a playable song into an orphan.
  Future<int> pruneLinks(String sourceId, Set<String> keep) async {
    final rows = await (select(
      trackLinks,
    )..where((link) => link.sourceId.equals(sourceId))).get();
    final missing = [
      for (final row in rows)
        if (!keep.contains(row.externalId)) row.externalId,
    ];
    if (missing.isEmpty) return 0;
    await transaction(() async {
      // SQLite caps how many variables one statement may bind; a large
      // catalogue would exceed it in one `IN`. Chunks keep a whole-library
      // reindex working on a server with thousands of tracks.
      for (var start = 0; start < missing.length; start += 400) {
        final end = start + 400 < missing.length ? start + 400 : missing.length;
        final chunk = missing.sublist(start, end);
        await (delete(trackLinks)..where(
              (link) =>
                  link.sourceId.equals(sourceId) & link.externalId.isIn(chunk),
            ))
            .go();
      }
    });
    return missing.length;
  }

  /// Forgets every canonical track that no source can serve any more,
  /// returning how many rows were removed.
  ///
  /// A track with no links is one every connected library has lost — a server
  /// removed, a local file deleted, an item a reindex proved gone. Its lyrics,
  /// plays, hearts and playlist entries cascade with it: they describe a song
  /// this device can no longer play, and keeping them is what a reindex is for
  /// repairing.
  Future<int> pruneOrphanTracks() => customUpdate(
    'DELETE FROM tracks '
    'WHERE id NOT IN (SELECT DISTINCT track_id FROM track_links)',
    updates: {tracks},
  );

  /// Empties the song index before a reindex rebuilds it, returning how many
  /// tracks and links were cleared.
  ///
  /// Local file rows stay: they are the Local Files library's own catalogue,
  /// not a cache of a server answer, and a rebuild adopts them again without
  /// reading every file's tags. Everything hanging off a canonical track —
  /// lyrics, plays, hearts and playlist entries — goes with the tracks.
  Future<({int tracks, int links})> clearSongIndex() async {
    final trackRows = await customSelect('SELECT COUNT(*) AS n FROM tracks')
        .getSingle();
    final linkRows = await customSelect('SELECT COUNT(*) AS n FROM track_links')
        .getSingle();
    await transaction(() async {
      await delete(trackLinks).go();
      await delete(tracks).go();
    });
    return (tracks: trackRows.read<int>('n'), links: linkRows.read<int>('n'));
  }

  /// The fingerprint of one track, or null when the row is gone.
  Future<String?> fingerprintOf(int trackId) async {
    final row = await (select(
      tracks,
    )..where((track) => track.id.equals(trackId))).getSingleOrNull();
    return row?.fingerprint;
  }

  /// The cover the library already knows for each artist name, keyed by the
  /// name as the tags spell it lowercased.
  ///
  /// An artist listing answers a portrait only where the service's own artist
  /// record has one: Jellyfin tags an artist item with a primary image only if
  /// somebody uploaded one, and a server whose portraits were never filled in
  /// lists hundreds of artists with no art at all. The recordings are filed
  /// under that artist, though, and a track's cover is what the artist's shelf
  /// can show without asking anything new.
  ///
  /// The newest link wins, with the handle as the tiebreak: links written by
  /// one sync share a `last_seen_at` to the second, and without a second key
  /// the tile would pick a different record's cover on each rebuild.
  Future<Map<String, ({String sourceId, String artId})>>
  artistCoversByName() async {
    final rows = await customSelect(
      'SELECT DISTINCT LOWER(TRIM(t.artist)) AS name, '
      'l.source_id AS source_id, l.art_id AS art_id, l.last_seen_at AS seen '
      'FROM tracks t '
      'JOIN track_links l ON l.track_id = t.id '
      "WHERE t.artist IS NOT NULL AND TRIM(t.artist) != '' "
      "AND l.art_id IS NOT NULL AND TRIM(l.art_id) != '' "
      'ORDER BY seen DESC, l.art_id ASC',
    ).get();
    final covers = <String, ({String sourceId, String artId})>{};
    for (final row in rows) {
      covers.putIfAbsent(
        row.read<String>('name'),
        () => (
          sourceId: row.read<String>('source_id'),
          artId: row.read<String>('art_id'),
        ),
      );
    }
    return covers;
  }

  /// The fingerprint of every track that currently has stored lyrics.
  Future<List<String>> trackFingerprintsWithLyrics() async {
    final rows = await customSelect(
      'SELECT t.fingerprint AS fingerprint FROM lyrics_entries e '
      'JOIN tracks t ON t.id = e.track_id',
    ).get();
    return [for (final row in rows) row.read<String>('fingerprint')];
  }

  /// Tracks that no source can reach any more. Not an error — a song that was
  /// only ever known through a removed server is still history worth keeping.
  Future<int> orphanCount() async {
    final row = await customSelect(
      'SELECT COUNT(*) AS n FROM tracks '
      'WHERE id NOT IN (SELECT DISTINCT track_id FROM track_links)',
    ).getSingle();
    return row.read<int>('n');
  }

  Future<int> trackCount() async => (await customSelect(
    'SELECT COUNT(*) AS n FROM tracks',
  ).getSingle()).read<int>('n');

  /// When [trackId] was last played, or null if it never was.
  Future<DateTime?> lastPlayedAt(int trackId) async {
    final row =
        await (select(playEvents)
              ..where((event) => event.trackId.equals(trackId))
              ..orderBy([(event) => OrderingTerm.desc(event.startedAt)])
              ..limit(1))
            .getSingleOrNull();
    return row?.startedAt;
  }

  Future<int> playCountOf(int trackId) async {
    final row = await customSelect(
      'SELECT COUNT(*) AS n FROM play_events WHERE track_id = ?',
      variables: [Variable.withInt(trackId)],
    ).getSingle();
    return row.read<int>('n');
  }

  /// Totals over every play this device has recorded.
  ///
  /// One row, four scalars: the stats page's headline numbers, which no
  /// per-track query can answer.
  Future<({int plays, int completed, Duration listened, int tracks})>
  playTotals() async {
    final row = await customSelect(
      'SELECT COUNT(*) AS plays, '
      'COALESCE(SUM(completed), 0) AS completed, '
      'COALESCE(SUM(listened_ms), 0) AS listened, '
      'COUNT(DISTINCT track_id) AS tracks '
      'FROM play_events',
    ).getSingle();
    return (
      plays: row.read<int>('plays'),
      completed: row.read<int>('completed'),
      listened: Duration(milliseconds: row.read<int>('listened')),
      tracks: row.read<int>('tracks'),
    );
  }

  /// How often each track was played, most played first.
  ///
  /// Ties go to whichever played most recently, so a list of songs played
  /// once is also a list of what was played last.
  Future<List<({int trackId, int plays, Duration listened})>>
  playCountsByTrack({int limit = 10}) async {
    if (limit <= 0) return const [];
    final rows = await customSelect(
      'SELECT track_id, COUNT(*) AS plays, '
      'COALESCE(SUM(listened_ms), 0) AS listened '
      'FROM play_events GROUP BY track_id '
      'ORDER BY plays DESC, MAX(started_at) DESC LIMIT ?',
      variables: [Variable.withInt(limit)],
    ).get();
    return [
      for (final row in rows)
        (
          trackId: row.read<int>('track_id'),
          plays: row.read<int>('plays'),
          listened: Duration(milliseconds: row.read<int>('listened')),
        ),
    ];
  }

  /// How often each artist was played, most played first.
  ///
  /// A play is attributed to the track's own artist column, so a song with no
  /// artist tag lands in one bucket rather than vanishing from the list.
  Future<List<({String name, int plays, Duration listened})>>
  playCountsByArtist({int limit = 10}) async {
    if (limit <= 0) return const [];
    final rows = await customSelect(
      "SELECT COALESCE(NULLIF(TRIM(t.artist), ''), 'Unknown artist') AS name, "
      'COUNT(*) AS plays, COALESCE(SUM(p.listened_ms), 0) AS listened '
      'FROM play_events p JOIN tracks t ON t.id = p.track_id '
      'GROUP BY name',
    ).get();
    final counts = <String, ({String name, int plays, int listenedMs})>{};
    for (final row in rows) {
      final rawName = row.read<String>('name');
      final plays = row.read<int>('plays');
      final listenedMs = row.read<int>('listened');
      final names = rawName == 'Unknown artist'
          ? const ['Unknown artist']
          : splitArtistNames(rawName);
      for (final name in names) {
        final key = name.toLowerCase();
        final prev = counts[key];
        counts[key] = prev == null
            ? (name: name, plays: plays, listenedMs: listenedMs)
            : (
                name: prev.name,
                plays: prev.plays + plays,
                listenedMs: prev.listenedMs + listenedMs,
              );
      }
    }
    final sorted = counts.values.toList()
      ..sort((a, b) {
        final byPlays = b.plays.compareTo(a.plays);
        return byPlays != 0 ? byPlays : b.listenedMs.compareTo(a.listenedMs);
      });
    return [
      for (final entry in sorted.take(limit))
        (
          name: entry.name,
          plays: entry.plays,
          listened: Duration(milliseconds: entry.listenedMs),
        ),
    ];
  }

  /// When each track was last played, most recent first.
  Future<List<({int trackId, DateTime playedAt})>> latestPlays({
    int limit = 12,
  }) async {
    if (limit <= 0) return const [];
    final rows = await customSelect(
      'SELECT track_id, MAX(started_at) AS played_at FROM play_events '
      'GROUP BY track_id ORDER BY played_at DESC LIMIT ?',
      variables: [Variable.withInt(limit)],
    ).get();
    return [
      for (final row in rows)
        (
          trackId: row.read<int>('track_id'),
          playedAt: row.read<DateTime>('played_at'),
        ),
    ];
  }

  /// The tracks with [ids], keyed by id. Missing ids are simply absent.
  Future<Map<int, TrackRow>> tracksById(Iterable<int> ids) async {
    final wanted = ids.toSet().toList();
    if (wanted.isEmpty) return const {};
    final rows = await (select(
      tracks,
    )..where((track) => track.id.isIn(wanted))).get();
    return {for (final row in rows) row.id: row};
  }

  /// One link per track, keyed by track id.
  ///
  /// A track can be served by several sources; a list row only needs one that
  /// still exists, and artwork when any source has it.
  Future<Map<int, TrackLinkRow>> preferredLinksOf(
    Iterable<int> trackIds,
  ) async {
    final wanted = trackIds.toSet().toList();
    if (wanted.isEmpty) return const {};
    final rows = await (select(
      trackLinks,
    )..where((link) => link.trackId.isIn(wanted))).get();
    final preferred = <int, TrackLinkRow>{};
    for (final link in rows) {
      final current = preferred[link.trackId];
      if (current == null || (current.artId == null && link.artId != null)) {
        preferred[link.trackId] = link;
      }
    }
    return preferred;
  }

  /// The saved active playback session, or null if none was saved.
  Future<PlaybackSessionRow?> loadPlaybackSession() => (select(
    playbackSessions,
  )..where((s) => s.id.equals(1))).getSingleOrNull();

  /// Persists the active playback session in a single row.
  Future<void> savePlaybackSession({
    required String queueJson,
    int? currentIndex,
    int positionMs = 0,
    int durationMs = 0,
    bool shuffle = false,
    String repeatMode = 'off',
    DateTime? updatedAt,
  }) async {
    final at = updatedAt ?? DateTime.now();
    await into(playbackSessions).insert(
      PlaybackSessionsCompanion(
        id: const Value(1),
        queueJson: Value(queueJson),
        currentIndex: Value(currentIndex),
        positionMs: Value(positionMs),
        durationMs: Value(durationMs),
        shuffle: Value(shuffle),
        repeatMode: Value(repeatMode),
        updatedAt: Value(at),
      ),
      onConflict: DoUpdate(
        (old) => PlaybackSessionsCompanion(
          queueJson: Value(queueJson),
          currentIndex: Value(currentIndex),
          positionMs: Value(positionMs),
          durationMs: Value(durationMs),
          shuffle: Value(shuffle),
          repeatMode: Value(repeatMode),
          updatedAt: Value(at),
        ),
        target: [playbackSessions.id],
      ),
    );
  }

  /// Random playable tracks known to the local library.
  Future<List<LibrarySong>> randomTracks({int limit = 30}) async {
    if (limit <= 0) return const [];
    final rows = await customSelect(
      'SELECT t.title, t.artist, t.album, t.genre, t.year, '
      't.track_number, t.disc_number, t.duration_ms, t.mbid, '
      'l.source_id, l.external_id, l.album_external_id, l.artist_external_id, l.art_id '
      'FROM tracks t '
      'JOIN track_links l ON t.id = l.track_id '
      'GROUP BY t.id '
      'ORDER BY RANDOM() LIMIT ?',
      variables: [Variable.withInt(limit)],
    ).get();
    return [
      for (final row in rows)
        LibrarySong(
          sourceId: row.read<String>('source_id'),
          id: row.read<String>('external_id'),
          title: row.read<String>('title'),
          artist: row.readNullable<String>('artist'),
          album: row.readNullable<String>('album'),
          albumId: row.readNullable<String>('album_external_id'),
          artistId: row.readNullable<String>('artist_external_id'),
          artId: row.readNullable<String>('art_id'),
          duration: Duration(milliseconds: row.read<int>('duration_ms')),
          track: row.readNullable<int>('track_number'),
          discNumber: row.readNullable<int>('disc_number'),
          year: row.readNullable<int>('year'),
          genre: row.readNullable<String>('genre'),
          mbid: row.readNullable<String>('mbid'),
        ),
    ];
  }

  /// Every known track the device can still play, with the signals the smart
  /// shuffle ranks by: whether it is a heart, how often it played, and when.
  ///
  /// One query rather than one per signal: a mix is drawn from the whole
  /// library, and joining three tables per track would make a large library
  /// pay for the page's first frame.
  Future<
    List<({LibrarySong song, bool favourite, int plays, DateTime? lastPlayed})>
  >
  shuffleCandidates() async {
    final rows = await customSelect(
      'SELECT t.title, t.artist, t.album, t.genre, t.year, '
      't.track_number, t.disc_number, t.duration_ms, t.mbid, '
      'l.source_id, l.external_id, l.album_external_id, '
      'l.artist_external_id, l.art_id, '
      'COALESCE(f.favourite, 0) AS favourite, '
      'COALESCE(p.plays, 0) AS plays, p.last_played '
      'FROM tracks t '
      'JOIN track_links l ON t.id = l.track_id '
      'LEFT JOIN favourite_tracks f ON f.track_id = t.id '
      'LEFT JOIN ('
      '  SELECT track_id, COUNT(*) AS plays, MAX(started_at) AS last_played '
      '  FROM play_events GROUP BY track_id'
      ') p ON p.track_id = t.id '
      'GROUP BY t.id',
    ).get();
    return [
      for (final row in rows)
        (
          song: LibrarySong(
            sourceId: row.read<String>('source_id'),
            id: row.read<String>('external_id'),
            title: row.read<String>('title'),
            artist: row.readNullable<String>('artist'),
            album: row.readNullable<String>('album'),
            albumId: row.readNullable<String>('album_external_id'),
            artistId: row.readNullable<String>('artist_external_id'),
            artId: row.readNullable<String>('art_id'),
            duration: Duration(milliseconds: row.read<int>('duration_ms')),
            track: row.readNullable<int>('track_number'),
            discNumber: row.readNullable<int>('disc_number'),
            year: row.readNullable<int>('year'),
            genre: row.readNullable<String>('genre'),
            mbid: row.readNullable<String>('mbid'),
          ),
          favourite: row.read<int>('favourite') != 0,
          plays: row.read<int>('plays'),
          lastPlayed: row.readNullable<DateTime>('last_played'),
        ),
    ];
  }

  /// Finds an existing canonical track matching [identity], using:
  /// 1) MusicBrainz ID (if present)
  /// 2) Exact fingerprint
  /// 3) Fingerprint base prefix with continuous duration window
  Future<TrackRow?> findMatchingTrack(TrackIdentity identity) async {
    if (identity.mbid != null && identity.mbid!.isNotEmpty) {
      final matched = await (select(
        tracks,
      )..where((track) => track.mbid.equals(identity.mbid!))).getSingleOrNull();
      if (matched != null) return matched;
    }

    final byFp =
        await (select(
              tracks,
            )..where((track) => track.fingerprint.equals(identity.fingerprint)))
            .getSingleOrNull();
    if (byFp != null) return byFp;

    if (identity.duration > Duration.zero) {
      final base = identity.baseFingerprint;
      final candidates =
          await (select(tracks)..where(
                (track) =>
                    track.fingerprint.equals(base) |
                    track.fingerprint.like('$base|%'),
              ))
              .get();
      for (final candidate in candidates) {
        final candidateIdentity = TrackIdentity(
          title: candidate.title,
          artist: candidate.artist,
          duration: Duration(milliseconds: candidate.durationMs),
          mbid: candidate.mbid,
        );
        if (identity.matches(candidateIdentity)) {
          return candidate;
        }
      }
    }
    return null;
  }

  /// Writes or refreshes the row for one imported file, keyed by its library
  /// and copied path, and reports whether the row is new. Re-importing into
  /// the same library therefore updates the row instead of adding a second
  /// copy of the same song.
  Future<bool> upsertLocalFile(LocalFilesCompanion row) async {
    final existing = await localFileRow(row.sourceId.value, row.path.value);
    await into(localFiles).insert(
      row,
      // Identity is the library plus the copied path, not the auto-increment
      // row id: a conflict here means "the same file is already imported into
      // this library", which must update it.
      onConflict: DoUpdate(
        (old) => row,
        target: [localFiles.sourceId, localFiles.path],
      ),
    );
    return existing == null;
  }

  /// Every file one local library holds, or every local file when [sourceId]
  /// is omitted (the backup and migration reads).
  Future<List<LocalFileRow>> localFileRows([String? sourceId]) {
    final query = select(localFiles);
    if (sourceId != null) {
      query.where((file) => file.sourceId.equals(sourceId));
    }
    return (query..orderBy([
          (file) => OrderingTerm(expression: file.album),
          (file) => OrderingTerm(expression: file.discNumber),
          (file) => OrderingTerm(expression: file.trackNumber),
          (file) => OrderingTerm(expression: file.title),
        ]))
        .get();
  }

  Future<LocalFileRow?> localFileRow(String sourceId, String path) =>
      (select(localFiles)..where(
            (file) => file.sourceId.equals(sourceId) & file.path.equals(path),
          ))
          .getSingleOrNull();

  /// Forgets every file row one local library owns, e.g. when that library is
  /// removed. The files themselves are left on disk: a chosen folder may hold
  /// music the user put there, and removing a library must not delete it.
  Future<void> deleteLocalFiles(String sourceId) => (delete(
    localFiles,
  )..where((file) => file.sourceId.equals(sourceId))).go();

  /// Forgets the rows of files that are no longer in a local library's folder,
  /// together with the links that made them playable.
  ///
  /// Used by a rescan rather than by removal: the files were deleted outside
  /// the app, so the index must stop naming them. Their canonical tracks stay,
  /// exactly as they do when a server is removed, because lyrics and history
  /// belong to the song and not to the copy.
  Future<int> removeLocalFiles(String sourceId, Iterable<String> paths) async {
    final missing = paths.toSet().toList();
    if (missing.isEmpty) return 0;
    await transaction(() async {
      for (var start = 0; start < missing.length; start += 400) {
        final end = start + 400 < missing.length ? start + 400 : missing.length;
        final chunk = missing.sublist(start, end);
        await (delete(trackLinks)..where(
              (link) =>
                  link.sourceId.equals(sourceId) & link.externalId.isIn(chunk),
            ))
            .go();
        await (delete(localFiles)..where(
              (file) => file.sourceId.equals(sourceId) & file.path.isIn(chunk),
            ))
            .go();
      }
    });
    return missing.length;
  }

  /// Exports all tracks, links, cached lyrics, and play events as a JSON-encodable map.
  ///
  /// Local files are deliberately left out: their rows point at copies that
  /// live on *this* device, so a backup restored elsewhere would claim music
  /// it does not have. The canonical tracks still travel, which is what keeps
  /// their lyrics and play history.
  Future<Map<String, dynamic>> exportData() async {
    final allTracks = await select(tracks).get();
    final allLinks = await select(trackLinks).get();
    final allLyrics = await select(lyricsEntries).get();
    final allPlays = await select(playEvents).get();

    return {
      'tracks': [
        for (final t in allTracks)
          {
            'id': t.id,
            'title': t.title,
            'artist': t.artist,
            'albumArtist': t.albumArtist,
            'album': t.album,
            'genre': t.genre,
            'year': t.year,
            'trackNumber': t.trackNumber,
            'discNumber': t.discNumber,
            'durationMs': t.durationMs,
            'mbid': t.mbid,
            'fingerprint': t.fingerprint,
            'createdAt': t.createdAt.toIso8601String(),
            'updatedAt': t.updatedAt.toIso8601String(),
          },
      ],
      'links': [
        // A local link names a file on the exporting device; the file is not
        // in the backup, so the link would dangle on another device.
        for (final l in allLinks)
          if (!isLocalSourceId(l.sourceId))
            {
              'trackId': l.trackId,
              'sourceId': l.sourceId,
              'externalId': l.externalId,
              'albumExternalId': l.albumExternalId,
              'artistExternalId': l.artistExternalId,
              'artId': l.artId,
              'linkedAt': l.linkedAt.toIso8601String(),
              'lastSeenAt': l.lastSeenAt.toIso8601String(),
            },
      ],
      'lyrics': [
        for (final e in allLyrics)
          {
            'trackId': e.trackId,
            'lines': e.lines,
            'synced': e.synced,
            'language': e.language,
            'origin': e.origin,
            'remoteId': e.remoteId,
            'fetchedAt': e.fetchedAt.toIso8601String(),
            'translationLanguage': e.translationLanguage,
            'translationEngine': e.translationEngine,
          },
      ],
      'plays': [
        for (final p in allPlays)
          {
            'trackId': p.trackId,
            'sourceId': p.sourceId,
            'startedAt': p.startedAt.toIso8601String(),
            'listenedMs': p.listenedMs,
            'positionMs': p.positionMs,
            'completed': p.completed,
          },
      ],
    };
  }

  /// Imports and merges tracks, links, lyrics, and play events from an export map.
  /// Track IDs are dynamically re-mapped to avoid foreign key collisions.
  /// Returns counts of merged/inserted entities.
  Future<({int tracks, int links, int lyrics, int plays})> importData(
    Map<String, dynamic> data,
  ) {
    return transaction(() async {
      final idMap = <int, int>{};
      var tracksCount = 0;
      var linksCount = 0;
      var lyricsCount = 0;
      var playsCount = 0;

      final rawTracks = data['tracks'];
      if (rawTracks is List) {
        for (final raw in rawTracks) {
          if (raw is! Map) continue;
          final oldId = raw['id'];
          if (oldId is! int) continue;

          final title = raw['title'] as String? ?? 'Unknown';
          final artist = raw['artist'] as String?;
          final albumArtist = raw['albumArtist'] as String?;
          final album = raw['album'] as String?;
          final genre = raw['genre'] as String?;
          final year = raw['year'] as int?;
          final trackNumber = raw['trackNumber'] as int?;
          final discNumber = raw['discNumber'] as int?;
          final durationMs = (raw['durationMs'] as num?)?.toInt() ?? 0;
          final mbid = raw['mbid'] as String?;
          final fingerprint =
              raw['fingerprint'] as String? ??
              trackFingerprint(
                title: title,
                artist: artist,
                duration: Duration(milliseconds: durationMs),
              );
          final createdAtStr = raw['createdAt'] as String?;
          final createdAt = createdAtStr != null
              ? DateTime.tryParse(createdAtStr) ?? DateTime.now()
              : DateTime.now();
          final updatedAtStr = raw['updatedAt'] as String?;
          final updatedAt = updatedAtStr != null
              ? DateTime.tryParse(updatedAtStr) ?? DateTime.now()
              : DateTime.now();

          final identity = TrackIdentity(
            title: title,
            artist: artist,
            albumArtist: albumArtist,
            album: album,
            genre: genre,
            year: year,
            trackNumber: trackNumber,
            discNumber: discNumber,
            duration: Duration(milliseconds: durationMs),
            mbid: mbid,
          );

          final matched = await findMatchingTrack(identity);
          if (matched != null) {
            idMap[oldId] = matched.id;
            final needsUpdate =
                (matched.album == null && album != null) ||
                (matched.albumArtist == null && albumArtist != null) ||
                (matched.genre == null && genre != null) ||
                (matched.year == null && year != null) ||
                (matched.trackNumber == null && trackNumber != null) ||
                (matched.discNumber == null && discNumber != null) ||
                (matched.mbid == null && mbid != null);
            if (needsUpdate) {
              await (update(
                tracks,
              )..where((t) => t.id.equals(matched.id))).write(
                TracksCompanion(
                  albumArtist: Value.absentIfNull(albumArtist),
                  album: Value.absentIfNull(album),
                  genre: Value.absentIfNull(genre),
                  year: Value.absentIfNull(year),
                  trackNumber: Value.absentIfNull(trackNumber),
                  discNumber: Value.absentIfNull(discNumber),
                  mbid: Value.absentIfNull(mbid),
                  updatedAt: Value(DateTime.now()),
                ),
              );
            }
          } else {
            final newId = await into(tracks).insert(
              TracksCompanion.insert(
                title: title,
                fingerprint: fingerprint,
                createdAt: createdAt,
                updatedAt: updatedAt,
                artist: Value.absentIfNull(artist),
                albumArtist: Value.absentIfNull(albumArtist),
                album: Value.absentIfNull(album),
                genre: Value.absentIfNull(genre),
                year: Value.absentIfNull(year),
                trackNumber: Value.absentIfNull(trackNumber),
                discNumber: Value.absentIfNull(discNumber),
                durationMs: Value(durationMs),
                mbid: Value.absentIfNull(mbid),
              ),
            );
            idMap[oldId] = newId;
            tracksCount++;
          }
        }
      }

      final rawLinks = data['links'];
      if (rawLinks is List) {
        for (final raw in rawLinks) {
          if (raw is! Map) continue;
          final oldTrackId = raw['trackId'];
          if (oldTrackId is! int) continue;
          final localTrackId = idMap[oldTrackId];
          if (localTrackId == null) continue;

          final sourceId = raw['sourceId'] as String?;
          final externalId = raw['externalId'] as String?;
          if (sourceId == null || externalId == null) continue;
          // A local link names a file in the exporting device's storage; the
          // file is not in the backup, so the link would dangle here.
          if (isLocalSourceId(sourceId)) continue;

          final albumExternalId = raw['albumExternalId'] as String?;
          final artistExternalId = raw['artistExternalId'] as String?;
          final artId = raw['artId'] as String?;
          final linkedAtStr = raw['linkedAt'] as String?;
          final linkedAt = linkedAtStr != null
              ? DateTime.tryParse(linkedAtStr) ?? DateTime.now()
              : DateTime.now();
          final lastSeenAtStr = raw['lastSeenAt'] as String?;
          final lastSeenAt = lastSeenAtStr != null
              ? DateTime.tryParse(lastSeenAtStr) ?? linkedAt
              : linkedAt;

          await into(trackLinks).insert(
            TrackLinksCompanion.insert(
              trackId: localTrackId,
              sourceId: sourceId,
              externalId: externalId,
              albumExternalId: Value.absentIfNull(albumExternalId),
              artistExternalId: Value.absentIfNull(artistExternalId),
              artId: Value.absentIfNull(artId),
              linkedAt: linkedAt,
              lastSeenAt: lastSeenAt,
            ),
            onConflict: DoUpdate(
              (old) => TrackLinksCompanion(
                trackId: Value(localTrackId),
                lastSeenAt: Value(lastSeenAt),
                albumExternalId: Value.absentIfNull(albumExternalId),
                artistExternalId: Value.absentIfNull(artistExternalId),
                artId: Value.absentIfNull(artId),
              ),
              target: [trackLinks.sourceId, trackLinks.externalId],
            ),
          );
          linksCount++;
        }
      }

      final rawLyrics = data['lyrics'];
      if (rawLyrics is List) {
        for (final raw in rawLyrics) {
          if (raw is! Map) continue;
          final oldTrackId = raw['trackId'];
          if (oldTrackId is! int) continue;
          final localTrackId = idMap[oldTrackId];
          if (localTrackId == null) continue;

          final lines = raw['lines'];
          if (lines is! String) continue;
          final synced = raw['synced'] == true;
          final language = raw['language'] as String?;
          final origin = raw['origin'] as String? ?? 'library';
          final remoteId = raw['remoteId'] as int?;
          final fetchedAtStr = raw['fetchedAt'] as String?;
          final fetchedAt = fetchedAtStr != null
              ? DateTime.tryParse(fetchedAtStr) ?? DateTime.now()
              : DateTime.now();
          final translationLanguage = raw['translationLanguage'] as String?;
          final translationEngine = raw['translationEngine'] as String?;

          final existing = await (select(
            lyricsEntries,
          )..where((e) => e.trackId.equals(localTrackId))).getSingleOrNull();

          if (existing == null) {
            await into(lyricsEntries).insert(
              LyricsEntriesCompanion.insert(
                trackId: Value(localTrackId),
                lines: lines,
                synced: synced,
                language: Value.absentIfNull(language),
                origin: origin,
                remoteId: Value.absentIfNull(remoteId),
                fetchedAt: fetchedAt,
                translationLanguage: Value.absentIfNull(translationLanguage),
                translationEngine: Value.absentIfNull(translationEngine),
              ),
            );
            lyricsCount++;
          } else {
            final existingOrigin = existing.origin;
            final incomingHasLyrics = origin != 'none';
            if (existingOrigin == 'none' && incomingHasLyrics) {
              await (update(
                lyricsEntries,
              )..where((e) => e.trackId.equals(localTrackId))).write(
                LyricsEntriesCompanion(
                  lines: Value(lines),
                  synced: Value(synced),
                  language: Value(language),
                  origin: Value(origin),
                  remoteId: Value(remoteId),
                  fetchedAt: Value(fetchedAt),
                  translationLanguage: Value(translationLanguage),
                  translationEngine: Value(translationEngine),
                ),
              );
              lyricsCount++;
            } else if (fetchedAt.isAfter(existing.fetchedAt) &&
                incomingHasLyrics) {
              await (update(
                lyricsEntries,
              )..where((e) => e.trackId.equals(localTrackId))).write(
                LyricsEntriesCompanion(
                  lines: Value(lines),
                  synced: Value(synced),
                  language: Value(language),
                  origin: Value(origin),
                  remoteId: Value(remoteId),
                  fetchedAt: Value(fetchedAt),
                  translationLanguage: Value(translationLanguage),
                  translationEngine: Value(translationEngine),
                ),
              );
              lyricsCount++;
            }
          }
        }
      }

      final rawPlays = data['plays'];
      if (rawPlays is List) {
        for (final raw in rawPlays) {
          if (raw is! Map) continue;
          final oldTrackId = raw['trackId'];
          if (oldTrackId is! int) continue;
          final localTrackId = idMap[oldTrackId];
          if (localTrackId == null) continue;

          final sourceId = raw['sourceId'] as String? ?? '';
          final startedAtStr = raw['startedAt'] as String?;
          if (startedAtStr == null) continue;
          final startedAt = DateTime.tryParse(startedAtStr);
          if (startedAt == null) continue;

          final listenedMs = (raw['listenedMs'] as num?)?.toInt() ?? 0;
          final positionMs = (raw['positionMs'] as num?)?.toInt() ?? 0;
          final completed = raw['completed'] == true;

          final existing =
              await (select(playEvents)..where(
                    (p) =>
                        p.trackId.equals(localTrackId) &
                        p.startedAt.equals(startedAt),
                  ))
                  .getSingleOrNull();

          if (existing == null) {
            await into(playEvents).insert(
              PlayEventsCompanion.insert(
                trackId: localTrackId,
                sourceId: sourceId,
                startedAt: startedAt,
                listenedMs: Value(listenedMs),
                positionMs: Value(positionMs),
                completed: Value(completed),
              ),
            );
            playsCount++;
          }
        }
      }

      return (
        tracks: tracksCount,
        links: linksCount,
        lyrics: lyricsCount,
        plays: playsCount,
      );
    });
  }
}

/// Whether this device likes one track, and when that answer last changed.
extension FavouriteQuery on LibraryDatabase {
  /// The device's own answer for [trackId]. Null when it has never been set.
  Future<FavouriteTrackRow?> favouriteOf(int trackId) => (select(
    favouriteTracks,
  )..where((row) => row.trackId.equals(trackId))).getSingleOrNull();

  /// Writes the device's answer and returns it.
  ///
  /// One row per track, so the answer replaces rather than appends: there is
  /// no history to keep, and a toggle that wrote a second row would make the
  /// next read ambiguous.
  Future<void> setFavourite(
    int trackId, {
    required bool favourite,
    DateTime? at,
  }) async {
    final now = at ?? DateTime.now();
    await into(favouriteTracks).insertOnConflictUpdate(
      FavouriteTracksCompanion.insert(
        trackId: Value(trackId),
        favourite: favourite,
        updatedAt: now,
      ),
    );
  }

  /// Every track this device likes, newest decision first.
  Future<List<FavouriteTrackRow>> allFavourites() =>
      (select(favouriteTracks)
            ..where((row) => row.favourite.equals(true))
            ..orderBy([(row) => OrderingTerm.desc(row.updatedAt)]))
          .get();

  /// Playable tracks this device explicitly likes (`favourite = 1`), ordered
  /// newest-hearted first.
  Future<List<LibrarySong>> recentFavouriteSongs({int limit = 20}) async {
    final rows = await customSelect(
      'SELECT t.title, t.artist, t.album, t.genre, t.year, '
      't.track_number, t.disc_number, t.duration_ms, t.mbid, '
      'l.source_id, l.external_id, l.album_external_id, '
      'l.artist_external_id, l.art_id '
      'FROM favourite_tracks f '
      'JOIN tracks t ON t.id = f.track_id '
      'JOIN track_links l ON l.track_id = t.id '
      'WHERE f.favourite = 1 '
      'GROUP BY t.id '
      'ORDER BY f.updated_at DESC '
      'LIMIT ?',
      variables: [Variable.withInt(limit)],
    ).get();
    return [
      for (final row in rows)
        LibrarySong(
          sourceId: row.read<String>('source_id'),
          id: row.read<String>('external_id'),
          title: row.read<String>('title'),
          artist: row.readNullable<String>('artist'),
          album: row.readNullable<String>('album'),
          albumId: row.readNullable<String>('album_external_id'),
          artistId: row.readNullable<String>('artist_external_id'),
          artId: row.readNullable<String>('art_id'),
          duration: Duration(milliseconds: row.read<int>('duration_ms')),
          track: row.readNullable<int>('track_number'),
          discNumber: row.readNullable<int>('disc_number'),
          year: row.readNullable<int>('year'),
          genre: row.readNullable<String>('genre'),
          mbid: row.readNullable<String>('mbid'),
        ),
    ];
  }
}

/// Whether this device likes one album or playlist.
///
/// The record is the row's own: no track is adopted, no library has to still
/// be connected, and a Solink playlist (which no library can describe) is
/// stored the same way an album is.
extension CollectionFavouriteQuery on LibraryDatabase {
  /// The device's answer for one thing, or null when it has never been set.
  Future<CollectionFavouriteRow?> collectionFavouriteOf(
    String kind,
    String sourceId,
    String externalId,
  ) =>
      (select(collectionFavourites)..where(
            (row) =>
                row.kind.equals(kind) &
                row.sourceId.equals(sourceId) &
                row.externalId.equals(externalId),
          ))
          .getSingleOrNull();

  /// Writes or clears the device's answer for one thing.
  ///
  /// One row per thing, so this replaces rather than appends; clearing
  /// deletes, because "not a favourite" is the absence of an opinion and a
  /// row saying so would have to be filtered out of every read.
  Future<void> setCollectionFavourite(
    CollectionFavouritesCompanion row, {
    required bool value,
  }) async {
    if (!value) {
      await (delete(collectionFavourites)..where(
            (candidate) =>
                candidate.kind.equals(row.kind.value) &
                candidate.sourceId.equals(row.sourceId.value) &
                candidate.externalId.equals(row.externalId.value),
          ))
          .go();
      return;
    }
    await into(collectionFavourites).insertOnConflictUpdate(row);
  }

  /// Every album and playlist this device likes, newest decision first.
  Future<List<CollectionFavouriteRow>> allCollectionFavourites() => (select(
    collectionFavourites,
  )..orderBy([(row) => OrderingTerm.desc(row.updatedAt)])).get();
}

/// Device-owned playlists: the ones this app created, not a server's.
extension LocalPlaylistQuery on LibraryDatabase {
  /// Creates a playlist and returns its id.
  Future<int> createPlaylist(String name, {DateTime? at}) async {
    final now = at ?? DateTime.now();
    return into(localPlaylists).insert(
      LocalPlaylistsCompanion.insert(
        name: name,
        createdAt: now,
        updatedAt: now,
      ),
    );
  }

  /// Adds [trackIds] to the end of [playlistId], in order.
  ///
  /// Positions continue from the current tail rather than counting rows:
  /// deleting an entry must not renumber the rest, or a reorder would silently
  /// move tracks the user did not touch.
  Future<void> appendToPlaylist(
    int playlistId,
    List<int> trackIds, {
    DateTime? at,
  }) async {
    if (trackIds.isEmpty) return;
    final now = at ?? DateTime.now();
    await transaction(() async {
      final tail =
          await (selectOnly(localPlaylistEntries)
                ..addColumns([localPlaylistEntries.position.max()])
                ..where(localPlaylistEntries.playlistId.equals(playlistId)))
              .map((row) => row.read(localPlaylistEntries.position.max()))
              .getSingleOrNull();
      var position = (tail ?? 0) + 1;
      for (final trackId in trackIds) {
        await into(localPlaylistEntries).insert(
          LocalPlaylistEntriesCompanion.insert(
            playlistId: playlistId,
            trackId: trackId,
            position: position++,
            addedAt: now,
          ),
        );
      }
      await (update(localPlaylists)..where((row) => row.id.equals(playlistId)))
          .write(LocalPlaylistsCompanion(updatedAt: Value(now)));
    });
  }

  /// Every device-owned playlist, newest change first.
  Future<List<LocalPlaylistRow>> localPlaylists_() => (select(
    localPlaylists,
  )..orderBy([(row) => OrderingTerm.desc(row.updatedAt)])).get();

  /// The entries of one device-owned playlist, in position order.
  Future<List<LocalPlaylistEntryRow>> playlistEntries(int playlistId) =>
      (select(localPlaylistEntries)
            ..where((row) => row.playlistId.equals(playlistId))
            ..orderBy([(row) => OrderingTerm.asc(row.position)]))
          .get();

  /// Renames a device-owned playlist and marks the change.
  Future<void> renamePlaylist(int playlistId, String name, {DateTime? at}) =>
      (update(localPlaylists)..where((row) => row.id.equals(playlistId))).write(
        LocalPlaylistsCompanion(
          name: Value(name),
          updatedAt: Value(at ?? DateTime.now()),
        ),
      );

  /// Removes a device-owned playlist; its entries follow by cascade.
  Future<void> deletePlaylist(int playlistId) =>
      (delete(localPlaylists)..where((row) => row.id.equals(playlistId))).go();

  /// Removes one entry, keeping the rest at their positions: deleting must
  /// not renumber, or a later reorder would move tracks the user did not
  /// touch (the same rule [appendToPlaylist] follows at the tail).
  Future<void> removePlaylistEntry(int playlistId, int entryId) async {
    await (delete(localPlaylistEntries)..where(
          (row) => row.id.equals(entryId) & row.playlistId.equals(playlistId),
        ))
        .go();
    await (update(localPlaylists)..where((row) => row.id.equals(playlistId)))
        .write(LocalPlaylistsCompanion(updatedAt: Value(DateTime.now())));
  }

  /// Removes several entries in one transaction, keeping the survivors at
  /// their positions for the same reason a single removal does.
  Future<void> removePlaylistEntries(int playlistId, List<int> entryIds) async {
    if (entryIds.isEmpty) return;
    await transaction(() async {
      await (delete(localPlaylistEntries)..where(
            (row) => row.id.isIn(entryIds) & row.playlistId.equals(playlistId),
          ))
          .go();
      await (update(localPlaylists)..where((row) => row.id.equals(playlistId)))
          .write(LocalPlaylistsCompanion(updatedAt: Value(DateTime.now())));
    });
  }
}

/// Tracks kept on this device for offline play.
extension DownloadQuery on LibraryDatabase {
  /// The row for one library item, or null when it is not downloaded.
  Future<DownloadRow?> downloadOf(String sourceId, String externalId) =>
      (select(downloads)..where(
            (row) =>
                row.sourceId.equals(sourceId) &
                row.externalId.equals(externalId),
          ))
          .getSingleOrNull();

  /// Every download, newest first.
  Future<List<DownloadRow>> allDownloads() => (select(
    downloads,
  )..orderBy([(row) => OrderingTerm.desc(row.downloadedAt)])).get();

  /// Writes the row for one downloaded item, replacing any earlier copy of
  /// the same library item rather than keeping two files for one track.
  Future<void> upsertDownload(DownloadsCompanion row) => into(downloads).insert(
    row,
    onConflict: DoUpdate(
      (old) => row,
      target: [downloads.sourceId, downloads.externalId],
    ),
  );

  /// Forgets one download. The file is the caller's to delete: a row that
  /// outlives its bytes is what "not downloaded" means, and a file with no
  /// row is swept by the same service later.
  Future<void> removeDownload(String sourceId, String externalId) =>
      (delete(downloads)..where(
            (row) =>
                row.sourceId.equals(sourceId) &
                row.externalId.equals(externalId),
          ))
          .go();

  Future<void> clearDownloads() => delete(downloads).go();

  /// How many tracks are kept, and how many bytes they take.
  Future<({int count, int bytes})> downloadTotals() async {
    final row = await customSelect(
      'SELECT COUNT(*) AS n, COALESCE(SUM(size_bytes), 0) AS bytes '
      'FROM downloads',
    ).getSingle();
    return (count: row.read<int>('n'), bytes: row.read<int>('bytes'));
  }
}

/// Cached API responses, so a screen reads what it last saw when the network
/// is gone.
extension HttpCacheQuery on LibraryDatabase {
  Future<HttpCacheRow?> cachedResponse(String key) => (select(
    httpCache,
  )..where((row) => row.key.equals(key))).getSingleOrNull();

  /// Writes an answer, replacing the previous one for the same request.
  Future<void> putCachedResponse(HttpCacheRow row) => into(httpCache)
      .insert(row, onConflict: DoUpdate((old) => row, target: [httpCache.key]));

  /// Marks an expired-but-usable answer as having been served from disk, so a
  /// later offline read knows the difference between "never fetched" and
  /// "fetched once, currently unreachable".
  Future<void> touchCachedResponse(String key) =>
      (update(httpCache)..where((row) => row.key.equals(key))).write(
        const HttpCacheCompanion(stale: Value(true)),
      );

  /// Drops answers that expired before [before].
  Future<int> pruneCache(DateTime before) => (delete(
    httpCache,
  )..where((row) => row.expiresAt.isSmallerThanValue(before))).go();

  Future<void> clearCache() => delete(httpCache).go();

  /// Drops every entry one library stored: keys are `'<scope> GET …'`, so the
  /// scope is a prefix and needs no second column.
  Future<int> clearScope(String scope) =>
      (delete(httpCache)..where((row) => row.key.like('$scope %'))).go();

  /// How many answers are stored and how many bytes their bodies take.
  Future<({int count, int bytes})> cacheTotals() async {
    final row = await customSelect(
      'SELECT COUNT(*) AS n, COALESCE(SUM(LENGTH(body)), 0) AS bytes '
      'FROM http_cache',
    ).getSingle();
    return (count: row.read<int>('n'), bytes: row.read<int>('bytes'));
  }
}

/// The stored answers of the app's own list reads.
extension LibrarySnapshotQuery on LibraryDatabase {
  /// One read's last answer, or null when it has never answered.
  Future<LibrarySnapshotRow?> librarySnapshot(String key) => (select(
    librarySnapshots,
  )..where((row) => row.key.equals(key))).getSingleOrNull();

  /// Writes a read's answer, replacing the previous one for the same read.
  Future<void> putLibrarySnapshot(LibrarySnapshotRow row) =>
      into(librarySnapshots).insert(
        row,
        onConflict: DoUpdate((old) => row, target: [librarySnapshots.key]),
      );

  /// Drops every snapshot whose key starts with [prefix], e.g. one removed
  /// library's playlist pages.
  Future<int> clearLibrarySnapshotsWithPrefix(String prefix) =>
      (delete(librarySnapshots)..where((row) => row.key.like('$prefix%'))).go();

  /// Drops snapshots last written before [before].
  Future<int> pruneLibrarySnapshots(DateTime before) => (delete(
    librarySnapshots,
  )..where((row) => row.storedAt.isSmallerThanValue(before))).go();

  Future<void> clearLibrarySnapshots() => delete(librarySnapshots).go();

  /// How many snapshots are held, and how many bytes their bodies take.
  Future<({int count, int bytes})> librarySnapshotTotals() async {
    final row = await customSelect(
      'SELECT COUNT(*) AS n, COALESCE(SUM(LENGTH(body)), 0) AS bytes '
      'FROM library_snapshots',
    ).getSingle();
    return (count: row.read<int>('n'), bytes: row.read<int>('bytes'));
  }
}

/// Cached Apple Music metadata lookups.
extension AppleMetadataCacheQuery on LibraryDatabase {
  Future<AppleMetadataCacheRow?> appleMetadataEntry(String key) => (select(
    appleMetadataCacheEntries,
  )..where((row) => row.key.equals(key))).getSingleOrNull();

  Future<void> putAppleMetadataEntry(AppleMetadataCacheRow row) =>
      into(appleMetadataCacheEntries).insert(
        row,
        onConflict: DoUpdate(
          (old) => row,
          target: [appleMetadataCacheEntries.key],
        ),
      );

  Future<int> pruneAppleMetadataCache(DateTime before) => (delete(
    appleMetadataCacheEntries,
  )..where((row) => row.expiresAt.isSmallerThanValue(before))).go();

  Future<void> clearAppleMetadataCache() =>
      delete(appleMetadataCacheEntries).go();
}
