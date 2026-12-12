import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:flutter_web_plugins/flutter_web_plugins.dart';
import 'package:music_kit_platform_interface/music_kit_platform_interface.dart';

/// Web implementation of [MusicKitPlatform] using Apple's MusicKit JS v3
/// directly via `dart:js_interop` (no WebView needed on Web).
class MusicKitWeb extends MusicKitPlatform {
  MusicKitWeb();

  static void registerWith(Registrar registrar) {
    MusicKitPlatform.instance = MusicKitWeb();
  }

  static const String _musicKitScriptUrl =
      'https://js-cdn.music.apple.com/musickit/v3/musickit.js';

  String _developerToken = '';
  String _musicUserToken = '';
  String _storefrontId = '';
  String _appName = 'GroovyBox';
  String _appBuild = '1.0.0';

  JSObject? _music;
  bool _listenersAttached = false;
  bool _authWarningSent = false;

  final _playerStateController = StreamController<MusicPlayerState>.broadcast();
  final _playerQueueController = StreamController<MusicPlayerQueue>.broadcast();
  final _subscriptionController =
      StreamController<MusicSubscription>.broadcast();
  final _errorController = StreamController<MusicKitError>.broadcast();

  @override
  Future<void> configure({
    String? developerToken,
    String? musicUserToken,
    String? appName,
    String? appBuild,
    // Web always plays through MusicKit JS; the mode is only a native
    // (Android) routing hint.
    String? authMode,
    String? storefrontId,
  }) async {
    if (developerToken != null && developerToken.isNotEmpty) {
      _developerToken = developerToken;
    }
    if (musicUserToken != null && musicUserToken.isNotEmpty) {
      _musicUserToken = musicUserToken;
      // A fresh configure is a fresh chance for the instance to accept the
      // session; report again if it does not.
      _authWarningSent = false;
    }
    if (storefrontId != null && storefrontId.isNotEmpty) {
      _storefrontId = storefrontId;
    }
    if (appName != null && appName.isNotEmpty) {
      _appName = appName;
    }
    if (appBuild != null && appBuild.isNotEmpty) {
      _appBuild = appBuild;
    }
    if (_developerToken.isNotEmpty) {
      final music = await _ensureConfigured();
      _applyUserToken(music);
      _applyStorefront(music);
    }
  }

  /// Pins the catalog storefront the account actually reads from.
  ///
  /// MusicKit JS defaults to `us` until a storefront is stored or resolved by
  /// `authorize()`. A token injected into a fresh instance therefore resolves
  /// queue ids against the wrong catalog, and `setQueue` fails with "one or
  /// more items could not be resolved" for every account outside the US.
  void _applyStorefront(JSObject instance) {
    if (_storefrontId.isEmpty) return;
    final current = _stringProp(instance, 'storefrontId').toLowerCase();
    if (current == _storefrontId.toLowerCase()) return;
    try {
      instance['storefrontId'] = _storefrontId.toLowerCase().toJS;
    } catch (_) {}
  }

  /// Pushes the stored token into a live instance.
  ///
  /// Called on every configure: the instance outlives the first configure, and
  /// a token that arrived later (a sign-in, a restored connection) must still
  /// reach it. MusicKit refuses the token by leaving `isAuthorized` false,
  /// which would make every track a preview — hence the report.
  void _applyUserToken(JSObject instance) {
    if (_musicUserToken.isEmpty) return;
    final current = _stringProp(instance, 'musicUserToken');
    if (current.isEmpty) {
      try {
        instance['musicUserToken'] = _musicUserToken.toJS;
      } catch (_) {}
    }
    if (_boolProp(instance, 'isAuthorized')) {
      _authWarningSent = false;
      return;
    }
    if (_authWarningSent) return;
    _authWarningSent = true;
    _emitError(
      'ERR_AUTH_REQUIRED',
      'The Apple Music web player did not accept the stored session, so it '
          'can only stream previews. Sign in to Apple Music again.',
    );
  }

