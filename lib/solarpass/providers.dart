import 'dart:async';
import 'dart:convert';

import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show AppLifecycleListener;
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/app.dart';
import '../core/connectivity.dart';
import '../library/models.dart';
import '../library/providers.dart';
import '../library/source.dart';
import '../player/player.dart';
import '../pulsar/client.dart';
import 'client.dart';
import 'models.dart';
import 'pending_scrobbles.dart';

/// How much of a track must be heard before it counts as a scrobble.
///
/// Last.fm's own rule is a half; a quarter is what someone skipping through a
/// playlist still means by "I listened to that". The comparison is done in
/// milliseconds so no float rounding decides a borderline track.
const _kScrobbleFraction = 0.25;

/// Tracks shorter than this are never scrobbled, matching Last.fm, which
/// ignores anything under 30 seconds rather than logging a jingle.
const _kMinScrobbleDuration = Duration(seconds: 30);

/// A row with no length of its own (a station) has no fraction to reach, so
/// it needs this much listening instead.
const _kUnknownDurationThreshold = Duration(seconds: 30);

/// Now-playing broadcasts coalesce over this window: skipping through a list
/// announces the track the user settles on, not every one passed over.
const _kPresenceDebounce = Duration(seconds: 2);

/// How often the presence lease is renewed while a track plays. The lease
/// itself is five minutes; this leaves two renewals of slack.
const _kHeartbeatInterval = Duration(seconds: 150);

/// How long a paused track stays up as presence before it is cleared.
const _kPauseGrace = Duration(seconds: 30);

/// Whether a play counts as a scrobble.
///
/// A quarter of the track is the bar: it is what someone who skipped ahead
/// still heard enough of to mean it, and it keeps a browse-through playlist
/// from logging rows the listener passed over. A row with no length of its
/// own (a station) has no fraction to take, so it needs
/// [_kUnknownDurationThreshold] instead. Rows shorter than
/// [_kMinScrobbleDuration] never count.
bool isScrobbleEligible({
  required Duration duration,
  required Duration listened,
}) {
  if (duration > Duration.zero && duration < _kMinScrobbleDuration) {
    return false;
  }
  final needed = duration > Duration.zero
      ? Duration(
          microseconds: (duration.inMicroseconds * _kScrobbleFraction).round(),
        )
      : _kUnknownDurationThreshold;
  return listened >= needed;
}

const _kSolarpassSessionKey = 'solarpass_oauth_session';

const _kSolarpassAccountKey = 'solarpass_user_account';
const _kSolarpassConfigKey = 'solarpass_settings_config';

/// The stored account's id, without asking the network or building the
/// account provider. Callers that only need to know *which* account a stored
/// decision belongs to use this.
String? storedSolarpassAccountId(SharedPreferences prefs) {
  final raw = prefs.getString(_kSolarpassAccountKey);
  if (raw == null || raw.isEmpty) return null;
  try {
    final decoded = jsonDecode(raw);
    if (decoded is Map) {
      final id = decoded['id']?.toString();
      return id == null || id.isEmpty ? null : id;
    }
  } on FormatException {
    // A corrupt profile is treated as absent; the next sign-in replaces it.
  }
  return null;
}

final solarpassConfigProvider =
    NotifierProvider<SolarpassConfigNotifier, SolarpassConfig>(
      SolarpassConfigNotifier.new,
    );

class SolarpassConfigNotifier extends Notifier<SolarpassConfig> {
  @override
  SolarpassConfig build() {
    final prefs = ref.watch(sharedPreferencesProvider);
    final raw = prefs.getString(_kSolarpassConfigKey);
    if (raw != null && raw.isNotEmpty) {
      try {
        final map = jsonDecode(raw) as Map<String, dynamic>;
        return SolarpassConfig.fromJson(map);
      } catch (_) {}
    }
    return const SolarpassConfig();
  }

  Future<void> update(SolarpassConfig config) async {
    state = config;
    final prefs = ref.read(sharedPreferencesProvider);
    await prefs.setString(_kSolarpassConfigKey, jsonEncode(config.toJson()));
  }

  Future<void> setScrobbleEnabled(bool enabled) async {
    await update(state.copyWith(scrobbleEnabled: enabled));
  }
}

final solarpassClientProvider = Provider<SolarpassClient>((ref) {
  final config = ref.watch(solarpassConfigProvider);
  return SolarpassClient(config: config);
});

