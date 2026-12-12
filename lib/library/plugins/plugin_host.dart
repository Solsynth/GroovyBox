import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:island_plugin_foundation/island_plugin_foundation.dart';
import 'package:path/path.dart' as p;

import '../../core/locale.dart';
import '../http.dart';
import '../http_cache.dart';
import '../models.dart';
import '../source.dart';
import 'plugin_api.dart';
import 'plugin_i18n.dart';
import 'plugin_schema.dart';

/// Whether this build can execute plugin JS at all.
///
/// The runtime is QuickJS on Android, Windows and Linux and JavaScriptCore on
/// iOS and macOS. On web the dependency's stub makes every call a silent
/// no-op, so a web build says plugins are unavailable instead of offering a
/// folder picker that installs something unable to run.
bool get pluginRuntimeSupported =>
    !kIsWeb &&
    (Platform.isAndroid ||
        Platform.isIOS ||
        Platform.isMacOS ||
        Platform.isWindows ||
        Platform.isLinux);

/// Whether the folder picker hands back a path the installer can copy from.
///
/// Android's SAF gives a tree URI that `dart:io` cannot write through, and iOS
/// has no folder picker at all: both install from a ZIP instead. The desktop
/// platforms expose a real path, so the folder route is offered there only.
bool get pluginFolderInstallSupported =>
    !kIsWeb && (Platform.isMacOS || Platform.isWindows || Platform.isLinux);

/// Owns the JS plugin runtime and drives its call contract.
///
/// Process-wide because the foundation's `PluginManager` and `JsBridge` are:
/// two hosts would load the same plugin folder twice into two sandboxes.
/// `PluginHost.instance` is null until [boot] has run, which is what lets
/// `librarySourceFromConfig` answer a plugin-backed config with a source that
/// reports itself missing instead of throwing at resolve time.
///
/// A plugin function never performs I/O. It answers either its result
/// (`{ok: true, ...}` / `{ok: false, error}`) or a request for the host to
/// make (`{http: {method, url, headers?, body?}}`); [call] performs it, hands
/// the answer back as `args.__response`, and calls the same function again.
/// That keeps every network step in Dart, where the timeout policy lives, and
/// keeps the JS side synchronous — which is all a sandbox can be.
class PluginHost extends ChangeNotifier {
  PluginHost({PluginController? controller, Dio? dio})
    : controller = controller ?? PluginController.instance,
      dio = dio ?? Dio();

  /// The host the app boots in `main`, or null when no runtime exists (a
  /// platform without one, or a test that has not built one).
  static PluginHost? instance;

  /// The foundation façade: discovery, lifecycle, sandbox APIs.
  final PluginController controller;

  /// The only HTTP a plugin gets.
  @visibleForTesting
  final Dio dio;

  /// The device's response cache, when it has one. Null in tests and on a
  /// platform without a database: a plugin read then always hits the network.
  ResponseCache? cache;

  /// The scope a plugin provider's answers are cached under: its plugin and
  /// provider ids, never its baseUrl — a manifest id is not an address.
  static String cacheScopeFor(String pluginId, String providerId) =>
      'plugin:$pluginId/$providerId';

  /// The Library Sync identity of a streaming plugin provider.
  ///
  /// One key per provider, not per connection: every account of a streaming
  /// provider writes the same mirror.
  static String syncSourceIdFor(String pluginId, String providerId) =>
      'plugin:$pluginId/$providerId';

  /// Providers discovered so far, in manifest order.
  List<PluginProvider> _providers = const [];

  /// Each installed plugin's own translation tables, read at discovery.
  final Map<String, PluginTranslations> _translations = {};

  /// The raw manifest name and description of each plugin, before the
  /// plugin's translation table is applied.
  final Map<String, String> _manifestNames = {};
  final Map<String, String> _manifestDescriptions = {};

  /// One lock per plugin: a call sets the plugin's own globals before it
  /// invokes a function, so two providers of one plugin must not interleave
  /// across an awaited request.
  final Map<String, Future<void>> _locks = {};

  bool get supported => pluginRuntimeSupported;

