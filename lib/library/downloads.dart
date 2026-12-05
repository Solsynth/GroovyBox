/// Streaming tracks kept on this device, so a library you have heard keeps
/// playing when nobody can serve it.
///
/// A download is *not* an import. The import path (`local_import.dart`) takes a
/// file the user owns and adopts it as device-local music; this path takes a
/// library's own stream, writes it into the app's storage, and remembers the
/// link it came from. The canonical track, its lyrics and its history are
/// untouched, so removing a download removes bytes and nothing else.
///
/// Playback asks this first: a downloaded track opens from disk even when the
/// server is reachable, which is what makes it a download rather than a cache.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:drift/drift.dart' show Value;
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../core/app.dart';
import '../core/connectivity.dart';
import '../core/identity.dart';
import '../data/local/library_database.dart';
import 'lyrics.dart';
import 'models.dart';
import 'providers.dart';
import 'source.dart';

part 'downloads.g.dart';

/// Where downloads live, under the app's support directory.
const kDownloadDirectory = 'downloads';

/// Holds files being written, so a half-finished download is never mistaken
/// for a playable one and a crash leaves no audio outside the sweep.
const kDownloadStagingDirectory = 'staging';

/// Preference key for a user-chosen download folder on platforms that allow it.
const kDownloadDirectoryPrefKey = 'app_download_directory';

/// Whether this platform lets the user choose where downloads are kept.
///
/// Android, Linux, and Windows expose user-selectable storage folders; iOS and
/// macOS stay in the app's own support container.
bool get supportsCustomDownloadDirectory =>
    !kIsWeb && (Platform.isAndroid || Platform.isLinux || Platform.isWindows);

/// Marks the cover written beside a download when it travels as a song's art
/// handle.
///
/// The rest of the handle is the row's path, relative to the download
/// directory. A file URI would be simpler but is not stable: the support
/// directory can move between launches (iOS changes the app's container on
/// update), and a queued track must still find its cover on the other side.
const kDownloadArtPrefix = 'groovybox-download:';

/// One track kept on this device, as the downloads page lists it.
class DownloadedTrack {
  final DownloadRow row;

  /// The library item it was copied from. The metadata is the row's, so a
  /// source that is gone still names the track it downloaded.
  final LibrarySong song;

  /// Absolute path of the audio file.
  final String filePath;

  /// Absolute path of the cover written beside it, or null when the library
  /// had none.
  final String? artPath;

  const DownloadedTrack({
    required this.row,
    required this.song,
    required this.filePath,
    this.artPath,
  });
}

/// The downloads of one record, as the offline page lists them.
///
/// A download keeps only the tags the source gave it, so the grouping is the
/// album name and artist the library wrote at download time. A track with no
/// album is its own group rather than a pile called "Unknown album": a single
/// kept song is still something the user chose to keep.
class DownloadedAlbum {
  final String key;
  final String name;
  final String? artist;
  final String? artPath;
  final List<DownloadedTrack> tracks;

  const DownloadedAlbum({
    required this.key,
    required this.name,
    required this.artist,
    required this.artPath,
    required this.tracks,
  });

  Duration get duration =>
      tracks.fold(Duration.zero, (sum, track) => sum + track.song.duration);

  int get sizeBytes =>
      tracks.fold(0, (sum, track) => sum + track.row.sizeBytes);

  /// Whether this group is one record rather than a kept single.
  bool get isAlbum => tracks.first.song.album?.trim().isNotEmpty ?? false;
}

/// One track's download state, in the words a row shows.
enum DownloadPhase { queued, running, done, failed }

/// What is happening to one item right now.
class DownloadProgress {
  final DownloadPhase phase;
  final double fraction;
  final String? error;

  const DownloadProgress(this.phase, {this.fraction = 0, this.error});

  bool get active =>
      phase == DownloadPhase.queued || phase == DownloadPhase.running;

  static const idle = DownloadProgress(DownloadPhase.done);
}

/// One entry in the download queue: the track, and what is happening to it.
///
/// The controller's state is the queue itself. It is a map because every row
/// and menu asks by key, and it is ordered because [DownloadsController.downloadAll]
/// puts a batch in the order the user asked for it, which is the order a queue
/// page draws.
class DownloadTask {
  final LibrarySong song;
  final DownloadProgress progress;

  const DownloadTask({required this.song, required this.progress});

  String get key => _downloadKey(song);

  DownloadPhase get phase => progress.phase;
  double get fraction => progress.fraction;
  String? get error => progress.error;
  bool get active => progress.active;

  DownloadTask withProgress(DownloadProgress progress) =>
      DownloadTask(song: song, progress: progress);
}

