/// The identity a library's links travel under.
///
/// A connection's [SourceConfig.id] is minted per device, so it cannot name a
/// library across devices. Library Sync uses a separate key: a streaming
/// service's catalog is global, so every account of it shares one key, while a
/// server or a local folder keeps its own connection id.
library;

import 'models.dart';
import 'plugins/plugin_host.dart';
import 'source.dart';

/// The Library Sync identity of [config]'s links.
///
/// - A built-in streaming kind (`appleMusic`, `netease`, `youtubeMusic`) uses
///   the kind name, so every account writes one mirror.
/// - A plugin provider that declared a streaming catalog uses its provider
///   identity. The declaration is persisted on the config, so the key survives
///   a missing plugin or a boot that has not loaded manifests yet; the live
///   provider is the fallback for configs written before the flag was stored.
/// - A built-in provider offered through the plugin picker keeps the built-in
///   kind's key, so old and new connections stay one service.
/// - Everything else keeps the connection id: two Jellyfin or Subsonic servers
///   number their items independently.
String syncIdOfConfig(SourceConfig config) {
  if (config.kind == LibraryKind.plugin) {
    final providerId = config.auth['providerId'] ?? '';
    final builtin =
        builtinStreamingProviderKeys['${config.baseUrl}/$providerId'];
    if (builtin != null) return builtin;
    if (config.streaming || _declaresStreaming(config, providerId)) {
      return PluginHost.syncSourceIdFor(config.baseUrl, providerId);
    }
  }
  return syncSourceIdOf(config.id);
}

/// Resolves one connection id to its sync identity.
///
/// Falls back to the id itself when the connection is no longer stored, which
/// still recognises the built-in streaming prefixes.
String syncIdOfSource(String sourceId, Iterable<SourceConfig> sources) {
  for (final config in sources) {
    if (config.id == sourceId) return syncIdOfConfig(config);
  }
  return syncSourceIdOf(sourceId);
}

/// Whether an installed plugin still declares [config]'s provider as a
/// streaming catalog.
bool _declaresStreaming(SourceConfig config, String providerId) {
  final providers = PluginHost.instance?.providers;
  if (providers == null) return false;
  for (final provider in providers) {
    if (provider.pluginId != config.baseUrl ||
        provider.providerId != providerId) {
      continue;
    }
    return provider.streaming;
  }
  return false;
}
