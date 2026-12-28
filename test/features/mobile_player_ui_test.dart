import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit_video/media_kit_video.dart' as mkv;
import 'package:suona/app/theme/suona_theme.dart';
import 'package:suona/core/media/media_classifier.dart';
import 'package:suona/core/models/app_settings.dart';
import 'package:suona/core/models/media_item.dart';
import 'package:suona/data/settings/json_settings_store.dart';
import 'package:suona/data/settings/settings_controller.dart';
import 'package:suona/features/mobile/mobile_shell.dart';
import 'package:suona/features/mobile/mobile_queue_page.dart';
import 'package:suona/playback/playback_backend.dart';
import 'package:suona/playback/playback_service.dart';

class _StubBackend implements PlaybackBackend {
  final StreamController<BackendEvent> _events =
      StreamController<BackendEvent>.broadcast();

  @override
  Stream<BackendEvent> get events => _events.stream;
  @override
  Duration get currentDuration => const Duration(minutes: 3);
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
  Future<void> ensureVideoController({
    required bool hardwareAcceleration,
  }) async {}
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
  Future<void> dispose() async => _events.close();
}

void main() {
  testWidgets(
    'mobile player exposes bottom-right playlist button and gain sheet',
    (tester) async {
      final dir = Directory.systemTemp.createTempSync('suona_mobile_player_');
      final settings = SettingsController(
        store: JsonSettingsStore(File('${dir.path}/settings.json')),
        initial: AppSettings.defaults(isWindows: false),
        isWindows: false,
      );
      final backend = _StubBackend();
      final playback = PlaybackService(backend: backend);
      addTearDown(() async {
        playback.dispose();
        await backend.dispose();
        settings.dispose();
        try {
          dir.deleteSync(recursive: true);
        } catch (_) {}
      });

      await playback.playQueue(<MediaItem>[
        MediaItem.fromSource(
          'D:/media/song.mp3',
          type: MediaType.audio,
          title: 'Song',
        ),
      ]);

      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.625;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          theme: buildSuonaTheme(Brightness.light),
          home: MobilePlayerPage(playback: playback, settings: settings),
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);

      // 中屏操作区 + 右下角播放列表入口。
      expect(find.text('播放列表'), findsOneWidget);
      expect(find.textContaining('增益 100%'), findsOneWidget);
      expect(find.byTooltip('播放列表'), findsOneWidget);

      // 打开增益底部弹层，选择 200% 后立即同步到播放服务与设置。
      await tester.tap(find.byTooltip('全局音量增益'));
      await tester.pumpAndSettle();
      expect(find.text('全局增益'), findsOneWidget);
      await tester.tap(find.text('200%'));
      await tester.pumpAndSettle();
      expect(settings.settings.audio.gainPercent, 200);
      expect(playback.gainPercent, 200);
      expect(tester.takeException(), isNull);

      await tester.tap(find.byTooltip('关闭'));
      await tester.pumpAndSettle();

      // 右下角按钮打开当前播放队列页面。
      await tester.tap(find.byTooltip('播放列表'));
      await tester.pumpAndSettle();
      expect(find.textContaining('当前队列'), findsWidgets);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'mobile queue supports multi-select and removes selected entries only',
    (tester) async {
      final backend = _StubBackend();
      final playback = PlaybackService(backend: backend);
      addTearDown(() async {
        playback.dispose();
        await backend.dispose();
      });
      await playback.playQueue(<MediaItem>[
        for (final name in <String>['a', 'b', 'c'])
          MediaItem.fromSource(
            'D:/media/$name.mp3',
            type: MediaType.audio,
            title: name,
          ),
      ]);

      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.625;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          theme: buildSuonaTheme(Brightness.light),
          home: MobileQueuePage(playback: playback),
        ),
      );
      await tester.pump();
      expect(playback.state.queue.length, 3);

      await tester.tap(find.byTooltip('多选'));
      await tester.pump();
      expect(find.text('已选 0 项'), findsOneWidget);
      await tester.tap(find.byTooltip('全选'));
      await tester.pump();
      expect(find.text('已选 3 项'), findsOneWidget);

      await tester.tap(find.byTooltip('从队列移除选中项'));
      await tester.pumpAndSettle();
      expect(find.textContaining('不会删除手机里的本地文件'), findsOneWidget);
      await tester.tap(find.text('移除'));
      await tester.pumpAndSettle();
      expect(playback.state.queue.length, 0);
      expect(tester.takeException(), isNull);
    },
  );
}
