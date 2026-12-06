import 'package:easy_localization/easy_localization.dart';
import 'package:groovy_box/core/theme.dart';
import 'package:groovy_box/library/providers.dart';
import 'package:groovy_box/player/player.dart';
import 'package:groovy_box/pulsar/models.dart';
import 'package:groovy_box/pulsar/providers.dart';
import 'package:groovy_box/widgets/cached_image.dart';
import 'package:groovy_box/widgets/format.dart';
import 'package:groovy_box/widgets/hover_horizontal_scroll_list.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

/// Resolves a fleet-reported track (title + optional artist) against the
/// user's connected libraries and plays the best match, or shows a snackbar
/// when no connected source holds it.
Future<void> playFleetTrack(
  BuildContext context,
  WidgetRef ref, {
  required String title,
  String? artist,
}) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  final query = [
    title.trim(),
    if (artist != null && artist.trim().isNotEmpty) artist.trim(),
  ].join(' ');
  if (query.isEmpty) return;

  final matches = await ref
      .read(libraryAggregatorProvider)
      .searchCatalogue(query, limit: 5);
  final song = matches.firstOrNull;
  if (song == null) {
    messenger?.showSnackBar(
      SnackBar(content: Text('friendsTrackUnavailable'.tr())),
    );
    return;
  }
  await ref.read(playbackProvider.notifier).playQueue([song]);
}

/// What the account's friends are listening to right now and played recently.
///
/// Live presence rows sit up top when any friend has an active session;
/// friends' recent scrobbles follow as a horizontal shelf of cover cards so
/// the dashboard always has something to discover even when nobody is live.
class FriendsListeningRows extends ConsumerWidget {
  const FriendsListeningRows({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final live = ref.watch(friendListeningFeedProvider).value ?? const [];
    final recent = ref.watch(friendsRecentPlaysFeedProvider);

    if (live.isEmpty && recent.isEmpty) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (live.isNotEmpty) ...[
          for (final friend in live)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: SolSpace.xxl),
              child: _FriendLiveRow(friend: friend),
            ),
          if (recent.isNotEmpty) const SizedBox(height: SolSpace.md),
        ],
        if (recent.isNotEmpty) _FriendsRecentShelf(plays: recent),
      ],
    );
  }
}

/// One friend actively listening right now.
class _FriendLiveRow extends ConsumerWidget {
  final FriendListening friend;

  const _FriendLiveRow({required this.friend});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final activity = friend.nowPlaying!;
    final avatar = friend.account.avatarUrl;
    final title = activity.title;
    final subtitle = activity.subtitle;
    final fallback = CircleAvatar(
      child: Text(
        friend.account.displayName.isEmpty
            ? '?'
            : friend.account.displayName[0].toUpperCase(),
      ),
    );
    return InkWell(
      borderRadius: BorderRadius.circular(SolRadius.sm),
      onTap: title == null || title.isEmpty
          ? null
          : () => playFleetTrack(context, ref, title: title, artist: subtitle),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          vertical: SolSpace.xs,
          horizontal: SolSpace.xs,
        ),
        child: Row(
          children: [
            SizedBox(
              width: 36,
              height: 36,
              child: avatar != null && avatar.isNotEmpty
                  ? ClipOval(
                      child: CachedNetworkImage(
                        url: avatar,
                        size: 36,
                        fit: BoxFit.cover,
                        placeholder: fallback,
                        errorBuilder: (_, _, _) => fallback,
                      ),
                    )
                  : fallback,
            ),
            const SizedBox(width: SolSpace.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    friend.account.displayName,
                    style: Theme.of(context).textTheme.titleSmall,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    [
                      if (title != null && title.isNotEmpty) title,
                      if (subtitle != null && subtitle.isNotEmpty) subtitle,
                    ].join(' · '),
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            Icon(
              Symbols.graphic_eq_rounded,
              size: 18,
              color: Theme.of(context).colorScheme.primary,
            ),
          ],
        ),
      ),
    );
  }
}

/// Horizontal shelf of tracks friends played recently.
class _FriendsRecentShelf extends StatelessWidget {
  final List<FriendRecentPlay> plays;

  const _FriendsRecentShelf({required this.plays});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 256,
      child: HoverHorizontalScrollList(
        padding: const EdgeInsets.symmetric(horizontal: SolSpace.xl),
        itemCount: plays.length,
        separatorWidth: SolSpace.md,
        itemBuilder: (context, index) => _FriendRecentCard(play: plays[index]),
      ),
    );
  }
}

class _FriendRecentCard extends ConsumerStatefulWidget {
  final FriendRecentPlay play;

