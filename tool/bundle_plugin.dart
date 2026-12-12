// Validates a GroovyBox plugin folder and packages it as a marketplace-ready
// ZIP.
//
// A plugin is a folder with `manifest.json`, its JS entry and whatever icons
// and `i18n/` tables it ships. The app installs one either from a folder or
// from a ZIP whose root holds the manifest (Settings → Plugins → Install from
// ZIP…). This tool wraps the same contract the app reads, so a package it
// produces cannot fail on a rule the installer would enforce anyway:
//
//  * `id` is a reverse-domain identifier. The installer uses it verbatim as a
//    directory name, so path separators, `..` and characters Windows cannot
//    store are refused before anything is written.
//  * `version` is semver. The runtime documents it as such and the marketplace
//    sorts releases by it.
//  * `entry`, provider `icon`s and `i18n/*.json` stay inside the folder. The
//    host refuses files that link outside it, and this tool refuses them
//    earlier with a message naming the field.
//  * `permissions` are the runtime's enum values. An unknown one is a load
//    failure, not a warning.
//  * providers and their `functions` are GroovyBox's half of the contract: a
//    typo in a function name means the app answers that call with emptiness
//    forever, so it is reported instead of already packaged.
//
// The ZIP is deterministic: entries are sorted, their timestamps come from
// `SOURCE_DATE_EPOCH` when set (otherwise the newest source file), and the
// compression level is fixed. Two builds of an unchanged folder are
// byte-identical, which is what a checksum published beside a release needs.
//
// Usage:
//   dart run tool/bundle_plugin.dart plugins/kugou
//   dart run tool/bundle_plugin.dart plugins/kugou -o dist/kugou.zip --strict
//   dart run tool/bundle_plugin.dart plugins/kugou --check
//
// Exit codes: 0 packaged (or --check passed), 1 validation/package failed,
// 2 bad command line.
import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

/// The runtime's `PluginPermission` enum. A value outside this set decodes as
/// a failure in `PluginManifest.fromJson`, so the whole plugin fails to load.
const _knownPermissions = <String>{
  'eventsSubscribe',
  'commandsRegister',
  'uiRender',
  'networkInternet',
  'solarNetworkApi',
  'websocketSubscribe',
  'websocketSend',
  'sdkPostsRead',
  'sdkPostsCreate',
  'sdkChatRead',
  'sdkChatSend',
  'sdkDriveRead',
  'sdkDriveWrite',
  'sdkUserRead',
  'notify',
  'tasksSchedule',
};

/// The contract functions `plugins/README.md` documents. A provider may omit
/// `functions` to mean "all"; naming one outside this set makes `declares()`
/// answer false forever, because the app never asks for that name.
const _knownFunctions = <String>{
  'search',
  'searchCatalogue',
  'searchCatalog',
  'favouriteSongs',
  'isFavourite',
  'setFavourite',
  'similarSongs',
  'landingShelves',
  'addToLibrary',
  'editablePlaylists',
  'addToPlaylist',
  'lyricCandidates',
  'album',
  'albumSongs',
  'albums',
  'playlists',
  'playlistSongs',
  'artists',
  'artistAlbums',
  'recentlyAdded',
  'randomSongs',
  'streamUri',
  'videoUri',
  'lyrics',
  'connect',
  'qrPrepare',
  'qrPoll',
  'digest',
};

/// `PluginAuth.fromManifest` aliases every one of these to a shape.
const _authTypes = <String>{
  'none',
  'credentials',
  'password',
  'basic',
  'token',
  'apikey',
  'api_key',
  'cookie',
  'webview',
  'web_view',
  'web',
  'qr',
  'qrcode',
};

const _canonicalAuthTypes = <String, String>{
  'password': 'credentials',
  'basic': 'credentials',
  'apikey': 'token',
  'api_key': 'token',
  'web_view': 'webview',
  'web': 'webview',
  'qrcode': 'qr',
};

const _optionTypes = <String>{'choice', 'toggle', 'text'};

/// The host reads icons and `i18n` tables up to this size; a larger file is
/// silently ignored at runtime, so the packager treats it as broken.
const _maxAuxBytes = 256 * 1024;

/// A package past this size is not refused — it may be legitimate — but it is
/// worth a look before uploading it to a feed users download from.
const _largePackageBytes = 25 * 1024 * 1024;
const _largeEntryBytes = 4 * 1024 * 1024;

/// Build output and VCS/editor metadata never belong in a release package.
const _junkSegments = <String>{
  '.git',
  '.hg',
  '.svn',
  '.dart_tool',
  '.idea',
  '.vscode',
  '.gradle',
  'node_modules',
  '__MACOSX',
};

const _junkNames = <String>{
  '.DS_Store',
  'Thumbs.db',
  'desktop.ini',
  'ehthumbs.db',
};

/// Device names Windows refuses to create, even with an extension. A plugin
/// folder that packages one extracts everywhere except on Windows.
const _windowsReservedNames = <String>{
  'con',
  'prn',
  'aux',
  'nul',
  'clock\$',
  'com1',
  'com2',
  'com3',
  'com4',
  'com5',
  'com6',
  'com7',
  'com8',
  'com9',
  'lpt1',
  'lpt2',
  'lpt3',
  'lpt4',
  'lpt5',
  'lpt6',
  'lpt7',
  'lpt8',
  'lpt9',
};

/// Already-compressed formats gain little from deflate and only cost time.
const _incompressibleExtensions = <String>{
  '.png',
  '.jpg',
  '.jpeg',
  '.gif',
  '.webp',
  '.avif',
  '.mp3',
  '.aac',
  '.m4a',
  '.ogg',
  '.opus',
  '.webm',
  '.zip',
  '.gz',
  '.woff',
  '.woff2',
};

final _idPattern = RegExp(r'^[A-Za-z0-9][A-Za-z0-9._-]*$');
final _versionPattern = RegExp(
  r'^(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)'
  r'(?:-[0-9A-Za-z.-]+)?(?:\+[0-9A-Za-z.-]+)?$',
);

/// Strings that look like a plugin translation key, e.g. `plugin.name` or
/// `auth.fields.cookie.label`. Prose with a space is resolved literally by the
/// app, so only dotted lowercase keys are checked against the `i18n/` tables.
final _translationKeyPattern = RegExp(
  r'^[a-z][A-Za-z0-9_]*(?:\.[A-Za-z0-9_]+)+$',
);

