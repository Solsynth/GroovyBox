/// Rebuilding this device's index from every connected library.
///
/// The local library fills itself as the user browses: a read adopts the songs
/// it saw, and a row left behind by a failed import or an edited tag can keep a
/// page looking wrong long after the library itself changed. A reindex is the
/// deliberate answer — the old song index is cleared, then every connected
/// library is read again into a clean one.
library;

import 'package:easy_localization/easy_localization.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../core/connectivity.dart';
import '../widgets/common.dart';
import 'catalog.dart';
import 'local_library.dart';
import 'models.dart';
import 'providers.dart';
import 'source.dart';
import 'store.dart';

/// What one reindex pass did, in the words Settings reports.
class LibraryReindexResult {
  /// Libraries that were read to the end.
  final int libraries;

  /// Distinct tracks the pass found across them.
  final int tracks;

  /// Links cleared with the old index before the rebuild.
  final int removedLinks;

  /// Canonical song records cleared with the old index before the rebuild.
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

  /// Empties the song index, then reads every connected library back into it.
  ///
  /// A reset is faster and more trustworthy than trying to repair individual
  /// rows: there is no old link to compare, no stale metadata to keep, and the
  /// resulting index is exactly what the libraries describe now. Local Files
  /// rows survive because they are the local catalogue, not a remote cache;
  /// they are adopted again without parsing every file's tags.
  ///
  /// A source that fails is reported and the pass moves on, so one dead server
  /// cannot make the button useless for the rest.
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
    var removedLinks = 0;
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

    // The old answers are what the reset is replacing, so no read may replay
    // them underneath the new pass. One sweep also covers plugin providers,
    // whose cache lives under a provider scope rather than a connection id.
    try {
      await cache?.clear();
    } catch (error) {
      failures.add('${'settingsReindexCacheFailed'.tr()}: $error');
    }

    try {
      final cleared = await catalog.clearSongIndex();
      removedTracks = cleared.tracks;
      removedLinks = cleared.links;
    } catch (error) {
      final result = LibraryReindexResult(
        libraries: 0,
        tracks: 0,
        removedLinks: 0,
        failures: [...failures, '${'settingsReindexResetFailed'.tr()}: $error'],
      );
      state = LibraryReindexState(lastResult: result);
      return result;
    }

    for (final config in configs) {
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
          final songs = await source.allSongs();
          await catalog.adoptAll(songs);
          libraries++;
          tracks += songs.length;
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
        final result = await _reindexRemote(source, catalog);
        libraries++;
        tracks += result.tracks;
        failures.addAll(result.failures);
      } catch (error) {
        failures.add('${source.displayName}: ${describeServerError(error)}');
      }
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
      removedLinks: removedLinks,
      removedTracks: removedTracks,
      failures: failures,
    );
    state = LibraryReindexState(lastResult: result);
    return result;
  }

  /// Reads one remote library's holdings into the reset index.
  Future<({int tracks, List<String> failures})> _reindexRemote(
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

    return (tracks: seen.length, failures: failures);
  }

  /// Walks a library's album pages and reads every album's tracklist.
  ///
  /// Albums within a page are read a few at a time: one round trip per album
  /// made a small library take minutes on a distant server, and the pages
  /// themselves already keep the walk ordered.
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
      final fresh = [
        for (final album in page)
          if (seenAlbums.add('${album.sourceId}\u0000${album.id}')) album,
      ];
      // A backend that ignores `offset` returns the same page forever; with no
      // new album in it, there is nothing left to walk.
      if (fresh.isEmpty) break;
      await _forEachLimited(fresh, 8, (album) async {
        try {
          await take(await source.albumSongs(album.id));
        } catch (error) {
          failures.add(
            '${source.displayName} · ${album.name}: '
            '${describeServerError(error)}',
          );
        }
      });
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
    await _forEachLimited(playlists, 6, (playlist) async {
      try {
        await take(await source.playlistSongs(playlist.id));
      } catch (error) {
        failures.add(
          '${source.displayName} · ${playlist.name}: '
          '${describeServerError(error)}',
        );
      }
    });
  }

  /// Runs [action] over [items] with no more than [workers] in flight.
  ///
  /// Kept small on purpose: the point is to hide one round trip behind
  /// another, not to open a hundred sockets against somebody's server.
  Future<void> _forEachLimited<T>(
    Iterable<T> items,
    int workers,
    Future<void> Function(T item) action,
  ) async {
    final queue = items.toList();
    if (queue.isEmpty) return;
    var next = 0;
    Future<void> worker() async {
      while (true) {
        final index = next++;
        if (index >= queue.length) return;
        await action(queue[index]);
      }
    }

    await Future.wait([
      for (var index = 0; index < workers && index < queue.length; index++)
        worker(),
    ]);
  }
}
