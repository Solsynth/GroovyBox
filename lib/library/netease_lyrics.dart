/// Direct unauthenticated NetEase Cloud Music lyrics client.
///
/// One [LyricsQuerySource] in the automatic chain, used only when the user has
/// no signed-in NetEase library connected. It queries NetEase's public web
/// search (`/api/search/get`) and lyric (`/api/song/lyric`) endpoints directly
/// without an account, login, or session cookie, then merges the timed lyrics
/// (`lrc`), translated layer (`tlyric`), and romanization (`romalrc`) into a
/// single [Lyrics] object.
///
/// Direct requests to `music.163.com` from outside Mainland China can be
/// rate-limited or blocked, so this client serializes requests, backs off on
/// 429 or risk-control responses, never throws, and accepts an optional custom
/// [baseUrl] gateway/proxy.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:dio/dio.dart';

import 'lyrics.dart';
import 'lyrics_query.dart';
import 'lyrics_store.dart';
import 'track_identity.dart';

/// Unauthenticated NetEase Cloud Music lyrics client.
class NeteaseLyrics implements LyricsQuerySource {
  NeteaseLyrics({
    String baseUrl = defaultBaseUrl,
    Dio? dio,
    Duration? requestGap,
  }) : _requestGap = requestGap ?? defaultRequestGap,
       _dio =
           dio ??
           Dio(
             BaseOptions(
               baseUrl: baseUrl.replaceAll(RegExp(r'/+$'), ''),
               connectTimeout: const Duration(seconds: 8),
               receiveTimeout: const Duration(seconds: 12),
               // NetEase's `/api/...` endpoints often reply with
               // `Content-Type: text/plain` even when the body is JSON.
               responseType: ResponseType.plain,
               headers: const {
                 'User-Agent': defaultUserAgent,
                 'Referer': 'https://music.163.com/',
                 'Accept': 'application/json, text/plain, */*',
                 'Cookie': 'os=pc; appver=2.9.7',
               },
               validateStatus: (status) => status != null && status < 500,
             ),
           );

  static const defaultBaseUrl = 'https://music.163.com';

  static const defaultUserAgent =
      'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) '
      'AppleWebKit/537.36 (KHTML, like Gecko) '
      'Chrome/124.0.0.0 Safari/537.36';

  /// Candidates further apart in runtime than this are treated as a different
  /// recording (live take, radio edit, remix).
  static const durationTolerance = Duration(seconds: 3);

  /// Tighter duration tolerance when artist strings do not match (e.g. a
  /// romanized vs. native-script artist name).
  static const _strictDurationTolerance = Duration(seconds: 2);

  /// Minimum gap between outbound requests to avoid tripping NetEase's
  /// anonymous rate limiter.
  static const defaultRequestGap = Duration(milliseconds: 350);

  /// Backoff applied when NetEase returns a risk-control / rate-limit JSON
  /// code (such as `-460` or `405`/`406`).
  static const _riskControlBackoff = Duration(seconds: 60);

  /// Maximum number of `fingerprint -> songId` mappings kept in memory.
  static const _maxSongIdCacheEntries = 512;

  final Dio _dio;
  final Duration _requestGap;

  Future<void> _queue = Future.value();
  DateTime _lastRequest = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime? _blockedUntil;

  /// In-memory `trackFingerprint -> NetEase songId` cache so repeated lookups
  /// for the same track skip `/api/search/get`.
  final Map<String, int> _songIdCache = {};

  @override
  Future<LyricsLookup> findLyrics(LyricsRequest song) {
    final title = song.title.trim();
    final artist = song.artist?.trim();
    if (title.isEmpty) return Future.value(LyricsLookup.missing);

    final query = [
      title,
      if (artist != null && artist.isNotEmpty) artist,
    ].join(' ');

    return _serialized(LyricsLookup.unknown, () async {
      final fingerprint = trackFingerprint(
        title: title,
        artist: artist,
        duration: song.duration,
      );

      int? songId = _songIdCache[fingerprint];
      if (songId == null) {
        final search = await _searchSongs(query, limit: 10);
        if (!search.settled) return LyricsLookup.unknown;
        final best = _pickBest(search.songs, song);
        if (best == null) return LyricsLookup.missing;
        songId = best.id;
        _rememberSongId(fingerprint, songId);
      }

      final fetched = await _fetchLyric(songId);
      if (!fetched.settled) return LyricsLookup.unknown;
      final lyrics = fetched.lyrics;
      if (lyrics == null || lyrics.isEmpty) return LyricsLookup.missing;
      return LyricsLookup(
        result: LyricsHit(
          lyrics: lyrics,
          origin: LyricsOrigin.netease,
          id: songId,
        ),
        settled: true,
      );
    });
  }

