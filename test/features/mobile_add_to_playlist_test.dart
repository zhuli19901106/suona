import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit_video/media_kit_video.dart' as mkv;
import 'package:suona/app/theme/suona_theme.dart';
import 'package:suona/core/media/media_classifier.dart';
import 'package:suona/core/models/media_item.dart';
import 'package:suona/data/db/playlist_repository.dart';
import 'package:suona/data/db/suona_database.dart';
import 'package:suona/features/mobile/mobile_playlist_actions.dart';
import 'package:suona/features/mobile/mobile_queue_page.dart';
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

MediaItem _item(String name, {MediaType type = MediaType.audio}) =>
    MediaItem.fromSource('D:/media/$name', type: type, title: name);

void main() {
  testWidgets(
    'add-to-playlist sheet supports existing, new playlist and type separation',
    (tester) async {
      final db = SuonaDatabase.openInMemory();
      final repo = PlaylistRepository(db);
      addTearDown(db.close);
      final audioId = repo.create('音频列表');
      repo.addItems(audioId, [
        repo.draftFromMediaItem(_item('old.mp3')),
      ]);
      final videoId = repo.create('视频列表');
      repo.addItems(videoId, [
        repo.draftFromMediaItem(_item('old.mp4', type: MediaType.video)),
      ]);
      repo.create('空列表');

      AddToPlaylistResult? result;
      List<MediaItem> pending = <MediaItem>[_item('a.mp3'), _item('b.mp3')];

      await tester.pumpWidget(
        MaterialApp(
          theme: buildSuonaTheme(Brightness.light),
          home: Scaffold(
            body: Builder(
              builder: (context) => Center(
                child: FilledButton(
                  onPressed: () async {
                    result = await showAddToPlaylistSheet(
                      context: context,
                      repo: repo,
                      items: pending,
                    );
                  },
                  child: const Text('open-sheet'),
                ),
              ),
            ),
          ),
        ),
      );

      // 打开弹层：视频列表对音频禁用，音频列表可加入。
      await tester.tap(find.text('open-sheet'));
      await tester.pumpAndSettle();
      expect(find.text('添加到播放列表'), findsOneWidget);
      expect(find.text('新建播放列表并添加'), findsOneWidget);
      expect(find.text('音频列表'), findsOneWidget);
      expect(find.text('视频列表'), findsOneWidget);

      await tester.tap(find.text('视频列表'));
      await tester.pumpAndSettle();
      expect(find.text('添加到播放列表'), findsOneWidget);
      expect(repo.items(videoId).length, 1);

      await tester.tap(find.text('音频列表'));
      await tester.pumpAndSettle();
      expect(result, isNotNull);
      expect(result!.playlist.id, audioId);
      expect(result!.added, 2);
      expect(repo.items(audioId).length, 3);

      // 重复条目不会重复添加。
      pending = <MediaItem>[_item('a.mp3')];
      await tester.tap(find.text('open-sheet'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('音频列表'));
      await tester.pumpAndSettle();
      expect(result!.added, 0);
      expect(repo.items(audioId).length, 3);

      // 新建播放列表并同时添加。
      pending = <MediaItem>[_item('c.mp3')];
      await tester.tap(find.text('open-sheet'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('新建播放列表并添加'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '通勤');
      await tester.tap(find.text('创建并添加'));
      await tester.pumpAndSettle();
      expect(result!.playlist.name, '通勤');
      expect(result!.added, 1);
      expect(repo.items(result!.playlist.id).single.title, 'c.mp3');

      // 音频和视频混合选择会被拒绝。
      result = null;
      pending = <MediaItem>[
        _item('mix.mp3'),
        _item('mix.mp4', type: MediaType.video),
      ];
      await tester.tap(find.text('open-sheet'));
      await tester.pumpAndSettle();
      expect(find.text('音频和视频需要分开添加，请只选择同一种类型的条目'), findsOneWidget);
      expect(result, isNull);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('mobile queue can add a single item and selected items to playlist', (
    tester,
  ) async {
    final dir = Directory.systemTemp.createTempSync('suona_mq_pl_');
    final db = SuonaDatabase.openInMemory();
    final repo = PlaylistRepository(db);
    final targetId = repo.create('目标');
    final backend = _StubBackend();
    final playback = PlaybackService(backend: backend);
    addTearDown(() async {
      playback.dispose();
      await backend.dispose();
      db.close();
      try {
        dir.deleteSync(recursive: true);
      } catch (_) {}
    });
    await playback.playQueue(<MediaItem>[_item('a.mp3'), _item('b.mp3')]);

    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        theme: buildSuonaTheme(Brightness.light),
        home: MobileQueuePage(playback: playback, playlistRepo: repo),
      ),
    );
    await tester.pump();

    await tester.tap(find.byTooltip('添加到播放列表').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('目标'));
    await tester.pumpAndSettle();
    expect(repo.items(targetId).map((e) => e.title).toList(), ['a.mp3']);
    expect(find.textContaining('已添加 1 项到「目标」'), findsOneWidget);

    // 多选后批量添加。
    final allId = repo.create('全部');
    await tester.tap(find.byTooltip('多选'));
    await tester.pump();
    await tester.tap(find.byTooltip('全选'));
    await tester.pump();
    await tester.tap(find.byTooltip('添加选中到播放列表'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('全部'));
    await tester.pumpAndSettle();
    expect(repo.items(allId).length, 2);
    expect(tester.takeException(), isNull);
  });
}
