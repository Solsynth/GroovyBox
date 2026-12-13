import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';
import 'package:groovy_box/core/app.dart';
import 'package:groovy_box/core/connectivity.dart';
import 'package:groovy_box/library/artwork_cache.dart';
import 'package:groovy_box/library/catalog.dart';
import 'package:groovy_box/library/downloads.dart';
import 'package:groovy_box/library/lookup.dart';
import 'package:groovy_box/library/models.dart';
import 'package:groovy_box/library/providers.dart';
import 'package:groovy_box/library/source.dart';
import 'package:groovy_box/library/track_identity.dart';
import 'package:groovy_box/library/apple_kit.dart';
import 'package:groovy_box/player/apple_player.dart';
import 'package:groovy_box/player/audio_tuning.dart';
import 'package:groovy_box/player/session.dart';
import 'package:groovy_box/player/play_tracker.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:media_kit/media_kit.dart';
import 'package:music_kit/music_kit.dart' show MusicKitError;
import 'package:permission_handler/permission_handler.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'player.g.dart';

/// What the transport does at the end of a track.
enum PlaybackRepeatMode { off, all, single }

/// The button's cycle: off -> queue -> one song -> off.
PlaybackRepeatMode nextRepeatMode(PlaybackRepeatMode mode) => switch (mode) {
  PlaybackRepeatMode.off => PlaybackRepeatMode.all,
  PlaybackRepeatMode.all => PlaybackRepeatMode.single,
  PlaybackRepeatMode.single => PlaybackRepeatMode.off,
};

/// The pause kept between two tracks when both seamless playback and the
/// crossfade are off. The preloaded deck still takes over, so the gap is
/// exact — the user's own pause between tracks, not a network wait — and it
/// is what turning the run-together behaviour off asks for.
const kTrackGap = Duration(seconds: 1);

/// Immutable view of the transport, rebuilt on every stream event.
///
/// Screens read this and nothing else: the underlying [Player] is a media-kit
/// instance whose streams are wired in one place ([PlaybackController]), so no
/// widget ever subscribes to libmpv itself.
class PlaybackState {
  /// The playable queue, in play order.
  final List<LibrarySong> queue;
  final int? currentIndex;
  final bool playing;
  final bool buffering;

  /// Whether the transport is still opening or preparing the current track.
  ///
  /// A stream is a network read, and the platform players configure a token,
  /// a queue and now and then a whole WebView before their first sample. The
  /// UI uses this to show progress while that happens, separate from a pause:
  /// [playing] is still false until sound is actually on its way.
  final bool loading;

  final Duration position;
  final Duration duration;
  final bool shuffle;
  final PlaybackRepeatMode repeatMode;
  final double volume;

  /// The run a radio station is playing right now, as the platform player
  /// holds it. Empty for every other kind of item: an app queue is [queue].
  ///
  /// A station generates tracks the app never asked for, so this is the only
  /// description of "what is coming" and the only thing next/previous can
  /// mean there.
  final List<LibrarySong> stationTracks;
  final int stationIndex;

  /// Whether the platform player owns the output level for the current track.
  /// The native MusicKit SDKs have no volume API, so the settings slider cannot
  /// move them; a MusicKit JS player reports false here and is attenuated by
  /// the app instead.
  final bool volumeIsSystemControlled;

  /// Whether opening or playing the current track failed.
  final bool playbackFailed;

  const PlaybackState({
    this.queue = const [],
    this.currentIndex,
    this.playing = false,
    this.buffering = false,
    this.loading = false,
    this.position = Duration.zero,
    this.duration = Duration.zero,
    this.shuffle = false,
    this.repeatMode = PlaybackRepeatMode.off,
    this.volume = 100,
    this.volumeIsSystemControlled = false,
    this.playbackFailed = false,
    this.stationTracks = const [],
    this.stationIndex = -1,
  });

  /// The song the app is playing, as everything that *describes* a track
  /// should read it.
  ///
  /// A station row is not a track: it has no length, no album and no lyrics
  /// of its own. Its [LibrarySong.radioTrack] is what is on the air, so this
  /// answers with that — artwork, lyrics, the scrobbler and the system's
  /// media item all get the real track's metadata from one place. The row
  /// itself stays in [queue], which is what the transport plays from.
  LibrarySong? get current {
    final row = queueRow;
    return row?.playing;
  }

  /// The queue entry at [currentIndex], station wrapper and all.
  ///
  /// This is the thing that is *loaded*, not necessarily the thing that is
  /// heard: see [current].
  LibrarySong? get queueRow =>
      currentIndex == null || currentIndex! >= queue.length
      ? null
      : queue[currentIndex!];

  /// Whether [song] is the one playing. Either the exact source item matches,
  /// or their canonical identities match (same song across different sources).
  bool isCurrentSong(LibrarySong song) {
    final now = current;
    if (now == null) return false;
    if (now.sourceId == song.sourceId && now.id == song.id) return true;
    return TrackIdentity.of(now).matches(TrackIdentity.of(song));
  }

  /// Whether the current track still needs work before it can sound: it is
  /// being opened, or the player is waiting for more of the stream.
  ///
  /// The dock paints its outline as a spinner while this is true, so a slow
  /// library or a cold platform player reads as "on the way" rather than as a
  /// press that did nothing.
  bool get preparing => loading || buffering;

  bool get hasNext =>
      queue.isNotEmpty && (currentIndex ?? -1) < queue.length - 1;

  bool get hasPrevious =>
      (currentIndex ?? 0) > 0 || repeatMode == PlaybackRepeatMode.all;

  PlaybackState copyWith({
    List<LibrarySong>? queue,
    int? currentIndex,
    bool? playing,
    bool? buffering,
    bool? loading,
    Duration? position,
    Duration? duration,
    bool? shuffle,
    PlaybackRepeatMode? repeatMode,
    double? volume,
    bool? volumeIsSystemControlled,
    bool? playbackFailed,
    List<LibrarySong>? stationTracks,
    int? stationIndex,
    bool clearIndex = false,
  }) => PlaybackState(
    queue: queue ?? this.queue,
    currentIndex: clearIndex ? null : currentIndex ?? this.currentIndex,
    playing: playing ?? this.playing,
    buffering: buffering ?? this.buffering,
    loading: loading ?? this.loading,
    position: position ?? this.position,
    duration: duration ?? this.duration,
    shuffle: shuffle ?? this.shuffle,
    repeatMode: repeatMode ?? this.repeatMode,
    volume: volume ?? this.volume,
    volumeIsSystemControlled:
        volumeIsSystemControlled ?? this.volumeIsSystemControlled,
    playbackFailed: playbackFailed ?? this.playbackFailed,
    stationTracks: stationTracks ?? this.stationTracks,
    stationIndex: stationIndex ?? this.stationIndex,
  );
}

/// Whether the transport has anywhere to go next, given the preferences.
///
/// The dock and the player page both draw a Next button, and a disagreed pair
/// reads as a broken control: one offers the button while the other greys it
/// out for the same queue. One rule, both callers.
///
/// [infinite] is the library-keeps-going setting: at the end of the queue the
/// transport draws more tracks, so the button does something even with nothing
/// queued behind it.
bool canAdvance(PlaybackState state, {required bool infinite}) =>
    state.hasNext ||
    (state.repeatMode == PlaybackRepeatMode.all && state.queue.isNotEmpty) ||
    (state.repeatMode == PlaybackRepeatMode.off && infinite);

/// Owns the one [Player] for the app's lifetime and translates its streams
/// into [PlaybackState].
///
/// Exposed as `playbackProvider` (the state) and
/// `playbackProvider.notifier` (the transport).
///
/// Kept out of the widget tree on purpose: the audio session outlives the dock,
/// the player page, and any route pushed above them.
///
/// Streams are remote URLs, so a track is opened with its own library's signed
/// stream URL rather than a local path. Nothing is downloaded first.
/// A track loaded into the silent deck and waiting for its turn.
///
/// [row] is what the queue said when the load began and [song] is the copy that
/// actually answered, which may be another library's. The row is compared again
/// before the hand-over so an edited queue cannot promote the wrong track.
class _PreloadedTrack {
  const _PreloadedTrack({
    required this.index,
    required this.row,
    required this.song,
    required this.player,
    required this.duration,
  });

  final int index;
  final LibrarySong row;
  final LibrarySong song;
  final Player player;
  final Duration duration;
}

/// The transport. Created lazily and kept alive for the whole session.
@Riverpod(keepAlive: true)
class Playback extends Notifier<PlaybackState> implements AudioTransport {
  Playback([Player? player, Player Function()? playerFactory])
    : _injectedPlayer = player,
      _playerFactory = playerFactory;

  final Player? _injectedPlayer;

  /// Builds the silent deck in tests, where a real libmpv is not available.
  final Player Function()? _playerFactory;
  late Player _player;
  final List<StreamSubscription<dynamic>> _subscriptions = [];

  /// The second media-kit deck, used only by seamless playback and crossfade.
  ///
  /// The active transport is always [_player]; this one is silent while it
  /// loads the next track and becomes active when the hand-over happens. The
  /// two swap places then, so every method still names the sounding deck.
  Player? _sparePlayer;

  /// The next track loaded into [_sparePlayer], and the queue row it belongs
  /// to. Kept together because an index alone says nothing after an edit.
  _PreloadedTrack? _preload;
  bool _preparingPreload = false;
  int _preloadEpoch = 0;

  /// Bumped by every transport action that takes playback somewhere else —
  /// an open, a pause, a seek. The fixed gap between tracks holds a pending
  /// hand-over for a second, and this ticket is how that hand-over notices
  /// the user acted first. Same pattern as [_crossfadeRun].
  int _transitionRun = 0;

  /// When the last preload attempt came back empty or failed. A short pause
  /// before retrying keeps a slow library from being asked again on every
  /// position tick until the track runs out.
  DateTime? _preloadFailedAt;
  static const _preloadRetryDelay = Duration(seconds: 3);

  /// True while the two decks overlap. Position ticks still belong to the old
  /// track; the timer below owns the hand-over until it finishes.
  bool _crossfading = false;
  Timer? _crossfadeTimer;
  int _crossfadeRun = 0;

  /// True while the sleep timer is drawing the volume down. The fade writes
  /// the deck's level on purpose, and without this guard the deck's volume
  /// stream would adopt the fading value as the user's chosen master.
  bool _sleepFading = false;

  /// The media session this transport reports to. The handler is built in
  /// `main`, before this container, so it is looked up here instead of being
  /// constructed with the notifier.
  GroovyBoxAudioHandler? _session;

  /// Play order is index order: shuffling reorders [PlaybackState.queue]
  /// rather than asking media-kit to shuffle, so the queue the user sees is
  /// always the queue that plays.
  List<LibrarySong> _order = [];

  /// The queue as handed to [playQueue], used to undo a shuffle.
  List<LibrarySong> _sourceOrder = [];

  /// Writes what the transport plays into the local library's history.
  late final PlayTracker _tracker;
  LibraryCatalog? _catalog;
  PlaybackState _lastState = const PlaybackState();

  AudioSession? _audioSession;
  StreamSubscription<dynamic>? _interruptionSub;
  StreamSubscription<dynamic>? _noisySub;
  bool _playInterrupted = false;
  bool _disposed = false;

  @override
  set state(PlaybackState value) {
    _lastState = value;
    super.state = value;
  }

  Duration _lastSavedPosition = Duration.zero;
  bool _hasOpenedCurrent = false;
  bool _currentTrackErrored = false;
  bool _isFetchingInfinite = false;

  /// Whether the filter chain has already been dropped once because libmpv
  /// could not build it. One fallback per tuning: a fresh chain from the
  /// settings page deserves a fresh chance, and a build that cannot make this
  /// chain cannot make it twice, so retrying on every error would loop.
  bool _unfilteredFallback = false;

  /// Set while the current track is played by the platform's own player
  /// (Apple Music). The media-kit player is idle then, and every transport
  /// call has to go to [_apple] instead.
  bool _appleMode = false;

  /// Whether the current platform player exposes an app-settable volume.
  ///
  /// True for MusicKit JS (web, Windows, Linux, and the Android WebView
  /// backend); false for the native SDKs, where the OS owns the level.
  bool _appleOwnsVolume = false;

  /// Platforms whose Apple backend is MusicKit JS and therefore has an
  /// app-settable volume. iOS and macOS use native MusicKit regardless of how
  /// the account signed in.
  static bool get _appleWebPlayerPlatform {
    if (kIsWeb) return true;
    return Platform.isAndroid || Platform.isWindows || Platform.isLinux;
  }

