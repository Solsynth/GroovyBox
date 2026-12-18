import 'dart:async';

import 'package:easy_localization/easy_localization.dart';
import 'package:groovy_box/core/responsive.dart';
import 'package:groovy_box/core/theme.dart';
import 'package:groovy_box/library/manual_matches.dart';
import 'package:groovy_box/library/models.dart';
import 'package:groovy_box/library/providers.dart';
import 'package:groovy_box/library/source.dart';
import 'package:groovy_box/widgets/artwork.dart';
import 'package:groovy_box/widgets/common.dart';
import 'package:groovy_box/widgets/format.dart';
import 'package:groovy_box/widgets/match_sheet.dart';
import 'package:groovy_box/widgets/source_filter_bar.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

/// Reusable bottom sheet for manually matching a track, album or artist to a
/// specific version or library source.
///
/// Mirrors [FavouriteMatchSheet]'s layout: a reference vs. current-match card,
/// an editable search field, a [SourceFilterBar] when multiple libraries
/// answer, and a Reset button whenever a manual override is active.
class EntityMatchSheet {
  const EntityMatchSheet._();

  static Future<void> showSong(
    BuildContext context, {
    required String matchKey,
    required String referenceTitle,
    String? referenceSubtitle,
    String? referenceSourceId,
    String? referenceArtId,
    String? referenceArtworkUrl,
    int? referenceDurationSeconds,
    String? referenceLabel,
    LibrarySong? currentSong,
  }) => _openSheet(
    context,
    _SongMatchSheet(
      matchKey: matchKey,
      referenceTitle: referenceTitle,
      referenceSubtitle: referenceSubtitle,
      referenceSourceId: referenceSourceId,
      referenceArtId: referenceArtId,
      referenceArtworkUrl: referenceArtworkUrl,
      referenceDurationSeconds: referenceDurationSeconds,
      referenceLabel: referenceLabel,
      currentSong: currentSong,
    ),
  );

  static Future<void> showAlbum(
    BuildContext context, {
    required LibraryRef target,
    required String albumTitle,
    String? artistName,
    String? artId,
    String? artworkUrl,
    int? year,
  }) => _openSheet(
    context,
    _AlbumMatchSheet(
      target: target,
      albumTitle: albumTitle,
      artistName: artistName,
      artId: artId,
      artworkUrl: artworkUrl,
      year: year,
    ),
  );

  static Future<void> showArtist(
    BuildContext context, {
    required LibraryRef target,
    required String artistName,
    String? artId,
    String? artworkUrl,
  }) => _openSheet(
    context,
    _ArtistMatchSheet(
      target: target,
      artistName: artistName,
      artId: artId,
      artworkUrl: artworkUrl,
    ),
  );

  static Future<void> _openSheet(BuildContext context, Widget child) =>
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        backgroundColor: Theme.of(context).colorScheme.surface,
        builder: (context) => SizedBox(
          height: MediaQuery.sizeOf(context).height * 0.78,
          child: child,
        ),
      );
}

class _SongMatchSheet extends ConsumerStatefulWidget {
  const _SongMatchSheet({
    required this.matchKey,
    required this.referenceTitle,
    this.referenceSubtitle,
    this.referenceSourceId,
    this.referenceArtId,
    this.referenceArtworkUrl,
    this.referenceDurationSeconds,
    this.referenceLabel,
    this.currentSong,
  });

  final String matchKey;
  final String referenceTitle;
  final String? referenceSubtitle;
  final String? referenceSourceId;
  final String? referenceArtId;
  final String? referenceArtworkUrl;
  final int? referenceDurationSeconds;
  final String? referenceLabel;
  final LibrarySong? currentSong;

  @override
  ConsumerState<_SongMatchSheet> createState() => _SongMatchSheetState();
}

class _SongMatchSheetState extends ConsumerState<_SongMatchSheet> {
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
      widget.referenceTitle,
      if (widget.referenceSubtitle case final artist? when artist.isNotEmpty)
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

