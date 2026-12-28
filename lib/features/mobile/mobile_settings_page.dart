import 'package:material_ui/material_ui.dart';

import '../../app/theme/suona_theme.dart';
import '../../core/models/app_settings.dart';
import '../../core/models/playback.dart';
import '../../data/settings/settings_controller.dart';
import '../../playback/playback_service.dart';
import '../settings/audio_controls.dart';

/// 移动端设置页：播放/音频/画面/外观/数据/关于。
///
/// 直接读写共享的 [SettingsController]（settings.json），会影响播放服务的选项会立即同步到
/// [PlaybackService]。
class MobileSettingsPage extends StatelessWidget {
  const MobileSettingsPage({
    super.key,
    required this.playback,
    required this.settings,
  });

  final PlaybackService playback;
  final SettingsController settings;

  void _applyPlaybackOptions() {
    final s = settings.settings;
    playback
      ..resumeEnabled = s.playback.resumeEnabled
      ..skipInvalid = s.playback.skipInvalid
      ..rememberSpeed = s.playback.rememberSpeed
      ..setHardwareAcceleration(s.video.hwAccel);
    playback.setGainPercent(s.audio.gainPercent);
    playback.setEqualizerPreset(s.audio.equalizerPreset);
    playback.setReverbPreset(s.audio.reverbPreset);
  }