  /// Whether [source] is played by a MusicKit JS backend with a volume.
  ///
  /// Web, Windows and Linux always use MusicKit JS. Android uses the native
  /// SDK unless the source explicitly signed in through the web flow.
  static bool _appleSourceOwnsVolume(LibrarySource source) {
    if (!_appleWebPlayerPlatform) return false;
    if (kIsWeb || Platform.isWindows || Platform.isLinux) return true;
    final playback = source.config.options['playback'];
    final authMode = source.config.auth['authMode'];
    return playback == 'web' || (playback == null && authMode == 'web_js');
  }

  /// Lazily built: a device that never opens an Apple Music library never
  /// touches the plugin.
  ApplePlayer? _apple;

  /// Whether the platform player's end-of-track was already acted on, so a
  /// second position tick past the duration does not fire the next track again.
  bool _appleCompleted = false;

  /// The open in flight, and the ticket that says which one is still wanted.
  ///
  /// Opening a track is a long sequence of awaits — a preferred-library lookup,
  /// a download check, a stream mint, a hand-over to the system player — and
  /// the transport can be asked for another track anywhere in the middle of
  /// it. Two of them interleaving is exactly how two players end up sounding
  /// one track: the older attempt resumes after the newer one retired a
  /// player, and starts it again (`stop()` is queued, not synchronous, on the
  /// platform side). Opens are therefore chained, and each ticket is checked
  /// at every step that changes which player is sounding, so a superseded
  /// attempt abandons its work instead of finishing it.
  Future<void> _opening = Future.value();
  int _openTicket = 0;

  /// Demuxer buffer size for each audio deck.
  ///
  /// media_kit defaults to 32 MB for *both* `demuxer-max-bytes` and
  /// `demuxer-max-back-bytes` (64 MB per player, 128 MB across the active and
  /// preloaded decks). 8 MB per direction still buffers >60 seconds of
  /// lossless FLAC while cutting ~96 MB of native memory across both decks.
  static const _audioPlayerConfig = PlayerConfiguration(
    bufferSize: 8 * 1024 * 1024,
  );

  @override
  PlaybackState build() {
    _player =
        _injectedPlayer ??
        _playerFactory?.call() ??
        Player(configuration: _audioPlayerConfig);
    _catalog = ref.read(libraryCatalogProvider);
    _tracker = PlayTracker(_catalog);

    // Hand the transport over before any subscription fires: a media button
    // that arrived while the app was starting has been waiting for one.
    _session = ref.read(audioHandlerProvider);
    _session?.transport = this;

    _wirePlayer(_player);
    unawaited(_applyTuningTo(_player));

    // Filter changes are heard immediately, including on the silent deck so
    // the next track starts with the same curve as the one it replaces.
    ref.listen(playerTuningControllerProvider, (previous, next) {
      final filtersChanged =
          previous == null ||
          previous.balance != next.balance ||
          previous.normalizeLoudness != next.normalizeLoudness ||
          !listEquals(previous.equalizerGains, next.equalizerGains);
      if (filtersChanged) {
        _unfilteredFallback = false;
        unawaited(_applyTuningTo(_player));
        final spare = _sparePlayer;
        if (spare != null) unawaited(_applyTuningTo(spare));
      }
      if (previous != null &&
          previous.crossfadeSeconds > 0 &&
          next.crossfadeSeconds <= 0) {
        // Turning the crossfade off mid-overlap has to put the old deck back
        // on its own; discarding only the silent one would leave the fade
        // timer believing it still owns the hand-over. The deck itself stays
        // in use: preloading is how every track change happens now, with or
        // without the overlap.
        _abortCrossfade();
        _discardPreload();
      }
    });

    _initAudioSession();

    ref.onDispose(() {
      _disposed = true;
      _crossfadeTimer?.cancel();
      for (final subscription in _subscriptions) {
        subscription.cancel();
      }
      _interruptionSub?.cancel();
      _noisySub?.cancel();
      _apple?.dispose();
      _saveSession();
      // Whatever the play reached is written before the database goes away,
      // so closing the window mid-track still leaves an honest row.
      _tracker.flush();
      if (identical(_session?.transport, this)) _session!.transport = null;
      _player.dispose();
      final spare = _sparePlayer;
      if (spare != null && !identical(spare, _player)) spare.dispose();
    });

    _restoreSession();

    return const PlaybackState();
  }

  /// One position update, whichever player produced it: the state, the play
  /// history and the saved session all follow the same rules.
  /// Whether the system player holds another entry to move to by itself: the
  /// run it was given was not cut short, either by the end of the app's queue
  /// or by a row it cannot resolve.
  ///
  /// Read off the system's own index rather than the app's queue index: the
  /// app's copy is moved by notifications, and one that was dropped would
  /// otherwise leave the transport believing there is another entry coming
  /// when the run has actually ended.
  bool get _appleHasNext {
    final apple = _apple;
    if (apple == null || !apple.isLoaded) return false;
    // A playhead-detected advance means the system is somewhere the app's
    // index cannot name; the run's end is decided by the paused playhead read
    // instead, so the clock never completes against a duration it cannot
    // trust.
    return apple.systemIndex < apple.length - 1 || apple.advanceSuspected;
  }

  /// The app-queue row the system player is on, taken from the system's own
  /// index. Null when the run no longer maps onto the queue.
  int? get _appleSystemIndex {
    final apple = _apple;
    if (apple == null || !apple.isLoaded) return null;
    // A playhead-detected advance cannot name its entry, but a run the
    // transport is about to leave ends on its last row — the system only ever
    // moves forward.
    final system = apple.advanceSuspected && apple.systemIndex < apple.length - 1
        ? apple.length - 1
        : apple.systemIndex;
    final index = apple.base + system;
    if (index < 0 || index >= state.queue.length) return null;
    return index;
  }

  /// Subscribes one deck, active or silent.
  ///
  /// Both decks are wired the same way; every handler asks whether its deck is
  /// the sounding one, so a preloaded track's position and buffering cannot
  /// overwrite the state of the track still on the air.
  void _wirePlayer(Player player) {
    bool isActive() => identical(player, _player) && !_appleMode;

    _subscriptions.addAll([
      // The platform player owns the transport while it is playing, so
      // media-kit's streams are only meaningful when it is the one playing.
      player.stream.playing.listen((playing) {
        if (!isActive()) return;
        if (_currentTrackErrored) return;
        // The first `playing` ends the opening hand-over: the player has the
        // track and has started it. A pause later only flips `playing`.
        state = state.copyWith(
          playing: playing,
          loading: playing ? false : state.loading,
        );
        _publish();
      }),
      player.stream.buffering.listen((buffering) {
        if (!isActive()) return;
        if (_currentTrackErrored) return;
        // Buffering can go false once before playback starts, so this does not
        // end the open; the `playing` event above (or the first position
        // tick) does. While it is true, [preparing] keeps the spinner up.
        state = state.copyWith(buffering: buffering);
        _publish();
      }),
      player.stream.position.listen((position) {
        if (!isActive()) return;
        if (_currentTrackErrored) return;
        _onPosition(position);
      }),
      player.stream.duration.listen((duration) {
        if (!isActive()) return;
        if (_currentTrackErrored) return;
        state = state.copyWith(duration: duration);
        _publish();
      }),
      player.stream.completed.listen((completed) {
        if (!isActive()) return;
        if (!completed) return;
        if (_currentTrackErrored) return;
        // A load that failed before its first sample ends the same way an
        // exhausted one does — mpv sets `eof-reached` on a failed file too,
        // and media-kit forwards it as `completed`. Acting on that was what
        // skipped the track and recorded a play that was never heard.
        if (state.position <= Duration.zero) {
          _onCurrentTrackFailed();
          return;
        }
        _onTrackCompleted();
      }),
      player.stream.error.listen((error) {
        // media-kit reports a stream that never became audible here, not from
        // `open()`: without this the failure would be a silent track (or
        // worse, an immediate `completed` event that skips the track and
        // scrobbles it).
        debugPrint('[Playback] media error: $error');
        if (_errorIsRecoverableDecode(error)) return;
        if (identical(player, _sparePlayer)) {
          _discardPreload();
          return;
        }
        if (!isActive()) return;
        // libmpv logs this when the audio filter chain cannot be built — a
        // bundled build can simply lack a libavfilter the chain names, and one
        // missing filter kills the whole chain. The property write itself
        // never reports it (mpv keeps the old chain and returns success), so
        // the error stream is the only word of it. Playing unfiltered beats
        // failing the track.
        if (_errorIsFilterInitFailure(error) && !_unfilteredFallback) {
          _unfilteredFallback = true;
          unawaited(_retryUnfiltered());
          return;
        }
        _onCurrentTrackFailed();
      }),
      player.stream.volume.listen((volume) {
        if (!isActive()) return;
        // A crossfade or a sleep fade moves this deck's level on purpose;
        // adopting the ramp as the user's chosen volume would leave the next
        // track quiet.
        if (_crossfading || _sleepFading) return;
        state = state.copyWith(volume: volume);
      }),
    ]);
  }

  /// Marks the current track as failed and stops it where it stands.
  ///
  /// One rule for every way a track can fail after the open — the error
  /// stream, a load-level mpv log line, and a `completed` event that arrived
  /// without a single sample heard. The uncommitted play-history row is
  /// dropped (or written as far as it got, when audio did play), so a track
  /// the transport could not sound never enters the play history.
  void _onCurrentTrackFailed() {
    if (_currentTrackErrored) return;
    _currentTrackErrored = true;
    _hasOpenedCurrent = false;
    unawaited(_player.stop());
    if (state.position == Duration.zero) {
      unawaited(_tracker.discard());
    } else {
      unawaited(_tracker.flush());
    }
    state = state.copyWith(
      playing: false,
      buffering: false,
      loading: false,
      playbackFailed: true,
    );
    _publish();
  }

  /// Whether [error] is mpv's word for an audio filter chain that could not
  /// be initialized.
  bool _errorIsFilterInitFailure(Object error) =>
      error.toString().toLowerCase().contains(
        'audio filter initialized failed',
      );

  /// Whether [error] is libmpv's per-packet audio decode error, which FFmpeg
  /// recovers from by skipping the bad frame (for example a malformed leading
  /// frame or stray metadata bytes in a FLAC/MP3 stream). A track that cannot
  /// decode any samples still fails via [player.stream.completed] at position
  /// zero.
  bool _errorIsRecoverableDecode(Object error) =>
      error.toString().toLowerCase().contains('error decoding audio');

  /// Drops the audio filter chain and reopens the current track without it.
  ///
  /// The chain stays dropped until the next tuning change: the settings page
  /// resets the fallback, so the user's next deliberate curve is tried again
  /// rather than silently skipped.
  Future<void> _retryUnfiltered() async {
    debugPrint(
      '[Playback] audio filter chain failed to initialize; playing unfiltered',
    );
    await _dropFilterChain(_player);
    final spare = _sparePlayer;
    if (spare != null) await _dropFilterChain(spare);
    if (state.current == null) return;

    final resumePosition = state.position;
    // A failed open leaves the current track unopened for the transport's
    // purposes, whatever `_hasOpenedCurrent` says — the same path a play of a
    // failed track takes.
    _hasOpenedCurrent = false;
    if (!await _openCurrent()) return;
    if (resumePosition > Duration.zero) await _player.seek(resumePosition);
    if (state.playing) unawaited(play());
  }

  /// Removes the audio filter chain from [player], best effort, leaving the
  /// balance alone — it is not part of the failing chain.
  Future<void> _dropFilterChain(Player player) async {
    final Object? platform;
    try {
      platform = player.platform;
    } catch (_) {
      return;
    }
    if (platform is! NativePlayer) return;
    try {
      await platform.setProperty('af', '');
    } catch (error) {
      debugPrint('[Playback] could not clear audio tuning: $error');
    }
  }

