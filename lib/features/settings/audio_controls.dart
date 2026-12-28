import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../app/theme/suona_theme.dart';
import '../../core/models/audio_effects.dart';
import '../../data/settings/settings_controller.dart';
import '../../playback/playback_service.dart';

void applyGainPercent(
  SettingsController settings,
  PlaybackService playback,
  int percent,
) {
  final value = clampGainPercent(percent);
  if (settings.settings.audio.gainPercent != value) {
    settings.update(
      (s) => s.copyWith(audio: s.audio.copyWith(gainPercent: value)),
    );
  }
  unawaited(playback.setGainPercent(value));
}

void applyEqualizerPreset(
  SettingsController settings,
  PlaybackService playback,
  EqualizerPreset preset,
) {
  if (settings.settings.audio.equalizerPreset != preset) {
    settings.update(
      (s) => s.copyWith(audio: s.audio.copyWith(equalizerPreset: preset)),
    );
  }
  unawaited(playback.setEqualizerPreset(preset));
}

void applyReverbPreset(
  SettingsController settings,
  PlaybackService playback,
  ReverbPreset preset,
) {
  if (settings.settings.audio.reverbPreset != preset) {
    settings.update(
      (s) => s.copyWith(audio: s.audio.copyWith(reverbPreset: preset)),
    );
  }
  unawaited(playback.setReverbPreset(preset));
}

/// 全局增益调节面板：10%–500%，默认 100%。桌面弹窗与移动端底部弹层共用。
class GainControlPanel extends StatelessWidget {
  const GainControlPanel({
    super.key,
    required this.playback,
    required this.settings,
  });

  final PlaybackService playback;
  final SettingsController settings;

  @override
  Widget build(BuildContext context) {
    final c = SuonaColors.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge(<Listenable>[settings, playback]),
      builder: (context, _) {
        final gain = settings.settings.audio.gainPercent.clamp(
          kMinGainPercent,
          kMaxGainPercent,
        );
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.equalizer_rounded, size: 18, color: c.accent),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '全局增益',
                    style: TextStyle(
                      color: c.textPrimary,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                Text(
                  '$gain%',
                  style: TextStyle(
                    color: c.accent,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    fontFeatures: const <FontFeature>[
                      FontFeature.tabularFigures(),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Slider(
              value: gain.toDouble(),
              min: kMinGainPercent.toDouble(),
              max: kMaxGainPercent.toDouble(),
              divisions: 98,
              label: '$gain%',
              onChanged: (v) => applyGainPercent(
                settings,
                playback,
                v.round(),
              ),
            ),
            Row(
              children: [
                Text(
                  '$kMinGainPercent%',
                  style: TextStyle(color: c.textTertiary, fontSize: 11),
                ),
                const Spacer(),
                Text(
                  '默认 100%',
                  style: TextStyle(color: c.textTertiary, fontSize: 11),
                ),
                const Spacer(),
                Text(
                  '$kMaxGainPercent%',
                  style: TextStyle(color: c.textTertiary, fontSize: 11),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: <int>[50, 100, 150, 200, 300, 500]
                  .map(
                    (p) => ChoiceChip(
                      label: Text('$p%'),
                      selected: gain == p,
                      visualDensity: VisualDensity.compact,
                      onSelected: (_) =>
                          applyGainPercent(settings, playback, p),
                    ),
                  )
                  .toList(growable: false),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                TextButton.icon(
                  onPressed: gain <= kMinGainPercent
                      ? null
                      : () => applyGainPercent(settings, playback, gain - 10),
                  icon: const Icon(Icons.remove_rounded, size: 16),
                  label: const Text('10%'),
                ),
                const Spacer(),
                TextButton.icon(
                  onPressed: gain >= kMaxGainPercent
                      ? null
                      : () => applyGainPercent(settings, playback, gain + 10),
                  icon: const Icon(Icons.add_rounded, size: 16),
                  label: const Text('10%'),
                ),
              ],
            ),
            Text(
              '全局生效：实际输出音量 = 音量 × 全局增益。适合整体偏小的曲目或设备。',
              style: TextStyle(
                color: c.textTertiary,
                fontSize: 11.5,
                height: 1.4,
              ),
            ),
          ],
        );
      },
    );
  }
}

/// 均衡器 + 混响预设面板。
class AudioEffectsPanel extends StatelessWidget {
  const AudioEffectsPanel({
    super.key,
    required this.playback,
    required this.settings,
  });