/// The stable key for one track's queue entry.
///
/// Strings rather than [LibrarySong] because the model has no value equality:
/// a map keyed by the song would mint a new entry on every rebuild.
String _downloadKey(LibrarySong song) => '${song.sourceId}:${song.id}';

/// The download queue as one picture: every entry in run order, plus the
/// counts and overall fraction a queue header shows.
///
/// Built from [DownloadsController]'s state rather than stored beside it, so a
/// queue page and the per-track controls in a menu can never disagree about
/// whether a song is arriving.
class DownloadQueue {
  /// Every entry this session knows about, in the order it was queued.
  final List<DownloadTask> entries;

  DownloadQueue(Iterable<DownloadTask> entries)
    : entries = List.unmodifiable(entries);

  bool get isEmpty => entries.isEmpty;
  bool get isNotEmpty => entries.isNotEmpty;

  /// Entries waiting, in flight, or failed: what a queue page draws.
  ///
  /// A finished entry is left out because the track itself is now in the
  /// downloads list, where it belongs. Keeping a second tick above it would
  /// make the page say the same thing twice.
  List<DownloadTask> get unfinished => [
    for (final task in entries)
      if (task.phase != DownloadPhase.done) task,
  ];

  bool get isActive => entries.any((task) => task.active);

  DownloadTask? get current =>
      entries.where((task) => task.phase == DownloadPhase.running).firstOrNull;

  int get total => entries.length;
  int get queued => _count(DownloadPhase.queued);
  int get running => _count(DownloadPhase.running);
  int get done => _count(DownloadPhase.done);
  int get failed => _count(DownloadPhase.failed);
  int get remaining => queued + running;

  /// How much of the queue is on disk, counting the track in flight by the
  /// fraction it has arrived.
  ///
  /// A failed track contributes nothing until it is retried, so the bar does
  /// not claim bytes that were never written.
  double get fraction {
    if (entries.isEmpty) return 0;
    var arrived = 0.0;
    for (final task in entries) {
      if (task.phase == DownloadPhase.done) {
        arrived += 1;
      } else if (task.phase == DownloadPhase.running) {
        arrived += task.fraction.clamp(0.0, 1.0).toDouble();
      }
    }
    return arrived / entries.length;
  }

  int _count(DownloadPhase phase) =>
      entries.where((task) => task.phase == phase).length;
}

/// Copies a library's stream into the app's own storage and records it.
///
/// The service owns the files; the database owns the rows. Both live behind
/// [DownloadsController], which is what the UI and the transport read.
class DownloadService {
  DownloadService({
    required this.database,
    required this.directory,
    required this.sources,
    this.fetchLyrics,
    Dio? dio,
  }) : _dio = dio ?? Dio();

  final LibraryDatabase database;

  /// Absolute path of the download directory; row paths are relative to it.
  final String directory;

  /// The connected sources, read per download rather than captured: a library
  /// connected mid-session can download without the service being rebuilt.
  final Map<String, LibrarySource> Function() sources;

  /// Fetches and stores lyrics for a downloaded track so offline playback has
  /// words without asking the network. Null in tests that exercise audio and
  /// cover files alone.
  final Future<Lyrics> Function(LibrarySong song)? fetchLyrics;

  final Dio _dio;

  File fileOf(DownloadRow row) => File(p.join(directory, row.path));

  /// The audio file of one library item, or null when it is not downloaded.
  ///
  /// Also answers null when the row outlived its bytes (a file deleted behind
  /// the app's back): a download that cannot play is not a download.
  Future<String?> downloadedFile(LibrarySong song) async {
    final row = await database.downloadOf(song.sourceId, song.id);
    if (row == null) return null;
    final file = fileOf(row);
    return await file.exists() ? file.path : null;
  }

  /// Every download, newest first, as rows a page can draw.
  Future<List<DownloadedTrack>> all() async {
    final rows = await database.allDownloads();
    return [
      for (final row in rows)
        DownloadedTrack(
          row: row,
          song: songOf(row),
          filePath: fileOf(row).path,
          artPath: row.artPath == null ? null : p.join(directory, row.artPath!),
        ),
    ];
  }

  /// The song a row describes, for the downloads page.
  ///
  /// The cover is the copy written beside the audio, named by a
  /// [kDownloadArtPrefix] handle rather than by the library's art handle. A
  /// downloaded song is played precisely when its library may be unreachable,
  /// and the art handle it was downloaded under then names nothing this device
  /// can ask for; the file beside the track is the cover that survived.
  LibrarySong songOf(DownloadRow row) => LibrarySong(
    sourceId: row.sourceId,
    id: row.externalId,
    title: row.title,
    artist: row.artist,
    albumArtist: row.albumArtist,
    album: row.album,
    duration: Duration(milliseconds: row.durationMs),
    track: row.trackNumber,
    discNumber: row.discNumber,
    artId: row.artPath == null ? null : '$kDownloadArtPrefix${row.artPath}',
  );

