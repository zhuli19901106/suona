import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:suona/core/media/media_classifier.dart';
import 'package:suona/core/models/app_settings.dart';
import 'package:suona/core/models/media_item.dart';
import 'package:suona/core/models/playback.dart';
import 'package:suona/data/db/suona_database.dart';
import 'package:suona/data/settings/json_settings_store.dart';
import 'package:suona/data/settings/settings_controller.dart';
import 'package:suona/playback/playback_service.dart';

void main() {
  late Directory dir;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('suona_persist_test_');
  });

  tearDown(() async {
    if (await dir.exists()) await dir.delete(recursive: true);
  });

  group('SuonaDatabase + Sqlite stores', () {
    test('creates schema and can be reopened', () {
      final path = p.join(dir.path, 'sub', 'suona.db');
      final db = SuonaDatabase.open(path);
      expect(db.schemaVersion, 1);
      final tables = db.raw
          .select("SELECT name FROM sqlite_master WHERE type='table'")
          .map((r) => r['name'] as String)
          .toSet();
      expect(
        tables,
        containsAll(<String>[
          'library_roots',
          'media_items',
          'playlists',
          'playlist_items',
          'playback_progress',
          'queue_state',
        ]),
      );
      db.close();
      final db2 = SuonaDatabase.open(path);
      expect(db2.schemaVersion, 1);
      db2.close();
    });

    test('queue state round trips across database reopen', () async {
      final path = p.join(dir.path, 'suona.db');
      final items = [
        'a.mp3',
        'b.mp3',
        'c.mp3',
        'd.mp3',
      ].map((n) => MediaItem.fromSource('D:/media/$n')).toList();
      final state = QueueState(
        entries: [for (final i in items) QueueEntry(item: i)],
        currentIndex: 2,
        mode: PlayMode.shuffle,
        shuffleOrder: const <int>[2, 0, 3, 1],
        shuffleCursor: 1,
        sourceKind: 'folder',
        sourceId: r'D:\media',
      );
      final db = SuonaDatabase.open(path);
      await SqliteQueueStore(db).save(state);
      db.close();

      final db2 = SuonaDatabase.open(path);
      final restored = await SqliteQueueStore(db2).load();
      expect(restored, isNotNull);
      expect(restored!.currentIndex, 2);
      expect(restored.mode, PlayMode.shuffle);
      expect(restored.shuffleOrder, <int>[2, 0, 3, 1]);
      expect(restored.shuffleCursor, 1);
      expect(restored.entries.map((e) => e.item.title).toList(), [
        'a',
        'b',
        'c',
        'd',
      ]);
      expect(restored.sourceKind, 'folder');
      db2.close();
    });

    test('queue store returns null on empty or corrupt data', () async {
      final db = SuonaDatabase.openInMemory();
      final store = SqliteQueueStore(db);
      expect(await store.load(), isNull);
      db.raw.execute(
        "INSERT INTO queue_state(id, json, updated_at_ms) VALUES(1, 'not-json', 0)",
      );
      expect(await store.load(), isNull);
      db.close();
    });

    test('progress/history lifecycle and persistence across reopen', () async {
      final path = p.join(dir.path, 'suona.db');
      final a = MediaItem.fromSource(r'D:\media\a.mp3', type: MediaType.audio);
      final b = MediaItem.fromSource(
        r'D:\media\b.mp4',
        type: MediaType.video,
        durationMs: 120000,
      );
      final db = SuonaDatabase.open(path);
      final store = SqlitePlaybackProgressStore(db);

      expect(await store.progressFor(a), isNull);

      await store.touchPlayed(a, playedAt: DateTime(2026, 12, 25, 10, 0));
      await store.touchPlayed(b, playedAt: DateTime(2026, 12, 25, 10, 1));
      var history = (await store.watchHistory().first);
      expect(history.map((e) => e.item.title).toList(), ['b', 'a']);
      expect(history[0].completed, isFalse);
      expect(history[0].position, Duration.zero);

      await store.saveProgress(
        item: a,
        position: const Duration(minutes: 2),
        duration: const Duration(minutes: 10),
      );
      final pa = await store.progressFor(a);
      expect(pa?.position, const Duration(minutes: 2));
      expect(pa?.duration, const Duration(minutes: 10));
      expect(pa?.completed, isFalse);

      // touchPlayed on existing uncompleted item keeps position
      await store.touchPlayed(a, playedAt: DateTime(2026, 12, 25, 10, 5));
      final pa2 = await store.progressFor(a);
      expect(pa2?.position, const Duration(minutes: 2));

      // completed resets position; next touchPlayed resets completed
      await store.saveProgress(
        item: b,
        position: const Duration(seconds: 119),
        duration: const Duration(minutes: 2),
        completed: true,
      );
      final pb = await store.progressFor(b);
      expect(pb?.completed, isTrue);
      expect(pb?.position, Duration.zero);
      await store.touchPlayed(b, playedAt: DateTime(2026, 12, 25, 10, 6));
      final pb2 = await store.progressFor(b);
      expect(pb2?.completed, isFalse);
      expect(pb2?.position, Duration.zero);

      // clearResumePoint keeps history entry with zero position
      await store.clearResumePoint(a);
      final cleared = await store.progressFor(a);
      expect(cleared?.position, Duration.zero);
      expect(cleared?.completed, isFalse);
      db.close();

      // reopen: data persisted
      final db2 = SuonaDatabase.open(path);
      final store2 = SqlitePlaybackProgressStore(db2);
      final history2 = store2.snapshot;
      expect(history2.length, 2);
      expect(history2.first.item.title, 'b');
      expect(history2.last.item.title, 'a');
      expect(history2.last.duration, const Duration(minutes: 10));

      await store2.clearAll();
      expect(store2.snapshot, isEmpty);
      expect(await store2.progressFor(a), isNull);
      db2.close();
    });

    test('stream emits updates after writes', () async {
      final db = SuonaDatabase.openInMemory();
      final store = SqlitePlaybackProgressStore(db);
      final events = <List<HistoryEntry>>[];
      final sub = store.watchHistory().listen(events.add);
      await Future<void>.delayed(Duration.zero);
      final a = MediaItem.fromSource('D:/m/a.mp3');
      await store.touchPlayed(a, playedAt: DateTime.now());
      await Future<void>.delayed(Duration.zero);
      expect(events.length, 2);
      expect(events.last.single.item.title, 'a');
      await sub.cancel();
      await store.dispose();
      db.close();
    });
  });

  group('SettingsController', () {
    test(
      'loads defaults when file missing, updates and debounce-saves',
      () async {
        final path = p.join(dir.path, 'settings.json');
        final controller = await SettingsController.load(
          path: path,
          isWindows: true,
        );
        expect(controller.loadedFromCorruptFile, isFalse);
        expect(controller.settings.general.themeMode, ThemeModeSetting.dark);

        var notifications = 0;
        controller.addListener(() => notifications++);
        controller.update(
          (s) => s.copyWith(
            general: s.general.copyWith(themeMode: ThemeModeSetting.light),
            audio: s.audio.copyWith(volume: 42),
          ),
        );
        expect(notifications, 1);
        // 防抖窗口内尚未写盘
        expect(await File(path).exists(), isFalse);
        await Future<void>.delayed(const Duration(milliseconds: 450));

        final store = JsonSettingsStore(File(path));
        final reloaded = await store.load(isWindows: true);
        expect(reloaded.wasCorrupted, isFalse);
        expect(reloaded.settings.general.themeMode, ThemeModeSetting.light);
        expect(reloaded.settings.audio.volume, 42);

        // resetAll + flush writes immediately
        await controller.resetAll();
        final afterReset = await store.load(isWindows: true);
        expect(afterReset.settings.general.themeMode, ThemeModeSetting.dark);
        expect(afterReset.settings.audio.volume, 80);
        controller.dispose();
      },
    );

    test('resetSection only resets one section', () async {
      final path = p.join(dir.path, 'settings.json');
      final initial = AppSettings.defaults(isWindows: false).copyWith(
        general: AppSettings.defaults(isWindows: false).general
            .copyWith(themeMode: ThemeModeSetting.dark),
        playback: const PlaybackSettings(
          skipInvalid: false,
          resumeEnabled: false,
        ),
      );
      final controller = SettingsController(
        store: JsonSettingsStore(File(path)),
        initial: initial,
        isWindows: false,
      );
      await controller.resetSection('playback');
      expect(controller.settings.playback.skipInvalid, isTrue);
      expect(controller.settings.general.themeMode, ThemeModeSetting.dark);
      final reloaded = await JsonSettingsStore(File(path))
          .load(isWindows: false);
      expect(reloaded.settings.playback.skipInvalid, isTrue);
      expect(reloaded.settings.general.themeMode, ThemeModeSetting.dark);
      controller.dispose();
    });

    test('corrupt settings file flags loadedFromCorruptFile and falls back to defaults', () async {
      final path = p.join(dir.path, 'settings.json');
      await File(path).writeAsString('{broken');
      final controller = await SettingsController.load(
        path: path,
        isWindows: true,
      );
      expect(controller.loadedFromCorruptFile, isTrue);
      expect(controller.settings.general.themeMode, ThemeModeSetting.dark);
      final files = Directory(dir.path)
          .listSync()
          .map((e) => p.basename(e.path))
          .toList();
      expect(files.any((name) => name.startsWith('settings.corrupt-')), isTrue);
      controller.dispose();
    });
  });
}
