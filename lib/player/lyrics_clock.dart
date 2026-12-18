import 'package:flutter/scheduler.dart';
import 'package:groovy_box/player/player.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Drives the 60/120Hz lyric position notifier from the playback stream.
///
/// Both the lyrics pane and the desktop overlay need the same smooth clock:
/// a ticker advances the position between engine reports, tiny backward
/// jitter is ignored while playing, and the clock pauses while buffering.
class LyricsPositionClock {
  LyricsPositionClock({
    required TickerProvider vsync,
    required PlaybackState initial,
  }) : position = ValueNotifier<Duration>(initial.position) {
    _anchorPosition = initial.position;
    _trackDuration = resolveDuration(initial);
    _playing = initial.playing;
    _buffering = initial.buffering;
    _ticker = vsync.createTicker(_onTick);
    _sync();
  }

  final ValueNotifier<Duration> position;
  late final Ticker _ticker;

  Duration _anchorPosition = Duration.zero;
  Duration? _anchorElapsed;
  Duration _trackDuration = Duration.zero;
  bool _playing = false;
  bool _buffering = false;

  static Duration resolveDuration(PlaybackState state) =>
      state.duration > Duration.zero
      ? state.duration
      : (state.current?.duration ?? Duration.zero);

  /// Subscribes to the playback providers. Call from `build`.
  void listen(WidgetRef ref) {
    ref.listen<Duration>(
      playbackProvider.select((state) => state.position),
      (_, next) => _onPositionUpdate(next),
    );
    ref.listen<(bool, bool, Duration)>(
      playbackProvider.select(
        (state) => (state.playing, state.buffering, resolveDuration(state)),
      ),
      (_, next) {
        final (playing, buffering, duration) = next;
        _playing = playing;
        _buffering = buffering;
        _trackDuration = duration;
        if (!playing || buffering) {
          final pos = ref.read(playbackProvider).position;
          _anchorPosition = pos;
          position.value = pos;
        }
        _sync();
      },
    );
  }

  void _sync() {
    final shouldTick = _playing && !_buffering;
    if (shouldTick) {
      if (!_ticker.isActive) {
        _anchorElapsed = null;
        _ticker.start();
      }
    } else if (_ticker.isActive) {
      _ticker.stop();
      _anchorElapsed = null;
    }
  }

  void _onTick(Duration elapsed) {
    if (_anchorElapsed == null) {
      _anchorElapsed = elapsed;
      return;
    }
    var next = _anchorPosition + (elapsed - _anchorElapsed!);
    if (_trackDuration > Duration.zero && next > _trackDuration) {
      next = _trackDuration;
    }
    if (next < Duration.zero) next = Duration.zero;
    position.value = next;
  }

  void _onPositionUpdate(Duration reported) {
    final current = position.value;
    final delta = reported - current;
    if (_playing &&
        !_buffering &&
        delta < Duration.zero &&
        delta > const Duration(milliseconds: -250)) {
      return;
    }
    _anchorPosition = reported;
    _anchorElapsed = null;
    position.value = reported;
  }

  void dispose() {
    _ticker.dispose();
    position.dispose();
  }
}
