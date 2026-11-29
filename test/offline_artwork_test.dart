import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:groovy_box/core/connectivity.dart';
import 'package:groovy_box/library/artwork_cache.dart';
import 'package:groovy_box/library/providers.dart';
import 'package:groovy_box/library/source.dart';
import 'package:groovy_box/widgets/artwork_pixels.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8'
  '/x8AAwMCAO+/p9sAAAAASUVORK5CYII=',
);

class _ImageAdapter implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) async => ResponseBody.fromBytes(_png, 200);

  @override
  void close({bool force = false}) {}
}

class _Source extends LibrarySource {
  @override
  SourceConfig get config => const SourceConfig(
    id: 'home',
    kind: LibraryKind.subsonic,
    baseUrl: 'https://music.example.com',
    displayName: 'Home',
  );

  @override
  Uri? artworkUri(String? artId, {int size = 600}) =>
      Uri.parse('https://covers.example/$artId?size=$size');

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

void main() {
  late Directory directory;
  late ArtworkCache cache;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('groovybox-offline-art');
    cache = ArtworkCache(
      directory: directory.path,
      dio: Dio()..httpClientAdapter = _ImageAdapter(),
    );
  });

  tearDown(() async {
    if (await directory.exists()) await directory.delete(recursive: true);
  });

  test('offline artwork is the copy kept for another surface', () async {
    final kept = await cache.resolve(
      'home',
      'cover-1',
      size: 396,
      uri: () => Uri.parse('https://covers.example/cover-1?size=396'),
    );
    expect(kept, isNotNull);

    final container = ProviderContainer(
      overrides: [
        networkStatusProvider.overrideWith(
          () => NetworkStatus(initial: false, checkOnBuild: false),
        ),
        artworkCacheProvider.overrideWithValue(cache),
        librarySourceByIdProvider.overrideWithValue({'home': _Source()}),
      ],
    );
    addTearDown(container.dispose);

    final pixels = await container.read(
      artworkPixelsProvider(
        const ArtworkHandle(sourceId: 'home', artId: 'cover-1', size: 1024),
      ).future,
    );

    expect(pixels, isA<ArtworkFile>());
    expect((pixels! as ArtworkFile).file.path, kept!.path);
  });
}