  void _toast(BuildContext context, String message) {
    ScaffoldMessenger.of(context)
      ..removeCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
      );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: settings,
      builder: (context, _) {
        final c = SuonaColors.of(context);
        final s = settings.settings;
        final g = s.general;
        final p = s.playback;
        final a = s.audio;
        final v = s.video;
        final l = s.list;
        return Scaffold(
          backgroundColor: c.bg,
          appBar: AppBar(
            backgroundColor: c.surface,
            foregroundColor: c.textPrimary,
            elevation: 0,
            scrolledUnderElevation: 0,
            title: Text(
              '设置',
              style: TextStyle(
                color: c.textPrimary,
                fontSize: 20,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          body: ListView(
            padding: const EdgeInsets.only(bottom: 28),
            children: [
              _section(c, '外观'),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
                child: SizedBox(
                  width: double.infinity,
                  child: SegmentedButton<ThemeModeSetting>(
                    showSelectedIcon: false,
                    segments: const <ButtonSegment<ThemeModeSetting>>[
                      ButtonSegment<ThemeModeSetting>(
                        value: ThemeModeSetting.system,
                        label: Text('跟随系统'),
                      ),
                      ButtonSegment<ThemeModeSetting>(
                        value: ThemeModeSetting.light,
                        label: Text('浅色'),
                      ),
                      ButtonSegment<ThemeModeSetting>(
                        value: ThemeModeSetting.dark,
                        label: Text('深色'),
                      ),
                    ],
                    selected: <ThemeModeSetting>{g.themeMode},
                    onSelectionChanged: (values) {
                      settings.update(
                        (cur) => cur.copyWith(
                          general: cur.general.copyWith(
                            themeMode: values.first,
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),
              _section(c, '播放'),
              SwitchListTile(
                title: const Text('记住播放进度'),
                subtitle: const Text('再次打开同一媒体时从上次位置继续'),
                value: p.resumeEnabled,
                onChanged: (value) {
                  settings.update(
                    (cur) => cur.copyWith(
                      playback: cur.playback.copyWith(resumeEnabled: value),
                    ),
                  );
                  _applyPlaybackOptions();
                },
              ),
              SwitchListTile(
                title: const Text('跳过无法播放的文件'),
                subtitle: const Text('自动播放中遇到损坏或缺失文件时尝试下一项'),
                value: p.skipInvalid,
                onChanged: (value) {
                  settings.update(
                    (cur) => cur.copyWith(
                      playback: cur.playback.copyWith(skipInvalid: value),
                    ),
                  );
                  _applyPlaybackOptions();
                },
              ),
              SwitchListTile(
                title: const Text('记住倍速'),
                subtitle: const Text('同一类型媒体之间保留上次播放倍速'),
                value: p.rememberSpeed,
                onChanged: (value) {
                  settings.update(
                    (cur) => cur.copyWith(
                      playback: cur.playback.copyWith(rememberSpeed: value),
                    ),
                  );
                  _applyPlaybackOptions();
                },
              ),
              ListTile(
                title: const Text('默认播放模式'),
                subtitle: const Text('下次启动时生效；播放页右上角可随时切换'),
                trailing: DropdownButton<PlayMode>(
                  value: p.defaultMode,
                  underline: const SizedBox.shrink(),
                  items: <DropdownMenuItem<PlayMode>>[
                    for (final mode in PlayMode.values)
                      DropdownMenuItem<PlayMode>(
                        value: mode,
                        child: Text(mode.label),
                      ),
                  ],
                  onChanged: (mode) {
                    if (mode == null) return;
                    settings.update(
                      (cur) => cur.copyWith(
                        playback: cur.playback.copyWith(defaultMode: mode),
                      ),
                    );
                  },
                ),
              ),
              _section(c, '音频'),
              SwitchListTile(
                title: const Text('拔出耳机时暂停'),
                subtitle: const Text('有线耳机或蓝牙音频断开时自动暂停播放'),
                value: a.pauseOnHeadphoneUnplug,
                onChanged: (value) {
                  settings.update(
                    (cur) => cur.copyWith(
                      audio: cur.audio.copyWith(pauseOnHeadphoneUnplug: value),
                    ),
                  );
                },
              ),
              SwitchListTile(
                title: const Text('通话/会议结束后恢复播放'),
                subtitle: const Text('检测到电话、语音/视频通话或会议时暂停，结束后自动继续'),
                value: a.resumeOnInterruption,
                onChanged: (value) {
                  settings.update(
                    (cur) => cur.copyWith(
                      audio: cur.audio.copyWith(resumeOnInterruption: value),
                    ),
                  );
                },
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                child: GainControlPanel(
                  playback: playback,
                  settings: settings,
                ),
              ),
              const Divider(height: 24),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                child: AudioEffectsPanel(
                  playback: playback,
                  settings: settings,
                ),
              ),
              _section(c, '画面'),
              SwitchListTile(
                title: const Text('硬件加速解码'),
                subtitle: const Text('下次打开视频时生效；若画面异常可尝试关闭'),
                value: v.hwAccel,
                onChanged: (value) {
                  settings.update(
                    (cur) =>
                        cur.copyWith(video: cur.video.copyWith(hwAccel: value)),
                  );
                  _applyPlaybackOptions();
                },
              ),
              _section(c, '图片'),
              ListTile(
                title: Text('幻灯片间隔（${l.slideshowIntervalSeconds} 秒）'),
                subtitle: const Text('每张图片停留 1–10 秒'),
                trailing: SizedBox(
                  width: 150,
                  child: Slider(
                    value: l.slideshowIntervalSeconds.toDouble().clamp(1, 10),
                    min: 1,
                    max: 10,
                    divisions: 9,
                    label: '${l.slideshowIntervalSeconds} 秒',
                    onChanged: (value) => settings.update(
                      (cur) => cur.copyWith(
                        list: cur.list.copyWith(
                          slideshowIntervalSeconds: value.round().clamp(1, 10),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              ListTile(
                title: const Text('幻灯片切换效果'),
                subtitle: const Text('无 = 立即切换；淡入淡出 = 平滑过渡'),
                trailing: DropdownButton<SlideshowTransition>(
                  value: l.slideshowTransition,
                  underline: const SizedBox.shrink(),
                  items: const <DropdownMenuItem<SlideshowTransition>>[
                    DropdownMenuItem<SlideshowTransition>(
                      value: SlideshowTransition.none,
                      child: Text('无'),
                    ),
                    DropdownMenuItem<SlideshowTransition>(
                      value: SlideshowTransition.fade,
                      child: Text('淡入淡出'),
                    ),
                  ],
                  onChanged: (value) {
                    if (value == null) return;
                    settings.update(
                      (cur) => cur.copyWith(
                        list: cur.list.copyWith(slideshowTransition: value),
                      ),
                    );
                  },
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Text(
                  '在图片查看器点击顶部幻灯片按钮开始放映；放映时单击画面即可停止并停留在当前图片。',
                  style: TextStyle(
                    color: c.textTertiary,
                    fontSize: 12,
                    height: 1.4,
                  ),
                ),
              ),
              _section(c, '数据'),
              ListTile(
                title: const Text('清空全部播放记录'),
                subtitle: const Text('清除历史记录与续播位置（不影响播放列表）'),
                onTap: () => _confirmClearHistory(context),
              ),
              ListTile(
                title: const Text('恢复默认设置'),
                subtitle: const Text('所有设置项回到初始值'),
                onTap: () => _confirmReset(context),
              ),
              _section(c, '关于'),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 6, 16, 4),
                child: Row(
                  children: [
                    Image.asset(
                      'assets/branding/suona_glyph_512.png',
                      width: 40,
                      height: 40,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Suona 0.1.1',
                            style: TextStyle(
                              color: c.textPrimary,
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '轻量级本地多媒体播放器',
                            style: TextStyle(
                              color: c.textTertiary,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _section(SuonaColors c, String title) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 4),
      child: Text(
        title,
        style: TextStyle(
          color: c.accent,
          fontSize: 12.5,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.3,
        ),
      ),
    );
  }

  Future<void> _confirmClearHistory(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('清空全部播放记录？'),
        content: const Text('将删除历史记录与所有续播位置，无法恢复。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('清空'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await playback.progress.clearAll();
    if (context.mounted) _toast(context, '已清空播放记录');
  }

  Future<void> _confirmReset(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('恢复默认设置？'),
        content: const Text('所有设置项将回到初始值（播放记录、播放列表不受影响）。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('恢复默认'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await settings.resetAll();
    _applyPlaybackOptions();
    if (context.mounted) _toast(context, '已恢复默认设置');
  }
}
