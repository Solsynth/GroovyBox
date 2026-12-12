/// The plugin marketplace: GroovyBox's window onto the DistributionCenter's
/// app store, where plugins for this player are published.
///
/// The same network that serves the release feed (`lib/core/updates.dart`)
/// also hosts a marketplace of child products. A GroovyBox plugin is a plugin
/// package — a ZIP whose root holds a `manifest.json` and a `main.js`, the
/// same shape **Settings → Plugins → Install from ZIP…** unpacks into the
/// app's plugins directory — so installing from the marketplace is downloading
/// the ZIP, checking its checksum when the feed publishes one, and handing the
/// extracted folder to [PluginHost.installFromFolder]. Only `plugin` children
/// are listed: mods and DLC are products this app cannot consume.
library;

import 'dart:io';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:island_plugin_foundation/island_plugin_foundation.dart';
import 'package:path/path.dart' as p;
import 'package:pub_semver/pub_semver.dart';

import 'plugin_host.dart';

/// Where the marketplace lives.
///
/// The DistributionCenter host is the one the release feed already points at;
/// only the path below it differs. `--dart-define=MARKETPLACE_API_BASE_URL`
/// overrides it, the same way the feed's base URL can be.
const kMarketplaceApiBaseUrl = String.fromEnvironment(
  'MARKETPLACE_API_BASE_URL',
  defaultValue: 'https://dx.solsynth.dev',
);

/// The marketplace id of the app whose children are listed.
///
/// The listing endpoint resolves `parent` by product id, not slug — a slug
/// there answers 404. `--dart-define=MARKETPLACE_PARENT_PRODUCT_ID` points a
/// build at a staging product's children instead.
const kMarketplaceParentProductId = String.fromEnvironment(
  'MARKETPLACE_PARENT_PRODUCT_ID',
  defaultValue: '03605b4d-c25c-4380-9cb5-87e47c6997ab',
);

/// The drive origin that serves product art by file id.
///
/// Product icons arrive as cloud-file references (`{id, name, mime_type}`),
/// not as URLs: DistributionCenter stores the reference and the drive answers
/// `/drive/files/{id}`. `--dart-define=MARKETPLACE_FILES_API_BASE_URL` points a
/// build at another drive, the same way the marketplace host can be changed.
const kMarketplaceFilesApiBaseUrl = String.fromEnvironment(
  'MARKETPLACE_FILES_API_BASE_URL',
  defaultValue: 'https://api.solian.app',
);

/// Who published a marketplace product, as the API names it.
@immutable
class MarketplacePublisher {
  const MarketplacePublisher({
    required this.id,
    this.name = '',
    this.nick = '',
    this.picture,
  });

  final String id;

  /// The account's handle. [nick] is the display name when there is one.
  final String name;
  final String nick;
  final String? picture;

  /// The name a row shows: the nick when the publisher wrote one.
  String get displayName {
    final value = nick.trim().isNotEmpty ? nick.trim() : name.trim();
    return value.isEmpty ? '—' : value;
  }

  factory MarketplacePublisher.fromJson(Map<dynamic, dynamic> json) =>
      MarketplacePublisher(
        id: '${json['id'] ?? ''}',
        name: '${json['name'] ?? ''}',
        nick: '${json['nick'] ?? ''}',
        picture: _text(
          json['picture'] is Map ? json['picture']['url'] : json['picture'],
        ),
      );
}

/// One downloadable file of a release.
@immutable
class MarketplaceArtifact {
  const MarketplaceArtifact({
    required this.id,
    this.platform = '',
    this.architecture = '',
    this.fileName = '',
    this.downloadUrl = '',
    this.sha256 = '',
    this.size = 0,
    this.downloadCount = 0,
  });

  final String id;

  /// GroovyBox plugin packages ship as `universal` / `any`; the other
  /// spellings belong to the app releases the same feed serves.
  final String platform;
  final String architecture;
  final String fileName;

  /// A URL that 302s to the bytes.
  final String downloadUrl;

  /// Empty when the publisher uploaded no checksum; the install then trusts
  /// the transport. Hex, lowercase.
  final String sha256;
  final int size;
  final int downloadCount;

  factory MarketplaceArtifact.fromJson(Map<dynamic, dynamic> json) =>
      MarketplaceArtifact(
        id: '${json['id'] ?? ''}',
        platform: '${json['platform'] ?? ''}',
        architecture: '${json['architecture'] ?? ''}',
        fileName: '${json['file_name'] ?? ''}',
        downloadUrl: _text(json['download_url']) ?? '',
        sha256: '${json['sha256'] ?? ''}'.trim(),
        size: _int(json['size']) ?? 0,
        downloadCount: _int(json['download_count']) ?? 0,
      );
}

