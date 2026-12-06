import 'dart:async';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/foundation.dart';
import 'package:groovy_box/core/theme.dart';
import 'package:groovy_box/library/models.dart';
import 'package:groovy_box/library/providers.dart';
import 'package:groovy_box/library/source.dart';
import 'package:groovy_box/player/player.dart';
import 'package:groovy_box/widgets/common.dart';
import 'package:groovy_box/widgets/format.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';

/// Whether the platform has a video surface the app can drive.
///
/// `video_player` covers Android, iOS and macOS. Windows and Linux have no
/// implementation, so those builds keep the audio player and offer no button
/// that would do nothing.
bool get videoPlaybackSupported {
  if (kIsWeb) return false;
  return switch (defaultTargetPlatform) {
    TargetPlatform.android ||
    TargetPlatform.iOS ||
    TargetPlatform.macOS => true,
    _ => false,
  };
}

/// Opens the platform video surface at the audio player's current position.
///
/// The audio deck is paused while the picture is up, and its position is
/// moved to wherever the video was left when the surface closes. A video that
/// cannot be resolved leaves the audio exactly where it was.
Future<void> openVideoMode(
  BuildContext context,
  WidgetRef ref,
  LibrarySong song,
) async {
  if (!videoPlaybackSupported || song.videoAspectRatio == null) return;
  final source = ref.read(librarySourceByIdProvider)[song.sourceId];
  if (source is! VideoStreamSource) return;
  final playback = ref.read(playbackProvider);
  if (playback.current?.id != song.id) return;

  final startAt = playback.position;
  final wasPlaying = playback.playing;
  final notifier = ref.read(playbackProvider.notifier);
  if (wasPlaying) await notifier.pause();
  if (!context.mounted) return;

  final position = await Navigator.of(context).push<Duration>(
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) =>
          _VideoModePage(song: song, source: source, startAt: startAt),
    ),
  );
  if (!context.mounted) return;
  if (ref.read(playbackProvider).current?.id != song.id) return;
  if (position != null) await notifier.seek(position);
  if (wasPlaying) await notifier.play();
}

class _VideoModePage extends StatefulWidget {
  final LibrarySong song;
  final VideoStreamSource source;
  final Duration startAt;

  const _VideoModePage({
    required this.song,
    required this.source,
    required this.startAt,
  });

  @override
  State<_VideoModePage> createState() => _VideoModePageState();
}

class _VideoModePageState extends State<_VideoModePage> {
  VideoPlayerController? _controller;
  String? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    final controller = _controller;
    if (controller != null) unawaited(controller.dispose());
    super.dispose();
  }

  Future<void> _load() async {
    VideoPlayerController? pending;
    try {
      final stream = await widget.source.resolveVideoStream(widget.song);
      if (stream == null) {
        throw const LibraryException(
          'This track has no video to watch.',
          messageKey: 'videoModeUnavailable',
        );
      }
      pending = VideoPlayerController.networkUrl(
        stream.uri,
        httpHeaders: stream.headers,
      );
      await pending.initialize();
      if (!mounted) {
        await pending.dispose();
        return;
      }
      final duration = pending.value.duration;
      var start = widget.startAt;
      if (duration > Duration.zero && start > duration) start = duration;
      if (start > Duration.zero) await pending.seekTo(start);
      await pending.play();
      if (!mounted) {
        await pending.dispose();
        return;
      }
      setState(() {
        _controller = pending;
        _loading = false;
      });
    } catch (error) {
      if (pending != null && !identical(pending, _controller)) {
        unawaited(pending.dispose());
      }
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = describeServerError(error);
      });
    }
  }

  void _close() {
    if (!mounted) return;
    Navigator.of(context).pop(_controller?.value.position);
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _close();
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        body: SafeArea(
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (controller != null)
                Center(
                  child: AspectRatio(
                    aspectRatio: controller.value.aspectRatio > 0
                        ? controller.value.aspectRatio
                        : widget.song.videoAspectRatio ?? (16 / 9),
                    child: VideoPlayer(controller),
                  ),
                )
              else if (_loading)
                const Center(child: CircularProgressIndicator())
              else
                _VideoError(message: _error, onClose: _close),
              if (controller != null)
                Positioned.fill(
                  child: IgnorePointer(
                    child: ValueListenableBuilder<VideoPlayerValue>(
                      valueListenable: controller,
                      builder: (context, value, _) => value.hasError
                          ? ColoredBox(
                              color: Colors.black.withValues(alpha: 0.7),
                              child: Center(
                                child: Text(
                                  value.errorDescription ??
                                      'videoModeUnavailable'.tr(),
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(color: Colors.white70),
                                ),
                              ),
                            )
                          : const SizedBox.shrink(),
                    ),
                  ),
                ),
              Positioned(
                top: SolSpace.sm,
                left: SolSpace.sm,
                right: SolSpace.sm,
                child: Row(
                  children: [
                    IconButton(
                      tooltip: 'commonClose'.tr(),
                      onPressed: _close,
                      icon: const Icon(
                        Symbols.keyboard_arrow_down_rounded,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(width: SolSpace.sm),
                    Expanded(
                      child: Text(
                        widget.song.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(color: Colors.white),
                      ),
                    ),
                  ],
                ),
              ),
              if (controller != null)
                Positioned(
                  left: SolSpace.lg,
                  right: SolSpace.lg,
                  bottom: SolSpace.lg,
                  child: _VideoControls(controller: controller),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _VideoError extends StatelessWidget {
  final String? message;
  final VoidCallback onClose;

  const _VideoError({required this.message, required this.onClose});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(SolSpace.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Symbols.error_rounded, color: Colors.white70, size: 32),
            const SizedBox(height: SolSpace.md),
            Text(
              message ?? 'videoModeUnavailable'.tr(),
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white70),
            ),
            const SizedBox(height: SolSpace.lg),
            FilledButton.tonal(
              onPressed: onClose,
              child: Text('commonClose'.tr()),
            ),
          ],
        ),
      ),
    );
  }
}

class _VideoControls extends StatelessWidget {
  final VideoPlayerController controller;

  const _VideoControls({required this.controller});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<VideoPlayerValue>(
      valueListenable: controller,
      builder: (context, value, _) {
        final duration = value.duration;
        final max = duration.inMilliseconds > 0
            ? duration.inMilliseconds.toDouble()
            : 1.0;
        final position = value.position.inMilliseconds
            .clamp(0, max.toInt())
            .toDouble();
        return DecoratedBox(
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.56),
            borderRadius: BorderRadius.circular(SolRadius.md),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              SolSpace.md,
              SolSpace.sm,
              SolSpace.md,
              SolSpace.xs,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Text(
                      formatDuration(value.position),
                      style: const TextStyle(color: Colors.white70),
                    ),
                    Expanded(
                      child: Slider(
                        value: position,
                        max: max,
                        onChanged: (target) => controller.seekTo(
                          Duration(milliseconds: target.round()),
                        ),
                      ),
                    ),
                    Text(
                      formatDuration(duration),
                      style: const TextStyle(color: Colors.white70),
                    ),
                  ],
                ),
                IconButton(
                  tooltip: (value.isPlaying ? 'playerPause' : 'playerPlay')
                      .tr(),
                  onPressed: value.isPlaying
                      ? controller.pause
                      : controller.play,
                  icon: Icon(
                    value.isPlaying
                        ? Symbols.pause_rounded
                        : Symbols.play_arrow_rounded,
                    color: Colors.white,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
