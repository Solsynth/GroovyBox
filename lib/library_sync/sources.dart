/// One connected library as Library Sync sees it.
///
/// [id] is the device-local connection id the app uses for playback. [syncId]
/// is the id the connection's links travel under: a streaming service's
/// service name, so every account of that service shares one mirror, or the
/// connection id itself for a server or a local folder.
class SyncSource {
  const SyncSource({required this.id, required this.syncId});

  final String id;
  final String syncId;
}