void main(List<String> argv) {
  _Options options;
  try {
    options = _Options.parse(argv);
  } on _UsageException catch (error) {
    stderr.writeln('error: ${error.message}');
    stderr.writeln();
    _printUsage();
    exitCode = 2;
    return;
  }

  if (options.help) {
    _printUsage();
    return;
  }
  if (options.folder == null) {
    stderr.writeln('error: no plugin folder given');
    stderr.writeln();
    _printUsage();
    exitCode = 2;
    return;
  }

  exitCode = _run(options);
}

int _run(_Options options) {
  final report = _Report(quiet: options.quiet, verbose: options.verbose);

  final root = _resolvePluginRoot(options.folder!, report);
  if (root == null) {
    report.flush();
    return 1;
  }

  final manifest = _readManifest(root, report);
  if (manifest == null) {
    report.flush();
    return 1;
  }

  final plugin = _validateManifest(manifest, report);
  final files = _collectFiles(
    root: root,
    options: options,
    plugin: plugin,
    report: report,
  );
  _validateReferences(
    root: root,
    plugin: plugin,
    manifest: manifest,
    files: files,
    report: report,
  );
  _validateTranslations(root, manifest, plugin, files, report);
  _validatePayload(files, report);

  if (report.errors.isNotEmpty) {
    report.flush();
    stderr.writeln();
    stderr.writeln(
      'Not packaged: fix the ${_count(report.errors.length, 'error')} above.',
    );
    return 1;
  }
  if (options.strict && report.warnings.isNotEmpty) {
    report.flush();
    stderr.writeln();
    stderr.writeln(
      'Not packaged: --strict and ${_count(report.warnings.length, 'warning')}.',
    );
    return 1;
  }
  if (options.checkOnly) {
    report.flush();
    stdout.writeln(
      'Valid: ${plugin.name} (${plugin.id} ${plugin.version}) — '
      '${_count(files.length, 'file')} ready to package.',
    );
    return 0;
  }

  final output = options.output ?? _defaultOutput(plugin);
  final result = _writePackage(files: files, output: output, report: report);
  report.flush();
  if (result == null) {
    stderr.writeln();
    stderr.writeln('Not packaged.');
    return 1;
  }

  stdout.writeln();
  stdout.writeln(
    'Packaged ${plugin.name} (${plugin.id} ${plugin.version}, '
    '${_count(plugin.providers.length, 'provider')})',
  );
  stdout.writeln(
    '  ${_count(files.length, 'file')} · '
    '${_formatBytes(result.sourceBytes)} → '
    '${_formatBytes(result.zipBytes.length)}'
    '${result.savedPercent > 0 ? ' (${result.savedPercent}% smaller)' : ''}',
  );
  stdout.writeln('  ${_displayPath(output)}');
  stdout.writeln('  sha256 ${result.sha256}');
  if (options.checksum) {
    final checksumFile = File('$output.sha256');
    try {
      checksumFile.writeAsStringSync(
        '${result.sha256}  ${p.basename(output)}\n',
      );
      stdout.writeln('  ${_displayPath(checksumFile.path)}');
    } on FileSystemException catch (error) {
      stderr.writeln(
        'warning: could not write ${checksumFile.path}: ${error.message}',
      );
    }
  }
  return 0;
}

/// The folder that actually holds `manifest.json`.
///
/// The ZIP installer also accepts a package wrapped in one folder, so a source
/// folder shaped that way is accepted here too rather than making the author
/// flatten a working directory first.
Directory? _resolvePluginRoot(String path, _Report report) {
  final directory = Directory(p.absolute(path));
  if (!directory.existsSync()) {
    report.error('folder does not exist: $path');
    return null;
  }
  if (File(p.join(directory.path, 'manifest.json')).existsSync()) {
    return directory;
  }

  final List<FileSystemEntity> entries;
  try {
    entries = directory.listSync();
  } on FileSystemException catch (error) {
    report.error('could not read $path: ${error.message}');
    return null;
  }
  final candidates = entries
      .whereType<Directory>()
      .where((child) => File(p.join(child.path, 'manifest.json')).existsSync())
      .toList();
  if (candidates.length == 1) {
    report.info(
      'no manifest.json at the folder root; packaging the single wrapped '
      'folder "${p.basename(candidates.single.path)}"',
    );
    return candidates.single;
  }
  if (candidates.isEmpty) {
    report.error('no manifest.json in $path');
  } else {
    report.error(
      'no manifest.json at the folder root, and '
      '${_count(candidates.length, 'subfolder')} have one; pick the plugin '
      'folder itself',
    );
  }
  return null;
}

Map<String, dynamic>? _readManifest(Directory root, _Report report) {
  final file = File(p.join(root.path, 'manifest.json'));
  final List<int> bytes;
  try {
    bytes = file.readAsBytesSync();
  } on FileSystemException catch (error) {
    report.error('could not read manifest.json: ${error.message}');
    return null;
  }

  // A UTF-8 BOM is legal in a hand-edited file but not part of JSON; strip it
  // so an editor that adds one does not turn into "invalid JSON" here.
  final String text;
  try {
    text = utf8.decode(bytes, allowMalformed: false);
  } on FormatException {
    report.error('manifest.json is not valid UTF-8');
    return null;
  }
  final json = text.startsWith('\uFEFF') ? text.substring(1) : text;
  if (json.trim().isEmpty) {
    report.error('manifest.json is empty');
    return null;
  }

  final Object? decoded;
  try {
    decoded = jsonDecode(json);
  } on FormatException catch (error) {
    report.error('manifest.json is not valid JSON: ${error.message}');
    return null;
  }
  if (decoded is! Map) {
    report.error('manifest.json must hold a JSON object at the root');
    return null;
  }
  return decoded.map((key, value) => MapEntry('$key', value));
}

