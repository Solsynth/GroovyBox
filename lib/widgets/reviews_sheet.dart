import 'package:easy_localization/easy_localization.dart';
import 'package:groovy_box/core/responsive.dart';
import 'package:groovy_box/core/theme.dart';
import 'package:groovy_box/library/models.dart';
import 'package:groovy_box/library/providers.dart';
import 'package:groovy_box/pulsar/client.dart';
import 'package:groovy_box/pulsar/metadata.dart';
import 'package:groovy_box/pulsar/models.dart';
import 'package:groovy_box/pulsar/providers.dart';
import 'package:groovy_box/solarpass/login_dialog.dart';
import 'package:groovy_box/solarpass/providers.dart';
import 'package:groovy_box/widgets/cached_image.dart';
import 'package:groovy_box/widgets/common.dart';
import 'package:groovy_box/widgets/format.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

/// Opens the Pulsar reviews sheet for a single track.
Future<void> showTrackReviewsSheet(BuildContext context, LibrarySong song) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: Theme.of(context).colorScheme.surface,
    builder: (_) => ReviewsSheet.forTrack(song: song),
  );
}

/// Opens the Pulsar reviews sheet for an album.
Future<void> showAlbumReviewsSheet(
  BuildContext context, {
  required String title,
  String? artist,
  String? catalogId,
  String? artworkUrl,
  required String sourceId,
  required String albumId,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: Theme.of(context).colorScheme.surface,
    builder: (_) => ReviewsSheet.forAlbum(
      title: title,
      artist: artist,
      initialCatalogId: catalogId,
      artworkUrl: artworkUrl,
      sourceId: sourceId,
      albumId: albumId,
    ),
  );
}

/// Bottom sheet displaying Pulsar community & friends reviews for a track or
/// album, with an inline editor for the signed-in user's 1–10 rating and note.
class ReviewsSheet extends ConsumerStatefulWidget {
  final String title;
  final String? subtitle;
  final LibrarySong? song;
  final String? initialCatalogId;
  final String? artworkUrl;
  final String? albumSourceId;
  final String? albumId;

  ReviewsSheet.forTrack({super.key, required LibrarySong this.song})
    : title = song.playing.title,
      subtitle = song.playing.artist ?? song.playing.album,
      initialCatalogId = null,
      artworkUrl = null,
      albumSourceId = null,
      albumId = null;

  const ReviewsSheet.forAlbum({
    super.key,
    required this.title,
    String? artist,
    this.initialCatalogId,
    this.artworkUrl,
    required String sourceId,
    required String this.albumId,
  }) : subtitle = artist,
       song = null,
       albumSourceId = sourceId;

  @override
  ConsumerState<ReviewsSheet> createState() => _ReviewsSheetState();
}

class _ReviewsSheetState extends ConsumerState<ReviewsSheet> {
  final _bodyController = TextEditingController();
  String? _createdCatalogId;
  int? _rating;
  bool _friendsOnly = false;
  bool _saving = false;
  bool _hydratedMine = false;
  String? _hydratedReviewId;

  @override
  void dispose() {
    _bodyController.dispose();
    super.dispose();
  }

  String? _resolveCatalogId() {
    if (_createdCatalogId != null && _createdCatalogId!.isNotEmpty) {
      return _createdCatalogId;
    }
    if (widget.initialCatalogId != null &&
        widget.initialCatalogId!.isNotEmpty) {
      return widget.initialCatalogId;
    }
    final song = widget.song;
    if (song != null) {
      return ref.watch(pulsarTrackCatalogIdProvider(song)).value;
    }
    return null;
  }

