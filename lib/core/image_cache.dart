import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

/// Sizes the engine's decoded-image cache for a library of covers.
///
/// Flutter's default is a thousand images and 100 MB — sized for a handful of
/// assets, not for a page of 512 px album tiles where each decode costs about
/// a megabyte. On the default budget a single scroll through the library
/// evicts the dock, the collection hero and the covers the reader is about to
/// scroll back to, so returning to them costs a decode every time.
///
/// Desktop gets more: the window is usually larger, cover tiles are bigger,
/// and the machine has the memory. Mobile keeps the same entry count with a
/// tighter byte ceiling, so a phone does not hold half a gigabyte of pixels.
void configureImageCache() {
  final cache = PaintingBinding.instance.imageCache;
  cache.maximumSize = 2000;
  final desktop = switch (defaultTargetPlatform) {
    TargetPlatform.macOS ||
    TargetPlatform.windows ||
    TargetPlatform.linux => true,
    _ => false,
  };
  cache.maximumSizeBytes = (desktop ? 256 : 128) << 20;
  if (kDebugMode) {
    debugPrint(
      '[Images] decoded cache: ${cache.maximumSize} entries, '
      '${cache.maximumSizeBytes >> 20} MB',
    );
  }
}
