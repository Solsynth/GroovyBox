import 'package:flutter_test/flutter_test.dart';
import 'package:groovy_box/library/netease_adapter.dart';
import 'package:groovy_box/library/plugins/plugin_adapter.dart';
import 'package:groovy_box/library/plugins/plugin_schema.dart';
import 'package:groovy_box/library/provider_options.dart';
import 'package:groovy_box/library/source.dart';
import 'package:groovy_box/library/sync_identity.dart';
import 'package:groovy_box/library/ytmusic_adapter.dart';

PluginProvider _parse(Map<String, Object?> provider) => providersFromManifest(
  pluginId: 'dev.example.music',
  version: '1.0.0',
  manifest: {
    'providers': [provider],
  },
).single;

void main() {
  test('a provider can declare a streaming catalog', () {
    final streaming = _parse({'id': 'kugou', 'streaming': true});
    final server = _parse({'id': 'server'});
    expect(streaming.streaming, isTrue);
    expect(server.streaming, isFalse);
  });

  test('the built-in streaming providers declare a streaming catalog', () {
    final providers = builtinPluginProviders();
    expect([
      for (final provider in providers)
        if (provider.streaming) provider.providerId,
    ], containsAll(['netease', 'youtube-music']));
  });

  test(
    'a plugin-shaped built-in connection keeps the built-in service key',
    () {
      const config = SourceConfig(
        id: 'plugin-1',
        kind: LibraryKind.plugin,
        baseUrl: 'dev.groovybox.netease',
        displayName: 'Netease',
        auth: {'providerId': 'netease'},
        streaming: true,
      );
      expect(syncIdOfConfig(config), 'netease');
    },
  );

  test('a streaming plugin keeps its provider key across restarts', () {
    const config = SourceConfig(
      id: 'plugin-2',
      kind: LibraryKind.plugin,
      baseUrl: 'dev.example.music',
      displayName: 'Music',
      auth: {'providerId': 'music'},
      streaming: true,
    );
    expect(syncIdOfConfig(config), 'plugin:dev.example.music/music');

    final restored = SourceConfig.fromJson(config.toJson())!;
    expect(restored.streaming, isTrue);
    expect(syncIdOfConfig(restored), 'plugin:dev.example.music/music');
  });

  test('a provider without an auth block keeps the old requiresAuth rule', () {
    final closed = _parse({'id': 'closed', 'requiresAuth': true});
    expect(closed.auth.type, ProviderAuthType.credentials);
    expect(closed.auth.fields.map((field) => field.key), [
      'username',
      'password',
    ]);

    final open = _parse({'id': 'open'});
    expect(open.auth.type, ProviderAuthType.none);
    expect(open.auth.fields, isEmpty);
  });

  test('a token declaration becomes one secret field', () {
    final provider = _parse({
      'id': 'token',
      'auth': {'type': 'token', 'label': 'API token', 'hint': 'Paste it'},
    });
    expect(provider.auth.type, ProviderAuthType.token);
    expect(provider.auth.fields.single.key, 'token');
    expect(provider.auth.fields.single.displayLabel, 'API token');
    expect(provider.auth.fields.single.secret, isTrue);
    expect(provider.auth.fields.single.required, isTrue);
  });

  test('a webview declaration carries the page and cookie names', () {
    final provider = _parse({
      'id': 'web',
      'auth': {
        'type': 'webview',
        'url': 'https://music.example.com/login',
        'requiredCookies': ['MUSIC_U'],
        'cookieName': 'MUSIC_U',
        'note': 'Sign in to Music',
      },
    });
    expect(provider.auth.type, ProviderAuthType.webView);
    expect(provider.auth.webUrl, 'https://music.example.com/login');
    expect(provider.auth.targetHost, 'music.example.com');
    expect(provider.auth.requiredCookies, ['MUSIC_U']);
    expect(provider.auth.cookieName, 'MUSIC_U');
    expect(provider.auth.displayNote, 'Sign in to Music');
  });

  test('a webview without a URL falls back to a cookie field', () {
    final provider = _parse({
      'id': 'broken-web',
      'auth': {'type': 'webview'},
    });
    expect(provider.auth.type, ProviderAuthType.cookie);
    expect(provider.auth.fields.single.key, 'cookie');
  });

  test('the two migrated providers are plugin options, not built-in ones', () {
    final options = setupOptions(builtinPluginProviders());
    expect(
      options.whereType<BuiltInOption>().map((option) => option.kind),
      isNot(contains(LibraryKind.netease)),
    );
    expect(
      options.whereType<BuiltInOption>().map((option) => option.kind),
      isNot(contains(LibraryKind.youtubeMusic)),
    );
    final plugins = options.whereType<PluginOption>().map(
      (option) => option.provider.builtinKind,
    );
    expect(plugins, contains('netease'));
    expect(plugins, contains('youtubeMusic'));
  });

  test('a migrated provider resolves through its built-in adapter', () {
    final netease = builtinPluginProviders().firstWhere(
      (provider) => provider.builtinKind == 'netease',
    );
    final source = PluginAdapter(netease).sourceFor(
      const SourceConfig(
        id: 'plugin-1',
        kind: LibraryKind.plugin,
        baseUrl: 'dev.groovybox.netease',
        displayName: 'NetEase',
        auth: {
          'providerId': 'netease',
          'bridge': 'https://bridge.example.com',
          'cookie': 'c1',
        },
      ),
    );
    expect(source, isA<NeteaseSource>());
    // The bridge is the address the built-in code needs; the stored config's
    // baseUrl is the plugin id and must not be handed over as a URL.
    expect(source.config.baseUrl, 'https://bridge.example.com');
    expect(source.id, 'plugin-1');

    final youtube = builtinPluginProviders().firstWhere(
      (provider) => provider.builtinKind == 'youtubeMusic',
    );
    final ytSource = PluginAdapter(youtube).sourceFor(
      const SourceConfig(
        id: 'plugin-2',
        kind: LibraryKind.plugin,
        baseUrl: 'dev.groovybox.youtube-music',
        displayName: 'YouTube Music',
        auth: {'providerId': 'youtube-music', 'apiRoot': kYoutubeMusicApiRoot},
      ),
    );
    expect(ytSource, isA<YoutubeMusicSource>());
    expect(ytSource.kind, LibraryKind.youtubeMusic);

    // The resolver a page actually reaches is the same one: a stored plugin
    // NetEase config must not be mistaken for a JS plugin.
    final fromStore = librarySourceFromConfig(
      const SourceConfig(
        id: 'plugin-3',
        kind: LibraryKind.plugin,
        baseUrl: 'dev.groovybox.netease',
        displayName: 'NetEase',
        auth: {'providerId': 'netease', 'bridge': 'https://bridge.example.com'},
      ),
    );
    expect(fromStore, isA<NeteaseSource>());
  });

  test('a QR declaration names the two plugin functions', () {
    final provider = _parse({
      'id': 'qr',
      'auth': {'type': 'qr', 'prepare': 'loginCode', 'poll': 'loginState'},
    });
    expect(provider.auth.type, ProviderAuthType.qr);
    expect(provider.auth.qrPrepareFunction, 'loginCode');
    expect(provider.auth.qrPollFunction, 'loginState');
    expect(provider.auth.displayPrompt, isNotEmpty);
  });

  test('an installed plugin shadows the declaration of the same provider', () {
    const installed = PluginProvider(
      pluginId: 'dev.groovybox.netease',
      providerId: 'netease',
      name: 'NetEase Cloud Music',
      version: '1.0.0',
      streaming: true,
    );

    final merged = pluginProvidersWithBuiltins([installed]);
    final netease = merged.where(
      (provider) => provider.providerId == 'netease',
    );
    expect(netease, hasLength(1));
    expect(netease.single, same(installed));
    expect(netease.single.builtinKind, isNull);

    // A plugin for another service does not remove the declarations that are
    // still the only implementation on a device without their plugin.
    final other = pluginProvidersWithBuiltins([
      const PluginProvider(
        pluginId: 'dev.example.music',
        providerId: 'music',
        name: 'Music',
        version: '1.0.0',
      ),
    ]);
    expect(
      other.where((provider) => provider.providerId == 'netease'),
      hasLength(1),
    );
  });
}