final solarpassSessionProvider =
    AsyncNotifierProvider<SolarpassSessionNotifier, OAuthSession?>(
      SolarpassSessionNotifier.new,
    );

class SolarpassSessionNotifier extends AsyncNotifier<OAuthSession?> {
  @override
  Future<OAuthSession?> build() async {
    final prefs = ref.watch(sharedPreferencesProvider);
    final raw = prefs.getString(_kSolarpassSessionKey);
    if (raw == null || raw.isEmpty) return null;
    try {
      final json = jsonDecode(raw) as Map<String, dynamic>;
      final session = OAuthSession.fromJson(json);
      return session;
    } catch (_) {
      await prefs.remove(_kSolarpassSessionKey);
      return null;
    }
  }

  Future<void> _saveSession(OAuthSession session) async {
    final prefs = ref.read(sharedPreferencesProvider);
    await prefs.setString(_kSolarpassSessionKey, jsonEncode(session.toJson()));
    state = AsyncData(session);
  }

  /// Ensures a valid access token, refreshing if needed.
  ///
  /// A caller can arrive before [build] has finished — a first frame that
  /// asks for a share link, the sync panel opening on launch — and this
  /// notifier's state is still `AsyncLoading` then. That is "not loaded yet",
  /// not "signed out", so the build is awaited rather than answered with the
  /// null it has not filled in.
  Future<OAuthSession?> validSession() async {
    var current = state.value;
    if (current == null && state.isLoading) current = await future;
    if (current == null) return null;
    // A refresh is a network request. Offline the stored token is the best
    // answer available; the caller either queues its work or reports the
    // failure, and the next online read refreshes as usual.
    if (!ref.read(networkStatusProvider)) return current;
    if (!current.needsRefresh) return current;

    if (current.refreshToken == null || current.refreshToken!.isEmpty) {
      if (current.isExpired) {
        await signOut();
        return null;
      }
      return current;
    }

    try {
      final client = ref.read(solarpassClientProvider);
      final refreshed = await client.refresh(current);
      await _saveSession(refreshed);
      return refreshed;
    } catch (e) {
      debugPrint('[Solarpass] Refresh failed: $e');
      if (current.isExpired) {
        await signOut();
        return null;
      }
      return current;
    }
  }

  Future<OAuthSession> signInBrowser() async {
    final client = ref.read(solarpassClientProvider);
    state = const AsyncLoading();
    try {
      final session = await client.authorizeBrowser();
      await _saveSession(session);
      // The account notifier watches the session, so the saved state rebuilds
      // it; reading it back here would make the two providers depend on one
      // another, which Riverpod refuses.
      return session;
    } catch (error, stack) {
      state = AsyncError(error, stack);
      rethrow;
    }
  }

  Future<OAuthSession> signInDevice({
    required void Function(DeviceAuthorization authorization) onDeviceCode,
  }) async {
    final client = ref.read(solarpassClientProvider);
    state = const AsyncLoading();
    try {
      final session = await client.authorizeDevice(onDeviceCode: onDeviceCode);
      await _saveSession(session);
      // Rebuilt by the session watch above; see signInBrowser.
      return session;
    } catch (error, stack) {
      state = AsyncError(error, stack);
      rethrow;
    }
  }

  Future<void> signOut() async {
    final current = state.value;
    final client = ref.read(solarpassClientProvider);
    if (current != null) {
      try {
        await client.clearPresenceActivity(session: current);
      } catch (_) {}
    }
    final prefs = ref.read(sharedPreferencesProvider);
    await prefs.remove(_kSolarpassSessionKey);
    await prefs.remove(_kSolarpassAccountKey);
    // A queued scrobble belongs to the account that earned it. Signing out
    // must not hand it to whoever signs in next.
    await PendingScrobbleStore(prefs).save(const []);
    state = const AsyncData(null);
    // The account notifier watches the session: its rebuild sees the null and
    // drops the profile, so nothing else is invalidated from here.
  }
}

final solarpassAccountProvider =
    AsyncNotifierProvider<SolarpassAccountNotifier, SolarpassAccount?>(
      SolarpassAccountNotifier.new,
    );

