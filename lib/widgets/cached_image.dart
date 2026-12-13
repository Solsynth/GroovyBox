import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:groovy_box/core/connectivity.dart';
import 'package:groovy_box/library/artwork_cache.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Remote pictures — avatars, cloud covers, friend art — painted through the
/// device's image cache.
///
/// Every URL image in the app is this one widget. It reads the bytes through
/// [ArtworkCache], the same folder library covers use, so the second launch
/// paints an avatar from disk instead of asking the network again. Decoded
/// pixels then live in the engine's [ImageCache] under [CachedFileImageProvider],
/// which is what makes scrolling back a blit rather than a decode.
///
/// The picture fills the box it is given, like a cover: put it in a
/// [SizedBox], an [AspectRatio], or pass [width]/[height]. While the bytes are
/// being read, [placeholder] is painted underneath — not instead — so a failed
/// or slow image never blanks the row it belongs to.
///
/// A platform that keeps no files (the web, a widget test without a cache
/// override) falls back to [Image.network]: the disk cache is an improvement,
/// not a new requirement.
class CachedNetworkImage extends ConsumerWidget {
  /// Where the picture lives. Null or empty renders [placeholder].
  final String? url;
  final BoxFit fit;
  final AlignmentGeometry alignment;
  final double? width;
  final double? height;

  /// The box the picture paints into, when it is square and its parent does
  /// not spell it out. Used only to decode at the right size.
  final double? size;

  /// Device pixels to decode at, when [size] cannot say it.
  final int? pixelSize;

  /// Painted under the image until its first frame arrives.
  final Widget? placeholder;
  final Widget Function(BuildContext, Object, StackTrace?)? errorBuilder;

  const CachedNetworkImage({
    super.key,
    required this.url,
    this.fit = BoxFit.cover,
    this.alignment = Alignment.center,
    this.width,
    this.height,
    this.size,
    this.pixelSize,
    this.placeholder,
    this.errorBuilder,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final raw = url;
    if (raw == null || raw.isEmpty) {
      return _boxed(placeholder ?? const SizedBox.shrink());
    }

    final cache = ref.watch(artworkCacheProvider);
    final uri = Uri.tryParse(raw);
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final extent = size ?? width ?? height;
    final pixels =
        pixelSize ??
        (extent == null ? null : (extent * dpr).round().clamp(64, 2048));

    if (uri != null && uri.isScheme('file')) {
      final fileProvider = FileImage(File(uri.toFilePath()));
      final image = Image(
        image: pixels == null
            ? fileProvider
            : ResizeImage(
                fileProvider,
                width: pixels,
                height: pixels,
                policy: ResizeImagePolicy.fit,
              ),
        fit: fit,
        alignment: alignment,
        gaplessPlayback: true,
        errorBuilder: errorBuilder,
      );
      return _boxed(
        placeholder == null
            ? image
            : Stack(fit: StackFit.expand, children: [placeholder!, image]),
      );
    }

    // Offline, an avatar or cloud cover is only the copy already on disk. The
    // widget stays a placeholder rather than starting a request that cannot
    // answer.
    if (!ref.watch(networkStatusProvider) && uri != null && uri.hasScheme) {
      return _boxed(
        FutureBuilder<File?>(
          future: cache?.existingUrl(uri),
          builder: (context, snapshot) {
            final file = snapshot.data;
            if (file == null) return placeholder ?? const SizedBox.shrink();
            final fileProvider = FileImage(file);
            final image = Image(
              image: pixels == null
                  ? fileProvider
                  : ResizeImage(
                      fileProvider,
                      width: pixels,
                      height: pixels,
                      policy: ResizeImagePolicy.fit,
                    ),
              fit: fit,
              alignment: alignment,
              gaplessPlayback: true,
              errorBuilder: errorBuilder,
            );
            return placeholder == null
                ? image
                : Stack(fit: StackFit.expand, children: [placeholder!, image]);
          },
        ),
      );
    }
    if (cache == null || uri == null || !uri.hasScheme) {
      final network = Image.network(
        raw,
        fit: fit,
        alignment: alignment,
        gaplessPlayback: true,
        errorBuilder: errorBuilder,
      );
      return _boxed(
        placeholder == null
            ? network
            : Stack(fit: StackFit.expand, children: [placeholder!, network]),
      );
    }

    // `fit` rather than `exact`: a cover or an avatar may not be square, and
    // decoding it into a square by force would stretch the picture before
    // `BoxFit.cover` had a chance to crop it.
    final provider = CachedFileImageProvider(cache, uri);
    final image = Image(
      image: pixels == null
          ? provider
          : ResizeImage(
              provider,
              width: pixels,
              height: pixels,
              policy: ResizeImagePolicy.fit,
            ),
      fit: fit,
      alignment: alignment,
      // A URL that changes while the row is alive keeps its old frame until
      // the new one decodes, instead of blinking to the placeholder.
      gaplessPlayback: true,
      errorBuilder: errorBuilder,
    );
    return _boxed(
      placeholder == null
          ? image
          : Stack(fit: StackFit.expand, children: [placeholder!, image]),
    );
  }

  /// Sizes the widget when the caller asked for one; otherwise the parent's
  /// constraints are the box.
  Widget _boxed(Widget child) {
    if (width == null && height == null) return child;
    return SizedBox(width: width, height: height, child: child);
  }
}

/// An image at [url], read from the device's cover cache.
///
/// Equal by URL and cache directory, so two widgets showing one avatar share
/// one download and one decoded image. The cache is resolved on load rather
/// than in the key: a cache that has no file yet is still the same picture.
@immutable
class CachedFileImageProvider extends ImageProvider<CachedFileImageProvider> {
  const CachedFileImageProvider(this.cache, this.url, {this.scale = 1.0});

