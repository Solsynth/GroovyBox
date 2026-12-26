import 'dart:math' as math;
import 'dart:ui';

import 'package:auto_route/auto_route.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:groovy_box/core/dashboard_layout.dart';
import 'package:groovy_box/core/responsive.dart';
import 'package:groovy_box/core/router.gr.dart';
import 'package:groovy_box/core/theme.dart';
import 'package:groovy_box/library/local_import.dart';
import 'package:groovy_box/library/models.dart';
import 'package:groovy_box/library/providers.dart';
import 'package:groovy_box/library/source.dart';
import 'package:groovy_box/library/track_filter.dart';
import 'package:groovy_box/library/track_identity.dart';
import 'package:groovy_box/core/app.dart';
import 'package:groovy_box/player/player.dart';
import 'package:groovy_box/pulsar/providers.dart';
import 'package:groovy_box/widgets/album_card.dart';
import 'package:groovy_box/widgets/artwork.dart';
import 'package:groovy_box/widgets/common.dart';
import 'package:groovy_box/widgets/hover_horizontal_scroll_list.dart';
import 'package:groovy_box/widgets/song_menu.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

/// One section the dashboard can show: its name, its mark, and the library
/// that provided it.
///
/// The catalog is what the page and the customize sheet agree on — the page
/// attaches the content, the sheet arranges the names — so a section is
/// spelled once rather than in both places. A pinned playlist is a section
/// too; [pin] names the playlist its shelf reads.
class DashboardShelf {
  final String title;
  final IconData icon;

  /// The library that provided the content, named in a small line under the
  /// title. Null for a shelf the page assembles from every library, where a
  /// name would claim one source for another's songs.
  final String? source;

  /// False for a shelf that has nothing to show right now: the name would
  /// introduce an empty space. Still listed in the customize sheet, so the
  /// user can see it and turn it back on later.
  final bool visible;

  /// Set when this section is a playlist the user pinned.
  final DashboardPin? pin;

  const DashboardShelf({
    required this.title,
    required this.icon,
    this.source,
    this.visible = true,
    this.pin,
  });
}

/// The sections the dashboard can show right now, before the user's
/// arrangement decides where.
///
/// The content is not here: each shelf's body is the page's own action (a
/// shuffle, a see-all, a queue), and the page and the customize sheet share
/// the catalog rather than a copy of the page.
///
/// Keyed on the locale: `tr()` reads easy_localization's process-wide
/// singleton, which does not notify providers, so a map cached under one key
/// would keep the first language after a switch.
final dashboardSectionsProvider =
    Provider.family<Map<String, DashboardShelf>, String>((ref, language) {
      final randomSongs = ref.watch(randomSongsProvider);
      final recentAlbums = ref.watch(recentAlbumsProvider);
      final friends = ref.watch(friendListeningFeedProvider);
      final friendsRecent = ref.watch(friendsRecentPlaysProvider);
      final curated = ref.watch(landingShelvesProvider);
      final shuffle = ref.watch(shufflePlanProvider);
      final layout = ref.watch(dashboardLayoutProvider);
      final sources = ref.watch(librarySourceByIdProvider);
      final everyLibrary = 'dashboardSourceEveryLibrary'.tr();

      // Filter out NetEase playlist-only shelves and chart/榜单 shelves from
      // any provider, then interleave curated shelves round-robin across
      // providers so each provider's entries are naturally mixed.
      final bySource = <String, List<LandingShelf>>{};
      for (final shelf in curated.value ?? const <LandingShelf>[]) {
        final kind = sources[shelf.sourceId]?.kind;
        if (kind == LibraryKind.netease &&
            shelf.playlists.isNotEmpty &&
            shelf.songs.isEmpty &&
            shelf.albums.isEmpty) {
          continue;
        }
        if (_isChartShelfTitle(shelf.title)) continue;
        bySource.putIfAbsent(shelf.sourceId, () => []).add(shelf);
      }
      final providerLists = bySource.values.toList();
      final interleavedCurated = <LandingShelf>[];
      var maxLen = 0;
      for (final list in providerLists) {
        if (list.length > maxLen) maxLen = list.length;
      }
      for (var i = 0; i < maxLen; i++) {
        for (final list in providerLists) {
          if (i < list.length) interleavedCurated.add(list[i]);
        }
      }

      // First round (one top curated shelf per provider) sits right after
      // Smart Shuffle, followed by cross-library sections, then the remaining
      // interleaved provider shelves.
      final leadCount = providerLists.length.clamp(
        0,
        interleavedCurated.length,
      );
      final leadCurated = interleavedCurated.take(leadCount);
      final tailCurated = interleavedCurated.skip(leadCount);

      MapEntry<String, DashboardShelf> curatedEntry(LandingShelf shelf) =>
          MapEntry(
            DashboardSections.curated(shelf.sourceId, shelf.title),
            DashboardShelf(
              title: shelf.title,
              icon: Symbols.auto_awesome_rounded,
              source: sources[shelf.sourceId]?.displayName ?? shelf.sourceId,
            ),
          );

      return {
        DashboardSections.smartShuffle: DashboardShelf(
          title: 'shuffleTitle'.tr(),
          icon: Symbols.shuffle_rounded,
          source: 'shuffleSource'.tr(),
          visible: !(shuffle.value?.isEmpty ?? true) || shuffle.hasError,
        ),
        for (final shelf in leadCurated)
          curatedEntry(shelf).key: curatedEntry(shelf).value,
        DashboardSections.forYou: DashboardShelf(
          title: 'exploreMadeForYou'.tr(),
          icon: Symbols.auto_awesome_rounded,
          source: everyLibrary,
          visible:
              (randomSongs.value?.isNotEmpty ?? false) || randomSongs.hasError,
        ),
        DashboardSections.recentlyAdded: DashboardShelf(
          title: 'exploreRecentlyAdded'.tr(),
          icon: Symbols.new_releases_rounded,
          source: everyLibrary,
          visible:
              (recentAlbums.value?.isNotEmpty ?? false) ||
              recentAlbums.hasError,
        ),
        DashboardSections.friends: DashboardShelf(
          title: 'friendsListeningTitle'.tr(),
          icon: Symbols.group_rounded,
          source: 'dashboardSourceSolink'.tr(),
          visible:
              (friends.value?.isNotEmpty ?? false) ||
              (friendsRecent.value?.isNotEmpty ?? false),
        ),
        for (final shelf in tailCurated)
          curatedEntry(shelf).key: curatedEntry(shelf).value,
        for (final pin in layout.pins.values)
          pin.key: DashboardShelf(
            title: pin.title,
            icon: _pinIcon(pin.kind),
            source: switch (pin.kind) {
              DashboardPinKind.owned => LibraryKind.local.label,
              DashboardPinKind.server =>
                sources[pin.sourceId]?.displayName ?? pin.sourceId,
              DashboardPinKind.solink => 'dashboardSourceSolink'.tr(),
            },
            pin: pin,
          ),
      };
    });

bool _isChartShelfTitle(String title) {
  final lower = title.trim().toLowerCase();
  return lower.contains('榜单') ||
      lower.contains('排行榜') ||
      lower == 'charts' ||
      lower == 'top charts';
}

