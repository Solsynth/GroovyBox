import 'dart:ui';

import 'package:auto_route/auto_route.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:groovy_box/core/router.gr.dart';
import 'package:groovy_box/core/theme.dart';
import 'package:groovy_box/library/apple_adapter.dart';
import 'package:groovy_box/library/manual_matches.dart';
import 'package:groovy_box/library/models.dart';
import 'package:groovy_box/library/providers.dart';
import 'package:groovy_box/player/player.dart';
import 'package:groovy_box/pulsar/metadata.dart';
import 'package:groovy_box/pulsar/models.dart';
import 'package:groovy_box/pulsar/providers.dart';
import 'package:groovy_box/screens/albums.dart';
import 'package:groovy_box/widgets/artwork.dart';
import 'package:groovy_box/widgets/cached_image.dart';
import 'package:groovy_box/widgets/common.dart';
import 'package:groovy_box/widgets/entity_match_sheet.dart';
import 'package:groovy_box/widgets/entity_metadata.dart';
import 'package:groovy_box/widgets/format.dart';
import 'package:groovy_box/widgets/hover_horizontal_scroll_list.dart';
import 'package:groovy_box/widgets/playlist_detail_ui.dart';
import 'package:groovy_box/widgets/section.dart';
import 'package:groovy_box/widgets/sheet_scaffold.dart';
import 'package:groovy_box/widgets/song_menu.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

/// One artist, as every source that carries them describes them.
///
/// The page is addressed by [LibraryRef]: an artist id is native to its own
/// library, so there is no merged artist — only a merged list of artists, and
/// this page reads the one the row was tapped on. What the source says the
/// person recorded is what shows here; nothing is matched across sources by
/// name, because two libraries spelling a name the same way is a guess this
/// page has no business making.
///
/// Top tracks are the first album's songs in record order, capped: a track
/// listing the source does not provide is invented rather than asked for.
@RoutePage()
class ArtistDetailScreen extends ConsumerWidget {
  /// Which library the artist belongs to; artists are only unique per source.
  final String sourceId;
  final String artistId;
  final String? artistName;

  const ArtistDetailScreen({
    super.key,
    @PathParam('sourceId') required this.sourceId,
    @PathParam('artistId') required this.artistId,
    this.artistName,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final albums = ref.watch(
      artistAlbumsProvider((sourceId: sourceId, id: artistId)),
    );

    return albums.when(
      data: (list) => _Body(
        sourceId: sourceId,
        artistId: artistId,
        name: artistName,
        albums: list,
      ),
      // Loading and failure are still this page: the way back must not
      // disappear just because the source did not answer.
      loading: () => _statusPage(
        context,
        const Center(child: CircularProgressIndicator()),
      ),
      error: (error, _) => _statusPage(
        context,
        EmptyState(
          icon: Symbols.error_rounded,
          title: 'artistsDetailLoadError'.tr(),
          message: describeServerError(error),
          iconColor: Theme.of(context).colorScheme.error,
          action: FilledButton(
            onPressed: () => ref.invalidate(
              artistAlbumsProvider((sourceId: sourceId, id: artistId)),
            ),
            child: Text('commonTryAgain'.tr()),
          ),
        ),
      ),
    );
  }

  /// A page with no content yet keeps its top bar, so a failed or slow artist
  /// load is never a dead end.
  Widget _statusPage(BuildContext context, Widget child) {
    return Scaffold(
      body: ContentFrame(
        child: PageScrollView(
          slivers: [
            SliverToBoxAdapter(
              child: _ArtistTopBar(onBack: () => context.router.maybePop()),
            ),
            SliverFillRemaining(hasScrollBody: false, child: child),
          ],
        ),
      ),
    );
  }
}

/// The artist page's body: Apple Music-inspired ambient hero, latest release &
/// multi-column top songs, albums carousel, and artist metadata.
class _Body extends ConsumerStatefulWidget {
  final String sourceId;
  final String artistId;
  final String? name;
  final List<LibraryAlbum> albums;

  const _Body({
    required this.sourceId,
    required this.artistId,
    required this.name,
    required this.albums,
  });

  @override
  ConsumerState<_Body> createState() => _BodyState();
}

class _BodyState extends ConsumerState<_Body> {
  /// Songs of the first album that answered, as the page's top tracks.
  ///
  /// Held once loaded: a rebuild on every hero redraw must not re-ask the
  /// network for a list it already has. Reset whenever the first album changes
  /// (e.g. after switching the artist's manual match).
  List<LibrarySong>? _topTracks;
  String? _topTracksAlbumKey;

  /// Vertical scroll offset driving the ambient backdrop parallax without
  /// rebuilding the page's sliver tree.
  final _scrollOffset = ValueNotifier<double>(0.0);