  Future<String> _ensureCatalogId() async {
    final existing = _resolveCatalogId();
    if (existing != null && existing.isNotEmpty) return existing;

    final session = await ref
        .read(solarpassSessionProvider.notifier)
        .validSession();
    if (session == null) {
      throw PulsarException(
        statusCode: 401,
        code: 'NO_SESSION',
        message: 'reviewsSignInPrompt'.tr(),
      );
    }

    final client = ref.read(pulsarClientProvider);
    final sources = ref.read(librarySourceByIdProvider);
    final song = widget.song;
    if (song != null) {
      final share = await client.shareTrack(
        session,
        title: song.title,
        artist: song.artist,
        album: song.album,
        artworkUrl: sources[song.sourceId]?.artworkUri(song.artId)?.toString(),
        durationSeconds: song.duration.inSeconds,
        trackKey: pulsarTrackKey(song, sources),
      );
      _createdCatalogId = share.item.id;
      ref.invalidate(pulsarTrackCatalogIdProvider(song));
      return share.item.id;
    }

    final providerKey = pulsarCollectionKeyOf((
      kind: FavouriteKind.album,
      sourceId: resolvePulsarSourceId(widget.albumSourceId ?? '', sources),
      id: widget.albumId ?? widget.title,
    ));
    final item = await client.submitCatalogMetadata(
      session,
      PulsarEntityMetadata(
        domain: 'music',
        title: widget.title,
        subtitle: widget.subtitle,
        artworkUrl: widget.artworkUrl,
      ),
      provider: pulsarProviderKey,
      providerKey: providerKey,
    );
    _createdCatalogId = item.id;
    return item.id;
  }

  void _invalidateFor(String catalogId) {
    ref.invalidate(pulsarReviewStatsProvider(catalogId));
    ref.invalidate(pulsarMyReviewProvider(catalogId));
    ref.invalidate(pulsarReviewsProvider(catalogId, friendsOnly: false));
    ref.invalidate(pulsarReviewsProvider(catalogId, friendsOnly: true));
  }

