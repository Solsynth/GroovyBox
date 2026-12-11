import 'package:auto_route/auto_route.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:groovy_box/core/router.gr.dart';
import 'package:groovy_box/core/theme.dart';
import 'package:groovy_box/library/models.dart';
import 'package:groovy_box/pulsar/models.dart';
import 'package:groovy_box/pulsar/providers.dart';
import 'package:groovy_box/widgets/cached_image.dart';
import 'package:groovy_box/widgets/common.dart';
import 'package:groovy_box/widgets/format.dart';
import 'package:groovy_box/widgets/friends_listening.dart';
import 'package:groovy_box/widgets/hover_horizontal_scroll_list.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

const int _friendListPreviewLimit = 5;

/// A friend's music profile on the Solar Network: live status, public
/// playlists, favourites, and recent plays.
@RoutePage()
class FriendProfileScreen extends ConsumerWidget {
  final String accountId;
  final String? displayName;
  final String? handle;
  final String? avatarUrl;

  const FriendProfileScreen({
    super.key,
    @PathParam('accountId') required this.accountId,
    this.displayName,
    this.handle,
    this.avatarUrl,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final overview = ref.watch(friendsOverviewProvider).value ?? const [];
    final friend = overview
        .where((f) => f.account.id == accountId)
        .firstOrNull;
    final name = friend?.account.displayName ?? displayName ?? handle ?? '?';
    final username = friend?.account.name ?? handle;
    final avatar = friend?.account.avatarUrl ?? avatarUrl;
    final nowPlaying = friend?.nowPlaying;

    final playlists = ref.watch(friendPlaylistsProvider(accountId));
    final favourites = ref.watch(friendFavouritesProvider(accountId));
    final history = ref.watch(friendRecentHistoryProvider(accountId));

    Future<void> refreshAll() async {
      ref.invalidate(friendPlaylistsProvider(accountId));
      ref.invalidate(friendFavouritesProvider(accountId));
      ref.invalidate(friendRecentHistoryProvider(accountId));
      await ref.read(friendsOverviewProvider.notifier).refresh();
    }

    return Scaffold(
      body: RefreshIndicator(
        edgeOffset: MediaQuery.paddingOf(context).top,
        onRefresh: refreshAll,
        child: ContentFrame(
          child: PageListView(
            children: [
              BackButtonRow(onBack: () => context.router.maybePop()),
              _FriendHeader(
                name: name,
                handle: username,
                avatarUrl: avatar,
                nowPlaying: nowPlaying,
                trailing: IconButton(
                  tooltip: 'commonRefresh'.tr(),
                  onPressed: refreshAll,
                  icon: const Icon(Symbols.refresh_rounded),
                ),
              ),
              SectionLabel('friendPlaylistsTitle'.tr()),
              _FriendPlaylistsSection(
                playlists: playlists,
                ownerName: name,
                onRetry: () =>
                    ref.invalidate(friendPlaylistsProvider(accountId)),
              ),
              SectionLabel('friendFavouritesTitle'.tr()),
              _FriendFavouritesSection(
                favourites: favourites,
                onRetry: () =>
                    ref.invalidate(friendFavouritesProvider(accountId)),
              ),
              SectionLabel('friendRecentPlaysTitle'.tr()),
              _FriendHistorySection(
                history: history,
                onRetry: () =>
                    ref.invalidate(friendRecentHistoryProvider(accountId)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FriendHeader extends ConsumerWidget {
  final String name;
  final String? handle;
  final String? avatarUrl;
  final PresenceActivity? nowPlaying;
  final Widget? trailing;

  const _FriendHeader({
    required this.name,
    this.handle,
    this.avatarUrl,
    this.nowPlaying,
    this.trailing,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final initial = name.isNotEmpty ? name.characters.first.toUpperCase() : '?';

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        SolSpace.xxl,
        SolSpace.sm,
        SolSpace.xxl,
        SolSpace.lg,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            spacing: SolSpace.lg,
            children: [
              ClipOval(
                child: Container(
                  width: 64,
                  height: 64,
                  color: scheme.primaryContainer,
                  child: avatarUrl != null && avatarUrl!.isNotEmpty
                      ? CachedNetworkImage(
                          url: avatarUrl,
                          size: 64,
                          fit: BoxFit.cover,
                          placeholder: _initial(scheme, initial),
                          errorBuilder: (_, _, _) => _initial(scheme, initial),
                        )
                      : _initial(scheme, initial),
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (handle != null && handle!.isNotEmpty)
                      Text(
                        '@$handle',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                  ],
                ),
              ),
              ?trailing,
            ],
          ),
          if (nowPlaying != null &&
              nowPlaying!.title != null &&
              nowPlaying!.title!.isNotEmpty) ...[
            const SizedBox(height: SolSpace.md),
            IslandCard(
              padding: EdgeInsets.zero,
              child: InkWell(
                borderRadius: BorderRadius.circular(SolRadius.lg),
                onTap: () => playFleetTrack(
                  context,
                  ref,
                  title: nowPlaying!.title!,
                  artist: nowPlaying!.subtitle,
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: SolSpace.lg,
                    vertical: SolSpace.md,
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Symbols.graphic_eq_rounded,
                        size: 20,
                        color: scheme.primary,
                      ),
                      const SizedBox(width: SolSpace.sm),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              'friendListeningNow'.tr(),
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: scheme.primary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            Text(
                              [
                                nowPlaying!.title!,
                                if (nowPlaying!.subtitle != null &&
                                    nowPlaying!.subtitle!.isNotEmpty)
                                  nowPlaying!.subtitle!,
                              ].join(' · '),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Icon(
                        Symbols.play_arrow_rounded,
                        color: scheme.onSurfaceVariant,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _initial(ColorScheme scheme, String initial) => Center(
    child: Text(
      initial,
      style: TextStyle(
        color: scheme.onPrimaryContainer,
        fontWeight: FontWeight.bold,
        fontSize: 24,
      ),
    ),
  );
}

class _FriendPlaylistsSection extends StatelessWidget {
  final AsyncValue<List<PulsarPlaylist>> playlists;
  final String ownerName;
  final VoidCallback onRetry;

  const _FriendPlaylistsSection({
    required this.playlists,
    required this.ownerName,
    required this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return playlists.when(
      data: (list) {
        if (list.isEmpty) {
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: SolSpace.xxl),
            child: Text(
              'friendPlaylistsEmpty'.tr(),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          );
        }
        return SizedBox(
          height: 212,
          child: HoverHorizontalScrollList(
            padding: const EdgeInsets.symmetric(horizontal: SolSpace.xl),
            itemCount: list.length,
            separatorWidth: SolSpace.md,
            itemBuilder: (context, index) {
              final playlist = list[index];
              return _FriendPlaylistCard(
                playlist: playlist,
                onTap: () => context.router.push(
                  PulsarPlaylistDetailRoute(
                    playlistId: playlist.id,
                    playlistName: playlist.name,
                    ownerName: ownerName,
                  ),
                ),
              );
            },
          ),
        );
      },
      loading: () => const Padding(
        padding: EdgeInsets.symmetric(vertical: SolSpace.lg),
        child: Center(child: CircularProgressIndicator.adaptive()),
      ),
      error: (_, _) => _SectionErrorRow(onRetry: onRetry),
    );
  }
}

class _FriendPlaylistCard extends StatelessWidget {
  final PulsarPlaylist playlist;
  final VoidCallback onTap;

  const _FriendPlaylistCard({required this.playlist, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final art = playlist.artworkUrl;
    final placeholder = ColoredBox(
      color: scheme.surfaceContainerHighest,
      child: Icon(
        Symbols.queue_music_rounded,
        size: 36,
        color: scheme.onSurfaceVariant.withValues(alpha: 0.7),
      ),
    );
    return SizedBox(
      width: 148,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(SolRadius.sm),
        child: Padding(
          padding: const EdgeInsets.all(SolSpace.xs),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(SolRadius.sm),
                child: SizedBox.square(
                  dimension: 140,
                  child: art != null && art.isNotEmpty
                      ? CachedNetworkImage(
                          url: art,
                          size: 140,
                          fit: BoxFit.cover,
                          placeholder: placeholder,
                          errorBuilder: (_, _, _) => placeholder,
                        )
                      : placeholder,
                ),
              ),
              const SizedBox(height: SolSpace.sm),
              Text(
                playlist.name.isEmpty
                    ? 'pulsarPlaylistKind'.tr()
                    : playlist.name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                  height: 1.25,
                ),
              ),
              if (playlist.description != null &&
                  playlist.description!.isNotEmpty)
                Text(
                  playlist.description!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FriendFavouritesSection extends StatefulWidget {
  final AsyncValue<List<PlaylistItem>> favourites;
  final VoidCallback onRetry;

  const _FriendFavouritesSection({
    required this.favourites,
    required this.onRetry,
  });

  @override
  State<_FriendFavouritesSection> createState() =>
      _FriendFavouritesSectionState();
}

class _FriendFavouritesSectionState extends State<_FriendFavouritesSection> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return widget.favourites.when(
      data: (items) {
        final valid = [
          for (final item in items)
            if (item.catalogItem != null) item,
        ];
        if (valid.isEmpty) {
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: SolSpace.xxl),
            child: Text(
              'friendFavouritesEmpty'.tr(),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          );
        }
        final canExpand = valid.length > _friendListPreviewLimit;
        final visibleCount = (!canExpand || _expanded)
            ? valid.length
            : _friendListPreviewLimit;

        return IslandCard(
          margin: const EdgeInsets.symmetric(horizontal: SolSpace.xl),
          padding: const EdgeInsets.symmetric(vertical: SolSpace.sm),
          child: Column(
            children: [
              for (var i = 0; i < visibleCount; i++)
                _FavouriteTrackRow(item: valid[i]),
              if (canExpand)
                Align(
                  alignment: Alignment.centerRight,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(
                      SolSpace.md,
                      SolSpace.xs,
                      SolSpace.md,
                      0,
                    ),
                    child: TextButton(
                      onPressed: () => setState(() => _expanded = !_expanded),
                      style: TextButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(
                          horizontal: SolSpace.sm,
                        ),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      child: Text(
                        _expanded
                            ? 'profileShowLess'.tr()
                            : 'searchSeeAll'.tr(args: ['${valid.length}']),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
      loading: () => const Padding(
        padding: EdgeInsets.symmetric(vertical: SolSpace.lg),
        child: Center(child: CircularProgressIndicator.adaptive()),
      ),
      error: (_, _) => _SectionErrorRow(onRetry: widget.onRetry),
    );
  }
}

class _FavouriteTrackRow extends ConsumerWidget {
  final PlaylistItem item;

  const _FavouriteTrackRow({required this.item});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final track = item.catalogItem!;
    final ownArt = track.artworkUrl;
    final resolvedArt = ownArt != null && ownArt.isNotEmpty
        ? ownArt
        : ref
              .watch(
                trackFallbackArtworkProvider(
                  title: track.title,
                  artist: track.subtitle,
                ),
              )
              .value;
    final fallbackIcon = switch (item.kind) {
      FavouriteKind.album => Symbols.album_rounded,
      FavouriteKind.playlist => Symbols.queue_music_rounded,
      FavouriteKind.track => Symbols.music_note_rounded,
    };

    return InkWell(
      onTap: item.kind.isCollection
          ? null
          : () => playFleetTrack(
              context,
              ref,
              title: track.title,
              artist: track.subtitle,
            ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: SolSpace.lg,
          vertical: SolSpace.sm,
        ),
        child: Row(
          children: [
            _RowThumb(url: resolvedArt, fallbackIcon: fallbackIcon),
            const SizedBox(width: SolSpace.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    track.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (track.subtitle != null && track.subtitle!.isNotEmpty)
                    Text(
                      track.subtitle!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                ],
              ),
            ),
            if (!item.kind.isCollection)
              Icon(
                Symbols.play_arrow_rounded,
                size: 18,
                color: theme.colorScheme.onSurfaceVariant,
              ),
          ],
        ),
      ),
    );
  }
}

class _FriendHistorySection extends StatefulWidget {
  final AsyncValue<List<PulsarScrobble>> history;
  final VoidCallback onRetry;

  const _FriendHistorySection({required this.history, required this.onRetry});

  @override
  State<_FriendHistorySection> createState() => _FriendHistorySectionState();
}

class _FriendHistorySectionState extends State<_FriendHistorySection> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return widget.history.when(
      data: (scrobbles) {
        if (scrobbles.isEmpty) {
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: SolSpace.xxl),
            child: Text(
              'friendRecentPlaysEmpty'.tr(),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          );
        }
        final canExpand = scrobbles.length > _friendListPreviewLimit;
        final visibleCount = (!canExpand || _expanded)
            ? scrobbles.length
            : _friendListPreviewLimit;

        return IslandCard(
          margin: const EdgeInsets.symmetric(horizontal: SolSpace.xl),
          padding: const EdgeInsets.symmetric(vertical: SolSpace.sm),
          child: Column(
            children: [
              for (var i = 0; i < visibleCount; i++)
                _ScrobbleTrackRow(scrobble: scrobbles[i]),
              if (canExpand)
                Align(
                  alignment: Alignment.centerRight,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(
                      SolSpace.md,
                      SolSpace.xs,
                      SolSpace.md,
                      0,
                    ),
                    child: TextButton(
                      onPressed: () => setState(() => _expanded = !_expanded),
                      style: TextButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(
                          horizontal: SolSpace.sm,
                        ),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      child: Text(
                        _expanded
                            ? 'profileShowLess'.tr()
                            : 'searchSeeAll'.tr(args: ['${scrobbles.length}']),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
      loading: () => const Padding(
        padding: EdgeInsets.symmetric(vertical: SolSpace.lg),
        child: Center(child: CircularProgressIndicator.adaptive()),
      ),
      error: (_, _) => _SectionErrorRow(onRetry: widget.onRetry),
    );
  }
}

class _ScrobbleTrackRow extends ConsumerWidget {
  final PulsarScrobble scrobble;

  const _ScrobbleTrackRow({required this.scrobble});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final ownArt = scrobble.effectiveArtworkUrl;
    final resolvedArt = ownArt != null && ownArt.isNotEmpty
        ? ownArt
        : ref
              .watch(
                trackFallbackArtworkProvider(
                  title: scrobble.title,
                  artist: scrobble.subtitle,
                ),
              )
              .value;
    return InkWell(
      onTap: () => playFleetTrack(
        context,
        ref,
        title: scrobble.title,
        artist: scrobble.subtitle,
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: SolSpace.lg,
          vertical: SolSpace.sm,
        ),
        child: Row(
          children: [
            _RowThumb(
              url: resolvedArt,
              fallbackIcon: Symbols.music_note_rounded,
            ),
            const SizedBox(width: SolSpace.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    scrobble.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (scrobble.subtitle != null &&
                      scrobble.subtitle!.isNotEmpty)
                    Text(
                      scrobble.subtitle!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: SolSpace.sm),
            Text(
              formatRelativeTime(scrobble.playedAt.toLocal()),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RowThumb extends StatelessWidget {
  final String? url;
  final IconData fallbackIcon;

  static const _size = 40.0;

  const _RowThumb({required this.url, required this.fallbackIcon});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final placeholder = ClipRRect(
      borderRadius: BorderRadius.circular(SolRadius.xs),
      child: ColoredBox(
        color: scheme.surfaceContainerHighest,
        child: Icon(
          fallbackIcon,
          size: _size * 0.5,
          color: scheme.onSurfaceVariant.withValues(alpha: 0.7),
        ),
      ),
    );
    return SizedBox.square(
      dimension: _size,
      child: url == null || url!.isEmpty
          ? placeholder
          : ClipRRect(
              borderRadius: BorderRadius.circular(SolRadius.xs),
              child: CachedNetworkImage(
                url: url,
                size: _size,
                fit: BoxFit.cover,
                placeholder: placeholder,
                errorBuilder: (_, _, _) => placeholder,
              ),
            ),
    );
  }
}

class _SectionErrorRow extends StatelessWidget {
  final VoidCallback onRetry;

  const _SectionErrorRow({required this.onRetry});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: SolSpace.xxl),
      child: Row(
        children: [
          Expanded(
            child: Text(
              'friendSectionError'.tr(),
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          TextButton(onPressed: onRetry, child: Text('commonTryAgain'.tr())),
        ],
      ),
    );
  }
}
