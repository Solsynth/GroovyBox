import 'dart:async';

import 'package:auto_route/auto_route.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:groovy_box/core/router.gr.dart';
import 'package:groovy_box/core/theme.dart';
import 'package:groovy_box/library/catalog.dart';
import 'package:groovy_box/library/downloads.dart';
import 'package:groovy_box/library/models.dart';
import 'package:groovy_box/library/providers.dart';
import 'package:groovy_box/library/source.dart';
import 'package:groovy_box/player/player.dart';
import 'package:groovy_box/screens/albums.dart';
import 'package:groovy_box/pulsar/models.dart';
import 'package:groovy_box/pulsar/providers.dart';
import 'package:groovy_box/widgets/artist_card.dart';
import 'package:groovy_box/widgets/artwork.dart';
import 'package:groovy_box/widgets/hover_horizontal_scroll_list.dart';
import 'package:groovy_box/widgets/cached_image.dart';
import 'package:groovy_box/widgets/collection_favourite.dart';
import 'package:groovy_box/widgets/collection_menu.dart';
import 'package:groovy_box/widgets/common.dart';
import 'package:groovy_box/widgets/dashboard.dart' show SongShelf;
import 'package:groovy_box/widgets/format.dart';
import 'package:groovy_box/widgets/playlist_name_dialog.dart';
import 'package:groovy_box/widgets/section.dart';
import 'package:groovy_box/widgets/song_actions.dart';
import 'package:groovy_box/widgets/song_menu.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

/// The collection, as one page: the user's favourites above everything else,
/// then recently added records, the people behind them, and the playlist
/// lists.
///
/// Albums, artists and playlists used to be three tabs behind a segmented
/// switch, and the switch made the shell say something untrue — they are not
/// three kinds of thing in the user's head, they are three shapes of one
/// collection, and someone looking for "the thing I made last week" had to
/// remember which shape it was before they could look. One scroll answers
/// all three, in the order the collection is actually used: new records
/// first, the people behind them, then every list that plays.
///
/// This is the place you go when you know what you want. What to play next is
/// the explore page's job, so this page is deliberately a catalogue: covers,
/// rows, and nothing that competes with the shelves.
///
/// Every playlist is one list rather than three: this device's, a server's
/// and the account's Solink lists are the same kind of thing, so they share
/// one header and one scan. Where a list lives is said on its detail page
/// (and in its row's subtitle when two servers could be confused), not by
/// which section it is filed under.
@RoutePage()
class LibraryScreen extends ConsumerStatefulWidget {
  const LibraryScreen({super.key});

  @override
  ConsumerState<LibraryScreen> createState() => _LibraryScreenState();
}

/// Which slice of the library is currently shown.
enum _LibraryTab { all, albums, songs, artists, playlists }

/// Sort order for albums in Library.
enum _AlbumSort { recent, title, artist, year }

/// Sort column for the Apple Music-style Songs table.
enum _SongSort { title, time, artist, album, genre, favourite, plays }

class _LibraryScreenState extends ConsumerState<LibraryScreen> {
  /// Section ids double as the remembered fold state, so they name the shelf
  /// rather than its position: reordering the page never moves a fold.
  static const _favourites = 'favourites';
  static const _albums = 'albums';
  static const _artists = 'artists';
  static const _playlists = 'playlists';

  /// Namespaces the fold keys: the dashboard folds its own sections, and a
  /// fold on one page must not move a shelf on the other.
  static const _page = 'library';

  _LibraryTab _tab = _LibraryTab.all;
  _AlbumSort _albumSort = _AlbumSort.recent;
  _SongSort _songSort = _SongSort.artist;
  bool _songSortAscending = true;
  final TextEditingController _searchController = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  String get _headlineTitle => switch (_tab) {
    _LibraryTab.all => 'tabAlbums'.tr(),
    _LibraryTab.albums => 'libraryAlbums'.tr(),
    _LibraryTab.songs => 'librarySongs'.tr(),
    _LibraryTab.artists => 'libraryArtists'.tr(),
    _LibraryTab.playlists => 'libraryPlaylists'.tr(),
  };

  String get _searchHint => switch (_tab) {
    _LibraryTab.all => 'libraryFindInLibrary'.tr(),
    _LibraryTab.albums => 'libraryFindInAlbums'.tr(),
    _LibraryTab.songs => 'libraryFindInSongs'.tr(),
    _LibraryTab.artists => 'libraryFindInArtists'.tr(),
    _LibraryTab.playlists => 'libraryFindInPlaylists'.tr(),
  };