_Plugin _validateManifest(Map<String, dynamic> manifest, _Report report) {
  final plugin = _Plugin();

  final id = _nonEmpty(manifest['id']);
  if (id == null) {
    report.error('manifest "id" must be a non-empty string');
  } else if (!_idPattern.hasMatch(id) || id.split('.').any((s) => s.isEmpty)) {
    report.error(
      'manifest "id" "$id" must contain only letters, digits, ".", "_" and '
      '"-", with non-empty dot-separated segments',
    );
  } else {
    if (!id.contains('.')) {
      report.warn(
        'manifest "id" "$id" is not reverse-domain '
        '(e.g. "com.example.myplugin"); ids share one namespace',
      );
    }
    if (_windowsReservedNames.contains(id.split('.').first.toLowerCase())) {
      report.error(
        'manifest "id" "$id" starts with a Windows reserved device name; the '
        'app cannot create its plugin folder there',
      );
    }
    plugin.id = id;
  }

  final name = _nonEmpty(manifest['name']);
  if (name == null) {
    report.error('manifest "name" must be a non-empty string');
  } else {
    plugin.name = name;
  }

  final version = _nonEmpty(manifest['version']);
  if (version == null) {
    report.error('manifest "version" must be a non-empty string');
  } else if (!_versionPattern.hasMatch(version)) {
    report.error(
      'manifest "version" "$version" is not semver (expected MAJOR.MINOR.PATCH)',
    );
  } else {
    plugin.version = version;
  }

  final entryRaw = manifest['entry'];
  var entry = 'main.js';
  if (entryRaw == null) {
    report.info('manifest omits "entry"; using the runtime default "main.js"');
  } else if (_nonEmpty(entryRaw) case final declared?) {
    entry = declared;
  } else {
    report.error('manifest "entry" must be a non-empty string');
  }
  final safeEntry = _safeRelative(entry);
  if (safeEntry == null) {
    report.error(
      'manifest "entry" "$entry" must be a relative path inside the plugin '
      'folder, written with "/"',
    );
  } else {
    plugin.entry = safeEntry;
    if (!const {'.js', '.mjs'}.contains(p.extension(safeEntry).toLowerCase())) {
      report.warn(
        'manifest "entry" "$safeEntry" is not a .js file; the runtime '
        'evaluates it as JavaScript',
      );
    }
  }

  final author = manifest['author'];
  if (author != null && author is! String) {
    report.error('manifest "author" must be a string');
  }
  final description = manifest['description'];
  if (description != null && description is! String) {
    report.error('manifest "description" must be a string');
  }
  final homepage = manifest['homepage'];
  if (homepage != null) {
    if (homepage is! String || Uri.tryParse(homepage)?.hasScheme != true) {
      report.warn('manifest "homepage" should be an absolute URL');
    }
  }
  final icon = manifest['icon'];
  if (icon != null && icon is! String) {
    report.error(
      'manifest "icon" is a Material Symbols name and must be a string',
    );
  } else if (icon is String &&
      (icon.contains('/') || icon.toLowerCase().endsWith('.svg'))) {
    report.warn(
      'manifest "icon" is a Material Symbols name, not a file; put a '
      'provider mark in the provider\'s own "icon"',
    );
  }
  final background = manifest['background'];
  if (background != null && background is! bool) {
    report.error('manifest "background" must be true or false');
  }

  _validatePermissions(manifest['permissions'], report);
  _validateProviders(manifest['providers'], plugin, report);
  return plugin;
}

void _validatePermissions(Object? raw, _Report report) {
  if (raw == null) return;
  if (raw is! List) {
    report.error('manifest "permissions" must be an array');
    return;
  }
  final seen = <String>{};
  for (final value in raw) {
    if (value is! String || value.isEmpty) {
      report.error('manifest "permissions" entries must be strings');
      continue;
    }
    if (!_knownPermissions.contains(value)) {
      report.error(
        'unknown permission "$value"; the runtime only knows '
        '${_knownPermissions.join(', ')}',
      );
    }
    if (!seen.add(value)) {
      report.warn('duplicate permission "$value"');
    }
  }
}

