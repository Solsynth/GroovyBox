import 'dart:async';

import 'package:easy_localization/easy_localization.dart';
import 'package:groovy_box/core/responsive.dart';
import 'package:groovy_box/core/theme.dart';
import 'package:groovy_box/library/catalog.dart';
import 'package:groovy_box/library/models.dart';
import 'package:groovy_box/library/providers.dart';
import 'package:groovy_box/player/player.dart';
import 'package:groovy_box/pulsar/providers.dart';
import 'package:groovy_box/widgets/artwork.dart';
import 'package:groovy_box/widgets/common.dart';
import 'package:groovy_box/widgets/format.dart';
import 'package:groovy_box/widgets/source_filter_bar.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

/// Every connected library's copy of one song, to pick from — plus an editable
/// search bar so the user can manually find another version when automatic
/// lookup misses or picks an unexpected take.
///
/// It is a sheet rather than a page: a lookup is a question about the track on
/// screen, and answering it should not cost the page underneath.
class TrackVersionsPanel extends ConsumerStatefulWidget {
  const TrackVersionsPanel({super.key, required this.song});

  final LibrarySong song;

  /// Opens the sheet for [song].
  static Future<void> show(BuildContext context, LibrarySong song) =>
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        backgroundColor: Theme.of(context).colorScheme.surface,
        builder: (context) => SizedBox(
          height: MediaQuery.sizeOf(context).height * 0.78,
          child: TrackVersionsPanel(song: song),
        ),
      );

  @override
  ConsumerState<TrackVersionsPanel> createState() => _TrackVersionsPanelState();
}

class _TrackVersionsPanelState extends ConsumerState<TrackVersionsPanel> {
  late final TextEditingController _searchController;
  late final String _initialQuery;
  Timer? _debounce;
  bool _manualSearch = false;
  bool _searching = false;
  Object? _searchError;
  List<LibrarySong> _searchResults = const [];
  int _searchGen = 0;
  String? _selectedSourceId;

  @override
  void initState() {
    super.initState();
    final playing = widget.song.playing;
    _initialQuery = [
      playing.title,
      if (playing.artist case final artist? when artist.isNotEmpty) artist,
    ].join(' ');
    _searchController = TextEditingController(text: _initialQuery);
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  void _onQueryChanged(String value) {
    _debounce?.cancel();
    final trimmed = value.trim();
    if (trimmed.isEmpty) {
      _resetToAuto();
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 350), () {
      _runSearch(trimmed);
    });
  }

  void _resetToAuto() {
    _debounce?.cancel();
    _searchGen++;
    if (!mounted) return;
    setState(() {
      _manualSearch = false;
      _searching = false;
      _searchError = null;
      _searchResults = const [];
      _searchController.text = _initialQuery;
    });
  }

  Future<void> _runSearch(String rawQuery) async {
    final query = rawQuery.trim();
    if (query.isEmpty) {
      _resetToAuto();
      return;
    }
    final gen = ++_searchGen;
    if (mounted) {
      setState(() {
        _manualSearch = true;
        _searching = true;
        _searchError = null;
      });
    }
    try {
      final matches = await ref
          .read(libraryAggregatorProvider)
          .searchCatalogue(query, limit: 25);
      if (!mounted || gen != _searchGen) return;
      setState(() {
        _searchResults = matches;
        _searching = false;
      });
    } catch (error) {
      if (!mounted || gen != _searchGen) return;
      setState(() {
        _searchError = error;
        _searching = false;
      });
    }
  }

  String? _durationTrailing(Duration candidateDuration) {
    if (candidateDuration == Duration.zero) return null;
    final formatted = formatDuration(candidateDuration);
    final baseDuration = widget.song.playing.duration;
    if (baseDuration == Duration.zero) return formatted;
    final delta = candidateDuration.inSeconds - baseDuration.inSeconds;
    if (delta.abs() <= 1) return formatted;
    final sign = delta > 0 ? '+' : '';
    return '$formatted ($sign${delta}s)';
  }

  void _selectVersion(LibrarySong chosen) {
    final previous = widget.song;
    final container = ProviderScope.containerOf(context, listen: false);
    container.read(playbackProvider.notifier).switchVersion(chosen);
    Navigator.of(context).maybePop();
    if (chosen.sourceId != previous.sourceId || chosen.id != previous.id) {
      unawaited(_syncFavouriteVersion(container, previous, chosen));
    }
  }

