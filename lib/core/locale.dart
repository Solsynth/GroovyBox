import 'package:material_ui/material_ui.dart';

/// Translations live in `assets/i18n/<language>-<COUNTRY>.json`, one file per
/// locale, matching the path declared under `flutter.assets` in pubspec.yaml.
///
/// Kept in this small file rather than in `app.dart` so the plugin runtime can
/// read the current locale without pulling the whole app configuration (and
/// its library imports) into the plugin layer.
const kTranslationsPath = 'assets/i18n';
const kSupportedLocales = [Locale('en', 'US'), Locale('zh', 'CN')];
const kFallbackLocale = Locale('en', 'US');

/// The locale the app is currently rendering, for code with no
/// [BuildContext] — the plugin runtime publishes it to JS and resolves a
/// plugin's own translation tables against it.
///
/// `main` seeds it from the saved locale before the first frame, so a plugin
/// loaded during boot already answers in the user's language. `GroovyBoxApp`
/// keeps it current when the user switches languages.
String currentAppLocaleTag = kFallbackLocale.toLanguageTag();