  /// Every provider an installed plugin contributes.
  List<PluginProvider> get providers => _providers;

  /// Every discovered plugin, loaded or not, for the settings rows.
  List<PluginInstance> get installed => controller.pluginList;

  /// A plugin's own name in the locale the app is rendering now.
  String displayNameOf(PluginInstance plugin) {
    final raw = _manifestNames[plugin.manifest.id];
    if (raw == null) return plugin.manifest.name;
    final translations = _translations[plugin.manifest.id];
    if (translations == null || translations.isEmpty) return raw;
    return translations.resolve(raw);
  }

  /// A plugin's own description in the current locale, or empty.
  String descriptionOf(PluginInstance plugin) {
    final raw = _manifestDescriptions[plugin.manifest.id];
    if (raw == null) return '';
    final translations = _translations[plugin.manifest.id];
    if (translations == null || translations.isEmpty) return raw;
    return translations.resolve(raw);
  }

  /// Whether the plugin a stored config names is installed.
  bool knows(String pluginId) => controller.plugins.containsKey(pluginId);

  /// Where installed plugins live on disk (`{appSupport}/plugins`).
  Future<String> pluginsDirectoryPath() =>
      controller.resolvePluginsDirectoryPath();

  // ---- lifecycle ------------------------------------------------------------

  /// Registers the host API and loads every installed plugin.
  ///
  /// Never throws: a bad plugin, or a platform the runtime cannot start on,
  /// must not take the app's startup down. The foundation quarantines a plugin
  /// whose load crashed, and this leaves the registry empty rather than
  /// propagating.
  Future<void> boot() async {
    if (!supported) {
      _providers = const [];
      return;
    }
    try {
      controller.registerApi('groovybox', GroovyBoxPluginApi());
      await controller.initialize();
      await controller.loadAllAtStartup();
    } catch (error) {
      debugPrint('[Plugin] Boot failed: $error');
    }
    await _refresh();
    notifyListeners();
  }

  Future<void> reload() async {
    if (!supported) return;
    try {
      await controller.reload();
    } catch (error) {
      debugPrint('[Plugin] Reload failed: $error');
    }
    await _refresh();
    notifyListeners();
  }

  /// Installs a plugin by copying [path] into the app's plugins directory.
  ///
  /// Returns false when the folder has no `manifest.json` or the copy failed;
  /// the caller renders that as a failure, not as an exception.
  Future<bool> installFromFolder(String path) async {
    if (!supported) return false;
    // A folder picker hands back a `file:` URI, but the foundation copies with
    // dart:io and needs the path behind it.
    final folder = _installPathFrom(path);
    if (!Directory(folder).existsSync()) {
      debugPrint('[Plugin] Install failed: folder does not exist: $folder');
      return false;
    }
    if (!File(p.join(folder, 'manifest.json')).existsSync()) {
      debugPrint('[Plugin] Install failed: no manifest.json in $folder');
      return false;
    }
    bool installed = false;
    try {
      installed = await controller.installFromFolder(folder);
      if (installed) await controller.loadAll();
    } catch (error) {
      debugPrint('[Plugin] Install failed: $error');
      installed = false;
    }
    await _refresh();
    notifyListeners();
    return installed;
  }

  /// The filesystem path behind a picker's `file:` URI, or [path] unchanged.
  static String _installPathFrom(String path) {
    final uri = Uri.tryParse(path);
    if (uri == null || !uri.isScheme('file')) return path;
    try {
      return uri.toFilePath();
    } on UnsupportedError {
      return path;
    }
  }

  Future<void> uninstall(String pluginId) async {
    if (!supported) return;
    try {
      await controller.uninstallPlugin(pluginId);
    } catch (error) {
      debugPrint('[Plugin] Uninstall failed: $error');
    }
    await _refresh();
    notifyListeners();
  }

  // ---- contract -------------------------------------------------------------

