import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:groovy_box/library/artwork_cache.dart';

/// A one-pixel PNG, enough to prove the bytes were stored untouched.
final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8'
  '/x8AAwMCAO+/p9sAAAAASUVORK5CYII=',
);

/// Answers every request with [bytes] and records what it was asked.
class _ImageAdapter implements HttpClientAdapter {
  _ImageAdapter({this.bytes});

  final List<int>? bytes;
  final List<String> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options.uri.toString());
    final body = bytes;
    if (body == null) {
      return ResponseBody.fromString('', 404);
    }
    return ResponseBody.fromBytes(body, 200);
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  late Directory directory;
  late _ImageAdapter adapter;
  late ArtworkCache cache;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('groovybox-art-');
    adapter = _ImageAdapter(bytes: _png);
    cache = ArtworkCache(
      directory: directory.path,
      dio: Dio()..httpClientAdapter = adapter,
    );
  });

  tearDown(() async {
    if (await directory.exists()) await directory.delete(recursive: true);
  });

  test('a URL image is downloaded once and served from disk after', () async {
    final uri = Uri.parse('https://covers.example/avatar.png');

    final first = await cache.resolveUrl(uri);
    final second = await cache.resolveUrl(uri);

    expect(first, isNotNull);
    expect(await first!.readAsBytes(), _png);
    expect(second!.path, first.path);
    expect(adapter.requests, [uri.toString()]);
    expect(await cache.existingUrl(uri), isNotNull);
  });

  test('two widgets asking at once share one download', () async {
    final uri = Uri.parse('https://covers.example/slow.png');

    final files = await Future.wait([
      cache.resolveUrl(uri),
      cache.resolveUrl(uri),
      cache.resolveUrl(uri),
    ]);

    expect(files.map((file) => file?.path).toSet(), hasLength(1));
    expect(adapter.requests, hasLength(1));
  });

  test('a failed download is not written and answers null', () async {
    final failing = ArtworkCache(
      directory: directory.path,
      dio: Dio()..httpClientAdapter = _ImageAdapter(),
    );
    final uri = Uri.parse('https://covers.example/missing.png');

    expect(await failing.resolveUrl(uri), isNull);
    expect(await failing.existingUrl(uri), isNull);
  });

  test('warming fetches every URL so a later widget reads from disk', () async {
    final urls = [
      Uri.parse('https://covers.example/one.png'),
      Uri.parse('https://covers.example/two.png'),
    ];

    await cache.warmUrls(urls);

    expect(adapter.requests, unorderedEquals(urls.map((u) => u.toString())));
    for (final url in urls) {
      expect(await cache.existingUrl(url), isNotNull);
    }
    // A warmed entry is not fetched again by the widget that paints it.
    await cache.resolveUrl(urls.first);
    expect(adapter.requests, hasLength(2));
  });

  test('clear removes covers and URL images alike', () async {
    final cover = await cache.resolveUrl(Uri.parse('https://a/cover.png'));
    final url = await cache.resolveUrl(Uri.parse('https://a/avatar.png'));

    await cache.clear();

    expect(await cover!.exists(), isFalse);
    expect(await url!.exists(), isFalse);
    expect(await cache.totals(), (count: 0, bytes: 0));
  });
}
