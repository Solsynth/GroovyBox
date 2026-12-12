import 'package:music_kit_platform_interface/music_kit_platform_interface.dart';

export 'package:music_kit_platform_interface/music_kit_platform_interface.dart'
    show
        //
        MusicAuthorizationStatus,
        MusicAuthorizationStatusAuthorized,
        MusicAuthorizationStatusDenied,
        MusicAuthorizationStatusNotDetermined,
        MusicAuthorizationStatusRestricted,
        MusicAuthorizationStatusExpired,
        //
        MusicKitError,
        //
        MusicSubscription,
        //
        MusicPlayerState,
        MusicPlayerQueue,
        MusicPlayerQueueEntry,
        MusicPlayerPlaybackStatus,
        MusicPlayerRepeatMode,
        MusicPlayerShuffleMode;

export 'src/musickit_bridge_protocol.dart';
export 'src/ttml_parser.dart';

/// Compile-time Apple Music Developer Token (ES256 JWT) supplied via
/// `--dart-define=APPLE_MUSIC_DEVELOPER_TOKEN=...` for non-Apple platforms
/// (Android, Web, Windows, Linux). On iOS and macOS, native MusicKit issues
/// the developer token automatically from the app's entitlements.
const String kAppleMusicDeveloperToken = String.fromEnvironment(
  'APPLE_MUSIC_DEVELOPER_TOKEN',
);

class MusicKit {
  factory MusicKit() {
    _singleton ??= MusicKit._();
    return _singleton!;
  }

  MusicKit._();

  static MusicKit? _singleton;

  static MusicKitPlatform get _platform {
    return MusicKitPlatform.instance;
  }

  /// The compile-time developer token from `--dart-define=APPLE_MUSIC_DEVELOPER_TOKEN`.
  static String get defaultDeveloperToken => kAppleMusicDeveloperToken;

  /// Configures non-Apple backends (Android native SDK, Web/Windows/Linux
  /// MusicKit JS) with a Developer Token (defaulting to
  /// [kAppleMusicDeveloperToken]) and optional persisted Music User Token.
  /// On iOS and macOS, this is a safe no-op.
  Future<void> configure({
    String? developerToken,
    String? musicUserToken,
    String? appName,
    String? appBuild,
    String? authMode,
    String? storefrontId,
  }) =>
      _platform.configure(
        developerToken:
            (developerToken != null && developerToken.isNotEmpty)
                ? developerToken
                : kAppleMusicDeveloperToken,
        musicUserToken: musicUserToken,
        appName: appName,
        appBuild: appBuild,
        authMode: authMode,
        storefrontId: storefrontId,
      );

  /// Signs out of the current Apple Music session on platforms that manage
  /// user tokens explicitly (Android, Web, Windows, Linux).
  Future<void> unauthorize() => _platform.unauthorize();

  /// Fetches Apple Music TTML lyrics for catalog [songId] via the active Web
  /// MusicKit JS session (`syllable-lyrics` with fallback to `lyrics`).
  Future<String?> fetchLyrics(String songId, {String? storefront}) =>
      _platform.fetchLyrics(songId, storefront: storefront);

  /// Opens the Web MusicKit JS sign-in flow on any platform (including macOS
  /// and iOS via `WKWebView`) and returns the web `Media-User-Token`.
  Future<String?> authorizeViaWeb({
    String? developerToken,
    String? appName,
    String? appBuild,
  }) =>
      _platform.authorizeViaWeb(
        developerToken:
            (developerToken != null && developerToken.isNotEmpty)
                ? developerToken
                : kAppleMusicDeveloperToken,
        appName: appName,
        appBuild: appBuild,
      );

  Future<MusicAuthorizationStatus> requestAuthorizationStatus({String? startScreenMessage}) =>
      _platform.requestAuthorizationStatus(startScreenMessage: startScreenMessage);

  Future<MusicAuthorizationStatus> get authorizationStatus => _platform.authorizationStatus;

  Future<String> requestDeveloperToken() => _platform.requestDeveloperToken();

  Future<String> requestUserToken(String developerToken, {String? startScreenMessage}) =>
      _platform.requestUserToken(developerToken, startScreenMessage: startScreenMessage);

  Future<String> get currentCountryCode => _platform.currentCountryCode;

  Stream<MusicSubscription> get onSubscriptionUpdated => _platform.onSubscriptionUpdated;

  Stream<MusicKitError> get onError => _platform.onError;

  // player
  Future<bool> get isPreparedToPlay => _platform.isPreparedToPlay;

  Future<double> get playbackTime => _platform.playbackTime;

  Future<double> get duration => _platform.duration;

  Future<MusicPlayerState> get musicPlayerState => _platform.musicPlayerState;

  Future<void> setPlaybackTime(double seconds) => _platform.setPlaybackTime(seconds);

  Future<void> setVolume(double volume) => _platform.setVolume(volume);

  Stream<MusicPlayerState> get onMusicPlayerStateChanged => _platform.onMusicPlayerStateChanged;

  Future<void> beginSeekingBackward() => _platform.beginSeekingBackward();

  Future<void> beginSeekingForward() => _platform.beginSeekingForward();

  Future<void> endSeeking() => _platform.endSeeking();

  Future<void> pause() => _platform.pause();

  Future<void> play() => _platform.play();

  Future<void> prepareToPlay() => _platform.prepareToPlay();

  Future<void> restartCurrentEntry() => _platform.restartCurrentEntry();

  Future<void> skipToNextEntry() => _platform.skipToNextEntry();

  Future<void> skipToPreviousEntry() => _platform.skipToPreviousEntry();

  Future<void> stop() => _platform.stop();

  Future<void> clearQueue() => _platform.clearQueue();

  Future<void> setQueue(String type, {required ResourceObject item}) => _platform.setQueue(
        type,
        item: item,
      );

  Future<void> setQueueWithItems(
    String type, {
    required List<ResourceObject> items,
    int? startingAt,
  }) =>
      _platform.setQueueWithItems(
        type,
        items: items,
        startingAt: startingAt,
      );

  Stream<MusicPlayerQueue> get onPlayerQueueChanged => _platform.onPlayerQueueChanged;

  Future<MusicPlayerRepeatMode> get repeatMode => _platform.repeatMode;

  Future<void> setRepeatMode(MusicPlayerRepeatMode mode) => _platform.setRepeatMode(mode);

  Future<MusicPlayerRepeatMode> toggleRepeatMode() => _platform.toggleRepeatMode();

  Future<MusicPlayerShuffleMode> get shuffleMode => _platform.shuffleMode;

  Future<void> setShuffleMode(MusicPlayerShuffleMode mode) => _platform.setShuffleMode(mode);

  Future<MusicPlayerShuffleMode> toggleShuffleMode() => _platform.toggleShuffleMode();
}
