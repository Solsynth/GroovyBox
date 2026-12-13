/// Copyright-safe Mock / Demo Mode for App Store screenshots and previews.
///
/// Opt-in via `--dart-define=MOCK_MODE=true`. Production builds (`kMockMode ==
/// false`) never invoke any of these providers or assets. When active, the app
/// never touches the user's real [LibraryDatabase], real servers, or real
/// Solarpass/Pulsar accounts.
library;

import 'dart:async';
import 'dart:io';

import 'package:audio_service/audio_service.dart' show AudioServiceRepeatMode;
import 'package:flutter/foundation.dart' show FlutterError;
import 'package:flutter/services.dart';
import 'package:groovy_box/data/local/library_database.dart';
import 'package:groovy_box/library/catalog.dart';
import 'package:groovy_box/library/lyrics.dart';
import 'package:groovy_box/library/models.dart';
import 'package:groovy_box/library/providers.dart';
import 'package:groovy_box/library/smart_shuffle.dart';
import 'package:groovy_box/library/source.dart';
import 'package:groovy_box/player/player.dart';
import 'package:groovy_box/pulsar/models.dart';
import 'package:groovy_box/pulsar/providers.dart';
import 'package:groovy_box/solarpass/models.dart';
import 'package:groovy_box/solarpass/providers.dart';
import 'package:hooks_riverpod/misc.dart' show Override;
import 'package:path/path.dart' as p;

/// Compile-time flag enabling Mock Mode (`--dart-define=MOCK_MODE=true`).
const bool kMockMode = bool.fromEnvironment('MOCK_MODE');

/// Unpacks bundled copyright-free mock covers and avatars to a temp folder so
/// `file://` URIs work identically across [LibraryArtwork], [DynamicColor],
/// and [CachedNetworkImage].
class MockAssets {
  static String? _rootDir;

  static const List<String> _coverFiles = [
    'cover_01_golden_hour.png',
    'cover_02_velvet_static.png',
    'cover_03_paper_lanterns.png',
    'cover_04_neon_harbor.png',
    'cover_05_moss_and_glass.png',
    'cover_06_midnight_espresso.png',
    'cover_07_starlight_express.png',
    'cover_08_citrus_sunday.png',
    'cover_09_cobalt_rain.png',
    'cover_10_terracotta_sky.png',
    'cover_11_silver_fern.png',
    'cover_12_amber_cassette.png',
  ];

  static const List<String> _avatarFiles = [
    'avatar_me.png',
    'avatar_friend_1.png',
    'avatar_friend_2.png',
    'avatar_friend_3.png',
    'avatar_friend_4.png',
    'avatar_friend_5.png',
  ];

  static Future<void> prepare() async {
    final dir = Directory(
      p.join(Directory.systemTemp.path, 'groovybox_mock_art'),
    );
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    _rootDir = dir.path;

    for (final name in _coverFiles) {
      final target = File(p.join(dir.path, name));
      if (!await target.exists()) {
        final data = await _load('assets/mock/covers/$name');
        await target.writeAsBytes(
          data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
          flush: true,
        );
      }
    }
    for (final name in _avatarFiles) {
      final target = File(p.join(dir.path, name));
      if (!await target.exists()) {
        final data = await _load('assets/mock/avatars/$name');
        await target.writeAsBytes(
          data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
          flush: true,
        );
      }
    }
  }

  /// Mock artwork is not declared in `pubspec.yaml`, so a plain
  /// `--dart-define=MOCK_MODE=true` build reaches Flutter's asset loader
  /// without it. Point the developer at the wrapper that opts the assets in.
  static Future<ByteData> _load(String key) async {
    try {
      return await rootBundle.load(key);
    } on FlutterError {
      throw StateError(
        'Mock Mode artwork is not bundled. Start the app with '
        '`dart run tool/mock.dart run ...` instead of calling `flutter run '
        '--dart-define=MOCK_MODE=true` directly; the wrapper adds '
        'assets/mock/ for that invocation only.',
      );
    }
  }

  static Uri? coverUri(String? artId) {
    final root = _rootDir;
    if (root == null || artId == null || artId.isEmpty) return null;
    final filename = artId.endsWith('.png') ? artId : '$artId.png';
    return Uri.file(p.join(root, filename));
  }

  static String avatarUrl(String filename) {
    final root = _rootDir;
    if (root == null) return '';
    return Uri.file(p.join(root, filename)).toString();
  }
}

/// All original, copyright-free catalog records used in Mock Mode.
class MockCatalog {
  static const sourceHome = 'mock-home-server';
  static const sourceStudio = 'mock-studio-archive';
  static const sourceCloud = 'mock-cloud-library';

