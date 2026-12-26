import 'dart:async';

import 'package:auto_route/auto_route.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:groovy_box/core/app.dart';
import 'package:groovy_box/core/pill_surface.dart';
import 'package:groovy_box/core/responsive.dart';
import 'package:groovy_box/core/router.gr.dart';
import 'package:groovy_box/core/theme.dart';
import 'package:groovy_box/desktop/lyrics/settings.dart';
import 'package:groovy_box/desktop/lyrics/window.dart';
import 'package:groovy_box/library/models.dart';
import 'package:groovy_box/player/player.dart';
import 'package:groovy_box/shell/dock_morph.dart';
import 'package:groovy_box/shell/window_frame.dart';
import 'package:groovy_box/widgets/artwork.dart';
import 'package:groovy_box/widgets/format.dart';
import 'package:groovy_box/widgets/lyrics_view.dart';
import 'package:groovy_box/widgets/queue_panel.dart';
import 'package:groovy_box/widgets/transport.dart';
import 'package:groovy_box/widgets/volume_button.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

/// The persistent transport strip under every tab.
///
/// It floats over the page as a capsule rather than occupying a band, so the content keeps
/// scrolling underneath.
///
/// The whole capsule is one target. It is the collapsed player, so tapping
/// anywhere that is not a control grows it into the full player page
/// ([DockMorphOrigin]) instead of pushing a page over it. The transport buttons
/// and the wide layout's scrubber win their own gestures, so playing and
/// seeking still work without leaving the page.
///
/// The lyrics button lifts the capsule into a lyric sheet: the transport row
/// stays put and the timed lines rise above it, following the song the way the
/// player page's lyrics do. It is a second tap to go back, not a route, so a
/// glance at the next line never costs the page underneath.
///
/// The queue button does the same for what is coming up: the sheet lists the
/// queue and a row seeks to it, all without leaving the page. Only one of the
/// two sheets is open at a time — they occupy the same space above the
/// transport, and stacking them would push the tab capsule off a short window.
///
/// Nothing of it appears or vanishes between frames. The capsule rises from
/// behind the tab pill when a song starts and folds back when the last one
/// ends, and each sheet unrolls out of the transport row and retracts into it
/// on the same curve — both driven by their own controller, so a closing
/// panel has time to fade rather than disappearing a beat before the capsule
/// around it collapses.
class NowPlayingDock extends ConsumerStatefulWidget {
  const NowPlayingDock({super.key});

  @override
  ConsumerState<NowPlayingDock> createState() => _NowPlayingDockState();
}

