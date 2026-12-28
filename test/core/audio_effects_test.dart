import 'package:flutter_test/flutter_test.dart';
import 'package:suona/core/models/audio_effects.dart';

void main() {
  test('gain percent clamps to 10%-500% with default 100%', () {
    expect(clampGainPercent(100), 100);
    expect(clampGainPercent(1), 10);
    expect(clampGainPercent(9999), 500);
    expect(clampGainPercent(255.6), 256);
    expect(kDefaultGainPercent, 100);
  });

  test('audio filter chain is empty when both effects off', () {
    expect(buildAudioFilterChain(), '');
    expect(
      buildAudioFilterChain(
        equalizer: EqualizerPreset.off,
        reverb: ReverbPreset.off,
      ),
      '',
    );
  });

  test('equalizer preset builds lavfi chain with expected band gains', () {
    final chain = buildAudioFilterChain(equalizer: EqualizerPreset.rock);
    expect(chain, startsWith('lavfi=['));
    expect(chain, endsWith(']'));
    expect(chain, contains('equalizer=f=100:t=q:w=1:g=4.0'));
    expect(chain, contains('equalizer=f=1000:t=q:w=1:g=-1.0'));
    expect(chain, contains('equalizer=f=10000:t=q:w=1:g=4.0'));
    expect(chain, isNot(contains('aecho')));
  });

  test('reverb preset adds aecho and combines with equalizer', () {
    final reverbOnly = buildAudioFilterChain(reverb: ReverbPreset.smallRoom);
    expect(reverbOnly, 'lavfi=[aecho=0.8:0.7:15|25:0.28|0.18]');
    final both = buildAudioFilterChain(
      equalizer: EqualizerPreset.vocal,
      reverb: ReverbPreset.hall,
    );
    expect(both, contains('equalizer='));
    expect(both, contains('aecho=0.8:0.85:80|140|240'));
    expect(both.split('equalizer=').length - 1, greaterThanOrEqualTo(2));
  });

  test('all presets have labels', () {
    for (final p in EqualizerPreset.values) {
      expect(p.label, isNotEmpty);
    }
    for (final p in ReverbPreset.values) {
      expect(p.label, isNotEmpty);
    }
  });
}