  static final List<LibraryAlbum> albums = [
    const LibraryAlbum(
      sourceId: sourceHome,
      id: 'alb-01',
      name: 'Golden Hour Echoes',
      artist: 'Solstice Lane',
      artistId: 'art-01',
      artId: 'cover_01_golden_hour',
      songCount: 10,
      duration: Duration(minutes: 38, seconds: 24),
      year: 2026,
      genre: 'Indie Pop',
    ),
    const LibraryAlbum(
      sourceId: sourceHome,
      id: 'alb-02',
      name: 'Velvet Static',
      artist: 'Mina & The Tides',
      artistId: 'art-02',
      artId: 'cover_02_velvet_static',
      songCount: 9,
      duration: Duration(minutes: 34, seconds: 12),
      year: 2025,
      genre: 'Dream Pop',
    ),
    const LibraryAlbum(
      sourceId: sourceStudio,
      id: 'alb-03',
      name: 'Paper Lanterns',
      artist: 'Kairo Sato',
      artistId: 'art-03',
      artId: 'cover_03_paper_lanterns',
      songCount: 11,
      duration: Duration(minutes: 42, seconds: 50),
      year: 2026,
      genre: 'Ambient',
    ),
    const LibraryAlbum(
      sourceId: sourceCloud,
      id: 'alb-04',
      name: 'Neon Harbor',
      artist: 'Vespera',
      artistId: 'art-04',
      artId: 'cover_04_neon_harbor',
      songCount: 8,
      duration: Duration(minutes: 31, seconds: 18),
      year: 2025,
      genre: 'Electronic',
    ),
    const LibraryAlbum(
      sourceId: sourceStudio,
      id: 'alb-05',
      name: 'Moss & Glass',
      artist: 'Aurelia Fern',
      artistId: 'art-05',
      artId: 'cover_05_moss_and_glass',
      songCount: 12,
      duration: Duration(minutes: 45, seconds: 06),
      year: 2025,
      genre: 'Acoustic',
    ),
    const LibraryAlbum(
      sourceId: sourceHome,
      id: 'alb-06',
      name: 'Midnight Espresso',
      artist: 'Trio Marigold',
      artistId: 'art-06',
      artId: 'cover_06_midnight_espresso',
      songCount: 7,
      duration: Duration(minutes: 29, seconds: 44),
      year: 2024,
      genre: 'Jazz',
    ),
    const LibraryAlbum(
      sourceId: sourceCloud,
      id: 'alb-07',
      name: 'Starlight Express',
      artist: 'Lumen Drift',
      artistId: 'art-07',
      artId: 'cover_07_starlight_express',
      songCount: 10,
      duration: Duration(minutes: 39, seconds: 15),
      year: 2026,
      genre: 'Electronic',
    ),
    const LibraryAlbum(
      sourceId: sourceHome,
      id: 'alb-08',
      name: 'Citrus Sunday',
      artist: 'Hana Mori',
      artistId: 'art-08',
      artId: 'cover_08_citrus_sunday',
      songCount: 9,
      duration: Duration(minutes: 33, seconds: 40),
      year: 2025,
      genre: 'Indie Pop',
    ),
    const LibraryAlbum(
      sourceId: sourceStudio,
      id: 'alb-09',
      name: 'Cobalt Rain',
      artist: 'Noriaki',
      artistId: 'art-09',
      artId: 'cover_09_cobalt_rain',
      songCount: 8,
      duration: Duration(minutes: 32, seconds: 10),
      year: 2024,
      genre: 'Instrumental',
    ),
    const LibraryAlbum(
      sourceId: sourceCloud,
      id: 'alb-10',
      name: 'Terracotta Sky',
      artist: 'Dune & Echo',
      artistId: 'art-10',
      artId: 'cover_10_terracotta_sky',
      songCount: 10,
      duration: Duration(minutes: 40, seconds: 22),
      year: 2025,
      genre: 'Folk',
    ),
    const LibraryAlbum(
      sourceId: sourceStudio,
      id: 'alb-11',
      name: 'Silver Fern',
      artist: 'Kestrel',
      artistId: 'art-11',
      artId: 'cover_11_silver_fern',
      songCount: 9,
      duration: Duration(minutes: 36, seconds: 18),
      year: 2024,
      genre: 'Ambient',
    ),
    const LibraryAlbum(
      sourceId: sourceHome,
      id: 'alb-12',
      name: 'Amber Cassette',
      artist: 'The Sunday Tape',
      artistId: 'art-12',
      artId: 'cover_12_amber_cassette',
      songCount: 11,
      duration: Duration(minutes: 41, seconds: 05),
      year: 2026,
      genre: 'Lo-Fi',
    ),
  ];

  static final List<LibraryArtist> artists = [
    for (final album in albums)
      LibraryArtist(
        sourceId: album.sourceId,
        id: album.artistId ?? 'art-${album.id}',
        name: album.artist ?? 'Independent Artist',
        artId: album.artId,
        albumCount: 2,
      ),
  ];