  /// Whether [song] is already on this device.
  Future<bool> isDownloaded(LibrarySong song) async =>
      await downloadedFile(song) != null;

  /// Downloads one track, reporting progress as the bytes arrive.
  ///
  /// A track with no stream (a radio station, an Apple Music item) is refused
  /// before any request: those are not files a library can hand out.
  Future<void> download(
    LibrarySong song, {
    void Function(double fraction)? onProgress,
  }) async {
    if (song.isRadio) {
      throw const LibraryException(
        'A radio station cannot be downloaded.',
        messageKey: 'downloadsRadioUnsupported',
      );
    }
    final source = sources()[song.sourceId];
    if (source == null) {
      throw const LibraryException(
        'The library this track lives in is not connected.',
        messageKey: 'downloadsSourceMissing',
      );
    }
    if (source is PlatformPlayedSource) {
      throw const LibraryException(
        'This library is played by the system and cannot be copied.',
        messageKey: 'downloadsPlatformUnsupported',
      );
    }

    final existing = await downloadedFile(song);
    if (existing != null) return;

    await Directory(directory).create(recursive: true);
    final staging = await Directory(
      p.join(directory, kDownloadStagingDirectory),
    ).create(recursive: true);

    final uri = source is ResolvedStreamSource
        ? await source.resolveStreamUri(song)
        : source.streamUri(song);
    final headers = source.streamHeaders(song);

    final partial = File(
      p.join(staging.path, '${DateTime.now().microsecondsSinceEpoch}.part'),
    );
    final Response<dynamic> response;
    try {
      response = await _dio.get<dynamic>(
        uri.toString(),
        options: Options(
          responseType: ResponseType.stream,
          headers: {HttpHeaders.userAgentHeader: appUserAgent, ...headers},
          // A server that refuses is an answer: the status is checked below
          // so its own code reaches the caller instead of a bare exception.
          validateStatus: (_) => true,
        ),
      );
      final status = response.statusCode ?? 0;
      if (status ~/ 100 != 2) {
        throw LibraryException(
          'The server refused the download (HTTP $status).',
          code: status,
          messageKey: 'downloadsHttpError',
          messageArgs: ['$status'],
        );
      }
      await _writeStream(response, partial, onProgress);
    } catch (_) {
      // A half-written file is not a copy: it is deleted before the failure
      // reaches the caller, and the rename below only ever sees a complete
      // answer.
      if (await partial.exists()) await partial.delete();
      rethrow;
    }

    final extension = _extensionOf(response, uri);
    final name =
        '${_slug('${song.artist ?? ''} ${song.title}')}-'
        '${_hash('${song.sourceId}:${song.id}')}$extension';
    final target = File(p.join(directory, name));
    await partial.rename(target.path);

    final artPath = await _downloadArtwork(source, song);
    final size = await target.length();
    await database.upsertDownload(
      DownloadsCompanion.insert(
        sourceId: song.sourceId,
        externalId: song.id,
        path: name,
        sizeBytes: size,
        title: song.title,
        durationMs: Value(song.duration.inMilliseconds),
        downloadedAt: DateTime.now(),
        artist: Value.absentIfNull(song.artist),
        albumArtist: Value.absentIfNull(song.albumArtist),
        album: Value.absentIfNull(song.album),
        trackNumber: Value.absentIfNull(song.track),
        discNumber: Value.absentIfNull(song.discNumber),
        artPath: Value.absentIfNull(artPath),
      ),
    );
    await downloadLyrics(song);
  }

  /// Fetches and stores lyrics for [song] so offline playback has words.
  ///
  /// Returns true when non-empty lyrics are stored for the track. Best effort:
  /// a missing lyric or a failed lookup still leaves a playable download.
  Future<bool> downloadLyrics(LibrarySong song) async {
    final fetch = fetchLyrics;
    if (fetch == null) return false;
    try {
      final lyrics = await fetch(song);
      return !lyrics.isEmpty;
    } catch (error) {
      debugPrint('[Downloads] Could not fetch lyrics for ${song.id}: $error');
      return false;
    }
  }

  /// Removes one track's bytes and its row.
  Future<void> remove(LibrarySong song) async {
    final row = await database.downloadOf(song.sourceId, song.id);
    if (row == null) return;
    await _deleteIfPresent(fileOf(row));
    final art = row.artPath;
    if (art != null) await _deleteIfPresent(File(p.join(directory, art)));
    await database.removeDownload(song.sourceId, song.id);
  }