/// Session seed for [dashboardHeroMixProvider]; bumping it rolls a fresh hero
/// track and shuffled mix on demand.
class _HeroMixSeed extends Notifier<int> {
  @override
  int build() => DateTime.now().millisecondsSinceEpoch;

  void redraw() => state = state + 1;
}

final _heroMixSeedProvider = NotifierProvider<_HeroMixSeed, int>(
  _HeroMixSeed.new,
);

/// Full-mix shuffle pool for the top dashboard hero banner: combines every
/// available track across the app — both in-library songs and non-in-library
/// curated recommendations (e.g. NetEase Daily / Personal FM, Apple Music
/// shelves, random draws) — deduplicated and shuffled so index 0 is the hero
/// track shown on the banner.
final dashboardHeroMixProvider = Provider<List<LibrarySong>>((ref) {
  final seed = ref.watch(_heroMixSeedProvider);
  final skipInstrumental = ref.watch(skipInstrumentalTracksEnabledProvider);

  final shuffleQueue =
      ref.watch(shufflePlanProvider).value?.queue ?? const <LibrarySong>[];
  final curatedShelves =
      ref.watch(landingShelvesProvider).value ?? const <LandingShelf>[];
  final randomSongs =
      ref.watch(randomSongsProvider).value ?? const <LibrarySong>[];
  final libraryEntries =
      ref.watch(librarySongsProvider).value ?? const <LibrarySongEntry>[];

  final pool = <LibrarySong>[];
  final seenIds = <String>{};
  final seenFingerprints = <String>{};

  void addSong(LibrarySong song) {
    if (song.isRadio) return;
    if (!seenIds.add('${song.sourceId}\u0000${song.id}')) return;
    final fp = TrackIdentity.of(song).fingerprint;
    if (fp.isNotEmpty && !seenFingerprints.add(fp)) return;
    pool.add(song);
  }

  // Gather both curated/non-in-library tracks and in-library tracks.
  for (final shelf in curatedShelves) {
    for (final song in shelf.songs) {
      addSong(song);
    }
  }
  for (final song in shuffleQueue) {
    addSong(song);
  }
  for (final song in randomSongs) {
    addSong(song);
  }
  for (final entry in libraryEntries) {
    addSong(entry.song);
  }

  if (pool.isEmpty) return const [];
  final filtered = playableTracks(pool, skip: skipInstrumental);
  final mix = List<LibrarySong>.of(filtered.isEmpty ? pool : filtered);
  mix.shuffle(math.Random(seed));
  return mix;
});

/// Full-width hero card at the very top of the Explore dashboard showcasing the
/// #1 recommended track to play right now. Tapping plays the full shuffled mix
/// (including both in-library and non-in-library tracks) starting with this
/// featured song.
class DashboardHeroBanner extends ConsumerStatefulWidget {
  const DashboardHeroBanner({super.key});

  @override
  ConsumerState<DashboardHeroBanner> createState() =>
      _DashboardHeroBannerState();
}

