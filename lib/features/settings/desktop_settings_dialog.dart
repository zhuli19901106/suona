import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme/suona_theme.dart';
import '../../core/models/app_settings.dart';
import '../../core/models/playback.dart';
import '../../data/settings/settings_controller.dart';
import '../../playback/playback_service.dart';
import '../video_player/subtitle_style.dart';
import 'audio_controls.dart';
import 'hotkey_settings_dialog.dart';

/// 设置弹窗的侧栏分类（打开时可直接定位到某一页，例如菜单里的“关于”）。
enum SettingsTab {
  appearance,
  hotkeys,
  playback,
  audio,
  subtitles,
  images,
  video,
  screenshot,
  window,
  tray,
  data,
  about,
}

/// 桌面端设置弹窗（左侧逐项分类 + 右侧可滚动内容）。
///
/// 每个控件都直接读写 [SettingsController]；修改即时生效并防抖写盘。
/// “快捷键”标签页直接内嵌 [HotkeyEditor] 完整列表，不再藏进二级“自定义”弹窗。
class DesktopSettingsDialog extends StatefulWidget {
  const DesktopSettingsDialog({
    super.key,
    required this.settings,
    required this.playback,
    this.initialTab = SettingsTab.appearance,
  });

  final SettingsController settings;
  final PlaybackService playback;
  final SettingsTab initialTab;

  @override
  State<DesktopSettingsDialog> createState() => _DesktopSettingsDialogState();
}

class _DesktopSettingsDialogState extends State<DesktopSettingsDialog> {
  late SettingsTab _tab = widget.initialTab;
  bool _pickingDir = false;