class _NowPlayingDockState extends ConsumerState<NowPlayingDock>
    with TickerProviderStateMixin {
  /// The capsule's own box, measured at tap time so the player can start the
  /// morph from exactly where the capsule was.
  final _capsuleKey = GlobalKey();

  /// Which sheet, if any, is asked to be lifted above the transport row. One
  /// at a time: both take the same space, and two of them would push the tab
  /// capsule off the bottom of a short phone.
  _DockSheet _openSheet = _DockSheet.none;

  /// The sheet whose panel is still on screen.
  ///
  /// [_openSheet] flips the moment its button is tapped; this one only
  /// follows once the fall has finished, so a closing panel stays mounted to
  /// fade out of instead of vanishing a beat before the capsule collapses.
  _DockSheet _shownSheet = _DockSheet.none;

  /// The song the capsule is dressed in, held while the dock folds away.
  ///
  /// Playback reports no current song the instant the last one ends; the
  /// artwork should fade with the capsule rather than be deleted from it.
  LibrarySong? _shownSong;

  /// The capsule's own rise and fall, kept off the sheets' timeline: a song
  /// can end while a sheet is open, and the two motions must not fight.
  late final AnimationController _dock = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 320),
    reverseDuration: const Duration(milliseconds: 260),
  );

  /// Every sheet's rise and fall. The slot's height and the panel's opacity
  /// both read its curve, so a panel unrolls out of the transport row on the
  /// way in and retracts into it on the way out.
  late final AnimationController _sheet = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 320),
    reverseDuration: const Duration(milliseconds: 260),
  );

  late final Animation<double> _dockCurve = CurvedAnimation(
    parent: _dock,
    curve: Curves.easeOutCubic,
  );

  late final Animation<double> _sheetCurve = CurvedAnimation(
    parent: _sheet,
    curve: Curves.easeOutCubic,
  );

  /// Set while a narrow window has asked the open panel to leave, so the
  /// request is scheduled once rather than by every rebuild of the fall.
  bool _closingForWidth = false;

  /// Horizontal drag offset on the narrow dock for swipe-to-skip feedback.
  double _swipeOffset = 0;

  static const _swipeTriggerDistance = 42.0;
  static const _swipeTriggerVelocity = 260.0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // The sheet controls live only where there is room for the panel. A
    // window that shrinks under an open sheet would otherwise leave it lifted
    // with nothing to fold it back, so the shrink closes it. Closing is a
    // setState, which cannot run mid-build; it waits for the frame.
    if (isWideScreen(context) || _openSheet == _DockSheet.none) {
      _closingForWidth = false;
      return;
    }
    if (_closingForWidth) return;
    _closingForWidth = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _closingForWidth = false;
      final sheet = _openSheet;
      if (sheet != _DockSheet.none) _toggleSheet(sheet);
    });
  }

  @override
  void initState() {
    super.initState();
    DockMorphOrigin.register(_capsuleKey);
    _shownSong = ref.read(playbackProvider).current;
    if (_shownSong != null) _dock.forward();
  }

  @override
  void dispose() {
    DockMorphOrigin.unregister(_capsuleKey);
    _dock.dispose();
    _sheet.dispose();
    super.dispose();
  }

  bool get _lyricsOpen => _openSheet == _DockSheet.lyrics;
  bool get _queueOpen => _openSheet == _DockSheet.queue;

  /// Folds the capsule away, unless a song arriving during the fold turns it
  /// back into a rise.
  Future<void> _foldDock() async {
    await _dock.reverse();
    if (!mounted || _dock.value > 0) return;
    setState(() => _shownSong = null);
  }

  Future<void> _toggleSheet(_DockSheet sheet) async {
    if (_openSheet != sheet) {
      setState(() {
        _openSheet = sheet;
        _shownSheet = sheet;
      });
      await _sheet.forward();
      return;
    }
    setState(() => _openSheet = _DockSheet.none);
    await _sheet.reverse();
    // A tap during the fall reopened a panel; only the sheet that actually
    // finished leaving stops being shown.
    if (!mounted || _sheet.value > 0) return;
    setState(() => _shownSheet = _DockSheet.none);
  }

  /// The floating lyrics open where the user parked them in settings.
  void _toggleDesktopLyrics() {
    unawaited(
      toggleDesktopLyrics(
        alignment: ref.read(desktopLyricsPlacementProvider).alignment,
      ),
    );
  }

  /// Height the lyric sheet asks for, capped to a share of the window so the
  /// transport row and the tab capsule still fit on a short window.
  double _sheetHeight() {
    return 300.0.clamp(0.0, MediaQuery.sizeOf(context).height * 0.34);
  }

  /// The queue needs more room than the words: it is a list, and three rows
  /// are the fewest that show a song, the one playing, and what follows.
  double _queueSheetHeight() {
    return 380.0.clamp(0.0, MediaQuery.sizeOf(context).height * 0.46);
  }

  /// The slot a sheet grows out of and retracts into: nothing when no sheet
  /// is shown, the open panel's height plus its trailing gap otherwise.
  ///
  /// Height and opacity ride the same curve, so closing is the opening
  /// reversed — the panel folds back into the transport row as it fades —
  /// rather than a size shrinking around content already gone. The gap is
  /// part of the slot, so tone and space (never a rule) still separate the
  /// panel from the transport at every point of the motion.
  Widget _sheetSlot() {
    final height = switch (_shownSheet) {
      _DockSheet.lyrics => _sheetHeight(),
      _DockSheet.queue => _queueSheetHeight(),
      _DockSheet.none => 0.0,
    };
    final gap = switch (_shownSheet) {
      _DockSheet.lyrics => SolSpace.md,
      _DockSheet.queue => SolSpace.xs,
      _DockSheet.none => 0.0,
    };
    return SizeTransition(
      sizeFactor: _sheetCurve,
      alignment: AlignmentDirectional.topStart,
      child: SizedBox(
        height: height + gap,
        child: Padding(
          padding: EdgeInsets.only(bottom: gap),
          child: FadeTransition(
            opacity: _sheetCurve,
            child: switch (_shownSheet) {
              // Each sheet owns its taps: a lyric line seeks, a queue row
              // plays, and a tap on the space beside them must not morph
              // the dock.
              _DockSheet.lyrics => GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {},
                child: SongLyricsPane(
                  height: _sheetHeight(),
                  padding: const EdgeInsets.symmetric(horizontal: SolSpace.lg),
                ),
              ),
              _DockSheet.queue => GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {},
                child: SizedBox(
                  height: _queueSheetHeight(),
                  // The capsule's own padding is the capsule's; a panel that
                  // took the same edges put every row against the surface. Its
                  // list keeps no inset of its own, so this is the panel's.
                  child: const Padding(
                    padding: EdgeInsets.symmetric(horizontal: SolSpace.md),
                    child: QueuePanel(),
                  ),
                ),
              ),
              _DockSheet.none => const SizedBox.shrink(),
            },
          ),
        ),
      ),
    );
  }

  void _openPlayer() {
    DockMorphOrigin.arm(_capsuleKey);
    context.router.push(const PlayerRoute());
  }

  void _onNarrowDragUpdate(DragUpdateDetails details) {
    setState(() {
      _swipeOffset = (_swipeOffset + details.delta.dx * 0.45).clamp(-36.0, 36.0);
    });
  }

  void _onNarrowDragEnd(DragEndDetails details) {
    final velocity = details.primaryVelocity ?? 0;
    final offset = _swipeOffset;
    setState(() => _swipeOffset = 0);

    final controller = ref.read(playbackProvider.notifier);
    if (velocity < -_swipeTriggerVelocity || offset <= -_swipeTriggerDistance) {
      unawaited(controller.next());
    } else if (velocity > _swipeTriggerVelocity ||
        offset >= _swipeTriggerDistance) {
      unawaited(controller.previous());
    }
  }

  void _onNarrowDragCancel() {
    if (_swipeOffset != 0) setState(() => _swipeOffset = 0);
  }

  @override
  Widget build(BuildContext context) {
    // The dock's own chrome changes with the track, the transport state and
    // the queue — never with the position tick. The progress bar and the
    // narrow position label watch that tick themselves, so a second of
    // playback does not rebuild the capsule, its artwork or its controls.
    final infinite = ref.watch(infinitePlaybackEnabledProvider);
    final playback = ref.watch(
      playbackProvider.select(
        (state) => (
          current: state.current,
          playing: state.playing,
          preparing: state.preparing,
          duration: state.duration,
          queueLength: state.queue.length,
          shuffle: state.shuffle,
          repeatMode: state.repeatMode,
          advances: canAdvance(state, infinite: infinite),
          isRadio: state.queueRow?.isRadio ?? false,
        ),
      ),
    );
    // The capsule holds the last song while it folds away, the way a sheet
    // holds its panel — so which song is on show is settled here and the
    // fold itself by the controller.
    final song = playback.current ?? _shownSong;
    ref.listen(playbackProvider.select((state) => state.current), (_, next) {
      if (next == null) {
        _foldDock();
      } else {
        setState(() => _shownSong = next);
        _dock.forward();
      }
    });

    final controller = ref.read(playbackProvider.notifier);
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final wide = isWideScreen(context);
    final duration = playback.duration != Duration.zero
        ? playback.duration
        : song?.duration ?? Duration.zero;
    final repeatActive = playback.repeatMode != PlaybackRepeatMode.off;

    Widget buildWideRow(LibrarySong currentSong) {
      return Row(
        children: [
          // Leading transport cluster: shuffle, previous, play/pause, next,
          // repeat. Every control owns its own taps so none fall through to
          // the capsule's morph.
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {},
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  tooltip: 'playerShuffle'.tr(),
                  visualDensity: VisualDensity.compact,
                  iconSize: 18,
                  isSelected: playback.shuffle,
                  color: playback.shuffle
                      ? colorScheme.primary
                      : colorScheme.onSurfaceVariant,
                  onPressed: playback.isRadio
                      ? null
                      : () => controller.setShuffle(!playback.shuffle),
                  icon: const Icon(Symbols.shuffle_rounded),
                ),
                IconButton(
                  tooltip: 'playerPrevious'.tr(),
                  visualDensity: VisualDensity.compact,
                  iconSize: 22,
                  onPressed: controller.previous,
                  icon: const Icon(Symbols.skip_previous_rounded),
                ),
                const SizedBox(width: SolSpace.xxs),
                IconButton.filled(
                  tooltip: playback.playing
                      ? 'playerPause'.tr()
                      : 'playerPlay'.tr(),
                  visualDensity: VisualDensity.compact,
                  iconSize: 22,
                  padding: const EdgeInsets.all(8),
                  constraints: const BoxConstraints.tightFor(
                    width: 40,
                    height: 40,
                  ),
                  onPressed: controller.togglePlayPause,
                  icon: PlayPauseIcon(
                    playing: playback.playing,
                    loading: playback.preparing,
                    size: 22,
                  ),
                ),
                const SizedBox(width: SolSpace.xxs),
                IconButton(
                  tooltip: 'playerNext'.tr(),
                  visualDensity: VisualDensity.compact,
                  iconSize: 22,
                  onPressed: playback.advances ? controller.next : null,
                  icon: const Icon(Symbols.skip_next_rounded),
                ),
                IconButton(
                  tooltip: playback.repeatMode == PlaybackRepeatMode.single
                      ? 'playerRepeatSong'.tr()
                      : 'playerRepeat'.tr(),
                  visualDensity: VisualDensity.compact,
                  iconSize: 18,
                  isSelected: repeatActive,
                  color: repeatActive
                      ? colorScheme.primary
                      : colorScheme.onSurfaceVariant,
                  onPressed: playback.isRadio
                      ? null
                      : controller.cycleRepeatMode,
                  icon: Icon(
                    playback.repeatMode == PlaybackRepeatMode.single
                        ? Symbols.repeat_one_rounded
                        : Symbols.repeat_rounded,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: SolSpace.md),
          // Centerpiece: rounded-square artwork, track info, overflow menu,
          // and a sleek interactive progress bar directly underneath.
          Expanded(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 460),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        // The flight's take-off end: the same tag as the
                        // player page's cover, so opening the player flies
                        // the artwork up from here.
                        Hero(
                          tag:
                              'player-artwork-${currentSong.sourceId}-${currentSong.playing.id}',
                          child: LibraryArtwork(
                            sourceId: currentSong.sourceId,
                            artId: currentSong.playing.artId,
                            size: 42,
                            radius: SolRadius.xs,
                          ),
                        ),
                        const SizedBox(width: SolSpace.md),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisAlignment: MainAxisAlignment.center,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                currentSong.playing.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  fontWeight: FontWeight.w700,
                                  height: 1.2,
                                ),
                              ),
                              _DockSubtitle(
                                sheet: _shownSheet,
                                song: currentSong,
                                wide: true,
                                duration: duration,
                                queueLength: playback.queueLength,
                                shuffle: playback.shuffle,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: colorScheme.onSurfaceVariant,
                                  height: 1.2,
                                ),
                              ),
                            ],
                          ),
                        ),
                        GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () {},
                          child: _DockOverflowMenu(
                            song: currentSong,
                            onToggleDesktopLyrics: _toggleDesktopLyrics,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 5),
                    _DockProgressBar(
                      key: const Key('dock-progress-bar'),
                      duration: duration,
                      isRadio: playback.isRadio,
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(width: SolSpace.md),
          // Trailing utilities: lyrics, queue, volume.
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {},
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  tooltip: _lyricsOpen
                      ? 'playerLyricsHide'.tr()
                      : 'playerLyricsShow'.tr(),
                  visualDensity: VisualDensity.compact,
                  iconSize: 20,
                  isSelected: _lyricsOpen,
                  color: _lyricsOpen ? colorScheme.primary : null,
                  onPressed: () => _toggleSheet(_DockSheet.lyrics),
                  icon: const Icon(Symbols.lyrics_rounded),
                ),
                IconButton(
                  tooltip: _queueOpen
                      ? 'playerQueueHide'.tr()
                      : 'playerQueueShow'.tr(),
                  visualDensity: VisualDensity.compact,
                  iconSize: 20,
                  isSelected: _queueOpen,
                  color: _queueOpen ? colorScheme.primary : null,
                  onPressed: () => _toggleSheet(_DockSheet.queue),
                  icon: const Icon(Symbols.queue_music_rounded),
                ),
                const VolumeButton(compact: true),
              ],
            ),
          ),
        ],
      );
    }

    Widget buildNarrowRow(LibrarySong currentSong) {
      return Row(
        children: [
          Hero(
            tag:
                'player-artwork-${currentSong.sourceId}-${currentSong.playing.id}',
            child: LibraryArtwork(
              sourceId: currentSong.sourceId,
              artId: currentSong.playing.artId,
              size: 44,
              radius: SolRadius.pill,
            ),
          ),
          const SizedBox(width: SolSpace.md),
          Expanded(
            child: Transform.translate(
              offset: Offset(_swipeOffset, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    currentSong.playing.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  _DockSubtitle(
                    sheet: _shownSheet,
                    song: currentSong,
                    wide: false,
                    duration: duration,
                    queueLength: playback.queueLength,
                    shuffle: playback.shuffle,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {},
            child: IconButton.filled(
              tooltip: playback.playing ? 'playerPause'.tr() : 'playerPlay'.tr(),
              onPressed: controller.togglePlayPause,
              icon: PlayPauseIcon(
                playing: playback.playing,
                loading: playback.preparing,
              ),
            ),
          ),
        ],
      );
    }

    final dockBody = Padding(
      padding: const EdgeInsets.symmetric(horizontal: kChromeGutter),
      child: MouseRegion(
        cursor: song == null ? MouseCursor.defer : SystemMouseCursors.click,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: song == null ? null : _openPlayer,
          // Narrow dock trades skip buttons for left/right swipe gestures.
          onHorizontalDragUpdate: !wide && song != null
              ? _onNarrowDragUpdate
              : null,
          onHorizontalDragEnd: !wide && song != null ? _onNarrowDragEnd : null,
          onHorizontalDragCancel: !wide && song != null
              ? _onNarrowDragCancel
              : null,
          // The capsule rises from behind the tab pill when a song starts
          // and folds back into it when the last one ends.
          child: AnimatedBuilder(
            animation: _dockCurve,
            builder: (context, capsule) => ClipRect(
              // Unclipped, so the surface keeps its shadow at rest; whatever
              // hangs below while it moves paints behind the tab pill,
              // which is where it came from.
              clipBehavior: Clip.none,
              child: Align(
                alignment: AlignmentDirectional.topStart,
                heightFactor: _dockCurve.value,
                child: capsule,
              ),
            ),
            child: song == null
                ? const SizedBox.shrink()
                : FadeTransition(
                    opacity: _dockCurve,
                    child: AnimatedBuilder(
                      animation: _sheetCurve,
                      builder: (context, capsule) => PillSurface(
                        key: _capsuleKey,
                        // A capsule while no sheet has given it height, a
                        // card once one has, where a pill's ends would eat
                        // the first and last row. Lerp on the sheet's own
                        // curve so the ends change shape with the panel
                        // rather than popping under it.
                        radius: BorderRadius.circular(
                          SolRadius.pill +
                              (SolRadius.xxl - SolRadius.pill) *
                                  _sheetCurve.value,
                        ),
                        // The capsule's own edge is the progress ring while
                        // the track is still opening or buffering: the dock
                        // has no room for a second indicator, and a lap of the
                        // pill reads as "on the way" without moving anything.
                        loading: playback.preparing,
                        contentPadding: wide
                            ? const EdgeInsets.symmetric(
                                horizontal: SolSpace.md,
                              )
                            : const EdgeInsets.fromLTRB(
                                SolSpace.sm,
                                0,
                                SolSpace.md,
                                0,
                              ),
                        child: capsule!,
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _sheetSlot(),
                          SizedBox(
                            height: wide
                                ? kNowPlayingDockWideHeight
                                : kNowPlayingDockHeight,
                            child: wide
                                ? buildWideRow(song)
                                : buildNarrowRow(song),
                          ),
                        ],
                      ),
                    ),
                  ),
          ),
        ),
      ),
    );

    if (!wide) return dockBody;
    return Align(
      alignment: Alignment.center,
      heightFactor: 1,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 960),
        child: dockBody,
      ),
    );
  }
}