class _DashboardHeroBannerState extends ConsumerState<DashboardHeroBanner> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final mix = ref.watch(dashboardHeroMixProvider);
    if (mix.isEmpty) return const SizedBox.shrink();

    final song = mix.first;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final wide = MediaQuery.sizeOf(context).width >= 680;
    final coverSize = wide ? 156.0 : 108.0;
    final sourceName =
        ref.watch(librarySourceByIdProvider)[song.sourceId]?.displayName;
    final subtitle = [
      if (song.artist != null && song.artist!.isNotEmpty) song.artist!,
      if (song.album != null && song.album!.isNotEmpty) song.album!,
    ].join(' · ');

    void playMix() {
      ref.read(playbackProvider.notifier).playQueue(mix);
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        SolSpace.xl,
        SolSpace.xs,
        SolSpace.xl,
        SolSpace.lg,
      ),
      child: SongContextMenu(
        song: song,
        config: SongMenuConfig(queue: mix, queueIndex: 0),
        child: MouseRegion(
          onEnter: (_) => setState(() => _hovered = true),
          onExit: (_) => setState(() => _hovered = false),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(SolRadius.xl),
              border: Border.all(
                color: colorScheme.outlineVariant.withValues(alpha: 0.28),
                width: 0.7,
              ),
              boxShadow: [
                BoxShadow(
                  color: colorScheme.shadow.withValues(
                    alpha: _hovered ? 0.28 : 0.14,
                  ),
                  blurRadius: _hovered ? 28 : 14,
                  offset: Offset(0, _hovered ? 12 : 5),
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(SolRadius.xl),
              child: Material(
                color: colorScheme.surfaceContainerHighest,
                child: InkWell(
                  onTap: playMix,
                  child: SizedBox(
                    height: wide ? 220 : 184,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        // Blurred full-bleed artwork backdrop.
                        Positioned.fill(
                          child: RepaintBoundary(
                            child: ImageFiltered(
                              imageFilter: ImageFilter.blur(
                                sigmaX: 44,
                                sigmaY: 44,
                                tileMode: TileMode.mirror,
                              ),
                              child: LibraryArtwork(
                                sourceId: song.sourceId,
                                artId: song.artId,
                                pixelSize: 160,
                                radius: 0,
                              ),
                            ),
                          ),
                        ),
                        // Scrim for crisp white foreground legibility on any cover.
                        DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.centerLeft,
                              end: Alignment.centerRight,
                              colors: [
                                Colors.black.withValues(alpha: 0.68),
                                Colors.black.withValues(alpha: 0.54),
                                Colors.black.withValues(alpha: 0.72),
                              ],
                            ),
                          ),
                        ),
                        // Foreground content: square artwork + metadata & actions.
                        Padding(
                          padding: EdgeInsets.all(
                            wide ? SolSpace.xxl : SolSpace.lg,
                          ),
                          child: Row(
                            children: [
                              AnimatedScale(
                                scale: _hovered ? 1.03 : 1.0,
                                duration: const Duration(milliseconds: 200),
                                curve: Curves.easeOutCubic,
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(
                                      SolRadius.md,
                                    ),
                                    boxShadow: [
                                      BoxShadow(
                                        color: Colors.black.withValues(
                                          alpha: 0.42,
                                        ),
                                        blurRadius: 18,
                                        offset: const Offset(0, 8),
                                      ),
                                    ],
                                  ),
                                  child: LibraryArtwork(
                                    sourceId: song.sourceId,
                                    artId: song.artId,
                                    size: coverSize,
                                    radius: SolRadius.md,
                                  ),
                                ),
                              ),
                              SizedBox(width: wide ? SolSpace.xxl : SolSpace.lg),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    // Eyebrow badge + source + mix count.
                                    Row(
                                      children: [
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: SolSpace.sm,
                                            vertical: 3,
                                          ),
                                          decoration: BoxDecoration(
                                            color: Colors.white.withValues(
                                              alpha: 0.16,
                                            ),
                                            borderRadius: SolRadius.pillRadius,
                                          ),
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              const Icon(
                                                Symbols.auto_awesome_rounded,
                                                size: 13,
                                                color: Colors.white,
                                              ),
                                              const SizedBox(width: 4),
                                              Text(
                                                'dashboardHeroEyebrow'.tr(),
                                                style: theme
                                                    .textTheme
                                                    .labelSmall
                                                    ?.copyWith(
                                                      color: Colors.white,
                                                      fontWeight:
                                                          FontWeight.w700,
                                                    ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        if (wide &&
                                            (sourceName != null ||
                                                mix.length > 1)) ...[
                                          const SizedBox(width: SolSpace.sm),
                                          Expanded(
                                            child: Text(
                                              [
                                                if (sourceName != null &&
                                                    sourceName.isNotEmpty)
                                                  sourceName,
                                                if (mix.length > 1)
                                                  'dashboardHeroTrackCount'.tr(
                                                    args: ['${mix.length}'],
                                                  ),
                                              ].join(' · '),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: theme.textTheme.labelSmall
                                                  ?.copyWith(
                                                    color: Colors.white
                                                        .withValues(
                                                          alpha: 0.72,
                                                        ),
                                                  ),
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                    const SizedBox(height: SolSpace.sm),
                                    Text(
                                      song.title,
                                      maxLines: wide ? 2 : 1,
                                      overflow: TextOverflow.ellipsis,
                                      style:
                                          (wide
                                                  ? theme
                                                        .textTheme
                                                        .headlineSmall
                                                  : theme.textTheme.titleLarge)
                                              ?.copyWith(
                                                color: Colors.white,
                                                fontWeight: FontWeight.w800,
                                                letterSpacing: -0.4,
                                                height: 1.15,
                                              ),
                                    ),
                                    if (subtitle.isNotEmpty) ...[
                                      const SizedBox(height: SolSpace.xs),
                                      Text(
                                        subtitle,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: theme.textTheme.bodyMedium
                                            ?.copyWith(
                                              color: Colors.white.withValues(
                                                alpha: 0.8,
                                              ),
                                            ),
                                      ),
                                    ],
                                    const SizedBox(height: SolSpace.md),
                                    Row(
                                      children: [
                                        FilledButton.icon(
                                          onPressed: playMix,
                                          style: FilledButton.styleFrom(
                                            backgroundColor: Colors.white,
                                            foregroundColor: Colors.black,
                                            minimumSize: const Size(0, 40),
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: SolSpace.lg,
                                              vertical: SolSpace.xs,
                                            ),
                                            shape: const StadiumBorder(),
                                          ),
                                          icon: const Icon(
                                            Symbols.play_arrow_rounded,
                                            size: 20,
                                            fill: 1,
                                          ),
                                          label: Text(
                                            'dashboardHeroPlay'.tr(),
                                            style: const TextStyle(
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: SolSpace.sm),
                                        IconButton(
                                          tooltip: 'dashboardHeroNextPick'.tr(),
                                          onPressed: () => ref
                                              .read(
                                                _heroMixSeedProvider.notifier,
                                              )
                                              .redraw(),
                                          style: IconButton.styleFrom(
                                            backgroundColor: Colors.white
                                                .withValues(alpha: 0.14),
                                            foregroundColor: Colors.white,
                                          ),
                                          icon: const Icon(
                                            Symbols.shuffle_rounded,
                                            size: 20,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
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

IconData _pinIcon(DashboardPinKind kind) => switch (kind) {
  DashboardPinKind.owned => Symbols.queue_music_rounded,
  DashboardPinKind.server => Symbols.playlist_play,
  DashboardPinKind.solink => Symbols.cloud_rounded,
};

/// The catalog's sections in the order the user arranged them.
///
/// The saved order first, then shelves they have not seen yet at the end —
/// a curated shelf appears when the account answers it rather than
/// rearranging the page under them. Pins are sections too, so they take their
/// place in that one order.
List<String> dashboardSectionOrder(
  DashboardLayout layout,
  Map<String, DashboardShelf> available,
) {
  final ordered = [
    for (final key in layout.order)
      if (available.containsKey(key)) key,
  ];
  for (final key in available.keys) {
    if (!ordered.contains(key)) ordered.add(key);
  }
  return ordered;
}

/// Horizontal shelf of playable songs, each an Apple Music-style square cover
/// card with hover lift, subtle border and play indicator.
class SongShelf extends StatelessWidget {
  final List<LibrarySong> songs;

  const SongShelf({super.key, required this.songs});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 236,
      child: HoverHorizontalScrollList(
        padding: const EdgeInsets.symmetric(horizontal: SolSpace.xl),
        itemCount: songs.length,
        separatorWidth: SolSpace.md,
        itemBuilder: (context, index) {
          return SongCard(song: songs[index], queue: songs, queueIndex: index);
        },
      ),
    );
  }
}

/// Apple Music Home "Top Picks" shelf: tall portrait poster cards with 1:1
/// square artwork, blurred-artwork bottom panel, metadata and a quick play
/// button inside the card.
class FeaturedSongShelf extends StatelessWidget {
  static const double height = 316;

  final List<LibrarySong> songs;
  final String? eyebrow;

  const FeaturedSongShelf({super.key, required this.songs, this.eyebrow});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height,
      child: HoverHorizontalScrollList(
        padding: const EdgeInsets.symmetric(horizontal: SolSpace.xl),
        itemCount: songs.length,
        separatorWidth: SolSpace.md,
        itemBuilder: (context, index) {
          return FeaturedPosterCard(
            song: songs[index],
            queue: songs,
            queueIndex: index,
            eyebrow: eyebrow,
          );
        },
      ),
    );
  }
}

/// Apple Music Browse "New Releases / Top Songs" shelf: horizontally scrolled
/// columns of up to three compact song rows, each with square artwork, title,
/// artist and an inline `...` menu button.
class CompactSongGridShelf extends StatelessWidget {
  final List<LibrarySong> songs;

  const CompactSongGridShelf({super.key, required this.songs});

  static const int _rowsPerColumn = 3;

  @override
  Widget build(BuildContext context) {
    final columnCount = (songs.length + _rowsPerColumn - 1) ~/ _rowsPerColumn;
    final rowCount = songs.length < _rowsPerColumn
        ? songs.length
        : _rowsPerColumn;
    // Each row is 60px tall plus 4px gap between rows.
    final height = rowCount * 60.0 + (rowCount - 1) * 4.0 + SolSpace.xs;
    return SizedBox(
      height: height,
      child: HoverHorizontalScrollList(
        padding: const EdgeInsets.symmetric(horizontal: SolSpace.xl),
        itemCount: columnCount,
        separatorWidth: SolSpace.lg,
        itemBuilder: (context, colIndex) {
          final start = colIndex * _rowsPerColumn;
          final end = (start + _rowsPerColumn).clamp(0, songs.length);
          return SizedBox(
            width: 304,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (var i = start; i < end; i++) ...[
                  if (i > start) const SizedBox(height: 4),
                  _CompactSongTile(song: songs[i], queue: songs, queueIndex: i),
                ],
              ],
            ),
          );
        },
      ),
    );
  }
}

class _CompactSongTile extends ConsumerWidget {
  final LibrarySong song;
  final List<LibrarySong> queue;
  final int queueIndex;

  const _CompactSongTile({
    required this.song,
    required this.queue,
    required this.queueIndex,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final config = SongMenuConfig(queue: queue, queueIndex: queueIndex);
    final subtitle = _songSubtitle(ref, song);
    return SongContextMenu(
      song: song,
      config: config,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: () => ref
              .read(playbackProvider.notifier)
              .playQueue(queue, startIndex: queueIndex),
          borderRadius: BorderRadius.circular(SolRadius.sm),
          child: SizedBox(
            height: 60,
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: SolSpace.xs,
                vertical: 6,
              ),
              child: Row(
                children: [
                  DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(SolRadius.xs),
                      border: Border.all(
                        color: theme.colorScheme.outlineVariant.withValues(
                          alpha: 0.28,
                        ),
                        width: 0.5,
                      ),
                    ),
                    child: LibraryArtwork(
                      sourceId: song.sourceId,
                      artId: song.artId,
                      size: 48,
                      radius: SolRadius.xs,
                    ),
                  ),
                  const SizedBox(width: SolSpace.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          song.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                            height: 1.25,
                          ),
                        ),
                        if (subtitle != null)
                          Text(
                            subtitle,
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
                  SongMoreMenuButton(song: song, config: config),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Horizontal shelf of albums the account recommends.
///
/// Apple answers a recommendation container with records as often as with
/// tracks; they open their own page rather than a queue, so they get the same
/// cover card the collection grid uses instead of [SongCard].
class AlbumShelf extends StatelessWidget {
  final List<LibraryAlbum> albums;
  final void Function(LibraryAlbum album) onOpen;

  const AlbumShelf({super.key, required this.albums, required this.onOpen});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      // Tall enough for the square cover, up to two title lines, artist line
      // and the card's own padding.
      height: 236,
      child: HoverHorizontalScrollList(
        padding: const EdgeInsets.symmetric(horizontal: SolSpace.xl),
        itemCount: albums.length,
        separatorWidth: SolSpace.md,
        itemBuilder: (context, index) {
          final album = albums[index];
          return SizedBox(
            width: 172,
            child: AlbumCard(album: album, onTap: () => onOpen(album)),
          );
        },
      ),
    );
  }
}

/// Horizontal shelf of curated playlists or charts (e.g. NetEase personalised
/// playlists and top charts), styled like Apple Music's square cover shelves.
class PlaylistShelf extends StatelessWidget {
  final List<LibraryPlaylist> playlists;
  final void Function(LibraryPlaylist playlist) onOpen;

  const PlaylistShelf({
    super.key,
    required this.playlists,
    required this.onOpen,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 236,
      child: HoverHorizontalScrollList(
        padding: const EdgeInsets.symmetric(horizontal: SolSpace.xl),
        itemCount: playlists.length,
        separatorWidth: SolSpace.md,
        itemBuilder: (context, index) {
          final playlist = playlists[index];
          return _PlaylistCoverCard(
            playlist: playlist,
            onTap: () => onOpen(playlist),
          );
        },
      ),
    );
  }
}

/// Unified horizontal shelf for curated sections that mix songs/stations,
/// albums, and playlists (such as Apple Music's Recently Played).
///
/// Rendering every item in a single uniform row avoids stacking three sparse
/// shelves of mismatched card heights under one heading.
class MixedCuratedShelf extends StatelessWidget {
  final List<LibrarySong> songs;
  final List<LibraryAlbum> albums;
  final List<LibraryPlaylist> playlists;
  final void Function(LibraryAlbum album) onOpenAlbum;
  final void Function(LibraryPlaylist playlist) onOpenPlaylist;

  const MixedCuratedShelf({
    super.key,
    required this.songs,
    required this.albums,
    required this.playlists,
    required this.onOpenAlbum,
    required this.onOpenPlaylist,
  });

  @override
  Widget build(BuildContext context) {
    final items = <Widget>[
      for (final album in albums)
        SizedBox(
          width: 172,
          child: AlbumCard(album: album, onTap: () => onOpenAlbum(album)),
        ),
      for (final playlist in playlists)
        _PlaylistCoverCard(
          playlist: playlist,
          onTap: () => onOpenPlaylist(playlist),
        ),
      for (var i = 0; i < songs.length; i++)
        SongCard(song: songs[i], queue: songs, queueIndex: i),
    ];
    if (items.isEmpty) return const SizedBox.shrink();

    return SizedBox(
      height: 236,
      child: HoverHorizontalScrollList(
        padding: const EdgeInsets.symmetric(horizontal: SolSpace.xl),
        itemCount: items.length,
        separatorWidth: SolSpace.md,
        itemBuilder: (context, index) => items[index],
      ),
    );
  }
}

/// Turns a shelf into one queue.
///
/// A shelf of album covers has no tracks to play until its records are read,
/// and reading them while the page loads would make every visit pay for a
/// queue the user may never start. The button does that work on press instead:
/// it reads the shelf's albums and playlists through the same providers their
/// own pages use, then starts the run in the order the shelf is drawn — its
/// songs, then each record, then each playlist.
///
/// A record that fails to answer is skipped rather than taking the rest of the
/// shelf with it; the queue is whatever could be read.
class ShelfPlayAllButton extends ConsumerStatefulWidget {
  final List<LibrarySong> songs;
  final List<LibraryAlbum> albums;
  final List<LibraryPlaylist> playlists;

  const ShelfPlayAllButton({
    super.key,
    this.songs = const [],
    this.albums = const [],
    this.playlists = const [],
  });

  @override
  ConsumerState<ShelfPlayAllButton> createState() => _ShelfPlayAllButtonState();
}

class _ShelfPlayAllButtonState extends ConsumerState<ShelfPlayAllButton> {
  bool _busy = false;

  Future<void> _play() async {
    if (_busy) return;
    setState(() => _busy = true);
    // These providers are auto-disposed: a bare read would let them go before
    // the answer arrived. Hold each one open for the length of the read.
    final held = <ProviderSubscription<AsyncValue<List<LibrarySong>>>>[];

    Future<List<LibrarySong>> readAlbum(LibraryAlbum album) {
      final provider = albumTracksProvider((
        album: (sourceId: album.sourceId, id: album.id),
        title: album.name,
      ));
      held.add(ref.listenManual(provider, (_, _) {}));
      return _read(() => ref.read(provider.future), album.name);
    }

    Future<List<LibrarySong>> readPlaylist(LibraryPlaylist playlist) {
      final provider = playlistSongsProvider((
        sourceId: playlist.sourceId,
        id: playlist.id,
      ));
      held.add(ref.listenManual(provider, (_, _) {}));
      return _read(() => ref.read(provider.future), playlist.name);
    }

    try {
      final records = await _readAll(widget.albums, readAlbum);
      final lists = await _readAll(widget.playlists, readPlaylist);
      if (!mounted) return;

      final queue = <LibrarySong>[];
      final seen = <String>{};
      for (final song in [
        ...widget.songs,
        for (final record in records) ...record,
        for (final list in lists) ...list,
      ]) {
        // A shelf can name the same track twice — a song and the record it is
        // on, or a deluxe and its standard edition. Play it once.
        if (seen.add('${song.sourceId}\u0000${song.id}')) queue.add(song);
      }
      // Leave accompaniment and off-vocal takes out unless the user turned
      // the preference off; when every track is one of those, play them all
      // so a deliberate "Play all" never becomes a silent empty state.
      final playable = ref.read(skipInstrumentalTracksEnabledProvider)
          ? playableTracks(queue, skip: true)
          : queue;
      if (playable.isEmpty) {
        ScaffoldMessenger.maybeOf(
          context,
        )?.showSnackBar(SnackBar(content: Text('dashboardPlayAllEmpty'.tr())));
        return;
      }
      ref.read(playbackProvider.notifier).playQueue(playable);
    } finally {
      for (final subscription in held) {
        subscription.close();
      }
      if (mounted) setState(() => _busy = false);
    }
  }

  /// One shelf item's tracks, or nothing when its own read failed.
  Future<List<LibrarySong>> _read(
    Future<List<LibrarySong>> Function() read,
    String name,
  ) async {
    try {
      return await read();
    } catch (error) {
      debugPrint('[Dashboard] play all: "$name": $error');
      return const [];
    }
  }

  /// Reads [items] a few at a time, in the shelf's order.
  ///
  /// A shelf can name dozens of records; asking every one at once is how a
  /// store starts refusing requests. The answers are placed by their item's
  /// position, so the queue follows the shelf even when a later read lands
  /// first.
  Future<List<List<LibrarySong>>> _readAll<T>(
    List<T> items,
    Future<List<LibrarySong>> Function(T item) read,
  ) async {
    const inFlight = 6;
    final results = List<List<LibrarySong>>.filled(items.length, const []);
    var next = 0;
    Future<void> worker() async {
      while (next < items.length) {
        final index = next++;
        results[index] = await read(items[index]);
      }
    }

    await Future.wait([
      for (var i = 0; i < inFlight && i < items.length; i++) worker(),
    ]);
    return results;
  }

  @override
  Widget build(BuildContext context) {
    return TextButton.icon(
      onPressed: _busy ? null : _play,
      icon: _busy
          ? const SizedBox.square(
              dimension: 16,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : const Icon(Symbols.play_arrow_rounded, size: 18),
      label: Text('dashboardPlayAll'.tr()),
    );
  }
}

class _PlaylistCoverCard extends StatefulWidget {
  final LibraryPlaylist playlist;
  final VoidCallback onTap;

  const _PlaylistCoverCard({required this.playlist, required this.onTap});

  @override
  State<_PlaylistCoverCard> createState() => _PlaylistCoverCardState();
}

class _PlaylistCoverCardState extends State<_PlaylistCoverCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final playlist = widget.playlist;
    final subtitle = _subtitle(playlist);
    return SizedBox(
      width: 168,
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
                SizedBox.square(
                  dimension: 160,
                  child: HoverCover(
                    hovered: _hovered,
                    child: LibraryArtwork(
                      sourceId: playlist.sourceId,
                      artId: playlist.artId,
                      size: 160,
                      radius: 0,
                      fallbackIcon: Symbols.queue_music_rounded,
                    ),
                  ),
                ),
                const SizedBox(height: SolSpace.sm),
                Text(
                  playlist.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                    height: 1.25,
                  ),
                ),
                if (subtitle != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                      height: 1.25,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  static String? _subtitle(LibraryPlaylist playlist) {
    if (playlist.owner != null && playlist.owner!.isNotEmpty) {
      return playlist.owner;
    }
    if (playlist.songCount != null && playlist.songCount! > 0) {
      return 'playlistsTrackCount'.plural(playlist.songCount!);
    }
    return null;
  }
}

/// The smart shuffle as a section: the planned mix's cards, in the order the
/// shuffle chose.
///
/// The plan is the page's own, not a second draw — the shelf and the page show
/// one queue, and "shuffle again" from either moves both. The section is
/// shorter than the page on purpose: the groups and the full queue live there,
/// and the header opens it.
class SmartShuffleShelf extends ConsumerWidget {
  const SmartShuffleShelf({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ref
        .watch(shufflePlanProvider)
        .when(
          data: (plan) => plan.isEmpty
              ? Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: SolSpace.xxl,
                    vertical: SolSpace.sm,
                  ),
                  child: Text(
                    'shuffleEmptyMessage'.tr(),
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                      height: 1.5,
                    ),
                  ),
                )
              : FeaturedSongShelf(songs: plan.queue),
          loading: () => const SizedBox(
            height: FeaturedSongShelf.height,
            child: Center(child: CircularProgressIndicator()),
          ),
          // A retry re-reads what the mix is drawn from; the plan follows.
          error: (error, _) => InlineError(
            error: error,
            onRetry: () => ref.read(shuffleSeedsProvider.notifier).refresh(),
          ),
        );
  }
}

/// Tall Apple Music Home poster card: 1:1 square artwork above a
/// blurred-artwork bottom panel with eyebrow, bold title, subtitle and a quick
/// play button.
class FeaturedPosterCard extends ConsumerStatefulWidget {
  final LibrarySong song;
  final List<LibrarySong>? queue;
  final int? queueIndex;
  final String? eyebrow;

  const FeaturedPosterCard({
    super.key,
    required this.song,
    this.queue,
    this.queueIndex,
    this.eyebrow,
  });

  @override
  ConsumerState<FeaturedPosterCard> createState() => _FeaturedPosterCardState();
}

class _FeaturedPosterCardState extends ConsumerState<FeaturedPosterCard> {
  bool _hovered = false;

  void _play() => _playSong(ref, widget.song, widget.queue, widget.queueIndex);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final song = widget.song;
    final config = SongMenuConfig(
      queue: widget.queue,
      queueIndex: widget.queueIndex,
    );
    final subtitle = _songSubtitle(ref, song);
    final eyebrow = widget.eyebrow ?? _featuredEyebrow(ref, song);

    return SizedBox(
      width: 212,
      child: SongContextMenu(
        song: song,
        config: config,
        child: MouseRegion(
          onEnter: (_) => setState(() => _hovered = true),
          onExit: (_) => setState(() => _hovered = false),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: SolSpace.xs),
            child: AnimatedScale(
              scale: _hovered ? 1.018 : 1,
              duration: const Duration(milliseconds: 180),
              curve: Curves.easeOutCubic,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(SolRadius.md),
                  border: Border.all(
                    color: theme.colorScheme.outlineVariant.withValues(
                      alpha: 0.25,
                    ),
                    width: 0.5,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: theme.colorScheme.shadow.withValues(
                        alpha: _hovered ? 0.26 : 0.12,
                      ),
                      blurRadius: _hovered ? 22 : 10,
                      offset: Offset(0, _hovered ? 10 : 4),
                    ),
                  ],
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(SolRadius.md),
                  child: Material(
                    color: theme.colorScheme.surfaceContainerHighest,
                    child: InkWell(
                      onTap: _play,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          // Full-card blurred backdrop: the 1:1 cover on top
                          // plus its vertically mirrored reflection below,
                          // blurred together so the sharp cover's bottom edge
                          // dissolves seamlessly with no hard seam.
                          Positioned.fill(
                            child: RepaintBoundary(
                              child: ClipRect(
                                child: ImageFiltered(
                                  imageFilter: ImageFilter.blur(
                                    sigmaX: 28,
                                    sigmaY: 28,
                                    tileMode: TileMode.mirror,
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      AspectRatio(
                                        aspectRatio: 1,
                                        child: LibraryArtwork(
                                          sourceId: song.sourceId,
                                          artId: song.artId,
                                          pixelSize: 128,
                                          radius: 0,
                                        ),
                                      ),
                                      Expanded(
                                        child: ClipRect(
                                          child: OverflowBox(
                                            alignment: Alignment.topCenter,
                                            minHeight: 212,
                                            maxHeight: 212,
                                            child: Transform.flip(
                                              flipY: true,
                                              child: LibraryArtwork(
                                                sourceId: song.sourceId,
                                                artId: song.artId,
                                                pixelSize: 128,
                                                radius: 0,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                          // Crisp 1:1 artwork anchored at the top, feathered
                          // smoothly into the blurred backdrop at its bottom.
                          Positioned(
                            top: 0,
                            left: 0,
                            right: 0,
                            child: ShaderMask(
                              blendMode: BlendMode.dstIn,
                              shaderCallback: (bounds) => const LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                stops: [0.0, 0.78, 1.0],
                                colors: [
                                  Colors.white,
                                  Colors.white,
                                  Colors.transparent,
                                ],
                              ).createShader(bounds),
                              child: AspectRatio(
                                aspectRatio: 1,
                                child: LibraryArtwork(
                                  sourceId: song.sourceId,
                                  artId: song.artId,
                                  pixelSize: 640,
                                  radius: 0,
                                ),
                              ),
                            ),
                          ),
                          // Soft dark gradient scrim across the transition and
                          // bottom metadata section for reliable contrast.
                          Positioned.fill(
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                  stops: const [0.54, 0.74, 1.0],
                                  colors: [
                                    Colors.transparent,
                                    Colors.black.withValues(alpha: 0.38),
                                    Colors.black.withValues(alpha: 0.62),
                                  ],
                                ),
                              ),
                            ),
                          ),
                          // Bottom metadata + quick play button.
                          Positioned(
                            left: SolSpace.md,
                            right: SolSpace.md,
                            bottom: SolSpace.md,
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.center,
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    mainAxisAlignment: MainAxisAlignment.end,
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      if (eyebrow != null &&
                                          eyebrow.isNotEmpty) ...[
                                        Text(
                                          eyebrow,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: theme.textTheme.labelSmall
                                              ?.copyWith(
                                                color: Colors.white.withValues(
                                                  alpha: 0.76,
                                                ),
                                                fontWeight: FontWeight.w600,
                                                height: 1.2,
                                              ),
                                        ),
                                        const SizedBox(height: 2),
                                      ],
                                      Text(
                                        song.title,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: theme.textTheme.titleSmall
                                            ?.copyWith(
                                              color: Colors.white,
                                              fontWeight: FontWeight.w800,
                                              height: 1.18,
                                            ),
                                      ),
                                      if (subtitle != null &&
                                          subtitle != eyebrow) ...[
                                        const SizedBox(height: 2),
                                        Text(
                                          subtitle,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: theme.textTheme.bodySmall
                                              ?.copyWith(
                                                color: Colors.white.withValues(
                                                  alpha: 0.82,
                                                ),
                                                height: 1.2,
                                              ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                                const SizedBox(width: SolSpace.sm),
                                Tooltip(
                                  message: 'playerPlayNow'.tr(),
                                  child: Material(
                                    color: Colors.white.withValues(
                                      alpha: _hovered ? 0.28 : 0.18,
                                    ),
                                    shape: CircleBorder(
                                      side: BorderSide(
                                        color: Colors.white.withValues(
                                          alpha: 0.24,
                                        ),
                                        width: 0.5,
                                      ),
                                    ),
                                    clipBehavior: Clip.antiAlias,
                                    child: InkWell(
                                      onTap: _play,
                                      customBorder: const CircleBorder(),
                                      child: const SizedBox.square(
                                        dimension: 36,
                                        child: Icon(
                                          Symbols.play_arrow_rounded,
                                          size: 22,
                                          fill: 1,
                                          color: Colors.white,
                                        ),
                                      ),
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
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class SongCard extends ConsumerStatefulWidget {
  final LibrarySong song;

  /// The shelf the card belongs to, so the menu's "Play now" starts the run
  /// the card was drawn in rather than replacing the queue with one song.
  final List<LibrarySong>? queue;
  final int? queueIndex;

  const SongCard({super.key, required this.song, this.queue, this.queueIndex});

  @override
  ConsumerState<SongCard> createState() => _SongCardState();
}

class _SongCardState extends ConsumerState<SongCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final song = widget.song;
    final config = SongMenuConfig(
      queue: widget.queue,
      queueIndex: widget.queueIndex,
    );
    final subtitle = _songSubtitle(ref, song);
    return SizedBox(
      width: 168,
      child: SongContextMenu(
        song: song,
        config: config,
        child: MouseRegion(
          onEnter: (_) => setState(() => _hovered = true),
          onExit: (_) => setState(() => _hovered = false),
          child: InkWell(
            onTap: () => _playSong(ref, song, widget.queue, widget.queueIndex),
            borderRadius: BorderRadius.circular(SolRadius.sm),
            hoverColor: Colors.transparent,
            child: Padding(
              padding: const EdgeInsets.all(SolSpace.xs),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox.square(
                    dimension: 160,
                    child: HoverCover(
                      hovered: _hovered,
                      child: LibraryArtwork(
                        sourceId: song.sourceId,
                        artId: song.artId,
                        size: 160,
                        radius: 0,
                      ),
                    ),
                  ),
                  const SizedBox(height: SolSpace.sm),
                  Text(
                    song.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                      height: 1.25,
                    ),
                  ),
                  if (subtitle != null) ...[
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                        height: 1.25,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

void _playSong(
  WidgetRef ref,
  LibrarySong song,
  List<LibrarySong>? queue,
  int? queueIndex,
) {
  if (queue != null &&
      queueIndex != null &&
      queueIndex >= 0 &&
      queueIndex < queue.length) {
    ref
        .read(playbackProvider.notifier)
        .playQueue(queue, startIndex: queueIndex);
    return;
  }
  ref.read(playbackProvider.notifier).playQueue([song]);
}

String? _featuredEyebrow(WidgetRef ref, LibrarySong song) {
  if (song.isRadio) {
    return ref.watch(librarySourceByIdProvider)[song.sourceId]?.displayName;
  }
  if (song.album != null && song.album!.isNotEmpty) return song.album;
  return ref.watch(librarySourceByIdProvider)[song.sourceId]?.displayName;
}

/// The card's second line: the artist, else the album.
///
/// A station has neither — it is a run of tracks the player generates, not a
/// recording — so it is named after the library that provides it ("Apple
/// Music"), which is true and is what the card would otherwise lose.
/// Anything else without an artist shows only its title.
String? _songSubtitle(WidgetRef ref, LibrarySong song) {
  final artist = song.artist;
  if (artist != null && artist.isNotEmpty) return artist;
  final album = song.album;
  if (album != null && album.isNotEmpty) return album;
  if (!song.isRadio) return null;
  return ref.watch(librarySourceByIdProvider)[song.sourceId]?.displayName;
}

class DashboardLoadingSliver extends StatelessWidget {
  const DashboardLoadingSliver({super.key});

  @override
  Widget build(BuildContext context) {
    return const SliverToBoxAdapter(
      child: Padding(
        padding: EdgeInsets.all(SolSpace.huge),
        child: Center(child: CircularProgressIndicator()),
      ),
    );
  }
}

class DashboardErrorSliver extends StatelessWidget {
  final Object error;
  final VoidCallback onRetry;

  const DashboardErrorSliver({
    super.key,
    required this.error,
    required this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    return SliverToBoxAdapter(
      child: EmptyState(
        compact: true,
        icon: Symbols.album,
        title: 'exploreLoadError'.tr(),
        message: describeServerError(error),
        iconColor: Theme.of(context).colorScheme.error,
        action: FilledButton(
          onPressed: onRetry,
          child: Text('commonTryAgain'.tr()),
        ),
      ),
    );
  }
}

/// One quiet error line on a section that has nothing to show.
class InlineError extends StatelessWidget {
  final Object error;
  final VoidCallback onRetry;

  const InlineError({super.key, required this.error, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: SolSpace.xxl,
        vertical: SolSpace.sm,
      ),
      child: Row(
        children: [
          Icon(
            Symbols.error_rounded,
            size: 18,
            color: Theme.of(context).colorScheme.error,
          ),
          const SizedBox(width: SolSpace.sm),
          Expanded(
            child: Text(
              describeServerError(error),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
          TextButton(onPressed: onRetry, child: Text('commonRetry'.tr())),
        ],
      ),
    );
  }
}

/// The one nudge this page makes: with no server connected the library is
/// empty, and the way out is either connecting one or importing files already
/// on this device. It is a card in the page, not a gate — the app is usable
/// before either happens.
class AddSourceCard extends ConsumerWidget {
  const AddSourceCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        SolSpace.xl,
        SolSpace.sm,
        SolSpace.xl,
        SolSpace.sm,
      ),
      child: IslandCard(
        padding: const EdgeInsets.all(SolSpace.xl),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Symbols.cloud_off_rounded,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: SolSpace.sm),
                Expanded(
                  child: Text(
                    'exploreNoSourceTitle'.tr(),
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: SolSpace.sm),
            Text(
              'exploreNoSourceMessage'.tr(),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                height: 1.5,
              ),
            ),
            const SizedBox(height: SolSpace.lg),
            Wrap(
              spacing: SolSpace.sm,
              runSpacing: SolSpace.sm,
              children: [
                FilledButton.icon(
                  onPressed: () => context.router.push(const SetupRoute()),
                  icon: const Icon(Symbols.add_rounded, size: 18),
                  label: Text('exploreAddSource'.tr()),
                ),
                OutlinedButton.icon(
                  onPressed: () => importMusicFiles(context, ref),
                  icon: const Icon(Symbols.file_open_rounded, size: 18),
                  label: Text('exploreImportFiles'.tr()),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// A playlist the user pinned as a section: its own cover row, then its
/// tracks as a shelf. The reading is the source's, exactly as its detail
/// page does it — a pin is a shortcut to a playlist, not a copy of one.
class PinnedPlaylistShelf extends ConsumerWidget {
  final DashboardPin pin;

  const PinnedPlaylistShelf({super.key, required this.pin});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final songs = switch (pin.kind) {
      DashboardPinKind.owned =>
        ref
            .watch(ownedPlaylistEntriesProvider(int.parse(pin.id)))
            .whenData((entries) => [for (final entry in entries) entry.song]),
      DashboardPinKind.server => ref.watch(
        playlistSongsProvider((sourceId: pin.sourceId, id: pin.id)),
      ),
      DashboardPinKind.solink => _solinkSongs(ref),
    };
    return songs.when(
      data: (list) => list.isEmpty
          ? Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: SolSpace.xxl,
                vertical: SolSpace.sm,
              ),
              child: Text(
                'dashboardPinEmpty'.tr(),
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                  height: 1.5,
                ),
              ),
            )
          : SongShelf(songs: list),
      loading: () => const SizedBox(
        height: 190,
        child: Center(child: CircularProgressIndicator()),
      ),
      error: (error, _) => InlineError(
        error: error,
        // A retry re-reads the playlist the pin points at.
        onRetry: () {
          switch (pin.kind) {
            case DashboardPinKind.owned:
              ref.invalidate(ownedPlaylistEntriesProvider(int.parse(pin.id)));
            case DashboardPinKind.server:
              ref.invalidate(
                playlistSongsProvider((sourceId: pin.sourceId, id: pin.id)),
              );
            case DashboardPinKind.solink:
              ref.invalidate(pulsarPlaylistDetailProvider(pin.id));
          }
        },
      ),
    );
  }

  /// A cloud playlist names tracks the connected libraries have to match,
  /// so its shelf is the detail read resolved against them.
  AsyncValue<List<LibrarySong>> _solinkSongs(WidgetRef ref) {
    final detail = ref.watch(pulsarPlaylistDetailProvider(pin.id));
    return detail.when(
      data: (playlist) => ref
          .watch(pulsarPlaylistSongsProvider(playlist))
          .whenData((songs) => [for (final song in songs) ?song]),
      loading: () => const AsyncLoading(),
      error: (error, stack) => AsyncError(error, stack),
    );
  }
}

/// Opens the customize sheet over the page that asked for it.
///
/// A sheet rather than a settings page of its own: the dashboard behind it
/// follows every move as it is made, so closing the sheet shows the result
/// rather than asking for a second confirmation. Both the Explore headline
/// and Settings open the same sheet.
void showDashboardCustomize(BuildContext context) {
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: Theme.of(context).colorScheme.surface,
    builder: (_) => const DashboardCustomizeSheet(),
  );
}

/// The customize sheet: the page's sections in the user's order, each with
/// the two moves that make a dashboard personal — take it off the page, and
/// move it up or down — plus the two ways to add one (a shelf that was
/// removed, and a playlist pinned as a section of its own).
///
/// Writes are live: the page behind the sheet follows every move, so closing
/// the sheet shows the result rather than asking for a second confirmation.
class DashboardCustomizeSheet extends ConsumerStatefulWidget {
  const DashboardCustomizeSheet({super.key});

  @override
  ConsumerState<DashboardCustomizeSheet> createState() =>
      _DashboardCustomizeSheetState();
}

class _DashboardCustomizeSheetState
    extends ConsumerState<DashboardCustomizeSheet> {
  /// Null until the first build, which is also the first point the locale and
  /// the translator are readable: `initState` cannot look at inherited
  /// widgets, and the catalog is keyed by language.
  List<String>? _order;

  /// The language the rows are spelled in. `tr()` resolves against the
  /// process-wide catalog, so the sheet asks the same catalog the page did.
  /// A test that mounts the sheet without an EasyLocalization ancestor still
  /// gets the widget locale rather than a null dereference.
  String get _language {
    final easy = EasyLocalization.of(context);
    return easy?.locale.languageCode ??
        Localizations.localeOf(context).languageCode;
  }

  DashboardLayout get _layout => ref.read(dashboardLayoutProvider);

  /// The user's saved positions, then catalog entries they have not seen
  /// yet: a curated shelf answers late and must not reshuffle the list under
  /// them, so new keys are appended for display. The catalog already
  /// includes the pins, so one derived order is all the sheet needs.
  List<String> _effectiveOrder(Map<String, DashboardShelf> available) {
    final order =
        _order ??
        dashboardSectionOrder(ref.read(dashboardLayoutProvider), available);
    _order = order;
    return [
      ...order.where(available.containsKey),
      ...available.keys.where((key) => !order.contains(key)),
    ];
  }

  Future<void> _move(int oldIndex, int newIndex) async {
    final next = _effectiveOrder(
      ref.read(dashboardSectionsProvider(_language)),
    );
    final key = next.removeAt(oldIndex);
    next.insert(newIndex, key);
    setState(() => _order = next);
    await ref.read(dashboardLayoutProvider.notifier).setOrder(next);
  }

  Future<void> _setVisible(String key, bool visible) async {
    final notifier = ref.read(dashboardLayoutProvider.notifier);
    if (visible) {
      await notifier.show(key);
    } else {
      await notifier.hide(key);
    }
  }

  Future<void> _removePin(String key) async {
    await ref.read(dashboardLayoutProvider.notifier).removePin(key);
    setState(() => _order = _order?.where((k) => k != key).toList());
  }

  Future<void> _reset() async {
    await ref.read(dashboardLayoutProvider.notifier).reset();
    setState(
      () => _order = dashboardSectionOrder(
        ref.read(dashboardLayoutProvider),
        ref.read(dashboardSectionsProvider(_language)),
      ),
    );
  }

  Future<void> _addPin() async {
    final pin = await showModalBottomSheet<DashboardPin>(
      context: context,
      showDragHandle: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      builder: (_) => _PinPicker(pinned: _layout.pins.keys.toSet()),
    );
    if (pin == null || !mounted) return;
    await ref.read(dashboardLayoutProvider.notifier).addPin(pin);
    if (!mounted) return;
    setState(() {
      final order = _order;
      if (order != null && !order.contains(pin.key)) order.add(pin.key);
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final layout = ref.watch(dashboardLayoutProvider);
    final available = ref.watch(dashboardSectionsProvider(_language));
    final effective = _effectiveOrder(available);
    final height = MediaQuery.sizeOf(context).height * 0.72;
    return SafeArea(
      child: SizedBox(
        height: height,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                SolSpace.md,
                SolSpace.xs,
                SolSpace.md,
                SolSpace.sm,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'dashboardSections'.tr(),
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: _reset,
                    child: Text('dashboardReset'.tr()),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                SolSpace.md,
                0,
                SolSpace.md,
                SolSpace.sm,
              ),
              child: Text(
                'dashboardCustomizeHint'.tr(),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                  height: 1.5,
                ),
              ),
            ),
            Expanded(
              child: ReorderableListView.builder(
                buildDefaultDragHandles: false,
                padding: const EdgeInsets.only(bottom: SolSpace.md),
                itemCount: effective.length,
                onReorderItem: _move,
                itemBuilder: (context, index) {
                  final key = effective[index];
                  final pin = layout.pins[key];
                  final shelf = available[key];
                  final title = shelf?.title ?? pin?.title ?? key;
                  final icon = shelf?.icon ?? Symbols.widgets_rounded;
                  final source = shelf?.source;
                  // A shelf the page cannot draw yet (a curated shelf that
                  // has not answered) is listed but greyed: it is still a
                  // choice, just not one with anything behind it today.
                  final removed = layout.hidden.contains(key);
                  return Padding(
                    key: ValueKey(key),
                    padding: const EdgeInsets.symmetric(
                      horizontal: SolSpace.xs,
                    ),
                    child: Row(
                      children: [
                        ReorderableDragStartListener(
                          index: index,
                          child: Padding(
                            padding: const EdgeInsets.all(SolSpace.md),
                            child: Icon(
                              Symbols.drag_handle_rounded,
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                        Icon(icon, size: 20),
                        const SizedBox(width: SolSpace.md),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  color: removed
                                      ? theme.colorScheme.onSurfaceVariant
                                      : null,
                                ),
                              ),
                              if (source != null)
                                Text(
                                  source,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: theme.colorScheme.onSurfaceVariant,
                                  ),
                                ),
                            ],
                          ),
                        ),
                        if (shelf?.pin != null)
                          IconButton(
                            tooltip: 'dashboardRemoveSection'.tr(),
                            onPressed: () => _removePin(key),
                            icon: const Icon(Symbols.delete_outline_rounded),
                          ),
                        Switch(
                          value: !removed,
                          onChanged: (value) => _setVisible(key, value),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(
                SolSpace.md,
                SolSpace.xs,
                SolSpace.md,
                SolSpace.sm +
                    solSheetBottomInset(context, includeSafeArea: false),
              ),
              child: OutlinedButton.icon(
                onPressed: _addPin,
                icon: const Icon(Symbols.playlist_add_rounded),
                label: Text('dashboardAddSection'.tr()),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The playlists a section can be made from, wherever they live. The same
/// one list as the library page: this device's, a server's, the account's.
class _PinPicker extends ConsumerWidget {
  final Set<String> pinned;

  const _PinPicker({required this.pinned});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final owned = ref.watch(ownedPlaylistsProvider).value ?? const [];
    final server = ref.watch(playlistsProvider).value ?? const [];
    final cloud = ref.watch(pulsarPlaylistsProvider).value ?? const [];

    final list = <DashboardPin>[
      for (final playlist in owned)
        DashboardPin(
          kind: DashboardPinKind.owned,
          id: '${playlist.id}',
          title: playlist.name,
        ),
      for (final playlist in server)
        DashboardPin(
          kind: DashboardPinKind.server,
          sourceId: playlist.sourceId,
          id: playlist.id,
          title: playlist.name,
        ),
      for (final playlist in cloud)
        DashboardPin(
          kind: DashboardPinKind.solink,
          id: playlist.id,
          title: playlist.name,
        ),
    ].where((pin) => !pinned.contains(pin.key)).toList();

    return SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              SolSpace.md,
              SolSpace.xs,
              SolSpace.md,
              SolSpace.sm,
            ),
            child: Text(
              'dashboardPinTitle'.tr(),
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          if (list.isEmpty)
            Padding(
              padding: const EdgeInsets.all(SolSpace.md),
              child: Text(
                'dashboardNoPlaylists'.tr(),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          Flexible(
            child: ListView.builder(
              shrinkWrap: true,
              itemCount: list.length,
              itemBuilder: (context, index) {
                final pin = list[index];
                return ListTile(
                  leading: Icon(switch (pin.kind) {
                    DashboardPinKind.owned => Symbols.queue_music_rounded,
                    DashboardPinKind.server => Symbols.playlist_play,
                    DashboardPinKind.solink => Symbols.cloud_rounded,
                  }),
                  title: Text(pin.title),
                  onTap: () => Navigator.of(context).pop(pin),
                );
              },
            ),
          ),
          // The sheet runs under the shell's floating dock and tab capsule;
          // keep the last playlist above that dock.
          SizedBox(
            height: solSheetBottomInset(context, includeSafeArea: false),
          ),
        ],
      ),
    );
  }
}
