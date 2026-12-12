/// Solar Network as the account's record of favourites: keep this device's
/// hearts and the account's in step, and import what another provider already
/// knows.
///
/// The account is the record. A heart written anywhere — this device, another
/// device, or an imported provider — is pulled everywhere, and a heart the
/// account no longer holds is cleared here too. The previous run's account
/// list is kept so a removal can be told apart from a heart this device has
/// not pushed yet: entries the account used to hold and no longer does are
/// deletions, while local hearts the account has never seen are new opinions
/// and still travel.
library;

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/activity.dart';
import '../core/app.dart';
import '../core/connectivity.dart';
import '../core/lifecycle.dart';
import '../library/catalog.dart';
import '../library/lookup.dart';
import '../library/models.dart';
import '../library/providers.dart';
import '../library/source_identity.dart';
import '../library/source.dart';
import '../library/track_identity.dart';
import '../player/player.dart';
import '../solarpass/models.dart';
import '../solarpass/providers.dart';
import 'client.dart';
import 'models.dart';
import 'providers.dart';

/// How many library searches one favourites build spends on entries no link
/// or known track can name. A search is one request per library, so a list
/// that is entirely from another device's libraries is not worth an unbounded
/// fan-out.
const solarFavouriteSearchBudget = 30;

/// What one run of [SolarFavouritesSync.sync] did.
class SolarFavouriteRun {
  const SolarFavouriteRun({
    required this.at,
    this.pushed = 0,
    this.pulled = 0,
    this.removed = 0,
    this.error,
  });

  final DateTime at;

  /// Hearts this device had and the account did not.
  final int pushed;

  /// Hearts the account had and this device did not.
  final int pulled;

  /// Hearts the account no longer holds, cleared from this device.
  final int removed;

  final String? error;

  bool get succeeded => error == null;

  Map<String, dynamic> toJson() => {
    'at': at.toUtc().toIso8601String(),
    'pushed': pushed,
    'pulled': pulled,
    'removed': removed,
    'error': error,
  };

  factory SolarFavouriteRun.fromJson(Map<String, dynamic> json) =>
      SolarFavouriteRun(
        at: DateTime.tryParse(json['at'] as String? ?? '') ?? DateTime.now(),
        pushed: (json['pushed'] as num?)?.toInt() ?? 0,
        pulled: (json['pulled'] as num?)?.toInt() ?? 0,
        removed: (json['removed'] as num?)?.toInt() ?? 0,
        error: json['error'] as String?,
      );
}

/// What one import from a provider did.
class SolarFavouriteImport {
  const SolarFavouriteImport({
    required this.sourceId,
    this.found = 0,
    this.pushed = 0,
    this.error,
  });

  final String sourceId;

  /// Favourites the provider reports.
  final int found;

  /// Of those, how many the account did not already hold.
  final int pushed;

  final String? error;

  bool get succeeded => error == null;

  Map<String, dynamic> toJson() => {
    'source_id': sourceId,
    'found': found,
    'pushed': pushed,
    'error': error,
  };
}

/// Turns a Solar catalog entry back into something this device can play.
///
/// The account names a recording by a source-scoped key, which only means
/// something if a library here mints the same ids. Everything else falls back
/// to the canonical track the device already knows, then to the libraries
/// themselves — in that order, because each step is more expensive than the
/// last.
class SolarFavouriteResolver {
  const SolarFavouriteResolver(this._ref);

  final Ref _ref;

  /// The payload every write to the account spells a track with.
  ///
  /// [sources] turns the song's per-device source id into the stable library
  /// identity the key carries, so two devices holding the same library mint
  /// the same `provider_key` for one recording.
  static PulsarTrackPayload payload(
    LibrarySong song,
    Map<String, LibrarySource> sources,
  ) => PulsarTrackPayload(
    title: song.title,
    artist: song.artist,
    album: song.album,
    artworkUrl: sources[song.sourceId]?.artworkUri(song.artId)?.toString(),
    durationSeconds: song.duration.inSeconds,
    providerKey: pulsarTrackKey(song, sources),
  );

  /// The fleet-side identity for one song's library.
  static String sourceIdOf(
    LibrarySong song,
    Map<String, LibrarySource> sources,
  ) => resolvePulsarSourceId(song.sourceId, sources);

  /// The source-scoped item behind [key], from the catalog's own links.
  ///
  /// A key carries a library identity (`netease`, `subsonic:host/path`),
  /// not this device's connection id — so every connected source whose
  /// identity matches the scope is asked for the link, not just the one
  /// connection that minted the key. The longest identity first keeps
  /// `subsonic:a/b` from answering for `subsonic:a`.
  Future<LibrarySong?> songForKey(String key) async {
    final catalog = _ref.read(libraryCatalogProvider);
    if (catalog == null) return null;
    final sources = _ref.read(librarySourceByIdProvider);
    final identities = [
      for (final entry in sources.entries)
        (identity: libraryIdentityKey(entry.value.config), id: entry.key),
    ]..sort((a, b) => b.identity.length.compareTo(a.identity.length));
    for (final match in identities) {
      final prefix = '${match.identity}:';
      if (!key.startsWith(prefix)) continue;
      final song = await catalog.songForLink(
        match.id,
        key.substring(prefix.length),
      );
      if (song != null) return song;
    }
    return null;
  }

