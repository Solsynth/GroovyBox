import 'plugins/plugin_i18n.dart';

/// The shape a provider option takes in the UI.
enum ProviderOptionType { choice, toggle, text }

/// One selectable value for a [ProviderOptionType.choice] option.
class ProviderOptionChoice {
  /// The value stored in [SourceConfig.options].
  final String value;

  /// A translation key or an already-localized label.
  final String label;

  /// The plugin's own table, when this choice came from a manifest.
  final PluginTranslations translations;

  const ProviderOptionChoice(
    this.value,
    this.label, {
    this.translations = const PluginTranslations.empty(),
  });

  String get displayLabel => translations.resolve(label);
}

/// How a provider signs a connection in.
///
/// A built-in adapter usually picks one in code (`NeteaseAdapter` runs a QR
/// login, `YoutubeMusicAdapter` accepts a cookie), while a plugin declares it
/// in its manifest. Keeping the vocabulary shared means the setup form and the
/// library's own config page render either source the same way.
enum ProviderAuthType {
  /// Nothing to type: the provider works anonymously.
  none,

  /// An address (where needed) plus a username and password.
  credentials,

  /// One secret the provider calls a token.
  token,

  /// One secret the provider calls a cookie.
  cookie,

  /// A native WebView sign-in that returns the site's cookies.
  webView,

  /// A code the user scans, polled until the provider authorizes it.
  qr,
}

/// One input a declared sign-in form asks for.
///
/// [label] follows the same rule as [ProviderOption.label]: a translation key
/// is one token, prose is already the label.
class ProviderAuthField {
  /// The key the value is stored under in `SourceConfig.auth`.
  final String key;

  /// A translation key or an already-localized label.
  final String label;

  /// Optional placeholder or helper line, same convention as [label].
  final String? hint;

  /// Whether the value is masked while typing.
  final bool secret;

  /// Whether the form refuses to submit with this field empty.
  final bool required;

  /// The plugin's own table, when this field came from a manifest.
  final PluginTranslations translations;

  const ProviderAuthField({
    required this.key,
    required this.label,
    this.hint,
    this.secret = false,
    this.required = false,
    this.translations = const PluginTranslations.empty(),
  });

  String get displayLabel => translations.resolve(label);
  String? get displayHint => hint == null ? null : translations.resolve(hint!);

  /// Reads a manifest's `fields` array, falling back to [fallback] when the
  /// declaration has none. A malformed entry is skipped rather than thrown.
  static List<ProviderAuthField> listFromManifest(
    Object? raw, {
    List<ProviderAuthField> fallback = const [],
    PluginTranslations translations = const PluginTranslations.empty(),
  }) {
    if (raw is! List) return fallback;
    final fields = <ProviderAuthField>[];
    final seen = <String>{};
    for (final entry in raw) {
      if (entry is! Map) continue;
      final key = entry['key'];
      if (key is! String || key.isEmpty) continue;
      if (!seen.add(key)) continue;
      final label = entry['label'];
      fields.add(
        ProviderAuthField(
          key: key,
          label: label is String && label.isNotEmpty ? label : key,
          hint: entry['hint'] is String ? entry['hint'] as String : null,
          secret: entry['secret'] == true,
          required: entry['required'] == true,
          translations: translations,
        ),
      );
    }
    return fields.isEmpty ? fallback : fields;
  }
}

/// One per-connection setting a media provider exposes.
///
/// A built-in adapter declares these through `ConfigurableAdapter`; a plugin
/// declares them in its manifest's provider entry:
///
/// ```json
/// "options": [
///   {
///     "key": "playback",
///     "label": "Playback engine",
///     "type": "choice",
///     "default": "sdk",
///     "choices": [
///       { "value": "sdk", "label": "Native SDK" },
///       { "value": "web", "label": "WebView (MusicKit JS)" }
///     ]
///   }
/// ]
/// ```
///
/// The chosen values live in `SourceConfig.options`, are shown by the setup
/// screen and the library settings sheet, and reach a plugin through
/// `__groovybox_config__.options`.
class ProviderOption {
  /// Stable key inside this provider; [SourceConfig.options] is keyed by it.
  final String key;

  /// A translation key or an already-localized label.
  final String label;

  /// Optional explanatory line, same convention as [label].
  final String? description;

  final ProviderOptionType type;

  /// The value used when a stored config has none (or an invalid one).
  final String defaultValue;

  /// The options for [ProviderOptionType.choice], in display order.
  final List<ProviderOptionChoice> choices;

  /// The plugin's own table, when this option came from a manifest.
  final PluginTranslations translations;

  const ProviderOption({
    required this.key,
    required this.label,
    this.description,
    this.type = ProviderOptionType.choice,
    required this.defaultValue,
    this.choices = const [],
    this.translations = const PluginTranslations.empty(),
  });

  String get displayLabel => translations.resolve(label);
  String? get displayDescription =>
      description == null ? null : translations.resolve(description!);

  bool get isToggle => type == ProviderOptionType.toggle;
  bool get isText => type == ProviderOptionType.text;

  /// The value this connection has, falling back to [defaultValue] when the
  /// key is absent or no longer one of [choices].
  String valueIn(Map<String, String> options) {
    final value = options[key];
    if (value == null) return defaultValue;
    if (type == ProviderOptionType.choice &&
        choices.isNotEmpty &&
        !choices.any((choice) => choice.value == value)) {
      return defaultValue;
    }
    return value;
  }

  /// The defaults for [options], ready to seed a new connection's form.
  static Map<String, String> defaultsOf(Iterable<ProviderOption> options) => {
    for (final option in options) option.key: option.defaultValue,
  };

  /// Reads a manifest's `options` array. Never throws: a malformed entry is
  /// skipped so one bad option cannot hide the rest of the provider.
  static List<ProviderOption> listFromManifest(
    Object? raw, {
    PluginTranslations translations = const PluginTranslations.empty(),
  }) {
    if (raw is! List) return const [];
    final options = <ProviderOption>[];
    final seen = <String>{};
    for (final entry in raw) {
      if (entry is! Map) continue;
      final key = entry['key'];
      final label = entry['label'];
      if (key is! String || key.isEmpty || label is! String || label.isEmpty) {
        continue;
      }
      if (!seen.add(key)) continue;
      final type = switch (entry['type']) {
        'toggle' => ProviderOptionType.toggle,
        'text' => ProviderOptionType.text,
        _ => ProviderOptionType.choice,
      };
      final choices = <ProviderOptionChoice>[
        if (entry['choices'] is List)
          for (final choice in entry['choices'] as List)
            if (choice is Map &&
                choice['value'] is String &&
                choice['label'] is String)
              ProviderOptionChoice(
                '${choice['value']}',
                '${choice['label']}',
                translations: translations,
              ),
      ];
      final rawDefault = entry['default'];
      final defaultValue = switch (rawDefault) {
        final String value => value,
        _ when type == ProviderOptionType.toggle => 'true',
        _ when choices.isNotEmpty => choices.first.value,
        _ => '',
      };
      options.add(
        ProviderOption(
          key: key,
          label: label,
          description: entry['description'] is String
              ? entry['description'] as String
              : null,
          type: type,
          defaultValue: defaultValue,
          choices: choices,
          translations: translations,
        ),
      );
    }
    return options;
  }
}