  /// Empties the device of downloads, and sweeps files no row claims.
  Future<void> removeAll() async {
    for (final row in await database.allDownloads()) {
      await _deleteIfPresent(fileOf(row));
      final art = row.artPath;
      if (art != null) await _deleteIfPresent(File(p.join(directory, art)));
    }
    await database.clearDownloads();
    await sweep();
  }

  /// Moves every downloaded audio file and cover art from [directory] into
  /// [targetDirectory], verifying write access first so a restricted folder
  /// never orphans existing downloads.
  ///
  /// Non-download files in either directory are left untouched. Cross-device
  /// moves (e.g. internal storage to SD card) fall back to copy-then-delete.
  Future<void> migrateDirectory(String targetDirectory) async {
    final sourcePath = p.normalize(directory);
    final targetPath = p.normalize(targetDirectory);
    if (sourcePath == targetPath) return;

    await verifyWritableDirectory(targetPath);

    final rows = await database.allDownloads();
    final movedArt = <String>{};
    for (final row in rows) {
      await _moveFileIfPresent(
        File(p.join(sourcePath, row.path)),
        File(p.join(targetPath, row.path)),
      );
      final art = row.artPath;
      if (art != null && movedArt.add(art)) {
        await _moveFileIfPresent(
          File(p.join(sourcePath, art)),
          File(p.join(targetPath, art)),
        );
      }
    }
  }

  /// Confirms [targetPath] can be created and written to before adopting it as
  /// the download directory.
  static Future<void> verifyWritableDirectory(String targetPath) async {
    try {
      final dir = await Directory(targetPath).create(recursive: true);
      final probe = File(
        p.join(
          dir.path,
          '.groovybox-write-check-${DateTime.now().microsecondsSinceEpoch}',
        ),
      );
      await probe.writeAsBytes(const [0], flush: true);
      await probe.delete();
    } catch (_) {
      throw const LibraryException(
        'This folder cannot be written to.',
        messageKey: 'downloadsStorageNotWritable',
      );
    }
  }

  static Future<void> _moveFileIfPresent(File source, File target) async {
    if (!await source.exists()) return;
    if (p.normalize(source.path) == p.normalize(target.path)) return;
    await target.parent.create(recursive: true);
    try {
      await source.rename(target.path);
    } on FileSystemException {
      // Renaming across mount points (e.g. internal storage to SD card) fails
      // with EXDEV; copy the bytes first and remove the old file only once the
      // new copy is intact.
      await source.copy(target.path);
      await _deleteIfPresent(source);
    }
  }

  /// Deletes files left behind by an interrupted download or a removed row.
  Future<void> sweep() async {
    final directoryHandle = Directory(directory);
    if (!await directoryHandle.exists()) return;
    final claimed = {
      for (final row in await database.allDownloads()) row.path,
      for (final row in await database.allDownloads())
        if (row.artPath != null) row.artPath!,
    };
    await for (final entry in directoryHandle.list(recursive: true)) {
      if (entry is! File) continue;
      final relative = p.relative(entry.path, from: directory);
      if (relative.startsWith('$kDownloadStagingDirectory${p.separator}')) {
        await _deleteIfPresent(entry);
        continue;
      }
      if (claimed.contains(relative)) continue;
      await _deleteIfPresent(entry);
    }
    final staging = Directory(p.join(directory, kDownloadStagingDirectory));
    if (await staging.exists()) await staging.delete(recursive: true);
  }

  Future<void> _writeStream(
    Response<dynamic> response,
    File target,
    void Function(double fraction)? onProgress,
  ) async {
    final stream = (response.data as ResponseBody).stream;
    final header = response.headers.value(Headers.contentLengthHeader);
    final expected = int.tryParse(header ?? '') ?? 0;
    final sink = target.openWrite();
    var written = 0;
    try {
      await for (final chunk in stream) {
        sink.add(chunk);
        written += chunk.length;
        if (expected > 0) onProgress?.call(written / expected);
      }
      await sink.flush();
    } finally {
      await sink.close();
    }
  }

  /// A cover next to the track, so a downloaded album draws its art offline.
  ///
  /// Best effort: a library with no cover, or a cover that fails, still leaves
  /// a playable download.
  Future<String?> _downloadArtwork(
    LibrarySource source,
    LibrarySong song,
  ) async {
    final uri = source.artworkUri(song.artId, size: 600);
    if (uri == null) return null;
    final extension = switch (uri.path.toLowerCase()) {
      final path when path.endsWith('.png') => '.png',
      final path when path.endsWith('.webp') => '.webp',
      _ => '.jpg',
    };
    final relative = p.join(
      'art',
      '${_hash('${song.sourceId}:${song.artId}')}$extension',
    );
    final file = File(p.join(directory, relative));
    if (await file.exists()) return relative;
    try {
      final response = await _dio.get<List<int>>(
        uri.toString(),
        options: Options(
          responseType: ResponseType.bytes,
          headers: {HttpHeaders.userAgentHeader: appUserAgent},
        ),
      );
      final bytes = response.data;
      if (bytes == null || bytes.isEmpty) return null;
      await file.parent.create(recursive: true);
      await file.writeAsBytes(bytes, flush: true);
      return relative;
    } catch (error) {
      debugPrint('[Downloads] Could not fetch cover for ${song.id}: $error');
      return null;
    }
  }