  final PlaybackService playback;
  final SettingsController settings;

  @override
  Widget build(BuildContext context) {
    final c = SuonaColors.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge(<Listenable>[settings, playback]),
      builder: (context, _) {
        final audio = settings.settings.audio;
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '均衡器',
                    style: TextStyle(color: c.textPrimary, fontSize: 13.5),
                  ),
                ),
                DropdownButton<EqualizerPreset>(
                  value: audio.equalizerPreset,
                  dropdownColor: c.surfaceElevated,
                  style: TextStyle(color: c.textPrimary, fontSize: 13),
                  underline: const SizedBox.shrink(),
                  items: EqualizerPreset.values
                      .map(
                        (p) => DropdownMenuItem<EqualizerPreset>(
                          value: p,
                          child: Text(p.label),
                        ),
                      )
                      .toList(growable: false),
                  onChanged: (v) {
                    if (v != null) {
                      applyEqualizerPreset(settings, playback, v);
                    }
                  },
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.only(top: 2, bottom: 8),
              child: Text(
                '调整低中高频比例；重低音会明显增强 100Hz/400Hz。',
                style: TextStyle(color: c.textTertiary, fontSize: 11.5),
              ),
            ),
            Row(
              children: [
                Expanded(
                  child: Text(
                    '混响',
                    style: TextStyle(color: c.textPrimary, fontSize: 13.5),
                  ),
                ),
                DropdownButton<ReverbPreset>(
                  value: audio.reverbPreset,
                  dropdownColor: c.surfaceElevated,
                  style: TextStyle(color: c.textPrimary, fontSize: 13),
                  underline: const SizedBox.shrink(),
                  items: ReverbPreset.values
                      .map(
                        (p) => DropdownMenuItem<ReverbPreset>(
                          value: p,
                          child: Text(p.label),
                        ),
                      )
                      .toList(growable: false),
                  onChanged: (v) {
                    if (v != null) {
                      applyReverbPreset(settings, playback, v);
                    }
                  },
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                '模拟房间回声效果；与均衡器可叠加使用。',
                style: TextStyle(color: c.textTertiary, fontSize: 11.5),
              ),
            ),
          ],
        );
      },
    );
  }
}

Widget _sheetFrame(
  BuildContext context, {
  required String title,
  required Widget child,
}) {
  final c = SuonaColors.of(context);
  return SafeArea(
    top: false,
    child: Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        10,
        20,
        20 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: Container(
              width: 36,
              height: 4,
              decoration: BoxDecoration(
                color: c.border,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    color: c.textPrimary,
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              IconButton(
                tooltip: '关闭',
                onPressed: () => Navigator.of(context).pop(),
                icon: Icon(Icons.close_rounded, color: c.textSecondary),
              ),
            ],
          ),
          const SizedBox(height: 4),
          child,
        ],
      ),
    ),
  );
}

Future<void> showGainDialog(
  BuildContext context, {
  required PlaybackService playback,
  required SettingsController settings,
}) {
  final c = SuonaColors.of(context);
  return showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: c.surfaceElevated,
      title: const Text('音量增益'),
      content: SizedBox(
        width: 360,
        child: SingleChildScrollView(
          child: GainControlPanel(playback: playback, settings: settings),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(),
          child: const Text('完成'),
        ),
      ],
    ),
  );
}

Future<void> showGainSheet(
  BuildContext context, {
  required PlaybackService playback,
  required SettingsController settings,
}) {
  final c = SuonaColors.of(context);
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: c.surfaceElevated,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
    ),
    builder: (ctx) => _sheetFrame(
      ctx,
      title: '音量增益',
      child: SingleChildScrollView(
        child: GainControlPanel(playback: playback, settings: settings),
      ),
    ),
  );
}

Future<void> showAudioEffectsSheet(
  BuildContext context, {
  required PlaybackService playback,
  required SettingsController settings,
}) {
  final c = SuonaColors.of(context);
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: c.surfaceElevated,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
    ),
    builder: (ctx) => _sheetFrame(
      ctx,
      title: '音效',
      child: SingleChildScrollView(
        child: AudioEffectsPanel(playback: playback, settings: settings),
      ),
    ),
  );
}