  /// Installs the equalizer and balance on a deck, best effort.
  ///
  /// libmpv is only reachable through [NativePlayer]; the web player has no
  /// filter chain, and the platform player has its own audio path entirely, so
  /// both simply keep the default sound.
  Future<void> _applyTuningTo(Player player) async {
    // A fake deck (a widget test's transport) has no platform implementation,
    // and the web player has no libmpv filters. Both simply keep the default
    // sound rather than failing the transport's build.
    final Object? platform;
    try {
      platform = player.platform;
    } catch (_) {
      return;
    }
    if (platform is! NativePlayer) return;
    final tuning = ref.read(playerTuningControllerProvider);
    try {
      await platform.setProperty(
        'af',
        audioFilterChain(
          equalizerGains: tuning.equalizerGains,
          normalizeLoudness: tuning.normalizeLoudness,
        ) ?? '',
      );
      await platform.setProperty('balance', tuning.balance.toStringAsFixed(3));
    } catch (error) {
      debugPrint('[Playback] could not apply audio tuning: $error');
    }
    try {
      // Keep the audio device open across file changes on this deck. Closing
      // and reopening it between two tracks is a moment of silence, which is
      // exactly what the seamless hand-over and the crossfade must not have.
      await platform.setProperty('gapless-audio', 'always');
    } catch (error) {
      debugPrint('[Playback] could not set gapless-audio: $error');
    }
    try {
      // Audio-only player: skip decoding embedded cover-art video streams so
      // libmpv does not allocate video decoders and frame buffers per track.
      await platform.setProperty('vid', 'no');
    } catch (error) {
      debugPrint('[Playback] could not set vid=no: $error');
    }
    try {
      // media_kit defaults network-timeout to 5s, which is tight for large
      // lossless streams (e.g. FLAC) over Subsonic/Jellyfin.
      await platform.setProperty('network-timeout', '30');
    } catch (error) {
      debugPrint('[Playback] could not set network-timeout: $error');
    }
  }

  /// The next index a hand-over would go to, or null when there is nothing to
  /// preload: a single-track repeat, a station's own run, or the end of a queue
  /// that the infinite setting has yet to extend.
  int? _preloadIndex() {
    if (_appleMode || _crossfading) return null;
    if (state.repeatMode == PlaybackRepeatMode.single) return null;
    if (state.queueRow?.isRadio ?? false) return null;
    final index = state.currentIndex;
    if (index == null || index < 0 || index >= state.queue.length) return null;
    if (index + 1 < state.queue.length) return index + 1;
    if (state.repeatMode == PlaybackRepeatMode.all && state.queue.isNotEmpty) {
      return 0;
    }
    return null;
  }

  bool _sameRow(LibrarySong a, LibrarySong b) =>
      a.sourceId == b.sourceId && a.id == b.id;

  /// The deck the silent track is loaded into. Built on first use, so a
  /// session that never reaches the end of a track never pays for a second
  /// libmpv — and every session does now, since preloading is how every
  /// track change happens, seamless or not.
  Player _backgroundPlayer() {
    final existing = _sparePlayer;
    if (existing != null) return existing;
    final player =
        _playerFactory?.call() ?? Player(configuration: _audioPlayerConfig);
    _sparePlayer = player;
    _wirePlayer(player);
    unawaited(_applyTuningTo(player));
    return player;
  }

  /// Starts loading the next track once the current one is close enough to its
  /// end. Called from the position tick; opening is network work and is not
  /// awaited by the tick.
  ///
  /// Everything slow happens here — the preferred-library lookup, the stream
  /// mint, the deck's open — so the hand-over itself has nothing left to wait
  /// for. The lead is generous on purpose: a preload that lands early is free,
  /// while one that lands late hands the end of the track to the ordinary
  /// open and its network wait, which is the audible gap this whole mechanism
  /// exists to prevent. A failed attempt is retried only after a pause, so a
  /// source that answers slowly is not hammered once per position tick.
  void _schedulePreload() {
    final tuning = ref.read(playerTuningControllerProvider);
    if (_appleMode || _crossfading) return;
    if (state.duration <= Duration.zero || !state.playing) return;
    final failedAt = _preloadFailedAt;
    if (failedAt != null &&
        DateTime.now().difference(failedAt) < _preloadRetryDelay) {
      return;
    }
    final remaining = state.duration - state.position;
    final lead = Duration(seconds: (tuning.crossfadeSeconds + 15).ceil());
    if (remaining > lead) return;
    unawaited(_preparePreload());
  }

  Future<void> _preparePreload() async {
    if (_preparingPreload || _preload != null || _disposed) return;
    final index = _preloadIndex();
    if (index == null) return;
    final row = _order[index];
    final currentIndex = state.currentIndex;
    if (currentIndex == null) return;
    final epoch = _preloadEpoch;

    _preparingPreload = true;
    var loaded = false;
    try {
      final source = await _resolvePreloadSource(row);
      if (source == null) return;
      // The queue may have moved while the stream was being minted. A
      // preloaded track is only useful for the row it was asked for.
      if (_disposed || _crossfading || _preload != null) return;
      if (epoch != _preloadEpoch) return;
      if (state.currentIndex != currentIndex) return;
      if (_order.length <= index || !_sameRow(_order[index], row)) return;

      final player = _backgroundPlayer();
      // Awaited before the open, not fired off: the tuning carries the raised
      // `network-timeout`, and a large lossless stream opened against
      // media-kit's 5-second default fails before the override lands.
      await _applyTuningTo(player);
      await player.setVolume(0);
      await player.open(
        Media(source.uri.toString(), httpHeaders: source.headers),
        play: false,
      );
      await player.setVolume(0);
      final duration = state.queue[index].duration;
      // Everything above is awaited: the queue may have moved, the run may
      // have been handed to the platform player, or a newer edit may have
      // retired this attempt while the stream was opening. The checks before
      // the open ran against the epoch at its start; these run against the
      // world as it is now.
      if (_disposed || _crossfading || _preload != null) return;
      if (epoch != _preloadEpoch) return;
      if (state.currentIndex != currentIndex) return;
      if (_order.length <= index || !_sameRow(_order[index], row)) return;
      _preload = _PreloadedTrack(
        index: index,
        row: row,
        song: source.song,
        player: player,
        duration: duration,
      );
      loaded = true;
      _preloadFailedAt = null;
      // The hand-over rebuilds the dock and the player around the new track,
      // and its cover fetched only then would arrive over the network in the
      // middle of the transition. Warm it while the current one still plays.
      final cache = ref.read(artworkCacheProvider);
      final artId = source.song.artId;
      if (cache != null && artId != null) {
        unawaited(
          cache.resolve(
            source.song.sourceId,
            artId,
            size: 600,
            uri: () =>
                ref.read(librarySourceByIdProvider)[source.song.sourceId]
                    ?.artworkUri(artId, size: 600),
          ),
        );
      }
    } catch (error) {
      debugPrint('[Playback] could not preload next track: $error');
    } finally {
      _preparingPreload = false;
      // A read that came back empty counts as a failure too: the lookups and
      // the mint are network and catalog work, and an unanswered request
      // retried every tick would keep them busy until the track ends.
      if (!loaded) _preloadFailedAt = DateTime.now();
    }
  }

  /// The stream for [song] to hand the silent deck, preferring the same
  /// libraries the audible open would: the downloaded file, the preferred
  /// library, the row's own, then any other copy.
  ///
  /// This is deliberately the short path. If it cannot find an answer the
  /// normal open still runs at the end of the track; preloading is an
  /// optimisation, never a requirement for playback.
  Future<({Uri uri, Map<String, String>? headers, LibrarySong song})?>
  _resolvePreloadSource(LibrarySong song) async {
    if (song.isRadio) return null;
    final downloaded = await ref
        .read(downloadServiceProvider.future)
        .then((service) => service?.downloadedFile(song));
    if (downloaded != null) {
      return (uri: Uri.file(downloaded), headers: null, song: song);
    }

    final sources = ref.read(librarySourceByIdProvider);
    final online = ref.read(networkStatusProvider);
    final preferredId = ref.read(preferredPlaybackSourceProvider);

    Future<({Uri uri, Map<String, String>? headers, LibrarySong song})?>
    trySource(LibrarySource source, LibrarySong candidate) async {
      if (source is PlatformPlayedSource) return null;
      if (!online && source.kind != LibraryKind.local) return null;
      try {
        final (uri, headers) = await _streamUriOf(source, candidate);
        return (uri: uri, headers: headers, song: candidate);
      } on PreviewOnlyException {
        return null;
      } catch (_) {
        return null;
      }
    }

    final preferred = preferredId == null ? null : sources[preferredId];
    if (preferred != null &&
        preferred.id != song.sourceId &&
        preferred is! PlatformPlayedSource) {
      final here = await findCopyIn(
        song,
        source: preferred,
        catalog: ref.read(libraryCatalogProvider),
        sources: sources,
      );
      if (here != null) {
        final attempt = await trySource(preferred, here);
        if (attempt != null) return attempt;
      }
    }

    final own = sources[song.sourceId];
    if (own != null) {
      final attempt = await trySource(own, song);
      if (attempt != null) return attempt;
      // A platform-played row is not a stream: only the system player can
      // sound it. Searching the other libraries for a copy here would let the
      // preloaded deck replace MusicKit's playback at the automatic
      // hand-over, while opening the same row directly hands it to the
      // platform player. The row keeps its own engine; only the preferred
      // library above may stand in for it, exactly as a direct open does.
      if (own is PlatformPlayedSource) return null;
    }

    final copies = await findCopies(
      song,
      sources: sources,
      catalog: ref.read(libraryCatalogProvider),
    );
    for (final copy in copies) {
      if (copy.sourceId == song.sourceId && copy.externalId == song.id) {
        continue;
      }
      final source = sources[copy.sourceId];
      if (source == null) continue;
      final attempt = await trySource(source, copy.song);
      if (attempt != null) return attempt;
    }
    return null;
  }

  /// Throws away the silent deck's loaded track without touching the active
  /// one. Called whenever the queue, its order or its index stops matching.
  void _discardPreload() {
    _preloadEpoch++;
    final preload = _preload;
    _preload = null;
    if (preload == null) return;
    // Stop, not dispose: the deck is reused for the next preload.
    unawaited(preload.player.stop());
  }

  /// Starts the overlap when the current track is one crossfade away from its
  /// end and the next track is already loaded and silent.
  void _maybeStartCrossfade() {
    final tuning = ref.read(playerTuningControllerProvider);
    if (_crossfading || _appleMode) return;
    if (tuning.crossfadeSeconds <= 0) return;
    final preload = _preload;
    if (preload == null) return;
    if (_preloadIndex() != preload.index ||
        _order.length <= preload.index ||
        !_sameRow(_order[preload.index], preload.row)) {
      _discardPreload();
      return;
    }
    if (state.duration <= Duration.zero) return;
    final remaining = state.duration - state.position;
    final length = Duration(
      milliseconds: (tuning.crossfadeSeconds * 1000).round(),
    );
    if (remaining > length) return;
    unawaited(_startCrossfade(preload, tuning.crossfadeSeconds));
  }

  Future<void> _startCrossfade(_PreloadedTrack preload, double seconds) async {
    if (_crossfading || _preload != preload) return;
    _crossfading = true;
    final run = ++_crossfadeRun;
    final player = preload.player;
    final old = _player;
    final length = Duration(milliseconds: (seconds * 1000).round());
    final started = DateTime.now();

    try {
      await player.setVolume(0);
      await player.play();
    } catch (error) {
      debugPrint('[Playback] could not start crossfade: $error');
      _crossfading = false;
      _discardPreload();
      return;
    }
    // Both calls are awaits: the user may have paused, skipped or turned the
    // crossfade off while the silent deck was starting.
    if (!_crossfading || run != _crossfadeRun || _preload != preload) {
      await player.stop();
      return;
    }

    void finish() {
      if (!_crossfading || run != _crossfadeRun) return;
      _crossfadeTimer?.cancel();
      _crossfadeTimer = null;
      _finishCrossfade(preload, old);
    }

    _crossfadeTimer = Timer.periodic(const Duration(milliseconds: 40), (timer) {
      if (!_crossfading || run != _crossfadeRun) {
        timer.cancel();
        return;
      }
      final elapsed = DateTime.now().difference(started);
      final progress = length <= Duration.zero
          ? 1.0
          : (elapsed.inMilliseconds / length.inMilliseconds).clamp(0.0, 1.0);
      final master = state.volume;
      // Equal-power rather than linear: a quarter-turn of the sine and cosine
      // keeps the two curves' summed energy flat across the overlap, where a
      // linear pair sags several decibels at the halfway point.
      final angle = progress * (math.pi / 2);
      unawaited(old.setVolume(master * math.cos(angle)));
      unawaited(player.setVolume(master * math.sin(angle)));
      if (progress >= 1) finish();
    });
  }

