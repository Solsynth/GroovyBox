import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:groovy_box/core/app.dart';
import 'package:groovy_box/core/theme.dart';
import 'package:groovy_box/library/plugins/plugin_host.dart';
import 'package:groovy_box/library/providers.dart';
import 'package:groovy_box/library/source.dart';
import 'package:groovy_box/library/store.dart';
import 'package:groovy_box/player/player.dart';
import 'package:groovy_box/screens/plugins_section.dart';
import 'package:groovy_box/screens/setup.dart';
import 'package:groovy_box/widgets/library_icon.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakePathProvider extends PathProviderPlatform
    with MockPlatformInterfaceMixin {
  _FakePathProvider(this.root);

  final Directory root;

  @override
  Future<String?> getApplicationSupportPath() async => root.path;
}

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

const _kQrDataUrl =
    'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==';

ResponseBody _json(Object body) => ResponseBody.fromString(
  jsonEncode(body),
  200,
  headers: {
    Headers.contentTypeHeader: [Headers.jsonContentType],
  },
);

class _IdlePlayback extends Playback {
  @override
  PlaybackState build() => const PlaybackState();
}

/// Boots a host over a temp support directory and installs the Kugou plugin
/// from this repo's own `plugins/` folder, the way the folder picker does.
Future<PluginHost> _bootWithKugou() async {
  SharedPreferences.setMockInitialValues({});
  PathProviderPlatform.instance = _FakePathProvider(
    Directory.systemTemp.createTempSync('groovybox_plugin_ui_'),
  );
  final host = PluginHost();
  PluginHost.instance = host;
  await host.boot();
  final installed = await host.installFromFolder(
    p.join(Directory.current.path, 'plugins', 'kugou'),
  );
  expect(installed, isTrue);
  addTearDown(() {
    host.controller.dispose();
    PluginHost.instance = null;
  });
  return host;
}

/// Boots a host that fronts the NetEase plugin with a stand-in QR bridge.
Future<PluginHost> _bootWithNetease(_StubDio dio) async {
  SharedPreferences.setMockInitialValues({});
  PathProviderPlatform.instance = _FakePathProvider(
    Directory.systemTemp.createTempSync('groovybox_plugin_qr_'),
  );
  final host = PluginHost(dio: Dio()..httpClientAdapter = dio);
  PluginHost.instance = host;
  await host.boot();
  final installed = await host.installFromFolder(
    p.join(Directory.current.path, 'plugins', 'netease'),
  );
  expect(installed, isTrue);
  addTearDown(() {
    host.controller.dispose();
    PluginHost.instance = null;
  });
  return host;
}

Future<Widget> _setupScreen() async {
  final prefs = await SharedPreferences.getInstance();
  return ProviderScope(
    overrides: [
      sharedPreferencesProvider.overrideWithValue(prefs),
      librarySourcesProvider.overrideWithValue(const []),
      playbackProvider.overrideWith(_IdlePlayback.new),
    ],
    child: MaterialApp(
      theme: createAppThemeSet().light,
      home: const SetupScreen(),
    ),
  );
}

