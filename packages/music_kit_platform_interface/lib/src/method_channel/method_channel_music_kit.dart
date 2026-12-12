import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../music_kit_platform_interface.dart';

class MethodChannelMusicKit extends MusicKitPlatform {
  @visibleForTesting
  final methodChannel = const MethodChannel('plugins.misi.app/music_kit');

  @visibleForTesting
  final playerStateEventChannel = const EventChannel('plugins.misi.app/music_kit/player_state');

  @visibleForTesting
  final playerQueueEventChannel = const EventChannel('plugins.misi.app/music_kit/player_queue');

  @visibleForTesting
  final musicSubcriptionEventChannel = const EventChannel('plugins.misi.app/music_kit/music_subscription');

  @visibleForTesting
  final errorEventChannel = const EventChannel('plugins.misi.app/music_kit/error');

  @override
  Future<void> configure({
    String? developerToken,
    String? musicUserToken,
    String? appName,
    String? appBuild,
    String? authMode,
    String? storefrontId,
  }) async {
    try {
      await methodChannel.invokeMethod('configure', <String, dynamic>{
        if (developerToken != null) 'developerToken': developerToken,
        if (musicUserToken != null) 'musicUserToken': musicUserToken,
        if (appName != null) 'appName': appName,
        if (appBuild != null) 'appBuild': appBuild,
        if (authMode != null) 'authMode': authMode,
        if (storefrontId != null && storefrontId.isNotEmpty)
          'storefrontId': storefrontId,
      });
    } on MissingPluginException {
      // Safe no-op on platforms that do not require explicit configuration.
    }
  }

  @override
  Future<void> unauthorize() async {
    try {
      await methodChannel.invokeMethod('unauthorize');
    } on MissingPluginException {
      // Safe no-op on platforms where system authorization cannot be revoked programmatically.
    }
  }

  @override
  Future<String?> fetchLyrics(String songId, {String? storefront}) async {
    try {
      return await methodChannel.invokeMethod<String>(
        'fetchLyrics',
        <String, dynamic>{
          'songId': songId,
          if (storefront != null && storefront.isNotEmpty)
            'storefront': storefront,
        },
      );
    } on MissingPluginException {
      return null;
    }
  }

  @override
  Future<String?> authorizeViaWeb({
    required String developerToken,
    String? appName,
    String? appBuild,
  }) async {
    try {
      return await methodChannel.invokeMethod<String>(
        'authorizeViaWeb',
        <String, dynamic>{
          'developerToken': developerToken,
          if (appName != null && appName.isNotEmpty) 'appName': appName,
          if (appBuild != null && appBuild.isNotEmpty) 'appBuild': appBuild,
        },
      );
    } on MissingPluginException {
      // Fallback for platforms (Windows/Linux) whose standard authorization
      // flow already runs inside the embedded MusicKit JS WebView.
      await configure(
        developerToken: developerToken,
        appName: appName,
        appBuild: appBuild,
      );
      final status = await requestAuthorizationStatus();
      if (status is MusicAuthorizationStatusAuthorized) {
        return status.musicUserToken;
      }
      return null;
    }
  }

  @override
  Future<MusicAuthorizationStatus> requestAuthorizationStatus({String? startScreenMessage}) async {
    try {
      final resp = await methodChannel
          .invokeMapMethod<String, dynamic>('requestAuthorizationStatus', {'startScreenMessage': startScreenMessage});
      return _authorizationStatusfromRawValue(
        resp!['status'].toInt(),
        musicUserToken: resp['musicUserToken']?.toString(),
      );
    } on MissingPluginException {
      // A platform with no native auth flow (a desktop build without the
      // plugin, a test): undetermined is the honest answer. A PlatformException
      // is a real backend failure (missing SDK, missing developer token, the
      // account refusing access) and must reach the caller, or every distinct
      // cause collapses into the same "access was refused" message.
      return MusicAuthorizationStatusNotDetermined();
    }
  }

  @override
  Future<MusicAuthorizationStatus> get authorizationStatus async {
    final resp = await methodChannel.invokeMapMethod<String, dynamic>('authorizationStatus');
    return _authorizationStatusfromRawValue(
      resp!['status'].toInt(),
      musicUserToken: resp['musicUserToken']?.toString(),
    );
  }

  @override
  Future<String> requestDeveloperToken() async {
    final resp = await methodChannel.invokeMethod<String>('requestDeveloperToken');
    return resp ?? '';
  }

  @override
  Future<String> requestUserToken(String developerToken, {String? startScreenMessage}) async {
    final resp = await methodChannel
        .invokeMethod('requestUserToken', {"developerToken": developerToken, "startScreenMessage": startScreenMessage});
    return resp.toString();
  }

  @override
  Future<String> get currentCountryCode async {
    final resp = await methodChannel.invokeMethod<String>('currentCountryCode');
    return resp!;
  }

  Stream<MusicSubscription>? _onSubscriptionUpdated;

  @override
  Stream<MusicSubscription> get onSubscriptionUpdated {
    _onSubscriptionUpdated ??= musicSubcriptionEventChannel.receiveBroadcastStream().map(
      (event) {
        final json = event.cast<String, dynamic>();
        return MusicSubscription.fromMap(json);
      },
    );
    return _onSubscriptionUpdated!;
  }

  ///
  @override
  Future<bool> get isPreparedToPlay async {
    final resp = await methodChannel.invokeMethod<bool>('isPreparedToPlay');
    return resp ?? false;
  }

  @override
  Future<double> get playbackTime async {
    final resp = await methodChannel.invokeMethod<double>('playbackTime');
    return resp ?? 0;
  }

