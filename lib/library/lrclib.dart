/// LRCLIB: a community lyrics database with a plain HTTP API.
///
/// One [LyricsQuerySource] among several — a connected account that can find
/// words for songs it does not hold joins it — and preferred over a library's
/// unsynced block when LRCLIB has a timed one. The requests travel through
/// Pulsar's `/lyrics/lrclib` endpoints rather than to lrclib.net directly: the
/// server keeps the fleet's shared request gap and rate-limit window in one
/// place, and this client only decides which record belongs to the recording.
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:dio/dio.dart';

import '../core/identity.dart';
import 'lyrics.dart';
import 'lyrics_match.dart';
import 'lyrics_query.dart';
import 'lyrics_store.dart';
import 'track_identity.dart';

/// Client for the LRCLIB records Pulsar proxies.
class Lrclib implements LyricsQuerySource {
  Lrclib({required String baseUrl, Dio? dio, this.identity = defaultIdentity})
    : _dio =
          dio ??
          Dio(
            BaseOptions(
              baseUrl: baseUrl,
              connectTimeout: const Duration(seconds: 8),
              receiveTimeout: const Duration(seconds: 12),
              responseType: ResponseType.json,
              headers: {'User-Agent': identity, 'Accept': 'application/json'},
              // A 404 is the API's "no such track"; it is read from the
              // response rather than thrown. Only 5xx is a transport failure.
              validateStatus: (status) => status != null && status < 500,
            ),
          );

  /// LRCLIB asks every client to name itself and to leave a way to be reached.
  /// Pulsar sends the upstream identity now; this header names the app to the
  /// proxy, where it is still useful when reading logs.
  static const defaultIdentity =
      '$kAppName/$kAppVersion (+https://github.com/littlesheep/GroovyBox)';

  /// Records further apart than this are a different recording even when the
  /// title and artist match: live takes, remasters and edits all collide.
  static const durationTolerance = Duration(seconds: 3);

  /// Gap between this device's requests. Pulsar enforces the fleet-wide gap
  /// against LRCLIB; keeping one here means a single lookup's exact-then-search
  /// pair does not queue at the proxy either.
  static const requestGap = Duration(milliseconds: 250);

  final Dio _dio;
  final String identity;

  /// Requests are chained so the next one starts only after the last answer
  /// plus [requestGap]; two lyrics requests in flight at once would double the
  /// load for no benefit.
  Future<void> _queue = Future.value();
  DateTime _lastRequest = DateTime.fromMillisecondsSinceEpoch(0);

  /// Set from `Retry-After` on a 429; nothing is sent until it passes.
  DateTime? _blockedUntil;

  @override
  double get weight => LyricsWeights.lrclib;

  /// Looks up one song.
  @override
  Future<LyricsLookup> findLyrics(LyricsRequest song) {
    final title = song.title.trim();
    final artist = song.artist?.trim();
    if (title.isEmpty || artist == null || artist.isEmpty) {
      return Future.value(LyricsLookup.missing);
    }

    return _serialized(LyricsLookup.unknown, () async {
      final exact = await _get(song);
      if (exact.result != null) return exact;

      // `/api/get` only answers when the duration is within ±2s of its row,
      // and a library's reported length can be off by more than that. Search
      // is also the only path when the duration is unknown.
      final search = await _search(title, artist);
      final best = _best(search.rows, song.duration);
      if (best == null) {
        return LyricsLookup(
          result: null,
          settled: exact.settled && search.settled,
        );
      }
      final hit = await _toHit(best);
      if (hit == null) return LyricsLookup.missing;
      return LyricsLookup(
        result: LyricsHit(
          lyrics: hit.lyrics,
          origin: hit.origin,
          id: hit.id,
          accuracy: lyricsAccuracy(_confidenceOf(best, song)),
        ),
        settled: true,
      );
    });
  }

  /// How well one search row matches the request, as a 0..1 confidence.
  ///
  /// LRCLIB search is by title and artist, but its rows still drift: a cover,
  /// a live take, a translation. The same identity rules the rest of the app
  /// uses decide whether the answer is accurate or merely the best available.
  static double _confidenceOf(Map row, LyricsRequest song) {
    final title = _text(row['trackName']);
    if (title == null) return 0.5;
    final seconds = (row['duration'] as num?)?.toDouble();
    final match = matchLyrics(
      TrackIdentity.ofRequest(
        title: song.title,
        artist: song.artist,
        album: song.album,
        duration: song.duration,
      ),
      TrackIdentity.ofRequest(
        title: title,
        artist: _text(row['artistName']),
        album: _text(row['albumName']),
        duration: seconds == null
            ? Duration.zero
            : Duration(milliseconds: (seconds * 1000).round()),
      ),
    );
    return match?.confidence ?? 0.5;
  }