  /// The playable copy of one account entry, or null when no library holds it.
  ///
  /// [search] spends a library request; the caller budgets how many of those
  /// one build may spend.
  Future<LibrarySong?> resolve(CatalogItem item, {bool search = false}) async {
    final sources = _ref.read(librarySourceByIdProvider);
    final scope = streamingScopeOfProviderKey(item.providerKey, sources);
    final key = item.providerKey;
    if (key != null && key.isNotEmpty) {
      final byKey = await songForKey(key);
      if (byKey != null) return byKey;
    }
    final catalog = _ref.read(libraryCatalogProvider);
    if (catalog != null) {
      final allowedIds = scope == null
          ? sources.keys.toSet()
          : {
              for (final entry in sources.entries)
                if (streamingServiceKeyOfSource(entry.value) == scope)
                  entry.key,
            };
      final byIdentity = await catalog.songForIdentity(
        TrackIdentity(
          title: item.title,
          artist: item.subtitle,
          duration: Duration(seconds: item.durationSeconds ?? 0),
        ),
        connectedSourceIds: allowedIds,
      );
      if (byIdentity != null) return byIdentity;
    }
    if (!search) return null;
    return this.search(item);
  }

  /// The wide search for an entry no link or known track could name.
  ///
  /// Separated from [resolve] so a page can publish the copies it already
  /// holds and fill the rest in afterwards: one search fans out to every
  /// library, and waiting for a list of them before drawing a single row made
  /// a long favourites page look empty until it had answered.
  Future<LibrarySong?> search(CatalogItem item) async {
    final query = [item.title, ?item.subtitle].join(' ');
    if (query.trim().isEmpty) return null;
    try {
      // A favourited entry from another device names a track that may not be
      // in any connected library's holdings: the wide search is what turns it
      // into one this device can play. The entry's own service is the only
      // automatic scope: a streaming favourite does not become another
      // service's row, while a server favourite may match anywhere.
      final scope = streamingScopeOfProviderKey(
        item.providerKey,
        _ref.read(librarySourceByIdProvider),
      );
      final matches = await _ref
          .read(libraryAggregatorProvider)
          .searchCatalogue(query, limit: 5, streamingScope: scope);
      if (matches.isEmpty) return null;
      final target = TrackIdentity(
        title: item.title,
        artist: item.subtitle,
        duration: Duration(seconds: item.durationSeconds ?? 0),
      );
      LibrarySong? matched;
      for (final candidate in matches) {
        if (target.matches(TrackIdentity.of(candidate))) {
          matched = candidate;
          break;
        }
      }
      matched ??= matches
          .where(
            (candidate) =>
                target.couldBeSameRecording(TrackIdentity.of(candidate)),
          )
          .firstOrNull;
      if (matched != null) {
        // Adopt the verified match into the local catalog so future opens
        // resolve locally without repeating the network search.
        final catalog = _ref.read(libraryCatalogProvider);
        if (catalog != null) {
          await catalog.adopt(matched).catchError((Object _) => 0);
        }
      }
      return matched;
    } catch (error) {
      debugPrint('[Solar] Could not resolve "${item.title}": $error');
      return null;
    }
  }
}

/// The artist+title identity of a catalog record, normalized the way the
/// local catalog fingerprints songs.
///
/// The account's list can only be matched against this device's rows when
/// both spell "the same song" the same way, so both sides go through
/// [trackBaseFingerprint]: case-folded, bracketed credits and edition
/// suffixes stripped, punctuation removed. The length is left out — two
/// services time one master a few seconds apart, and a length mismatch must
/// not split a heart in half.
String solarFavouriteFingerprint(String title, String? subtitle) =>
    trackBaseFingerprint(title: title, artist: subtitle);

/// Whether two Solink catalog track entries represent the same recording across
/// different media library providers (e.g. Apple Music and NetEase Cloud Music).
bool sameSolarFavouriteTrack(CatalogItem a, CatalogItem b) {
  if (a.id.isNotEmpty && a.id == b.id) return true;
  final aKey = a.providerKey;
  final bKey = b.providerKey;
  if (aKey != null && aKey.isNotEmpty && aKey == bKey) return true;
  final aFp = solarFavouriteFingerprint(a.title, a.subtitle);
  final bFp = solarFavouriteFingerprint(b.title, b.subtitle);
  if (aFp.isNotEmpty && aFp == bFp) return true;
  final aId = TrackIdentity(
    title: a.title,
    artist: a.subtitle,
    duration: Duration(seconds: a.durationSeconds ?? 0),
  );
  final bId = TrackIdentity(
    title: b.title,
    artist: b.subtitle,
    duration: Duration(seconds: b.durationSeconds ?? 0),
  );
  return aId.couldBeSameRecording(bId);
}

