/// Covers and remote pictures kept on this device, so a library that cannot be
/// reached still has its artwork.
///
/// Separate from the response cache on purpose: a cover is bytes, not JSON,
/// and it is keyed by the *art handle* rather than by the URL that served it.
/// A URL carries a signed token and a requested size, both of which change
/// between sessions and layouts while the picture does not.
///
/// Pictures that only ever have a URL — an avatar, a cloud playlist's own
/// cover — are keyed by that URL instead ([resolveUrl]); they share the folder
/// and the in-flight map, so there is one cache to clear and one download per
/// image.
library;

import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../core/identity.dart';
import 'providers.dart';
import 'source.dart';

part 'artwork_cache.g.dart';

/// Where covers live, under the app's support directory.
const kArtworkCacheDirectory = 'art_cache';

/// The pixel sizes a cover is stored at.
///
/// Every request is rounded up to the smallest bucket that covers it, so a
/// row asking for 88 px and a dock asking for 96 px share one file instead of
/// minting a download each. Four buckets cover the range a cover is painted
/// at: a thumbnail, a grid tile, a player cover and a full-window backdrop.
const List<int> kArtworkSizeBuckets = [128, 256, 512, 1024];

/// The bucket [pixels] is stored at: the smallest bucket that covers it,
/// capped at the largest.
int artworkBucketFor(int pixels) {
  for (final bucket in kArtworkSizeBuckets) {
    if (pixels <= bucket) return bucket;
  }
  return kArtworkSizeBuckets.last;
}

/// One cached cover.
class CachedArtwork {
  final File file;

  /// Whether the download that produced it is still running: the widget can
  /// paint the file either way, and a caller that needs completeness awaits
  /// [ready].
  final Future<File?> ready;

  const CachedArtwork(this.file, this.ready);
}

/// The disk half of image loading.
class ArtworkCache {
  ArtworkCache({
    required this.directory,
    Dio? dio,
    this.maxBytes = defaultMaxBytes,
  }) : _dio = dio ?? Dio();

  /// How much disk the cover folder may take before the least recently used
  /// entries are deleted. Large enough to keep a library's covers across
  /// sessions, bounded so a long-lived install cannot grow without limit.
  static const int defaultMaxBytes = 384 * 1024 * 1024;

  /// Absolute path of the cover folder.
  final String directory;
  final Dio _dio;
  final int maxBytes;

  /// Fetches in flight, keyed the same way as the files: two widgets asking
  /// for one cover share one download.
  final Map<String, Future<File?>> _running = {};

  /// Sizes this cache has already looked for one handle, so a page that asks
  /// for the same cover at a second size does not scan the folder again.
  final Map<String, Future<Set<int>>> _sizesByHandle = {};
  static const int _maxTrackedHandles = 256;

  /// Names currently in [directory] and their sizes, least recently used
  /// first. Read once from the folder and kept in step with every write, hit
  /// and eviction this cache performs.
  Map<String, int>? _entries;
  Future<void>? _loading;

  /// Bumped by [clear] so a folder scan that was already running cannot put
  /// deleted files back into [_entries].
  int _loadGeneration = 0;

  /// Serializes eviction: two downloads finishing together must not both
  /// decide the folder is over the cap and delete each other's newest file.
  Future<void> _eviction = Future<void>.value();

  /// Bumped whenever [clear] deletes the folder.
  ///
  /// Callers that remember what they have already warmed use this as part of
  /// their key, so clearing the cache in Settings makes the next list warm its
  /// covers again instead of trusting a folder that no longer has them.
  static int generation = 0;

  /// The file for one art handle, if it is already on disk.
  Future<File?> existing(String sourceId, String? artId, int size) async {
    if (artId == null || artId.isEmpty) return null;
    final name = _name(sourceId, artId, artworkBucketFor(size));
    final file = File(p.join(directory, name));
    if (!await file.exists()) return null;
    _touch(name);
    return file;
  }

