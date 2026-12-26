import 'package:easy_localization/easy_localization.dart';
import 'package:groovy_box/core/theme.dart';
import 'package:groovy_box/library/models.dart';
import 'package:groovy_box/pulsar/providers.dart';
import 'package:groovy_box/widgets/artwork.dart';
import 'package:groovy_box/widgets/cached_image.dart';
import 'package:groovy_box/widgets/common.dart';
import 'package:groovy_box/widgets/collection_menu.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

/// Shared album cover card, used by the library grid and the dashboard shelf.
///
/// The cover lifts on hover instead of drawing a border: on a grid of
/// artwork, a hairline around every tile is noise, and motion is the cheapest
/// way to say "this is a target".
class AlbumCard extends ConsumerStatefulWidget {
  final LibraryAlbum album;

  /// A cover URL for an album whose heart only remembers the URL, such as a
  /// favourite synced from another device before the library's own art handle
  /// was resolved. Used when [LibraryAlbum.artId] is absent.
  final String? artworkUrl;
  final VoidCallback onTap;

  /// Pixels every album tile asks for.
  ///
  /// The grid caps a tile at 200 logical pixels, so 640 stays sharp through a
  /// 3x screen — and, because every album grid asks for the same size,
  /// [warmAlbumCovers] can warm exactly the entry the tile will read instead
  /// of guessing from each window's layout.
  static const int coverPixels = 640;

  const AlbumCard({
    super.key,
    required this.album,
    required this.onTap,
    this.artworkUrl,
  });

  @override
  ConsumerState<AlbumCard> createState() => _AlbumCardState();
}

class _AlbumCardState extends ConsumerState<AlbumCard> {
  bool _hovered = false;
  bool _playing = false;

  Future<void> _play() async {
    if (_playing) return;
    setState(() => _playing = true);
    final container = ProviderScope.containerOf(context, listen: false);
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      final started = await playAlbumNow(widget.album, container);
      if (!started && mounted) {
        messenger?.showSnackBar(SnackBar(content: Text('albumPlayEmpty'.tr())));
      }
    } catch (error) {
      if (mounted) {
        messenger?.showSnackBar(
          SnackBar(content: Text(describeServerError(error))),
        );
      }
    } finally {
      if (mounted) setState(() => _playing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final hasOwnArt =
        widget.album.artId != null && widget.album.artId!.isNotEmpty;
    final remoteArt = widget.artworkUrl;
    final hasRemoteArt = remoteArt != null && remoteArt.isNotEmpty;
    final fallbackUrl = hasOwnArt || hasRemoteArt
        ? null
        : ref
              .watch(
                albumFallbackArtworkProvider(
                  title: widget.album.name,
                  artist: widget.album.artist,
                ),
              )
              .value;
    return CollectionContextMenu(
      sections: () => buildAlbumMenuSections(context, widget.album),
      child: MouseRegion(
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: InkWell(
          onTap: widget.onTap,
          borderRadius: BorderRadius.circular(SolRadius.sm),
          hoverColor: Colors.transparent,
          child: Padding(
            padding: const EdgeInsets.all(SolSpace.xs),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Flexible(
                  child: AspectRatio(
                    aspectRatio: 1,
                    child: HoverCover(
                      hovered: _hovered,
                      showPlayOverlay: false,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          if (hasOwnArt)
                            LibraryArtwork(
                              sourceId: widget.album.sourceId,
                              artId: widget.album.artId,
                              pixelSize: AlbumCard.coverPixels,
                              radius: 0,
                              fallbackIcon: Symbols.album,
                            )
                          else if (hasRemoteArt)
                            CachedNetworkImage(
                              url: remoteArt,
                              pixelSize: AlbumCard.coverPixels,
                              fit: BoxFit.cover,
                              placeholder: ColoredBox(
                                color:
                                    theme.colorScheme.surfaceContainerHighest,
                                child: Center(
                                  child: Icon(
                                    Symbols.album,
                                    size: 48,
                                    color: theme.colorScheme.onSurfaceVariant
                                        .withValues(alpha: 0.7),
                                  ),
                                ),
                              ),
                              errorBuilder: (_, _, _) => ColoredBox(
                                color:
                                    theme.colorScheme.surfaceContainerHighest,
                                child: Center(
                                  child: Icon(
                                    Symbols.album,
                                    size: 48,
                                    color: theme.colorScheme.onSurfaceVariant
                                        .withValues(alpha: 0.7),
                                  ),
                                ),
                              ),
                            )
                          else if (fallbackUrl != null &&
                              fallbackUrl.isNotEmpty) ...[
                            ColoredBox(
                              color: theme.colorScheme.surfaceContainerHighest,
                              child: Center(
                                child: Icon(
                                  Symbols.album,
                                  size: 48,
                                  color: theme.colorScheme.onSurfaceVariant
                                      .withValues(alpha: 0.7),
                                ),
                              ),
                            ),
                            CachedNetworkImage(
                              url: fallbackUrl,
                              pixelSize: AlbumCard.coverPixels,
                              fit: BoxFit.cover,
                              errorBuilder: (_, _, _) =>
                                  const SizedBox.shrink(),
                            ),
                          ] else
                            LibraryArtwork(
                              sourceId: widget.album.sourceId,
                              artId: widget.album.artId,
                              pixelSize: AlbumCard.coverPixels,
                              radius: 0,
                              fallbackIcon: Symbols.album,
                            ),
                          Positioned(
                            right: SolSpace.sm,
                            bottom: SolSpace.sm,
                            child: IconButton(
                              tooltip: 'commonPlay'.tr(),
                              onPressed: _playing ? null : _play,
                              style: IconButton.styleFrom(
                                backgroundColor: Colors.black.withValues(
                                  alpha: 0.58,
                                ),
                                disabledBackgroundColor: Colors.black
                                    .withValues(alpha: 0.58),
                                foregroundColor: Colors.white,
                                disabledForegroundColor: Colors.white,
                                fixedSize: const Size.square(32),
                                minimumSize: const Size.square(32),
                                maximumSize: const Size.square(32),
                                padding: EdgeInsets.zero,
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              ),
                              icon: _playing
                                  ? const SizedBox.square(
                                      dimension: 16,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: Colors.white,
                                      ),
                                    )
                                  : const Icon(
                                      Symbols.play_arrow_rounded,
                                      size: 20,
                                      fill: 1,
                                    ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: SolSpace.sm),
                Text(
                  widget.album.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                    height: 1.25,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  widget.album.artist ?? 'commonUnknownArtist'.tr(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                    height: 1.25,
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

/// Starts fetching the covers of an album grid before its tiles are built.
///
/// The grid is lazy, so only the visible rows would otherwise ask the cache.
/// The page already holds the whole list, and warming it at [AlbumCard]'s own
/// pixel size means a scroll finds files rather than placeholders.
void warmAlbumCovers(WidgetRef ref, Iterable<LibraryAlbum> albums) {
  warmArtwork(
    ref,
    albums.map((album) => (sourceId: album.sourceId, artId: album.artId)),
    size: AlbumCard.coverPixels,
  );
}