  static Future<void> _deleteIfPresent(File file) async {
    try {
      if (await file.exists()) await file.delete();
    } catch (error) {
      debugPrint('[Downloads] Could not delete ${file.path}: $error');
    }
  }

  /// A file extension from the answer, falling back to the URL's own.
  static String _extensionOf(Response<dynamic> response, Uri uri) {
    final type = response.headers.value(Headers.contentTypeHeader) ?? '';
    final fromType = switch (type) {
      'audio/mpeg' || 'audio/mp3' => '.mp3',
      'audio/flac' || 'audio/x-flac' => '.flac',
      'audio/mp4' || 'audio/x-m4a' || 'audio/aac' => '.m4a',
      'audio/ogg' || 'audio/vorbis' => '.ogg',
      'audio/opus' => '.opus',
      'audio/wav' || 'audio/x-wav' => '.wav',
      _ => null,
    };
    if (fromType != null) return fromType;
    final fromPath = p.extension(uri.path).toLowerCase();
    const known = {'.mp3', '.flac', '.m4a', '.aac', '.ogg', '.opus', '.wav'};
    return known.contains(fromPath) ? fromPath : '.mp3';
  }

  static String _slug(String value) {
    final normalized = value
        .trim()
        .toLowerCase()
        .replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), '-')
        .replaceAll(RegExp(r'^-+|-+$'), '');
    return normalized.isEmpty ? 'track' : normalized;
  }

  /// `hashCode` is per-process; a name that changed on restart would orphan
  /// the file it named.
  static String _hash(String value) =>
      md5.convert(utf8.encode(value)).toString().substring(0, 12);
}

/// What every download is doing right now, keyed `'sourceId:externalId'`.
@Riverpod(keepAlive: true)
class DownloadsController extends Notifier<Map<String, DownloadTask>> {
  @override
  Map<String, DownloadTask> build() {
    ref.listen<bool>(networkStatusProvider, (previous, online) {
      if (online && previous == false) {
        unawaited(syncDownloadedLyrics());
      }
    });
    return const {};
  }

  /// The last queued run, so a second page asking for downloads joins the
  /// queue instead of opening its own connections beside it.
  Future<void> _tail = Future<void>.value();

  /// Prevents overlapping background lyric checks on launch/reconnect.
  bool _syncingLyrics = false;

  static String keyOf(LibrarySong song) => _downloadKey(song);

  /// Adds [songs] to the download queue and completes when their run is done.
  ///
  /// Sequential rather than parallel on purpose: a queue that opens a dozen
  /// connections at once competes with playback for bandwidth, and a library
  /// server is usually someone's home machine. Tracks are marked queued as a
  /// batch before the first request, so the queue page can show what is still
  /// ahead instead of only the track in flight.
  Future<int> downloadAll(List<LibrarySong> songs) async {
    final service = await ref.read(downloadServiceProvider.future);
    if (service == null) return 0;
    final queued = await _enqueue(service, songs);
    return queued.run == null ? 0 : await queued.run!;
  }

  /// Adds [songs] to the queue and returns how many were new, without waiting
  /// for their bytes.
  ///
  /// This is the shape a whole-library download needs: the caller can keep
  /// reading album pages and queuing them while the downloader works through
  /// what it already has.
  Future<int> enqueue(List<LibrarySong> songs) async {
    final service = await ref.read(downloadServiceProvider.future);
    if (service == null) return 0;
    final queued = await _enqueue(service, songs);
    queued.run?.ignore();
    return queued.added;
  }

  Future<({int added, Future<int>? run})> _enqueue(
    DownloadService service,
    List<LibrarySong> songs,
  ) async {
    final pending = <LibrarySong>[];
    for (final song in songs) {
      final key = keyOf(song);
      if (state[key]?.active ?? false) continue;
      if (await service.isDownloaded(song)) continue;
      pending.add(song);
    }
    if (pending.isEmpty) return (added: 0, run: null);

    if (!ref.read(networkStatusProvider)) {
      for (final song in pending) {
        _update(
          song,
          DownloadProgress(
            DownloadPhase.failed,
            error: 'downloadsOffline'.tr(),
          ),
        );
      }
      return (added: 0, run: null);
    }

    for (final song in pending) {
      _update(song, const DownloadProgress(DownloadPhase.queued));
    }

    final run = _tail.then((_) => _run(service, pending));
    // The tail only orders runs: a failure must not stop the next batch from
    // starting, and every per-track failure is already caught inside [_run].
    _tail = run.then<void>((_) {}, onError: (_) {});
    return (added: pending.length, run: run);
  }

