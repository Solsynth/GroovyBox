import 'dart:async';

import 'package:groovy_box/library/apple_kit.dart';
import 'package:groovy_box/library/models.dart';
import 'package:groovy_box/library/source.dart';
import 'package:music_kit/music_kit.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'apple_player.g.dart';

/// The platform players the app can hand a queue to.
///
/// One seam for every source that has no stream URL: today only Apple Music,
/// but the transport asks the *source* which engine it wants
/// ([LibrarySource.usesPlatformPlayer]) and never the kind.
@Riverpod(keepAlive: true)
MusicKitClient musicKitClient(Ref ref) => MusicKitClient();

/// Drives the system's Apple Music player on behalf of the transport.
///
/// The app's queue and the system's are kept equal: the system player is
/// handed the run of tracks from the current one onward, so when a track ends
/// it advances *itself* — the app then follows the index it reports. Handing
/// it a single item instead (the obvious reading of "the app owns the queue")
/// makes it stop dead at the end of that item, because it has nothing to
/// advance to.
///
/// What the system adds on top is playback itself, its position clock, its
/// pause/interrupt handling and its own end-of-track behaviour.
class ApplePlayer {
  ApplePlayer(
    this._client, {
    required this.onStatus,
    required this.onPosition,
    required this.onAdvance,
    this.onCompleted,
    this.onTrack,
    this.onQueue,
    this.onError,
    required this.sourceFor,
  });

  final MusicKitClient _client;
  final void Function(ApplePlayerStatus status) onStatus;
  final void Function(Duration position) onPosition;

  /// Called with the index in the *app's* queue when the system player moved
  /// there by itself.
  final void Function(int index) onAdvance;

  /// Called when the system player stopped because it ran out of entries.
  ///
  /// The platform forwards no end-of-track event, so this is how the transport
  /// learns that the last track of a run finished and the next row — which may
  /// belong to the app's own player — is due. The player is still "started"
  /// when this fires; the transport decides what plays next.
  final void Function()? onCompleted;

  /// Called with the track the system reports, which for a station is the
  /// only statement of what is on the air: a station generates its own run
  /// and the app never asked for those tracks.
  final void Function(AppleQueueEntry entry)? onTrack;

  /// Called with the system player's whole queue. A station's run is generated
  /// by the system, so this is the only way to list what is coming.
  final void Function(AppleQueue queue)? onQueue;

  /// Called for failures the transport has to act on — a MusicKit JS host that
  /// is not really signed in only streams previews, and silently pretending to
  /// play it would enter a clip in the play history.
  final void Function(MusicKitError error)? onError;

  /// Resolves which source owns an item, so the bridge can ask it for the
  /// resource shape the platform player needs. Null when the source is gone.
  final PlatformPlayedSource? Function(LibrarySong song)? sourceFor;

  StreamSubscription<ApplePlayerStatus>? _statusSub;
  StreamSubscription<int>? _queueSub;
  StreamSubscription<AppleQueueEntry>? _trackSub;
  StreamSubscription<AppleQueue>? _wholeQueueSub;
  StreamSubscription<MusicKitError>? _errorSub;
  Timer? _clock;
  bool _started = false;
  String? _configuredSourceId;
  String? _configuredPlayback;
  String? _configuredStorefront;

  /// Whether the current source is played by MusicKit JS. Only the JS player
  /// exposes an app-settable volume; the native SDKs leave it to the OS.
  bool _webPlayer = false;

  /// Whether the host reported that it cannot play the queue it was given.
  ///
  /// A MusicKit JS instance without a session only streams 30-second previews,
  /// and a DRM or playback failure leaves it silent; either way the bridge
  /// refuses to start it and the transport marks the row failed.
  bool _refused = false;

  /// Bumped whenever the run the system player holds is replaced or retired.
  ///
  /// The end-of-run check reads `playbackTime` after a pause, and that read is
  /// an await: a queue handed over meanwhile must not receive the old track's
  /// final position as if it belonged to the new one.
  int _run = 0;

  /// The duration of the entry the system player reported last, when it stated
  /// one. Native MusicKit ends the queue by going back to `.paused` (not
  /// `.stopped`), so the end of the run is recognised by the playhead reaching
  /// the end of this entry rather than by the status alone.
  Duration _currentDuration = Duration.zero;

  bool get usesWebPlayer => _webPlayer;

  /// Whether a song is loaded in the system player.
  bool get isLoaded => _started;

