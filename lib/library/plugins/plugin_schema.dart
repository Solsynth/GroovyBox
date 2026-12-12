/// The GroovyBox half of the plugin contract.
///
/// The runtime (`island_plugin_foundation`) owns `manifest.json`'s identity
/// fields — id, name, version, entry, permissions — and ignores everything
/// else. A GroovyBox plugin adds one key the runtime never reads:
///
/// ```json
/// "providers": [
///   {
///     "id": "kugou",
///     "name": "Kugou Music",
///     "requiresAuth": false,
///     "streaming": true,
///     "functions": ["search", "streamUri", "lyrics"],
///     "icon": "kugou.svg",
///     "options": [
///       {
///         "key": "quality",
///         "label": "Stream quality",
///         "type": "choice",
///         "default": "320",
///         "choices": [
///           { "value": "128", "label": "128 kbps" },
///           { "value": "320", "label": "320 kbps" }
///         ]
///       }
///     ]
///   }
/// ]
/// ```
///
/// Each entry becomes one connectable library. [functions] names the contract
/// functions the plugin implements; an omitted key means "all of them", so a
/// plugin that only streams stays a two-function file and the app answers its
/// other reads with emptiness instead of calling a function that does not
/// exist.
///
/// The optional capability functions decide which interfaces the source
/// presents to the UI: `isFavourite`/`setFavourite`/`favouriteSongs` make it a
/// `RatedSource`, `searchCatalog`/`addToLibrary`/`editablePlaylists`/
/// `addToPlaylist` add `ExtendableSource`, `similarSongs` adds `SimilarSource`,
/// and `lyricCandidates` adds `LyricsQuerySource`. A provider that does not
/// implement them is not asked, so no empty heart or store is offered.
/// `search` answers what the account holds while `searchCatalogue` answers the
/// whole service; a plugin that declares neither uses the other for both.
///
/// `streaming: true` says the provider reaches one catalog whose item ids are
/// global. Every signed-in account of that provider then shares one Library
/// Sync mirror, so reconnecting with another account does not look like a
/// different library. A provider backed by a user-hosted server leaves it
/// false: its item ids only mean something on that server.
///
/// [PluginProvider.iconPath] and [PluginProvider.iconSvg] are the two ways a
/// provider supplies a mark: a path relative to the plugin folder, or an
/// inline SVG. The keys live inside a provider entry because the runtime
/// already uses a top-level `icon` for a Material Symbols name.
///
/// `options` declares per-connection settings. The host renders them in the
/// setup form and the library settings sheet, stores the chosen values in the
/// config, and publishes them to every plugin call as
/// `__groovybox_config__.options`. See [ProviderOption] for the shape.
///
/// The JS entry point is synchronous — no `await`, no `fetch` — because every
/// network step belongs to the host: a function answers either its result
/// (`{ok: true, ...}` / `{ok: false, error}`) or a request to perform
/// (`{http: {method, url, headers?, body?}}`). The host performs the request,
/// calls the same function again with `args.__response` set to
/// `{status, headers, body}`, and repeats until the answer carries no `http`
/// key. A plugin that needs to remember something between round trips keeps it
/// in its own JS globals: the host re-sends `args` fresh on every call.
library;

import 'package:flutter/foundation.dart';

import '../provider_options.dart';
import 'plugin_i18n.dart';

/// How a plugin provider signs in, as its manifest declares it.
///
/// ```json
/// "auth": {
///   "type": "webview",
///   "url": "https://music.example.com/login",
///   "targetHost": "music.example.com",
///   "requiredCookies": ["MUSIC_U"],
///   "cookieName": "cookie"
/// }
/// ```
///
/// `type` is one of `none`, `credentials`, `token`, `cookie`, `webview` or
/// `qr`. `credentials`, `token` and `cookie` read an optional `fields` array
/// (see [ProviderAuthField]); `token` and `cookie` default to one secret field.
/// `webview` opens the provider's own page in a native WebView and stores the
/// resulting `Cookie` header under [cookieName]. `qr` drives two plugin
/// functions: the prepare function answers an image, the poll function answers
/// a scan state and, when authorized, the auth map to keep.
class PluginAuth {
  final ProviderAuthType type;