  /// Makes the silent deck audible and retires the old one.
  void _finishCrossfade(_PreloadedTrack preload, Player old) {
    if (_preload != preload) return;
    _crossfading = false;
    _preload = null;
    _preloadEpoch++;
    _swapDeck(preload);
    unawaited(old.stop());
    final position = preload.player.state.position;
    final reported = preload.player.state.duration;
    state = state.copyWith(
      currentIndex: preload.index,
      playing: true,
      buffering: false,
      loading: false,
      playbackFailed: false,
      position: position > Duration.zero ? position : Duration.zero,
      duration: reported > Duration.zero
          ? reported
          : preload.duration > Duration.zero
          ? preload.duration
          : state.queue[preload.index].duration,
    );
    _adoptPlayedCopy(preload.song);
    unawaited(_tracker.finish().then((_) => _tracker.start(preload.song)));
    _publish();
    _saveSession();
    _schedulePreload();
  }

  /// Puts [preload]'s deck on the air and keeps the old one for reuse.
  void _swapDeck(_PreloadedTrack preload) {
    final old = _player;
    _player = preload.player;
    _sparePlayer = old;
    _hasOpenedCurrent = true;
    _currentTrackErrored = false;
    _appleCompleted = false;
    unawaited(_player.setVolume(state.volume));
  }

  /// The end of a track with no crossfade running: hand over to the preloaded
  /// deck when it has the right track, otherwise fall through to the ordinary
  /// open.
  Future<bool> _promotePreloaded() async {
    final preload = _preload;
    if (preload == null || _crossfading) return false;
    final index = _preloadIndex();
    if (index == null || preload.index != index) {
      _discardPreload();
      return false;
    }
    if (_order.length <= index || !_sameRow(_order[index], preload.row)) {
      _discardPreload();
      return false;
    }

    _preload = null;
    _preloadEpoch++;
    try {
      // The deck was silenced for the load; bring it to the master level
      // before its first sample. Restoring the volume after play() would race
      // the start and leave the track's first moments inaudible.
      await preload.player.setVolume(state.volume);
      await preload.player.play();
    } catch (error) {
      debugPrint('[Playback] preloaded track could not start: $error');
      await preload.player.stop();
      return false;
    }
    final old = _player;
    _swapDeck(preload);
    // The old deck is the spare now; stopping it removes the previous track's
    // tail without unloading the deck the next preload will reuse.
    unawaited(old.stop());
    final reported = preload.player.state.duration;
    state = state.copyWith(
      currentIndex: preload.index,
      playing: true,
      buffering: false,
      loading: false,
      playbackFailed: false,
      position: Duration.zero,
      duration: reported > Duration.zero
          ? reported
          : preload.duration > Duration.zero
          ? preload.duration
          : state.queue[preload.index].duration,
    );
    _adoptPlayedCopy(preload.song);
    // The completed track's play was closed by _onTrackCompleted before it
    // asked for this hand-over; only the next row's play starts here.
    unawaited(_tracker.start(preload.song));
    _publish();
    _saveSession();
    _schedulePreload();
    return true;
  }

  /// Stops an overlap in progress and leaves the old track in place. Used when
  /// the user seeks, skips or pauses in the middle of one.
  void _abortCrossfade() {
    if (!_crossfading) return;
    _crossfading = false;
    _crossfadeRun++;
    _crossfadeTimer?.cancel();
    _crossfadeTimer = null;
    _preloadEpoch++;
    final preload = _preload;
    _preload = null;
    if (preload != null) unawaited(preload.player.stop());
    unawaited(_player.setVolume(state.volume));
  }

  void _onPosition(Duration position) {
    // A clock that has moved is the strongest statement that the track is
    // audible; it also covers a backend that never delivers a status event.
    state = state.copyWith(
      position: position,
      loading: position > Duration.zero ? false : state.loading,
    );
    // The system player has no "completed" event the plugin forwards, so the
    // end of the last *reachable* track is read off the clock: one trigger per
    // track, only when a real duration is known, and never while the system
    // has another entry to advance to on its own.
    if (_appleMode && state.duration > Duration.zero && !_appleHasNext) {
      if (position >= state.duration - const Duration(milliseconds: 300)) {
        if (!_appleCompleted) {
          _onAppleCompleted();
        }
      } else if (_appleCompleted &&
          position < state.duration - const Duration(seconds: 1)) {
        // A restart or a seek back past the end re-arms the trigger, so a
        // repeating track completes again instead of silently running on.
        _appleCompleted = false;
      }
    }
    // Fire and forget: history is written at its own pace, and playback must
    // never wait on a transaction.
    _tracker.observe(position, duration: state.duration);
    if ((position - _lastSavedPosition).abs() >= const Duration(seconds: 5)) {
      _lastSavedPosition = position;
      _saveSession();
    }
    if (!_appleMode && !_crossfading) {
      _schedulePreload();
      _maybeStartCrossfade();
    }
  }

  Future<void> _initAudioSession() async {
    if (kIsWeb ||
        (!Platform.isAndroid && !Platform.isIOS && !Platform.isMacOS)) {
      return;
    }
    try {
      final session = await AudioSession.instance;
      if (_disposed) return;
      _audioSession = session;
      await session.configure(const AudioSessionConfiguration.music());

      _interruptionSub = session.interruptionEventStream.listen((event) {
        if (event.begin) {
          switch (event.type) {
            case AudioInterruptionType.duck:
              _player.setVolume(state.volume * 0.5);
            case AudioInterruptionType.pause:
            case AudioInterruptionType.unknown:
              if (state.playing) {
                _playInterrupted = true;
                pause();
              }
          }
        } else {
          switch (event.type) {
            case AudioInterruptionType.duck:
              _player.setVolume(state.volume);
            case AudioInterruptionType.pause:
              if (_playInterrupted) {
                _playInterrupted = false;
                play();
              }
            case AudioInterruptionType.unknown:
              _playInterrupted = false;
          }
        }
      });

      _noisySub = session.becomingNoisyEventStream.listen((_) {
        pause();
      });
    } catch (e) {
      debugPrint('[Playback] AudioSession initialization error: $e');
    }
  }

  Future<void> _ensureNotificationPermission() async {
    if (kIsWeb || !Platform.isAndroid) return;
    try {
      final status = await Permission.notification.status;
      if (status.isDenied) {
        await Permission.notification.request();
      }
    } catch (e) {
      debugPrint('[Playback] Notification permission check error: $e');
    }
  }

  Future<void> _activateAudioSession() async {
    if (_audioSession != null) {
      try {
        await _audioSession!.setActive(true);
      } catch (e) {
        debugPrint('[Playback] AudioSession activation error: $e');
      }
    }
  }

  /// Releases the app's own audio session.
  ///
  /// The platform player (MusicKit) configures and activates the audio
  /// session for its playback itself; the app's session left active on top
  /// of it is the duplicate the two fight over. Handing playback over
  /// retires ours until a streamed track needs it again.
  Future<void> _deactivateAudioSession() async {
    if (_audioSession != null) {
      try {
        await _audioSession!.setActive(false);
      } catch (e) {
        debugPrint('[Playback] AudioSession deactivation error: $e');
      }
    }
  }

  /// Replaces the queue with [songs] and starts at [startIndex].
  Future<void> playQueue(List<LibrarySong> songs, {int startIndex = 0}) async {
    if (songs.isEmpty || startIndex < 0 || startIndex >= songs.length) return;

    unawaited(_ensureNotificationPermission());

    _abortCrossfade();
    _discardPreload();
    _order = List.of(songs);
    _sourceOrder = List.of(songs);
    _hasOpenedCurrent = true;
    state = state.copyWith(
      queue: _order,
      currentIndex: startIndex,
      duration: _order[startIndex].duration,
      position: Duration.zero,
    );

    // The newest queue wins: an open this call superseded has already been
    // abandoned, and publishing here would describe the track it left behind.
    if (!await _openCurrent()) return;
    _publish();
    _saveSession();
  }

  /// Puts [songs] immediately after the track that is playing now.
  ///
  /// With nothing queued this is an ordinary play: the menu says "Play next",
  /// but a player with no current track has nowhere to put a track behind it.
  Future<void> playNext(List<LibrarySong> songs) =>
      _insertIntoQueue(songs, afterCurrent: true);

  /// Appends [songs] to the end of the queue.
  Future<void> addToQueue(List<LibrarySong> songs) =>
      _insertIntoQueue(songs, afterCurrent: false);

  /// Inserts tracks without disturbing the one on the air.
  ///
  /// The app's queue is the play order, so this is the only write: [_order]
  /// follows it and [_sourceOrder] receives the same rows, keeping an undo of
  /// shuffle honest. A queue edit while the platform player owns the run also
  /// rewrites that run, or the system would advance past the inserted track
  /// when the current one ends.
  Future<void> _insertIntoQueue(
    List<LibrarySong> songs, {
    required bool afterCurrent,
  }) async {
    if (songs.isEmpty) return;
    final index = state.currentIndex;
    if (state.queue.isEmpty || index == null) {
      await playQueue(songs);
      return;
    }

    // The row that was going to follow the current track may no longer be the
    // one that does, so the silent deck is stale before the first insert.
    _abortCrossfade();
    _discardPreload();
    final at = afterCurrent ? index + 1 : state.queue.length;
    final queue = List.of(_order)..insertAll(at, songs);
    _order = queue;

    // The unshuffled order is what turning shuffle off sorts by. New rows go
    // beside the track they were queued from, or at the end when appended.
    final anchor = state.queue[index];
    var sourceAt = _sourceOrder.indexWhere(
      (row) => row.sourceId == anchor.sourceId && row.id == anchor.id,
    );
    sourceAt = sourceAt < 0 ? _sourceOrder.length : sourceAt + 1;
    if (!afterCurrent) sourceAt = _sourceOrder.length;
    _sourceOrder = List.of(_sourceOrder)..insertAll(sourceAt, songs);

    state = state.copyWith(queue: _order);
    _publish();
    _saveSession();
    if (_appleMode) await _resyncAppleQueue();
  }

  /// Rewrites the platform player's run after a queue edit, keeping the
  /// current track and its position where they were.
  Future<void> _resyncAppleQueue() async {
    final apple = _apple;
    final index = state.currentIndex;
    if (apple == null || index == null || index >= state.queue.length) return;
    final position = state.position;
    final wasPlaying = state.playing;
    try {
      await apple.resync(state.queue, index);
      if (position > Duration.zero) await apple.seek(position);
      if (wasPlaying) await apple.play();
    } catch (error) {
      // A refused rewrite is the platform's answer, not a reason to lose the
      // queue the user just built in the app.
      logAppleFailure(error);
    }
    _publish();
  }

  @override
  Future<void> play() async {
    unawaited(_ensureNotificationPermission());

    if (_appleMode) {
      if (!_hasOpenedCurrent && state.current != null) {
        final resumePosition = state.position;
        // A newer open — a skip that landed while this one was opening —
        // owns playback now, and seeking into it would move the wrong track.
        if (!await _openCurrent()) return;
        if (resumePosition > Duration.zero) await _apple?.seek(resumePosition);
      } else {
        try {
          await _apple?.play();
        } catch (error) {
          // The bridge already reported the failure; a resume that cannot
          // start must not escape into the button handler.
          logAppleFailure(error);
        }
      }
      _publish();
      _saveSession();
      return;
    }

    if (!_hasOpenedCurrent && state.current != null) {
      final resumePosition = state.position;
      if (!await _openCurrent()) return;
      if (resumePosition > Duration.zero) {
        if (_appleMode) {
          await _apple?.seek(resumePosition);
        } else {
          await _player.seek(resumePosition);
        }
      }
    } else {
      // The system player runs its own audio session; only a streamed track
      // needs the app's session activated here.
      await _activateAudioSession();
      await _player.play();
    }
    _publish();
    _saveSession();
  }

  @override
  Future<void> pause() async {
    // Pausing in the middle of an overlap would leave the silent deck playing
    // under a track the user just stopped. Put the old track back alone and
    // let the next position tick load a fresh preload.
    _abortCrossfade();
    // A pause during the between-tracks gap says the queue stops here; the
    // pending hand-over is retired rather than starting the next track under
    // a user who just asked for silence.
    _transitionRun++;
    if (_appleMode) {
      await _apple?.pause();
      state = state.copyWith(playing: false);
    } else {
      await _player.pause();
    }
    _setLoading(false);
    _publish();
    _saveSession();
  }