  List<LibraryAlbum> _filterAndSortAlbums(List<LibraryAlbum> list) {
    final q = _query.trim().toLowerCase();
    final filtered = q.isEmpty
        ? List<LibraryAlbum>.of(list)
        : [
            for (final album in list)
              if (album.name.toLowerCase().contains(q) ||
                  (album.artist?.toLowerCase().contains(q) ?? false))
                album,
          ];
    switch (_albumSort) {
      case _AlbumSort.recent:
        break;
      case _AlbumSort.title:
        filtered.sort(
          (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
        );
      case _AlbumSort.artist:
        filtered.sort((a, b) {
          final byArtist = (a.artist ?? '').toLowerCase().compareTo(
            (b.artist ?? '').toLowerCase(),
          );
          if (byArtist != 0) return byArtist;
          return a.name.toLowerCase().compareTo(b.name.toLowerCase());
        });
      case _AlbumSort.year:
        filtered.sort((a, b) => (b.year ?? 0).compareTo(a.year ?? 0));
    }
    return filtered;
  }

  List<LibraryArtist> _filterArtists(List<LibraryArtist> list) {
    final q = _query.trim().toLowerCase();
    if (q.isEmpty) return list;
    return [
      for (final artist in list)
        if (artist.name.toLowerCase().contains(q)) artist,
    ];
  }

  List<LibrarySongEntry> _filterAndSortSongs(List<LibrarySongEntry> list) {
    final q = _query.trim().toLowerCase();
    final filtered = q.isEmpty
        ? List<LibrarySongEntry>.of(list)
        : [
            for (final entry in list)
              if (entry.song.title.toLowerCase().contains(q) ||
                  (entry.song.artist?.toLowerCase().contains(q) ?? false) ||
                  (entry.song.album?.toLowerCase().contains(q) ?? false) ||
                  (entry.song.genre?.toLowerCase().contains(q) ?? false))
                entry,
          ];
    final dir = _songSortAscending ? 1 : -1;
    filtered.sort((a, b) {
      // Hearts stay above everything else, whatever column is sorting the
      // rest. The favourite column itself flips the two groups.
      final favourite = (b.favourite ? 1 : 0).compareTo(a.favourite ? 1 : 0);
      if (_songSort != _SongSort.favourite && favourite != 0) {
        return favourite;
      }
      final cmp = switch (_songSort) {
        _SongSort.title => a.song.title.toLowerCase().compareTo(
          b.song.title.toLowerCase(),
        ),
        _SongSort.time => a.song.duration.compareTo(b.song.duration),
        _SongSort.artist => (a.song.artist ?? '').toLowerCase().compareTo(
          (b.song.artist ?? '').toLowerCase(),
        ),
        _SongSort.album => (a.song.album ?? '').toLowerCase().compareTo(
          (b.song.album ?? '').toLowerCase(),
        ),
        _SongSort.genre => (a.song.genre ?? '').toLowerCase().compareTo(
          (b.song.genre ?? '').toLowerCase(),
        ),
        _SongSort.favourite => (b.favourite ? 1 : 0).compareTo(
          a.favourite ? 1 : 0,
        ),
        _SongSort.plays => b.plays.compareTo(a.plays),
      };
      if (cmp != 0) return cmp * dir;
      return a.song.title.toLowerCase().compareTo(b.song.title.toLowerCase());
    });
    return filtered;
  }

  void _toggleSongSort(_SongSort column) {
    setState(() {
      if (_songSort == column) {
        _songSortAscending = !_songSortAscending;
      } else {
        _songSort = column;
        _songSortAscending = true;
      }
    });
  }

  void _refresh() {
    ref.read(recentAlbumsProvider.notifier).refresh();
    ref.read(playlistsProvider.notifier).refresh();
    ref.invalidate(librarySongsProvider);
    ref.invalidate(libraryFavouriteCollectionsProvider);
  }

  @override
  Widget build(BuildContext context) {
    final albums = ref.watch(recentAlbumsProvider);
    final artists = ref.watch(libraryArtistsProvider);
    final songs = _tab == _LibraryTab.all || _tab == _LibraryTab.songs
        ? ref.watch(librarySongsProvider)
        : const AsyncValue<List<LibrarySongEntry>>.data([]);
    final favourites =
        _tab == _LibraryTab.all ||
            _tab == _LibraryTab.albums ||
            _tab == _LibraryTab.artists ||
            _tab == _LibraryTab.playlists
        ? (ref.watch(libraryFavouriteCollectionsProvider).value ??
              const <CollectionFavourite>[])
        : const <CollectionFavourite>[];

    return Scaffold(
      body: RefreshIndicator(
        edgeOffset: MediaQuery.paddingOf(context).top,
        onRefresh: () async {
          await ref.read(recentAlbumsProvider.notifier).refresh();
          await ref.read(playlistsProvider.notifier).refresh();
          ref.invalidate(librarySongsProvider);
          ref.invalidate(libraryFavouriteCollectionsProvider);
        },
        child: ContentFrame(
          child: PageScrollView(
            slivers: [
              // Apple Music-inspired top bar: title on the left, circular
              // sort/filter button, pill search input and refresh on the right.
              SliverToBoxAdapter(
                child: _LibraryTopBar(
                  title: _headlineTitle,
                  searchHint: _searchHint,
                  searchController: _searchController,
                  query: _query,
                  onQueryChanged: (value) => setState(() => _query = value),
                  onRefresh: _refresh,
                  onShuffleAll: () => SongActionsRunner.shuffleLibrary(context),
                  sortMenu: _buildSortMenu(context),
                ),
              ),
              SliverToBoxAdapter(
                child: _LibraryCategoryBar(
                  selected: _tab,
                  onSelected: (tab) => setState(() => _tab = tab),
                ),
              ),
              ...switch (_tab) {
                _LibraryTab.all => _buildAllSlivers(
                  albums,
                  artists,
                  songs,
                  favourites,
                ),
                _LibraryTab.albums => _buildAlbumsOnlySlivers(
                  albums,
                  favourites,
                ),
                _LibraryTab.songs => _buildSongsSlivers(songs),
                _LibraryTab.artists => _buildArtistsOnlySlivers(
                  artists,
                  favourites,
                ),
                _LibraryTab.playlists => _buildPlaylistsOnlySlivers(favourites),
              },
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSortMenu(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isSongs = _tab == _LibraryTab.songs;
    return MenuAnchor(
      menuChildren: isSongs
          ? [
              for (final col in _SongSort.values)
                MenuItemButton(
                  leadingIcon: Icon(
                    _songSort == col
                        ? (_songSortAscending
                              ? Symbols.arrow_upward_rounded
                              : Symbols.arrow_downward_rounded)
                        : Symbols.sort_rounded,
                    size: 18,
                    color: _songSort == col
                        ? colorScheme.primary
                        : colorScheme.onSurfaceVariant,
                  ),
                  onPressed: () => _toggleSongSort(col),
                  child: Text(_songSortLabel(col)),
                ),
            ]
          : [
              for (final sort in _AlbumSort.values)
                MenuItemButton(
                  leadingIcon: Icon(
                    _albumSort == sort
                        ? Symbols.check_rounded
                        : Symbols.sort_rounded,
                    size: 18,
                    color: _albumSort == sort
                        ? colorScheme.primary
                        : colorScheme.onSurfaceVariant,
                  ),
                  onPressed: () => setState(() => _albumSort = sort),
                  child: Text(_albumSortLabel(sort)),
                ),
            ],
      builder: (context, controller, _) => Tooltip(
        message: 'librarySort'.tr(),
        child: Material(
          color: colorScheme.surfaceContainerHigh.withValues(alpha: 0.72),
          shape: const CircleBorder(),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () =>
                controller.isOpen ? controller.close() : controller.open(),
            child: SizedBox(
              width: 36,
              height: 36,
              child: Icon(
                Symbols.filter_list_rounded,
                size: 18,
                color: colorScheme.onSurface,
              ),
            ),
          ),
        ),
      ),
    );
  }

  String _albumSortLabel(_AlbumSort sort) => switch (sort) {
    _AlbumSort.recent => 'exploreRecentlyAdded'.tr(),
    _AlbumSort.title => 'librarySortTitle'.tr(),
    _AlbumSort.artist => 'librarySortArtist'.tr(),
    _AlbumSort.year => 'librarySortYear'.tr(),
  };

  String _songSortLabel(_SongSort sort) => switch (sort) {
    _SongSort.title => 'libraryColumnTitle'.tr(),
    _SongSort.time => 'libraryColumnTime'.tr(),
    _SongSort.artist => 'libraryColumnArtist'.tr(),
    _SongSort.album => 'libraryColumnAlbum'.tr(),
    _SongSort.genre => 'libraryColumnGenre'.tr(),
    _SongSort.favourite => 'libraryColumnFavourite'.tr(),
    _SongSort.plays => 'libraryColumnPlays'.tr(),
  };

  bool _matchesCollection(CollectionFavourite favourite, String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return true;
    return favourite.name.toLowerCase().contains(q) ||
        (favourite.subtitle?.toLowerCase().contains(q) ?? false);
  }

  LibraryAlbum _albumFromFavourite(CollectionFavourite favourite) =>
      LibraryAlbum(
        sourceId: favourite.sourceId,
        id: favourite.id,
        name: favourite.name,
        artist: favourite.subtitle,
        artId: favourite.artId,
        duration: Duration.zero,
      );

  LibraryArtist _artistFromFavourite(CollectionFavourite favourite) =>
      LibraryArtist(
        sourceId: favourite.sourceId,
        id: favourite.id,
        name: favourite.name,
        artId: favourite.artId,
      );

  List<Widget> _favouriteSlivers(
    List<CollectionFavourite> albums,
    List<CollectionFavourite> artists,
    List<CollectionFavourite> playlists,
    List<LibrarySongEntry> songs,
  ) {
    if (albums.isNotEmpty) {
      warmAlbumCovers(ref, albums.map(_albumFromFavourite));
      warmCachedImages(ref, albums.map((album) => album.artworkUrl));
    }
    if (artists.isNotEmpty) {
      warmCachedImages(ref, artists.map((artist) => artist.artworkUrl));
    }
    return [
      if (albums.isNotEmpty) ...[
        SliverToBoxAdapter(
          child: _FavouritesGroupHeader(title: 'libraryAlbums'.tr()),
        ),
        SliverToBoxAdapter(
          child: SizedBox(
            height: 232,
            child: HoverHorizontalScrollList(
              padding: const EdgeInsets.symmetric(horizontal: SolSpace.xl),
              itemCount: albums.length,
              separatorWidth: SolSpace.md,
              itemBuilder: (context, index) {
                final album = _albumFromFavourite(albums[index]);
                return SizedBox(
                  width: 168,
                  child: AlbumCard(
                    album: album,
                    artworkUrl: albums[index].artworkUrl,
                    onTap: () => _openAlbum(context, album),
                  ),
                );
              },
            ),
          ),
        ),
      ],
      if (artists.isNotEmpty) ...[
        SliverToBoxAdapter(
          child: _FavouritesGroupHeader(title: 'libraryArtists'.tr()),
        ),
        SliverToBoxAdapter(
          child: SizedBox(
            height: 172,
            child: HoverHorizontalScrollList(
              padding: const EdgeInsets.symmetric(horizontal: SolSpace.xl),
              itemCount: artists.length,
              separatorWidth: SolSpace.md,
              itemBuilder: (context, index) {
                final artist = _artistFromFavourite(artists[index]);
                return SizedBox(
                  width: 136,
                  child: ArtistCard(
                    artist: artist,
                    artworkUrl: artists[index].artworkUrl,
                    onTap: () => _openArtist(context, artist),
                  ),
                );
              },
            ),
          ),
        ),
      ],
      if (playlists.isNotEmpty) ...[
        SliverToBoxAdapter(
          child: _FavouritesGroupHeader(title: 'libraryPlaylists'.tr()),
        ),
        _PlaylistRows(
          query: _query,
          favourites: playlists,
          favouritesOnly: true,
        ),
      ],
      if (songs.isNotEmpty) ...[
        SliverToBoxAdapter(
          child: _FavouritesGroupHeader(title: 'librarySongs'.tr()),
        ),
        SliverToBoxAdapter(
          child: SongShelf(songs: [for (final entry in songs) entry.song]),
        ),
      ],
    ];
  }

  List<Widget> _buildAllSlivers(
    AsyncValue<List<LibraryAlbum>> albums,
    AsyncValue<List<LibraryArtist>> artists,
    AsyncValue<List<LibrarySongEntry>> songs,
    List<CollectionFavourite> favourites,
  ) {
    final q = _query.trim().toLowerCase();
    final favouriteAlbums = [
      for (final favourite in favourites)
        if (favourite.kind == FavouriteKind.album &&
            _matchesCollection(favourite, q))
          favourite,
    ];
    final favouriteArtists = [
      for (final favourite in favourites)
        if (favourite.kind == FavouriteKind.artist &&
            _matchesCollection(favourite, q))
          favourite,
    ];
    final favouritePlaylists = [
      for (final favourite in favourites)
        if (favourite.kind == FavouriteKind.playlist &&
            _matchesCollection(favourite, q))
          favourite,
    ];
    final favouriteSongs = _filterAndSortSongs([
      for (final entry in songs.value ?? const <LibrarySongEntry>[])
        if (entry.favourite) entry,
    ]);
    final hasFavourites =
        favouriteAlbums.isNotEmpty ||
        favouriteArtists.isNotEmpty ||
        favouritePlaylists.isNotEmpty ||
        favouriteSongs.isNotEmpty;
    return [
      if (hasFavourites)
        FoldableSection(
          page: _page,
          id: _favourites,
          title: 'libraryFavourites'.tr(),
          builder: () => _favouriteSlivers(
            favouriteAlbums,
            favouriteArtists,
            favouritePlaylists,
            favouriteSongs,
          ),
        ),
      FoldableSection(
        page: _page,
        id: _albums,
        title: 'exploreRecentlyAdded'.tr(),
        builder: () => _albumGridSlivers(albums),
      ),
      FoldableSection(
        page: _page,
        id: _artists,
        title: 'libraryArtists'.tr(),
        builder: () => artists.when(
          data: (list) {
            final visible = _filterArtists(list);
            if (visible.isEmpty) return const [];
            return [
              SliverToBoxAdapter(
                child: SizedBox(
                  height: 172,
                  child: HoverHorizontalScrollList(
                    padding: const EdgeInsets.symmetric(
                      horizontal: SolSpace.xl,
                    ),
                    itemCount: visible.length,
                    separatorWidth: SolSpace.md,
                    itemBuilder: (context, index) => SizedBox(
                      width: 136,
                      child: ArtistCard(
                        artist: visible[index],
                        onTap: () => _openArtist(context, visible[index]),
                      ),
                    ),
                  ),
                ),
              ),
            ];
          },
          loading: () => const [],
          error: (_, _) => const [],
        ),
      ),
      FoldableSection(
        page: _page,
        id: _playlists,
        title: 'libraryPlaylists'.tr(),
        trailing: const _NewPlaylistButton(),
        builder: () => [
          _PlaylistRows(
            query: _query,
            favourites: favourites,
            pinFavourites: false,
          ),
        ],
      ),
    ];
  }

  List<Widget> _buildAlbumsOnlySlivers(
    AsyncValue<List<LibraryAlbum>> albums,
    List<CollectionFavourite> favourites,
  ) {
    return [
      const SliverToBoxAdapter(child: SizedBox(height: SolSpace.md)),
      ..._albumGridSlivers(
        albums,
        favouriteAlbums: [
          for (final favourite in favourites)
            if (favourite.kind == FavouriteKind.album) favourite,
        ],
        pinFavourites: true,
      ),
    ];
  }

  List<Widget> _albumGridSlivers(
    AsyncValue<List<LibraryAlbum>> albums, {
    List<CollectionFavourite> favouriteAlbums = const [],
    bool pinFavourites = false,
  }) {
    return albums.when(
      data: (list) {
        final visible = _filterAndSortAlbums(list);
        final q = _query.trim().toLowerCase();
        final pinned = pinFavourites
            ? [
                for (final favourite in favouriteAlbums)
                  if (_matchesCollection(favourite, q)) favourite,
              ]
            : const <CollectionFavourite>[];
        final pinnedKeys = {
          for (final favourite in pinned)
            '${favourite.sourceId}\u0000${favourite.id}',
        };
        final tiles = <({LibraryAlbum album, String? artworkUrl})>[
          for (final favourite in pinned)
            (
              album: _albumFromFavourite(favourite),
              artworkUrl: favourite.artworkUrl,
            ),
          for (final album in visible)
            if (!pinnedKeys.contains('${album.sourceId}\u0000${album.id}'))
              (album: album, artworkUrl: null),
        ];
        warmAlbumCovers(ref, tiles.map((tile) => tile.album));
        warmCachedImages(ref, tiles.map((tile) => tile.artworkUrl));
        if (tiles.isEmpty) return const [_EmptyAlbums()];
        return [
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: SolSpace.xl),
            sliver: SliverGrid.builder(
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 204,
                mainAxisSpacing: SolSpace.lg,
                crossAxisSpacing: SolSpace.md,
                childAspectRatio: 0.72,
              ),
              itemCount: tiles.length,
              itemBuilder: (context, index) {
                final tile = tiles[index];
                return AlbumCard(
                  album: tile.album,
                  artworkUrl: tile.artworkUrl,
                  onTap: () => _openAlbum(context, tile.album),
                );
              },
            ),
          ),
        ];
      },
      loading: () => const [_LoadingSliver()],
      error: (error, _) => [
        _ErrorSliver(
          icon: Symbols.album,
          title: 'albumsLoadError'.tr(),
          error: error,
          onRetry: () => ref.read(recentAlbumsProvider.notifier).refresh(),
        ),
      ],
    );
  }

  List<Widget> _buildSongsSlivers(AsyncValue<List<LibrarySongEntry>> songs) {
    return songs.when(
      data: (list) {
        final visible = _filterAndSortSongs(list);
        if (visible.isEmpty) {
          return [
            SliverToBoxAdapter(
              child: EmptyState(
                compact: true,
                icon: Symbols.music_note_rounded,
                title: 'librarySongsEmptyTitle'.tr(),
                message: 'librarySongsEmptyMessage'.tr(),
              ),
            ),
          ];
        }
        return [
          const SliverToBoxAdapter(child: SizedBox(height: SolSpace.sm)),
          _SongsTableSliver(
            entries: visible,
            sortColumn: _songSort,
            ascending: _songSortAscending,
            onSort: _toggleSongSort,
          ),
        ];
      },
      loading: () => const [_LoadingSliver()],
      error: (error, _) => [
        _ErrorSliver(
          icon: Symbols.music_note_rounded,
          title: 'albumsLoadError'.tr(),
          error: error,
          onRetry: () => ref.invalidate(librarySongsProvider),
        ),
      ],
    );
  }

  List<Widget> _buildArtistsOnlySlivers(
    AsyncValue<List<LibraryArtist>> artists,
    List<CollectionFavourite> favourites,
  ) {
    return artists.when(
      data: (list) {
        final visible = _filterArtists(list);
        final q = _query.trim().toLowerCase();
        final pinned = [
          for (final favourite in favourites)
            if (favourite.kind == FavouriteKind.artist &&
                _matchesCollection(favourite, q))
              favourite,
        ];
        final pinnedKeys = {
          for (final favourite in pinned)
            '${favourite.sourceId}\u0000${favourite.id}',
        };
        final tiles = <({LibraryArtist artist, String? artworkUrl})>[
          for (final favourite in pinned)
            (
              artist: _artistFromFavourite(favourite),
              artworkUrl: favourite.artworkUrl,
            ),
          for (final artist in visible)
            if (!pinnedKeys.contains('${artist.sourceId}\u0000${artist.id}'))
              (artist: artist, artworkUrl: null),
        ];
        if (tiles.isEmpty) {
          return [
            SliverToBoxAdapter(
              child: EmptyState(
                compact: true,
                icon: Symbols.person_rounded,
                title: 'artistsEmptyTitle'.tr(),
                message: 'artistsEmptyMessage'.tr(),
              ),
            ),
          ];
        }
        return [
          const SliverToBoxAdapter(child: SizedBox(height: SolSpace.md)),
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: SolSpace.xl),
            sliver: SliverGrid.builder(
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 180,
                mainAxisSpacing: SolSpace.lg,
                crossAxisSpacing: SolSpace.md,
                childAspectRatio: 0.78,
              ),
              itemCount: tiles.length,
              itemBuilder: (context, index) {
                final tile = tiles[index];
                return ArtistCard(
                  artist: tile.artist,
                  artworkUrl: tile.artworkUrl,
                  onTap: () => _openArtist(context, tile.artist),
                );
              },
            ),
          ),
        ];
      },
      loading: () => const [_LoadingSliver()],
      error: (error, _) => [
        _ErrorSliver(
          icon: Symbols.person_rounded,
          title: 'artistsLoadError'.tr(),
          error: error,
          onRetry: () => ref.invalidate(libraryArtistsProvider),
        ),
      ],
    );
  }

