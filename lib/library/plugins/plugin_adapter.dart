import 'dart:async';

import 'package:easy_localization/easy_localization.dart';
import 'package:web_cookie_auth/web_cookie_auth.dart';

import '../http_cache.dart';
import '../models.dart';
import '../provider_options.dart';
import '../source.dart';
import 'plugin_host.dart';
import 'plugin_schema.dart';
import 'plugin_source.dart';

/// One installed plugin provider, as a connectable library.
///
/// The bridge between the adapter contract and [PluginHost]: connecting asks
/// the plugin's optional `connect` for the login state to keep, and a stored
/// config is turned back into a [PluginSource] against the same host.
///
/// Its sign-in shape comes from the manifest. A provider that declares typed
/// fields implements [DeclaredSignInAdapter]; one that declares a QR login also
/// implements [InteractiveLoginAdapter]; and a WebView declaration opens the
/// provider's own page through [WebCookieAuth].
///
/// A provider with [PluginProvider.builtinKind] is the app's own migration of
/// a former built-in kind: its declaration is plugin-shaped, but the reads and
/// logins are served by the adapter that already knew the service. Both shapes
/// land in the same stored config, so moving a provider out of the built-in
/// picker changes no page and no database row.
class PluginAdapter
    implements
        ConfigurableAdapter,
        DeclaredSignInAdapter,
        WebSignInAdapter,
        InteractiveLoginAdapter {
  PluginAdapter(this.provider, {PluginHost? host, this.webSignIn})
    : host = host ?? PluginHost.instance;

  final PluginProvider provider;

  /// The JS runtime, when one exists. Null for a built-in provider on a
  /// platform without the plugin runtime, and for tests.
  final PluginHost? host;

  /// Injected by a test to simulate the native cookie sheet; production opens
  /// [WebCookieAuth].
  final Future<String?> Function()? webSignIn;

  /// The auth the last QR poll collected, ready for [completeLogin].
  Map<String, String>? _qrAuth;

  /// The account name a QR answer carried, when the provider could read it.
  String? _qrName;

  PluginAuth get auth => provider.auth;

  /// The built-in adapter this declaration delegates to, if any.
  LibraryAdapter? get _builtin {
    final name = provider.builtinKind;
    if (name == null) return null;
    return libraryAdapters[LibraryKind.values
        .where((k) => k.name == name)
        .firstOrNull];
  }

  @override
  List<ProviderOption> get options => provider.options.isEmpty
      ? (_builtin is ConfigurableAdapter
            ? (_builtin as ConfigurableAdapter).options
            : const [])
      : provider.options;

  @override
  ProviderAuthType get authType => auth.type;

  @override
  List<ProviderAuthField> get authFields => auth.fields;

  @override
  String get authNote => switch (auth.type) {
    ProviderAuthType.none => 'setupPluginNote'.tr(),
    ProviderAuthType.webView => auth.displayNote,
    _ => auth.displayNote,
  };

  @override
  String? get authAddressKey => auth.addressKey;

  @override
  String get authAddressLabel => auth.displayAddressLabel;

  @override
  String get authAddressHint => auth.displayAddressHint;

  /// Offered wherever a host exists, and always for a built-in declaration:
  /// whether the platform can run JS plugins is [pluginRuntimeSupported],
  /// decided before the picker is built.
  @override
  bool get isAvailable => true;

  @override
  LibraryKind get kind => LibraryKind.plugin;

  @override
  bool get needsCredentials => _builtin == null
      ? auth.type == ProviderAuthType.credentials
      : _builtin!.needsCredentials;

  @override
  bool get usesInteractiveLogin => _builtin is InteractiveLoginAdapter
      ? (_builtin as InteractiveLoginAdapter).usesInteractiveLogin
      : auth.type == ProviderAuthType.qr;

  @override
  bool get supportsWebSignIn => _builtin is WebSignInAdapter
      ? (_builtin as WebSignInAdapter).supportsWebSignIn
      : auth.canUseWebView;

  @override
  Future<SourceConfig> connect({
    required String baseUrl,
    required String username,
    required String password,
  }) => connectWithFields(
    baseUrl: baseUrl,
    values: {'username': username, 'password': password},
  );

  /// Connects from the declared inputs, keyed by [ProviderAuthField.key].
  @override
  Future<SourceConfig> connectWithFields({
    required String baseUrl,
    required Map<String, String> values,
  }) async {
    final builtin = _builtin;
    if (builtin != null) {
      final fresh = await builtin.connect(
        // A fixed service has no address of its own; only a bridge-backed
        // provider uses one, and it declared the key that carries it.
        baseUrl: auth.addressKey == null ? '' : baseUrl,
        username: values['username'] ?? '',
        password:
            values['password'] ?? values['cookie'] ?? values['token'] ?? '',
      );
      return _pluginConfig(fresh, address: baseUrl);
    }
    final runtime = host;
    if (runtime == null) {
      throw const LibraryException(
        'This plugin is not installed.',
        messageKey: 'libraryPluginMissing',
      );
    }
    return runtime.connectWith(
      provider,
      baseUrl: baseUrl,
      values: _withAddress(baseUrl, values),
    );
  }

  /// Puts the typed address under the manifest's own key before connecting.
  Map<String, String> _withAddress(String baseUrl, Map<String, String> values) {
    final key = auth.addressKey;
    final address = baseUrl.trim();
    if (key == null || address.isEmpty) return values;
    return {...values, key: address};
  }

  /// Opens the provider's page and stores the resulting `Cookie` header.
  ///
  /// A provider that also declares `connect` gets the cookie as one of its
  /// arguments, so it can validate the session or exchange it for a token. A
  /// provider without `connect` stores the header under the manifest's
  /// `cookieName` and reads it from `__groovybox_auth__` on every later call.
  @override
  Future<SourceConfig?> connectWithWebView({String baseUrl = ''}) async {
    final builtin = _builtin;
    if (builtin is WebSignInAdapter) {
      final fresh = await builtin.connectViaWebView(baseUrl: baseUrl);
      return fresh == null ? null : _pluginConfig(fresh, address: baseUrl);
    }
    if (!auth.canUseWebView) {
      throw LibraryException(
        'This provider does not declare a WebView sign-in.',
        messageKey: 'libraryPluginWebViewUnavailable',
      );
    }
    final cookie = webSignIn != null
        ? await webSignIn!()
        : await WebCookieAuth.signInAndGetCookies(
            url: auth.webUrl!,
            targetHost: auth.targetHost!,
            requiredCookieNames: auth.requiredCookies,
            title: 'libraryPluginWebViewTitle'.tr(args: [provider.displayName]),
          );
    if (cookie == null || cookie.trim().isEmpty) return null;
    final trimmed = cookie.trim();
    final values = <String, String>{
      auth.cookieName: trimmed,
      // A provider that declared a custom key still gets the conventional
      // `cookie` argument when it is not the same secret under a new name.
      if (auth.cookieName != 'cookie') 'cookie': trimmed,
    };
    final runtime = host;
    if (runtime == null) {
      throw const LibraryException(
        'This plugin is not installed.',
        messageKey: 'libraryPluginMissing',
      );
    }
    return runtime.connectWith(
      provider,
      baseUrl: baseUrl,
      values: _withAddress(baseUrl, values),
    );
  }

  @override
  Future<SourceConfig?> connectViaWebView({String baseUrl = ''}) =>
      connectWithWebView(baseUrl: baseUrl);

  // ---- QR login -----------------------------------------------------------

  @override
  List<LoginStep> loginSteps(String baseUrl) {
    final builtin = _builtin;
    if (builtin is InteractiveLoginAdapter) {
      return builtin.loginSteps(baseUrl);
    }
    final prepare = auth.qrPrepareFunction;
    final poll = auth.qrPollFunction;
    if (auth.type != ProviderAuthType.qr || prepare == null || poll == null) {
      return const [];
    }
    String? session;
    _qrAuth = null;
    _qrName = null;
    return [
      QrLoginStep(
        id: 'qr',
        prompt: auth.displayPrompt,
        prepare: () async {
          _qrAuth = null;
          _qrName = null;
          final answer = await _qrCall(prepare, baseUrl, const {});
          final image = answer['image'];
          if (image is! String || image.trim().isEmpty) {
            throw LibraryException(
              answer['error']?.toString() ??
                  'The provider sent no sign-in code.',
              messageKey: 'libraryPluginQrFailed',
            );
          }
          session = answer['session']?.toString();
          return image.trim();
        },
        poll: () async* {
          while (true) {
            await Future<void>.delayed(const Duration(seconds: 2));
            final args = <String, dynamic>{};
            if (session != null) args['session'] = session;
            final answer = await _qrCall(poll, baseUrl, args);
            final state = (answer['state'] as num?)?.toInt();
            if (state == null) continue;
            if (state == 803) {
              _qrAuth = _stringMap(answer['auth']);
              final name = answer['name'];
              if (name is String && name.trim().isNotEmpty) {
                _qrName = name.trim();
              }
              yield state;
              return;
            }
            yield state;
            if (state == 800) {
              throw const LibraryException(
                'The sign-in code expired. Start again.',
                messageKey: 'libraryPluginQrExpired',
              );
            }
          }
        },
      ),
    ];
  }

  @override
  Future<SourceConfig> completeLogin(
    String baseUrl,
    List<LoginStep> steps,
  ) async {
    final builtin = _builtin;
    if (builtin is InteractiveLoginAdapter) {
      final fresh = await builtin.completeLogin(baseUrl, steps);
      return _pluginConfig(fresh, address: baseUrl);
    }
    final collected = _qrAuth;
    if (collected == null || collected.isEmpty) {
      throw const LibraryException(
        'The sign-in did not complete. Try again.',
        messageKey: 'libraryPluginQrFailed',
      );
    }
    return _pluginConfig(
      SourceConfig(
        id: newSourceId(LibraryKind.plugin),
        kind: LibraryKind.plugin,
        baseUrl: provider.pluginId,
        displayName: _qrName ?? provider.displayName,
        auth: collected,
      ),
      address: baseUrl,
    );
  }

  /// Turns the built-in adapter's answer into the plugin-shaped config the
  /// picker and the database now use, keeping the account name it learned.
  SourceConfig _pluginConfig(SourceConfig fresh, {String? address}) {
    final addressKey = auth.addressKey;
    final typed = address?.trim() ?? '';
    return SourceConfig(
      id: newSourceId(LibraryKind.plugin),
      kind: LibraryKind.plugin,
      baseUrl: provider.pluginId,
      displayName: fresh.displayName.isEmpty
          ? provider.displayName
          : fresh.displayName,
      auth: {
        ...fresh.auth,
        if (addressKey != null && typed.isNotEmpty) addressKey: typed,
        // A YouTube connection's API root is not its address; the built-in
        // source reads it back from here because baseUrl is the manifest id.
        if (provider.builtinKind == LibraryKind.youtubeMusic.name &&
            fresh.baseUrl.isNotEmpty)
          'apiRoot': fresh.baseUrl,
        'providerId': provider.providerId,
      },
      options: fresh.options,
      streaming: provider.streaming,
    );
  }

  /// One QR function, with login answers never served from the response cache:
  /// a code and its scan state are one-shot.
  Future<Map<String, dynamic>> _qrCall(
    String fn,
    String baseUrl,
    Map<String, dynamic> args,
  ) {
    final runtime = host;
    if (runtime == null) {
      throw const LibraryException(
        'This plugin is not installed.',
        messageKey: 'libraryPluginMissing',
      );
    }
    return runtime.call(
      pluginId: provider.pluginId,
      providerId: provider.providerId,
      fn: fn,
      args: args,
      baseUrl: baseUrl,
      cachePolicy: CachePolicy.none,
    );
  }

  static Map<String, String> _stringMap(Object? raw) {
    if (raw is! Map) return const {};
    return {
      for (final entry in raw.entries)
        if (entry.value != null) '${entry.key}': '${entry.value}',
    };
  }

  @override
  LibrarySource sourceFor(SourceConfig config, {ResponseCache? cache}) {
    final builtin = _builtin;
    if (builtin != null) {
      final backend = SourceConfig(
        id: config.id,
        kind: LibraryKind.values.firstWhere(
          (kind) => kind.name == provider.builtinKind,
          orElse: () => LibraryKind.plugin,
        ),
        baseUrl: switch (provider.builtinKind) {
          'youtubeMusic' => config.auth['apiRoot'] ?? '',
          _ => config.auth[auth.addressKey ?? 'bridge'] ?? '',
        },
        displayName: config.displayName,
        auth: config.auth,
        options: config.options,
      );
      return builtin.sourceFor(backend, cache: cache);
    }
    return pluginSourceFor(
      config,
      host: host,
      // A config whose plugin is gone (uninstalled, or a backup restored onto
      // a machine without it) reports itself missing, never a crash at resolve
      // time.
      missing: host == null || !host!.knows(config.baseUrl),
    );
  }
}
