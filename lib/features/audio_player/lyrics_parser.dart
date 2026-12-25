class LyricLine {
  const LyricLine({required this.time, required this.text});

  /// 同步歌词的时间戳；纯文本歌词为 null。
  final Duration? time;
  final String text;

  @override
  bool operator ==(Object other) =>
      other is LyricLine && other.time == time && other.text == text;

  @override
  int get hashCode => Object.hash(time, text);

  @override
  String toString() => 'LyricLine($time, $text)';
}

/// LRC 解析（P1 歌词用）。
///
/// 支持：
/// - `[mm:ss]`、`[mm:ss.xx]`、`[mm:ss.xxx]` 时间戳，一行多个时间戳展开为多行；
/// - `[offset:ms]`（LRC 惯例：实际时间 = 时间戳 − offset，正值让歌词提前显示）；
/// - 忽略 `[ti:[ar:[al:...]` 元数据行；
/// - 没有任何时间戳时退化为纯文本歌词（去掉元数据行与空行）。
class LyricsParser {
  const LyricsParser._();

  static final RegExp _timeTag = RegExp(
    r'\[(\d{1,3}):(\d{1,2})(?:[.:](\d{1,3}))?\]',
  );
  static final RegExp _offsetTag = RegExp(
    r'\[offset\s*:\s*([+-]?\d+)\s*\]',
    caseSensitive: false,
  );
  static final RegExp _metaTag = RegExp(
    r'^\[(ti|ar|al|au|by|re|ve|length|offset)\s*:.*\]$',
    caseSensitive: false,
  );

  static List<LyricLine> parse(String content) {
    var text = content;
    if (text.startsWith('\uFEFF')) text = text.substring(1);
    final rawLines = text.split(RegExp(r'\r\n|\r|\n'));

    var offsetMs = 0;
    final offsetMatch = _offsetTag.firstMatch(text);
    if (offsetMatch != null) {
      offsetMs = int.tryParse(offsetMatch.group(1)!) ?? 0;
    }

    final timed = <LyricLine>[];
    final plain = <String>[];

    for (final raw in rawLines) {
      final line = raw.trim();
      if (line.isEmpty) continue;
      final allMatches = _timeTag.allMatches(line).toList();
      if (allMatches.isNotEmpty) {
        // 只把行首连续的时间戳标签当作同步标签；之后的 "[..]" 属于歌词正文。
        final tags = <RegExpMatch>[];
        var cursor = 0;
        for (final m in allMatches) {
          if (m.start != cursor) break;
          tags.add(m);
          cursor = m.end;
        }
        if (tags.isNotEmpty) {
          final lyricText = line.substring(cursor).trim();
          for (final m in tags) {
            final minutes = int.parse(m.group(1)!);
            final seconds = int.parse(m.group(2)!);
            final frac = m.group(3);
            var millis = 0;
            if (frac != null) {
              millis = switch (frac.length) {
                1 => int.parse(frac) * 100,
                2 => int.parse(frac) * 10,
                _ => int.parse(frac.substring(0, 3)),
              };
            }
            var timeMs = ((minutes * 60 + seconds) * 1000 + millis) - offsetMs;
            if (timeMs < 0) timeMs = 0;
            timed.add(
              LyricLine(
                time: Duration(milliseconds: timeMs),
                text: lyricText,
              ),
            );
          }
          continue;
        }
      }
      if (_metaTag.hasMatch(line)) continue;
      plain.add(line);
    }

    if (timed.isNotEmpty) {
      timed.sort((a, b) {
        final c = a.time!.compareTo(b.time!);
        if (c != 0) return c;
        return 0; // List.sort 稳定实现下保持原顺序
      });
      return List<LyricLine>.unmodifiable(timed);
    }
    return List<LyricLine>.unmodifiable(
      plain.map((t) => LyricLine(time: null, text: t)),
    );
  }

  static bool hasTiming(List<LyricLine> lines) =>
      lines.isNotEmpty && lines.first.time != null;

  /// 当前位置应高亮的行索引；没有同步歌词或尚未到第一行时返回 -1。
  static int activeIndexAt(List<LyricLine> lines, Duration position) {
    if (!hasTiming(lines)) return -1;
    var lo = 0;
    var hi = lines.length - 1;
    var result = -1;
    while (lo <= hi) {
      final mid = (lo + hi) >> 1;
      if (lines[mid].time! <= position) {
        result = mid;
        lo = mid + 1;
      } else {
        hi = mid - 1;
      }
    }
    return result;
  }
}
