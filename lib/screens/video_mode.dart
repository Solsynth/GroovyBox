import 'package:flutter/foundation.dart';
import 'package:groovy_box/core/theme.dart';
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

/// The picture that replaces the sleeve while video mode is on.
///
/// The audio deck keeps playing: the video stream is muted and follows the
/// audio position, so the transport, scrubber, queue and scrobbler do not have
/// to learn a second source of truth. Tapping the picture is the same gesture
/// as the transport's play button.
class VideoSurface extends StatelessWidget {
  final VideoPlayerController controller;
  final VoidCallback onTogglePlay;
  final double radius;

  const VideoSurface({
    super.key,
    required this.controller,
    required this.onTogglePlay,
    this.radius = SolRadius.xl,
  });

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: GestureDetector(
        onTap: onTogglePlay,
        child: ColoredBox(
          color: Colors.black,
          child: Stack(
            fit: StackFit.expand,
            children: [
              VideoPlayer(controller),
              // The play mark is the only chrome over the picture: the page's
              // own copy and transport are still the controls.
              ValueListenableBuilder<VideoPlayerValue>(
                valueListenable: controller,
                builder: (context, value, _) {
                  if (value.isPlaying) return const SizedBox.shrink();
                  return Center(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.45),
                        shape: BoxShape.circle,
                      ),
                      child: const Padding(
                        padding: EdgeInsets.all(SolSpace.md),
                        child: Icon(
                          Symbols.play_arrow_rounded,
                          size: 40,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The placeholder while a video stream is being resolved and opened.
class VideoLoading extends StatelessWidget {
  const VideoLoading({super.key});

  @override
  Widget build(BuildContext context) {
    return const ColoredBox(
      color: Colors.black,
      child: Center(
        child: SizedBox(
          width: 28,
          height: 28,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
      ),
    );
  }
}
