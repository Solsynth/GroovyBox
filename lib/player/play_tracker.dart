/// Playback history: when a song was started, how far it got, whether it
/// reached the end.
///
/// Written by the transport, read by anything that wants "recently played" or
/// a play count. It deliberately knows nothing about media-kit: the transport
/// calls [start], [observe] and [finish], and this turns them into rows.
library;

import '../library/catalog.dart';
import '../library/models.dart';

/// Records the play of the track the transport has open.
///
/// One row per start, updated in place as the track plays, so a skip after ten
/// seconds leaves an honest row instead of a fake complete play.
///
/// Every mutation is appended to one queue and applied in the order the
/// transport made them, regardless of what its callers awaited: a finish that
/// arrives while a start is still being written lands after it, so the
/// transport can fire all of these off without one write erasing another.
/// Nothing here ever throws or delays playback: a machine whose local database
/// refused to open plays exactly as before, it just keeps no history.
class PlayTracker {
  PlayTracker(this._catalog);

  /// Null when the local library could not be opened.
  final LibraryCatalog? _catalog;

  /// How often a running play's row is rewritten. A position tick arrives
  /// about once a second; writing every one of them would be a transaction per
  /// second for a number nobody reads live.
  static const checkpoint = Duration(seconds: 10);

  int? _playId;

  Duration _reached = Duration.zero;
  Duration _lastCheckpoint = Duration.zero;
  Duration _duration = Duration.zero;
  bool _completed = false;

  /// The tail every write is appended to.
  Future<void> _queue = Future.value();

  /// Runs [action] after every write submitted before it, and keeps the chain
  /// alive through a failure, so one refused write cannot swallow the rest.
  Future<void> _enqueue(Future<void> Function() action) {
    final run = _queue.then((_) => action());
    _queue = run.then<void>(
      (_) {},
      onError: (Object error, StackTrace stackTrace) {},
    );
    return run;
  }

  /// Begins a play of [song]: adopts it and writes the opening row. The
  /// future completes once the row exists; the transport need not wait for
  /// it, and a [discard] submitted later still catches the row.
  Future<void> start(LibrarySong song) {
    return _enqueue(() async {
      final catalog = _catalog;
      _playId = null;
      _reached = Duration.zero;
      _lastCheckpoint = Duration.zero;
      _completed = false;
      _duration = song.duration;
      if (catalog == null) return;

      try {
        final trackId = await catalog.trackIdOf(song);
        _playId = await catalog.recordPlay(
          trackId: trackId,
          sourceId: song.sourceId,
          startedAt: DateTime.now(),
        );
      } catch (_) {
        // History is a nicety; a database that refuses a write must not stop
        // the music.
      }
    });
  }

  /// Notes how far the current track has played. Called from the position
  /// stream; only the furthest point reached counts, so seeking back and
  /// forth cannot inflate the total.
  Future<void> observe(Duration position, {Duration? duration}) {
    return _enqueue(() async {
      if (duration != null && duration > Duration.zero) _duration = duration;
      if (position > _reached) _reached = position;
      if (_completed) return;
      if (_reached - _lastCheckpoint < checkpoint) return;
      _lastCheckpoint = _reached;
      await _write();
    });
  }

  /// The track reached its end.
  Future<void> finish() {
    return _enqueue(() async {
      _completed = true;
      await _write();
    });
  }

  /// Discards the current play row when playback failed before starting.
  Future<void> discard() {
    return _enqueue(() async {
      final catalog = _catalog;
      final playId = _playId;
      _playId = null;
      _reached = Duration.zero;
      _lastCheckpoint = Duration.zero;
      _completed = false;
      if (catalog == null || playId == null) return;
      try {
        await catalog.deletePlay(playId);
      } catch (_) {
        // Same reason as [start]: history must never break playback.
      }
    });
  }

  /// The transport is going away (app closing, notifier disposed). Writes what
  /// the play got to, then forgets it.
  Future<void> flush() {
    return _enqueue(() async {
      await _write();
      _playId = null;
    });
  }

  Future<void> _write() async {
    final catalog = _catalog;
    final playId = _playId;
    if (catalog == null || playId == null) return;
    final reached = _reached;
    // A play "completed" only when it reached the end; a track shorter than
    // the checkpoint can otherwise never look finished. And a play nothing
    // was reached of can never look finished either: the transport reports a
    // failed load as an end of track sometimes, and trusting that would write
    // a completed row for a track that was never heard.
    final completed =
        reached > Duration.zero &&
        (_completed || (_duration > Duration.zero && reached >= _duration));
    try {
      await catalog.updatePlay(
        playId,
        listened: reached,
        position: reached,
        completed: completed,
      );
    } catch (_) {
      // Same reason as [start]: history must never break playback.
    }
  }
}