  /// Turns credentials into a stored config for [provider].
  ///
  /// A provider that declares `connect` gets the three values and answers with
  /// the login state to keep (`auth`); one that does not is connected straight
  /// away, because it has nothing to sign in to. Either way the stored config
  /// names the plugin as its address and the provider in `auth`, which is what
  /// [PluginSource] needs to find both again after a restart.
  Future<SourceConfig> connect(
    PluginProvider provider, {
    required String baseUrl,
    required String username,
    required String password,
  }) => connectWith(
    provider,
    baseUrl: baseUrl,
    values: {'username': username, 'password': password},
  );

  /// Connects [provider] from an arbitrary set of declared fields.
  ///
  /// A provider that declares `connect` gets the values as its arguments and
  /// answers with the auth map to keep — this is where a service exchanges a
  /// typed token for its own session. A provider without `connect` has nothing
  /// to prove, so the non-empty values are stored as they were typed and reach
  /// every later call as `__groovybox_auth__`. `authType` is passed to a
  /// declared `connect` so it can tell a WebView cookie from a pasted one, but
  /// is never stored.
  Future<SourceConfig> connectWith(
    PluginProvider provider, {
    required Map<String, String> values,
    String baseUrl = '',
  }) async {
    final auth = <String, String>{};
    var displayName = provider.displayName;
    if (provider.declares('connect')) {
      final answer = await call(
        pluginId: provider.pluginId,
        providerId: provider.providerId,
        fn: 'connect',
        args: {
          ...values,
          'authType': provider.auth.type.name,
          if (baseUrl.isNotEmpty) 'baseUrl': baseUrl,
        },
        baseUrl: baseUrl,
      );
      final returnedName = answer['name'];
      if (returnedName is String && returnedName.trim().isNotEmpty) {
        displayName = returnedName.trim();
      }
      final returned = answer['auth'];
      if (returned is Map) {
        for (final entry in returned.entries) {
          final value = entry.value;
          if (value == null) continue;
          auth['${entry.key}'] = '$value';
        }
      }
    } else {
      for (final entry in values.entries) {
        if (entry.key == 'authType' || entry.value.isEmpty) continue;
        auth[entry.key] = entry.value;
      }
    }
    return SourceConfig(
      id: newSourceId(LibraryKind.plugin),
      kind: LibraryKind.plugin,
      // The manifest id, not an address: it is how the host finds the plugin
      // again from a config that outlived this run.
      baseUrl: provider.pluginId,
      displayName: displayName,
      auth: {...auth, 'providerId': provider.providerId},
      streaming: provider.streaming,
    );
  }

  /// Calls [fn] on one provider's plugin and drives its request loop.
  ///
  /// [auth] and [baseUrl] are the stored credentials of the connection being
  /// served; they are published as the globals `__groovybox_auth__` and
  /// `__groovybox_config__` before every invocation, so a plugin reads its own
  /// login state synchronously without a credential API.
  ///
  /// Throws [LibraryException] when the plugin is not installed, when the
  /// function is not implemented, when the answer says `{ok: false}`, and when
  /// the loop runs past [maxRoundTrips].
  Future<Map<String, dynamic>> call({
    required String pluginId,
    required String providerId,
    required String fn,
    Map<String, dynamic> args = const {},
    Map<String, String> auth = const {},
    Map<String, String> options = const {},
    String baseUrl = '',
    int maxRoundTrips = 8,
    CachePolicy cachePolicy = CachePolicy.medium,
  }) => _serialized(pluginId, () async {
    final runtime = await _runtimeFor(pluginId);
    final exists = runtime.eval('typeof $fn === "function"');
    if (exists != true) {
      throw LibraryException(
        'The plugin does not implement $fn.',
        messageKey: 'libraryPluginFailed',
      );
    }

    runtime.setGlobal('__groovybox_auth__', auth);
    runtime.setGlobal('__groovybox_config__', {
      'baseUrl': baseUrl,
      'options': options,
    });
    // The two globals a plugin uses to speak the user's language: the locale
    // it is answering for, and its own `i18n/<locale>.json` table merged over
    // the app's fallback language.
    final localeTag = currentAppLocaleTag;
    final localeParts = localeTag.split(RegExp('[-_]'));
    runtime.setGlobal('__groovybox_locale__', {
      'tag': localeTag,
      'language': localeParts.first,
      'country': localeParts.length > 1 ? localeParts[1] : '',
    });
    runtime.setGlobal(
      '__groovybox_i18n__',
      (_translations[pluginId] ?? const PluginTranslations.empty()).forLocale(
        localeTag,
      ),
    );

    var payload = <String, dynamic>{...args};
    var roundTrips = 0;
    while (true) {
      final answer = _invoke(runtime, fn, payload);
      final request = answer['http'];
      if (request is! Map) {
        if (answer['ok'] == false) {
          throw LibraryException(
            answer['error']?.toString() ?? 'The plugin failed.',
            messageKey: 'libraryPluginFailed',
          );
        }
        return answer;
      }
      if (roundTrips >= maxRoundTrips) {
        throw const LibraryException(
          'The plugin made too many requests.',
          messageKey: 'libraryPluginTooManyRequests',
        );
      }
      roundTrips++;
      payload = {
        ...payload,
        '__response': await _perform(
          request,
          scope: cacheScopeFor(pluginId, providerId),
          policy: cachePolicy,
        ),
      };
    }
  });