  Future<void> _ensureScriptLoaded() async {
    if (globalContext.has('MusicKit')) return;

    final completer = Completer<void>();
    final document = globalContext['document'] as JSObject;

    late final JSFunction onLoaded;
    onLoaded = (() {
      if (!completer.isCompleted) completer.complete();
    }).toJS;
    document.callMethod('addEventListener'.toJS, 'musickitloaded'.toJS, onLoaded);

    final existing = document.callMethod<JSAny?>(
      'querySelector'.toJS,
      'script[src="$_musicKitScriptUrl"]'.toJS,
    );
    if (existing == null || existing.isUndefinedOrNull) {
      final script =
          document.callMethod<JSObject>('createElement'.toJS, 'script'.toJS);
      script['src'] = _musicKitScriptUrl.toJS;
      script['async'] = true.toJS;
      final head = document['head'] as JSObject;
      head.callMethod('appendChild'.toJS, script);
    }

    await completer.future.timeout(
      const Duration(seconds: 15),
      onTimeout: () {
        _emitError('ERR_NETWORK', 'Timed out loading MusicKit JS.');
        throw TimeoutException('Timed out loading MusicKit JS.');
      },
    );
  }

  Future<JSObject> _ensureConfigured() async {
    if (_music != null) return _music!;
    await _ensureScriptLoaded();

    if (_developerToken.isEmpty) {
      _emitError(
        'ERR_NO_DEVELOPER_TOKEN',
        'Apple Music developer token is not configured.',
      );
      throw StateError('Apple Music developer token is not configured.');
    }

    final musicKit = globalContext['MusicKit'] as JSObject;
    final appObj = JSObject();
    appObj['name'] = _appName.toJS;
    appObj['build'] = _appBuild.toJS;

    final configObj = JSObject();
    configObj['developerToken'] = _developerToken.toJS;
    configObj['app'] = appObj;
    if (_storefrontId.isNotEmpty) {
      configObj['storefrontId'] = _storefrontId.toLowerCase().toJS;
    }

    final promise =
        musicKit.callMethod<JSPromise<JSObject>>('configure'.toJS, configObj);
    final instance = await promise.toDart;
    _music = instance;
    _applyUserToken(instance);
    _applyStorefront(instance);

    _attachListeners(instance);
    return instance;
  }

  void _attachListeners(JSObject music) {
    if (_listenersAttached) return;
    _listenersAttached = true;

    void on(String eventName, void Function(JSAny? event) handler) {
      music.callMethod(
        'addEventListener'.toJS,
        eventName.toJS,
        ((JSAny? ev) => handler(ev)).toJS,
      );
    }

    on('playbackStateDidChange', (_) {
      _playerStateController.add(_readPlayerState(music));
    });
    on('playbackTimeDidChange', (_) {
      _noticePreviewPlayback(music);
    });
    on('nowPlayingItemDidChange', (_) {
      _playerQueueController.add(_readQueue(music));
    });
    on('queueItemsDidChange', (_) {
      _playerQueueController.add(_readQueue(music));
    });
    on('queuePositionDidChange', (_) {
      _playerQueueController.add(_readQueue(music));
    });
    on('authorizationStatusDidChange', (_) {
      final authorized = _boolProp(music, 'isAuthorized');
      _musicUserToken = _stringProp(music, 'musicUserToken');
      _subscriptionController.add(
        MusicSubscription(
          canPlayCatalogContent: authorized,
          hasCloudLibraryEnabled: authorized,
          canBecomeSubscriber: !authorized,
        ),
      );
    });
    on('mediaPlaybackError', (ev) {
      String message = 'Apple Music playback error';
      if (ev != null && ev.isA<JSObject>()) {
        final obj = ev as JSObject;
        final msg = _stringProp(obj, 'message');
        final code = _stringProp(obj, 'errorCode');
        if (msg.isNotEmpty) {
          message = msg;
        } else if (code.isNotEmpty) {
          message = code;
        }
      }
      final lower = message.toLowerCase();
      final errCode = (lower.contains('drm') ||
              lower.contains('widevine') ||
              lower.contains('eme'))
          ? 'ERR_DRM_FAILURE'
          : (lower.contains('subscription') || lower.contains('403'))
              ? 'ERR_SUBSCRIPTION_EXPIRED'
              : (lower.contains('network') || lower.contains('offline'))
                  ? 'ERR_NETWORK'
                  : 'ERR_PLAYBACK';
      _emitError(errCode, message);
    });
  }

  void _emitError(String code, String message) {
    _errorController.add(MusicKitError(code: code, message: message));
  }