  Future<void> togglePlayPause() => state.playing ? pause() : play();

  @override
  Future<void> seek(Duration position) async {
    _abortCrossfade();
    // A seek during the between-tracks gap retires its pending hand-over: the
    // user went back into the old track, and the next one must not start
    // under them a second later.
    _transitionRun++;
    if (!_hasOpenedCurrent && state.current != null) {
      state = state.copyWith(position: position);
      _publish();
      _saveSession();
      return;
    }
    if (_appleMode) {
      await _apple?.seek(position);
    } else {
      await _player.seek(position);
    }
    _publish();
    _saveSession();
  }

  @override
  Future<void> next() async {
    // A station is an endless run the platform player generates: "next" there
    // means the next track *of the station*, never the next row of the app's
    // queue, which is what starting a station put behind it.
    if (state.queueRow?.isRadio ?? false) {
      await _apple?.skipNext();
      return;
    }
    if (!state.hasNext) {
      if (state.repeatMode == PlaybackRepeatMode.all &&
          state.queue.isNotEmpty) {
        await _jumpTo(0);
        _publish();
      } else if (state.repeatMode == PlaybackRepeatMode.off &&
          ref.read(infinitePlaybackEnabledProvider)) {
        // Drawing the next tracks is a library read; a pause or a skip during
        // it already said playback is going somewhere else.
        final transition = _transitionRun;
        final appended = await _appendInfiniteTracks();
        if (appended && transition == _transitionRun && !_disposed) {
          await _jumpTo((state.currentIndex ?? 0) + 1);
          _publish();
        }
      }
      return;
    }
    await _jumpTo((state.currentIndex ?? 0) + 1);
    _publish();
  }

  @override
  Future<void> previous() async {
    _abortCrossfade();
    if (state.queueRow?.isRadio ?? false) {
      // Ten seconds in it restarts the station's current track, the same rule
      // the shared player follows.
      if (state.position > const Duration(seconds: 10)) {
        await _apple?.seek(Duration.zero);
      } else {
        await _apple?.skipPrevious();
      }
      return;
    }
    // Ten seconds in, "previous" means restart the track — the behaviour every
    // player shares — rather than jump back a row.
    if (state.position > const Duration(seconds: 10) || !state.hasPrevious) {
      if (_appleMode) {
        await _apple?.seek(Duration.zero);
      } else {
        await _player.seek(Duration.zero);
      }
      _publish();
      _saveSession();
      return;
    }
    final target = (state.currentIndex ?? 0) - 1;
    await _jumpTo(target < 0 ? state.queue.length - 1 : target);
    _publish();
  }

  @override
  Future<void> setShuffle(bool shuffle) async {
    final current = state.queueRow;
    if (current == null || shuffle == state.shuffle) {
      state = state.copyWith(shuffle: shuffle);
      _publish();
      _saveSession();
      return;
    }

    _abortCrossfade();
    _discardPreload();
    if (shuffle) {
      // Park the current song first so playback continues uninterrupted; the
      // rest is a random order of everything else.
      final rest = List.of(_order)..removeAt(state.currentIndex!);
      rest.shuffle();
      _order = [current, ...rest];
    } else {
      final rest = List.of(_order)..removeAt(0);
      rest.sort(
        (a, b) => _sourceOrder.indexOf(a).compareTo(_sourceOrder.indexOf(b)),
      );
      _order = [current, ...rest];
    }

    state = state.copyWith(
      shuffle: shuffle,
      queue: _order,
      currentIndex: 0,
      duration: current.duration,
    );
    // The system player's run is the app's order from the current index on.
    // Reordering the queue without rewriting it would leave the system's next
    // entry pointing at a row the app no longer plays there — the app would
    // follow a stale index and step over tracks.
    if (_appleMode) await _resyncAppleQueue();
    _publish();
    _saveSession();
  }

  Future<void> cycleRepeatMode() async {
    _abortCrossfade();
    _discardPreload();
    final next = nextRepeatMode(state.repeatMode);
    state = state.copyWith(repeatMode: next);
    if (!_appleMode) {
      await _player.setPlaylistMode(switch (next) {
        PlaybackRepeatMode.off => PlaylistMode.none,
        PlaybackRepeatMode.all => PlaylistMode.loop,
        PlaybackRepeatMode.single => PlaylistMode.single,
      });
    }
    _publish();
    _saveSession();
  }

  /// The system's repeat switch is the same three-state cycle the button
  /// drives, entered from a different side.
  @override
  Future<void> setRepeatMode(AudioServiceRepeatMode mode) async {
    final target = switch (mode) {
      AudioServiceRepeatMode.one => PlaybackRepeatMode.single,
      AudioServiceRepeatMode.all => PlaybackRepeatMode.all,
      _ => PlaybackRepeatMode.off,
    };
    if (target != state.repeatMode) {
      _abortCrossfade();
      _discardPreload();
      state = state.copyWith(repeatMode: target);
      if (!_appleMode) {
        await _player.setPlaylistMode(switch (target) {
          PlaybackRepeatMode.off => PlaylistMode.none,
          PlaybackRepeatMode.all => PlaylistMode.loop,
          PlaybackRepeatMode.single => PlaylistMode.single,
        });
      }
    }
    _publish();
    _saveSession();
  }

  @override
  Future<void> skipToQueueIndex(int index) async {
    if (index < 0 || index >= state.queue.length) return;
    if (index == state.currentIndex) {
      await seek(Duration.zero);
      return;
    }
    await _jumpTo(index);
    _publish();
  }

  /// Sets the app's own output level.
  ///
  /// The state follows the slider either way, so the control never snaps back
  /// under the user's finger; only a streamed track — or the MusicKit JS
  /// player, which exposes its own volume — is actually attenuated. The native
  /// SDKs leave the level to the OS, so [volumeIsSystemControlled] stays true
  /// there.
  Future<void> setVolume(double volume) async {
    state = state.copyWith(
      volume: volume,
      volumeIsSystemControlled: _appleMode && !_appleOwnsVolume,
    );
    // During an overlap the timer owns both decks' levels; the new master is
    // picked up from the state on its next tick.
    if (_crossfading) return;
    if (_appleMode) {
      if (_appleOwnsVolume) {
        await _apple?.setVolume((volume / 100).clamp(0.0, 1.0));
      }
      return;
    }
    await _player.setVolume(volume);
  }

  /// The sleep timer's fade: scales the level of the sounding deck by
  /// [factor] without touching the master volume the state keeps, so the
  /// timer can draw the level down a second at a time and hand it straight
  /// back afterwards. A paused transport, an overlap or the platform player
  /// has nothing to attenuate — the timer's pause at the end still lands.
  Future<void> applySleepFade(double factor) async {
    if (_crossfading) return;
    _sleepFading = factor < 1;
    if (_appleMode) {
      if (_appleOwnsVolume) {
        await _apple?.setVolume(
          ((state.volume * factor) / 100).clamp(0.0, 1.0),
        );
      }
      return;
    }
    if (!_sleepFading) {
      await _player.setVolume(state.volume);
      return;
    }
    await _player.setVolume(state.volume * factor);
  }

  /// The sleep timer's end: pause where the track stands and give the deck
  /// its master volume back, so the next play is at the level the user chose.
  Future<void> finishSleep() async {
    _sleepFading = false;
    await pause();
    if (_appleMode) {
      if (_appleOwnsVolume) {
        await _apple?.setVolume((state.volume / 100).clamp(0.0, 1.0));
      }
      return;
    }
    if (!_crossfading) {
      await _player.setVolume(state.volume);
    }
  }

  /// Plays another library's copy of the song that is already playing.
  ///
  /// The queue keeps its shape: the same slot is rewritten to point at the
  /// other source, so "next" and "previous" still mean what they meant and the
  /// history reads as one continuous listen. The position is carried over —
  /// two copies of one recording differ by a second at most — so switching
  /// mid-track does not start over.
  ///
  /// A copy of something *else* is not a switch: only a copy the lookup could
  /// have offered for this recording ([TrackIdentity.couldBeSameRecording])
  /// is accepted, so a row cannot quietly replace the track with a different
  /// one. That rule is the lookup's own, not the catalog's stricter
  /// fingerprint: the sheet offers copies whose tags a second library spells
  /// differently, and a switch those rows cannot make would be a dead choice.
  Future<void> switchVersion(LibrarySong copy) async {
    final row = state.queueRow;
    final index = state.currentIndex;
    if (row == null || index == null) return;
    if (row.sourceId == copy.sourceId && row.id == copy.id) return;
    if (row.isRadio) return;
    if (!TrackIdentity.of(row).couldBeSameRecording(TrackIdentity.of(copy))) {
      return;
    }

    _abortCrossfade();
    _discardPreload();
    final position = state.position;
    final wasPlaying = state.playing;
    final queue = List.of(state.queue);
    queue[index] = copy;
    _order[index] = copy;
    state = state.copyWith(
      queue: queue,
      duration: copy.duration == Duration.zero ? state.duration : copy.duration,
      position: position,
    );
    _hasOpenedCurrent = false;
    // Not awaited: opening is a network read of the other library's stream,
    // and the sheet closes as soon as the choice is made.
    unawaited(_openAndRestore(position: position, playing: wasPlaying));
  }

  /// Opens the row at the current index and lands it where it should be:
  /// a switched copy resumes at [position], and stays paused when the track
  /// it replaced was paused.
  Future<void> _openAndRestore({
    required Duration position,
    required bool playing,
  }) async {
    // A newer open already claimed playback: resuming or pausing now would
    // reach into the track that superseded this one.
    if (!await _openCurrent()) return;
    if (position > Duration.zero) {
      await seek(position);
    }
    if (!playing) await pause();
    _publish();
    _saveSession();
  }

  /// Opens the row at the current index, superseding whatever open is in
  /// flight.
  ///
  /// Every caller that changes the queue or the index goes through here, so
  /// the transport has exactly one open running at a time (see [_opening]).
  /// Returns whether *this* open was the one still wanted when it finished: a
  /// caller that acts on the result — resuming a position, pausing a swapped
  /// copy — must not do that to the track that superseded it.
  Future<bool> _openCurrent() {
    final ticket = ++_openTicket;
    final run = _opening.then((_) async {
      if (_superseded(ticket)) return false;
      return _openCurrentNow(ticket);
    });
    // The chain must survive a failed open, or every later open would be
    // skipped for the life of the session.
    _opening = run.then<void>(
      (_) {},
      onError: (Object error) => debugPrint('[Playback] open failed: $error'),
    );
    return run;
  }

  /// Whether a newer open has already claimed playback.
  bool _superseded(int ticket) => _disposed || ticket != _openTicket;

  /// Marks the current track as still being opened/prepared.
  ///
  /// Kept apart from [PlaybackState.buffering]: that is the player waiting for
  /// more of a stream it has already started, while this is the whole
  /// hand-over — minting a URL, configuring MusicKit, or raising a WebView.
  /// Both read as "not ready yet" in the UI.
  void _setLoading(bool loading) {
    if (state.loading == loading) return;
    state = state.copyWith(loading: loading);
  }

