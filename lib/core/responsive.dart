import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import 'theme.dart';

/// Width at which the shell swaps the bottom bar for a navigation rail.
///
/// Same threshold as Solian so both apps break at the same window sizes.
const double kWideScreenWidth = 768.0;

/// Width of the compact navigation rail on wide layouts.
const double kWideRailWidth = 88.0;

/// Width of the expanded desktop sidebar with labels, quick search, and
/// favourites.
const double kExpandedRailWidth = 244.0;

/// Window width at which the desktop sidebar expands by default.
const double kExpandedRailThreshold = 1040.0;

/// Widest a single content column gets on a large window.
///
/// Beyond this the extra pixels become gutter instead of stretching rows and
/// covers until they stop reading as a list.
const double kContentMaxWidth = 1120.0;

/// Widest a text-heavy column gets (detail headers, the player's copy).
const double kReadingMaxWidth = 720.0;

bool isWideScreen(BuildContext context) {
  return MediaQuery.sizeOf(context).width > kWideScreenWidth;
}

/// Horizontal gutter that centers a column of at most [maxWidth] on wide
/// windows and falls back to the page gutter on narrow ones.
///
/// Every page uses this instead of a fixed `SolSpace.xxl` inset, so a
/// maximized window keeps its content in one column rather than smearing rows
/// across the whole screen.
double solContentGutter(
  BuildContext context, {
  double maxWidth = kContentMaxWidth,
}) {
  final width = MediaQuery.sizeOf(context).width;
  final gutter = width >= 600 ? SolSpace.pageWide : SolSpace.page;
  if (width <= maxWidth) return gutter;
  return math.max(gutter, (width - maxWidth) / 2);
}

/// Symmetric page padding for a centered content column.
EdgeInsets solContentPadding(
  BuildContext context, {
  double maxWidth = kContentMaxWidth,
  double top = 0,
  double bottom = 0,
}) {
  final gutter = solContentGutter(context, maxWidth: maxWidth);
  return EdgeInsets.fromLTRB(gutter, top, gutter, bottom);
}

/// Raw bottom-chrome geometry, for the shell that draws the chrome.
///
/// [dockVisible] adds the now-playing capsule's height; the compact layout
/// also stacks the tab capsule under it, while the wide layout keeps
/// navigation in the rail. Pages never call this: they read the shell's
/// answer through [solBottomChromeInset] and [solFloatingBarOffset].
({double inset, double barOffset}) solChromeGeometry(
  BuildContext context, {
  required bool dockVisible,
}) {
  final safeBottom = solDeviceBottomInset(context);
  final wide = isWideScreen(context);
  final dockHeight = wide ? kNowPlayingDockWideHeight : kNowPlayingDockHeight;
  final dock = dockVisible ? dockHeight + SolSpace.sm : 0.0;
  final nav = wide ? 0.0 : kBottomNavHeight + SolSpace.md;
  return (
    inset: dock + nav + SolSpace.xl + safeBottom,
    barOffset: dock + nav + SolSpace.sm + safeBottom,
  );
}

/// Bottom clearance a page needs to keep its last row tappable under the
/// shell's floating chrome.
///
/// The chrome floats *over* the page,
/// so each page reserves the space at the end of its scroll. The shell
/// publishes the measurement through [SolChromeInset] once, so a page cannot
/// forget the dock, the tab capsule or the home indicator — every page reads
/// the same number, and pages pushed above the shell (the player) are
/// unaffected.
///
/// Outside the shell — a page pumped on its own — nothing floats over it, so
/// only the device's own inset and the page's bottom runway are reserved.
double solBottomChromeInset(BuildContext context) {
  final published = SolChromeInset.maybeOf(context);
  if (published != null) return published.inset;
  return solDeviceBottomInset(context) + SolSpace.xl;
}

/// The device's own bottom safe-area inset, read from the view rather than
/// from an ancestor that may have spent it.
///
/// Pages under the shell zero their own bottom padding so their last row does
/// not reserve the home indicator twice (see `PageListView`). A sheet opens
/// over that page and still has to clear the indicator, so it asks the view
/// itself instead of trusting the `MediaQuery` it inherits.
double solDeviceBottomInset(BuildContext context) {
  final view = View.maybeOf(context);
  if (view == null) return MediaQuery.viewPaddingOf(context).bottom;
  return MediaQueryData.fromView(view).viewPadding.bottom;
}

/// Height of the floating now-playing capsule's content box on compact layouts.
const double kNowPlayingDockHeight = 56.0;

/// Height of the floating now-playing capsule's content box on wide / desktop
/// layouts, giving the centerpiece artwork, copy and progress bar breathing
/// room.
const double kNowPlayingDockWideHeight = 68.0;

/// Height of the floating tab capsule's content box.
const double kBottomNavHeight = 56.0;

/// Gutter between the floating chrome and the window edges.
const double kChromeGutter = SolSpace.md;

/// Where one of the page's own floating bars sits, measured from the page's
/// bottom edge: above the now-playing capsule when it is up, and above the
/// tab capsule on the compact layout. A page that adds a bar of its own
/// stacks it here rather than at a guessed offset, so it never covers the
/// chrome the shell already floats.
double solFloatingBarOffset(BuildContext context) {
  final published = SolChromeInset.maybeOf(context);
  if (published != null) return published.barOffset;
  return MediaQuery.viewPaddingOf(context).bottom + SolSpace.sm;
}

/// Bottom clearance a modal sheet reserves so its last row clears the shell's
/// floating chrome.
///
/// A sheet is pushed by a tab's navigator, which sits *under* the now-playing
/// dock and the tab capsule: the sheet's own surface runs to the window's
/// bottom edge, and the dock floats over it. Without this the last row of a
/// sheet — a playlist, a list of versions — is exactly what the dock hides.
///
/// [includeSafeArea] is false for a sheet whose content is already inside a
/// [SafeArea]: [SolChromeInset.inset] carries the home indicator, and adding
/// it twice would leave a blank gap below the last row. A sheet opened above
/// the shell (the player page) has no [SolChromeInset] ancestor, so only the
/// device inset is reserved and there is no chrome to clear.
double solSheetBottomInset(
  BuildContext context, {
  bool includeSafeArea = true,
}) {
  final published = SolChromeInset.maybeOf(context);
  final safeBottom = solDeviceBottomInset(context);
  if (published == null) return includeSafeArea ? safeBottom : 0.0;
  return includeSafeArea
      ? published.inset
      : math.max(0.0, published.inset - safeBottom);
}

/// The shell's bottom chrome, published to every page under it.
///
/// Two measurements, both from the shell so they cannot drift apart:
/// [inset] is the clearance a page's scroll content reserves at its end, and
/// [barOffset] is where a page's own floating bar sits above the chrome.
class SolChromeInset extends InheritedWidget {
  /// Space the last scrolling row keeps clear of the floating chrome.
  final double inset;

  /// Distance from the page's bottom edge to a page-level floating bar.
  final double barOffset;

  const SolChromeInset({
    super.key,
    required this.inset,
    required this.barOffset,
    required super.child,
  });

  static SolChromeInset? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<SolChromeInset>();

  @override
  bool updateShouldNotify(SolChromeInset oldWidget) =>
      inset != oldWidget.inset || barOffset != oldWidget.barOffset;
}
