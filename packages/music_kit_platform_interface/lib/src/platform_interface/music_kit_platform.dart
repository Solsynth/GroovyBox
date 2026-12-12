import 'package:plugin_platform_interface/plugin_platform_interface.dart';

import '../method_channel/method_channel_music_kit.dart';
import '../types/types.dart';

abstract class MusicKitPlatform extends PlatformInterface {
  MusicKitPlatform() : super(token: _token);

  static final Object _token = Object();

  static MusicKitPlatform _instance = MethodChannelMusicKit();

  static MusicKitPlatform get instance => _instance;

  static set instance(MusicKitPlatform instance) {
    PlatformInterface.verifyToken(instance, _token);
    _instance = instance;
  }

  /// Configures non-Apple backends (Android native SDK, Web/Windows/Linux
  /// MusicKit JS) with a Developer Token and optional persisted Music User
  /// Token. On Apple platforms (iOS/macOS), this is a safe no-op.
  Future<void> configure({
    String? developerToken,
    String? musicUserToken,
    String? appName,
    String? appBuild,
    String? authMode,
    String? storefrontId,
  }) async {}

  /// Signs out of the current Apple Music session on platforms that manage
  /// user tokens explicitly (Android, Web, Windows, Linux).
  Future<void> unauthorize() async {}

  /// Fetches Apple Music TTML lyrics for catalog [songId] via the Web MusicKit
  /// JS session (`syllable-lyrics` with fallback to `lyrics`). Returns raw TTML
  /// XML or `null` when unavailable.
  Future<String?> fetchLyrics(String songId, {String? storefront}) async =>
      null;

  /// Opens an embedded Web MusicKit JS sign-in flow (WKWebView on macOS/iOS,
  /// WebView2 on Windows, WebKitGTK on Linux, direct MusicKit JS on Web) to
  /// obtain a web `Media-User-Token` (`musicUserToken`).
  Future<String?> authorizeViaWeb({
    required String developerToken,
    String? appName,
    String? appBuild,
  }) async =>
      null;

  Future<MusicAuthorizationStatus> requestAuthorizationStatus({String? startScreenMessage}) async {
    throw UnimplementedError('requestAuthorizationStatus() has not been implemented.');
  }

  Future<MusicAuthorizationStatus> get authorizationStatus async {
    throw UnimplementedError('get authorizationStatus has not been implemented.');
  }

  Future<String> requestDeveloperToken() async {
    throw UnimplementedError('get requestDeveloperToken() has not been implemented.');
  }

  Future<String> requestUserToken(String developerToken, {String? startScreenMessage}) async {
    throw UnimplementedError('requestUserToken() has not been implemented.');
  }

  Future<String> get currentCountryCode async {
    throw UnimplementedError('get currentCountryCode has not been implemented.');
  }

  Stream<MusicSubscription> get onSubscriptionUpdated {
    throw UnimplementedError('get onSubscriptionUpdated has not been implemented.');
  }

  ///
  Future<bool> get isPreparedToPlay async {
    throw UnimplementedError('get isPreparedToPlay has not been implemented.');
  }

  Future<double> get playbackTime async {
    throw UnimplementedError('get playbackTime has not been implemented.');
  }

  /// Duration of the current media item in seconds, or 0 when unknown.
  Future<double> get duration async => 0;

  /// Sets playback volume in the range `[0.0, 1.0]` on platforms that support
  /// per-player volume control (Web, Windows, Linux, Android).
  Future<void> setVolume(double volume) async {}

  /// Stream of playback, DRM, network, or authentication errors from the
  /// underlying platform backend.
  Stream<MusicKitError> get onError => const Stream.empty();

  Future<MusicPlayerState> get musicPlayerState async {
    throw UnimplementedError('get musicPlayerState has not been implemented.');
  }

  /// Moves the playhead of the current entry.
  Future<void> setPlaybackTime(double seconds) async {
    throw UnimplementedError('setPlaybackTime() has not been implemented.');
  }

  Stream<MusicPlayerState> get onMusicPlayerStateChanged {
    throw UnimplementedError('get onMusicPlayerStateChanged has not been implemented.');
  }

  Future<void> beginSeekingBackward() async {
    throw UnimplementedError('beginSeekingBackward() has not been implemented.');
  }

  Future<void> beginSeekingForward() async {
    throw UnimplementedError('beginSeekingForward() has not been implemented.');
  }

  Future<void> endSeeking() async {
    throw UnimplementedError('endSeeking() has not been implemented.');
  }

  Future<void> pause() async {
    throw UnimplementedError('pause() has not been implemented.');
  }

  Future<void> play() async {
    throw UnimplementedError('play() has not been implemented.');
  }

  Future<void> prepareToPlay() async {
    throw UnimplementedError('prepareToPlay() has not been implemented.');
  }

  Future<void> restartCurrentEntry() async {
    throw UnimplementedError('restartCurrentEntry() has not been implemented.');
  }

  Future<void> skipToNextEntry() async {
    throw UnimplementedError('skipToNextEntry() has not been implemented.');
  }

  Future<void> skipToPreviousEntry() async {
    throw UnimplementedError('skipToPreviousEntry() has not been implemented.');
  }

  Future<void> stop() async {
    throw UnimplementedError('stop() has not been implemented.');
  }

  /// Empties the player's queue without touching playback state.
  Future<void> clearQueue() async {
    throw UnimplementedError('clearQueue() has not been implemented.');
  }

  Future<void> setQueue(String type, {required ResourceObject item}) async {
    throw UnimplementedError('setQueue() has not been implemented.');
  }

  Future<void> setQueueWithItems(
    String type, {
    required List<ResourceObject> items,
    int? startingAt,
  }) async {
    throw UnimplementedError('setQueueWithItems() has not been implemented.');
  }

  Stream<MusicPlayerQueue> get onPlayerQueueChanged {
    throw UnimplementedError('get onPlayerQueueChanged has not been implemented.');
  }

  Future<MusicPlayerRepeatMode> get repeatMode async {
    throw UnimplementedError('get repeatMode has not been implemented.');
  }

  Future<void> setRepeatMode(MusicPlayerRepeatMode mode) async {
    throw UnimplementedError('setRepeatMode() has not been implemented.');
  }

  Future<MusicPlayerRepeatMode> toggleRepeatMode() async {
    throw UnimplementedError('toggleRepeatMode() has not been implemented.');
  }

  Future<MusicPlayerShuffleMode> get shuffleMode async {
    throw UnimplementedError('get shuffleMode has not been implemented.');
  }

  Future<void> setShuffleMode(MusicPlayerShuffleMode mode) async {
    throw UnimplementedError('setShuffleMode() has not been implemented.');
  }

  Future<MusicPlayerShuffleMode> toggleShuffleMode() async {
    throw UnimplementedError('toggleShuffleMode() has not been implemented.');
  }
}