  final ArtworkCache cache;
  final Uri url;
  final double scale;

  @override
  Future<CachedFileImageProvider> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture<CachedFileImageProvider>(this);

  @override
  ImageStreamCompleter loadImage(
    CachedFileImageProvider key,
    ImageDecoderCallback decode,
  ) {
    return MultiFrameImageStreamCompleter(
      codec: _codec(key, decode),
      scale: key.scale,
      debugLabel: key.url.toString(),
    );
  }

  Future<ui.Codec> _codec(
    CachedFileImageProvider key,
    ImageDecoderCallback decode,
  ) async {
    final file = await key.cache.resolveUrl(key.url);
    if (file == null) {
      throw StateError('Image could not be fetched: ${key.url}');
    }
    final bytes = await file.readAsBytes();
    if (bytes.isEmpty) {
      throw StateError('Cached image is empty: ${key.url}');
    }
    final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    return decode(buffer);
  }

  @override
  bool operator ==(Object other) =>
      other is CachedFileImageProvider &&
      other.url == url &&
      other.scale == scale &&
      other.cache.directory == cache.directory;

  @override
  int get hashCode => Object.hash(url, scale, cache.directory);

  @override
  String toString() =>
      '${objectRuntimeType(this, 'CachedFileImageProvider')}'
      '("$url", scale: $scale)';
}

/// URLs already warmed, so a rebuild does not queue the same download twice.
///
/// Process-wide on purpose: the disk cache it fills is process-wide too. A URL
/// that failed is not retried here — the widget that paints it asks the cache
/// again, which is the retry that matters.
final Set<String> _warmedUrls = {};
const int _kWarmedUrlsLimit = 512;

/// Starts fetching [urls] through the same disk cache [CachedNetworkImage]
/// paints from.
///
/// A list knows every cover it is about to show before its tiles are built.
/// Warming them means a scroll finds bytes on disk instead of placeholders.
/// [limit] caps the speculative traffic of one list; failures are the widget's
/// to handle when it is actually painted.
void warmCachedImages(WidgetRef ref, Iterable<String?> urls, {int limit = 48}) {
  if (!ref.read(networkStatusProvider)) return;
  final cache = ref.read(artworkCacheProvider);
  if (cache == null) return;

  final fresh = <Uri>[];
  for (final raw in urls) {
    if (fresh.length >= limit) break;
    if (raw == null || raw.isEmpty) continue;
    final uri = Uri.tryParse(raw);
    if (uri == null || !uri.hasScheme) continue;
    if (!_warmedUrls.add('${ArtworkCache.generation}\u0000$raw')) continue;
    if (_warmedUrls.length > _kWarmedUrlsLimit) {
      _warmedUrls.remove(_warmedUrls.first);
    }
    fresh.add(uri);
  }
  if (fresh.isNotEmpty) unawaited(cache.warmUrls(fresh));
}