void _validateProviders(Object? raw, _Plugin plugin, _Report report) {
  if (raw == null) {
    report.warn(
      'manifest has no "providers" array; the plugin installs but adds no '
      'library to the app',
    );
    return;
  }
  if (raw is! List) {
    report.error('manifest "providers" must be an array');
    return;
  }
  if (raw.isEmpty) {
    report.warn('manifest "providers" is empty; the plugin adds no library');
    return;
  }

  final seen = <String>{};
  for (var index = 0; index < raw.length; index++) {
    final entry = raw[index];
    if (entry is! Map) {
      report.error('providers[$index] must be an object');
      continue;
    }
    final provider = entry.map((key, value) => MapEntry('$key', value));
    final id = _nonEmpty(provider['id']);
    if (id == null) {
      report.error('providers[$index] "id" must be a non-empty string');
      continue;
    }
    if (!seen.add(id)) {
      report.error('duplicate provider id "$id"; the app drops the second one');
      continue;
    }
    if (id.contains('/') || id.contains(r'\') || id == '.' || id == '..') {
      report.error('provider id "$id" must not contain path separators');
    }

    final name = _nonEmpty(provider['name']);
    if (name == null) {
      report.warn(
        'providers[$index] ("$id") has no "name"; the app shows the id',
      );
    }

    _validateBool(
      provider['requiresAuth'],
      'providers[$index].requiresAuth',
      report,
    );
    _validateBool(provider['streaming'], 'providers[$index].streaming', report);

    final functions = _validateFunctions(provider['functions'], id, report);
    _validateIcon(provider, index, report);
    _validateAuth(provider['auth'], id, index, functions, report);
    _validateOptions(provider['options'], id, report);

    final weight = provider['lyricsWeight'];
    if (weight != null && weight is! num) {
      report.error('providers[$index].lyricsWeight must be a number');
    } else if (weight is num && weight < 0) {
      report.warn('providers[$index].lyricsWeight is negative');
    }
    final origin = provider['lyricsOrigin'];
    if (origin != null && _nonEmpty(origin) == null) {
      report.error('providers[$index].lyricsOrigin must be a non-empty string');
    }

    plugin.providers.add(id);
  }
}

Set<String> _validateFunctions(Object? raw, String providerId, _Report report) {
  if (raw == null) return const {};
  if (raw is! List) {
    report.error('provider "$providerId" "functions" must be an array');
    return const {};
  }
  final functions = <String>{};
  for (final value in raw) {
    if (value is! String || value.isEmpty) {
      report.error(
        'provider "$providerId" "functions" entries must be strings',
      );
      continue;
    }
    if (!_knownFunctions.contains(value)) {
      report.warn(
        'provider "$providerId" names unknown function "$value"; the app never '
        'calls it',
      );
    }
    if (!functions.add(value)) {
      report.warn('provider "$providerId" lists "$value" twice in "functions"');
    }
  }
  return functions;
}

void _validateIcon(Map provider, int index, _Report report) {
  final declaredPath = provider['icon'];
  if (declaredPath != null && _nonEmpty(declaredPath) == null) {
    report.error(
      'providers[$index].icon must be a non-empty path to an SVG in the folder',
    );
  }
  final inline = provider['iconSvg'];
  if (inline != null) {
    if (_nonEmpty(inline) == null) {
      report.error('providers[$index].iconSvg must be a non-empty SVG string');
    } else if (inline is String && !inline.contains('<svg')) {
      report.warn(
        'providers[$index].iconSvg does not contain an <svg> element',
      );
    }
  }
}

void _validateAuth(
  Object? raw,
  String providerId,
  int index,
  Set<String> functions,
  _Report report,
) {
  if (raw == null) return;
  if (raw is! Map) {
    report.error('provider "$providerId" "auth" must be an object');
    return;
  }

  final declared = _nonEmpty(raw['type'])?.toLowerCase();
  if (declared != null && !_authTypes.contains(declared)) {
    report.error(
      'provider "$providerId" auth type "$declared" is unknown; use '
      'none, credentials, token, cookie, webview or qr',
    );
    return;
  }
  final type = declared == null
      ? null
      : (_canonicalAuthTypes[declared] ?? declared);
  if (declared != null && _canonicalAuthTypes.containsKey(declared)) {
    report.info(
      'provider "$providerId" auth type "$declared" is an alias for '
      '"$type"; prefer the canonical spelling',
    );
  }

  if (type == 'webview') {
    final url = _nonEmpty(raw['url']);
    if (url == null) {
      report.error(
        'provider "$providerId" uses webview auth without an "url"; the app '
        'falls back to a cookie field',
      );
    } else {
      final uri = Uri.tryParse(url);
      if (uri == null ||
          !(uri.isScheme('http') || uri.isScheme('https')) ||
          uri.host.isEmpty) {
        report.error(
          'provider "$providerId" webview "url" must be an absolute http(s) '
          'URL',
        );
      }
    }
    final targetHost = _nonEmpty(raw['targetHost']);
    if (targetHost == null &&
        (url == null || Uri.tryParse(url)?.host.isEmpty == true)) {
      report.error(
        'provider "$providerId" webview auth needs "targetHost" when "url" '
        'has no host',
      );
    }
    final cookies = raw['requiredCookies'] ?? raw['cookies'];
    if (cookies != null) {
      if (cookies is! List) {
        report.error(
          'provider "$providerId" "requiredCookies" must be an array',
        );
      } else {
        for (final cookie in cookies) {
          if (_nonEmpty(cookie) == null) {
            report.error(
              'provider "$providerId" "requiredCookies" entries must be '
              'non-empty strings',
            );
          }
        }
      }
    }
  }

  if (type == 'qr') {
    final prepare = _nonEmpty(raw['prepare']) ?? 'qrPrepare';
    final poll = _nonEmpty(raw['poll']) ?? 'qrPoll';
    if (functions.isNotEmpty) {
      if (!functions.contains(prepare)) {
        report.error(
          'provider "$providerId" QR prepare function "$prepare" is not in '
          '"functions"',
        );
      }
      if (!functions.contains(poll)) {
        report.error(
          'provider "$providerId" QR poll function "$poll" is not in '
          '"functions"',
        );
      }
    }
  }

  _validateFields(raw['fields'], providerId, report);
  final address = raw['address'];
  if (address != null && address is! Map) {
    report.error('provider "$providerId" auth "address" must be an object');
  } else if (address is Map) {
    if (_nonEmpty(address['key']) == null) {
      report.warn(
        'provider "$providerId" auth address has no "key"; defaults to '
        '"bridge"',
      );
    }
    if (_nonEmpty(address['label']) == null) {
      report.warn(
        'provider "$providerId" auth address has no "label"; the app uses its '
        'own "Server address" string',
      );
    }
  }
}

void _validateFields(Object? raw, String providerId, _Report report) {
  if (raw == null) return;
  if (raw is! List) {
    report.error('provider "$providerId" auth "fields" must be an array');
    return;
  }
  final seen = <String>{};
  for (var index = 0; index < raw.length; index++) {
    final field = raw[index];
    if (field is! Map) {
      report.error(
        'provider "$providerId" auth fields[$index] must be an object',
      );
      continue;
    }
    final key = _nonEmpty(field['key']);
    if (key == null) {
      report.error(
        'provider "$providerId" auth fields[$index] "key" must be a non-empty '
        'string',
      );
    } else if (!seen.add(key)) {
      report.error('provider "$providerId" repeats auth field key "$key"');
    }
    if (_nonEmpty(field['label']) == null) {
      report.error(
        'provider "$providerId" auth fields[$index] "label" must be a '
        'non-empty string',
      );
    }
    _validateBool(field['secret'], 'auth field "$key".secret', report);
    _validateBool(field['required'], 'auth field "$key".required', report);
  }
}

void _validateOptions(Object? raw, String providerId, _Report report) {
  if (raw == null) return;
  if (raw is! List) {
    report.error('provider "$providerId" "options" must be an array');
    return;
  }
  final seen = <String>{};
  for (var index = 0; index < raw.length; index++) {
    final option = raw[index];
    if (option is! Map) {
      report.error('provider "$providerId" options[$index] must be an object');
      continue;
    }
    final key = _nonEmpty(option['key']);
    if (key == null) {
      report.error(
        'provider "$providerId" options[$index] "key" must be a non-empty '
        'string',
      );
    } else if (!seen.add(key)) {
      report.error('provider "$providerId" repeats option key "$key"');
    }
    if (_nonEmpty(option['label']) == null) {
      report.error(
        'provider "$providerId" options[$index] "label" must be a non-empty '
        'string',
      );
    }

    final type = _nonEmpty(option['type']);
    if (type != null && !_optionTypes.contains(type)) {
      report.warn(
        'provider "$providerId" option "$key" has unknown type "$type"; the '
        'app draws it as a choice',
      );
    }

    final choices = option['choices'];
    final values = <String>{};
    if (choices != null && choices is! List) {
      report.error(
        'provider "$providerId" option "$key" choices must be an array',
      );
    } else if (choices is List) {
      for (var choiceIndex = 0; choiceIndex < choices.length; choiceIndex++) {
        final choice = choices[choiceIndex];
        if (choice is! Map) {
          report.error(
            'provider "$providerId" option "$key" choices[$choiceIndex] must '
            'be an object',
          );
          continue;
        }
        final value = _nonEmpty(choice['value']);
        if (value == null) {
          report.error(
            'provider "$providerId" option "$key" choices[$choiceIndex] has no '
            '"value"',
          );
        } else {
          values.add(value);
        }
        if (_nonEmpty(choice['label']) == null) {
          report.error(
            'provider "$providerId" option "$key" choices[$choiceIndex] has no '
            '"label"',
          );
        }
      }
    }

    final defaultValue = option['default'];
    if (defaultValue != null && defaultValue is! String) {
      report.warn(
        'provider "$providerId" option "$key" "default" should be a string; '
        'the app stores option values as strings',
      );
    } else if (defaultValue is String &&
        values.isNotEmpty &&
        !values.contains(defaultValue)) {
      report.warn(
        'provider "$providerId" option "$key" default "$defaultValue" is not '
        'one of its choices',
      );
    }
  }
}

void _validateBool(Object? value, String label, _Report report) {
  if (value != null && value is! bool) {
    report.error('$label must be true or false');
  }
}

/// Every shippable file under [root], keyed by its forward-slash relative
/// path. Junk is skipped (and reported in verbose mode); symlinks are an
/// error because a package that only works on the machine that built it is
/// not distributable.
Map<String, _SourceFile> _collectFiles({
  required Directory root,
  required _Options options,
  required _Plugin plugin,
  required _Report report,
}) {
  final files = <String, _SourceFile>{};
  final excludes = _GlobSet(options.excludes);
  final caseInsensitive = <String, String>{};
  final output =
      options.output ?? (options.checkOnly ? null : _defaultOutput(plugin));
  final outputAbsolute = output == null ? null : p.absolute(output);

  final List<FileSystemEntity> entities;
  try {
    entities = root.listSync(recursive: true, followLinks: false);
  } on FileSystemException catch (error) {
    report.error('could not list ${root.path}: ${error.message}');
    return files;
  }
  entities.sort((a, b) => a.path.compareTo(b.path));
  for (final entity in entities) {
    final relative = _relativePath(root.path, entity.path);
    if (relative == null) {
      report.error('could not resolve ${entity.path} inside ${root.path}');
      continue;
    }

    if (entity is Link) {
      report.error(
        'symbolic link "$relative" is not portable; replace it with the file '
        'it points to',
      );
      continue;
    }
    if (entity is! File) continue;

    if (outputAbsolute != null &&
        p.equals(p.absolute(entity.path), outputAbsolute)) {
      report.info('skipping the output package itself: $relative');
      continue;
    }
    if (_isSecretFile(relative)) {
      report.warn(
        'skipping "$relative": environment files usually hold local secrets, '
        'and a plugin cannot read them at runtime anyway',
      );
      continue;
    }
    if (_isJunk(relative)) {
      report.verboseLog('skipping build/VCS metadata: $relative');
      continue;
    }
    if (excludes.matches(relative)) {
      report.verboseLog('skipping --exclude match: $relative');
      continue;
    }
    if (relative.contains(r'\')) {
      report.error('"$relative" uses a backslash; ZIP paths must use "/"');
      continue;
    }
    if (_hasControlCharacters(relative)) {
      report.error('"$relative" contains control characters');
      continue;
    }
    if (_hasWindowsUnsafeName(relative)) {
      report.warn(
        '"$relative" uses a character or reserved name Windows cannot store; '
        'the package may not extract there',
      );
    }

    final lower = relative.toLowerCase();
    final existing = caseInsensitive[lower];
    if (existing != null) {
      report.warn(
        '"$relative" and "$existing" differ only by case; they collide on '
        'case-insensitive filesystems',
      );
    } else {
      caseInsensitive[lower] = relative;
    }

    if (relative.startsWith('.') || relative.contains('/.')) {
      report.warn(
        'ships hidden file "$relative"; make sure it holds no secrets or '
        'editor state',
      );
    }

    final file = entity;
    files[relative] = _SourceFile(
      relative: relative,
      file: file,
      length: file.lengthSync(),
    );
  }

  // The manifest is the one file the installer requires; an exclusion glob
  // that happened to match it would otherwise build a package the app refuses.
  if (!files.containsKey('manifest.json')) {
    report.error(
      'manifest.json is missing from the packaged files; check --exclude',
    );
  }
  return files;
}

/// Checks the paths the manifest declares against the files that survived the
/// walk, so an excluded or traversing path fails with the field that named it.
void _validateReferences({
  required Directory root,
  required _Plugin plugin,
  required Map<String, dynamic> manifest,
  required Map<String, _SourceFile> files,
  required _Report report,
}) {
  if (plugin.entry.isNotEmpty) {
    _requireFile(
      root: root,
      relative: plugin.entry,
      label: 'manifest "entry"',
      files: files,
      report: report,
      maxBytes: _largeEntryBytes,
      tooLargeIsWarning: true,
    );
  }

  final providers = manifest['providers'];
  if (providers is! List) return;
  for (var index = 0; index < providers.length; index++) {
    final entry = providers[index];
    if (entry is! Map) continue;
    final declared = _nonEmpty(entry['icon']);
    if (declared == null) continue;
    final safe = _safeRelative(declared);
    if (safe == null) {
      report.error(
        'providers[$index].icon "$declared" must be a relative path inside '
        'the plugin folder, written with "/"',
      );
      continue;
    }
    if (p.extension(safe).toLowerCase() != '.svg') {
      report.warn(
        'providers[$index].icon "$safe" does not end in .svg; the host reads '
        'it as SVG text anyway',
      );
    }
    _requireFile(
      root: root,
      relative: safe,
      label: 'providers[$index].icon',
      files: files,
      report: report,
      maxBytes: _maxAuxBytes,
      tooLargeIsWarning: false,
    );
  }
}

void _requireFile({
  required Directory root,
  required String relative,
  required String label,
  required Map<String, _SourceFile> files,
  required _Report report,
  required int maxBytes,
  required bool tooLargeIsWarning,
}) {
  final file = files[relative];
  if (file == null) {
    final location = p.join(root.path, relative);
    if (File(location).existsSync()) {
      report.error('$label "$relative" is excluded from the package');
    } else if (Directory(location).existsSync()) {
      report.error('$label "$relative" is a directory, not a file');
    } else {
      report.error('$label "$relative" does not exist in the plugin folder');
    }
    return;
  }
  if (file.length > maxBytes) {
    final message =
        '$label "$relative" is ${_formatBytes(file.length)}, past the host\'s '
        '${_formatBytes(maxBytes)} read limit';
    if (tooLargeIsWarning) {
      report.warn(message);
    } else {
      report.error(message);
    }
  }
}

/// Validates `i18n/*.json`, reports referenced keys no table defines, and
/// resolves the display name for the summary the way the app resolves it.
void _validateTranslations(
  Directory root,
  Map<String, dynamic> manifest,
  _Plugin plugin,
  Map<String, _SourceFile> files,
  _Report report,
) {
  final directory = Directory(p.join(root.path, 'i18n'));
  final allKeys = <String>{};
  final englishKeys = <String>{};
  final anyMessages = <String, String>{};
  final englishMessages = <String, String>{};
  var sawTable = false;
  final referenced = _referencedTranslationKeys(manifest);

  if (directory.existsSync()) {
    final List<FileSystemEntity> entries;
    try {
      entries = directory.listSync()..sort((a, b) => a.path.compareTo(b.path));
    } on FileSystemException catch (error) {
      report.error('could not read i18n/: ${error.message}');
      return;
    }
    for (final entity in entries) {
      if (entity is! File) continue;
      final name = p.basename(entity.path);
      if (!name.endsWith('.json')) {
        report.warn('i18n/$name is not a .json translation table; ignored');
        continue;
      }
      if (!RegExp(r'^[a-z]{2}(-[A-Za-z]{2,4})?\.json$').hasMatch(name)) {
        report.warn(
          'i18n/$name does not look like a locale tag (e.g. en.json, '
          'zh-CN.json)',
        );
      }
      final relative = _relativePath(root.path, entity.path);
      if (relative == null || !files.containsKey(relative)) continue;

      final Object? decoded;
      try {
        final text = entity.readAsStringSync();
        decoded = jsonDecode(
          text.startsWith('\uFEFF') ? text.substring(1) : text,
        );
      } on FormatException catch (error) {
        report.error('i18n/$name is not valid JSON: ${error.message}');
        continue;
      } on FileSystemException catch (error) {
        report.error('could not read i18n/$name: ${error.message}');
        continue;
      }
      if (decoded is! Map) {
        report.error('i18n/$name must hold a JSON object');
        continue;
      }
      final messages = <String, String>{};
      _flattenMessages('', decoded, messages);
      if (messages.isEmpty) {
        report.warn('i18n/$name defines no messages');
      }
      sawTable = true;
      allKeys.addAll(messages.keys);
      anyMessages.addAll(messages);
      if (name == 'en.json' || name == 'en-US.json') {
        englishKeys.addAll(messages.keys);
        englishMessages.addAll(messages);
      }
    }
  }

  // The summary reads like a person wrote the plugin: use the same fallback
  // the app resolves against, then any locale, then the raw key.
  if (_translationKeyPattern.hasMatch(plugin.name)) {
    final resolved = englishMessages[plugin.name] ?? anyMessages[plugin.name];
    if (resolved != null) plugin.name = resolved;
  }

  for (final key in referenced) {
    if (!sawTable) {
      report.warn(
        'manifest references translation key "$key" but the plugin ships no '
        'i18n/ table; the app shows the key',
      );
    } else if (!allKeys.contains(key)) {
      report.warn(
        'manifest references translation key "$key" but no i18n/*.json '
        'defines it',
      );
    } else if (englishKeys.isNotEmpty && !englishKeys.contains(key)) {
      report.warn(
        'translation key "$key" is missing from the English fallback',
      );
    }
  }
}

/// The strings in a manifest the app resolves through a plugin's own table.
Set<String> _referencedTranslationKeys(Map<String, dynamic> manifest) {
  final keys = <String>{};
  void add(Object? value) {
    final text = _nonEmpty(value);
    if (text != null && _translationKeyPattern.hasMatch(text)) keys.add(text);
  }

  add(manifest['name']);
  add(manifest['description']);

  final providers = manifest['providers'];
  if (providers is! List) return keys;
  for (final entry in providers) {
    if (entry is! Map) continue;
    add(entry['name']);

    final auth = entry['auth'];
    if (auth is Map) {
      add(auth['note']);
      add(auth['prompt']);
      final address = auth['address'];
      if (address is Map) {
        add(address['label']);
        add(address['hint']);
      }
      final fields = auth['fields'];
      if (fields is List) {
        for (final field in fields) {
          if (field is! Map) continue;
          add(field['label']);
          add(field['hint']);
        }
      }
    }

    final options = entry['options'];
    if (options is List) {
      for (final option in options) {
        if (option is! Map) continue;
        add(option['label']);
        add(option['description']);
        final choices = option['choices'];
        if (choices is List) {
          for (final choice in choices) {
            if (choice is Map) add(choice['label']);
          }
        }
      }
    }
  }
  return keys;
}

void _flattenMessages(String prefix, Map raw, Map<String, String> into) {
  for (final entry in raw.entries) {
    final key = prefix.isEmpty ? '${entry.key}' : '$prefix.${entry.key}';
    final value = entry.value;
    if (value is Map) {
      _flattenMessages(key, value, into);
    } else if (value is String) {
      into[key] = value;
    } else if (value != null) {
      into[key] = '$value';
    }
  }
}

void _validatePayload(Map<String, _SourceFile> files, _Report report) {
  var total = 0;
  for (final file in files.values) {
    total += file.length;
    if (file.length > _largePackageBytes) {
      report.warn(
        '"${file.relative}" alone is ${_formatBytes(file.length)}; consider '
        'fetching it at runtime instead',
      );
    }
  }
  if (total > _largePackageBytes) {
    report.warn(
      'package is ${_formatBytes(total)} before compression; the marketplace '
      'row shows that download size',
    );
  }
  if (files.length > 2000) {
    report.warn(
      '${_count(files.length, 'file')} is a lot for a plugin; check the '
      'exclusion rules',
    );
  }
}

_PackageResult? _writePackage({
  required Map<String, _SourceFile> files,
  required String output,
  required _Report report,
}) {
  final sorted = files.values.toList()
    ..sort((a, b) => a.relative.compareTo(b.relative));

  final modified = _packageTime(sorted);
  final archive = Archive();
  var sourceBytes = 0;
  for (final file in sorted) {
    final List<int> bytes;
    try {
      bytes = file.file.readAsBytesSync();
    } on FileSystemException catch (error) {
      report.error('could not read ${file.relative}: ${error.message}');
      return null;
    }
    sourceBytes += bytes.length;
    final entry = ArchiveFile.bytes(file.relative, bytes);
    entry.lastModTime = modified;
    if (_incompressibleExtensions.contains(
      p.extension(file.relative).toLowerCase(),
    )) {
      entry.compression = CompressionType.none;
    }
    archive.addFile(entry);
  }

  final List<int> zipBytes;
  try {
    zipBytes = ZipEncoder().encode(
      archive,
      level: DeflateLevel.bestCompression,
    );
  } catch (error) {
    report.error('could not encode the ZIP: $error');
    return null;
  }

  final target = File(output);
  try {
    target.parent.createSync(recursive: true);
    target.writeAsBytesSync(zipBytes, flush: true);
  } on FileSystemException catch (error) {
    report.error('could not write $output: ${error.message}');
    return null;
  }

  final ratio = sourceBytes == 0
      ? 0
      : ((1 - zipBytes.length / sourceBytes) * 100).round();
  return _PackageResult(
    zipBytes: zipBytes,
    sourceBytes: sourceBytes,
    sha256: sha256.convert(zipBytes).toString(),
    savedPercent: ratio,
  );
}

/// The timestamp every entry carries.
///
/// `SOURCE_DATE_EPOCH` is the reproducible-builds convention. Without it, the
/// newest source mtime is still stable across rebuilds of an unchanged folder;
/// ZIP dates cannot go before 1980, so clamp.
int _packageTime(List<_SourceFile> files) {
  final epoch = int.tryParse(Platform.environment['SOURCE_DATE_EPOCH'] ?? '');
  var seconds = epoch;
  if (seconds == null) {
    var newest = 0;
    for (final file in files) {
      final value = file.file.lastModifiedSync().millisecondsSinceEpoch ~/ 1000;
      if (value > newest) newest = value;
    }
    seconds = newest;
  }
  const firstZipSecond = 315532800; // 1980-01-01T00:00:00Z
  const lastZipSecond = 4354819199; // 2107-12-31T23:59:59Z
  if (seconds < firstZipSecond) return firstZipSecond;
  if (seconds > lastZipSecond) return lastZipSecond;
  return seconds;
}

String _defaultOutput(_Plugin plugin) =>
    p.join('dist', '${plugin.id}-${plugin.version}.zip');

/// `path.relative` is platform-shaped; ZIP entries and exclusions are not.
String? _relativePath(String root, String path) {
  final relative = p.relative(path, from: root);
  if (relative == '.' || p.isAbsolute(relative)) return null;
  // Split on the platform separator, then join with "/". Replacing all
  // backslashes would rewrite a literal one in a Unix filename, and that
  // file would then be packaged under a name that does not exist.
  final normalized = p.posix.normalize(p.split(relative).join('/'));
  if (normalized == '..' || normalized.startsWith('../')) return null;
  return normalized;
}

/// A path the host may read: relative, inside the folder, `/`-separated.
String? _safeRelative(String value) {
  if (value.isEmpty || value.contains('\u0000')) return null;
  if (value.contains(r'\')) return null;
  final normalized = p.posix.normalize(value);
  if (p.posix.isAbsolute(normalized)) return null;
  if (normalized == '.' || normalized == '..') return null;
  if (normalized.split('/').contains('..')) return null;
  return normalized;
}

bool _isJunk(String relative) {
  final segments = relative.split('/');
  if (segments.any(_junkSegments.contains)) return true;
  final name = segments.last;
  if (_junkNames.contains(name)) return true;
  if (name.startsWith('._')) return true; // AppleDouble resource fork
  return name.endsWith('.log') ||
      name.endsWith('.tmp') ||
      name.endsWith('.swp') ||
      name.endsWith('.swo') ||
      name.endsWith('~');
}

/// Environment files are local state, not package content. `.env.example`
/// and its siblings are templates meant to be shared, so they stay.
bool _isSecretFile(String relative) {
  final name = relative.split('/').last;
  if (name == '.env') return true;
  if (!name.startsWith('.env.')) return false;
  return !const {
    'example',
    'sample',
    'template',
  }.contains(name.substring('.env.'.length));
}

bool _hasControlCharacters(String value) =>
    value.codeUnits.any((unit) => unit < 0x20 || unit == 0x7f);

bool _hasWindowsUnsafeName(String relative) {
  if (relative.contains(RegExp(r'[<>:"|?*]'))) return true;
  for (final segment in relative.split('/')) {
    if (segment.endsWith(' ') || segment.endsWith('.')) return true;
    final base = segment.split('.').first.toLowerCase();
    if (_windowsReservedNames.contains(base)) return true;
  }
  return false;
}

String? _nonEmpty(Object? value) {
  if (value is! String) return null;
  final trimmed = value.trim();
  return trimmed.isEmpty ? null : trimmed;
}

String _count(int value, String noun) =>
    '$value ${value == 1 ? noun : '${noun}s'}';

/// A path as the user typed it when it is under the working directory, and
/// absolute when it is not: `../../../private/...` is noise, not useful.
String _displayPath(String path) {
  final relative = p.relative(path);
  return relative.startsWith('..') ? p.absolute(path) : relative;
}

String _formatBytes(int bytes) {
  if (bytes < 1024) return '$bytes B';
  final units = ['KB', 'MB', 'GB'];
  var size = bytes / 1024;
  var unit = 0;
  while (size >= 1024 && unit < units.length - 1) {
    size /= 1024;
    unit++;
  }
  final digits = size >= 10 ? 0 : 1;
  return '${size.toStringAsFixed(digits)} ${units[unit]}';
}

void _printUsage() {
  stdout.writeln('''
Validates a GroovyBox plugin folder and bundles it into a distributable ZIP.

Usage: dart run tool/bundle_plugin.dart <plugin-folder> [options]

Options:
  -o, --output <path>   Write the ZIP here (default: dist/<id>-<version>.zip)
  -c, --check           Validate only; write no file
      --strict          Treat warnings as failures
      --checksum        Also write <zip>.sha256 in sha256sum format
      --exclude <glob>  Skip matching files (repeatable; * and ** supported)
  -v, --verbose         List skipped files
  -q, --quiet           Suppress informational lines
  -h, --help            Show this help

The ZIP holds the plugin at its root, with manifest.json, which is the shape
the app's Settings → Plugins → Install from ZIP… and the marketplace expect.
Builds are deterministic: SOURCE_DATE_EPOCH sets entry timestamps when present.

Examples:
  dart run tool/bundle_plugin.dart plugins/kugou
  dart run tool/bundle_plugin.dart plugins/netease --check --strict
  dart run tool/bundle_plugin.dart plugins/ytmusic -o dist/ytmusic-plugin.zip
''');
}

class _Plugin {
  String id = '';
  String name = '(unnamed plugin)';
  String version = '';
  String entry = '';
  final List<String> providers = [];
}

class _SourceFile {
  const _SourceFile({
    required this.relative,
    required this.file,
    required this.length,
  });

  final String relative;
  final File file;
  final int length;
}

class _PackageResult {
  const _PackageResult({
    required this.zipBytes,
    required this.sourceBytes,
    required this.sha256,
    required this.savedPercent,
  });

  final List<int> zipBytes;
  final int sourceBytes;
  final String sha256;
  final int savedPercent;
}

class _Report {
  _Report({required this.quiet, required this.verbose});

  final bool quiet;
  final bool verbose;
  final List<String> errors = [];
  final List<String> warnings = [];
  final List<String> infos = [];

  void error(String message) => errors.add(message);

  void warn(String message) => warnings.add(message);

  void info(String message) {
    if (!quiet) infos.add(message);
  }

  void verboseLog(String message) {
    if (verbose) infos.add(message);
  }

  void flush() {
    for (final message in infos) {
      stdout.writeln(message);
    }
    for (final message in warnings) {
      stderr.writeln('warning: $message');
    }
    for (final message in errors) {
      stderr.writeln('error: $message');
    }
  }
}

class _Options {
  const _Options({
    this.folder,
    this.output,
    this.checkOnly = false,
    this.strict = false,
    this.checksum = false,
    this.verbose = false,
    this.quiet = false,
    this.help = false,
    this.excludes = const [],
  });

  final String? folder;
  final String? output;
  final bool checkOnly;
  final bool strict;
  final bool checksum;
  final bool verbose;
  final bool quiet;
  final bool help;
  final List<String> excludes;

  factory _Options.parse(List<String> argv) {
    String? folder;
    String? output;
    var checkOnly = false;
    var strict = false;
    var checksum = false;
    var verbose = false;
    var quiet = false;
    var help = false;
    final excludes = <String>[];

    for (var index = 0; index < argv.length; index++) {
      final arg = argv[index];
      String valueOf(String name) {
        if (index + 1 >= argv.length) {
          throw _UsageException('$name needs a value');
        }
        return argv[++index];
      }

      if (arg == '-h' || arg == '--help') {
        help = true;
      } else if (arg == '-c' || arg == '--check') {
        checkOnly = true;
      } else if (arg == '--strict') {
        strict = true;
      } else if (arg == '--checksum') {
        checksum = true;
      } else if (arg == '-v' || arg == '--verbose') {
        verbose = true;
      } else if (arg == '-q' || arg == '--quiet') {
        quiet = true;
      } else if (arg == '-o' || arg == '--output') {
        output = valueOf(arg);
      } else if (arg.startsWith('--output=')) {
        output = arg.substring('--output='.length);
      } else if (arg == '--exclude') {
        excludes.add(valueOf(arg));
      } else if (arg.startsWith('--exclude=')) {
        excludes.add(arg.substring('--exclude='.length));
      } else if (arg == '--') {
        for (final rest in argv.skip(index + 1)) {
          if (folder != null) {
            throw const _UsageException('only one plugin folder is accepted');
          }
          folder = rest;
        }
        break;
      } else if (arg.startsWith('-') && arg != '-') {
        throw _UsageException('unknown option "$arg"');
      } else {
        if (folder != null) {
          throw const _UsageException('only one plugin folder is accepted');
        }
        folder = arg;
      }
    }

    if (help) {
      return _Options(help: true);
    }
    if (output != null && output.trim().isEmpty) {
      throw const _UsageException('--output needs a non-empty path');
    }
    for (final pattern in excludes) {
      if (pattern.trim().isEmpty) {
        throw const _UsageException('--exclude needs a non-empty pattern');
      }
    }
    return _Options(
      folder: folder,
      output: output,
      checkOnly: checkOnly,
      strict: strict,
      checksum: checksum,
      verbose: verbose,
      quiet: quiet,
      excludes: excludes,
    );
  }
}

class _UsageException implements Exception {
  const _UsageException(this.message);

  final String message;
}

/// A tiny glob matcher for `--exclude`.
///
/// `*` stays inside one path segment, `**` crosses them, and a pattern with no
/// slash matches the basename anywhere, so `--exclude '*.log'` does what it
/// reads like. Adding a glob package for this one option would be more
/// dependency than the tool is worth.
class _GlobSet {
  _GlobSet(List<String> globs)
    : _patterns = [for (final glob in globs) _Glob(glob)];

  final List<_Glob> _patterns;

  bool matches(String relative) {
    final basename = relative.contains('/')
        ? relative.substring(relative.lastIndexOf('/') + 1)
        : relative;
    for (final pattern in _patterns) {
      if (pattern.regex.hasMatch(pattern.basenameOnly ? basename : relative)) {
        return true;
      }
    }
    return false;
  }
}

class _Glob {
  _Glob(String glob)
    : basenameOnly = !glob.contains('/'),
      regex = RegExp('^${_translate(glob)}\$');

  final RegExp regex;
  final bool basenameOnly;

  static String _translate(String glob) {
    final buffer = StringBuffer();
    for (var index = 0; index < glob.length; index++) {
      final char = glob[index];
      if (char == '*') {
        if (index + 1 < glob.length && glob[index + 1] == '*') {
          index++;
          if (index + 1 < glob.length && glob[index + 1] == '/') {
            index++;
            buffer.write('(?:.*/)?');
          } else {
            buffer.write('.*');
          }
        } else {
          buffer.write('[^/]*');
        }
      } else if (char == '?') {
        buffer.write('[^/]');
      } else {
        buffer.write(RegExp.escape(char));
      }
    }
    return buffer.toString();
  }
}