  /// The typed inputs for [ProviderAuthType.credentials],
  /// [ProviderAuthType.token] and [ProviderAuthType.cookie].
  final List<ProviderAuthField> fields;

  /// The page a [ProviderAuthType.webView] login opens.
  final String? webUrl;

  /// The host whose page is allowed to finish a WebView login.
  final String? targetHost;

  /// Cookie names that prove the WebView login finished. Empty accepts any.
  final List<String> requiredCookies;

  /// The `SourceConfig.auth` key the WebView cookie is stored under.
  final String cookieName;

  /// The plugin function that mints a [ProviderAuthType.qr] code.
  final String? qrPrepareFunction;

  /// The plugin function that polls a [ProviderAuthType.qr] code.
  final String? qrPollFunction;

  /// An explanation shown above the form, already a translation key or prose.
  final String? note;

  /// What the QR step asks the user to do.
  final String? prompt;

  /// The auth key a typed server address is stored under (e.g. a bridge).
  ///
  /// A plugin's `SourceConfig.baseUrl` is the manifest id, so a provider that
  /// talks to a user-hosted server needs somewhere else to keep its address.
  /// Declaring `address` puts that field on the form and stores the value in
  /// `SourceConfig.auth[addressKey]`.
  final String? addressKey;

  /// A translation key or an already-localized label for the address field.
  final String? addressLabel;

  /// Optional placeholder for the address field.
  final String? addressHint;

  /// The plugin's own table, when this block came from a manifest.
  final PluginTranslations translations;

  const PluginAuth({
    this.type = ProviderAuthType.none,
    this.fields = const [],
    this.webUrl,
    this.targetHost,
    this.requiredCookies = const [],
    this.cookieName = 'cookie',
    this.qrPrepareFunction,
    this.qrPollFunction,
    this.note,
    this.prompt,
    this.addressKey,
    this.addressLabel,
    this.addressHint,
    this.translations = const PluginTranslations.empty(),
  });

  const PluginAuth.none() : this();

  String get displayNote => note == null ? '' : translations.resolve(note!);
  String get displayPrompt => prompt == null
      ? translations.resolve('setupPluginQrPrompt')
      : translations.resolve(prompt!);
  String get displayAddressLabel => addressLabel == null
      ? translations.resolve('setupServerAddress')
      : translations.resolve(addressLabel!);
  String get displayAddressHint => addressHint == null
      ? translations.resolve('libraryAddressPlugin')
      : translations.resolve(addressHint!);

  /// Whether the provider declared enough to open a WebView at all.
  bool get canUseWebView =>
      type == ProviderAuthType.webView &&
      (webUrl?.trim().isNotEmpty ?? false) &&
      (targetHost?.trim().isNotEmpty ?? false);