/// A published release of a marketplace product.
@immutable
class MarketplaceRelease {
  const MarketplaceRelease({
    required this.id,
    this.version = '',
    this.title = '',
    this.releaseNotes = '',
    this.downloadCount = 0,
    this.publishedAt,
    this.artifacts = const [],
  });

  final String id;

  /// The feed's own tag, e.g. `1.2.0`.
  final String version;
  final String title;
  final String releaseNotes;
  final int downloadCount;
  final DateTime? publishedAt;
  final List<MarketplaceArtifact> artifacts;

  /// The artifact a GroovyBox install downloads: the platform-independent
  /// package when the feed names one, otherwise the only file published.
  ///
  /// A plugin package is published as `universal` on some feeds and `any` on
  /// others; both mean "this one runs everywhere", so both are accepted.
  MarketplaceArtifact? get universalArtifact {
    for (final artifact in artifacts) {
      if (artifact.platform == 'universal' || artifact.platform == 'any') {
        return artifact;
      }
    }
    return artifacts.length == 1 ? artifacts.first : null;
  }

  factory MarketplaceRelease.fromJson(Map<dynamic, dynamic> json) {
    final artifacts = json['artifacts'];
    return MarketplaceRelease(
      id: '${json['id'] ?? ''}',
      version: '${json['version'] ?? ''}',
      title: '${json['title'] ?? ''}',
      releaseNotes: '${json['release_notes'] ?? ''}',
      downloadCount: _int(json['download_count']) ?? 0,
      publishedAt: _date(json['published_at']),
      artifacts: [
        for (final entry in artifacts is List ? artifacts : const [])
          if (entry is Map) MarketplaceArtifact.fromJson(entry),
      ],
    );
  }
}

/// One plugin listed for the parent app.
@immutable
class MarketplaceProduct {
  const MarketplaceProduct({
    required this.id,
    this.slug = '',
    this.name = '',
    this.description = '',
    this.pluginId = '',
    this.tags = const [],
    this.iconUrl,
    this.iconIsSvg = false,
    this.publisher,
    this.latest,
  });

  final String id;
  final String slug;
  final String name;
  final String description;

  /// The manifest id the package installs under, when the publisher set one.
  /// This is what [PluginHost.knows] checks to mark an installed row.
  final String pluginId;
  final List<String> tags;

  /// The product's mark, resolved from the feed's cloud-file reference.
  final String? iconUrl;

  /// Whether [iconUrl] is an SVG rather than a raster image.
  ///
  /// The drive URL carries no extension, so this comes from the reference's
  /// own MIME type; a raster decoder cannot paint those bytes.
  final bool iconIsSvg;
  final MarketplacePublisher? publisher;

  /// The newest stable release, or null when nothing is published yet.
  final MarketplaceRelease? latest;

  factory MarketplaceProduct.fromJson(Map<dynamic, dynamic> json) {
    final product = json['product'];
    final body = product is Map ? product : json;
    final icon = body['icon'];
    final iconId = icon is Map ? _text(icon['id']) : null;
    final iconMimeType = icon is Map ? _text(icon['mime_type']) ?? '' : '';
    final iconName = icon is Map ? _text(icon['name']) ?? '' : '';
    final iconUrl =
        (icon is Map ? _text(icon['url']) : null) ??
        (iconId == null
            ? null
            : '$kMarketplaceFilesApiBaseUrl/drive/files/$iconId');
    final iconIsSvg =
        iconMimeType.toLowerCase().contains('svg') ||
        iconName.toLowerCase().endsWith('.svg') ||
        (iconUrl?.toLowerCase().endsWith('.svg') ?? false);
    return MarketplaceProduct(
      id: '${body['id'] ?? ''}',
      slug: '${body['slug'] ?? ''}',
      name: '${body['name'] ?? ''}',
      description: '${body['description'] ?? ''}',
      pluginId: '${body['plugin_id'] ?? ''}',
      tags: [
        for (final tag
            in body['tags'] is List ? body['tags'] as List : const [])
          if (tag is String && tag.trim().isNotEmpty) tag.trim(),
      ],
      iconUrl: iconUrl,
      iconIsSvg: iconIsSvg,
      publisher: json['publisher'] is Map
          ? MarketplacePublisher.fromJson(json['publisher'])
          : null,
      latest: json['latest'] is Map
          ? MarketplaceRelease.fromJson(json['latest'])
          : null,
    );
  }
}

