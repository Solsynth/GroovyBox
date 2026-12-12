import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:groovy_box/library/plugins/marketplace.dart';
import 'package:groovy_box/library/plugins/plugin_host.dart';
import 'package:island_plugin_foundation/island_plugin_foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Answers every request from a canned body and records what was asked.
class _StubDio implements HttpClientAdapter {
  _StubDio(this.respond);

  final ResponseBody Function(RequestOptions options) respond;
  final List<RequestOptions> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return respond(options);
  }

  @override
  void close({bool force = false}) {}
}

class _FakePathProvider extends PathProviderPlatform
    with MockPlatformInterfaceMixin {
  _FakePathProvider(this.root);

  final Directory root;

  @override
  Future<String?> getApplicationSupportPath() async => root.path;

  @override
  Future<String?> getTemporaryPath() async => root.path;
}

/// A marketplace package: a ZIP of one plugin folder.
List<int> _package({
  required String id,
  String? wrapper,
  bool withManifest = true,
}) {
  final prefix = wrapper == null ? '' : '$wrapper/';
  final archive = Archive();
  if (withManifest) {
    archive.addFile(
      ArchiveFile.string(
        '${prefix}manifest.json',
        jsonEncode({
          'id': id,
          'name': 'Marketplace plugin',
          'version': '1.0.0',
          'entry': 'main.js',
          'permissions': ['networkInternet'],
          'providers': [
            {'id': 'example', 'name': 'Example'},
          ],
        }),
      ),
    );
  }
  archive.addFile(
    ArchiveFile.string(
      '${prefix}main.js',
      'function search(args) { return {ok: true, songs: []}; }',
    ),
  );
  return ZipEncoder().encode(archive);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('PluginMarketplace', () {
    test('lists children with the query the API expects', () async {
      final client = Dio()
        ..httpClientAdapter = _StubDio(
          (options) => ResponseBody.fromString(
            jsonEncode({
              'data': [
                {
                  'product': {
                    'id': 'p1',
                    'slug': 'kugou-mod',
                    'name': 'Kugou for GroovyBox',
                    'description': 'Kugou in the player.',
                    'kind': 'plugin',
                    'plugin_id': 'dev.groovybox.kugou',
                    'tags': ['music'],
                    'icon': {
                      'id': 'icon-file-1',
                      'name': 'icon.svg',
                      'mime_type': 'image/svg+xml',
                    },
                  },
                  'publisher': {'id': 'u1', 'name': 'sheep', 'nick': 'Sheep'},
                  'latest': {
                    'id': 'r1',
                    'version': '1.2.0',
                    'published_at': '2026-01-02T03:04:05Z',
                    'download_count': 42,
                    'artifacts': [
                      {
                        'id': 'a1',
                        'platform': 'any',
                        'architecture': 'any',
                        'file_name': 'kugou.zip',
                        'download_url': 'https://cdn.test/kugou.zip',
                        'sha256': 'abc',
                        'size': 2048,
                      },
                    ],
                  },
                },
              ],
              'total': 1,
              'limit': 20,
              'offset': 0,
            }),
            200,
            headers: {
              Headers.contentTypeHeader: [Headers.jsonContentType],
            },
          ),
        );
      final marketplace = PluginMarketplace(
        dio: client,
        baseUrl: 'https://dx.test',
      );

      final page = await marketplace.list();

      final request = client.httpClientAdapter as _StubDio;
      expect(request.requests.single.uri.path, '/api/marketplace/apps');
      expect(request.requests.single.uri.queryParameters, {
        'kind': 'plugin',
        'parent': kMarketplaceParentProductId,
        'limit': '20',
        'offset': '0',
      });
      expect(page.total, 1);
      expect(page.items.single.pluginId, 'dev.groovybox.kugou');
      expect(
        page.items.single.iconUrl,
        '$kMarketplaceFilesApiBaseUrl/drive/files/icon-file-1',
      );
      expect(page.items.single.iconIsSvg, isTrue);
      expect(page.items.single.publisher?.displayName, 'Sheep');
      expect(
        page.items.single.latest?.universalArtifact?.fileName,
        'kugou.zip',
      );
      expect(page.items.single.latest?.downloadCount, 42);
    });

    test('verifies the checksum when the release publishes one', () async {
      final bytes = _package(id: 'dev.groovybox.example');
      final digest = sha256.convert(bytes).toString();
      final client = Dio()
        ..httpClientAdapter = _StubDio(
          (_) => ResponseBody.fromBytes(bytes, 200),
        );
      final marketplace = PluginMarketplace(
        dio: client,
        baseUrl: 'https://dx.test',
      );
      final product = MarketplaceProduct(
        id: 'p1',
        latest: MarketplaceRelease(
          id: 'r1',
          artifacts: [
            MarketplaceArtifact(
              id: 'a1',
              platform: 'universal',
              downloadUrl: 'https://cdn.test/example.zip',
              sha256: digest,
            ),
          ],
        ),
      );

      expect(await marketplace.downloadPackage(product), bytes);

      final bad = MarketplaceProduct(
        id: 'p1',
        latest: MarketplaceRelease(
          id: 'r1',
          artifacts: [
            MarketplaceArtifact(
              id: 'a1',
              platform: 'universal',
              downloadUrl: 'https://cdn.test/example.zip',
              sha256: 'deadbeef',
            ),
          ],
        ),
      );
      expect(
        () => marketplace.downloadPackage(bad),
        throwsA(isA<MarketplaceChecksumException>()),
      );
    });
  });

  group('marketplace updates', () {
    MarketplaceProduct product({
      String version = '1.1.0',
      String fileName = 'dev.groovybox.example-1.1.0.zip',
      String pluginId = '',
    }) => MarketplaceProduct(
      id: 'p1',
      pluginId: pluginId,
      latest: MarketplaceRelease(
        id: 'r1',
        version: version,
        artifacts: [
          MarketplaceArtifact(id: 'a1', platform: 'any', fileName: fileName),
        ],
      ),
    );

    PluginInstance installed(String id, String version) => PluginInstance(
      manifest: PluginManifest(id: id, name: 'Plugin', version: version),
      directoryPath: '/tmp/$id',
    );

    test('matches an artifact named after the installed plugin', () {
      final copy = installed('dev.groovybox.example', '1.0.0');
      expect(installedPluginFor(product(), [copy]), same(copy));
      expect(marketplaceUpdateAvailable(product(), [copy]), isTrue);
    });

    test('matches a declared plugin id before the file name', () {
      final copy = installed('dev.groovybox.example', '1.0.0');
      expect(
        installedPluginFor(
          product(pluginId: 'dev.groovybox.example', fileName: 'renamed.zip'),
          [copy],
        ),
        same(copy),
      );
    });

    test('does not offer the installed version or a downgrade', () {
      final same = installed('dev.groovybox.example', '1.1.0');
      expect(marketplaceUpdateAvailable(product(), [same]), isFalse);
      final newer = installed('dev.groovybox.example', '2.0.0');
      expect(marketplaceUpdateAvailable(product(), [newer]), isFalse);
    });

    test('an unparseable version is treated as up to date', () {
      final copy = installed('dev.groovybox.example', 'local-build');
      expect(marketplaceUpdateAvailable(product(), [copy]), isFalse);
    });
  });

  group('installPackageZip', () {
    late Directory support;

    Future<PluginHost> boot() async {
      support = Directory.systemTemp.createTempSync('groovybox_support_');
      addTearDown(() => support.deleteSync(recursive: true));
      PathProviderPlatform.instance = _FakePathProvider(support);
      SharedPreferences.setMockInitialValues({});
      final host = PluginHost(dio: Dio());
      PluginHost.instance = host;
      await host.boot();
      addTearDown(() {
        host.controller.dispose();
        PluginHost.instance = null;
      });
      return host;
    }

    test('extracts a package with a root manifest and installs it', () async {
      final host = await boot();
      final installed = await installPackageZip(
        _package(id: 'dev.groovybox.market'),
        host,
      );

      expect(installed, isTrue);
      expect(host.knows('dev.groovybox.market'), isTrue);
      // Installing loads the new plugin in the same pass: no second trip to
      // the Reload row is needed before its providers exist.
      expect(host.installed.single.state, PluginState.active);
      expect(host.providers, hasLength(1));
      expect(
        Directory(p.join(support.path, 'plugins', 'dev.groovybox.market'))
            .existsSync(),
        isTrue,
      );
    });

    test('accepts a package wrapped in one folder', () async {
      final host = await boot();
      final installed = await installPackageZip(
        _package(id: 'dev.groovybox.wrapped', wrapper: 'wrapped'),
        host,
      );

      expect(installed, isTrue);
      expect(host.knows('dev.groovybox.wrapped'), isTrue);
    });

    test('refuses a package without a plugin manifest', () async {
      final host = await boot();
      final installed = await installPackageZip(
        _package(id: 'dev.groovybox.dlc', withManifest: false),
        host,
      );

      expect(installed, isFalse);
      expect(host.installed, isEmpty);
    });
  });
}
