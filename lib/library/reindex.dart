/// Rebuilding this device's index from every connected library.
///
/// The local library fills itself as the user browses: a read adopts the songs
/// it saw, and a row left behind by a failed import or an edited tag can keep a
/// page looking wrong long after the library itself changed. A reindex is the
/// deliberate answer — every connected library is read again, local folders are
/// walked from disk, and the links and cached pages built on the old answers
/// are replaced.
library;

import 'package:easy_localization/easy_localization.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../core/connectivity.dart';
import '../widgets/common.dart';
import 'catalog.dart';
import 'local_import.dart';
import 'local_library.dart';
import 'models.dart';
import 'plugins/plugin_host.dart';
import 'providers.dart';
import 'source.dart';
import 'store.dart';

/// What one reindex pass did, in the words Settings reports.
class LibraryReindexResult {
  /// Libraries that were read to the end.
  final int libraries;

  /// Distinct tracks the pass found across them.
  final int tracks;

  /// Stale links dropped, including local files that left their folder.
  final int removedLinks;

  /// Canonical songs forgotten because no connected library can serve them.
  final int removedTracks;

  /// Problems that did not stop the rest of the pass, already naming the
  /// library or file they belong to.
  final List<String> failures;

  const LibraryReindexResult({
    required this.libraries,
    required this.tracks,
    required this.removedLinks,
    this.removedTracks = 0,
    this.failures = const [],
  });
}

/// The reindex row's live state: whether a pass is running and, while it is,
/// which library it has reached.
class LibraryReindexState {
  final bool running;
  final String? sourceName;
  final LibraryReindexResult? lastResult;

  const LibraryReindexState({
    this.running = false,
    this.sourceName,
    this.lastResult,
  });
}

/// The one maintenance action that repairs the index.
///
/// Kept as a notifier rather than a function so the Settings row can show the
/// library it is reading and a second tap cannot start a second pass over the
/// same database.
final libraryReindexProvider =
    NotifierProvider<LibraryReindex, LibraryReindexState>(LibraryReindex.new);

class LibraryReindex extends Notifier<LibraryReindexState> {
  @override
  LibraryReindexState build() => const LibraryReindexState();

  /// Reads every connected library and rebuilds the links the device keeps.
  ///
  /// Local folders are walked from disk because their rows are the index;
  /// remote libraries are enumerated album by album and playlist by playlist,
  /// adopting every track. A source that fails is reported and the pass moves
  /// on, so one dead server cannot make the button useless for the rest.
  Future<LibraryReindexResult> run() async {
    if (state.running) {
      return state.lastResult ??
          const LibraryReindexResult(libraries: 0, tracks: 0, removedLinks: 0);
    }

    final configs = ref.read(sourceStoreProvider);
    final sources = ref.read(librarySourceByIdProvider);
    final catalog = ref.read(libraryCatalogProvider);
    final snapshots = ref.read(snapshotCacheProvider);
    final cache = ref.read(responseCacheProvider);
    final online = ref.read(networkStatusProvider);
    final failures = <String>[];
    var libraries = 0;
    var tracks = 0;
    var removed = 0;
    var removedTracks = 0;

    state = const LibraryReindexState(running: true);

    try {
      await snapshots?.clear();
    } catch (error) {
      failures.add('${'settingsReindexCacheFailed'.tr()}: $error');
    }

    if (catalog == null) {
      final result = LibraryReindexResult(
        libraries: 0,
        tracks: 0,
        removedLinks: 0,
        failures: [...failures, 'settingsReindexUnavailable'.tr()],
      );
      state = LibraryReindexState(lastResult: result);
      return result;
    }

    for (var index = 0; index < configs.length; index++) {
      final config = configs[index];
      final source = sources[config.id];
      if (source == null) {
        failures.add(
          '${config.displayName}: ${'commonLibraryUnreachable'.tr()}',
        );
        continue;
      }

      state = LibraryReindexState(
        running: true,
        sourceName: source.displayName,
      );

      if (source is LocalLibrarySource) {
        try {
          final service = await ref.read(
            localImportServiceProvider(source.id).future,
          );
          if (service == null) {
            failures.add(
              '${source.displayName}: ${'commonLibraryUnreachable'.tr()}',
            );
            continue;
          }
          final result = await service.rescan();
          libraries++;
          tracks += result.scanned;
          removed += result.removed;
          failures.addAll(result.failures);
        } catch (error) {
          failures.add('${source.displayName}: ${describeServerError(error)}');
        }
        continue;
      }

      if (!online) {
        failures.add('${source.displayName}: ${'settingsReindexOffline'.tr()}');
        continue;
      }

      try {
        // The enumeration is the new answer, so the cached one must not be
        // replayed underneath it. A plugin caches under its provider rather
        // than the connection, so that scope has to go too.
        await cache?.invalidateScope(source.id);
        if (source.kind == LibraryKind.plugin) {
          final providerId = source.config.auth['providerId'];
          if (providerId != null && providerId.isNotEmpty) {
            await cache?.invalidateScope(
              PluginHost.cacheScopeFor(source.config.baseUrl, providerId),
            );
          }
        }
        final result = await _reindexRemote(source, catalog);
        libraries++;
        tracks += result.tracks;
        removed += result.removed;
        failures.addAll(result.failures);
      } catch (error) {
        failures.add('${source.displayName}: ${describeServerError(error)}');
      }
    }

    // A song that no source can serve after the links were rebuilt is a record
    // of something every library has lost. Removing it also removes the
    // lyrics, plays and playlist entries that hang off it: they describe a
    // song this device can no longer play.
    try {
      removedTracks = await catalog.pruneOrphanTracks();
    } catch (error) {
      failures.add('${'settingsReindexPruneFailed'.tr()}: $error');
    }

    // Every list page was drawn from the old index and old snapshots; rebuild
    // them once the pass is finished rather than after each library, so a page
    // never shows a half-reindexed library beside an untouched one.
    ref
      ..invalidate(libraryStatsProvider)
      ..invalidate(storedLyricsProvider)
      ..invalidate(recentAlbumsProvider)
      ..invalidate(randomSongsProvider)
      ..invalidate(playlistsProvider)
      ..invalidate(landingShelvesProvider)
      ..invalidate(libraryArtistsProvider)
      ..invalidate(libraryDigestsProvider)
      ..invalidate(shuffleSeedsProvider)
      ..invalidate(responseCacheTotalsProvider);

    final result = LibraryReindexResult(
      libraries: libraries,
      tracks: tracks,
      removedLinks: removed,
      removedTracks: removedTracks,
      failures: failures,
    );
    state = LibraryReindexState(lastResult: result);
    return result;
  }