  /// Runs [body] after every earlier call on the same plugin has finished, so
  /// the `__groovybox_auth__` global one call sets cannot be read by another
  /// provider's function that resumed in between.
  Future<Map<String, dynamic>> _serialized(
    String pluginId,
    Future<Map<String, dynamic>> Function() body,
  ) async {
    final previous = _locks[pluginId] ?? Future<void>.value();
    final completer = Completer<void>();
    _locks[pluginId] = completer.future;
    await previous;
    try {
      return await body();
    } finally {
      completer.complete();
      if (identical(_locks[pluginId], completer.future)) {
        _locks.remove(pluginId);
      }
    }
  }

  /// The loaded runtime of [pluginId], loading it first when it is only
  /// discovered. A disabled, crashed or uninstalled plugin is a missing one.
  Future<JsRuntime> _runtimeFor(String pluginId) async {
    var instance = controller.plugins[pluginId];
    if (instance == null) {
      throw const LibraryException(
        'This plugin is not installed.',
        messageKey: 'libraryPluginMissing',
      );
    }
    if (instance.state != PluginState.active) {
      if (instance.state == PluginState.discovered) {
        await controller.loadPlugin(pluginId);
        instance = controller.plugins[pluginId];
      }
      final runtime = instance?.runtime;
      if (instance == null ||
          instance.state != PluginState.active ||
          runtime == null) {
        throw const LibraryException(
          'The plugin is not running.',
          messageKey: 'libraryPluginCrashed',
        );
      }
      return runtime;
    }
    final runtime = instance.runtime;
    if (runtime == null) {
      throw const LibraryException(
        'The plugin is not running.',
        messageKey: 'libraryPluginCrashed',
      );
    }
    return runtime;
  }

  /// One synchronous JS call, read back as JSON.
  ///
  /// The answer is wrapped in an array so it survives the boundary as JSON
  /// text whatever it is: the engine wrapper hands a bare object back as
  /// `[object Object]` on JavaScriptCore, and a bare string back as itself.
  /// `[value]` parses unambiguously, and `[null]` is a function that returned
  /// nothing at all.
  Map<String, dynamic> _invoke(
    JsRuntime runtime,
    String fn,
    Map<String, dynamic> payload,
  ) {
    final raw = runtime.eval('JSON.stringify([($fn)(${jsonEncode(payload)})])');
    // The engine wrapper parses JSON-shaped text on its own, so the answer
    // arrives as a list here and as a string on an engine that does not.
    Object? decoded = raw;
    if (raw is String) {
      try {
        decoded = jsonDecode(raw);
      } on FormatException {
        throw const LibraryException(
          'The plugin failed.',
          messageKey: 'libraryPluginCrashed',
        );
      }
    }
    final answer = decoded is List && decoded.isNotEmpty ? decoded.first : null;
    if (answer is Map<String, dynamic>) return answer;
    if (answer is Map) {
      return answer.map((key, value) => MapEntry('$key', value));
    }
    throw const LibraryException(
      'The plugin failed.',
      messageKey: 'libraryPluginCrashed',
    );
  }

