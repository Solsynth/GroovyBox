/// Persistent TTL cache for Apple Music catalog metadata lookups.
///
/// The in-memory maps this replaces died with the process — every cold start
/// re-fetched the same artist portraits and album covers — while also caching
/// misses forever, so one timeout blanked an entity until the app restarted.
/// A SQLite row survives restarts, a confirmed miss expires after an hour,
/// and a successful answer lasts two weeks.
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../data/local/library_database.dart';

class AppleMetadataCache {
  AppleMetadataCache(this._db, {DateTime Function()? clock})
    : _clock = clock ?? DateTime.now {
    unawaited(
      pruneExpired().catchError((Object error) {
        debugPrint('[AppleMetadata] Could not prune cache: $error');
        return 0;
      }),
    );
  }

  final LibraryDatabase _db;
  final DateTime Function() _clock;

  /// How long a resolved entity or artwork URL stays fresh.
  static const hitTtl = Duration(days: 14);

  /// How long a confirmed empty answer suppresses another network request.
  static const missTtl = Duration(hours: 1);

  /// [found] is false when the key is absent or expired. A found entry with a
  /// null [value] is a confirmed miss, not an absent entry.
  Future<({bool found, Object? value})> read(String key) async {
    try {
      final row = await _db.appleMetadataEntry(key);
      if (row == null) return (found: false, value: null);
      if (!row.expiresAt.isAfter(_clock())) return (found: false, value: null);
      return (found: true, value: jsonDecode(row.body));
    } catch (error) {
      debugPrint('[AppleMetadata] Cache read failed ($key): $error');
      return (found: false, value: null);
    }
  }

  /// Writes [value] (or null for a confirmed miss) unless storage fails; a
  /// cache outage must never fail the lookup that produced the answer.
  Future<void> write(String key, Object? value, {required bool hit}) async {
    try {
      final now = _clock();
      await _db.putAppleMetadataEntry(
        AppleMetadataCacheRow(
          key: key,
          body: jsonEncode(value),
          storedAt: now,
          expiresAt: now.add(hit ? hitTtl : missTtl),
        ),
      );
    } catch (error) {
      debugPrint('[AppleMetadata] Cache write failed ($key): $error');
    }
  }

  Future<int> pruneExpired() => _db.pruneAppleMetadataCache(_clock());
}
