import 'dart:async';

import 'package:easy_localization/easy_localization.dart';
import 'package:groovy_box/core/responsive.dart';
import 'package:groovy_box/core/theme.dart';
import 'package:groovy_box/library/models.dart';
import 'package:groovy_box/library/providers.dart';
import 'package:groovy_box/pulsar/models.dart';
import 'package:groovy_box/pulsar/providers.dart';
import 'package:groovy_box/widgets/artwork.dart';
import 'package:groovy_box/widgets/cached_image.dart';
import 'package:groovy_box/widgets/common.dart';
import 'package:groovy_box/widgets/format.dart';
import 'package:groovy_box/widgets/source_filter_bar.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

/// Lets the user inspect a Solink favourite's remote metadata alongside its
/// current local match and manually pick a different track/version from any
/// connected library.
class FavouriteMatchSheet extends ConsumerStatefulWidget {
  const FavouriteMatchSheet({
    super.key,
    required this.catalogId,
    required this.track,
    required this.currentSong,
  });

  final String catalogId;
  final CatalogItem track;
  final LibrarySong? currentSong;

  static Future<void> show(
    BuildContext context, {
    required String catalogId,
    required CatalogItem track,
    required LibrarySong? currentSong,
  }) => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: Theme.of(context).colorScheme.surface,
    builder: (context) => SizedBox(
      height: MediaQuery.sizeOf(context).height * 0.78,
      child: FavouriteMatchSheet(
        catalogId: catalogId,
        track: track,
        currentSong: currentSong,
      ),
    ),
  );

  @override
  ConsumerState<FavouriteMatchSheet> createState() =>
      _FavouriteMatchSheetState();
}

class _FavouriteMatchSheetState extends ConsumerState<FavouriteMatchSheet> {
  late final TextEditingController _searchController;
  Timer? _debounce;
  List<LibrarySong> _results = const [];
  bool _loading = true;
  Object? _error;
  int _searchGen = 0;
  String? _selectedSourceId;