  /// Performs one request a plugin asked for, and describes the answer in the
  /// shape the plugin reads back: status, headers and a plain-text body.
  ///
  /// The body is never parsed here: Kuwo answers with a JavaScript object
  /// literal, and it is the plugin's own sandbox that decides how to read it.
  Future<Map<String, dynamic>> _perform(
    Map<dynamic, dynamic> request, {
    required String scope,
    required CachePolicy policy,
  }) async {
    final url = request['url'];
    if (url is! String || url.isEmpty) {
      throw const LibraryException(
        'The plugin asked for an address it did not give.',
        messageKey: 'libraryPluginFailed',
      );
    }
    final method = (request['method'] as String?)?.toUpperCase() ?? 'GET';
    final rawHeaders = request['headers'];
    final headers = <String, String>{
      if (rawHeaders is Map)
        for (final entry in rawHeaders.entries)
          if (entry.value != null) '${entry.key}': '${entry.value}',
    };

    final body = request['body'];
    final uri = Uri.tryParse(url);
    final cached = policy == CachePolicy.none ? null : cache;
    final key = cached == null || uri == null || method != 'GET'
        ? null
        : cacheKeyForUri(scope, method, uri);
    if (cached != null && key != null) {
      final hit = await cached.readPerformed(key, allowStale: false);
      if (hit != null) return hit;
      // A write makes every listing of this provider suspect; dropping them
      // all is cheaper than tracking which lists it touched.
      if (method != 'GET') await cached.invalidateScope(scope);
    }

    final Response<String> response;
    try {
      response = await dio.request<String>(
        url,
        data: body,
        options: Options(
          method: method,
          headers: headers,
          responseType: ResponseType.plain,
          // A plugin reads the status itself: a 404 or a 403 is an answer it
          // may know how to handle, not a transport failure.
          validateStatus: (_) => true,
          // The same pair the Apple Music adapter uses: enough for a slow
          // provider, short enough that a dead one does not hang a read.
          connectTimeout: const Duration(seconds: 12),
          receiveTimeout: const Duration(seconds: 25),
        ),
      );
    } on DioException catch (error) {
      // The same rule a source's own client follows: a timeout is the network
      // being gone, and an expired answer beats an empty library.
      if (cached != null && key != null && _unreachable(error)) {
        final hit = await cached.readPerformed(key, allowStale: true);
        if (hit != null) return hit;
      }
      throw describeDioError(error);
    }

    final answer = {
      'status': response.statusCode ?? 0,
      'headers': {
        for (final entry in response.headers.map.entries)
          entry.key: entry.value.join(', '),
      },
      'body': response.data ?? '',
    };
    if (cached != null &&
        key != null &&
        (response.statusCode ?? 0) ~/ 100 == 2) {
      await cached.writePerformed(key, answer, policy);
    }
    return answer;
  }

  /// Whether a failure means the network is gone rather than the provider
  /// answering no. Mirrors the sources' own cache policy.
  static bool _unreachable(DioException error) => switch (error.type) {
    DioExceptionType.connectionError ||
    DioExceptionType.connectionTimeout ||
    DioExceptionType.receiveTimeout ||
    DioExceptionType.sendTimeout ||
    DioExceptionType.unknown => true,
    DioExceptionType.badResponse => const {
      502,
      503,
      504,
    }.contains(error.response?.statusCode),
    _ => false,
  };

  // ---- discovery ------------------------------------------------------------

  /// Re-reads the `providers` key of every discovered plugin.
  ///
  /// The foundation's manifest has no such field, so the raw file is read
  /// again here. A plugin whose manifest cannot be read contributes nothing
  /// and stays installed: its state, and why it failed, is the settings row's
  /// business, not the library list's.
  Future<void> _refresh() async {
    final providers = <PluginProvider>[];
    _translations.clear();
    _manifestNames.clear();
    _manifestDescriptions.clear();
    for (final instance in controller.pluginList) {
      final manifest = await _rawManifest(instance);
      if (manifest == null) continue;
      final id = instance.manifest.id;
      final translations = await _readTranslations(instance);
      _translations[id] = translations;
      final rawName = manifest['name'];
      if (rawName is String && rawName.isNotEmpty) _manifestNames[id] = rawName;
      final rawDescription = manifest['description'];
      if (rawDescription is String && rawDescription.isNotEmpty) {
        _manifestDescriptions[id] = rawDescription;
      }
      for (final provider in providersFromManifest(
        pluginId: id,
        version: instance.manifest.version,
        manifest: manifest,
        translations: translations,
      )) {
        providers.add(await _withIcon(instance, provider));
      }
    }
    _providers = providers;
  }

