import 'package:easy_localization/easy_localization.dart' hide TextDirection;
import 'package:groovy_box/core/app.dart';
import 'package:groovy_box/core/screen_awake.dart';
import 'package:groovy_box/core/theme.dart';
import 'package:groovy_box/library/lyrics.dart';
import 'package:groovy_box/library/providers.dart';
import 'package:groovy_box/player/lyrics_clock.dart';
import 'package:groovy_box/player/player.dart';
import 'package:groovy_box/widgets/lyric_widgets.dart';
import 'package:groovy_box/widgets/lyrics_picker.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:skeletonizer/skeletonizer.dart';

export 'lyric_widgets.dart';

/// The lyrics of the song the transport is on, driven by an isolated 60/120Hz
/// [ValueNotifier<Duration>] so position updates never rebuild the pane or
/// inactive rows.
class SongLyricsPane extends ConsumerStatefulWidget {
  /// Height the pane fills, or null to take the space its parent gives it.
  /// The dock sizes the sheet itself; the player page gives it the column.
  final double? height;
  final EdgeInsets padding;

  /// Whether to fade the column's edges.
  final bool fade;

  const SongLyricsPane({
    super.key,
    this.height,
    this.padding = const EdgeInsets.symmetric(horizontal: SolSpace.xl),
    this.fade = true,
  });

  @override
  ConsumerState<SongLyricsPane> createState() => _SongLyricsPaneState();
}

class _SongLyricsPaneState extends ConsumerState<SongLyricsPane>
    with SingleTickerProviderStateMixin {
  late final LyricsPositionClock _clock;

  @override
  void initState() {
    super.initState();
    _clock = LyricsPositionClock(
      vsync: this,
      initial: ref.read(playbackProvider),
    );
    // Words are read, not watched from a distance: a phone left on the lyric
    // sheet must not dim. The pane's own lifetime is the whole condition —
    // closed, it hands the screen back to the system's timeout.
    ScreenAwake.acquire();
  }

  @override
  void dispose() {
    _clock.dispose();
    // Counted, so a pane closing behind another one on screen does not let
    // the display sleep under the one still showing words.
    ScreenAwake.release();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Subscribe to position via ref.listen so audio ticks never rebuild this
    // widget tree; only the active lyric/interlude item listens to the clock.
    _clock.listen(ref);

    final song = ref.watch(playbackProvider.select((state) => state.current));
    final duration = ref.watch(
      playbackProvider.select(LyricsPositionClock.resolveDuration),
    );
    final theme = Theme.of(context);

    Widget status(
      IconData? icon,
      String title, {
      String? detail,
      bool retry = false,
      bool rescue = false,
      bool skeleton = false,
    }) {
      Widget core;
      if (skeleton) {
        core = Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (var i = 0; i < 8; i++)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: SolSpace.xs),
                child: Bone.text(
                  fontSize: 24,
                  width: i.isEven ? double.infinity : 160 + 40.0 * (i % 3),
                ),
              ),
          ],
        );
      } else {
        core = Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 26,
              color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.65),
            ),
            const SizedBox(height: SolSpace.sm),
            Text(
              title,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            if (detail != null) ...[
              const SizedBox(height: SolSpace.xxs),
              Text(
                detail,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant.withValues(
                    alpha: 0.7,
                  ),
                ),
              ),
            ],
            if (retry || rescue) ...[
              const SizedBox(height: SolSpace.md),
              Wrap(
                alignment: WrapAlignment.center,
                spacing: SolSpace.sm,
                runSpacing: SolSpace.xs,
                children: [
                  if (retry)
                    TextButton.icon(
                      onPressed: () => ref
                          .read(lyricsMaintenanceProvider.notifier)
                          .refresh(
                            LyricsRequest.of(song!),
                            languageCode: Localizations.localeOf(context)
                                .languageCode,
                          ),
                      icon: const Icon(Symbols.refresh_rounded, size: 18),
                      label: Text('lyricsAskAgain'.tr()),
                    ),
                  if (rescue)
                    FilledButton.tonalIcon(
                      onPressed: song == null
                          ? null
                          : () => LyricsPickerSheet.show(context, song),
                      icon: const Icon(Symbols.edit_note_rounded, size: 18),
                      label: Text('lyricsRescue'.tr()),
                    ),
                ],
              ),
            ],
          ],
        );
      }
      return SizedBox(
        height: widget.height,
        child: SingleChildScrollView(
          child: SizedBox(
            height: widget.height,
            child: Center(
              child: skeleton
                  ? Skeletonizer.zone(
                      enabled: true,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: SolSpace.xl,
                        ),
                        child: core,
                      ),
                    )
                  : Padding(
                      padding: const EdgeInsets.all(SolSpace.xl),
                      child: core,
                    ),
            ),
          ),
        ),
      );
    }

    if (song == null) {
      return status(Symbols.lyrics_rounded, 'lyricsNothingPlaying'.tr());
    }

    final request = LyricsRequest.of(song);
    final lyrics = ref.watch(songLyricsProvider(request));
    // A separate family so the words never wait behind the translation: the
    // pane draws what `songLyrics` answered, and this fold lands later.
    final translation = ref.watch(
      songLyricsTranslationProvider(
        request,
        languageCode: Localizations.localeOf(context).languageCode,
      ),
    );
    final controller = ref.read(playbackProvider.notifier);
    final showPronunciation = ref.watch(lyricsPronunciationEnabledProvider);
    final showTranslation = ref.watch(lyricsTranslationEnabledProvider);

    return lyrics.when(
      skipLoadingOnRefresh: true,
      loading: () => status(null, 'lyricsLoading'.tr(), skeleton: true),
      error: (_, _) => status(
        Symbols.cloud_off_rounded,
        'lyricsUnavailable'.tr(),
        detail: 'lyricsUnavailableDetail'.tr(),
        retry: true,
        rescue: true,
      ),
      data: (words) {
        if (words.isEmpty) {
          return status(
            Symbols.lyrics_rounded,
            'lyricsEmpty'.tr(),
            detail: 'lyricsEmptyDetail'.tr(),
            retry: true,
            rescue: true,
          );
        }
        // The translation answers with the same words plus the layer; while it
        // is still loading — or if it failed — the words on screen are the
        // whole pane rather than a spinner over a lyric already in hand.
        final shown = translation.value ?? words;
        return SizedBox(
          height: widget.height,
          child: LyricsView(
            lyrics: shown,
            positionListenable: _clock.position,
            trackDuration: duration > Duration.zero ? duration : null,
            padding: widget.padding,
            fade: widget.fade,
            onSeek: shown.synced ? controller.seek : null,
            showPronunciation: showPronunciation,
            showTranslation: showTranslation,
          ),
        );
      },
    );
  }
}
