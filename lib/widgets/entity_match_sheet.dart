import 'dart:async';

import 'package:easy_localization/easy_localization.dart';
import 'package:groovy_box/core/responsive.dart';
import 'package:groovy_box/core/theme.dart';
import 'package:groovy_box/library/manual_matches.dart';
import 'package:groovy_box/library/models.dart';
import 'package:groovy_box/library/providers.dart';
import 'package:groovy_box/library/source.dart';
import 'package:groovy_box/widgets/artwork.dart';
import 'package:groovy_box/widgets/cached_image.dart';
import 'package:groovy_box/widgets/common.dart';
import 'package:groovy_box/widgets/format.dart';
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

  String? _durationTrailing(LibrarySong candidate) {
    if (candidate.duration == Duration.zero) return null;
    final formatted = formatDuration(candidate.duration);
    final refSec = widget.referenceDurationSeconds;
    if (refSec == null || refSec <= 0) return formatted;
    final delta = candidate.duration.inSeconds - refSec;
    if (delta.abs() <= 1) return formatted;
    final sign = delta > 0 ? '+' : '';
    return '$formatted ($sign${delta}s)';
  }

  @override
  Widget build(BuildContext context) {
    final sources = ref.watch(librarySourceByIdProvider);
    final override = ref.watch(
      manualMatchesProvider.select((s) => s.songs[widget.matchKey]),
    );
    final current = override ?? widget.currentSong;
    final bottomClearance = solSheetBottomInset(context);
    final availableIds = _orderedSourceIds(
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

    return _MatchSheetScaffold(
      title: 'favouriteMatchTitle'.tr(),
      hasOverride: override != null,
      onReset: _reset,
      searchController: _searchController,
      onQueryChanged: _onQueryChanged,
      onSubmitted: _runSearch,
      comparison: _ComparisonCard(
        reference: _ComparisonSection(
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
          artwork: _MiniArtwork(
            sourceId: widget.referenceSourceId,
            artId: widget.referenceArtId,
            artworkUrl: widget.referenceArtworkUrl,
            fallbackIcon: Symbols.music_note_rounded,
          ),
        ),
        current: current == null
            ? null
            : _ComparisonSection(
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
    final key = ManualMatches.albumKey(widget.target.sourceId, widget.target.id);
    final override = ref.watch(
      manualMatchesProvider.select((s) => s.albums[key]),
    );
    final bottomClearance = solSheetBottomInset(context);
    final availableIds = _orderedSourceIds(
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

    return _MatchSheetScaffold(
      title: 'favouriteMatchTitle'.tr(),
      hasOverride: override != null,
      onReset: _reset,
      searchController: _searchController,
      onQueryChanged: _onQueryChanged,
      onSubmitted: _runSearch,
      comparison: _ComparisonCard(
        reference: _ComparisonSection(
          label: 'matchReferenceEntry'.tr(),
          title: widget.albumTitle,
          subtitle: [
            sources[widget.target.sourceId]?.displayName ??
                widget.target.sourceId,
            if (widget.artistName case final artist? when artist.isNotEmpty)
              artist,
            if (widget.year case final year?) '$year',
          ].join('  ·  '),
          artwork: _MiniArtwork(
            sourceId: widget.target.sourceId,
            artId: widget.artId,
            artworkUrl: widget.artworkUrl,
            fallbackIcon: Symbols.album_rounded,
          ),
        ),
        current: override == null
            ? null
            : _ComparisonSection(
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
    final availableIds = _orderedSourceIds(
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

    return _MatchSheetScaffold(
      title: 'favouriteMatchTitle'.tr(),
      hasOverride: override != null,
      onReset: _reset,
      searchController: _searchController,
      onQueryChanged: _onQueryChanged,
      onSubmitted: _runSearch,
      comparison: _ComparisonCard(
        reference: _ComparisonSection(
          label: 'matchReferenceEntry'.tr(),
          title: widget.artistName,
          subtitle:
              sources[widget.target.sourceId]?.displayName ??
              widget.target.sourceId,
          artwork: _MiniArtwork(
            sourceId: widget.target.sourceId,
            artId: widget.artId,
            artworkUrl: widget.artworkUrl,
            fallbackIcon: Symbols.person_rounded,
            circular: true,
          ),
        ),
        current: override == null
            ? null
            : _ComparisonSection(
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

List<String> _orderedSourceIds(
  Iterable<String> sourceIds,
  Map<String, LibrarySource> sources,
) {
  final present = sourceIds.toSet();
  return [
    for (final id in sources.keys)
      if (present.contains(id)) id,
    for (final id in present)
      if (!sources.containsKey(id)) id,
  ];
}

class _MatchSheetScaffold extends StatelessWidget {
  const _MatchSheetScaffold({
    required this.title,
    required this.hasOverride,
    required this.onReset,
    required this.searchController,
    required this.onQueryChanged,
    required this.onSubmitted,
    required this.comparison,
    required this.loading,
    required this.error,
    required this.isEmpty,
    required this.emptyText,
    required this.resultsList,
    this.sourceFilter,
  });

  final String title;
  final bool hasOverride;
  final VoidCallback onReset;
  final TextEditingController searchController;
  final ValueChanged<String> onQueryChanged;
  final ValueChanged<String> onSubmitted;
  final Widget comparison;
  final Widget? sourceFilter;
  final bool loading;
  final Object? error;
  final bool isEmpty;
  final String emptyText;
  final Widget resultsList;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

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
                  title,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (hasOverride)
                TextButton(
                  onPressed: onReset,
                  child: Text('favouriteMatchReset'.tr()),
                ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: SolSpace.xl),
          child: comparison,
        ),
        const SizedBox(height: SolSpace.md),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: SolSpace.xl),
          child: TextField(
            controller: searchController,
            textInputAction: TextInputAction.search,
            onChanged: onQueryChanged,
            onSubmitted: onSubmitted,
            decoration: InputDecoration(
              hintText: 'favouriteMatchSearchHint'.tr(),
              prefixIcon: const Icon(Symbols.search_rounded, size: 20),
              suffixIcon: searchController.text.isEmpty
                  ? null
                  : IconButton(
                      icon: const Icon(Symbols.close_rounded, size: 18),
                      onPressed: () {
                        searchController.clear();
                        onSubmitted('');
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
        ?sourceFilter,
        Expanded(
          child: loading
              ? const Center(child: CircularProgressIndicator())
              : error != null
              ? EmptyState(
                  compact: true,
                  icon: Symbols.error_rounded,
                  title: 'versionsFailedTitle'.tr(),
                  message: describeServerError(error!),
                )
              : isEmpty
              ? EmptyState(
                  compact: true,
                  icon: Symbols.search_off_rounded,
                  title: emptyText,
                  message: '',
                )
              : resultsList,
        ),
      ],
    );
  }
}

class _ComparisonCard extends StatelessWidget {
  const _ComparisonCard({
    required this.reference,
    required this.current,
    required this.unmatchedText,
    this.unmatchedIsWarning = true,
  });

  final Widget reference;
  final Widget? current;
  final String unmatchedText;
  final bool unmatchedIsWarning;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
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
          reference,
          Divider(
            height: SolSpace.lg,
            color: scheme.outlineVariant.withValues(alpha: 0.35),
          ),
          if (current != null)
            current!
          else
            Row(
              children: [
                Icon(
                  unmatchedIsWarning
                      ? Symbols.warning_rounded
                      : Symbols.check_circle_rounded,
                  size: 18,
                  color: unmatchedIsWarning
                      ? scheme.error
                      : scheme.onSurfaceVariant,
                ),
                const SizedBox(width: SolSpace.sm),
                Expanded(
                  child: Text(
                    unmatchedText,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: unmatchedIsWarning
                          ? scheme.error
                          : scheme.onSurfaceVariant,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
        ],
      ),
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

class _MiniArtwork extends StatelessWidget {
  const _MiniArtwork({
    this.sourceId,
    this.artId,
    this.artworkUrl,
    required this.fallbackIcon,
    this.circular = false,
  });

  final String? sourceId;
  final String? artId;
  final String? artworkUrl;
  final IconData fallbackIcon;
  final bool circular;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final radius = circular ? 18.0 : SolRadius.xs;
    if (artId != null && artId!.isNotEmpty) {
      return LibraryArtwork(
        sourceId: sourceId,
        artId: artId,
        size: 36,
        radius: radius,
        fallbackIcon: fallbackIcon,
      );
    }
    final fallback = ColoredBox(
      color: scheme.surfaceContainerHigh,
      child: Icon(fallbackIcon, size: 18, color: scheme.onSurfaceVariant),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: SizedBox.square(
        dimension: 36,
        child: artworkUrl == null || artworkUrl!.isEmpty
            ? fallback
            : CachedNetworkImage(
                url: artworkUrl!,
                size: 36,
                fit: BoxFit.cover,
                placeholder: fallback,
                errorBuilder: (_, _, _) => fallback,
              ),
      ),
    );
  }
}