  static final List<LibrarySong> songs = [
    const LibrarySong(
      sourceId: sourceHome,
      id: 'trk-01',
      title: 'Golden Hour Echoes',
      artist: 'Solstice Lane',
      artistId: 'art-01',
      album: 'Golden Hour Echoes',
      albumId: 'alb-01',
      artId: 'cover_01_golden_hour',
      duration: Duration(minutes: 3, seconds: 46),
      track: 1,
      year: 2026,
      genre: 'Indie Pop',
    ),
    const LibrarySong(
      sourceId: sourceHome,
      id: 'trk-02',
      title: 'Harbor Lights at Dusk',
      artist: 'Solstice Lane',
      artistId: 'art-01',
      album: 'Golden Hour Echoes',
      albumId: 'alb-01',
      artId: 'cover_01_golden_hour',
      duration: Duration(minutes: 4, seconds: 12),
      track: 2,
      year: 2026,
      genre: 'Indie Pop',
    ),
    const LibrarySong(
      sourceId: sourceHome,
      id: 'trk-03',
      title: 'Saltwater Signal',
      artist: 'Mina & The Tides',
      artistId: 'art-02',
      album: 'Velvet Static',
      albumId: 'alb-02',
      artId: 'cover_02_velvet_static',
      duration: Duration(minutes: 3, seconds: 54),
      track: 1,
      year: 2025,
      genre: 'Dream Pop',
    ),
    const LibrarySong(
      sourceId: sourceStudio,
      id: 'trk-04',
      title: 'Lanterns Over Kyoto',
      artist: 'Kairo Sato',
      artistId: 'art-03',
      album: 'Paper Lanterns',
      albumId: 'alb-03',
      artId: 'cover_03_paper_lanterns',
      duration: Duration(minutes: 4, seconds: 28),
      track: 1,
      year: 2026,
      genre: 'Ambient',
    ),
    const LibrarySong(
      sourceId: sourceCloud,
      id: 'trk-05',
      title: 'Midnight Promenade',
      artist: 'Vespera',
      artistId: 'art-04',
      album: 'Neon Harbor',
      albumId: 'alb-04',
      artId: 'cover_04_neon_harbor',
      duration: Duration(minutes: 3, seconds: 32),
      track: 1,
      year: 2025,
      genre: 'Electronic',
    ),
    const LibrarySong(
      sourceId: sourceStudio,
      id: 'trk-06',
      title: 'Greenhouse Morning',
      artist: 'Aurelia Fern',
      artistId: 'art-05',
      album: 'Moss & Glass',
      albumId: 'alb-05',
      artId: 'cover_05_moss_and_glass',
      duration: Duration(minutes: 3, seconds: 41),
      track: 1,
      year: 2025,
      genre: 'Acoustic',
    ),
    const LibrarySong(
      sourceId: sourceHome,
      id: 'trk-07',
      title: 'Velvet Crema',
      artist: 'Trio Marigold',
      artistId: 'art-06',
      album: 'Midnight Espresso',
      albumId: 'alb-06',
      artId: 'cover_06_midnight_espresso',
      duration: Duration(minutes: 4, seconds: 19),
      track: 1,
      year: 2024,
      genre: 'Jazz',
    ),
    const LibrarySong(
      sourceId: sourceCloud,
      id: 'trk-08',
      title: 'Orbital Drift',
      artist: 'Lumen Drift',
      artistId: 'art-07',
      album: 'Starlight Express',
      albumId: 'alb-07',
      artId: 'cover_07_starlight_express',
      duration: Duration(minutes: 3, seconds: 58),
      track: 1,
      year: 2026,
      genre: 'Electronic',
    ),
    const LibrarySong(
      sourceId: sourceHome,
      id: 'trk-09',
      title: 'Tangerine Breeze',
      artist: 'Hana Mori',
      artistId: 'art-08',
      album: 'Citrus Sunday',
      albumId: 'alb-08',
      artId: 'cover_08_citrus_sunday',
      duration: Duration(minutes: 3, seconds: 18),
      track: 1,
      year: 2025,
      genre: 'Indie Pop',
    ),
    const LibrarySong(
      sourceId: sourceStudio,
      id: 'trk-10',
      title: 'Rain on Windowpane',
      artist: 'Noriaki',
      artistId: 'art-09',
      album: 'Cobalt Rain',
      albumId: 'alb-09',
      artId: 'cover_09_cobalt_rain',
      duration: Duration(minutes: 4, seconds: 05),
      track: 1,
      year: 2024,
      genre: 'Instrumental',
    ),
    const LibrarySong(
      sourceId: sourceCloud,
      id: 'trk-11',
      title: 'Canyon Horizon',
      artist: 'Dune & Echo',
      artistId: 'art-10',
      album: 'Terracotta Sky',
      albumId: 'alb-10',
      artId: 'cover_10_terracotta_sky',
      duration: Duration(minutes: 3, seconds: 49),
      track: 1,
      year: 2025,
      genre: 'Folk',
    ),
    const LibrarySong(
      sourceId: sourceStudio,
      id: 'trk-12',
      title: 'Frostline',
      artist: 'Kestrel',
      artistId: 'art-11',
      album: 'Silver Fern',
      albumId: 'alb-11',
      artId: 'cover_11_silver_fern',
      duration: Duration(minutes: 4, seconds: 14),
      track: 1,
      year: 2024,
      genre: 'Ambient',
    ),
    const LibrarySong(
      sourceId: sourceHome,
      id: 'trk-13',
      title: 'Side B Memories',
      artist: 'The Sunday Tape',
      artistId: 'art-12',
      album: 'Amber Cassette',
      albumId: 'alb-12',
      artId: 'cover_12_amber_cassette',
      duration: Duration(minutes: 3, seconds: 27),
      track: 1,
      year: 2026,
      genre: 'Lo-Fi',
    ),
    const LibrarySong(
      sourceId: sourceCloud,
      id: 'trk-14',
      title: 'Chromatic Drift',
      artist: 'Vespera',
      artistId: 'art-04',
      album: 'Neon Harbor',
      albumId: 'alb-04',
      artId: 'cover_04_neon_harbor',
      duration: Duration(minutes: 3, seconds: 44),
      track: 2,
      year: 2025,
      genre: 'Electronic',
    ),
    const LibrarySong(
      sourceId: sourceHome,
      id: 'trk-15',
      title: 'Warm Vinyl Crackle',
      artist: 'Trio Marigold',
      artistId: 'art-06',
      album: 'Midnight Espresso',
      albumId: 'alb-06',
      artId: 'cover_06_midnight_espresso',
      duration: Duration(minutes: 4, seconds: 02),
      track: 2,
      year: 2024,
      genre: 'Jazz',
    ),
    const LibrarySong(
      sourceId: sourceStudio,
      id: 'trk-16',
      title: 'Cedar & Mist',
      artist: 'Aurelia Fern',
      artistId: 'art-05',
      album: 'Moss & Glass',
      albumId: 'alb-05',
      artId: 'cover_05_moss_and_glass',
      duration: Duration(minutes: 3, seconds: 51),
      track: 2,
      year: 2025,
      genre: 'Acoustic',
    ),
  ];

