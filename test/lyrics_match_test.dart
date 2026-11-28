import 'package:flutter_test/flutter_test.dart';
import 'package:groovy_box/library/lyrics_match.dart';
import 'package:groovy_box/library/track_identity.dart';

TrackIdentity _track({
  required String title,
  String? artist,
  String? album,
  Duration duration = Duration.zero,
}) => TrackIdentity.ofRequest(
  title: title,
  artist: artist,
  album: album,
  duration: duration,
);

void main() {
  test('an exact title, credit and length score highest', () {
    final score = lyricsMatchScore(
      _track(
        title: 'Yellow',
        artist: 'Coldplay',
        duration: const Duration(minutes: 4, seconds: 26),
      ),
      _track(
        title: 'Yellow',
        artist: 'Coldplay',
        duration: const Duration(minutes: 4, seconds: 26),
      ),
    );

    expect(score, isNotNull);
    expect(score, greaterThan(5.0));
  });

  test('an edition suffix on the service title is the same recording', () {
    final score = lyricsMatchScore(
      _track(
        title: '晴天',
        artist: '周杰伦',
        duration: const Duration(seconds: 269),
      ),
      _track(
        title: '晴天 - From the Film',
        artist: '周杰伦',
        duration: const Duration(seconds: 269),
      ),
    );

    expect(score, isNotNull);
  });

  test(
    'a translated alias is accepted even when the primary title differs',
    () {
      final score = lyricsMatchScore(
        _track(
          title: '向夜晚奔去',
          artist: 'YOASOBI',
          duration: const Duration(seconds: 261),
        ),
        _track(
          title: '夜に駆ける',
          artist: 'YOASOBI',
          duration: const Duration(seconds: 261),
        ),
        candidateTitles: const ['向夜晚奔去'],
      );

      expect(score, isNotNull);
    },
  );

  test(
    'an artist in another script is accepted when title and length agree',
    () {
      final score = lyricsMatchScore(
        _track(
          title: '晴天',
          artist: 'Jay Chou',
          duration: const Duration(seconds: 269),
        ),
        _track(
          title: '晴天',
          artist: '周杰伦',
          duration: const Duration(milliseconds: 269500),
        ),
      );

      expect(score, isNotNull);
    },
  );

  test('a different act is refused when the length does not settle it', () {
    final score = lyricsMatchScore(
      _track(
        title: '晴天',
        artist: 'Jay Chou',
        duration: const Duration(seconds: 269),
      ),
      _track(
        title: '晴天',
        artist: 'Somebody Else',
        duration: const Duration(seconds: 290),
      ),
    );

    expect(score, isNull);
  });

  test('a different recording of the same act is refused by length', () {
    final score = lyricsMatchScore(
      _track(
        title: 'Yellow',
        artist: 'Coldplay',
        duration: const Duration(minutes: 4, seconds: 26),
      ),
      _track(
        title: 'Yellow - Live',
        artist: 'Coldplay',
        duration: const Duration(minutes: 5, seconds: 10),
      ),
    );

    expect(score, isNull);
  });

  test('NetEase ignores a different title when act and length agree', () {
    final match = matchLyrics(
      _track(
        title: '向夜晚奔去',
        artist: 'YOASOBI',
        duration: const Duration(seconds: 261),
      ),
      _track(
        title: '夜に駆ける',
        artist: 'YOASOBI',
        duration: const Duration(seconds: 261),
      ),
      ignoreTitle: true,
    );

    expect(match, isNotNull);
    expect(match!.confidence, greaterThanOrEqualTo(lyricsAccurateConfidence));
    expect(lyricsAccuracy(match.confidence), 1.0);
  });

  test('LRCLIB still needs a title, even when the length agrees', () {
    final match = matchLyrics(
      _track(
        title: '向夜晚奔去',
        artist: 'YOASOBI',
        duration: const Duration(seconds: 261),
      ),
      _track(
        title: '夜に駆ける',
        artist: 'YOASOBI',
        duration: const Duration(seconds: 261),
      ),
    );

    expect(match, isNull);
  });

  test('an inaccurate match earns half the source weight', () {
    final match = matchLyrics(
      _track(
        title: 'Yellow',
        artist: 'Coldplay',
        duration: const Duration(minutes: 4, seconds: 26),
      ),
      _track(
        title: 'Yellow',
        artist: 'Somebody Else',
        duration: const Duration(minutes: 4, seconds: 27),
      ),
      ignoreTitle: true,
    );

    expect(match, isNotNull);
    expect(match!.confidence, lessThan(lyricsAccurateConfidence));
    expect(lyricsAccuracy(match.confidence), 0.5);
    // The source still keeps its rank over a less trusted one.
    expect(
      LyricsWeights.netease * 0.5,
      greaterThan(LyricsWeights.lrclib * 0.5),
    );
  });

  test('an unrelated title is never a match', () {
    final score = lyricsMatchScore(
      _track(
        title: 'Yellow',
        artist: 'Coldplay',
        duration: const Duration(minutes: 4, seconds: 26),
      ),
      _track(
        title: 'Fix You',
        artist: 'Coldplay',
        duration: const Duration(minutes: 4, seconds: 26),
      ),
    );

    expect(score, isNull);
  });
}
