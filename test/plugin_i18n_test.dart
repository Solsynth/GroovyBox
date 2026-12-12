import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:groovy_box/core/app.dart';
import 'package:groovy_box/library/models.dart';
import 'package:groovy_box/library/plugins/plugin_host.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _StubDio implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) async => ResponseBody.fromString('{}', 200);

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

Directory _pluginFolder({
  required String id,
  required String name,
  required String source,
  Map<String, String> files = const {},
}) {
  final dir = Directory.systemTemp.createTempSync('groovybox_i18n_');
  addTearDown(() => dir.deleteSync(recursive: true));
  File(p.join(dir.path, 'manifest.json')).writeAsStringSync(
    jsonEncode({
      'id': id,
      'name': name,
      'version': '1.0.0',
      'entry': 'main.js',
      'permissions': ['networkInternet'],
      'providers': [
        {
          'id': 'example',
          'name': 'provider.name',
          'functions': ['probe'],
          'auth': {
            'type': 'token',
            'label': 'auth.token.label',
            'hint': 'auth.token.hint',
          },
        },
      ],
    }),
  );
  File(p.join(dir.path, 'main.js')).writeAsStringSync(source);
  for (final entry in files.entries) {
    final file = File(p.join(dir.path, entry.key));
    file.parent.createSync(recursive: true);
    file.writeAsStringSync(entry.value);
  }
  return dir;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory support;

  Future<PluginHost> boot() async {
    support = Directory.systemTemp.createTempSync('groovybox_support_');
    addTearDown(() => support.deleteSync(recursive: true));
    PathProviderPlatform.instance = _FakePathProvider(support);
    SharedPreferences.setMockInitialValues({});
    final host = PluginHost(dio: Dio()..httpClientAdapter = _StubDio());
    PluginHost.instance = host;
    await host.boot();
    addTearDown(() {
      host.controller.dispose();
      PluginHost.instance = null;
    });
    return host;
  }

  setUp(() => currentAppLocaleTag = 'en-US');
  tearDown(() => currentAppLocaleTag = 'en-US');

  test('manifest strings and JS resolve against the plugin table', () async {
    final host = await boot();
    final folder = _pluginFolder(
      id: 'dev.example.locale',
      name: 'plugin.name',
      files: {
        'i18n/en-US.json': jsonEncode({
          'plugin': {'name': 'English plugin'},
          'provider': {'name': 'English provider'},
          'auth': {
            'token': {'label': 'Token', 'hint': 'Paste it'},
          },
          'greeting': 'Hello',
          'fallback': {'only': 'English fallback'},
        }),
        'i18n/zh-CN.json': jsonEncode({
          'plugin': {'name': '中文插件'},
          'provider': {'name': '中文提供方'},
          'auth': {
            'token': {'label': '令牌', 'hint': '粘贴令牌'},
          },
          'greeting': '你好',
        }),
      },
      source: '''
function probe(args) {
  return {
    ok: true,
    tag: __groovybox_locale__.tag,
    language: __groovybox_locale__.language,
    greeting: __groovybox_i18n__['greeting'],
    fallback: __groovybox_i18n__['fallback.only'],
  };
}
''',
    );
    expect(await host.installFromFolder(folder.path), isTrue);

    final provider = host.providers.single;
    final plugin = host.installed.single;
    expect(provider.displayName, 'English provider');
    expect(provider.auth.fields.single.displayLabel, 'Token');
    expect(host.displayNameOf(plugin), 'English plugin');

    currentAppLocaleTag = 'zh-CN';
    expect(provider.displayName, '中文提供方');
    expect(provider.auth.fields.single.displayLabel, '令牌');
    expect(host.displayNameOf(plugin), '中文插件');

    final answer = await host.call(
      pluginId: 'dev.example.locale',
      providerId: 'example',
      fn: 'probe',
    );
    expect(answer['tag'], 'zh-CN');
    expect(answer['language'], 'zh');
    expect(answer['greeting'], '你好');
    // A key the locale file omits still reads in the fallback language.
    expect(answer['fallback'], 'English fallback');
  });

  test('the prebuilt plugins answer in the app language', () async {
    final host = await boot();
    final folder = p.join(Directory.current.path, 'plugins', 'kugou');
    expect(await host.installFromFolder(folder), isTrue);

    final provider = host.providers.single;
    expect(provider.displayName, 'Kugou Music');

    currentAppLocaleTag = 'zh-CN';
    expect(provider.displayName, '酷狗音乐');
    await expectLater(
      host.call(
        pluginId: 'dev.groovybox.kugou',
        providerId: 'kugou',
        fn: 'streamUri',
        args: {
          'song': {'id': ''},
        },
      ),
      throwsA(
        isA<LibraryException>().having(
          (error) => error.message,
          'message',
          '这首酷狗歌曲没有可用的哈希。',
        ),
      ),
    );
  });
}