/// Collapses duplicate entries in a favourites list, keeping the first
/// (newest) occurrence of each canonical recording (including cross-provider
/// duplicates such as Apple Music vs NetEase Cloud Music) or collection key.
List<PlaylistItem> deduplicateSolarFavourites(List<PlaylistItem> items) {
  if (items.length <= 1) return items;
  final seenKeys = <String>{};
  final keptTracks = <CatalogItem>[];
  final result = <PlaylistItem>[];
  for (final item in items) {
    final track = item.catalogItem;
    String? key;
    if (item.kind.isCollection) {
      final pk = track?.providerKey;
      if (pk != null && pk.isNotEmpty) {
        key = '${item.kind.value}:pk:$pk';
      } else if (item.catalogId != null && item.catalogId!.isNotEmpty) {
        key = '${item.kind.value}:id:${item.catalogId}';
      }
      if (key != null && !seenKeys.add(key)) continue;
      result.add(item);
      continue;
    }

    final fp = track == null
        ? ''
        : solarFavouriteFingerprint(track.title, track.subtitle);
    if (fp.isNotEmpty) {
      key = 'track:fp:$fp';
    } else if (track?.providerKey != null && track!.providerKey!.isNotEmpty) {
      key = 'track:pk:${track.providerKey}';
    } else if (item.catalogId != null && item.catalogId!.isNotEmpty) {
      key = 'track:id:${item.catalogId}';
    }
    if (key != null && seenKeys.contains(key)) continue;
    if (track != null &&
        keptTracks.any((kept) => sameSolarFavouriteTrack(kept, track))) {
      continue;
    }
    if (key != null) seenKeys.add(key);
    if (track != null) keptTracks.add(track);
    result.add(item);
  }
  return result;
}

/// Keeps the account's favourites and this device's in step.
///
/// Runs coalesce: a resume, the settings button and a track end arriving
/// together are one pass, not three.
class SolarFavouritesSync {
  SolarFavouritesSync(this._ref);

  final Ref _ref;
  Future<SolarFavouriteRun>? _running;

  /// Clears what the account no longer holds, adopts what it does, then pushes
  /// the local hearts it has never seen.
  Future<SolarFavouriteRun> sync() {
    final inFlight = _running;
    if (inFlight != null) return inFlight;
    final future = _sync();
    _running = future;
    return future.whenComplete(() => _running = null);
  }

  Future<SolarFavouriteRun> _sync() async {
    final startedAt = DateTime.now();
    final session = await _ref
        .read(solarpassSessionProvider.notifier)
        .validSession();
    final catalog = _ref.read(libraryCatalogProvider);
    if (session == null || catalog == null) {
      return SolarFavouriteRun(
        at: startedAt,
        error: session == null ? 'needs-sign-in' : 'no-database',
      );
    }
    final client = _ref.read(pulsarClientProvider);
    final prefs = _ref.read(sharedPreferencesProvider);
    final accountId = storedSolarpassAccountId(prefs);
    final serverUrl = _ref.read(solarpassConfigProvider).serverUrl;

    // The sync runs on its own from launch, resume and track end, so the
    // window's indicator is the only place it can say it is working: no
    // button is open to spin.
    return _ref.read(globalActivityProvider.notifier).track(
      'activitySyncingFavourites',
      () async {
        try {
          final account = await client.favourites(session);
          // The account is the record, including its removals. The previous
          // run's list says which local hearts the account used to hold, so an
          // entry that vanished from it is a deletion here too — while a local
          // heart the account has never seen is an addition still waiting to
          // travel. Before the first stored list, the last successful run's
          // time is the baseline, so an upgrade keeps the same rule.
          final previous = _readCloudSnapshot(prefs)
              ?.forAccount(accountId: accountId, serverUrl: serverUrl);
          final removed = previous == null
              ? await _removeMissingSinceLastRun(account, catalog, prefs)
              : await _removeCloudDeleted(previous.items, account, catalog);
          final pulled = await _pull(account, catalog);
          final pushed = await _push(session, account, catalog);
          await _writeCloudSnapshot(
            prefs,
            _CloudSnapshot(
              accountId: accountId,
              serverUrl: serverUrl,
              items: account,
            ),
          );
          if (pushed > 0 || pulled > 0 || removed > 0) _invalidateFavourites();
          return SolarFavouriteRun(
            at: startedAt,
            pushed: pushed,
            pulled: pulled,
            removed: removed,
          );
        } on PulsarException catch (error) {
          debugPrint('[Solar] Favourites sync failed: $error');
          return SolarFavouriteRun(at: startedAt, error: error.message);
        } catch (error) {
          debugPrint('[Solar] Favourites sync failed: $error');
          return SolarFavouriteRun(at: startedAt, error: error.toString());
        }
      },
    );
  }