/// The dock's second line: what the sheet is showing, or the library and
/// position of the current track.
///
/// Watches the position tick only when the narrow layout actually prints it,
/// so the wide layout's subtitle does not rebuild once a second.
class _DockSubtitle extends ConsumerWidget {
  final _DockSheet sheet;
  final LibrarySong song;
  final bool wide;
  final Duration duration;
  final int queueLength;
  final bool shuffle;
  final TextStyle? style;

  const _DockSubtitle({
    required this.sheet,
    required this.song,
    required this.wide,
    required this.duration,
    required this.queueLength,
    required this.shuffle,
    required this.style,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final position = !wide && sheet == _DockSheet.none
        ? ref.watch(playbackProvider.select((state) => state.position))
        : null;
    final text = switch (sheet) {
      _DockSheet.lyrics => 'lyricsTitle'.tr(),
      _DockSheet.queue => queueSummary(queueLength, shuffle),
      // A narrow window has no scrubber, so the position keeps its place here.
      _DockSheet.none => [
        if (wide) ...[
          song.playing.subtitle,
          if (song.playing.album != null) song.playing.album!,
        ] else ...[
          ?playingSourceLabel(ref, song),
          'formatPositionOfDuration'.tr(
            args: [
              formatDuration(position ?? Duration.zero),
              formatDuration(duration),
            ],
          ),
        ],
      ].join(' — '),
    };
    return Text(
      text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: style,
    );
  }
}

/// Sleek interactive progress bar tucked directly under the wide dock's
/// center track info, so seeking stays one click away without claiming its
/// own horizontal column.
///
/// Its own consumer so the position tick repaints only this thin bar rather
/// than the whole capsule.
class _DockProgressBar extends ConsumerStatefulWidget {
  final Duration duration;
  final bool isRadio;

