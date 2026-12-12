import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

/// Sizes the engine's decoded-image cache for a library of covers.
///
/// Covers are decoded at their layout size via `ResizeImage`, so a typical
/// 48–200 px tile costs tens to hundreds of kilobytes rather than multi-megabyte
/// full-resolution bitmaps. Keeping the decoded byte ceiling modest avoids
/// pinning hundreds of megabytes of RGBA pixels and duplicated GPU/Metal
/// textures in RAM while still holding several screens of scrolled covers.
void configureImageCache() {
  final cache = PaintingBinding.instance.imageCache;
  cache.maximumSize = 500;
  final desktop = switch (defaultTargetPlatform) {
    TargetPlatform.macOS ||
    TargetPlatform.windows ||
    TargetPlatform.linux => true,
    _ => false,
  };
  cache.maximumSizeBytes = (desktop ? 96 : 64) << 20;
  if (kDebugMode) {
    debugPrint(
      '[Images] decoded cache: ${cache.maximumSize} entries, '
      '${cache.maximumSizeBytes >> 20} MB',
    );
  }
}
