import 'package:easy_localization/easy_localization.dart';

/// The shape a provider option takes in the UI.
enum ProviderOptionType { choice, toggle, text }

/// One selectable value for a [ProviderOptionType.choice] option.
class ProviderOptionChoice {
  /// The value stored in [SourceConfig.options].
  final String value;

  /// A translation key or an already-localized label.
  final String label;

  const ProviderOptionChoice(this.value, this.label);

  String get displayLabel => _localized(label);
}

/// A translation key is one token; prose is already the label.
///
/// Plugin authors can write either, and a literal label must not be sent
/// through the translator (it would be logged as a missing key).
String _localized(String value) => value.contains(' ') ? value : value.tr();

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

  const ProviderOption({
    required this.key,
    required this.label,
    this.description,
    this.type = ProviderOptionType.choice,
    required this.defaultValue,
    this.choices = const [],
  });

  String get displayLabel => _localized(label);
  String? get displayDescription =>
      description == null ? null : _localized(description!);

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
  static List<ProviderOption> listFromManifest(Object? raw) {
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
              ProviderOptionChoice('${choice['value']}', '${choice['label']}'),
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
        ),
      );
    }
    return options;
  }
}