  /// Clears every local heart whose account entry is gone.
  Future<int> _removeCloudDeleted(
    List<PlaylistItem> previous,
    List<PlaylistItem> account,
    LibraryCatalog catalog,
  ) async {
    final gone = [
      for (final entry in previous)
        if (!account.any((current) => _sameCloudEntry(entry, current))) entry,
    ];
    if (gone.isEmpty) return 0;
    return _clearLocally(_CloudEntryIndex.of(gone), catalog);
  }

  /// The first run after an upgrade has no stored account list. The last
  /// successful run's time is the same baseline: a local heart older than it
  /// that the account no longer holds was removed there, while a newer one is
  /// this device's addition and still travels.
  Future<int> _removeMissingSinceLastRun(
    List<PlaylistItem> account,
    LibraryCatalog catalog,
    SharedPreferences prefs,
  ) async {
    final lastRun = readSolarFavouriteLastRun(prefs);
    if (lastRun == null || !lastRun.succeeded) return 0;
    final cutoff = lastRun.at;
    final index = _CloudEntryIndex.of(account);
    final sources = _ref.read(librarySourceByIdProvider);
    var removed = 0;
    for (final favourite in await catalog.favourites()) {
      if (favourite.decidedAt.isAfter(cutoff)) continue;
      final song = favourite.song;
      if (song == null) continue;
      if (index.holdsTrack(
        key: pulsarTrackKey(song, sources),
        fingerprint: solarFavouriteFingerprint(song.title, song.artist),
      )) {
        continue;
      }
      await catalog.setFavourite(song, value: false);
      removed++;
    }
    for (final favourite in await catalog.collectionFavourites()) {
      if (favourite.decidedAt.isAfter(cutoff)) continue;
      if (index.holdsCollection(
        kind: favourite.kind,
        key: pulsarCollectionKeyOf((
          kind: favourite.kind,
          sourceId: fleetCollectionSourceId(favourite.sourceId, sources),
          id: favourite.id,
        )),
        fingerprint: solarFavouriteFingerprint(
          favourite.name,
          favourite.subtitle,
        ),
        nameFallback: !sources.containsKey(favourite.sourceId),
      )) {
        continue;
      }
      await catalog.setCollectionFavourite(favourite, value: false);
      removed++;
    }
    return removed;
  }

  /// Deletes the device rows [gone] names: tracks by their stable key or
  /// normalized title+artist, collections by their library-scoped key.
  Future<int> _clearLocally(
    _CloudEntryIndex gone,
    LibraryCatalog catalog,
  ) async {
    final sources = _ref.read(librarySourceByIdProvider);
    var removed = 0;
    for (final favourite in await catalog.favourites()) {
      final song = favourite.song;
      if (song == null) continue;
      if (!gone.holdsTrack(
        key: pulsarTrackKey(song, sources),
        fingerprint: solarFavouriteFingerprint(song.title, song.artist),
      )) {
        continue;
      }
      await catalog.setFavourite(song, value: false);
      removed++;
    }
    for (final favourite in await catalog.collectionFavourites()) {
      if (!gone.holdsCollection(
        kind: favourite.kind,
        key: pulsarCollectionKeyOf((
          kind: favourite.kind,
          sourceId: fleetCollectionSourceId(favourite.sourceId, sources),
          id: favourite.id,
        )),
        fingerprint: solarFavouriteFingerprint(
          favourite.name,
          favourite.subtitle,
        ),
        nameFallback: !sources.containsKey(favourite.sourceId),
      )) {
        continue;
      }
      await catalog.setCollectionFavourite(favourite, value: false);
      removed++;
    }
    return removed;
  }