  void _playNext(LibrarySong candidate) {
    unawaited(ref.read(playbackProvider.notifier).playNext([candidate]));
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(
        content: Text(
          'playerQueuedNext'.tr(args: [candidate.playing.title]),
        ),
      ),
    );
  }

  Widget _playNextButton(LibrarySong candidate) => IconButton(
    tooltip: 'playerPlayNext'.tr(),
    visualDensity: VisualDensity.compact,
    onPressed: () => _playNext(candidate),
    icon: const Icon(Symbols.queue_play_next_rounded, size: 20),
  );

  /// If [previous] was favourited, re-links both the local database favourite
  /// and the remote Solink favourite record to [chosen].
  Future<void> _syncFavouriteVersion(
    ProviderContainer container,
    LibrarySong previous,
    LibrarySong chosen,
  ) async {
    try {
      final catalog = container.read(libraryCatalogProvider);
      final isLocalFav =
          catalog != null && (await catalog.favouriteOf(previous) == true);
      final remoteCatalogId = await container
          .read(pulsarFavouritesProvider.notifier)
          .catalogIdForSong(previous);
      if (!isLocalFav && remoteCatalogId == null) return;

      if (remoteCatalogId != null) {
        await container
            .read(solarFavouriteSongsProvider.notifier)
            .setManualMatch(
              remoteCatalogId,
              chosen,
              previousSong: previous,
              uploadToRemote: true,
            );
      } else if (catalog != null) {
        final newTrackId = await catalog.adopt(chosen);
        await catalog.setFavourite(chosen, value: true);
        final oldTrackId = await catalog.trackIdOf(previous);
        if (oldTrackId != newTrackId) {
          await catalog.setFavourite(previous, value: false);
        }
      }
      container.invalidate(favouriteStateProvider(previous));
      container.invalidate(favouriteStateProvider(chosen));
      container.invalidate(solarFavouriteStateProvider(previous));
      container.invalidate(solarFavouriteStateProvider(chosen));
    } catch (error) {
      debugPrint('[Versions] Could not update favourite link: $error');
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final sources = ref.watch(librarySourceByIdProvider);
    final copies = ref.watch(songCopiesProvider(TrackLookup(widget.song)));
    final hasHint =
        !_manualSearch &&
        (copies.value?.any((copy) => !copy.playable) ?? false);
    final bottomClearance = solSheetBottomInset(context);
    final playing = widget.song.playing;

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
                  'versionsTitle'.tr(),
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (_manualSearch)
                TextButton(
                  onPressed: _resetToAuto,
                  child: Text('favouriteMatchReset'.tr()),
                ),
            ],
          ),
        ),
        // Currently playing track card for side-by-side comparison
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
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'versionsCurrent'.tr(),
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: SolSpace.xs),
                Row(
                  children: [
                    LibraryArtwork(
                      sourceId: widget.song.sourceId,
                      artId: playing.artId,
                      size: 36,
                      radius: SolRadius.xs,
                    ),
                    const SizedBox(width: SolSpace.md),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            playing.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          Text(
                            [
                              sources[widget.song.sourceId]?.displayName ??
                                  widget.song.sourceId,
                              if (playing.artist case final artist?
                                  when artist.isNotEmpty)
                                artist,
                              if (playing.album case final album?
                                  when album.isNotEmpty)
                                album,
                              if (playing.duration > Duration.zero)
                                formatDuration(playing.duration),
                            ].join('  ·  '),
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
            ),
          ),
        ),
        const SizedBox(height: SolSpace.md),
        // Editable search field to find other versions across all libraries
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
              suffixIcon: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (_searchController.text.isNotEmpty)
                    IconButton(
                      icon: const Icon(Symbols.close_rounded, size: 18),
                      onPressed: () {
                        _searchController.clear();
                        _resetToAuto();
                      },
                    ),
                  IconButton(
                    icon: const Icon(Symbols.arrow_forward_rounded, size: 18),
                    onPressed: () => _runSearch(_searchController.text),
                  ),
                ],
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
        SourceFilterBar(
          sourceIds: _availableSourceIds(copies, sources),
          sources: sources,
          selectedSourceId: _selectedSourceId,
          onSelected: (id) => setState(() => _selectedSourceId = id),
        ),
        Expanded(
          child: _manualSearch
              ? _buildSearchResults(sources, bottomClearance)
              : _buildAutoCopies(copies, sources, hasHint, bottomClearance),
        ),
        if (hasHint)
          Padding(
            padding: EdgeInsets.fromLTRB(
              SolSpace.xl,
              0,
              SolSpace.xl,
              SolSpace.md + bottomClearance,
            ),
            child: Text(
              'versionsUnavailableHint'.tr(),
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
      ],
    );
  }

  List<String> _availableSourceIds(
    AsyncValue<List<TrackCopy>> copies,
    Map<String, dynamic> sources,
  ) {
    final present = _manualSearch
        ? {for (final item in _searchResults) item.sourceId}
        : {for (final copy in copies.value ?? const <TrackCopy>[]) copy.sourceId};
    return [
      for (final id in sources.keys)
        if (present.contains(id)) id,
      for (final id in present)
        if (!sources.containsKey(id)) id,
    ];
  }

  Widget _buildSearchResults(
    Map<String, dynamic> sources,
    double bottomClearance,
  ) {
    if (_searching) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_searchError != null) {
      return EmptyState(
        compact: true,
        icon: Symbols.error_rounded,
        title: 'versionsFailedTitle'.tr(),
        message: describeServerError(_searchError!),
      );
    }
    if (_searchResults.isEmpty) {
      return EmptyState(
        compact: true,
        icon: Symbols.search_off_rounded,
        title: 'favouriteMatchEmpty'.tr(),
        message: '',
      );
    }
    final present = {for (final item in _searchResults) item.sourceId};
    final activeSource =
        _selectedSourceId != null && present.contains(_selectedSourceId)
        ? _selectedSourceId
        : null;
    final filtered = activeSource == null
        ? _searchResults
        : [
            for (final item in _searchResults)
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
        final isOrigin =
            candidate.sourceId == widget.song.sourceId &&
            candidate.id == widget.song.id;
        return TrackRow(
          title: candidate.playing.title,
          subtitle: [
            source?.displayName ?? candidate.sourceId,
            if (candidate.playing.artist case final artist?
                when artist.isNotEmpty)
              artist,
            if (candidate.playing.album case final album?
                when album.isNotEmpty)
              album,
          ].join('  ·  '),
          trailing: _durationTrailing(candidate.playing.duration),
          trailingAction: isOrigin ? null : _playNextButton(candidate),
          selected: isOrigin,
          artwork: LibraryArtwork(
            sourceId: candidate.sourceId,
            artId: candidate.playing.artId,
            size: 44,
            radius: SolRadius.xs,
          ),
          onTap: () => _selectVersion(candidate),
        );
      },
    );
  }

  Widget _buildAutoCopies(
    AsyncValue<List<TrackCopy>> copies,
    Map<String, dynamic> sources,
    bool hasHint,
    double bottomClearance,
  ) {
    return copies.when(
      data: (list) {
        if (list.isEmpty) {
          return EmptyState(
            compact: true,
            icon: Symbols.content_copy_rounded,
            title: 'versionsEmptyTitle'.tr(),
            message: 'versionsEmptyMessage'.tr(),
          );
        }
        final present = {for (final copy in list) copy.sourceId};
        final activeSource =
            _selectedSourceId != null && present.contains(_selectedSourceId)
            ? _selectedSourceId
            : null;
        final filtered = activeSource == null
            ? list
            : [
                for (final copy in list)
                  if (copy.sourceId == activeSource) copy,
              ];
        return ListView.builder(
          padding: EdgeInsets.only(
            bottom: SolSpace.lg + (hasHint ? 0 : bottomClearance),
          ),
          itemCount: filtered.length,
          itemBuilder: (context, index) {
            final copy = filtered[index];
            final source = ref.watch(librarySourceByIdProvider)[copy.sourceId];
            final isOrigin =
                copy.sourceId == widget.song.sourceId &&
                copy.song.id == widget.song.id;
            return TrackRow(
              title: copy.song.playing.title,
              subtitle: [
                source?.displayName ?? copy.sourceId,
                if (copy.song.playing.artist case final artist?
                    when artist.isNotEmpty)
                  artist,
                if (copy.song.playing.album case final album?
                    when album.isNotEmpty)
                  album,
                if (!copy.playable) 'versionsUnavailable'.tr(),
              ].join('  ·  '),
              trailing: _durationTrailing(copy.song.playing.duration),
              trailingAction: copy.playable && !isOrigin
                  ? _playNextButton(copy.song)
                  : null,
              selected: isOrigin,
              artwork: LibraryArtwork(
                sourceId: copy.sourceId,
                artId: copy.song.playing.artId,
                size: 44,
                radius: SolRadius.xs,
              ),
              onTap: copy.playable ? () => _selectVersion(copy.song) : null,
            );
          },
        );
      },
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (error, _) => EmptyState(
        compact: true,
        icon: Symbols.error_rounded,
        title: 'versionsFailedTitle'.tr(),
        message: describeServerError(error),
      ),
    );
  }
}
