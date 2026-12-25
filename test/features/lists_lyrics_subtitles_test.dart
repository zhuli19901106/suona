import 'package:flutter_test/flutter_test.dart';
import 'package:suona/core/media/media_classifier.dart';
import 'package:suona/features/audio_player/lyrics_parser.dart';
import 'package:suona/features/history/history_grouping.dart';
import 'package:suona/features/playlists/m3u.dart';
import 'package:suona/features/playlists/playlist_rules.dart';
import 'package:suona/features/video_player/subtitle_finder.dart';

void main() {
  group('M3U parser', () {
    test('parses EXTINF, relative paths, absolute paths and skips unsupported lines', () {
      const text =
          '\uFEFF#EXTM3U\r\n'
          '#EXTINF:123,My Song\r\n'
          r'C:\Music\a.mp3'
          '\r\n'
          '#EXTINF:45.5,\r\n'
          'sub/b c.flac\r\n'
          '#EXTINF:-1,Cover\r\n'
          r'D:\pics\cover.jpg'
          '\r\n'
          '#EXTINF:10,Remote\r\n'
          'https://example.com/stream.mp3\r\n'
          '# a comment\r\n'
          '#EXTINF:60,No base\r\n'
          'relative/no-base.mp3\r\n'
          'ftp://host/file.mp3\r\n'
          r'D:\Videos\clip.mkv'
          '\r\n';
      final result = M3uParser.parse(text, baseDir: r'D:\lists');
      expect(result.entries.length, 5);
      expect(result.entries[0].title, 'My Song');
      expect(result.entries[0].type, MediaType.audio);
      expect(result.entries[0].durationMs, 123000);
      expect(result.entries[0].uri, 'file:///C:/Music/a.mp3');
      expect(result.entries[1].title, 'b c');
      expect(result.entries[1].uri, 'file:///D:/lists/sub/b%20c.flac');
      expect(result.entries[1].durationMs, 45500);
      expect(result.entries[2].title, 'Cover');
      expect(result.entries[2].type, MediaType.image);
      expect(result.entries[2].uri, 'file:///D:/pics/cover.jpg');
      // 相对路径在提供 baseDir 时相对 baseDir 解析。
      expect(result.entries[3].title, 'No base');
      expect(result.entries[3].type, MediaType.audio);
      expect(result.entries[3].uri, 'file:///D:/lists/relative/no-base.mp3');
      expect(result.entries[3].durationMs, 60000);
      // 没有 EXTINF 的裸路径（绝对路径）也可以成为条目，标题回退到文件名。
      expect(result.entries[4].title, 'clip');
      expect(result.entries[4].type, MediaType.video);
      expect(result.entries.map((e) => e.type).toSet(), {
        MediaType.audio,
        MediaType.video,
        MediaType.image,
      });
      expect(result.skippedUnsupported, 0);
      expect(result.skippedRemote, 2); // https 与 ftp
      expect(result.skippedInvalid, 0);
    });

    test('relative path without baseDir is skipped as invalid', () {
      final result = M3uParser.parse('#EXTM3U\n#EXTINF:5,Rel\nsub/a.mp3\n');
      expect(result.entries, isEmpty);
      expect(result.skippedInvalid, 1);
    });

    test('content uris keep scheme and infer type from path', () {
      final result = M3uParser.parse(
        '#EXTM3U\n#EXTINF:90,Lesson\ncontent://media/external/audio/media/42\n'
        '#EXTINF:30,Clip\ncontent://media/external/video/media/7\n',
      );
      expect(result.entries.length, 2);
      expect(result.entries[0].type, MediaType.audio);
      expect(result.entries[0].uri, 'content://media/external/audio/media/42');
      expect(result.entries[0].title, 'Lesson');
      expect(result.entries[1].type, MediaType.video);
    });

    test('EXTINF title with comma keeps the rest of the line', () {
      final result = M3uParser.parse(
        '#EXTINF:10,Artist - Title, Part 2\nD:\\a\\x.mp3\n',
      );
      expect(result.entries.single.title, 'Artist - Title, Part 2');
    });

    test('handles plain list without EXTINF and ignores comments', () {
      final result = M3uParser.parse(
        'D:\\a\\1.mp3\n#comment\nD:\\a\\2.flac\nD:\\a\\notes.txt\n',
      );
      expect(result.entries.map((e) => e.title).toList(), ['1', '2']);
      expect(result.skippedUnsupported, 1);
    });

    test('empty input yields empty result', () {
      final result = M3uParser.parse('');
      expect(result.entries, isEmpty);
      expect(result.skippedTotal, 0);
    });

    test('writer round trips through parser', () {
      // Writer 需要规范化 URI 来自 parser；这里直接写路径应可被 parser 读回。
      final writer = M3uWriter.write(const <M3uEntry>[
        M3uEntry(
          uri: 'file:///D:/Music/a.mp3',
          title: 'Song, One',
          type: MediaType.audio,
          durationMs: 125000,
        ),
        M3uEntry(
          uri: 'content://media/external/audio/media/42',
          title: 'Lesson',
          type: MediaType.audio,
          durationMs: 30000,
        ),
      ]);
      expect(writer.startsWith('#EXTM3U\n'), isTrue);
      expect(
        writer.contains('#EXTINF:125,Song, One\nD:\\Music\\a.mp3\n'),
        isTrue,
      );
      final parsed = M3uParser.parse(writer);
      expect(parsed.entries.length, 2);
      expect(parsed.entries[0].uri, 'file:///D:/Music/a.mp3');
      expect(parsed.entries[0].title, 'Song, One');
      expect(parsed.entries[1].uri, 'content://media/external/audio/media/42');
      expect(parsed.entries[1].title, 'Lesson');
      expect(parsed.entries.skip(2), isEmpty);
    });

    test(
      'writer sanitizes newlines in title and writes -1 for unknown duration',
      () {
        final out = M3uWriter.write(const [
          M3uEntry(
            uri: 'content://media/external/video/media/7',
            title: 'Line1\nLine2',
            type: MediaType.video,
          ),
        ]);
        expect(out.contains('#EXTINF:-1,Line1 Line2\n'), isTrue);
      },
    );
  });

  group('playlist rules', () {
    test('validatePlaylistName', () {
      expect(validatePlaylistName('  '), PlaylistNameError.empty);
      expect(validatePlaylistName(''), PlaylistNameError.empty);
      expect(validatePlaylistName('a' * 100), isNull);
      expect(validatePlaylistName('a' * 101), PlaylistNameError.tooLong);
      expect(validatePlaylistName('第' * 100), isNull);
      expect(validatePlaylistName('第' * 101), PlaylistNameError.tooLong);
      expect(
        validatePlaylistName('法律课', otherNames: ['法律课', '音乐']),
        PlaylistNameError.duplicate,
      );
      expect(
        validatePlaylistName('  法律课  ', otherNames: ['法律课']),
        PlaylistNameError.duplicate,
      );
      expect(
        validatePlaylistName('Music', otherNames: ['music']),
        PlaylistNameError.duplicate,
      );
      expect(validatePlaylistName('新列表', otherNames: ['法律课']), isNull);
      expect(validatePlaylistName('法律课', otherNames: []), isNull);
      expect(
        playlistNameErrorText(PlaylistNameError.duplicate),
        contains('同名'),
      );
    });

    PlaylistSortableItem item(
      String title, {
      String? uri,
      int? dur,
      int? size,
      int add = 0,
    }) => PlaylistSortableItem(
      uri: uri ?? 'D:/media/$title.mp3',
      title: title,
      type: MediaType.audio,
      durationMs: dur,
      sizeBytes: size,
      addedAtMs: add,
    );

    test('sort by name natural, asc and desc', () {
      final items = [item('第10课'), item('第2课'), item('第1课')];
      expect(
        sortPlaylistItems(
          items,
          PlaylistSortField.name,
        ).map((e) => e.title).toList(),
        ['第1课', '第2课', '第10课'],
      );
      expect(
        sortPlaylistItems(
          items,
          PlaylistSortField.name,
          ascending: false,
        ).map((e) => e.title).toList(),
        ['第10课', '第2课', '第1课'],
      );
    });

    test('sort by duration puts nulls last in both directions', () {
      final items = [item('a', dur: 3000), item('b'), item('c', dur: 1000)];
      expect(
        sortPlaylistItems(
          items,
          PlaylistSortField.duration,
        ).map((e) => e.title).toList(),
        ['c', 'a', 'b'],
      );
      expect(
        sortPlaylistItems(
          items,
          PlaylistSortField.duration,
          ascending: false,
        ).map((e) => e.title).toList(),
        ['a', 'c', 'b'],
      );
    });

    test('sort by addedAt and size', () {
      final items = [
        item('a', add: 20, size: 50),
        item('b', add: 10, size: 100),
        item('c', add: 30),
      ];
      expect(
        sortPlaylistItems(
          items,
          PlaylistSortField.addedAt,
        ).map((e) => e.title).toList(),
        ['b', 'a', 'c'],
      );
      expect(
        sortPlaylistItems(
          items,
          PlaylistSortField.addedAt,
          ascending: false,
        ).map((e) => e.title).toList(),
        ['c', 'a', 'b'],
      );
      expect(
        sortPlaylistItems(
          items,
          PlaylistSortField.size,
        ).map((e) => e.title).toList(),
        ['a', 'b', 'c'],
      );
      expect(
        sortPlaylistItems(
          items,
          PlaylistSortField.size,
          ascending: false,
        ).map((e) => e.title).toList(),
        ['b', 'a', 'c'],
      );
    });

    test('dedupe keeps first by normalized uri', () {
      final items = [
        item('a', uri: r'D:\Music\a.mp3'),
        item('b', uri: 'file:///D:/Music/a.mp3'),
        item('c', uri: 'D:/Music/c.mp3'),
        item('c2', uri: r'd:\Music\C.mp3'),
        item('content', uri: 'content://media/external/audio/media/1'),
      ];
      final deduped = dedupePlaylistItems(items);
      expect(deduped.map((e) => e.title).toList(), ['a', 'c', 'content']);
    });
  });

  group('history grouping', () {
    test('splits today and earlier by local calendar day', () {
      final now = DateTime(2026, 12, 25, 10, 30);
      final records = <DateTime>[
        DateTime(2026, 12, 25, 9, 0),
        DateTime(2026, 12, 25, 0, 0, 1),
        DateTime(2026, 12, 24, 23, 59, 59),
        DateTime(2025, 12, 25, 12, 0), // 去年同月同日仍属“更早”
      ];
      final groups = groupHistoryByDay(records, (d) => d, now: now);
      expect(groups.length, 2);
      expect(groups[0].label, '今天');
      expect(groups[0].entries, [records[0], records[1]]);
      expect(groups[1].label, '更早');
      expect(groups[1].entries, [records[2], records[3]]);
    });

    test('omits empty groups and handles empty input', () {
      final now = DateTime(2026, 12, 25, 10);
      expect(groupHistoryByDay<DateTime>([], (d) => d, now: now), isEmpty);
      final onlyEarlier = groupHistoryByDay(
        [DateTime(2026, 12, 24)],
        (d) => d,
        now: now,
      );
      expect(onlyEarlier.length, 1);
      expect(onlyEarlier.single.label, '更早');
      final onlyToday = groupHistoryByDay(
        [DateTime(2026, 12, 25, 1)],
        (d) => d,
        now: now,
      );
      expect(onlyToday.single.label, '今天');
    });

    test('throws? no: accepts UTC timestamps and converts to local', () {
      final now = DateTime(2026, 12, 25, 10);
      final utcRecord = DateTime(2025, 1, 1, 0, 0).toUtc();
      final groups = groupHistoryByDay([utcRecord], (d) => d, now: now);
      expect(groups.single.label, '更早');
    });
  });

  group('LRC lyrics parser', () {
    test('parses timed lines with metadata and sorts by time', () {
      const lrc =
          '[ti:Song]\n'
          '[ar:Artist]\n'
          '[00:10.00]Second\n'
          '[00:01.50]First\n'
          '[00:20.05]Third 2-digit\n'
          '[00:30.500]Fourth 3-digit\n';
      final lines = LyricsParser.parse(lrc);
      expect(lines.length, 4);
      expect(
        lines[0],
        const LyricLine(time: Duration(milliseconds: 1500), text: 'First'),
      );
      expect(lines[1].time, const Duration(seconds: 10));
      expect(
        lines[2],
        const LyricLine(
          time: Duration(milliseconds: 20050),
          text: 'Third 2-digit',
        ),
      );
      expect(
        lines[3],
        const LyricLine(
          time: Duration(milliseconds: 30500),
          text: 'Fourth 3-digit',
        ),
      );
      expect(LyricsParser.hasTiming(lines), isTrue);
    });

    test('expands multiple timestamps on one line', () {
      final lines = LyricsParser.parse('[00:01.00][00:02.50][01:03]Chorus\n');
      expect(lines.length, 3);
      expect(lines.every((l) => l.text == 'Chorus'), isTrue);
      expect(lines.map((l) => l.time!.inMilliseconds).toList(), [
        1000,
        2500,
        63000,
      ]);
    });

    test('applies positive offset by moving lyrics earlier', () {
      final lines = LyricsParser.parse('[offset:500]\n[00:10.00]Hello\n');
      expect(lines.single.time, const Duration(milliseconds: 9500));
    });

    test('applies negative offset by moving lyrics later', () {
      final lines = LyricsParser.parse(
        '[offset:-500]\n[00:10.00]Hello\n[00:00.10]Start\n',
      );
      expect(lines[0].text, 'Start');
      expect(lines[0].time, const Duration(milliseconds: 600));
      expect(lines[1].text, 'Hello');
      expect(lines[1].time, const Duration(milliseconds: 10500));
    });

    test('clamps timestamps before zero to zero', () {
      final lines = LyricsParser.parse('[offset:500]\n[00:00.10]Start\n');
      expect(lines.single.time, Duration.zero);
    });

    test('supports minute-second dot separator and long minutes', () {
      final lines = LyricsParser.parse('[00:05]A\n[100:00.00]B\n[00:02.05]C\n');
      expect(lines[0].text, 'C');
      expect(lines[0].time, const Duration(milliseconds: 2050));
      expect(lines[1].time, const Duration(seconds: 5));
      expect(lines[2].time, const Duration(minutes: 100));
    });

    test('line with timestamp not at line start or inside text is not treated as timed line', () {
      final lines = LyricsParser.parse('[00:01.00]A [00:02.00] B\n');
      // 第一个时间戳在行首，其后的 "[00:02.00]" 属于歌词文本，不再拆分。
      expect(lines.length, 1);
      expect(lines.single.text, 'A [00:02.00] B');
      final plain = LyricsParser.parse('Hello [00:01.00] world\n');
      expect(plain.single.time, isNull);
      expect(plain.single.text, 'Hello [00:01.00] world');
    });

    test('falls back to plain text lyrics when no timestamps exist', () {
      final lines = LyricsParser.parse(
        '\uFEFF[ti:Title]\r\n[ar:Someone]\r\n\r\nLine one\r\nLine two\r\n',
      );
      expect(lines.map((l) => l.text).toList(), ['Line one', 'Line two']);
      expect(lines.every((l) => l.time == null), isTrue);
      expect(LyricsParser.hasTiming(lines), isFalse);
    });

    test('empty or metadata-only content yields empty list', () {
      expect(LyricsParser.parse(''), isEmpty);
      expect(LyricsParser.parse('[ti:T]\n[ar:A]\n'), isEmpty);
    });

    test('activeIndexAt binary search boundaries', () {
      final lines = LyricsParser.parse(
        '[00:01.00]a\n[00:02.00]b\n[00:03.00]c\n',
      );
      int idx(int ms) =>
          LyricsParser.activeIndexAt(lines, Duration(milliseconds: ms));
      expect(idx(0), -1);
      expect(idx(999), -1);
      expect(idx(1000), 0);
      expect(idx(1999), 0);
      expect(idx(2000), 1);
      expect(idx(2500), 1);
      expect(idx(3000), 2);
      expect(idx(60000), 2);
      expect(
        LyricsParser.activeIndexAt(
          LyricsParser.parse('plain'),
          const Duration(seconds: 5),
        ),
        -1,
      );
      expect(
        LyricsParser.activeIndexAt(const [], const Duration(seconds: 5)),
        -1,
      );
    });
  });

  group('subtitle finder', () {
    test('matches exact, language-tagged and other prefix subtitles in priority order', () {
      final files = [
        'movie.srt',
        'movie.en.srt',
        'movie.zh.srt',
        'movie.chs.ass',
        'movie.forced.vtt',
        'movie2.srt',
        'other.srt',
        'movie.txt',
        'movie.zh.srt.bak',
      ];
      final result = findSiblingSubtitles('movie.mkv', files);
      expect(result, [
        'movie.srt',
        'movie.chs.ass',
        'movie.zh.srt',
        'movie.en.srt',
        'movie.forced.vtt',
      ]);
    });

    test('is case-insensitive and handles uppercase extensions', () {
      final result = findSiblingSubtitles('Movie.MP4', [
        'movie.SRT',
        'MOVIE.ZH.SRT',
      ]);
      expect(result, ['movie.SRT', 'MOVIE.ZH.SRT']);
    });

    test('does not match when stem is only a prefix without dot separator', () {
      expect(
        findSiblingSubtitles('movie.mkv', ['movie2.srt', 'movies.srt']),
        isEmpty,
      );
    });

    test('handles names with dots and no subtitle found', () {
      final result = findSiblingSubtitles('My.Film.2024.mkv', [
        'My.Film.2024.chs.srt',
        'My.Film.2024.srt',
      ]);
      expect(result, ['My.Film.2024.srt', 'My.Film.2024.chs.srt']);
      expect(findSiblingSubtitles('a.mkv', ['b.srt']), isEmpty);
      expect(findSiblingSubtitles('', ['a.srt']), isEmpty);
    });
  });
}