  Future<int> _run(DownloadService service, List<LibrarySong> songs) async {
    var done = 0;
    for (final song in songs) {
      final key = keyOf(song);
      // The entry can leave the queue while it waits: removed by the user, or
      // saved by a run that was already in flight.
      if (state[key]?.phase != DownloadPhase.queued) continue;
      _update(song, const DownloadProgress(DownloadPhase.running));
      try {
        await service.download(
          song,
          onProgress: (fraction) => _update(
            song,
            DownloadProgress(DownloadPhase.running, fraction: fraction),
          ),
        );
        ref.invalidate(songLyricsProvider(LyricsRequest.of(song)));
        _update(song, const DownloadProgress(DownloadPhase.done));
        done++;
      } catch (error) {
        debugPrint('[Downloads] ${song.title}: $error');
        _update(
          song,
          DownloadProgress(
            DownloadPhase.failed,
            error: describeDownloadError(error),
          ),
        );
      }
    }

    // A page that was already open — the downloads list, the offline album
    // grid — learns about the new files once, after the queue, not per track.
    if (done > 0) {
      _refreshReads();
      // Success has moved to the downloads list below. Leaving it in the
      // queue would make the next batch's header count it as part of that
      // batch, while a failed entry stays until it is retried or dismissed.
      state = {
        for (final entry in state.entries)
          if (entry.value.phase != DownloadPhase.done) entry.key: entry.value,
      };
    }
    return done;
  }

  /// Removes one downloaded track.
  Future<void> remove(LibrarySong song) async {
    final service = await ref.read(downloadServiceProvider.future);
    if (service == null) return;
    await service.remove(song);
    state = {
      for (final entry in state.entries)
        if (entry.key != keyOf(song)) entry.key: entry.value,
    };
    _refreshReads();
  }

  /// Removes several tracks' bytes and rows in one pass, refreshing once.
  Future<void> removeMany(Iterable<LibrarySong> songs) async {
    final service = await ref.read(downloadServiceProvider.future);
    if (service == null) return;
    final keys = <String>{};
    for (final song in songs) {
      await service.remove(song);
      keys.add(keyOf(song));
    }
    if (keys.isEmpty) return;
    state = {
      for (final entry in state.entries)
        if (!keys.contains(entry.key)) entry.key: entry.value,
    };
    _refreshReads();
  }

  /// Empties the device of downloads.
  Future<void> removeAll() async {
    final service = await ref.read(downloadServiceProvider.future);
    if (service == null) return;
    await service.removeAll();
    state = const {};
    _refreshReads();
  }

  /// Puts a failed entry back in the queue, in the place it already held.
  Future<int> retry(String key) async {
    final task = state[key];
    if (task == null || task.active) return 0;
    return downloadAll([task.song]);
  }

  /// Drops finished entries, so a page does not keep a stale tick forever.
  void dismiss(String key) {
    final entry = state[key];
    if (entry == null || entry.active) return;
    state = {
      for (final other in state.entries)
        if (other.key != key) other.key: other.value,
    };
  }

  /// Drops every finished entry in one go, leaving whatever is still moving.
  void dismissFinished() {
    if (!state.values.any((task) => !task.active)) return;
    state = {
      for (final entry in state.entries)
        if (entry.value.active) entry.key: entry.value,
    };
  }

  void _update(LibrarySong song, DownloadProgress progress) {
    state = {
      ...state,
      keyOf(song): DownloadTask(song: song, progress: progress),
    };
  }

  /// Checks every currently downloaded track and fetches lyrics for any that
  /// do not already have stored words.
  ///
  /// Safe to call on launch and on reconnect: concurrent calls collapse into a
  /// no-op, offline launches exit immediately, and tracks that already have
  /// stored lyrics cost no network requests.
  Future<({int fetched, int alreadyStored, int missing})>
  syncDownloadedLyrics() async {
    if (_syncingLyrics) {
      return (fetched: 0, alreadyStored: 0, missing: 0);
    }
    if (!ref.read(networkStatusProvider)) {
      return (fetched: 0, alreadyStored: 0, missing: 0);
    }
    final service = await ref.read(downloadServiceProvider.future);
    if (service == null) {
      return (fetched: 0, alreadyStored: 0, missing: 0);
    }
    _syncingLyrics = true;
    try {
      final tracks = await service.all();
      if (tracks.isEmpty) {
        return (fetched: 0, alreadyStored: 0, missing: 0);
      }
      return await downloadLyricsFor([for (final track in tracks) track.song]);
    } finally {
      _syncingLyrics = false;
    }
  }

