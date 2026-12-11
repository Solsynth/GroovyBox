import 'package:auto_route/auto_route.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:groovy_box/core/glass.dart';
import 'package:groovy_box/core/router.gr.dart';
import 'package:groovy_box/core/responsive.dart';
import 'package:groovy_box/core/theme.dart';
import 'package:groovy_box/player/player.dart';
import 'package:groovy_box/library_sync/providers.dart';
import 'package:groovy_box/shell/tab_destinations.dart';
import 'package:groovy_box/shell/window_frame.dart';
import 'package:groovy_box/solarpass/providers.dart';
import 'package:groovy_box/widgets/brand_mark.dart';
import 'package:groovy_box/widgets/now_playing_dock.dart';

/// Shell that hosts the root tabs: explore, search, the collection, the play
/// history, and settings.
///
/// Tab state lives in `AutoTabsRouter`, never in local widget state: the wide
/// rail and the compact bottom bar both drive the same router, and each tab
/// keeps its own navigation stack.
///
/// Compact layout: navigation and the now-playing dock *float* over the page
/// as glass capsules. The page scrolls underneath, which is what gives the
/// glass something to refract; pages reserve clearance themselves via
/// `solBottomChromeInset`.
///
/// Wide layout: the rail is a solid column beside the page, exactly like
/// Solian's — no second navigation surface and no divider.
@RoutePage()
class ShellScreen extends StatelessWidget {
  const ShellScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Consumer(
      builder: (context, ref, _) {
        // The transport is created with the shell, not with the dock, so audio
        // starts the moment the window does and keeps running when the dock is
        // rebuilt.
        ref.read(playbackProvider);
        ref.read(solarpassScrobblerProvider);
        // Library sync travels between devices without being asked — carrying
        // play history, library metadata, and Solink favourites together.
        ref.read(librarySyncAutoProvider);

        return AutoTabsRouter(
          // Each tab is an `AutoRouter` with its own stack, so pushing an
          // album or playlist inside a tab keeps the shell — and the
          // now-playing capsule that floats in it — on screen.
          routes: const [
            ExploreTab(),
            SearchTab(),
            LibraryTab(),
            ProfileTab(),
            SettingsTab(),
          ],
          duration: const Duration(milliseconds: 320),
          builder: (context, child) => _ShellFrame(child: child),
        );
      },
    );
  }
}

class _ShellFrame extends ConsumerStatefulWidget {
  final Widget child;

  const _ShellFrame({required this.child});

  @override
  ConsumerState<_ShellFrame> createState() => _ShellFrameState();
}