  Future<int> _push(
    OAuthSession session,
    List<PlaylistItem> account,
    LibraryCatalog catalog,
  ) async {
    final sources = _ref.read(librarySourceByIdProvider);
    final client = _ref.read(pulsarClientProvider);
    // Two skips, because the account's keys come from devices that may
    // spell the library differently than this one does: a key match, and a
    // normalized title+artist match against the catalog records the
    // server keeps. The second is what stops an older device's
    // `<connection-id>:<id>` keys from re-offering hearts this device
    // already merged under a new-style key.
    final knownKeys = {
      for (final item in account)
        if (item.catalogItem?.providerKey != null)
          item.catalogItem!.providerKey!,
    };
    final knownFingerprints = {
      for (final item in account)
        // Recordings only: an album named like a song must not convince the
        // push that the song has already travelled.
        if (!item.kind.isCollection)
          if (item.catalogItem case final track?)
            solarFavouriteFingerprint(track.title, track.subtitle),
    };
    final knownIdentities = [
      for (final item in account)
        if (!item.kind.isCollection)
          if (item.catalogItem case final track?)
            TrackIdentity(
              title: track.title,
              artist: track.subtitle,
              duration: Duration(seconds: track.durationSeconds ?? 0),
            ),
    ];
    var pushed = 0;
    for (final favourite in await catalog.favourites()) {
      final song = favourite.song;
      if (song == null) continue;
      final key = pulsarTrackKey(song, sources);
      final fingerprint = solarFavouriteFingerprint(song.title, song.artist);
      if (knownKeys.contains(key)) continue;
      if (fingerprint.isNotEmpty && knownFingerprints.contains(fingerprint)) {
        continue;
      }
      final identity = TrackIdentity.of(song);
      if (knownIdentities.any(identity.couldBeSameRecording)) {
        continue;
      }
      try {
        await client.addFavourite(
          session,
          SolarFavouriteResolver.payload(song, sources),
        );
        knownKeys.add(key);
        if (fingerprint.isNotEmpty) knownFingerprints.add(fingerprint);
        knownIdentities.add(identity);
        pushed++;
      } catch (error) {
        // One unreachable track must not stop the rest of the taste from
        // travelling; the next run offers it again.
        debugPrint('[Solar] Could not push "${song.title}": $error');
      }
    }

    for (final favourite in await catalog.collectionFavourites()) {
      // The device row names this device's connection; the account must hold
      // the library's stable identity so a second device reads the same
      // album back against its own copy.
      final key = pulsarCollectionKeyOf((
        kind: favourite.kind,
        sourceId: fleetCollectionSourceId(favourite.sourceId, sources),
        id: favourite.id,
      ));
      if (knownKeys.contains(key)) continue;
      try {
        await client.addFavourite(
          session,
          PulsarTrackPayload(
            title: favourite.name,
            artist: favourite.subtitle,
            artworkUrl:
                favourite.artworkUrl ??
                sources[favourite.sourceId]
                    ?.artworkUri(favourite.artId)
                    ?.toString(),
            providerKey: key,
            kind: favourite.kind,
          ),
        );
        knownKeys.add(key);
        pushed++;
      } catch (error) {
        // One album a server no longer knows must not stop the rest of the
        // taste from travelling.
        debugPrint('[Solar] Could not push "${favourite.name}": $error');
      }
    }
    return pushed;
  }

  Future<int> _pull(List<PlaylistItem> account, LibraryCatalog catalog) async {
    final resolver = _ref.read(solarFavouriteResolverProvider);
    var pulled = 0;
    var searches = 0;
    for (final item in account) {
      final track = item.catalogItem;
      if (track == null) continue;
      // The account is the record, so its copy is written over this device's
      // even when the device already likes the thing: the account's spelling
      // of the name, its artwork and its decision time are what every device
      // should converge on, and a device that kept its own would drift on
      // every cross-device edit.
      final decidedAt = item.decidedAt ?? DateTime.now();

      // An album or a playlist is not resolved to a track: the entry already
      // says what it is, and the device keeps the row so the heart is drawn
      // offline and on a library that is no longer connected. The key's
      // library scope is rewritten to the connected source that answers for
      // it — the writer's connection id means nothing here — so a later
      // heart read and the album page both use this device's own copy.
      if (item.kind.isCollection) {
        final key = parsePulsarCollectionKey(track.providerKey);
        if (key == null) continue;
        final sources = _ref.read(librarySourceByIdProvider);
        final resolved = (
          kind: key.kind,
          sourceId: resolveCollectionSourceId(key, sources),
          id: key.id,
        );
        final known = await catalog.collectionFavouriteOf(resolved) == true;
        await catalog.setCollectionFavourite(
          CollectionFavourite(
            kind: resolved.kind,
            sourceId: resolved.sourceId,
            id: resolved.id,
            name: track.title,
            subtitle: track.subtitle,
            artworkUrl: track.artworkUrl,
            decidedAt: decidedAt,
          ),
          value: true,
          decidedAt: decidedAt,
        );
        if (!known) pulled++;
        continue;
      }
      // A search is the only expensive step, so only a search spends the
      // budget: links and known tracks cost a local query.
      var song = await resolver.resolve(track);
      if (song == null && searches < solarFavouriteSearchBudget) {
        song = await resolver.search(track);
        searches++;
      }
      if (song == null) continue;
      final known = await catalog.favouriteOf(song) == true;
      await catalog.setFavourite(song, value: true);
      if (!known) pulled++;
    }
    return pulled;
  }