  /// Opens the row at the current index through its library's stream
  /// endpoint, falling back to alternate sources that host the same canonical
  /// track if the primary source is missing or offline.
  Future<bool> _openCurrentNow(int ticket) async {
    final song = state.queueRow;
    if (song == null) return false;
    // A new open retires whatever the silent deck was holding: its row is no
    // longer the one after the track that is about to sound. It also retires
    // any between-tracks gap still counting down — this open is where
    // playback is going now.
    _abortCrossfade();
    _discardPreload();
    _transitionRun++;
    _hasOpenedCurrent = true;
    _currentTrackErrored = false;
    _appleCompleted = false;
    _setLoading(true);
    if (state.playbackFailed) {
      state = state.copyWith(playbackFailed: false);
    }
    // Unawaited: the row is written at its own pace while the stream opens,
    // so a database write never delays the first sample — whether or not
    // seamless playback is on, since this is the path every skip and every
    // ordinary track change takes. The tracker applies its writes in call
    // order, so a failed open's discard still lands on this row, and a
    // source that has been removed still leaves the row that says the user
    // tried to play it. A station is not a track — it has no length and no
    // title of its own, and the row that matters is the one the platform
    // player reports for the track it generates — so it opens no play of
    // its own.
    if (!song.isRadio) unawaited(_tracker.start(song));
    final sources = ref.read(librarySourceByIdProvider);
    var source = sources[song.sourceId];
    var toPlay = song;
    // Whatever plays next, the platform player must not keep sounding under
    // a track the app thinks it started. This runs before the source lookup
    // can bail out, because a song whose source is gone still ends Apple's
    // playback. Awaited, not fired off: the platform's `stop()` is queued,
    // and an open that walked on before it landed is one of the ways two
    // players end up sounding at once.
    final wasAppleMode = _appleMode;
    if (_appleMode) {
      _appleMode = false;
      state = state.copyWith(volumeIsSystemControlled: false);
      // `stop` only pauses: the run the system player was given stays
      // loaded, and macOS keeps showing its now-playing entry next to the
      // app's own for a track that is no longer the system's to describe.
      // Emptying the queue retires that entry.
      final apple = _apple;
      if (apple != null) {
        try {
          await apple.stop();
          await apple.clearQueue();
        } catch (error) {
          logAppleFailure(error);
        }
      }
    }
    // A downloaded track is the copy the user chose to keep, so it opens from
    // disk even when its server is reachable: that is what makes it a
    // download rather than a cache, and it is the one path that keeps playing
    // when DNS, the home server or the whole network is gone. Asked after the
    // platform player is retired above, so two tracks are never audible at
    // once, and before the source lookup, because a download outlives the
    // connection it came from.
    final downloaded = await ref
        .read(downloadServiceProvider.future)
        .then((service) => service?.downloadedFile(song));
    if (_superseded(ticket)) return false;
    if (downloaded != null) {
      await _activateAudioSession();
      await _player.open(Media(Uri.file(downloaded).toString()));
      return true;
    }

    // Offline, only the device's own files can answer. A downloaded track
    // already returned above; an imported file is the local library's, and it
    // opens exactly as it does online. Everything else ends here rather than
    // letting a stream request time out, and the queue row stays where it is
    // so reconnecting and pressing play resumes the same track.
    final online = ref.read(networkStatusProvider);
    if (!online) {
      if (source == null || source.kind != LibraryKind.local) {
        // The row cannot sound offline. Retire whatever was playing rather
        // than leaving the previous track audible under the new title.
        return _failOpen(ticket);
      }
      await _activateAudioSession();
      final local = await _tryOpenStream(
        source,
        toPlay,
        current: () => !_superseded(ticket),
      );
      if (_superseded(ticket)) return false;
      if (local.opened) return true;
      return _failOpen(ticket);
    }

    if (source == null) {
      // The row's library is gone (disconnected, or the account removed): a
      // neighbour may still hold the track, whether or not the catalog has
      // seen it before.
      final copies = await findCopies(
        song,
        sources: sources,
        catalog: ref.read(libraryCatalogProvider),
      );
      if (_superseded(ticket)) return false;
      for (final copy in copies) {
        final altSource = sources[copy.sourceId];
        if (altSource == null) continue;
        source = altSource;
        toPlay = copy.song;
        break;
      }
    }

    if (source == null) return _failOpen(ticket);

    // The library the user always prefers, before the row's own. When it holds
    // this recording, that copy plays and the row follows it there: a queue
    // mixed from every source sounds like the one library the user picked,
    // and a track the row's library only sells as an excerpt plays in full
    // from the favourite. Skipped for a station, which only its own source
    // can describe, and for a preferred library the platform player owns —
    // handing it one item would cut its run short.
    Uri? preview;
    final preferredId = ref.read(preferredPlaybackSourceProvider);
    final preferred = preferredId == null ? null : sources[preferredId];
    if (!song.isRadio &&
        preferred != null &&
        preferred.id != toPlay.sourceId &&
        preferred is! PlatformPlayedSource) {
      final here = await findCopyIn(
        song,
        source: preferred,
        catalog: ref.read(libraryCatalogProvider),
        sources: sources,
      );
      if (_superseded(ticket)) return false;
      if (here != null) {
        await _activateAudioSession();
        final attempt = await _tryOpenStream(
          preferred,
          here,
          current: () => !_superseded(ticket),
        );
        // Opening is an await: the queue may have moved on, and adopting this
        // copy afterwards would rewrite the row that is now playing.
        if (_superseded(ticket)) return false;
        if (attempt.opened) {
          // What is sounding is the favourite's copy, so the dock, the lyrics
          // lookup and the next open of this slot name it.
          _adoptPlayedCopy(here);
          return true;
        }
        preview ??= attempt.preview;
      }
    }

    // A source whose items the platform plays is not opened as a URL: the
    // item is handed to the system's own player, which brings its playback
    // time and its pause/interrupt handling with it.
    if (source is PlatformPlayedSource) {
      // The mirror of the hand-over above: a streamed track that is already
      // sounding must be stopped, or media-kit keeps playing under the system
      // player and two tracks are audible at once. The stop is awaited before
      // the system player is started, so the two never overlap.
      if (!wasAppleMode) {
        await _player.stop();
        _hasOpenedCurrent = true;
      }
      // Both stops are awaits: a newer open may have claimed playback while
      // this one was retiring the other player. Starting MusicKit now would
      // sound it on top of whatever that newer open started.
      if (_superseded(ticket)) return false;
      // MusicKit runs the audio session for its own player; the app's
      // session left active under it is the duplicate the two fight over.
      await _deactivateAudioSession();
      // The session switch is an await too. Only now — with the other player
      // silent, the app's session down, and no newer open wanting playback —
      // does this attempt own the output.
      if (_superseded(ticket)) return false;
      final ownsVolume = _appleSourceOwnsVolume(source);
      _appleOwnsVolume = ownsVolume;
      _appleMode = true;
      state = state.copyWith(volumeIsSystemControlled: !ownsVolume);
      // Retire the app's own media session *before* MusicKit starts playing,
      // so Control Center never briefly holds both the app's now-playing entry
      // and MusicKit's at the same time.
      _publish();
      _apple ??= ApplePlayer(
        ref.read(musicKitClientProvider),
        onStatus: (status) {
          if (!_appleMode) return;
          switch (status) {
            case ApplePlayerStatus.playing:
              state = state.copyWith(playing: true, loading: false);
            case ApplePlayerStatus.paused:
            case ApplePlayerStatus.interrupted:
              state = state.copyWith(playing: false);
            case ApplePlayerStatus.stopped:
              state = state.copyWith(
                playing: false,
                buffering: false,
                loading: false,
              );
            case ApplePlayerStatus.seeking:
              state = state.copyWith(buffering: true);
          }
          _publish();
        },
        onPosition: (position) {
          if (!_appleMode) return;
          _onPosition(position);
        },
        onAdvance: _onAppleAdvance,
        onCompleted: _onAppleCompleted,
        onTrack: _onAppleTrack,
        onQueue: _onAppleQueue,
        onError: _onAppleError,
        // The source that owns the item spells it for the platform player;
        // the bridge never learns which kind it is.
        sourceFor: (song) =>
            ref.read(librarySourceByIdProvider)[song.sourceId]
                as PlatformPlayedSource?,
      );
      try {
        // The system player is handed everything from here on, so a track
        // ending advances *it* instead of leaving it stopped at a queue of
        // one. The app follows the index it reports.
        final index = state.currentIndex ?? 0;
        if (identical(state.queue[index], toPlay)) {
          await _apple!.open(state.queue, index);
        } else {
          await _apple!.open([toPlay], 0);
        }
        // Nothing the system player could resolve: `open()` returns without
        // starting, and no status event will ever close the spinner.
        if (!_apple!.isLoaded) _setLoading(false);
      } catch (error) {
        _setLoading(false);
        logAppleFailure(error);
      }
      if (_appleOwnsVolume) {
        unawaited(_apple?.setVolume((state.volume / 100).clamp(0.0, 1.0)));
      }
      return true;
    }

    // A hand-over from the platform player lands here with the app's session
    // already deactivated; a streamed track needs it active again before it
    // can sound. Activating an already-active session is a no-op.
    await _activateAudioSession();
    // The row's own library next. A minted URL (per-request playback links)
    // has to be asked for; everything else opens straight from the item's own
    // address.
    final own = await _tryOpenStream(
      source,
      toPlay,
      current: () => !_superseded(ticket),
    );
    // The open is the last await before sound: a newer open that arrived
    // during it has already taken the output.
    if (_superseded(ticket)) return false;
    if (own.opened) return true;
    // The provider holds the track but only sells an excerpt: the full
    // recording may well be in another connected library, so the trial URL is
    // held rather than opened and the others are asked first. Any other
    // failure — expired session, no entitlement, offline source, gone track —
    // asks the same question: does another library have this one in full?
    preview ??= own.preview;
    final copies = await findCopies(
      song,
      sources: sources,
      catalog: ref.read(libraryCatalogProvider),
    );
    if (_superseded(ticket)) return false;
    for (final copy in copies) {
      if (copy.sourceId == toPlay.sourceId && copy.externalId == toPlay.id) {
        continue;
      }
      final altSource = sources[copy.sourceId];
      // Another platform-played copy is not a stream, and handing the system
      // player a single item would cut its run short: the fallback stays
      // between libraries the app can stream from.
      if (altSource == null || altSource is PlatformPlayedSource) continue;

      final attempt = await _tryOpenStream(
        altSource,
        copy.song,
        current: () => !_superseded(ticket),
      );
      if (_superseded(ticket)) return false;
      if (!attempt.opened) {
        preview ??= attempt.preview;
        continue;
      }
      // What is sounding is the other library's copy, so the row says so:
      // the dock, the lyrics lookup and the next open of this slot all follow
      // what actually plays instead of the library that refused it.
      if (!song.isRadio) _adoptPlayedCopy(copy.song);
      return true;
    }
    // Nobody has the full track: the excerpt is better than silence.
    if (preview != null) {
      try {
        await _player.open(Media(preview.toString()));
        return true;
      } catch (_) {
        // The trial URL died between the mint and the open.
      }
    }
    return _failOpen(ticket);
  }

  /// Cleans up after an open that could not start any stream: stops the
  /// player, drops the uncommitted play-history row, and marks the state as
  /// failed so the scrobbler never records it.
  Future<bool> _failOpen(int ticket) async {
    await _tracker.discard();
    await _player.stop();
    if (_superseded(ticket)) return false;
    _hasOpenedCurrent = false;
    state = state.copyWith(
      playing: false,
      buffering: false,
      loading: false,
      position: Duration.zero,
      playbackFailed: true,
    );
    _publish();
    return false;
  }

  /// The address to open [song] from [source], and the headers the server
  /// wants with it.
  ///
  /// A minting library is asked first; everything else answers from the item's
  /// own address. The headers are what a provider's CDN requires — Bilibili's
  /// refuses a request without a `Referer` — and are empty for every built-in
  /// source, so `Media` takes `null` and libmpv sends its own defaults.
  Future<(Uri, Map<String, String>?)> _streamUriOf(
    LibrarySource source,
    LibrarySong song,
  ) async {
    final uri = source is ResolvedStreamSource
        ? await source.resolveStreamUri(song)
        : source.streamUri(song);
    final headers = source.streamHeaders(song);
    return (uri, headers.isEmpty ? null : headers);
  }

  /// Opens [song] from [source], reporting whether it played and carrying the
  /// excerpt when that is all the library sells.
  ///
  /// One helper for the three callers that try a stream — the preferred
  /// library, the row's own, and each alternate — so a refusal is classified
  /// the same way whichever copy it happened on.
  ///
  /// Minting a URL is an await, and it is the long one: a skip that lands
  /// during it must not be followed by this open. [current] is asked after the
  /// mint and before the player is touched, so an abandoned attempt never
  /// starts media-kit.
  Future<({bool opened, Uri? preview})> _tryOpenStream(
    LibrarySource source,
    LibrarySong song, {
    bool Function()? current,
  }) async {
    try {
      final (uri, headers) = await _streamUriOf(source, song);
      if (current != null && !current()) {
        return (opened: false, preview: null);
      }
      await _player.open(Media(uri.toString(), httpHeaders: headers));
      return (opened: true, preview: null);
    } on PreviewOnlyException catch (error) {
      return (opened: false, preview: error.previewUri);
    } catch (error) {
      // Expired session, no entitlement, offline source, gone track: the
      // caller asks the same question — does another library have it? The log
      // keeps that fallback from hiding why the first copy said no.
      debugPrint('[Playback] ${source.id} could not open ${song.id}: $error');
      return (opened: false, preview: null);
    }
  }

