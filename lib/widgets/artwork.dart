import 'dart:async';
import 'dart:io';

import 'package:groovy_box/core/connectivity.dart';
import 'package:groovy_box/core/theme.dart';
import 'package:groovy_box/library/artwork_cache.dart';
import 'package:groovy_box/library/providers.dart';
import 'package:groovy_box/widgets/artwork_pixels.dart';
import 'package:groovy_box/widgets/cached_image.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

/// Cover art for a library item, with a tonal fallback while it loads and when
/// a track or album has no art at all.
///
/// The requested image is sized from the box the art actually paints into, in
/// device pixels. A fixed request leaves covers soft on the grid and in the
/// player, where the same tile is painted at two to five times that size.
///
/// How a handle becomes pixels — the cover cache, a bare URL, or the host
/// engine's answer inside the mini player — is [artworkPixelsProvider]. This
/// widget draws the result and owns nothing of the resolution itself, which is
/// what lets the same widget work in an engine that has no sources at all.
class LibraryArtwork extends ConsumerWidget {
  /// Which library owns the item; resolves the URL scheme.
  final String? sourceId;

  /// Opaque art handle, interpreted by the source.
  final String? artId;
  final double? size;
  final double? width;
  final double? height;
  final double radius;
  final IconData fallbackIcon;

  /// How the image fills its box.
  ///
  /// Covers are square and fill; a wide video thumbnail is contained so the
  /// frame is not cropped away at the sides.
  final BoxFit fit;

  /// Device pixels to request regardless of the layout box.
  ///
  /// For art painted over a whole window and then made unrecognisable — the
  /// player's blurred backdrop — the box says nothing about useful detail, and
  /// asking for it at window resolution downloads megabytes to throw away.
  final int? pixelSize;

  /// Used when the art fills an unbounded box, where there is no extent to
  /// scale: large enough for a desktop player cover, small enough to be safe.
  static const int _defaultPixels = 512;

  const LibraryArtwork({
    super.key,
    required this.sourceId,
    required this.artId,
    this.size,
    this.width,
    this.height,
    this.radius = SolRadius.sm,
    this.fallbackIcon = Symbols.music_note_rounded,
    this.fit = BoxFit.cover,
    this.pixelSize,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final longest = size ?? width ?? height;

    if (longest != null || pixelSize != null) {
      return _Art(
        sourceId: sourceId,
        artId: artId,
        pixels: pixelSize ?? pixelsFor(longest!, dpr),
        width: size ?? width,
        height: size ?? height,
        radius: radius,
        fallbackIcon: fallbackIcon,
        fit: fit,
      );
    }

    // No explicit extent: the parent decides. Measure it, so a 400 px grid
    // tile asks for 400 px instead of a thumbnail scaled up — but measure it
    // in buckets. A cover inside an animating box changes width every frame,
    // and an unquantised request would mint a new URL (and a new download) 60
    // times a second, blinking the placeholder at each one.
    return LayoutBuilder(
      builder: (context, constraints) {
        final extent = constraints.biggest.shortestSide;
        final scale = extent.isFinite && extent > 0 ? extent : null;
        return _Art(
          sourceId: sourceId,
          artId: artId,
          pixels: scale == null
              ? _defaultPixels
              : _clampPixels(_quantize((scale * dpr).round())),
          width: null,
          height: null,
          radius: radius,
          fallbackIcon: fallbackIcon,
          fit: fit,
        );
      },
    );
  }

  /// Rounds a request up to a bucket wide enough that ordinary layout changes
  /// stay inside one URL. Covers are stored in the low hundreds of pixels, so
  /// the rounding costs no visible detail.
  static int _quantize(int pixels) {
    final step = pixels < 256
        ? 64
        : pixels < 768
        ? 128
        : 256;
    return ((pixels + step - 1) ~/ step) * step;
  }

  /// Covers are stored in the low hundreds of pixels; past roughly a retina
  /// player cover there is nothing left to fetch.
  static int _clampPixels(int pixels) => pixels.clamp(64, 1600);

  /// The pixels an explicitly sized cover asks for, as this widget computes
  /// them. A prefetcher uses this so warming fills the same cache entry the
  /// tile will later read instead of minting a second size.
  static int pixelsFor(double logicalSize, double devicePixelRatio) =>
      _clampPixels((logicalSize * devicePixelRatio).round());

  /// Like [pixelsFor], but rounded up to the same coarse bucket used by
  /// unconstrained covers so animating or resizing a box does not mint a new
  /// request on every pixel.
  static int quantizedPixelsFor(double logicalSize, double devicePixelRatio) =>
      _clampPixels(_quantize((logicalSize * devicePixelRatio).round()));
}

/// Last resolved cover per `(sourceId, artId)` across the process.
///
/// `artworkPixelsProvider` is a `FutureProvider.autoDispose` keyed by
/// `(sourceId, artId, size)`. Whenever a cover transitions — Hero flight
/// between dock and player, wide/compact switch, or resizing across a size
/// bucket — the newly mounted widget sees `AsyncLoading` (`value == null`) for
/// at least one frame. Falling back to the already-resolved cover for the same
/// item lets `Image` (`gaplessPlayback: true`) paint immediately from Flutter's
/// `ImageCache` instead of flashing the grey placeholder, then swap seamlessly
/// once the new size resolves.
final Map<({String sourceId, String artId}), ArtworkPixels> _lastResolvedArt =
    {};
int _lastResolvedGeneration = -1;
const int _kLastResolvedLimit = 128;

ArtworkPixels? _readLastResolved(String sourceId, String artId) {
  if (_lastResolvedGeneration != ArtworkCache.generation) {
    _lastResolvedArt.clear();
    _lastResolvedGeneration = ArtworkCache.generation;
    return null;
  }
  return _lastResolvedArt[(sourceId: sourceId, artId: artId)];
}

void _rememberResolved(String sourceId, String artId, ArtworkPixels pixels) {
  if (_lastResolvedGeneration != ArtworkCache.generation) {
    _lastResolvedArt.clear();
    _lastResolvedGeneration = ArtworkCache.generation;
  }
  final key = (sourceId: sourceId, artId: artId);
  _lastResolvedArt.remove(key);
  _lastResolvedArt[key] = pixels;
  if (_lastResolvedArt.length > _kLastResolvedLimit) {
    _lastResolvedArt.remove(_lastResolvedArt.keys.first);
  }
}

/// Covers this process has already started warming.
final Set<String> _warmedArtwork = {};
const int _kWarmedArtworkLimit = 512;

/// Starts fetching covers a list is about to show, before its tiles are built.
///
/// The page knows the albums and playlists it is about to scroll through; the
/// grid only builds the ones on screen. Warming the same handles at the same
/// [size] the tiles will ask for means an unhurried scroll finds files on disk
/// rather than a shelf of placeholders. [limit] bounds one list's speculative
/// traffic; failures are left to the tile that needs the picture.
void warmArtwork(
  WidgetRef ref,
  Iterable<({String? sourceId, String? artId})> handles, {
  required int size,
  int limit = 48,
}) {
  // Warming is speculative network work; offline it can only fill the cache
  // with failures.
  if (!ref.read(networkStatusProvider)) return;
  final cache = ref.read(artworkCacheProvider);
  if (cache == null) return;
  final sources = ref.read(librarySourceByIdProvider);

  final jobs = <Future<File?> Function()>[];
  for (final handle in handles) {
    if (jobs.length >= limit) break;
    final sourceId = handle.sourceId;
    final artId = handle.artId;
    if (sourceId == null || sourceId.isEmpty) continue;
    if (artId == null || artId.isEmpty) continue;
    final source = sources[sourceId];
    if (source == null) continue;
    final uri = source.artworkUri(artId, size: size);
    // A local file is already on the device; only a networked cover needs a
    // cache entry.
    if (uri == null || uri.isScheme('file')) continue;
    final key =
        '${ArtworkCache.generation}\u0000$sourceId\u0000$artId\u0000$size';
    if (!_warmedArtwork.add(key)) continue;
    if (_warmedArtwork.length > _kWarmedArtworkLimit) {
      _warmedArtwork.remove(_warmedArtwork.first);
    }
    jobs.add(() => cache.resolve(sourceId, artId, size: size, uri: () => uri));
  }
  if (jobs.isNotEmpty) unawaited(cache.warmJobs(jobs));
}

class _Art extends ConsumerWidget {
  final String? sourceId;
  final String? artId;
  final int pixels;
  final double? width;
  final double? height;
  final double radius;
  final IconData fallbackIcon;
  final BoxFit fit;