  /// One notice per item when MusicKit streams a preview instead of the track.
  ///
  /// MusicKit JS silently downgrades when it cannot find a key system (or has
  /// no real session), and the only symptom is a ~30 second playback duration
  /// against a longer catalog duration. Saying it out loud beats a queue that
  /// looks like it is playing.
  String _previewNoticeKey = '';

  void _noticePreviewPlayback(JSObject music) {
    try {
      final now = music['nowPlayingItem']?.dartify();
      if (now is! Map) return;
      final attrs = now['attributes'];
      if (attrs is! Map) return;
      final itemMs = (attrs['durationInMillis'] as num?)?.toInt() ?? 0;
      final rawDuration = music['currentPlaybackDuration'];
      final duration = rawDuration.isA<JSNumber>()
          ? (rawDuration as JSNumber).toDartDouble
          : 0.0;
      if (itemMs < 45000 || duration <= 0 || duration > 32) return;
      final key = '${now['id']}:${duration.round()}';
      if (_previewNoticeKey == key) return;
      _previewNoticeKey = key;
      _emitError(
        'ERR_PREVIEW_ONLY',
        'Apple Music is streaming a 30-second preview. Full playback needs a '
            'signed-in Apple Music web session and a browser with DRM support.',
      );
    } catch (_) {
      // A shape this build does not recognise is not worth a user-facing
      // error; the track still plays whatever MusicKit chose.
    }
  }

  @override
  Future<MusicAuthorizationStatus> get authorizationStatus async {
    final music = _music;
    if (music != null) {
      if (_boolProp(music, 'isAuthorized')) {
        final token = _stringProp(music, 'musicUserToken');
        return MusicAuthorizationStatusAuthorized(
          token.isNotEmpty ? token : _musicUserToken,
        );
      }
      // The live instance is the authority. A stored token that MusicKit did
      // not accept still leaves every track a 30-second preview, so the
      // connection must read as signed out and run the sign-in flow again.
      return MusicAuthorizationStatusNotDetermined();
    }
    if (_musicUserToken.isNotEmpty) {
      return MusicAuthorizationStatusAuthorized(_musicUserToken);
    }
    return MusicAuthorizationStatusNotDetermined();
  }

  @override
  Future<MusicAuthorizationStatus> requestAuthorizationStatus({
    String? startScreenMessage,
  }) async {
    try {
      final music = await _ensureConfigured();
      final tokenPromise = music.callMethod<JSPromise<JSAny?>>('authorize'.toJS);
      final tokenResult = await tokenPromise.toDart;
      final token = tokenResult?.dartify()?.toString() ??
          _stringProp(music, 'musicUserToken');
      if (token.isNotEmpty) {
        _musicUserToken = token;
        return MusicAuthorizationStatusAuthorized(token);
      }
      return MusicAuthorizationStatusDenied();
    } catch (error) {
      _emitError('ERR_AUTH_FAILED', '$error');
      return MusicAuthorizationStatusDenied();
    }
  }

  @override
  Future<void> unauthorize() async {
    _musicUserToken = '';
    final music = _music;
    if (music == null) return;
    try {
      await music.callMethod<JSPromise<JSAny?>>('unauthorize'.toJS).toDart;
    } catch (_) {}
  }