  /// Loads [queue] starting at [startingAt] and plays it.
  ///
  /// The queue is the app's own order, so the two stay in step; [startingAt]
  /// is the position in it to begin at.
  Future<void> open(List<LibrarySong> queue, int startingAt) async {
    if (queue.isEmpty || startingAt < 0 || startingAt >= queue.length) return;
    _listen();
    await _pushQueue(queue, startingAt);
    // The host answered during the queue push. An unauthorized MusicKit JS
    // instance would only stream previews, so it is not started at all.
    if (_refused) {
      _started = false;
      return;
    }
    // Nothing the system player can resolve: `play()` on an empty queue is
    // the platform error this bridge exists to avoid, so it is not attempted.
    if (_length == 0) {
      _started = false;
      return;
    }
    _started = true;
    await _startPlayback();
    _startClock();
  }

  Future<void> play() async {
    if (!_started) return;
    await _startPlayback();
    _startClock();
  }

  /// Starts the loaded queue and reports a refusal as a failure.
  ///
  /// The JS hosts answer a blocked or stalled start with an error response
  /// (`ERR_PLAYBACK`, `ERR_PLAYBACK_TIMEOUT`), which would otherwise only end
  /// the spinner; the transport needs it as a failure so the row is not left
  /// looking playable.
  Future<void> _startPlayback() async {
    try {
      await _client.play();
    } catch (error) {
      _started = false;
      _refused = true;
      onError?.call(
        MusicKitError(
          code: 'ERR_PLAYBACK',
          message: 'The platform player did not start: $error',
        ),
      );
      rethrow;
    }
  }

  Future<void> pause() async {
    await _client.pause();
    _stopClock();
  }

  Future<void> stop() async {
    _stopClock();
    _started = false;
    _wasPlaying = false;
    _advanceSuspected = false;
    _lastClockPosition = Duration.zero;
    _seekAt = null;
    _run++;
    await _client.stop();
  }

  /// Empties the system player's queue after a stop, retiring the now-playing
  /// entry its playback published. Called when the transport hands playback
  /// back to a streamed track.
  Future<void> clearQueue() async {
    _stopClock();
    _started = false;
    _wasPlaying = false;
    _advanceSuspected = false;
    _lastClockPosition = Duration.zero;
    _seekAt = null;
    _run++;
    await _client.clearQueue();
  }

  /// Seeks inside the current track.
  ///
  /// Seeking is one of the operations that *pauses* the system player, so a
  /// player that was running is started again afterwards; otherwise the first
  /// drag of the scrubber would silently stop the music.
  /// Moves inside the queue the system player holds. A station's next track
  /// is not an app-queue move: the run is generated by the system.
  Future<void> skipNext() async {
    if (!_started) return;
    await _client.skipNext();
    _startClock();
  }

  Future<void> skipPrevious() async {
    if (!_started) return;
    await _client.skipPrevious();
    _startClock();
  }

  Future<void> seek(Duration position) async {
    if (!_started) return;
    final wasPlaying = _wasPlaying;
    // A seek moves the playhead backwards without the system having advanced;
    // stamp it so the clock's drop check does not read it as an advance.
    _seekAt = DateTime.now();
    _lastClockPosition = position;
    await _client.seek(position);
    onPosition(position);
    if (wasPlaying) await _client.play();
  }

  /// Sets the MusicKit JS player's output level (0..1).
  ///
  /// The native SDKs have no volume of their own — the OS owns that level —
  /// so this is a no-op unless the source is played by MusicKit JS.
  Future<void> setVolume(double volume) async {
    if (!_webPlayer) return;
    await _client.setVolume(volume.clamp(0.0, 1.0));
  }

  /// The system player is on a different index of the app's queue than the
  /// one the app loaded, because a track ended and it advanced.
  ///
  /// [queue] is the app's current order; the system's index and the app's
  /// agree because they were pushed together, so only tracks that are still
  /// where they were can be followed this way.
  Future<void> resync(List<LibrarySong> queue, int startingAt) async {
    if (!_started) return;
    if (queue.isEmpty || startingAt < 0 || startingAt >= queue.length) return;
    await _pushQueue(queue, startingAt);
    // A rewrite can expose a host whose session is gone; it must not be left
    // in a half-played state that only streams previews.
    if (_refused) await stop();
  }