  /// Free-text search for the manual lyrics picker.
  ///
  /// Searches `/api/search/get` and fetches each candidate's lyrics from
  /// `/api/song/lyric` so every row offered in the picker has real words.
  @override
  Future<List<LyricsCandidate>?> searchLyrics(String query) {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return Future.value(const []);

    return _serialized(null, () async {
      final search = await _searchSongs(trimmed, limit: 8);
      if (!search.settled) return null;

      final candidates = <LyricsCandidate>[];
      for (final song in search.songs) {
        if (_isBlocked) break;
        final fetched = await _fetchLyric(song.id);
        final lyrics = fetched.lyrics;
        if (lyrics == null || lyrics.isEmpty) continue;
        candidates.add(
          LyricsCandidate(
            id: song.id,
            title: song.title,
            artistName: song.artist,
            albumName: song.album,
            origin: LyricsOrigin.netease,
            duration: song.duration == Duration.zero ? null : song.duration,
            lyrics: lyrics,
          ),
        );
      }
      return candidates;
    });
  }

  void _rememberSongId(String fingerprint, int songId) {
    if (_songIdCache.length >= _maxSongIdCacheEntries) {
      _songIdCache.remove(_songIdCache.keys.first);
    }
    _songIdCache[fingerprint] = songId;
  }

  Future<T> _serialized<T>(T fallback, Future<T> Function() task) {
    final completer = Completer<T>();
    _queue = _queue.then((_) async {
      if (_isBlocked) {
        completer.complete(fallback);
        return;
      }
      final wait = _lastRequest.add(_requestGap).difference(DateTime.now());
      if (wait > Duration.zero) await Future<void>.delayed(wait);
      try {
        completer.complete(await task());
      } catch (_) {
        completer.complete(fallback);
      } finally {
        _lastRequest = DateTime.now();
      }
    });
    return completer.future;
  }

  Future<_SearchResult> _searchSongs(String query, {required int limit}) async {
    final body = await _getJson('/api/search/get', {
      's': query,
      'type': 1,
      'limit': limit,
      'offset': 0,
    });
    if (body == null) return const _SearchResult(songs: [], settled: false);

    final code = (body['code'] as num?)?.toInt();
    if (_isRateLimitCode(code)) {
      _blockFor(_riskControlBackoff);
      return const _SearchResult(songs: [], settled: false);
    }
    if (code != null && code != 200) {
      return const _SearchResult(songs: [], settled: false);
    }

    final result = body['result'];
    final rawSongs = result is Map ? result['songs'] : null;
    if (rawSongs is! List) {
      return const _SearchResult(songs: [], settled: true);
    }

    final songs = <_NeteaseSong>[];
    for (final entry in rawSongs) {
      if (entry is! Map) continue;
      final parsed = _parseSong(entry);
      if (parsed != null) songs.add(parsed);
    }
    return _SearchResult(songs: songs, settled: true);
  }

  Future<_LyricResult> _fetchLyric(int songId) async {
    final body = await _getJson('/api/song/lyric', {
      'id': songId,
      'lv': 1,
      'tv': 1,
      'rv': 1,
      'yv': 1,
    });
    if (body == null) return const _LyricResult(lyrics: null, settled: false);

    final code = (body['code'] as num?)?.toInt();
    if (_isRateLimitCode(code)) {
      _blockFor(_riskControlBackoff);
      return const _LyricResult(lyrics: null, settled: false);
    }
    if (code != null && code != 200) {
      return const _LyricResult(lyrics: null, settled: false);
    }

    if (body['nolyric'] == true || body['uncollected'] == true) {
      return const _LyricResult(lyrics: Lyrics.empty, settled: true);
    }

    final rawLrc = _nestedLyric(body['lrc']);
    final rawYrc = _nestedLyric(body['yrc']);
    Lyrics? main;
    if (rawLrc != null) {
      final parsed = await parseLrcAsync(rawLrc);
      if (!parsed.isEmpty) main = parsed;
    }
    if (main == null && rawYrc != null) {
      final parsed = _parseYrc(rawYrc);
      if (!parsed.isEmpty) main = parsed;
    }
    if (main == null || main.isEmpty) {
      return const _LyricResult(lyrics: Lyrics.empty, settled: true);
    }

    final rawTranslation = _nestedLyric(body['tlyric']);
    final rawRomanization = _nestedLyric(body['romalrc']);
    final translation = rawTranslation != null
        ? await parseLrcAsync(rawTranslation)
        : null;
    final romanization = rawRomanization != null
        ? await parseLrcAsync(rawRomanization)
        : null;

    final merged = mergeLyricLayers(
      main: main,
      pronunciation: romanization != null && !romanization.isEmpty
          ? romanization
          : null,
      translation: translation != null && !translation.isEmpty
          ? translation
          : null,
    );
    return _LyricResult(lyrics: merged, settled: true);
  }

