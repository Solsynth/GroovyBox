import 'package:flutter_test/flutter_test.dart';
import 'package:groovy_box/core/app.dart';
import 'package:groovy_box/library/manual_matches.dart';
import 'package:groovy_box/library/models.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('ManualMatches persistence & resolution', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
    });

    test('persists and clears song, album, and artist manual matches', () async {
      final prefs = await SharedPreferences.getInstance();
      final container = ProviderContainer(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
      );
      addTearDown(container.dispose);

      const originalSong = LibrarySong(
        sourceId: 'src-a',
        id: 'track-1',
        title: 'Daydream',
        artist: 'Artist A',
        duration: Duration(seconds: 210),
      );
      const matchedSong = LibrarySong(
        sourceId: 'src-b',
        id: 'track-99',
        title: 'Daydream (Remaster)',
        artist: 'Artist A',
        duration: Duration(seconds: 212),
      );
      const matchedAlbum = LibraryAlbum(
        sourceId: 'src-b',
        id: 'alb-99',
        name: 'Daydream (Deluxe)',
        artist: 'Artist A',
        duration: Duration(minutes: 42),
        year: 2024,
        songCount: 12,
      );
      const matchedArtist = LibraryArtist(
        sourceId: 'src-b',
        id: 'art-99',
        name: 'Artist A',
        albumCount: 5,
      );

      final notifier = container.read(manualMatchesProvider.notifier);
      final songKey = ManualMatches.songKey(
        originalSong.sourceId,
        originalSong.id,
      );
      await notifier.setSongMatch(songKey, matchedSong);
      await notifier.setAlbumMatch(
        (sourceId: 'src-a', id: 'alb-1'),
        matchedAlbum,
      );
      await notifier.setArtistMatch(
        (sourceId: 'src-a', id: 'art-1'),
        matchedArtist,
      );

      // Re-read from a fresh container backed by the same SharedPreferences.
      final reloaded = ProviderContainer(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
      );
      addTearDown(reloaded.dispose);
      final state = reloaded.read(manualMatchesProvider);

      expect(state.songs[songKey]?.id, 'track-99');
      expect(
        state.albums[ManualMatches.albumKey('src-a', 'alb-1')]?.id,
        'alb-99',
      );
      expect(
        state.artists[ManualMatches.artistKey('src-a', 'art-1')]?.id,
        'art-99',
      );

      // applyManualSongMatch respects connectedSourceIds.
      expect(
        applyManualSongMatch(
          originalSong,
          state.songs,
          connectedSourceIds: const {'src-a', 'src-b'},
        ).id,
        'track-99',
      );
      expect(
        applyManualSongMatch(
          originalSong,
          state.songs,
          connectedSourceIds: const {'src-a'},
        ).id,
        'track-1',
      );

      // Clearing removes the override and persists.
      await notifier.clearSongMatch(songKey);
      await notifier.clearAlbumMatch((sourceId: 'src-a', id: 'alb-1'));
      await notifier.clearArtistMatch((sourceId: 'src-a', id: 'art-1'));

      final cleared = container.read(manualMatchesProvider);
      expect(cleared.songs, isEmpty);
      expect(cleared.albums, isEmpty);
      expect(cleared.artists, isEmpty);
    });

    test('cloudItemKey prefers catalogId when present', () {
      expect(
        ManualMatches.cloudItemKey('pl-1', 'item-1', 'cat-42'),
        'catalog:cat-42',
      );
      expect(
        ManualMatches.cloudItemKey('pl-1', 'item-1', null),
        'playlistItem:pl-1:item-1',
      );
      expect(
        ManualMatches.cloudItemKey('pl-1', 'item-1', ''),
        'playlistItem:pl-1:item-1',
      );
    });
  });
}