  /// Imports what [sourceId]'s own account already likes: the provider's
  /// favourites become this device's hearts and the account's, without
  /// asking the user to re-tap them one by one.
  Future<SolarFavouriteImport> importFrom(String sourceId) async {
    final session = await _ref
        .read(solarpassSessionProvider.notifier)
        .validSession();
    if (session == null) {
      return SolarFavouriteImport(sourceId: sourceId, error: 'needs-sign-in');
    }
    final source = _ref.read(librarySourceByIdProvider)[sourceId];
    if (source is! RatedSource) {
      return SolarFavouriteImport(sourceId: sourceId, error: 'not-rated');
    }
    final catalog = _ref.read(libraryCatalogProvider);
    if (catalog == null) {
      return SolarFavouriteImport(sourceId: sourceId, error: 'no-database');
    }
    final client = _ref.read(pulsarClientProvider);
    final sources = _ref.read(librarySourceByIdProvider);

    final List<LibrarySong> songs;
    try {
      songs = await source.favouriteSongs();
    } catch (error) {
      debugPrint('[Solar] Import from ${source.displayName} failed: $error');
      return SolarFavouriteImport(sourceId: sourceId, error: '$error');
    }
    await catalog.adoptAll(songs);

    final account = await client.favourites(session);
    final knownKeys = {
      for (final item in account)
        if (item.catalogItem?.providerKey != null)
          item.catalogItem!.providerKey!,
    };
    final knownFingerprints = {
      for (final item in account)
        if (!item.kind.isCollection)
          if (item.catalogItem case final track?)
            solarFavouriteFingerprint(track.title, track.subtitle),
    };
    var pushed = 0;
    for (final song in songs) {
      await catalog.setFavourite(song, value: true);
      final key = pulsarTrackKey(song, sources);
      final fingerprint = solarFavouriteFingerprint(song.title, song.artist);
      if (knownKeys.contains(key)) continue;
      if (fingerprint.isNotEmpty && knownFingerprints.contains(fingerprint)) {
        continue;
      }
      try {
        await client.addFavourite(
          session,
          SolarFavouriteResolver.payload(song, sources),
        );
        knownKeys.add(key);
        if (fingerprint.isNotEmpty) knownFingerprints.add(fingerprint);
        pushed++;
      } catch (error) {
        debugPrint('[Solar] Could not import "${song.title}": $error');
      }
    }
    _invalidateFavourites();
    return SolarFavouriteImport(
      sourceId: sourceId,
      found: songs.length,
      pushed: pushed,
    );
  }

  void _invalidateFavourites() {
    _ref.invalidate(pulsarFavouritesProvider);
    _ref.invalidate(solarFavouriteSongsProvider);
  }
}

/// Runs the favourites sync without the user asking: on launch once the
/// session is known, when the window resumes, and when a track ends — the
/// moments a device is most likely to be behind the account.
///
/// Wired from one place rather than per screen, so the listener survives tab
/// switches.
class SolarFavouritesAuto {
  SolarFavouritesAuto(this._ref);

  final Ref _ref;
  bool _disposed = false;
  AppResumeListener? _lifecycle;

  /// The minimum gap between two automatic runs; a manual run is never
  /// throttled. In one place so the throttle has one meaning.
  static const minInterval = Duration(minutes: 15);

  void init() {
    _lifecycle = AppResumeListener(() => run('resume'));
    _ref.listen<PlaybackState>(playbackProvider, (previous, next) {
      if (_disposed) return;
      if (previous?.playing == true && !next.playing) run('track-ended');
    });
    // Launch is the first moment worth syncing: the account may hold hearts
    // another device set while this one was closed.
    run('launch');
  }

  /// The window resumed, or a caller asked to catch up.
  Future<void> run(String reason) async {
    if (_disposed) return;
    await _runWhenSignedIn(reason);
  }

  Future<void> _runWhenSignedIn(String reason) async {
    if (_disposed || !_ref.read(networkStatusProvider)) return;
    final session = await _ref
        .read(solarpassSessionProvider.notifier)
        .validSession();
    if (_disposed || session == null) return;
    final last = readSolarFavouriteLastRun(
      _ref.read(sharedPreferencesProvider),
    );
    if (last != null &&
        DateTime.now().difference(last.at) < minInterval &&
        reason != 'manual') {
      return;
    }
    final result = await _ref.read(solarFavouritesSyncProvider).sync();
    if (_disposed) return;
    await _ref
        .read(sharedPreferencesProvider)
        .setString(solarFavouritesLastRunKey, jsonEncode(result.toJson()));
  }

  void dispose() {
    _disposed = true;
    _lifecycle?.dispose();
    _lifecycle = null;
  }
}

/// The session-level trigger, created with the shell.
final solarFavouritesAutoProvider = Provider<SolarFavouritesAuto>((ref) {
  final auto = SolarFavouritesAuto(ref);
  ref.onDispose(auto.dispose);
  auto.init();
  return auto;
});