  /// Replaces the system queue with [queue] from [startingAt] onward.
  ///
  /// Items are converted by the source that owns them: a radio station is
  /// not a track, and the platform player resolves it from its own shape.
  ///
  /// The run stops at the first item whose source cannot spell it. A queue
  /// that mixes Apple Music with a provider the system player knows nothing
  /// about — a favourite list built from another library, say — otherwise
  /// hands it a resource it cannot resolve, and `play()` then fails as a
  /// whole (MPMusicPlayerControllerErrorDomain 6) instead of playing the
  /// part that can be played.
  Future<void> _pushQueue(List<LibrarySong> queue, int startingAt) async {
    // The app's queue and the system's are the same order from this point:
    // system index 0 is app index [startingAt], and the system reports its
    // index, so an automatic advance is one addition.
    final songs = queue.sublist(startingAt);
    // A status still in flight belongs to the queue this call is replacing. It
    // must not read as "the old run finished" and advance the transport.
    _wasPlaying = false;
    // Each push re-asks the host; READY settles this before setQueue returns.
    _refused = false;
    _playingSeen = false;
    _silentTicks = 0;
    _timeoutReported = false;
    _currentDuration = Duration.zero;
    _advanceSuspected = false;
    _lastClockPosition = Duration.zero;
    _seekAt = null;
    _run++;
    _stopClock();
    // The *source* knows how its items are spelled for the platform player;
    // this bridge only knows it is talking to one.
    final source = sourceFor?.call(songs.first);
    if (source == null) {
      _base = startingAt;
      _systemIndex = 0;
      _length = 0;
      return;
    }
    final sourceId = songs.first.sourceId;
    final playback = source.config.options['playback'];
    // The storefront is only a hint for the web player; a source that cannot
    // answer must not stop the queue from being handed over.
    String? storefront;
    try {
      storefront = await source.platformStorefront();
    } catch (error) {
      logAppleFailure(error);
    }
    if (_configuredSourceId != sourceId ||
        _configuredPlayback != (playback ?? '') ||
        _configuredStorefront != (storefront ?? '')) {
      final auth = source.config.auth;
      final devToken = auth['developerToken'];
      final userToken = auth['userToken'];
      final authMode = auth['authMode'];
      // The explicit playback option wins; a config from before the option
      // existed falls back to the web sign-in marker.
      final useWeb =
          playback == 'web' || (playback == null && authMode == 'web_js');
      _webPlayer = useWeb;
      if (devToken != null || userToken != null) {
        await _client.configure(
          developerToken: devToken,
          musicUserToken: userToken,
          authMode: useWeb ? 'web_js' : null,
          // The web player resolves catalog ids against this storefront; its
          // `us` default makes every non-US queue unresolvable.
          storefrontId: useWeb ? storefront : null,
        );
      }
      _configuredSourceId = sourceId;
      _configuredPlayback = playback ?? '';
      _configuredStorefront = storefront ?? '';
    }
    // A station is queued alone: the system generates the station's own
    // endless run, and handing it a second item would cut that run short.
    final radio = songs.first.isRadio;
    final run = radio
        ? [songs.first]
        : songs.takeWhile((song) => song.sourceId == sourceId).toList();
    _base = startingAt;
    _systemIndex = 0;
    _length = run.length;
    _runSongs = run;
    // The row's own length is the fallback for the end-of-run comparison; the
    // entry the system reports later refines it.
    _currentDuration = run.first.duration;
    await _client.setQueue(
      [for (final song in run) source.platformResource(song)],
      itemType: source.platformItemType(songs.first),
    );
  }

  /// How many app-queue rows the system player currently holds. The rest of
  /// the app's queue is played by the app itself: it hands the system the
  /// next run when this one ends.
  int get length => _length;
  int _length = 0;

  /// The app-queue index that the system queue's first entry stands for.
  int get base => _base;
  int _base = 0;

  /// Where the system player is inside the run it holds, counted from its own
  /// first entry. The transport reads this — not the app's queue index — to
  /// decide what follows the run, because the app's copy can lag the system
  /// when an advance notification is dropped.
  int get systemIndex => _systemIndex;
  int _systemIndex = 0;

  /// The rows the system player was handed, in its own order. The current
  /// entry is matched against these when the index stream says nothing, so a
  /// dropped advance notification still reaches the transport.
  List<LibrarySong> _runSongs = const [];

  /// The last reported play state, so a seek knows whether to resume.
  bool _wasPlaying = false;

  void dispose() {
    _stopClock();
    _statusSub?.cancel();
    _statusSub = null;
    _queueSub?.cancel();
    _queueSub = null;
    _trackSub?.cancel();
    _trackSub = null;
    _wholeQueueSub?.cancel();
    _wholeQueueSub = null;
    _errorSub?.cancel();
    _errorSub = null;
    _wasPlaying = false;
    _started = false;
    _runSongs = const [];
    _advanceSuspected = false;
    _lastClockPosition = Duration.zero;
    _seekAt = null;
    _configuredSourceId = null;
  }

