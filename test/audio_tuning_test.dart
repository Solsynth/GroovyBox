import 'package:flutter_test/flutter_test.dart';
import 'package:groovy_box/core/app.dart';
import 'package:groovy_box/player/audio_tuning.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('a flat curve installs no filter at all', () {
    expect(equalizerFilterChain(kFlatEqualizerGains), isNull);
    expect(
      equalizerFilterChain(List<double>.filled(kEqualizerBandCount, 0.05)),
      isNull,
    );
  });

  test('the chain names every lifted band and skips flat neighbours', () {
    final chain = equalizerFilterChain(const [6, 0, 0, 0, 0, 0, 0, 0, 0, -4]);
    expect(chain, isNotNull);
    expect(chain, contains('equalizer=f=31:t=o:w=1:g=6.0'));
    expect(chain, contains('equalizer=f=16000:t=o:w=1:g=-4.0'));
    expect(chain, isNot(contains('f=62')));
    expect(chain, startsWith('lavfi=['));
    expect(chain, endsWith(']'));
  });

  test('presets have one gain for every slider', () {
    for (final preset in kEqualizerPresets.keys) {
      expect(
        kEqualizerPresets[preset]!.length,
        kEqualizerBandCount,
        reason: '$preset',
      );
    }
  });

  test('the tuning document persists and clamps its values', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final container = ProviderContainer(
      overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
    );
    addTearDown(container.dispose);

    final tuning = container.read(playerTuningControllerProvider);
    expect(tuning.seamless, isTrue);
    expect(tuning.crossfadeSeconds, 0);
    expect(tuning.equalizerPreset, EqualizerPreset.flat);

    final notifier = container.read(playerTuningControllerProvider.notifier);
    await notifier.setCrossfade(3.4);
    await notifier.setBalance(-4);
    await notifier.setEqualizerGain(0, 30);

    final changed = container.read(playerTuningControllerProvider);
    expect(changed.crossfadeSeconds, 3.5);
    expect(changed.balance, -1);
    expect(changed.equalizerPreset, EqualizerPreset.custom);
    expect(changed.equalizerGains.first, 12);
    expect(prefs.getDouble('app_crossfade_seconds'), 3.5);
    expect(prefs.getDouble('app_audio_balance'), -1);

    await notifier.setEqualizerPreset(EqualizerPreset.rock);
    final rocked = container.read(playerTuningControllerProvider);
    expect(rocked.equalizerPreset, EqualizerPreset.rock);
    expect(rocked.equalizerGains, equalizerGainsFor(EqualizerPreset.rock));
    expect(prefs.getString('app_equalizer_preset'), 'rock');
  });
}