  /// Reads every locale a plugin ships under `i18n/`.
  ///
  /// The convention is one JSON file per locale, named like the app's own
  /// assets (`i18n/zh-CN.json`) or by language alone (`i18n/zh.json`). A
  /// region file is merged over the language file so a plugin can translate
  /// most keys once. A plugin with no folder, no `i18n/` directory, or a
  /// malformed file simply has no translations and falls back to its
  /// manifest's literal text.
  Future<PluginTranslations> _readTranslations(PluginInstance instance) async {
    final byLocale = <String, Map<String, String>>{};
    for (final locale in kSupportedLocales) {
      final tag = locale.toLanguageTag();
      final language = locale.languageCode;
      final languageMessages = await _readMessages(instance, language);
      final regionMessages = await _readMessages(instance, tag);
      final merged = <String, String>{...?languageMessages, ...?regionMessages};
      if (merged.isNotEmpty) byLocale[tag] = merged;
      if (languageMessages != null && !byLocale.containsKey(language)) {
        byLocale[language] = languageMessages;
      }
    }
    return PluginTranslations(byLocale);
  }

  Future<Map<String, String>?> _readMessages(
    PluginInstance instance,
    String name,
  ) async {
    final text = await _readPluginText(instance, 'i18n/$name.json');
    if (text == null) return null;
    try {
      final decoded = jsonDecode(text);
      if (decoded is! Map) return null;
      return _flattenMessages(decoded);
    } catch (error) {
      debugPrint(
        '[Plugin] ${instance.manifest.id}: could not read i18n/$name.json: $error',
      );
      return null;
    }
  }

  /// Flattens nested JSON into the dotted keys a manifest and a plugin's JS
  /// both use (`auth.note`, `option.quality.label`).
  static Map<String, String> _flattenMessages(Map raw) {
    final messages = <String, String>{};
    void walk(String prefix, Map map) {
      for (final entry in map.entries) {
        final key = prefix.isEmpty ? '${entry.key}' : '$prefix.${entry.key}';
        final value = entry.value;
        if (value is Map) {
          walk(key, value);
        } else if (value is String) {
          messages[key] = value;
        } else if (value != null) {
          messages[key] = '$value';
        }
      }
    }

    walk('', raw);
    return messages;
  }

  /// One text file inside a plugin's folder, read the same way as its icon.
  Future<String?> _readPluginText(
    PluginInstance instance,
    String declared, {
    int maxBytes = 256 * 1024,
  }) async {
    final relative = p.normalize(declared);
    if (p.isAbsolute(relative) ||
        relative == '..' ||
        relative.startsWith('..${p.separator}')) {
      debugPrint(
        '[Plugin] ${instance.manifest.id}: ignoring file outside its folder: $declared',
      );
      return null;
    }

    try {
      final directory = instance.directoryPath;
      if (directory.startsWith('asset:')) {
        return await rootBundle.loadString(
          '${directory.substring(6)}/${p.split(relative).join('/')}',
        );
      }
      if (directory.isEmpty) return null;
      final file = File(p.join(directory, relative));
      // A plugin without an `i18n/` folder is the normal case, not a fault.
      if (!await file.exists()) return null;
      final root = await Directory(directory).resolveSymbolicLinks();
      final resolved = await file.resolveSymbolicLinks();
      if (!p.isWithin(root, resolved)) {
        debugPrint(
          '[Plugin] ${instance.manifest.id}: ignoring file linked outside its folder: $declared',
        );
        return null;
      }
      if (await file.length() > maxBytes) {
        debugPrint(
          '[Plugin] ${instance.manifest.id}: file is too large: $declared',
        );
        return null;
      }
      return await file.readAsString();
    } catch (error) {
      debugPrint(
        '[Plugin] ${instance.manifest.id}: could not read $declared: $error',
      );
      return null;
    }
  }