  @override
  void dispose() {
    _scrollOffset.dispose();
    super.dispose();
  }

  /// The name the fleet is asked about. A library may spell an artist one
  /// way and MusicBrainz canonically another; the fleet resolves the name and
  /// caches the answer, so the page asks with what the library gave it.
  String? get _name => widget.name ?? _artistOf(widget.albums);

  static String? _artistOf(List<LibraryAlbum> albums) =>
      albums.map((album) => album.artist).whereType<String>().firstOrNull;

  /// Picks the artist's most recent release by year, falling back to the first
  /// listed album when no release years are available.
  static LibraryAlbum? _latestAlbum(List<LibraryAlbum> albums) {
    if (albums.isEmpty) return null;
    LibraryAlbum? latest;
    for (final album in albums) {
      if (latest == null) {
        latest = album;
      } else if (album.year != null &&
          (latest.year == null || album.year! > latest.year!)) {
        latest = album;
      }
    }
    return latest;
  }

  void _openAboutSheet(
    BuildContext context,
    String title,
    PulsarEntityMetadata profile,
  ) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => SheetScaffold(
        titleText: title,
        heightFactor: 0.72,
        child: ListView(
          padding: const EdgeInsets.only(bottom: SolSpace.xxl),
          children: [EntityOverview(metadata: profile)],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final matchedArtist = ref.watch(
      manualMatchesProvider.select(
        (state) =>
            state.artists[ManualMatches.artistKey(widget.sourceId, widget.artistId)],
      ),
    );
    final albums = widget.albums;
    final artist = matchedArtist?.name ?? _name;
    final wide = MediaQuery.sizeOf(context).width >= 768;

    // The artist's own picture, as the library that listed them draws it on
    // its card. Read from the list the page was opened from rather than
    // asked for again: it is already in memory, and a source that carries a
    // portrait here is the one case the fleet cannot answer for.
    final listed = ref
        .watch(libraryArtistsProvider)
        .value
        ?.where(
          (candidate) =>
              candidate.sourceId == widget.sourceId &&
              candidate.id == widget.artistId,
        )
        .firstOrNull;
    final fallbackAlbumArt = albums
        .where((album) => album.artId != null && album.artId!.isNotEmpty)
        .firstOrNull;
    final artId = matchedArtist?.artId ?? listed?.artId ?? fallbackAlbumArt?.artId;
    final artSourceId =
        matchedArtist?.coverSourceId ??
        listed?.coverSourceId ??
        fallbackAlbumArt?.sourceId ??
        widget.sourceId;
    final source = ref.watch(librarySourceByIdProvider)[widget.sourceId];
    final catalogId =
        source is AppleMusicSource && RegExp(r'^\d+$').hasMatch(widget.artistId)
        ? widget.artistId
        : null;
    final profileState = artist == null
        ? const AsyncValue<PulsarEntityMetadata?>.data(null)
        : ref.watch(
            pulsarArtistProfileProvider(
              artist,
              language: Localizations.localeOf(context).languageCode,
              catalogId: catalogId,
            ),
          );
    final profile = profileState.value;
    final portraitUrl = profile?.artworkUrl ?? profile?.imageUrl;
    final firstAlbumKey = albums.isEmpty
        ? null
        : '${albums.first.sourceId}\u0000${albums.first.id}';
    if (_topTracksAlbumKey != firstAlbumKey) {
      _topTracksAlbumKey = firstAlbumKey;
      _topTracks = null;
    }
    final topTracks = _topTracks ?? const <LibrarySong>[];
    if (_topTracks == null && albums.isNotEmpty) {
      final requestedKey = firstAlbumKey;
      ref
          .read(
            albumTracksProvider((
              album: (sourceId: albums.first.sourceId, id: albums.first.id),
              title: albums.first.name,
            )).future,
          )
          .then((songs) {
            if (mounted && _topTracksAlbumKey == requestedKey) {
              setState(() => _topTracks = songs.take(9).toList());
            }
          });
    }
    warmAlbumCovers(ref, albums);

    final latest = _latestAlbum(albums);
    final displayTitle =
        artist ?? widget.name ?? 'artistsDetailTitleFallback'.tr();
    final heroSubtitle = [
      if (profile?.subtitle != null && profile!.subtitle!.isNotEmpty)
        profile.subtitle!,
      if (profile?.lifespan != null) profile!.lifespan!,
    ].join('  ·  ');

    void openArtistMatch() {
      EntityMatchSheet.showArtist(
        context,
        target: (sourceId: widget.sourceId, id: widget.artistId),
        artistName: displayTitle,
        artId: artId,
        artworkUrl: portraitUrl,
      );
    }

    final topInset = MediaQuery.paddingOf(context).top;

    return Scaffold(
      body: Stack(
        children: [
          // Ambient blurred artwork wash behind the artist hero, extending
          // edge-to-edge into the top safe area with subtle scroll-linked
          // parallax and fade into the page surface.
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: (wide ? 480 : 400) + topInset,
            child: ValueListenableBuilder<double>(
              valueListenable: _scrollOffset,
              builder: (context, offset, child) {
                final clamped = offset.clamp(0.0, 360.0);
                final opacity = (1.0 - (clamped / 360.0) * 0.65).clamp(
                  0.0,
                  1.0,
                );
                return Transform.translate(
                  offset: Offset(0, -clamped * 0.25),
                  child: Opacity(opacity: opacity, child: child),
                );
              },
              child: _ArtistAmbientBackdrop(
                sourceId: artSourceId,
                artId: artId,
                artworkUrl: portraitUrl,
              ),
            ),
          ),
          ContentFrame(
            child: RefreshIndicator(
              edgeOffset: topInset,
              onRefresh: () async =>
                  ref.read(libraryArtistsProvider.notifier).refresh(),
              child: NotificationListener<ScrollNotification>(
                onNotification: (notification) {
                  if (notification.depth == 0 &&
                      notification.metrics.axis == Axis.vertical) {
                    _scrollOffset.value = notification.metrics.pixels;
                  }
                  return false;
                },
                child: PageScrollView(
                  slivers: [
                    SliverToBoxAdapter(
                      child: _ArtistTopBar(
                        onBack: () => context.router.maybePop(),
                      ),
                    ),
                    SliverToBoxAdapter(
                      child: _ArtistHero(
                        sourceId: artSourceId,
                        artId: artId,
                        artworkUrl: portraitUrl,
                        title: displayTitle,
                        subtitle: heroSubtitle.isEmpty ? null : heroSubtitle,
                        onPlay: topTracks.isEmpty
                            ? null
                            : () => ref
                                  .read(playbackProvider.notifier)
                                  .playQueue(topTracks),
                        onShuffle: topTracks.length > 1
                            ? () {
                                final notifier = ref.read(
                                  playbackProvider.notifier,
                                );
                                notifier.playQueue(topTracks);
                                notifier.setShuffle(true);
                              }
                            : null,
                        onInfo: profile?.prose != null
                            ? () => _openAboutSheet(
                                context,
                                displayTitle,
                                profile!,
                              )
                            : null,
                        onMatch: openArtistMatch,
                        matchActive: matchedArtist != null,
                      ),
                    ),
                    if (albums.isEmpty && topTracks.isEmpty)
                      SliverToBoxAdapter(
                        child: EmptyState(
                          compact: true,
                          icon: Symbols.artist,
                          title: 'artistsDetailEmptyTitle'.tr(),
                          message: 'artistsDetailEmptyMessage'.tr(),
                          action: FilledButton.tonalIcon(
                            onPressed: openArtistMatch,
                            icon: const Icon(Symbols.tune_rounded, size: 18),
                            label: Text('favouriteMatchTitle'.tr()),
                          ),
                        ),
                      )
                    else ...[
                      // Wide Apple Music bento row: Latest Release on the left,
                      // multi-column Top Songs carousel on the right.
                      if (wide && latest != null && topTracks.isNotEmpty)
                        SliverToBoxAdapter(
                          child: FadeSlideEntrance(
                            duration: const Duration(milliseconds: 440),
                            delayFraction: 0.26,
                            offsetY: 16,
                            child: Padding(
                              padding: const EdgeInsets.fromLTRB(
                                SolSpace.xxl,
                                SolSpace.lg,
                                SolSpace.xxl,
                                SolSpace.sm,
                              ),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  SizedBox(
                                    width: 320,
                                    child: _LatestReleaseSection(
                                      album: latest,
                                      onOpen: () => _openAlbum(context, latest),
                                    ),
                                  ),
                                  const SizedBox(width: SolSpace.xxl),
                                  Expanded(
                                    child: _TopSongsSection(
                                      songs: topTracks,
                                      horizontalPadding: 0,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        )
                      else ...[
                        if (latest != null)
                          SliverToBoxAdapter(
                            child: FadeSlideEntrance(
                              duration: const Duration(milliseconds: 420),
                              delayFraction: 0.24,
                              offsetY: 14,
                              child: Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  SolSpace.xxl,
                                  SolSpace.lg,
                                  SolSpace.xxl,
                                  0,
                                ),
                                child: _LatestReleaseSection(
                                  album: latest,
                                  onOpen: () => _openAlbum(context, latest),
                                ),
                              ),
                            ),
                          ),
                        if (topTracks.isNotEmpty)
                          SliverToBoxAdapter(
                            child: FadeSlideEntrance(
                              duration: const Duration(milliseconds: 460),
                              delayFraction: 0.30,
                              offsetY: 14,
                              child: Padding(
                                padding: const EdgeInsets.only(
                                  top: SolSpace.lg,
                                ),
                                child: _TopSongsSection(
                                  songs: topTracks,
                                  horizontalPadding: SolSpace.xxl,
                                ),
                              ),
                            ),
                          ),
                      ],
                      if (albums.isNotEmpty)
                        SliverToBoxAdapter(
                          child: SectionHeader(
                            title: 'artistsAlbums'.plural(albums.length),
                          ),
                        ),
                      if (albums.isNotEmpty)
                        SliverToBoxAdapter(
                          child: FadeSlideEntrance(
                            duration: const Duration(milliseconds: 480),
                            delayFraction: 0.34,
                            offsetY: 16,
                            child: SizedBox(
                              height: 244,
                              child: HoverHorizontalScrollList(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: SolSpace.xxl,
                                ),
                                separatorWidth: SolSpace.md,
                                itemCount: albums.length,
                                itemBuilder: (context, index) => SizedBox(
                                  width: 172,
                                  child: AlbumCard(
                                    album: albums[index],
                                    onTap: () =>
                                        _openAlbum(context, albums[index]),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                    if (profile != null)
                      SliverToBoxAdapter(
                        child: EntityOverview(
                          metadata: profile,
                          // The hero's subtitle already carries the lifespan.
                          showLifespan: false,
                        ),
                      )
                    else if (profileState.isLoading && albums.isNotEmpty)
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(
                            SolSpace.xxl,
                            SolSpace.md,
                            SolSpace.xxl,
                            SolSpace.sm,
                          ),
                          child: Text(
                            'artistsBioLoading'.tr(),
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(
                                  color: Theme.of(context)
                                      .colorScheme
                                      .onSurfaceVariant,
                                ),
                          ),
                        ),
                      ),
                    if (profile != null && profile.albums.isNotEmpty)
                      SliverToBoxAdapter(
                        child: _Discography(
                          albums: profile.albums,
                          known: albums.map((album) => album.name).toSet(),
                          total: profile.releaseGroupCount,
                          artist: artist,
                        ),
                      ),
                    if (artist != null)
                      SliverToBoxAdapter(child: _FleetSection(name: artist)),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _openAlbum(BuildContext context, LibraryAlbum album) {
    context.router.push(
      AlbumDetailRoute(
        sourceId: album.sourceId,
        albumId: album.id,
        albumName: album.name,
      ),
    );
  }
}

/// Blurred ambient artwork wash behind the artist hero that smoothly melts
/// into the scaffold's surface color.
class _ArtistAmbientBackdrop extends StatelessWidget {
  final String? sourceId;
  final String? artId;
  final String? artworkUrl;

  const _ArtistAmbientBackdrop({this.sourceId, this.artId, this.artworkUrl});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final hasUrl = artworkUrl != null && artworkUrl!.isNotEmpty;
    final hasArt = artId != null && artId!.isNotEmpty;

    return IgnorePointer(
      child: RepaintBoundary(
        child: ClipRect(
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (hasUrl || hasArt)
                ImageFiltered(
                  imageFilter: ImageFilter.blur(sigmaX: 65, sigmaY: 65),
                  child: Transform.scale(
                    scale: 1.25,
                    child: hasUrl
                        ? CachedNetworkImage(
                            url: artworkUrl!,
                            pixelSize: 256,
                            fit: BoxFit.cover,
                            errorBuilder: (_, _, _) => const SizedBox.shrink(),
                          )
                        : LibraryArtwork(
                            sourceId: sourceId,
                            artId: artId,
                            radius: 0,
                            pixelSize: 256,
                            fallbackIcon: Symbols.person_rounded,
                          ),
                  ),
                )
              else
                DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: RadialGradient(
                      center: const Alignment(0, -0.35),
                      radius: 1.1,
                      colors: [
                        colorScheme.primary.withValues(alpha: 0.16),
                        colorScheme.surface.withValues(alpha: 0.0),
                      ],
                    ),
                  ),
                ),
              // Vertical gradient scrim ensures legibility over bright covers
              // and creates a seamless transition into the page background.
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    stops: const [0.0, 0.55, 1.0],
                    colors: [
                      colorScheme.surface.withValues(alpha: 0.36),
                      colorScheme.surface.withValues(alpha: 0.72),
                      colorScheme.surface,
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Top navigation row with a translucent circular back button matching Apple
/// Music's artist page chrome.
class _ArtistTopBar extends StatelessWidget {
  final VoidCallback onBack;

  const _ArtistTopBar({required this.onBack});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        SolSpace.lg,
        SolSpace.md,
        SolSpace.lg,
        0,
      ),
      child: Row(
        children: [
          IconButton(
            tooltip: 'commonBack'.tr(),
            onPressed: onBack,
            style: IconButton.styleFrom(
              backgroundColor: colorScheme.surfaceContainerHigh.withValues(
                alpha: 0.55,
              ),
              foregroundColor: colorScheme.onSurface,
              fixedSize: const Size(38, 38),
            ),
            icon: const Icon(Symbols.chevron_left_rounded, size: 22),
          ),
        ],
      ),
    );
  }
}

/// Centered Apple Music-style artist hero: large circular portrait, bold name,
/// optional subtitle, and centered circular action buttons.
class _ArtistHero extends StatelessWidget {
  final String? sourceId;
  final String? artId;
  final String? artworkUrl;
  final String title;
  final String? subtitle;
  final VoidCallback? onPlay;
  final VoidCallback? onShuffle;
  final VoidCallback? onInfo;
  final VoidCallback? onMatch;
  final bool matchActive;

  const _ArtistHero({
    required this.title,
    this.sourceId,
    this.artId,
    this.artworkUrl,
    this.subtitle,
    this.onPlay,
    this.onShuffle,
    this.onInfo,
    this.onMatch,
    this.matchActive = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final wide = MediaQuery.sizeOf(context).width >= 768;
    final avatarSize = wide ? 152.0 : 128.0;
    final hasUrl = artworkUrl != null && artworkUrl!.isNotEmpty;

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        SolSpace.xxl,
        SolSpace.sm,
        SolSpace.xxl,
        SolSpace.md,
      ),
      child: Column(
        children: [
          FadeSlideEntrance(
            duration: const Duration(milliseconds: 380),
            offsetY: 12,
            beginScale: 0.9,
            child: Container(
              width: avatarSize,
              height: avatarSize,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: colorScheme.outlineVariant.withValues(alpha: 0.25),
                  width: 0.8,
                ),
                boxShadow: [
                  BoxShadow(
                    color: colorScheme.shadow.withValues(alpha: 0.28),
                    blurRadius: 28,
                    offset: const Offset(0, 12),
                  ),
                ],
              ),
              child: ClipOval(
                child: hasUrl
                    ? CachedNetworkImage(
                        url: artworkUrl!,
                        size: avatarSize,
                        fit: BoxFit.cover,
                        placeholder: _avatarFallback(context, avatarSize),
                        errorBuilder: (_, _, _) =>
                            _avatarFallback(context, avatarSize),
                      )
                    : LibraryArtwork(
                        sourceId: sourceId,
                        artId: artId,
                        size: avatarSize,
                        radius: avatarSize / 2,
                        fallbackIcon: Symbols.person_rounded,
                      ),
              ),
            ),
          ),
          const SizedBox(height: SolSpace.lg),
          FadeSlideEntrance(
            duration: const Duration(milliseconds: 400),
            delayFraction: 0.14,
            offsetY: 12,
            child: Column(
              children: [
                Text(
                  title,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style:
                      (wide
                              ? theme.textTheme.displaySmall
                              : theme.textTheme.headlineMedium)
                          ?.copyWith(
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.6,
                            height: 1.12,
                          ),
                ),
                if (subtitle != null && subtitle!.isNotEmpty) ...[
                  const SizedBox(height: SolSpace.xs),
                  Text(
                    subtitle!,
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (onPlay != null ||
              onShuffle != null ||
              onInfo != null ||
              onMatch != null) ...[
            const SizedBox(height: SolSpace.lg),
            FadeSlideEntrance(
              duration: const Duration(milliseconds: 420),
              delayFraction: 0.22,
              offsetY: 10,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (onInfo != null) ...[
                    _HeroCircleButton(
                      tooltip: 'artistsInfoTooltip'.tr(),
                      icon: Symbols.info_rounded,
                      onPressed: onInfo,
                    ),
                    const SizedBox(width: SolSpace.lg),
                  ],
                  if (onPlay != null)
                    InteractiveScale(
                      hoverScale: 1.06,
                      pressScale: 0.93,
                      child: Tooltip(
                        message: 'artistsPlayTop'.tr(),
                        child: Material(
                          color: colorScheme.onSurface,
                          shape: const CircleBorder(),
                          elevation: 4,
                          shadowColor: colorScheme.shadow.withValues(
                            alpha: 0.3,
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: InkWell(
                            onTap: onPlay,
                            child: SizedBox(
                              width: 56,
                              height: 56,
                              child: Icon(
                                Symbols.play_arrow_rounded,
                                size: 32,
                                fill: 1,
                                color: colorScheme.surface,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  if (onShuffle != null) ...[
                    const SizedBox(width: SolSpace.lg),
                    _HeroCircleButton(
                      tooltip: 'libraryShuffle'.tr(),
                      icon: Symbols.shuffle_rounded,
                      onPressed: onShuffle,
                    ),
                  ],
                  if (onMatch != null) ...[
                    if (onPlay != null || onShuffle != null || onInfo != null)
                      const SizedBox(width: SolSpace.lg),
                    _HeroCircleButton(
                      tooltip: 'favouriteMatchTitle'.tr(),
                      icon: Symbols.tune_rounded,
                      active: matchActive,
                      onPressed: onMatch,
                    ),
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _avatarFallback(BuildContext context, double size) {
    final colorScheme = Theme.of(context).colorScheme;
    return ColoredBox(
      color: colorScheme.surfaceContainerHigh,
      child: Icon(
        Symbols.person_rounded,
        size: size * 0.42,
        color: colorScheme.onSurfaceVariant,
      ),
    );
  }
}

class _HeroCircleButton extends StatelessWidget {
  final String tooltip;
  final IconData icon;
  final VoidCallback? onPressed;
  final bool active;

  const _HeroCircleButton({
    required this.tooltip,
    required this.icon,
    required this.onPressed,
    this.active = false,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return InteractiveScale(
      enabled: onPressed != null,
      child: IconButton(
        tooltip: tooltip,
        onPressed: onPressed,
        style: IconButton.styleFrom(
          backgroundColor: active
              ? colorScheme.primaryContainer.withValues(alpha: 0.85)
              : colorScheme.surfaceContainerHigh.withValues(alpha: 0.65),
          foregroundColor: active
              ? colorScheme.onPrimaryContainer
              : colorScheme.onSurface,
          fixedSize: const Size(42, 42),
        ),
        icon: Icon(icon, size: 20),
      ),
    );
  }
}

/// Apple Music-style "Latest Release" showcase card with hover lift.
class _LatestReleaseSection extends StatefulWidget {
  final LibraryAlbum album;
  final VoidCallback onOpen;

  const _LatestReleaseSection({required this.album, required this.onOpen});

  @override
  State<_LatestReleaseSection> createState() => _LatestReleaseSectionState();
}

class _LatestReleaseSectionState extends State<_LatestReleaseSection> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final album = widget.album;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          'artistsLatestRelease'.tr(),
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w800,
            letterSpacing: -0.2,
          ),
        ),
        const SizedBox(height: SolSpace.md),
        MouseRegion(
          onEnter: (_) => setState(() => _hovered = true),
          onExit: (_) => setState(() => _hovered = false),
          child: InkWell(
            onTap: widget.onOpen,
            borderRadius: BorderRadius.circular(SolRadius.md),
            hoverColor: Colors.transparent,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                AnimatedScale(
                  scale: _hovered ? 1.025 : 1.0,
                  duration: const Duration(milliseconds: 200),
                  curve: Curves.easeOutCubic,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    curve: Curves.easeOutCubic,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(SolRadius.sm),
                      border: Border.all(
                        color: colorScheme.outlineVariant.withValues(
                          alpha: 0.25,
                        ),
                        width: 0.5,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: colorScheme.shadow.withValues(
                            alpha: _hovered ? 0.3 : 0.18,
                          ),
                          blurRadius: _hovered ? 22 : 16,
                          offset: Offset(0, _hovered ? 10 : 6),
                        ),
                      ],
                    ),
                    child: LibraryArtwork(
                      sourceId: album.sourceId,
                      artId: album.artId,
                      size: 132,
                      radius: SolRadius.sm,
                      fallbackIcon: Symbols.album,
                    ),
                  ),
                ),
                const SizedBox(width: SolSpace.lg),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (album.year != null) ...[
                        Text(
                          '${album.year}',
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 2),
                      ],
                      Text(
                        album.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                          height: 1.25,
                        ),
                      ),
                      if (album.songCount != null) ...[
                        const SizedBox(height: SolSpace.xs),
                        Text(
                          'playlistsTrackCount'.plural(album.songCount!),
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                      const SizedBox(height: SolSpace.sm),
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 180),
                        curve: Curves.easeOutCubic,
                        width: 32,
                        height: 32,
                        decoration: BoxDecoration(
                          color: _hovered
                              ? colorScheme.onSurface
                              : colorScheme.surfaceContainerHigh.withValues(
                                  alpha: 0.78,
                                ),
                          shape: BoxShape.circle,
                        ),
                        child: AnimatedSlide(
                          offset: _hovered
                              ? const Offset(0.08, 0)
                              : Offset.zero,
                          duration: const Duration(milliseconds: 180),
                          curve: Curves.easeOutCubic,
                          child: Icon(
                            Symbols.chevron_right_rounded,
                            size: 20,
                            color: _hovered
                                ? colorScheme.surface
                                : colorScheme.onSurface,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// Apple Music-style "Top Songs" multi-column horizontal grid (3 songs per
/// column).
class _TopSongsSection extends StatelessWidget {
  final List<LibrarySong> songs;
  final double horizontalPadding;

  const _TopSongsSection({
    required this.songs,
    required this.horizontalPadding,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    const rowsPerColumn = 3;
    final columnCount = (songs.length + rowsPerColumn - 1) ~/ rowsPerColumn;
    // Each row is 60px tall (44px artwork + padding).
    final visibleRows = songs.length < rowsPerColumn
        ? songs.length
        : rowsPerColumn;
    final gridHeight = visibleRows * 60.0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: EdgeInsets.symmetric(horizontal: horizontalPadding),
          child: Text(
            'artistsTopTracks'.tr(),
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w800,
              letterSpacing: -0.2,
            ),
          ),
        ),
        const SizedBox(height: SolSpace.sm),
        SizedBox(
          height: gridHeight,
          child: HoverHorizontalScrollList(
            padding: EdgeInsets.symmetric(horizontal: horizontalPadding),
            separatorWidth: SolSpace.xl,
            itemCount: columnCount,
            itemBuilder: (context, colIndex) {
              final start = colIndex * rowsPerColumn;
              final end = (start + rowsPerColumn).clamp(0, songs.length);
              return SizedBox(
                width: 296,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (var i = start; i < end; i++)
                      _CompactTopSongRow(
                        song: songs[i],
                        queue: songs,
                        queueIndex: i,
                      ),
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

/// One compact row inside the artist page's multi-column Top Songs grid.
class _CompactTopSongRow extends ConsumerStatefulWidget {
  final LibrarySong song;
  final List<LibrarySong> queue;
  final int queueIndex;

  const _CompactTopSongRow({
    required this.song,
    required this.queue,
    required this.queueIndex,
  });

  @override
  ConsumerState<_CompactTopSongRow> createState() => _CompactTopSongRowState();
}

class _CompactTopSongRowState extends ConsumerState<_CompactTopSongRow> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final song = widget.song;
    final selected = ref.watch(
      playbackProvider.select((state) => state.isCurrentSong(song)),
    );
    final config = SongMenuConfig(
      queue: widget.queue,
      queueIndex: widget.queueIndex,
    );
    final subtitle = [
      if (song.album != null && song.album!.isNotEmpty) song.album!,
      if (song.year != null) '${song.year}',
    ].join(' · ');

    final row = MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: () => ref
              .read(playbackProvider.notifier)
              .playQueue(widget.queue, startIndex: widget.queueIndex),
          borderRadius: BorderRadius.circular(SolRadius.sm),
          hoverColor: Colors.transparent,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            curve: Curves.easeOutCubic,
            height: 60,
            padding: const EdgeInsets.symmetric(horizontal: SolSpace.xs),
            decoration: BoxDecoration(
              color: selected
                  ? colorScheme.secondaryContainer.withValues(alpha: 0.55)
                  : _hovered
                  ? colorScheme.surfaceContainerHigh.withValues(alpha: 0.45)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(SolRadius.sm),
            ),
            child: Row(
              children: [
                LibraryArtwork(
                  sourceId: song.sourceId,
                  artId: song.artId,
                  size: 44,
                  radius: SolRadius.xs,
                ),
                const SizedBox(width: SolSpace.md),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        song.playing.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                          color: selected
                              ? colorScheme.onSecondaryContainer
                              : colorScheme.onSurface,
                        ),
                      ),
                      Text(
                        subtitle.isEmpty
                            ? (song.artist ?? 'commonUnknownArtist'.tr())
                            : subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: selected
                              ? colorScheme.onSecondaryContainer.withValues(
                                  alpha: 0.8,
                                )
                              : colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                SongMoreMenuButton(song: song, config: config),
              ],
            ),
          ),
        ),
      ),
    );
    return SongContextMenu(song: song, config: config, child: row);
  }
}

/// What the fleet holds for this artist that this device cannot see: the
/// catalog entries the app pushed from every signed-in device.
class _FleetSection extends ConsumerWidget {
  final String name;

  const _FleetSection({required this.name});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final signedIn = ref.watch(
      pulsarSessionProvider.select((session) => session.value != null),
    );
    if (!signedIn) return const SizedBox.shrink();
    final metadata = ref.watch(pulsarArtistMetadataProvider(name));
    return metadata.when(
      data: (metadata) {
        final pushed = [
          for (final item in metadata?.catalog ?? const <CatalogItem>[])
            if (item.provider == pulsarProviderKey) item,
        ];
        if (pushed.isEmpty) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.only(top: SolSpace.xl),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SectionHeader(title: 'artistsFleetHeader'.tr()),
              for (final item in pushed)
                ListTile(
                  leading: item.artworkUrl == null
                      ? null
                      : ClipRRect(
                          borderRadius: BorderRadius.circular(SolRadius.sm),
                          child: CachedNetworkImage(
                            url: item.artworkUrl,
                            size: 44,
                            width: 44,
                            height: 44,
                            fit: BoxFit.cover,
                            errorBuilder: (_, _, _) =>
                                const SizedBox(width: 44, height: 44),
                          ),
                        ),
                  title: Text(
                    item.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: item.caption == null
                      ? null
                      : Text(
                          item.caption!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                  trailing: item.durationSeconds == null
                      ? null
                      : Text(
                          formatDuration(
                            Duration(seconds: item.durationSeconds!),
                          ),
                          style: Theme.of(context).textTheme.labelSmall
                              ?.copyWith(
                                color: Theme.of(context)
                                    .colorScheme
                                    .onSurfaceVariant,
                              ),
                        ),
                ),
            ],
          ),
        );
      },
      loading: () => const SizedBox.shrink(),
      error: (_, _) => const SizedBox.shrink(),
    );
  }
}

/// The artist's records as the fleet knows them, completed against what this
/// device's libraries already list.
class _Discography extends StatelessWidget {
  final List<PulsarAlbumSummary> albums;
  final Set<String> known;
  final int total;
  final String? artist;

  const _Discography({
    required this.albums,
    required this.known,
    required this.total,
    this.artist,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final missing = albums
        .where(
          (album) => !known.any(
            (title) => title.toLowerCase() == album.title.toLowerCase(),
          ),
        )
        .toList();
    if (missing.isEmpty) return const SizedBox.shrink();
    final count = total > albums.length ? total : albums.length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeader(
          title: 'artistsDiscography'.tr(),
          trailing: Text(
            'artistsDiscographyCount'.plural(count),
            style: theme.textTheme.labelMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
        SizedBox(
          height: 200,
          child: HoverHorizontalScrollList(
            padding: const EdgeInsets.symmetric(horizontal: SolSpace.xxl),
            separatorWidth: SolSpace.md,
            itemCount: missing.length,
            itemBuilder: (context, index) =>
                _DiscographyTile(album: missing[index], artist: artist),
          ),
        ),
      ],
    );
  }
}

/// One record the fleet knows and the libraries here do not: cover, title,
/// year, and a way in when the record can be found.
class _DiscographyTile extends ConsumerStatefulWidget {
  final PulsarAlbumSummary album;
  final String? artist;

  const _DiscographyTile({required this.album, this.artist});

  @override
  ConsumerState<_DiscographyTile> createState() => _DiscographyTileState();
}

class _DiscographyTileState extends ConsumerState<_DiscographyTile> {
  bool _opening = false;

  Future<void> _open() async {
    if (_opening) return;
    setState(() => _opening = true);
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      final album = await ref.read(
        discoveredAlbumProvider((
          title: widget.album.title,
          artist: widget.artist,
        )).future,
      );
      if (!mounted) return;
      if (album == null) {
        messenger?.showSnackBar(
          SnackBar(content: Text('artistsRecordUnavailable'.tr())),
        );
        return;
      }
      context.router.push(
        AlbumDetailRoute(
          sourceId: album.sourceId,
          albumId: album.id,
          albumName: album.name,
        ),
      );
    } finally {
      if (mounted) setState(() => _opening = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final album = widget.album;
    final art = album.artworkUrl;
    return SizedBox(
      width: 150,
      child: InkWell(
        onTap: _open,
        borderRadius: SolRadius.cardRadius,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: AspectRatio(
                aspectRatio: 1,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(SolRadius.sm),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      if (art == null)
                        ColoredBox(
                          color: theme.colorScheme.surfaceContainerHigh,
                          child: Icon(
                            Symbols.album,
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        )
                      else
                        CachedNetworkImage(
                          url: art,
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) => ColoredBox(
                            color: theme.colorScheme.surfaceContainerHigh,
                            child: Icon(
                              Symbols.album,
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      if (_opening)
                        ColoredBox(
                          color: theme.colorScheme.scrim.withValues(
                            alpha: 0.35,
                          ),
                          child: const Center(
                            child: SizedBox.square(
                              dimension: 22,
                              child: CircularProgressIndicator(
                                strokeWidth: 2.4,
                              ),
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
              album.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            Text(
              [
                if (album.year != null) '${album.year}',
                if (album.type != null) album.type!.toLowerCase(),
              ].join('  ·  '),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
