/// What makes two connections, possibly on different devices, name *the same
/// library*.
///
/// A [SourceConfig.id] is minted per connection
/// (`newSourceId`: kind + microseconds), so it is unique on one device and
/// meaningless across them. Every wire identity that outlives this device —
/// a Pulsar `provider_key`, a share link — has to be spelled with something
/// two devices computing it from the same connection agree on: the kind, the
/// account the library names, or the host it lives at.
library;

import 'source.dart';

/// The stable cross-device identity for [config]'s library.
///
/// - `netease` and `appleMusic` are account-backed services with one id
///   space each, so the kind alone is the identity.
/// - A plugin connection names its manifest id, which is stable wherever the
///   plugin is installed.
/// - Self-hosted servers are told apart by where they live: two Jellyfin or
///   Subsonic installs hold different libraries, so kind + host (+ path, for
///   a server mounted under one) is the identity. A rename in Settings
///   changes neither.
String libraryIdentityKey(SourceConfig config) => switch (config.kind) {
  LibraryKind.netease => 'netease',
  LibraryKind.appleMusic => 'apple',
  LibraryKind.youtubeMusic => 'ytmusic',
  LibraryKind.plugin => 'plugin:${config.baseUrl}',
  LibraryKind.local => 'local',
  LibraryKind.subsonic || LibraryKind.jellyfin =>
    '${config.kind.name}:${_hostKey(config.baseUrl)}',
};

/// The host part of an address, lowercase, without scheme, port defaulting
/// or trailing path slash. `''` for an address that does not parse.
String _hostKey(String baseUrl) {
  final uri = Uri.tryParse(baseUrl.trim());
  if (uri == null || uri.host.isEmpty) return '';
  final path = uri.path.replaceAll(RegExp(r'/+$'), '');
  final port = uri.hasPort ? ':${uri.port}' : '';
  return '${uri.host}$port$path'.toLowerCase();
}
