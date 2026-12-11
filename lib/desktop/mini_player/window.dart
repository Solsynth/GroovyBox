import 'dart:async';

import 'package:groovy_box/core/app.dart';
import 'package:groovy_box/desktop/mini_player/mini_player_app.dart';
import 'package:material_ui/material_ui.dart';
import 'package:multiview_desktop/multiview_desktop.dart';

/// The mini player's public view id, kept across the presses that show it.
/// A window closed by the user leaves this stale; every open checks it against
/// the live window list before trusting it.
int? _miniPlayerViewId;

/// Guards against a second press while the first window is still being built:
/// `openWindow` is async, and two presses would otherwise create two views.
Future<void>? _opening;

/// Opens (or re-shows and focuses) the always-on-top mini player window.
///
/// There is no second Flutter engine to keep alive any more — every window is
/// a view on the same isolate — so closing the window is enough and reopening
/// is just another view. That also means a closed window needs no special
/// event handling here: its id simply stops appearing in the live list.
Future<void> openMiniPlayer() async {
  final opening = _opening;
  if (opening != null) {
    await opening;
    return;
  }

  final existing = _miniPlayerViewId;
  if (existing != null) {
    if (MultiViewDesktop.allWindowViewIds.contains(existing)) {
      MultiViewDesktop.fromId(existing)
        ..show()
        ..focus();
      return;
    }
    _miniPlayerViewId = null;
  }

  final future = _createMiniPlayer();
  _opening = future;
  try {
    await future;
  } finally {
    _opening = null;
  }
}

Future<void> _createMiniPlayer() async {
  try {
    _miniPlayerViewId = await openWindow(
      (context, viewId) => const MiniPlayerApp(),
      options: const WindowOptions(
        title: 'GroovyBox Mini',
        // The bar shape is one fixed size: it opens at exactly the height its
        // overlay fits. Panes relax the ceiling when they open.
        size: Size(kMiniPlayerBarWidth, kMiniPlayerBarHeight),
        minimumSize: Size(kMiniPlayerMinWidth, kMiniPlayerBarHeight),
        maximumSize: Size(kMiniPlayerMaxWidth, kMiniPlayerBarHeight),
        alignment: Alignment.center,
        titleBarStyle: TitleBarStyle.hidden,
        windowButtonVisibility: true,
        backgroundColor: Colors.transparent,
        alwaysOnTop: true,
        maximize: false,
      ),
    );
  } catch (error) {
    // A window the platform refused to create leaves the main window alone:
    // a convenience button must never surface an error of its own.
    debugPrint('[Window] Could not open the mini player: $error');
    _miniPlayerViewId = null;
  }
}
