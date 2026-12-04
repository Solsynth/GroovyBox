/// The sleep timer: a countdown that draws the volume down gently and stops
/// playback when it runs out.
///
/// Kept beside the transport rather than in a page: the fade goes through the
/// transport's own volume handling, so a fade running during a crossfade, a
/// platform-played track or a paused queue degrades to the plain pause at the
/// end instead of fighting another owner for the level.
library;

import 'dart:async';

import 'package:groovy_box/player/player.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'sleep_timer.g.dart';

/// How long the fade-out lasts. Short enough that the timer still feels like
/// a clock, long enough that the last stretch fades rather than drops.
const kSleepFadeDuration = Duration(seconds: 20);

/// A running sleep timer: when it ends, how many minutes it was armed for,
/// and how much of it is left as the last tick saw. Null when nothing is
/// armed.
class SleepTimerState {
  final DateTime endsAt;
  final int minutes;
  final Duration remaining;

  const SleepTimerState({
    required this.endsAt,
    required this.minutes,
    required this.remaining,
  });
}

/// Arms, retires and counts down the sleep timer.
///
/// The countdown ticks once a second so a menu item can print what is left;
/// the fade and the final pause go through the transport, whose own state
/// decides what a fade can actually reach.
@Riverpod(keepAlive: true)
class SleepTimer extends Notifier<SleepTimerState?> {
  Timer? _ticker;

  /// Whether the transport is already inside the fade. The ticks before it
  /// leave the volume alone; the ones after keep drawing it toward silence.
  bool _fading = false;

  /// The clock the countdown reads. Swappable so tests can drive the
  /// countdown without waiting on the real one — and the real reason it is a
  /// clock at all: a suspended app's timers stop, and on waking, the wall
  /// clock answers how much of the countdown really passed.
  DateTime Function() clock = DateTime.now;

  @override
  SleepTimerState? build() {
    ref.onDispose(_stopTicker);
    return null;
  }

  /// Arms the timer for [minutes], replacing any countdown already running.
  Future<void> start(int minutes) async {
    if (minutes <= 0) {
      await cancel();
      return;
    }
    _fading = false;
    final duration = Duration(minutes: minutes);
    // The same clock the ticks read, so a countdown armed under a test clock
    // runs on it entirely.
    final endsAt = clock().add(duration);
    state = SleepTimerState(
      endsAt: endsAt,
      minutes: minutes,
      remaining: duration,
    );
    _ticker ??= Timer.periodic(const Duration(seconds: 1), (_) => _onTick());
  }

  /// Retires the timer, restoring the master level if a fade was underway.
  Future<void> cancel() async {
    _stopTicker();
    _fading = false;
    state = null;
    // Only the faded transport needs its level back; a fresh arm replaces the
    // countdown instead of landing on this path.
    await ref.read(playbackProvider.notifier).applySleepFade(1);
  }

  void _stopTicker() {
    _ticker?.cancel();
    _ticker = null;
  }

  Future<void> _onTick() async {
    final current = state;
    if (current == null) {
      _stopTicker();
      return;
    }
    final remaining = current.endsAt.difference(clock());
    if (remaining <= Duration.zero) {
      _stopTicker();
      state = null;
      _fading = false;
      await ref.read(playbackProvider.notifier).finishSleep();
      return;
    }
    state = SleepTimerState(
      endsAt: current.endsAt,
      minutes: current.minutes,
      remaining: remaining,
    );
    if (remaining <= kSleepFadeDuration) _fading = true;
    if (_fading) {
      final factor =
          remaining.inMilliseconds / kSleepFadeDuration.inMilliseconds;
      await ref
          .read(playbackProvider.notifier)
          .applySleepFade(factor.clamp(0.0, 1.0));
    }
  }
}