  /// A copy of one handle this device kept at any size.
  ///
  /// Online, a size that is not cached is fetched. Offline it cannot be, and a
  /// cover kept for the dashboard or the dock is still this device's copy of
  /// the picture: painting it beats showing a placeholder under the track the
  /// user is looking at. The closest stored size to [preferredSize] wins,
  /// preferring the larger on a tie so a request scales down rather than up.
  Future<File?> existingAnySize(
    String sourceId,
    String? artId, {
    required int preferredSize,
  }) async {
    if (artId == null || artId.isEmpty) return null;
    final sizes = await _sizesOf(sourceId, artId);
    if (sizes.isEmpty) return null;
    final size = _closestSize(sizes, artworkBucketFor(preferredSize));
    final name = _name(sourceId, artId, size);
    final file = File(p.join(directory, name));
    if (!await file.exists()) return null;
    _touch(name);
    return file;
  }

  /// Every size this folder holds for one handle.
  ///
  /// The size is part of the name, not a folder, so the answer is a probe of
  /// the four canonical buckets against the folder's own listing. It is kept
  /// per handle and per process: the player asks for one picture at two sizes
  /// (the cover and its blurred field) and its dock asks again.
  Future<Set<int>> _sizesOf(String sourceId, String artId) {
    final key = '$sourceId\u0000$artId';
    final existing = _sizesByHandle[key];
    if (existing != null) return existing;
    if (_sizesByHandle.length >= _maxTrackedHandles) {
      _sizesByHandle.remove(_sizesByHandle.keys.first);
    }
    return _sizesByHandle[key] = () async {
      final names = await _files();
      return {
        for (final size in kArtworkSizeBuckets)
          if (names.containsKey(_name(sourceId, artId, size))) size,
      };
    }();
  }

  /// The folder's files and their sizes, least recently used first.
  ///
  /// Read once from disk (ordered by modification time, the only recency a
  /// previous session left behind) and then maintained in memory.
  Future<Map<String, int>> _files() async {
    final known = _entries;
    if (known != null) return known;
    final loading = _loading ??= _load();
    await loading;
    return _entries ??= <String, int>{};
  }

  Future<void> _load() async {
    final generation = _loadGeneration;
    final entries = <String, int>{};
    try {
      final handle = Directory(directory);
      if (await handle.exists()) {
        final found = <({String name, int bytes, DateTime modified})>[];
        await for (final entry in handle.list()) {
          if (entry is! File) continue;
          final name = p.basename(entry.path);
          // A half-written cover is not a cache entry; the download that owns
          // it renames it into place when it is complete.
          if (name.endsWith('.part')) continue;
          try {
            final stat = await entry.stat();
            found.add((name: name, bytes: stat.size, modified: stat.modified));
          } catch (_) {
            // A file deleted mid-scan contributes nothing.
          }
        }
        found.sort((a, b) => a.modified.compareTo(b.modified));
        for (final file in found) {
          entries[file.name] = file.bytes;
        }
      }
    } catch (error) {
      // A folder the platform refuses is not a reason to fail the picture on
      // top of it; the caller keeps its placeholder.
      debugPrint('[Artwork] Could not read the cover folder: $error');
    }
    if (generation != _loadGeneration) return;
    _entries = entries;
    _loading = null;
    // A folder left over the cap by an older build is trimmed once, in the
    // background, rather than waiting for the next download to notice.
    var total = 0;
    for (final bytes in entries.values) {
      total += bytes;
    }
    if (total > maxBytes) unawaited(_evict());
  }

  /// Marks [name] as the most recently used entry.
  ///
  /// Synchronous once the folder has been read, so a cache hit never waits on
  /// a directory scan to hand its file back.
  void _touch(String name) {
    final files = _entries;
    if (files != null) {
      final bytes = files.remove(name);
      if (bytes != null) {
        files[name] = bytes;
        return;
      }
    }
    unawaited(_touchLoaded(name));
  }

  Future<void> _touchLoaded(String name) async {
    final files = await _files();
    final bytes = files.remove(name);
    if (bytes != null) {
      files[name] = bytes;
      return;
    }
    try {
      final file = File(p.join(directory, name));
      if (await file.exists()) files[name] = await file.length();
    } catch (_) {
      // A file that vanished is not worth tracking.
    }
  }

