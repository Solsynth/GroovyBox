import 'dart:async';

import 'package:easy_localization/easy_localization.dart';
import 'package:groovy_box/core/responsive.dart';
import 'package:groovy_box/core/theme.dart';
import 'package:groovy_box/library/models.dart';
import 'package:groovy_box/library/providers.dart';
import 'package:groovy_box/pulsar/models.dart';
import 'package:groovy_box/pulsar/providers.dart';
import 'package:groovy_box/widgets/artwork.dart';
import 'package:groovy_box/widgets/common.dart';
import 'package:groovy_box/widgets/format.dart';
import 'package:groovy_box/widgets/match_sheet.dart';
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

  @override
  Widget build(BuildContext context) {
    final sources = ref.watch(librarySourceByIdProvider);
    final hasOverride = ref
        .read(solarFavouriteSongsProvider.notifier)
        .hasManualMatch(widget.catalogId);
    final bottomClearance = solSheetBottomInset(context);
    final availableIds = orderedSourceIds(
      _results.map((item) => item.sourceId),
      sources,
    );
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
    final current = widget.currentSong;

    return MatchSheetScaffold(
      title: 'favouriteMatchTitle'.tr(),
      hasOverride: hasOverride,
      onReset: _reset,
      searchField: MatchSearchField(
        controller: _searchController,
        onChanged: _onQueryChanged,
        onSubmitted: _runSearch,
      ),
      comparison: ComparisonCard(
        reference: ComparisonSection(
          label: 'favouriteMatchRemote'.tr(),
          title: widget.track.title,
          subtitle: [
            if (widget.track.subtitle case final artist? when artist.isNotEmpty)
              artist,
            if (widget.track.durationSeconds case final secs? when secs > 0)
              formatDuration(Duration(seconds: secs)),
            if (widget.track.providerKey case final pk? when pk.isNotEmpty)
              pk.split(':').first,
          ].join('  ·  '),
          artwork: MiniArtwork(
            artworkUrl: widget.track.artworkUrl,
            fallbackIcon: Symbols.favorite_rounded,
          ),
        ),
        current: current == null
            ? null
            : ComparisonSection(
                label: 'favouriteMatchCurrent'.tr(),
                title: current.title,
                subtitle: [
                  sources[current.sourceId]?.displayName ?? current.sourceId,
                  if (current.artist case final artist? when artist.isNotEmpty)
                    artist,
                  if (current.album case final album? when album.isNotEmpty)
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
              ),
        unmatchedText: 'favouriteMatchUnmatched'.tr(),
      ),
      sourceFilter: !_loading && _error == null && _results.isNotEmpty
          ? SourceFilterBar(
              sourceIds: availableIds,
              sources: sources,
              selectedSourceId: _selectedSourceId,
              onSelected: (id) => setState(() => _selectedSourceId = id),
            )
          : null,
      loading: _loading,
      error: _error,
      isEmpty: _results.isEmpty,
      emptyText: 'favouriteMatchEmpty'.tr(),
      resultsList: ListView.builder(
        padding: EdgeInsets.only(bottom: SolSpace.lg + bottomClearance),
        itemCount: filtered.length,
        itemBuilder: (context, index) {
          final candidate = filtered[index];
          final source = sources[candidate.sourceId];
          final isCurrent =
              current != null &&
              current.sourceId == candidate.sourceId &&
              current.id == candidate.id;
          return TrackRow(
            title: candidate.title,
            subtitle: [
              source?.displayName ?? candidate.sourceId,
              if (candidate.artist case final artist? when artist.isNotEmpty)
                artist,
              if (candidate.album case final album? when album.isNotEmpty)
                album,
            ].join('  ·  '),
            trailing: matchDurationTrailing(
              candidate.duration,
              referenceSeconds: widget.track.durationSeconds,
            ),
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
      ),
    );
  }
}
