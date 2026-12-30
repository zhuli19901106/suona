import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:suona/core/media/media_classifier.dart';
import 'package:suona/core/models/media_item.dart';
import 'package:suona/core/models/playback.dart';
import 'package:suona/data/db/playlist_repository.dart';
import 'package:suona/data/db/suona_database.dart';
import 'package:suona/features/playlists/playlist_rules.dart';

void main() {
  late SuonaDatabase db;
  late PlaylistRepository repo;

  setUp(() {
    db = SuonaDatabase.openInMemory();
    repo = PlaylistRepository(db);
  });

  tearDown(() => db.close());

  PlaylistEntry draft(
    String name, {
    MediaType type = MediaType.audio,
    int? dur,
    int? size,
  }) {
    final uri = 'D:/media/$name';
    return PlaylistEntry(
      uri: uri,
      mediaKey: mediaKeyForUri(uri),
      title: name.split('.').first,
      type: type,
      durationMs: dur,
      sizeBytes: size,
      addedAtMs: DateTime.now().millisecondsSinceEpoch,
    );
  }

  test('create / list / validate / rename / delete', () {
    final id = repo.create('法律课');
    expect(repo.list().single.name, '法律课');
    expect(() => repo.create('法律课'), throwsA(isA<PlaylistException>()));
    expect(() => repo.create('   '), throwsA(isA<PlaylistException>()));
    repo.rename(id, '法律课 2026');
    expect(repo.find(id)!.name, '法律课 2026');
    repo.addItems(id, [draft('a.mp3', dur: 1000)]);
    repo.delete(id);
    expect(repo.list(), isEmpty);
    expect(repo.find(id), isNull);
  });

  test(
    'addItems dedupes, keeps mixed media, supports move/sort/dedupe/remove',
    () {
      final id = repo.create('混合列表');
      final added = repo.addItems(id, [
        draft('第10课.mp3', dur: 3000),
        draft('第2课.mp3', dur: 1000),
        draft('第1课.mp3', dur: 2000),
        draft('第2课.mp3', dur: 1000), // 重复
        draft('cover.jpg', type: MediaType.image), // 图片也允许进入列表
        draft('clip.mp4', type: MediaType.video, dur: 5000),
      ]);
      expect(added, 5);
      expect(repo.items(id).map((e) => e.title).toList(), [
        '第10课',
        '第2课',
        '第1课',
        'cover',
        'clip',
      ]);

      repo.sort(id, PlaylistSortField.name, true);
      expect(repo.items(id).map((e) => e.title).toList(), [
        'clip',
        'cover',
        '第1课',
        '第2课',
        '第10课',
      ]);

      repo.sort(id, PlaylistSortField.duration, false);
      expect(repo.items(id).map((e) => e.title).toList(), [
        'clip',
        '第10课',
        '第1课',
        '第2课',
        'cover',
      ]);

      repo.move(id, 0, 4); // clip 移到最后
      expect(repo.items(id).last.title, 'clip');

      repo.removeAt(id, 0);
      expect(repo.items(id).length, 4);

      expect(repo.dedupe(id), 0);
      expect(repo.removeWhere(id, (e) => e.title == '第1课'), 1);
      expect(repo.items(id).length, 3);
    },
  );

  test('playableTypes reports audio/video kinds and ignores images', () {
    final empty = repo.create('空列表');
    expect(repo.playableTypes(empty), isEmpty);
    final audioId = repo.create('音频');
    repo.addItems(audioId, [
      draft('a.mp3'),
      draft('cover.jpg', type: MediaType.image),
    ]);
    expect(repo.playableTypes(audioId), <MediaType>{MediaType.audio});
    final videoId = repo.create('视频');
    repo.addItems(videoId, [draft('clip.mp4', type: MediaType.video)]);
    expect(repo.playableTypes(videoId), <MediaType>{MediaType.video});
    final mixed = repo.create('混合');
    repo.addItems(mixed, [
      draft('x.mp3'),
      draft('y.mp4', type: MediaType.video),
    ]);
    expect(repo.playableTypes(mixed), <MediaType>{
      MediaType.audio,
      MediaType.video,
    });
  });

  test('removeIndices removes multiple entries in one rewrite', () {
    final id = repo.create('批量删除');
    repo.addItems(id, [
      draft('a.mp3'),
      draft('b.mp3'),
      draft('c.mp3'),
      draft('d.jpg', type: MediaType.image),
    ]);
    expect(repo.removeIndices(id, <int>{1, 3}), 2);
    expect(repo.items(id).map((e) => e.title).toList(), ['a', 'c']);
    expect(repo.find(id)!.itemCount, 2);
    expect(repo.removeIndices(id, <int>{9}), 0);
  });

  test('save queue as playlist and unique naming', () {
    final items = [
      MediaItem.fromSource(
        'D:/m/a.mp3',
        type: MediaType.audio,
        durationMs: 1000,
      ),
      MediaItem.fromSource(
        'D:/m/b.mp4',
        type: MediaType.video,
        durationMs: 2000,
      ),
    ];
    final q = QueueState(
      entries: [for (final i in items) QueueEntry(item: i)],
      currentIndex: 0,
      mode: PlayMode.sequentialLoop,
    );
    final p1 = repo.saveQueueAsPlaylist('我的队列', q.entries);
    final p2 = repo.saveQueueAsPlaylist('我的队列', q.entries);
    expect(p1.name, '我的队列');
    expect(p2.name, '我的队列 (2)');
    expect(repo.items(p1.id).length, 2);
    expect(repo.find(p1.id)!.totalDurationMs, 3000);
    expect(p1.itemCount, 2);
  });

  test('addItems prepend puts newest entries first; default appends', () {
    final id = repo.create('最近添加');
    repo.addItems(id, [draft('old1.mp3'), draft('old2.mp3')]);
    repo.addItems(id, [draft('new1.mp3'), draft('new2.mp3')], prepend: true);
    expect(repo.items(id).map((e) => e.title).toList(), [
      'new1',
      'new2',
      'old1',
      'old2',
    ]);
    // 重复条目不重复插入
    expect(
      repo.addItems(id, [draft('new1.mp3'), draft('new3.mp3')], prepend: true),
      1,
    );
    expect(repo.items(id).first.title, 'new3');
  });

  test('shuffle reorders entries in place and persists; addedAt desc sort', () {
    final id = repo.create('乱序测试');
    repo.addItems(id, [
      for (var i = 1; i <= 8; i++) draft('track$i.mp3', dur: i * 1000),
    ]);
    final before = repo.items(id).map((e) => e.title).toList();
    repo.shuffle(id, random: Random(42));
    final after = repo.items(id).map((e) => e.title).toList();
    expect(after.toSet(), before.toSet());
    expect(after, isNot(before));
    // 已持久化：重新读取仍是打乱后的顺序
    expect(repo.items(id).map((e) => e.title).toList(), after);

    // 只有 1 项时不报错不改动
    final single = repo.create('单项');
    repo.addItems(single, [draft('one.mp3', dur: 1000)]);
    repo.shuffle(single, random: Random(1));
    expect(repo.items(single).map((e) => e.title).toList(), ['one']);

    // 添加时间升/降序（稳定保留相等项的原相对顺序）
    final id2 = repo.create('时间排序');
    repo.addItems(id2, [
      PlaylistEntry(
        uri: 'D:/t/b.mp3',
        mediaKey: mediaKeyForUri('D:/t/b.mp3'),
        title: 'b',
        type: MediaType.audio,
        addedAtMs: 200,
      ),
      PlaylistEntry(
        uri: 'D:/t/c.mp3',
        mediaKey: mediaKeyForUri('D:/t/c.mp3'),
        title: 'c',
        type: MediaType.audio,
        addedAtMs: 100,
      ),
      PlaylistEntry(
        uri: 'D:/t/a.mp3',
        mediaKey: mediaKeyForUri('D:/t/a.mp3'),
        title: 'a',
        type: MediaType.audio,
        addedAtMs: 300,
      ),
    ]);
    repo.sort(id2, PlaylistSortField.addedAt, true);
    expect(repo.items(id2).map((e) => e.title).toList(), ['c', 'b', 'a']);
    repo.sort(id2, PlaylistSortField.addedAt, false);
    expect(repo.items(id2).map((e) => e.title).toList(), ['a', 'b', 'c']);
  });

  test('import M3U8 with relative paths, skip unsupported and duplicate; export round trip', () {
    const m3u =
        '#EXTM3U\n'
        '#EXTINF:10,第一首\n'
        'a.mp3\n'
        '#EXTINF:20,Second\n'
        'b.flac\n'
        '#EXTINF:30,Second again\n'
        'b.flac\n'
        'https://example.com/stream.mp3\n'
        'D:\\pics\\cover.jpg\n'
        '#EXTINF:5,Clip\n'
        'D:\\videos\\clip.mp4\n';
    final res = repo.importM3u8(m3u, baseDir: r'D:\lists', name: '导入测试');
    expect(res.added, 4);
    expect(res.skippedDuplicate, 1);
    expect(res.skippedRemote, 1);
    expect(res.skippedUnsupported, 0);
    expect(repo.items(res.playlist.id).map((e) => e.title).toList(), [
      '第一首',
      'Second',
      'cover',
      'Clip',
    ]);
    expect(repo.items(res.playlist.id).first.uri, 'file:///D:/lists/a.mp3');

    final exported = repo.exportM3u8(res.playlist.id);
    expect(exported, contains('#EXTINF:10,第一首'));
    expect(exported, contains(r'D:\lists\a.mp3'));

    final res2 = repo.importM3u8(exported, name: '导入测试');
    expect(res2.playlist.name, '导入测试 (2)');
    expect(res2.added, 4);
  });

  test('toMediaItem keeps stored mediaKey (Android SAF / cache copy keys stay stable)', () {
    final id = repo.create('稳定键');
    const safKey = 'stable-key-from-saf-uri';
    repo.addItems(id, [
      PlaylistEntry(
        uri: 'file:///data/user/0/app.suona.player/cache/file_picker/uuid-1/clip.mp4',
        mediaKey: safKey,
        title: 'clip',
        type: MediaType.video,
        durationMs: 5000,
        sizeBytes: 100,
        addedAtMs: 1,
      ),
    ]);
    final item = repo.items(id).single.toMediaItem();
    expect(item.id, safKey);
    expect(item.id, isNot(mediaKeyForUri(item.uri)));
    expect(
      item.uri,
      'file:///data/user/0/app.suona.player/cache/file_picker/uuid-1/clip.mp4',
    );
    expect(item.type, MediaType.video);
    expect(item.durationMs, 5000);
  });
}
