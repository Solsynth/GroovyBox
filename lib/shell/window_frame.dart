import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:multiview_desktop/multiview_desktop.dart';

/// The frameless desktop chrome: a draggable title bar plus window controls.
///
/// Every OS window is a view on one engine now, so the window this chrome acts
/// on is resolved from the tree: [MultiViewDesktop.of] answers the view that
/// owns the context, never the app's main window. macOS keeps the native
/// traffic lights (the window is created with `TitleBarStyle.hidden` and
/// `windowButtonVisibility: true`), so there the bar is only a drag strip and
/// a title slot. Linux and Windows get our own minimize/maximize/close row,
/// because those platforms have no traffic-light equivalent to keep.
///
/// Wrap the routed application once, in `MaterialApp.router`'s builder. Pages
/// never recreate window chrome.
class DesktopWindowFrame extends HookWidget {
  final Widget child;
  final Widget? title;
  final List<Widget> overlays;
  final bool isDesktopPlatform;

  /// Draws the title band over [child] instead of above it.
  ///
  /// The main window's pages want a solid band; a player whose artwork fills
  /// the window wants the art to run behind the drag strip and the traffic
  /// lights, with the band only a hit area. Either way the band stays a
  /// [DragToMoveArea] of [titleBarHeight].
  final bool overlayTitleBar;

  const DesktopWindowFrame({
    super.key,
    required this.child,
    this.title,
    this.overlays = const [],
    this.isDesktopPlatform = false,
    this.overlayTitleBar = false,
  });

  static bool get isPlatformDesktop =>
      !kIsWeb && (Platform.isMacOS || Platform.isLinux || Platform.isWindows);

  /// Height of the title bar band.
  ///
  /// 32 is what macOS uses to clear the traffic lights; the same band keeps the
  /// three platforms consistent when running side by side.
  static const double titleBarHeight = 32;

  @override
  Widget build(BuildContext context) {
    final keyboardFocusNode = useFocusNode();

    useEffect(() {
      keyboardFocusNode.requestFocus();
      return null;
    }, []);

    // The window this view owns. Null outside a `runMultiApp` tree (a widget
    // test, or a platform where the frame is only a visual placeholder), which
    // keeps the frame buildable without the native layer.
    final window = isDesktopPlatform ? _windowOf(context) : null;

    useEffect(() {
      if (window == null) return null;
      // Wayland ignores the hidden-title-bar hint until the window is
      // frameless. The other platforms get this from [TitleBarStyle.hidden].
      if (Platform.isLinux &&
          Platform.environment.containsKey('WAYLAND_DISPLAY')) {
        try {
          window.setAsFrameless();
        } catch (error) {
          debugPrint('[Window] Could not go frameless on Wayland: $error');
        }
      }
      return null;
    }, [window]);

    final framedChild = isDesktopPlatform
        ? Material(
            color: Theme.of(context).colorScheme.surface,
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (overlayTitleBar) ...[
                  // The band is a hit area over the content, not a row above
                  // it: the artwork runs behind the traffic lights and the
                  // content's own top padding starts at [titleBarHeight].
                  child,
                  Positioned(
                    top: 0,
                    left: 0,
                    right: 0,
                    height: titleBarHeight,
                    child: DragToMoveArea(
                      child: _buildTitleBar(context, window),
                    ),
                  ),
                ] else
                  Column(
                    crossAxisAlignment: .stretch,
                    children: [
                      DragToMoveArea(
                        child: Material(
                          color: Theme.of(context).colorScheme.surfaceContainer,
                          child: _buildTitleBar(context, window),
                        ),
                      ),
                      Expanded(child: child),
                    ],
                  ),
                ...overlays,
              ],
            ),
          )
        : Material(
            color: Theme.of(context).colorScheme.surface,
            child: Stack(fit: StackFit.expand, children: [child, ...overlays]),
          );

    return Focus(
      focusNode: keyboardFocusNode,
      // Ignore Shift+Tab bleeding into window management: the palette opens on
      // it in Solian, and keeping the frame from claiming it leaves that
      // shortcut free for the app layer.
      onKeyEvent: (node, event) {
        if (event is KeyDownEvent &&
            event.physicalKey == PhysicalKeyboardKey.tab &&
            HardwareKeyboard.instance.isShiftPressed) {
          return KeyEventResult.ignored;
        }
        return KeyEventResult.ignored;
      },
      child: framedChild,
    );
  }

  Widget _buildTitleBar(BuildContext context, MultiViewDesktop? window) {
    final bar = SizedBox(
      height: titleBarHeight,
      child: Stack(alignment: Alignment.center, children: [?title]),
    );

    if (Platform.isMacOS || window == null) return bar;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      mainAxisAlignment: MainAxisAlignment.start,
      children: [
        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
            child: Row(children: [if (title != null) Expanded(child: title!)]),
          ),
        ),
        _WindowControls(window: window),
      ],
    );
  }
}

/// This view's window controller, or null when the frame is not under a
/// `runMultiApp` root (a widget test, or a platform that only draws the frame).
MultiViewDesktop? _windowOf(BuildContext context) {
  try {
    return MultiViewDesktop.of(context);
  } catch (_) {
    return null;
  }
}

/// Minimize / maximize / close for Linux and Windows.
///
/// A [WindowListener] because the maximize glyph has to follow the native
/// state, including a double-click on the drag band that maximized the window
/// without going through this button.
class _WindowControls extends StatefulWidget {
  final MultiViewDesktop window;

  const _WindowControls({required this.window});

  @override
  State<_WindowControls> createState() => _WindowControlsState();
}

class _WindowControlsState extends State<_WindowControls> with WindowListener {
  late bool _maximized = widget.window.isMaximized();

  @override
  void onWindowMaximize() {
    if (mounted) setState(() => _maximized = true);
  }

  @override
  void onWindowUnmaximize() {
    if (mounted) setState(() => _maximized = false);
  }

  @override
  void onWindowRestore() {
    if (mounted) {
      setState(() => _maximized = widget.window.isMaximized());
    }
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        _WindowButton(
          icon: Symbols.minimize,
          onPressed: widget.window.minimize,
        ),
        _WindowButton(
          icon: _maximized ? Symbols.fullscreen_exit : Symbols.fullscreen,
          onPressed: () {
            if (_maximized) {
              widget.window.unmaximize();
            } else {
              widget.window.maximize();
            }
          },
        ),
        _WindowButton(icon: Symbols.close, onPressed: _close),
      ],
    );
  }

  /// Closes this window, or the whole app when this is the main one.
  ///
  /// The native close goes through the library's [CloseMode], but this button
  /// is ours: closing only the main view would leave the mini player running
  /// with no app behind it. `closeApp` runs the same cascade the native close
  /// button does.
  void _close() {
    if (widget.window.id == MultiViewDesktop.main.id) {
      unawaited(MultiViewDesktop.closeApp());
    } else {
      unawaited(widget.window.closeWindow());
    }
  }
}

class _WindowButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback onPressed;

  const _WindowButton({required this.icon, required this.onPressed});

  @override
  Widget build(BuildContext context) {
    return IconButton(
      icon: Icon(icon),
      onPressed: onPressed,
      iconSize: 16,
      padding: const EdgeInsets.all(8),
      constraints: const BoxConstraints(),
      color: Theme.of(context).iconTheme.color,
    );
  }
}