  /// Rewrites the row playing now to [copy], the library that actually
  /// answered with a stream.
  void _adoptPlayedCopy(LibrarySong copy) {
    final index = state.currentIndex;
    if (index == null || index >= state.queue.length) return;
    final queue = List.of(state.queue);
    queue[index] = copy;
    _order[index] = copy;
    // Undoing a shuffle sorts by the order the queue was handed over in; the
    // slot now holds a different item, so that order has to move with it or
    // the copy would sort to the front.
    final sourceIndex = _sourceOrder.indexOf(state.queue[index]);
    if (sourceIndex >= 0) _sourceOrder[sourceIndex] = copy;
    state = state.copyWith(queue: queue);
  }

  Future<void> _jumpTo(int index) async {
    _abortCrossfade();
    _discardPreload();
    state = state.copyWith(
      currentIndex: index,
      position: Duration.zero,
      duration: _order[index].duration,
    );
    if (!await _openCurrent()) return;
    _saveSession();
  }

  /// Tells the media session what is playing and where.
  ///
  /// Called on discrete events — track change, play/pause, seek, queue edits —
  /// not on the position tick: between events the system advances the clock
  /// itself, and a notification rebuild per tick would be pure cost.
  void _publish() {
    final session = _session;
    if (session == null) return;
    final sources = ref.read(librarySourceByIdProvider);
    session.publish(
      AudioSnapshot(
        items: [
          for (final song in state.queue)
            AudioSnapshot.itemOf(
              song,
              artUri: sources[song.sourceId]?.artworkUri(song.artId),
            ),
        ],
        index: state.currentIndex,
        playing: state.playing,
        buffering: state.buffering,
        position: state.position,
        repeatMode: switch (state.repeatMode) {
          PlaybackRepeatMode.off => AudioServiceRepeatMode.none,
          PlaybackRepeatMode.all => AudioServiceRepeatMode.all,
          PlaybackRepeatMode.single => AudioServiceRepeatMode.one,
        },
        shuffle: state.shuffle,
        // Native Apple Music (iOS/macOS/Android native SDK) publishes its own
        // system now-playing entry, so the app stands down to avoid duplicates.
        // MusicKit JS (Windows/Linux/Android web player) does not, so the app
        // keeps publishing to the system media session.
        platformOwned: _appleMode && !_appleOwnsVolume,
      ),
    );
  }

  /// The system player ran out of entries: the run it was given ended.
  ///
  /// The platform forwards no end-of-track event, so this is the reliable
  /// word that the last MusicKit row finished — the clock can be a tick short
  /// of the duration when the player stops, and a missed tick used to leave
  /// the transport stopped at the end of the Apple run even when the app's
  /// queue had more tracks behind it. The app's own player picks the next row
  /// up through the ordinary completion path.
  void _onAppleCompleted() {
    if (!_appleMode) return;
    // A station is an endless run the system generates; its track boundaries
    // are already reported through `_onAppleTrack`, and leaving the station
    // row because the player paused near a generated track would be wrong.
    if (state.queueRow?.isRadio ?? false) return;
    if (_appleCompleted) return;
    _appleCompleted = true;
    // The system's own index is the row that just finished. The app's copy is
    // moved by notifications, and one that was dropped leaves it pointing at
    // an earlier row — the UI would then stay on the previous song and the
    // hand-off would start from the wrong place. Syncing here puts both on
    // the track that actually played before the next row is decided.
    final index = _appleSystemIndex;
    if (index != null && index != state.currentIndex) {
      state = state.copyWith(
        currentIndex: index,
        duration: state.queue[index].duration,
      );
      _publish();
    }
    unawaited(_onTrackCompleted());
  }

  /// The platform player reported a failure the transport must not play
  /// through.
  ///
  /// The MusicKit JS hosts answer `ERR_AUTH_REQUIRED` when the live instance
  /// does not hold a session, and `ERR_DRM_FAILURE` / `ERR_PLAYBACK` when it
  /// cannot decrypt or start the track; MusicKit either streams a 30-second
  /// preview or stays silent. Neither is the track the user asked for and
  /// neither may enter the play history, so the run stops the way a failed
  /// open does. `ERR_PREVIEW_ONLY` is the softer case — the clip is already
  /// audible when it is detected — and only tells the log why the track is
  /// short.
  void _onAppleError(MusicKitError error) {
    if (!_appleMode) return;
    switch (error.code) {
      case 'ERR_AUTH_REQUIRED':
      case 'ERR_DRM_UNAVAILABLE':
      case 'ERR_DRM_FAILURE':
      case 'ERR_PLAYBACK':
      case 'ERR_PLAYBACK_TIMEOUT':
      case 'ERR_SUBSCRIPTION_EXPIRED':
        unawaited(_failApplePlayback());
      case 'ERR_PREVIEW_ONLY':
      case 'ERR_NETWORK':
      case 'ERR_OFFLINE_UNAVAILABLE':
        // Still audible, or worth a retry; the bridge already logged it.
        break;
    }
  }

  Future<void> _failApplePlayback() async {
    await _apple?.stop();
    await _tracker.discard();
    if (!_appleMode || _disposed) return;
    _hasOpenedCurrent = false;
    state = state.copyWith(
      playing: false,
      buffering: false,
      loading: false,
      position: Duration.zero,
      playbackFailed: true,
    );
    _publish();
    _saveSession();
  }

  /// The system player moved to another entry of the run it was given: a
  /// track ended and it advanced on its own.
  ///
  /// The app's queue is the same run, so this is the app following along.
  /// The play history is closed and restarted here rather than through
  /// [next], which would push the queue again and start the track twice.
  Future<void> _onAppleAdvance(int index) async {
    if (!_appleMode) return;
    if (index < 0 || index >= state.queue.length) return;
    if (index == state.currentIndex) return;
    // Inside a station the system advances through its *own* run, which the
    // app's queue knows nothing about: `_onAppleTrack` records those plays.
    if (state.queueRow?.isRadio ?? false) return;
    if (_appleCompleted) return;
    _appleCompleted = true;
    try {
      _tracker.finish();
      state = state.copyWith(
        currentIndex: index,
        position: Duration.zero,
        duration: state.queue[index].duration,
      );
      await _tracker.start(state.queue[index]);
    } finally {
      // Released even if the history write failed: leaving it set would make
      // the end of this very track read as an already-handled completion, and
      // the transport would stop at the end of the run.
      _appleCompleted = false;
    }
    _publish();
    _saveSession();
  }

  /// The system player named the track it is on.
  ///
  /// For a streamed track that is the song the app already loaded. For a
  /// station it is news: the station generates its own run, so this is the
  /// first and only description of what is actually playing, and the queue
  /// row is rewritten to carry it.
  void _onAppleTrack(AppleQueueEntry entry) {
    if (!_appleMode) return;
    final index = state.currentIndex;
    if (index == null || index >= state.queue.length) return;
    final station = state.queue[index];
    if (!station.isRadio) {
      // The system's own statement of the entry's length is what the
      // end-of-track check reads off the paused clock. A library row that came
      // without a duration would otherwise have nothing to compare against.
      if (entry.duration > Duration.zero && entry.duration != state.duration) {
        state = state.copyWith(duration: entry.duration);
        _publish();
      }
      return;
    }
    if (!entry.isTrack) return;
    final title = entry.title;
    if (title == null) return;
    if (station.radioTrack?.id == entry.id &&
        station.radioTrack?.title == title) {
      return;
    }

    final track = LibrarySong(
      sourceId: station.sourceId,
      id: entry.id!,
      title: title,
      artist: entry.artist,
      artistId: entry.artistId,
      album: entry.album,
      albumId: entry.albumId,
      artId: entry.artTemplate,
      catalogId: entry.catalogId,
      duration: entry.duration,
    );
    // A station's track is the thing that played, so the history row is for
    // the track: the station row has no length and no title worth counting.
    // Closing first keeps the previous track's play honest.
    unawaited(_tracker.finish().then((_) => _tracker.start(track)));
    // The player reports a `musicKit://` handle for a station's track, which
    // nothing but the system player can load; the source turns the catalog id
    // into a real cover, and names credits the entry could not. Resolved off
    // the position tick, then folded in, so a cover that takes a moment is not
    // a cover that never arrives.
    unawaited(_describeStationTrack(station.sourceId, track));
    final queue = List.of(state.queue);
    queue[index] = LibrarySong(
      sourceId: station.sourceId,
      id: station.id,
      title: station.title,
      duration: Duration.zero,
      artId: station.artId,
      isRadio: true,
      radioUrl: station.radioUrl,
      radioPlayParams: station.radioPlayParams,
      radioTrack: track,
    );
    state = state.copyWith(
      queue: queue,
      duration: entry.duration,
      // The clock belongs to the track, not to the station: carrying the
      // previous track's position over left the new one starting mid-way,
      // which a presence report then read as a progress past its own length.
      // The clock belongs to the track, not to the station: carrying the
      // previous track's position over left the new one starting mid-way,
      // which a presence report then read as a progress past its own length.
      position: Duration.zero,
    );
    _publish();
  }

  /// The platform player reported the run it holds.
  ///
  /// Only a station uses this: its tracks are generated, so the app cannot
  /// know what is coming without being told. The entries are shaped into the
  /// app's own song model so the queue panel draws them like any other row.
  void _onAppleQueue(AppleQueue queue) {
    if (!_appleMode) return;
    final row = state.queueRow;
    if (row == null || !row.isRadio) {
      if (state.stationTracks.isNotEmpty) {
        state = state.copyWith(stationTracks: const [], stationIndex: -1);
      }
      return;
    }
    final tracks = [
      for (final entry in queue.entries)
        if (entry.isTrack)
          LibrarySong(
            sourceId: row.sourceId,
            id: entry.id!,
            title: entry.title!,
            artist: entry.artist,
            artistId: entry.artistId,
            album: entry.album,
            albumId: entry.albumId,
            artId: entry.artTemplate,
            catalogId: entry.catalogId,
            duration: entry.duration,
          ),
    ];
    if (tracks.isEmpty) return;
    state = state.copyWith(
      stationTracks: tracks,
      stationIndex: queue.currentIndex,
    );
    _publish();
    // The run reports `musicKit://` handles and, for the entries the player
    // has not resolved, nothing but a title: the list is drawn from what the
    // store — or a neighbour holding the same recording — says about each.
    unawaited(_describeStationRun(row.sourceId, tracks));
  }

  /// Names the credits and covers of a station's whole run, one at a time.
  ///
  /// One read per track, folded in as it arrives rather than after the last
  /// one: the list is readable immediately and fills in behind the eye.
  Future<void> _describeStationRun(
    String sourceId,
    List<LibrarySong> tracks,
  ) async {
    final source = ref.read(librarySourceByIdProvider)[sourceId];
    if (source is! PlatformPlayedSource) return;

    for (final track in tracks) {
      var named = track;
      final described = await source.describe(track);
      if (described != null) {
        named = LibrarySong(
          sourceId: named.sourceId,
          id: named.id,
          title: named.title,
          artist: described.artist ?? named.artist,
          artistId: described.artistId ?? named.artistId,
          album: described.album ?? named.album,
          albumArtist: described.albumArtist ?? named.albumArtist,
          albumId: described.albumId ?? named.albumId,
          duration: named.duration,
          track: named.track ?? described.track,
          discNumber: named.discNumber ?? described.discNumber,
          year: named.year ?? described.year,
          genre: named.genre ?? described.genre,
          artId: described.artId ?? named.artId,
          catalogId: named.catalogId ?? described.catalogId,
        );
      }
      if (!ref.mounted) return;
      // The station may have been left, or moved on to a different one, while
      // this row was being resolved.
      final row = state.queueRow;
      if (row == null || !row.isRadio) return;
      final index = state.stationTracks.indexWhere(
        (candidate) => candidate.id == named.id,
      );
      if (index < 0) return;
      if (identical(state.stationTracks[index], named)) continue;

      final next = List.of(state.stationTracks);
      next[index] = named;
      state = state.copyWith(stationTracks: next);
      _publish();
    }
  }