  @override
  Future<String?> authorizeViaWeb({
    required String developerToken,
    String? appName,
    String? appBuild,
  }) async {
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

  @override
  Future<String?> fetchLyrics(String songId, {String? storefront}) async {
    if (songId.isEmpty) return null;
    try {
      final music = await _ensureConfigured();
      final apiObj = music['api'];
      if (apiObj == null || !apiObj.isA<JSObject>()) return null;
      final api = apiObj as JSObject;
      final sf = (storefront != null && storefront.isNotEmpty)
          ? storefront
          : _stringProp(music, 'storefrontId').ifEmpty('us');
      final encodedSf = Uri.encodeComponent(sf);
      final encodedId = Uri.encodeComponent(songId);
      final paths = [
        '/v1/catalog/$encodedSf/songs/$encodedId/syllable-lyrics',
        '/v1/catalog/$encodedSf/songs/$encodedId/lyrics',
      ];
      for (final path in paths) {
        try {
          final resp = await api
              .callMethod<JSPromise<JSAny?>>('music'.toJS, path.toJS)
              .toDart;
          final ttml = _extractTtml(resp);
          if (ttml != null && ttml.isNotEmpty) return ttml;
        } catch (_) {
          // Try next endpoint in fallback chain.
        }
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  static String? _extractTtml(JSAny? response) {
    final dartVal = response?.dartify();
    if (dartVal is! Map) return null;
    final outer = dartVal['data'];
    final list = outer is Map ? outer['data'] : outer;
    if (list is! List || list.isEmpty) return null;
    final first = list.first;
    if (first is! Map) return null;
    final attrs = first['attributes'];
    if (attrs is! Map) return null;
    final ttml = attrs['ttml'];
    return ttml is String && ttml.isNotEmpty ? ttml : null;
  }

  @override
  Future<String> requestDeveloperToken() async => _developerToken;

  @override
  Future<String> requestUserToken(
    String developerToken, {
    String? startScreenMessage,
  }) async {
    if (developerToken.isNotEmpty) {
      _developerToken = developerToken;
    }
    if (_musicUserToken.isNotEmpty) return _musicUserToken;
    final status = await requestAuthorizationStatus(
      startScreenMessage: startScreenMessage,
    );
    if (status is MusicAuthorizationStatusAuthorized) {
      return status.musicUserToken ?? '';
    }
    return '';
  }

  @override
  Future<String> get currentCountryCode async {
    final music = _music;
    if (music != null) {
      final storefront = _stringProp(music, 'storefrontId');
      if (storefront.isNotEmpty) return storefront;
    }
    return 'us';
  }

  @override
  Stream<MusicSubscription> get onSubscriptionUpdated =>
      _subscriptionController.stream;

  @override
  Stream<MusicKitError> get onError => _errorController.stream;

  @override
  Future<bool> get isPreparedToPlay async => _music != null;

  @override
  Future<double> get playbackTime async {
    final music = _music;
    if (music == null) return 0;
    return _numProp(music, 'currentPlaybackTime').toDouble();
  }

  @override
  Future<double> get duration async {
    final music = _music;
    if (music == null) return 0;
    return _numProp(music, 'currentPlaybackDuration').toDouble();
  }

  @override
  Future<void> setPlaybackTime(double seconds) async {
    final music = await _ensureConfigured();
    await music
        .callMethod<JSPromise<JSAny?>>(
          'seekToTime'.toJS,
          seconds.clamp(0.0, double.infinity).toJS,
        )
        .toDart;
  }

  @override
  Future<void> setVolume(double volume) async {
    final music = _music;
    if (music == null) return;
    music['volume'] = volume.clamp(0.0, 1.0).toJS;
  }

  @override
  Future<MusicPlayerState> get musicPlayerState async {
    final music = _music;
    if (music == null) {
      return MusicPlayerState(
        playbackRate: 1.0,
        playbackStatus: MusicPlayerPlaybackStatus.stopped,
        repeatMode: MusicPlayerRepeatMode.none,
        shuffleMode: MusicPlayerShuffleMode.off,
      );
    }
    return _readPlayerState(music);
  }

  @override
  Stream<MusicPlayerState> get onMusicPlayerStateChanged =>
      _playerStateController.stream;

  @override
  Stream<MusicPlayerQueue> get onPlayerQueueChanged =>
      _playerQueueController.stream;

  @override
  Future<void> beginSeekingBackward() async {}

  @override
  Future<void> beginSeekingForward() async {}

  @override
  Future<void> endSeeking() async {}

  @override
  Future<void> play() async {
    final music = await _ensureConfigured();
    await music.callMethod<JSPromise<JSAny?>>('play'.toJS).toDart;
  }

  @override
  Future<void> pause() async {
    final music = _music;
    if (music == null) return;
    await music.callMethod<JSPromise<JSAny?>>('pause'.toJS).toDart;
  }

  @override
  Future<void> stop() async {
    final music = _music;
    if (music == null) return;
    await music.callMethod<JSPromise<JSAny?>>('stop'.toJS).toDart;
  }

  @override
  Future<void> prepareToPlay() async {
    await _ensureConfigured();
  }

  @override
  Future<void> restartCurrentEntry() => setPlaybackTime(0);

  @override
  Future<void> skipToNextEntry() async {
    final music = await _ensureConfigured();
    await music.callMethod<JSPromise<JSAny?>>('skipToNextItem'.toJS).toDart;
  }

  @override
  Future<void> skipToPreviousEntry() async {
    final music = await _ensureConfigured();
    await music.callMethod<JSPromise<JSAny?>>('skipToPreviousItem'.toJS).toDart;
  }

  @override
  Future<void> clearQueue() async {
    final music = _music;
    if (music == null) return;
    try {
      await music.callMethod<JSPromise<JSAny?>>('stop'.toJS).toDart;
    } catch (_) {}
    _playerQueueController.add(MusicPlayerQueue(entries: const []));
  }

  @override
  Future<void> setQueue(String type, {required ResourceObject item}) =>
      setQueueWithItems(type, items: [item]);

  @override
  Future<void> setQueueWithItems(
    String type, {
    required List<ResourceObject> items,
    int? startingAt,
  }) async {
    final music = await _ensureConfigured();
    final ids = [
      for (final item in items)
        if (item['id'] != null && item['id'].toString().isNotEmpty)
          item['id'].toString(),
    ];
    if (ids.isEmpty) {
      await clearQueue();
      return;
    }

    final descriptor = JSObject();
    descriptor['startWith'] = (startingAt ?? 0).toJS;
    switch (type.toLowerCase()) {
      case 'stations' || 'station':
        descriptor['station'] = ids.first.toJS;
      case 'albums' || 'album':
        descriptor['album'] = ids.first.toJS;
      case 'playlists' || 'playlist':
        descriptor['playlist'] = ids.first.toJS;
      default:
        descriptor['songs'] = ids.map((e) => e.toJS).toList().toJS;
    }

    await music
        .callMethod<JSPromise<JSAny?>>('setQueue'.toJS, descriptor)
        .toDart;
    _playerQueueController.add(_readQueue(music));
  }

  @override
  Future<MusicPlayerRepeatMode> get repeatMode async {
    final music = _music;
    if (music == null) return MusicPlayerRepeatMode.none;
    return _readRepeatMode(music);
  }

  @override
  Future<void> setRepeatMode(MusicPlayerRepeatMode mode) async {
    final music = _music;
    if (music == null) return;
    music['repeatMode'] = mode.index.toJS;
  }

  @override
  Future<MusicPlayerRepeatMode> toggleRepeatMode() async {
    final current = await repeatMode;
    final next = MusicPlayerRepeatMode
        .values[(current.index + 1) % MusicPlayerRepeatMode.values.length];
    await setRepeatMode(next);
    return next;
  }

  @override
  Future<MusicPlayerShuffleMode> get shuffleMode async {
    final music = _music;
    if (music == null) return MusicPlayerShuffleMode.off;
    return _readShuffleMode(music);
  }

  @override
  Future<void> setShuffleMode(MusicPlayerShuffleMode mode) async {
    final music = _music;
    if (music == null) return;
    music['shuffleMode'] = mode.index.toJS;
  }

  @override
  Future<MusicPlayerShuffleMode> toggleShuffleMode() async {
    final current = await shuffleMode;
    final next = current == MusicPlayerShuffleMode.off
        ? MusicPlayerShuffleMode.songs
        : MusicPlayerShuffleMode.off;
    await setShuffleMode(next);
    return next;
  }

  MusicPlayerState _readPlayerState(JSObject music) {
    final rate = _numProp(music, 'playbackRate', fallback: 1.0);
    final rawState = _numProp(music, 'playbackState').toInt();
    // MusicKit JS v3 PlaybackStates:
    // none=0, loading=1, playing=2, paused=3, stopped=4, ended=5, seeking=6,
    // waiting=8, stalled=9, completed=10
    final status = switch (rawState) {
      1 || 2 || 8 => MusicPlayerPlaybackStatus.playing,
      3 => MusicPlayerPlaybackStatus.paused,
      9 => MusicPlayerPlaybackStatus.interrupted,
      6 => MusicPlayerPlaybackStatus.seekingForward,
      _ => MusicPlayerPlaybackStatus.stopped,
    };
    return MusicPlayerState(
      playbackRate: rate,
      playbackStatus: status,
      repeatMode: _readRepeatMode(music),
      shuffleMode: _readShuffleMode(music),
    );
  }

  MusicPlayerRepeatMode _readRepeatMode(JSObject music) {
    final raw = _numProp(music, 'repeatMode').toInt();
    return MusicPlayerRepeatMode.values[raw.clamp(0, 2)];
  }

  MusicPlayerShuffleMode _readShuffleMode(JSObject music) {
    final raw = _numProp(music, 'shuffleMode').toInt();
    return raw == 0 ? MusicPlayerShuffleMode.off : MusicPlayerShuffleMode.songs;
  }

  MusicPlayerQueue _readQueue(JSObject music) {
    final entries = <MusicPlayerQueueEntry>[];
    final queueObj = music['queue'];
    if (queueObj != null && queueObj.isA<JSObject>()) {
      final rawItems = (queueObj as JSObject)['items'];
      if (rawItems != null && rawItems.isA<JSArray>()) {
        final list = (rawItems as JSArray).toDart;
        for (var i = 0; i < list.length; i++) {
          final item = list[i];
          if (item != null && item.isA<JSObject>()) {
            entries.add(_parseQueueEntry(item as JSObject, i));
          }
        }
      }
    }
    MusicPlayerQueueEntry? current;
    final nowPlaying = music['nowPlayingItem'];
    if (nowPlaying != null && nowPlaying.isA<JSObject>()) {
      current = _parseQueueEntry(nowPlaying as JSObject, 0);
    }
    return MusicPlayerQueue(entries: entries, currentEntry: current);
  }

  MusicPlayerQueueEntry _parseQueueEntry(JSObject item, int index) {
    final id = _stringProp(item, 'id');
    final attrsObj = item['attributes'];
    final attrs = (attrsObj != null && attrsObj.isA<JSObject>())
        ? attrsObj as JSObject
        : null;
    final name = attrs != null
        ? _stringProp(attrs, 'name')
        : _stringProp(item, 'title');
    final artistName = attrs != null
        ? _stringProp(attrs, 'artistName')
        : _stringProp(item, 'artistName');
    final albumName = attrs != null
        ? _stringProp(attrs, 'albumName')
        : _stringProp(item, 'albumName');
    final durationMillis = attrs != null
        ? _numProp(attrs, 'durationInMillis').toInt()
        : (_numProp(item, 'playbackDuration') * 1000).round();

    Map<String, dynamic>? artworkMap;
    if (attrs != null) {
      final artObj = attrs['artwork'];
      if (artObj != null && artObj.isA<JSObject>()) {
        final art = artObj as JSObject;
        final url = _stringProp(art, 'url');
        if (url.isNotEmpty) {
          artworkMap = {
            'url': url,
            'width': _numProp(art, 'width').toInt(),
            'height': _numProp(art, 'height').toInt(),
          };
        }
      }
    }

    return MusicPlayerQueueEntry.fromJson({
      'id': id.isNotEmpty ? id : 'entry-$index',
      'title': name,
      'subtitle': artistName.isNotEmpty ? artistName : null,
      if (artworkMap != null) 'artwork': artworkMap,
      'item': {
        'id': id,
        'type': _stringProp(item, 'type').ifEmpty('songs'),
        'href': _stringProp(item, 'href').ifEmptyNull(),
        'attributes': {
          'name': name,
          'artistName': artistName,
          'albumName': albumName,
          'durationInMillis': durationMillis,
          if (artworkMap != null) 'artwork': artworkMap,
        },
      },
    });
  }

  static String _stringProp(JSObject obj, String key) {
    final value = obj[key];
    if (value == null || value.isUndefinedOrNull) return '';
    return value.dartify()?.toString() ?? '';
  }

  static bool _boolProp(JSObject obj, String key) {
    final value = obj[key];
    if (value == null || value.isUndefinedOrNull) return false;
    return value.dartify() == true;
  }

  static num _numProp(JSObject obj, String key, {num fallback = 0}) {
    final value = obj[key];
    if (value == null || value.isUndefinedOrNull) return fallback;
    final dartVal = value.dartify();
    return dartVal is num ? dartVal : fallback;
  }
}

extension on String {
  String ifEmpty(String fallback) => isEmpty ? fallback : this;
  String? ifEmptyNull() => isEmpty ? null : this;
}