  @override
  void initState() {
    super.initState();
    final initialQuery = [
      widget.track.title,
      if (widget.track.subtitle case final artist? when artist.isNotEmpty)
        artist,
    ].join(' ');
    _searchController = TextEditingController(text: initialQuery);
    _runSearch(initialQuery);
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  void _onQueryChanged(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), () {
      _runSearch(value);
    });
  }

  Future<void> _runSearch(String rawQuery) async {
    final query = rawQuery.trim();
    final gen = ++_searchGen;
    if (query.isEmpty) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = null;
          _results = const [];
        });
      }
      return;
    }
    if (mounted) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final matches = await ref
          .read(libraryAggregatorProvider)
          .searchCatalogue(query, limit: 25);
      if (!mounted || gen != _searchGen) return;
      setState(() {
        _results = matches;
        _loading = false;
      });
    } catch (error) {
      if (!mounted || gen != _searchGen) return;
      setState(() {
        _error = error;
        _loading = false;
      });
    }
  }

  Future<void> _pick(LibrarySong song) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    await ref
        .read(solarFavouriteSongsProvider.notifier)
        .setManualMatch(
          widget.catalogId,
          song,
          previousSong: widget.currentSong,
        );
    if (!mounted) return;
    Navigator.of(context).maybePop();
    messenger?.showSnackBar(
      SnackBar(
        content: Text('favouriteMatchUpdated'.tr(args: [widget.track.title])),
      ),
    );
  }

  Future<void> _reset() async {
    await ref
        .read(solarFavouriteSongsProvider.notifier)
        .clearManualMatch(widget.catalogId);
    if (mounted) Navigator.of(context).maybePop();
  }

  String? _durationTrailing(LibrarySong candidate) {
    if (candidate.duration == Duration.zero) return null;
    final formatted = formatDuration(candidate.duration);
    final remoteSec = widget.track.durationSeconds;
    if (remoteSec == null || remoteSec <= 0) return formatted;
    final delta = candidate.duration.inSeconds - remoteSec;
    if (delta.abs() <= 1) return formatted;
    final sign = delta > 0 ? '+' : '';
    return '$formatted ($sign${delta}s)';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final sources = ref.watch(librarySourceByIdProvider);
    final hasOverride = ref
        .read(solarFavouriteSongsProvider.notifier)
        .hasManualMatch(widget.catalogId);
    final bottomClearance = solSheetBottomInset(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            SolSpace.xl,
            0,
            SolSpace.lg,
            SolSpace.sm,
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'favouriteMatchTitle'.tr(),
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (hasOverride)
                TextButton(
                  onPressed: _reset,
                  child: Text('favouriteMatchReset'.tr()),
                ),
            ],
          ),
        ),
        // Remote vs. current local match comparison card
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: SolSpace.xl),
          child: Container(
            decoration: BoxDecoration(
              color: scheme.surfaceContainerLow,
              borderRadius: BorderRadius.circular(SolRadius.md),
              border: Border.all(
                color: scheme.outlineVariant.withValues(alpha: 0.45),
              ),
            ),
            padding: const EdgeInsets.all(SolSpace.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _ComparisonSection(
                  label: 'favouriteMatchRemote'.tr(),
                  title: widget.track.title,
                  subtitle: [
                    if (widget.track.subtitle case final artist?
                        when artist.isNotEmpty)
                      artist,
                    if (widget.track.durationSeconds case final secs?
                        when secs > 0)
                      formatDuration(Duration(seconds: secs)),
                    if (widget.track.providerKey case final pk?
                        when pk.isNotEmpty)
                      pk.split(':').first,
                  ].join('  ·  '),
                  artwork: _RemoteMiniCover(url: widget.track.artworkUrl),
                ),
                Divider(
                  height: SolSpace.lg,
                  color: scheme.outlineVariant.withValues(alpha: 0.35),
                ),
                if (widget.currentSong case final current?)
                  _ComparisonSection(
                    label: 'favouriteMatchCurrent'.tr(),
                    title: current.title,
                    subtitle: [
                      sources[current.sourceId]?.displayName ??
                          current.sourceId,
                      if (current.artist case final artist?
                          when artist.isNotEmpty)
                        artist,
                      if (current.album case final album?
                          when album.isNotEmpty)
                        album,
                      if (current.duration > Duration.zero)
                        formatDuration(current.duration),
                    ].join('  ·  '),
                    artwork: LibraryArtwork(
                      sourceId: current.sourceId,
                      artId: current.artId,
                      size: 36,
                      radius: SolRadius.xs,
                    ),
                  )
                else
                  Row(
                    children: [
                      Icon(
                        Symbols.warning_rounded,
                        size: 20,
                        color: scheme.error,
                      ),
                      const SizedBox(width: SolSpace.sm),
                      Expanded(
                        child: Text(
                          'favouriteMatchUnmatched'.tr(),
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: scheme.error,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: SolSpace.md),
        // Editable search field to find the right version across libraries
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: SolSpace.xl),
          child: TextField(
            controller: _searchController,
            textInputAction: TextInputAction.search,
            onChanged: _onQueryChanged,
            onSubmitted: _runSearch,
            decoration: InputDecoration(
              hintText: 'favouriteMatchSearchHint'.tr(),
              prefixIcon: const Icon(Symbols.search_rounded, size: 20),
              suffixIcon: _searchController.text.isEmpty
                  ? null
                  : IconButton(
                      icon: const Icon(Symbols.close_rounded, size: 18),
                      onPressed: () {
                        _searchController.clear();
                        _runSearch('');
                      },
                    ),
              isDense: true,
              filled: true,
              fillColor: scheme.surfaceContainerHighest.withValues(alpha: 0.5),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(SolRadius.md),
                borderSide: BorderSide.none,
              ),
            ),
          ),
        ),
        const SizedBox(height: SolSpace.sm),
        if (!_loading && _error == null && _results.isNotEmpty)
          SourceFilterBar(
            sourceIds: _orderedSourceIds(_results, sources),
            sources: sources,
            selectedSourceId: _selectedSourceId,
            onSelected: (id) => setState(() => _selectedSourceId = id),
          ),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : _error != null
              ? EmptyState(
                  compact: true,
                  icon: Symbols.error_rounded,
                  title: 'versionsFailedTitle'.tr(),
                  message: describeServerError(_error!),
                )
              : _results.isEmpty
              ? EmptyState(
                  compact: true,
                  icon: Symbols.search_off_rounded,
                  title: 'favouriteMatchEmpty'.tr(),
                  message: '',
                )
              : _buildResultsList(sources, bottomClearance),
        ),
      ],
    );
  }

  List<String> _orderedSourceIds(
    List<LibrarySong> items,
    Map<String, dynamic> sources,
  ) {
    final present = {for (final item in items) item.sourceId};
    return [
      for (final id in sources.keys)
        if (present.contains(id)) id,
      for (final id in present)
        if (!sources.containsKey(id)) id,
    ];
  }

  Widget _buildResultsList(
    Map<String, dynamic> sources,
    double bottomClearance,
  ) {
    final availableIds = _orderedSourceIds(_results, sources);
    final activeSource =
        _selectedSourceId != null && availableIds.contains(_selectedSourceId)
        ? _selectedSourceId
        : null;
    final filtered = activeSource == null
        ? _results
        : [
            for (final item in _results)
              if (item.sourceId == activeSource) item,
          ];
    return ListView.builder(
      padding: EdgeInsets.only(bottom: SolSpace.lg + bottomClearance),
      itemCount: filtered.length,
      itemBuilder: (context, index) {
        final candidate = filtered[index];
        final source = ref.watch(
          librarySourceByIdProvider,
        )[candidate.sourceId];
        final isCurrent =
            widget.currentSong != null &&
            widget.currentSong!.sourceId == candidate.sourceId &&
            widget.currentSong!.id == candidate.id;
        return TrackRow(
          title: candidate.title,
          subtitle: [
            source?.displayName ?? candidate.sourceId,
            if (candidate.artist case final artist? when artist.isNotEmpty)
              artist,
            if (candidate.album case final album? when album.isNotEmpty) album,
          ].join('  ·  '),
          trailing: _durationTrailing(candidate),
          selected: isCurrent,
          artwork: LibraryArtwork(
            sourceId: candidate.sourceId,
            artId: candidate.artId,
            size: 44,
            radius: SolRadius.xs,
          ),
          onTap: () => _pick(candidate),
        );
      },
    );
  }
}

class _ComparisonSection extends StatelessWidget {
  const _ComparisonSection({
    required this.label,
    required this.title,
    required this.subtitle,
    required this.artwork,
  });

  final String label;
  final String title;
  final String subtitle;
  final Widget artwork;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: theme.textTheme.labelSmall?.copyWith(
            color: scheme.onSurfaceVariant,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: SolSpace.xs),
        Row(
          children: [
            artwork,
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
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (subtitle.isNotEmpty)
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _RemoteMiniCover extends StatelessWidget {
  const _RemoteMiniCover({required this.url});

  final String? url;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fallback = ColoredBox(
      color: scheme.surfaceContainerHigh,
      child: Icon(
        Symbols.favorite_rounded,
        size: 18,
        color: scheme.onSurfaceVariant,
      ),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(SolRadius.xs),
      child: SizedBox.square(
        dimension: 36,
        child: url == null || url!.isEmpty
            ? fallback
            : CachedNetworkImage(
                url: url!,
                size: 36,
                fit: BoxFit.cover,
                placeholder: fallback,
                errorBuilder: (_, _, _) => fallback,
              ),
      ),
    );
  }
}