/// The resolver, so the engine and the section share one.
final solarFavouriteResolverProvider = Provider<SolarFavouriteResolver>(
  SolarFavouriteResolver.new,
);

/// The engine behind the settings button and the automatic runs.
final solarFavouritesSyncProvider = Provider<SolarFavouritesSync>(
  SolarFavouritesSync.new,
);

/// Where the last run is remembered, for the Settings subtitle.
const solarFavouritesLastRunKey = 'solar_favourites_last_run';

/// Where the account's last-known favourites are kept, so a removal can be
/// told apart from a heart this device has not pushed yet.
const solarFavouritesCloudSnapshotKey = 'solar_favourites_cloud_snapshot';

/// One entry's identity as both sides spell it.
///
/// A key is the stable answer, but older builds wrote connection-scoped keys
/// and some fleet responses leave one out. The normalized title+artist is the
/// fallback then, which is the same match the push has always used to avoid
/// re-offering a heart.
bool _sameCloudEntry(PlaylistItem a, PlaylistItem b) {
  if (a.kind != b.kind) return false;
  final aItem = a.catalogItem;
  final bItem = b.catalogItem;
  final aKey = aItem?.providerKey;
  final bKey = bItem?.providerKey;
  final aHasKey = aKey != null && aKey.isNotEmpty;
  final bHasKey = bKey != null && bKey.isNotEmpty;
  if (aHasKey && bHasKey && aKey == bKey) return true;
  if (aItem == null || bItem == null) return false;
  if (!a.kind.isCollection) {
    return sameSolarFavouriteTrack(aItem, bItem);
  }
  final aFingerprint = solarFavouriteFingerprint(aItem.title, aItem.subtitle);
  final bFingerprint = solarFavouriteFingerprint(bItem.title, bItem.subtitle);
  if (aFingerprint.isEmpty || aFingerprint != bFingerprint) return false;
  // Two collections with different keys are different albums or playlists
  // that happen to share a name; only a missing key falls back to the name.
  if (aHasKey && bHasKey) return false;
  return true;
}

/// The keys and fingerprints one set of account entries names.
class _CloudEntryIndex {
  _CloudEntryIndex._({
    required this.trackKeys,
    required this.trackFingerprints,
    required this.collectionKeys,
    required this.collectionFingerprints,
  });

  factory _CloudEntryIndex.of(Iterable<PlaylistItem> entries) {
    final trackKeys = <String>{};
    final trackFingerprints = <String>{};
    final collectionKeys = <String>{};
    final collectionFingerprints = <String>{};
    for (final entry in entries) {
      final item = entry.catalogItem;
      if (item == null) continue;
      final fingerprint = solarFavouriteFingerprint(item.title, item.subtitle);
      if (entry.kind.isCollection) {
        final key = parsePulsarCollectionKey(item.providerKey);
        if (key != null) collectionKeys.add(pulsarCollectionKeyOf(key));
        // Kept as well as the key: a local row whose library is no longer
        // connected cannot spell the same key, and its own name is then the
        // only answer. A connected library still matches on the key alone.
        if (fingerprint.isNotEmpty) {
          collectionFingerprints.add('${entry.kind.value}|$fingerprint');
        }
        continue;
      }
      final key = item.providerKey;
      if (key != null && key.isNotEmpty) trackKeys.add(key);
      if (fingerprint.isNotEmpty) trackFingerprints.add(fingerprint);
    }
    return _CloudEntryIndex._(
      trackKeys: trackKeys,
      trackFingerprints: trackFingerprints,
      collectionKeys: collectionKeys,
      collectionFingerprints: collectionFingerprints,
    );
  }

  final Set<String> trackKeys;
  final Set<String> trackFingerprints;
  final Set<String> collectionKeys;
  final Set<String> collectionFingerprints;

  bool holdsTrack({required String key, required String fingerprint}) =>
      trackKeys.contains(key) || trackFingerprints.contains(fingerprint);

  bool holdsCollection({
    required FavouriteKind kind,
    required String key,
    required String fingerprint,
    required bool nameFallback,
  }) =>
      collectionKeys.contains(key) ||
      (nameFallback &&
          collectionFingerprints.contains('${kind.value}|$fingerprint'));
}

/// The account list as it stood after the last successful sync.
class _CloudSnapshot {
  const _CloudSnapshot({this.accountId, this.serverUrl, required this.items});

  final String? accountId;
  final String? serverUrl;
  final List<PlaylistItem> items;

  /// This snapshot when it describes the same account on the same fleet.
  /// A null on either side is "not known" rather than a mismatch, so a first
  /// run with no profile yet still gets the deletion rule.
  _CloudSnapshot? forAccount({String? accountId, String? serverUrl}) {
    if (this.serverUrl != null &&
        serverUrl != null &&
        this.serverUrl != serverUrl) {
      return null;
    }
    if (this.accountId != null &&
        accountId != null &&
        this.accountId != accountId) {
      return null;
    }
    return this;
  }