  List<Widget> _buildPlaylistsOnlySlivers(
    List<CollectionFavourite> favourites,
  ) {
    return [
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            SolSpace.xxl,
            SolSpace.sm,
            SolSpace.lg,
            SolSpace.xs,
          ),
          child: const Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [_NewPlaylistButton()],
          ),
        ),
      ),
      _PlaylistRows(query: _query, favourites: favourites),
    ];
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

  void _openArtist(BuildContext context, LibraryArtist artist) {
    context.router.push(
      ArtistDetailRoute(
        sourceId: artist.sourceId,
        artistId: artist.id,
        artistName: artist.name,
      ),
    );
  }
}

/// Apple Music-inspired top bar for Library views: bold page title on the left,
/// circular sort/filter button, pill search field ("Find in ...") and refresh
/// on the right. Stacks cleanly into two rows on narrow viewports.
class _LibraryTopBar extends StatelessWidget {
  final String title;
  final String searchHint;
  final TextEditingController searchController;
  final String query;
  final ValueChanged<String> onQueryChanged;
  final VoidCallback onRefresh;
  final VoidCallback onShuffleAll;
  final Widget sortMenu;

  const _LibraryTopBar({
    required this.title,
    required this.searchHint,
    required this.searchController,
    required this.query,
    required this.onQueryChanged,
    required this.onRefresh,
    required this.onShuffleAll,
    required this.sortMenu,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final wide = MediaQuery.sizeOf(context).width >= 680;
    final searchPill = _LibrarySearchPill(
      controller: searchController,
      hint: searchHint,
      query: query,
      onChanged: onQueryChanged,
    );

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        SolSpace.xxl,
        SolSpace.xl,
        SolSpace.xxl,
        SolSpace.sm,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.4,
                  ),
                ),
              ),
              if (wide)
                FilledButton.tonalIcon(
                  onPressed: onShuffleAll,
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(0, 38),
                    padding: const EdgeInsets.symmetric(
                      horizontal: SolSpace.md,
                      vertical: SolSpace.xs,
                    ),
                    shape: const StadiumBorder(),
                    textStyle: theme.textTheme.labelMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  icon: const Icon(Symbols.shuffle_rounded, size: 17),
                  label: Text('libraryShuffleAll'.tr()),
                )
              else
                IconButton.filledTonal(
                  tooltip: 'libraryShuffleAll'.tr(),
                  visualDensity: VisualDensity.compact,
                  onPressed: onShuffleAll,
                  icon: const Icon(Symbols.shuffle_rounded, size: 19),
                ),
              const SizedBox(width: SolSpace.sm),
              sortMenu,
              if (wide) ...[
                const SizedBox(width: SolSpace.sm),
                SizedBox(width: 236, child: searchPill),
              ],
              const SizedBox(width: SolSpace.xs),
              IconButton(
                tooltip: 'commonRefresh'.tr(),
                onPressed: onRefresh,
                icon: const Icon(Symbols.refresh_rounded),
              ),
            ],
          ),
          if (!wide) ...[const SizedBox(height: SolSpace.sm), searchPill],
        ],
      ),
    );
  }
}

