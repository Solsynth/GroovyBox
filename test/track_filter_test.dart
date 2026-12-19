import 'package:flutter_test/flutter_test.dart';
import 'package:groovy_box/library/models.dart';
import 'package:groovy_box/library/track_filter.dart';

LibrarySong _song(String title) => LibrarySong(
  sourceId: 's',
  id: title,
  title: title,
  duration: const Duration(minutes: 3),
);

void main() {
  group('isInstrumentalOrOffVocalTitle', () {
    test('matches instrumental, karaoke and off-vocal spellings', () {
      for (final title in [
        'Song (Instrumental)',
        'Song (Instrumental Version)',
        'Song (Karaoke)',
        'Song (Karaoke Version)',
        'Song (Off Vocal)',
        'Song (Off-Vocal)',
        'Song (off vocal ver.)',
        'Song (Backing Track)',
        'Song (Minus One)',
        'Song (No Vocals)',
        'Song (Vocals Off)',
        'Song (Inst.)',
        'Song オフボーカル',
        'Song (オフ・ボーカル)',
        'Song (インスト)',
        'Song (カラオケ)',
        '晴天 (伴奏)',
        '晴天 (纯音乐)',
        'Song (无人声)',
        'Song (반주)',
      ]) {
        expect(isInstrumentalOrOffVocalTitle(title), isTrue, reason: title);
      }
    });

    test('leaves ordinary titles and similar words alone', () {
      for (final title in [
        'Kansas',
        'Daytona Sand',
        'Vocalist',
        'The Instrumentalist',
        'Introduction',
        'Insta-repeat',
        'Nocturne',
        '无伴奏合唱',
      ]) {
        expect(isInstrumentalOrOffVocalTitle(title), isFalse, reason: title);
      }
    });
  });

  test('withoutInstrumentalTracks preserves order and removes matches', () {
    final songs = [
      _song('Kansas'),
      _song('Kansas (Instrumental)'),
      _song('Daytona Sand'),
      _song('晴天 (伴奏)'),
    ];
    expect(withoutInstrumentalTracks(songs).map((song) => song.title), [
      'Kansas',
      'Daytona Sand',
    ]);
  });

  test('playableTracks falls back to the full list when all are filtered', () {
    final songs = [_song('A (Instrumental)'), _song('B (伴奏)')];
    expect(playableTracks(songs, skip: true).map((song) => song.title), [
      'A (Instrumental)',
      'B (伴奏)',
    ]);
    expect(playableTracks(songs, skip: false), same(songs));
  });
}
