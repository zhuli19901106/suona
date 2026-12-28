import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:suona/core/models/app_settings.dart';
import 'package:suona/core/models/audio_effects.dart';
import 'package:suona/core/models/playback.dart';
import 'package:suona/data/settings/json_settings_store.dart';

void main() {
  group('AppSettings defaults', () {
    test('windows defaults to dark theme, android to system theme', () {
      final win = AppSettings.defaults(isWindows: true);
      final and = AppSettings.defaults(isWindows: false);
      expect(win.general.themeMode, ThemeModeSetting.dark);
      expect(and.general.themeMode, ThemeModeSetting.system);

      // 其它默认值两端一致
      expect(win.playback.defaultMode, PlayMode.sequentialLoop);
      expect(win.playback.seekStepSeconds, 10);
      expect(win.playback.resumeEnabled, isTrue);
      expect(win.playback.skipInvalid, isTrue);
      expect(win.playback.rememberSpeed, isFalse);
      expect(win.playback.sleepTimerDefaultMinutes, 30);
      expect(win.general.sidePanelVisible, isTrue);
      expect(win.general.sidePanelWidth, 320);
      expect(win.general.sidePanelTab, SidePanelTab.queue);
      expect(win.general.closeToTray, isFalse);
      expect(win.general.clearHistoryOnExit, isFalse);
      expect(win.general.restoreLastSession, isTrue);
      expect(win.general.startupAutoPlay, isFalse);
      expect(win.list.imageViewMode, ViewMode.grid);
      expect(win.list.audioViewMode, ViewMode.list);
      expect(win.list.videoViewMode, ViewMode.list);
      expect(win.list.audioSort, const SortPref());
      expect(win.list.rememberSort, isTrue);
      expect(win.video.hwAccel, isTrue);
      expect(win.video.autoLandscape, isTrue);
      expect(win.video.overlayAutoHideSeconds, 3);
      expect(win.video.defaultAspect, DefaultAspect.fit);
      expect(win.video.screenshotFormat, ScreenshotFormat.png);
      expect(win.video.screenshotDir, isNull);
      expect(win.subtitle.size, SubtitleSize.medium);
      expect(win.subtitle.color, SubtitleColor.white);
      expect(win.subtitle.delayStep, 0.1);
      expect(win.subtitle.lyricsEnabled, isTrue);
      expect(win.audio.volume, 80);
      expect(win.audio.gainPercent, 100);
      expect(win.audio.muted, isFalse);
      expect(win.audio.pauseOnHeadphoneUnplug, isTrue);
      expect(win.audio.resumeOnInterruption, isTrue);
      expect(win.audio.equalizerPreset, EqualizerPreset.off);
      expect(win.audio.reverbPreset, ReverbPreset.off);
      expect(win.hotkeys.bindings, isEmpty);
      expect(win.hotkeys.globalEnabled, isFalse);
    });
  });

  group('AppSettings JSON round trip and robustness', () {
    AppSettings fullyCustomized() {
      final d = AppSettings.defaults(isWindows: false);
      return d.copyWith(
        general: d.general.copyWith(
          themeMode: ThemeModeSetting.light,
          animations: false,
          startPage: StartPage.audios,
          rememberWindowBounds: false,
          sidePanelVisible: false,
          sidePanelWidth: 400,
          sidePanelTab: SidePanelTab.history,
          trayEnabled: false,
          closeToTray: true,
          alwaysOnTop: true,
          restoreLastSession: false,
          clearHistoryOnExit: true,
          startupAutoPlay: true,
          windowBounds: const WindowBounds(
            x: 100,
            y: 50,
            width: 1280,
            height: 800,
            maximized: true,
          ),
          language: 'zh-CN',
        ),
        playback: d.playback.copyWith(
          defaultMode: PlayMode.shuffle,
          seekStepSeconds: 15,
          resumeEnabled: false,
          skipInvalid: false,
          rememberSpeed: true,
          resumeToast: false,
          sleepTimerDefaultMinutes: 90,
        ),
        list: d.list.copyWith(
          showExtensions: true,
          recursiveFolderOpen: false,
          includeHidden: true,
          audioViewMode: ViewMode.grid,
          videoViewMode: ViewMode.grid,
          imageViewMode: ViewMode.list,
          audioSort: const SortPref(by: SortField.size, asc: false),
          videoSort: const SortPref(by: SortField.dateAdded, asc: false),
          imageSort: const SortPref(by: SortField.dateModified, asc: true),
          rememberSort: false,
          showFolderCounts: false,
          imageViewerSwipe: false,
        ),
        video: d.video.copyWith(
          hwAccel: false,
          autoLandscape: false,
          overlayAutoHideSeconds: 8,
          mouseWheelVolume: false,
          defaultAspect: DefaultAspect.ratio16x9,
          screenshotFormat: ScreenshotFormat.jpeg,
          screenshotDir: r'D:\Shots',
          autoLoadSiblingSubtitles: false,
        ),
        subtitle: d.subtitle.copyWith(
          size: SubtitleSize.large,
          color: SubtitleColor.yellow,
          outline: false,
          background: false,
          delayStep: 0.5,
          lyricsEnabled: false,
          lyricsAutoScroll: false,
        ),
        audio: d.audio.copyWith(
          volume: 35,
          gainPercent: 220,
          muted: true,
          pauseOnHeadphoneUnplug: false,
          resumeOnInterruption: false,
          audioFocusDuck: false,
          equalizerPreset: EqualizerPreset.rock,
          reverbPreset: ReverbPreset.hall,
        ),
        hotkeys: d.hotkeys.copyWith(
          bindings: const {'playPause': 'K', 'next': null, 'seekBack5': 'J'},
          globalEnabled: true,
          globalBindings: const {'playPause': 'Ctrl+Alt+Space'},
        ),
      );
    }

    test('round trips fully customized settings', () {
      final original = fullyCustomized();
      final encoded = jsonEncode(original.toJson());
      final decoded = jsonDecode(encoded) as Map<String, dynamic>;
      final restored = AppSettings.fromJson(decoded, isWindows: false);
      expect(jsonEncode(restored.toJson()), encoded);

      expect(
        restored.general.windowBounds,
        const WindowBounds(
          x: 100,
          y: 50,
          width: 1280,
          height: 800,
          maximized: true,
        ),
      );
      expect(restored.playback.defaultMode, PlayMode.shuffle);
      expect(
        restored.list.audioSort,
        const SortPref(by: SortField.size, asc: false),
      );
      expect(restored.video.screenshotDir, r'D:\Shots');
      expect(restored.subtitle.size, SubtitleSize.large);
      expect(restored.audio.volume, 35);
      expect(restored.audio.gainPercent, 220);
      expect(restored.audio.equalizerPreset, EqualizerPreset.rock);
      expect(restored.audio.reverbPreset, ReverbPreset.hall);
      expect(restored.hotkeys.bindings['next'], isNull);
      expect(restored.hotkeys.bindings.containsKey('next'), isTrue);
      expect(restored.hotkeys.bindings['playPause'], 'K');
      expect(restored.hotkeys.globalBindings['playPause'], 'Ctrl+Alt+Space');
    });

    test('empty JSON yields platform defaults', () {
      final win = AppSettings.fromJson(const {}, isWindows: true);
      final and = AppSettings.fromJson(const {}, isWindows: false);
      expect(win.general.themeMode, ThemeModeSetting.dark);
      expect(and.general.themeMode, ThemeModeSetting.system);
      expect(
        jsonEncode(win.toJson()),
        jsonEncode(AppSettings.defaults(isWindows: true).toJson()),
      );
    });

    test(
      'wrong types fall back to defaults and out-of-range values are clamped',
      () {
        final s = AppSettings.fromJson({
          'general': {
            'themeMode': 5,
            'animations': 'yes',
            'startPage': 'nope',
            'sidePanelWidth': 'abc',
            'sidePanelTab': 'unknown',
            'windowBounds': {'x': 1, 'y': 2, 'width': 10, 'height': 10},
            'language': 123,
          },
          'playback': {
            'defaultMode': 'weird',
            'seekStepSeconds': 7,
            'skipInvalid': 1,
            'sleepTimerDefaultMinutes': 9999,
          },
          'list': {
            'defaultViewMode': {'audio': 'grid', 'video': 42},
            'sort': {
              'audio': {'by': 'bogus', 'asc': 'no'},
            },
            'showExtensions': 'true',
          },
          'video': {
            'hwAccel': null,
            'overlayAutoHideSeconds': 100,
            'defaultAspect': [],
            'screenshotFormat': 'webp',
            'screenshotDir': '  ',
          },
          'subtitle': {'size': 'huge', 'color': 'red', 'delayStep': 0.3},
          'audio': {
            'volume': 500,
            'gainPercent': 9999,
            'muted': 'no',
            'equalizerPreset': 'bogus',
            'reverbPreset': 42,
          },
          'hotkeys': {
            'bindings': {'playPause': 'K', 'next': 123, 'stop': null},
            'globalEnabled': 'yes',
            'globalBindings': 'not-a-map',
          },
        });

        final d = AppSettings.defaults(isWindows: true);
        expect(s.general.themeMode, d.general.themeMode);
        expect(s.general.animations, d.general.animations);
        expect(s.general.startPage, d.general.startPage);
        expect(s.general.sidePanelWidth, 320);
        expect(s.general.sidePanelTab, d.general.sidePanelTab);
        expect(s.general.windowBounds, isNull);
        expect(s.general.language, 'zh-CN');
        expect(s.playback.defaultMode, PlayMode.sequentialLoop);
        expect(s.playback.seekStepSeconds, 10);
        expect(s.playback.skipInvalid, isTrue);
        expect(s.playback.sleepTimerDefaultMinutes, 180);
        expect(s.list.audioViewMode, ViewMode.grid);
        expect(s.list.videoViewMode, ViewMode.list);
        expect(s.list.audioSort, const SortPref());
        expect(s.list.showExtensions, isFalse);
        expect(s.video.hwAccel, isTrue);
        expect(s.video.overlayAutoHideSeconds, 10);
        expect(s.video.defaultAspect, DefaultAspect.fit);
        expect(s.video.screenshotFormat, ScreenshotFormat.png);
        expect(s.video.screenshotDir, isNull);
        expect(s.subtitle.size, SubtitleSize.medium);
        expect(s.subtitle.color, SubtitleColor.white);
        expect(s.subtitle.delayStep, 0.1);
        expect(s.audio.volume, 100);
        expect(s.audio.gainPercent, kMaxGainPercent);
        expect(s.audio.muted, isFalse);
        expect(s.audio.equalizerPreset, EqualizerPreset.off);
        expect(s.audio.reverbPreset, ReverbPreset.off);
        expect(s.hotkeys.bindings, {'playPause': 'K', 'stop': null});
        expect(s.hotkeys.globalEnabled, isFalse);
        expect(s.hotkeys.globalBindings, isEmpty);
      },
    );

    test('clamps numeric ranges on general side panel width', () {
      final s = AppSettings.fromJson({
        'general': {'sidePanelWidth': 9999},
        'audio': {'volume': -20, 'gainPercent': 1},
      });
      expect(s.general.sidePanelWidth, 420);
      expect(s.audio.volume, 0);
      expect(s.audio.gainPercent, kMinGainPercent);
      final d = AppSettings.defaults(isWindows: false);
      expect(d.audio.copyWith(gainPercent: 5).gainPercent, kMinGainPercent);
      expect(d.audio.copyWith(gainPercent: 900).gainPercent, kMaxGainPercent);
    });

    test('window bounds parsing validates numbers and minimum size', () {
      expect(WindowBounds.fromJson(null), isNull);
      expect(WindowBounds.fromJson('x'), isNull);
      expect(
        WindowBounds.fromJson({'x': 0, 'y': 0, 'width': 100, 'height': 100}),
        isNull,
      );
      expect(
        WindowBounds.fromJson({'x': 'a', 'y': 0, 'width': 1000, 'height': 700}),
        isNull,
      );
      final valid = WindowBounds.fromJson({
        'x': 10,
        'y': 20,
        'width': 1000,
        'height': 700,
      });
      expect(
        valid,
        const WindowBounds(
          x: 10,
          y: 20,
          width: 1000,
          height: 700,
          maximized: false,
        ),
      );
    });

    test('copyWith can clear nullable fields', () {
      final g = const GeneralSettings().copyWith(
        windowBounds: const WindowBounds(x: 0, y: 0, width: 960, height: 600),
      );
      expect(g.windowBounds, isNotNull);
      expect(g.copyWith(windowBounds: null).windowBounds, isNull);
      expect(g.sidePanelWidth, 320);

      final v = const VideoSettings().copyWith(screenshotDir: r'D:\x');
      expect(v.screenshotDir, r'D:\x');
      expect(v.copyWith(screenshotDir: null).screenshotDir, isNull);
    });

    test('resetSection only resets the chosen section', () {
      final custom = fullyCustomized();
      final reset = custom.resetSection('video', isWindows: false);
      expect(reset.video.hwAccel, isTrue);
      expect(reset.playback.seekStepSeconds, 15);
      expect(reset.audio.volume, 35);
      expect(reset.general.themeMode, ThemeModeSetting.light);

      final resetHotkeys = custom.resetSection('hotkeys', isWindows: false);
      expect(resetHotkeys.hotkeys.bindings, isEmpty);
      expect(resetHotkeys.hotkeys.globalEnabled, isFalse);
      expect(resetHotkeys.playback.seekStepSeconds, 15);

      final unknown = custom.resetSection('nope', isWindows: false);
      expect(jsonEncode(unknown.toJson()), jsonEncode(custom.toJson()));
    });

    test(
      'migrateSettingsJson adds schemaVersion when missing and keeps data',
      () {
        final migrated = migrateSettingsJson({
          'general': {'sidePanelWidth': 300},
        });
        expect(migrated['schemaVersion'], 1);
        expect((migrated['general'] as Map)['sidePanelWidth'], 300);
        final v1 = migrateSettingsJson({
          'schemaVersion': 1,
          'audio': {'volume': 50},
        });
        expect(v1['schemaVersion'], 1);
        expect((v1['audio'] as Map)['volume'], 50);
      },
    );
  });

  group('JsonSettingsStore', () {
    late Directory dir;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('suona_settings_store_test_');
    });

    tearDown(() async {
      if (await dir.exists()) await dir.delete(recursive: true);
    });

    test('missing file loads defaults without error', () async {
      final store = JsonSettingsStore(File(p.join(dir.path, 'settings.json')));
      final result = await store.load(isWindows: true);
      expect(result.fileExisted, isFalse);
      expect(result.wasCorrupted, isFalse);
      expect(result.settings.general.themeMode, ThemeModeSetting.dark);
      expect(result.settings.audio.volume, 80);
    });

    test('save and load round trip, no temp file left', () async {
      final file = File(p.join(dir.path, 'nested', 'settings.json'));
      final store = JsonSettingsStore(file);
      final settings = AppSettings.defaults(isWindows: false).copyWith(
        general: AppSettings.defaults(isWindows: false).general
            .copyWith(themeMode: ThemeModeSetting.light, sidePanelWidth: 360),
        audio: const AudioSettings(volume: 42, muted: true),
        hotkeys: const HotkeySettings(
          bindings: {'playPause': 'K', 'stop': null},
        ),
      );
      await store.save(settings);
      expect(await file.exists(), isTrue);
      expect(await File('${file.path}.tmp').exists(), isFalse);

      final result = await JsonSettingsStore(file).load(isWindows: true);
      expect(result.fileExisted, isTrue);
      expect(result.wasCorrupted, isFalse);
      expect(result.settings.general.themeMode, ThemeModeSetting.light);
      expect(result.settings.general.sidePanelWidth, 360);
      expect(result.settings.audio.volume, 42);
      expect(result.settings.audio.muted, isTrue);
      expect(result.settings.hotkeys.bindings['stop'], isNull);
      expect(result.settings.hotkeys.bindings.containsKey('stop'), isTrue);

      // 再次保存（覆盖已有文件）仍正常
      final updated = settings.copyWith(audio: const AudioSettings(volume: 55));
      await store.save(updated);
      final result2 = await store.load(isWindows: false);
      expect(result2.settings.audio.volume, 55);
    });

    test('corrupt JSON is quarantined and defaults are returned', () async {
      final file = File(p.join(dir.path, 'settings.json'));
      await file.writeAsString('{ this is not valid json ');
      final store = JsonSettingsStore(file);
      final result = await store.load(isWindows: true);
      expect(result.wasCorrupted, isTrue);
      expect(result.settings.general.themeMode, ThemeModeSetting.dark);
      expect(result.corruptBackupPath, isNotNull);
      expect(await File(result.corruptBackupPath!).exists(), isTrue);
      final backupContent = await File(result.corruptBackupPath!)
          .readAsString();
      expect(backupContent, '{ this is not valid json ');
      // 损坏文件被移走后，重新保存/加载恢复正常
      await store.save(result.settings);
      final second = await store.load(isWindows: true);
      expect(second.wasCorrupted, isFalse);
    });

    test('non-object JSON and invalid UTF-8 are treated as corrupt', () async {
      final file = File(p.join(dir.path, 'settings.json'));
      await file.writeAsString('[1,2,3]');
      final r1 = await JsonSettingsStore(file).load();
      expect(r1.wasCorrupted, isTrue);
      expect(
        await Directory(dir.path)
            .list()
            .where((e) => e.path.contains('settings.corrupt-'))
            .length,
        1,
      );

      await file.writeAsBytes([0xFF, 0xFE, 0x00, 0x01]);
      final r2 = await JsonSettingsStore(file).load();
      expect(r2.wasCorrupted, isTrue);
      expect(
        await Directory(dir.path)
            .list()
            .where((e) => e.path.contains('settings.corrupt-'))
            .length,
        2,
      );
    });

    test('cleanupTemp removes stale temp file', () async {
      final file = File(p.join(dir.path, 'settings.json'));
      final tmp = File('${file.path}.tmp');
      await tmp.writeAsString('stale');
      final store = JsonSettingsStore(file);
      await store.cleanupTemp();
      expect(await tmp.exists(), isFalse);
      // 不存在时也不抛错
      await store.cleanupTemp();
    });
  });

  group('slideshow settings', () {
    test('defaults, clamping 1..10 and transition enum fallback', () {
      final d = AppSettings.defaults(isWindows: true);
      expect(d.list.slideshowIntervalSeconds, 3);
      expect(d.list.slideshowTransition, SlideshowTransition.fade);

      final parsed = AppSettings.fromJson(<String, dynamic>{
        'list': <String, dynamic>{
          'slideshowIntervalSeconds': 99,
          'slideshowTransition': 'fade',
        },
      }, isWindows: true);
      expect(parsed.list.slideshowIntervalSeconds, 10);
      expect(parsed.list.slideshowTransition, SlideshowTransition.fade);

      final low = AppSettings.fromJson(<String, dynamic>{
        'list': <String, dynamic>{
          'slideshowIntervalSeconds': 0,
          'slideshowTransition': 'unknown',
        },
      }, isWindows: true);
      expect(low.list.slideshowIntervalSeconds, 1);
      expect(low.list.slideshowTransition, SlideshowTransition.fade);

      final copied = d.list.copyWith(
        slideshowIntervalSeconds: 7,
        slideshowTransition: SlideshowTransition.none,
      );
      expect(copied.slideshowIntervalSeconds, 7);
      expect(copied.slideshowTransition, SlideshowTransition.none);
      expect(
        copied.copyWith(slideshowIntervalSeconds: 50).slideshowIntervalSeconds,
        10,
      );
      expect(copied.toJson()['slideshowIntervalSeconds'], 7);
      expect(copied.toJson()['slideshowTransition'], 'none');
    });
  });
}