class _LibrarySearchPill extends StatelessWidget {
  final TextEditingController controller;
  final String hint;
  final String query;
  final ValueChanged<String> onChanged;

  const _LibrarySearchPill({
    required this.controller,
    required this.hint,
    required this.query,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    return SizedBox(
      height: 36,
      child: TextField(
        controller: controller,
        onChanged: onChanged,
        textAlignVertical: TextAlignVertical.center,
        style: theme.textTheme.bodyMedium?.copyWith(fontSize: 13.5),
        decoration: InputDecoration(
          isDense: true,
          filled: true,
          fillColor: colorScheme.surfaceContainerHigh.withValues(alpha: 0.72),
          hintText: hint,
          hintStyle: theme.textTheme.bodyMedium?.copyWith(
            fontSize: 13.5,
            color: colorScheme.onSurfaceVariant.withValues(alpha: 0.75),
          ),
          prefixIcon: Icon(
            Symbols.search_rounded,
            size: 18,
            color: colorScheme.onSurfaceVariant,
          ),
          prefixIconConstraints: const BoxConstraints(
            minWidth: 36,
            minHeight: 36,
          ),
          suffixIcon: query.isEmpty
              ? null
              : IconButton(
                  tooltip: 'commonClear'.tr(),
                  padding: EdgeInsets.zero,
                  iconSize: 16,
                  onPressed: () {
                    controller.clear();
                    onChanged('');
                  },
                  icon: const Icon(Symbols.close_rounded),
                ),
          suffixIconConstraints: const BoxConstraints(
            minWidth: 32,
            minHeight: 32,
          ),
          contentPadding: const EdgeInsets.symmetric(
            horizontal: SolSpace.md,
            vertical: 0,
          ),
          border: OutlineInputBorder(
            borderRadius: SolRadius.pillRadius,
            borderSide: BorderSide(
              color: colorScheme.outlineVariant.withValues(alpha: 0.35),
              width: 0.8,
            ),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: SolRadius.pillRadius,
            borderSide: BorderSide(
              color: colorScheme.outlineVariant.withValues(alpha: 0.35),
              width: 0.8,
            ),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: SolRadius.pillRadius,
            borderSide: BorderSide(color: colorScheme.primary, width: 1.2),
          ),
        ),
      ),
    );
  }
}

/// Horizontal category filter pills (All, Albums, Songs, Artists, Playlists).
class _LibraryCategoryBar extends StatelessWidget {
  final _LibraryTab selected;
  final ValueChanged<_LibraryTab> onSelected;

  const _LibraryCategoryBar({required this.selected, required this.onSelected});

  @override
  Widget build(BuildContext context) {
    final items = [
      (_LibraryTab.all, 'libraryFilterAll'.tr(), Symbols.grid_view_rounded),
      (_LibraryTab.albums, 'libraryAlbums'.tr(), Symbols.album_rounded),
      (_LibraryTab.songs, 'librarySongs'.tr(), Symbols.music_note_rounded),
      (_LibraryTab.artists, 'libraryArtists'.tr(), Symbols.person_rounded),
      (
        _LibraryTab.playlists,
        'libraryPlaylists'.tr(),
        Symbols.queue_music_rounded,
      ),
    ];
    return SizedBox(
      height: 40,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: SolSpace.xxl),
        itemCount: items.length,
        separatorBuilder: (_, _) => const SizedBox(width: SolSpace.sm),
        itemBuilder: (context, index) {
          final (tab, label, icon) = items[index];
          final active = tab == selected;
          final colorScheme = Theme.of(context).colorScheme;
          return ChoiceChip(
            selected: active,
            showCheckmark: false,
            avatar: Icon(
              icon,
              size: 16,
              color: active
                  ? colorScheme.onSecondaryContainer
                  : colorScheme.onSurfaceVariant,
            ),
            label: Text(label),
            shape: const StadiumBorder(),
            onSelected: (_) => onSelected(tab),
          );
        },
      ),
    );
  }
}

/// Apple Music-style Songs view: alternating zebra rows with sortable columns
/// (`Title`, `...`, `Time`, `Artist`, `Album`, `Genre`, `★`, `Plays`) on wide
/// viewports, and compact track rows on narrow phones.
class _SongsTableSliver extends ConsumerWidget {
  final List<LibrarySongEntry> entries;
  final _SongSort sortColumn;
  final bool ascending;
  final ValueChanged<_SongSort> onSort;

  const _SongsTableSliver({
    required this.entries,
    required this.sortColumn,
    required this.ascending,
    required this.onSort,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final wide = MediaQuery.sizeOf(context).width >= 720;
    final queue = [for (final entry in entries) entry.song];

    if (!wide) {
      return SliverList.builder(
        itemCount: entries.length,
        itemBuilder: (context, index) {
          final entry = entries[index];
          final song = entry.song;
          return SongTrackRow(
            song: song,
            artwork: LibraryArtwork(
              sourceId: song.sourceId,
              artId: song.artId,
              size: 44,
              radius: SolRadius.xs,
            ),
            subtitle: [
              if (song.artist != null && song.artist!.isNotEmpty) song.artist!,
              if (song.album != null && song.album!.isNotEmpty) song.album!,
            ].join(' · '),
            trailing: formatDuration(song.duration),
            queue: queue,
            queueIndex: index,
            onTap: () => ref
                .read(playbackProvider.notifier)
                .playQueue(queue, startIndex: index),
          );
        },
      );
    }

    return SliverMainAxisGroup(
      slivers: [
        SliverToBoxAdapter(
          child: _SongsTableHeader(
            sortColumn: sortColumn,
            ascending: ascending,
            onSort: onSort,
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: SolSpace.xl),
          sliver: SliverList.builder(
            itemCount: entries.length,
            itemBuilder: (context, index) => _SongsTableRow(
              entry: entries[index],
              index: index,
              queue: queue,
            ),
          ),
        ),
      ],
    );
  }
}

class _SongsTableHeader extends StatelessWidget {
  final _SongSort sortColumn;
  final bool ascending;
  final ValueChanged<_SongSort> onSort;