  /// Reads a manifest's `auth` declaration.
  ///
  /// A missing block keeps the old `requiresAuth` meaning: a provider that
  /// asked for credentials still does, and one that did not still needs
  /// nothing. A webview declaration without a URL falls back to a cookie field
  /// so a typo in a manifest cannot make the provider impossible to connect.
  static PluginAuth fromManifest(
    Object? raw, {
    required bool requiresAuth,
    PluginTranslations translations = const PluginTranslations.empty(),
  }) {
    final fallback = requiresAuth
        ? ProviderAuthType.credentials
        : ProviderAuthType.none;
    if (raw is! Map) {
      return PluginAuth(
        type: fallback,
        fields: _defaultFields(fallback, const {}, translations),
        translations: translations,
      );
    }
    final declared = '${raw['type'] ?? ''}'.toLowerCase();
    var type = switch (declared) {
      'none' => ProviderAuthType.none,
      'credentials' || 'password' || 'basic' => ProviderAuthType.credentials,
      'token' || 'apikey' || 'api_key' => ProviderAuthType.token,
      'cookie' => ProviderAuthType.cookie,
      'webview' || 'web_view' || 'web' => ProviderAuthType.webView,
      'qr' || 'qrcode' => ProviderAuthType.qr,
      '' => fallback,
      _ => fallback,
    };

    final url = _nonEmptyString(raw['url']);
    final targetHost =
        _nonEmptyString(raw['targetHost']) ??
        (url == null ? null : Uri.tryParse(url)?.host);
    if (type == ProviderAuthType.webView &&
        (url == null || (targetHost?.isEmpty ?? true))) {
      debugPrint(
        '[Plugin] webview auth needs a url and targetHost; '
        'falling back to a cookie field',
      );
      type = ProviderAuthType.cookie;
    }

    final declaredFields = raw['fields'];
    final fields = ProviderAuthField.listFromManifest(
      declaredFields,
      fallback: _defaultFields(type, raw, translations),
      translations: translations,
    );

    final cookies = raw['requiredCookies'] ?? raw['cookies'];
    final address = raw['address'];
    final addressKey = address is Map
        ? _nonEmptyString(address['key']) ?? 'bridge'
        : _nonEmptyString(raw['addressKey']);
    return PluginAuth(
      type: type,
      fields: fields,
      webUrl: url,
      targetHost: targetHost,
      requiredCookies: [
        if (cookies is List)
          for (final name in cookies)
            if (name is String && name.trim().isNotEmpty) name.trim(),
      ],
      cookieName: _nonEmptyString(raw['cookieName']) ?? 'cookie',
      qrPrepareFunction:
          _nonEmptyString(raw['prepare']) ??
          _nonEmptyString(raw['prepareFunction']) ??
          (type == ProviderAuthType.qr ? 'qrPrepare' : null),
      qrPollFunction:
          _nonEmptyString(raw['poll']) ??
          _nonEmptyString(raw['pollFunction']) ??
          (type == ProviderAuthType.qr ? 'qrPoll' : null),
      note: _nonEmptyString(raw['note']),
      prompt: _nonEmptyString(raw['prompt']),
      addressKey: addressKey,
      addressLabel: address is Map ? _nonEmptyString(address['label']) : null,
      addressHint: address is Map ? _nonEmptyString(address['hint']) : null,
      translations: translations,
    );
  }

  static List<ProviderAuthField> _defaultFields(
    ProviderAuthType type, [
    Map raw = const {},
    PluginTranslations translations = const PluginTranslations.empty(),
  ]) => switch (type) {
    ProviderAuthType.credentials => [
      ProviderAuthField(
        key: 'username',
        label: 'setupUsername',
        required: true,
        translations: translations,
      ),
      ProviderAuthField(
        key: 'password',
        label: 'setupPassword',
        secret: true,
        required: true,
        translations: translations,
      ),
    ],
    ProviderAuthType.token => [
      // A provider with one token often wants to name it itself ("API key",
      // "Personal access token"); the top-level label is that name.
      ProviderAuthField(
        key: _nonEmptyString(raw['key']) ?? 'token',
        label: _nonEmptyString(raw['label']) ?? 'setupToken',
        hint: _nonEmptyString(raw['hint']),
        secret: raw['secret'] != false,
        required: raw['required'] != false,
        translations: translations,
      ),
    ],
    ProviderAuthType.cookie => [
      ProviderAuthField(
        key: _nonEmptyString(raw['key']) ?? 'cookie',
        label: _nonEmptyString(raw['label']) ?? 'setupCookie',
        hint: _nonEmptyString(raw['hint']),
        secret: false,
        required: raw['required'] != false,
        translations: translations,
      ),
    ],
    _ => const [],
  };
}

/// One connectable library a plugin contributes.
class PluginProvider {
  /// The manifest id of the plugin that owns this provider, e.g.
  /// `dev.groovybox.kugou`. Stored as [SourceConfig.baseUrl].
  final String pluginId;

