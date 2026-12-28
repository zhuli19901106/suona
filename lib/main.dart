import 'dart:async';
import 'dart:io';
import 'dart:ui' show Rect;

import 'package:audio_session/audio_session.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'app/app.dart';
import 'data/db/suona_database.dart';
import 'data/settings/settings_controller.dart';
import 'platform/android/android_bridge.dart';
import 'platform/desktop/desktop_window_service.dart';
import 'platform/desktop/single_instance.dart';
import 'playback/audio_handler.dart';
import 'playback/call_interruption_watcher.dart';
import 'playback/playback_backend.dart';
import 'playback/playback_service.dart';

Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();

  final isDesktop = DesktopWindowService.isDesktop;

  // 桌面单实例：已有实例在运行时，把参数转发过去并退出。
  SingleInstance? singleInstance;
  if (isDesktop) {
    final acquired = await SingleInstance.tryAcquire();
    if (acquired == null) {
      final forwarded = await SingleInstance.notifyExisting(args);
      if (forwarded) exit(0);
    } else {
      singleInstance = acquired;
    }
  }

  // 应用数据目录：settings.json / suona.db / logs
  String supportDirPath;
  try {
    final dir = await getApplicationSupportDirectory();
    supportDirPath = dir.path;
    Directory(supportDirPath).createSync(recursive: true);
  } catch (_) {
    supportDirPath = p.join(Directory.systemTemp.path, 'suona');
    Directory(supportDirPath).createSync(recursive: true);
  }

  final settings = await SettingsController.load(
    path: p.join(supportDirPath, 'settings.json'),
    isWindows: isDesktop,
  );
  // 首次运行立即落盘一份默认设置，便于用户找到/备份 settings.json。
  try {
    await settings.flush();
  } catch (_) {}

  // 主窗口（先读设置，以便按“记住窗口位置与大小”恢复上次位置）。
  if (isDesktop) {
    final g = settings.settings.general;
    final wb = g.windowBounds;
    final restoreRect = g.rememberWindowBounds && wb != null
        ? Rect.fromLTWH(wb.x, wb.y, wb.width, wb.height)
        : null;
    await DesktopWindowService().init(
      bounds: restoreRect,
      maximized: restoreRect != null && (wb?.maximized ?? false),
    );
  }

  SuonaDatabase database;
  try {
    database = SuonaDatabase.open(p.join(supportDirPath, 'suona.db'));
  } catch (_) {
    database = SuonaDatabase.openInMemory();
  }

  final s = settings.settings;
  final backend = MediaKitBackend();
  final playback = PlaybackService(
    backend: backend,
    progressStore: SqlitePlaybackProgressStore(database),
    queueStore: SqliteQueueStore(database),
    hardwareAcceleration: s.video.hwAccel,
    resumeEnabled: s.playback.resumeEnabled,
    skipInvalid: s.playback.skipInvalid,
    rememberSpeed: s.playback.rememberSpeed,
    autoLoadSiblingSubtitles: s.video.autoLoadSiblingSubtitles,
    restoreLastSession: s.general.restoreLastSession,
    // Android 媒体库/历史中的 content:// 条目：打开前复制到应用缓存，再交给 mpv / 图片查看器。
    uriResolver: (!isDesktop && Platform.isAndroid)
        ? (item) async {
            final path = await AndroidBridge.resolveMediaUri(
              uri: item.uri,
              name: item.fileName,
              sizeBytes: item.sizeBytes,
            );
            if (path == null) throw '无法访问文件：${item.fileName}';
            return path;
          }
        : null,
  );
  await playback.setVolume(s.audio.volume);
  await playback.setGainPercent(s.audio.gainPercent);
  await playback.setEqualizerPreset(s.audio.equalizerPreset);
  await playback.setReverbPreset(s.audio.reverbPreset);
  if (s.audio.muted) await playback.toggleMute();
  await playback.init();
  if (playback.state.queue.isEmpty &&
      playback.state.queue.mode != s.playback.defaultMode) {
    await playback.setMode(s.playback.defaultMode);
  }

  // Android：后台音频（前台服务 + 通知卡片/锁屏/耳机按键）与音频焦点。
  if (!isDesktop && Platform.isAndroid) {
    try {
      final session = await AudioSession.instance;
      await session.configure(const AudioSessionConfiguration.music());
      final callWatcher = CallInterruptionWatcher(
        playback: playback,
        shouldResume: () => settings.settings.audio.resumeOnInterruption,
        readAudioMode: AndroidBridge.getAudioMode,
      );
      callWatcher.start();
      // 音频焦点打断（来电、其他应用播放/会议）统一交给 watcher 处理：
      // 打断时暂停，结束后若之前是播放状态且开关开启则自动恢复。
      session.interruptionEventStream.listen((event) {
        unawaited(callWatcher.onFocusInterruption(event.begin));
      });
      session.becomingNoisyEventStream.listen((_) {
        if (settings.settings.audio.pauseOnHeadphoneUnplug) playback.pause();
      });
      await initAndroidAudioSession(playback);
    } catch (e, st) {
      // 媒体会话初始化失败不应阻止应用启动，但保留日志便于排查后台音频问题。
      debugPrint('Suona: Android 音频会话初始化失败: $e\n$st');
    }
  }

  // Android：解析启动 Intent（系统“打开方式”/分享）携带的媒体；并监听运行期新 Intent。
  List<String> androidInitialPaths = const <String>[];
  Stream<List<String>>? androidIncomingPaths;
  if (!isDesktop && Platform.isAndroid) {
    AndroidBridge.ensureInitialized();
    final opened = await AndroidBridge.getInitialMedia();
    if (opened != null) androidInitialPaths = <String>[opened];
    androidIncomingPaths = AndroidBridge.incomingMedia.map(
      (path) => <String>[path],
    );
  }

  final paths = <String>[
    ...args
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty && !e.startsWith('-')),
    ...androidInitialPaths,
  ];

  runApp(
    SuonaApp(
      playback: playback,
      settings: settings,
      database: database,
      initialPaths: paths,
      incomingPaths: singleInstance?.incoming ?? androidIncomingPaths,
    ),
  );
}