  const _SongsTableHeader({
    required this.sortColumn,
    required this.ascending,
    required this.onSort,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        SolSpace.xl,
        SolSpace.xs,
        SolSpace.xl,
        SolSpace.xs,
      ),
      child: Container(
        height: 32,
        padding: const EdgeInsets.symmetric(horizontal: SolSpace.md),
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(
              color: colorScheme.outlineVariant.withValues(alpha: 0.35),
              width: 0.8,
            ),
          ),
        ),
        child: Row(
          children: [
            Expanded(
              flex: 4,
              child: _HeaderCell(
                label: 'libraryColumnTitle'.tr(),
                active: sortColumn == _SongSort.title,
                ascending: ascending,
                onTap: () => onSort(_SongSort.title),
              ),
            ),
            const SizedBox(width: 40),
            SizedBox(
              width: 60,
              child: _HeaderCell(
                label: 'libraryColumnTime'.tr(),
                align: TextAlign.right,
                active: sortColumn == _SongSort.time,
                ascending: ascending,
                onTap: () => onSort(_SongSort.time),
              ),
            ),
            const SizedBox(width: SolSpace.md),
            Expanded(
              flex: 3,
              child: _HeaderCell(
                label: 'libraryColumnArtist'.tr(),
                active: sortColumn == _SongSort.artist,
                ascending: ascending,
                onTap: () => onSort(_SongSort.artist),
              ),
            ),
            const SizedBox(width: SolSpace.md),
            Expanded(
              flex: 3,
              child: _HeaderCell(
                label: 'libraryColumnAlbum'.tr(),
                active: sortColumn == _SongSort.album,
                ascending: ascending,
                onTap: () => onSort(_SongSort.album),
              ),
            ),
            const SizedBox(width: SolSpace.md),
            Expanded(
              flex: 2,
              child: _HeaderCell(
                label: 'libraryColumnGenre'.tr(),
                active: sortColumn == _SongSort.genre,
                ascending: ascending,
                onTap: () => onSort(_SongSort.genre),
              ),
            ),
            SizedBox(
              width: 40,
              child: InkWell(
                onTap: () => onSort(_SongSort.favourite),
                borderRadius: BorderRadius.circular(SolRadius.xs),
                child: Center(
                  child: Icon(
                    Symbols.star_rounded,
                    size: 16,
                    fill: sortColumn == _SongSort.favourite ? 1 : 0,
                    color: sortColumn == _SongSort.favourite
                        ? colorScheme.primary
                        : colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),
            SizedBox(
              width: 56,
              child: _HeaderCell(
                label: 'libraryColumnPlays'.tr(),
                align: TextAlign.right,
                active: sortColumn == _SongSort.plays,
                ascending: ascending,
                onTap: () => onSort(_SongSort.plays),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _HeaderCell extends StatelessWidget {
  final String label;
  final bool active;
  final bool ascending;
  final TextAlign align;
  final VoidCallback onTap;

  const _HeaderCell({
    required this.label,
    required this.active,
    required this.ascending,
    required this.onTap,
    this.align = TextAlign.left,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final text = Text(
      label,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      textAlign: align,
      style: theme.textTheme.labelMedium?.copyWith(
        color: active ? colorScheme.onSurface : colorScheme.onSurfaceVariant,
        fontWeight: active ? FontWeight.w700 : FontWeight.w600,
      ),
    );
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(SolRadius.xs),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          mainAxisAlignment: align == TextAlign.right
              ? MainAxisAlignment.end
              : MainAxisAlignment.start,
          children: [
            Flexible(child: text),
            if (active) ...[
              const SizedBox(width: 2),
              Icon(
                ascending
                    ? Symbols.keyboard_arrow_up_rounded
                    : Symbols.keyboard_arrow_down_rounded,
                size: 16,
                color: colorScheme.onSurfaceVariant,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _SongsTableRow extends ConsumerWidget {
  final LibrarySongEntry entry;
  final int index;
  final List<LibrarySong> queue;

  const _SongsTableRow({
    required this.entry,
    required this.index,
    required this.queue,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final song = entry.song;
    final config = SongMenuConfig(queue: queue, queueIndex: index);
    final mutedStyle = theme.textTheme.bodySmall?.copyWith(
      color: colorScheme.onSurfaceVariant,
      fontSize: 13,
    );
    final primaryStyle = theme.textTheme.bodyMedium?.copyWith(
      fontSize: 13.5,
      fontWeight: FontWeight.w500,
    );

    return SongContextMenu(
      song: song,
      config: config,
      child: Material(
        color: index.isOdd
            ? colorScheme.surfaceContainerLow.withValues(alpha: 0.72)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(SolRadius.xs),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => ref
              .read(playbackProvider.notifier)
              .playQueue(queue, startIndex: index),
          child: SizedBox(
            height: 38,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: SolSpace.md),
              child: Row(
                children: [
                  Expanded(
                    flex: 4,
                    child: Text(
                      song.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: primaryStyle,
                    ),
                  ),
                  SizedBox(
                    width: 40,
                    child: Center(
                      child: SongMoreMenuButton(song: song, config: config),
                    ),
                  ),
                  SizedBox(
                    width: 60,
                    child: Text(
                      song.duration > Duration.zero
                          ? formatDuration(song.duration)
                          : '',
                      textAlign: TextAlign.right,
                      style: mutedStyle?.copyWith(
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                  const SizedBox(width: SolSpace.md),
                  Expanded(
                    flex: 3,
                    child: Text(
                      song.artist ?? '',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: primaryStyle,
                    ),
                  ),
                  const SizedBox(width: SolSpace.md),
                  Expanded(
                    flex: 3,
                    child: Text(
                      song.album ?? '',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: mutedStyle,
                    ),
                  ),
                  const SizedBox(width: SolSpace.md),
                  Expanded(
                    flex: 2,
                    child: Text(
                      song.genre ?? '',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: mutedStyle,
                    ),
                  ),
                  SizedBox(
                    width: 40,
                    child: Center(
                      child: entry.favourite
                          ? const Icon(
                              Symbols.star_rounded,
                              size: 16,
                              fill: 1,
                              color: Color(0xFFF5C518),
                            )
                          : const SizedBox.shrink(),
                    ),
                  ),
                  SizedBox(
                    width: 56,
                    child: Text(
                      entry.plays > 0 ? '${entry.plays}' : '',
                      textAlign: TextAlign.right,
                      style: mutedStyle?.copyWith(
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// An album-less library is a message, not a hole.
class _EmptyAlbums extends StatelessWidget {
  const _EmptyAlbums();

  @override
  Widget build(BuildContext context) {
    return SliverToBoxAdapter(
      child: EmptyState(
        compact: true,
        icon: Symbols.album,
        title: 'albumsEmptyTitle'.tr(),
        message: 'albumsEmptyMessage'.tr(),
      ),
    );
  }
}

/// Where a playlist lives, in one row's terms.
///
/// The list on the library page is one list: this device's playlists, a
/// server's and the account's Solink lists are the same kind of thing, and a
/// reader asking "what lists do I have" should not have to know which drawer
/// each one lives in. The source is said in the subtitle, where it
/// disambiguates (two servers can hold a playlist with the same name), and on
/// the detail page itself.
sealed class PlaylistEntry {
  const PlaylistEntry();

  String get name;
  String get subtitle;

  /// A cover that is a URL rather than a library handle: a cloud playlist's
  /// own artwork, which no library can resolve.
  String? get artworkUrl;

  /// A cover that is a library handle, and which source spells it. A device
  /// playlist borrows its first track's; a server playlist has its own.
  String? get artId;
  String? get artSourceId;

  IconData get icon;
  void open(BuildContext context);
}

class OwnedPlaylistEntry extends PlaylistEntry {
  final OwnedPlaylist playlist;

  const OwnedPlaylistEntry(this.playlist);

  @override
  String get name => playlist.name;

  @override
  String get subtitle => playlist.trackCount == 0
      ? 'ownedPlaylistEmptyHeader'.tr()
      : 'playlistsTrackCount'.plural(playlist.trackCount);

  @override
  String? get artworkUrl => null;

  @override
  String? get artId => playlist.artId?.artId;

  @override
  String? get artSourceId => playlist.artId?.sourceId;

  @override
  IconData get icon => Symbols.queue_music_rounded;

  @override
  void open(BuildContext context) => context.router.push(
    OwnedPlaylistDetailRoute(
      playlistId: playlist.id,
      playlistName: playlist.name,
    ),
  );
}

class ServerPlaylistEntry extends PlaylistEntry {
  final LibraryPlaylist playlist;

  /// The library's name, for the row that has to say which server it is.
  final String? origin;

  const ServerPlaylistEntry(this.playlist, {this.origin});

  @override
  String get name => playlist.name;

  @override
  String get subtitle => [
    if (playlist.songCount != null)
      'playlistsTrackCount'.plural(playlist.songCount!),
    if (playlist.duration > Duration.zero) formatDuration(playlist.duration),
    if (playlist.owner != null) playlist.owner!,
    if (origin != null && origin != playlist.owner) origin!,
  ].join('  ·  ');

  @override
  String? get artworkUrl => null;

  @override
  String? get artId => playlist.artId;

  @override
  String? get artSourceId => playlist.sourceId;

  @override
  IconData get icon => Symbols.playlist_play;

  @override
  void open(BuildContext context) => context.router.push(
    PlaylistDetailRoute(
      sourceId: playlist.sourceId,
      playlistId: playlist.id,
      playlistName: playlist.name,
    ),
  );
}

class CloudPlaylistEntry extends PlaylistEntry {
  final PulsarPlaylist playlist;
  final String? cover;

  const CloudPlaylistEntry(this.playlist, {this.cover});

  @override
  String get name => playlist.name;

  @override
  String get subtitle => [
    playlist.items.isEmpty
        ? 'ownedPlaylistEmptyHeader'.tr()
        : 'playlistsTrackCount'.plural(playlist.items.length),
    'pulsarPlaylistKind'.tr(),
  ].join('  ·  ');

  @override
  String? get artworkUrl => cover ?? playlist.artworkUrl;

  @override
  String? get artId => null;

  @override
  String? get artSourceId => null;

  @override
  IconData get icon => Symbols.cloud_rounded;

  @override
  void open(BuildContext context) => context.router.push(
    PulsarPlaylistDetailRoute(
      playlistId: playlist.id,
      playlistName: playlist.name,
    ),
  );
}

/// The account's hearts, drawn as a playlist row like the lists beside it.
///
/// Solink is the record of what the account likes, so it belongs in the one
/// list of playlists rather than in a section of its own: it is a collection
/// with a cover and a count, and it opens into its tracks.
class CloudFavouritesEntry extends PlaylistEntry {
  final int count;
  final String? cover;

  const CloudFavouritesEntry({required this.count, this.cover});

  @override
  String get name => 'libraryCloudFavourites'.tr();

  @override
  String get subtitle => 'playlistsTrackCount'.plural(count);

  @override
  String? get artworkUrl => cover;

  @override
  String? get artId => null;

  @override
  String? get artSourceId => null;

  @override
  IconData get icon => Symbols.favorite_rounded;

  @override
  void open(BuildContext context) =>
      context.router.push(const SolinkFavouritesRoute());
}

/// A playlist known only through its heart.
///
/// The device and the account remember favourite playlists even when a source
/// is offline or its list has not loaded yet. Drawing the stored name and
/// cover keeps the row in the library; the detail page resolves the rest when
/// it opens.
class CollectionPlaylistEntry extends PlaylistEntry {
  final CollectionFavourite favourite;

  const CollectionPlaylistEntry(this.favourite);

  @override
  String get name => favourite.name;

  @override
  String get subtitle {
    final subtitle = favourite.subtitle;
    if (subtitle != null && subtitle.isNotEmpty) return subtitle;
    return favourite.sourceId == kSolinkSourceId
        ? 'pulsarPlaylistKind'.tr()
        : 'playlistsKind'.tr();
  }

  @override
  String? get artworkUrl => favourite.artworkUrl;

  @override
  String? get artId => favourite.artId;

  @override
  String? get artSourceId =>
      favourite.artId == null ? null : favourite.sourceId;

  @override
  IconData get icon => favourite.sourceId == kSolinkSourceId
      ? Symbols.cloud_rounded
      : Symbols.playlist_play;

  @override
  void open(BuildContext context) {
    if (favourite.sourceId == kSolinkSourceId) {
      context.router.push(
        PulsarPlaylistDetailRoute(
          playlistId: favourite.id,
          playlistName: favourite.name,
        ),
      );
      return;
    }
    context.router.push(
      PlaylistDetailRoute(
        sourceId: favourite.sourceId,
        playlistId: favourite.id,
        playlistName: favourite.name,
      ),
    );
  }
}

/// The tracks a playlist row names, read through whichever layer owns it.
///
/// A device list is its entries, a server list its own read, and a cloud list
/// the detail read resolved against the connected libraries — the same three
/// answers its page gives, so a card's "Play" and the page's button start the
/// same run.
Future<List<LibrarySong>> _playlistEntrySongs(
  ProviderContainer container,
  PlaylistEntry entry,
) async => switch (entry) {
  OwnedPlaylistEntry(:final playlist) => [
    for (final row in await container.read(
      ownedPlaylistEntriesProvider(playlist.id).future,
    ))
      row.song,
  ],
  ServerPlaylistEntry(:final playlist) => container.read(
    playlistSongsProvider((sourceId: playlist.sourceId, id: playlist.id))
        .future,
  ),
  CloudPlaylistEntry(:final playlist) => _cloudPlaylistSongs(
    container,
    playlist,
  ),
  CloudFavouritesEntry() => const <LibrarySong>[],
  CollectionPlaylistEntry() => const <LibrarySong>[],
};

Future<List<LibrarySong>> _cloudPlaylistSongs(
  ProviderContainer container,
  PulsarPlaylist playlist,
) async {
  final detail = await container.read(
    pulsarPlaylistDetailProvider(playlist.id).future,
  );
  final songs = await container.read(
    pulsarPlaylistSongsProvider(detail).future,
  );
  return [for (final song in songs) ?song];
}

/// The heart a playlist row can carry. A device playlist is the app's own row
/// and has no account-side collection to like; a server's and Solink's do.
CollectionFavourite? _playlistFavourite(PlaylistEntry entry) => switch (entry) {
  ServerPlaylistEntry(:final playlist) => serverPlaylistFavourite(playlist),
  CloudPlaylistEntry(:final playlist) => solinkPlaylistFavourite(
    playlist,
    cover: entry.cover,
  ),
  CollectionPlaylistEntry(:final favourite) => favourite,
  _ => null,
};

/// What a playlist row names, for pinning it against its heart.
CollectionFavouriteKey? _playlistEntryKey(PlaylistEntry entry) =>
    switch (entry) {
      ServerPlaylistEntry(:final playlist) => (
        kind: FavouriteKind.playlist,
        sourceId: playlist.sourceId,
        id: playlist.id,
      ),
      CloudPlaylistEntry(:final playlist) => (
        kind: FavouriteKind.playlist,
        sourceId: kSolinkSourceId,
        id: playlist.id,
      ),
      CollectionPlaylistEntry(:final favourite) => favourite.key,
      _ => null,
    };

/// The context menu for one playlist row.
///
/// Playback asks the same loader its page does. Rename and delete are offered
/// only where the app owns the write — a device list or the account's cloud —
/// and a server's playlist stays read-only, exactly as its page is.
List<List<CollectionMenuItem>> buildPlaylistMenuSections(
  BuildContext context,
  PlaylistEntry entry,
) {
  final container = ProviderScope.containerOf(context, listen: false);
  final playback = container.read(playbackProvider.notifier);
  final favourite = _playlistFavourite(entry);
  final favourited = favourite == null
      ? false
      : (container
                .read(collectionFavouriteStateProvider(favourite.key))
                .value ??
            false);
  final canEdit = entry is OwnedPlaylistEntry || entry is CloudPlaylistEntry;
  final playable = entry is! CollectionPlaylistEntry;

  void run(Future<void> Function() action) {
    unawaited(runCollectionMenuAction(context, action));
  }

  Future<void> play({bool shuffle = false}) async {
    final songs = await _playlistEntrySongs(container, entry);
    if (songs.isEmpty) return;
    await playback.playQueue(songs);
    if (shuffle) await playback.setShuffle(true);
  }

  Future<void> playNext() async {
    final songs = await _playlistEntrySongs(container, entry);
    if (songs.isEmpty) return;
    await playback.playNext(songs);
  }

  Future<void> addToQueue() async {
    final songs = await _playlistEntrySongs(container, entry);
    if (songs.isEmpty) return;
    await playback.addToQueue(songs);
  }

  Future<void> addToPlaylist() async {
    final songs = await _playlistEntrySongs(container, entry);
    if (!context.mounted) return;
    await addCollectionToPlaylist(context, songs);
  }

  Future<void> download() async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    final songs = [
      for (final song in await _playlistEntrySongs(container, entry))
        if (!song.isRadio) song,
    ];
    if (songs.isEmpty) return;
    final added = await container
        .read(downloadsControllerProvider.notifier)
        .downloadAll(songs);
    if (!context.mounted) return;
    messenger?.showSnackBar(
      SnackBar(
        content: Text(
          added == 0
              ? 'downloadsNothingNew'.tr()
              : 'downloadsAdded'.plural(added),
        ),
      ),
    );
  }

  Future<void> rename() async {
    final name = await askPlaylistName(
      context,
      title: 'ownedPlaylistRenameTitle'.tr(),
      initial: entry.name,
      confirmLabelKey: 'commonSave',
    );
    if (name == null || name == entry.name) return;
    switch (entry) {
      case OwnedPlaylistEntry(:final playlist):
        await container
            .read(ownedPlaylistsProvider.notifier)
            .rename(playlist.id, name);
      case CloudPlaylistEntry(:final playlist):
        await container
            .read(pulsarPlaylistsProvider.notifier)
            .rename(playlist.id, name);
      default:
        return;
    }
  }

  Future<void> delete() async {
    final cloud = entry is CloudPlaylistEntry;
    final agreed = await confirmDeletePlaylist(
      context,
      titleKey: cloud
          ? 'pulsarPlaylistDeleteTitle'
          : 'ownedPlaylistDeleteTitle',
      messageKey: cloud
          ? 'pulsarPlaylistDeleteMessage'
          : 'ownedPlaylistDeleteMessage',
    );
    if (!agreed) return;
    switch (entry) {
      case OwnedPlaylistEntry(:final playlist):
        await container
            .read(ownedPlaylistsProvider.notifier)
            .delete(playlist.id);
      case CloudPlaylistEntry(:final playlist):
        await container.read(pulsarPlaylistsProvider.notifier).delete(playlist);
      default:
        return;
    }
  }

  return [
    [
      CollectionMenuItem(
        label: 'commonPlay'.tr(),
        icon: Symbols.play_arrow_rounded,
        onSelected: playable ? () => run(play) : null,
      ),
      CollectionMenuItem(
        label: 'libraryShuffle'.tr(),
        icon: Symbols.shuffle_rounded,
        onSelected: playable ? () => run(() => play(shuffle: true)) : null,
      ),
      CollectionMenuItem(
        label: 'playerPlayNext'.tr(),
        icon: Symbols.skip_next_rounded,
        onSelected: playable ? () => run(playNext) : null,
      ),
      CollectionMenuItem(
        label: 'playerAddToQueue'.tr(),
        icon: Symbols.queue_music_rounded,
        onSelected: playable ? () => run(addToQueue) : null,
      ),
    ],
    [
      CollectionMenuItem(
        label: 'playerAddToPlaylist'.tr(),
        icon: Symbols.playlist_add_rounded,
        onSelected: playable ? () => run(addToPlaylist) : null,
      ),
      if (favourite != null)
        CollectionMenuItem(
          label: favourited
              ? 'collectionFavourited'.tr()
              : 'collectionFavourite'.tr(),
          icon: favourited
              ? Symbols.favorite_rounded
              : Symbols.favorite_border_rounded,
          onSelected: () =>
              run(() => toggleCollectionFavourite(context, favourite)),
        ),
      CollectionMenuItem(
        label: 'downloadsDownloadAll'.tr(),
        icon: Symbols.download_rounded,
        onSelected: playable ? () => run(download) : null,
      ),
    ],
    [
      CollectionMenuItem(
        label: 'ownedPlaylistRename'.tr(),
        icon: Symbols.edit_rounded,
        onSelected: canEdit ? () => run(rename) : null,
      ),
      CollectionMenuItem(
        label: 'commonDelete'.tr(),
        icon: Symbols.delete_rounded,
        destructive: true,
        onSelected: canEdit ? () => run(delete) : null,
      ),
    ],
  ];
}

/// One playlist, as a row: cover, name, and what is in it.
///
/// Same rounded hover language as [TrackRow], so the collection reads as one
/// family without a divider anywhere. A cloud playlist carries a cover URL of
/// its own, which is drawn directly instead of through [LibraryArtwork]: its
/// record has no library to resolve an art handle through.
class PlaylistCard extends StatelessWidget {
  final PlaylistEntry entry;

  const PlaylistCard({super.key, required this.entry});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final art = entry.artworkUrl;
    final row = Padding(
      padding: const EdgeInsets.symmetric(horizontal: SolSpace.md, vertical: 2),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: () => entry.open(context),
          borderRadius: BorderRadius.circular(SolRadius.md),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: SolSpace.md,
              vertical: SolSpace.sm,
            ),
            child: Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(SolRadius.md),
                  child: SizedBox.square(
                    dimension: 52,
                    child: switch (entry) {
                      // A handle is resolved through the library that spells
                      // it: a device playlist's cover comes from a connected
                      // source, and a server's from its own.
                      _ when entry.artId != null => LibraryArtwork(
                        sourceId: entry.artSourceId,
                        artId: entry.artId,
                        size: 52,
                        radius: SolRadius.md,
                        fallbackIcon: entry.icon,
                      ),
                      _ when art != null && art.isNotEmpty =>
                        CachedNetworkImage(
                          url: art,
                          size: 52,
                          fit: BoxFit.cover,
                          placeholder: _coverFallback(colorScheme, entry.icon),
                          errorBuilder: (_, _, _) =>
                              _coverFallback(colorScheme, entry.icon),
                        ),
                      _ => _coverFallback(colorScheme, entry.icon),
                    },
                  ),
                ),
                const SizedBox(width: SolSpace.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        entry.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyLarge?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (entry.subtitle.isNotEmpty)
                        Text(
                          entry.subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                    ],
                  ),
                ),
                Icon(
                  Symbols.chevron_right_rounded,
                  color: colorScheme.onSurfaceVariant,
                ),
              ],
            ),
          ),
        ),
      ),
    );
    // The account's hearts are the favourites list itself: it has no playable
    // tracks of its own and nothing to rename, so it opens like any other row
    // without a menu.
    if (entry is CloudFavouritesEntry) return row;
    return CollectionContextMenu(
      sections: () => buildPlaylistMenuSections(context, entry),
      child: row,
    );
  }

  Widget _coverFallback(ColorScheme colorScheme, IconData icon) => ColoredBox(
    color: colorScheme.surfaceContainerHigh,
    child: Icon(icon, color: colorScheme.onSurfaceVariant),
  );
}

/// Resolves a favourite playlist to the live row that owns it, when one has
/// loaded. Null leaves the stored favourite to draw itself.
PlaylistEntry? _playlistEntryForFavourite(
  CollectionFavourite favourite, {
  required List<LibraryPlaylist> server,
  required List<PulsarPlaylist> cloud,
  required Map<String, String> covers,
  required Map<String, LibrarySource> sources,
}) {
  if (favourite.sourceId == kSolinkSourceId) {
    for (final playlist in cloud) {
      if (playlist.id == favourite.id) {
        return CloudPlaylistEntry(
          playlist,
          cover: covers[playlist.id] ?? favourite.artworkUrl,
        );
      }
    }
    return null;
  }
  for (final playlist in server) {
    if (playlist.id == favourite.id &&
        playlist.sourceId == favourite.sourceId) {
      return ServerPlaylistEntry(
        playlist,
        origin: sources[playlist.sourceId]?.displayName,
      );
    }
  }
  return null;
}

/// Every playlist, wherever it lives, as one list.
///
/// Favourite playlists come above everything else. The rest keep their origin
/// order: this device's own playlists first because they are the ones the app
/// owns and the ones that play without a server; a server's follow in source
/// order, and the account's Solink lists close it because they are the lists
/// that follow the account.
class _PlaylistRows extends ConsumerWidget {
  final String query;
  final List<CollectionFavourite> favourites;
  final bool favouritesOnly;

  /// Whether hearts are drawn at the top of this list. False leaves them for
  /// the Favourites section above, so the All tab never shows a list twice.
  final bool pinFavourites;

  const _PlaylistRows({
    this.query = '',
    this.favourites = const [],
    this.favouritesOnly = false,
    this.pinFavourites = true,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final owned = ref.watch(ownedPlaylistsProvider);
    final server = ref.watch(playlistsProvider);
    final cloud = ref.watch(pulsarPlaylistsProvider);
    final covers = ref.watch(pulsarPlaylistCoversProvider).value ?? const {};
    final cloudFavourites = ref.watch(pulsarFavouritesProvider);
    final sources = ref.watch(librarySourceByIdProvider);

    final ownedList = owned.value ?? const <OwnedPlaylist>[];
    final serverList = server.value ?? const <LibraryPlaylist>[];
    final cloudList = cloud.value ?? const <PulsarPlaylist>[];
    final loadError = server.hasError && serverList.isEmpty;

    final allEntries = <PlaylistEntry>[
      for (final playlist in ownedList) OwnedPlaylistEntry(playlist),
      for (final playlist in serverList)
        ServerPlaylistEntry(
          playlist,
          // Where it lives is the one thing a merged list cannot show by its
          // cover: two servers can hold a playlist with the same name, and
          // the row has to say which one opens.
          origin: sources[playlist.sourceId]?.displayName,
        ),
      for (final playlist in cloudList)
        CloudPlaylistEntry(playlist, cover: covers[playlist.id]),
      // The account's hearts close the list: they follow the account rather
      // than a library, and they are one collection, not a drawer.
      //
      // The count is recordings only. The same list also holds favourite
      // albums and playlists, and the row's line says "N tracks" — counting
      // them in would make it claim more titles than the page lists.
      if (cloudFavourites.value case final list?)
        if (list.any((item) => !item.kind.isCollection))
          CloudFavouritesEntry(
            count: list.where((item) => !item.kind.isCollection).length,
            cover: list
                .map((item) => item.catalogItem?.artworkUrl)
                .whereType<String>()
                .where((url) => url.isNotEmpty)
                .firstOrNull,
          ),
    ];

    final favouritePlaylists = [
      for (final favourite in favourites)
        if (favourite.kind == FavouriteKind.playlist) favourite,
    ];
    final favouriteEntries = [
      for (final favourite in favouritePlaylists)
        _playlistEntryForFavourite(
              favourite,
              server: serverList,
              cloud: cloudList,
              covers: covers,
              sources: sources,
            ) ??
            CollectionPlaylistEntry(favourite),
    ];
    final favouriteKeys = {
      for (final favourite in favouritePlaylists) favourite.key,
    };
    final sourceEntries = favouritesOnly
        ? favouriteEntries
        : [
            if (pinFavourites) ...favouriteEntries,
            for (final entry in allEntries)
              if (!favouriteKeys.contains(_playlistEntryKey(entry))) entry,
          ];

    final q = query.trim().toLowerCase();
    final entries = q.isEmpty
        ? sourceEntries
        : [
            for (final entry in sourceEntries)
              if (entry.name.toLowerCase().contains(q) ||
                  entry.subtitle.toLowerCase().contains(q))
                entry,
          ];

    // A playlist's cover is known before its row is built: warm both kinds —
    // a library handle and a cloud list's own URL — so the list scrolls
    // through covers instead of settling into them.
    warmArtwork(
      ref,
      entries.map((entry) => (sourceId: entry.artSourceId, artId: entry.artId)),
      size: LibraryArtwork.pixelsFor(
        52,
        MediaQuery.devicePixelRatioOf(context),
      ),
      limit: 32,
    );
    warmCachedImages(ref, entries.map((entry) => entry.artworkUrl), limit: 32);

    if (favouritesOnly) {
      if (entries.isEmpty) {
        return const SliverToBoxAdapter(child: SizedBox.shrink());
      }
      return SliverList.builder(
        itemCount: entries.length,
        itemBuilder: (context, index) => PlaylistCard(entry: entries[index]),
      );
    }

    // Every list is still loading: a spinner says more than an empty page
    final loading =
        entries.isEmpty &&
        (owned.isLoading && ownedList.isEmpty) &&
        (server.isLoading && serverList.isEmpty) &&
        (cloud.isLoading && cloudList.isEmpty);
    if (loading) {
      return const SliverToBoxAdapter(
        child: Padding(
          padding: EdgeInsets.all(SolSpace.md),
          child: Center(child: CircularProgressIndicator()),
        ),
      );
    }

    return SliverList.builder(
      itemCount:
          entries.length + (loadError ? 1 : 0) + (entries.isEmpty ? 1 : 0),
      itemBuilder: (context, index) {
        if (index < entries.length) {
          return PlaylistCard(entry: entries[index]);
        }
        if (loadError) {
          return Padding(
            padding: const EdgeInsets.fromLTRB(
              SolSpace.xxl,
              SolSpace.sm,
              SolSpace.xxl,
              0,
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
                    'playlistsLoadError'.tr(),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
                TextButton(
                  onPressed: () =>
                      ref.read(playlistsProvider.notifier).refresh(),
                  child: Text('commonRetry'.tr()),
                ),
              ],
            ),
          );
        }
        // No playlists anywhere: an invitation, not a hole. The action is in
        // the section header so a folded section still offers it.
        return Padding(
          padding: const EdgeInsets.fromLTRB(
            SolSpace.xxl,
            0,
            SolSpace.xxl,
            SolSpace.sm,
          ),
          child: Text(
            'libraryPlaylistsEmpty'.tr(),
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
              height: 1.5,
            ),
          ),
        );
      },
    );
  }
}

/// A small heading inside the Favourites section, naming one shape of
/// collection without competing with the section's own title.
class _FavouritesGroupHeader extends StatelessWidget {
  final String title;

  const _FavouritesGroupHeader({required this.title});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        SolSpace.xxl,
        SolSpace.sm,
        SolSpace.xxl,
        SolSpace.xs,
      ),
      child: Text(
        title,
        style: theme.textTheme.titleMedium?.copyWith(
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

/// The header action for a new playlist.
///
/// A device playlist is the one the app owns and the one that plays without a
/// server, so it is the default; the account's cloud list is offered beside
/// it only when signed in, because signed out there is nowhere to write one.
class _NewPlaylistButton extends ConsumerWidget {
  const _NewPlaylistButton();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final signedIn = ref.watch(
      pulsarSessionProvider.select((session) => session.value != null),
    );
    if (!signedIn) {
      return TextButton.icon(
        onPressed: () => _createOwnedPlaylist(context, ref),
        icon: const Icon(Symbols.add_rounded, size: 18),
        label: Text('libraryNewPlaylist'.tr()),
      );
    }
    return MenuAnchor(
      menuChildren: [
        MenuItemButton(
          leadingIcon: const Icon(Symbols.queue_music_rounded, size: 18),
          onPressed: () => _createOwnedPlaylist(context, ref),
          child: Text('libraryNewPlaylist'.tr()),
        ),
        MenuItemButton(
          leadingIcon: const Icon(Symbols.cloud_rounded, size: 18),
          onPressed: () => _createCloudPlaylist(context, ref),
          child: Text('libraryNewCloudPlaylist'.tr()),
        ),
      ],
      builder: (context, controller, _) => TextButton.icon(
        onPressed: () =>
            controller.isOpen ? controller.close() : controller.open(),
        icon: const Icon(Symbols.add_rounded, size: 18),
        label: Text('libraryNewPlaylist'.tr()),
      ),
    );
  }
}

/// Creates a device playlist and opens it.
Future<void> _createOwnedPlaylist(BuildContext context, WidgetRef ref) async {
  final name = await askPlaylistName(context, title: 'libraryNewPlaylist'.tr());
  if (name == null || !context.mounted) return;
  final created = await ref.read(ownedPlaylistsProvider.notifier).create(name);
  if (created == null || !context.mounted) return;
  context.router.push(
    OwnedPlaylistDetailRoute(
      playlistId: created.id,
      playlistName: created.name,
    ),
  );
}

/// Creates a cloud playlist and opens it. Failures are the server's own
/// words: a create that silently does nothing leaves the user naming it again.
Future<void> _createCloudPlaylist(BuildContext context, WidgetRef ref) async {
  final name = await askPlaylistName(
    context,
    title: 'libraryNewCloudPlaylist'.tr(),
  );
  if (name == null || !context.mounted) return;
  try {
    final created = await ref
        .read(pulsarPlaylistsProvider.notifier)
        .create(name);
    if (created == null || !context.mounted) return;
    context.router.push(
      PulsarPlaylistDetailRoute(
        playlistId: created.id,
        playlistName: created.name,
      ),
    );
  } catch (error) {
    if (!context.mounted) return;
    ScaffoldMessenger.maybeOf(context)
        ?.showSnackBar(SnackBar(content: Text(describeServerError(error))));
  }
}

class _LoadingSliver extends StatelessWidget {
  const _LoadingSliver();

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

class _ErrorSliver extends StatelessWidget {
  final IconData icon;
  final String title;
  final Object error;
  final VoidCallback onRetry;

  const _ErrorSliver({
    required this.icon,
    required this.title,
    required this.error,
    required this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    return SliverToBoxAdapter(
      child: EmptyState(
        compact: true,
        icon: icon,
        title: title,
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