  @override
  Future<double> get duration async {
    try {
      final resp = await methodChannel.invokeMethod<double>('duration');
      return resp ?? 0;
    } on MissingPluginException {
      return 0;
    }
  }

  @override
  Future<void> setVolume(double volume) async {
    try {
      await methodChannel.invokeMethod('setVolume', volume.clamp(0.0, 1.0));
    } on MissingPluginException {
      // Safe no-op on platforms that rely on system volume.
    }
  }

  Stream<MusicKitError>? _onError;

  @override
  Stream<MusicKitError> get onError {
    _onError ??= errorEventChannel.receiveBroadcastStream().map(
      (event) {
        final json = Map<String, dynamic>.from(event as Map);
        return MusicKitError.fromMap(json);
      },
    );
    return _onError!;
  }

  @override
  Future<MusicPlayerState> get musicPlayerState async {
    final resp = await methodChannel.invokeMapMethod<String, dynamic>('musicPlayerState');
    return MusicPlayerState.fromMap(resp!);
  }

  @override
  Future<void> setPlaybackTime(double seconds) {
    return methodChannel.invokeMethod('seekToPosition', seconds);
  }

  Stream<MusicPlayerState>? _onMusicPlayerStateChanged;

  @override
  Stream<MusicPlayerState> get onMusicPlayerStateChanged {
    _onMusicPlayerStateChanged ??= playerStateEventChannel.receiveBroadcastStream().map(
      (event) {
        final json = event.cast<String, dynamic>();
        return MusicPlayerState.fromMap(json);
      },
    );
    return _onMusicPlayerStateChanged!;
  }

  @override
  Future<void> beginSeekingBackward() {
    return methodChannel.invokeMethod('beginSeekingBackward');
  }

  @override
  Future<void> beginSeekingForward() {
    return methodChannel.invokeMethod('beginSeekingForward');
  }

  @override
  Future<void> endSeeking() {
    return methodChannel.invokeMethod('endSeeking');
  }

  @override
  Future<void> pause() async {
    return methodChannel.invokeMethod('pause');
  }

  @override
  Future<void> play() async {
    return methodChannel.invokeMethod('play');
  }

  @override
  Future<void> prepareToPlay() async {
    return methodChannel.invokeMethod('prepareToPlay');
  }

  @override
  Future<void> restartCurrentEntry() async {
    return methodChannel.invokeMethod('restartCurrentEntry');
  }

  @override
  Future<void> skipToNextEntry() async {
    return methodChannel.invokeMethod('skipToNextEntry');
  }

  @override
  Future<void> skipToPreviousEntry() async {
    return methodChannel.invokeMethod('skipToPreviousEntry');
  }

  @override
  Future<void> stop() async {
    return methodChannel.invokeMethod('stop');
  }

  @override
  Future<void> clearQueue() {
    return methodChannel.invokeMethod('clearQueue');
  }

  @override
  Future<void> setQueue(String type, {required ResourceObject item}) {
    return methodChannel.invokeMethod('setQueue', {
      'type': type,
      'item': item,
    });
  }

  @override
  Future<void> setQueueWithItems(
    String type, {
    required List<ResourceObject>? items,
    int? startingAt,
  }) {
    return methodChannel.invokeMethod('setQueueWithItems', <String, dynamic>{
      'type': type,
      'items': items,
      'startingAt': startingAt,
    });
  }

  Stream<MusicPlayerQueue>? _onPlayerQueueChanged;

  @override
  Stream<MusicPlayerQueue> get onPlayerQueueChanged {
    _onPlayerQueueChanged ??= playerQueueEventChannel.receiveBroadcastStream().map(
      (event) {
        final json = Map<String, Object?>.from(event);
        return MusicPlayerQueue.fromJson(json);
      },
    );
    return _onPlayerQueueChanged!;
  }

  @override
  Future<MusicPlayerRepeatMode> get repeatMode async {
    final resp = await methodChannel.invokeMethod<int>('repeatMode');
    return MusicPlayerRepeatMode.values[resp ?? 0];
  }

  @override
  Future<void> setRepeatMode(MusicPlayerRepeatMode mode) {
    return methodChannel.invokeMethod('setRepeatMode', mode.index);
  }

  @override
  Future<MusicPlayerRepeatMode> toggleRepeatMode() async {
    final resp = await methodChannel.invokeMethod<int>('toggleRepeatMode');
    return MusicPlayerRepeatMode.values[resp ?? 0];
  }

  @override
  Future<MusicPlayerShuffleMode> get shuffleMode async {
    final resp = await methodChannel.invokeMethod<int>('shuffleMode');
    return MusicPlayerShuffleMode.values[resp ?? 0];
  }

  @override
  Future<void> setShuffleMode(MusicPlayerShuffleMode mode) {
    return methodChannel.invokeMethod('setShuffleMode', mode.index);
  }

  @override
  Future<MusicPlayerShuffleMode> toggleShuffleMode() async {
    final resp = await methodChannel.invokeMethod<int>('toggleShuffleMode');
    return MusicPlayerShuffleMode.values[resp ?? 0];
  }
}

MusicAuthorizationStatus _authorizationStatusfromRawValue(int rawValue, {String? musicUserToken}) {
  switch (rawValue) {
    case 0:
      return MusicAuthorizationStatusAuthorized(musicUserToken);
    case 1:
      return MusicAuthorizationStatusDenied();
    case 2:
      return MusicAuthorizationStatusNotDetermined();
    case 3:
      return MusicAuthorizationStatusRestricted();
    case 4:
      return MusicAuthorizationStatusExpired();
    default:
      return MusicAuthorizationStatusNotDetermined();
  }
}