  Future<void> _save() async {
    final trimmed = _bodyController.text.trim();
    if (_rating == null && trimmed.isEmpty) {
      ScaffoldMessenger.maybeOf(
        context,
      )?.showSnackBar(SnackBar(content: Text('reviewsEmptyValidation'.tr())));
      return;
    }
    setState(() => _saving = true);
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      final session = await ref
          .read(solarpassSessionProvider.notifier)
          .validSession();
      if (session == null) {
        messenger?.showSnackBar(
          SnackBar(content: Text('reviewsSignInPrompt'.tr())),
        );
        return;
      }
      final catalogId = await _ensureCatalogId();
      await ref
          .read(pulsarClientProvider)
          .putReview(
            session,
            PulsarReviewPayload(
              catalogId: catalogId,
              rating: _rating,
              body: trimmed.isEmpty ? null : trimmed,
            ),
          );
      _invalidateFor(catalogId);
      if (mounted) {
        setState(() {});
        messenger?.showSnackBar(SnackBar(content: Text('reviewsSaved'.tr())));
      }
    } catch (error) {
      messenger?.showSnackBar(
        SnackBar(content: Text(describeServerError(error))),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _delete(String catalogId, String reviewId) async {
    setState(() => _saving = true);
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      final session = await ref
          .read(solarpassSessionProvider.notifier)
          .validSession();
      if (session == null) return;
      await ref.read(pulsarClientProvider).deleteReview(session, reviewId);
      _invalidateFor(catalogId);
      if (mounted) {
        setState(() {
          _rating = null;
          _bodyController.clear();
          _hydratedReviewId = null;
          _hydratedMine = true;
        });
        messenger?.showSnackBar(SnackBar(content: Text('reviewsDeleted'.tr())));
      }
    } catch (error) {
      messenger?.showSnackBar(
        SnackBar(content: Text(describeServerError(error))),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final session = ref.watch(pulsarSessionProvider).value;
    final signedIn = session != null;
    final myAccount = ref.watch(solarpassAccountProvider).value;
    final friends = ref.watch(friendsOverviewProvider).value ?? const [];
    final friendById = {for (final f in friends) f.account.id: f.account};

    final catalogId = _resolveCatalogId();
    final stats = catalogId == null
        ? const AsyncData(PulsarReviewStats(average: 0, count: 0))
        : ref.watch(pulsarReviewStatsProvider(catalogId));
    final myReviewAsync = catalogId == null
        ? const AsyncData<PulsarReview?>(null)
        : ref.watch(pulsarMyReviewProvider(catalogId));
    final reviewsAsync = catalogId == null
        ? const AsyncData<List<PulsarReview>>([])
        : ref.watch(
            pulsarReviewsProvider(catalogId, friendsOnly: _friendsOnly),
          );

    final myReview = myReviewAsync.value;
    if (myReview != null &&
        (!_hydratedMine || _hydratedReviewId != myReview.id)) {
      _hydratedMine = true;
      _hydratedReviewId = myReview.id;
      _rating = myReview.rating;
      _bodyController.text = myReview.body ?? '';
    }

    final height = MediaQuery.sizeOf(context).height * 0.78;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    // The keyboard already covers the shell's chrome, so only reserve the
    // dock and tab capsule while it is down.
    final chromeInset = bottomInset == 0
        ? solSheetBottomInset(context, includeSafeArea: false)
        : 0.0;

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(bottom: bottomInset + chromeInset),
        child: SizedBox(
          height: height,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Header: item title, subtitle, and aggregate rating pill.
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  SolSpace.xl,
                  SolSpace.xs,
                  SolSpace.xl,
                  SolSpace.md,
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            widget.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          if (widget.subtitle != null &&
                              widget.subtitle!.isNotEmpty)
                            Text(
                              widget.subtitle!,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                        ],
                      ),
                    ),
                    if (stats.value case final s? when s.count > 0) ...[
                      const SizedBox(width: SolSpace.md),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: SolSpace.sm,
                          vertical: SolSpace.xs,
                        ),
                        decoration: BoxDecoration(
                          color: scheme.primaryContainer,
                          borderRadius: BorderRadius.circular(SolRadius.sm),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Symbols.star_rounded,
                              size: 16,
                              fill: 1,
                              color: scheme.onPrimaryContainer,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              '${s.average.toStringAsFixed(1)}/10 · ${s.count}',
                              style: theme.textTheme.labelMedium?.copyWith(
                                color: scheme.onPrimaryContainer,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(
                    SolSpace.xl,
                    0,
                    SolSpace.xl,
                    SolSpace.xl,
                  ),
                  children: [
                    // Composer card
                    IslandCard(
                      padding: const EdgeInsets.all(SolSpace.lg),
                      child: !signedIn
                          ? Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    'reviewsSignInPrompt'.tr(),
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: scheme.onSurfaceVariant,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: SolSpace.sm),
                                FilledButton(
                                  onPressed: () =>
                                      SolarpassLoginDialog.show(context),
                                  child: Text('solarpassConnectButton'.tr()),
                                ),
                              ],
                            )
                          : Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        myReview != null
                                            ? 'reviewsYourReview'.tr()
                                            : 'reviewsWriteTitle'.tr(),
                                        style: theme.textTheme.titleSmall
                                            ?.copyWith(
                                              fontWeight: FontWeight.w700,
                                            ),
                                      ),
                                    ),
                                    if (_rating != null)
                                      Text(
                                        '$_rating / 10',
                                        style: theme.textTheme.labelMedium
                                            ?.copyWith(
                                              color: scheme.primary,
                                              fontWeight: FontWeight.w700,
                                            ),
                                      ),
                                  ],
                                ),
                                const SizedBox(height: SolSpace.sm),
                                Wrap(
                                  spacing: 6,
                                  runSpacing: 6,
                                  children: [
                                    for (var score = 1; score <= 10; score++)
                                      ChoiceChip(
                                        label: Text('$score'),
                                        selected: _rating == score,
                                        visualDensity: VisualDensity.compact,
                                        onSelected: _saving
                                            ? null
                                            : (selected) => setState(
                                                () => _rating = selected
                                                    ? score
                                                    : null,
                                              ),
                                      ),
                                  ],
                                ),
                                const SizedBox(height: SolSpace.md),
                                TextField(
                                  controller: _bodyController,
                                  enabled: !_saving,
                                  minLines: 2,
                                  maxLines: 4,
                                  decoration: InputDecoration(
                                    hintText: 'reviewsBodyHint'.tr(),
                                    border: const OutlineInputBorder(),
                                    isDense: true,
                                  ),
                                ),
                                const SizedBox(height: SolSpace.md),
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.end,
                                  children: [
                                    if (myReview != null && catalogId != null)
                                      TextButton(
                                        onPressed: _saving
                                            ? null
                                            : () => _delete(
                                                catalogId,
                                                myReview.id,
                                              ),
                                        child: Text(
                                          'commonDelete'.tr(),
                                          style: TextStyle(color: scheme.error),
                                        ),
                                      ),
                                    const SizedBox(width: SolSpace.sm),
                                    FilledButton(
                                      onPressed: _saving ? null : _save,
                                      child: _saving
                                          ? const SizedBox.square(
                                              dimension: 16,
                                              child: CircularProgressIndicator(
                                                strokeWidth: 2,
                                              ),
                                            )
                                          : Text('commonSave'.tr()),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                    ),
                    const SizedBox(height: SolSpace.lg),
                    // Filter header
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'reviewsTitle'.tr(),
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        if (signedIn)
                          SegmentedButton<bool>(
                            segments: [
                              ButtonSegment(
                                value: false,
                                label: Text('reviewsFilterAll'.tr()),
                              ),
                              ButtonSegment(
                                value: true,
                                label: Text('reviewsFilterFriends'.tr()),
                              ),
                            ],
                            selected: {_friendsOnly},
                            onSelectionChanged: (sel) =>
                                setState(() => _friendsOnly = sel.first),
                            style: const ButtonStyle(
                              visualDensity: VisualDensity.compact,
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: SolSpace.sm),
                    ...reviewsAsync.when(
                      data: (list) {
                        if (list.isEmpty) {
                          return [
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                vertical: SolSpace.lg,
                              ),
                              child: Text(
                                _friendsOnly
                                    ? 'reviewsEmptyFriends'.tr()
                                    : 'reviewsEmpty'.tr(),
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                          ];
                        }
                        return [
                          for (final review in list)
                            Padding(
                              padding: const EdgeInsets.only(
                                bottom: SolSpace.sm,
                              ),
                              child: _ReviewCard(
                                review: review,
                                authorName: review.accountId == myAccount?.id
                                    ? myAccount!.displayName
                                    : friendById[review.accountId]
                                              ?.displayName ??
                                          'reviewsAnonymousAuthor'.tr(),
                                avatarUrl: review.accountId == myAccount?.id
                                    ? myAccount!.avatarUrl
                                    : friendById[review.accountId]?.avatarUrl,
                              ),
                            ),
                        ];
                      },
                      loading: () => const [
                        Padding(
                          padding: EdgeInsets.symmetric(vertical: SolSpace.xl),
                          child: Center(
                            child: CircularProgressIndicator.adaptive(),
                          ),
                        ),
                      ],
                      error: (error, _) => [
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            vertical: SolSpace.md,
                          ),
                          child: Text(
                            describeServerError(error),
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: scheme.error,
                            ),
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
      ),
    );
  }
}