  /// Names a station track's credits and cover, once the source has them.
  ///
  /// The player draws a generated track from its title and id; the store is
  /// what knows the recording behind that id — its artist, album and cover.
  /// When the store cannot answer (Apple keeps no catalog row for some
  /// account-only items), the credits are borrowed from another connected
  /// library's copy of the same recording, matched by the app's own identity
  /// rules. The row keeps playing from its own source either way: only names
  /// travel, never an id or an art handle from a library that did not issue
  /// the row.
  Future<void> _describeStationTrack(String sourceId, LibrarySong track) async {
    var named = track;
    final source = ref.read(librarySourceByIdProvider)[sourceId];
    if (source is PlatformPlayedSource) {
      final described = await source.describe(track);
      if (described != null) {
        named = LibrarySong(
          sourceId: named.sourceId,
          id: named.id,
          title: named.title,
          // The source's own answer about its own item: these names and the
          // two ids their pages open belong to the library the row plays from.
          artist: described.artist ?? named.artist,
          artistId: described.artistId ?? named.artistId,
          album: described.album ?? named.album,
          albumArtist: described.albumArtist ?? named.albumArtist,
          albumId: described.albumId ?? named.albumId,
          duration: named.duration,
          track: named.track ?? described.track,
          discNumber: named.discNumber ?? described.discNumber,
          year: named.year ?? described.year,
          genre: named.genre ?? described.genre,
          // A `musicKit://` handle cannot be loaded; the store's template can.
          artId: described.artId ?? named.artId,
          catalogId: named.catalogId ?? described.catalogId,
        );
      }
    }
    if (!ref.mounted) return;
    final borrowed = named.artist == null || named.album == null
        ? await _borrowCredits(named)
        : null;
    if (!ref.mounted) return;
    _foldStationTrack(
      borrowed == null ? named : named.withCreditsFrom(borrowed),
    );
  }

  /// Another connected library's copy of [song], for credits Apple did not
  /// state.
  ///
  /// The lookup is the app's own ([findCopies]), so a copy is only ever the
  /// same recording by the rules every source already agrees on. Null when no
  /// other library holds it, or none of them has anything to add.
  Future<LibrarySong?> _borrowCredits(LibrarySong song) async {
    final sources = ref.read(librarySourceByIdProvider);
    if (sources.length < 2) return null;
    final copies = await findCopies(
      song,
      sources: sources,
      catalog: ref.read(libraryCatalogProvider),
    );
    for (final copy in copies) {
      if (copy.sourceId == song.sourceId || !copy.playable) continue;
      if (copy.song.artist == null && copy.song.album == null) continue;
      return copy.song;
    }
    return null;
  }

  /// Replaces the station row's on-air track with [track]'s resolved copy.
  void _foldStationTrack(LibrarySong track) {
    final index = state.currentIndex;
    if (index == null || index >= state.queue.length) return;
    final row = state.queue[index];
    final current = row.radioTrack;
    // The station may have moved on while the credits were being resolved.
    if (current == null || current.id != track.id) return;

    final queue = List.of(state.queue);
    queue[index] = LibrarySong(
      sourceId: row.sourceId,
      id: row.id,
      title: row.title,
      duration: Duration.zero,
      artId: row.artId,
      isRadio: true,
      radioUrl: row.radioUrl,
      radioPlayParams: row.radioPlayParams,
      radioTrack: track,
    );
    state = state.copyWith(queue: queue);
    _publish();
  }

  Future<void> _onTrackCompleted() async {
    // An overlap is already on its way to the next track; the crossfade timer
    // owns that hand-over and closes the play when it promotes the new deck.
    if (_crossfading) return;
    // Written at its own pace, whether or not a preloaded deck takes over:
    // with seamless playback off there is no deck to promote, and this used
    // to wait for the write anyway, putting a database round-trip between
    // every ordinary track change. The tracker applies its writes in call
    // order, so the finish lands before the next track's start whichever
    // hand-over follows.
    unawaited(_tracker.finish());
    final transition = _transitionRun;
    final tuning = ref.read(playerTuningControllerProvider);
    if (!_appleMode && !tuning.seamless && tuning.crossfadeSeconds <= 0) {
      // Both run-together controls are off: the pause between tracks is the
      // point. The preloaded deck still takes over, so the gap is exact
      // rather than a network wait — and any transport action during it, a
      // pause or a skip, retires this hand-over through its ticket.
      if (state.playing) {
        state = state.copyWith(playing: false);
        _publish();
      }
      await Future<void>.delayed(kTrackGap);
      if (_disposed || _crossfading || transition != _transitionRun) return;
    }
    // A preloaded track is already decoded and paused at its first sample, so
    // this is the hand-over that has no network wait and no audible gap.
    if (await _promotePreloaded()) return;
    // The hand-over above is an await, and a skip, pause or another open may
    // have moved playback on while it ran. Advancing now would step over the
    // row that open just started — the MusicKit track this completion does not
    // own.
    if (_disposed || _crossfading || transition != _transitionRun) return;
    switch (state.repeatMode) {
      case PlaybackRepeatMode.single:
        // media-kit already honours single mode on its own; this keeps the
        // state honest for the UI when we drive the transport manually. The
        // platform player has no repeat of its own, so it is driven the same
        // way here.
        _appleCompleted = false;
        if (_appleMode) {
          await _apple?.seek(Duration.zero);
          await _apple?.play();
        } else {
          await _player.seek(Duration.zero);
          await _player.play();
        }
      case PlaybackRepeatMode.all:
        await next();
      case PlaybackRepeatMode.off:
        if (state.hasNext) {
          await next();
        } else {
          if (ref.read(infinitePlaybackEnabledProvider)) {
            final appended = await _appendInfiniteTracks();
            if (appended) {
              // The library read above is an await; a pause or a skip during
              // it may have said playback stops here.
              if (_disposed || transition != _transitionRun) return;
              await next();
              return;
            }
          }
          state = state.copyWith(playing: false, position: Duration.zero);
          // The run is over and nothing follows it; a play pressed later on
          // the same row must be able to complete again, so the end-of-run
          // latch is released rather than left holding the last word.
          _appleCompleted = false;
          _publish();
          _saveSession();
        }
    }
  }

  Future<void> _restoreSession() async {
    final catalog = _catalog;
    if (catalog == null) return;
    try {
      final session = await catalog.loadPlaybackSession();
      if (session == null) return;
      if (state.queue.isNotEmpty) return;

      final decoded = jsonDecode(session.queueJson);
      if (decoded is! List) return;
      final songs = [
        for (final item in decoded)
          if (item is Map<String, dynamic>)
            LibrarySong.fromJson(item)
          else if (item is Map)
            LibrarySong.fromJson(item.cast<String, dynamic>()),
      ];
      if (songs.isEmpty) return;

      final index =
          (session.currentIndex != null &&
              session.currentIndex! >= 0 &&
              session.currentIndex! < songs.length)
          ? session.currentIndex!
          : 0;

      final repeat = switch (session.repeatMode) {
        'all' => PlaybackRepeatMode.all,
        'single' => PlaybackRepeatMode.single,
        _ => PlaybackRepeatMode.off,
      };

      _order = List.of(songs);
      _sourceOrder = List.of(songs);
      _hasOpenedCurrent = false;

      final restoredPosition = Duration(milliseconds: session.positionMs);
      final restoredDuration = Duration(milliseconds: session.durationMs);
      final songDuration = songs[index].duration;
      final duration = restoredDuration > Duration.zero
          ? restoredDuration
          : songDuration;

      final restoredSource = ref.read(
        librarySourceByIdProvider,
      )[_order[index].sourceId];
      final restoredIsPlatform = restoredSource is PlatformPlayedSource;
      final restoredOwnsVolume =
          restoredSource != null && _appleSourceOwnsVolume(restoredSource);
      _appleOwnsVolume = restoredOwnsVolume;
      _appleMode = restoredIsPlatform;
      state = state.copyWith(
        queue: _order,
        currentIndex: index,
        position: restoredPosition,
        duration: duration,
        shuffle: session.shuffle,
        repeatMode: repeat,
        playing: false,
        volumeIsSystemControlled: restoredIsPlatform && !restoredOwnsVolume,
      );
      _publish();
    } catch (_) {
      // Corrupted or unreadable session data: start empty
    }
  }

  /// Persists the queue and its position, best effort.
  ///
  /// The write is awaited inside the try: a session save runs concurrently
  /// with the play-history writes, and an unawaited failure here would escape
  /// as an unhandled async error instead of the silent miss this method
  /// promises.
  Future<void> _saveSession() async {
    final catalog = _catalog;
    final current = _lastState;
    if (catalog == null || current.queue.isEmpty) return;
    try {
      final queueJson = jsonEncode([
        for (final song in current.queue) song.toJson(),
      ]);
      await catalog.savePlaybackSession(
        queueJson: queueJson,
        currentIndex: current.currentIndex,
        positionMs: current.position.inMilliseconds,
        durationMs: current.duration.inMilliseconds,
        shuffle: current.shuffle,
        repeatMode: current.repeatMode.name,
      );
    } catch (_) {
      // Session saving must never disrupt playback
    }
  }

  /// The last few rows of the queue that belong to [seed]'s library, newest
  /// first, as seeds for a station.
  ///
  /// A station made from one track can drift after a single outlier; the run
  /// that led to it is a better description of what should keep playing. Only
  /// rows from the same library are offered — a second source cannot continue
  /// a station that belongs to another — and a station row is never a seed.
  List<LibrarySong> _stationSeedsFor(LibrarySong seed) {
    final index = state.currentIndex;
    if (index == null || index < 0 || index >= state.queue.length) {
      return [seed];
    }
    final seeds = <LibrarySong>[];
    final seen = <String>{};
    for (var i = index; i >= 0 && seeds.length < 5; i--) {
      final row = state.queue[i];
      if (row.sourceId != seed.sourceId || row.isRadio) continue;
      if (!seen.add(row.id)) continue;
      seeds.add(row);
    }
    return seeds.isEmpty ? [seed] : seeds;
  }

  Future<bool> _appendInfiniteTracks() async {
    if (_isFetchingInfinite) return false;
    _isFetchingInfinite = true;
    try {
      List<LibrarySong> songs = [];
      if (!ref.read(networkStatusProvider)) {
        // Offline the library-keeps-going setting still means something: it
        // draws from the downloads and the imported files this device kept,
        // which is the only music that can actually play.
        final service = await ref.read(downloadServiceProvider.future);
        songs = [
          for (final track in await service?.all() ?? const <DownloadedTrack>[])
            track.song,
        ];
        final aggregator = ref.read(libraryAggregatorProvider);
        try {
          // The aggregator is already restricted to reachable sources, so
          // offline this is the local library and nothing else.
          songs = [...songs, ...await aggregator.randomSongs(size: 30)];
        } catch (_) {
          // No local library is a valid answer; the downloads are enough.
        }
      } else {
        final aggregator = ref.read(libraryAggregatorProvider);
        // The provider that served the last track is asked what comes next, so
        // the queue sounds like the record it followed instead of like a random
        // draw from the whole library. A library that can build a station gets
        // the last few rows as seeds, which keeps the run's direction better
        // than one track can. A source that cannot answer this (or a queue
        // that ended on nothing) falls through to the shuffle below.
        final seed = state.current;
        if (seed != null && !seed.isRadio) {
          try {
            final station = await aggregator.createStation(
              _stationSeedsFor(seed),
            );
            if (station != null) songs = [station];
          } catch (_) {
            // The station was refused: the provider's own similar answer is
            // next, not a stop.
          }
          if (songs.isEmpty) {
            try {
              songs = await aggregator.similarSongs(seed, limit: 20);
            } catch (_) {
              // The neighbours read failed: the shuffle is next, not a stop.
            }
          }
        }
        if (songs.isEmpty) {
          try {
            songs = await aggregator.randomSongs(size: 30);
          } catch (_) {
            // Network or source failure: try local database fallback
          }
        }
        if (songs.isEmpty) {
          final catalog = _catalog;
          if (catalog != null) {
            songs = await catalog.randomTracks(limit: 30);
          }
        }
      }
      if (songs.isEmpty) return false;

      final existingKeys = {
        for (final song in state.queue) '${song.sourceId}:${song.id}',
      };
      final candidates = songs
          .where((s) => !existingKeys.contains('${s.sourceId}:${s.id}'))
          .toList();
      final toAdd = candidates.isNotEmpty ? candidates : songs;
      if (toAdd.isEmpty) return false;

      _order = [..._order, ...toAdd];
      _sourceOrder = [..._sourceOrder, ...toAdd];
      state = state.copyWith(queue: _order);
      _saveSession();
      return true;
    } catch (_) {
      return false;
    } finally {
      _isFetchingInfinite = false;
    }
  }
}