  static int _closestSize(Set<int> sizes, int preferred) {
    var best = sizes.first;
    for (final size in sizes) {
      final distance = (size - preferred).abs();
      final bestDistance = (best - preferred).abs();
      if (distance < bestDistance ||
          (distance == bestDistance && size > best)) {
        best = size;
      }
    }
    return best;
  }

  /// The cover's file: from disk when present, otherwise downloaded once.
  ///
  /// [uri] is what to fetch on a miss, computed by the source from the handle
  /// so the cache never learns a provider's URL vocabulary. Null when there is
  /// nothing to show.
  Future<File?> resolve(
    String sourceId,
    String? artId, {
    required int size,
    required Uri? Function() uri,
  }) async {
    if (artId == null || artId.isEmpty) return null;
    final bucket = artworkBucketFor(size);
    final cached = await existing(sourceId, artId, bucket);
    if (cached != null) return cached;
    final url = uri();
    if (url == null) return null;
    final name = _name(sourceId, artId, bucket);
    return _running
        .putIfAbsent(name, () => _download(name, url, label: artId))
        .then((file) {
          // A new size just landed for this handle: an answer cached by
          // [existingAnySize] before it did would still say only the old
          // sizes exist.
          if (file != null) _sizesByHandle.remove('$sourceId\u0000$artId');
          return file;
        });
  }

  /// The file for a remote image URL, if it is already on disk.
  ///
  /// For pictures that are not a library's cover — an avatar, a cloud
  /// playlist's own artwork — and therefore have a URL but no handle. They
  /// share the folder and the in-flight map with covers: one cache to clear,
  /// one place a download can be deduplicated.
  Future<File?> existingUrl(Uri url) async {
    final name = _urlName(url);
    final file = File(p.join(directory, name));
    if (!await file.exists()) return null;
    _touch(name);
    return file;
  }

  /// The file for one remote image URL: from disk when present, otherwise
  /// downloaded once.
  ///
  /// The URL is the key, so a signed or resized URL is a distinct entry — the
  /// opposite of [resolve], where the handle is stable and the URL is not.
  Future<File?> resolveUrl(Uri url) async {
    final cached = await existingUrl(url);
    if (cached != null) return cached;
    final name = _urlName(url);
    return _running.putIfAbsent(name, () => _download(name, url, label: url));
  }

  /// Fetches [urls] without a widget asking for them.
  ///
  /// Lists know every cover they are about to scroll through before a tile is
  /// built; warming here means the bytes are on disk when it is. [concurrency]
  /// bounds the speculative traffic — a shelf should warm the network, not
  /// saturate it. Failures are ignored: the widget that needs the picture
  /// asks again and shows its own placeholder if the download still fails.
  Future<void> warmUrls(Iterable<Uri> urls, {int concurrency = 3}) {
    final jobs = <Future<File?> Function()>[];
    for (final url in urls) {
      jobs.add(() => resolveUrl(url));
    }
    return warmJobs(jobs, concurrency: concurrency);
  }

  /// Runs [jobs] a few at a time.
  ///
  /// Warming a page's covers is speculative work that must not crowd out the
  /// picture the reader is actually looking at. Three requests in flight is
  /// enough to fill a shelf without turning a scroll into a burst of fifty.
  Future<void> warmJobs(
    Iterable<Future<File?> Function()> jobs, {
    int concurrency = 3,
  }) async {
    final queue = Queue<Future<File?> Function()>.of(jobs);
    if (queue.isEmpty) return;
    Future<void> worker() async {
      while (queue.isNotEmpty) {
        await queue.removeFirst()();
      }
    }

    await Future.wait([
      for (var i = 0; i < concurrency && queue.isNotEmpty; i++) worker(),
    ]);
  }

  /// One download, shared by every caller that asks for the same name while it
  /// is in flight.
  Future<File?> _download(String name, Uri url, {required Object label}) async {
    try {
      final response = await _dio.get<List<int>>(
        url.toString(),
        options: Options(
          responseType: ResponseType.bytes,
          headers: {HttpHeaders.userAgentHeader: appUserAgent},
        ),
      );
      final bytes = response.data;
      if (bytes == null || bytes.isEmpty) return null;
      final file = File(p.join(directory, name));
      await file.parent.create(recursive: true);
      // Written beside the name, then renamed: a half-written cover must
      // never be painted as a complete one.
      final partial = File('${file.path}.part');
      await partial.writeAsBytes(bytes, flush: true);
      await partial.rename(file.path);
      final files = await _files();
      files.remove(name);
      files[name] = bytes.length;
      await _evict(keep: name);
      return file;
    } catch (error) {
      debugPrint('[Artwork] Could not read image for $label: $error');
      return null;
    } finally {
      _running.remove(name);
    }
  }