  /// Scores search candidates against [song] and picks the closest recording.
  static _NeteaseSong? _pickBest(
    List<_NeteaseSong> candidates,
    LyricsRequest song,
  ) {
    if (candidates.isEmpty) return null;

    final wanted = TrackIdentity.ofRequest(
      title: song.title,
      artist: song.artist,
      album: song.album,
      duration: song.duration,
    );
    final wantedTitle = wanted.titleKey;
    final wantedAlbum = song.album != null ? trackTitleKey(song.album!) : '';
    final knownDuration = song.duration > Duration.zero;

    _NeteaseSong? best;
    var bestScore = -1.0;

    for (final candidate in candidates) {
      final candIdentity = TrackIdentity.ofRequest(
        title: candidate.title,
        artist: candidate.artist,
        album: candidate.album,
        duration: candidate.duration,
      );
      final candTitle = candIdentity.titleKey;

      // 1. Title must match exactly or by containment once normalized.
      final double titleScore;
      final bool exactTitle;
      if (candTitle == wantedTitle) {
        titleScore = 3.0;
        exactTitle = true;
      } else if (wantedTitle.isNotEmpty &&
          candTitle.isNotEmpty &&
          (candTitle.contains(wantedTitle) ||
              wantedTitle.contains(candTitle))) {
        titleScore = 1.5;
        exactTitle = false;
      } else {
        continue;
      }

      // 2. Duration tolerance check when both lengths are known.
      double durationScore = 0.0;
      int? gapMs;
      if (knownDuration && candidate.duration > Duration.zero) {
        gapMs = (candidate.duration.inMilliseconds -
                song.duration.inMilliseconds)
            .abs();
        if (gapMs > durationTolerance.inMilliseconds) continue;
        durationScore = 1.0 - gapMs / durationTolerance.inMilliseconds;
      }

      // 3. Artist check: allow a script/romanization mismatch only when the
      //    title is an exact match and runtime agrees within ±2s.
      final double artistScore;
      if (wanted.couldBeSameAct(candIdentity)) {
        artistScore = 2.0;
      } else if (exactTitle &&
          gapMs != null &&
          gapMs <= _strictDurationTolerance.inMilliseconds) {
        artistScore = 0.0;
      } else {
        continue;
      }

      // 4. Small album tie-breaker when both sides report an album.
      final candAlbum =
          candidate.album != null ? trackTitleKey(candidate.album!) : '';
      final albumScore =
          wantedAlbum.isNotEmpty && candAlbum == wantedAlbum ? 0.5 : 0.0;

      final total = titleScore + artistScore + durationScore + albumScore;
      if (total > bestScore) {
        bestScore = total;
        best = candidate;
      }
    }

    return best;
  }

  /// Sends one GET request and decodes the JSON map, recording rate limits
  /// instead of retrying into them.
  Future<Map<String, dynamic>?> _getJson(
    String path,
    Map<String, Object> query,
  ) async {
    if (_isBlocked) return null;
    try {
      final response = await _dio.get<dynamic>(path, queryParameters: query);
      if (response.statusCode == 429) {
        _blockFor(_retryAfter(response.headers));
        return null;
      }
      if (response.statusCode != 200) return null;
      final data = response.data;
      if (data is Map) return Map<String, dynamic>.from(data);
      if (data is String && data.isNotEmpty) {
        final decoded = jsonDecode(data);
        if (decoded is Map) return Map<String, dynamic>.from(decoded);
      }
      return null;
    } on DioException catch (error) {
      final response = error.response;
      if (response?.statusCode == 429) {
        _blockFor(_retryAfter(response!.headers));
      }
      return null;
    } on FormatException {
      return null;
    }
  }

