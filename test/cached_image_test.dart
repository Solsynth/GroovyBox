import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:groovy_box/library/artwork_cache.dart';
import 'package:groovy_box/widgets/cached_image.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8'
  '/x8AAwMCAO+/p9sAAAAASUVORK5CYII=',
);

/// A cache that answers one file without touching a network or a folder.
class _StubCache extends ArtworkCache {
  _StubCache(this.file) : super(directory: '/cache');

  final File? file;
  final List<Uri> warmed = [];

  @override
  Future<File?> resolveUrl(Uri url) async => file;

  @override
  Future<void> warmUrls(Iterable<Uri> urls, {int concurrency = 3}) async {
    warmed.addAll(urls);
  }
}

void main() {
  testWidgets('with a cache, the picture is read through the disk provider', (
    tester,
  ) async {
    // Sync IO: a widget test's body runs in a fake-async zone, where an
    // awaited `createTemp` would never complete.
    final directory = Directory.systemTemp.createTempSync('cached-image-');
    addTearDown(() {
      if (directory.existsSync()) directory.deleteSync(recursive: true);
    });
    final file = File('${directory.path}/avatar.png')..writeAsBytesSync(_png);
    final cache = _StubCache(file);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [artworkCacheProvider.overrideWithValue(cache)],
        child: const MaterialApp(
          home: Center(
            child: SizedBox.square(
              dimension: 48,
              child: CachedNetworkImage(
                url: 'https://covers.example/avatar.png',
                size: 48,
                placeholder: SizedBox.shrink(),
              ),
            ),
          ),
        ),
      ),
    );

    final image = tester.widget<Image>(find.byType(Image));
    final resized = image.image as ResizeImage;
    // The box is logical; the decode request is device pixels.
    expect(resized.width, (48 * tester.view.devicePixelRatio).round());
    expect(resized.imageProvider, isA<CachedFileImageProvider>());
    expect(resized.policy, ResizeImagePolicy.fit);
    expect(image.gaplessPlayback, isTrue);

    // Let the file be read and decoded; a valid PNG must not raise.
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets('without a file cache, the URL still paints', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: CachedNetworkImage(
            url: 'https://covers.example/avatar.png',
            size: 48,
            errorBuilder: _nothing,
          ),
        ),
      ),
    );

    final image = tester.widget<Image>(find.byType(Image));
    expect(image.image, isA<NetworkImage>());
  });

  testWidgets('an absent URL is the placeholder, with no image asked for', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: CachedNetworkImage(url: null, placeholder: Text('no cover')),
      ),
    );

    expect(find.text('no cover'), findsOneWidget);
    expect(find.byType(Image), findsNothing);
  });

  testWidgets('warming queues a list once, bounded by its limit', (
    tester,
  ) async {
    final cache = _StubCache(null);
    const urls = [
      'https://covers.example/one.png',
      'https://covers.example/two.png',
      'https://covers.example/three.png',
    ];

    Widget build() => ProviderScope(
      overrides: [artworkCacheProvider.overrideWithValue(cache)],
      child: MaterialApp(
        home: Consumer(
          builder: (context, ref, _) {
            warmCachedImages(ref, urls, limit: 2);
            return const SizedBox.shrink();
          },
        ),
      ),
    );

    await tester.pumpWidget(build());

    // One list's forecast is bounded, and a URL is queued once.
    expect(cache.warmed, [Uri.parse(urls[0]), Uri.parse(urls[1])]);
    await tester.pumpWidget(build());
    expect(cache.warmed.toSet(), hasLength(cache.warmed.length));
    expect(
      cache.warmed.where((url) => url == Uri.parse(urls.first)),
      hasLength(1),
    );
    expect(
      cache.warmed.where((url) => url == Uri.parse(urls[1])),
      hasLength(1),
    );
  });
}

Widget _nothing(BuildContext context, Object error, StackTrace? stack) =>
    const SizedBox.shrink();