  const _FriendRecentCard({required this.play});

  @override
  ConsumerState<_FriendRecentCard> createState() => _FriendRecentCardState();
}

class _FriendRecentCardState extends ConsumerState<_FriendRecentCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scrobble = widget.play.scrobble;
    final account = widget.play.account;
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
    final friendLabel = [
      if (account != null && account.displayName.isNotEmpty)
        account.displayName,
      formatRelativeTime(scrobble.playedAt.toLocal()),
    ].join(' · ');

    return SizedBox(
      width: 168,
      child: MouseRegion(
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: InkWell(
          onTap: () => playFleetTrack(
            context,
            ref,
            title: scrobble.title,
            artist: scrobble.subtitle,
          ),
          borderRadius: BorderRadius.circular(SolRadius.sm),
          hoverColor: Colors.transparent,
          child: Padding(
            padding: const EdgeInsets.all(SolSpace.xs),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AnimatedScale(
                  scale: _hovered ? 1.018 : 1,
                  duration: const Duration(milliseconds: 180),
                  curve: Curves.easeOutCubic,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(SolRadius.sm),
                      border: Border.all(
                        color: theme.colorScheme.outlineVariant.withValues(
                          alpha: 0.28,
                        ),
                        width: 0.5,
                      ),
                      boxShadow: _hovered
                          ? [
                              BoxShadow(
                                color: theme.colorScheme.shadow.withValues(
                                  alpha: 0.22,
                                ),
                                blurRadius: 18,
                                offset: const Offset(0, 8),
                              ),
                            ]
                          : null,
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(SolRadius.sm),
                      child: SizedBox.square(
                        dimension: 160,
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            _CoverImage(url: resolvedArt),
                            AnimatedOpacity(
                              opacity: _hovered ? 1 : 0,
                              duration: const Duration(milliseconds: 150),
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    begin: Alignment.topCenter,
                                    end: Alignment.bottomCenter,
                                    colors: [
                                      Colors.transparent,
                                      Colors.black.withValues(alpha: 0.26),
                                    ],
                                  ),
                                ),
                                child: Align(
                                  alignment: Alignment.bottomLeft,
                                  child: Padding(
                                    padding: const EdgeInsets.all(SolSpace.sm),
                                    child: Container(
                                      width: 30,
                                      height: 30,
                                      decoration: BoxDecoration(
                                        color: Colors.black.withValues(
                                          alpha: 0.58,
                                        ),
                                        shape: BoxShape.circle,
                                      ),
                                      child: const Icon(
                                        Symbols.play_arrow_rounded,
                                        size: 18,
                                        fill: 1,
                                        color: Colors.white,
                                      ),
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
                const SizedBox(height: SolSpace.sm),
                Row(
                  children: [
                    if (account != null) ...[
                      _MiniAvatar(account: account),
                      const SizedBox(width: 6),
                    ],
                    Expanded(
                      child: Text(
                        friendLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  scrobble.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                    height: 1.25,
                  ),
                ),
                if (scrobble.subtitle != null &&
                    scrobble.subtitle!.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    scrobble.subtitle!,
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
}

class _CoverImage extends StatelessWidget {
  final String? url;

  const _CoverImage({required this.url});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final placeholder = ColoredBox(
      color: scheme.surfaceContainerHighest,
      child: Icon(
        Symbols.music_note_rounded,
        size: 40,
        color: scheme.onSurfaceVariant.withValues(alpha: 0.6),
      ),
    );
    if (url == null || url!.isEmpty) return placeholder;
    return CachedNetworkImage(
      url: url,
      size: 160,
      fit: BoxFit.cover,
      placeholder: placeholder,
      errorBuilder: (_, _, _) => placeholder,
    );
  }
}

class _MiniAvatar extends StatelessWidget {
  final FriendAccount account;

  const _MiniAvatar({required this.account});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final initial = account.displayName.isEmpty
        ? '?'
        : account.displayName.characters.first.toUpperCase();
    final fallback = CircleAvatar(
      radius: 9,
      backgroundColor: scheme.primaryContainer,
      child: Text(
        initial,
        style: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w700,
          color: scheme.onPrimaryContainer,
        ),
      ),
    );
    final url = account.avatarUrl;
    if (url == null || url.isEmpty) return fallback;
    return ClipOval(
      child: SizedBox.square(
        dimension: 18,
        child: CachedNetworkImage(
          url: url,
          size: 18,
          fit: BoxFit.cover,
          placeholder: fallback,
          errorBuilder: (_, _, _) => fallback,
        ),
      ),
    );
  }
}
