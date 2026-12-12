import 'dart:async';

import 'package:groovy_box/core/app.dart';
import 'package:groovy_box/desktop/lyrics/desktop_lyrics_app.dart';
import 'package:groovy_box/desktop/lyrics/settings.dart';
import 'package:material_ui/material_ui.dart';
import 'package:multiview_desktop/multiview_desktop.dart';

/// The floating desktop lyrics window's public view id, if one is open.
int? _desktopLyricsViewId;

/// Guards against concurrent opens while the native view is being created.
Future<void>? _opening;

/// Whether the desktop lyrics window is currently open.
final desktopLyricsOpen = ValueNotifier<bool>(false);

bool _isLive(int? id) =>
    id != null && MultiViewDesktop.allWindowViewIds.contains(id);

/// Called by the desktop lyrics view when it is disposed (e.g. closed by user).
void notifyDesktopLyricsClosed() {
  _desktopLyricsViewId = null;
  if (desktopLyricsOpen.value) {
    desktopLyricsOpen.value = false;
  }
}

/// Opens (or re-shows) the always-on-top transparent desktop lyrics window.
Future<void> openDesktopLyrics({
  Alignment alignment = kDesktopLyricsDefaultAlignment,
}) async {
  final opening = _opening;
  if (opening != null) {
    await opening;
    return;
  }

  final existing = _desktopLyricsViewId;
  if (_isLive(existing)) {
    MultiViewDesktop.fromId(existing!).show();
    desktopLyricsOpen.value = true;
    return;
  }
  _desktopLyricsViewId = null;

  final future = _createDesktopLyrics(alignment);
  _opening = future;
  try {
    await future;
  } finally {
    _opening = null;
  }
}

/// Closes the desktop lyrics window if it is currently open.
Future<void> closeDesktopLyrics() async {
  final existing = _desktopLyricsViewId;
  _desktopLyricsViewId = null;
  desktopLyricsOpen.value = false;
  if (_isLive(existing)) {
    await MultiViewDesktop.fromId(existing!).closeWindow();
  }
}

/// Applies the click-through state to the open lyrics window, if there is one.
///
/// The Flutter side of the lock is the view's own hover suppression; this is
/// the native half that lets clicks reach whatever sits behind the window. A
/// platform that does not implement pass-through is not allowed to take the
/// lyrics window down with it.
void setDesktopLyricsClickThrough(bool locked) {
  final existing = _desktopLyricsViewId;
  if (!_isLive(existing)) return;
  try {
    MultiViewDesktop.fromId(existing!).setIgnoreMouseEvents(locked);
  } catch (error) {
    debugPrint('[Window] Could not set desktop lyrics click-through: $error');
  }
}

/// Moves the open lyrics window to a placement preset, if there is one.
Future<void> moveDesktopLyrics(DesktopLyricsPlacement placement) async {
  final existing = _desktopLyricsViewId;
  if (!_isLive(existing)) return;
  try {
    await MultiViewDesktop.fromId(existing!).setAlignment(placement.alignment);
  } catch (error) {
    debugPrint('[Window] Could not move desktop lyrics: $error');
  }
}

/// Toggles the floating desktop lyrics window open or closed.
Future<void> toggleDesktopLyrics({
  Alignment alignment = kDesktopLyricsDefaultAlignment,
}) async {
  if (_isLive(_desktopLyricsViewId)) {
    await closeDesktopLyrics();
  } else {
    await openDesktopLyrics(alignment: alignment);
  }
}

Future<void> _createDesktopLyrics(Alignment alignment) async {
  try {
    _desktopLyricsViewId = await openWindow(
      (context, viewId) => const DesktopLyricsApp(),
      options: WindowOptions(
        title: 'GroovyBox Lyrics',
        size: const Size(kDesktopLyricsWidth, kDesktopLyricsHeight),
        minimumSize: const Size(
          kDesktopLyricsMinWidth,
          kDesktopLyricsMinHeight,
        ),
        maximumSize: const Size(
          kDesktopLyricsMaxWidth,
          kDesktopLyricsMaxHeight,
        ),
        alignment: alignment,
        titleBarStyle: TitleBarStyle.hidden,
        windowButtonVisibility: false,
        backgroundColor: Colors.transparent,
        alwaysOnTop: true,
        maximize: false,
      ),
    );
    desktopLyricsOpen.value = true;
  } catch (error) {
    debugPrint('[Window] Could not open desktop lyrics: $error');
    _desktopLyricsViewId = null;
    desktopLyricsOpen.value = false;
  }
}
