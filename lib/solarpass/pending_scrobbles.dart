/// Scrobbles that have been earned but not yet accepted by the account.
///
/// A listen happens on the device; the account hearing about it is a separate,
/// fallible step. Offline — or a server that is briefly down — must not throw
/// the listen away, so a finished scrobble is written here first and removed
/// only after the fleet accepts it. The store is a JSON list in preferences:
/// small, atomic to replace, and already available before the first frame.
library;

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _kPendingScrobblesKey = 'solarpass_pending_scrobbles';

/// One listen waiting to be uploaded.
class PendingScrobble {
  final String title;
  final String? artist;
  final String? album;
  final Duration duration;
  final Duration listened;
  final String? artworkUrl;
  final String? trackId;
  final DateTime playedAt;

  const PendingScrobble({
    required this.title,
    required this.duration,
    required this.listened,
    required this.playedAt,
    this.artist,
    this.album,
    this.artworkUrl,
    this.trackId,
  });

  /// A stable identity for the queued entry, so a flush can remove exactly
  /// what it submitted without dropping an entry added while it was talking
  /// to the server.
  String get key =>
      '${playedAt.microsecondsSinceEpoch}\u0000$trackId\u0000$title';

  Map<String, dynamic> toJson() => {
    'title': title,
    if (artist != null) 'artist': artist,
    if (album != null) 'album': album,
    'durationMs': duration.inMilliseconds,
    'listenedMs': listened.inMilliseconds,
    if (artworkUrl != null) 'artworkUrl': artworkUrl,
    if (trackId != null) 'trackId': trackId,
    'playedAt': playedAt.toUtc().toIso8601String(),
  };

  factory PendingScrobble.fromJson(Map<String, dynamic> json) =>
      PendingScrobble(
        title: json['title'] as String? ?? '',
        artist: json['artist'] as String?,
        album: json['album'] as String?,
        duration: Duration(
          milliseconds: (json['durationMs'] as num?)?.toInt() ?? 0,
        ),
        listened: Duration(
          milliseconds: (json['listenedMs'] as num?)?.toInt() ?? 0,
        ),
        artworkUrl: json['artworkUrl'] as String?,
        trackId: json['trackId'] as String?,
        playedAt:
            DateTime.tryParse(json['playedAt'] as String? ?? '') ??
            DateTime.now(),
      );
}

/// The queued listens, in the order they were earned.
class PendingScrobbleStore {
  const PendingScrobbleStore(this._prefs);

  final SharedPreferences _prefs;

  /// Writes are chained: the queue is read, changed and written as one
  /// operation, and a scrobble committed while a flush is in flight must not
  /// be overwritten by the flush's older snapshot.
  static Future<void> _tail = Future.value();

  List<PendingScrobble> load() {
    final raw = _prefs.getString(_kPendingScrobblesKey);
    if (raw == null || raw.isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return [
        for (final item in decoded)
          if (item is Map<String, dynamic>)
            PendingScrobble.fromJson(item)
          else if (item is Map)
            PendingScrobble.fromJson(Map<String, dynamic>.from(item)),
      ];
    } catch (error) {
      // A corrupt queue is a queue that cannot be uploaded. Dropping it also
      // stops every later write from failing on the same bad document.
      debugPrint('[Solarpass] Pending scrobbles unreadable: $error');
      return const [];
    }
  }

  Future<void> save(List<PendingScrobble> entries) => update((_) => entries);

  Future<void> add(PendingScrobble entry) =>
      update((current) => [...current, entry]);

  /// Reads the queue, lets [change] decide the next one, and writes it, with
  /// no other write interleaving between the read and the write.
  Future<void> update(
    List<PendingScrobble> Function(List<PendingScrobble> current) change,
  ) {
    final run = _tail.then((_) => _write(change(load())));
    _tail = run.then<void>((_) {}, onError: (Object _) {});
    return run;
  }

  Future<void> _write(List<PendingScrobble> entries) async {
    if (entries.isEmpty) {
      await _prefs.remove(_kPendingScrobblesKey);
      return;
    }
    await _prefs.setString(
      _kPendingScrobblesKey,
      jsonEncode([for (final entry in entries) entry.toJson()]),
    );
  }
}
