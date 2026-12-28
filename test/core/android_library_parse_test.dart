import 'package:flutter_test/flutter_test.dart';
import 'package:suona/core/media/media_classifier.dart';
import 'package:suona/core/models/media_item.dart';
import 'package:suona/platform/android/android_bridge.dart';

void main() {
  group('AndroidBridge.parseLibraryItems', () {
    test(
      'maps MediaStore audio rows to MediaItems with stable content-uri keys',
      () {
        final raw = <Object?>[
          <String, Object?>{
            'uri': 'content://media/external/audio/media/34',
            'name': 'sample_tone.wav',
            'title': 'sample_tone',
            'artist': '<unknown>',
            'album': 'My Album',
            'durationMs': 12000,
            'sizeBytes': 2116844,
            'dateAddedMs': 1700000000000,
            'mime': 'audio/x-wav',
            'folder': 'Music/SuonaTest/',
          },
          <String, Object?>{
            'uri': 'content://media/external/audio/media/35',
            'name': '第2课.mp3',
            'title': '   ',
            'artist': '老师',
            'durationMs': 0,
            'sizeBytes': 0,
          },
        ];
        final items = AndroidBridge.parseLibraryItems(raw, MediaType.audio);
        expect(items.length, 2);
        final a = items[0];
        expect(a.type, MediaType.audio);
        expect(a.uri, 'content://media/external/audio/media/34');
        expect(a.id, mediaKeyForUri('content://media/external/audio/media/34'));
        expect(a.fileName, 'sample_tone.wav');
        expect(a.title, 'sample_tone');
        expect(a.artist, isNull); // <unknown> 归一为 null
        expect(a.album, 'My Album');
        expect(a.durationMs, 12000);
        expect(a.sizeBytes, 2116844);
        expect(a.dateAddedMs, 1700000000000);
        expect(a.relativePath, 'Music/SuonaTest/');
        final b = items[1];
        expect(b.fileName, '第2课.mp3');
        expect(b.title, '第2课'); // 空标题回退为文件名（去扩展名）
        expect(b.artist, '老师');
      },
    );

      test(
        'filters unsupported encrypted formats such as KGM/NCM from MediaStore rows',
        () {
          final raw = <Object?>[
            <String, Object?>{
              'uri': 'content://media/external/audio/media/40',
              'name': 'secret.kgm',
              'title': 'secret',
              'mime': 'audio/kgm',
              'durationMs': 180000,
            },
            <String, Object?>{
              'uri': 'content://media/external/audio/media/41',
              'name': 'cloud.ncm',
              'title': 'cloud',
              'mime': 'audio/ncm',
            },
            <String, Object?>{
              'uri': 'content://media/external/audio/media/42',
              'name': 'ok.mp3',
              'title': 'ok',
              'mime': 'audio/mpeg',
            },
          ];
          final items = AndroidBridge.parseLibraryItems(raw, MediaType.audio);
          expect(items.map((e) => e.fileName).toList(), ['ok.mp3']);

          final videos = AndroidBridge.parseLibraryItems(<Object?>[
            <String, Object?>{
              'uri': 'content://media/external/video/media/43',
              'name': 'clip.kgm',
              'mime': 'video/mp4',
            },
          ], MediaType.video);
          expect(videos, isEmpty);
        },
      );

      test(
        'maps video and image rows, skips malformed entries, tolerates null',
        () {
        final raw = <Object?>[
          <String, Object?>{
            'uri': 'content://media/external/video/media/7',
            'name': 'clip.mkv',
            'title': 'clip',
            'durationMs': 14000,
            'sizeBytes': 1562611,
            'width': 640,
            'height': 360,
            'bucketName': 'Download',
          },
          <String, Object?>{'name': 'no_uri.mp4'},
          'not-a-map',
        ];
        final videos = AndroidBridge.parseLibraryItems(raw, MediaType.video);
        expect(videos.length, 1);
        final v = videos.single;
        expect(v.type, MediaType.video);
        expect(v.fileName, 'clip.mkv');
        expect(v.width, 640);
        expect(v.height, 360);
        expect(v.bucketName, 'Download');
        expect(AndroidBridge.parseLibraryItems(null, MediaType.image), isEmpty);
        final images = AndroidBridge.parseLibraryItems(<Object?>[
          <String, Object?>{
            'uri': 'content://media/external/images/media/36',
            'name': 'sample_photo.png',
            'sizeBytes': 10922,
            'width': 1600,
            'height': 900,
          },
        ], MediaType.image);
        expect(images.single.type, MediaType.image);
        expect(images.single.title, 'sample_photo');
      },
    );
  });

  group('AndroidBridge.parseLibraryFolders', () {
    test(
      'maps folder aggregates, keeps root, falls back name, skips empty',
      () {
        final raw = <Object?>[
          <String, Object?>{
            'path': 'Music/SuonaTest/',
            'name': 'SuonaTest',
            'count': 3,
          },
          <String, Object?>{'path': '', 'name': '根目录', 'count': 2},
          <String, Object?>{
            'path': 'Movies/Sub/Folder/',
            'name': '',
            'count': 1,
          },
          <String, Object?>{'path': 'Empty/', 'name': 'Empty', 'count': 0},
          'not-a-map',
          <String, Object?>{'name': 'NoPath', 'count': 5},
        ];
        final folders = AndroidBridge.parseLibraryFolders(raw);
        expect(folders.map((f) => f.name).toList(), <String>[
          'SuonaTest',
          '根目录',
          'Folder',
          'NoPath',
        ]);
        expect(folders[0].path, 'Music/SuonaTest/');
        expect(folders[0].count, 3);
        expect(folders[1].path, '');
        expect(folders[1].count, 2);
        expect(folders[3].path, '');
        expect(AndroidBridge.parseLibraryFolders(null), isEmpty);
      },
    );
  });
}
