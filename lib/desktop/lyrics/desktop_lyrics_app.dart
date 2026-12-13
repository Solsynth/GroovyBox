import 'dart:async';
import 'dart:io';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:groovy_box/core/app.dart';
import 'package:groovy_box/core/theme.dart';
import 'package:groovy_box/desktop/lyrics/settings.dart';
import 'package:groovy_box/desktop/lyrics/window.dart';
import 'package:groovy_box/library/lyrics.dart';
import 'package:groovy_box/library/models.dart';
import 'package:groovy_box/library/providers.dart';
import 'package:groovy_box/library/source.dart';
import 'package:groovy_box/player/player.dart';
import 'package:groovy_box/pulsar/providers.dart';
import 'package:groovy_box/widgets/artwork.dart';
import 'package:groovy_box/widgets/format.dart';
import 'package:groovy_box/widgets/lyric_widgets.dart';
import 'package:groovy_box/widgets/song_actions.dart';
import 'package:groovy_box/widgets/transport.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:multiview_desktop/multiview_desktop.dart';

/// The floating desktop lyrics window's root widget.
///
/// Shares the main engine's theme and localization shell from `openWindow`,
/// and draws over a completely transparent surface with no OS chrome.
class DesktopLyricsApp extends ConsumerWidget {
  const DesktopLyricsApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => const DesktopLyricsHome();
}

/// The desktop lyrics window controller, or null outside a multiview tree.
MultiViewDesktop? desktopLyricsWindowOf(BuildContext context) {
  try {
    return MultiViewDesktop.of(context);
  } catch (_) {
    return null;
  }
}

class DesktopLyricsHome extends ConsumerStatefulWidget {
  const DesktopLyricsHome({super.key});

  @override
  ConsumerState<DesktopLyricsHome> createState() => _DesktopLyricsHomeState();
}

class _DesktopLyricsHomeState extends ConsumerState<DesktopLyricsHome> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final window = desktopLyricsWindowOf(context);
      if (window == null) return;
      // Remove the native rectangular drop shadow so the unhovered state is
      // purely floating text with no visible window box.
      window
        ..setHasShadow(false)
        ..setMaximizable(false)
        ..setMinimizable(false)
        // A frameless overlay has no resize affordance, so an OS resize mode
        // only leaves dead space around the lyric line.
        ..setResizable(false);
      if (!kIsWeb && Platform.isMacOS) {
        // Every Space, full-screen ones included, and out of Mission Control:
        // the lyrics follow the music rather than a single desktop.
        window.macos
          ..setVisibleOnAllWorkspaces(true, visibleOnFullScreen: true)
          ..hideFromCollection(true);
      } else {
        // An overlay is a backdrop, not a second app window: keep it out of
        // the taskbar on Windows/Linux. On macOS this switches the whole app's
        // activation policy to .accessory (hiding the Dock icon and menu bar).
        window.hideCurrentAppTabFromTaskbar(true);
      }
      // A saved lock is applied before the first pointer can land on the
      // window, not after a click has already been swallowed.
      setDesktopLyricsClickThrough(ref.read(desktopLyricsLockedProvider));
      if (!kIsWeb &&
          Platform.isLinux &&
          Platform.environment.containsKey('WAYLAND_DISPLAY')) {
        try {
          window
            ..setAsFrameless()
            ..setBackgroundColor(Colors.transparent);
        } catch (error) {
          debugPrint('[Window] Could not configure Wayland lyrics view: $error');
        }
      }
    });
  }

  @override
  void dispose() {
    notifyDesktopLyricsClosed();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return const Material(
      type: MaterialType.transparency,
      child: DesktopLyricsView(),
    );
  }
}

/// Always-on-top floating lyrics overlay.
///
/// In its resting state the background is completely transparent and only the
/// current lyric line (plus optional translation/pronunciation) is rendered with
/// readable drop shadows. Hovering reveals a translucent backdrop, the track
/// title/artwork, and quick playback controls (previous, play/pause, next,
/// favourite, translation toggle, lock, and close), while allowing the user to
/// drag the window.
///
/// Locking makes the whole window click-through: the native side ignores mouse
/// events and the hover chrome is suppressed, so clicks and hovers reach the
/// app underneath. Only the main app's settings unlock it again.
class DesktopLyricsView extends ConsumerStatefulWidget {
  /// Optional override for closing the view (useful in widget tests).
  final VoidCallback? onClose;