  /// Reads one remote library's holdings and refreshes its links.
  Future<({int tracks, int removed, List<String> failures})> _reindexRemote(
    LibrarySource source,
    LibraryCatalog catalog,
  ) async {
    final seen = <String>{};
    final failures = <String>[];

    Future<void> take(Iterable<LibrarySong> songs) async {
      final batch = [
        for (final song in songs)
          if (song.sourceId == source.id) song,
      ];
      if (batch.isEmpty) return;
      await catalog.adoptAll(batch);
      for (final song in batch) {
        seen.add(song.id);
      }
    }

    if (source is WholeLibrarySource) {
      await for (final batch in source.allSongBatches()) {
        await take(batch);
      }
    } else {
      await _walkAlbums(source, take, failures);
      await _walkPlaylists(source, take, failures);
      if (source is RatedSource) {
        try {
          await take(await source.favouriteSongs());
        } catch (error) {
          failures.add(
            '${source.displayName} · ${'settingsReindexFavourites'.tr()}: '
            '${describeServerError(error)}',
          );
        }
      }
    }

    // Only a whole-library enumeration is complete enough to say what is gone.
    // A store can hold a track that no album or playlist lists, and pruning
    // there would turn a playable song into an orphan.
    final removed = source is WholeLibrarySource
        ? await catalog.pruneLinks(source.id, seen)
        : 0;
    return (tracks: seen.length, removed: removed, failures: failures);
  }

  /// Walks a library's album pages and reads every album's tracklist.
  Future<void> _walkAlbums(
    LibrarySource source,
    Future<void> Function(Iterable<LibrarySong> songs) take,
    List<String> failures,
  ) async {
    const pageSize = 100;
    var offset = 0;
    final seenAlbums = <String>{};
    while (true) {
      final page = await source.albums(limit: pageSize, offset: offset);
      if (page.isEmpty) break;
      var fresh = 0;
      for (final album in page) {
        if (!seenAlbums.add('${album.sourceId}\u0000${album.id}')) continue;
        fresh++;
        try {
          await take(await source.albumSongs(album.id));
        } catch (error) {
          failures.add(
            '${source.displayName} · ${album.name}: '
            '${describeServerError(error)}',
          );
        }
      }
      // A backend that ignores `offset` returns the same page forever; with no
      // new album in it, there is nothing left to walk.
      if (fresh == 0) break;
      offset += page.length;
    }
  }

  /// Reads every playlist's tracks. This is where a streaming account keeps
  /// the songs that are not filed under an album.
  Future<void> _walkPlaylists(
    LibrarySource source,
    Future<void> Function(Iterable<LibrarySong> songs) take,
    List<String> failures,
  ) async {
    final playlists = await source.playlists();
    for (final playlist in playlists) {
      try {
        await take(await source.playlistSongs(playlist.id));
      } catch (error) {
        failures.add(
          '${source.displayName} · ${playlist.name}: '
          '${describeServerError(error)}',
        );
      }
    }
  }
}