void main() {
  testWidgets('the plugins section explains what an empty list means', (
    tester,
  ) async {
    // A platform without a plugin runtime says so; a platform with one points
    // at the folder picker. Either way the page never offers a dead control.
    PluginHost.instance = null;
    tester.view.physicalSize = const Size(700, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: createAppThemeSet().light,
          home: const Scaffold(
            body: SingleChildScrollView(child: PluginsSection()),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Plugins'), findsWidgets);
    if (pluginRuntimeSupported) {
      expect(
        find.text('Install from folder…'),
        pluginFolderInstallSupported ? findsOneWidget : findsNothing,
      );
      expect(find.text('Install from ZIP…'), findsOneWidget);
      expect(find.text('Reload'), findsOneWidget);
    } else {
      expect(find.textContaining('This build cannot run them'), findsOneWidget);
      expect(find.text('Install from folder…'), findsNothing);
      expect(find.text('Install from ZIP…'), findsNothing);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('an installed plugin row draws its mark, not its folder', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final host = (await tester.runAsync(_bootWithKugou))!;
    final plugin = host.installed.single;

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: createAppThemeSet().light,
          home: const Scaffold(
            body: SingleChildScrollView(child: PluginsSection()),
          ),
        ),
      ),
    );
    await tester.pump();

    final mark = tester.widget<LibraryIcon>(find.byType(LibraryIcon));
    expect(mark.svg, isNotNull);
    expect(mark.svg, contains('<svg'));
    expect(find.textContaining(plugin.directoryPath), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a plugin installed while the section is open appears at once', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    SharedPreferences.setMockInitialValues({});
    PathProviderPlatform.instance = _FakePathProvider(
      Directory.systemTemp.createTempSync('groovybox_plugin_live_'),
    );
    final host = PluginHost();
    PluginHost.instance = host;
    await tester.runAsync(host.boot);
    addTearDown(() {
      host.controller.dispose();
      PluginHost.instance = null;
    });

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: createAppThemeSet().light,
          home: const Scaffold(
            body: SingleChildScrollView(child: PluginsSection()),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.byType(LibraryIcon), findsNothing);

    // The install itself is real file copying and a JS sandbox, so it runs
    // outside the widget test's fake clock — and the section is already
    // mounted, the way it is when the marketplace sheet sits over Settings.
    final installed = await tester.runAsync(
      () => host.installFromFolder(
        p.join(Directory.current.path, 'plugins', 'kugou'),
      ),
    );
    expect(installed, isTrue);
    await tester.pump();

    expect(find.byType(LibraryIcon), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('an installed plugin appears in the picker and connects', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    // Installing copies files and loads a JS sandbox: real I/O and a real
    // engine, so it has to run outside the widget test's fake clock.
    final host = (await tester.runAsync(_bootWithKugou))!;

    await tester.pumpWidget(await _setupScreen());
    await tester.pump();
    await tester.pump();

    // The plugin's own library name, beside the built-ins.
    await tester.tap(find.byType(DropdownButtonFormField<SetupOption>));
    await tester.pumpAndSettle();
    expect(find.text('Kugou Music'), findsWidgets);
    await tester.tap(find.text('Kugou Music').last);
    await tester.pumpAndSettle();

    // No address, no username, no password: the provider declares none, so the
    // one-line note stands where the form fields would be.
    expect(find.byType(TextFormField), findsNothing);
    expect(find.text('setupPluginNote'.tr()), findsOneWidget);

    await tester.tap(find.text('setupConnect'.tr()));
    // The store write goes through a platform channel, which only resolves
    // outside the fake clock — the same reason the NetEase login test waits.
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pumpAndSettle();

    final container = ProviderScope.containerOf(
      tester.element(find.byType(SetupScreen)),
    );
    final stored = container.read(sourceStoreProvider);
    expect(stored, hasLength(1));
    expect(stored.single.kind, LibraryKind.plugin);
    // The manifest id is the config's address; the provider is what makes the
    // connection addressable inside the plugin.
    expect(stored.single.baseUrl, 'dev.groovybox.kugou');
    expect(stored.single.auth, {'providerId': 'kugou'});
    expect(stored.single.displayName, 'Kugou Music');
    expect(host.providers.single.providerId, 'kugou');
  });

  testWidgets('a scanned plugin sign-in keeps the session it collected', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final dio = _StubDio((options) {
      switch (options.uri.path) {
        case '/login/qr/key':
          return _json({
            'code': 200,
            'data': {'unikey': 'key-1'},
          });
        case '/login/qr/create':
          return _json({
            'code': 200,
            'data': {'qrimg': _kQrDataUrl},
          });
        case '/login/qr/check':
          return _json({
            'code': 803,
            'message': '授权登陆成功',
            'cookie': 'MUSIC_U=session-1; __csrf=csrf-1',
          });
      }
      return _json({'code': 200});
    });

    // Installing copies files and loads a JS sandbox: real I/O and a real
    // engine, so it has to run outside the widget test's fake clock.
    await tester.runAsync(() => _bootWithNetease(dio));

    await tester.pumpWidget(await _setupScreen());
    await tester.pump();
    await tester.pump();

    await tester.tap(find.byType(DropdownButtonFormField<SetupOption>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('NetEase Cloud Music').last);
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextFormField), 'https://bridge.test');
    await tester.tap(find.text('setupStartLogin'.tr()));
    // The plugin mints the key and renders the code through two round trips.
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 1000)),
    );
    // The engine's answers arrive outside the fake clock, so each completed
    // round trip needs a frame to be read by the page.
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 20));
    }

    // The poll waits two seconds, then asks the bridge for the scan state.
    await tester.pump(const Duration(seconds: 2));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pumpAndSettle();

    final container = ProviderScope.containerOf(
      tester.element(find.byType(SetupScreen)),
    );
    final stored = container.read(sourceStoreProvider);
    expect(stored, hasLength(1));
    expect(stored.single.kind, LibraryKind.plugin);
    expect(stored.single.baseUrl, 'dev.groovybox.netease');
    // The 803 answer's cookie reaches the stored config, and the address the
    // user typed is kept under the manifest's own key for later reads.
    expect(stored.single.auth['cookie'], 'MUSIC_U=session-1; __csrf=csrf-1');
    expect(stored.single.auth['bridge'], 'https://bridge.test');
    expect(
      dio.requests.map((request) => request.uri.path),
      contains('/login/qr/check'),
    );
  });
}