  /// Deletes the least recently used covers until the folder fits [maxBytes].
  ///
  /// The entry just written is never a candidate, nor is one whose download
  /// is still in flight: evicting either would throw away work the caller is
  /// about to paint.
  Future<void> _evict({String? keep}) {
    final next = _eviction.then((_) => _evictNow(keep: keep));
    _eviction = next.catchError((Object error) {
      debugPrint('[Artwork] Could not trim the cover cache: $error');
    });
    return _eviction;
  }

  Future<void> _evictNow({String? keep}) async {
    final files = await _files();
    var total = 0;
    for (final bytes in files.values) {
      total += bytes;
    }
    if (total <= maxBytes) return;
    final candidates = files.keys
        .where((name) => name != keep && !_running.containsKey(name))
        .toList();
    for (final name in candidates) {
      if (total <= maxBytes) break;
      final bytes = files[name] ?? 0;
      try {
        final file = File(p.join(directory, name));
        if (await file.exists()) await file.delete();
        files.remove(name);
        total -= bytes;
      } catch (error) {
        debugPrint('[Artwork] Could not evict $name: $error');
      }
    }
  }

  /// Names one handle's file. A hash because an art id is a URL or an id with
  /// slashes in it, and neither is a file name.
  static String _name(String sourceId, String artId, int size) =>
      '${md5.convert(utf8.encode('$sourceId\u0000$artId\u0000$size'))}.img';

  /// The same naming for a URL-keyed image, namespaced so a URL-keyed entry
  /// can never collide with a handle's.
  static String _urlName(Uri url) => _name('url', url.toString(), 0);

  /// Deletes every cached cover, for Settings.
  Future<void> clear() async {
    generation++;
    _loadGeneration++;
    _entries = <String, int>{};
    _loading = null;
    _sizesByHandle.clear();
    final handle = Directory(directory);
    if (!await handle.exists()) return;
    await for (final entry in handle.list()) {
      if (entry is File) {
        try {
          await entry.delete();
        } catch (error) {
          debugPrint('[Artwork] Could not delete ${entry.path}: $error');
        }
      }
    }
  }

  /// How many covers are stored and how many bytes they take.
  Future<({int count, int bytes})> totals() async {
    final handle = Directory(directory);
    if (!await handle.exists()) return (count: 0, bytes: 0);
    var count = 0;
    var bytes = 0;
    await for (final entry in handle.list()) {
      if (entry is! File) continue;
      count++;
      try {
        bytes += await entry.length();
      } catch (_) {
        // A file deleted mid-scan contributes nothing.
      }
    }
    return (count: count, bytes: bytes);
  }
}

/// Where covers live, injected by `main` beside the other storage paths.
@Riverpod(keepAlive: true)
String? artworkCacheDirectory(Ref ref) => null;

/// The device's cover cache, or null when it cannot keep files.
@Riverpod(keepAlive: true)
ArtworkCache? artworkCache(Ref ref) {
  final directory = ref.watch(artworkCacheDirectoryProvider);
  if (directory == null) return null;
  return ArtworkCache(directory: directory);
}

/// The cover one source's handle names, for a widget that just wants a file.
///
/// Keyed by the source and handle rather than by [LibrarySource], which has no
/// value equality: the source is looked up per resolution.
@riverpod
Future<File?> artworkFile(
  Ref ref,
  ({String sourceId, String? artId, int size}) art,
) async {
  final cache = ref.watch(artworkCacheProvider);
  if (cache == null) return null;
  final source = ref.read(librarySourceByIdProvider)[art.sourceId];
  final size = artworkBucketFor(art.size);
  return cache.resolve(
    art.sourceId,
    art.artId,
    size: size,
    uri: () => source?.artworkUri(art.artId, size: size),
  );
}