  /// Moves existing downloads into [targetDirectory] (or back to the default
  /// directory when [targetDirectory] is null) and persists the new location.
  Future<void> changeDownloadDirectory(String? targetDirectory) async {
    if (state.values.any((task) => task.active)) {
      throw const LibraryException(
        'Wait for active downloads to finish before changing the folder.',
        messageKey: 'downloadsStorageBusy',
      );
    }
    final defaultDir = ref.read(defaultDownloadDirectoryProvider);
    final normalizedTarget = targetDirectory?.trim();
    final isReset =
        normalizedTarget == null ||
        normalizedTarget.isEmpty ||
        (defaultDir != null &&
            p.normalize(normalizedTarget) == p.normalize(defaultDir));
    final destination = isReset ? defaultDir : normalizedTarget;
    if (destination == null) return;

    final service = await ref.read(downloadServiceProvider.future);
    if (service != null) {
      await service.migrateDirectory(destination);
    } else {
      await DownloadService.verifyWritableDirectory(destination);
    }
    await ref
        .read(customDownloadDirectoryProvider.notifier)
        .set(isReset ? null : destination);
    _refreshReads();
  }

  /// Fetches lyrics for every song in [songs] that does not already have
  /// stored words, sequentially so lyrics services are not flooded.
  Future<({int fetched, int alreadyStored, int missing})> downloadLyricsFor(
    List<LibrarySong> songs, {
    void Function(int completed, int total)? onProgress,
  }) async {
    final service = await ref.read(downloadServiceProvider.future);
    if (service == null || songs.isEmpty) {
      return (fetched: 0, alreadyStored: 0, missing: 0);
    }
    if (!ref.read(networkStatusProvider)) {
      return (fetched: 0, alreadyStored: 0, missing: songs.length);
    }

    final catalog = ref.read(libraryCatalogProvider);
    final store = ref.read(lyricsStoreProvider);
    var fetched = 0;
    var alreadyStored = 0;
    var missing = 0;

    for (var i = 0; i < songs.length; i++) {
      final song = songs[i];
      final request = LyricsRequest.of(song);
      var hadLyrics = false;
      if (catalog != null && store != null) {
        final trackId = await catalog.requestTrackId(request);
        final stored = await store.read(trackId);
        hadLyrics = stored != null && !stored.lyrics.isEmpty;
      }
      if (hadLyrics) {
        alreadyStored++;
      } else {
        final ok = await service.downloadLyrics(song);
        if (ok) {
          fetched++;
          ref.invalidate(songLyricsProvider(request));
        } else {
          missing++;
        }
      }
      onProgress?.call(i + 1, songs.length);
    }

    if (fetched > 0) {
      ref.invalidate(storedLyricsProvider);
    }
    return (fetched: fetched, alreadyStored: alreadyStored, missing: missing);
  }

  void _refreshReads() {
    ref.invalidate(downloadedTracksProvider);
    ref.invalidate(downloadedAlbumsProvider);
    ref.invalidate(downloadTotalsProvider);
    ref.invalidate(libraryStatsProvider);
    ref.invalidate(storedLyricsProvider);
    // Whether one track is on the device is a family: dropping the whole
    // family is one read per open menu, and a stale "Download" on a track
    // that is already here is the one wrong answer this control can give.
    ref.invalidate(isDownloadedProvider);
  }
}

/// The queue as a page draws it: entries in the order they will run, plus the
/// totals a header shows.
@riverpod
DownloadQueue downloadQueue(Ref ref) =>
    DownloadQueue(ref.watch(downloadsControllerProvider).values);

/// A readable failure for one download: the server's own words when it gave
/// any, resolved through its message key, and a generic line otherwise.
String describeDownloadError(Object error) {
  if (error is LibraryException) {
    final key = error.messageKey;
    return key == null ? error.message : key.tr(args: error.messageArgs);
  }
  return 'downloadsFailed'.tr();
}

/// Whether one library item is on this device.
///
/// Keyed by the source's own id pair rather than by [LibrarySong], which has
/// no value equality: a family keyed by the song would mint a new entry per
/// rebuild.
@riverpod
Future<bool> isDownloaded(Ref ref, ({String sourceId, String id}) item) async {
  final database = ref.watch(libraryDatabaseProvider);
  if (database == null) return false;
  return await database.downloadOf(item.sourceId, item.id) != null;
}

