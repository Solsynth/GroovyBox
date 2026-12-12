import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:groovy_box/core/lifecycle.dart';

/// Stands in for the desktop shell: it re-sends `inactive` while `hidden` is
/// being delivered, the way a window manager keeping a second window alive
/// does.
class _NestedLifecycleObserver extends WidgetsBindingObserver {
  _NestedLifecycleObserver(this.binding);

  final GroovyBoxBinding binding;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.hidden) {
      binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    }
  }
}

class _RecordingObserver extends WidgetsBindingObserver {
  _RecordingObserver(this.seen);

  final List<AppLifecycleState> seen;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) => seen.add(state);
}

void main() {
  final binding = GroovyBoxBinding();

  test('a nested lifecycle state reaches observers after the outer one', () {
    final seen = <AppLifecycleState>[];
    final nested = _NestedLifecycleObserver(binding);
    final recorder = _RecordingObserver(seen);
    binding
      ..addObserver(nested)
      ..addObserver(recorder);
    addTearDown(() {
      binding
        ..removeObserver(nested)
        ..removeObserver(recorder);
    });

    binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);

    // The recorder was registered after the shell. It has to see `hidden`
    // first; the shell's `inactive` follows once every observer is done.
    expect(seen, [AppLifecycleState.hidden, AppLifecycleState.inactive]);

    seen.clear();
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);

    expect(seen, [AppLifecycleState.resumed]);
  });
}
