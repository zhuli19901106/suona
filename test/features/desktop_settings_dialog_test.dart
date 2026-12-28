import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit_video/media_kit_video.dart' as mkv;
import 'package:suona/app/theme/suona_theme.dart';
import 'package:suona/core/models/app_settings.dart';
import 'package:suona/data/settings/json_settings_store.dart';
import 'package:suona/data/settings/settings_controller.dart';
import 'package:suona/features/settings/desktop_settings_dialog.dart';
import 'package:suona/playback/playback_backend.dart';
import 'package:suona/playback/playback_service.dart';

class _SilentBackend implements PlaybackBackend {
  final StreamController<BackendEvent> _events =
      StreamController<BackendEvent>.broadcast();

  @override
  Stream<BackendEvent> get events => _events.stream;
  @override
  Duration get currentDuration => Duration.zero;
  @override
  Duration get currentPosition => Duration.zero;
  @override
  Duration get currentBuffered => Duration.zero;
  @override
  bool get currentBuffering => false;
  @override
  bool get currentPlaying => false;
  @override
  double get currentRate => 1.0;
  @override
  mkv.VideoController? get videoController => null;

  @override
  Future<void> open(String uri, {bool play = false}) async {}
  @override
  Future<void> play() async {}
  @override
  Future<void> pause() async {}
  @override
  Future<void> stop() async {}
  @override
  Future<void> seek(Duration position) async {}
  @override
  Future<void> setVolume(double volume) async {}
  @override
  Future<void> setRate(double rate) async {}
  @override
  Future<void> selectAudioTrack(String? id) async {}
  @override
  Future<void> selectSubtitleTrack(String? id) async {}
  @override
  Future<void> addExternalSubtitle(String uri, {String? title}) async {}
  @override
  Future<void> setProperty(String name, String value) async {}
  @override
  Future<void> resetPlaybackProperties() async {}
  @override
  Future<Uint8List?> screenshot({String format = 'image/png'}) async => null;
  @override
  Future<void> ensureVideoController({
    required bool hardwareAcceleration,
  }) async {}
  @override
  Future<void> dispose() async {
    await _events.close();
  }
}

void main() {
  testWidgets(
    'settings dialog splits every category and embeds the full hotkey list inline',
    (tester) async {
      final dir = Directory.systemTemp.createTempSync('suona_settings_ui_');
      final settings = SettingsController(
        store: JsonSettingsStore(File('${dir.path}/settings.json')),
        initial: AppSettings.defaults(isWindows: true),
        isWindows: true,
      );
      final backend = _SilentBackend();
      final playback = PlaybackService(backend: backend);
      addTearDown(() async {
        playback.dispose();
        await backend.dispose();
        settings.dispose();
        try {
          dir.deleteSync(recursive: true);
        } catch (_) {}
      });

      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          theme: buildSuonaTheme(Brightness.dark),
          home: Scaffold(
            body: Center(
              child: DesktopSettingsDialog(
                settings: settings,
                playback: playback,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // 左侧导航逐项拆分，不再出现“字幕与轨道 / 画面与截图 / 窗口与托盘 / 数据与关于”这类合并标签。
      for (final label in <String>[
        '外观',
        '快捷键',
        '播放',
        '声音',
        '字幕',
        '图片',
        '画面',
        '截图',
        '窗口',
        '托盘',
        '数据',
        '关于',
      ]) {
        expect(find.text(label), findsWidgets, reason: label);
      }
      expect(find.text('字幕与轨道'), findsNothing);
      expect(find.text('画面与截图'), findsNothing);
      expect(find.text('窗口与托盘'), findsNothing);
      expect(find.text('数据与关于'), findsNothing);

      // 外观页只有主题，不再把快捷键折叠成“自定义…”。
      expect(find.text('主题'), findsOneWidget);
      expect(find.text('自定义…'), findsNothing);

      await tester.tap(find.text('快捷键'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      // 快捷键列表直接内嵌展开：分组、默认键位（含新的 Ctrl+[ / Ctrl+] 与 F11）都在当前页。
      expect(find.text('打开文件'), findsOneWidget);
      expect(find.text('上一首'), findsOneWidget);
      expect(find.text('下一首'), findsOneWidget);
      expect(find.text('Ctrl+['), findsOneWidget);
      expect(find.text('Ctrl+]'), findsOneWidget);
      expect(find.text('Space'), findsOneWidget);
      expect(find.text('自定义…'), findsNothing);

      // 其他标签页各自独立承载自己的设置项。
      Future<void> expectTab(String tab, String content) async {
        await tester.tap(find.text(tab).first);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.text(content), findsOneWidget, reason: '$tab -> $content');
      }

      await expectTab('播放', '默认播放模式');
      await expectTab('声音', '全局增益');
      expect(find.text('均衡器'), findsOneWidget);
      expect(find.text('混响'), findsOneWidget);
      await expectTab('字幕', '字幕字号');
      await expectTab('图片', '幻灯片间隔');
      expect(find.text('切换效果'), findsOneWidget);
      await expectTab('画面', '视频硬件加速');
      await expectTab('截图', '截图格式');
      await expectTab('窗口', '总在最前');
      await expectTab('托盘', '显示系统托盘图标');
      await expectTab('数据', '清空全部播放记录');
      await expectTab('关于', 'Suona 0.1.1');
      expect(find.text('轻量级本地多媒体播放器'), findsOneWidget);
      expect(find.textContaining('无遥测'), findsNothing);
      expect(find.textContaining('不联网'), findsNothing);
      expect(find.textContaining('无广告'), findsNothing);
    },
  );
}