  bool get _isBlocked {
    final blocked = _blockedUntil;
    return blocked != null && blocked.isAfter(DateTime.now());
  }

  void _blockFor(Duration duration) {
    _blockedUntil = DateTime.now().add(duration);
  }

  static bool _isRateLimitCode(int? code) =>
      code == -460 || code == 405 || code == 406 || code == 429 || code == 503;

  static Duration _retryAfter(Headers headers) {
    final raw = headers.value('retry-after');
    final seconds = int.tryParse(raw?.trim() ?? '') ?? 30;
    final jitter = math.Random().nextDouble() * seconds * 0.3;
    return Duration(
      milliseconds: (seconds * 1000 + jitter * 1000).round(),
    );
  }

  static String? _nestedLyric(Object? section) {
    if (section is! Map) return null;
    final raw = section['lyric'];
    if (raw is! String) return null;
    final trimmed = raw.trim();
    return trimmed.isEmpty ? null : raw;
  }

  static _NeteaseSong? _parseSong(Map<dynamic, dynamic> json) {
    final id = (json['id'] as num?)?.toInt();
    final name = json['name'];
    if (id == null || name is! String || name.trim().isEmpty) return null;

    // `/api/search/get` uses `artists`/`album`/`duration`; `/cloudsearch` and
    // proxy bridges use `ar`/`al`/`dt`. Accept both shapes.
    final rawArtists = json['artists'] ?? json['ar'];
    String? artist;
    if (rawArtists is List && rawArtists.isNotEmpty) {
      final names = <String>[
        for (final entry in rawArtists)
          if (entry is Map &&
              entry['name'] is String &&
              (entry['name'] as String).trim().isNotEmpty)
            (entry['name'] as String).trim(),
      ];
      if (names.isNotEmpty) artist = names.join(' / ');
    }

    final rawAlbum = json['album'] ?? json['al'];
    final album = rawAlbum is Map && rawAlbum['name'] is String
        ? (rawAlbum['name'] as String).trim()
        : null;

    final durationMs = (json['duration'] ?? json['dt'] as num?)?.toInt() ?? 0;

    return _NeteaseSong(
      id: id,
      title: name.trim(),
      artist: artist,
      album: album != null && album.isNotEmpty ? album : null,
      duration: durationMs > 0
          ? Duration(milliseconds: durationMs)
          : Duration.zero,
    );
  }

  /// Fallback parser for NetEase word-timed `yrc` lines when `lrc` is absent.
  ///
  /// Each vocal line starts with `[startMs,durationMs]` followed by
  /// `(wordStartMs,wordDurationMs,0)syllable` tokens; metadata lines are JSON
  /// objects (`{"t":...}`) and are skipped.
  static final _yrcLinePattern = RegExp(r'^\[(\d+),\d+\](.*)$');
  static final _yrcWordTagPattern = RegExp(r'\(\d+,\d+,\d+\)');

  static Lyrics _parseYrc(String raw) {
    final lines = <LyricLine>[];
    for (final rawLine in const LineSplitter().convert(raw)) {
      final trimmed = rawLine.trim();
      if (trimmed.isEmpty || trimmed.startsWith('{')) continue;
      final match = _yrcLinePattern.firstMatch(trimmed);
      if (match == null) continue;
      final startMs = int.tryParse(match.group(1)!);
      if (startMs == null) continue;
      final text = match.group(2)!.replaceAll(_yrcWordTagPattern, '').trim();
      if (text.isEmpty) continue;
      lines.add(LyricLine(Duration(milliseconds: startMs), text));
    }
    if (lines.isEmpty) return Lyrics.empty;
    lines.sort((a, b) => a.at.compareTo(b.at));
    return Lyrics(lines: lines, synced: true);
  }
}

class _NeteaseSong {
  final int id;
  final String title;
  final String? artist;
  final String? album;
  final Duration duration;

  const _NeteaseSong({
    required this.id,
    required this.title,
    this.artist,
    this.album,
    this.duration = Duration.zero,
  });
}

class _SearchResult {
  final List<_NeteaseSong> songs;
  final bool settled;

  const _SearchResult({required this.songs, required this.settled});
}

class _LyricResult {
  final Lyrics? lyrics;
  final bool settled;

  const _LyricResult({required this.lyrics, required this.settled});
}