  /// Free-text search for the manual lyrics picker: everything the service
  /// ranks for [query], each row with its words already parsed.
  ///
  /// Null when the answer could not be had — a rate limit or a dead network —
  /// so the picker can offer a retry instead of claiming there is nothing.
  /// Instrumental rows are dropped: they have no words to adopt.
  @override
  Future<List<LyricsCandidate>?> searchLyrics(String query) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return const [];
    return _serialized(null, () async {
      final response = await _send('/search', {'q': trimmed});
      if (response == null || response.statusCode == 429) return null;
      if (response.statusCode != 200) return const [];
      final body = response.data;
      if (body is! List) return null;
      final candidates = <LyricsCandidate>[];
      for (final entry in body) {
        if (entry is! Map || entry['instrumental'] == true) continue;
        final hit = await _toHit(entry);
        if (hit == null) continue;
        final seconds = (entry['duration'] as num?)?.toDouble();
        candidates.add(
          LyricsCandidate(
            origin: LyricsOrigin.lrclib,
            id: hit.id,
            title: _text(entry['trackName']) ?? trimmed,
            artistName: _text(entry['artistName']),
            albumName: _text(entry['albumName']),
            duration: seconds == null
                ? null
                : Duration(milliseconds: (seconds * 1000).round()),
            lyrics: hit.lyrics,
          ),
        );
      }
      return candidates;
    });
  }

  /// Runs [task] after the previous request and the gap, or returns [fallback]
  /// while a rate limit is in force.
  Future<T> _serialized<T>(T fallback, Future<T> Function() task) {
    final completer = Completer<T>();
    _queue = _queue.then((_) async {
      if (_isBlocked) {
        completer.complete(fallback);
        return;
      }
      final wait = _lastRequest.add(requestGap).difference(DateTime.now());
      if (wait > Duration.zero) await Future<void>.delayed(wait);
      try {
        completer.complete(await task());
      } catch (_) {
        // Covered by [_send] for HTTP; this catches a malformed response.
        completer.complete(fallback);
      } finally {
        _lastRequest = DateTime.now();
      }
    });
    return completer.future;
  }

  /// `/get` — the exact-signature lookup.
  Future<LyricsLookup> _get(LyricsRequest song) async {
    final seconds = _seconds(song.duration);
    final album = song.album?.trim();
    final response = await _send('/get', {
      'track_name': song.title.trim(),
      'artist_name': song.artist!.trim(),
      if (album != null && album.isNotEmpty) 'album_name': album,
      'duration': ?seconds,
    });
    // A rate limit is not an answer: LRCLIB may well have this lyric, it just
    // would not tell us now, so the caller must not cache a miss.
    if (response == null || response.statusCode == 429) {
      return LyricsLookup.unknown;
    }
    if (response.statusCode != 200) return LyricsLookup.missing;
    final body = response.data;
    if (body is! Map) return LyricsLookup.unknown;
    final hit = await _toHit(body);
    // An instrumental is a real answer: LRCLIB knows the track has no words.
    return hit == null
        ? LyricsLookup.missing
        : LyricsLookup(result: hit, settled: true);
  }

  /// `/search` — keywords, then a local pick. At most 20 rows, no paging.
  Future<_SearchOutcome> _search(String title, String artist) async {
    final response = await _send('/search', {
      'track_name': title,
      'artist_name': artist,
    });
    if (response == null || response.statusCode == 429) {
      return const _SearchOutcome(rows: [], settled: false);
    }
    if (response.statusCode != 200) {
      return const _SearchOutcome(rows: [], settled: true);
    }
    final body = response.data;
    if (body is! List) return const _SearchOutcome(rows: [], settled: false);
    return _SearchOutcome(
      rows: [
        for (final entry in body)
          if (entry is Map) entry,
      ],
      settled: true,
    );
  }

  /// The row a search should hand back, or null when none is close enough.
  ///
  /// A timed lyric beats a plain one; among equals the closest runtime wins.
  /// When the runtime is unknown a lone candidate is accepted and a tie is
  /// not: the wrong song's words are worse than none.
  Map? _best(List<Map> results, Duration duration) {
    final known = duration > Duration.zero;
    Map? best;
    var bestScore = -1.0;
    for (final row in results) {
      final synced = _text(row['syncedLyrics']);
      final plain = _text(row['plainLyrics']);
      if (row['instrumental'] == true || (synced == null && plain == null)) {
        continue;
      }

      var score = synced != null ? 2.0 : 1.0;
      if (known) {
        final rowSeconds = (row['duration'] as num?)?.toDouble();
        if (rowSeconds == null) continue;
        final gapMs = ((rowSeconds * 1000).round() - duration.inMilliseconds)
            .abs();
        if (gapMs > durationTolerance.inMilliseconds) continue;
        score += 1 - gapMs / durationTolerance.inMilliseconds;
      }
      if (score > bestScore) {
        bestScore = score;
        best = row;
      }
    }
    if (best != null || known) return best;
    return results.length == 1 ? _firstWithWords(results) : null;
  }

  static Map? _firstWithWords(List<Map> rows) {
    for (final row in rows) {
      if (row['instrumental'] == true) continue;
      if (_text(row['syncedLyrics']) != null ||
          _text(row['plainLyrics']) != null) {
        return row;
      }
    }
    return null;
  }

  /// Maps one record onto [Lyrics]; timed text wins over plain.
  ///
  /// The parse is awaited because a large timed lyric is parsed off the UI
  /// isolate — the search path maps up to twenty records in one go, and each
  /// is a regex over several hundred lines.
  Future<LyricsHit?> _toHit(Map row) async {
    if (row['instrumental'] == true) return null;
    final id = (row['id'] as num?)?.toInt() ?? 0;

    final timed = _text(row['syncedLyrics']);
    if (timed != null) {
      final lyrics = await parseLrcAsync(timed);
      if (!lyrics.isEmpty) {
        return LyricsHit(lyrics: lyrics, origin: LyricsOrigin.lrclib, id: id);
      }
    }
    final plain = _text(row['plainLyrics']);
    if (plain != null) {
      final lyrics = _plain(plain);
      if (!lyrics.isEmpty) {
        return LyricsHit(lyrics: lyrics, origin: LyricsOrigin.lrclib, id: id);
      }
    }
    return null;
  }

  /// A plain block, with blank lines kept as the stanza breaks they are.
  static Lyrics _plain(String raw) {
    final lines = [
      for (final line in raw.split('\n')) LyricLine(Duration.zero, line.trim()),
    ];
    while (lines.isNotEmpty && lines.last.text.isEmpty) {
      lines.removeLast();
    }
    return Lyrics(lines: lines, synced: false);
  }

  /// Sends one request, recording a rate limit instead of retrying into it.
  Future<Response<dynamic>?> _send(
    String path,
    Map<String, Object> query,
  ) async {
    // A 429 on the first half of a lookup must not be followed by the second:
    // that is exactly the behaviour the retry-after header exists to stop.
    if (_isBlocked) return null;
    try {
      final response = await _dio.get<dynamic>(path, queryParameters: query);
      if (response.statusCode == 429) {
        _blockedUntil = DateTime.now().add(_retryAfter(response.headers));
      }
      return response;
    } on DioException catch (error) {
      final response = error.response;
      if (response?.statusCode == 429) {
        _blockedUntil = DateTime.now().add(_retryAfter(response!.headers));
      }
      return null;
    }
  }

  bool get _isBlocked {
    final blocked = _blockedUntil;
    return blocked != null && blocked.isAfter(DateTime.now());
  }

  /// `Retry-After` seconds plus up to 30% jitter, as the docs prescribe.
  static Duration _retryAfter(Headers headers) {
    final raw = headers.value('retry-after');
    final seconds = int.tryParse(raw?.trim() ?? '') ?? 30;
    final jitter = math.Random().nextDouble() * seconds * 0.3;
    return Duration(milliseconds: (seconds * 1000 + jitter * 1000).round());
  }

  /// LRCLIB accepts 1–3600 whole seconds; anything else is left out.
  static int? _seconds(Duration duration) {
    final seconds = duration.inSeconds;
    return seconds >= 1 && seconds <= 3600 ? seconds : null;
  }

  static String? _text(Object? value) {
    if (value is! String) return null;
    final trimmed = value.trim();
    return trimmed.isEmpty ? null : trimmed;
  }
}

class _SearchOutcome {
  final List<Map> rows;
  final bool settled;

  const _SearchOutcome({required this.rows, required this.settled});
}
