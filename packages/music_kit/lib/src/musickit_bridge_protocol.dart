import 'dart:convert';

import 'package:music_kit_platform_interface/music_kit_platform_interface.dart';

/// Shared JSON message bridge protocol between native WebView hosts
/// (Windows WebView2, Linux WebKitGTK) and `assets/musickit_player.html`.
abstract final class MusicKitBridgeProtocol {
  /// Native -> WebView command names.
  static const cmdInit = 'INIT';
  static const cmdAuthorize = 'AUTHORIZE';
  static const cmdUnauthorize = 'UNAUTHORIZE';
  static const cmdGetAuthStatus = 'GET_AUTH_STATUS';
  static const cmdGetStorefront = 'GET_STOREFRONT';
  static const cmdSetQueue = 'SET_QUEUE';
  static const cmdPlay = 'PLAY';
  static const cmdPause = 'PAUSE';
  static const cmdStop = 'STOP';
  static const cmdClearQueue = 'CLEAR_QUEUE';
  static const cmdSeek = 'SEEK';
  static const cmdNext = 'NEXT';
  static const cmdPrev = 'PREV';
  static const cmdRestart = 'RESTART';
  static const cmdSetVolume = 'SET_VOLUME';
  static const cmdSetRepeatMode = 'SET_REPEAT_MODE';
  static const cmdSetShuffleMode = 'SET_SHUFFLE_MODE';
  static const cmdGetState = 'GET_STATE';
  static const cmdGetTime = 'GET_TIME';
  static const cmdGetLyrics = 'GET_LYRICS';
  static const cmdGetCapabilities = 'GET_CAPABILITIES';

  /// WebView -> Native event names.
  static const eventHostLoaded = 'HOST_LOADED';
  static const eventScriptLoaded = 'SCRIPT_LOADED';
  static const eventReady = 'READY';
  static const eventAuthChanged = 'AUTH_CHANGED';
  static const eventStateChanged = 'STATE_CHANGED';
  static const eventTimeUpdated = 'TIME_UPDATED';
  static const eventMediaItemChanged = 'MEDIA_ITEM_CHANGED';
  static const eventQueueChanged = 'QUEUE_CHANGED';
  static const eventError = 'ERROR';

  /// Encodes a command envelope for `window.__musicKitReceive` or WebView2
  /// `PostWebMessageAsJson`.
  static String encodeCommand(
    String type, {
    String? id,
    Map<String, dynamic> payload = const {},
  }) {
    return jsonEncode(<String, dynamic>{
      'type': type,
      if (id != null) 'id': id,
      'payload': payload,
    });
  }

  /// Decodes a raw JSON string from the WebView bridge into a typed map.
  static Map<String, dynamic>? decodeMessage(String raw) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        return Map<String, dynamic>.from(decoded);
      }
    } catch (_) {
      return null;
    }
    return null;
  }

  /// Parses a `STATE_CHANGED` / `GET_STATE` payload into [MusicPlayerState].
  static MusicPlayerState parsePlayerState(Map<String, dynamic> data) {
    final statusIndex = (data['playbackStatus'] as num?)?.toInt() ?? 0;
    final repeatIndex = (data['repeatMode'] as num?)?.toInt() ?? 0;
    final shuffleIndex = (data['shuffleMode'] as num?)?.toInt() ?? 0;
    return MusicPlayerState(
      playbackRate: (data['playbackRate'] as num?) ?? 1.0,
      playbackStatus: MusicPlayerPlaybackStatus.values[
          statusIndex.clamp(0, MusicPlayerPlaybackStatus.values.length - 1)],
      repeatMode: MusicPlayerRepeatMode.values[
          repeatIndex.clamp(0, MusicPlayerRepeatMode.values.length - 1)],
      shuffleMode: MusicPlayerShuffleMode.values[
          shuffleIndex.clamp(0, MusicPlayerShuffleMode.values.length - 1)],
    );
  }

  /// Parses a `QUEUE_CHANGED` payload into [MusicPlayerQueue].
  static MusicPlayerQueue parseQueue(Map<String, dynamic> data) {
    return MusicPlayerQueue.fromJson(Map<String, Object?>.from(data));
  }

  /// Parses an `ERROR` payload into [MusicKitError].
  static MusicKitError parseError(Map<String, dynamic> data) {
    return MusicKitError.fromMap(data);
  }
}