class _ReviewCard extends StatelessWidget {
  final PulsarReview review;
  final String authorName;
  final String? avatarUrl;

  const _ReviewCard({
    required this.review,
    required this.authorName,
    this.avatarUrl,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final initial = authorName.isNotEmpty
        ? authorName.characters.first.toUpperCase()
        : '?';
    final fallback = CircleAvatar(
      radius: 14,
      backgroundColor: scheme.primaryContainer,
      child: Text(
        initial,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          color: scheme.onPrimaryContainer,
        ),
      ),
    );
    final when = review.updatedAt ?? review.createdAt;

    return IslandCard(
      padding: const EdgeInsets.all(SolSpace.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              SizedBox.square(
                dimension: 28,
                child: avatarUrl != null && avatarUrl!.isNotEmpty
                    ? ClipOval(
                        child: CachedNetworkImage(
                          url: avatarUrl,
                          size: 28,
                          fit: BoxFit.cover,
                          placeholder: fallback,
                          errorBuilder: (_, _, _) => fallback,
                        ),
                      )
                    : fallback,
              ),
              const SizedBox(width: SolSpace.sm),
              Expanded(
                child: Text(
                  authorName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (review.rating != null) ...[
                Icon(
                  Symbols.star_rounded,
                  size: 16,
                  fill: 1,
                  color: scheme.primary,
                ),
                const SizedBox(width: 2),
                Text(
                  '${review.rating}/10',
                  style: theme.textTheme.labelMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: scheme.primary,
                  ),
                ),
              ],
              if (when != null) ...[
                const SizedBox(width: SolSpace.sm),
                Text(
                  formatRelativeTime(when.toLocal()),
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ],
          ),
          if (review.body != null && review.body!.trim().isNotEmpty) ...[
            const SizedBox(height: SolSpace.sm),
            Text(
              review.body!.trim(),
              style: theme.textTheme.bodyMedium?.copyWith(height: 1.45),
            ),
          ],
        ],
      ),
    );
  }
}