class SolarpassAccountNotifier extends AsyncNotifier<SolarpassAccount?> {
  @override
  Future<SolarpassAccount?> build() async {
    final sessionAsync = ref.watch(solarpassSessionProvider);
    final session = sessionAsync.value;
    if (session == null) return null;

    final prefs = ref.watch(sharedPreferencesProvider);
    final cached = prefs.getString(_kSolarpassAccountKey);
    SolarpassAccount? account;
    if (cached != null && cached.isNotEmpty) {
      try {
        account = SolarpassAccount.fromJson(
          jsonDecode(cached) as Map<String, dynamic>,
        );
      } catch (_) {}
    }

    // Refresh the profile in the background when there is a network to ask.
    // Offline the stored account is the whole answer until the path returns.
    if (ref.read(networkStatusProvider)) _fetchAndUpdate(session);
    return account;
  }

  Future<void> refresh() async {
    if (!ref.read(networkStatusProvider)) return;
    final session = await ref
        .read(solarpassSessionProvider.notifier)
        .validSession();
    if (session == null) {
      state = const AsyncData(null);
      return;
    }
    state = const AsyncLoading();
    state = await AsyncValue.guard(() => _fetchAndUpdate(session));
  }

  Future<SolarpassAccount?> _fetchAndUpdate(OAuthSession session) async {
    try {
      final client = ref.read(solarpassClientProvider);
      final account = await client.fetchCurrentAccount(session);
      final prefs = ref.read(sharedPreferencesProvider);
      await prefs.setString(
        _kSolarpassAccountKey,
        jsonEncode(account.toJson()),
      );
      state = AsyncData(account);
      return account;
    } catch (e, stack) {
      debugPrint('[Solarpass] Error fetching account profile: $e');
      if (state.value == null) {
        state = AsyncError(e, stack);
      }
      return state.value;
    }
  }
}

/// Status text for current presence scrobble.
class ScrobbleStatus {
  const ScrobbleStatus({
    required this.isScrobbling,
    this.currentTrack,
    this.lastError,
  });

  final bool isScrobbling;
  final String? currentTrack;
  final String? lastError;
}

final solarpassScrobbleStatusProvider =
    NotifierProvider<SolarpassScrobbleStatusNotifier, ScrobbleStatus>(
      SolarpassScrobbleStatusNotifier.new,
    );

class SolarpassScrobbleStatusNotifier extends Notifier<ScrobbleStatus> {
  @override
  ScrobbleStatus build() => const ScrobbleStatus(isScrobbling: false);

  void update({
    required bool isScrobbling,
    String? currentTrack,
    String? lastError,
  }) {
    state = ScrobbleStatus(
      isScrobbling: isScrobbling,
      currentTrack: currentTrack,
      lastError: lastError,
    );
  }
}

/// Central presence scrobbler that listens to [playbackProvider] and syncs with
/// Solar Network.
final solarpassScrobblerProvider = Provider<SolarpassScrobbler>((ref) {
  final scrobbler = SolarpassScrobbler(ref);
  ref.onDispose(scrobbler.dispose);
  scrobbler.init();
  return scrobbler;
});

class SolarpassScrobbler {
  SolarpassScrobbler(this._ref);

  final Ref _ref;
  Timer? _heartbeatTimer;
  Timer? _pauseDebounceTimer;
  Timer? _presenceTimer;
  String? _lastScrobbledKey;
  bool _presenceActive = false;
  bool _disposed = false;
  bool _flushing = false;
  AppLifecycleListener? _lifecycle;

  late final PendingScrobbleStore _pending = PendingScrobbleStore(
    _ref.read(sharedPreferencesProvider),
  );

  LibrarySong? _activeSong;
  DateTime? _playStartedAt;
  Duration _listenedDuration = Duration.zero;
  DateTime? _lastResumeTime;

  /// The source map at the last moment the Ref was alive. A play committed by
  /// `dispose` still needs a stable track key, and provider reads are not
  /// safe once the container is tearing down.
  Map<String, LibrarySource> _sources = const {};