  static final List<LibraryPlaylist> playlists = [
    const LibraryPlaylist(
      sourceId: sourceHome,
      id: 'pl-01',
      name: 'Golden Hour Drive',
      owner: 'Sora Lin',
      songCount: 24,
      duration: Duration(hours: 1, minutes: 32),
      artId: 'cover_01_golden_hour',
    ),
    const LibraryPlaylist(
      sourceId: sourceStudio,
      id: 'pl-02',
      name: 'Late Night Focus',
      owner: 'Studio Archive',
      songCount: 18,
      duration: Duration(hours: 1, minutes: 14),
      artId: 'cover_03_paper_lanterns',
    ),
    const LibraryPlaylist(
      sourceId: sourceCloud,
      id: 'pl-03',
      name: 'Neon Synth & Chill',
      owner: 'Cloud Library',
      songCount: 31,
      duration: Duration(hours: 2, minutes: 04),
      artId: 'cover_04_neon_harbor',
    ),
    const LibraryPlaylist(
      sourceId: sourceHome,
      id: 'pl-04',
      name: 'Sunday Morning Espresso',
      owner: 'Sora Lin',
      songCount: 16,
      duration: Duration(minutes: 58),
      artId: 'cover_06_midnight_espresso',
    ),
    const LibraryPlaylist(
      sourceId: sourceStudio,
      id: 'pl-05',
      name: 'Acoustic Rainy Day',
      owner: 'Studio Archive',
      songCount: 20,
      duration: Duration(hours: 1, minutes: 18),
      artId: 'cover_09_cobalt_rain',
    ),
  ];

  /// Original bilingual lyrics (with romaji reading + translation + interlude)
  /// written specifically for the demo track "Golden Hour Echoes".
  static const Lyrics heroLyrics = Lyrics(
    synced: true,
    lines: [
      LyricLine(
        Duration(seconds: 8),
        '夕暮れの空が　静かに溶けていく',
        pronunciation: 'yūgure no sora ga shizuka ni tokete iku',
        translation: 'The evening sky quietly melts away',
      ),
      LyricLine(
        Duration(seconds: 16),
        '潮風の向こう　灯りが揺れている',
        pronunciation: 'shiokaze no mukō akari ga yurete iru',
        translation: 'Beyond the sea breeze, harbor lights are swaying',
      ),
      LyricLine(
        Duration(seconds: 25),
        '懐かしいメロディ　そっと口ずさめば',
        pronunciation: 'natsukashii merodi sotto kuchizusameba',
        translation: 'When I softly hum that familiar melody',
      ),
      LyricLine(
        Duration(seconds: 34),
        '遠い夏の記憶が　胸に響き出す',
        pronunciation: 'tōi natsu no kioku ga mune ni hibikidasu',
        translation: 'Memories of a distant summer echo in my chest',
      ),
      // 12-second instrumental interlude to showcase GroovyBox's interlude dots
      LyricLine(
        Duration(seconds: 46),
        '黄金色の波間に　夢を浮かべて',
        pronunciation: 'koganeiro no namima ni yume o ukabete',
        translation: 'Floating our dreams upon the golden waves',
      ),
      LyricLine(
        Duration(seconds: 55),
        'このまま時間よ　少しだけ止まって',
        pronunciation: 'kono mama jikan yo sukoshi dake tomatte',
        translation: 'Time, please pause right here just for a moment',
      ),
      LyricLine(
        Duration(seconds: 65),
        '夜風が運ぶ　優しいリズムに乗って',
        pronunciation: 'yokaze ga hakobu yasashii rizumu ni notte',
        translation: 'Riding the gentle rhythm carried by the night wind',
      ),
      LyricLine(
        Duration(seconds: 75),
        '星降る街へと　歩いていこう',
        pronunciation: 'hoshifuru machi e to aruite ikō',
        translation: 'Let us walk toward the starlit town',
      ),
      LyricLine(
        Duration(seconds: 86),
        '終わらない歌を　ふたりで重ねながら',
        pronunciation: 'owaranai uta o futari de kasanenagara',
        translation: 'Weaving an endless song together',
      ),
    ],
  );
}

/// A copyright-safe in-memory [LibrarySource] + [CuratedSource] + [RatedSource].
class MockLibrarySource extends LibrarySource
    implements CuratedSource, RatedSource {
  MockLibrarySource({
    required this.config,
    required this.sourceAlbums,
    required this.sourceArtists,
    required this.sourceSongs,
    required this.sourcePlaylists,
    this.includeShelves = false,
  });

  @override
  final SourceConfig config;
  final List<LibraryAlbum> sourceAlbums;
  final List<LibraryArtist> sourceArtists;
  final List<LibrarySong> sourceSongs;
  final List<LibraryPlaylist> sourcePlaylists;
  final bool includeShelves;

  /// Use neutral Material glyphs rather than third-party provider brand SVGs.
  @override
  String? get iconAsset => null;

  @override
  Future<List<LibraryAlbum>> recentlyAdded({int limit = 30}) async =>
      sourceAlbums.take(limit).toList();

  @override
  Future<List<LibraryAlbum>> albums({int offset = 0, int limit = 50}) async =>
      sourceAlbums.skip(offset).take(limit).toList();

  @override
  Future<LibraryAlbum?> album(String id) async =>
      sourceAlbums.where((a) => a.id == id).firstOrNull;

  @override
  Future<List<LibrarySong>> albumSongs(String albumId) async =>
      sourceSongs.where((s) => s.albumId == albumId).toList();

  @override
  Future<List<LibraryArtist>> artists() async => sourceArtists;

  @override
  Future<List<LibraryAlbum>> artistAlbums(String artistId) async =>
      sourceAlbums.where((a) => a.artistId == artistId).toList();

  @override
  Future<List<LibraryPlaylist>> playlists() async => sourcePlaylists;

  @override
  Future<List<LibrarySong>> playlistSongs(String playlistId) async =>
      sourceSongs;

  @override
  Future<List<LibrarySong>> search(String query, {int limit = 30}) async {
    final q = query.toLowerCase();
    return sourceSongs
        .where(
          (s) =>
              s.title.toLowerCase().contains(q) ||
              (s.artist?.toLowerCase().contains(q) ?? false) ||
              (s.album?.toLowerCase().contains(q) ?? false),
        )
        .take(limit)
        .toList();
  }

  @override
  Future<List<LibrarySong>> randomSongs({int size = 30}) async =>
      sourceSongs.take(size).toList();

  @override
  Future<Lyrics> lyrics(LibrarySong song) async => MockCatalog.heroLyrics;

  @override
  Uri streamUri(LibrarySong song) => Uri.parse('mock://${song.id}');

  @override
  Map<String, String> streamHeaders(LibrarySong song) => const {};

  @override
  Uri? artworkUri(String? artId, {int size = 600}) =>
      MockAssets.coverUri(artId);

  @override
  Future<bool> isFavourite(LibrarySong song) async =>
      song.id == 'trk-01' || song.id == 'trk-04' || song.id == 'trk-05';

  @override
  Future<void> setFavourite(LibrarySong song, {required bool value}) async {}

  @override
  Future<List<LibrarySong>> favouriteSongs() async =>
      sourceSongs.take(4).toList();

  @override
  Future<List<LandingShelf>> landingShelves() async {
    if (!includeShelves) return const [];
    return [
      LandingShelf(
        sourceId: id,
        title: 'Evening Picks',
        albums: MockCatalog.albums.take(6).toList(),
      ),
      LandingShelf(
        sourceId: id,
        title: 'Heavy Rotation',
        albums: MockCatalog.albums.skip(6).take(6).toList(),
      ),
    ];
  }

  @override
  Future<LibraryDigest?> digest() async => null;
}