class _ShellFrameState extends ConsumerState<_ShellFrame> {
  @override
  Widget build(BuildContext context) {
    final tabs = AutoTabsRouter.of(context);
    final isDesktop = DesktopWindowFrame.isPlatformDesktop;
    // One measurement for every page under the shell: the dock and the tab
    // capsule float over them, so each page only has to reserve this at the
    // end of its scroll. Watched here rather than per page — the number
    // changes when a song starts or ends, and no page should have to know
    // that the dock exists to get its last row back above it.
    final hasSong = ref.watch(
      playbackProvider.select((state) => state.current != null),
    );
    final chrome = solChromeGeometry(context, dockVisible: hasSong);
    final page = SolChromeInset(
      inset: chrome.inset,
      barOffset: chrome.barOffset,
      child: Stack(
        children: [
          widget.child,
          // Mounted for keeps: the dock folds itself away when nothing
          // is playing, so the frame never swaps it out from under that
          // animation.
          const Positioned(
            bottom: SolSpace.sm,
            left: SolSpace.sm,
            right: SolSpace.sm,
            child: NowPlayingDock(),
          ),
        ],
      ),
    );

    // The compact layout's dock and tab capsule live in one bottom column
    // rather than in `page`, so its page gets the same published measurement
    // without the wide layout's floating stack.
    final compactPage = SolChromeInset(
      inset: chrome.inset,
      barOffset: chrome.barOffset,
      child: widget.child,
    );

    if (isWideScreen(context)) {
      final colorScheme = Theme.of(context).colorScheme;
      return Scaffold(
        // The strip above [SafeArea] — an iPad's status bar, a tablet's
        // camera cutout — is the rail's own card, not the page's paper: it
        // sits above the navigation column, and the desktop title band is
        // the same tone. Painted by the Scaffold so the inset is filled
        // edge to edge, 88px of rail included.
        backgroundColor: colorScheme.surfaceContainer,
        body: SafeArea(
          // Desktop windows have no notch and already sit inside the title
          // bar.
          top: !isDesktop,
          bottom: false,
          child: Row(
            children: [
              _WideRail(
                selectedIndex: tabs.activeIndex,
                onSelected: tabs.setActiveIndex,
              ),
              Expanded(
                child: ColoredBox(
                  color: colorScheme.surfaceContainer,
                  child: ClipRRect(
                    borderRadius: const BorderRadius.all(Radius.circular(12)),
                    child: ColoredBox(color: colorScheme.surface, child: page),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Scaffold(
      body: SafeArea(
        // Let pages paint edge-to-edge behind the status bar (for full-bleed
        // ambient headers like the artist backdrop); [PageScrollView] and
        // [PageListView] reserve the top inset for their scrolling content.
        top: false,
        bottom: false,
        child: Stack(
          children: [
            Positioned.fill(child: compactPage),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              // The dock and the tab capsule float over the same page plane,
              // so they share one backdrop capture instead of paying for a
              // full-screen readback each.
              child: BackdropGroup(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const NowPlayingDock(),
                    _PillBottomNav(
                      selectedIndex: _bottomIndexFor(tabs.activeIndex),
                      onSelected: (index) {
                        final destination = bottomBarDestinations[index];
                        tabs.setActiveIndex(destination.routeIndex);
                      },
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// The bottom bar carries a subset of destinations, so the router's active
  /// index has to be mapped onto the bar's own index.
  int _bottomIndexFor(int routeIndex) {
    final index = bottomBarDestinations.indexWhere(
      (destination) => destination.routeIndex == routeIndex,
    );
    return index < 0 ? 0 : index;
  }
}

/// The wide layout's navigation column.
///
/// Modelled on Solian's rail: a quiet column of the same paper as the page,
/// separated from the content by tone rather than by a border or a shadow. It
/// has no glass — a persistent, always-visible navigation surface is exactly
/// where a sampled material is wasted work, and the page behind it is a flat
/// fill anyway.
///
/// It shows icons with small labels and stays that width: expansion was a
/// second control duplicated across every page header, and the labels it
/// revealed never earned the jump.
class _WideRail extends StatelessWidget {
  final int selectedIndex;
  final ValueChanged<int> onSelected;

  const _WideRail({required this.selectedIndex, required this.onSelected});

  static const double width = 88;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final destinations = allTabDestinations;
    final railIndex = destinations.indexWhere(
      (destination) => destination.routeIndex == selectedIndex,
    );

    return Container(
      width: width,
      // Flush to the page: the same paper, one step deeper, and no divider.
      decoration: BoxDecoration(color: colorScheme.surfaceContainer),
      child: Column(
        children: [
          const SizedBox(height: 56, child: Center(child: _RailWordmark())),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.symmetric(horizontal: SolSpace.sm),
              children: [
                for (var i = 0; i < destinations.length; i++) ...[
                  _RailDestination(
                    destination: destinations[i],
                    selected: i == (railIndex < 0 ? 0 : railIndex),
                    onTap: () => onSelected(destinations[i].routeIndex),
                  ),
                  const SizedBox(height: SolSpace.xs),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The app's mark at the top of the rail: the icon itself, at the size a
/// column can carry. It is the only place the brand is drawn in the shell, so
/// the icon — not a glyph from an icon font — has to be what says it.
class _RailWordmark extends StatelessWidget {
  const _RailWordmark();

  @override
  Widget build(BuildContext context) {
    return const BrandMark(size: 28);
  }
}

/// One destination in the rail. Selection is a tonal pill behind the row, so
/// the rail needs no indicator bar and no divider to say where you are.
class _RailDestination extends StatelessWidget {
  final TabDestination destination;
  final bool selected;
  final VoidCallback onTap;

  const _RailDestination({
    required this.destination,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Tooltip(
      message: destination.label,
      waitDuration: const Duration(milliseconds: 500),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(SolRadius.md),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOutCubic,
            height: 48,
            decoration: BoxDecoration(
              color: selected
                  ? colorScheme.secondaryContainer.withValues(alpha: 0.72)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(SolRadius.md),
            ),
            child: Icon(
              selected ? destination.selectedIcon : destination.icon,
              size: 22,
              fill: selected ? 1 : 0,
              color: selected
                  ? colorScheme.onSecondaryContainer
                  : colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      ),
    );
  }
}

/// Floating capsule bar for the compact layout.
///
/// Each side is inset from the viewport, and the home-indicator inset is spent
/// below the capsule instead of inside it, so the bar floats clear of the
/// system chrome and the page keeps scrolling underneath the glass.
///
/// It holds the tabs and nothing else. Settings is reached from the Browse
/// header's gear, which is also where the wide layout offers it in the rail —
/// a second gear a few pixels lower was the same button twice.
class _PillBottomNav extends StatelessWidget {
  final int selectedIndex;
  final ValueChanged<int> onSelected;

  const _PillBottomNav({required this.selectedIndex, required this.onSelected});

  @override
  Widget build(BuildContext context) {
    final safeBottom = MediaQuery.viewPaddingOf(context).bottom;

    return Padding(
      padding: EdgeInsets.fromLTRB(
        kChromeGutter,
        SolSpace.sm,
        kChromeGutter,
        kChromeGutter + safeBottom,
      ),
      child: PillSurface(
        radius: SolRadius.pillRadius,
        contentPadding: const EdgeInsets.symmetric(horizontal: SolSpace.sm),
        child: SizedBox(
          height: kBottomNavHeight,
          child: Row(
            children: [
              for (var i = 0; i < bottomBarDestinations.length; i++)
                Expanded(
                  child: _NavCapsuleButton(
                    destination: bottomBarDestinations[i],
                    selected: selectedIndex == i,
                    onTap: () => onSelected(i),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One tab in the floating bar: the selected tab paints a full-height stadium
/// that fills almost the whole slot, so the selection reads as a pill of its
/// own rather than a small dot behind the icon.
class _NavCapsuleButton extends StatelessWidget {
  final TabDestination destination;
  final bool selected;
  final VoidCallback onTap;

  const _NavCapsuleButton({
    required this.destination,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      selected: selected,
      label: destination.label,
      child: Tooltip(
        message: destination.label,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 3),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOutCubic,
            decoration: BoxDecoration(
              color: selected
                  ? colorScheme.secondaryContainer
                  : Colors.transparent,
              borderRadius: SolRadius.pillRadius,
            ),
            child: Material(
              type: MaterialType.transparency,
              child: InkWell(
                borderRadius: SolRadius.pillRadius,
                onTap: onTap,
                child: Center(
                  child: Icon(
                    selected ? destination.selectedIcon : destination.icon,
                    size: 22,
                    fill: selected ? 1 : 0,
                    color: selected
                        ? colorScheme.onSecondaryContainer
                        : colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