  void init() {
    // Resolve the queue's store now, while the Ref is alive: `dispose` commits
    // the last play, and that write must not be the first read of prefs after
    // the container has started tearing down.
    _pending.load();
    _sources = _ref.read(librarySourceByIdProvider);
    _ref.listen<PlaybackState>(playbackProvider, (prev, next) {
      _onPlaybackChanged(prev, next);
    });
    // Listen to scrobble settings toggle
    _ref.listen<SolarpassConfig>(solarpassConfigProvider, (prev, next) {
      if (prev?.scrobbleEnabled == true && !next.scrobbleEnabled) {
        _clearPresence();
      } else if (prev?.scrobbleEnabled == false && next.scrobbleEnabled) {
        _schedulePresence();
        unawaited(_flushPendingScrobbles());
      }
    });
    // The network came back: upload what was earned offline, then tell the
    // account what is playing now. Losing the network only stops the
    // broadcasts; the listen itself keeps being counted locally.
    _ref.listen<bool>(networkStatusProvider, (previous, online) {
      if (_disposed) return;
      if (online) {
        unawaited(_flushPendingScrobbles());
        _schedulePresence();
      } else {
        _presenceTimer?.cancel();
        _presenceTimer = null;
        _heartbeatTimer?.cancel();
        _heartbeatTimer = null;
        _ref
            .read(solarpassScrobbleStatusProvider.notifier)
            .update(isScrobbling: false, currentTrack: null);
      }
    });
    // Coming back to the window is the moment a device that was offline in
    // the background is most likely to have a path again: flush the queue and
    // announce what is playing rather than waiting for an event the platform
    // may have delivered while the engine was asleep.
    try {
      _lifecycle = AppLifecycleListener(
        onResume: () {
          unawaited(_flushPendingScrobbles());
          _schedulePresence();
        },
      );
    } catch (_) {
      // A test or a headless build has no widget binding; the queue still
      // flushes on the connectivity stream and on the next launch.
    }
    // A launch that is online has a queue from the previous offline session.
    unawaited(_flushPendingScrobbles());
  }

  void _onPlaybackChanged(PlaybackState? prev, PlaybackState next) {
    if (_disposed) return;
    final config = _ref.read(solarpassConfigProvider);
    if (!config.scrobbleEnabled) return;

    if (next.playbackFailed) {
      if (prev?.playbackFailed != true) {
        // Playback failed (e.g. unsupported format or stream error): discard
        // the active listen without committing so it never enters scrobble
        // history.
        _discardPendingScrobble();
        unawaited(_clearPresence());
      }
      return;
    }

    final song = next.current;
    final isPlaying = next.playing && song != null;

    if (isPlaying) {
      _pauseDebounceTimer?.cancel();
      _pauseDebounceTimer = null;

      final key = '${song.sourceId}:${song.id}';
      if (_lastScrobbledKey != key) {
        // Different song started: finalize previous song scrobble if eligible
        _commitPendingScrobble();

        _activeSong = song;
        _playStartedAt = clock.now();
        _listenedDuration = Duration.zero;
        _lastResumeTime = clock.now();
        _lastScrobbledKey = key;
        // Only a change or a resume arms the broadcast: position ticks land
        // here every second and would otherwise keep pushing it back.
        _schedulePresence();
      } else if (prev?.playing != true) {
        // Resumed playing the same song. If the pause outlived
        // [_kPauseGrace] the play was already committed, so this opens a new
        // one; otherwise the same play simply continues.
        if (_activeSong == null) {
          _activeSong = song;
          _playStartedAt = clock.now();
          _listenedDuration = Duration.zero;
        }
        _lastResumeTime = clock.now();
        _schedulePresence();
      }
      _ensureHeartbeat();
    } else {
      // Paused or playback stopped
      _presenceTimer?.cancel();
      _presenceTimer = null;
      if (_lastResumeTime != null) {
        _listenedDuration += clock.now().difference(_lastResumeTime!);
        _lastResumeTime = null;
      }

      _heartbeatTimer?.cancel();
      _heartbeatTimer = null;

      if (song == null) {
        // Queue finished or cleared: commit pending scrobble and clear presence
        _commitPendingScrobble();
        _clearPresence();
      } else {
        // Paused on track. A pause is not an ending — the listener may come
        // back — but it is the last moment this play can be counted: an app
        // that closes, a queue never resumed, a track finished as the last
        // one. Waiting for the *next* track to start is what left whole
        // sessions of listening unrecorded, so the commit happens after the
        // grace period, together with clearing presence.
        _pauseDebounceTimer ??= Timer(_kPauseGrace, () {
          if (_disposed || _ref.read(playbackProvider).playing) return;
          _commitPendingScrobble();
          _clearPresence();
        });
      }
    }
  }

  void _commitPendingScrobble() {
    if (_activeSong == null) return;
    if (_lastResumeTime != null) {
      _listenedDuration += clock.now().difference(_lastResumeTime!);
      _lastResumeTime = null;
    }

    final song = _activeSong!;
    final listened = _listenedDuration;
    final playedAt = _playStartedAt ?? clock.now();

    if (isScrobbleEligible(duration: song.duration, listened: listened)) {
      _submitPermanentScrobble(song, listened, playedAt);
    }

    _activeSong = null;
    _listenedDuration = Duration.zero;
    _playStartedAt = null;
  }