/// Pre-loaded mock playback controller that never touches libmpv or AudioSession.
class MockPlayback extends Playback {
  @override
  PlaybackState build() {
    final queue = MockCatalog.songs;
    return PlaybackState(
      queue: queue,
      currentIndex: 0,
      playing: false,
      buffering: false,
      loading: false,
      // Positioned right on line 5 ("黄金色の波間に 夢を浮かべて") so
      // past, active, and upcoming synced lines all shine on screen.
      position: const Duration(seconds: 48),
      duration: queue.first.duration,
      volume: 82,
    );
  }

  @override
  Future<void> playQueue(List<LibrarySong> songs, {int startIndex = 0}) async {
    if (songs.isEmpty) return;
    final idx = startIndex.clamp(0, songs.length - 1);
    state = state.copyWith(
      queue: List.of(songs),
      currentIndex: idx,
      playing: true,
      position: const Duration(seconds: 48),
      duration: songs[idx].duration,
    );
  }

  @override
  Future<void> play() async => state = state.copyWith(playing: true);

  @override
  Future<void> pause() async => state = state.copyWith(playing: false);

  @override
  Future<void> seek(Duration position) async =>
      state = state.copyWith(position: position);

  @override
  Future<void> next() async {
    if (state.queue.isEmpty) return;
    final nextIdx = ((state.currentIndex ?? 0) + 1) % state.queue.length;
    state = state.copyWith(
      currentIndex: nextIdx,
      position: const Duration(seconds: 18),
      duration: state.queue[nextIdx].duration,
    );
  }

  @override
  Future<void> previous() async {
    if (state.queue.isEmpty) return;
    final prevIdx =
        ((state.currentIndex ?? 0) - 1 + state.queue.length) %
        state.queue.length;
    state = state.copyWith(
      currentIndex: prevIdx,
      position: const Duration(seconds: 18),
      duration: state.queue[prevIdx].duration,
    );
  }

  @override
  Future<void> skipToQueueIndex(int index) async {
    if (index < 0 || index >= state.queue.length) return;
    state = state.copyWith(
      currentIndex: index,
      position: const Duration(seconds: 48),
      duration: state.queue[index].duration,
    );
  }

  @override
  Future<void> setShuffle(bool shuffle) async =>
      state = state.copyWith(shuffle: shuffle);

  @override
  Future<void> cycleRepeatMode() async =>
      state = state.copyWith(repeatMode: nextRepeatMode(state.repeatMode));

  @override
  Future<void> setRepeatMode(AudioServiceRepeatMode mode) async =>
      state = state.copyWith(
        repeatMode: switch (mode) {
          AudioServiceRepeatMode.one => PlaybackRepeatMode.single,
          AudioServiceRepeatMode.all => PlaybackRepeatMode.all,
          _ => PlaybackRepeatMode.off,
        },
      );

  @override
  Future<void> setVolume(double volume) async =>
      state = state.copyWith(volume: volume);
}

class _MockShuffleSeeds extends ShuffleSeeds {
  @override
  Future<List<ShuffleSeed>> build() async => [
    for (var i = 0; i < MockCatalog.songs.length; i++)
      ShuffleSeed(
        song: MockCatalog.songs[i],
        favourite: i % 3 == 0,
        recommended: i % 2 == 0,
        plays: 18 - i,
      ),
  ];

  @override
  Future<void> refresh() async {}
}

class _MockOwnedPlaylists extends OwnedPlaylists {
  @override
  Future<List<OwnedPlaylist>> build() async => [
    OwnedPlaylist(
      id: 1,
      name: 'Daily Commute Mix',
      trackCount: 14,
      updatedAt: DateTime.now().subtract(const Duration(hours: 3)),
      artId: (
        sourceId: MockCatalog.sourceHome,
        artId: 'cover_08_citrus_sunday',
      ),
    ),
    OwnedPlaylist(
      id: 2,
      name: 'Lossless Reference',
      trackCount: 22,
      updatedAt: DateTime.now().subtract(const Duration(days: 2)),
      artId: (
        sourceId: MockCatalog.sourceStudio,
        artId: 'cover_11_silver_fern',
      ),
    ),
  ];
}