  /// The provider's own id inside the plugin, e.g. `kugou`. Stored in
  /// [SourceConfig.auth] under `providerId`.
  final String providerId;

  /// The library's default display name, as the manifest declares it.
  ///
  /// A plugin may write a key here; [displayName] resolves it through the
  /// plugin's own translation table.
  final String name;

  /// The plugin's own translation table, read from its `i18n/` folder.
  final PluginTranslations translations;

  /// Whether connecting asks for an address, a username and a password.
  final bool requiresAuth;

  /// The contract functions this provider implements; empty means all.
  final Set<String> functions;

  /// Whether this provider reaches one catalog whose item ids are global.
  ///
  /// A streaming provider's links sync under the provider identity rather than
  /// one connection id, so two signed-in accounts share one library mirror.
  /// A server-backed plugin leaves this false: two installations number their
  /// items independently.
  final bool streaming;

  /// The plugin's own version, for the settings row.
  final String version;

  /// A path to an SVG inside the plugin folder, from the manifest's `icon`.
  ///
  /// The host resolves it while discovering providers; this field is kept so
  /// the declaration survives a provider being rebuilt with [iconSvg].
  final String? iconPath;

  /// The provider's inline SVG, already read from the manifest or its folder.
  ///
  /// Null means the provider declared no icon at all, or its declaration
  /// could not be read. The UI then draws [LibraryKind.pickerIcon] instead.
  final String? iconSvg;

  /// Per-connection settings the provider exposes.
  ///
  /// The host renders these in the setup form and the library settings sheet,
  /// stores the chosen values in `SourceConfig.options`, and publishes them to
  /// the plugin as `__groovybox_config__.options`.
  final List<ProviderOption> options;

  /// How connecting signs in, declared in the manifest's `auth` block.
  final PluginAuth auth;

  /// Base trust in this provider's lyrics answers, when it declares
  /// `lyricCandidates`. See `LyricsWeights`: the resolver ranks answers by
  /// `weight * accuracy`. Null means the generic plugin weight.
  final double? lyricsWeight;

  /// The origin stored with a lyric this provider found, as the name
  /// `LyricsOrigin` knows (`netease`, `library`, ...). Null means `library`.
  final String? lyricsOrigin;

  /// The built-in adapter this provider delegates to, when it is one of the
  /// app's own migrations rather than a JS plugin.
  ///
  /// NetEase and YouTube Music used to be offered as built-in kinds. Their
  /// declarations now live in the plugin picker (with the QR and WebView
  /// logins the manifest vocabulary gained), while the adapter keeps serving
  /// both the new plugin-shaped configs and every stored legacy one.
  final String? builtinKind;

  const PluginProvider({
    required this.pluginId,
    required this.providerId,
    required this.name,
    required this.version,
    this.requiresAuth = false,
    this.functions = const {},
    this.streaming = false,
    this.iconPath,
    this.iconSvg,
    this.options = const [],
    this.auth = const PluginAuth.none(),
    this.lyricsWeight,
    this.lyricsOrigin,
    this.builtinKind,
    this.translations = const PluginTranslations.empty(),
  });

  /// The name to draw, resolved in the locale the app is rendering now.
  ///
  /// A declaration without a table (the app's own built-in migrations, or a
  /// plugin that ships no `i18n/`) is already the label its adapter chose, so
  /// it is drawn as written rather than sent through the translator.
  String get displayName =>
      translations.isEmpty ? name : translations.resolve(name);

  /// Whether [fn] is implemented, and therefore safe to call.
  bool declares(String fn) => functions.isEmpty || functions.contains(fn);

  /// The same provider with [iconSvg] resolved, keeping its declaration.
  PluginProvider withIconSvg(String? svg) => PluginProvider(
    pluginId: pluginId,
    providerId: providerId,
    name: name,
    version: version,
    requiresAuth: requiresAuth,
    functions: functions,
    streaming: streaming,
    iconPath: iconPath,
    iconSvg: svg,
    options: options,
    auth: auth,
    lyricsWeight: lyricsWeight,
    lyricsOrigin: lyricsOrigin,
    builtinKind: builtinKind,
    translations: translations,
  );