/// The download service, or null when the device cannot keep files.
///
/// Null in tests and on a platform without a support directory: downloads are
/// then simply not offered, and playback streams as it always did.
@Riverpod(keepAlive: true)
Future<DownloadService?> downloadService(Ref ref) async {
  final database = ref.watch(libraryDatabaseProvider);
  final directory = ref.watch(downloadDirectoryProvider);
  if (database == null || directory == null) return null;
  return DownloadService(
    database: database,
    directory: directory,
    sources: () => ref.read(librarySourceByIdProvider),
    fetchLyrics: (song) async {
      final resolver = await ref.read(lyricsResolverProvider.future);
      return resolver.resolve(LyricsRequest.of(song));
    },
  );
}

/// Whether this build/platform offers a user-chosen download folder.
final customDownloadDirectorySupportedProvider = Provider<bool>(
  (ref) => supportsCustomDownloadDirectory,
);

/// The app's default download directory, injected by `main`.
final defaultDownloadDirectoryProvider = Provider<String?>((ref) => null);

/// The user-chosen download directory persisted in preferences, or null when
/// using [defaultDownloadDirectoryProvider].
class CustomDownloadDirectory extends Notifier<String?> {
  @override
  String? build() {
    try {
      final saved = ref
          .watch(sharedPreferencesProvider)
          .getString(kDownloadDirectoryPrefKey)
          ?.trim();
      return saved == null || saved.isEmpty ? null : saved;
    } on StateError {
      return null;
    }
  }

  Future<void> set(String? path) async {
    final normalized = path?.trim();
    final next = normalized == null || normalized.isEmpty ? null : normalized;
    state = next;
    final prefs = ref.read(sharedPreferencesProvider);
    if (next == null) {
      await prefs.remove(kDownloadDirectoryPrefKey);
    } else {
      await prefs.setString(kDownloadDirectoryPrefKey, next);
    }
  }
}

final customDownloadDirectoryProvider =
    NotifierProvider<CustomDownloadDirectory, String?>(
      CustomDownloadDirectory.new,
    );

/// Where downloads live: the user's chosen folder when set, otherwise the
/// default folder injected by `main` beside the local music directory.
@Riverpod(keepAlive: true)
String? downloadDirectory(Ref ref) =>
    ref.watch(customDownloadDirectoryProvider) ??
    ref.watch(defaultDownloadDirectoryProvider);

/// Every downloaded track, newest first.
@Riverpod(keepAlive: true)
class DownloadedTracks extends AsyncNotifier<List<DownloadedTrack>> {
  @override
  Future<List<DownloadedTrack>> build() async {
    final service = await ref.watch(downloadServiceProvider.future);
    if (service == null) return const [];
    return service.all();
  }
}

/// The downloads grouped into the records they came from.
///
/// This is the offline library: every record the user kept, newest first, plus
/// any single track that belongs to no record. The tracks inside one record
/// follow the disc and track numbers the library tagged, so playing an album
/// offline plays it in the order it was recorded.
@Riverpod(keepAlive: true)
Future<List<DownloadedAlbum>> downloadedAlbums(Ref ref) async {
  final tracks = await ref.watch(downloadedTracksProvider.future);
  final groups = <String, List<DownloadedTrack>>{};
  for (final track in tracks) {
    final album = track.song.album?.trim();
    final credit = (track.song.albumArtist ?? track.song.artist ?? '').trim();
    final key = album == null || album.isEmpty
        ? 'track:${track.row.sourceId}:${track.row.externalId}'
        : 'album:${album.toLowerCase()}\u0000${credit.toLowerCase()}';
    groups.putIfAbsent(key, () => []).add(track);
  }

  final albums = <DownloadedAlbum>[];
  for (final entry in groups.entries) {
    final members = [...entry.value]..sort(_downloadOrder);
    final first = members.first;
    albums.add(
      DownloadedAlbum(
        key: entry.key,
        name: first.song.album?.trim().isNotEmpty == true
            ? first.song.album!.trim()
            : first.song.title,
        artist: first.song.albumArtist ?? first.song.artist,
        artPath: members
            .map((track) => track.artPath)
            .whereType<String>()
            .firstOrNull,
        tracks: members,
      ),
    );
  }
  return albums;
}

/// The record's own order, and a stable one for tracks the tags did not place.
int _downloadOrder(DownloadedTrack a, DownloadedTrack b) {
  final disc = (a.song.discNumber ?? 1).compareTo(b.song.discNumber ?? 1);
  if (disc != 0) return disc;
  final track = (a.song.track ?? 1 << 30).compareTo(b.song.track ?? 1 << 30);
  if (track != 0) return track;
  return a.song.title.toLowerCase().compareTo(b.song.title.toLowerCase());
}

/// How many tracks are kept and how much room they take, for Settings.
@Riverpod(keepAlive: true)
Future<({int count, int bytes})> downloadTotals(Ref ref) async {
  final database = ref.watch(libraryDatabaseProvider);
  if (database == null) return (count: 0, bytes: 0);
  return database.downloadTotals();
}