/// The installed plugin [product] publishes, or null when it is not installed.
///
/// The feed's `plugin_id` is authoritative when it is set. Otherwise the
/// package name carries the manifest id: `tool/bundle_plugin.dart` writes
/// `<pluginId>-<version>.zip`, so an installed plugin whose id names the
/// artifact is the copy this product updates.
PluginInstance? installedPluginFor(
  MarketplaceProduct product,
  Iterable<PluginInstance> installed,
) {
  final declared = product.pluginId.trim();
  if (declared.isNotEmpty) {
    for (final plugin in installed) {
      if (plugin.manifest.id == declared) return plugin;
    }
  }
  final latest = product.latest;
  final fileName = latest?.universalArtifact?.fileName.trim() ?? '';
  if (latest == null || fileName.isEmpty) return null;
  for (final plugin in installed) {
    final id = plugin.manifest.id;
    if (fileName == '$id-${latest.version}.zip' || fileName == '$id.zip') {
      return plugin;
    }
  }
  return null;
}

/// Whether [product]'s latest release is newer than the installed copy.
///
/// Only a semver pair can answer this; a hand-built version string is treated
/// as up to date rather than offering an update that might move it backwards.
bool marketplaceUpdateAvailable(
  MarketplaceProduct product,
  Iterable<PluginInstance> installed,
) {
  final copy = installedPluginFor(product, installed);
  final latest = _parseVersion(product.latest?.version.trim() ?? '');
  final current = _parseVersion(copy?.manifest.version.trim() ?? '');
  if (copy == null || latest == null || current == null) return false;
  return latest.compareTo(current) > 0;
}

Version? _parseVersion(String value) {
  try {
    return Version.parse(value);
  } on FormatException {
    return null;
  }
}

/// One page of a listing, in the envelope the API answers with.
@immutable
class MarketplacePage {
  const MarketplacePage({
    required this.items,
    required this.total,
    this.offset = 0,
  });

  final List<MarketplaceProduct> items;
  final int total;
  final int offset;

  bool get hasMore => offset + items.length < total;
}

/// The marketplace client.
///
/// One instance per screen is fine; [Dio] pools its own connections. Every
/// method throws on a transport failure and lets the caller decide how a
/// marketplace that cannot be reached is explained.
class PluginMarketplace {
  PluginMarketplace({Dio? dio, String? baseUrl})
    : baseUrl = baseUrl ?? kMarketplaceApiBaseUrl,
      _dio =
          dio ??
          Dio(
            BaseOptions(
              connectTimeout: const Duration(seconds: 12),
              receiveTimeout: const Duration(seconds: 30),
            ),
          );

  final String baseUrl;
  final Dio _dio;

  /// Lists the plugins published for [kMarketplaceParentProductId].
  ///
  /// `kind=plugin` is what keeps the listing to what this app can install:
  /// the endpoint also carries apps, mods and DLC, and none of those is a
  /// plugin package. A product id under `parent` is required; the product's
  /// slug answers 404.
  Future<MarketplacePage> list({int limit = 20, int offset = 0}) async {
    final response = await _dio.get<Map<String, dynamic>>(
      '$baseUrl/api/marketplace/apps',
      queryParameters: {
        'kind': 'plugin',
        'parent': kMarketplaceParentProductId,
        'limit': limit,
        'offset': offset,
      },
    );
    return _pageFrom(response.data);
  }

  /// One product by id, for a detail view opened from a stale row.
  Future<MarketplaceProduct?> product(String id) async {
    final response = await _dio.get<Map<String, dynamic>>(
      '$baseUrl/api/products/$id',
    );
    final data = response.data;
    final body = data?['data'] ?? data;
    if (body is! Map) return null;
    return MarketplaceProduct.fromJson(body);
  }

  /// The package bytes of [product], read through the release feed's own
  /// download endpoint (a 302 to the file — [Dio] follows it).
  ///
  /// [artifact] names the file when the caller picked one; without it the
  /// product's universal artifact, then the package endpoint, is used.
  /// A published [artifact.sha256] is verified here: a mismatch throws
  /// [MarketplaceChecksumException] and the caller refuses the install.
  Future<List<int>> downloadPackage(
    MarketplaceProduct product, {
    MarketplaceArtifact? artifact,
  }) async {
    final chosen = artifact ?? product.latest?.universalArtifact;
    final url = (chosen != null && chosen.downloadUrl.isNotEmpty)
        ? chosen.downloadUrl
        : '$baseUrl/api/products/${product.id}/package';
    final response = await _dio.get<List<int>>(
      url,
      options: Options(responseType: ResponseType.bytes),
    );
    final bytes = response.data ?? const <int>[];
    final expected = chosen?.sha256 ?? '';
    if (expected.isNotEmpty) {
      final actual = sha256.convert(bytes).toString();
      if (actual != expected.toLowerCase()) {
        throw MarketplaceChecksumException(expected: expected, actual: actual);
      }
    }
    return bytes;
  }
}

