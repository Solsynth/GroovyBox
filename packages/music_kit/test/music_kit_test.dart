import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:music_kit/music_kit.dart';
import 'package:music_kit_platform_interface/src/method_channel/method_channel_music_kit.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('MusicKitBridgeProtocol', () {
    test('encodes command envelopes with id and payload', () {
      final raw = MusicKitBridgeProtocol.encodeCommand(
        MusicKitBridgeProtocol.cmdInit,
        id: 'cmd-1',
        payload: {'developerToken': 'jwt-123', 'appName': 'GroovyBox'},
      );
      final decoded = MusicKitBridgeProtocol.decodeMessage(raw);
      expect(decoded, isNotNull);
      expect(decoded!['type'], 'INIT');
      expect(decoded['id'], 'cmd-1');
      expect((decoded['payload'] as Map)['developerToken'], 'jwt-123');
    });

    test('parses player state with out-of-range enum clamping', () {
      final state = MusicKitBridgeProtocol.parsePlayerState({
        'playbackRate': 1.0,
        'playbackStatus': 1,
        'repeatMode': 2,
        'shuffleMode': 1,
      });
      expect(state.playbackStatus, MusicPlayerPlaybackStatus.playing);
      expect(state.repeatMode, MusicPlayerRepeatMode.all);
      expect(state.shuffleMode, MusicPlayerShuffleMode.songs);

      final clamped = MusicKitBridgeProtocol.parsePlayerState({
        'playbackStatus': 99,
        'repeatMode': -1,
        'shuffleMode': 5,
      });
      expect(clamped.playbackStatus, MusicPlayerPlaybackStatus.seekingForward);
      expect(clamped.repeatMode, MusicPlayerRepeatMode.none);
      expect(clamped.shuffleMode, MusicPlayerShuffleMode.songs);
    });

    test('parses structured errors', () {
      final err = MusicKitBridgeProtocol.parseError({
        'code': 'ERR_DRM_FAILURE',
        'message': 'Widevine license rejected',
      });
      expect(err.code, 'ERR_DRM_FAILURE');
      expect(err.message, 'Widevine license rejected');
    });
  });

  group('MethodChannelMusicKit cross-platform methods', () {
    final calls = <MethodCall>[];
    final platform = MethodChannelMusicKit();

    setUp(() {
      calls.clear();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(platform.methodChannel, (call) async {
        calls.add(call);
        switch (call.method) {
          case 'duration':
            return 215.5;
          default:
            return null;
        }
      });
    });

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(platform.methodChannel, null);
    });

    test('configure forwards developerToken and musicUserToken', () async {
      await platform.configure(
        developerToken: 'dev-jwt',
        musicUserToken: 'user-tok',
        appName: 'GroovyBox',
      );
      expect(calls, hasLength(1));
      expect(calls.first.method, 'configure');
      expect(calls.first.arguments, {
        'developerToken': 'dev-jwt',
        'musicUserToken': 'user-tok',
        'appName': 'GroovyBox',
      });
    });

    test('setVolume clamps to [0.0, 1.0]', () async {
      await platform.setVolume(1.5);
      await platform.setVolume(-0.2);
      expect(calls[0].method, 'setVolume');
      expect(calls[0].arguments, 1.0);
      expect(calls[1].arguments, 0.0);
    });

    test('duration returns seconds from channel', () async {
      expect(await platform.duration, 215.5);
    });

    test('unauthorize invokes channel', () async {
      await platform.unauthorize();
      expect(calls.single.method, 'unauthorize');
    });

    test('fetchLyrics forwards songId and storefront', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(platform.methodChannel, (call) async {
        calls.add(call);
        return '<tt xml:lang="en"><body><div><p begin="00:01.500" end="00:04.000">Hello</p></div></body></tt>';
      });
      final ttml = await platform.fetchLyrics('12345', storefront: 'us');
      expect(calls.single.method, 'fetchLyrics');
      expect(calls.single.arguments, {'songId': '12345', 'storefront': 'us'});
      expect(ttml, contains('Hello'));
    });
  });

  group('parseAppleMusicTtml', () {
    test('parses syllable-level TTML with spans and xml:lang', () {
      const sample = '''
<tt xmlns="http://www.w3.org/ns/ttml" xml:lang="en-US">
  <body>
    <div>
      <p begin="00:01.250" end="00:03.500">
        <span begin="00:01.250" end="00:02.000">Hello </span>
        <span begin="00:02.000" end="00:03.500">world &amp; friends</span>
      </p>
      <p begin="12.5s" end="15s">Second line</p>
    </div>
  </body>
</tt>
''';
      final lyrics = parseAppleMusicTtml(sample);
      expect(lyrics.synced, isTrue);
      expect(lyrics.language, 'en-US');
      expect(lyrics.lines, hasLength(2));
      expect(lyrics.lines[0].begin, const Duration(milliseconds: 1250));
      expect(lyrics.lines[0].text, 'Hello world & friends');
      expect(lyrics.lines[0].spans, hasLength(2));
      expect(lyrics.lines[0].spans[0].text, 'Hello ');
      expect(lyrics.lines[1].begin, const Duration(milliseconds: 12500));
      expect(lyrics.lines[1].text, 'Second line');
    });

    test('returns empty for blank or lyric-less XML', () {
      expect(parseAppleMusicTtml('').isEmpty, isTrue);
      expect(parseAppleMusicTtml('<tt><body></body></tt>').isEmpty, isTrue);
    });
  });
}
