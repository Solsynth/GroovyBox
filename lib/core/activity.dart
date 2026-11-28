import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// One piece of work the window is doing in the background.
///
/// A task is local to the window, not to a page: the player, the settings
/// sheet and the shell all write to the same account, and a save that starts
/// on one surface must stay visible after that surface closes. The registry
/// therefore keeps a count rather than a boolean — two writes can overlap, and
/// the indicator has to stay up until the second one ends, not the first.
///
/// [label] is a translation key, not a finished string: the widget that draws
/// it owns the locale, and a saved label would keep the language it started
/// in. A task with no label still counts; it simply draws the spinner alone.
@immutable
class ActivityState {
  const ActivityState({this.count = 0, this.label});

  /// How many tasks are running. Zero is idle.
  final int count;

  /// The translation key of the most recently started labelled task.
  final String? label;

  bool get busy => count > 0;

  @override
  bool operator ==(Object other) =>
      other is ActivityState && other.count == count && other.label == label;

  @override
  int get hashCode => Object.hash(count, label);
}

/// The window's background-work registry.
///
/// Callers claim a token before the work and release it when the work ends —
/// including on failure, which is why [track] exists: a future that throws
/// must not leave the indicator spinning forever.
class GlobalActivity extends Notifier<ActivityState> {
  final _labels = <int, String?>{};
  var _next = 0;

  @override
  ActivityState build() => const ActivityState();

  /// Registers one task and returns the token that ends it.
  int begin(String label) {
    final token = _next++;
    _labels[token] = label;
    _publish();
    return token;
  }

  /// Releases [token]. Unknown or repeated tokens are ignored, so a caller
  /// cannot decrement the count below zero.
  void end(int token) {
    if (!_labels.containsKey(token)) return;
    _labels.remove(token);
    _publish();
  }

  /// Runs [body] with a task registered around it.
  Future<T> track<T>(String label, Future<T> Function() body) async {
    final token = begin(label);
    try {
      return await body();
    } finally {
      end(token);
    }
  }

  void _publish() {
    state = ActivityState(
      count: _labels.length,
      label: _labels.values.lastWhere(
        (label) => label != null,
        orElse: () => null,
      ),
    );
  }
}

/// The one activity registry for the window.
final globalActivityProvider = NotifierProvider<GlobalActivity, ActivityState>(
  GlobalActivity.new,
);