  /// The provider with its manifest icon read into [PluginProvider.iconSvg].
  ///
  /// An icon is optional decoration: a missing file, a path outside the
  /// plugin folder, or something that is not an SVG leaves the provider
  /// usable and its row falls back to the extension mark. Only the icon is
  /// lost, never the library.
  Future<PluginProvider> _withIcon(
    PluginInstance instance,
    PluginProvider provider,
  ) async {
    if (provider.iconSvg case final inline?) {
      return provider.withIconSvg(_validIcon(inline, instance.manifest.id));
    }
    if (provider.iconPath == null) return provider;
    return provider.withIconSvg(await _readIcon(instance, provider.iconPath!));
  }

  Future<String?> _readIcon(PluginInstance instance, String declared) async {
    // A plugin supplies a name inside its own folder, never an escape from
    // it: the folder is the whole world the installer copied.
    final relative = p.normalize(declared);
    if (p.isAbsolute(relative) ||
        relative == '..' ||
        relative.startsWith('..${p.separator}')) {
      debugPrint(
        '[Plugin] ${instance.manifest.id}: ignoring icon outside its folder: $declared',
      );
      return null;
    }

    try {
      final directory = instance.directoryPath;
      final String text;
      if (directory.startsWith('asset:')) {
        text = await rootBundle.loadString(
          '${directory.substring(6)}/${p.split(relative).join('/')}',
        );
      } else if (directory.isEmpty) {
        return null;
      } else {
        final file = File(p.join(directory, relative));
        // A symlink could still point outside the folder the path check
        // cleared; resolve both sides before trusting the file.
        final root = await Directory(directory).resolveSymbolicLinks();
        final resolved = await file.resolveSymbolicLinks();
        if (!p.isWithin(root, resolved)) {
          debugPrint(
            '[Plugin] ${instance.manifest.id}: ignoring icon linked outside its folder: $declared',
          );
          return null;
        }
        // A giant "icon" is a database, not a mark; refuse it before reading.
        if (await file.length() > _kMaxIconBytes) {
          debugPrint(
            '[Plugin] ${instance.manifest.id}: icon is too large: $declared',
          );
          return null;
        }
        text = await file.readAsString();
      }
      return _validIcon(text, instance.manifest.id);
    } catch (error) {
      debugPrint(
        '[Plugin] ${instance.manifest.id}: could not read icon $declared: $error',
      );
      return null;
    }
  }

  static const _kMaxIconBytes = 512 * 1024;

  /// A cheap sanity check before the SVG reaches the renderer. `flutter_svg`
  /// reports malformed input through its error builder, but an empty or
  /// binary file should not get that far.
  String? _validIcon(String text, String pluginId) {
    final trimmed = text.trim();
    if (trimmed.isEmpty || trimmed.length > _kMaxIconBytes) return null;
    final head = trimmed.length > 512 ? trimmed.substring(0, 512) : trimmed;
    if (!head.contains('<svg') && !head.contains('<?xml')) {
      debugPrint('[Plugin] $pluginId: icon is not SVG');
      return null;
    }
    return trimmed;
  }

  Future<Map<String, dynamic>?> _rawManifest(PluginInstance instance) async {
    try {
      final directory = instance.directoryPath;
      final String text;
      if (directory.startsWith('asset:')) {
        text = await rootBundle.loadString(
          '${directory.substring(6)}/manifest.json',
        );
      } else if (directory.isEmpty) {
        // An inline plugin has no folder and therefore no providers.
        return null;
      } else {
        text = await File(p.join(directory, 'manifest.json')).readAsString();
      }
      final decoded = jsonDecode(text);
      return decoded is Map<String, dynamic> ? decoded : null;
    } catch (error) {
      debugPrint(
        '[Plugin] Could not read the manifest of ${instance.manifest.id}: $error',
      );
      return null;
    }
  }
}