  const DesktopLyricsView({super.key, this.onClose});

  @override
  ConsumerState<DesktopLyricsView> createState() => _DesktopLyricsViewState();
}

class _DesktopLyricsViewState extends ConsumerState<DesktopLyricsView>
    with SingleTickerProviderStateMixin {
  bool _hovered = false;

  late final ValueNotifier<Duration> _positionNotifier;
  late final Ticker _clockTicker;

  Duration _anchorPosition = Duration.zero;
  Duration? _anchorElapsed;
  Duration _trackDuration = Duration.zero;
  bool _playing = false;
  bool _buffering = false;

  @override
  void initState() {
    super.initState();
    final initial = ref.read(playbackProvider);
    _anchorPosition = initial.position;
    _trackDuration = _resolveDuration(initial);
    _playing = initial.playing;
    _buffering = initial.buffering;
    _positionNotifier = ValueNotifier<Duration>(initial.position);
    _clockTicker = createTicker(_onClockTick);
    _syncClock();
  }

  Duration _resolveDuration(PlaybackState state) =>
      state.duration > Duration.zero
      ? state.duration
      : (state.current?.duration ?? Duration.zero);

  void _syncClock() {
    final shouldTick = _playing && !_buffering;
    if (shouldTick) {
      if (!_clockTicker.isActive) {
        _anchorElapsed = null;
        _clockTicker.start();
      }
    } else if (_clockTicker.isActive) {
      _clockTicker.stop();
      _anchorElapsed = null;
    }
  }

  void _onClockTick(Duration elapsed) {
    if (_anchorElapsed == null) {
      _anchorElapsed = elapsed;
      return;
    }
    var next = _anchorPosition + (elapsed - _anchorElapsed!);
    if (_trackDuration > Duration.zero && next > _trackDuration) {
      next = _trackDuration;
    }
    if (next < Duration.zero) next = Duration.zero;
    _positionNotifier.value = next;
  }

  void _onPositionUpdate(Duration reported) {
    final current = _positionNotifier.value;
    final delta = reported - current;
    if (_playing &&
        !_buffering &&
        delta < Duration.zero &&
        delta > const Duration(milliseconds: -250)) {
      return;
    }
    _anchorPosition = reported;
    _anchorElapsed = null;
    _positionNotifier.value = reported;
  }

  @override
  void dispose() {
    _clockTicker.dispose();
    _positionNotifier.dispose();
    super.dispose();
  }

  void _handleClose() {
    final onClose = widget.onClose;
    if (onClose != null) {
      onClose();
      return;
    }
    unawaited(closeDesktopLyrics());
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<Duration>(
      playbackProvider.select((state) => state.position),
      (_, next) => _onPositionUpdate(next),
    );
    ref.listen<(bool, bool, Duration)>(
      playbackProvider.select(
        (state) => (state.playing, state.buffering, _resolveDuration(state)),
      ),
      (_, next) {
        final (playing, buffering, duration) = next;
        _playing = playing;
        _buffering = buffering;
        _trackDuration = duration;
        if (!playing || buffering) {
          final pos = ref.read(playbackProvider).position;
          _anchorPosition = pos;
          _positionNotifier.value = pos;
        }
        _syncClock();
      },
    );

    final song = ref.watch(playbackProvider.select((state) => state.current));
    final duration = ref.watch(playbackProvider.select(_resolveDuration));
    final playing = ref.watch(
      playbackProvider.select((state) => state.playing),
    );
    final showPronunciation = ref.watch(lyricsPronunciationEnabledProvider);
    final showTranslation = ref.watch(lyricsTranslationEnabledProvider);
    final style = ref.watch(desktopLyricsStyleProvider);
    final locked = ref.watch(desktopLyricsLockedProvider);
    ref.listen<bool>(desktopLyricsLockedProvider, (_, next) {
      setDesktopLyricsClickThrough(next);
      if (next && _hovered) setState(() => _hovered = false);
    });
    // A placement picked in settings while this window is open moves it now;
    // the same choice is the window's opening alignment next time.
    ref.listen<DesktopLyricsPlacement>(
      desktopLyricsPlacementProvider,
      (_, next) {
        unawaited(moveDesktopLyrics(next));
      },
    );
    // Locked lyrics have no controls to reveal: the pointer belongs to the
    // app underneath, and any chrome left from before the lock falls away.
    final chromeVisible = _hovered && !locked;

    Lyrics? resolvedLyrics;
    if (song != null) {
      final request = LyricsRequest.of(song);
      final lyrics = ref.watch(songLyricsProvider(request));
      final translation = ref.watch(
        songLyricsTranslationProvider(
          request,
          languageCode: Localizations.localeOf(context).languageCode,
        ),
      );
      resolvedLyrics = translation.value ?? lyrics.value;
    }

    final timeline = resolvedLyrics != null && resolvedLyrics.synced
        ? buildLyricTimeline(
            resolvedLyrics,
            trackDuration: duration > Duration.zero ? duration : null,
          )
        : const <LyricTimelineItem>[];

    return MouseRegion(
      onEnter: (_) {
        if (!locked && !_hovered) setState(() => _hovered = true);
      },
      onExit: (_) {
        if (_hovered) setState(() => _hovered = false);
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOutCubic,
        decoration: BoxDecoration(
          color: chromeVisible ? const Color(0xB8141418) : Colors.transparent,
          borderRadius: BorderRadius.circular(SolRadius.lg),
          border: Border.all(
            color: chromeVisible
                ? Colors.white.withValues(alpha: 0.14)
                : Colors.transparent,
          ),
        ),
        child: DragToMoveArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(SolSpace.sm, 3, SolSpace.sm, 4),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                // Keep the hover bar's height reserved so hovering never
                // shifts the lyric line underneath the cursor.
                SizedBox(
                  height: 26,
                  child: AnimatedOpacity(
                    duration: const Duration(milliseconds: 160),
                    curve: Curves.easeOutCubic,
                    opacity: chromeVisible ? 1 : 0,
                    child: IgnorePointer(
                      ignoring: !chromeVisible,
                      child: _HoverControlBar(
                        song: song,
                        playing: playing,
                        duration: duration,
                        positionListenable: _positionNotifier,
                        showTranslation: showTranslation,
                        onToggleTranslation: () => unawaited(
                          ref
                              .read(lyricsTranslationEnabledProvider.notifier)
                              .set(!showTranslation),
                        ),
                        onLock: () => unawaited(
                          ref
                              .read(desktopLyricsLockedProvider.notifier)
                              .set(true),
                        ),
                        onClose: _handleClose,
                      ),
                    ),
                  ),
                ),
                Expanded(
                  child: Align(
                    alignment: switch (style.align) {
                      DesktopLyricsAlign.left => Alignment.centerLeft,
                      DesktopLyricsAlign.center => Alignment.center,
                      DesktopLyricsAlign.right => Alignment.centerRight,
                    },
                    child: ValueListenableBuilder<Duration>(
                      valueListenable: _positionNotifier,
                      builder: (context, position, _) => _CurrentLyricDisplay(
                        song: song,
                        timeline: timeline,
                        position: position,
                        style: style,
                        showPronunciation: showPronunciation,
                        showTranslation: showTranslation,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _HoverControlBar extends ConsumerWidget {
  final LibrarySong? song;
  final bool playing;
  final Duration duration;
  final ValueListenable<Duration> positionListenable;
  final bool showTranslation;
  final VoidCallback onToggleTranslation;
  final VoidCallback onLock;
  final VoidCallback onClose;

  const _HoverControlBar({
    required this.song,
    required this.playing,
    required this.duration,
    required this.positionListenable,
    required this.showTranslation,
    required this.onToggleTranslation,
    required this.onLock,
    required this.onClose,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controller = ref.read(playbackProvider.notifier);
    final accent = Theme.of(context).colorScheme.primary;
    final current = song;

    return Row(
      children: [
        if (current != null) ...[
          LibraryArtwork(
            sourceId: current.sourceId,
            artId: current.playing.artId,
            size: 20,
            radius: SolRadius.xs,
            pixelSize: 64,
            fallbackIcon: Symbols.music_note_rounded,
          ),
          const SizedBox(width: SolSpace.xs),
          Expanded(
            child: Row(
              children: [
                Flexible(
                  child: Text(
                    current.playing.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                if (current.playing.subtitle.isNotEmpty) ...[
                  const Text(
                    ' · ',
                    style: TextStyle(color: Colors.white54, fontSize: 11.5),
                  ),
                  Flexible(
                    child: Text(
                      current.playing.subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 11.5,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (!current.isRadio) ...[
            const SizedBox(width: SolSpace.xs),
            ValueListenableBuilder<Duration>(
              valueListenable: positionListenable,
              builder: (context, position, _) => Text(
                '${formatDuration(position)} / ${formatDuration(duration)}',
                style: const TextStyle(
                  color: Colors.white60,
                  fontSize: 11,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ],
        ] else
          Expanded(
            child: Text(
              'playerNothingPlaying'.tr(),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Colors.white70, fontSize: 11.5),
            ),
          ),
        const SizedBox(width: SolSpace.xs),
        _HoverIconButton(
          tooltip: 'playerPrevious'.tr(),
          icon: const Icon(Symbols.skip_previous_rounded, size: 17),
          onPressed: current == null ? null : controller.previous,
        ),
        _HoverIconButton(
          tooltip: playing ? 'playerPause'.tr() : 'playerPlay'.tr(),
          icon: PlayPauseIcon(playing: playing, size: 17),
          onPressed: current == null ? null : controller.togglePlayPause,
        ),
        _HoverIconButton(
          tooltip: 'playerNext'.tr(),
          icon: const Icon(Symbols.skip_next_rounded, size: 17),
          onPressed: current == null ? null : controller.next,
        ),
        if (current != null && !current.isRadio)
          _FavouriteButton(song: current),
        _HoverIconButton(
          tooltip: 'playerDesktopLyricsTranslationToggle'.tr(),
          color: showTranslation ? accent : Colors.white70,
          icon: const Icon(Symbols.translate_rounded, size: 15),
          onPressed: onToggleTranslation,
        ),
        _HoverIconButton(
          tooltip: 'playerDesktopLyricsLock'.tr(),
          color: Colors.white70,
          icon: const Icon(Symbols.lock_rounded, size: 15),
          onPressed: onLock,
        ),
        _HoverIconButton(
          tooltip: 'playerDesktopLyricsClose'.tr(),
          color: Colors.white70,
          icon: const Icon(Symbols.close_rounded, size: 15),
          onPressed: onClose,
        ),
      ],
    );
  }
}

/// The current track's heart, read and written through the same providers as
/// every other surface so the desktop lyrics window and the player page never
/// disagree about a favourite.
class _FavouriteButton extends ConsumerStatefulWidget {
  final LibrarySong song;

  const _FavouriteButton({required this.song});

  @override
  ConsumerState<_FavouriteButton> createState() => _FavouriteButtonState();
}

class _FavouriteButtonState extends ConsumerState<_FavouriteButton> {
  /// One tap at a time: the deciding read and both writes are one action to the
  /// reader, and a second tap while the first is in flight would undo it.
  bool _busy = false;

  Future<void> _toggle() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final source = ref.read(librarySourceByIdProvider)[widget.song.sourceId];
      final actions = SongActions(
        source is RatedSource ? source : null,
        source is ExtendableSource ? source : null,
        widget.song,
      );
      await SongActionsRunner.toggleFavourite(context, actions);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    // Nothing to say yet reads as "not a favourite"; the write's invalidation
    // is what redraws this heart with the value now on record.
    final favourited = ref.watch(
      solarFavouriteStateProvider(widget.song)
          .select((value) => value.value ?? false),
    );
    return _HoverIconButton(
      tooltip: favourited ? 'playerFavourited'.tr() : 'playerFavourite'.tr(),
      color: favourited ? Theme.of(context).colorScheme.error : Colors.white70,
      icon: Icon(
        favourited ? Symbols.favorite_rounded : Symbols.favorite_border_rounded,
        size: 15,
        fill: favourited ? 1 : null,
      ),
      onPressed: _busy ? null : _toggle,
    );
  }
}

class _HoverIconButton extends StatelessWidget {
  final String tooltip;
  final Widget icon;
  final VoidCallback? onPressed;
  final Color color;

  const _HoverIconButton({
    required this.tooltip,
    required this.icon,
    required this.onPressed,
    this.color = Colors.white,
  });

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      color: color,
      disabledColor: Colors.white30,
      padding: EdgeInsets.zero,
      visualDensity: VisualDensity.compact,
      constraints: const BoxConstraints.tightFor(width: 26, height: 26),
      icon: icon,
    );
  }
}

class _CurrentLyricDisplay extends StatelessWidget {
  final LibrarySong? song;
  final List<LyricTimelineItem> timeline;
  final Duration position;
  final DesktopLyricsStyle style;
  final bool showPronunciation;
  final bool showTranslation;

  const _CurrentLyricDisplay({
    required this.song,
    required this.timeline,
    required this.position,
    required this.style,
    required this.showPronunciation,
    required this.showTranslation,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final child = _buildContent(scheme);
    final alignment = switch (style.align) {
      DesktopLyricsAlign.left => Alignment.centerLeft,
      DesktopLyricsAlign.center => Alignment.center,
      DesktopLyricsAlign.right => Alignment.centerRight,
    };

    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: alignment,
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 200),
        switchInCurve: Curves.easeOutCubic,
        switchOutCurve: Curves.easeInCubic,
        transitionBuilder: (child, animation) => FadeTransition(
          opacity: animation,
          child: SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(0, 0.12),
              end: Offset.zero,
            ).animate(animation),
            child: child,
          ),
        ),
        child: child,
      ),
    );
  }

  Widget _buildContent(ColorScheme scheme) {
    final current = song;
    final primaryStyle = style.primaryTextStyle(scheme);
    final secondaryStyle = style.secondaryTextStyle(scheme);
    final dotColor = style.color.resolve(scheme);

    if (current == null) {
      return _buildStaticLines(
        key: const ValueKey('empty'),
        primary: 'playerNothingPlaying'.tr(),
        primaryStyle: primaryStyle,
        secondaryStyle: secondaryStyle,
      );
    }

    if (timeline.isNotEmpty) {
      final index = timelineIndexAt(timeline, position);
      if (index >= 0) {
        final item = timeline[index];
        final progress = item.progressAt(position);
        switch (item) {
          case LyricInterludeEntry():
            final dotAlignment = switch (style.align) {
              DesktopLyricsAlign.left => Alignment.centerLeft,
              DesktopLyricsAlign.center => Alignment.center,
              DesktopLyricsAlign.right => Alignment.centerRight,
            };
            return InterludeDotsItem(
              key: ValueKey('interlude:${current.id}:$index'),
              isActive: true,
              progress: progress,
              dotColor: dotColor,
              shadows: style.shadow.secondaryBoxShadows,
              alignment: dotAlignment,
              // The collapse clip ends at this widget's box, so the vertical
              // padding is the only room the dots' drop shadow has. Four
              // points clipped it; fourteen clears the strongest preset.
              padding: const EdgeInsets.symmetric(vertical: 14),
            );
          case LyricLineEntry(:final line):
            String? secondary;
            if (showTranslation &&
                line.translation != null &&
                line.translation!.trim().isNotEmpty) {
              secondary = line.translation!.trim();
            } else if (showPronunciation &&
                line.pronunciation != null &&
                line.pronunciation!.trim().isNotEmpty) {
              secondary = line.pronunciation!.trim();
            }
            return Column(
              key: ValueKey('line:${current.id}:$index:${line.text}'),
              crossAxisAlignment: style.align.crossAxisAlignment,
              mainAxisSize: MainAxisSize.min,
              children: [
                KaraokeSweepText(
                  text: line.text.trim(),
                  style: primaryStyle,
                  isActive: true,
                  progress: progress,
                  unsungAlpha: 0.48,
                  sungAlpha: 1.0,
                  textAlign: style.align.textAlign,
                  maxLines: 1,
                ),
                if (secondary != null && secondary.isNotEmpty) ...[
                  const SizedBox(height: 3),
                  _buildSecondaryText(secondary, secondaryStyle),
                ],
              ],
            );
        }
      }
    }

    return _buildStaticLines(
      key: ValueKey('fallback:${current.id}:${current.playing.title}'),
      primary: current.playing.title,
      secondary: current.playing.subtitle.isEmpty
          ? null
          : current.playing.subtitle,
      primaryStyle: primaryStyle,
      secondaryStyle: secondaryStyle,
    );
  }

  Widget _buildStaticLines({
    required Key key,
    required String primary,
    required TextStyle primaryStyle,
    required TextStyle secondaryStyle,
    String? secondary,
  }) {
    return Column(
      key: key,
      crossAxisAlignment: style.align.crossAxisAlignment,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          primary,
          maxLines: 1,
          textAlign: style.align.textAlign,
          style: primaryStyle,
        ),
        if (secondary != null && secondary.isNotEmpty) ...[
          const SizedBox(height: 3),
          _buildSecondaryText(secondary, secondaryStyle),
        ],
      ],
    );
  }

  Widget _buildSecondaryText(String text, TextStyle secondaryStyle) {
    return Text(
      text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      textAlign: style.align.textAlign,
      style: secondaryStyle,
    );
  }
}
