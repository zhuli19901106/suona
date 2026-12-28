import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit_video/media_kit_video.dart' as mkv;
import 'package:material_ui/material_ui.dart';
import 'package:suona/app/theme/suona_theme.dart';
import 'package:suona/core/media/media_classifier.dart';
import 'package:suona/core/models/app_settings.dart';
import 'package:suona/core/models/media_item.dart';
import 'package:suona/data/db/playlist_repository.dart';
import 'package:suona/data/db/suona_database.dart';
import 'package:suona/data/settings/json_settings_store.dart';
import 'package:suona/data/settings/settings_controller.dart';
import 'package:suona/features/mobile/mobile_shell.dart';
import 'package:suona/playback/playback_backend.dart';
import 'package:suona/playback/playback_service.dart';

class _StubBackend implements PlaybackBackend {
  final StreamController<BackendEvent> _events =
      StreamController<BackendEvent>.broadcast();

  @override
  Stream<BackendEvent> get events => _events.stream;
  @override
  Duration get currentDuration => const Duration(minutes: 1);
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
    'mobile: create playlist from empty state opens detail without framework errors',
    (tester) async {
      final dir = Directory.systemTemp.createTempSync('suona_mobile_ui_');
      final db = SuonaDatabase.openInMemory();
      final settings = SettingsController(
        store: JsonSettingsStore(File('${dir.path}/settings.json')),
        initial: AppSettings.defaults(isWindows: false),
        isWindows: false,
      );
      final playback = PlaybackService(
        backend: _StubBackend(),
        progressStore: InMemoryPlaybackProgressStore(),
      );
      addTearDown(() async {
        playback.dispose();
        settings.dispose();
        db.close();
        try {
          dir.deleteSync(recursive: true);
        } catch (_) {}
      });

      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.625;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          theme: buildSuonaTheme(Brightness.light),
          home: MobileShell(
            playback: playback,
            settings: settings,
            database: db,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Open navigation menu'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('播放列表'));
      await tester.pumpAndSettle();
      expect(find.text('还没有播放列表'), findsOneWidget);

      await tester.tap(find.text('新建播放列表'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Commute');
      await tester.tap(find.text('创建'));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('Commute'), findsOneWidget);
      expect(find.text('列表是空的'), findsOneWidget);

      // 当前队列有内容时，“加入当前队列”把条目写入 SQLite 播放列表并显示在详情中。
      await playback.playQueue(<MediaItem>[
        MediaItem.fromSource(r'D:\media\a.mp3'),
      ]);
      await tester.pumpAndSettle();
      await tester.tap(find.text('加入当前队列'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.widgetWithText(ListTile, 'a'), findsOneWidget);
      expect(find.text('列表是空的'), findsNothing);

      // 播放列表条目带入队列并进入播放页（隐藏测试里 StubBackend 直接成功）。
      await tester.tap(find.text('播放全部'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('播放列表'), findsOneWidget);
      expect(find.text('音效'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();

      // 抽屉 → 设置：切换深色主题即时写入 SettingsController。
      await tester.tap(find.byTooltip('Open navigation menu'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('设置'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('设置'), findsOneWidget);
      await tester.tap(find.text('深色'));
      await tester.pumpAndSettle();
      expect(settings.settings.general.themeMode, ThemeModeSetting.dark);
      await tester.tap(find.byType(Switch).first);
      await tester.pumpAndSettle();
      expect(settings.settings.playback.resumeEnabled, isFalse);
      expect(playback.resumeEnabled, isFalse);
    },
  );

  testWidgets(
    'mobile playlist detail supports multi-select and removes entries only',
    (tester) async {
      final dir = Directory.systemTemp.createTempSync('suona_mobile_plsel_');
      final db = SuonaDatabase.openInMemory();
      final repo = PlaylistRepository(db);
      final plId = repo.create('Multi');
      repo.addItems(plId, <PlaylistEntry>[
        for (final name in <String>['x', 'y'])
          repo.draftFromMediaItem(
            MediaItem.fromSource(
              'D:/media/$name.mp3',
              type: MediaType.audio,
              title: name,
            ),
          ),
      ]);
      final settings = SettingsController(
        store: JsonSettingsStore(File('${dir.path}/settings.json')),
        initial: AppSettings.defaults(isWindows: false),
        isWindows: false,
      );
      final playback = PlaybackService(
        backend: _StubBackend(),
        progressStore: InMemoryPlaybackProgressStore(),
      );
      addTearDown(() async {
        playback.dispose();
        settings.dispose();
        db.close();
        try {
          dir.deleteSync(recursive: true);
        } catch (_) {}
      });

      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.625;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          theme: buildSuonaTheme(Brightness.light),
          home: MobileShell(
            playback: playback,
            settings: settings,
            database: db,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Open navigation menu'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('播放列表'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Multi'));
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('多选'));
      await tester.pump();
      expect(find.text('已选 0 项'), findsOneWidget);
      await tester.tap(find.byTooltip('全选'));
      await tester.pump();
      expect(find.text('已选 2 项'), findsOneWidget);

      await tester.tap(find.byTooltip('从列表移除选中项'));
      await tester.pumpAndSettle();
      expect(find.textContaining('不会删除设备里的本地文件'), findsOneWidget);
      await tester.tap(find.text('移除'));
      await tester.pumpAndSettle();
      expect(repo.items(plId), isEmpty);
      expect(find.text('列表是空的'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
