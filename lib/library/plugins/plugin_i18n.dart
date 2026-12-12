import 'package:easy_localization/easy_localization.dart';

import '../../core/locale.dart';

/// Resolves one declared string against a plugin's own translation table,
/// then the app's.
///
/// A plugin ships `i18n/<locale>.json` beside its manifest. Manifest strings
/// are written as keys (`provider.name`) and read through this function, so
/// the same manifest serves every language. Prose that is already the label
/// keeps working: a value containing a space is not sent through the app
/// translator, which would log it as a missing key.
String resolvePluginText(String value, Map<String, String> messages) {
  final hit = messages[value];
  if (hit != null && hit.isNotEmpty) return hit;
  return value.contains(' ') ? value : value.tr();
}

/// One plugin's translation tables, one per locale it ships.
///
/// The host reads every supported locale once at discovery. Resolution is
/// lazy: [resolve] and [current] read [currentAppLocaleTag], so changing the
/// app's language changes a provider's name on the next rebuild without
/// re-reading the plugin folder. A missing key falls back to the app's
/// fallback language and then to the raw value.
class PluginTranslations {
  const PluginTranslations.empty() : _byLocale = const {};

  PluginTranslations(this._byLocale);

  /// Keys are language tags (`zh-CN`) and language codes (`zh`); the values
  /// are flat message tables.
  final Map<String, Map<String, String>> _byLocale;

  bool get isEmpty => _byLocale.isEmpty;

  /// The table for the locale the app is rendering right now.
  Map<String, String> get current => forLocale(currentAppLocaleTag);

  /// The messages for [tag], merged over the app's fallback language so a
  /// partially translated plugin still reads.
  Map<String, String> forLocale(String tag) {
    final fallback =
        _byLocale[kFallbackLocale.toLanguageTag()] ??
        _byLocale[kFallbackLocale.languageCode] ??
        const <String, String>{};
    final selected = _lookup(tag);
    if (selected == null) return fallback;
    return {...fallback, ...selected};
  }

  /// A plugin key or literal text, resolved for the current locale.
  String resolve(String value) => resolvePluginText(value, current);

  Map<String, String>? _lookup(String tag) {
    final normalized = tag.replaceAll('_', '-');
    final exact = _byLocale[normalized];
    if (exact != null) return exact;
    final dash = normalized.indexOf('-');
    final language = dash < 0 ? normalized : normalized.substring(0, dash);
    return _byLocale[language];
  }
}