  Future<void> _pick(LibrarySong candidate) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    await ref
        .read(manualMatchesProvider.notifier)
        .setSongMatch(widget.matchKey, candidate);
    if (!mounted) return;
    Navigator.of(context).maybePop();
    messenger?.showSnackBar(
      SnackBar(
        content: Text(
          'favouriteMatchUpdated'.tr(args: [widget.referenceTitle]),
        ),
      ),
    );
  }

  Future<void> _reset() async {
    await ref
        .read(manualMatchesProvider.notifier)
        .clearSongMatch(widget.matchKey);
    if (mounted) Navigator.of(context).maybePop();
  }

  @override
  Widget build(BuildContext context) {
    final sources = ref.watch(librarySourceByIdProvider);
    final override = ref.watch(
      manualMatchesProvider.select((s) => s.songs[widget.matchKey]),
    );
    final current = override ?? widget.currentSong;
    final bottomClearance = solSheetBottomInset(context);
    final availableIds = orderedSourceIds(
      _results.map((s) => s.sourceId),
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

    return MatchSheetScaffold(
      title: 'favouriteMatchTitle'.tr(),
      hasOverride: override != null,
      onReset: _reset,
      searchField: MatchSearchField(
        controller: _searchController,
        onChanged: _onQueryChanged,
        onSubmitted: _runSearch,
      ),
      comparison: ComparisonCard(
        reference: ComparisonSection(
          label: widget.referenceLabel ?? 'matchReferenceEntry'.tr(),
          title: widget.referenceTitle,
          subtitle: [
            if (widget.referenceSourceId case final srcId?
                when srcId.isNotEmpty)
              sources[srcId]?.displayName ?? srcId,
            if (widget.referenceSubtitle case final sub? when sub.isNotEmpty)
              sub,
            if (widget.referenceDurationSeconds case final secs? when secs > 0)
              formatDuration(Duration(seconds: secs)),
          ].join('  ·  '),
          artwork: MiniArtwork(
            sourceId: widget.referenceSourceId,
            artId: widget.referenceArtId,
            artworkUrl: widget.referenceArtworkUrl,
            fallbackIcon: Symbols.music_note_rounded,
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
              referenceSeconds: widget.referenceDurationSeconds,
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

class _AlbumMatchSheet extends ConsumerStatefulWidget {
  const _AlbumMatchSheet({
    required this.target,
    required this.albumTitle,
    this.artistName,
    this.artId,
    this.artworkUrl,
    this.year,
  });

  final LibraryRef target;
  final String albumTitle;
  final String? artistName;
  final String? artId;
  final String? artworkUrl;
  final int? year;

  @override
  ConsumerState<_AlbumMatchSheet> createState() => _AlbumMatchSheetState();
}

class _AlbumMatchSheetState extends ConsumerState<_AlbumMatchSheet> {
  late final TextEditingController _searchController;
  Timer? _debounce;
  List<LibraryAlbum> _results = const [];
  bool _loading = true;
  Object? _error;
  int _searchGen = 0;
  String? _selectedSourceId;

  @override
  void initState() {
    super.initState();
    final initialQuery = [
      widget.albumTitle,
      if (widget.artistName case final artist? when artist.isNotEmpty) artist,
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
      final sources = ref.read(librarySourceByIdProvider).values.toList();
      final aggregator = ref.read(libraryAggregatorProvider);

      final groupResults = await Future.wait([
        for (final source in sources)
          source
              .searchGroups(query, limit: 15)
              .catchError((Object _) => const LibraryGroups()),
      ]);
      final catalogResults = await Future.wait([
        for (final source in sources)
          if (source is ExtendableSource)
            source
                .searchCatalog(query, limit: 15)
                .catchError((Object _) => const CatalogSearch()),
      ]);
      final songResults = await aggregator
          .searchCatalogue(query, limit: 30)
          .catchError((Object _) => const <LibrarySong>[]);

      if (!mounted || gen != _searchGen) return;

      final seen = <String>{};
      final albums = <LibraryAlbum>[];

      void addAlbum(LibraryAlbum album) {
        if (album.id.isEmpty || album.sourceId.isEmpty) return;
        final key = '${album.sourceId}\u0000${album.id}';
        if (seen.add(key)) albums.add(album);
      }

      for (final group in groupResults) {
        for (final album in group.albums) {
          addAlbum(album);
        }
      }
      for (final catalog in catalogResults) {
        for (final album in catalog.albums) {
          addAlbum(album);
        }
      }
      for (final song in songResults) {
        final albumId = song.albumId;
        final albumName = song.album;
        if (albumId == null || albumId.isEmpty || albumName == null) continue;
        addAlbum(
          LibraryAlbum(
            sourceId: song.sourceId,
            id: albumId,
            name: albumName,
            artist: song.albumArtist ?? song.artist,
            artistId: song.artistId,
            artId: song.artId,
            duration: Duration.zero,
            year: song.year,
          ),
        );
      }

      setState(() {
        _results = albums;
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

  Future<void> _pick(LibraryAlbum candidate) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    await ref
        .read(manualMatchesProvider.notifier)
        .setAlbumMatch(widget.target, candidate);
    if (!mounted) return;
    Navigator.of(context).maybePop();
    messenger?.showSnackBar(
      SnackBar(
        content: Text('favouriteMatchUpdated'.tr(args: [widget.albumTitle])),
      ),
    );
  }

  Future<void> _reset() async {
    await ref
        .read(manualMatchesProvider.notifier)
        .clearAlbumMatch(widget.target);
    if (mounted) Navigator.of(context).maybePop();
  }

  @override
  Widget build(BuildContext context) {
    final sources = ref.watch(librarySourceByIdProvider);
    final key = ManualMatches.albumKey(
      widget.target.sourceId,
      widget.target.id,
    );
    final override = ref.watch(
      manualMatchesProvider.select((s) => s.albums[key]),
    );
    final bottomClearance = solSheetBottomInset(context);
    final availableIds = orderedSourceIds(
      _results.map((a) => a.sourceId),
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

    final currentRef = override != null
        ? (sourceId: override.sourceId, id: override.id)
        : widget.target;

    return MatchSheetScaffold(
      title: 'favouriteMatchTitle'.tr(),
      hasOverride: override != null,
      onReset: _reset,
      searchField: MatchSearchField(
        controller: _searchController,
        onChanged: _onQueryChanged,
        onSubmitted: _runSearch,
      ),
      comparison: ComparisonCard(
        reference: ComparisonSection(
          label: 'matchReferenceEntry'.tr(),
          title: widget.albumTitle,
          subtitle: [
            sources[widget.target.sourceId]?.displayName ??
                widget.target.sourceId,
            if (widget.artistName case final artist? when artist.isNotEmpty)
              artist,
            if (widget.year case final year?) '$year',
          ].join('  ·  '),
          artwork: MiniArtwork(
            sourceId: widget.target.sourceId,
            artId: widget.artId,
            artworkUrl: widget.artworkUrl,
            fallbackIcon: Symbols.album_rounded,
          ),
        ),
        current: override == null
            ? null
            : ComparisonSection(
                label: 'favouriteMatchCurrent'.tr(),
                title: override.name,
                subtitle: [
                  sources[override.sourceId]?.displayName ?? override.sourceId,
                  if (override.artist case final artist? when artist.isNotEmpty)
                    artist,
                  if (override.year case final year?) '$year',
                  if (override.songCount case final count?)
                    'playlistsTrackCount'.plural(count),
                ].join('  ·  '),
                artwork: LibraryArtwork(
                  sourceId: override.sourceId,
                  artId: override.artId,
                  size: 36,
                  radius: SolRadius.xs,
                  fallbackIcon: Symbols.album_rounded,
                ),
              ),
        unmatchedText: 'matchUsingOriginal'.tr(),
        unmatchedIsWarning: false,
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
              currentRef.sourceId == candidate.sourceId &&
              currentRef.id == candidate.id;
          return TrackRow(
            title: candidate.name,
            subtitle: [
              source?.displayName ?? candidate.sourceId,
              if (candidate.artist case final artist? when artist.isNotEmpty)
                artist,
              if (candidate.year case final year?) '$year',
            ].join('  ·  '),
            trailing: candidate.songCount != null
                ? 'playlistsTrackCount'.plural(candidate.songCount!)
                : null,
            selected: isCurrent,
            artwork: LibraryArtwork(
              sourceId: candidate.sourceId,
              artId: candidate.artId,
              size: 44,
              radius: SolRadius.xs,
              fallbackIcon: Symbols.album_rounded,
            ),
            onTap: () => _pick(candidate),
          );
        },
      ),
    );
  }
}

class _ArtistMatchSheet extends ConsumerStatefulWidget {
  const _ArtistMatchSheet({
    required this.target,
    required this.artistName,
    this.artId,
    this.artworkUrl,
  });

  final LibraryRef target;
  final String artistName;
  final String? artId;
  final String? artworkUrl;

  @override
  ConsumerState<_ArtistMatchSheet> createState() => _ArtistMatchSheetState();
}

class _ArtistMatchSheetState extends ConsumerState<_ArtistMatchSheet> {
  late final TextEditingController _searchController;
  Timer? _debounce;
  List<LibraryArtist> _results = const [];
  bool _loading = true;
  Object? _error;
  int _searchGen = 0;
  String? _selectedSourceId;

  @override
  void initState() {
    super.initState();
    _searchController = TextEditingController(text: widget.artistName);
    _runSearch(widget.artistName);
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
      final sources = ref.read(librarySourceByIdProvider).values.toList();
      final aggregator = ref.read(libraryAggregatorProvider);
      final cachedArtists =
          ref.read(libraryArtistsProvider).value ?? const <LibraryArtist>[];

      final groupResults = await Future.wait([
        for (final source in sources)
          source
              .searchGroups(query, limit: 15)
              .catchError((Object _) => const LibraryGroups()),
      ]);
      final songResults = await aggregator
          .searchCatalogue(query, limit: 30)
          .catchError((Object _) => const <LibrarySong>[]);

      if (!mounted || gen != _searchGen) return;

      final seen = <String>{};
      final artists = <LibraryArtist>[];
      final lower = query.toLowerCase();

      void addArtist(LibraryArtist artist) {
        if (artist.id.isEmpty || artist.sourceId.isEmpty) return;
        final key = '${artist.sourceId}\u0000${artist.id}';
        if (seen.add(key)) artists.add(artist);
      }

      for (final group in groupResults) {
        for (final artist in group.artists) {
          addArtist(artist);
        }
      }
      for (final artist in cachedArtists) {
        if (artist.name.toLowerCase().contains(lower)) {
          addArtist(artist);
        }
      }
      for (final song in songResults) {
        final artistId = song.artistId;
        final artistName = song.artist;
        if (artistId == null || artistId.isEmpty || artistName == null) {
          continue;
        }
        addArtist(
          LibraryArtist(
            sourceId: song.sourceId,
            id: artistId,
            name: artistName,
            artId: song.artId,
          ),
        );
      }

      setState(() {
        _results = artists;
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

  Future<void> _pick(LibraryArtist candidate) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    await ref
        .read(manualMatchesProvider.notifier)
        .setArtistMatch(widget.target, candidate);
    if (!mounted) return;
    Navigator.of(context).maybePop();
    messenger?.showSnackBar(
      SnackBar(
        content: Text('favouriteMatchUpdated'.tr(args: [widget.artistName])),
      ),
    );
  }

  Future<void> _reset() async {
    await ref
        .read(manualMatchesProvider.notifier)
        .clearArtistMatch(widget.target);
    if (mounted) Navigator.of(context).maybePop();
  }

  @override
  Widget build(BuildContext context) {
    final sources = ref.watch(librarySourceByIdProvider);
    final key = ManualMatches.artistKey(
      widget.target.sourceId,
      widget.target.id,
    );
    final override = ref.watch(
      manualMatchesProvider.select((s) => s.artists[key]),
    );
    final bottomClearance = solSheetBottomInset(context);
    final availableIds = orderedSourceIds(
      _results.map((a) => a.sourceId),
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

    final currentRef = override != null
        ? (sourceId: override.sourceId, id: override.id)
        : widget.target;

    return MatchSheetScaffold(
      title: 'favouriteMatchTitle'.tr(),
      hasOverride: override != null,
      onReset: _reset,
      searchField: MatchSearchField(
        controller: _searchController,
        onChanged: _onQueryChanged,
        onSubmitted: _runSearch,
      ),
      comparison: ComparisonCard(
        reference: ComparisonSection(
          label: 'matchReferenceEntry'.tr(),
          title: widget.artistName,
          subtitle:
              sources[widget.target.sourceId]?.displayName ??
              widget.target.sourceId,
          artwork: MiniArtwork(
            sourceId: widget.target.sourceId,
            artId: widget.artId,
            artworkUrl: widget.artworkUrl,
            fallbackIcon: Symbols.person_rounded,
            circular: true,
          ),
        ),
        current: override == null
            ? null
            : ComparisonSection(
                label: 'favouriteMatchCurrent'.tr(),
                title: override.name,
                subtitle: [
                  sources[override.sourceId]?.displayName ?? override.sourceId,
                  if (override.albumCount case final count?)
                    'artistsAlbums'.plural(count),
                ].join('  ·  '),
                artwork: LibraryArtwork(
                  sourceId: override.coverSourceId,
                  artId: override.artId,
                  size: 36,
                  radius: 18,
                  fallbackIcon: Symbols.person_rounded,
                ),
              ),
        unmatchedText: 'matchUsingOriginal'.tr(),
        unmatchedIsWarning: false,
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
              currentRef.sourceId == candidate.sourceId &&
              currentRef.id == candidate.id;
          return TrackRow(
            title: candidate.name,
            subtitle: [
              source?.displayName ?? candidate.sourceId,
              if (candidate.albumCount case final count?)
                'artistsAlbums'.plural(count),
            ].join('  ·  '),
            selected: isCurrent,
            artwork: LibraryArtwork(
              sourceId: candidate.coverSourceId,
              artId: candidate.artId,
              size: 44,
              radius: 22,
              fallbackIcon: Symbols.person_rounded,
            ),
            onTap: () => _pick(candidate),
          );
        },
      ),
    );
  }
}