  void _discardPendingScrobble() {
    _activeSong = null;
    _listenedDuration = Duration.zero;
    _playStartedAt = null;
    _lastResumeTime = null;
    _lastScrobbledKey = null;
    _presenceTimer?.cancel();
    _presenceTimer = null;
    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;
    _pauseDebounceTimer?.cancel();
    _pauseDebounceTimer = null;
  }

  Future<void> _submitPermanentScrobble(
    LibrarySong song,
    Duration listened,
    DateTime playedAt,
  ) async {
    final sources = _disposed ? _sources : _ref.read(librarySourceByIdProvider);
    final artUri = sources[song.sourceId]?.artworkUri(song.artId);
    final pending = PendingScrobble(
      title: song.title,
      artist: song.artist,
      album: song.album,
      duration: song.duration,
      listened: listened,
      artworkUrl: artUri?.toString(),
      trackId: pulsarTrackKey(song, sources),
      playedAt: playedAt,
    );

    // The transport is going away. The queue write is local and safe after
    // dispose; asking for a session or a client is not, so the listen waits
    // for the next launch's flush.
    if (_disposed) {
      await _queuePending(pending);
      return;
    }

    // A signed-out listener has no account to scrobble to; there is nothing
    // to queue either. Offline, `validSession` answers from disk without a
    // refresh, which is what makes this safe to ask here.
    final session = await _ref
        .read(solarpassSessionProvider.notifier)
        .validSession();
    if (session == null) return;

    // Offline the listen still happened; the account simply cannot be told
    // yet.
    if (!_ref.read(networkStatusProvider)) {
      await _queuePending(pending);
      return;
    }

    final client = _ref.read(solarpassClientProvider);
    try {
      await client.submitScrobble(
        session: session,
        title: pending.title,
        artist: pending.artist,
        album: pending.album,
        duration: pending.duration,
        listened: pending.listened,
        artworkUrl: pending.artworkUrl,
        trackId: pending.trackId,
        playedAt: pending.playedAt,
      );
    } catch (e) {
      debugPrint('[Solarpass] Submit scrobble error: $e');
      // A server that is down is the same case as no network: the listen is
      // kept and retried when the account can be reached.
      await _queuePending(pending);
    }
  }

  /// Keeps a scrobble for later without letting a failed queue write surface
  /// as an unhandled error from a background commit.
  Future<void> _queuePending(PendingScrobble pending) async {
    try {
      await _pending.add(pending);
    } catch (error) {
      debugPrint('[Solarpass] Could not queue scrobble: $error');
    }
  }

  /// Uploads the listens queued while the account could not be reached.
  ///
  /// One request at a time, oldest first, stopping at the first refusal so a
  /// server that is still down is not asked a hundred times. Whatever was not
  /// accepted stays in the queue.
  Future<void> _flushPendingScrobbles() async {
    if (_disposed ||
        _flushing ||
        !_ref.read(networkStatusProvider) ||
        !_ref.read(solarpassConfigProvider).scrobbleEnabled) {
      return;
    }
    final entries = _pending.load();
    if (entries.isEmpty) return;

    _flushing = true;
    try {
      final session = await _ref
          .read(solarpassSessionProvider.notifier)
          .validSession();
      if (session == null || _disposed) return;

      final client = _ref.read(solarpassClientProvider);
      final originalKeys = {for (final entry in entries) entry.key};
      final remaining = <PendingScrobble>[];
      for (var index = 0; index < entries.length; index++) {
        final entry = entries[index];
        try {
          await client.submitScrobble(
            session: session,
            title: entry.title,
            artist: entry.artist,
            album: entry.album,
            duration: entry.duration,
            listened: entry.listened,
            artworkUrl: entry.artworkUrl,
            trackId: entry.trackId,
            playedAt: entry.playedAt,
          );
        } catch (error) {
          debugPrint('[Solarpass] Pending scrobble still queued: $error');
          remaining.addAll(entries.sublist(index));
          break;
        }
      }
      // Writes are serialized, and only the entries this run saw are removed.
      // A scrobble that landed while the network was answering is new work,
      // not something this older snapshot may overwrite.
      await _pending.update(
        (current) => [
          ...remaining,
          for (final entry in current)
            if (!originalKeys.contains(entry.key)) entry,
        ],
      );
    } catch (error) {
      debugPrint('[Solarpass] Could not update the scrobble queue: $error');
    } finally {
      _flushing = false;
    }
  }