  SettingsController get _settings => widget.settings;
  PlaybackService get _pb => widget.playback;

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)
      ?..removeCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(msg),
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 2),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final c = SuonaColors.of(context);
    return Dialog(
      backgroundColor: c.surfaceElevated,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 800, maxHeight: 640),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _buildNav(c),
            Flexible(
              child: AnimatedBuilder(
                animation: _settings,
                builder: (context, _) {
                  final s = _settings.settings;
                  return Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, 14, 8, 10),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    _tabTitle(_tab),
                                    style: TextStyle(
                                      color: c.textPrimary,
                                      fontSize: 16,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    _tabSubtitle(_tab),
                                    style: TextStyle(
                                      color: c.textTertiary,
                                      fontSize: 11.5,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            IconButton(
                              tooltip: '关闭',
                              onPressed: () => Navigator.of(context).pop(),
                              icon: Icon(
                                Icons.close_rounded,
                                color: c.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Divider(height: 1, color: c.border),
                      Flexible(
                        child: _tab == SettingsTab.hotkeys
                            ? HotkeyEditor(settings: _settings)
                            : ListView(
                                shrinkWrap: true,
                                padding: const EdgeInsets.fromLTRB(
                                  20,
                                  10,
                                  20,
                                  18,
                                ),
                                children: _buildTabContent(c, s),
                              ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _tabTitle(SettingsTab tab) => switch (tab) {
    SettingsTab.appearance => '外观',
    SettingsTab.hotkeys => '快捷键',
    SettingsTab.playback => '播放',
    SettingsTab.audio => '声音',
    SettingsTab.subtitles => '字幕',
    SettingsTab.images => '图片',
    SettingsTab.video => '画面',
    SettingsTab.screenshot => '截图',
    SettingsTab.window => '窗口',
    SettingsTab.tray => '托盘',
    SettingsTab.data => '数据',
    SettingsTab.about => '关于',
  };

  String _tabSubtitle(SettingsTab tab) => switch (tab) {
    SettingsTab.hotkeys => '点击“录制”后按下新组合键（Esc 取消）；同一作用域内冲突会提示替换',
    SettingsTab.about => '应用信息',
    _ => '修改即时生效并自动保存',
  };

  Widget _buildNav(SuonaColors c) {
    Widget item(SettingsTab tab, IconData icon, String label) {
      final selected = _tab == tab;
      return InkWell(
        onTap: () => setState(() => _tab = tab),
        child: Container(
          height: 36,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          color: selected
              ? c.accentContainer.withValues(alpha: 0.5)
              : Colors.transparent,
          child: Row(
            children: [
              Icon(
                icon,
                size: 17,
                color: selected ? c.accent : c.textSecondary,
              ),
              const SizedBox(width: 8),
              Text(
                label,
                style: TextStyle(
                  color: selected ? c.accent : c.textPrimary,
                  fontSize: 13,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Container(
      width: 140,
      decoration: BoxDecoration(
        border: Border(right: BorderSide(color: c.border)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 12, 10),
            child: Row(
              children: [
                Image.asset(
                  'assets/branding/suona_glyph_512.png',
                  width: 22,
                  height: 22,
                ),
                const SizedBox(width: 8),
                Text(
                  '设置',
                  style: TextStyle(
                    color: c.textPrimary,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
          item(SettingsTab.appearance, Icons.palette_rounded, '外观'),
          item(SettingsTab.hotkeys, Icons.keyboard_rounded, '快捷键'),
          item(SettingsTab.playback, Icons.play_circle_outline_rounded, '播放'),
          item(SettingsTab.audio, Icons.graphic_eq_rounded, '声音'),
          item(SettingsTab.subtitles, Icons.subtitles_rounded, '字幕'),
          item(SettingsTab.images, Icons.image_outlined, '图片'),
          item(SettingsTab.video, Icons.movie_filter_rounded, '画面'),
          item(SettingsTab.screenshot, Icons.photo_camera_outlined, '截图'),
          item(SettingsTab.window, Icons.desktop_windows_rounded, '窗口'),
          item(SettingsTab.tray, Icons.inbox_rounded, '托盘'),
          item(SettingsTab.data, Icons.storage_rounded, '数据'),
          item(SettingsTab.about, Icons.info_outline_rounded, '关于'),
        ],
      ),
    );
  }

  List<Widget> _buildTabContent(SuonaColors c, AppSettings s) {
    switch (_tab) {
      case SettingsTab.appearance:
        return _appearanceTab(c, s);
      case SettingsTab.hotkeys:
        return const <Widget>[];
      case SettingsTab.playback:
        return _playbackTab(c, s);
      case SettingsTab.audio:
        return _audioTab(c, s);
      case SettingsTab.subtitles:
        return _subtitlesTab(c, s);
      case SettingsTab.images:
        return _imagesTab(c, s);
      case SettingsTab.video:
        return _videoTab(c, s);
      case SettingsTab.screenshot:
        return _screenshotTab(c, s);
      case SettingsTab.window:
        return _windowTab(c, s);
      case SettingsTab.tray:
        return _trayTab(c, s);
      case SettingsTab.data:
        return _dataTab(c);
      case SettingsTab.about:
        return _aboutTab(c);
    }
  }

  // ───────────────────────── 外观 ─────────────────────────

  List<Widget> _appearanceTab(SuonaColors c, AppSettings s) {
    return [
      _row(
        c,
        '主题',
        DropdownButton<ThemeModeSetting>(
          value: s.general.themeMode,
          dropdownColor: c.surfaceElevated,
          style: TextStyle(color: c.textPrimary, fontSize: 13),
          underline: const SizedBox.shrink(),
          items: ThemeModeSetting.values
              .map(
                (m) => DropdownMenuItem<ThemeModeSetting>(
                  value: m,
                  child: Text(switch (m) {
                    ThemeModeSetting.system => '跟随系统',
                    ThemeModeSetting.light => '浅色',
                    ThemeModeSetting.dark => '深色',
                  }),
                ),
              )
              .toList(),
          onChanged: (value) {
            if (value == null) return;
            _settings.update(
              (s) => s.copyWith(general: s.general.copyWith(themeMode: value)),
            );
          },
        ),
        hint: '深色 / 浅色 / 跟随系统；Windows 默认深色',
      ),
    ];
  }

  // ───────────────────────── 播放 ─────────────────────────

  List<Widget> _playbackTab(SuonaColors c, AppSettings s) {
    final p = s.playback;
    final g = s.general;
    return [
      _row(
        c,
        '默认播放模式',
        DropdownButton<PlayMode>(
          value: p.defaultMode,
          dropdownColor: c.surfaceElevated,
          style: TextStyle(color: c.textPrimary, fontSize: 13),
          underline: const SizedBox.shrink(),
          items: PlayMode.values
              .map(
                (m) =>
                    DropdownMenuItem<PlayMode>(value: m, child: Text(m.label)),
              )
              .toList(),
          onChanged: (value) {
            if (value == null) return;
            _settings.update(
              (s) =>
                  s.copyWith(playback: s.playback.copyWith(defaultMode: value)),
            );
            if (_pb.state.queue.isEmpty) _pb.setMode(value);
          },
        ),
      ),
      _switch(
        c,
        '自动跳过无法播放的文件',
        '播放队列遇到损坏或缺失文件时自动尝试下一条',
        p.skipInvalid,
        (v) => _settings.update(
          (s) => s.copyWith(playback: s.playback.copyWith(skipInvalid: v)),
        ),
      ),
      _switch(
        c,
        '记住播放位置并续播',
        '再次打开同一媒体时从上次停止处继续',
        p.resumeEnabled,
        (v) => _settings.update(
          (s) => s.copyWith(playback: s.playback.copyWith(resumeEnabled: v)),
        ),
      ),
      _switch(
        c,
        '同类型切歌保持播放速度',
        '关闭时每次切换媒体都恢复 1.0×',
        p.rememberSpeed,
        (v) => _settings.update(
          (s) => s.copyWith(playback: s.playback.copyWith(rememberSpeed: v)),
        ),
      ),
      const SizedBox(height: 6),
      Divider(height: 1, color: c.border),
      const SizedBox(height: 6),
      _switch(
        c,
        '启动时恢复上次播放队列',
        '关闭后每次启动都是干净的空队列（播放历史与记忆的续播位置仍保留）',
        g.restoreLastSession,
        (v) => _settings.update(
          (s) => s.copyWith(general: s.general.copyWith(restoreLastSession: v)),
        ),
      ),
      _switch(
        c,
        '启动后自动播放',
        '启动恢复队列后若处于暂停状态则自动开始播放（下次启动生效）',
        g.startupAutoPlay,
        (v) => _settings.update(
          (s) => s.copyWith(general: s.general.copyWith(startupAutoPlay: v)),
        ),
      ),
    ];
  }

  // ───────────────────────── 声音 ─────────────────────────

  List<Widget> _audioTab(SuonaColors c, AppSettings s) {
    final a = s.audio;
    return [
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: GainControlPanel(playback: _pb, settings: _settings),
      ),
      const SizedBox(height: 8),
      Divider(height: 1, color: c.border),
      const SizedBox(height: 10),
      AudioEffectsPanel(playback: _pb, settings: _settings),
      const SizedBox(height: 10),
      Divider(height: 1, color: c.border),
      const SizedBox(height: 4),
      _switch(
        c,
        '拔出耳机时暂停',
        '有线耳机或蓝牙音频断开时自动暂停播放',
        a.pauseOnHeadphoneUnplug,
        (v) => _settings.update(
          (s) => s.copyWith(
            audio: s.audio.copyWith(pauseOnHeadphoneUnplug: v),
          ),
        ),
      ),
      _switch(
        c,
        '通话/会议结束后恢复播放',
        '检测到电话、语音/视频通话或会议时自动暂停，结束后自动继续',
        a.resumeOnInterruption,
        (v) => _settings.update(
          (s) => s.copyWith(audio: s.audio.copyWith(resumeOnInterruption: v)),
        ),
      ),
    ];
  }

  // ───────────────────────── 字幕 ─────────────────────────

  List<Widget> _subtitlesTab(SuonaColors c, AppSettings s) {
    final sub = s.subtitle;
    final preview = subtitleViewConfigurationFor(sub).style;
    return [
      _row(
        c,
        '字幕字号',
        SegmentedButton<SubtitleSize>(
          showSelectedIcon: false,
          segments: const <ButtonSegment<SubtitleSize>>[
            ButtonSegment<SubtitleSize>(
              value: SubtitleSize.small,
              label: Text('小'),
            ),
            ButtonSegment<SubtitleSize>(
              value: SubtitleSize.medium,
              label: Text('中'),
            ),
            ButtonSegment<SubtitleSize>(
              value: SubtitleSize.large,
              label: Text('大'),
            ),
          ],
          selected: <SubtitleSize>{sub.size},
          onSelectionChanged: (v) => _settings.update(
            (s) => s.copyWith(subtitle: s.subtitle.copyWith(size: v.first)),
          ),
        ),
      ),
      _row(
        c,
        '字幕颜色',
        SegmentedButton<SubtitleColor>(
          showSelectedIcon: false,
          segments: const <ButtonSegment<SubtitleColor>>[
            ButtonSegment<SubtitleColor>(
              value: SubtitleColor.white,
              label: Text('白色'),
            ),
            ButtonSegment<SubtitleColor>(
              value: SubtitleColor.yellow,
              label: Text('黄色'),
            ),
            ButtonSegment<SubtitleColor>(
              value: SubtitleColor.green,
              label: Text('绿色'),
            ),
          ],
          selected: <SubtitleColor>{sub.color},
          onSelectionChanged: (v) => _settings.update(
            (s) => s.copyWith(subtitle: s.subtitle.copyWith(color: v.first)),
          ),
        ),
      ),
      _switch(
        c,
        '文字描边',
        '字幕文字加深色描边，亮色画面下更清晰',
        sub.outline,
        (v) => _settings.update(
          (s) => s.copyWith(subtitle: s.subtitle.copyWith(outline: v)),
        ),
      ),
      _switch(
        c,
        '半透明背景条',
        '关闭后字幕只有文字（配合描边使用）',
        sub.background,
        (v) => _settings.update(
          (s) => s.copyWith(subtitle: s.subtitle.copyWith(background: v)),
        ),
      ),
      const SizedBox(height: 6),
      Container(
        height: 72,
        decoration: BoxDecoration(
          color: const Color(0xFF101514),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: c.border),
        ),
        alignment: Alignment.center,
        child: Text(
          '字幕预览：欢迎使用 Suona',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: preview,
        ),
      ),
      const SizedBox(height: 10),
      SwitchListTile(
        dense: true,
        contentPadding: EdgeInsets.zero,
        value: s.video.autoLoadSiblingSubtitles,
        activeThumbColor: c.accent,
        title: Text(
          '自动加载同目录字幕',
          style: TextStyle(color: c.textPrimary, fontSize: 13),
        ),
        subtitle: Text(
          '打开视频时若同目录有 视频同名.srt/.ass/.ssa/.vtt 或 视频名.zh.srt 等，自动加载最匹配的一份（下次打开视频生效）',
          style: TextStyle(color: c.textTertiary, fontSize: 11.5, height: 1.35),
        ),
        onChanged: (v) => _settings.update(
          (s) =>
              s.copyWith(video: s.video.copyWith(autoLoadSiblingSubtitles: v)),
        ),
      ),
      const SizedBox(height: 4),
      Text(
        '播放底栏的“字幕/音轨”按钮可随时切换音轨、字幕轨、关闭字幕或手动加载外挂字幕。',
        style: TextStyle(color: c.textTertiary, fontSize: 11.5, height: 1.4),
      ),
    ];
  }

  // ───────────────────────── 图片 ─────────────────────────

  List<Widget> _imagesTab(SuonaColors c, AppSettings s) {
    final l = s.list;
    return [
      _row(
        c,
        '幻灯片间隔',
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 170,
              child: Slider(
                value: l.slideshowIntervalSeconds.toDouble().clamp(1, 10),
                min: 1,
                max: 10,
                divisions: 9,
                label: '${l.slideshowIntervalSeconds} 秒',
                onChanged: (v) => _settings.update(
                  (cur) => cur.copyWith(
                    list: cur.list.copyWith(
                      slideshowIntervalSeconds: v.round().clamp(1, 10),
                    ),
                  ),
                ),
              ),
            ),
            SizedBox(
              width: 40,
              child: Text(
                '${l.slideshowIntervalSeconds} 秒',
                style: TextStyle(color: c.textPrimary, fontSize: 13),
              ),
            ),
          ],
        ),
        hint: '播放幻灯片时每张图片停留的时间（1–10 秒）',
      ),
      _row(
        c,
        '切换效果',
        SegmentedButton<SlideshowTransition>(
          showSelectedIcon: false,
          segments: const <ButtonSegment<SlideshowTransition>>[
            ButtonSegment<SlideshowTransition>(
              value: SlideshowTransition.none,
              label: Text('无'),
            ),
            ButtonSegment<SlideshowTransition>(
              value: SlideshowTransition.fade,
              label: Text('淡入淡出'),
            ),
          ],
          selected: <SlideshowTransition>{l.slideshowTransition},
          onSelectionChanged: (v) => _settings.update(
            (cur) => cur.copyWith(
              list: cur.list.copyWith(slideshowTransition: v.first),
            ),
          ),
        ),
        hint: '切换图片时的过渡动画；“无”表示立即切换',
      ),
      const SizedBox(height: 10),
      Text(
        '在图片查看器中点击工具栏的幻灯片按钮或按 F5 开始放映，按 Esc 停止并停留在当前图片。',
        style: TextStyle(color: c.textTertiary, fontSize: 11.5, height: 1.4),
      ),
    ];
  }

  // ───────────────────────── 画面 ─────────────────────────

  List<Widget> _videoTab(SuonaColors c, AppSettings s) {
    final v = s.video;
    return [
      _switch(
        c,
        '视频硬件加速',
        '开启时由 GPU 负责视频画面渲染；关闭则改用软件渲染（更耗 CPU，输出上限 1080p）。下次打开视频生效。',
        v.hwAccel,
        (val) => _settings.update(
          (s) => s.copyWith(video: s.video.copyWith(hwAccel: val)),
        ),
      ),
      _switch(
        c,
        '鼠标滚轮调节音量',
        '鼠标位于视频画面上滚动滚轮时增减音量（±5）',
        v.mouseWheelVolume,
        (val) => _settings.update(
          (s) => s.copyWith(video: s.video.copyWith(mouseWheelVolume: val)),
        ),
      ),
    ];
  }

  // ───────────────────────── 截图 ─────────────────────────

  List<Widget> _screenshotTab(SuonaColors c, AppSettings s) {
    final v = s.video;
    final customDir = v.screenshotDir?.trim();
    return [
      _row(
        c,
        '截图格式',
        SegmentedButton<ScreenshotFormat>(
          showSelectedIcon: false,
          segments: const <ButtonSegment<ScreenshotFormat>>[
            ButtonSegment<ScreenshotFormat>(
              value: ScreenshotFormat.png,
              label: Text('PNG'),
            ),
            ButtonSegment<ScreenshotFormat>(
              value: ScreenshotFormat.jpeg,
              label: Text('JPEG'),
            ),
          ],
          selected: <ScreenshotFormat>{v.screenshotFormat},
          onSelectionChanged: (val) => _settings.update(
            (s) => s.copyWith(
              video: s.video.copyWith(screenshotFormat: val.first),
            ),
          ),
        ),
      ),
      _row(
        c,
        '截图保存目录',
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextButton(
              onPressed: _pickingDir ? null : _pickScreenshotDir,
              child: Text(_pickingDir ? '选择中…' : '选择…'),
            ),
            if (customDir != null && customDir.isNotEmpty)
              TextButton(
                onPressed: () => _settings.update(
                  (s) =>
                      s.copyWith(video: s.video.copyWith(screenshotDir: null)),
                ),
                child: const Text('恢复默认'),
              ),
          ],
        ),
        hint: customDir == null || customDir.isEmpty
            ? '默认：图片\\Suona\\Screenshots（按当前系统图片目录）'
            : customDir,
        hintColor: customDir == null || customDir.isEmpty
            ? c.textTertiary
            : c.textSecondary,
      ),
    ];
  }

  Future<void> _pickScreenshotDir() async {
    if (_pickingDir) return;
    setState(() => _pickingDir = true);
    try {
      final dir = await getDirectoryPath(confirmButtonText: '选择此目录');
      if (dir != null && dir.isNotEmpty) {
        _settings.update(
          (s) => s.copyWith(video: s.video.copyWith(screenshotDir: dir)),
        );
      }
    } catch (_) {
      // 取消或平台不支持目录选择时忽略
    } finally {
      if (mounted) setState(() => _pickingDir = false);
    }
  }

  // ───────────────────────── 窗口 ─────────────────────────

  List<Widget> _windowTab(SuonaColors c, AppSettings s) {
    final g = s.general;
    return [
      _switch(
        c,
        '总在最前',
        '默认关闭。开启后 Suona 窗口会始终遮挡其他程序（包括全屏视频）；仅在需要时开启，即时生效',
        g.alwaysOnTop,
        (v) => _settings.update(
          (s) => s.copyWith(general: s.general.copyWith(alwaysOnTop: v)),
        ),
      ),
      _switch(
        c,
        '记住窗口位置与大小',
        '退出时保存窗口位置、大小与最大化状态，下次启动恢复',
        g.rememberWindowBounds,
        (v) => _settings.update(
          (s) =>
              s.copyWith(general: s.general.copyWith(rememberWindowBounds: v)),
        ),
      ),
    ];
  }

  // ───────────────────────── 托盘 ─────────────────────────

  List<Widget> _trayTab(SuonaColors c, AppSettings s) {
    final g = s.general;
    return [
      _switch(
        c,
        '显示系统托盘图标',
        '可从托盘控制播放、显示窗口或退出',
        g.trayEnabled,
        (v) => _settings.update(
          (s) => s.copyWith(general: s.general.copyWith(trayEnabled: v)),
        ),
      ),
      _switch(
        c,
        '关闭窗口时最小化到托盘',
        g.trayEnabled ? '隐藏窗口并继续播放；从托盘菜单“退出 Suona”才会真正退出' : '需要先开启“显示系统托盘图标”',
        g.closeToTray && g.trayEnabled,
        g.trayEnabled
            ? (v) => _settings.update(
                (s) => s.copyWith(general: s.general.copyWith(closeToTray: v)),
              )
            : null,
      ),
    ];
  }

  // ───────────────────────── 数据 ─────────────────────────

  List<Widget> _dataTab(SuonaColors c) {
    return [
      _actionTile(
        c,
        icon: Icons.history_toggle_off_rounded,
        title: '清空全部播放记录',
        subtitle: '清除历史与续播位置（不删除播放队列与播放列表）',
        onTap: () async {
          final ok = await _confirm(
            c,
            '清空全部播放记录？',
            '将删除全部历史记录与续播位置，无法恢复。',
            '清空',
          );
          if (ok != true) return;
          await _pb.progress.clearAll();
          _toast('已清空全部播放记录');
        },
      ),
      _actionTile(
        c,
        icon: Icons.playlist_remove_rounded,
        title: '清空当前播放队列',
        subtitle: '仅移除队列，不删除文件与播放列表',
        onTap: () async {
          if (_pb.state.queue.isEmpty) {
            _toast('当前播放队列是空的');
            return;
          }
          final ok = await _confirm(
            c,
            '清空当前播放队列？',
            '将停止播放并移除队列中的全部条目，文件不会被删除。',
            '清空',
          );
          if (ok != true) return;
          await _pb.stop();
          _pb.clearQueue();
          _toast('已清空播放队列');
        },
      ),
      _actionTile(
        c,
        icon: Icons.restart_alt_rounded,
        title: '恢复默认设置',
        subtitle: '所有设置项回到初始值（播放记录、播放列表不受影响）',
        onTap: () async {
          final ok = await _confirm(
            c,
            '恢复默认设置？',
            '所有设置项将回到初始值，播放记录与播放列表不受影响。',
            '恢复默认',
          );
          if (ok != true) return;
          await _settings.resetAll();
          _toast('已恢复默认设置');
        },
      ),
    ];
  }

  // ───────────────────────── 关于 ─────────────────────────

  List<Widget> _aboutTab(SuonaColors c) {
    return [
      const SizedBox(height: 6),
      Row(
        children: [
          Image.asset(
            'assets/branding/suona_glyph_512.png',
            width: 54,
            height: 54,
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Suona 0.1.1',
                  style: TextStyle(
                    color: c.textPrimary,
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  '轻量级本地多媒体播放器',
                  style: TextStyle(color: c.textSecondary, fontSize: 12.5),
                ),
              ],
            ),
          ),
        ],
      ),
      const SizedBox(height: 18),
      Divider(height: 1, color: c.border),
      const SizedBox(height: 14),
      Text(
        'Suona 是一款轻量级的多媒体播放器，支持视频与音乐播放、图片浏览、图片编辑、播放列表及播放历史记录。',
        style: TextStyle(color: c.textSecondary, fontSize: 13, height: 1.5),
      ),
      const SizedBox(height: 8),
      Text(
        '界面简洁，操作直接，所有媒体文件均直接从本机读取播放。',
        style: TextStyle(color: c.textTertiary, fontSize: 12.5, height: 1.5),
      ),
    ];
  }

  // ───────────────────────── 通用控件 ─────────────────────────

  Widget _row(
    SuonaColors c,
    String label,
    Widget trailing, {
    String? hint,
    Color? hintColor,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(color: c.textPrimary, fontSize: 13),
                ),
                if (hint != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    hint,
                    style: TextStyle(
                      color: hintColor ?? c.textTertiary,
                      fontSize: 11.5,
                      height: 1.3,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 12),
          trailing,
        ],
      ),
    );
  }

  Widget _switch(
    SuonaColors c,
    String title,
    String subtitle,
    bool value,
    ValueChanged<bool>? onChanged,
  ) {
    return SwitchListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      value: value,
      activeThumbColor: c.accent,
      title: Text(
        title,
        style: TextStyle(
          color: onChanged == null ? c.textTertiary : c.textPrimary,
          fontSize: 13,
        ),
      ),
      subtitle: Text(
        subtitle,
        style: TextStyle(color: c.textTertiary, fontSize: 11.5, height: 1.35),
      ),
      onChanged: onChanged,
    );
  }

  Widget _actionTile(
    SuonaColors c, {
    required IconData icon,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    return ListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      leading: Icon(icon, size: 20, color: c.textSecondary),
      title: Text(title, style: TextStyle(color: c.textPrimary, fontSize: 13)),
      subtitle: Text(
        subtitle,
        style: TextStyle(color: c.textTertiary, fontSize: 11.5),
      ),
      trailing: Icon(
        Icons.chevron_right_rounded,
        size: 18,
        color: c.textTertiary,
      ),
      onTap: onTap,
    );
  }

  Future<bool?> _confirm(
    SuonaColors c,
    String title,
    String content,
    String action,
  ) {
    return showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(content),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(action),
          ),
        ],
      ),
    );
  }
}