class _MockSolarpassSession extends SolarpassSessionNotifier {
  static final _session = OAuthSession(
    accessToken: 'mock-access-token',
    expiresAt: DateTime.now().add(const Duration(days: 30)),
  );

  @override
  Future<OAuthSession?> build() async => _session;

  @override
  Future<OAuthSession?> validSession() async => _session;
}

class _MockSolarpassAccount extends SolarpassAccountNotifier {
  @override
  Future<SolarpassAccount?> build() async => SolarpassAccount(
    id: 'mock-me',
    name: 'soralin',
    nick: 'Sora Lin',
    bio: 'Collecting lossless records, warm synths & late-night grooves',
    avatarUrl: MockAssets.avatarUrl('avatar_me.png'),
  );

  @override
  Future<void> refresh() async {}
}

class _MockFriendsOverview extends FriendsOverview {
  @override
  Future<List<FriendListening>> build() async {
    final now = DateTime.now();
    return [
      FriendListening(
        account: FriendAccount(
          id: 'fr-1',
          name: 'akira_v',
          nick: 'Akira',
          avatarUrl: MockAssets.avatarUrl('avatar_friend_1.png'),
        ),
        activities: [
          PresenceActivity(
            id: 'act-1',
            type: 'music',
            accountId: 'fr-1',
            title: 'Midnight Promenade',
            subtitle: 'Vespera',
            caption: 'Neon Harbor',
            artworkUrl: MockAssets.coverUri('cover_04_neon_harbor')?.toString(),
            startedAt: now.subtract(const Duration(minutes: 2)),
            leaseExpiresAt: now.add(const Duration(minutes: 20)),
          ),
        ],
      ),
      FriendListening(
        account: FriendAccount(
          id: 'fr-2',
          name: 'kai_waves',
          nick: 'Kai',
          avatarUrl: MockAssets.avatarUrl('avatar_friend_2.png'),
        ),
        activities: [
          PresenceActivity(
            id: 'act-2',
            type: 'music',
            accountId: 'fr-2',
            title: 'Lanterns Over Kyoto',
            subtitle: 'Kairo Sato',
            caption: 'Paper Lanterns',
            artworkUrl: MockAssets.coverUri('cover_03_paper_lanterns')
                ?.toString(),
            startedAt: now.subtract(const Duration(minutes: 1)),
            leaseExpiresAt: now.add(const Duration(minutes: 15)),
          ),
        ],
      ),
      FriendListening(
        account: FriendAccount(
          id: 'fr-3',
          name: 'mei_studio',
          nick: 'Mei',
          avatarUrl: MockAssets.avatarUrl('avatar_friend_3.png'),
        ),
        activities: const [],
      ),
      FriendListening(
        account: FriendAccount(
          id: 'fr-4',
          name: 'ren_vinyl',
          nick: 'Ren',
          avatarUrl: MockAssets.avatarUrl('avatar_friend_4.png'),
        ),
        activities: const [],
      ),
      FriendListening(
        account: FriendAccount(
          id: 'fr-5',
          name: 'yuna_echo',
          nick: 'Yuna',
          avatarUrl: MockAssets.avatarUrl('avatar_friend_5.png'),
        ),
        activities: const [],
      ),
    ];
  }

  @override
  Future<void> refresh() async {}
}

class _MockFriendsRecentPlays extends FriendsRecentPlays {
  @override
  Future<List<PulsarScrobble>> build() async {
    final now = DateTime.now();
    return [
      PulsarScrobble(
        id: 'scr-1',
        accountId: 'fr-3',
        domain: 'music',
        title: 'Greenhouse Morning',
        subtitle: 'Aurelia Fern',
        caption: 'Moss & Glass',
        artworkUrl: MockAssets.coverUri('cover_05_moss_and_glass')?.toString(),
        playedAt: now.subtract(const Duration(minutes: 18)),
      ),
      PulsarScrobble(
        id: 'scr-2',
        accountId: 'fr-4',
        domain: 'music',
        title: 'Velvet Crema',
        subtitle: 'Trio Marigold',
        caption: 'Midnight Espresso',
        artworkUrl: MockAssets.coverUri('cover_06_midnight_espresso')
            ?.toString(),
        playedAt: now.subtract(const Duration(hours: 1, minutes: 12)),
      ),
      PulsarScrobble(
        id: 'scr-3',
        accountId: 'fr-5',
        domain: 'music',
        title: 'Tangerine Breeze',
        subtitle: 'Hana Mori',
        caption: 'Citrus Sunday',
        artworkUrl: MockAssets.coverUri('cover_08_citrus_sunday')?.toString(),
        playedAt: now.subtract(const Duration(hours: 3)),
      ),
    ];
  }

  @override
  Future<void> refresh() async {}
}

class _MockPulsarPlaylists extends PulsarPlaylists {
  @override
  Future<List<PulsarPlaylist>> build() async => [
    PulsarPlaylist(
      id: 'cloud-pl-1',
      accountId: 'mock-me',
      name: 'Sunset Coastal Tape',
      description: 'Synced across Mac, iPhone, and Studio',
      isPublic: true,
      artworkUrl: MockAssets.coverUri('cover_10_terracotta_sky')?.toString(),
      items: [
        PlaylistItem(
          id: 'ci-1',
          catalogItem: CatalogItem(
            id: 'cat-1',
            domain: 'music',
            provider: 'groovybox',
            title: 'Golden Hour Echoes',
            subtitle: 'Solstice Lane',
            artworkUrl: MockAssets.coverUri('cover_01_golden_hour')?.toString(),
          ),
        ),
        PlaylistItem(
          id: 'ci-2',
          catalogItem: CatalogItem(
            id: 'cat-2',
            domain: 'music',
            provider: 'groovybox',
            title: 'Canyon Horizon',
            subtitle: 'Dune & Echo',
            artworkUrl: MockAssets.coverUri('cover_10_terracotta_sky')
                ?.toString(),
          ),
        ),
      ],
    ),
  ];