/// The downloaded package did not match the checksum its release declared.
class MarketplaceChecksumException implements Exception {
  const MarketplaceChecksumException({
    required this.expected,
    required this.actual,
  });

  final String expected;
  final String actual;

  @override
  String toString() =>
      'Marketplace checksum mismatch: expected $expected, got $actual';
}

/// Installs a plugin package ZIP into the app's plugin registry.
///
/// The marketplace hands over a downloaded package, and **Settings → Plugins →
/// Install from ZIP…** hands over one the user already has; both arrive as
/// bytes. A GroovyBox mod package is a plugin package: the ZIP is extracted to
/// a temporary folder (the ZIP may wrap everything in one folder — both a root
/// and a single wrapped `manifest.json` are accepted), checked for a
/// `manifest.json`, and handed to [PluginHost.installFromFolder], which copies
/// it into `{appSupport}/plugins/<id>` and reloads. Paths that leave the
/// extraction folder are refused, the same rule the manifest icon reader
/// applies.
///
/// Returns true when a plugin was installed. A ZIP without a usable manifest
/// installs nothing: the only thing this app can consume is a plugin package,
/// so anything packaged another way is reported as unsupported rather than
/// half-installed.
Future<bool> installPackageZip(List<int> bytes, PluginHost host) async {
  if (bytes.isEmpty) return false;
  final Archive archive;
  try {
    archive = ZipDecoder().decodeBytes(bytes);
  } catch (error) {
    debugPrint('[Marketplace] Package is not a readable ZIP: $error');
    return false;
  }

  final tempDir = await Directory.systemTemp.createTemp('groovybox-market');
  try {
    if (!_extract(archive, tempDir.path)) return false;

    // A root manifest installs straight away; otherwise a single wrapped
    // folder that holds one does. Anything else at the root (a `.DS_Store`,
    // `__MACOSX`) is ignored rather than treated as a second plugin.
    var source = tempDir.path;
    if (!File(p.join(source, 'manifest.json')).existsSync()) {
      final candidates = tempDir
          .listSync()
          .whereType<Directory>()
          .where((dir) => File(p.join(dir.path, 'manifest.json')).existsSync())
          .toList();
      if (candidates.length == 1) source = candidates.single.path;
      if (!File(p.join(source, 'manifest.json')).existsSync()) {
        debugPrint(
          '[Marketplace] Package has no manifest.json; '
          'only plugin packages can be installed',
        );
        return false;
      }
    }

    return await host.installFromFolder(source);
  } finally {
    try {
      await tempDir.delete(recursive: true);
    } catch (error) {
      debugPrint('[Marketplace] Could not clean up $tempDir: $error');
    }
  }
}

/// Extracts every safe entry of [archive] into [destination].
///
/// A ZIP can name files outside its root (`../`, an absolute path, a symlink
/// device); none of those is written. False when nothing could be extracted.
bool _extract(Archive archive, String destination) {
  var wrote = false;
  for (final entry in archive) {
    final name = p.normalize(entry.name);
    if (p.isAbsolute(name) ||
        name == '..' ||
        name.startsWith('..${p.separator}')) {
      debugPrint(
        '[Marketplace] Skipping entry outside its package: ${entry.name}',
      );
      continue;
    }
    final target = p.join(destination, name);
    if (entry.isFile) {
      final file = File(target);
      file.parent.createSync(recursive: true);
      file.writeAsBytesSync(entry.content as List<int>);
      wrote = true;
    } else {
      Directory(target).createSync(recursive: true);
    }
  }
  return wrote;
}

MarketplacePage _pageFrom(Map<String, dynamic>? data) {
  final list = data?['data'];
  return MarketplacePage(
    items: [
      for (final entry in list is List ? list : const [])
        if (entry is Map) MarketplaceProduct.fromJson(entry),
    ],
    total: _int(data?['total']) ?? 0,
    offset: _int(data?['offset']) ?? 0,
  );
}

String? _text(Object? raw) =>
    raw is String && raw.trim().isNotEmpty ? raw.trim() : null;

int? _int(Object? raw) => switch (raw) {
  final int value => value,
  final num value => value.round(),
  final String value => int.tryParse(value),
  _ => null,
};

DateTime? _date(Object? raw) {
  if (raw is! String || raw.isEmpty) return null;
  return DateTime.tryParse(raw)?.toLocal();
}