  /// Whether two providers name the same library.
  ///
  /// The setup picker holds one of these as its selected value, and
  /// `DropdownButtonFormField` compares values to decide what is selected.
  @override
  bool operator ==(Object other) =>
      other is PluginProvider &&
      other.pluginId == pluginId &&
      other.providerId == providerId;

  @override
  int get hashCode => Object.hash(pluginId, providerId);

  @override
  String toString() => 'PluginProvider($pluginId/$providerId, $name)';
}

/// Reads the `providers` key of a raw manifest.
///
/// Never throws: a manifest without the key, an unparsable entry, or a
/// duplicate [PluginProvider.providerId] is skipped and logged, because one
/// broken plugin must not take the library list down. Duplicates are dropped
/// rather than renamed: two providers of one plugin under the same id would
/// address the same state, and a stored config could not tell them apart.
List<PluginProvider> providersFromManifest({
  required String pluginId,
  required String version,
  required Map<String, dynamic> manifest,
  PluginTranslations translations = const PluginTranslations.empty(),
}) {
  final raw = manifest['providers'];
  if (raw is! List) return const [];

  final providers = <PluginProvider>[];
  final seen = <String>{};
  for (final entry in raw) {
    if (entry is! Map) {
      debugPrint(
        '[Plugin] $pluginId: skipping a provider that is not an object',
      );
      continue;
    }
    final id = entry['id'];
    if (id is! String || id.isEmpty) {
      debugPrint('[Plugin] $pluginId: skipping a provider without an id');
      continue;
    }
    if (!seen.add(id)) {
      debugPrint('[Plugin] $pluginId: skipping duplicate provider "$id"');
      continue;
    }
    final name = entry['name'];
    final functions = entry['functions'];
    final requiresAuth = entry['requiresAuth'] == true;
    providers.add(
      PluginProvider(
        pluginId: pluginId,
        providerId: id,
        name: name is String && name.isNotEmpty ? name : id,
        version: version,
        requiresAuth: requiresAuth,
        functions: functions is List
            ? {
                for (final fn in functions)
                  if (fn is String && fn.isNotEmpty) fn,
              }
            : const {},
        streaming: entry['streaming'] == true,
        iconPath: _nonEmptyString(entry['icon']),
        iconSvg: _nonEmptyString(entry['iconSvg']),
        options: ProviderOption.listFromManifest(
          entry['options'],
          translations: translations,
        ),
        auth: PluginAuth.fromManifest(
          entry['auth'],
          requiresAuth: requiresAuth,
          translations: translations,
        ),
        lyricsWeight: entry['lyricsWeight'] is num
            ? (entry['lyricsWeight'] as num).toDouble()
            : null,
        lyricsOrigin: _nonEmptyString(entry['lyricsOrigin']),
        translations: translations,
      ),
    );
  }
  return providers;
}

String? _nonEmptyString(Object? value) {
  if (value is! String) return null;
  final trimmed = value.trim();
  return trimmed.isEmpty ? null : trimmed;
}

/// Synchronous digests a plugin needs besides its own JS.
///
/// Kugou signs each tracker request with MD5 and YouTube Music signs every
/// authenticated InnerTube call with a SHA-1 `SAPISIDHASH`, and the sandbox
/// has no `crypto` to compute either itself.
///
/// The channel names are the plugin's whole vocabulary: everything else — HTTP,
/// storage of login state — is the host's, driven through the call loop.
const kPluginMd5Channel = 'api:groovybox:md5';

/// SHA-1 in the same in-place shape as [kPluginMd5Channel]. YouTube Music
/// hashes `timestamp SAPISID origin` for its `Authorization` header.
const kPluginSha1Channel = 'api:groovybox:sha1';

/// Where a plugin writes diagnostics. The sandbox's own `console` collects
/// into a buffer nothing reads on desktop; this channel reaches the app log.
const kPluginLogChannel = 'api:groovybox:log';