  void _listen() {
    _statusSub ??= _client.status.listen(
      (status) {
        if (!_started) return;
        final wasPlaying = _wasPlaying;
        _wasPlaying =
            status == ApplePlayerStatus.playing ||
            status == ApplePlayerStatus.seeking;
        if (status == ApplePlayerStatus.playing) {
          _playingSeen = true;
        }
        // The clock is retired before the transport hears about the stop: a
        // poll already in flight would otherwise deliver the old track's last
        // position into whatever the transport starts next.
        if (status == ApplePlayerStatus.playing) {
          _startClock();
        } else if (status == ApplePlayerStatus.stopped ||
            status == ApplePlayerStatus.paused) {
          _stopClock();
        }
        onStatus(status);
        // Native MusicKit ends the last entry of its run by going back to
        // `.paused`, not `.stopped`; the playhead is what tells that apart from
        // a user pause. The final read is taken here, after the clock is
        // stopped, and again on a stop (some hosts do report one) so the
        // transport has the real end position to complete against.
        if ((status == ApplePlayerStatus.paused ||
                status == ApplePlayerStatus.stopped) &&
            _length > 0 &&
            (_systemIndex >= _length - 1 || _advanceSuspected)) {
          _reportFinalPosition();
        }
        // The system reports no completion of its own. A stop that follows
        // playback on the last entry of the run is the end of the run — the
        // only signal the transport gets that the next app row is due, and
        // without it MusicKit simply goes quiet whenever that row is not its
        // own.
        if (status == ApplePlayerStatus.stopped &&
            wasPlaying &&
            _length > 0 &&
            (_systemIndex >= _length - 1 || _advanceSuspected)) {
          onCompleted?.call();
        }
      },
      // A platform that refuses the stream must not take the transport down
      // with it: playback simply stays where the app put it.
      onError: (Object error) => logAppleFailure(error),
    );
    _trackSub ??= _client.currentTrack.listen((entry) {
      if (!_started) return;
      if (entry.duration > Duration.zero) _currentDuration = entry.duration;
      _reconcileIndex(entry);
      onTrack?.call(entry);
    }, onError: (Object error) => logAppleFailure(error));
    _wholeQueueSub ??= _client.queue.listen((queue) {
      if (!_started) return;
      onQueue?.call(queue);
    }, onError: (Object error) => logAppleFailure(error));
    _queueSub ??= _client.queueIndex.listen((index) {
      if (!_started) return;
      // The first notification describes the queue just pushed, so it says
      // nothing new; anything later is the system having advanced. An
      // automatic advance only moves forward — an index at or behind the one
      // already held is the player rewinding after the last entry finished,
      // and following it would drag the app back to a row that is not
      // playing.
      if (index <= _systemIndex) return;
      _systemIndex = index;
      // The notification names the entry the playhead was about to reveal;
      // that is not a silent advance, and the next clock read must not read
      // the old track's last position as one.
      _advanceSuspected = false;
      _lastClockPosition = Duration.zero;
      onAdvance(_base + index);
    }, onError: (Object error) => logAppleFailure(error));
    _errorSub ??= _client.errors.listen(
      (error) {
        if (error.code == 'DIAGNOSTIC') {
          logAppleDiagnostic(error.message);
          return;
        }
        // Anything that leaves the player silent or on a preview clip means the
        // queue it was handed will not sound. A network blip is not that.
        switch (error.code) {
          case 'ERR_AUTH_REQUIRED':
          case 'ERR_DRM_UNAVAILABLE':
          case 'ERR_DRM_FAILURE':
          case 'ERR_PLAYBACK':
          case 'ERR_PLAYBACK_TIMEOUT':
          case 'ERR_SUBSCRIPTION_EXPIRED':
            _refused = true;
        }
        onError?.call(error);
        logAppleFailure(error);
      },
      onError: (Object error) => logAppleFailure(error),
    );
  }

  /// Bumped whenever the clock starts or stops, so a `playbackTime` read that
  /// was already in flight cannot report into a track it no longer belongs to.
  int _clockRun = 0;