  const _DockProgressBar({
    super.key,
    required this.duration,
    required this.isRadio,
  });

  @override
  ConsumerState<_DockProgressBar> createState() => _DockProgressBarState();
}

class _DockProgressBarState extends ConsumerState<_DockProgressBar> {
  bool _hovered = false;
  double? _dragFraction;

  double _fractionFor(double dx, double width) {
    if (width <= 0) return 0;
    return (dx / width).clamp(0.0, 1.0);
  }

  void _commitSeek(double fraction) {
    final maxMs = widget.duration.inMilliseconds;
    if (maxMs <= 0) return;
    ref
        .read(playbackProvider.notifier)
        .seek(Duration(milliseconds: (fraction * maxMs).round()));
  }

  @override
  Widget build(BuildContext context) {
    final position = ref.watch(
      playbackProvider.select((state) => state.position),
    );
    final colorScheme = Theme.of(context).colorScheme;
    final maxMs = widget.duration.inMilliseconds;
    final liveFraction = maxMs <= 0
        ? 0.0
        : (position.inMilliseconds / maxMs).clamp(0.0, 1.0);
    final fraction = widget.isRadio ? 0.0 : (_dragFraction ?? liveFraction);
    final active = _hovered || _dragFraction != null;
    final interactive = !widget.isRadio && maxMs > 0;

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        return MouseRegion(
          cursor: interactive ? SystemMouseCursors.click : MouseCursor.defer,
          onEnter: (_) => setState(() => _hovered = true),
          onExit: (_) => setState(() => _hovered = false),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: interactive
                ? (details) =>
                      _commitSeek(_fractionFor(details.localPosition.dx, width))
                : null,
            onHorizontalDragStart: interactive
                ? (details) => setState(
                    () => _dragFraction = _fractionFor(
                      details.localPosition.dx,
                      width,
                    ),
                  )
                : null,
            onHorizontalDragUpdate: interactive
                ? (details) => setState(
                    () => _dragFraction = _fractionFor(
                      details.localPosition.dx,
                      width,
                    ),
                  )
                : null,
            onHorizontalDragEnd: interactive
                ? (_) {
                    final target = _dragFraction;
                    setState(() => _dragFraction = null);
                    if (target != null) _commitSeek(target);
                  }
                : null,
            onHorizontalDragCancel: () {
              if (_dragFraction != null) setState(() => _dragFraction = null);
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 140),
                curve: Curves.easeOutCubic,
                height: active ? 4.5 : 3.0,
                decoration: BoxDecoration(
                  color: colorScheme.onSurface.withValues(alpha: 0.14),
                  borderRadius: SolRadius.pillRadius,
                ),
                alignment: AlignmentDirectional.centerStart,
                child: FractionallySizedBox(
                  widthFactor: fraction,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: colorScheme.primary,
                      borderRadius: SolRadius.pillRadius,
                    ),
                    child: const SizedBox.expand(),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Compact overflow menu on the wide dock's track block for secondary actions
/// (playback info, desktop lyrics) so the capsule stays uncluttered.
class _DockOverflowMenu extends StatelessWidget {
  final LibrarySong song;
  final VoidCallback onToggleDesktopLyrics;

  const _DockOverflowMenu({
    required this.song,
    required this.onToggleDesktopLyrics,
  });

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<_DockMenuAction>(
      tooltip: 'playerMore'.tr(),
      padding: EdgeInsets.zero,
      iconSize: 18,
      style: IconButton.styleFrom(
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        minimumSize: const Size(32, 32),
        padding: EdgeInsets.zero,
      ),
      onSelected: (action) {
        switch (action) {
          case _DockMenuAction.playbackInfo:
            PlaybackInfoSheet.show(context, song);
          case _DockMenuAction.desktopLyrics:
            onToggleDesktopLyrics();
        }
      },
      itemBuilder: (context) => [
        PopupMenuItem(
          value: _DockMenuAction.playbackInfo,
          child: Row(
            children: [
              const Icon(Symbols.info_rounded, size: 18),
              const SizedBox(width: SolSpace.md),
              Text('playerPlaybackInfo'.tr()),
            ],
          ),
        ),
        if (DesktopWindowFrame.isPlatformDesktop)
          PopupMenuItem(
            value: _DockMenuAction.desktopLyrics,
            child: Row(
              children: [
                const Icon(Symbols.subtitles_rounded, size: 18),
                const SizedBox(width: SolSpace.md),
                Text(
                  desktopLyricsOpen.value
                      ? 'playerDesktopLyricsClose'.tr()
                      : 'playerDesktopLyricsShow'.tr(),
                ),
              ],
            ),
          ),
      ],
      icon: const Icon(Symbols.more_horiz_rounded),
    );
  }
}

enum _DockMenuAction { playbackInfo, desktopLyrics }

/// Which sheet the dock is lifted into, if any.
enum _DockSheet { none, lyrics, queue }
