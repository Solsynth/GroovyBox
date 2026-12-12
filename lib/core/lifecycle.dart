import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../library/lyrics_enricher.dart';

/// The app's [WidgetsFlutterBinding].
///
/// The desktop shell re-sends `inactive` from inside the `hidden` notification
/// to keep secondary windows rendering. A nested notification reaches
/// observers in the wrong order: listeners registered after the shell see
/// `hidden` again after that `inactive`, and Flutter's own
/// [AppLifecycleListener] — used by every text field — then rejects the next
/// `resumed` as "hidden to resumed".
///
/// Deferring the nested change until the outer notification has reached every
/// observer keeps the sequence the engine meant: everyone sees `hidden`, then
/// `inactive`, then `resumed`.
class GroovyBoxBinding extends WidgetsFlutterBinding {
  bool _dispatching = false;
  final List<AppLifecycleState> _deferred = [];

  @override
  void handleAppLifecycleStateChanged(AppLifecycleState state) {
    if (_dispatching) {
      // A change raised by an observer while we are still delivering the
      // previous one. Let everyone see the current state first.
      _deferred.add(state);
      return;
    }
    _dispatching = true;
    try {
      super.handleAppLifecycleStateChanged(state);
    } finally {
      _dispatching = false;
    }
    while (_deferred.isNotEmpty) {
      handleAppLifecycleStateChanged(_deferred.removeAt(0));
    }
  }

  @override
  void handleMemoryPressure() {
    super.handleMemoryPressure();
    LyricsEnricher.releaseDictionaries();
  }
}

/// Whether this build runs as an OS window on a desktop platform.
///
/// `defaultTargetPlatform` rather than `dart:io` so a browser is never counted
/// as a desktop app just because of the machine it runs on.
bool get isDesktopPlatform =>
    !kIsWeb &&
    (defaultTargetPlatform == TargetPlatform.macOS ||
        defaultTargetPlatform == TargetPlatform.linux ||
        defaultTargetPlatform == TargetPlatform.windows);

/// Calls [onResume] whenever the app comes back to the foreground.
///
/// [AppLifecycleListener] validates every transition against one canonical
/// state machine and asserts in debug builds when the platform reports
/// another order. [GroovyBoxBinding] repairs the desktop shell's nested
/// notification, but a plain observer has no such contract to begin with: a
/// resume is a resume whichever state it came from.
class AppResumeListener with WidgetsBindingObserver {
  AppResumeListener(this.onResume) {
    WidgetsBinding.instance.addObserver(this);
  }

  final VoidCallback onResume;
  AppLifecycleState? _lastState;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final previous = _lastState;
    _lastState = state;
    if (state == AppLifecycleState.resumed &&
        previous != AppLifecycleState.resumed) {
      onResume();
    }
  }

  void dispose() => WidgetsBinding.instance.removeObserver(this);
}