  const _Art({
    required this.sourceId,
    required this.artId,
    required this.pixels,
    required this.width,
    required this.height,
    required this.radius,
    required this.fallbackIcon,
    required this.fit,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colorScheme = Theme.of(context).colorScheme;
    final extent = width ?? height ?? pixels.toDouble();
    final id = artId;
    final owner = sourceId;
    // No handle, no question: an item without a cover skips the resolver
    // entirely, so a list of coverless rows makes no requests at all.
    final resolved = owner == null || id == null || id.isEmpty
        ? null
        : ref
              .watch(
                artworkPixelsProvider(
                  ArtworkHandle(sourceId: owner, artId: id, size: pixels),
                ),
              )
              .value;
    if (resolved != null && owner != null && id != null && id.isNotEmpty) {
      _rememberResolved(owner, id, resolved);
    }
    final answer =
        resolved ??
        (owner == null || id == null || id.isEmpty
            ? null
            : _readLastResolved(owner, id));

    final placeholder = ColoredBox(
      color: colorScheme.surfaceContainerHighest,
      child: Center(
        child: Icon(
          fallbackIcon,
          size: extent * 0.36,
          color: colorScheme.onSurfaceVariant.withValues(alpha: 0.7),
        ),
      ),
    );

    final image = switch (answer) {
      // Decode at the requested pixel budget rather than the file's full
      // native resolution: local/downloaded or unscaled covers can be
      // 1400–3000 px wide (8–36 MB RGBA each), even for a 48 px track row or
      // a 128 px blurred backdrop.
      ArtworkFile(:final file) => Image(
        image: ResizeImage(
          FileImage(file),
          width: pixels,
          height: pixels,
          policy: ResizeImagePolicy.fit,
        ),
        fit: fit,
        gaplessPlayback: true,
        errorBuilder: (_, _, _) => const SizedBox.shrink(),
      ),
      // A download that failed still has a URL, and that URL is now painted
      // through the same disk cache as every other remote picture rather than
      // a bare Image.network.
      ArtworkRemote(:final uri) => CachedNetworkImage(
        url: uri.toString(),
        fit: fit,
        pixelSize: pixels,
        errorBuilder: (_, _, _) => const SizedBox.shrink(),
      ),
      null => null,
    };

    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: SizedBox(
        width: width,
        height: height,
        child: image == null
            // Nothing to paint yet: the placeholder is the surface until the
            // resolver answers, and the widget rebuilds when it does — there
            // is no second network image in between.
            ? placeholder
            // The placeholder sits *under* the image rather than replacing it.
            // `gaplessPlayback` can only hold the previous frame while the
            // image widget is still the one painting; a `loadingBuilder` that
            // swaps in a grey box throws that frame away and flashes on every
            // reload — which is exactly what an animating box causes.
            : Stack(fit: StackFit.expand, children: [placeholder, image]),
      ),
    );
  }
}