  @override
  Future<void> refresh() async {}
}

class _MockPulsarFavourites extends PulsarFavourites {
  @override
  Future<List<PlaylistItem>> build() async => [
    for (var i = 0; i < 6; i++)
      PlaylistItem(
        id: 'fav-$i',
        catalogId: 'cat-fav-$i',
        catalogItem: CatalogItem(
          id: 'cat-fav-$i',
          domain: 'music',
          provider: 'groovybox',
          title: MockCatalog.songs[i].title,
          subtitle: MockCatalog.songs[i].artist,
          caption: MockCatalog.songs[i].album,
          artworkUrl: MockAssets.coverUri(MockCatalog.songs[i].artId)
              ?.toString(),
          durationSeconds: MockCatalog.songs[i].duration.inSeconds,
        ),
      ),
  ];

  @override
  Future<void> refresh() async {}
}

List<LibrarySource> _buildMockSources() {
  final homeAlbums = MockCatalog.albums
      .where((a) => a.sourceId == MockCatalog.sourceHome)
      .toList();
  final studioAlbums = MockCatalog.albums
      .where((a) => a.sourceId == MockCatalog.sourceStudio)
      .toList();
  final cloudAlbums = MockCatalog.albums
      .where((a) => a.sourceId == MockCatalog.sourceCloud)
      .toList();

  return [
    MockLibrarySource(
      config: const SourceConfig(
        id: MockCatalog.sourceHome,
        kind: LibraryKind.subsonic,
        baseUrl: 'https://music.local',
        displayName: 'Home Server',
      ),
      sourceAlbums: homeAlbums,
      sourceArtists: MockCatalog.artists
          .where((a) => a.sourceId == MockCatalog.sourceHome)
          .toList(),
      sourceSongs: MockCatalog.songs
          .where((s) => s.sourceId == MockCatalog.sourceHome)
          .toList(),
      sourcePlaylists: MockCatalog.playlists
          .where((p) => p.sourceId == MockCatalog.sourceHome)
          .toList(),
      includeShelves: true,
    ),
    MockLibrarySource(
      config: const SourceConfig(
        id: MockCatalog.sourceStudio,
        kind: LibraryKind.jellyfin,
        baseUrl: 'https://studio.local',
        displayName: 'Studio Archive',
      ),
      sourceAlbums: studioAlbums,
      sourceArtists: MockCatalog.artists
          .where((a) => a.sourceId == MockCatalog.sourceStudio)
          .toList(),
      sourceSongs: MockCatalog.songs
          .where((s) => s.sourceId == MockCatalog.sourceStudio)
          .toList(),
      sourcePlaylists: MockCatalog.playlists
          .where((p) => p.sourceId == MockCatalog.sourceStudio)
          .toList(),
    ),
    MockLibrarySource(
      config: const SourceConfig(
        id: MockCatalog.sourceCloud,
        kind: LibraryKind.subsonic,
        baseUrl: 'https://cloud.local',
        displayName: 'Cloud Library',
      ),
      sourceAlbums: cloudAlbums,
      sourceArtists: MockCatalog.artists
          .where((a) => a.sourceId == MockCatalog.sourceCloud)
          .toList(),
      sourceSongs: MockCatalog.songs
          .where((s) => s.sourceId == MockCatalog.sourceCloud)
          .toList(),
      sourcePlaylists: MockCatalog.playlists
          .where((p) => p.sourceId == MockCatalog.sourceCloud)
          .toList(),
    ),
  ];
}

PulsarMediaStats _buildMockTaste(TasteWindow window) {
  final scale = switch (window) {
    TasteWindow.all => 1.0,
    TasteWindow.year => 0.65,
    TasteWindow.month => 0.14,
  };
  int scaled(int v) => (v * scale).round().clamp(1, v);

  return PulsarMediaStats(
    totalScrobbles: scaled(1428),
    totalSeconds: scaled(86 * 3600 + 14 * 60),
    daysActive: scaled(164),
    topItems: [
      PulsarTopEntity(
        name: 'Golden Hour Echoes',
        subtitle: 'Solstice Lane',
        count: scaled(84),
        seconds: scaled(84 * 226),
        artworkUrl: MockAssets.coverUri('cover_01_golden_hour')?.toString(),
      ),
      PulsarTopEntity(
        name: 'Lanterns Over Kyoto',
        subtitle: 'Kairo Sato',
        count: scaled(69),
        seconds: scaled(69 * 268),
        artworkUrl: MockAssets.coverUri('cover_03_paper_lanterns')?.toString(),
      ),
      PulsarTopEntity(
        name: 'Midnight Promenade',
        subtitle: 'Vespera',
        count: scaled(61),
        seconds: scaled(61 * 212),
        artworkUrl: MockAssets.coverUri('cover_04_neon_harbor')?.toString(),
      ),
      PulsarTopEntity(
        name: 'Saltwater Signal',
        subtitle: 'Mina & The Tides',
        count: scaled(53),
        seconds: scaled(53 * 234),
        artworkUrl: MockAssets.coverUri('cover_02_velvet_static')?.toString(),
      ),
      PulsarTopEntity(
        name: 'Velvet Crema',
        subtitle: 'Trio Marigold',
        count: scaled(47),
        seconds: scaled(47 * 259),
        artworkUrl: MockAssets.coverUri('cover_06_midnight_espresso')
            ?.toString(),
      ),
    ],
    topCreators: [
      PulsarTopEntity(
        name: 'Solstice Lane',
        count: scaled(218),
        seconds: scaled(218 * 230),
        artworkUrl: MockAssets.coverUri('cover_01_golden_hour')?.toString(),
      ),
      PulsarTopEntity(
        name: 'Vespera',
        count: scaled(184),
        seconds: scaled(184 * 218),
        artworkUrl: MockAssets.coverUri('cover_04_neon_harbor')?.toString(),
      ),
      PulsarTopEntity(
        name: 'Kairo Sato',
        count: scaled(156),
        seconds: scaled(156 * 260),
        artworkUrl: MockAssets.coverUri('cover_03_paper_lanterns')?.toString(),
      ),
      PulsarTopEntity(
        name: 'Mina & The Tides',
        count: scaled(132),
        seconds: scaled(132 * 232),
        artworkUrl: MockAssets.coverUri('cover_02_velvet_static')?.toString(),
      ),
      PulsarTopEntity(
        name: 'Trio Marigold',
        count: scaled(115),
        seconds: scaled(115 * 252),
        artworkUrl: MockAssets.coverUri('cover_06_midnight_espresso')
            ?.toString(),
      ),
    ],
  );
}

