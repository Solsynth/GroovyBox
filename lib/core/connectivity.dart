/// Whether this device currently has a network path.
///
/// The app reads one answer from here instead of asking the network whether it
/// can be reached: a page that is about to fetch, a cover that is about to
/// download, a scrobble that is about to be sent all ask the same question, and
/// they must agree. `connectivity_plus` reports the radio state, which is the
/// only answer available before a request has already failed.
library;

import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'connectivity.g.dart';

/// The platform's connectivity watcher.
///
/// Null by default so tests and the mini player's second engine never touch a
/// platform channel they did not ask for. `main` overrides this with the real
/// singleton before the first frame.
@Riverpod(keepAlive: true)
Connectivity? connectivity(Ref ref) => null;

/// Whether the device has a network path, as a plain synchronous answer.
///
/// [initial] is the state the first frame draws with. `main` reads the platform
/// once before building the container, so a launch with no network starts in
/// offline mode rather than flashing the online dashboard for one frame.
@Riverpod(keepAlive: true)
class NetworkStatus extends Notifier<bool> {
  NetworkStatus({this.initial = true, this.checkOnBuild = true});

  final bool initial;

  /// False when the caller already asked the platform, which is what `main`
  /// does before the first frame.
  final bool checkOnBuild;

  StreamSubscription<List<ConnectivityResult>>? _subscription;

  @override
  bool build() {
    final platform = ref.watch(connectivityProvider);
    ref.onDispose(() => _subscription?.cancel());
    if (platform == null) return initial;

    try {
      _subscription = platform.onConnectivityChanged.listen(
        _apply,
        // A platform without the channel (a test, a desktop build with the
        // plugin missing) keeps the initial answer instead of crashing a page.
        onError: (Object error) {
          debugPrint('[Network] Connectivity stream unavailable: $error');
        },
      );
    } catch (error) {
      debugPrint('[Network] Connectivity stream unavailable: $error');
    }

    if (checkOnBuild) unawaited(refresh());
    return initial;
  }

  /// Asks the platform again. The stream is the normal path; this is the
  /// control on the offline page for a device whose event channel missed a
  /// change.
  Future<void> refresh() async {
    final platform = ref.read(connectivityProvider);
    if (platform == null) return;
    try {
      _apply(await platform.checkConnectivity());
    } catch (error) {
      debugPrint('[Network] Connectivity check unavailable: $error');
    }
  }

  void _apply(List<ConnectivityResult> results) {
    final online = results.any((result) => result != ConnectivityResult.none);
    if (state != online) state = online;
  }
}
