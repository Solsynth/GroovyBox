import 'package:flutter_test/flutter_test.dart';
import 'package:groovy_box/library/lyrics.dart';
import 'package:groovy_box/library/models.dart';

void main() {
  group('parseLrc', () {
    test('reads stamps, hundredths and one line with several stamps', () {
      final lyrics = parseLrc('''
[00:01.00]First line
[00:12.50][01:02.25]Repeated chorus
[01:10]Last line
''');

      expect(lyrics.synced, isTrue);
      expect(
        [for (final line in lyrics.lines) line.text],
        ['First line', 'Repeated chorus', 'Repeated chorus', 'Last line'],
      );
      expect(lyrics.lines[0].at, const Duration(seconds: 1));
      expect(
        lyrics.lines[1].at,
        const Duration(seconds: 12, milliseconds: 500),
      );
      expect(lyrics.lines[3].at, const Duration(minutes: 1, seconds: 10));
      expect(
        lyrics.lines[2].at,
        const Duration(minutes: 1, seconds: 2, milliseconds: 250),
      );
    });

    test('applies the offset tag once and keeps the lines ordered', () {
      final lyrics = parseLrc('''
[offset:-500]
[00:02.00]Later
[00:01.00]Earlier
''');

      expect(lyrics.lines.first.text, 'Earlier');
      expect(lyrics.lines.first.at, const Duration(milliseconds: 1500));
      expect(lyrics.lines.last.at, const Duration(milliseconds: 2500));
    });

    test('plain text is unsynced and preserved', () {
      final lyrics = parseLrc('Just words\n\nAnd a stanza break\n');

      expect(lyrics.synced, isFalse);
      expect(lyrics.lines.map((line) => line.text), [
        'Just words',
        'And a stanza break',
      ]);
    });
  });

  group('lyricIndexAt', () {
    final lines = [
      const LyricLine(Duration(seconds: 5), 'one'),
      const LyricLine(Duration(seconds: 10), 'two'),
      const LyricLine(Duration(seconds: 20), 'three'),
    ];

    test('is -1 before the first line and follows the stamps', () {
      expect(lyricIndexAt(lines, const Duration(seconds: 4)), -1);
      expect(lyricIndexAt(lines, const Duration(seconds: 5)), 0);
      expect(lyricIndexAt(lines, const Duration(seconds: 9)), 0);
      expect(lyricIndexAt(lines, const Duration(seconds: 15)), 1);
      expect(lyricIndexAt(lines, const Duration(minutes: 5)), 2);
    });

    test('empty lyrics have no current line', () {
      expect(lyricIndexAt(const [], Duration.zero), -1);
    });
  });

  group('mergeLyricLayers', () {
    final main = Lyrics(
      synced: true,
      lines: const [
        LyricLine(Duration(seconds: 10), '踏みつけられた孤独とペダル'),
        LyricLine(Duration(seconds: 20), '何度も鳴り響く音色が頬に'),
      ],
    );

    test('attaches a reading and a translation to the line they time with', () {
      final merged = mergeLyricLayers(
        main: main,
        pronunciation: Lyrics(
          synced: true,
          lines: const [
            LyricLine(Duration(seconds: 10), 'fumitsukerareta kodoku'),
            LyricLine(Duration(seconds: 20), 'nandomo narihibiku neiro'),
          ],
        ),
        translation: Lyrics(
          synced: true,
          lines: const [
            LyricLine(Duration(seconds: 10), 'From the trampled loneliness'),
            LyricLine(Duration(seconds: 20), 'The repeated ringing tone'),
          ],
        ),
      );

      expect(merged.lines[0].pronunciation, 'fumitsukerareta kodoku');
      expect(merged.lines[1].translation, 'The repeated ringing tone');
      expect(merged.synced, isTrue);
    });

    test('drops a reading that has no line of its own', () {
      final merged = mergeLyricLayers(
        main: main,
        translation: Lyrics(
          synced: true,
          lines: const [
            // Five seconds off is not this line's translation.
            LyricLine(Duration(seconds: 15), 'Wrong line'),
          ],
        ),
      );

      expect(merged.lines.every((line) => line.translation == null), isTrue);
    });

    test('a main-only lyric is returned untouched', () {
      final merged = mergeLyricLayers(main: main);
      expect(identical(merged, main), isTrue);
    });
  });

  test('LyricsRequest identifies the song by value', () {
    const song = LibrarySong(
      sourceId: 'a',
      id: 's1',
      title: 'A Song',
      artist: 'An Artist',
      duration: Duration(minutes: 4),
    );

    expect(LyricsRequest.of(song), LyricsRequest.of(song));
    expect(LyricsRequest.of(song).hashCode, LyricsRequest.of(song).hashCode);
    expect(
      LyricsRequest.of(song),
      isNot(
        LyricsRequest.of(
          const LibrarySong(
            sourceId: 'a',
            id: 's2',
            title: 'A Song',
            duration: Duration(minutes: 4),
          ),
        ),
      ),
    );
  });

  group('buildLyricTimeline', () {
    test('prepends a leading interlude when first line starts at >= 3s', () {
      const lyrics = Lyrics(
        synced: true,
        lines: [
          LyricLine(Duration(seconds: 5), 'First line'),
          LyricLine(Duration(seconds: 9), 'Second line'),
        ],
      );

      final timeline = buildLyricTimeline(lyrics);
      expect(timeline.length, 3);
      expect(timeline[0], isA<LyricInterludeEntry>());
      expect(timeline[0].startTime, Duration.zero);
      expect(timeline[0].endTime, const Duration(seconds: 5));
      expect(timeline[1], isA<LyricLineEntry>());
      expect(timeline[1].startTime, const Duration(seconds: 5));
      expect(timeline[1].endTime, const Duration(seconds: 9));
      expect(timelineIndexAt(timeline, const Duration(seconds: 2)), 0);
      expect(timelineIndexAt(timeline, const Duration(seconds: 5)), 1);
    });

    test('skips leading interlude when first line starts before 3s', () {
      const lyrics = Lyrics(
        synced: true,
        lines: [
          LyricLine(Duration(seconds: 1), 'Quick start'),
          LyricLine(Duration(seconds: 5), 'Next line'),
        ],
      );

      final timeline = buildLyricTimeline(lyrics);
      expect(timeline.length, 2);
      expect(timeline.first, isA<LyricLineEntry>());
    });

    test('injects mid-song interlude for explicit empty end markers >= 4s', () {
      const lyrics = Lyrics(
        synced: true,
        lines: [
          LyricLine(Duration(seconds: 1), 'Verse end'),
          LyricLine(Duration(seconds: 5), ''),
          LyricLine(Duration(seconds: 12), 'Chorus start'),
        ],
      );

      final timeline = buildLyricTimeline(lyrics);
      expect(timeline.length, 3);
      expect(timeline[0], isA<LyricLineEntry>());
      expect(timeline[0].endTime, const Duration(seconds: 5));
      expect(timeline[1], isA<LyricInterludeEntry>());
      expect(timeline[1].startTime, const Duration(seconds: 5));
      expect(timeline[1].endTime, const Duration(seconds: 12));
      expect(timeline[2], isA<LyricLineEntry>());
    });

    test(
      'injects mid-song interlude for long instrumental gaps without blanks',
      () {
        const lyrics = Lyrics(
          synced: true,
          lines: [
            LyricLine(Duration(seconds: 1), 'Before solo'),
            LyricLine(Duration(seconds: 20), 'After solo'),
          ],
        );

        final timeline = buildLyricTimeline(lyrics);
        expect(timeline.length, 3);
        expect(timeline[1], isA<LyricInterludeEntry>());
        expect(
          timeline[1].endTime - timeline[1].startTime,
          greaterThanOrEqualTo(kInterludeGapThreshold),
        );
        expect(timeline[1].endTime, const Duration(seconds: 20));
      },
    );

    test('unsynced lyrics produce plain entries with no interludes', () {
      const lyrics = Lyrics(
        synced: false,
        lines: [
          LyricLine(Duration.zero, 'Line one'),
          LyricLine(Duration.zero, 'Line two'),
        ],
      );

      final timeline = buildLyricTimeline(lyrics);
      expect(timeline.length, 2);
      expect(timeline.every((e) => e is LyricLineEntry), isTrue);
    });

    test('progressAt normalizes and clamps cleanly', () {
      const item = LyricInterludeEntry(
        startTime: Duration(seconds: 10),
        endTime: Duration(seconds: 20),
      );
      expect(item.progressAt(const Duration(seconds: 5)), 0.0);
      expect(item.progressAt(const Duration(seconds: 15)), 0.5);
      expect(item.progressAt(const Duration(seconds: 25)), 1.0);
    });
  });

  group('formatLrc & shiftLyricsTiming', () {
    test(
      'formatLrcTimestamp formats mm:ss.xx and clamps negative durations',
      () {
        expect(
          formatLrcTimestamp(const Duration(milliseconds: -500)),
          '[00:00.00]',
        );
        expect(formatLrcTimestamp(Duration.zero), '[00:00.00]');
        expect(
          formatLrcTimestamp(
            const Duration(minutes: 1, seconds: 23, milliseconds: 450),
          ),
          '[01:23.45]',
        );
      },
    );

    test('formatLrc round-trips synced and plain lyrics', () {
      const synced = Lyrics(
        synced: true,
        lines: [
          LyricLine(Duration(seconds: 3, milliseconds: 500), 'First line'),
          LyricLine(Duration(minutes: 1, seconds: 2), 'Second line'),
        ],
      );
      expect(
        formatLrc(synced),
        '[00:03.50] First line\n[01:02.00] Second line',
      );

      const plain = Lyrics(
        synced: false,
        lines: [
          LyricLine(Duration.zero, 'Plain one'),
          LyricLine(Duration.zero, 'Plain two'),
        ],
      );
      expect(formatLrc(plain), 'Plain one\nPlain two');
    });

    test(
      'shiftLyricsTiming shifts stamps, clamps at zero, and preserves layers',
      () {
        const lyrics = Lyrics(
          synced: true,
          language: 'ja',
          translationLanguage: 'en',
          translationEngine: 'pulsar',
          lines: [
            LyricLine(
              Duration(milliseconds: 500),
              '最初',
              pronunciation: 'saisho',
              translation: 'first',
            ),
            LyricLine(
              Duration(seconds: 5),
              '次',
              pronunciation: 'tsugi',
              translation: 'next',
            ),
          ],
        );

        final delayed = shiftLyricsTiming(
          lyrics,
          const Duration(milliseconds: 500),
        );
        expect(delayed.lines[0].at, const Duration(seconds: 1));
        expect(delayed.lines[1].at, const Duration(milliseconds: 5500));
        expect(delayed.lines[0].pronunciation, 'saisho');
        expect(delayed.lines[0].translation, 'first');
        expect(delayed.language, 'ja');

        final advanced = shiftLyricsTiming(lyrics, const Duration(seconds: -1));
        expect(advanced.lines[0].at, Duration.zero);
        expect(advanced.lines[1].at, const Duration(seconds: 4));
      },
    );
  });
}