  /// Follows the entry the system reports even when the queue-index event
  /// said nothing: the entry is matched against the run the app pushed, so an
  /// automatic advance the index stream dropped or mapped to nothing still
  /// reaches the transport. Only forward moves are followed — the system
  /// never plays an earlier entry of the run on its own, and the app's own
  /// skips go through [open], which re-anchors the index.
  void _reconcileIndex(AppleQueueEntry entry) {
    if (_length <= 0) return;
    final id = entry.id;
    final catalogId = entry.catalogId;
    if (id == null && catalogId == null) return;
    for (var i = _systemIndex + 1; i < _length; i++) {
      final song = _runSongs[i];
      final matches = (id != null && song.id == id) ||
          (catalogId != null &&
              catalogId.isNotEmpty &&
              song.catalogId == catalogId);
      if (matches) {
        _systemIndex = i;
        // Named by the system, so this is not the silent case the playhead
        // check exists for.
        _advanceSuspected = false;
        _lastClockPosition = Duration.zero;
        onAdvance(_base + i);
        return;
      }
    }
  }

  /// Whether the player has reported playing since the last queue push, and how
  /// long it has stayed at zero without saying so. A host that accepts the
  /// queue but never starts — a blocked audio element, a license request that
  /// never settles — otherwise leaves the transport spinning forever.
  bool _playingSeen = false;
  int _silentTicks = 0;
  bool _timeoutReported = false;

  /// The clock's last reading, and whether the system has moved to an entry
  /// no notification ever named. A playhead that jumps backwards while the
  /// player is running is an automatic advance the queue stream missed; the
  /// app cannot learn which entry it moved to, only that it is further along
  /// than its own index says. A seek moves the playhead back too, so one the
  /// transport made is stamped and forgiven for a few seconds.
  Duration _lastClockPosition = Duration.zero;
  DateTime? _seekAt;
  bool _advanceSuspected = false;

  /// Whether the system player is known to be past the entry the app's index
  /// names, by the playhead alone.
  bool get advanceSuspected => _advanceSuspected;

  /// The system player reports no position stream, so the clock is polled
  /// while it is running. One read per second is what a scrubber needs, and
  /// it stops the moment playback does.
  void _startClock() {
    if (_clock?.isActive ?? false) return;
    final run = ++_clockRun;
    _clock = Timer.periodic(const Duration(seconds: 1), (_) async {
      try {
        final position = await _client.playbackTime();
        if (run != _clockRun) return;
        onPosition(position);
        if (position > Duration.zero) {
          _playingSeen = true;
          _silentTicks = 0;
        } else if (!_playingSeen) {
          _silentTicks++;
          if (_silentTicks >= 20 && !_timeoutReported) {
            _timeoutReported = true;
            _stopClock();
            onError?.call(
              const MusicKitError(
                code: 'ERR_PLAYBACK_TIMEOUT',
                message: 'The platform player accepted the queue but never '
                    'started playback.',
              ),
            );
          }
        }
        final seekGrace =
            _seekAt != null &&
            DateTime.now().difference(_seekAt!) < const Duration(seconds: 3);
        if (_lastClockPosition > const Duration(seconds: 2) &&
            position < _lastClockPosition - const Duration(seconds: 2) &&
            !seekGrace) {
          _advanceSuspected = true;
        }
        _lastClockPosition = position;
      } catch (error) {
        logAppleFailure(error);
      }
    });
  }

  void _stopClock() {
    _clockRun++;
    _clock?.cancel();
    _clock = null;
  }

  /// Reads the playhead once at the end of the run.
  ///
  /// The clock is already stopped by the time a pause arrives, so this is the
  /// last position the transport will see for the track — and the one its
  /// end-of-track check needs. The read is discarded if the queue was replaced
  /// or the player was retired while it was in flight.
  void _reportFinalPosition() {
    if (!_started) return;
    unawaited(_readFinalPosition(_run));
  }

  Future<void> _readFinalPosition(int run) async {
    try {
      final position = await _client.playbackTime();
      if (run != _run || !_started) return;
      onPosition(position);
      // The run is over when the playhead has reached the end of its last
      // entry. The entry the system last named (`_currentDuration`) is the
      // precise anchor while the notifications flow; when an advance was
      // detected from the playhead alone, the run's own last row is what the
      // playhead must have finished. The transport ignores a second
      // completion for the same track.
      final Duration duration;
      if (_advanceSuspected) {
        final lastRow =
            (_length > 0 && _runSongs.length == _length)
            ? _runSongs.last
            : null;
        duration = lastRow?.duration ?? _currentDuration;
      } else {
        duration = _currentDuration;
      }
      if (duration > Duration.zero &&
          position >= duration - const Duration(milliseconds: 750)) {
        onCompleted?.call();
      }
    } catch (error) {
      logAppleFailure(error);
    }
  }
}