ListeningStats _buildMockListeningStats() {
  final now = DateTime.now();
  TrackRow makeTrack(int idx, LibrarySong song) => TrackRow(
    id: idx + 1,
    fingerprint: 'mock-fp-${song.id}',
    title: song.title,
    artist: song.artist,
    album: song.album,
    durationMs: song.duration.inMilliseconds,
    trackNumber: song.track,
    discNumber: song.discNumber,
    year: song.year,
    genre: song.genre,
    mbid: song.mbid,
    createdAt: now.subtract(const Duration(days: 60)),
    updatedAt: now.subtract(const Duration(hours: 2)),
  );

  TrackLinkRow makeLink(int idx, LibrarySong song) => TrackLinkRow(
    id: idx + 1,
    trackId: idx + 1,
    sourceId: song.sourceId,
    externalId: song.id,
    albumExternalId: song.albumId,
    artistExternalId: song.artistId,
    artId: song.artId,
    linkedAt: now.subtract(const Duration(days: 30)),
    lastSeenAt: now,
  );

  return ListeningStats(
    plays: 642,
    completedPlays: 598,
    listened: const Duration(hours: 39, minutes: 45),
    distinctTracks: 148,
    libraryTracks: 412,
    orphaned: 0,
    topTracks: [
      for (var i = 0; i < 5; i++)
        TopTrack(
          track: makeTrack(i, MockCatalog.songs[i]),
          link: makeLink(i, MockCatalog.songs[i]),
          plays: 42 - i * 6,
          listened: Duration(minutes: (42 - i * 6) * 4),
        ),
    ],
    topArtists: const [
      TopArtist(
        name: 'Solstice Lane',
        plays: 96,
        listened: Duration(hours: 6, minutes: 14),
      ),
      TopArtist(
        name: 'Vespera',
        plays: 78,
        listened: Duration(hours: 4, minutes: 52),
      ),
      TopArtist(
        name: 'Kairo Sato',
        plays: 64,
        listened: Duration(hours: 4, minutes: 20),
      ),
    ],
    recent: [
      for (var i = 0; i < 5; i++)
        RecentPlay(
          track: makeTrack(i, MockCatalog.songs[i]),
          link: makeLink(i, MockCatalog.songs[i]),
          playedAt: now.subtract(Duration(minutes: 14 + i * 27)),
        ),
    ],
  );
}

/// Complete set of Riverpod overrides for Mock Mode.
List<Override> mockProviderOverrides() {
  final sources = _buildMockSources();
  return [
    localLibrariesProvider.overrideWithValue(const []),
    librarySourcesProvider.overrideWithValue(sources),
    shuffleSeedsProvider.overrideWith(_MockShuffleSeeds.new),
    ownedPlaylistsProvider.overrideWith(_MockOwnedPlaylists.new),
    librarySongsProvider.overrideWith(
      (ref) async => [
        for (var i = 0; i < MockCatalog.songs.length; i++)
          LibrarySongEntry(
            song: MockCatalog.songs[i],
            favourite: i % 3 == 0,
            plays: 36 - i * 2,
            lastPlayed: DateTime.now().subtract(Duration(hours: i * 4 + 1)),
          ),
      ],
    ),
    songLyricsProvider.overrideWith((ref, req) async => MockCatalog.heroLyrics),
    songLyricsTranslationProvider.overrideWith(
      (ref, req) async => MockCatalog.heroLyrics,
    ),
    playbackProvider.overrideWith(MockPlayback.new),
    solarpassSessionProvider.overrideWith(_MockSolarpassSession.new),
    solarpassAccountProvider.overrideWith(_MockSolarpassAccount.new),
    pulsarSessionProvider.overrideWith(
      (ref) async => _MockSolarpassSession._session,
    ),
    friendsOverviewProvider.overrideWith(_MockFriendsOverview.new),
    friendsRecentPlaysProvider.overrideWith(_MockFriendsRecentPlays.new),
    pulsarPlaylistsProvider.overrideWith(_MockPulsarPlaylists.new),
    pulsarFavouritesProvider.overrideWith(_MockPulsarFavourites.new),
    pulsarTasteProvider.overrideWith(
      (ref, window) async => _buildMockTaste(window),
    ),
    listeningStatsProvider.overrideWith(
      (ref) async => _buildMockListeningStats(),
    ),
  ];
}
