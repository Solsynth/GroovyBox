import 'package:easy_localization/easy_localization.dart';
import 'package:groovy_box/core/theme.dart';
import 'package:groovy_box/library/models.dart';
import 'package:groovy_box/pulsar/providers.dart';
import 'package:groovy_box/widgets/artwork.dart';
import 'package:groovy_box/widgets/cached_image.dart';
import 'package:groovy_box/widgets/collection_menu.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

/// An artist as a card: the source's art when it has one, Apple Music /
/// Pulsar fallback portrait when it does not, a person-shaped fallback while
/// loading or unavailable, and the name under it.
///
/// The grid card the album half uses, at the same size: three halves of one
/// collection should not read as three designs.
class ArtistCard extends ConsumerStatefulWidget {
  final LibraryArtist artist;
  final VoidCallback onTap;

  /// A stored portrait URL for a favourite artist, used when the card has no
  /// library art handle of its own.
  final String? artworkUrl;

  const ArtistCard({
    super.key,
    required this.artist,
    required this.onTap,
    this.artworkUrl,
  });

  @override
  ConsumerState<ArtistCard> createState() => _ArtistCardState();
}

class _ArtistCardState extends ConsumerState<ArtistCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final hasOwnArt =
        widget.artist.artId != null && widget.artist.artId!.isNotEmpty;
    final fallbackUrl = hasOwnArt
        ? null
        : (widget.artworkUrl ??
              ref
                  .watch(artistFallbackArtworkProvider(widget.artist.name))
                  .value);
    return CollectionContextMenu(
      sections: () => buildArtistMenuSections(context, widget.artist),
      child: MouseRegion(
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: InkWell(
          onTap: widget.onTap,
          borderRadius: SolRadius.cardRadius,
          child: Padding(
            padding: const EdgeInsets.all(SolSpace.xs),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Flexible(
                  child: AspectRatio(
                    aspectRatio: 1,
                    child: AnimatedScale(
                      scale: _hovered ? 1.02 : 1,
                      duration: const Duration(milliseconds: 180),
                      curve: Curves.easeOutCubic,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(SolRadius.md),
                          boxShadow: _hovered
                              ? [
                                  BoxShadow(
                                    color: theme.colorScheme.shadow.withValues(
                                      alpha: 0.18,
                                    ),
                                    blurRadius: 18,
                                    offset: const Offset(0, 8),
                                  ),
                                ]
                              : null,
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(SolRadius.md),
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              // Person-shaped placeholder, always painted: the
                              // artwork covers it when the source has one, so a
                              // missing cover reads as a portrait, not a hole.
                              ColoredBox(
                                color:
                                    theme.colorScheme.surfaceContainerHighest,
                                child: Icon(
                                  Symbols.person_rounded,
                                  size: 48,
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                              if (hasOwnArt)
                                LibraryArtwork(
                                  // A borrowed cover is resolved through the
                                  // library that minted its handle; the artist's
                                  // own source may never have seen the picture.
                                  sourceId: widget.artist.coverSourceId,
                                  artId: widget.artist.artId,
                                  radius: 0,
                                  fallbackIcon: Symbols.person_rounded,
                                )
                              else if (fallbackUrl != null &&
                                  fallbackUrl.isNotEmpty)
                                CachedNetworkImage(
                                  url: fallbackUrl,
                                  fit: BoxFit.cover,
                                  errorBuilder: (_, _, _) =>
                                      const SizedBox.shrink(),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: SolSpace.sm),
                Text(
                  widget.artist.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (widget.artist.albumCount != null)
                  Text(
                    'artistsAlbums'.plural(widget.artist.albumCount!),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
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
