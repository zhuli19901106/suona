import 'package:flutter_test/flutter_test.dart';
import 'package:suona/core/media/media_classifier.dart';
import 'package:suona/core/models/media_item.dart';
import 'package:suona/core/utils/formatters.dart';
import 'package:suona/core/utils/natural_compare.dart';

void main() {
  group('media classification', () {
    test('classifies by extension case-insensitively', () {
      expect(classifyMediaName('Movie.MKV'), MediaType.video);
      expect(classifyMediaName('song.FLAC'), MediaType.audio);
      expect(classifyMediaName('photo.JPEG'), MediaType.image);
      expect(classifyMediaName('notes.txt'), isNull);
      expect(classifyMediaName('noext'), isNull);
      expect(classifyMediaExtension('.mp4'), MediaType.video);
    });

    test('classifies file uri and content uri', () {
      expect(classifyMediaUri('file:///D:/Videos/a%20b.webm'), MediaType.video);
      expect(
        classifyMediaUri('content://media/external/audio/media/42'),
        MediaType.audio,
      );
      expect(
        classifyMediaUri('content://media/external/images/media/42/photo.jpg'),
        MediaType.image,
      );
      expect(
        classifyMediaUri('content://com.example.documents/document/42'),
        isNull,
      );
    });

    test('classifies mime', () {
      expect(classifyMimeType('video/x-matroska'), MediaType.video);
      expect(classifyMimeType('audio/flac'), MediaType.audio);
      expect(classifyMimeType('image/webp'), MediaType.image);
      expect(classifyMimeType('application/pdf'), isNull);
    });

    test('subtitle and playlist extensions', () {
      expect(isSupportedSubtitleName('movie.zh.srt'), isTrue);
      expect(isSupportedSubtitleName('movie.ass'), isTrue);
      expect(isSupportedSubtitleName('movie.ssa'), isTrue);
      expect(isSupportedSubtitleName('movie.vtt'), isTrue);
      expect(isSupportedSubtitleName('movie.sub'), isFalse);
      expect(playlistExtensions.contains('m3u8'), isTrue);
    });
  });

  group('media uri normalization', () {
    test('windows path and file uri normalize to the same value', () {
      final a = normalizeMediaUri(r'D:\Music\A B.mp3');
      final b = normalizeMediaUri('file:///D:/Music/A%20B.mp3');
      expect(a, b);
      expect(a, 'file:///D:/Music/A%20B.mp3');
      expect(filePathFromMediaUri(a), r'D:\Music\A B.mp3');
    });

    test('drive letter case is normalized', () {
      expect(
        normalizeMediaUri(r'd:\music\a.mp3'),
        normalizeMediaUri(r'D:\music\a.mp3'),
      );
    });

    test('media key is case-insensitive for Windows file paths but not content uris', () {
      expect(
        mediaKeyForUri(r'D:\Music\C.mp3'),
        mediaKeyForUri('file:///d:/music/c.mp3'),
      );
      expect(
        mediaKeyForUri('content://media/external/audio/media/AbC'),
        isNot(mediaKeyForUri('content://media/external/audio/media/abc')),
      );
      final upper = MediaItem.fromSource(r'D:\Music\C.mp3');
      final lower = MediaItem.fromSource('D:/music/c.mp3');
      expect(upper.id, lower.id);
    });

    test('fromSource accepts an explicit stable id (Android SAF cache copies)', () {
      const saf =
          'content://com.android.providers.downloads.documents/document/msf%3A42';
      final a = MediaItem.fromSource(
        '/data/user/0/app.suona.player/cache/file_picker/uuid-1/clip.mp4',
        id: mediaKeyForUri(saf),
      );
      final b = MediaItem.fromSource(
        '/data/user/0/app.suona.player/cache/file_picker/uuid-2/clip.mp4',
        id: mediaKeyForUri(saf),
      );
      expect(a.id, mediaKeyForUri(saf));
      expect(a.id, b.id);
      expect(a.uri, isNot(b.uri));
    });

    test('content uri is kept as-is', () {
      const uri = 'content://media/external/audio/media/42';
      expect(normalizeMediaUri(uri), uri);
      expect(filePathFromMediaUri(uri), isNull);
    });

    test('posix path becomes file uri', () {
      expect(normalizeMediaUri('/home/me/a.mp3'), 'file:///home/me/a.mp3');
      expect(filePathFromMediaUri('file:///home/me/a.mp3'), '/home/me/a.mp3');
    });

    test('chinese characters round trip', () {
      final uri = normalizeMediaUri(r'D:\音乐\唢呐 独奏.mp3');
      expect(filePathFromMediaUri(uri), r'D:\音乐\唢呐 独奏.mp3');
    });
  });

  group('MediaItem', () {
    test('fromSource builds title and key', () {
      final item = MediaItem.fromSource(r'D:\Videos\My Film.2024.mkv');
      expect(item.type, MediaType.video);
      expect(item.title, 'My Film.2024');
      expect(item.fileName, 'My Film.2024.mkv');
      expect(item.id, mediaKeyForUri(item.uri));
      expect(item.uri, normalizeMediaUri(r'D:\Videos\My Film.2024.mkv'));
      expect(item.originPath, r'D:\Videos\My Film.2024.mkv');
    });

    test('json round trip keeps all fields', () {
      final item = MediaItem.fromSource(
        'content://media/external/video/media/7',
        type: MediaType.video,
        title: '第 7 讲',
        mime: 'video/mp4',
        durationMs: 3723000,
        width: 1920,
        height: 1080,
        artist: null,
        bucketName: '课程',
      );
      final back = MediaItem.fromJson(item.toJson());
      expect(back, item);
      expect(back.title, '第 7 讲');
      expect(back.duration, const Duration(seconds: 3723));
      expect(back.bucketName, '课程');
    });

    test('title falls back when metadata unknown', () {
      final item = MediaItem.fromSource('file:///home/me/song.mp3');
      expect(item.type, MediaType.audio);
      expect(item.title, 'song');
    });
  });

  group('naturalCompare', () {
    test('orders embedded numbers numerically', () {
      final names = ['第10课', '第2课', '第1课', '第02课'];
      names.sort(naturalCompare);
      expect(names.first, '第1课');
      // 数值相同时（02 与 2），用原字符串做确定性的稳定排序。
      expect(names.indexOf('第02课'), lessThan(names.indexOf('第2课')));
      expect(names.indexOf('第2课'), lessThan(names.indexOf('第10课')));
      expect(naturalCompare('a2', 'a10'), lessThan(0));
      expect(naturalCompare('file01', 'file1'), isNot(0));
      expect(naturalCompare('File', 'file'), lessThan(0));
    });

    test('compares case-insensitively first', () {
      expect(naturalCompare('b', 'A'), greaterThan(0));
      expect(naturalCompare('1', 'a'), lessThan(0));
    });

    test('handles empty and prefix strings', () {
      expect(naturalCompare('', ''), 0);
      expect(naturalCompare('', 'a'), lessThan(0));
      expect(naturalCompare('abc', 'abcd'), lessThan(0));
      expect(naturalCompare('9', '10'), lessThan(0));
    });
  });

  group('formatters', () {
    test('duration formats minutes, seconds and hours', () {
      expect(formatDuration(null), '--:--');
      expect(formatDuration(Duration.zero), '00:00');
      expect(formatDuration(const Duration(minutes: 2, seconds: 30)), '02:30');
      expect(
        formatDuration(const Duration(seconds: 59, milliseconds: 999)),
        '00:59',
      );
      expect(
        formatDuration(const Duration(hours: 1, minutes: 2, seconds: 3)),
        '1:02:03',
      );
      expect(formatLongDuration(const Duration(minutes: 5)), '0:05:00');
    });

    test('bytes and resolution', () {
      expect(formatBytes(512), '512 B');
      expect(formatBytes(1536), '1.5 KB');
      expect(formatBytes(5 * 1024 * 1024), '5.0 MB');
      expect(formatResolution(1920, 1080), '1920×1080');
      expect(formatResolution(null, 10), '--');
    });

    test('history progress label', () {
      expect(
        formatHistoryProgress(position: Duration.zero, completed: true),
        '已播完',
      );
      expect(
        formatHistoryProgress(
          position: const Duration(seconds: 3),
          completed: false,
        ),
        '播放过',
      );
      expect(
        formatHistoryProgress(
          position: const Duration(seconds: 9),
          completed: false,
        ),
        '播到 00:09',
      );
      expect(
        formatHistoryProgress(
          position: const Duration(seconds: 131),
          completed: false,
        ),
        '播到 02:11',
      );
      expect(
        formatHistoryProgress(
          position: const Duration(seconds: 20),
          completed: true,
        ),
        '已播完',
      );
    });

    test('speed formatting', () {
      expect(formatSpeed(1.0), '1.0×');
      expect(formatSpeed(1.5), '1.5×');
      expect(formatSpeed(1.25), '1.25×');
      expect(formatSpeed(0.5), '0.5×');
    });

    test('sanitizeFileName', () {
      expect(sanitizeFileName('a/b:c*?.mp4'), 'a_b_c__.mp4');
      expect(sanitizeFileName('  '), 'file');
      expect(sanitizeFileName('CON'), '_CON');
      expect(sanitizeFileName('name. '), 'name');
    });
  });
}
