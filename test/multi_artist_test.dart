import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:groovy_box/data/local/library_database.dart';
import 'package:groovy_box/library/track_identity.dart';

void main() {
  group('splitArtistNames', () {
    test('splits common multi-artist separators across providers', () {
      expect(splitArtistNames('周杰伦 & 费玉清'), ['周杰伦', '费玉清']);
      expect(splitArtistNames('周杰伦 / 费玉清'), ['周杰伦', '费玉清']);
      expect(splitArtistNames('周杰伦、费玉清'), ['周杰伦', '费玉清']);
      expect(splitArtistNames('Taylor Swift feat. Post Malone'), [
        'Taylor Swift',
        'Post Malone',
      ]);
      expect(splitArtistNames('A × B'), ['A', 'B']);
      expect(splitArtistNames('A x B'), ['A', 'B']);
      expect(splitArtistNames('Artist A, Artist B'), ['Artist A', 'Artist B']);
    });

    test('preserves single names with internal commas and deduplicates', () {
      expect(splitArtistNames('Tyler, The Creator'), ['Tyler, The Creator']);
      expect(splitArtistNames('周杰伦 & 周杰伦'), ['周杰伦']);
      expect(splitArtistNames(''), isEmpty);
      expect(splitArtistNames(null), isEmpty);
    });
  });

  group('multi-artist connector matching', () {
    test('treats and / with / x / & / / as equivalent connectors', () {
      const a = TrackIdentity(
        title: 'Track',
        artist: 'Artist A and Artist B',
        duration: Duration(seconds: 210),
      );
      const b = TrackIdentity(
        title: 'Track',
        artist: 'Artist A & Artist B',
        duration: Duration(seconds: 210),
      );
      const c = TrackIdentity(
        title: 'Track',
        artist: 'Artist A x Artist B',
        duration: Duration(seconds: 211),
      );
      expect(a.couldBeSameRecording(b), isTrue);
      expect(b.couldBeSameRecording(c), isTrue);
      expect(a.couldBeSameRecording(c), isTrue);
    });
  });

  test('playCountsByArtist credits each artist in a multi-artist track', () async {
    final db = LibraryDatabase(NativeDatabase.memory());
    addTearDown(db.close);

    final soloId = await db.resolveTrack(
      const TrackIdentity(
        title: '晴天',
        artist: '周杰伦',
        duration: Duration(seconds: 269),
      ),
      sourceId: 'apple',
      externalId: 's1',
    );
    final duetId = await db.resolveTrack(
      const TrackIdentity(
        title: '千里之外',
        artist: '周杰伦 & 费玉清',
        duration: Duration(seconds: 256),
      ),
      sourceId: 'apple',
      externalId: 's2',
    );

    final now = DateTime.now().toUtc();
    await db
        .into(db.playEvents)
        .insert(
          PlayEventsCompanion.insert(
            trackId: soloId,
            sourceId: 'apple',
            startedAt: now,
            listenedMs: const Value(269000),
            completed: const Value(true),
          ),
        );
    await db
        .into(db.playEvents)
        .insert(
          PlayEventsCompanion.insert(
            trackId: duetId,
            sourceId: 'apple',
            startedAt: now.add(const Duration(minutes: 5)),
            listenedMs: const Value(256000),
            completed: const Value(true),
          ),
        );

    final top = await db.playCountsByArtist(limit: 10);
    expect(top.map((e) => (e.name, e.plays)).toList(), [
      ('周杰伦', 2),
      ('费玉清', 1),
    ]);
  });
}