  void _ensureHeartbeat() {
    if (!_ref.read(networkStatusProvider)) return;
    // Renew the lease while the track plays. Position ticks re-enter here
    // every second, so the timer is created once and left alone: recreating
    // it on each tick would push the first renewal out forever.
    _heartbeatTimer ??= Timer.periodic(_kHeartbeatInterval, (_) {
      _schedulePresence();
    });
  }

  /// Broadcasts the current track after [_kPresenceDebounce] of quiet.
  ///
  /// Every track change and resume only arms the timer, so a listener
  /// skipping down a playlist announces the row they stop on rather than each
  /// one they pass. The heartbeat and the settings toggle go through here too,
  /// which keeps one place responsible for what presence says.
  void _schedulePresence() {
    if (!_ref.read(solarpassConfigProvider).scrobbleEnabled ||
        !_ref.read(networkStatusProvider)) {
      return;
    }
    _presenceTimer?.cancel();
    _presenceTimer = Timer(_kPresenceDebounce, () {
      _presenceTimer = null;
      if (_disposed) return;
      final playback = _ref.read(playbackProvider);
      final song = playback.current;
      if (!playback.playing || song == null) return;
      _scrobbleTrack(song, playback.position);
    });
  }

  Future<void> _scrobbleTrack(LibrarySong song, Duration position) async {
    if (_disposed) return;
    if (!_ref.read(networkStatusProvider)) {
      _ref
          .read(solarpassScrobbleStatusProvider.notifier)
          .update(isScrobbling: false, currentTrack: null);
      return;
    }
    final session = await _ref
        .read(solarpassSessionProvider.notifier)
        .validSession();
    if (_disposed) return;
    if (session == null) {
      _ref
          .read(solarpassScrobbleStatusProvider.notifier)
          .update(isScrobbling: false, currentTrack: null);
      return;
    }

    final client = _ref.read(solarpassClientProvider);
    final sources = _ref.read(librarySourceByIdProvider);
    final artUri = sources[song.sourceId]?.artworkUri(song.artId);

    try {
      _presenceActive = true;
      await client.setPresenceActivity(
        session: session,
        title: song.title,
        artist: song.artist,
        album: song.album,
        duration: song.duration,
        position: position,
        artworkUrl: artUri?.toString(),
        trackId: pulsarTrackKey(song, sources),
      );
      if (_disposed) return;
      final displayTrack = song.artist != null
          ? '${song.title} · ${song.artist}'
          : song.title;
      _ref
          .read(solarpassScrobbleStatusProvider.notifier)
          .update(
            isScrobbling: true,
            currentTrack: displayTrack,
            lastError: null,
          );
    } catch (e) {
      if (_disposed) return;
      debugPrint('[Solarpass] Scrobble error: $e');
      final displayTrack = song.artist != null
          ? '${song.title} · ${song.artist}'
          : song.title;
      _ref
          .read(solarpassScrobbleStatusProvider.notifier)
          .update(
            isScrobbling: false,
            currentTrack: displayTrack,
            lastError: e.toString(),
          );
    }
  }

  Future<void> _clearPresence() async {
    _lastScrobbledKey = null;
    _presenceTimer?.cancel();
    _presenceTimer = null;
    _pauseDebounceTimer?.cancel();
    _pauseDebounceTimer = null;
    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;
    _ref
        .read(solarpassScrobbleStatusProvider.notifier)
        .update(isScrobbling: false, currentTrack: null);
    if (!_presenceActive) return;
    _presenceActive = false;
    if (!_ref.read(networkStatusProvider)) return;
    final session = await _ref
        .read(solarpassSessionProvider.notifier)
        .validSession();
    if (_disposed || session == null) return;

    final client = _ref.read(solarpassClientProvider);
    try {
      await client.clearPresenceActivity(session: session);
    } catch (_) {}
  }

  void dispose() {
    _disposed = true;
    _lifecycle?.dispose();
    _lifecycle = null;
    _commitPendingScrobble();
    _presenceTimer?.cancel();
    _heartbeatTimer?.cancel();
    _pauseDebounceTimer?.cancel();
  }
}