  Map<String, dynamic> toJson() => {
    'account_id': ?accountId,
    'server_url': ?serverUrl,
    'items': [for (final item in items) item.toJson()],
  };

  factory _CloudSnapshot.fromJson(Map<String, dynamic> json) => _CloudSnapshot(
    accountId: json['account_id'] as String?,
    serverUrl: json['server_url'] as String?,
    items: [
      for (final entry in (json['items'] as List?) ?? const [])
        if (entry is Map<String, dynamic>) PlaylistItem.fromJson(entry),
    ],
  );
}

_CloudSnapshot? _readCloudSnapshot(SharedPreferences prefs) {
  final raw = prefs.getString(solarFavouritesCloudSnapshotKey);
  if (raw == null || raw.isEmpty) return null;
  try {
    final decoded = jsonDecode(raw);
    if (decoded is Map) {
      return _CloudSnapshot.fromJson(decoded.cast<String, dynamic>());
    }
  } on FormatException {
    // A corrupt snapshot is treated as absent; the next run rebuilds it.
  }
  return null;
}

Future<void> _writeCloudSnapshot(
  SharedPreferences prefs,
  _CloudSnapshot snapshot,
) => prefs.setString(
  solarFavouritesCloudSnapshotKey,
  jsonEncode(snapshot.toJson()),
);

/// The provider ids the user chose to import favourites from.
const solarFavouriteImportSourcesKey = 'solar_favourite_import_sources';

/// User-chosen manual track matches (`catalogId -> LibrarySong JSON`), so a
/// favourite whose automatic lookup failed or picked the wrong version stays
/// pinned to the exact recording the user selected.
const solarFavouriteMatchOverridesKey = 'solar_favourite_match_overrides';

/// Reads the persisted manual match overrides, skipping any corrupt entry.
Map<String, LibrarySong> readSolarFavouriteMatchOverrides(
  SharedPreferences prefs,
) {
  final raw = prefs.getString(solarFavouriteMatchOverridesKey);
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

/// Persists [overrides] under [solarFavouriteMatchOverridesKey].
Future<void> writeSolarFavouriteMatchOverrides(
  SharedPreferences prefs,
  Map<String, LibrarySong> overrides,
) => prefs.setString(
  solarFavouriteMatchOverridesKey,
  jsonEncode({
    for (final entry in overrides.entries) entry.key: entry.value.toJson(),
  }),
);

/// The last completed run, or null before the first one.
SolarFavouriteRun? readSolarFavouriteLastRun(SharedPreferences prefs) {
  final raw = prefs.getString(solarFavouritesLastRunKey);
  if (raw == null || raw.isEmpty) return null;
  try {
    final decoded = jsonDecode(raw);
    if (decoded is Map) {
      return SolarFavouriteRun.fromJson(decoded.cast<String, dynamic>());
    }
  } on FormatException {
    // A corrupt record is treated as absent.
  }
  return null;
}

/// The providers the user asked to import favourites from.
Set<String> readSolarFavouriteImportSources(SharedPreferences prefs) =>
    (prefs.getStringList(solarFavouriteImportSourcesKey) ?? const []).toSet();

/// The Settings view of the favourites sync: the last run, and the button
/// that runs one now.
class SolarFavouritesStatus extends Notifier<SolarFavouriteRun?> {
  @override
  SolarFavouriteRun? build() =>
      readSolarFavouriteLastRun(ref.watch(sharedPreferencesProvider));

  /// Runs a sync the user asked for, bypassing the automatic throttle.
  Future<SolarFavouriteRun> runNow() async {
    final result = await ref.read(solarFavouritesSyncProvider).sync();
    await ref
        .read(sharedPreferencesProvider)
        .setString(solarFavouritesLastRunKey, jsonEncode(result.toJson()));
    state = result;
    return result;
  }

  /// Imports one provider's favourites, then records the choice.
  Future<SolarFavouriteImport> importFrom(String sourceId) async {
    final result = await ref
        .read(solarFavouritesSyncProvider)
        .importFrom(sourceId);
    if (result.succeeded) {
      final prefs = ref.read(sharedPreferencesProvider);
      final chosen = readSolarFavouriteImportSources(prefs).toList();
      if (!chosen.contains(sourceId)) {
        chosen.add(sourceId);
        await prefs.setStringList(solarFavouriteImportSourcesKey, chosen);
      }
    }
    return result;
  }
}

final solarFavouritesStatusProvider =
    NotifierProvider<SolarFavouritesStatus, SolarFavouriteRun?>(
      SolarFavouritesStatus.new,
    );
