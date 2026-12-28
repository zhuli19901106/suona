/// 音频增强预设：全局增益 + 均衡器 + 混响。
///
/// 这些参数在设置中持久化，并通过 libmpv 的 `af` 属性生效。均衡器使用
/// FFmpeg 的 `equalizer` 滤镜，混响使用 `aecho` 滤镜（均经 `lavfi` 包装）。
library;

const int kMinGainPercent = 10;
const int kMaxGainPercent = 500;
const int kDefaultGainPercent = 100;

int clampGainPercent(num value) =>
    value.round().clamp(kMinGainPercent, kMaxGainPercent);

enum EqualizerPreset { off, pop, rock, classical, vocal, bass }

extension EqualizerPresetX on EqualizerPreset {
  String get label => switch (this) {
    EqualizerPreset.off => '关闭',
    EqualizerPreset.pop => '流行',
    EqualizerPreset.rock => '摇滚',
    EqualizerPreset.classical => '古典',
    EqualizerPreset.vocal => '人声',
    EqualizerPreset.bass => '重低音',
  };

  /// 五个频段（100Hz / 400Hz / 1kHz / 4kHz / 10kHz）的增益，单位 dB。
  List<double> get gains => switch (this) {
    EqualizerPreset.off => const <double>[0, 0, 0, 0, 0],
    EqualizerPreset.pop => const <double>[-1, 2, 4, 2, -1],
    EqualizerPreset.rock => const <double>[4, 2, -1, 2, 4],
    EqualizerPreset.classical => const <double>[4, 2, -2, 2, 4],
    EqualizerPreset.vocal => const <double>[-3, 0, 4, 3, 0],
    EqualizerPreset.bass => const <double>[6, 4, 0, 0, 0],
  };
}

enum ReverbPreset { off, smallRoom, mediumRoom, hall }

extension ReverbPresetX on ReverbPreset {
  String get label => switch (this) {
    ReverbPreset.off => '关闭',
    ReverbPreset.smallRoom => '小房间',
    ReverbPreset.mediumRoom => '中等房间',
    ReverbPreset.hall => '大厅',
  };

  /// FFmpeg `aecho` 参数：in_gain:out_gain:delays|...:decays|...
  String? get aecho => switch (this) {
    ReverbPreset.off => null,
    ReverbPreset.smallRoom => '0.8:0.7:15|25:0.28|0.18',
    ReverbPreset.mediumRoom => '0.8:0.8:40|70:0.32|0.22',
    ReverbPreset.hall => '0.8:0.85:80|140|240:0.36|0.26|0.18',
  };
}

const List<double> _kEqFrequencies = <double>[100, 400, 1000, 4000, 10000];

/// 生成传给 mpv `af` 属性的滤镜链；无效果时返回空串（清空滤镜链）。
String buildAudioFilterChain({
  EqualizerPreset equalizer = EqualizerPreset.off,
  ReverbPreset reverb = ReverbPreset.off,
}) {
  final filters = <String>[];
  final gains = equalizer.gains;
  for (var i = 0; i < _kEqFrequencies.length; i++) {
    final g = gains[i];
    if (g.abs() < 0.01) continue;
    final f = _kEqFrequencies[i].toStringAsFixed(0);
    final gs = g.toStringAsFixed(1);
    filters.add('equalizer=f=$f:t=q:w=1:g=$gs');
  }
  final echo = reverb.aecho;
  if (echo != null) filters.add('aecho=$echo');
  if (filters.isEmpty) return '';
  return 'lavfi=[${filters.join(',')}]';
}
